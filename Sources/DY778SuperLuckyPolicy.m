// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778SuperLuckyPolicy.h"
#include <math.h>
#include <string.h>

static NSDictionary *SLPDict(id value) { return [value isKindOfClass:NSDictionary.class] ? value : nil; }
static NSString *SLPText(id value,NSUInteger limit) {
    return [value isKindOfClass:NSString.class] && [value length] && [value length]<=limit &&
        ![value isEqual:@"<redacted>"] ? [value copy] : nil;
}
static NSString *SLPID(id value) {
    if ([value isKindOfClass:NSNumber.class]) {
        const char *type=[value objCType]; if (!type || !*type || !strchr("sSiIlLqQ",*type)) return nil;
        value=[value stringValue];
    }
    NSString *text=SLPText(value,32); if (!text) return nil;
    BOOL positive=NO;
    for (NSUInteger i=0;i<text.length;i++) { unichar c=[text characterAtIndex:i]; if(c<'0'||c>'9') return nil; positive|=c!='0'; }
    return positive ? text : nil;
}
static BOOL SLPInteger(id value,long long *result) {
    if (![value isKindOfClass:NSNumber.class] || [value class]==[@(YES) class]) return NO;
    double number=[value doubleValue];
    if (!isfinite(number) || number<-2147483648.0 || number>2147483647.0 || floor(number)!=number) return NO;
    if (result) *result=[value longLongValue]; return YES;
}
static BOOL SLPBoolean(id value,BOOL *result) {
    if (![value isKindOfClass:NSNumber.class]) return NO;
    const char *type=[value objCType]; if (!type || !*type || !strchr("cCsSiIlLqQB",*type)) return NO;
    long long number=[value longLongValue]; if (number!=0 && number!=1) return NO;
    if (result) *result=number==1; return YES;
}
static BOOL SLPEmpty(id value) {
    return !value || value==NSNull.null || ([value isKindOfClass:NSString.class] && ![value length]) ||
        (([value isKindOfClass:NSArray.class] || [value isKindOfClass:NSDictionary.class]) && ![value count]);
}
static BOOL SLPTimeValue(id value,NSTimeInterval *result) {
    if (![value isKindOfClass:NSNumber.class] || [value class]==[@(YES) class]) return NO;
    double number=[value doubleValue];
    if (!isfinite(number) || number<=0 || number>=1e12 || floor(number)!=number) return NO;
    if (result) *result=number; return YES;
}
static BOOL SLPPaidText(NSString *text) {
    if (!text.length) return NO;
    for (NSString *word in @[@"支付",@"付款",@"付费",@"购买",@"下单",@"消费",@"充值",@"送礼",@"赠送礼物",@"抖币",@"钻石",@"开通会员",@"灯牌",@"粉丝牌"])
        if ([text rangeOfString:word].location!=NSNotFound) return YES;
    return NO;
}
static NSString *SLPReasonText(NSString *reason) {
    return [@{
        @"invalid-detail":@"活动详情不完整，已跳过",@"scope-mismatch":@"活动与当前直播间不一致，已跳过",
        @"unverified-response":@"尚无可信的成功详情，已跳过",@"missing-participation-state":@"是否已参与尚未明确，已跳过",
        @"invalid-clock":@"当前时间尚未确认，已跳过",@"missing-deadline":@"开奖时间尚未确认，已跳过",
        @"expired":@"活动已到开奖时间",@"missing-tasks":@"完整参与条件尚未取得，已跳过",
        @"invalid-task":@"参与任务字段不完整，已跳过",@"duplicate-task":@"任务标识重复，已跳过",
        @"unknown-task-state":@"任务状态尚未适配，已跳过",@"unsupported-task":@"存在尚未适配的任务，已跳过",
        @"unknown-condition":@"存在尚未确认的附加条件，已跳过",@"paid-condition":@"存在支付、购买或送礼条件，已跳过",
        @"unsupported-threshold":@"附加门槛尚未逐项确认，已跳过",@"unknown-restriction":@"存在尚未确认的资格限制，已跳过",
        @"free-shop-fans-unverified":@"购物粉丝团尚未完成，且未确认可免费加入，已跳过",
        @"shop-level-unmet":@"购物粉丝团等级条件未满足，已跳过",@"invalid-shop-condition":@"购物粉丝团条件尚未确认，已跳过",
        @"watch-time-insufficient":@"剩余时间不足以完成观看任务并报名",
        @"official-time-insufficient":@"开奖剩余时间不足，请等待下一轮",
        @"watch":@"官方观看任务已开启，达标后将自动核对并参与",
        @"startWatch":@"正在开启官方观看任务",
        @"participation-unavailable":@"当前不具备参与资格，已跳过",@"joined":@"已确认参与，等待开奖",
        @"comment":@"准备发送指定评论",@"shopFans":@"准备完成已确认免费的购物粉丝团条件",@"participate":@"参与条件已完成，准备提交参与"
    } objectForKey:reason] ?: @"";
}
static BOOL SLPRoomStayText(NSString *text) {
    return [@[@"参与后请留在直播间至开奖，中途离开会失去抽奖资格哦",
        @"请勿离开直播间，否则会失去抽奖资格哦",@"参与后请留在直播间至开奖"] containsObject:text ?: @""];
}

static BOOL SLPPaidFields(NSDictionary *dict) {
    for (NSString *key in @[@"price",@"fee",@"amount",@"cost",@"pay_amount",@"join_price",@"join_cost",@"required_amount",@"diamond_count",@"gift_count"]) {
        id value=[dict objectForKey:key]; long long number=0;
        if (!SLPEmpty(value) && (!SLPInteger(value,&number) || number!=0)) return YES;
    }
    for (NSString *key in @[@"need_pay",@"requires_payment",@"need_purchase",@"need_gift"]) {
        id value=[dict objectForKey:key]; BOOL flag=NO;
        if (!SLPEmpty(value) && (!SLPBoolean(value,&flag) || flag)) return YES;
    }
    return NO;
}
static NSDictionary *SLPRoute(id input,BOOL outer) {
    NSDictionary *route=SLPDict(input); if (route) return route;
    NSString *text=SLPText(input,32768); if (!text) return nil;
    if (outer) {

        NSString *prefix=@"sslocal://webcast_lynxview?";
        if (![text hasPrefix:prefix] || [text containsString:@"#"]) return nil;
        NSArray *pairs=[[text substringFromIndex:prefix.length] componentsSeparatedByString:@"&"];
        if (pairs.count>64) return nil;
        NSMutableDictionary *query=[NSMutableDictionary new];
        for (NSString *pair in pairs) {
            NSRange equal=[pair rangeOfString:@"="]; if (equal.location==NSNotFound) return nil;
            NSString *key=[[pair substringToIndex:equal.location] stringByRemovingPercentEncoding];
            NSString *value=[[pair substringFromIndex:NSMaxRange(equal)] stringByRemovingPercentEncoding];
            if (!key.length || !value || [query objectForKey:key]) return nil;
            [query setObject:value forKey:key];
        }
        return @{@"scheme":@"sslocal",@"route":@"webcast_lynxview",@"query":query};
    }
    NSURLComponents *parts=[NSURLComponents componentsWithString:text];
    if (!parts || parts.user || parts.password || parts.fragment || parts.port || parts.queryItems.count>64) return nil;
    NSMutableDictionary *query=[NSMutableDictionary new];
    for (NSURLQueryItem *item in parts.queryItems) {
        if (!item.name.length || [query objectForKey:item.name]) return nil;
        [query setObject:item.value ?: @"" forKey:item.name];
    }
    return @{@"scheme":parts.scheme ?: @"",@"host":parts.host ?: @"",
        @"path":parts.path ?: @"",@"query":query};
}
static BOOL SLPFreeShoppingRoute(id schema,NSString *room) {
    NSDictionary *outer=SLPRoute(schema,YES),*query=SLPDict([outer objectForKey:@"query"]);
    if (![[outer objectForKey:@"scheme"] isEqual:@"sslocal"] || ![[outer objectForKey:@"route"] isEqual:@"webcast_lynxview"] ||
        ![query count] || [query count]>64 || ![[query objectForKey:@"type"] isEqual:@"popup"] ||
        ![room isEqual:SLPID([query objectForKey:@"room_id"])] || [outer objectForKey:@"truncated"] ||
        !SLPEmpty([outer objectForKey:@"path"]) || SLPPaidFields(query)) return NO;
    NSDictionary *inner=SLPRoute([query objectForKey:@"url"],NO);
    return [[inner objectForKey:@"scheme"] isEqual:@"https"] &&
        [[inner objectForKey:@"host"] isEqual:@"lf-webcast-sourcecdn-tos.bytegecko.com"] &&
        [[inner objectForKey:@"path"] isEqual:@"/obj/byte-gurd-source/webcast/ecom/lynx/fe_lynx_ecommerce_fans_club/entrance/template.js"] &&
        ![inner objectForKey:@"truncated"] && !SLPPaidFields(SLPDict([inner objectForKey:@"query"]));
}
static BOOL SLPKnownShoppingFields(NSDictionary *fans) {
    for (id key in fans) if (![@[@"need_level",@"current_level",@"schema",@"price",@"fee",@"amount",@"cost",@"pay_amount",
        @"join_price",@"join_cost",@"required_amount",@"diamond_count",@"gift_count",@"need_pay",@"requires_payment",@"need_purchase",@"need_gift"] containsObject:key]) return NO;
    return YES;
}

static BOOL SLPTimeInsufficientButton(NSString *label) {
    NSString *text=[[label componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
    return [text isEqual:@"抽奖剩余时间不足，下次再来参与吧"] || [text isEqual:@"抽奖剩余时间不足，下次再来参与吧。"];
}
static double SLPWatchSeconds(NSString *desc) {
    NSString *text=[[desc componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
    if (![text hasPrefix:@"观看直播"] || ![text hasSuffix:@"分钟"] || text.length<7 || text.length>10) return 0;
    NSString *digits=[text substringWithRange:NSMakeRange(4,text.length-6)];
    NSUInteger minutes=0;
    for (NSUInteger i=0;i<digits.length;i++) {
        unichar c=[digits characterAtIndex:i]; if (c<'0' || c>'9') return 0;
        minutes=minutes*10+(c-'0');
    }
    return minutes>0 && minutes<=1440 ? minutes*60 : 0;
}
NSDictionary *DY778SLParticipationPlan(id input,NSString *roomID,NSString *activityID,NSTimeInterval now,NSTimeInterval serverTime) {
    return DY778SLParticipationPlanWithWatchTime(input,roomID,activityID,now,serverTime,0);
}
NSDictionary *DY778SLParticipationPlanWithWatchTime(id input,NSString *roomID,NSString *activityID,NSTimeInterval now,NSTimeInterval serverTime,NSTimeInterval watchedSeconds) {
    NSDictionary *detail=SLPDict(input);
    NSString *room=SLPID(roomID),*activity=SLPID(activityID),*actualActivity=SLPID([detail objectForKey:@"activity_id"]);
    NSString *reason=nil,*action=@"skip";
    if (!detail || detail.count>128) reason=@"invalid-detail";
    else if (!room || !activity || ![activity isEqual:actualActivity] ||
        ([detail objectForKey:@"room_id"] && ![room isEqual:SLPID([detail objectForKey:@"room_id"])])) reason=@"scope-mismatch";
    long long status=-1; BOOL failure=NO;
    id rawFailure=[detail objectForKey:@"_dy778SLResponseFailure"];
    if (rawFailure && (!SLPBoolean(rawFailure,&failure) || failure)) failure=YES;
    id truncation=[detail objectForKey:@"truncated"]; BOOL truncated=NO;
    if (truncation && (!SLPBoolean(truncation,&truncated) || truncated)) failure=YES;
    if (!reason && (!SLPInteger([detail objectForKey:@"status_code"],&status) || status!=0 || failure ||
        [[detail objectForKey:@"_dy778SLSource"] isEqual:@"page-report"] || !SLPEmpty([detail objectForKey:@"error"]))) reason=@"unverified-response";

    BOOL joined=NO,canParticipate=NO;
    BOOL participationKnown=SLPBoolean([detail objectForKey:@"has_participate"],&joined);
    long long activityStatus=0;
    if (SLPInteger([detail objectForKey:@"user_activity_status"],&activityStatus) &&
        [@[@1,@2,@7,@8,@10] containsObject:@(activityStatus)]) joined=NO;
    BOOL canKnown=SLPBoolean([detail objectForKey:@"can_participate"],&canParticipate);
    if (!reason && !participationKnown) reason=@"missing-participation-state";
    BOOL verified=!reason;
    NSTimeInterval opening=0,detailTime=0;
    BOOL validDeadline=SLPTimeValue([detail objectForKey:@"open_time"],&opening);
    BOOL validDetailTime=SLPTimeValue([detail objectForKey:@"server_time"],&detailTime);
    BOOL clockValid=isfinite(serverTime) && serverTime>=0 && serverTime<1e12;
    NSTimeInterval effective=serverTime>0 ? serverTime : now;
    clockValid=clockValid && isfinite(effective) && effective>0 && effective<1e12;

    if (clockValid && validDetailTime && detailTime>effective) effective=detailTime;

    NSMutableArray *tasks=[NSMutableArray new],*ids=[NSMutableArray new],*conditions=[NSMutableArray new];
    NSMutableSet *seen=[NSMutableSet new]; NSString *taskReason=nil,*comment=nil,*commentID=nil,*shopID=nil;
    double watchRequired=0,watchPending=0,watchRemaining=0; NSMutableArray *watchIDs=[NSMutableArray new];
    BOOL watchStarted=NO; NSDictionary *watchData=nil; NSString *watchID=nil;
    BOOL identifiersValid=YES,allFulfilled=YES; id rawTasks=[detail objectForKey:@"task_infos_v2"];
    if (![rawTasks isKindOfClass:NSArray.class] || ![rawTasks count] || [rawTasks count]>32) {
        taskReason=@"missing-tasks"; identifiersValid=NO; allFulfilled=NO;
    } else for (id raw in rawTasks) {
        NSDictionary *task=SLPDict(raw); NSString *identifier=SLPID([task objectForKey:@"task_id"]);
        NSString *desc=SLPText([task objectForKey:@"task_desc"],1024); long long type=-1,state=-1;
        BOOL knownType=SLPInteger([task objectForKey:@"task_type"],&type) && type>=0,knownState=SLPInteger([task objectForKey:@"task_state"],&state) && (state==0 || state==2 || (type==2 && state==1));
        BOOL fulfilled=knownState && state==2; allFulfilled&=fulfilled;
        if (!task || task.count>32 || !identifier || (!desc && !fulfilled) || !knownType) { if (!taskReason) taskReason=@"invalid-task"; }
        if (!knownState && !taskReason) taskReason=@"unknown-task-state";
        if (!identifier || [seen containsObject:identifier]) {
            identifiersValid=NO; if (identifier && !taskReason) taskReason=@"duplicate-task";
        } else { [seen addObject:identifier]; [ids addObject:identifier]; }
        NSString *taskComment=SLPText([SLPDict([task objectForKey:@"comment"]) objectForKey:@"text"],1024);
        if (fulfilled) {
            NSString *label=desc ?: @"已达成的参与条件";
            [tasks addObject:@{@"id":identifier ?: @"",@"type":@(type),@"state":@(state),@"desc":label,
                @"fulfilled":@(YES),@"comment":taskComment ?: @""}];
            [conditions addObject:label];
            continue;
        }
        NSString *condition=SLPText([task objectForKey:@"condition_label"],1024);
        BOOL paid=SLPPaidFields(task) || SLPPaidText(condition);

        BOOL commentDescription=type==3 && taskComment && [desc isEqual:[@"发送评论：" stringByAppendingString:taskComment]];
        if (!commentDescription && SLPPaidText(desc)) paid=YES;
        if (paid) taskReason=@"paid-condition";
        else if (!SLPEmpty([task objectForKey:@"task_thresholds"])) { if (!taskReason) taskReason=@"unsupported-threshold"; }
        else if (!SLPEmpty([task objectForKey:@"condition_label"]) && (!condition || !SLPRoomStayText(condition))) {
            if (!taskReason) taskReason=@"unknown-condition";
        }
        NSMutableDictionary *display=[@{@"id":identifier ?: @"",@"type":@(type),@"state":@(state),@"desc":desc ?: @"参与条件信息不完整",
            @"fulfilled":@(fulfilled),@"comment":taskComment ?: @""} mutableCopy];
        if (type==3) {
            if (!commentDescription && !taskReason) taskReason=@"invalid-task";
            if (!fulfilled && taskComment && !comment) { comment=taskComment; commentID=identifier; }
        } else if (type==6) {
            NSDictionary *fans=SLPDict([task objectForKey:@"shop_fans_group"]); long long needed=-1,current=-1;
            BOOL levels=SLPInteger([fans objectForKey:@"need_level"],&needed) && needed>=0 &&
                SLPInteger([fans objectForKey:@"current_level"],&current) && current>=0;
            if (![desc isEqual:@"加入购物粉丝团"] || !fans || !levels) { if (!taskReason) taskReason=@"invalid-shop-condition"; }
            else if (SLPPaidFields(fans)) taskReason=@"paid-condition";
            else if (current<needed) { if (!taskReason) taskReason=@"shop-level-unmet"; }
            else if (!fulfilled) {
                BOOL confirmedFree=needed==0 && current==0 && SLPKnownShoppingFields(fans) && SLPFreeShoppingRoute([fans objectForKey:@"schema"],room);
                if (!confirmedFree && !taskReason) taskReason=@"free-shop-fans-unverified";
                else if (confirmedFree && !shopID) shopID=identifier;
                [display setObject:@(confirmedFree) forKey:@"freeShoppingConfirmed"];
            }
            if (levels) { [display setObject:@(needed) forKey:@"needLevel"]; [display setObject:@(current) forKey:@"currentLevel"]; }
        } else if (type==2) {

            NSDictionary *watch=SLPDict([task objectForKey:@"watch"]);
            long long seconds=0,cycle=0; NSTimeInterval finish=0;
            BOOL shape=SLPInteger([watch objectForKey:@"task_time"],&seconds) && seconds>0 && seconds<=86400 && SLPWatchSeconds(desc)>0;
            double described=SLPWatchSeconds(desc);
            if (described>0 && described!=seconds) shape=NO;
            for (NSString *key in @[@"comment",@"shop_fans_group",@"fans_club",@"follow",@"gift",@"purchase"])
                if (!SLPEmpty([task objectForKey:key])) shape=NO;
            if (state==1) shape=shape && SLPTimeValue([watch objectForKey:@"finish_time"],&finish) &&
                SLPInteger([watch objectForKey:@"report_cycle"],&cycle) && cycle>0 && cycle<=86400 &&
                SLPID([detail objectForKey:@"task_activity_id"])!=nil;
            if (!shape || watchID) { if (!taskReason) taskReason=@"invalid-task"; }
            else {
                watchRequired=seconds; watchID=identifier; watchData=watch;
                if (!fulfilled) {
                    watchPending=seconds; watchStarted=state==1;
                    watchRemaining=watchStarted ? MAX(0,finish-effective) : seconds;
                }
                if (identifier) [watchIDs addObject:identifier];
                [display setObject:@(seconds) forKey:@"watchRequiredSeconds"];
            }
        } else if (!taskReason) taskReason=@"unsupported-task";
        [tasks addObject:[display copy]]; [conditions addObject:[display objectForKey:@"desc"]];
    }
    NSString *conditionLabel=SLPText([detail objectForKey:@"condition_label"],1024),*buttonLabel=SLPText([detail objectForKey:@"button_label"],1024);
    if (conditionLabel) [conditions addObject:conditionLabel];
    NSString *restriction=nil;
    if (SLPPaidFields(detail) || SLPPaidText(conditionLabel) || SLPPaidText(buttonLabel)) restriction=@"paid-condition";
    else if (!SLPEmpty([detail objectForKey:@"condition_label"]) && (!conditionLabel || !SLPRoomStayText(conditionLabel))) restriction=@"unknown-condition";
    else if (!SLPEmpty([detail objectForKey:@"shark_reason"]) || !SLPEmpty([detail objectForKey:@"user_shark_decision"])) restriction=@"unknown-restriction";

    id thresholds=[detail objectForKey:@"task_thresholds"]; BOOL thresholdsPresent=!SLPEmpty(thresholds);
    NSMutableArray *thresholdConditions=[NSMutableArray new];
    if (thresholdsPresent) {
        NSArray *items=[thresholds isKindOfClass:NSArray.class] ? thresholds : @[thresholds];
        NSUInteger count=MIN(items.count,(NSUInteger)32);
        for (NSUInteger i=0;i<count;i++) {
            NSDictionary *item=SLPDict([items objectAtIndex:i]);
            NSString *text=SLPText([item objectForKey:@"condition_label"],1024) ?: SLPText([item objectForKey:@"task_desc"],1024) ?: @"未确认的附加门槛";
            [thresholdConditions addObject:text];
            if (SLPPaidText(text) || SLPPaidFields(item)) restriction=@"paid-condition";
        }
        [conditions addObjectsFromArray:thresholdConditions];
        if (!restriction) restriction=@"unsupported-threshold";
    }
    (void)watchedSeconds;
    if (watchPending>0) joined=NO;

    BOOL watchFits=watchPending>0 && validDeadline && clockValid && opening-effective>watchRemaining+2;
    if (!reason) {
        if (joined) { action=@"joined"; reason=@"joined"; }
        else if (!clockValid) reason=@"invalid-clock";
        else if (!validDeadline) reason=@"missing-deadline";
        else if (effective>=opening) { action=@"expired"; reason=@"expired"; }
        else if (SLPTimeInsufficientButton(buttonLabel)) reason=@"official-time-insufficient";
        else if (restriction) reason=restriction;
        else if (taskReason) reason=taskReason;
        else if (!canKnown) reason=@"participation-unavailable";
        else if (watchPending>0 && !watchFits) reason=@"watch-time-insufficient";
        else if (shopID) { action=@"shopFans"; reason=@"shopFans"; }
        else if (!canParticipate && watchPending<=0) reason=@"participation-unavailable";
        else if (comment) { action=@"comment"; reason=@"comment"; }
        else if (watchPending>0) { action=watchStarted ? @"watch" : @"startWatch"; reason=action; }
        else if (allFulfilled) { action=@"participate"; reason=@"participate"; }
        else reason=@"unknown-task-state";
    }
    BOOL watchAdmitted=watchPending>0 && [@[@"shopFans",@"comment",@"watch",@"startWatch"] containsObject:action];
    NSArray *completeIDs=identifiersValid ? [ids copy] : @[];
    NSDictionary *product=SLPDict([detail objectForKey:@"product_info"]);
    return @{@"action":action,@"reason":reason ?: @"invalid-detail",@"reasonText":SLPReasonText(reason),
        @"roomID":room ?: @"",@"activityID":activity ?: @"",@"taskActivityID":SLPID([detail objectForKey:@"task_activity_id"]) ?: @"",
        @"tasks":[tasks copy],@"conditions":[conditions copy],@"taskIDs":completeIDs,@"taskIDsCSV":[completeIDs componentsJoinedByString:@","],
        @"comment":[action isEqual:@"comment"] ? comment ?: @"" : @"",@"commentTaskID":[action isEqual:@"comment"] ? commentID ?: @"" : @"",
        @"watchRequiredSeconds":@(watchPending>0 ? watchPending : watchRequired),@"watchRemainingSeconds":@(watchRemaining),
        @"watchAdmitted":@(watchAdmitted),@"watchTaskKey":[watchIDs componentsJoinedByString:@","],
        @"watchStarted":@(watchStarted),@"watchData":watchData ?: @{},@"watchTaskID":watchID ?: @"",
        @"shopFansTaskID":[action isEqual:@"shopFans"] ? shopID ?: @"" : @"",
        @"title":SLPText([product objectForKey:@"product_name"],256) ?: @"超级福袋",@"conditionLabel":conditionLabel ?: @"",@"buttonLabel":buttonLabel ?: @"",
        @"hasParticipated":@(verified && joined),@"canParticipate":@(canKnown && canParticipate),@"complete":@(!taskReason && identifiersValid),
        @"conditionsSatisfied":@(!taskReason && !restriction && allFulfilled),@"thresholdsPresent":@(thresholdsPresent),@"thresholdsVerified":@(!thresholdsPresent),
        @"openTime":validDeadline ? @(opening) : (id)NSNull.null,@"effectiveTime":clockValid ? @(effective) : (id)NSNull.null,
        @"remainingSeconds":validDeadline && clockValid ? @(MAX(0,opening-effective)) : (id)NSNull.null};
}
