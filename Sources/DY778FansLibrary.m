// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778FansLibrary.h"
#import "DY778FansModel.h"
#import "DY778FansPolicy.h"
#include <math.h>

static NSString *const DY778FansLibraryStoreKey = @"DY778.fans.library.v1";
static NSString *const DY778FansLibraryCacheKey = @"DY778.fans.library.profiles.v1";
static NSTimeInterval const DY778FansLibraryProfileTTL = 86400;
static NSTimeInterval const DY778FansLibraryFailureTTL = 900;
static NSObject *DY778FansLibraryLock(void) {
    static NSObject *lock; static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSObject new]; }); return lock;
}
static NSString *DY778FansLibraryAccount(NSString *account) { return DY778FansUID(account) ? account : @"signed-out"; }
static NSString *DY778FansLibraryText(id value, NSUInteger limit) {
    NSString *text = [DY778FansString(value) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return text.length <= limit ? text : @"";
}
static NSTimeInterval DY778FansLibraryTime(id value) {
    if (![value isKindOfClass:NSNumber.class]) return 0;
    NSTimeInterval time=[value doubleValue]; return isfinite(time) && time>0 ? time : 0;
}
static id DY778FansLibrarySnapshot(id value) {
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:value format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    return data ? [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:nil error:nil] : nil;
}
NSArray<NSDictionary *> *DY778FansLibraryNormalize(NSArray<NSDictionary *> *entries, NSError **error) {
    if (![entries isKindOfClass:NSArray.class] || entries.count > 300) {
        if (error) *error = DY778FansError(400, @"主播库最多可保存 300 位主播。"); return nil;
    }
    NSMutableArray *normalized = [NSMutableArray array]; NSMutableSet *keys = [NSMutableSet set];
    for (id entry in entries) {
        if (![entry isKindOfClass:NSDictionary.class]) { if (error) *error = DY778FansError(400,@"主播资料格式无效。"); return nil; }
        if (entry[@"enabled"] && ![entry[@"enabled"] isKindOfClass:NSNumber.class]) { if (error) *error = DY778FansError(400,@"主播启用状态无效。"); return nil; }
        NSDictionary *limits=@{@"id":@300,@"handle":@64,@"uid":@80,@"secUID":@256,@"name":@128};
        for (NSString *key in limits) if (DY778FansString(entry[key]).length > [limits[key] unsignedIntegerValue]) { if (error) *error=DY778FansError(400,@"主播资料字段过长，请检查输入。"); return nil; }
        NSString *handle = DY778FansLibraryText(entry[@"handle"], 64), *uid = DY778FansLibraryText(entry[@"uid"], 80), *sec = DY778FansLibraryText(entry[@"secUID"], 256);
        BOOL handleValid = DY778FansASCIIHandle(handle.UTF8String, [handle lengthOfBytesUsingEncoding:NSUTF8StringEncoding]);
        if ((handle.length && !handleValid) || (uid.length && !DY778FansUID(uid)) || (sec.length && !DY778FansSecUID(sec)) || (!handle.length && !uid.length && !sec.length)) {
            if (error) *error = DY778FansError(400,@"请填写准确的抖音号或有效的用户标识，数字抖音号不会自动当作 UID。"); return nil;
        }
        NSString *identifier = DY778FansLibraryText(entry[@"id"], 300);
        if (!identifier.length) identifier = handle.length ? [@"handle:" stringByAppendingString:handle.lowercaseString] : uid.length ? [@"uid:" stringByAppendingString:uid] : [@"sec:" stringByAppendingString:sec];
        NSMutableArray *identityKeys = [NSMutableArray arrayWithObject:[@"id:" stringByAppendingString:identifier]];
        if (handle.length) [identityKeys addObject:[@"handle:" stringByAppendingString:handle.lowercaseString]];
        if (uid.length) [identityKeys addObject:[@"uid:" stringByAppendingString:uid]];
        if (sec.length) [identityKeys addObject:[@"sec:" stringByAppendingString:sec]];
        for (NSString *key in identityKeys) if ([keys containsObject:key]) { if (error) *error = DY778FansError(409,@"主播库中有重复主播，请删除重复条目后保存。"); return nil; }
        [keys addObjectsFromArray:identityKeys];
        NSString *name = DY778FansLibraryText(entry[@"name"],128), *room = DY778FansLibraryText(entry[@"roomID"],80);
        [normalized addObject:@{@"id":identifier,@"name":name.length ? name : handle.length ? handle : uid.length ? uid : @"主播",@"handle":handle,@"uid":uid,@"secUID":sec,@"avatarURL":DY778FansImageURL(entry[@"avatarURL"]),@"roomID":DY778FansUID(room) ? room : @"0",@"enabled":@(!entry[@"enabled"] || [entry[@"enabled"] boolValue])}];
    }
    return DY778FansLibrarySnapshot(normalized);
}
static NSArray<NSDictionary *> *DY778FansLibraryBuiltins(void) {
    static NSArray *entries; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *text =
        @"陈泽 9896719.\n"
        @"活着不玩不如死 76084627741\n"
        @"陈泽陈泽 woaihualai666\n"
        @"旭旭宝宝 renyixu1989\n"
        @"陈伯全能王 keyis153\n"
        @"陈伯小号 FF9985521\n"
        @"刘回 848686939\n"
        @"迪士尼在逃公主 60829777\n"
        @"斩虍 5152963\n"
        @"吕德华 dehua66888\n"
        @"阿哲 y522893\n"
        @"林思琪 852703780\n"
        @"三斤 o333\n"
        @"皮皮朱 yiyizhu1031\n"
        @"孙恩盛 xc72300\n"
        @"小软日记 xiaoruanriji\n"
        @"斤宝317 Tx0317888\n"
        @"余泽 323byb\n"
        @"迅猛龙 Yoursisterrp\n"
        @"王不染 5453940\n"
        @"贝儿 ntt989898\n"
        @"来福 68745005332\n"
        @"花小龙 huaxiaoze530\n"
        @"大哥远 zd1833232711\n"
        @"何秋亊 hzspyy\n"
        @"开心元元 KXyy12345678\n"
        @"喵小莎 meishasha0525\n"
        @"姜添 40198586290\n"
        @"coke老师 Ccoke\n"
        @"户外发 huwaifa168\n"
        @"云福晋 5200nono\n"
        @"惠子 sh61610827\n"
        @"龙浩天 hotan2029\n"
        @"王浩宇 Whys010821\n"
        @"索图 GaoGongZi888\n"
        @"HangHang HHang02\n"
        @"昊天 32707556121qu\n"
        @"金铲铲小叶 yeziyYX\n"
        @"克烈 kelie329157\n"
        @"红豆 502hongdou\n"
        @"白泽 66611144541\n"
        @"沙子哥 ylxsz2001\n"
        @"骚男 196343414\n"
        @"张大仙 Big688xian\n"
        @"PDD pdd_liumou101\n"
        @"UZI uzijzh970405\n"
        @"姿态 1311600154\n"
        @"一条小团团 tuantuanxhchibb\n"
        @"呆妹儿小霸王 d92000\n"
        @"沫子 Mozz36D\n"
        @"茄子 Bigqiezi\n"
        @"天赐 tianci775\n"
        @"大司马 NICE6666NS\n"
        @"疯狂小杨哥 6182390\n"
        @"李佳琦 people\n"
        @"董宇辉 1076554100\n"
        @"广东夫妇 AresCheng\n"
        @"papi酱 27213480170\n"
        @"张百乔 zbq960921\n"
        @"刘畊宏 lghfeiyoukakadia\n"
        @"涂磊 189251310\n"
        @"猴哥说车 hougeshuoche\n"
        @"郭有才 51192723700\n"
        @"唐艺 Baobao102\n"
        @"听泉赏宝 1676336575\n"
        @"木森 MS1407\n";
        NSMutableArray *rows = [NSMutableArray array];
        for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
            NSRange split = [line rangeOfString:@" " options:NSBackwardsSearch]; if (split.location == NSNotFound) continue;
            NSString *name = [line substringToIndex:split.location], *handle = [line substringFromIndex:NSMaxRange(split)];
            [rows addObject:@{@"id":[@"builtin:" stringByAppendingString:handle.lowercaseString],@"name":name,@"handle":handle,@"enabled":@YES}];
        }
        entries = DY778FansLibraryNormalize(rows,nil);
    }); return entries ?: @[];
}
static NSString *DY778FansLibraryProfileKey(NSDictionary *entry) {
    NSString *handle = DY778FansLibraryText(entry[@"handle"],64);
    if (handle.length) return [@"handle:" stringByAppendingString:handle.lowercaseString];
    if (DY778FansUID(entry[@"uid"])) return [@"uid:" stringByAppendingString:entry[@"uid"]];
    if (DY778FansSecUID(entry[@"secUID"])) return [@"sec:" stringByAppendingString:entry[@"secUID"]];
    return @"";
}
static BOOL DY778FansLibraryProfileMatches(NSDictionary *entry, NSDictionary *person) {
    if (![person isKindOfClass:NSDictionary.class]) return NO;
    if (!DY778FansUID(person[@"uid"])) return NO;
    if (DY778FansUID(entry[@"uid"]) || DY778FansSecUID(entry[@"secUID"])) return DY778FansSamePerson(entry,person);
    return DY778FansHandleMatches(person,DY778FansString(entry[@"handle"]));
}
static NSDictionary *DY778FansLibraryCachedRecord(NSDictionary *entry, NSString *account) {
    @synchronized (DY778FansLibraryLock()) {
        id accounts = [DY778Preferences() dictionaryForKey:DY778FansLibraryCacheKey];
        id records = [accounts isKindOfClass:NSDictionary.class] ? accounts[DY778FansLibraryAccount(account)] : nil;
        id record = [records isKindOfClass:NSDictionary.class] ? records[DY778FansLibraryProfileKey(entry)] : nil;
        return [record isKindOfClass:NSDictionary.class] ? DY778FansLibrarySnapshot(record) : nil;
    }
}
NSDictionary *DY778FansLibraryEnrichedEntry(NSDictionary *entry, NSString *account) {
    NSArray *normalized = DY778FansLibraryNormalize(@[entry ?: @{}], nil); if (!normalized.count) return nil;
    NSMutableDictionary *result = [normalized.firstObject mutableCopy]; NSDictionary *record = DY778FansLibraryCachedRecord(result,account);
    NSDictionary *person = [record[@"person"] isKindOfClass:NSDictionary.class] ? DY778FansPerson(record[@"person"]) : nil;
    if ([person isKindOfClass:NSDictionary.class] && DY778FansLibraryProfileMatches(result,person)) {
        for (NSString *key in @[@"uid",@"secUID",@"name",@"avatarURL",@"roomID"]) if (DY778FansString(person[key]).length) result[key] = person[key];
        if (!DY778FansString(result[@"handle"]).length && DY778FansString(person[@"handle"]).length) result[@"handle"] = person[@"handle"];
        NSTimeInterval stored=DY778FansLibraryTime(record[@"time"]), age=NSDate.date.timeIntervalSince1970-stored;
        result[@"profileState"] = @"resolved"; result[@"cachedAt"] = @(stored);
        if (age < 0 || age > 120) result[@"roomID"] = @"0";
    } else result[@"profileState"] = @"unresolved";
    if ([record[@"failure"] isKindOfClass:NSString.class]) { result[@"resolutionReason"] = record[@"failure"]; result[@"resolutionRetryAfter"] = @(DY778FansLibraryTime(record[@"failureTime"]) + DY778FansLibraryFailureTTL); }
    return DY778FansLibrarySnapshot(result);
}
NSArray<NSDictionary *> *DY778FansLibraryEntries(NSString *account) {
    NSArray *entries;
    @synchronized (DY778FansLibraryLock()) {
        id accounts = [DY778Preferences() dictionaryForKey:DY778FansLibraryStoreKey];
        id saved = [accounts isKindOfClass:NSDictionary.class] ? accounts[DY778FansLibraryAccount(account)] : nil;
        entries = [saved isKindOfClass:NSArray.class] ? DY778FansLibraryNormalize(saved,nil) : nil;
    }
    if (!entries) entries = DY778FansLibraryBuiltins();
    NSMutableArray *result = [NSMutableArray arrayWithCapacity:entries.count];
    for (NSDictionary *entry in entries) { NSDictionary *enriched = DY778FansLibraryEnrichedEntry(entry,account); if (enriched) [result addObject:enriched]; }
    return [result copy];
}
BOOL DY778FansLibrarySave(NSArray<NSDictionary *> *entries, NSString *account, NSError **error) {
    NSArray *normalized = DY778FansLibraryNormalize(entries,error); if (!normalized) return NO;
    @synchronized (DY778FansLibraryLock()) {
        id saved = [DY778Preferences() dictionaryForKey:DY778FansLibraryStoreKey];
        NSMutableDictionary *accounts = [saved isKindOfClass:NSDictionary.class] ? [saved mutableCopy] : [NSMutableDictionary dictionary];
        accounts[DY778FansLibraryAccount(account)] = normalized;
        [DY778Preferences() setObject:accounts forKey:DY778FansLibraryStoreKey];
    }
    return YES;
}
NSDictionary *DY778FansLibraryCachedProfile(NSDictionary *entry, NSString *account, NSError **error) {
    NSDictionary *record = DY778FansLibraryCachedRecord(entry,account); NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    NSTimeInterval failureAge = now - DY778FansLibraryTime(record[@"failureTime"]);
    if ([record[@"failure"] isKindOfClass:NSString.class] && failureAge >= 0 && failureAge < DY778FansLibraryFailureTTL) {
        if (error) *error = [NSError errorWithDomain:@"DY778Fans" code:429 userInfo:@{NSLocalizedDescriptionKey:record[@"failure"],@"DY778FansCachedFailure":@YES}]; return nil;
    }
    NSTimeInterval age = now - DY778FansLibraryTime(record[@"time"]);
    if (age < 0 || age >= DY778FansLibraryProfileTTL || ![record[@"person"] isKindOfClass:NSDictionary.class] || !DY778FansLibraryProfileMatches(entry,record[@"person"])) return nil;
    return DY778FansLibraryEnrichedEntry(entry,account);
}
void DY778FansLibraryCacheProfile(NSDictionary *entry, NSString *account, NSDictionary *person, NSError *error) {
    if (![entry isKindOfClass:NSDictionary.class] || (person && ![person isKindOfClass:NSDictionary.class])) return;
    if (person) { person=DY778FansPerson(person); if (!person) return; }
    NSString *key = DY778FansLibraryProfileKey(entry); if (!key.length || (error && error.code == -999)) return;
    if (person && !DY778FansLibraryProfileMatches(entry,person)) return;
    if (!person && !error) return;
    @synchronized (DY778FansLibraryLock()) {
        id saved = [DY778Preferences() dictionaryForKey:DY778FansLibraryCacheKey];
        NSMutableDictionary *accounts = [saved isKindOfClass:NSDictionary.class] ? [saved mutableCopy] : [NSMutableDictionary dictionary];
        NSString *accountKey = DY778FansLibraryAccount(account);
        id previous = accounts[accountKey]; NSMutableDictionary *records = [previous isKindOfClass:NSDictionary.class] ? [previous mutableCopy] : [NSMutableDictionary dictionary];
        NSMutableDictionary *record = [records[key] isKindOfClass:NSDictionary.class] ? [records[key] mutableCopy] : [NSMutableDictionary dictionary];
        if (person) { record[@"person"] = DY778FansLibrarySnapshot(person); record[@"time"] = @(NSDate.date.timeIntervalSince1970); [record removeObjectForKey:@"failure"]; [record removeObjectForKey:@"failureTime"]; }
        else { record[@"failure"] = error.localizedDescription ?: @"暂未取得主播资料，稍后再试。"; record[@"failureTime"] = @(NSDate.date.timeIntervalSince1970); }
        records[key] = record;
        if (records.count > 400) {
            NSArray *ordered = [records.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a,NSString *b) {
                double ta = MAX(DY778FansLibraryTime(DY778FansRead(records[a],@"time")),DY778FansLibraryTime(DY778FansRead(records[a],@"failureTime")));
                double tb = MAX(DY778FansLibraryTime(DY778FansRead(records[b],@"time")),DY778FansLibraryTime(DY778FansRead(records[b],@"failureTime"))); return [@(ta) compare:@(tb)];
            }];
            for (NSUInteger i=0; records.count > 400; i++) [records removeObjectForKey:ordered[i]];
        }
        accounts[accountKey] = records;
        if (accounts.count > 8) for (NSString *old in [accounts.allKeys copy]) if (![old isEqual:accountKey] && accounts.count > 8) [accounts removeObjectForKey:old];
        [DY778Preferences() setObject:accounts forKey:DY778FansLibraryCacheKey];
    }
}
