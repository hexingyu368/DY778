// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveAnalysisGifts.h"
#import "DY778LiveAnalysisModel.h"
#include <limits.h>

static const NSUInteger LAGiftGroupLimit=8192, LAGiftUserLimit=2000, LAGiftKindLimit=256;
static uint64_t LAGiftNumber(NSString *value) { return value.length ? strtoull(value.UTF8String,NULL,10) : 0; }
static NSString *LAGiftInteger(NSDictionary *fields,NSUInteger field) {
    return [fields[@(field)] count]==1 ? DY778LAProtoInteger(fields,field) : nil;
}
static NSString *LAGiftText(NSDictionary *fields,NSUInteger field,NSUInteger limit) {
    NSString *text=[fields[@(field)] count]==1 ? DY778LAProtoText(fields,field) : @"";
    return text.length<=limit ? text : @"";
}
static NSDictionary *LAGiftCatalog(NSString *giftID) {

    static NSDictionary *catalog;
    @synchronized (DY778LAGiftLedger.class) {
        if (!catalog) catalog=@{
            @"463":@[@"小心心",@"1"], @"2001":@[@"玫瑰",@"1"], @"6937":@[@"点亮粉丝团",@"1"],
            @"3992":@[@"人气票",@"1"], @"685":@[@"粉丝团灯牌",@"1"], @"2002":@[@"一杯大啤酒",@"2"],
            @"165":@[@"棒棒糖",@"9"], @"11884":@[@"星光闪耀",@"9"], @"6938":@[@"点亮粉丝团",@"9"],
            @"2110":@[@"一顶桂冠",@"10"], @"168":@[@"撩一下",@"19"], @"3200":@[@"爱的纸鹤",@"99"],
            @"21155":@[@"鼓力全开",@"99"], @"6939":@[@"点亮粉丝团",@"99"], @"21063":@[@"大圣兔兔",@"299"],
            @"3773":@[@"热气球",@"520"], @"4353":@[@"跑车",@"1200"], @"15738":@[@"豪华跑车",@"1200"],
            @"14206":@[@"穹顶之巅",@"30000"]};
    }
    NSArray *entry=catalog[giftID];
    return entry ? @{@"name":entry[0],@"unit":entry[1]} : nil;
}
static NSComparisonResult LAGiftDescending(NSString *a,NSString *b) {
    uint64_t first=LAGiftNumber(a),second=LAGiftNumber(b);
    return first>second ? NSOrderedAscending : first<second ? NSOrderedDescending : NSOrderedSame;
}
static NSArray *LAGiftSorted(NSDictionary *gifts) {
    return [(gifts ?: @{}).allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
        NSComparisonResult order=LAGiftDescending(a[@"total"],b[@"total"]);
        if (order==NSOrderedSame) order=LAGiftDescending(a[@"count"],b[@"count"]);
        return order==NSOrderedSame ? [a[@"giftID"] compare:b[@"giftID"] options:NSNumericSearch] : order;
    }];
}

@interface DY778LAGiftLedger ()
@property(nonatomic,copy) NSString *room;
@property(nonatomic,strong) NSDate *startedAt, *updated;
@property(nonatomic) BOOL incomplete;
@property(nonatomic,strong) NSMutableDictionary *users, *groups;
@property(nonatomic,copy) NSArray *cachedRows,*cachedSenders;
@end
@implementation DY778LAGiftLedger
- (instancetype)initWithRoom:(NSString *)room {
    if ((self=[super init])) {
        _room=DY778LAIdentifier(room); _startedAt=NSDate.date;
        _users=[NSMutableDictionary new]; _groups=[NSMutableDictionary new];
    }
    return self;
}
- (void)markGap { self.incomplete=YES; }
- (BOOL)consumePayload:(NSData *)payload {
    NSDictionary *fields=DY778LAProto(DY778LAInflate(payload));
    if (!self.room.length || [fields[@1] count]!=1 || [fields[@7] count]!=1) return NO;
    for (NSNumber *field in @[@2,@5,@7,@8,@11,@15]) if ([fields[field] count]>1) { [self markGap]; return NO; }
    NSDictionary *common=DY778LAProto(DY778LAProtoBytes(fields,1));
    NSString *numericRoom=DY778LAIdentifier(LAGiftInteger(common,3)), *stringRoom=DY778LAIdentifier(LAGiftText(common,27,20));
    if ((numericRoom && stringRoom && ![numericRoom isEqual:stringRoom]) || ![(numericRoom ?: stringRoom) isEqual:self.room]) return NO;
    NSDictionary *userFields=DY778LAProto(DY778LAProtoBytes(fields,7));
    for (NSNumber *field in @[@1,@1028,@71,@46]) if ([userFields[field] count]>1) { [self markGap]; return NO; }
    NSDictionary *person=DY778LAProtoUser(DY778LAProtoBytes(fields,7));
    NSString *uid=person[@"uid"];
    if (!uid.length) return NO;
    NSString *giftID=DY778LAIdentifier(LAGiftInteger(fields,2));
    NSDictionary *gift=DY778LAProto(DY778LAProtoBytes(fields,15));
    if (fields[@15] && !gift) { [self markGap]; return NO; }
    NSString *nestedID=DY778LAIdentifier(LAGiftInteger(gift,5));
    if (giftID && nestedID && ![giftID isEqual:nestedID]) return NO;
    giftID=nestedID ?: giftID;
    if (!giftID) return NO;
    NSDictionary *catalog=LAGiftCatalog(giftID);
    NSString *unit=gift[@12] ? LAGiftInteger(gift,12) : catalog[@"unit"];
    if (!unit.length || LAGiftNumber(unit)>INT32_MAX) { [self markGap]; return NO; }
    NSString *repeat=fields[@5] ? LAGiftInteger(fields,5) : @"1";
    uint64_t count=LAGiftNumber(repeat);
    if (!repeat.length || !count || count>LLONG_MAX) { [self markGap]; return NO; }
    NSString *groupID=DY778LAIdentifier(LAGiftInteger(fields,11));
    NSString *messageID=DY778LAIdentifier(LAGiftInteger(common,2));
    if (!groupID && !messageID) { [self markGap]; return NO; }

    if (!groupID && count>1) { [self markGap]; return NO; }
    NSDictionary *recipient=DY778LAProtoUser(DY778LAProtoBytes(fields,8));
    NSString *recipientUID=recipient[@"uid"] ?: @"";
    if (fields[@8] && !recipientUID.length) { [self markGap]; return NO; }

    NSMutableSet *recipients=[NSMutableSet new];
    for (id raw in DY778LAArray(fields[@32])) {
        NSString *value=[raw isKindOfClass:NSData.class] ? [[NSString alloc] initWithData:raw encoding:NSUTF8StringEncoding] : DY778LAText(raw);
        NSString *target=DY778LAIdentifier(value);
        if (!target) { [self markGap]; return NO; }
        [recipients addObject:target];
    }
    if (recipientUID.length) [recipients addObject:recipientUID];
    if (recipients.count>1) { [self markGap]; return NO; }
    recipientUID=recipients.anyObject ?: @"";
    BOOL anonymous=[uid isEqual:@"111111"] || [LAGiftInteger(userFields,71) isEqual:@"1"];

    NSString *sec=LAGiftText(userFields,46,512);
    NSString *identity=uid;
    if (anonymous) identity=sec.length ? [@"anonymous-sec:" stringByAppendingString:sec] :
        [NSString stringWithFormat:@"anonymous-group:%@:%@",giftID,groupID ?: messageID];
    NSArray *groupKey=@[identity,giftID,groupID ? @"group" : @"message",groupID ?: messageID];
    NSDictionary *prior=self.groups[groupKey];
    NSString *previousRecipient=DY778LAText(prior[@"recipientUID"]);
    if (recipientUID.length && previousRecipient.length && ![recipientUID isEqual:previousRecipient]) { [self markGap]; return NO; }
    if (!recipientUID.length) recipientUID=previousRecipient;
    NSString *userKey=[NSString stringWithFormat:@"%@/%@",recipientUID,identity];
    BOOL relocating=prior && ![prior[@"userKey"] isEqual:userKey];
    uint64_t previous=LAGiftNumber(prior[@"count"]);
    if (prior && ![prior[@"unit"] isEqual:unit]) { [self markGap]; return NO; }

    if (count<=previous && !relocating) return NO;
    count=MAX(count,previous);
    NSMutableDictionary *stored=self.users[userKey];
    NSDictionary *oldGift=stored[@"gifts"][giftID];
    if ((!prior && self.groups.count>=LAGiftGroupLimit) || (!stored && self.users.count>=LAGiftUserLimit) ||
        (!oldGift && [stored[@"gifts"] count]>=LAGiftKindLimit)) { [self markGap]; return NO; }
    uint64_t delta=relocating ? count : count-previous, value=0, giftCount=0, giftTotal=0, userTotal=0;
    if (__builtin_mul_overflow(LAGiftNumber(unit),delta,&value) ||
        __builtin_add_overflow(LAGiftNumber(oldGift[@"count"]),delta,&giftCount) ||
        __builtin_add_overflow(LAGiftNumber(oldGift[@"total"]),value,&giftTotal) ||
        __builtin_add_overflow(LAGiftNumber(stored[@"contribution"]),value,&userTotal)) { [self markGap]; return NO; }
    NSString *name=LAGiftText(gift,16,128);
    if (!name.length) {
        name=LAGiftText(gift,2,128);
        if ([name hasPrefix:@"送出"]) name=[name substringFromIndex:2];
    }
    if (!name.length) name=catalog[@"name"] ?: [NSString stringWithFormat:@"礼物 %@",giftID];
    NSArray *images=DY778LAImageURLs(DY778LAProtoBytes(gift,1));
    if (!images.count) images=DY778LAImageURLs(DY778LAProtoBytes(gift,21));
    NSMutableDictionary *entry=[@{@"giftID":giftID,@"name":name,@"unit":unit,@"count":[@(giftCount) stringValue],
        @"total":[@(giftTotal) stringValue],@"avatarURLs":images.count ? images : DY778LAArray(oldGift[@"avatarURLs"]),
        @"unitSource":gift[@12] ? @"message" : @"catalog"} mutableCopy];
    if (oldGift && ![oldGift[@"unit"] isEqual:unit]) { entry[@"unit"]=@""; entry[@"mixedPrice"]=@YES; }
    if ([oldGift[@"mixedPrice"] boolValue]) { entry[@"unit"]=@""; entry[@"mixedPrice"]=@YES; }
    NSMutableDictionary *gifts=[stored[@"gifts"] mutableCopy] ?: [NSMutableDictionary new]; gifts[giftID]=entry.copy;
    NSString *nameValue=DY778LAText(person[@"name"]);
    if (nameValue.length>128) nameValue=[nameValue substringToIndex:128];
    NSMutableDictionary *row=[@{@"uid":anonymous ? @"" : uid,@"name":anonymous ? @"匿名用户" : nameValue,
        @"avatarURLs":anonymous ? @[] : DY778LAArray(person[@"avatarURLs"]),@"sec":anonymous ? @"" : sec,
        @"hidden":@(anonymous),@"anonymous":@(anonymous),@"ledgerKey":userKey,@"recipientUID":recipientUID,@"recipientKnown":@(recipientUID.length>0),
        @"contribution":[@(userTotal) stringValue],@"source":@"gift_observed",@"sourceLabel":@"已记录礼物",@"gifts":gifts.copy} mutableCopy];
    if (!anonymous && stored) {
        if (!nameValue.length) row[@"name"]=stored[@"name"];
        if (![row[@"avatarURLs"] count]) row[@"avatarURLs"]=stored[@"avatarURLs"];
        if (!sec.length) row[@"sec"]=stored[@"sec"];
    }
    if (relocating) {
        NSString *oldKey=prior[@"userKey"];
        NSMutableDictionary *oldUser=[self.users[oldKey] mutableCopy];
        NSMutableDictionary *oldGifts=[oldUser[@"gifts"] mutableCopy], *oldEntry=[oldGifts[giftID] mutableCopy];
        uint64_t transferred=LAGiftNumber(unit)*previous;
        uint64_t remainingCount=LAGiftNumber(oldEntry[@"count"])-previous;
        oldEntry[@"count"]=[@(remainingCount) stringValue];
        oldEntry[@"total"]=[@(LAGiftNumber(oldEntry[@"total"])-transferred) stringValue];
        oldUser[@"contribution"]=[@(LAGiftNumber(oldUser[@"contribution"])-transferred) stringValue];
        if (remainingCount) oldGifts[giftID]=oldEntry.copy; else [oldGifts removeObjectForKey:giftID];
        oldUser[@"gifts"]=oldGifts.copy;
        if (oldGifts.count) self.users[oldKey]=oldUser.copy; else [self.users removeObjectForKey:oldKey];
    }
    self.users[userKey]=row.copy;
    self.groups[groupKey]=@{@"userKey":userKey,@"recipientUID":recipientUID,@"count":[@(count) stringValue],@"unit":unit};
    self.cachedRows=nil; self.cachedSenders=nil; self.updated=NSDate.date;
    return YES;
}
- (NSArray<NSDictionary *> *)rows {
    if (self.cachedRows) return self.cachedRows;
    NSMutableArray *rows=[NSMutableArray new];
    for (NSDictionary *stored in self.users.allValues) {
        NSMutableDictionary *row=[stored mutableCopy]; row[@"gifts"]=LAGiftSorted(stored[@"gifts"]); [rows addObject:row.copy];
    }
    self.cachedRows=[rows sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
        NSComparisonResult order=LAGiftDescending(a[@"contribution"],b[@"contribution"]);
        return order==NSOrderedSame ? [a[@"ledgerKey"] compare:b[@"ledgerKey"]] : order;
    }];
    return self.cachedRows;
}
- (NSArray<NSDictionary *> *)mergedGiftsForKeys:(NSArray *)keys {
    NSMutableDictionary *gifts=[NSMutableDictionary new];
    for (NSString *key in keys) for (NSDictionary *source in [self.users[key][@"gifts"] allValues]) {
        NSString *giftID=source[@"giftID"]; NSDictionary *prior=gifts[giftID];
        if (!prior) { gifts[giftID]=source; continue; }
        uint64_t count=0,total=0;
        if (__builtin_add_overflow(LAGiftNumber(prior[@"count"]),LAGiftNumber(source[@"count"]),&count) ||
            __builtin_add_overflow(LAGiftNumber(prior[@"total"]),LAGiftNumber(source[@"total"]),&total)) { [self markGap]; return @[]; }
        NSMutableDictionary *merged=[source mutableCopy];
        merged[@"count"]=[@(count) stringValue]; merged[@"total"]=[@(total) stringValue];
        if (![source[@"unit"] isEqual:prior[@"unit"]] || [prior[@"mixedPrice"] boolValue] || [source[@"mixedPrice"] boolValue]) {
            merged[@"mixedPrice"]=@YES; merged[@"unit"]=@"";
        }
        if (![source[@"avatarURLs"] count]) merged[@"avatarURLs"]=prior[@"avatarURLs"];
        gifts[giftID]=merged.copy;
    }
    return LAGiftSorted(gifts);
}
- (NSArray<NSDictionary *> *)senderRowsForRecipient:(NSString *)uid {
    NSMutableDictionary *byUser=[NSMutableDictionary new];
    for (NSDictionary *row in self.rows) {
        if (uid && [row[@"recipientUID"] length] && ![row[@"recipientUID"] isEqual:uid]) continue;
        NSString *key=[row[@"uid"] length] ? [NSString stringWithFormat:@"owner/%@/%@",uid ?: @"room",row[@"uid"]] : row[@"ledgerKey"];
        NSMutableDictionary *merged=byUser[key];
        if (!merged) {
            merged=[row mutableCopy]; merged[@"ledgerKey"]=key; merged[@"ledgerKeys"]=[NSMutableArray new];
            merged[@"recipientUID"]=uid ?: @""; byUser[key]=merged;
        } else if ([merged[@"uid"] length] && ![merged[@"hidden"] boolValue]) {
            if (![merged[@"name"] length] && [row[@"name"] length]) merged[@"name"]=row[@"name"];
            if (![merged[@"avatarURLs"] count] && [row[@"avatarURLs"] count]) merged[@"avatarURLs"]=row[@"avatarURLs"];
        }
        [merged[@"ledgerKeys"] addObject:row[@"ledgerKey"]];
        merged[@"recipientKnown"]=@([merged[@"recipientKnown"] boolValue] && [row[@"recipientKnown"] boolValue]);
    }
    NSMutableArray *rows=[NSMutableArray new];
    for (NSMutableDictionary *row in byUser.allValues) {
        NSArray *keys=[row[@"ledgerKeys"] copy], *gifts=[self mergedGiftsForKeys:keys];
        if (!gifts.count) continue;
        NSString *total=DY778LADecimalSum([gifts valueForKey:@"total"]);
        if (!DY778LAInteger(total).length) { [self markGap]; continue; }
        row[@"ledgerKeys"]=keys; row[@"gifts"]=gifts; row[@"contribution"]=total; [rows addObject:row.copy];
    }
    return [rows sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
        NSComparisonResult order=LAGiftDescending(a[@"contribution"],b[@"contribution"]);
        return order==NSOrderedSame ? [a[@"ledgerKey"] compare:b[@"ledgerKey"]] : order;
    }];
}
- (NSArray<NSDictionary *> *)rowsForAnchor:(NSString *)anchor {
    NSString *uid=DY778LAIdentifier(anchor);
    return uid ? [self senderRowsForRecipient:uid] : @[];
}
- (NSArray<NSDictionary *> *)roomSenderRows {
    if (!self.cachedSenders) self.cachedSenders=[self senderRowsForRecipient:nil];
    return self.cachedSenders;
}
- (NSArray<NSDictionary *> *)giftsForUser:(NSDictionary *)user {
    NSString *uid=DY778LAIdentifier(user[@"uid"]);
    NSString *recipient=DY778LAIdentifier(user[@"recipientUID"] ?: user[@"anchor"]);
    BOOL visible=uid && ![uid isEqual:@"111111"] && ![user[@"hidden"] boolValue];

    if (visible && recipient) {
        NSMutableArray *matching=[NSMutableArray new];
        for (NSDictionary *row in self.rows)
            if ([row[@"uid"] isEqual:uid] && (![row[@"recipientUID"] length] || [row[@"recipientUID"] isEqual:recipient])) [matching addObject:row[@"ledgerKey"]];
        return [self mergedGiftsForKeys:matching];
    }
    NSArray *keys=DY778LAArray(user[@"ledgerKeys"]);
    if (keys.count) return [self mergedGiftsForKeys:keys];
    NSString *key=DY778LAText(user[@"ledgerKey"]);
    if (key.length && self.users[key]) return [self mergedGiftsForKeys:@[key]];
    if (!visible) return @[];
    NSMutableArray *matching=[NSMutableArray new];
    for (NSDictionary *row in self.rows)
        if ([row[@"uid"] isEqual:uid] && ![row[@"recipientUID"] length]) [matching addObject:row[@"ledgerKey"]];
    return [self mergedGiftsForKeys:matching];
}
@end
