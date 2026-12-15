// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LampModel.h"
#import <objc/runtime.h>
#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include <limits.h>

id DY778LampValue(id object,NSString *key) {
    if (!object || object==NSNull.null) return nil;
    @try {
        if ([object isKindOfClass:NSDictionary.class]) return object[key];
        return [object respondsToSelector:NSSelectorFromString(key)] ? [object valueForKey:key] : nil;
    } @catch (__unused NSException *e) { return nil; }
}
NSString *DY778LampInteger(id value) {
    if ([value isKindOfClass:NSNumber.class] && object_getClass(value)==object_getClass(@YES)) return nil;
    NSString *s=[value isKindOfClass:NSString.class] ? value : [value isKindOfClass:NSNumber.class] ? [value stringValue] : nil;
    if (!s.length || s.length>19) return nil;
    const char *p=s.UTF8String; if (!p || strlen(p)!=s.length) return nil;
    for (const char *c=p;*c;c++) if (*c<'0' || *c>'9') return nil;
    errno=0; char *end=NULL; long long n=strtoll(p,&end,10);
    return errno==ERANGE || !end || *end || n<0 ? nil : [NSString stringWithFormat:@"%lld",n];
}
static id LMFirst(id object,NSString *a,NSString *b) { return DY778LampValue(object,a) ?: (b ? DY778LampValue(object,b) : nil); }
static NSDictionary *LMDictionary(id raw) {
    if ([raw isKindOfClass:NSDictionary.class]) return raw;
    if (![raw isKindOfClass:NSString.class] || [raw length]>16384) return nil;
    id decoded=[NSJSONSerialization JSONObjectWithData:[raw dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    return [decoded isKindOfClass:NSDictionary.class] ? decoded : nil;
}
static BOOL LMZero(id value) {
    return [value isKindOfClass:NSNumber.class] ? [value doubleValue]==0 : [DY778LampInteger(value) isEqual:@"0"];
}
static NSDictionary *LMTask(id raw) {
    if (![raw isKindOfClass:NSDictionary.class]) return nil;
    NSMutableDictionary *out=[NSMutableDictionary new];
    for (NSArray *pair in @[@[@"type",@"task_type"],@[@"status",@"status"],@[@"completed",@"completed_num"],@[@"total",@"total_num"]]) {
        NSString *n=DY778LampInteger(raw[pair[1]]);
        if (!n && [pair[0] isEqual:@"completed"]) n=DY778LampInteger(raw[@"compeleted_num"]);
        if (!n) return nil; out[pair[0]]=n;
    }
    NSDictionary *button=LMDictionary(raw[@"button"]); if (!button) return nil;
    for (NSArray *pair in @[@[@"button",@"button_type"],@[@"remain",@"remain_amount"],@[@"gift",@"gift_id"],@[@"price",@"gift_coin_count"]]) {
        NSString *n=DY778LampInteger(button[pair[1]]); if (n) out[pair[0]]=n;
    }
    if ([button[@"gift_source"] isKindOfClass:NSString.class]) out[@"source"]=button[@"gift_source"];
    NSDictionary *extra=LMDictionary(raw[@"extra"]);
    id source=extra[@"fansclub_source"];
    if ([source isKindOfClass:NSString.class] && [source length]<=80) out[@"fansclub_source"]=source;
    return out;
}
NSDictionary *DY778LampSnapshot(id response,NSString *anchor) {
    @try {

        if (![response isKindOfClass:NSDictionary.class] || ![DY778LampInteger(response[@"status_code"]) isEqual:@"0"]) return nil;
        NSDictionary *data=LMDictionary(response[@"data"]),*club=LMDictionary(data[@"club_info"]),*user=LMDictionary(data[@"user_info"]);
        if (!data || !anchor.length || ![DY778LampInteger(club[@"anchor_id"]) isEqual:anchor]) return nil;
        NSString *status=DY778LampInteger(user[@"status"]);
        if (!status || ![@[@"0",@"1",@"2"] containsObject:status]) return nil;
        BOOL member=[status isEqual:@"1"] || [status isEqual:@"2"];

        if (!member) return @{@"status":status,@"member":@NO,@"tasks":@{},@"anchor":anchor};
        if (member && [DY778LampInteger(user[@"level"]) longLongValue]<=0 && [DY778LampInteger(user[@"participate_time"]) longLongValue]<=0) return nil;
        if (!LMZero(data[@"is_group_live"]) || !LMZero(data[@"is_chatroom"])) return nil;
        NSDictionary *group=LMDictionary(data[@"group_live_info"]);
        if (group[@"select_anchor_id"] && !LMZero(group[@"select_anchor_id"])) return nil;
        NSDictionary *info=LMDictionary(data[@"user_task"]);
        id rows=info[@"items"]; if (![rows isKindOfClass:NSArray.class] || [rows count]>64) return nil;
        NSMutableDictionary *tasks=[NSMutableDictionary new];
        for (id raw in rows) {
            NSString *type=DY778LampInteger(DY778LampValue(raw,@"task_type"));
            if (![type isEqual:@"1"]) continue;
            if (tasks[type]) return nil;
            NSDictionary *task=LMTask(raw); if (!task) return nil; tasks[type]=task;
        }
        NSMutableDictionary *result=[@{@"status":status,@"member":@(member),@"tasks":tasks,@"anchor":anchor} mutableCopy];
        NSString *buff=DY778LampInteger(info[@"buff_level"]); if (buff) result[@"buff"]=buff;
        NSDictionary *extra=LMDictionary(data[@"extra"]);
        id giftExtra=extra[@"fansclub_send_gift"]; NSDictionary *parsed=LMDictionary(giftExtra);
        if ([giftExtra isKindOfClass:NSString.class] && LMZero(parsed[@"is_chat_room"]) && LMZero(parsed[@"is_group_live"]) && LMZero(parsed[@"selected_anchor_id"]))
            result[@"fansclub_send_gift"]=giftExtra;
        return result;
    } @catch (__unused NSException *e) { return nil; }
}
BOOL DY778LampTaskDone(NSDictionary *snapshot,NSInteger type) {
    NSDictionary *t=snapshot[@"tasks"][[NSString stringWithFormat:@"%ld",(long)type]];
    return t && [t[@"status"] isEqual:@"3"] && [t[@"total"] longLongValue]>0 &&
        [t[@"completed"] longLongValue]>=[t[@"total"] longLongValue] && [t[@"remain"] isEqual:@"0"] && [t[@"button"] isEqual:@"0"];
}
NSDictionary *DY778LampTask(NSDictionary *snapshot,NSInteger type) {
    if (![snapshot[@"member"] boolValue] || type!=1) return nil;
    if (![snapshot[@"status"] isEqual:@"1"]) return nil;
    NSDictionary *t=snapshot[@"tasks"][[NSString stringWithFormat:@"%ld",(long)type]];
    if (![t[@"status"] isEqual:@"2"] || ![t[@"completed"] isEqual:@"0"] || ![t[@"total"] isEqual:@"1"] ||
        ![t[@"button"] isEqual:@"1"] || ![t[@"remain"] isEqual:@"1"] || ![t[@"source"] isEqual:@"fansClub"] ||
        [t[@"gift"] longLongValue]<=0 || ![t[@"price"] isEqual:@"1"]) return nil;
    if (type==1 && (!snapshot[@"fansclub_send_gift"] || !snapshot[@"buff"])) return nil;
    return t;
}
NSDictionary *DY778LampGiftParameters(NSDictionary *snapshot,NSDictionary *task) {
    if (!task || ![DY778LampTask(snapshot,[task[@"type"] integerValue]) isEqual:task]) return nil;
    NSMutableDictionary *extra=[@{@"task_type":@([task[@"type"] longLongValue]),@"total_count":@1,@"ds_alert_controller":@1,
        @"release":@"1.0.1.936"} mutableCopy];
    if ([task[@"type"] isEqual:@"1"]) {
        extra[@"fansclub_send_gift"]=snapshot[@"fansclub_send_gift"];
        extra[@"growth_task"]=@{@"send_source":@"fansClub"};
    }

    NSMutableDictionary *params=[@{@"extra":extra,@"total_price":@([task[@"price"] longLongValue])} mutableCopy];
    if ([task[@"type"] isEqual:@"1"]) params[@"buff_level"]=@([snapshot[@"buff"] longLongValue]);
    return params;
}
static NSString *LMField(id object,NSString *key,NSString *json,NSString *hasKey) {
    if ([object isKindOfClass:NSDictionary.class]) return DY778LampInteger(LMFirst(object,key,json));
    id flag=DY778LampValue(object,hasKey);
    if ([flag isKindOfClass:NSNumber.class] && ![flag boolValue]) return nil;
    NSString *value=DY778LampInteger(DY778LampValue(object,key));

    return [flag boolValue] || [value longLongValue]>0 || [DY778LampValue(object,key) isKindOfClass:NSString.class] ? value : nil;
}
NSNumber *DY778LampWalletBalance(id response,NSString *account) {
    id data=nil;
    if ([response isKindOfClass:NSDictionary.class]) data=response[@"data_p"] ?: response[@"data"];
    else if ([DY778LampValue(response,@"hasData_p") boolValue]) data=DY778LampValue(response,@"data_p");
    if (![LMField(data,@"userId",@"user_id",@"hasUserId") isEqual:account]) return nil;
    NSString *tenths=LMField(data,@"diamondX10",@"diamond_x10",@"hasDiamondX10");
    NSString *whole=LMField(data,@"diamond",@"diamond",@"hasDiamond");
    if (tenths) {
        if (whole && [tenths longLongValue]/10!=[whole longLongValue]) return nil;
        return @([tenths longLongValue]);
    }
    return whole && [whole longLongValue]<=LLONG_MAX/10 ? @([whole longLongValue]*10) : nil;
}
NSNumber *DY778LampReceiptBalance(id response,NSString *gift) {
    if (![LMField(response,@"giftId",@"gift_id",@"hasGiftId") isEqual:gift]) return nil;
    NSString *left=LMField(response,@"leftDeciDiamond",@"left_deci_diamond",@"hasLeftDeciDiamond");
    NSString *whole=LMField(response,@"leftDiamond",@"left_diamond",@"hasLeftDiamond");
    if (left) {
        if (whole && [left longLongValue]/10!=[whole longLongValue]) return nil;
        return @([left longLongValue]);
    }
    return whole && [whole longLongValue]<=LLONG_MAX/10 ? @([whole longLongValue]*10) : nil;
}
NSNumber *DY778LampActualCost(NSNumber *before,NSNumber *receipt,NSNumber *after,long long quote,BOOL uncontended) {
    if (!uncontended || !before || !receipt || !after || quote<=0 || quote>INT_MAX || ![receipt isEqual:after]) return nil;
    long long b=before.longLongValue,a=after.longLongValue;
    if (b<0 || a<0 || b<a || b-a>quote*10) return nil;
    return @(b-a);
}
NSString *DY778LampCostText(long long tenths) {
    return tenths%10 ? [NSString stringWithFormat:@"%lld.%lld",tenths/10,tenths%10] : [NSString stringWithFormat:@"%lld",tenths/10];
}
