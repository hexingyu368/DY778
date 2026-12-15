// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LampNative.h"
#import "DY778LampModel.h"
#import "DY778Core.h"
#import "DY778LiveRoomContext.h"
#import <stdatomic.h>
#include <string.h>

static atomic_ulong LNMutation;
static atomic_uint LNPending;
static _Thread_local BOOL LNOwnedSend;
static BOOL LNObserved,LNWalletObserved;
static BOOL LNClassCan(Class cls,NSString *name,const char *result,NSArray *args) {
    Method method=cls ? class_getInstanceMethod(cls,NSSelectorFromString(name)) : NULL;
    if (!method || method_getNumberOfArguments(method)!=args.count+2) return NO;
    char t[80]={0}; method_getReturnType(method,t,sizeof(t)); if (!strchr(result,t[0])) return NO;
    for (NSUInteger i=0;i<args.count;i++) {
        method_getArgumentType(method,(unsigned)i+2,t,sizeof(t));
        const char *expected=[args[i] UTF8String];
        if (!strcmp(expected,"B") ? !strchr("BcC",t[0]) : strcmp(t,expected)) return NO;
    }
    return YES;
}
static NSString *LNEncoding(id object,NSString *name) {
    Method method=object ? class_getInstanceMethod(object_getClass(object),NSSelectorFromString(name)) : NULL;
    const char *raw=method ? method_getTypeEncoding(method) : NULL;
    return raw && strnlen(raw,320)<320 ? [NSString stringWithUTF8String:raw] : @"unavailable";
}
static BOOL LNCan(id object,NSString *name,const char *result,NSArray *args) {
    return object && LNClassCan(object_getClass(object),name,result,args);
}
@interface DY778LampWeakHost : NSObject
@property(nonatomic,weak) UIViewController *owner;
@end
@implementation DY778LampWeakHost @end
static id LNGet(id object,NSString *key) { return DY778LiveRoomValue(object,key); }
static NSString *LNID(id raw) { NSString *s=DY778LampInteger(raw); return s.longLongValue>0 ? s : nil; }
static NSString *LNUserID(id user) { return LNID(LNGet(user,@"userID")) ?: LNID(LNGet(user,@"idStr")) ?: LNID(LNGet(user,@"id_p")); }

static id LNForwardTarget(id object,NSString *selector) {
    SEL targetSEL=NSSelectorFromString(@"forwardingTargetForSelector:");
    id current=object; NSMutableArray *seen=[NSMutableArray new];
    for (NSUInteger depth=0;current && depth<5;depth++) {
        if ([seen indexOfObjectIdenticalTo:current]!=NSNotFound) return nil;
        [seen addObject:current];
        BOOL lookup=[selector isEqual:@"totalGiftWithId:"];
        NSArray *signature=lookup ? @[@"@"] : @[@"@",@"@",@"q",@"q",@"Q",@"@",@"@?"];
        const char *expectedResult=lookup ? "@" : "v";
        SEL candidateSEL=NSSelectorFromString(selector);Method candidate=class_getInstanceMethod(object_getClass(current),candidateSEL);
        if (candidate) {
            if (LNClassCan(object_getClass(current),selector,expectedResult,signature)) return current;

        }
        Method method=class_getInstanceMethod(object_getClass(current),targetSEL);
        if (!method || method_getNumberOfArguments(method)!=3) return nil;
        char result[32]={0},argument[32]={0};method_getReturnType(method,result,sizeof(result));method_getArgumentType(method,2,argument,sizeof(argument));
        if (result[0]!='@' || argument[0]!=':') return nil;
        current=((id (*)(id,SEL,SEL))objc_msgSend)(current,targetSEL,NSSelectorFromString(selector));
    }
    return nil;
}

static id LNRoomModel(id object,NSString *room) {
    NSMutableArray *seen=[NSMutableArray new];
    for (NSUInteger depth=0;object && depth<5;depth++) {
        if ([seen indexOfObjectIdenticalTo:object]!=NSNotFound) return nil;
        [seen addObject:object];
        NSString *declared=LNID(LNGet(object,@"roomID")) ?: LNID(LNGet(object,@"idStr"));
        if (declared && ![declared isEqual:room]) return nil;
        id nested=LNGet(object,@"roomModel");
        if (nested && nested!=object) { object=nested;continue; }
        NSString *identifier=declared ?: LNID(LNGet(object,@"id_p"));
        if ([identifier isEqual:room] && LNUserID(LNGet(object,@"owner"))) return object;
        return nil;
    }
    return nil;
}
static BOOL LNBoundToRoom(id object,NSString *room) {
    return object && room.length && (LNRoomModel(object,room)!=nil || [DY778LiveContextRoomID(object) isEqual:room]);
}

static id LNService(UIViewController *host,NSString *room,NSString *name) {
    Protocol *protocol=NSProtocolFromString(name);

    if (!protocol || !host || !room.length) return nil;
    Class cls=NSClassFromString(@"IESLiveDIManager");

    NSString *resolver=@"objectforProtocol:withContextAtttacher:";
    if (LNCan(cls,resolver,"@",@[@"@",@"@"])) {
        id found=((id (*)(id,SEL,id,id))objc_msgSend)(cls,NSSelectorFromString(resolver),protocol,host);

        if (found && (LNBoundToRoom(found,room) || [name isEqual:@"IESLiveGiftModuleGiftManagerInterface"] ||
            ([name isEqual:@"IESLiveSendGiftAPI"] && !LNGet(found,@"roomModel")))) return found;
    }
    NSMutableArray *containers=[NSMutableArray new];
    for (id source in @[host,LNGet(host,@"roomConfig") ?: NSNull.null,LNGet(host,@"containerContext") ?: NSNull.null]) {
        id di=LNGet(source,@"roomDI"); if (di && ![containers containsObject:di]) [containers addObject:di];
    }
    id context=LNGet(host,@"attachingDIContext");
    if (LNCan(cls,@"shared","@",@[])) {
        id manager=((id (*)(id,SEL))objc_msgSend)(cls,NSSelectorFromString(@"shared"));
        if (context && LNCan(manager,@"aDIForContext:","@",@[@"@"])) {
            id di=((id (*)(id,SEL,id))objc_msgSend)(manager,NSSelectorFromString(@"aDIForContext:"),context);
            if (di && ![containers containsObject:di]) [containers addObject:di];
        }
        id current=LNGet(manager,@"currentRoomDI");
        if (current && ![containers containsObject:current]) [containers addObject:current];
    }
    for (id di in containers) {

        for (NSString *selector in @[@"cacheObjectWithProtocol:",@"objectWithProtocol:"]) {
            if (!LNCan(di,selector,"@",@[@"@"])) { continue; }
            id found=((id (*)(id,SEL,id))objc_msgSend)(di,NSSelectorFromString(selector),protocol);

            if (found && (LNBoundToRoom(found,room) || [name isEqual:@"IESLiveGiftModuleGiftManagerInterface"] ||
                ([name isEqual:@"IESLiveSendGiftAPI"] && !LNGet(found,@"roomModel")))) return found;
        }
    }
    return nil;
}
NSDictionary *DY778LampNativeContext(UIViewController *owner,NSString *room) {
    @try {

        id service=LNGet(LNGet(owner,@"roomGuarder"),@"roomModel");

        if (!LNBoundToRoom(service,room)) { service=LNGet(owner,@"roomModel"); }
        if (!LNBoundToRoom(service,room)) service=LNService(owner,room,@"IESLiveRoomService");

        if (!service) service=LNGet(LNService(owner,room,@"IESLiveSendGiftAPI"),@"roomModel");

        id model=LNRoomModel(service,room);
        id user=LNGet(model,@"owner"); NSString *anchor=LNUserID(user);
        if (!anchor.length || !model) return nil;
        DY778LampWeakHost *host=[DY778LampWeakHost new]; host.owner=owner;
        return @{@"roomService":service,@"user":user,@"anchor":anchor,@"room":room,@"host":host};
    } @catch (__unused NSException *e) { return nil; }
}

static BOOL LNContextMatches(NSDictionary *context) {
    id model=LNRoomModel(context[@"roomService"],context[@"room"]);
    return model && [LNUserID(LNGet(model,@"owner")) isEqual:context[@"anchor"]] &&
        [LNUserID(context[@"user"]) isEqual:context[@"anchor"]];
}
BOOL DY778LampNativeFollowed(NSDictionary *context) {
    if (!LNContextMatches(context)) return NO;
    id owner=LNGet(LNRoomModel(context[@"roomService"],context[@"room"]),@"owner");
    id info=LNGet(owner,@"followInfo");
    NSString *status=DY778LampInteger(LNGet(info,@"followStatus"));
    return ![LNGet(info,@"invalidFollowStatus") boolValue] && ([status isEqual:@"1"] || [status isEqual:@"2"]);
}
static BOOL LNSet(id target,NSString *key,id value) {
    NSString *setter=[NSString stringWithFormat:@"set%@%@:",[[key substringToIndex:1] uppercaseString],[key substringFromIndex:1]];
    if (![target respondsToSelector:NSSelectorFromString(setter)]) return NO;
    @try { [target setValue:value forKey:key]; return [LNGet(target,key) isEqual:value]; }
    @catch (__unused NSException *e) { return NO; }
}
static char LNLoadKey;
static void LNLoadGift(id manager,NSDictionary *context,NSNumber *giftID,NSMutableDictionary *report) {
    NSString *selector=@"fetchGiftListWithLinkParams:pageType:completion:";
    report[@"gift_list_transport_ready"]=@(LNGet(manager,@"giftListInterface")!=nil);
    if (!LNCan(manager,selector,"v",@[@"@",@"@",@"@?"]) || ![report[@"gift_list_transport_ready"] boolValue]) return;
    NSString *scope=[NSString stringWithFormat:@"%@/%@/%@",DY778CurrentAccountID() ?: @"",context[@"room"],giftID];
    NSDictionary *previous=objc_getAssociatedObject(manager,&LNLoadKey);
    NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
    if ([previous[@"scope"] isEqual:scope] && now-[previous[@"time"] doubleValue]<60) { report[@"gift_list_load_requested"]=@YES;return; }
    id params=[NSClassFromString(@"IESLiveGiftListRequestParams") new];
    NSDictionary *values=@{@"roomModel":context[@"roomService"],@"toRoomModel":context[@"roomService"],
        @"toUser":context[@"user"],@"requestGiftIDs":@[giftID],@"forGiftID":giftID,@"selectedGiftID":giftID,
        @"extraParams":@{},@"fetchMomentType":@1};
    for (NSString *key in values) if (!LNSet(params,key,values[key])) {report[@"gift_list_params_missing"]=key;return;}
    id page=LNGet(manager,@"defaultPageType");
    if (!DY778LampInteger(page)) return;
    objc_setAssociatedObject(manager,&LNLoadKey,@{@"scope":scope,@"time":@(now)},OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    ((void (*)(id,SEL,id,id,id))objc_msgSend)(manager,NSSelectorFromString(selector),params,page,nil);
    report[@"gift_list_load_requested"]=@YES;
}
static NSDictionary *LNPrepare(NSDictionary *context,NSDictionary *snapshot,NSDictionary *task,BOOL inspect,NSMutableDictionary *report) {
    @try {
        if (!LNContextMatches(context)) { report[@"reason"]=@"context_mismatch"; return nil; }
        NSDictionary *params=DY778LampGiftParameters(snapshot,task);
        if (!params) { report[@"reason"]=@"task_parameters"; return nil; }
        NSMutableArray *failures=[NSMutableArray new];
        report[@"followed"]=@(DY778LampNativeFollowed(context));
        if (![report[@"followed"] boolValue]) [failures addObject:@"not_followed"];
        UIViewController *host=[(DY778LampWeakHost *)context[@"host"] owner];
        NSString *send=@"sendGiftWithGiftId:config:count:sendType:sendScene:extra:callback:";
        id apiService=LNService(host,context[@"room"],@"IESLiveSendGiftAPI");
        id api=LNForwardTarget(apiService,send);
        report[@"api_service_class"]=apiService ? NSStringFromClass(object_getClass(apiService)) : @"nil";
        report[@"api_declared_encoding"]=LNEncoding(apiService,send);
        report[@"api_resolved_encoding"]=LNEncoding(api,send);
        report[@"api_target_class"]=api ? NSStringFromClass(object_getClass(api)) : @"nil";
        if (!api) [failures addObject:apiService ? @"gift_api_signature" : @"gift_api_missing"];
        else if (!LNBoundToRoom(api,context[@"room"])) {

            BOOL bindable=!LNGet(api,@"roomModel") && object_getClass(api)==NSClassFromString(@"IESLiveSendGiftAPIImpl") &&
                LNCan(api,@"setRoomModel:","v",@[@"@"]);
            report[@"api_private_binding_available"]=@(bindable);
            if (!bindable) [failures addObject:@"gift_api_binding"];
            else if (!inspect) {
                id bound=[NSClassFromString(@"IESLiveSendGiftAPIImpl") new];
                BOOL ok=LNSet(bound,@"roomModel",context[@"roomService"]);
                for (NSString *key in @[@"attachingDIContext",@"monitor",@"certifyCenter",@"trackContext",@"sendGiftExtraParams"]) {
                    id value=[key isEqual:@"attachingDIContext"] ? LNGet(host,key) : LNGet(api,key);
                    if (value && !LNSet(bound,key,value)) ok=NO;
                }
                if (!ok || !LNBoundToRoom(bound,context[@"room"])) [failures addObject:@"gift_api_binding"];
                else api=bound;
            }
        }
        report[@"api_room_matches"]=@(LNBoundToRoom(api,context[@"room"]));
        if (!LNCan(context[@"user"],@"userID","@",@[])) [failures addObject:@"recipient_signature"];

        id managerService=LNService(host,context[@"room"],@"IESLiveGiftModuleGiftManagerInterface");
        id manager=LNForwardTarget(managerService,@"totalGiftWithId:");
        if (!manager) {
            Class cls=NSClassFromString(@"HTSLiveRoomGiftManager");
            id singleton=LNCan(cls,@"sharedManager","@",@[]) ? ((id (*)(id,SEL))objc_msgSend)(cls,NSSelectorFromString(@"sharedManager")) : nil;
            manager=LNForwardTarget(singleton,@"totalGiftWithId:");
        }
        report[@"manager_service_class"]=managerService ? NSStringFromClass(object_getClass(managerService)) : @"nil";
        report[@"manager_declared_encoding"]=LNEncoding(managerService,@"totalGiftWithId:");
        report[@"manager_resolved_encoding"]=LNEncoding(manager,@"totalGiftWithId:");
        report[@"manager_target_class"]=manager ? NSStringFromClass(object_getClass(manager)) : @"nil";
        report[@"gift_list_transport_ready"]=@(LNGet(manager,@"giftListInterface")!=nil);
        report[@"gift_list_loader_compatible"]=@(LNCan(manager,@"fetchGiftListWithLinkParams:pageType:completion:","v",@[@"@",@"@",@"@?"]));
        report[@"local_cache_loader_compatible"]=@(LNCan(manager,@"loadLocalGiftMapWithRoom:","v",@[@"@"]));
        report[@"gift_list_params_available"]=@(NSClassFromString(@"IESLiveGiftListRequestParams")!=nil);
        if (!manager) [failures addObject:@"gift_manager_missing"];
        id managerServiceRoom=LNGet(manager,@"roomModel") ?: LNGet(LNGet(manager,@"assignee"),@"roomService");
        id managerRoom=LNRoomModel(managerServiceRoom,context[@"room"]);
        BOOL roomOK=manager && (!managerServiceRoom || managerRoom);
        BOOL anchorOK=!managerServiceRoom || [LNUserID(LNGet(managerRoom,@"owner")) isEqual:context[@"anchor"]];
        report[@"manager_room_matches"]=@(managerRoom!=nil);
        report[@"manager_anchor_matches"]=@(anchorOK);
        report[@"gift_cache_path"]=managerServiceRoom ? @"room.totalGiftWithId" : @"shared.totalGiftWithId";
        if (manager && !roomOK) [failures addObject:@"manager_room_mismatch"];
        else if (manager && !anchorOK) [failures addObject:@"manager_anchor_mismatch"];
        NSNumber *giftID=@([task[@"gift"] longLongValue]);
        id gift=manager && roomOK && anchorOK ? ((id (*)(id,SEL,id))objc_msgSend)(manager,NSSelectorFromString(@"totalGiftWithId:"),giftID) : nil;

        if (!gift && manager && roomOK && anchorOK && !inspect &&
            LNCan(manager,@"loadLocalGiftMapWithRoom:","v",@[@"@"])) {
            ((void (*)(id,SEL,id))objc_msgSend)(manager,NSSelectorFromString(@"loadLocalGiftMapWithRoom:"),context[@"roomService"]);
            gift=((id (*)(id,SEL,id))objc_msgSend)(manager,NSSelectorFromString(@"totalGiftWithId:"),giftID);
            report[@"local_gift_cache_loaded"]=@YES;
        }
        if (!gift && manager && roomOK && anchorOK && !inspect) LNLoadGift(manager,context,giftID,report);
        report[@"gift_class"]=gift ? NSStringFromClass(object_getClass(gift)) : @"nil";
        report[@"task_type"]=task[@"type"] ?: @"unknown";
        report[@"expected_gift"]=task[@"gift"] ?: @"unknown";
        report[@"quoted_price"]=task[@"price"] ?: @"unknown";
        report[@"native_gift"]=LNID(LNGet(gift,@"id_p")) ?: @"unknown";
        report[@"native_price"]=DY778LampInteger(LNGet(gift,@"diamondCount")) ?: @"unknown";
        if (!gift) [failures addObject:@"gift_cache_missing"];
        else if (![report[@"native_gift"] isEqual:task[@"gift"]]) [failures addObject:@"gift_id_mismatch"];
        else if (![report[@"native_price"] isEqual:@"1"]) [failures addObject:@"gift_price_mismatch"];

        Class configClass=NSClassFromString(@"IESLiveGiveGiftConfiguration");
        NSMutableDictionary *values=[@{@"count":@1,@"toUsers":@[context[@"user"]],@"sendType":@1,
            @"params":params,@"isCombo":@NO,@"isParallel":@YES,@"isFromJSB":@YES,@"sendScene":@1,
            @"allMic":@NO,@"sendToIndependentAnchor":@NO,@"sendToGuestAnchor":@NO,@"isMultiUser":@NO,
            @"extraTrack":@{@"gift_source":@"fansClub",@"request_page":@"fansclub"}} mutableCopy];
        if (gift) values[@"gift"]=gift;
        if (params[@"buff_level"]) values[@"buffLevel"]=params[@"buff_level"];
        NSMutableSet *keys=[NSMutableSet setWithArray:values.allKeys];[keys addObject:@"gift"];
        NSMutableArray *missing=[NSMutableArray new];
        for (NSString *key in keys) {
            NSString *setter=[NSString stringWithFormat:@"set%@%@:",[[key substringToIndex:1] uppercaseString],[key substringFromIndex:1]];
            if (![configClass instancesRespondToSelector:NSSelectorFromString(setter)]) [missing addObject:key];
        }
        report[@"configuration_missing_fields"]=missing;
        if (!configClass) [failures addObject:@"configuration_missing"];
        else if (missing.count) [failures addObject:@"configuration_field"];
        report[@"failures"]=failures;
        report[@"configuration_values_verified"]=@NO;
        if (failures.count) { report[@"reason"]=failures.firstObject;return nil; }
        if (inspect) { report[@"reason"]=@"read_checks_passed";report[@"read_checks_passed"]=@YES;return nil; }
        id config=[configClass new];if (!config) { report[@"reason"]=@"configuration_missing";return nil; }
        for (NSString *key in values) if (!LNSet(config,key,values[key])) { report[@"reason"]=@"configuration_field";report[@"field"]=key;return nil; }
        report[@"reason"]=@"prepared";report[@"configuration_values_verified"]=@YES;
        NSMutableDictionary *extra=[params mutableCopy];
        [extra addEntriesFromDictionary:@{@"diamond":params[@"total_price"],@"action_type":@"click",@"to_user_type":@"anchor",
            @"gift_source_string":@"fansClub",@"gift_source_method":@"gift_source_method_unknown",
            @"gift_show_from":@"gift_show_from_unknown",@"gift_show_method":@"gift_show_method_unknown",
            @"send_gift_scene":@"send_gift_scene_unknown",@"is_first_combo":@YES}];
        return @{@"config":config,@"extra":extra,@"gift":task[@"gift"],@"api":api};
    } @catch (__unused NSException *e) { report[@"reason"]=@"native_exception";return nil; }
}
static NSDictionary *LNPreparation;
NSDictionary *DY778LampNativeLastPreparation(void) {return LNPreparation ?: @{};}
NSDictionary *DY778LampNativePrepare(NSDictionary *context,NSDictionary *snapshot,NSDictionary *task) {
    NSMutableDictionary *report=[NSMutableDictionary new];
    NSDictionary *prepared=LNPrepare(context,snapshot,task,NO,report);LNPreparation=[report copy];return prepared;
}
NSDictionary *DY778LampNativeCheck(NSDictionary *context,NSDictionary *snapshot,NSDictionary *task) {
    if (!NSThread.isMainThread) return @{@"reason":@"not_main"};
    NSMutableDictionary *report=[NSMutableDictionary new];LNPrepare(context,snapshot,task,YES,report);return [report copy];
}
NSString *DY778LampNativeIssueText(NSString *reason) {
    return @{@"context_mismatch":@"当前房间或主播信息未匹配",@"task_parameters":@"任务参数尚未齐全",
        @"not_followed":@"未关注当前主播",@"gift_api_binding":@"送礼服务房间绑定未完成",
        @"gift_api_missing":@"当前房间送礼服务未就绪",@"gift_api_signature":@"送礼服务调用方式尚未匹配",
        @"recipient_signature":@"接收主播资料尚未匹配",@"gift_manager_missing":@"当前礼物管理器未就绪",
        @"manager_room_mismatch":@"礼物管理器尚未绑定当前房间",@"manager_anchor_mismatch":@"礼物管理器主播不匹配",
        @"gift_cache_missing":@"当前任务礼物尚未载入",@"gift_id_mismatch":@"任务与缓存礼物编号不一致",
        @"gift_price_mismatch":@"任务报价与缓存礼物价格不一致",@"configuration_missing":@"送礼配置尚未就绪",
        @"configuration_field":@"送礼配置字段尚未匹配",@"native_exception":@"读取原生礼物信息失败",
        @"read_checks_passed":@"礼物与报价检查通过，仍需验证自动执行"}[reason ?: @""] ?: @"礼物准备条件尚未确认";
}
NSString *DY778LampNativeLastIssue(void) { return DY778LampNativeIssueText(LNPreparation[@"reason"]); }
BOOL DY778LampNativeSend(NSDictionary *context,NSDictionary *prepared,void (^completion)(BOOL,id,NSError *)) {
    if (!LNObserved || !LNWalletObserved || !DY778LampNativeFollowed(context) || !prepared || !completion ||
        !LNBoundToRoom(prepared[@"api"],context[@"room"]) ||
        !LNCan(prepared[@"api"],@"sendGiftWithGiftId:config:count:sendType:sendScene:extra:callback:","v",@[@"@",@"@",@"q",@"q",@"Q",@"@",@"@?"])) return NO;
    id config=prepared[@"config"],gift=LNGet(config,@"gift"),api=prepared[@"api"];
    if (![LNID(LNGet(gift,@"id_p")) isEqual:prepared[@"gift"]] ||
        ![DY778LampInteger(LNGet(gift,@"diamondCount")) isEqual:@"1"] ||
        ![DY778LampInteger(LNGet(config,@"count")) isEqual:@"1"] ||
        ![DY778LampInteger(LNGet(LNGet(config,@"params"),@"total_price")) isEqual:@"1"] ||
        ![LNUserID(LNGet(LNRoomModel(api,context[@"room"]),@"owner")) isEqual:context[@"anchor"]]) return NO;
    void (^callback)(BOOL,id,NSError *)=[completion copy];
    void (^reply)(BOOL,id,id,id)=[^(BOOL success,id data,__unused id extra,id error) {
        (void)[api class];
        callback(success,data,[error isKindOfClass:NSError.class] ? error : error ? [NSError errorWithDomain:@"DY778Lamp" code:1 userInfo:nil] : nil);
    } copy];
    BOOL previous=LNOwnedSend; LNOwnedSend=YES;
    @try {
        ((void (*)(id,SEL,id,id,long long,long long,unsigned long long,id,id))objc_msgSend)(prepared[@"api"],
            NSSelectorFromString(@"sendGiftWithGiftId:config:count:sendType:sendScene:extra:callback:"),
            @([prepared[@"gift"] longLongValue]),prepared[@"config"],1,1,1,prepared[@"extra"],reply);
        return YES;
    } @catch (__unused NSException *e) {

        callback(NO,nil,[NSError errorWithDomain:@"DY778Lamp" code:3 userInfo:nil]);
        return YES;
    } @finally { LNOwnedSend=previous; }
}
BOOL DY778LampNativeWallet(void (^completion)(id,NSError *)) {
    @try {
        id api=[NSClassFromString(@"IESLiveChargeAPIImpl") new];
        NSString *name=@"fetchLiveWalletInfoFromSituation:secUserID:extraDict:tintTags:withCompletion:";
        if (!completion || !LNCan(api,name,"v",@[@"@",@"@",@"@",@"@",@"@?"])) return NO;
        void (^callback)(id,NSError *)=[completion copy];
        void (^reply)(id,id)=[^(id response,id error) {
            (void)[api class];
            callback(response,[error isKindOfClass:NSError.class] ? error : error ? [NSError errorWithDomain:@"DY778Lamp" code:2 userInfo:nil] : nil);
        } copy];
        ((void (*)(id,SEL,id,id,id,id,id))objc_msgSend)(api,NSSelectorFromString(name),@"other",@"",@{@"retry_count":@0},@{},reply);
        return YES;
    } @catch (__unused NSException *e) { return NO; }
}
void DY778LampNativeRefreshWallet(void) {
    @try {
        Class cls=NSClassFromString(@"IESLiveWalletManager"); if (!LNCan(cls,@"sharedManager","@",@[])) return;
        id manager=((id (*)(id,SEL))objc_msgSend)(cls,NSSelectorFromString(@"sharedManager"));
        NSString *name=@"fetchLiveWalletInfoFromSituation:withCompletion:";
        if (LNCan(manager,name,"v",@[@"q",@"@?"]))
            ((void (*)(id,SEL,long long,id))objc_msgSend)(manager,NSSelectorFromString(name),11,nil);
    } @catch (__unused NSException *e) { }
}
unsigned long DY778LampNativeMutation(void) { return atomic_load(&LNMutation); }
BOOL DY778LampNativeBusy(void) { return atomic_load(&LNPending)>0; }
BOOL DY778LampNativeObserve(void) {
    if (!NSThread.isMainThread) return NO;
    if (!LNObserved) {
        Class cls=NSClassFromString(@"IESLiveSendGiftAPIImpl");
        NSString *name=@"sendGiftWithGiftId:config:count:sendType:sendScene:extra:callback:"; SEL sel=NSSelectorFromString(name);
        if (LNClassCan(cls,name,"v",@[@"@",@"@",@"q",@"q",@"Q",@"@",@"@?"])) {
            __block IMP old=NULL;
            IMP replacement=imp_implementationWithBlock(^(id receiver,id gift,id config,long long count,long long type,unsigned long long scene,id extra,void (^callback)(BOOL,id,id,id)) {
                BOOL owned=LNOwnedSend;
                if (!owned) atomic_fetch_add(&LNMutation,1);
                atomic_fetch_add(&LNPending,1);

                void (^original)(BOOL,id,id,id)=[callback copy];
                NSObject *lock=[NSObject new]; __block BOOL completed=NO;
                void (^finish)(void)=[^{ @synchronized(lock) { if (!completed) { completed=YES; atomic_fetch_sub(&LNPending,1); if (!owned) atomic_fetch_add(&LNMutation,1); } } } copy];
                void (^wrapped)(BOOL,id,id,id)=[^(BOOL ok,id data,id info,id error) { finish(); if (original) original(ok,data,info,error); } copy];
                @try { ((void (*)(id,SEL,id,id,long long,long long,unsigned long long,id,id))old)(receiver,sel,gift,config,count,type,scene,extra,wrapped); }
                @catch (NSException *e) { finish(); @throw e; }
            });
            LNObserved=DY778Hook(cls,sel,replacement,&old);
            if (!LNObserved) imp_removeBlock(replacement);
            DY778RecordHook(@"Lamp.nativeGiftObservation",LNObserved);
        }
    }
    if (!LNWalletObserved) {
        Class cls=NSClassFromString(@"IESLiveWalletManager"); NSString *name=@"setCurrentDiamondNum:"; SEL sel=NSSelectorFromString(name);
        if (LNClassCan(cls,name,"v",@[@"d"])) {
            __block IMP old=NULL; IMP replacement=imp_implementationWithBlock(^(id receiver,double value) {
                atomic_fetch_add(&LNMutation,1); ((void (*)(id,SEL,double))old)(receiver,sel,value);
            });
            LNWalletObserved=DY778Hook(cls,sel,replacement,&old); if (!LNWalletObserved) imp_removeBlock(replacement);
            DY778RecordHook(@"Lamp.nativeWalletObservation",LNWalletObserved);
        }
    }
    return LNObserved && LNWalletObserved;
}
