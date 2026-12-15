// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778SuperLuckyRecords.h"
#include <math.h>
static NSString *SLRText(id v,NSUInteger limit) {
    if (![v isKindOfClass:NSString.class]) return @"";
    return [v length]<=limit ? v : [[v substringToIndex:limit] stringByAppendingString:@"…"];
}
static BOOL SLRBool(id v) { return [v isKindOfClass:NSNumber.class] && [v boolValue]; }
static BOOL SLRValidRecord(id row) {
    if (![row isKindOfClass:NSDictionary.class]) return NO;
    for (NSString *key in @[@"key",@"account",@"room",@"activity",@"stage",@"roomTitle",@"title",@"message"])
        if (![[row objectForKey:key] isKindOfClass:NSString.class] || [[row objectForKey:key] length]>1024) return NO;
    if (![[row objectForKey:@"account"] length] || ![[row objectForKey:@"room"] length] || ![[row objectForKey:@"activity"] length]) return NO;
    NSString *key=[NSString stringWithFormat:@"%@/%@/%@",[row objectForKey:@"account"],[row objectForKey:@"room"],[row objectForKey:@"activity"]];
    if (![[row objectForKey:@"key"] isEqual:key]) return NO;
    for (NSString *field in @[@"created",@"updated",@"confirmed"])
        if (![[row objectForKey:field] isKindOfClass:NSNumber.class] || !isfinite([[row objectForKey:field] doubleValue])) return NO;
    for (NSString *field in @[@"conditions",@"information"]) {
        id values=[row objectForKey:field]; if (![values isKindOfClass:NSArray.class] || [values count]>33) return NO;
        for (id value in values) if (![value isKindOfClass:NSString.class] || [value length]>1100) return NO;
    }
    id events=[row objectForKey:@"events"]; if (![events isKindOfClass:NSArray.class] || [events count]>20) return NO;
    for (id event in events) {
        if (![event isKindOfClass:NSDictionary.class] || ![[event objectForKey:@"time"] isKindOfClass:NSNumber.class] ||
            !isfinite([[event objectForKey:@"time"] doubleValue]) || ![[event objectForKey:@"stage"] isKindOfClass:NSString.class] ||
            ![[event objectForKey:@"message"] isKindOfClass:NSString.class]) return NO;
    }
    return YES;
}
NSDictionary *DY778SLSummary(NSDictionary *snapshot) {
    if (![snapshot isKindOfClass:NSDictionary.class]) snapshot=@{};
    NSDictionary *detail=[[snapshot objectForKey:@"detail"] isKindOfClass:NSDictionary.class] ? [snapshot objectForKey:@"detail"] : @{};
    NSDictionary *product=[[detail objectForKey:@"product_info"] isKindOfClass:NSDictionary.class] ? [detail objectForKey:@"product_info"] : @{};
    NSMutableOrderedSet *conditions=[NSMutableOrderedSet new], *information=[NSMutableOrderedSet new];
    id tasks=[snapshot objectForKey:@"tasks"];
    if ([tasks isKindOfClass:NSArray.class]) for (id task in tasks) {
        if (![task isKindOfClass:NSDictionary.class] || conditions.count>=32) continue;
        NSString *desc=SLRText([task objectForKey:@"desc"],1024); if (!desc.length) continue;
        [conditions addObject:[NSString stringWithFormat:@"%@ · %@",SLRBool([task objectForKey:@"fulfilled"]) ? @"已满足" : @"待完成",desc]];
    }
    NSString *label=SLRText([snapshot objectForKey:@"conditionLabel"],1024); if (label.length) [conditions addObject:label];
    id extras=[product objectForKey:@"text"];
    if ([extras isKindOfClass:NSArray.class]) for (id text in extras) {
        NSString *line=SLRText(text,256); if (line.length && information.count<4) [information addObject:line];
    }
    NSString *description=SLRText([product objectForKey:@"product_describe"],512);
    if (description.length) [information addObject:description];
    NSString *subtitle=SLRText([detail objectForKey:@"sub_title"],512); if (subtitle.length) [information addObject:subtitle];
    id remaining=[snapshot objectForKey:@"remainingSeconds"];
    NSString *countdown=@"等待活动时间";
    if ([remaining isKindOfClass:NSNumber.class] && isfinite([remaining doubleValue])) {
        NSInteger seconds=(NSInteger)ceil(MAX(0,MIN(86400*7,[remaining doubleValue])));
        countdown=seconds ? [NSString stringWithFormat:@"%02ld:%02ld 后开奖",(long)(seconds/60),(long)(seconds%60)] : @"本轮已到开奖时间";
    }
    id watchRemaining=[snapshot objectForKey:@"watchRemainingSeconds"];
    if (SLRBool([snapshot objectForKey:@"watchAdmitted"]) && [watchRemaining isKindOfClass:NSNumber.class] && isfinite([watchRemaining doubleValue])) {
        NSInteger seconds=(NSInteger)ceil(MAX(0,MIN(86400,[watchRemaining doubleValue])));
        NSString *watch=seconds>0 ? [NSString stringWithFormat:@"还需观看 %02ld:%02ld",(long)(seconds/60),(long)(seconds%60)] : @"观看已计时完成 · 核对资格中";
        countdown=[NSString stringWithFormat:@"%@\n%@",watch,countdown];
    }
    NSString *title=SLRText([snapshot objectForKey:@"title"],256);
    if (!title.length) title=SLRText([product objectForKey:@"product_name"],256);
    return @{@"title":title.length ? title : @"超级福袋",@"information":information.array,@"conditions":conditions.array,@"countdown":countdown,
        @"message":SLRText([snapshot objectForKey:@"statusText"],1024),@"confirmed":@(SLRBool([snapshot objectForKey:@"hasParticipated"]))};
}
@implementation DY778SLRecords
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults {
    if ((self=[super init])) {
        _defaults=defaults; _records=[NSMutableArray new]; _lastSnapshots=[NSMutableDictionary new]; id saved=[defaults objectForKey:@"superLucky.records"];
        if ([saved isKindOfClass:NSArray.class]) for (id row in saved) {
            if (_records.count>=200) break;
            if (SLRValidRecord(row)) [_records addObject:[row copy]];
        }
    } return self;
}
- (BOOL)observe:(NSDictionary *)snapshot roomTitle:(NSString *)roomTitle time:(NSTimeInterval)now {
    if (![snapshot isKindOfClass:NSDictionary.class]) return NO;
    NSString *account=SLRText([snapshot objectForKey:@"accountID"],96), *room=SLRText([snapshot objectForKey:@"roomID"],96), *activity=SLRText([snapshot objectForKey:@"activityID"],96);
    if (!account.length || !room.length || !activity.length || !isfinite(now) || ![[snapshot objectForKey:@"detail"] isKindOfClass:NSDictionary.class]) return NO;
    NSString *stage=SLRText([snapshot objectForKey:@"status"],64);
    if ([stage isEqual:@"paused"] || !stage.length) return NO;
    NSString *key=[NSString stringWithFormat:@"%@/%@/%@",account,room,activity]; NSUInteger index=NSNotFound;
    for (NSUInteger i=0;i<_records.count;i++) if ([[[_records objectAtIndex:i] objectForKey:@"key"] isEqual:key]) { index=i; break; }
    NSDictionary *old=index==NSNotFound ? nil : [_records objectAtIndex:index];
    NSMutableDictionary *row=[NSMutableDictionary dictionaryWithDictionary:DY778SLSummary(snapshot)];

    [row removeObjectForKey:@"countdown"];
    [row addEntriesFromDictionary:@{@"key":key,@"account":account,@"room":room,@"activity":activity,@"stage":stage,@"roomTitle":SLRText(roomTitle,256)}];
    NSDictionary *input=[row copy];
    if ([[old objectForKey:@"confirmed"] boolValue]) [row setObject:@(YES) forKey:@"confirmed"];
    NSMutableDictionary *previous=old ? [NSMutableDictionary dictionaryWithDictionary:old] : nil;
    for (NSString *field in @[@"created",@"updated",@"events"]) [previous removeObjectForKey:field];
    BOOL unchanged=[previous isEqual:row] || [[_lastSnapshots objectForKey:key] isEqual:input];
    if (_lastSnapshots.count>=512 && ![_lastSnapshots objectForKey:key]) [_lastSnapshots removeAllObjects];
    [_lastSnapshots setObject:input forKey:key];
    if (unchanged) return NO;
    NSMutableArray *events=[NSMutableArray array]; id savedEvents=[old objectForKey:@"events"];
    if ([savedEvents isKindOfClass:NSArray.class]) [events addObjectsFromArray:savedEvents];
    NSString *message=[row objectForKey:@"message"];
    if (![[old objectForKey:@"stage"] isEqual:stage] || ![[old objectForKey:@"message"] isEqual:message])
        [events addObject:@{@"time":@(now),@"stage":stage,@"message":message}];
    while (events.count>20) [events removeObjectAtIndex:0];
    [row addEntriesFromDictionary:@{@"created":[old objectForKey:@"created"] ?: @(now),@"updated":@(now),@"events":[events copy]}];
    if (index!=NSNotFound) [_records removeObjectAtIndex:index]; [_records insertObject:[row copy] atIndex:0];
    while (_records.count>200) [_records removeLastObject];
    [_defaults setObject:[_records copy] forKey:@"superLucky.records"]; return YES;
}
- (NSArray *)recordsForAccount:(NSString *)account {
    NSMutableArray *rows=[NSMutableArray new];
    for (NSDictionary *row in _records) if ([[row objectForKey:@"account"] isEqual:account]) [rows addObject:row];
    return [rows copy];
}
- (void)clearAccount:(NSString *)account {
    for (NSInteger i=(NSInteger)_records.count-1;i>=0;i--) if ([[[_records objectAtIndex:(NSUInteger)i] objectForKey:@"account"] isEqual:account]) [_records removeObjectAtIndex:(NSUInteger)i];
    [_defaults setObject:[_records copy] forKey:@"superLucky.records"];
}
@end
