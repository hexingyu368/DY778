// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778CommentCharacter.h"
#import "DY778CommentColor.h"
#import "DY778Core.h"
#import <math.h>
#import <string.h>

static NSString *DY778CommentNormalizeKey(id key) {
    if (![key isKindOfClass:NSString.class]) return @"";
    return [[[key description] stringByReplacingOccurrencesOfString:@"_" withString:@""] lowercaseString];
}

static id DY778CommentReadNamedField(id object, NSArray<NSString *> *names) {
    if ([object isKindOfClass:NSDictionary.class]) {
        for (NSString *name in names) if (object[name]) return object[name];
        NSUInteger visited=0;
        for (id key in object) {
            if (++visited>64) break;
            NSString *normalized=DY778CommentNormalizeKey(key);
            for (NSString *name in names)
                if ([normalized isEqualToString:DY778CommentNormalizeKey(name)]) return object[key];
        }
        return nil;
    }
    for (NSString *name in names) {
        id value=DY778Read(object,name);
        if (value) return value;
    }
    return nil;
}

static BOOL DY778CommentHasValidTopicID(NSString *identifier) {
    if (![identifier isKindOfClass:NSString.class] || identifier.length<16 || identifier.length>19) return NO;
    for (NSUInteger index=0;index<identifier.length;index++) {
        unichar value=[identifier characterAtIndex:index];
        if (value<'0' || value>'9') return NO;
    }
    return YES;
}

static NSMutableDictionary *DY778CommentTopicIDs(void) {
    static NSMutableDictionary *topics;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        topics=[NSMutableDictionary new];
        id stored=[DY778Preferences() objectForKey:@"comments.hashtagIDs"];
        if ([stored isKindOfClass:NSDictionary.class]) {
            __block NSUInteger visited=0;
            [stored enumerateKeysAndObjectsUsingBlock:^(id name,id identifier,__unused BOOL *stop) {
                if ([name isKindOfClass:NSString.class] && [name length]<=80 &&
                    DY778CommentHasValidTopicID(identifier)) topics[[name lowercaseString]]=identifier;
                if (++visited>=512) *stop=YES;
            }];
        }
    });
    return topics;
}

static BOOL DY778CommentTopicSavePending;
static void DY778CommentSaveTopicsLater(void) {
    NSMutableDictionary *topics=DY778CommentTopicIDs();
    @synchronized (topics) {
        if (DY778CommentTopicSavePending) return;
        DY778CommentTopicSavePending=YES;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{

        @synchronized (topics) {
            [DY778Preferences() setObject:[topics copy] forKey:@"comments.hashtagIDs"];
            DY778CommentTopicSavePending=NO;
        }
    });
}
static void DY778CommentHarvest(id value,NSUInteger depth,NSUInteger *budget,NSHashTable *seen,NSMutableDictionary *learned) {
    if (!value || value==NSNull.null || depth>4 || !*budget || [seen containsObject:value]) return;
    (*budget)--; [seen addObject:value];
    if ([value isKindOfClass:NSString.class] || [value isKindOfClass:NSNumber.class]) return;
    if ([value isKindOfClass:NSArray.class]) {
        for (id item in value) { if (!*budget) break; DY778CommentHarvest(item,depth+1,budget,seen,learned); }
        return;
    }
    id name=DY778CommentReadNamedField(value,@[@"hashtagName",@"hashtag_name"]);
    id identifier=DY778CommentReadNamedField(value,@[@"hashtagID",@"hashtagId",@"hashtag_id"]);
    if ([name isKindOfClass:NSString.class] && DY778CommentHasValidTopicID(identifier)) {
        NSString *topic=[name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if ([topic hasPrefix:@"#"]) topic=[topic substringFromIndex:1];
        if (topic.length && topic.length<=80) learned[topic.lowercaseString]=identifier;
    }
    if ([value isKindOfClass:NSDictionary.class]) {
        for (id key in value) { if (!*budget) break; DY778CommentHarvest(value[key],depth+1,budget,seen,learned); }
    } else for (NSString *key in @[@"extraInfo",@"textExtra",@"hashtagInfo",@"data",@"items",@"results"]) {
        if (!*budget) break; DY778CommentHarvest(DY778Read(value,key),depth+1,budget,seen,learned);
    }
}
static void DY778CommentLearnTopics(id value, NSUInteger depth) {
    if ([value isKindOfClass:NSString.class]) {
        if ([value length]>65536) return;
        value=[NSJSONSerialization JSONObjectWithData:[value dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    }
    NSUInteger budget=256;
    NSMutableDictionary *learned=[NSMutableDictionary new];
    NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    DY778CommentHarvest(value,depth,&budget,seen,learned);
    if (!learned.count) return;
    NSMutableDictionary *topics=DY778CommentTopicIDs(); BOOL changed=NO;
    @synchronized (topics) {
        for (NSString *name in learned) if (![topics[name] isEqual:learned[name]]) { topics[name]=learned[name]; changed=YES; }
        while (topics.count>512) [topics removeObjectForKey:topics.allKeys.firstObject];
    }
    if (changed) DY778CommentSaveTopicsLater();
}

static NSString *DY778CommentTopicID(NSString *name) {
    if (![name isKindOfClass:NSString.class] || !name.length) return nil;
    NSMutableDictionary *topics=DY778CommentTopicIDs();
    @synchronized (topics) { return topics[name.lowercaseString]; }
}

static id DY778CommentStyledExtras(NSString *text, id raw, NSArray<NSValue *> *ranges,
                                   NSString *topicName, NSString *topicID) {
    if (!topicName.length || !DY778CommentHasValidTopicID(topicID)) return nil;
    BOOL encoded=!raw || raw==NSNull.null || [raw isKindOfClass:NSString.class];
    id extras=raw;
    if ([raw isKindOfClass:NSString.class]) {
        extras=[raw length] ? [NSJSONSerialization JSONObjectWithData:[raw dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil] : @[];
    } else if (!raw || raw==NSNull.null) extras=@[];
    if (![extras isKindOfClass:NSArray.class]) return nil;

    NSMutableArray<NSValue *> *occupied=[NSMutableArray new];
    for (id span in extras) {
        if (![span isKindOfClass:NSDictionary.class]) return nil;
        id first=span[@"start"], last=span[@"end"];
        if (![first isKindOfClass:NSNumber.class] || ![last isKindOfClass:NSNumber.class]) return nil;
        double start=[first doubleValue], end=[last doubleValue];
        if (!isfinite(start) || !isfinite(end) || floor(start)!=start || floor(end)!=end ||
            start<0 || end<start || end>text.length) return nil;
        if (end>start) {

            NSRange safe=[text rangeOfComposedCharacterSequencesForRange:NSMakeRange((NSUInteger)start,(NSUInteger)(end-start))];
            [occupied addObject:[NSValue valueWithRange:safe]];
        }
    }
    [occupied sortUsingComparator:^NSComparisonResult(NSValue *first,NSValue *second) {
        NSUInteger a=first.rangeValue.location,b=second.rangeValue.location;
        return a<b ? NSOrderedAscending : a>b ? NSOrderedDescending : NSOrderedSame;
    }];
    [occupied addObject:[NSValue valueWithRange:NSMakeRange(text.length,0)]];
    NSMutableArray *result=[extras mutableCopy];
    for (NSValue *value in ranges) {
        NSRange range=value.rangeValue;
        NSUInteger cursor=range.location, end=NSMaxRange(range);
        for (NSValue *item in occupied) {
            NSRange covered=item.rangeValue;
            if (NSMaxRange(covered)<=cursor && covered.length) continue;
            NSUInteger stop=MIN(end,covered.location);
            if (cursor<stop) {
                NSMutableDictionary *styled=@{@"start":@(cursor), @"end":@(stop), @"type":@1,
                    @"user_id":@"", @"hashtag_name":topicName, @"hashtag_id":topicID}.mutableCopy;
                [result addObject:styled];
            }
            cursor=MAX(cursor,NSMaxRange(covered));
            if (cursor>=end) break;
        }
    }
    if (result.count==[extras count]) return raw ?: NSNull.null;
    if (!encoded) return result;
    if (![NSJSONSerialization isValidJSONObject:result]) return nil;
    NSData *data=[NSJSONSerialization dataWithJSONObject:result options:0 error:nil];
    return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
}

NSArray<NSDictionary *> *DY778CommentDefaultSymbols(void) {
    return @[@{@"open":@"《",@"close":@"》",@"type":@32},
        @{@"open":@"【",@"close":@"】",@"type":@36},
        @{@"open":@"{",@"close":@"}",@"type":@14},
        @{@"open":@"<",@"close":@">",@"type":@22},
        @{@"open":@"「",@"close":@"」",@"type":@23},
        @{@"open":@"〔",@"close":@"〕",@"type":@31}];
}
NSArray<NSDictionary *> *DY778CommentStyles(void) {
    return @[
        @{@"type":@32,@"name":@"AI 蓝字",@"icon":@"dy778.comment.ai",@"hint":@"AI 气泡标识"},
        @{@"type":@36,@"name":@"私信蓝字",@"icon":@"paperplane",@"hint":@"纸飞机标识"},
        @{@"type":@14,@"name":@"链接蓝字",@"icon":@"link",@"hint":@"链条标识"},
        @{@"type":@22,@"name":@"播放蓝字",@"icon":@"play.circle",@"hint":@"播放标识"},
        @{@"type":@23,@"name":@"对话蓝字",@"icon":@"dy778.comment.dialogue",@"hint":@"双对话气泡标识"},
        @{@"type":@31,@"name":@"纯蓝色",@"icon":@"textformat",@"hint":@"纯蓝文字 · 无附加图标",@"textOnly":@YES}
    ];
}
NSDictionary *DY778CommentStyleForType(NSInteger type) {
    for (NSDictionary *style in DY778CommentStyles()) if ([style[@"type"] integerValue]==type) return style;
    return @{@"type":@1,@"name":@"原有话题蓝字",@"icon":@"number",@"hint":@"话题标识"};
}
NSArray<NSDictionary *> *DY778CommentPresetPatterns(void) {
    return @[
        @{@"id":@"all",@"name":@"全蓝",@"hint":@"整段文字使用所选蓝字标识"},
        @{@"id":@"singleBlueBlack",@"name":@"单字蓝黑",@"hint":@"蓝、黑交替，从蓝字开始"},
        @{@"id":@"singleBlackBlue",@"name":@"单字黑蓝",@"hint":@"黑、蓝交替，从普通文字开始"},
        @{@"id":@"doubleBlueBlack",@"name":@"双字蓝黑",@"hint":@"每两个字交替，从蓝字开始"},
        @{@"id":@"doubleBlackBlue",@"name":@"双字黑蓝",@"hint":@"每两个字交替，从普通文字开始"},
        @{@"id":@"first",@"name":@"首字蓝",@"hint":@"仅第一个字使用蓝字标识"},
        @{@"id":@"last",@"name":@"尾字蓝",@"hint":@"仅最后一个字使用蓝字标识"},
        @{@"id":@"firstLast",@"name":@"首尾字蓝",@"hint":@"首字和尾字使用蓝字标识"}
    ];
}
NSString *DY778CommentSymbolValidation(id rules) {
    if (![rules isKindOfClass:NSArray.class] || ![rules count] || [rules count]>8) return @"请配置 1–8 组符号";
    NSMutableArray *opens=[NSMutableArray new];
    for (id rule in rules) {
        if (![rule isKindOfClass:NSDictionary.class]) return @"符号配置格式无效";
        if (![@[@1,@14,@22,@23,@31,@32,@36] containsObject:rule[@"type"]]) return @"请选择 AI、私信、链接、播放、对话或纯蓝色样式";
        for (NSString *key in @[@"open",@"close"]) {
            id value=rule[key];
            if (![value isKindOfClass:NSString.class] || ![value length] || [value length]>32 ||
                [value rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location!=NSNotFound)
                return @"左右符号不能为空或过长，请勿包含空格或换行";
        }
        for (NSString *open in opens) if ([open hasPrefix:rule[@"open"]] || [rule[@"open"] hasPrefix:open])
            return @"不同组的起始符号不能相同或互为前缀";
        [opens addObject:rule[@"open"]];
    }
    return nil;
}
NSArray<NSDictionary *> *DY778CommentSymbolRules(id configured) {
    if (DY778CommentSymbolValidation(configured)) return DY778CommentDefaultSymbols();
    NSArray *defaults=DY778CommentDefaultSymbols();

    if ([configured isEqualToArray:[defaults subarrayWithRange:NSMakeRange(0,4)]] ||
        [configured isEqualToArray:[defaults subarrayWithRange:NSMakeRange(0,5)]]) return defaults;
    return configured;
}
NSDictionary *DY778CommentSuggestedSymbolRule(NSArray *rules) {
    if (DY778CommentSymbolValidation(rules) || rules.count>=8) return nil;
    for (NSDictionary *rule in DY778CommentDefaultSymbols()) {
        NSArray *candidate=[rules arrayByAddingObject:rule];
        if (!DY778CommentSymbolValidation(candidate)) return rule;
    }
    for (NSArray *pair in @[@[@"〔",@"〕"],@[@"〖",@"〗"],@[@"⟦",@"⟧"]]) {
        NSDictionary *rule=@{@"open":pair[0],@"close":pair[1],@"type":@23};
        if (!DY778CommentSymbolValidation([rules arrayByAddingObject:rule])) return rule;
    }
    return nil;
}

static NSArray *DY778CommentReadExtrasLimit(id raw, NSString *text,NSUInteger limit) {
    id extras=raw;
    if (!raw || raw==NSNull.null) extras=@[];
    else if ([raw isKindOfClass:NSString.class]) extras=[raw length] ?
        [NSJSONSerialization JSONObjectWithData:[raw dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil] : @[];
    if (![extras isKindOfClass:NSArray.class] || [extras count]>limit) return nil;
    for (id span in extras) {
        if (![span isKindOfClass:NSDictionary.class]) return nil;
        id start=span[@"start"],end=span[@"end"];
        if (![start isKindOfClass:NSNumber.class] || ![end isKindOfClass:NSNumber.class]) return nil;
        double first=[start doubleValue],last=[end doubleValue];
        if (!isfinite(first) || !isfinite(last) || floor(first)!=first || floor(last)!=last ||
            first<0 || last<first || last>text.length) return nil;
    }
    return extras;
}
static NSArray *DY778CommentReadExtras(id raw,NSString *text) { return DY778CommentReadExtrasLimit(raw,text,256); }

static BOOL DY778CommentMarkerSafe(NSString *text, NSRange range, NSArray *extras) {
    if (!NSEqualRanges(range,[text rangeOfComposedCharacterSequencesForRange:range])) return NO;
    for (NSDictionary *span in extras) {
        NSUInteger start=[span[@"start"] unsignedIntegerValue],end=[span[@"end"] unsignedIntegerValue];
        if (NSIntersectionRange(range,NSMakeRange(start,end-start)).length) return NO;
    }
    return YES;
}

static NSDictionary *DY778CommentParseSymbols(NSString *text, NSArray *rules, NSArray *extras, BOOL publishing) {
    NSMutableIndexSet *removed=[NSMutableIndexSet new];
    NSMutableArray<NSDictionary *> *sourceRanges=[NSMutableArray new];
    NSUInteger cursor=0;
    while (cursor<text.length) {
        NSDictionary *matched=nil;
        for (NSDictionary *rule in rules) {
            NSString *open=rule[@"open"];
            if (open.length<=text.length-cursor &&
                [text compare:open options:NSLiteralSearch range:NSMakeRange(cursor,open.length)]==NSOrderedSame) {
                matched=rule; break;
            }
        }
        if (!matched) { cursor=NSMaxRange([text rangeOfComposedCharacterSequenceAtIndex:cursor]); continue; }
        NSString *open=matched[@"open"],*close=matched[@"close"];
        NSUInteger start=cursor+open.length;
        NSRange end=[text rangeOfString:close options:NSLiteralSearch range:NSMakeRange(start,text.length-start)];
        if (end.location==NSNotFound) { cursor=NSMaxRange([text rangeOfComposedCharacterSequenceAtIndex:cursor]); continue; }
        NSRange opening=NSMakeRange(cursor,open.length),body=NSMakeRange(start,end.location-start);
        BOOL safe=body.length && [[text substringWithRange:body] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length &&
            DY778CommentMarkerSafe(text,opening,extras) && DY778CommentMarkerSafe(text,end,extras);

        for (NSDictionary *rule in rules) {
            for (NSString *key in @[@"open",@"close"])
                if ([text rangeOfString:rule[key] options:NSLiteralSearch range:body].location!=NSNotFound) safe=NO;
        }
        if (safe && publishing) {
            NSString *name=[text substringWithRange:body];
            safe=sourceRanges.count<32 && ([matched[@"type"] integerValue]!=1 || DY778CommentTopicID(name).length>0);

            for (NSDictionary *span in extras) {
                NSUInteger first=[span[@"start"] unsignedIntegerValue],last=[span[@"end"] unsignedIntegerValue];
                if (NSIntersectionRange(body,NSMakeRange(first,last-first)).length) safe=NO;
            }
        }
        if (safe) {
            [removed addIndexesInRange:opening]; [removed addIndexesInRange:end];
            [sourceRanges addObject:@{@"range":[NSValue valueWithRange:body],@"type":matched[@"type"]}];
        }
        cursor=NSMaxRange(end);
    }
    if (!removed.count) return @{@"text":text,@"ranges":@[],@"segments":@[],@"extras":extras};
    NSMutableString *output=[text mutableCopy];
    [removed enumerateRangesWithOptions:NSEnumerationReverse usingBlock:^(NSRange range,BOOL *stop) {
        [output deleteCharactersInRange:range];
    }];
    NSMutableArray *mappedExtras=[NSMutableArray new],*ranges=[NSMutableArray new],*segments=[NSMutableArray new];
    for (NSDictionary *span in extras) {
        NSUInteger start=[span[@"start"] unsignedIntegerValue],end=[span[@"end"] unsignedIntegerValue];
        NSMutableDictionary *mapped=[span mutableCopy];
        mapped[@"start"]=@(start-[removed countOfIndexesInRange:NSMakeRange(0,start)]);
        mapped[@"end"]=@(end-[removed countOfIndexesInRange:NSMakeRange(0,end)]);
        [mappedExtras addObject:mapped];
    }
    for (NSDictionary *segment in sourceRanges) {
        NSRange range=[segment[@"range"] rangeValue];
        NSUInteger start=range.location-[removed countOfIndexesInRange:NSMakeRange(0,range.location)];
        NSValue *mapped=[NSValue valueWithRange:NSMakeRange(start,range.length)];
        [ranges addObject:mapped];
        [segments addObject:@{@"range":mapped,@"type":segment[@"type"]}];
    }
    return @{@"text":output,@"ranges":ranges,@"segments":segments,@"extras":mappedExtras};
}

NSDictionary *DY778CommentSymbolPreview(NSString *text, NSArray *rules) {
    if (![text isKindOfClass:NSString.class]) text=@"";
    return DY778CommentParseSymbols(text,DY778CommentSymbolRules(rules),@[],NO);
}

static NSString *const DY778CommentAIToken=@"[AI互动]";
static NSUInteger DY778CommentShiftIndex(NSUInteger index,NSArray<NSNumber *> *insertions,BOOL inclusive) {
    NSUInteger shifted=index;
    for (NSNumber *point in insertions) {
        NSUInteger at=point.unsignedIntegerValue;
        if (at<index || (inclusive && at==index)) shifted+=DY778CommentAIToken.length;
    }
    return shifted;
}
static NSDictionary *DY778CommentAIWirePlan(NSDictionary *plan) {
    NSString *text=plan[@"text"];
    NSMutableArray<NSNumber *> *insertions=[NSMutableArray new];
    for (NSDictionary *segment in plan[@"segments"]) if ([segment[@"type"] integerValue]==32) {
        NSRange range=[segment[@"range"] rangeValue];
        if ([plan[@"forceAIToken"] boolValue] || range.length<DY778CommentAIToken.length ||
            ![[text substringWithRange:NSMakeRange(range.location,DY778CommentAIToken.length)] isEqual:DY778CommentAIToken])
            [insertions addObject:@(range.location)];
    }
    if (!insertions.count) return plan;
    NSMutableString *wireText=[text mutableCopy];
    for (NSNumber *point in insertions.reverseObjectEnumerator)
        [wireText insertString:DY778CommentAIToken atIndex:point.unsignedIntegerValue];
    NSMutableArray *extras=[NSMutableArray new],*segments=[NSMutableArray new];
    for (NSDictionary *span in plan[@"extras"]) {
        NSUInteger start=[span[@"start"] unsignedIntegerValue],end=[span[@"end"] unsignedIntegerValue];
        NSMutableDictionary *shifted=[span mutableCopy];
        shifted[@"start"]=@(DY778CommentShiftIndex(start,insertions,YES));
        shifted[@"end"]=@(DY778CommentShiftIndex(end,insertions,start==end));
        [extras addObject:shifted];
    }
    for (NSDictionary *segment in plan[@"segments"]) {
        NSRange old=[segment[@"range"] rangeValue];
        BOOL ownsToken=[segment[@"type"] integerValue]==32 && [insertions containsObject:@(old.location)];
        NSUInteger start=DY778CommentShiftIndex(old.location,insertions,!ownsToken);
        NSUInteger end=DY778CommentShiftIndex(NSMaxRange(old),insertions,NO);
        [segments addObject:@{@"range":[NSValue valueWithRange:NSMakeRange(start,end-start)],@"type":segment[@"type"]}];
    }
    NSMutableDictionary *result=[plan mutableCopy];
    result[@"text"]=wireText; result[@"extras"]=extras; result[@"segments"]=segments;
    result[@"insertions"]=insertions;
    return result;
}

static NSDictionary *DY778CommentPresetPlan(NSString *text,NSInteger type,NSString *pattern,NSArray *extras) {
    NSString *error=nil;
    if (![text isKindOfClass:NSString.class]) { text=@"";error=@"评论正文格式无效，已保留原文"; }
    if (![@[@14,@22,@23,@31,@32,@36] containsObject:@(type)]) error=@"蓝字标识无效，已保留原文";
    NSUInteger patternIndex=NSNotFound;
    if ([pattern isKindOfClass:NSString.class]) {
        NSArray *patterns=DY778CommentPresetPatterns();
        for (NSUInteger i=0;i<patterns.count;i++) if ([pattern isEqual:patterns[i][@"id"]]) { patternIndex=i;break; }
    }
    if (patternIndex==NSNotFound) error=@"蓝字排列无效，已保留原文";
    if (text.length>16384) error=@"评论过长，已保留原文";
    NSMutableArray *ranges=[NSMutableArray new],*segments=[NSMutableArray new];
    if (error) return @{@"text":text,@"ranges":ranges,@"segments":segments,@"extras":extras ?: @[],@"error":error};
    NSMutableIndexSet *occupied=[NSMutableIndexSet new],*tokens=[NSMutableIndexSet new];
    for (NSDictionary *span in extras) {
        NSUInteger first=[span[@"start"] unsignedIntegerValue],last=[span[@"end"] unsignedIntegerValue];
        if (last>first) {
            [occupied addIndexesInRange:[text rangeOfComposedCharacterSequencesForRange:NSMakeRange(first,last-first)]];

            if ([span[@"type"] isKindOfClass:NSNumber.class] && [span[@"type"] integerValue]==32 && last-first>=DY778CommentAIToken.length &&
                [[text substringWithRange:NSMakeRange(first,DY778CommentAIToken.length)] isEqual:DY778CommentAIToken])
                [tokens addIndexesInRange:NSMakeRange(first,DY778CommentAIToken.length)];
        }
    }
    NSMutableArray<NSValue *> *characters=[NSMutableArray new];
    for (NSUInteger cursor=0;cursor<text.length;) {
        unichar unit=[text characterAtIndex:cursor];
        if ((unit>=0xDC00 && unit<=0xDFFF) || (unit>=0xD800 && unit<=0xDBFF &&
            (cursor+1>=text.length || [text characterAtIndex:cursor+1]<0xDC00 || [text characterAtIndex:cursor+1]>0xDFFF))) {
            error=@"评论包含无效字符，已保留原文";break;
        }
        NSRange range=DY778CommentCharacterRange(text,cursor);
        if (!range.length || range.location!=cursor || NSMaxRange(range)>text.length) { error=@"评论字符范围无效，已保留原文";break; }
        if (![tokens intersectsIndexesInRange:range]) [characters addObject:[NSValue valueWithRange:range]];
        cursor=NSMaxRange(range);
    }
    for (NSUInteger i=0;!error && i<characters.count;i++) {
        BOOL blue=patternIndex==0 || (patternIndex==1 && i%2==0) || (patternIndex==2 && i%2==1) ||
            (patternIndex==3 && i%4<2) || (patternIndex==4 && i%4>=2) ||
            (patternIndex==5 && i==0) || (patternIndex==6 && i+1==characters.count) ||
            (patternIndex==7 && (i==0 || i+1==characters.count));
        NSRange range=characters[i].rangeValue;
        if (!blue || [occupied intersectsIndexesInRange:range]) continue;
        NSRange previous=[ranges.lastObject rangeValue];
        if (ranges.count && NSMaxRange(previous)==range.location)
            ranges[ranges.count-1]=[NSValue valueWithRange:NSMakeRange(previous.location,NSMaxRange(range)-previous.location)];
        else [ranges addObject:[NSValue valueWithRange:range]];
        if (ranges.count>32) error=@"蓝字段落超过32段，已保留原文；请缩短内容或选择全蓝";
    }
    if (!error && extras.count+ranges.count>2048) error=@"评论标记过多，已保留原文";
    if (!error && type==32 && ranges.count>(16384-text.length)/DY778CommentAIToken.length) error=@"评论过长，已保留原文";
    if (error) {
        [ranges removeAllObjects];
        return @{@"text":text,@"ranges":ranges,@"segments":segments,@"extras":extras ?: @[],@"error":error};
    }

    BOOL fullAI=type==32 && ranges.count==1 && [ranges[0] rangeValue].location==0 &&
        [ranges[0] rangeValue].length==text.length;
    NSInteger segmentType=(type==32 && !fullAI) ? 31 : type;
    for (NSValue *range in ranges) {

        NSString *body=[text substringWithRange:range.rangeValue];
        if (![body stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length) continue;
        [segments addObject:@{@"range":range,@"type":@(segmentType)}];
    }
    return @{@"text":text,@"ranges":ranges,@"segments":segments,@"extras":extras ?: @[],
        @"forceAIToken":@(segmentType==32)};
}
static NSDictionary *DY778CommentNormalizePartialAI(NSDictionary *plan) {
    NSArray *segments=plan[@"segments"];
    BOOL hasAI=NO,fullAI=segments.count==1;
    NSString *text=plan[@"text"];
    for (NSDictionary *segment in segments) if ([segment[@"type"] integerValue]==32) {
        hasAI=YES;
        NSRange range=[segment[@"range"] rangeValue];
        if (range.location!=0 || range.length!=text.length) fullAI=NO;
    }
    if (!hasAI || fullAI) return plan;
    NSMutableArray *normalized=[NSMutableArray arrayWithCapacity:segments.count];
    for (NSDictionary *segment in segments) {
        if ([segment[@"type"] integerValue]!=32) { [normalized addObject:segment]; continue; }
        NSMutableDictionary *copy=[segment mutableCopy]; copy[@"type"]=@31; [normalized addObject:copy];
    }
    NSMutableDictionary *copy=[plan mutableCopy]; copy[@"segments"]=normalized; copy[@"forceAIToken"]=@NO;
    return copy;
}
NSDictionary *DY778CommentPresetPreview(NSString *text,NSInteger type,NSString *pattern) {
    return DY778CommentPresetPlan(text,type,pattern,@[]);
}

static id DY778CommentPresetParametersWithError(id parameters,NSInteger type,NSString *pattern,BOOL hasMedia,NSString **failure) {
    if (failure) *failure=nil;

    (void)hasMedia;
    if (![parameters isKindOfClass:NSDictionary.class]) return parameters;
    NSMutableDictionary *copy=nil;
    for (NSArray *keys in @[@[@"text",@"text_extra"],@[@"comment_text",@"comment_text_extra"],@[@"commentText",@"commentTextExtra"]]) {
        id text=parameters[keys[0]],raw=parameters[keys[1]];
        if (!text) continue;
        if (![text isKindOfClass:NSString.class]) { if (failure) *failure=@"评论正文格式无效，已保留原文";return parameters; }
        if (![text length]) continue;
        NSArray *extras=DY778CommentReadExtrasLimit(raw,text,2048);
        if (!extras) { if (failure) *failure=@"评论标记格式无效，已保留原文";return parameters; }
        NSDictionary *plan=DY778CommentPresetPlan(text,type,pattern,extras);
        if (plan[@"error"]) { if (failure) *failure=plan[@"error"];return parameters; }
        if (![plan[@"segments"] count]) continue;
        plan=DY778CommentNormalizePartialAI(plan);
        plan=DY778CommentAIWirePlan(plan);
        if ([plan[@"text"] length]>16384) { if (failure) *failure=@"评论过长，已保留原文";return parameters; }
        NSMutableArray *result=[plan[@"extras"] mutableCopy];
        for (NSDictionary *segment in plan[@"segments"]) {
            NSRange range=[segment[@"range"] rangeValue];
            [result addObject:@{@"start":@(range.location),@"end":@(NSMaxRange(range)),@"type":segment[@"type"],
                @"user_id":@"",@"hashtag_name":@"",@"hashtag_id":@""}];
        }
        id serialized=result;
        if (!raw || raw==NSNull.null || [raw isKindOfClass:NSString.class]) {
            if (![NSJSONSerialization isValidJSONObject:result]) return parameters;
            NSData *data=[NSJSONSerialization dataWithJSONObject:result options:0 error:nil];
            serialized=data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
            if (!serialized) return parameters;
        }
        if (!copy) copy=[parameters mutableCopy];
        copy[keys[0]]=plan[@"text"];copy[keys[1]]=serialized;
    }
    return copy ?: parameters;
}
id DY778CommentPresetParameters(id parameters,NSInteger type,NSString *pattern,BOOL hasMedia) {
    return DY778CommentPresetParametersWithError(parameters,type,pattern,hasMedia,NULL);
}

id DY778CommentSymbolParameters(id parameters, NSArray *rules, BOOL hasMedia) {

    (void)hasMedia;
    if (![parameters isKindOfClass:NSDictionary.class]) return parameters;
    rules=DY778CommentSymbolRules(rules);
    NSMutableDictionary *copy=nil;
    for (NSArray<NSString *> *keys in @[@[@"text",@"text_extra"],@[@"comment_text",@"comment_text_extra"],@[@"commentText",@"commentTextExtra"]]) {
        NSString *text=parameters[keys[0]];
        if (![text isKindOfClass:NSString.class] || !text.length || text.length>16384) continue;
        id raw=parameters[keys[1]];
        DY778CommentLearnTopics(raw,0);
        NSArray *extras=DY778CommentReadExtras(raw,text);
        if (!extras) return parameters;
        NSDictionary *plan=DY778CommentParseSymbols(text,rules,extras,YES);
        if (![plan[@"ranges"] count]) continue;
        plan=DY778CommentNormalizePartialAI(plan);
        plan=DY778CommentAIWirePlan(plan);
        id result=plan[@"extras"];
        for (NSDictionary *segment in plan[@"segments"]) {
            NSRange range=[segment[@"range"] rangeValue];
            NSString *topicName=[plan[@"text"] substringWithRange:range];
            NSInteger type=[segment[@"type"] integerValue];
            if (type==1) {
                NSString *topicID=DY778CommentTopicID(topicName);
                if (!topicID) return parameters;
                id previous=result;
                result=DY778CommentStyledExtras(plan[@"text"],result,@[segment[@"range"]],topicName,topicID);
                if (!result || result==previous) return parameters;
            } else {

                NSMutableArray *typed=[result mutableCopy];
                [typed addObject:@{@"start":@(range.location),@"end":@(NSMaxRange(range)),@"type":@(type),
                    @"user_id":@"",@"hashtag_name":@"",@"hashtag_id":@""}];
                result=typed;
            }
        }
        if (!raw || raw==NSNull.null || [raw isKindOfClass:NSString.class]) {
            if (![NSJSONSerialization isValidJSONObject:result]) return parameters;
            NSData *data=[NSJSONSerialization dataWithJSONObject:result options:0 error:nil];
            result=data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
            if (!result) return parameters;
        }
        if (!copy) copy=[parameters mutableCopy];
        copy[keys[0]]=plan[@"text"]; copy[keys[1]]=result;
    }
    return copy ?: parameters;
}

static NSString *DY778CommentPropertyName(NSString *wireKey) {
    NSArray *parts=[wireKey componentsSeparatedByString:@"_"];
    if (parts.count<2) return wireKey;
    NSMutableString *property=[parts.firstObject mutableCopy];
    for (NSUInteger index=1;index<parts.count;index++) {
        NSString *part=parts[index];
        if (part.length) [property appendString:[[part substringToIndex:1].uppercaseString stringByAppendingString:[part substringFromIndex:1]]];
    }
    return property;
}
static NSDictionary *DY778CommentNativePlan(NSString *content,id nativeExtras,NSArray *rules,BOOL preset,NSInteger presetType,NSString *presetPattern) {
    Class extraClass=NSClassFromString(@"AWETextExtra");
    if (!extraClass || (nativeExtras && ![nativeExtras isKindOfClass:NSArray.class])) return nil;
    for (NSString *selector in @[@"setStart:",@"setEnd:",@"setType:",
                                  @"setUserId:",@"setHashtagName:",@"setHashtagId:"])
        if (![extraClass instancesRespondToSelector:NSSelectorFromString(selector)]) return nil;
    NSArray *originals=nativeExtras ?: @[];
    if (originals.count>(preset ? 2048 : 256)) return nil;
    NSMutableArray *positions=[NSMutableArray arrayWithCapacity:originals.count];
    for (id span in originals) {
        if (![span isKindOfClass:extraClass]) return nil;
        id start=[span valueForKey:@"start"], end=[span valueForKey:@"end"];
        if (!start || !end) return nil;
        NSMutableDictionary *position=@{@"start":start,@"end":end}.mutableCopy;
        if (preset) {
            id type=[span valueForKey:@"type"];
            if (![type isKindOfClass:NSNumber.class]) return nil;
            position[@"type"]=type;
        }
        [positions addObject:position];
    }
    NSDictionary *input=@{@"text":content,@"text_extra":positions};
    NSDictionary *plan=preset ? DY778CommentPresetParameters(input,presetType,presetPattern,NO) : DY778CommentSymbolParameters(input,rules,NO);
    if (plan==input) return nil;
    NSArray *wire=plan[@"text_extra"];
    NSMutableArray *typed=[NSMutableArray arrayWithCapacity:wire.count];
    for (NSUInteger i=0;i<wire.count;i++) {
        NSDictionary *fields=wire[i];
        id span;
        if (i<originals.count) {
            span=originals[i];
            if ([positions[i] isEqual:fields]) { [typed addObject:span]; continue; }
            if (![span respondsToSelector:@selector(copyWithZone:)]) return nil;
            span=[span copy];
            if (![span isKindOfClass:extraClass] || span==originals[i]) return nil;
        } else {
            span=[[extraClass alloc] init];
            if (![span isKindOfClass:extraClass]) return nil;
        }
        for (NSString *key in fields) {
            NSString *property=DY778CommentPropertyName(key);
            NSString *capitalized=[property stringByReplacingCharactersInRange:NSMakeRange(0,1)
                withString:[[property substringToIndex:1] uppercaseString]];
            NSString *setter=[NSString stringWithFormat:@"set%@:",capitalized];
            if (![span respondsToSelector:NSSelectorFromString(setter)]) continue;
            @try { [span setValue:fields[key] forKey:property]; }
            @catch (__unused NSException *exception) { return nil; }
        }
        [span setValue:fields[@"start"] forKey:@"start"];
        [span setValue:fields[@"end"] forKey:@"end"];
        [typed addObject:span];
    }
    NSMutableIndexSet *inserted=[NSMutableIndexSet new];
    if (preset) for (NSUInteger i=originals.count;i<wire.count;i++) {
        NSUInteger at=[wire[i][@"start"] unsignedIntegerValue];
        NSString *sent=plan[@"text"];
        if ([wire[i][@"type"] integerValue]==32 && at<=sent.length && sent.length-at>=DY778CommentAIToken.length &&
            [[sent substringWithRange:NSMakeRange(at,DY778CommentAIToken.length)] isEqual:DY778CommentAIToken])
            [inserted addIndexesInRange:NSMakeRange(at,DY778CommentAIToken.length)];
    }
    return @{@"text":plan[@"text"],@"extras":[typed copy],@"inserted":[inserted copy]};
}

static char DY778CommentRewritingKey,DY778CommentPlanKey;
static char DY778CommentPresetModelKey,DY778CommentPresetNoticeKey,DY778CommentPresetTransactionKey;
static NSDictionary *DY778CommentSpanFingerprint(id span) {
    if (![span isKindOfClass:NSClassFromString(@"AWETextExtra")]) return nil;

    id fields=DY778Read(span,@"dictionaryValue");
    if ([fields isKindOfClass:NSDictionary.class]) return [fields copy];
    NSMutableDictionary *fallback=[NSMutableDictionary new];
    for (NSString *key in @[@"start",@"end",@"type",@"userId",@"hashtagName",@"hashtagId",@"subtype"])
        fallback[key]=DY778Read(span,key) ?: NSNull.null;
    return fallback;
}
static NSDictionary *DY778CommentRestorePreset(NSDictionary *cache,NSString *text,id incoming) {
    if (![cache[@"text"] isEqual:text]) return nil;
    if (incoming && ![incoming isKindOfClass:NSArray.class]) return nil;
    NSArray *items=incoming ?: @[];
    if (items.count>2048) return nil;
    if ([items isEqual:cache[@"input"]]) return @{@"text":cache[@"sourceText"],@"extras":items};
    NSMutableArray *restored=[NSMutableArray new],*survivors=[NSMutableArray new];
    NSMutableIndexSet *removed=[cache[@"inserted"] mutableCopy];
    for (id span in items) {
        id known=cache[@"signatures"][DY778Read(span,@"start") ?: NSNull.null];
        if (known && [known isEqual:DY778CommentSpanFingerprint(span)]) continue;
        id first=DY778Read(span,@"start"),last=DY778Read(span,@"end");
        if (![first isKindOfClass:NSNumber.class] || ![last isKindOfClass:NSNumber.class]) return nil;
        double start= [first doubleValue],end=[last doubleValue];
        if (!isfinite(start) || !isfinite(end) || floor(start)!=start || floor(end)!=end || start<0 || end<start || end>text.length) return nil;
        [survivors addObject:span];

        if ([DY778Read(span,@"type") integerValue]==32 && end-start>=DY778CommentAIToken.length &&
            [[text substringWithRange:NSMakeRange((NSUInteger)start,DY778CommentAIToken.length)] isEqual:DY778CommentAIToken])
            [removed removeIndexesInRange:NSMakeRange((NSUInteger)start,DY778CommentAIToken.length)];
    }
    for (id span in survivors) {
        NSUInteger a=[DY778Read(span,@"start") unsignedIntegerValue],b=[DY778Read(span,@"end") unsignedIntegerValue];
        NSUInteger newStart=a-[removed countOfIndexesInRange:NSMakeRange(0,a)];
        NSUInteger newEnd=b-[removed countOfIndexesInRange:NSMakeRange(0,b)];
        id copy=span;
        if (a!=newStart || b!=newEnd) {
            if (![span respondsToSelector:@selector(copyWithZone:)]) return nil;
            copy=[span copy];if (copy==span) return nil;
            [copy setValue:@(newStart) forKey:@"start"];[copy setValue:@(newEnd) forKey:@"end"];
        }
        [restored addObject:copy];
    }
    NSMutableString *source=[text mutableCopy];
    [removed enumerateRangesWithOptions:NSEnumerationReverse usingBlock:^(NSRange range,__unused BOOL *stop) {
        [source deleteCharactersInRange:range];
    }];
    return @{@"text":source,@"extras":restored};
}
static NSInteger DY778CommentPresetType(void) {
    id value=[DY778Preferences() objectForKey:@"comments.presetType"];
    if (!value) return 32;
    if (![value isKindOfClass:NSNumber.class]) return 0;
    double number=[value doubleValue];return isfinite(number) && floor(number)==number && number>=0 && number<=36 ? (NSInteger)number : 0;
}
static NSString *DY778CommentPresetPattern(void) {
    id value=[DY778Preferences() objectForKey:@"comments.presetPattern"];
    return value ?: @"all";
}
static id DY778CommentApplyPresetModel(id model,id incoming,BOOL enabled) {
    NSString *content=DY778Read(model,@"content");
    if (![content isKindOfClass:NSString.class] || ![model respondsToSelector:@selector(setContent:)]) return incoming;
    NSDictionary *cache=objc_getAssociatedObject(model,&DY778CommentPresetModelKey);
    NSDictionary *restored=cache ? DY778CommentRestorePreset(cache,content,incoming) : nil;
    if (cache && [cache[@"text"] isEqual:content] && !restored) return incoming;
    NSString *source=restored ? restored[@"text"] : content;
    id sourceExtras=restored ? restored[@"extras"] : incoming;
    NSDictionary *plan=enabled ? DY778CommentNativePlan(source,sourceExtras,nil,YES,DY778CommentPresetType(),DY778CommentPresetPattern()) : nil;
    NSString *target=plan ? plan[@"text"] : source;
    id outgoing=plan ? plan[@"extras"] : sourceExtras;
    if (![target isEqual:content]) {
        ((void (*)(id,SEL,id))objc_msgSend)(model,@selector(setContent:),target);
        if (![DY778Read(model,@"content") isEqual:target]) {
            ((void (*)(id,SEL,id))objc_msgSend)(model,@selector(setContent:),content);return incoming;
        }
    }
    NSDictionary *updated=nil;
    if (plan) {
        NSUInteger count=[sourceExtras count];
        NSArray *generated=[outgoing subarrayWithRange:NSMakeRange(count,[outgoing count]-count)];
        NSMutableDictionary *signatures=[NSMutableDictionary new];
        for (id span in generated) signatures[DY778Read(span,@"start")]=DY778CommentSpanFingerprint(span);
        updated=@{@"text":target,@"sourceText":source,@"input":sourceExtras ?: @[],@"extras":outgoing,@"signatures":signatures,@"inserted":plan[@"inserted"]};
    }
    objc_setAssociatedObject(model,&DY778CommentPresetModelKey,updated,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return outgoing;
}
static NSArray *DY778CommentReplayExtras(NSArray *incoming,NSDictionary *cache,NSString *text) {
    if (![incoming isKindOfClass:NSArray.class] || incoming.count>256) return incoming;
    if ([incoming isEqual:cache[@"input"]] || [incoming isEqual:cache[@"extras"]]) return cache[@"extras"];
    NSMutableArray *result=[incoming mutableCopy];
    for (id styled in cache[@"generated"]) {
        NSInteger start=[DY778Read(styled,@"start") integerValue],end=[DY778Read(styled,@"end") integerValue];
        if (start<0 || end<=start || (NSUInteger)end>text.length ||
            ![[text substringWithRange:NSMakeRange(start,end-start)] isEqual:[cache[@"text"] substringWithRange:NSMakeRange(start,end-start)]]) continue;
        BOOL occupied=NO;
        for (id native in incoming) {
            id first=DY778Read(native,@"start"),last=DY778Read(native,@"end");
            if (![first isKindOfClass:NSNumber.class] || ![last isKindOfClass:NSNumber.class]) return incoming;
            if ([first integerValue]<end && [last integerValue]>start) { occupied=YES; break; }
        }
        if (!occupied) [result addObject:styled];
    }
    return result;
}
static BOOL DY778InstallCommentModelColor(void) {
    Class cls=NSClassFromString(@"AWECommentInputContentModel");
    SEL selector=NSSelectorFromString(@"setExtraInfo:");
    Method method=class_getInstanceMethod(cls,selector);
    if (!method) return NO;
    NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.numberOfArguments!=3 || strcmp(signature.methodReturnType,"v") ||
        [signature getArgumentTypeAtIndex:2][0]!='@') return NO;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(id model,id extraInfo) {
        if ([objc_getAssociatedObject(model,&DY778CommentRewritingKey) boolValue]) {
            ((void (*)(id,SEL,id))original)(model,selector,extraInfo); return;
        }
        NSMutableDictionary *transaction=objc_getAssociatedObject(model,&DY778CommentPresetTransactionKey);
        if ([transaction isKindOfClass:NSMutableDictionary.class] && extraInfo!=DY778Read(model,@"extraInfo") &&
            [extraInfo isKindOfClass:NSArray.class]) {
            NSString *source=transaction[@"sourceText"];
            id sourceExtras=extraInfo ?: @[];
            NSDictionary *plan=DY778CommentNativePlan(source,sourceExtras,nil,YES,DY778CommentPresetType(),DY778CommentPresetPattern());
            transaction[@"sourceExtras"]=sourceExtras;
            if (plan && [plan[@"extras"] isKindOfClass:NSArray.class]) {
                objc_setAssociatedObject(model,&DY778CommentRewritingKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                @try {
                    if (![DY778Read(model,@"content") isEqual:plan[@"text"]])
                        ((void (*)(id,SEL,id))objc_msgSend)(model,@selector(setContent:),plan[@"text"]);
                    ((void (*)(id,SEL,id))original)(model,selector,plan[@"extras"]);
                } @catch (__unused NSException *exception) {
                    ((void (*)(id,SEL,id))original)(model,selector,extraInfo);
                } @finally { objc_setAssociatedObject(model,&DY778CommentRewritingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
                return;
            }
        }
        NSString *mode=DY778String(@"comments.publishColor");

        BOOL preset=NO,symbols=[mode isEqual:@"symbols"];
        if ([objc_getAssociatedObject(model,&DY778CommentRewritingKey) boolValue] ||
            (!symbols && !preset && !objc_getAssociatedObject(model,&DY778CommentPresetModelKey))) {
            ((void (*)(id,SEL,id))original)(model,selector,extraInfo); return;
        }
        objc_setAssociatedObject(model,&DY778CommentRewritingKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        id outgoing=extraInfo; NSString *before=nil;
        @try {
            if (preset || objc_getAssociatedObject(model,&DY778CommentPresetModelKey)) {
                id current=DY778Read(model,@"content");
                if ([current isKindOfClass:NSString.class]) before=current;
                outgoing=DY778CommentApplyPresetModel(model,extraInfo,preset);
                extraInfo=outgoing;
                objc_setAssociatedObject(model,&DY778CommentPlanKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            if (symbols) DY778CommentLearnTopics(extraInfo,0);
            if ([DY778String(@"comments.publishColor") isEqualToString:@"symbols"] && [model respondsToSelector:@selector(setContent:)]) {
                NSString *content=DY778Read(model,@"content");
                if ([content isKindOfClass:NSString.class] && content.length && content.length<=16384) {
                    NSDictionary *cached=objc_getAssociatedObject(model,&DY778CommentPlanKey);
                    if ([cached[@"text"] isEqual:content]) outgoing=DY778CommentReplayExtras(extraInfo,cached,content);
                    else {
                        objc_setAssociatedObject(model,&DY778CommentPlanKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                        NSDictionary *plan=DY778CommentNativePlan(content,extraInfo,[DY778Preferences() objectForKey:@"comments.colorSymbols"],NO,0,nil);
                        if (plan) {
                            before=content;
                            ((void (*)(id,SEL,id))objc_msgSend)(model,@selector(setContent:),plan[@"text"]);
                            if ([DY778Read(model,@"content") isEqual:plan[@"text"]]) {
                                outgoing=plan[@"extras"];
                                NSUInteger count=[extraInfo count];
                                NSArray *generated=[outgoing subarrayWithRange:NSMakeRange(count,[outgoing count]-count)];
                                objc_setAssociatedObject(model,&DY778CommentPlanKey,@{@"text":plan[@"text"],@"input":extraInfo ?: @[],@"extras":outgoing,@"generated":generated},OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                            } else ((void (*)(id,SEL,id))objc_msgSend)(model,@selector(setContent:),before);
                        }
                    }
                }
            }
        } @catch (__unused NSException *exception) {
            outgoing=extraInfo;
            objc_setAssociatedObject(model,&DY778CommentPlanKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (before) @try { ((void (*)(id,SEL,id))objc_msgSend)(model,@selector(setContent:),before); } @catch (__unused NSException *restore) {}
        }
        @try { ((void (*)(id,SEL,id))original)(model,selector,outgoing); }
        @finally { objc_setAssociatedObject(model,&DY778CommentRewritingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    });
    BOOL installed=DY778Hook(cls,selector,replacement,&original);
    if (!installed) imp_removeBlock(replacement);
    DY778RecordHook(@"评论模型 / setExtraInfo",installed);
    return installed;
}

static BOOL DY778InstallCommentRequestColor(void) {
    Class cls=NSClassFromString(@"AWESendCommentRequestModel");
    SEL selector=NSSelectorFromString(@"generateRequestParamsDict:");
    Method method=class_getInstanceMethod(cls,selector);
    if (!method) return NO;
    NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.numberOfArguments!=3 || signature.methodReturnType[0]!='@' ||
        strcmp([signature getArgumentTypeAtIndex:2],"#")) return NO;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^id(id request, Class requestClass) {
        id preparedContent=nil,sourceExtras=nil;
        NSMutableDictionary *nativeTransaction=nil;
        NSString *sourceText=nil;
        BOOL usesNativeModel=NO;
        NSString *initialMode=DY778String(@"comments.publishColor");
        @try {
            id content=DY778Read(request,@"contentModel");
            BOOL guarded=content && objc_getAssociatedObject(content,&DY778CommentPresetTransactionKey);
            usesNativeModel=[content isKindOfClass:NSClassFromString(@"AWECommentInputContentModel")];
            if (!guarded && [initialMode isEqual:@"preset"] && usesNativeModel &&
                [content respondsToSelector:@selector(setContent:)] && [content respondsToSelector:@selector(setExtraInfo:)]) {
                NSString *text=DY778Read(content,@"content"); id extras=DY778Read(content,@"extraInfo");
                if ([text isKindOfClass:NSString.class] && text.length && text.length<=16384) {
                    NSDictionary *plan=DY778CommentNativePlan(text,extras,nil,YES,DY778CommentPresetType(),DY778CommentPresetPattern());
                    if (plan && [plan[@"extras"] isKindOfClass:NSArray.class] &&
                        (![plan[@"text"] isEqual:text] || [plan[@"extras"] count]>([extras isKindOfClass:NSArray.class] ? [extras count] : 0))) {
                        preparedContent=content; sourceText=[text copy]; sourceExtras=extras ?: @[];
                        nativeTransaction=@{@"sourceText":[text copy],@"sourceExtras":extras ?: @[]}.mutableCopy;
                        objc_setAssociatedObject(content,&DY778CommentPresetTransactionKey,nativeTransaction,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                        objc_setAssociatedObject(content,&DY778CommentRewritingKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                        @try {
                            ((void (*)(id,SEL,id))objc_msgSend)(content,@selector(setContent:),plan[@"text"]);
                            ((void (*)(id,SEL,id))objc_msgSend)(content,@selector(setExtraInfo:),plan[@"extras"]);
                            if (![DY778Read(content,@"content") isEqual:plan[@"text"]] ||
                                ![DY778Read(content,@"extraInfo") isEqual:plan[@"extras"]]) {
                                ((void (*)(id,SEL,id))objc_msgSend)(content,@selector(setContent:),sourceText);
                                ((void (*)(id,SEL,id))objc_msgSend)(content,@selector(setExtraInfo:),sourceExtras);
                                objc_setAssociatedObject(content,&DY778CommentPresetTransactionKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                                nativeTransaction=nil;
                                preparedContent=nil; sourceText=nil; sourceExtras=nil;
                            }
                        } @finally { objc_setAssociatedObject(content,&DY778CommentRewritingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
                    }
                }
            }
        } @catch (__unused NSException *exception) {
            if (preparedContent) @try {
                objc_setAssociatedObject(preparedContent,&DY778CommentRewritingKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                ((void (*)(id,SEL,id))objc_msgSend)(preparedContent,@selector(setContent:),sourceText);
                ((void (*)(id,SEL,id))objc_msgSend)(preparedContent,@selector(setExtraInfo:),nativeTransaction[@"sourceExtras"] ?: sourceExtras);
            } @catch (__unused NSException *restore) {}
            @finally { objc_setAssociatedObject(preparedContent,&DY778CommentRewritingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); objc_setAssociatedObject(preparedContent,&DY778CommentPresetTransactionKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
            preparedContent=nil;
        }
        id parameters=nil;
        @try { parameters=((id (*)(id,SEL,Class))original)(request,selector,requestClass); }
        @finally {

            if (preparedContent) {
                @try {
                    objc_setAssociatedObject(preparedContent,&DY778CommentRewritingKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    ((void (*)(id,SEL,id))objc_msgSend)(preparedContent,@selector(setContent:),sourceText);
                    ((void (*)(id,SEL,id))objc_msgSend)(preparedContent,@selector(setExtraInfo:),nativeTransaction[@"sourceExtras"] ?: sourceExtras);
                } @catch (__unused NSException *exception) {}
                @finally {
                    objc_setAssociatedObject(preparedContent,&DY778CommentRewritingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    objc_setAssociatedObject(preparedContent,&DY778CommentPresetTransactionKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
            }
        }
        NSString *mode=DY778String(@"comments.publishColor");
        if (![mode isEqual:@"symbols"] && ![mode isEqual:@"preset"]) return parameters;
        @try {
            id content=DY778Read(request,@"contentModel");
            DY778CommentLearnTopics(DY778Read(content,@"extraInfo"),0);
            if ([parameters isKindOfClass:NSDictionary.class]) DY778CommentLearnTopics(parameters[@"text_extra"],0);
            if ([mode isEqual:@"preset"] && !preparedContent && !usesNativeModel) {

                NSString *failure=nil;
                id result=DY778CommentPresetParametersWithError(parameters,DY778CommentPresetType(),DY778CommentPresetPattern(),NO,&failure);
                if (failure && ![failure isEqual:objc_getAssociatedObject(request,&DY778CommentPresetNoticeKey)]) DY778Toast(failure);
                objc_setAssociatedObject(request,&DY778CommentPresetNoticeKey,failure,OBJC_ASSOCIATION_COPY_NONATOMIC);
                return result;
            }
            return [mode isEqual:@"symbols"] ? DY778CommentSymbolParameters(parameters,[DY778Preferences() objectForKey:@"comments.colorSymbols"],NO) : parameters;
        } @catch (__unused NSException *exception) { return parameters; }
    });
    BOOL installed=DY778Hook(cls,selector,replacement,&original);
    if (!installed) imp_removeBlock(replacement);
    DY778RecordHook(@"评论发布 / 彩字",installed);
    return installed;
}

static NSArray *DY778CommentSafeReceivedExtras(NSString *text,NSArray *extras) {
    if (![text isKindOfClass:NSString.class] || ![extras isKindOfClass:NSArray.class]) return extras;
    NSMutableArray *output=nil;
    for (NSUInteger i=0;i<extras.count;i++) {
        id span=extras[i],safe=span;
        @try {
            if ([DY778Read(span,@"type") integerValue]==32) {
                id first=DY778Read(span,@"start"),last=DY778Read(span,@"end");
                long long start=[first longLongValue],end=[last longLongValue];
                BOOL valid=[first isKindOfClass:NSNumber.class] && [last isKindOfClass:NSNumber.class] &&
                    start>=0 && end>start && (unsigned long long)end<=text.length;
                NSRange range=valid ? NSMakeRange((NSUInteger)start,(NSUInteger)(end-start)) : NSMakeRange(0,0);
                if (valid) valid=NSEqualRanges(range,[text rangeOfComposedCharacterSequencesForRange:range]);
                if (!valid) safe=nil;
                else if (range.length<DY778CommentAIToken.length ||
                    ![[text substringWithRange:NSMakeRange(range.location,DY778CommentAIToken.length)] isEqual:DY778CommentAIToken]) {

                    safe=[span respondsToSelector:@selector(copyWithZone:)] ? [span copy] : nil;
                    if (safe==span || ![safe respondsToSelector:NSSelectorFromString(@"setType:")]) safe=nil;
                    else [safe setValue:@31 forKey:@"type"];
                }
            }
        } @catch (__unused NSException *exception) { safe=nil; }
        if (safe!=span && !output) output=[[extras subarrayWithRange:NSMakeRange(0,i)] mutableCopy];
        if (output && safe) [output addObject:safe];
    }
    return output ? [output copy] : extras;
}
static BOOL DY778InstallCommentAISafety(void) {
    Class cls=NSClassFromString(@"AWECommentModel"); SEL selector=NSSelectorFromString(@"textExtras");
    Method method=class_getInstanceMethod(cls,selector);
    if (!method) return NO;
    NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.numberOfArguments!=2 || signature.methodReturnType[0]!='@') return NO;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^id(id model) {
        id extras=((id (*)(id,SEL))original)(model,selector);
        @try { return DY778CommentSafeReceivedExtras(DY778Read(model,@"content"),extras); }
        @catch (__unused NSException *exception) { return extras; }
    });
    BOOL installed=DY778Hook(cls,selector,replacement,&original);
    if (!installed) imp_removeBlock(replacement);
    DY778RecordHook(@"评论模型 / AI文本保护",installed);
    return installed;
}

void DY778InstallCommentColor(void) {

    static BOOL modelInstalled;
    static BOOL requestInstalled;
    static BOOL safetyInstalled;
    static dispatch_once_t observe;
    dispatch_once(&observe,^{
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            for (NSString *name in note.userInfo[NSLoadedClasses])
                if ([name isEqual:@"AWECommentInputContentModel"] || [name isEqual:@"AWESendCommentRequestModel"] || [name isEqual:@"AWECommentModel"])
                    { dispatch_async(dispatch_get_main_queue(),^{ DY778InstallCommentColor(); }); break; }
        }];
    });
    if (!safetyInstalled) safetyInstalled=DY778InstallCommentAISafety();
    if (!modelInstalled) modelInstalled=DY778InstallCommentModelColor();
    if (!requestInstalled) requestInstalled=DY778InstallCommentRequestColor();
}
