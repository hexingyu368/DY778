// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778DrawReminder.h"
#import "DY778SuperLuckyNative.h"
#import "DY778Core.h"
#import "DY778LiveRoomContext.h"
#import "DY778LiveTools.h"
#import "DY778LiveOverlays.h"
#import "DY778LiveIdentity.h"
#import "DY778SuperLuckyFollowScope.h"
#include <string.h>
#import <objc/runtime.h>

static NSDictionary *SLNDict(id value) { return [value isKindOfClass:NSDictionary.class] ? value : nil; }
static NSString *SLNID(id value) {
    if ([value isKindOfClass:NSNumber.class]) {
        const char *type=[value objCType];
        if (!type || !*type || !strchr("sSiIlLqQ",*type)) return nil;
        value=[value stringValue];
    }
    if (![value isKindOfClass:NSString.class] || ![value length] || [value length]>32) return nil;
    BOOL positive=NO;
    for (NSUInteger i=0;i<[value length];i++) {
        unichar c=[value characterAtIndex:i]; if (c<'0' || c>'9') return nil; positive|=c!='0';
    }
    return positive ? value : nil;
}
static id SLNJSON(id value) {
    if (![value isKindOfClass:NSString.class]) return value;
    if ([value length]>1024*1024) return nil;
    NSString *text=[value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (![text hasPrefix:@"{"] && ![text hasPrefix:@"["]) return value;
    BOOL quoted=NO,escaped=NO; NSUInteger depth=0; unichar stack[24];
    for (NSUInteger i=0;i<text.length;i++) {
        unichar c=[text characterAtIndex:i];
        if (quoted) { if (escaped) escaped=NO; else if (c=='\\') escaped=YES; else if(c=='"') quoted=NO; }
        else if(c=='"') quoted=YES;
        else if(c=='{' || c=='[') { if(depth==24) return nil; stack[depth++]=c; }
        else if(c=='}' || c==']') { if(!depth || stack[--depth]!=(c=='}' ? '{' : '[')) return nil; }
    }
    if (quoted || depth) return nil;
    return [NSJSONSerialization JSONObjectWithData:[text dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
}
static BOOL SLNBindingKey(NSString *key) {
    return [@[@"room_id",@"roomId",@"roomID",@"room_id_str",@"activity_id",@"activityId",@"activity_id_list"] containsObject:key];
}
static NSDictionary *SLNURLQuery(NSString *text,BOOL *official) {
    if (text.length>65536) return nil;
    NSString *lower=text.lowercaseString;
    BOOL wrapper=[lower hasPrefix:@"sslocal://"] || [lower hasPrefix:@"aweme://"];
    NSString *parseText=text;
    if(wrapper) {
        NSRange delimiter=[text rangeOfString:@"?"],scheme=[text rangeOfString:@"://"];
        if(delimiter.location==NSNotFound) return @{};
        NSString *route=[text substringWithRange:NSMakeRange(NSMaxRange(scheme),delimiter.location-NSMaxRange(scheme))];
        if(!route.length || [route rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"@:%#"]].location!=NSNotFound) return nil;

        parseText=[@"https://native.invalid/?" stringByAppendingString:[text substringFromIndex:NSMaxRange(delimiter)]];
    }
    NSURLComponents *url=[NSURLComponents componentsWithString:parseText];
    if (!url || !url.scheme.length || url.user.length || url.password.length || url.port) return nil;
    if (![@[@"http",@"https",@"sslocal",@"aweme"] containsObject:url.scheme.lowercaseString]) return nil;
    if (official && !wrapper && [url.scheme.lowercaseString isEqual:@"https"] &&
        [url.host.lowercaseString isEqual:@"lf-webcast-sourcecdn-tos.bytegecko.com"] &&
        ![url.percentEncodedPath containsString:@"%"] && ![url.path containsString:@"/../"]) {
        for (NSString *page in @[@"small_icon",@"bottom_more_task_panel",@"result_panel"])
            for (NSString *ext in @[@"js",@"html"])
                if ([url.path hasSuffix:[NSString stringWithFormat:@"/fe_lynx_ecommerce_lottery/%@/template.%@",page,ext]]) *official=YES;
    }
    if (url.queryItems.count>256) return nil;
    NSMutableDictionary *query=[NSMutableDictionary new];
    for (NSURLQueryItem *item in url.queryItems) {
        if (!item.value) { if(SLNBindingKey(item.name)) return nil; continue; }
        id old=[query objectForKey:item.name];
        if (old && ![old isEqual:item.value]) return nil;
        [query setObject:item.value forKey:item.name];
    }
    return query;
}
static BOOL SLNCollectSeed(id input,NSString *room,NSMutableOrderedSet *activities,NSMutableSet *listed,
    NSMutableSet *scalars,NSMutableDictionary *query,BOOL *official,NSUInteger depth,NSUInteger *budget,NSHashTable *seen) {
    if (!input || input==NSNull.null) return YES;
    if (depth>16 || !*budget) return NO; --*budget;
    id value=SLNJSON(input); if (!value) return NO;
    if ([value isKindOfClass:NSURL.class]) value=[value absoluteString];
    if ([value isKindOfClass:NSString.class]) {
        if ([value rangeOfString:@"://"].location==NSNotFound) return YES;
        BOOL recognized=NO; value=SLNURLQuery(value,&recognized);
        if (!value) return NO;
        if (recognized) *official=YES;
    }
    if (![value isKindOfClass:NSDictionary.class] && ![value isKindOfClass:NSArray.class]) return YES;
    if ([seen containsObject:value]) return NO; [seen addObject:value]; BOOL valid=YES;
    if ([value count]>256) valid=NO;
    else if ([value isKindOfClass:NSArray.class]) {
        for (id item in value) if (!SLNCollectSeed(item,room,activities,listed,scalars,query,official,depth+1,budget,seen)) { valid=NO; break; }
    } else {
        for (id key in value) {
            if (![key isKindOfClass:NSString.class]) { valid=NO; break; }
            id item=[value objectForKey:key];
            if ([@[@"room_id",@"roomId",@"roomID",@"room_id_str"] containsObject:key]) {
                if (![SLNID(item) isEqual:room]) { valid=NO; break; }
            } else if ([@[@"activity_id",@"activityId"] containsObject:key]) {
                NSString *identifier=SLNID(item); if(!identifier) { valid=NO; break; }
                [scalars addObject:identifier]; [activities addObject:identifier];
            } else if ([key isEqual:@"lottery_list"]) {
                id list=SLNJSON(item);
                if (![list isKindOfClass:NSArray.class] || ![list count] || [list count]>32) { valid=NO; break; }
                for (id member in list) {
                    NSString *identifier=SLNID([SLNDict(member) objectForKey:@"activity_id"]);
                    if (!identifier) { valid=NO; break; }
                    [listed addObject:identifier]; [activities addObject:identifier];
                    if (!SLNCollectSeed(member,room,activities,listed,scalars,query,official,depth+1,budget,seen)) { valid=NO; break; }
                }
                if (!valid) break;
            } else if ([key isEqual:@"activity_id_list"]) {
                id list=SLNJSON(item);
                if ([list isKindOfClass:NSString.class]) list=[list componentsSeparatedByString:@","];
                if (![list isKindOfClass:NSArray.class] || ![list count] || [list count]>32) { valid=NO; break; }
                for (id member in list) { NSString *identifier=SLNID(member); if(!identifier) { valid=NO; break; }
                    [listed addObject:identifier]; [activities addObject:identifier]; }
                if(!valid) break;
            } else if ([@[@"sec_shop_id",@"scene",@"extra"] containsObject:key]) {
                if ([item isKindOfClass:NSNumber.class]) item=[item stringValue];

                if ([item isKindOfClass:NSString.class] && [item length]<=8192) {
                    id old=[query objectForKey:key];
                    if(old && ![old isEqual:item]) { valid=NO; break; }
                    [query setObject:item forKey:key];
                }
            } else if (![@[@"log",@"logs",@"trace",@"tracking",@"trackParams",@"log_params",@"event_params",@"extra"] containsObject:key]) {
                if (!SLNCollectSeed(item,room,activities,listed,scalars,query,official,depth+1,budget,seen)) { valid=NO; break; }
            }
        }
    }
    [seen removeObject:value]; return valid && activities.count<=32;
}
static NSArray *SLNSeedsFromPayload(id payload,NSString *room) {
    if (!SLNID(room)) return @[];
    NSMutableOrderedSet *activities=[NSMutableOrderedSet new]; NSMutableSet *listed=[NSMutableSet new],*scalars=[NSMutableSet new];
    NSMutableDictionary *query=[NSMutableDictionary new]; BOOL official=NO; NSUInteger budget=2048;
    NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    if (!SLNCollectSeed(payload,room,activities,listed,scalars,query,&official,0,&budget,seen) || !official ||
        (listed.count ? ![scalars isSubsetOfSet:listed] : scalars.count>1)) return @[];
    NSMutableArray *result=[NSMutableArray new];
    for (NSString *activity in activities) {
        NSMutableDictionary *parameters=[query mutableCopy];
        [parameters setObject:room forKey:@"room_id"]; [parameters setObject:activity forKey:@"activity_id"];
        if (![parameters objectForKey:@"scene"]) [parameters setObject:@"1" forKey:@"scene"];
        [result addObject:@{@"roomID":room,@"activityID":activity,@"detailQuery":parameters}];
    }
    return result;
}
static NSDictionary *SLNRequestPlan(NSString *room,NSDictionary *seed,NSString *operation,NSDictionary *body) {
    NSString *activity=SLNID([seed objectForKey:@"activityID"]);
    if (!SLNID(room) || !activity || ![room isEqual:[seed objectForKey:@"roomID"]] ||
        ![@[@"detail",@"participate",@"execute_task"] containsObject:operation]) return nil;
    NSDictionary *original=SLNDict([seed objectForKey:@"detailQuery"]);
    if (([original objectForKey:@"room_id"] && ![room isEqual:SLNID([original objectForKey:@"room_id"])]) ||
        ([original objectForKey:@"activity_id"] && ![activity isEqual:SLNID([original objectForKey:@"activity_id"])])) return nil;
    NSMutableDictionary *params=[@{@"b_type_new":@2,@"sub_b_type":@3} mutableCopy];
    NSMutableDictionary *data=[NSMutableDictionary new];
    BOOL detail=[operation isEqual:@"detail"];
    if (detail) {
        if (body.count) return nil;
        for (NSString *key in @[@"scene",@"sec_shop_id",@"extra"]) {
            id value=[original objectForKey:key];
            if (value && (![value isKindOfClass:NSString.class] || [value length]>8192)) return nil;
            if (value) [params setObject:value forKey:key];
        }
        [params setObject:room forKey:@"room_id"]; [params setObject:activity forKey:@"activity_id"];
        if (![params objectForKey:@"scene"]) [params setObject:@"1" forKey:@"scene"];
    } else {
        if (!SLNDict(body)) return nil;
        if (([body objectForKey:@"room_id"] && ![room isEqual:SLNID([body objectForKey:@"room_id"])]) ||
            ([body objectForKey:@"activity_id"] && ![activity isEqual:SLNID([body objectForKey:@"activity_id"])])) return nil;
        NSSet *keys=[NSSet setWithArray:[operation isEqual:@"participate"] ?
            @[@"room_id",@"activity_id",@"task_ids",@"has_participate"] :
            @[@"room_id",@"activity_id",@"task_id",@"task_type",@"task_activity_id"]];
        for (id key in body) if (![keys containsObject:key]) return nil;
        [data addEntriesFromDictionary:body]; [data setObject:room forKey:@"room_id"]; [data setObject:activity forKey:@"activity_id"];
        if ([operation isEqual:@"participate"]) {
            id ids=[data objectForKey:@"task_ids"],participated=[data objectForKey:@"has_participate"];
            if (ids && (![ids isKindOfClass:NSString.class] || [ids length]>2048)) return nil;
            if ([ids length]) for (NSString *identifier in [ids componentsSeparatedByString:@","]) if (!SLNID(identifier)) return nil;
            if (participated && (![participated isKindOfClass:NSNumber.class] || ![@[@0,@1] containsObject:participated])) return nil;
        } else {
            if ([data objectForKey:@"task_id"] && !SLNID([data objectForKey:@"task_id"])) return nil;
            if ([data objectForKey:@"task_activity_id"] && !SLNID([data objectForKey:@"task_activity_id"])) return nil;
            id type=[data objectForKey:@"task_type"];

            if (![type isKindOfClass:NSNumber.class] || !SLNID(type) || [type longLongValue]!=6) return nil;
        }
    }
    return @{@"url":[NSString stringWithFormat:@"https://lianmengapi.snssdk.com/live/lottery/%@/",operation],
        @"method":detail ? @"GET" : @"POST",@"version":@"v1",@"params":params,@"data":data};
}
static NSError *SLNStartedError(NSError *error,BOOL started) {
    if(!error) return nil;
    NSMutableDictionary *info=[error.userInfo mutableCopy] ?: [NSMutableDictionary new];
    [info setObject:@(started) forKey:@"DY778SLNativeRequestStarted"];
    return [NSError errorWithDomain:error.domain code:error.code userInfo:info];
}
static BOOL SLNABI(NSMethodSignature *signature,const char *result,const char *arguments) {
    if (!signature || signature.numberOfArguments!=strlen(arguments)+2) return NO;
    const char *type=signature.methodReturnType; while(type && *type && strchr("rnNoORV",*type)) ++type;
    if (!type || !*type || !strchr(result,*type)) return NO;
    for (NSUInteger i=0;i<strlen(arguments);i++) {
        type=[signature getArgumentTypeAtIndex:i+2]; while(type && *type && strchr("rnNoORV",*type)) ++type;
        if (!type || *type!=arguments[i]) return NO;
        if (*type=='@' && type[1] && type[1]!='?' && type[1]!='"') return NO;
    }
    return YES;
}

static id SLNField(id object,NSString *key) {
    if (!object || object==NSNull.null || !key.length) return nil;
    @try {
        if ([object isKindOfClass:NSDictionary.class]) {
            id value=[object objectForKey:key]; return value==NSNull.null ? nil : value;
        }
        SEL selector=NSSelectorFromString(key);
        Class cls=object_getClass(object);
        Method method=class_getInstanceMethod(cls,selector);
        if (!method) {

            [object respondsToSelector:selector];
            method=class_getInstanceMethod(cls,selector);
        }
        if (method) {
            NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
            if (!SLNABI(signature,"@","") || strstr(signature.methodReturnType,"@?")) return nil;
            IMP implementation=method_getImplementation(method);
            id value=((id(*)(id,SEL))implementation)(object,selector);
            return value==NSNull.null ? nil : value;
        }

        for (NSString *name in @[key,[@"_" stringByAppendingString:key]]) {
            Ivar ivar=class_getInstanceVariable(cls,name.UTF8String);
            const char *type=ivar ? ivar_getTypeEncoding(ivar) : NULL;
            if (!type || type[0]!='@' || type[1]=='?') continue;
            id value=object_getIvar(object,ivar);
            return value==NSNull.null ? nil : value;
        }
    } @catch (__unused NSException *exception) {}
    return nil;
}
NSString *DY778SLNativeRoomTitle(UIViewController *host) {
    if (!NSThread.isMainThread || !host) return nil;
    id model=SLNField(host,@"roomModel");
    if (!model) model=SLNField(SLNField(host,@"roomGuarder"),@"room");
    id title=SLNField(model,@"title");
    if (![title isKindOfClass:NSString.class] || ![title length]) title=SLNField(SLNField(model,@"owner"),@"nickname");
    return [title isKindOfClass:NSString.class] && [title length] && [title length]<=256 ? title : nil;
}

static NSDictionary *SLNAreaPayload(id area) {
    NSMutableDictionary *fields=[NSMutableDictionary new];
    id payload=SLNField(area,@"containerPayload");
    if (payload) [fields setObject:payload forKey:@"containerPayload"];
    id info=SLNField(area,@"shortTouchInfo");
    for (NSString *key in @[@"shortTouchURL",@"shortTouchFallbackURL",@"jumpSchema",@"subItemListArray"]) {
        id value=SLNField(info,key); if (value) [fields setObject:value forKey:key];
    }
    id children=SLNField(info,@"subItemListArray");
    if ([children isKindOfClass:NSArray.class] && [children count]<=32) {
        NSMutableArray *items=[NSMutableArray new];
        for (id child in children) {
            NSMutableDictionary *item=[NSMutableDictionary new];
            for (NSString *key in @[@"shortTouchURL",@"shortTouchFallbackURL",@"jumpSchema"])
                if (SLNField(child,key)) [item setObject:SLNField(child,key) forKey:key];
            if (item.count) [items addObject:item];
        }
        [fields setObject:items forKey:@"subItemListArray"];
    }
    return fields;
}

static NSDictionary *SLNEntryPayload(id entry) {
    NSMutableDictionary *payload=[SLNAreaPayload(SLNField(entry,@"area")) mutableCopy];
    for (NSString *key in @[@"events",@"cycleEvents"]) {
        id value=SLNField(entry,key); if (value) [payload setObject:value forKey:key];
    }
    id hybrid=SLNField(entry,@"hybridView");
    for (NSString *key in @[@"url",@"sourceURL",@"initialData",@"globalProps",@"sourceData"]) {
        id value=SLNField(hybrid,key); if (value) [payload setObject:value forKey:key];
    }
    id lynx=SLNField(hybrid,@"lynxView");
    id current=SLNField(hybrid,@"getCurrentData") ?: SLNField(lynx,@"getCurrentData");
    if (SLNDict(current)) [payload setObject:current forKey:@"currentData"];
    return payload;
}
static BOOL SLNCommentDraftBlocks(BOOL editing,BOOL keyboard,id draft,NSString *text) {
    if (editing || keyboard) return YES;

    return draft && draft!=NSNull.null &&
        (![draft isKindOfClass:NSString.class] || ([draft length] && ![draft isEqual:text]));
}

BOOL DY778SLNativeOfficialPageURL(id value) {
    if ([value isKindOfClass:NSURL.class]) value=[value absoluteString];
    if (![value isKindOfClass:NSString.class]) return NO;
    BOOL official=NO;
    return SLNURLQuery(value,&official)!=nil && official;
}

static NSError *SLNError(NSInteger code,NSString *message) {
    return [NSError errorWithDomain:@"DY778.SuperLucky.Native" code:code userInfo:@{NSLocalizedDescriptionKey:message}];
}
static BOOL SLNCan(id object,NSString *selector,const char *result,const char *arguments) {
    if (!object) return NO;
    @try { SEL sel=NSSelectorFromString(selector); return [object respondsToSelector:sel] && SLNABI([object methodSignatureForSelector:sel],result,arguments); }
    @catch (__unused NSException *e) { return NO; }
}
static BOOL SLNSet(id object,NSString *key,id value) {
    if (!key.length) return NO;
    NSString *selector=[NSString stringWithFormat:@"set%@%@:",[[key substringToIndex:1] uppercaseString],[key substringFromIndex:1]];
    if (!SLNCan(object,selector,"v","@")) return NO;
    @try { ((void (*)(id,SEL,id))objc_msgSend)(object,NSSelectorFromString(selector),value); return YES; }
    @catch (__unused NSException *e) { return NO; }
}
static BOOL SLNHostCurrent(UIViewController *host,NSString *room) {
    if (!NSThread.isMainThread || !host || !SLNID(room) ||
        ![room isEqual:DY778LiveContextRoomID(host)] ||
        UIApplication.sharedApplication.applicationState!=UIApplicationStateActive ||
        host.isBeingDismissed || host.isMovingFromParentViewController) return NO;

    return DY778LiveToolsOwnerIsCurrent(host,room) ||
        (DY778LiveAssistantPanelIsPresented(host) && !DY778LiveAssistantPresentationBlocksAutomation(host));
}
static BOOL SLNCurrent(UIViewController *host,NSString *room,NSString *account) {
    return SLNHostCurrent(host,room) && !DY778LiveIdentityAutomaticActionsPaused() &&
        !DY778LiveIdentityBlocksAutomationForRoom(room) &&
        account.length && [account isEqual:DY778CurrentAccountID()];
}
static id SLNRoomModel(UIViewController *host,NSString *room) {
    for (id object in @[DY778LiveRoomValue(host,@"roomModel") ?: NSNull.null,
        DY778LiveRoomValue(DY778LiveRoomValue(host,@"roomGuarder"),@"roomModel") ?: NSNull.null,
        DY778LiveRoomValue(DY778LiveRoomValue(host,@"roomGuarder"),@"room") ?: NSNull.null,
        DY778LiveRoomValue(DY778LiveRoomValue(host,@"roomDI"),@"roomService") ?: NSNull.null]) {
        id model=DY778LiveRoomValue(object,@"roomModel") ?: object;
        if ([room isEqual:DY778LiveContextRoomID(model)]) return model;
    }
    return nil;
}
static void SLNAddSeeds(NSMutableArray *result,id payload,NSString *room) {
    for (NSDictionary *seed in SLNSeedsFromPayload(payload,room)) {
        NSUInteger index=[result indexOfObjectPassingTest:^BOOL(NSDictionary *old,NSUInteger idx,BOOL *stop) {
            return [old[@"activityID"] isEqual:seed[@"activityID"]];
        }];
        if (index==NSNotFound) [result addObject:seed];
    }
}
BOOL DY778SLNativeEntryHasActivity(UIView *entry,NSString *room) {
    return NSThread.isMainThread && [room isEqual:DY778LiveContextRoomID(SLNField(entry,@"room"))] &&
        SLNSeedsFromPayload(SLNEntryPayload(entry),room).count>0;
}
static void SLNAddEntrySeeds(NSMutableArray *result,id entry,UIViewController *host,NSString *room) {
    if (![entry isKindOfClass:NSClassFromString(@"IESLiveConfigurableShortTouchView")]) return;
    UIView *view=entry;
    if (view.window && view.window!=host.viewIfLoaded.window) return;
    if (![room isEqual:DY778LiveContextRoomID(SLNField(entry,@"room"))]) return;
    SLNAddSeeds(result,SLNEntryPayload(entry),room);
}
NSArray<NSDictionary *> *DY778SLNativeSeeds(UIViewController *host,UIView *entry,NSString *room) {
    if (!SLNHostCurrent(host,room)) return @[];
    @try {
    NSMutableArray *result=[NSMutableArray new];
    SLNAddEntrySeeds(result,entry,host,room);
    id config=SLNField(SLNRoomModel(host,room),@"shortTouchAreaConfig");
    id elements=SLNField(config,@"elements");
    id dictionary=[elements isKindOfClass:NSDictionary.class] ? elements : SLNField(elements,@"_dictionary");
    if ([dictionary isKindOfClass:NSDictionary.class] && [dictionary count]<=128)
        for (id area in [dictionary allValues]) SLNAddSeeds(result,SLNAreaPayload(area),room);

    NSMutableArray *pending=[NSMutableArray new];
    for (id loader in @[SLNField(SLNField(host,@"componentLoader"),@"realLoader") ?: NSNull.null,
        SLNField(host,@"componentLoader") ?: NSNull.null,
        SLNField(SLNField(host,@"componentProcess"),@"componentLoader") ?: NSNull.null,
        SLNField(SLNField(SLNField(host,@"componentProcess"),@"componentLoader"),@"realLoader") ?: NSNull.null]) {
        for (NSString *key in @[@"components",@"componentMaps"]) { id value=SLNField(loader,key); if (value) [pending addObject:value]; }
    }
    NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    NSUInteger budget=512;
    while(pending.count && budget--) {
        id object=pending.lastObject; [pending removeLastObject];
        if ([seen containsObject:object]) continue; [seen addObject:object];
        if ([object isKindOfClass:NSDictionary.class]) { if([object count]<=128 && pending.count+[object count]<=512) [pending addObjectsFromArray:[object allValues]]; continue; }
        if ([object isKindOfClass:NSArray.class]) { if([object count]<=128 && pending.count+[object count]<=512) [pending addObjectsFromArray:object]; continue; }
        if (![NSStringFromClass(object_getClass(object)) containsString:@"ConfigurableShortTouchFragment"]) continue;
        NSString *ownRoom=DY778LiveContextRoomID(SLNField(object,@"store"));
        if (![ownRoom isEqual:room]) continue;

        for (NSString *key in @[@"views",@"lazyViews"]) {
            id views=SLNField(object,key);
            if (![views isKindOfClass:NSDictionary.class] || [views count]>128) continue;
            for (id value in [views allValues]) {
                SLNAddEntrySeeds(result,value,host,room);
                SLNAddEntrySeeds(result,SLNField(value,@"view"),host,room);
            }
        }
        id items=SLNField(object,@"items");
        if ([items isKindOfClass:NSDictionary.class] && [items count]<=128)
            for (id area in [items allValues]) SLNAddSeeds(result,SLNAreaPayload(area),room);
    }
    return [result copy];
    } @catch(__unused NSException *e) { return @[]; }
}
static id SLNService(UIViewController *host,NSString *room,NSString *protocolName) {
    Protocol *protocol=NSProtocolFromString(protocolName); if(!protocol) return nil;
    NSMutableArray *containers=[NSMutableArray new];
    for (id source in @[host,DY778LiveRoomValue(host,@"roomConfig") ?: NSNull.null,
        DY778LiveRoomValue(host,@"containerContext") ?: NSNull.null]) {
        id di=DY778LiveRoomValue(source,@"roomDI"); if(di && ![containers containsObject:di]) [containers addObject:di];
    }
    id context=DY778LiveRoomValue(host,@"attachingDIContext"); Class managerClass=NSClassFromString(@"IESLiveDIManager");
    if(context && SLNCan(managerClass,@"shared","@","")) {
        id manager=((id (*)(id,SEL))objc_msgSend)(managerClass,NSSelectorFromString(@"shared"));
        if(SLNCan(manager,@"aDIForContext:","@","@")) {
            id di=((id (*)(id,SEL,id))objc_msgSend)(manager,NSSelectorFromString(@"aDIForContext:"),context);
            if(di && ![containers containsObject:di]) [containers addObject:di];
        }
    }
    for(id di in containers) {
        id roomService=DY778LiveRoomValue(di,@"roomService") ?: DY778LiveRoomValue(di,@"getRoomService");
        if(![room isEqual:DY778LiveContextRoomID(roomService)]) continue;
        for(NSString *sel in @[@"cacheObjectWithProtocol:",@"objectWithProtocol:"]) {
            if(!SLNCan(di,sel,"@","@")) continue;
            id service=((id (*)(id,SEL,id))objc_msgSend)(di,NSSelectorFromString(sel),protocol);
            NSString *ownRoom=DY778LiveContextRoomID(DY778LiveRoomValue(service,@"room"));
            if(service && (!ownRoom.length || [ownRoom isEqual:room])) return service;
        }
    }
    for(id di in containers) {
        for(NSString *sel in @[@"cacheObjectWithProtocol:",@"objectWithProtocol:"]) {
            if(!SLNCan(di,sel,"@","@")) continue;
            id service=((id (*)(id,SEL,id))objc_msgSend)(di,NSSelectorFromString(sel),protocol);
            NSString *ownRoom=DY778LiveContextRoomID(DY778LiveRoomValue(service,@"room"));
            if(service && (!ownRoom.length || [ownRoom isEqual:room])) return service;
        }
    }
    Class attacherManager=NSClassFromString(@"IESLiveDIManager");
        if(SLNCan(attacherManager,@"objectforProtocol:withContextAtttacher:",@"@",@"@@")) {
            @try {
                id service=((id (*)(id,SEL,id,id))objc_msgSend)(attacherManager,
                    NSSelectorFromString(@"objectforProtocol:withContextAtttacher:"),protocol,host);
                NSString *ownRoom=DY778LiveContextRoomID(DY778LiveRoomValue(service,@"room"));
                if(service && (!ownRoom.length || [ownRoom isEqual:room])) return service;
            } @catch(__unused NSException *e) {}
        }
    return nil;
}
@interface DY778SLNativeCall : NSObject
@property(nonatomic,weak) UIViewController *host;
@property(nonatomic,copy) NSString *room;
@property(nonatomic,copy) NSString *account;
@property(nonatomic,copy) DY778SLNativeResponse response;
@property(nonatomic,strong) id keeper;
@property(nonatomic) BOOL finished;
@property(nonatomic) BOOL started;
- (void)finish:(NSDictionary *)response error:(NSError *)error;
@end
@implementation DY778SLNativeCall
- (void)finish:(NSDictionary *)response error:(NSError *)error {
    if(!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ [self finish:response error:error]; }); return; }
    if(self.finished) return; self.finished=YES;
    if(!SLNCurrent(self.host,self.room,self.account)) { response=nil; error=SLNError(2,@"直播间或账号已切换"); }
    DY778SLNativeResponse callback=self.response; self.response=nil; self.keeper=nil;
    if(callback) callback(response,SLNStartedError(error,self.started));
}
@end
static DY778SLNativeCall *SLNCall(UIViewController *host,NSString *room,DY778SLNativeResponse completion) {
    DY778SLNativeCall *call=[DY778SLNativeCall new]; call.host=host; call.room=room; call.account=DY778CurrentAccountID(); call.response=completion;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,20*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        [call finish:nil error:SLNError(3,@"请求超时，等待核对参与结果")];
    });
    return call;
}
NSDictionary *DY778SLNativeTaskContext(UIViewController *host,NSString *room,NSString *account) {
    id owner=DY778LiveRoomValue(SLNRoomModel(host,room),@"owner");
    NSString *uid=SLNID(DY778LiveRoomValue(owner,@"idStr")) ?: SLNID(DY778LiveRoomValue(owner,@"id_p")) ?:
        SLNID(DY778LiveRoomValue(owner,@"userID"));
    if (!uid.length || !room.length || !account.length) return nil;
    NSMutableDictionary *context=[@{@"owner":uid,@"room":room,@"account":account} mutableCopy];
    NSString *sec=SLNID(DY778LiveRoomValue(owner,@"secUid")) ?: SLNID(DY778LiveRoomValue(owner,@"secUserID"));
    if (sec.length) context[@"sec_owner"]=sec;

    return context;
}
BOOL DY778SLNativeRequest(UIViewController *host,NSString *room,NSDictionary *seed,NSString *operation,NSDictionary *body,DY778SLNativeResponse completion) {
    if(!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ if(completion) completion(nil,SLNStartedError(SLNError(1,@"原生调用必须在主线程开始"),NO)); }); return NO; }
    DY778SLNativeCall *call=SLNCall(host,room,completion);
    if(!SLNCurrent(host,room,call.account)) { [call finish:nil error:SLNError(2,@"当前直播间暂不可参与")]; return NO; }
    NSDictionary *plan=SLNRequestPlan(room,seed,operation,body);
    if(!plan) { [call finish:nil error:SLNError(4,@"活动或任务参数不完整")]; return NO; }
    id previousContext=DY778SLPushTaskContext(DY778SLNativeTaskContext(host,room,call.account));
    @try {
        Class requesterClass=NSClassFromString(@"IESLiveCommonNetworkRequester"),modelClass=NSClassFromString(@"IESLiveJSNetworkJsonRequest");
        id requester=[requesterClass new],model=[modelClass new];
        if(!SLNCan(requester,@"request:numToString:callback:","v","@B@")) {
            [call finish:nil error:SLNError(5,@"当前版本的原生请求接口未就绪")]; return NO;
        }
        for(NSString *key in plan) if(!SLNSet(model,key,plan[key])) {
            [call finish:nil error:SLNError(5,@"当前版本的请求参数接口不匹配")]; return NO;
        }
        call.keeper=@[requester,model];
        void (^callback)(long long,NSDictionary *)=^(long long bridgeCode,NSDictionary *envelope) {
            NSDictionary *raw=SLNDict(SLNJSON([SLNDict(envelope) objectForKey:@"raw"]));
            if(!raw && SLNDict(envelope)[@"status_code"]) raw=SLNDict(envelope);
            NSError *error=raw ? nil : SLNError(bridgeCode ?: 6,@"服务器未返回完整活动数据");
            [call finish:raw error:error];
        };
        if(!SLNCurrent(host,room,call.account)) { [call finish:nil error:SLNError(2,@"直播间或账号已切换")]; return NO; }
        call.started=YES;

        ((void (*)(id,SEL,id,BOOL,id))objc_msgSend)(requester,NSSelectorFromString(@"request:numToString:callback:"),model,NO,callback);
        return YES;
    } @catch(__unused NSException *e) { [call finish:nil error:SLNError(5,@"原生请求接口暂不可用")]; return NO; }
    @finally { DY778SLRestoreTaskContext(previousContext); }
}
BOOL DY778SLNativeWatchHandoff(UIViewController *host,NSString *room,NSDictionary *seed,NSDictionary *body,DY778SLNativeResponse completion) {
    NSString *account=DY778CurrentAccountID(),*task=SLNID(body[@"task_id"]),*taskActivity=SLNID(body[@"task_activity_id"]);
    NSDictionary *watch=SLNDict(body[@"watch"]); id duration=watch[@"task_time"],cycle=watch[@"report_cycle"];
    BOOL valid=SLNCurrent(host,room,account) && [seed[@"roomID"] isEqual:room] && SLNID(seed[@"activityID"]) && task && taskActivity &&
        [duration isKindOfClass:NSNumber.class] && [cycle isKindOfClass:NSNumber.class] &&
        [duration doubleValue]>0 && [duration doubleValue]<=86400 && [cycle doubleValue]>0 && [cycle doubleValue]<=86400;
    Class events=NSClassFromString(@"IESECXBridgeEvent");
    BOOL delivered=NO;
    if (valid && SLNCan(events,@"publishEventWithName:params:","Bc","@@")) {
        NSNumber *remaining=body[@"remaining"];
        double seconds=[remaining isKindOfClass:NSNumber.class] ? MAX(0,MIN([duration doubleValue],remaining.doubleValue)) : [duration doubleValue];
        NSDictionary *params=@{@"task_time":@(seconds),@"task_id":task,@"activity_id":taskActivity,
            @"report_cycle":cycle,@"activityId":seed[@"activityID"]};
        @try { delivered=((BOOL (*)(id,SEL,id,id))objc_msgSend)(events,NSSelectorFromString(@"publishEventWithName:params:"),@"ecom.lottery.task.time",params); }
        @catch (__unused NSException *e) { delivered=NO; }
    }
    if (completion) completion(@{@"success":@(delivered)},delivered ? nil : SLNStartedError(SLNError(7,@"官方观看任务计时接口未就绪"),NO));
    return delivered;
}
static BOOL SLNEditing(UIView *view,NSUInteger *budget) {
    if(!view || !*budget || view.hidden) return NO; --*budget;
    if(([view isKindOfClass:UITextView.class] || [view isKindOfClass:UITextField.class]) && view.isFirstResponder) return YES;
    for(UIView *child in view.subviews) if(SLNEditing(child,budget)) return YES;
    return NO;
}
BOOL DY778SLNativeComment(UIViewController *host,NSString *room,NSString *text,DY778SLNativeActionResponse completion) {
    if(!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ if(completion) completion(NO,SLNStartedError(SLNError(1,@"原生调用必须在主线程开始"),NO)); }); return NO; }
    DY778SLNativeCall *call=SLNCall(host,room,^(NSDictionary *result,NSError *error) { if(completion) completion([result[@"success"] boolValue] && !error,error); });
    if(!SLNCurrent(host,room,call.account) || ![text isKindOfClass:NSString.class] || !text.length || text.length>500) {
        [call finish:nil error:SLNError(7,@"当前直播间或评论口令不可用")]; return NO;
    }
    id previousContext=DY778SLPushTaskContext(DY778SLNativeTaskContext(host,room,call.account));
    @try {
        id service=SLNService(host,room,@"IESLiveCommentService");
        id injector=DY778LiveRoomValue(service,@"injector"),store=DY778LiveRoomValue(injector,@"store");
        id sender=nil; NSInteger path=-1;
        for(id candidate in @[service ?: NSNull.null,injector ?: NSNull.null,store ?: NSNull.null]) {
            if(candidate==NSNull.null) continue;
            if(SLNCan(candidate,@"sendComment:commentContext:completion:","v","@@@")) { sender=candidate; path=0; break; }
            if(path<0 && SLNCan(candidate,@"sendComment:enterSource:requestSource:trackParams:completion:","v","@q@@@")) { sender=candidate; path=1; }
            else if(path<0 && SLNCan(candidate,@"sendCommentWithCommentContext:completion:","v","@@")) { sender=candidate; path=2; }
        }
        if(!sender) { [call finish:nil error:SLNError(8,@"本场评论服务尚未就绪")]; return NO; }
        for(id object in @[service,injector ?: NSNull.null,store ?: NSNull.null])
            for(NSString *key in @[@"commentForbidden",@"isBanned",@"isForbidden",@"disableComment",@"disableInputComment"])
                if([DY778LiveRoomValue(object,key) boolValue]) { [call finish:nil error:SLNError(9,@"本场限制评论，已跳过口令")]; return NO; }
        NSUInteger budget=250;
        if(SLNCommentDraftBlocks(SLNEditing(host.viewIfLoaded,&budget) || [DY778LiveRoomValue(service,@"isFirstResponder") boolValue],
            [DY778LiveRoomValue(injector,@"keyboardShown") boolValue],
            DY778LiveRoomValue(DY778LiveRoomValue(injector,@"commentContext"),@"plainText"),text)) {
            [call finish:nil error:SLNError(10,@"正在编辑评论，已保留草稿")]; return NO;
        }
        id context=nil;
        if(path!=1) {
            Class contextClass=NSClassFromString(@"IESLiveCommentContext");
            SEL initSelector=NSSelectorFromString(@"initWithState:enterSource:type:");
            id allocated=contextClass ? [contextClass alloc] : nil;
            if(!allocated || !SLNCan(allocated,@"initWithState:enterSource:type:","@","qqq")) {
                [call finish:nil error:SLNError(8,@"本场评论服务尚未就绪")]; return NO;
            }
            context=((id (*)(id,SEL,long long,long long,long long))objc_msgSend)(allocated,initSelector,0,0,0);
            BOOL valid=DY778Write(context,@"publicScreenID",@(-1));
            valid=DY778Write(context,@"publicScreenType",@0) && valid;
            valid=DY778Write(context,@"currentState",@1) && valid;
            valid=DY778Write(context,@"plainText",text) && valid;
            valid=DY778Write(context,@"displayedText",[[NSAttributedString alloc] initWithString:text]) && valid;
            if(!valid) { [call finish:nil error:SLNError(8,@"本场评论服务尚未就绪")]; return NO; }
        }
        call.keeper=context ? @[sender,context] : sender;
        void (^callback)(BOOL)=^(BOOL success) {
            [call finish:@{@"success":@(success)} error:success ? nil : SLNError(11,@"评论未发送成功")];
        };
        if(!SLNCurrent(host,room,call.account)) { [call finish:nil error:SLNError(2,@"直播间或账号已切换")]; return NO; }
        call.started=YES;
        if(path==0) ((void (*)(id,SEL,id,id,id))objc_msgSend)(sender,NSSelectorFromString(@"sendComment:commentContext:completion:"),text,context,callback);
        else if(path==2) ((void (*)(id,SEL,id,id))objc_msgSend)(sender,NSSelectorFromString(@"sendCommentWithCommentContext:completion:"),context,callback);
        else ((void (*)(id,SEL,id,long long,id,id,id))objc_msgSend)(sender,
            NSSelectorFromString(@"sendComment:enterSource:requestSource:trackParams:completion:"),text,42,@"super_lottery",
            @{@"request_source":@"super_lottery",@"request_page":@""},callback);
        return YES;
    } @catch(__unused NSException *e) { [call finish:nil error:SLNError(8,@"评论接口暂不可用")]; return NO; }
    @finally { DY778SLRestoreTaskContext(previousContext); }
}
id DY778SLNativeGroupFragment(UIViewController *host,NSString *room) {
    if (!SLNCurrent(host,room,DY778CurrentAccountID())) return nil;
    NSMutableArray *pending=[NSMutableArray new];
    for (id loader in @[SLNField(host,@"componentLoader") ?: NSNull.null,
        SLNField(SLNField(host,@"componentLoader"),@"realLoader") ?: NSNull.null,
        SLNField(SLNField(host,@"componentProcess"),@"componentLoader") ?: NSNull.null,
        SLNField(SLNField(SLNField(host,@"componentProcess"),@"componentLoader"),@"realLoader") ?: NSNull.null])
        for (NSString *key in @[@"components",@"componentMaps"]) if (SLNField(loader,key)) [pending addObject:SLNField(loader,key)];
    NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality]; NSUInteger budget=512;
    while (pending.count && budget--) {
        id object=pending.lastObject; [pending removeLastObject]; if ([seen containsObject:object]) continue; [seen addObject:object];
        if ([object isKindOfClass:NSDictionary.class]) { if ([object count]<=128 && pending.count+[object count]<=512) [pending addObjectsFromArray:[object allValues]]; continue; }
        if ([object isKindOfClass:NSArray.class]) { if ([object count]<=128 && pending.count+[object count]<=512) [pending addObjectsFromArray:object]; continue; }
        if (![object isKindOfClass:NSClassFromString(@"IESLiveLotteryFragment")]) continue;
        id store=SLNField(object,@"store"),lottery=SLNField(store,@"currentLottery");
        if (![room isEqual:DY778LiveContextRoomID(lottery)]) continue;
        NSDictionary *extra=SLNDict(SLNJSON(SLNField(lottery,@"extra")));
        NSDictionary *coupon=SLNDict(SLNJSON(extra[@"ecommerce_coupon"]));
        id life=coupon[@"is_life_lottery"];
        if ([life isEqual:@1] || [life isEqual:@"1"] || [life isEqual:@"true"]) return object;
    }
    return nil;
}

NSDictionary *DY778SLNativeReminderOwner(UIViewController *host,NSString *room) { return DY778DrawReminderOwner(DY778LiveRoomValue(SLNRoomModel(host,room),@"owner")); }
