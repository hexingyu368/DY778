// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LivePointsPolicy.h"
#include <limits.h>
#include <math.h>
NSUInteger DY778LivePointsMinutes(double value) {
    return value>=1 && value<=DY778LivePointsMaxMinutes && floor(value)==value ? (NSUInteger)value : 1;
}
BOOL DY778LivePointsParseMinutes(NSString *text,NSUInteger *minutes) {
    if (![text isKindOfClass:NSString.class] || !text.length || text.length>4 ||
        [text rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet]].location!=NSNotFound) return NO;
    NSInteger n=text.integerValue;
    if (n<1 || n>DY778LivePointsMaxMinutes) return NO;
    if (minutes) *minutes=(NSUInteger)n;
    return YES;
}
id DY778LivePointsNormalizeResponse(id response) {
    if ([response isKindOfClass:NSData.class]) {
        if ([response length] > 2 * 1024 * 1024) return nil;
        response = [NSJSONSerialization JSONObjectWithData:response options:0 error:NULL];
    } else if ([response isKindOfClass:NSString.class]) {
        if ([response length] > 2 * 1024 * 1024) return nil;
        response = [NSJSONSerialization JSONObjectWithData:[response dataUsingEncoding:NSUTF8StringEncoding]
                                                    options:0 error:NULL];
    }
    if ([response isKindOfClass:NSArray.class]) {
        NSArray *items = response;
        if (items.count != 1) return nil;
        response = items.firstObject;
    }
    return [response isKindOfClass:NSDictionary.class] ? response : nil;
}
static NSNumber *LPNumber(id v){
    if(![v isKindOfClass:NSNumber.class]&&![v isKindOfClass:NSString.class])return nil;
    if ([v isKindOfClass:[@YES class]]) return nil;
    NSString *s=[v description];if(!s.length||s.length>19)return nil;
    unsigned long long n=0;for(NSUInteger i=0;i<s.length;i++){unichar c=[s characterAtIndex:i];if(c<'0'||c>'9'||n>((unsigned long long)LLONG_MAX-(c-'0'))/10)return nil;n=n*10+c-'0';}return @(n);
}
static NSDictionary *LPBody(id v){
    v=DY778LivePointsNormalizeResponse(v);
    if(![v isKindOfClass:NSDictionary.class]||!LPNumber(v[@"status_code"])||[v[@"status_code"] longLongValue]!=0)return nil;
    return [v[@"data"] isKindOfClass:NSDictionary.class]?v[@"data"]:nil;
}
NSDictionary *DY778LivePointsParse(id response){
    NSDictionary *data=LPBody(response);id raw=data[@"boxs"];
    if(![raw isKindOfClass:NSArray.class]||![raw count]||[raw count]>64)return nil;
    NSMutableArray *ready=[NSMutableArray new];NSMutableDictionary *states=[NSMutableDictionary new];BOOL done=[raw count]==8;
    for(id row in raw){
        if(![row isKindOfClass:NSDictionary.class])return nil;
        NSNumber *box=LPNumber(row[@"box_id"]),*status=LPNumber(row[@"status"]);
        if (!box || !status || states[box.stringValue]) return nil;
        NSString *key=box.stringValue;states[key]=status;

        if(status.longLongValue==2)[ready addObject:key];
        if(status.longLongValue!=3)done=NO;
    }

    if (states[@"0"]) {
        if ([raw count]!=8) return nil;
        for (NSUInteger i=1;i<8;i++) if (!states[@(i).stringValue]) return nil;
    }
    NSMutableDictionary *state=[@{@"ready":ready,@"states":states,@"done":@(done)} mutableCopy];
    if (data[@"total_score"]) {
        NSNumber *total=LPNumber(data[@"total_score"]);
        if (total) state[@"total"]=total;
        else if (done) state[@"invalidTotal"]=@YES;
        else return nil;
    }
    return [state copy];
}
NSNumber *DY778LivePointsReceipt(id response,NSString *boxID){
    if (![boxID isKindOfClass:NSString.class] || !boxID.length) return nil;
    NSDictionary *state=DY778LivePointsParse(response);NSNumber *score=LPNumber(LPBody(response)[@"score"]);
    if(!score||[state[@"invalidTotal"] boolValue]||score.longLongValue>1000000||[state[@"states"][boxID] integerValue]!=3)return nil;
    return score;
}

NSString *DY778LivePointsDay(NSDate *date){NSDateFormatter *f=[NSDateFormatter new];f.locale=[[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];f.calendar=[[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];f.timeZone=[NSTimeZone timeZoneForSecondsFromGMT:8*3600];f.dateFormat=@"yyyy-MM-dd";return [f stringFromDate:date];}
