// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778RedEnvelopeModel.h"
#import "DY778RedEnvelopePolicy.h"
#include <math.h>
id DY778REModelValue(id object, NSString *key) {
    if (!object || object==NSNull.null || !key.length) return nil;
    @try {

        id value=[object valueForKey:key]; return value==NSNull.null ? nil : value;
    } @catch (__unused NSException *error) { return nil; }
}
NSNumber *DY778REModelFlag(id object, NSString *key) {
    id value=DY778REModelValue(object,key);
    return [value isKindOfClass:NSNumber.class] ? value : nil;
}
static NSString *DY778REModelIdentifier(id value) {
    NSString *s=[value isKindOfClass:NSString.class] ? value : [value isKindOfClass:NSNumber.class] ? [value stringValue] : nil;
    return DY778REValidID(s.UTF8String) ? s : nil;
}
NSString *DY778REModelID(id model) {
    NSString *text=DY778REModelIdentifier(DY778REModelValue(model,@"boxIdStr"));
    NSString *number=DY778REModelIdentifier(DY778REModelValue(model,@"boxId"));
    if (text && number && ![text isEqualToString:number]) return nil;
    return text ?: number;
}
NSArray *DY778REListModels(id response) {
    @try {
        id values=[response isKindOfClass:NSArray.class] ? response : DY778REModelValue(response,@"dataArray");
        if (![values isKindOfClass:NSArray.class] || [values count]>DY778RE_CAPACITY) return nil;
        NSMutableArray *models=[NSMutableArray array];
        for (id model in values) if (DY778REModelID(model)) [models addObject:model];
        if ([values count] && !models.count) return nil;
        return [NSArray arrayWithArray:models];
    } @catch (__unused NSException *error) { return nil; }
}
static BOOL DY778RETimeInteger(id value, long long *result) {
    @try {
        if (![value isKindOfClass:NSNumber.class] || [value isKindOfClass:[@(YES) class]] ||
            strcmp([value objCType],@encode(BOOL))==0) return NO;
        double number=[value doubleValue];

        if (!isfinite(number) || number<0 || number>9007199254740991.0 || trunc(number)!=number) return NO;
        *result=[value longLongValue];
        if (*result<0 || (double)*result!=number) return NO;

        if ([value isKindOfClass:NSDecimalNumber.class]) {
            NSDecimal exact=[value decimalValue];
            NSDecimal integer=[[NSDecimalNumber decimalNumberWithString:
                [NSString stringWithFormat:@"%lld",*result]] decimalValue];
            if (NSDecimalCompare(&exact,&integer)!=NSOrderedSame) return NO;
        }
        return YES;
    } @catch (__unused NSException *error) { return NO; }
}
double DY778REListRemaining(id model, NSNumber *serverNowMilliseconds) {
    long long sent=0, delay=0, now=0;
    id clock=serverNowMilliseconds ?: DY778REModelValue(model,@"serverTimeStamp");
    if (!DY778RETimeInteger(DY778REModelValue(model,@"sendTime"),&sent) || sent==0 ||
        !DY778RETimeInteger(DY778REModelValue(model,@"delayTime"),&delay) || delay==0 ||
        !DY778RETimeInteger(clock,&now) || now==0) return NAN;

    if (sent-now>60000) return NAN;
    long long remaining=delay-(now-sent)/1000;
    if (remaining>86400) return NAN;
    return remaining>0 ? (double)remaining : 0;
}
NSDictionary *DY778REMergeModels(NSArray *models) {
    NSMutableDictionary *result=[NSMutableDictionary dictionary];
    if (![models isKindOfClass:NSArray.class] || models.count>DY778RE_CAPACITY*2+4) return result;
    NSMutableArray *order=[NSMutableArray array];
    for (id model in models) {
        NSString *box=DY778REModelID(model); if (!box) continue;
        [order removeObject:box]; [order addObject:box];
        [result setObject:model forKey:box];
        if (order.count>DY778RE_CAPACITY) { [result removeObjectForKey:order.firstObject]; [order removeObjectAtIndex:0]; }
    }
    return result;
}

static NSString *DY778REModelString(id value) {
    if ([value isKindOfClass:NSString.class]) return value;
    if ([value isKindOfClass:NSNumber.class]) return [value stringValue];
    return @"";
}
static NSString *DY778REModelText(id value) {
    if ([value isKindOfClass:NSAttributedString.class]) value=[value string];
    return [[DY778REModelString(value) componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
}
static void DY778RECollectConditionText(id value, NSMutableArray *texts, NSUInteger depth, NSUInteger *budget) {
    if (!value || !*budget || depth>7) return; --*budget;
    if ([value isKindOfClass:NSDictionary.class]) {
        if ([value count]>*budget) return;
        for (id key in value) {
            if (![key isKindOfClass:NSString.class]) continue;
            id item=[value objectForKey:key];
            if ([item isKindOfClass:NSArray.class] || [item isKindOfClass:NSDictionary.class]) {
                DY778RECollectConditionText(item,texts,depth+1,budget); continue;
            }
            NSString *field=[[[key lowercaseString] stringByReplacingOccurrencesOfString:@"_" withString:@""] stringByReplacingOccurrencesOfString:@"-" withString:@""];
            if (![field containsString:@"condition"] && ![field containsString:@"require"] &&
                ![@[@"text",@"desc",@"description",@"tips",@"label",@"title",@"content",@"subtitle",@"beforeunpackdesc",@"accessibilitylabel",@"arialabel",@"alt"] containsObject:field]) continue;
            NSString *text=DY778REModelText(item);
            if (text.length<=512 && DY778RELooksLikeCondition(text.UTF8String) && ![texts containsObject:text]) [texts addObject:text];
        }
    } else if ([value isKindOfClass:NSArray.class] && [value count]<=64) {
        for (id child in value) DY778RECollectConditionText(child,texts,depth+1,budget);
    }
}
NSString *DY778REModelConditionText(id model) {
    NSMutableArray *texts=[NSMutableArray array];
    for (id object in @[model ?: NSNull.null, DY778REModelValue(model,@"info") ?: NSNull.null,
                        DY778REModelValue(model,@"meta") ?: NSNull.null]) {

        for (NSString *key in @[@"title",@"text",@"titleDesc",@"beforeUnpackDesc"]) {
            NSString *text=DY778REModelText(DY778REModelValue(object,key));
            if (DY778RELooksLikeCondition(text.UTF8String) && ![texts containsObject:text]) [texts addObject:text];
        }
    }
    id descriptions=DY778REModelValue(model,@"descriptionListArray");
    if ([descriptions isKindOfClass:NSArray.class] && [descriptions count]<=64) for (id item in descriptions) {
        NSString *text=DY778REModelText([item isKindOfClass:NSString.class] ? item : DY778REModelValue(item,@"text"));
        if (DY778RELooksLikeCondition(text.UTF8String) && ![texts containsObject:text]) [texts addObject:text];
    }
    id extra=DY778REModelValue(model,@"bizExtra");
    if ([extra isKindOfClass:NSString.class] && [extra length]<=65536) {
        extra=[NSJSONSerialization JSONObjectWithData:[extra dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    }
    NSUInteger budget=512; DY778RECollectConditionText(extra,texts,0,&budget);

    if ([model isKindOfClass:NSDictionary.class]) {
        budget=512; DY778RECollectConditionText(model,texts,0,&budget);
    }
    if (texts.count) {
        BOOL pricesOnly=YES;
        for (NSString *text in texts) if (!DY778REOnePrice(text.UTF8String)) { pricesOnly=NO; break; }
        if (pricesOnly) return @"需1钻";
    }
    return texts.count ? [texts componentsJoinedByString:@"；"] : nil;
}
DY778REProof DY778REModelProof(id model) {
    DY778REProof p={0}; id info=DY778REModelValue(model,@"info");
    for (NSString *key in @[@"isSurpriseGift",@"isCaijingVoucher"]) {
        NSNumber *flag=DY778REModelFlag(info,key); BOOL known=flag!=nil, special=flag.boolValue;
        if (!known && !p.veto) p.veto=DY778REReasonUnknown;
        if (special) p.veto=DY778REReasonNonOrdinary;
    }
    if (DY778REModelValue(info,@"giftGuide") || DY778REModelString(DY778REModelValue(info,@"giftName")).length ||
        DY778REModelString(DY778REModelValue(info,@"voucherName")).length) p.veto=DY778REReasonNonOrdinary;

    NSNumber *condition=DY778REModelFlag(model,@"rushCondition");
    p=DY778REMergeProof(p,DY778REReadText(DY778REModelText(DY778REModelValue(model,@"title")).UTF8String,false));
    p=DY778REMergeProof(p,DY778REReadText(DY778REModelText(DY778REModelValue(info,@"text")).UTF8String,false));
    id meta=DY778REModelValue(model,@"meta");
    for (NSString *key in @[@"titleDesc",@"beforeUnpackDesc"])
        p=DY778REMergeProof(p,DY778REReadText(DY778REModelText(DY778REModelValue(meta,key)).UTF8String,false));
    p=DY778REMergeProof(p,DY778REReadText(DY778REModelConditionText(model).UTF8String,true));
    id descriptions=DY778REModelValue(model,@"descriptionListArray");
    if (![descriptions isKindOfClass:NSArray.class] || [descriptions count]>64) {
        if (!p.veto) p.veto=DY778REReasonUnknown; return p;
    }
    for (id d in descriptions) {
        NSString *text=DY778REModelText([d isKindOfClass:NSString.class] ? d : DY778REModelValue(d,@"text"));
        if (!text.length) { if (!p.veto) p.veto=DY778REReasonUnknown; continue; }
        p=DY778REMergeProof(p,DY778REReadText(text.UTF8String,true));
    }
    if ((!condition || condition.doubleValue!=0) && !p.veto) {
        p.veto=DY778REReasonUnknown;
        p.opaqueRequirement=condition && condition.doubleValue>0;
    }
    if (condition && condition.doubleValue==0 && p.veto==DY778REReasonNone)
        p.unconditionalExplicit=true;
    return p;
}

static NSDictionary *DY778REReadConsumedFee(id result, NSString *box) {
    NSNumber *hasBonus=DY778REModelFlag(result,@"hasBonus");
    id bonus=DY778REModelValue(result,@"bonus");
    NSString *bonusBox=DY778REModelIdentifier(DY778REModelValue(bonus,@"boxIdStr"));
    NSNumber *hasGift=DY778REModelFlag(bonus,@"hasConsumedGift");
    id gift=DY778REModelValue(bonus,@"consumedGift");
    NSNumber *diamondCount=DY778REModelFlag(gift,@"diamondCount");
    NSNumber *count=DY778REModelFlag(gift,@"count");
    NSNumber *giftID=DY778REModelFlag(gift,@"id_p");
    NSString *name=DY778REModelString(DY778REModelValue(gift,@"name"));

    if (!hasBonus.boolValue || ![bonusBox isEqual:box] || !hasGift.boolValue ||
        !diamondCount || diamondCount.longLongValue!=1 || !count || count.longLongValue!=1 ||
        !giftID || giftID.longLongValue<=0 || !name.length || name.length>128) return nil;
    return @{@"consumedDiamondCount":@1,@"consumedGiftCount":@1,
             @"consumedGiftId":giftID,@"consumedGiftName":name};
}
NSDictionary *DY778REReadResult(id result) {
    NSString *box=DY778REModelID(result);
    NSNumber *success=DY778REModelFlag(result,@"succeed");
    if (!box || !success) return nil;
    NSMutableDictionary *receipt=[NSMutableDictionary dictionaryWithDictionary:@{@"box":box,@"succeed":@(success.boolValue)}];
    NSDictionary *cost=DY778REReadConsumedFee(result,box);
    if (cost) [receipt addEntriesFromDictionary:cost];
    for (NSString *key in @[@"diamondCount",@"giftId",@"cashCount"]) {
        NSNumber *value=DY778REModelFlag(result,key);
        if (success.boolValue && value.longLongValue>0) [receipt setObject:value forKey:key];
    }
    for (NSString *key in @[@"giftName",@"text"]) {
        NSString *value=DY778REModelString(DY778REModelValue(result,key));
        if (value.length && value.length<=512) [receipt setObject:value forKey:key];
    }
    return receipt;
}

static NSInteger DY778RERecordRank(NSString *status) {
    NSArray *states=@[@"waiting",@"skipped",@"condition",@"submitted",@"pageWaiting",@"ended",@"missed",@"result",@"won"];
    NSUInteger index=[states indexOfObject:status ?: @""]; return index==NSNotFound ? -1 : (NSInteger)index;
}
NSDictionary *DY778REMergeRecord(NSDictionary *previous, NSDictionary *candidate, NSTimeInterval now) {
    if (![candidate isKindOfClass:NSDictionary.class] || !isfinite(now) || now<=0) return nil;
    for (NSString *key in @[@"account",@"room",@"box"]) {
        id value=[candidate objectForKey:key];
        if (![value isKindOfClass:NSString.class] || !DY778REValidID([value UTF8String])) return nil;
        if (previous && ![[previous objectForKey:key] isEqual:value]) return nil;
    }
    NSInteger rank=DY778RERecordRank([candidate objectForKey:@"status"]);
    if (rank<0) return nil;
    NSMutableDictionary *next=previous ? [previous mutableCopy] : [NSMutableDictionary dictionary];
    BOOL advance=rank>=DY778RERecordRank([previous objectForKey:@"status"]);
    for (NSString *key in @[@"account",@"room",@"box",@"title",@"roomTitle",@"condition",@"status",@"statusText",@"text",@"giftName"]) {
        if (!advance && [@[@"status",@"statusText",@"text",@"giftName"] containsObject:key]) continue;
        id value=[candidate objectForKey:key];
        if ([value isKindOfClass:NSString.class] && [value length] && [value length]<=1024) [next setObject:value forKey:key];
    }
    if (advance) for (NSString *key in @[@"succeed",@"diamondCount",@"giftId",@"cashCount",@"reason"]) {
        id value=[candidate objectForKey:key];
        if ([value isKindOfClass:NSNumber.class] && isfinite([value doubleValue])) [next setObject:value forKey:key];
    }
    NSNumber *spent=[candidate objectForKey:@"consumedDiamondCount"];
    NSNumber *giftCount=[candidate objectForKey:@"consumedGiftCount"];
    NSNumber *consumedGiftID=[candidate objectForKey:@"consumedGiftId"];
    NSString *consumedGiftName=[candidate objectForKey:@"consumedGiftName"];
    if ([spent isKindOfClass:NSNumber.class] && spent.longLongValue==1 &&
        [giftCount isKindOfClass:NSNumber.class] && giftCount.longLongValue==1 &&
        [consumedGiftID isKindOfClass:NSNumber.class] && consumedGiftID.longLongValue>0 &&
        [consumedGiftName isKindOfClass:NSString.class] && consumedGiftName.length>0 && consumedGiftName.length<=128) {
        [next setObject:@1 forKey:@"consumedDiamondCount"];
        [next setObject:@1 forKey:@"consumedGiftCount"];
        [next setObject:consumedGiftID forKey:@"consumedGiftId"];
        [next setObject:consumedGiftName forKey:@"consumedGiftName"];
    }
    if (previous && [next isEqualToDictionary:previous]) return previous;
    if (![next objectForKey:@"created"]) {
        NSNumber *created=[candidate objectForKey:@"created"];
        [next setObject:([created isKindOfClass:NSNumber.class] && isfinite(created.doubleValue) && created.doubleValue>0 && created.doubleValue<=now ? created : @(now)) forKey:@"created"];
    }
    [next setObject:@(now) forKey:@"updated"]; return next;
}
NSArray *DY778RERecentRecords(id records, NSTimeInterval now) {
    if (![records isKindOfClass:NSArray.class] || [records count]>1000 || !isfinite(now)) return @[];
    NSMutableArray *valid=[NSMutableArray array]; NSMutableSet *seen=[NSMutableSet set];
    for (id item in records) {
        if (![item isKindOfClass:NSDictionary.class]) continue;
        NSNumber *time=[item objectForKey:@"updated"];
        if (![time isKindOfClass:NSNumber.class] || !isfinite(time.doubleValue) || time.doubleValue<now-30*86400 || time.doubleValue>now+60) continue;
        NSDictionary *clean=DY778REMergeRecord(nil,item,time.doubleValue); if (!clean) continue;
        NSString *key=[NSString stringWithFormat:@"%@/%@/%@",[clean objectForKey:@"account"],[clean objectForKey:@"room"],[clean objectForKey:@"box"]];
        if ([seen containsObject:key]) continue; [seen addObject:key]; [valid addObject:clean];
    }

    for (NSUInteger i=1;i<valid.count;i++) {
        NSUInteger j=i;
        while (j && [[[valid objectAtIndex:j] objectForKey:@"updated"] doubleValue] > [[[valid objectAtIndex:j-1] objectForKey:@"updated"] doubleValue]) {
            [valid exchangeObjectAtIndex:j withObjectAtIndex:j-1]; --j;
        }
    }
    if (valid.count>200) [valid removeObjectsInRange:NSMakeRange(200,valid.count-200)]; return valid;
}
