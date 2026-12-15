// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778RedEnvelopeUIModel.h"
#import "DY778RedEnvelopeModel.h"

NSString *DY778REUIIdentifier(id value) {
    if ([value isKindOfClass:NSNumber.class]) {
        const char *type=[value objCType];
        if (!type || strcmp(type,@encode(BOOL))==0 || [value isEqual:@(YES)] || [value isEqual:@(NO)]) return nil;
        if (*type=='f' || *type=='d') {
            double number=[value doubleValue];
            if (!isfinite(number) || number<1 || number>=9007199254740992.0 || trunc(number)!=number) return nil;
        }
        value=[value stringValue];
    }
    if (![value isKindOfClass:NSString.class] || !DY778REValidID([value UTF8String])) return nil;

    for (NSUInteger i=0;i<[value length];i++) { unichar c=[value characterAtIndex:i]; if (c<'0'||c>'9') return nil; }
    return value;
}
static BOOL DY778RECollectIDs(id value, NSString *room, NSMutableSet *ids, NSUInteger depth, NSUInteger *budget) {
    if (!value || value==NSNull.null) return YES;
    if (!*budget || depth>9) return NO;
    --*budget;
    if ([value isKindOfClass:NSDictionary.class]) {
        if ([value count]>*budget) return NO;
        for (id rawKey in value) {
            if (![rawKey isKindOfClass:NSString.class]) continue;
            NSString *key=[[[rawKey lowercaseString] stringByReplacingOccurrencesOfString:@"_" withString:@""] stringByReplacingOccurrencesOfString:@"-" withString:@""];
            id child=[value objectForKey:rawKey];
            BOOL box=[@[@"boxid",@"boxidstr",@"luckyboxid",@"redenvelopeid",@"databoxid",@"databoxidstr"] containsObject:key];
            BOOL roomKey=[@[@"roomid",@"roomidstr",@"dataroomid"] containsObject:key];
            if (box || roomKey) {
                if (child==NSNull.null || [child isEqual:@0] || [child isEqual:@"0"] || [child isEqual:@""]) continue;
                NSString *identifier=DY778REUIIdentifier(child);
                if (!identifier) return NO;
                if (roomKey && room.length && ![identifier isEqual:room]) return NO;
                if (box) [ids addObject:identifier];
            } else if ([child isKindOfClass:NSDictionary.class] || [child isKindOfClass:NSArray.class]) {
                if (!DY778RECollectIDs(child,room,ids,depth+1,budget)) return NO;
            } else if ([child isKindOfClass:NSString.class] &&
                       [@[@"data",@"params",@"initialdata",@"item",@"box",@"extra"] containsObject:key] &&
                       ([child hasPrefix:@"{"] || [child hasPrefix:@"["])) {
                if ([child length]>65536) return NO;
                id decoded=[NSJSONSerialization JSONObjectWithData:[child dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
                if (!decoded || !DY778RECollectIDs(decoded,room,ids,depth+1,budget)) return NO;
            }
        }
    } else if ([value isKindOfClass:NSArray.class]) {
        if ([value count]>*budget) return NO;
        for (id item in value) if (!DY778RECollectIDs(item,room,ids,depth+1,budget)) return NO;
    }
    return YES;
}
NSSet<NSString *> *DY778REPayloadBoxIDs(id payload, NSString *roomID) {
    @try {
        NSMutableSet *ids=[NSMutableSet set]; NSUInteger budget=2048;
        return DY778RECollectIDs(payload,roomID,ids,0,&budget) ? [NSSet setWithSet:ids] : nil;
    } @catch (__unused NSException *e) { return nil; }
}
static NSString *DY778REPageField(id key) {
    return [key isKindOfClass:NSString.class] ?
        [[[key lowercaseString] stringByReplacingOccurrencesOfString:@"_" withString:@""] stringByReplacingOccurrencesOfString:@"-" withString:@""] : @"";
}
static BOOL DY778REPageRecordID(NSDictionary *record, BOOL box, NSString **identifier) {
    NSString *exact=nil; NSMutableArray *rounded=[NSMutableArray array];
    NSArray *keys=box ? @[@"boxid",@"boxidstr",@"luckyboxid",@"redenvelopeid",@"databoxid",@"databoxidstr"] :
        @[@"roomid",@"roomidstr",@"dataroomid"];
    *identifier=nil;
    for (id key in record) {
        if (![keys containsObject:DY778REPageField(key)]) continue;
        id value=[record objectForKey:key];
        if (value==NSNull.null || [value isEqual:@0] || [value isEqual:@"0"] || [value isEqual:@""]) continue;
        NSString *candidate=nil;
        if ([value isKindOfClass:NSDecimalNumber.class]) candidate=DY778REUIIdentifier([value stringValue]);
        else if ([value isKindOfClass:NSNumber.class]) {
            const char *type=[value objCType];
            if (type && (*type=='f' || *type=='d')) {
                double number=[value doubleValue];
                if (!isfinite(number) || number<1 || trunc(number)!=number) return NO;
                if (number>=(*type=='f' ? 16777216.0 : 9007199254740992.0)) {
                    [rounded addObject:value]; continue;
                }
            }
            candidate=DY778REUIIdentifier(value);
        } else candidate=DY778REUIIdentifier(value);
        if (!candidate || (exact && ![candidate isEqual:exact])) return NO;
        exact=candidate;
    }

    for (NSNumber *number in rounded) {
        if (!exact) return NO;
        double expected=*[number objCType]=='f' ? (double)exact.floatValue : exact.doubleValue;
        if (!isfinite(expected) || expected!=number.doubleValue) return NO;
    }
    *identifier=exact; return YES;
}
static BOOL DY778RECollectPageIDs(id value, NSString *room, NSMutableSet *ids, NSUInteger depth, NSUInteger *budget, BOOL *hasBoxes, BOOL requireRootRoom) {
    *hasBoxes=NO;
    if (!value || value==NSNull.null) return YES;
    if (!*budget || depth>9) return NO;
    --*budget;
    if ([value isKindOfClass:NSDictionary.class]) {
        if ([value count]>*budget) return NO;
        NSString *box=nil;
        if (!DY778REPageRecordID(value,YES,&box)) return NO;
        if (box) { [ids addObject:box]; *hasBoxes=YES; }
        for (id key in value) {
            id child=[value objectForKey:key];
            if ([child isKindOfClass:NSString.class] &&
                [@[@"data",@"params",@"initialdata",@"item",@"box",@"extra"] containsObject:DY778REPageField(key)]) {
                NSString *encoded=[child stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                if ([encoded hasPrefix:@"{"] || [encoded hasPrefix:@"["]) {
                    if ([child length]>65536) return NO;
                    child=[NSJSONSerialization JSONObjectWithData:[encoded dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
                    if (!child) return NO;
                }
            }
            if (![child isKindOfClass:NSDictionary.class] && ![child isKindOfClass:NSArray.class]) continue;
            BOOL childHasBoxes=NO;
            if (!DY778RECollectPageIDs(child,room,ids,depth+1,budget,&childHasBoxes,requireRootRoom)) return NO;
            *hasBoxes|=childHasBoxes;
        }
        if ((requireRootRoom && depth==0) || *hasBoxes) {
            NSString *recordRoom=nil;
            if (!DY778REPageRecordID(value,NO,&recordRoom) || (recordRoom && ![recordRoom isEqual:room])) return NO;
        }
    } else if ([value isKindOfClass:NSArray.class]) {
        if ([value count]>*budget) return NO;
        for (id child in value) {
            BOOL childHasBoxes=NO;
            if (!DY778RECollectPageIDs(child,room,ids,depth+1,budget,&childHasBoxes,requireRootRoom)) return NO;
            *hasBoxes|=childHasBoxes;
        }
    }
    return YES;
}
static NSSet<NSString *> *DY778REStructuredBoxIDs(id payload, NSString *roomID, BOOL requireRootRoom) {
    if (!DY778REUIIdentifier(roomID)) return nil;
    @try {
        if ([payload isKindOfClass:NSString.class]) {
            if ([payload length]>65536) return nil;
            payload=[NSJSONSerialization JSONObjectWithData:[payload dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
            if (!payload) return nil;
        }
        NSMutableSet *ids=[NSMutableSet set]; NSUInteger budget=2048; BOOL hasBoxes=NO;
        return DY778RECollectPageIDs(payload,roomID,ids,0,&budget,&hasBoxes,requireRootRoom) ? [NSSet setWithSet:ids] : nil;
    } @catch (__unused NSException *e) { return nil; }
}
NSSet<NSString *> *DY778REPageBoxIDs(id payload, NSString *roomID) {
    return DY778REStructuredBoxIDs(payload,roomID,YES);
}
NSSet<NSString *> *DY778RENodeBoxIDs(id payload, NSString *roomID) {
    return DY778REStructuredBoxIDs(payload,roomID,NO);
}
static NSString *DY778REUIModelText(id value) {
    if ([value isKindOfClass:NSAttributedString.class]) value=[value string];
    if (![value isKindOfClass:NSString.class]) return @"";
    return [[value componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
}
NSString *DY778RELynxText(id ui) {
    id view=DY778REModelValue(ui,@"view");

    for (id renderer in @[DY778REModelValue(ui,@"renderer") ?: NSNull.null,
                           DY778REModelValue(view,@"textRenderer") ?: NSNull.null]) {

        for (NSString *key in @[@"attrStr",@"textStorage"]) {
            NSString *text=DY778REUIModelText(DY778REModelValue(renderer,key));
            if (text.length) return text;
        }
    }
    for (id object in @[ui ?: NSNull.null,view ?: NSNull.null]) {
        for (NSString *key in @[@"text",@"accessibilityText",@"lynxAccessibilityLabel",@"accessibilityLabel"]) {
            NSString *text=DY778REUIModelText(DY778REModelValue(object,key)); if (text.length) return text;
        }
    }
    return @"";
}
DY778REProof DY778REModernModelProof(id model) {
    DY778REProof proof={0};
    NSNumber *condition=DY778REModelFlag(model,@"rushCondition");

    BOOL hasRequirement=!condition || condition.doubleValue!=0;
    for (id object in @[model ?: NSNull.null,DY778REModelValue(model,@"meta") ?: NSNull.null,
                        DY778REModelValue(model,@"info") ?: NSNull.null]) {
        for (NSString *key in @[@"title",@"text",@"titleDesc",@"beforeUnpackDesc"])
            proof=DY778REMergeProof(proof,DY778REReadText(DY778REUIModelText(DY778REModelValue(object,key)).UTF8String,false));
    }

    id descriptions=DY778REModelValue(model,@"descriptionListArray");
    BOOL missingTicket=!descriptions && condition.doubleValue>0 && proof.requiresPrice &&
        (![model isKindOfClass:NSDictionary.class] || ![model objectForKey:@"descriptionListArray"]);
    if (![descriptions isKindOfClass:NSArray.class] || [descriptions count]>64) {
        if (!missingTicket) proof=DY778REMergeProof(proof,(DY778REProof){.veto=DY778REReasonUnknown});
    } else for (id item in descriptions) {
        NSString *text=DY778REUIModelText([item isKindOfClass:NSString.class] ? item : DY778REModelValue(item,@"text"));
        if (!text.length) { proof=DY778REMergeProof(proof,(DY778REProof){.veto=DY778REReasonUnknown}); continue; }

        BOOL gift=DY778REUIIdentifier(DY778REModelValue(item,@"giftId"))!=nil;
        DY778REProof description=DY778REReadText(text.UTF8String,!gift);
        if (gift) description.freeExplicit=description.unconditionalExplicit=false;
        proof=DY778REMergeProof(proof,description);
    }
    proof=DY778REMergeProof(proof,DY778REReadText(DY778REModelConditionText(model).UTF8String,true));
    if (!proof.veto && hasRequirement) {
        proof.veto=DY778REReasonUnknown;
        proof.opaqueRequirement=condition && condition.doubleValue>0;
    }
    if (!proof.veto) proof.unconditionalExplicit=true;
    return proof;
}
DY778REPageState DY778REReadPageState(NSString *text) {
    text=DY778REUIModelText(text);
    for (NSString *error in @[@"网络异常",@"网络错误",@"网络出错",@"网络不给力",@"网络连接失败",@"网络连接已断开",@"网络连接异常",@"网络请求失败",@"网络请求超时",@"请求超时",@"加载失败",@"加载出错"])
        if ([text containsString:error]) return DY778REPageError;
    BOOL missed=[text containsString:@"擦肩而过"] || [text containsString:@"未中奖"] || [text containsString:@"没有中奖"] ||
        [text containsString:@"未抢到"] || [text containsString:@"没有抢到"] || [text containsString:@"未能抢到"];
    BOOL won=[text containsString:@"已抢到"] || [text containsString:@"奖励已放入礼物背包"] || [text containsString:@"恭喜获得"] ||
        [text containsString:@"恭喜你获得"] || [text containsString:@"恭喜抢到"] || [text containsString:@"恭喜中奖"] || [text containsString:@"恭喜你中奖"];
    if (missed && won) return DY778REPageUnknown;
    if (won) return DY778REPageWon;
    if ([text containsString:@"已抢光"] || [text containsString:@"被抢光"]) return DY778REPageEmpty;
    if (missed) return DY778REPageMissed;
    BOOL untilClaim=NO; double countdown=DY778REPageCountdown(text,&untilClaim);
    if ([text containsString:@"等待开奖"] || (isfinite(countdown) && !untilClaim)) return DY778REPageWaiting;
    return DY778REPageUnknown;
}

BOOL DY778REPageStateIsDecisive(DY778REPageState state, NSUInteger claimTargets, BOOL submitted) {
    if (claimTargets) return NO;
    return state==DY778REPageWon || state==DY778REPageMissed || state==DY778REPageEmpty || (state==DY778REPageWaiting && submitted);
}

NSString *DY778REPageStatusText(DY778REPageState state) {
    switch (state) {
        case DY778REPageWon: return @"已中奖，请查看官方奖励详情";
        case DY778REPageMissed: return @"本次未中奖";
        case DY778REPageEmpty: return @"红包已抢光";
        case DY778REPageWaiting: return @"已抢 · 等待开奖";
        default: return nil;
    }
}

static void DY778REFindBoxConditions(id value, NSString *box, NSString *room, NSMutableArray *texts, NSUInteger depth, NSUInteger *budget) {
    if (!value || !*budget || depth>9) return;
    --*budget;
    if ([value isKindOfClass:NSDictionary.class]) {
        NSMutableDictionary *identity=[NSMutableDictionary dictionary];
        for (id key in value) {
            if (![key isKindOfClass:NSString.class]) continue;
            NSString *normalized=[[[key lowercaseString] stringByReplacingOccurrencesOfString:@"_" withString:@""] stringByReplacingOccurrencesOfString:@"-" withString:@""];
            if ([@[@"boxid",@"boxidstr",@"luckyboxid",@"redenvelopeid",@"databoxid",@"databoxidstr",@"roomid",@"roomidstr",@"dataroomid"] containsObject:normalized])
                [identity setObject:[value objectForKey:key] forKey:key];
        }
        NSSet *own=DY778REPageBoxIDs(identity,room);
        if (!own) return;
        if (own.count) {
            if (own.count==1 && [own containsObject:box]) {

                NSSet *nested=DY778REPageBoxIDs(value,room);
                if (nested.count==1 && [nested containsObject:box]) {
                    NSString *text=DY778REModelConditionText(value);
                    if (text.length && ![texts containsObject:text]) [texts addObject:text];
                }
            }
            return;
        }
        if ([value count]>*budget) return;
        for (id key in value) {
            id child=[value objectForKey:key];
            if ([key isKindOfClass:NSString.class] && [child isKindOfClass:NSString.class]) {
                NSString *field=[[[key lowercaseString] stringByReplacingOccurrencesOfString:@"_" withString:@""] stringByReplacingOccurrencesOfString:@"-" withString:@""];
                if ([@[@"data",@"params",@"initialdata",@"item",@"box",@"extra"] containsObject:field] &&
                    [child length]<=65536 && ([child hasPrefix:@"{"] || [child hasPrefix:@"["]))
                    child=[NSJSONSerialization JSONObjectWithData:[child dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
            }
            DY778REFindBoxConditions(child,box,room,texts,depth+1,budget);
        }
    } else if ([value isKindOfClass:NSArray.class] && [value count]<=*budget) {
        for (id child in value) DY778REFindBoxConditions(child,box,room,texts,depth+1,budget);
    }
}
NSString *DY778REPageConditionText(id payload, NSString *box, NSString *room) {
    if (!DY778REUIIdentifier(box) || !DY778REUIIdentifier(room)) return nil;
    @try {
        NSSet *pageIDs=DY778REPageBoxIDs(payload,room);
        if (![pageIDs containsObject:box]) return nil;
        NSMutableArray *texts=[NSMutableArray array]; NSUInteger budget=2048;
        DY778REFindBoxConditions(payload,box,room,texts,0,&budget);
        return budget && texts.count ? [texts componentsJoinedByString:@"；"] : nil;
    } @catch (__unused NSException *e) { return nil; }
}
double DY778REPageCountdown(NSString *text, BOOL *untilClaim) {
    if (untilClaim) *untilClaim=NO;
    text=DY778REUIModelText(text);
    NSRegularExpression *pattern=[NSRegularExpression regularExpressionWithPattern:@"(?<![0-9.分秒+-])(?:倒计时)?(?:([0-9]{1,3})分)?([0-9]{1,3})秒后(?:随机)?(可抢|开奖)" options:0 error:NULL];
    NSArray *matches=[pattern matchesInString:text options:0 range:NSMakeRange(0,text.length)];
    double seconds=NAN; BOOL claim=NO;
    for (NSTextCheckingResult *match in matches) {
        NSRange minute=[match rangeAtIndex:1];
        double remainder=[[text substringWithRange:[match rangeAtIndex:2]] doubleValue];
        if (minute.location!=NSNotFound && remainder>=60) return NAN;
        double value=(minute.location==NSNotFound ? 0 : [[text substringWithRange:minute] doubleValue]*60)+remainder;
        BOOL kind=[[text substringWithRange:[match rangeAtIndex:3]] isEqual:@"可抢"];
        if (isfinite(seconds) && (value!=seconds || kind!=claim)) return NAN;
        seconds=value; claim=kind;
    }
    if (untilClaim) *untilClaim=claim;
    return seconds;
}

id DY778RELynxClaimReceiver(id hit, NSString *event, NSArray *listeners, NSArray *cardNodes) {
    if (!hit || ![@[@"tap",@"click"] containsObject:event ?: @""] || !listeners.count || listeners.count>64 ||
        !cardNodes.count || cardNodes.count>1200) return nil;
    NSHashTable *scope=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    NSHashTable *claims=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (id node in cardNodes) [scope addObject:node];
    for (id node in listeners) { if (![scope containsObject:node]) return nil; [claims addObject:node]; }
    for (NSUInteger depth=0; hit && depth<32; depth++,hit=DY778REModelValue(hit,@"parent")) {
        if (![scope containsObject:hit] || [seen containsObject:hit]) return nil;
        [seen addObject:hit];
        id events=DY778REModelValue(hit,@"eventSet");
        if (events && ![events isKindOfClass:NSDictionary.class]) return nil;
        if ([events objectForKey:event]) return [claims containsObject:hit] ? hit : nil;
    }
    return nil;
}

NSString *DY778RECostNotice(const DY778REEntry *entry, NSDictionary *receipt, BOOL *verified) {
    if (verified) *verified=NO;
    if (!entry || !entry->claims || !entry->eventSent) return nil;
    NSString *gift=[receipt objectForKey:@"consumedGiftName"];
    if ([[receipt objectForKey:@"box"] isEqual:[NSString stringWithUTF8String:entry->box]] &&
        [[receipt objectForKey:@"consumedDiamondCount"] longLongValue]==1 &&
        [[receipt objectForKey:@"consumedGiftCount"] longLongValue]==1 &&
        [[receipt objectForKey:@"consumedGiftId"] longLongValue]>0 &&
        [gift isKindOfClass:NSString.class] && gift.length) {
        if (verified) *verified=YES;
        return [NSString stringWithFormat:@"红包参与成功 · 已花费 1 钻石（%@ × 1）",gift];
    }
    return entry->submittedOneDiamond && entry->participationConfirmed ? @"红包参与成功 · 本次需 1 钻石，扣费待确认" : nil;
}

NSString *DY778REProgressText(NSUInteger grabbed, NSUInteger total, NSUInteger conditional) {
    total=MIN(total,DY778RE_CAPACITY); grabbed=MIN(grabbed,total); conditional=MIN(conditional,total-grabbed);
    if (!total) return @"等待新红包";
    NSString *text=[NSString stringWithFormat:@"已抢 %lu/%lu 个红包",(unsigned long)grabbed,(unsigned long)total];
    return conditional ? [text stringByAppendingFormat:@" · %lu 个需条件已跳过",(unsigned long)conditional] : text;
}

NSString *DY778REManualClaimBox(id target, NSString *event, NSSet<NSString *> *knownIDs) {
    if (![@[@"tap",@"click"] containsObject:event ?: @""] || !knownIDs.count) return nil;
    NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    NSString *box=nil; BOOL listenerFound=NO;
    for (NSUInteger depth=0; target && depth<32; depth++,target=DY778REModelValue(target,@"parent")) {
        if ([seen containsObject:target]) return nil; [seen addObject:target];
        id events=DY778REModelValue(target,@"eventSet");
        if (!listenerFound && [events isKindOfClass:NSDictionary.class] && [events objectForKey:event]) {
            if (!DY778REClaimLabel(DY778RELynxText(target).UTF8String)) return nil;
            listenerFound=YES;
        }
        NSString *identifier=DY778REUIIdentifier(DY778REModelValue(target,@"idSelector"));
        if (identifier && [knownIDs containsObject:identifier]) {
            if (box && ![box isEqual:identifier]) return nil;
            box=identifier;
        }
    }
    return listenerFound ? box : nil;
}

BOOL DY778REConfirmParticipation(DY778REEntry *entry, DY778REPageState state, NSUInteger claimTargets, double now) {
    if (!entry || entry->participationConfirmed) return NO;
    if (!entry->eventSent || !entry->claims || claimTargets || !isfinite(now) || now<0 ||
        (state!=DY778REPageWaiting && state!=DY778REPageWon && state!=DY778REPageMissed)) {
        entry->waitingEvidenceSet=false; return NO;
    }
    if (state==DY778REPageWaiting) {
        if (!entry->waitingEvidenceSet || now<entry->waitingEvidenceAt || now-entry->waitingEvidenceAt>2.5) {
            entry->waitingEvidenceSet=true; entry->waitingEvidenceAt=now; return NO;
        }
        if (now-entry->waitingEvidenceAt<.4) return NO;
    }
    entry->participationConfirmed=true; entry->waitingEvidenceSet=false; return YES;
}
