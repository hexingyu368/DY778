// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778DrawReminderPolicy.h"
#include <math.h>
static NSString *DRText(id value,NSUInteger limit) { return [value isKindOfClass:NSString.class] && [value length]<=limit ? value : @""; }
static BOOL DRID(id value) {
    NSString *text=DRText(value,96); if (!text.length) return NO;
    for (NSUInteger i=0;i<text.length;i++) if ([text characterAtIndex:i]<'0' || [text characterAtIndex:i]>'9') return NO;
    return [text longLongValue]>0;
}
static BOOL DRActivity(id value, id kind) {
    if (DRID(value)) return YES;
    return [kind isEqual:@"superLucky"] && [value isKindOfClass:NSString.class] && [value hasPrefix:@"group:"] && DRID([value substringFromIndex:6]);
}
NSString *DY778DrawReminderKey(NSDictionary *r) { return [NSString stringWithFormat:@"%@/%@/%@/%@",[r objectForKey:@"account"],[r objectForKey:@"kind"],[r objectForKey:@"room"],[r objectForKey:@"activity"]]; }
NSDictionary *DY778DrawReminderRecord(NSDictionary *r,NSTimeInterval now) {
    if (![r isKindOfClass:NSDictionary.class] || !isfinite(now) || !DRID([r objectForKey:@"account"]) || !DRID([r objectForKey:@"room"]) || !DRActivity([r objectForKey:@"activity"],[r objectForKey:@"kind"]) ||
        ![@[@"lucky",@"superLucky"] containsObject:[r objectForKey:@"kind"] ?: @""] || ![[r objectForKey:@"confirmed"] isEqual:@(YES)] || ![[r objectForKey:@"deadline"] isKindOfClass:NSNumber.class]) return nil;
    double deadline=[[r objectForKey:@"deadline"] doubleValue]; if (!isfinite(deadline) || deadline<=now || deadline>now+86400) return nil;
    NSMutableDictionary *v=[@{@"account":[r objectForKey:@"account"],@"room":[r objectForKey:@"room"],@"activity":[r objectForKey:@"activity"],@"kind":[r objectForKey:@"kind"],@"deadline":@(deadline),@"confirmed":@(YES),@"shown":@([[r objectForKey:@"shown"] isEqual:@(YES)])} mutableCopy];
    for (NSString *key in @[@"name",@"handle",@"avatar",@"prize"]) [v setObject:DRText([r objectForKey:key],[key isEqual:@"avatar"] ? 2048 : 256) forKey:key];
    if (DRID([r objectForKey:@"ownerID"])) [v setObject:[r objectForKey:@"ownerID"] forKey:@"ownerID"];
    return v;
}
BOOL DY778DrawReminderDueWithLead(NSDictionary *r,NSString *account,NSTimeInterval now,id seconds) {
    if (!DY778DrawReminderRecord(r,now) || ![[r objectForKey:@"account"] isEqual:account] || [[r objectForKey:@"shown"] boolValue]) return NO;
    return [[r objectForKey:@"deadline"] doubleValue]-now<=DY778DrawReminderSeconds(seconds);
}
BOOL DY778DrawReminderParseSeconds(NSString *text,NSInteger *seconds) {
    if (![text isKindOfClass:NSString.class] || text.length!=2) return NO;
    for (NSUInteger i=0;i<text.length;i++) if ([text characterAtIndex:i]<'0' || [text characterAtIndex:i]>'9') return NO;
    NSInteger number=text.integerValue; if (number<15 || number>30) return NO;
    if (seconds) *seconds=number; return YES;
}
NSInteger DY778DrawReminderSeconds(id value) {
    if ([value isKindOfClass:NSNumber.class]) {
        double number=[value doubleValue];
        return isfinite(number) && number>=15 && number<=30 && floor(number)==number ? (NSInteger)number : 15;
    }
    NSInteger number=15; return DY778DrawReminderParseSeconds(value,&number) ? number : 15;
}
BOOL DY778DrawReminderDue(NSDictionary *r,NSString *account,NSTimeInterval now) {
    return DY778DrawReminderDueWithLead(r,account,now,@15);
}
NSString *DY778DrawReminderRoute(NSDictionary *record) {
    if (![record isKindOfClass:NSDictionary.class] || !DRID([record objectForKey:@"room"])) return nil;
    NSURLComponents *url=[NSURLComponents new]; url.scheme=@"sslocal"; url.host=@"webcast_room";
    NSMutableArray *items=[NSMutableArray arrayWithObject:[NSURLQueryItem queryItemWithName:@"room_id" value:[record objectForKey:@"room"]]];
    if (DRID([record objectForKey:@"ownerID"])) [items addObject:[NSURLQueryItem queryItemWithName:@"user_id" value:[record objectForKey:@"ownerID"]]];
    [items addObject:[NSURLQueryItem queryItemWithName:@"enter_from_merge" value:@"live_merge"]];
    [items addObject:[NSURLQueryItem queryItemWithName:@"enter_method" value:@"live_cover"]];
    url.queryItems=items; return url.string;
}
