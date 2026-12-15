// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778Core.h"
#import "DY778LiveTools.h"
#import "DY778LiveGuest.h"
#import "DY778LiveGuestPolicy.h"
#import "DY778LiveGuestTransport.h"
#import "DY778LiveIdentity.h"
#import "DY778LiveInfo.h"
#import "DY778LiveRoomContext.h"

static NSMutableSet<NSString *> *DY778GuestInstalled;
static char DY778GuestCookieKey;
static char DY778GuestMessageCookieKey;
static IMP DY778GuestOriginalJSON, DY778GuestOriginalJSONLevel, DY778GuestOriginalBinary;
static NSString *const DY778GuestConstructionKey=@"DY778.liveGuest.requestConstruction";

static NSString *DY778GuestCookie(void) {
    NSString *value=DY778LiveGuestNormalizeTTWID(DY778String(@"liveTools.ttwid"));

    return value.length ? [@"ttwid=" stringByAppendingString:value] : @"";
}

static BOOL DY778GuestEnabledForRequest(id url,id params) {

    if (!DY778GuestEndpoint(url)) return NO;
    NSString *room=DY778GuestRequestRoomID(url,params);
    if (DY778GuestRelationEndpoint(DY778GuestURL(url).path.lowercaseString.UTF8String) && !room.length) return NO;
    if (DY778GuestRoomOnlyEndpoint(DY778GuestURL(url).path.lowercaseString.UTF8String) && !DY778LiveIdentityHasRoom(room)) return NO;
    return DY778LiveIdentityGuestForRoom(room);
}
static BOOL DY778GuestEnabledForURL(id url) { return DY778GuestEnabledForRequest(url,nil); }

static NSDictionary *DY778GuestConstruction(id url,id params,id former) {
    id identity=former ? objc_getAssociatedObject(former,&DY778GuestCookieKey) : nil;
    if (!identity && !DY778GuestEndpoint(url)) return nil;
    NSURL *endpoint=DY778GuestURL(url);
    if (!endpoint) return nil;
    if (!identity) identity=DY778GuestEnabledForRequest(url,params) ? (id)DY778GuestCookie() : (id)NSNull.null;
    return @{@"endpoint":endpoint,@"room":DY778GuestRequestRoomID(url,params) ?: @"",@"identity":identity};
}
static id DY778GuestBeginConstruction(NSDictionary *context) {
    NSMutableDictionary *thread=NSThread.currentThread.threadDictionary;
    id previous=thread[DY778GuestConstructionKey];

    if (context) thread[DY778GuestConstructionKey]=context;
    else [thread removeObjectForKey:DY778GuestConstructionKey];
    return previous;
}
static void DY778GuestEndConstruction(id previous) {
    NSMutableDictionary *thread=NSThread.currentThread.threadDictionary;
    if (previous) thread[DY778GuestConstructionKey]=previous;
    else [thread removeObjectForKey:DY778GuestConstructionKey];
}
static void DY778GuestBindConstruction(id object,id value) {
    if (!object || objc_getAssociatedObject(object,&DY778GuestCookieKey)) return;
    NSDictionary *context=NSThread.currentThread.threadDictionary[DY778GuestConstructionKey];
    NSURL *url=DY778GuestURL(value),*endpoint=context[@"endpoint"];
    if (!url || !endpoint || ![url.host.lowercaseString isEqual:endpoint.host.lowercaseString] ||
        ![url.scheme.lowercaseString isEqual:endpoint.scheme.lowercaseString] ||
        ![url.path isEqual:endpoint.path] || ![(url.port ?: @0) isEqual:(endpoint.port ?: @0)]) return;
    NSString *room=DY778GuestRequestRoomID(value,nil),*expected=context[@"room"];
    if (room.length && expected.length && ![room isEqual:expected]) return;
    id identity=context[@"identity"];
    if (identity) objc_setAssociatedObject(object,&DY778GuestCookieKey,identity,OBJC_ASSOCIATION_RETAIN);
}
static NSString *DY778GuestCookieForURL(id object, id url) {
    DY778GuestBindConstruction(object,url);
    id pinned=objc_getAssociatedObject(object,&DY778GuestCookieKey);
    if (pinned==NSNull.null) return nil;
    if (pinned) return DY778GuestEndpoint(url) ? pinned : @"";
    if (!DY778GuestEndpoint(url)) return nil;
    if (!DY778GuestEnabledForURL(url)) {
        objc_setAssociatedObject(object,&DY778GuestCookieKey,NSNull.null,OBJC_ASSOCIATION_RETAIN);
        return nil;
    }
    pinned=DY778GuestCookie();
    objc_setAssociatedObject(object,&DY778GuestCookieKey,pinned,OBJC_ASSOCIATION_COPY_NONATOMIC);
    return pinned;
}
static NSString *DY778GuestCookieForRequest(id object) {
    return DY778GuestCookieForURL(object,DY778Read(object,@"URL"));
}
static NSString *DY778GuestCookieForMessageObject(id object) {
    id pinned=objc_getAssociatedObject(object,&DY778GuestMessageCookieKey);
    if (pinned==NSNull.null) return nil;
    if ([pinned isKindOfClass:NSString.class]) return pinned;
    return DY778LiveIdentityGuestForObjects(object,nil) ? DY778GuestCookie() : nil;
}

static BOOL DY778GuestSignature(Class cls, SEL sel, const char *result, const char *args) {
    Method method=class_getInstanceMethod(cls,sel);
    if (!method || method_getNumberOfArguments(method)!=strlen(args)+2) return NO;
    char type[64]; method_getReturnType(method,type,sizeof(type));
    if (!strchr(result,type[0])) return NO;
    for (size_t i=0;i<strlen(args);i++) {
        method_getArgumentType(method,(unsigned int)i+2,type,sizeof(type));
        const char *t=type; while (*t && strchr("rnNoORV",*t)) t++;
        if (args[i]=='B' ? (*t!='B' && *t!='c') : (*t!=args[i])) return NO;
    }
    return YES;
}
static BOOL DY778GuestInstall(Class cls, NSString *name, IMP replacement, IMP *original,
                               const char *result, const char *args) {
    NSString *key=[NSString stringWithFormat:@"%@.%@",NSStringFromClass(cls),name];
    if ([DY778GuestInstalled containsObject:key]) return YES;
    BOOL valid=cls && DY778GuestSignature(cls,NSSelectorFromString(name),result,args);
    BOOL installed=valid && DY778Hook(cls,NSSelectorFromString(name),replacement,original);
    if (installed) [DY778GuestInstalled addObject:key];
    DY778RecordHook([@"LiveGuest." stringByAppendingString:key],installed);
    return installed;
}

typedef id (*DY778GuestJSONFn)(id,SEL,id,id,id,BOOL,id,Class,Class,BOOL,BOOL,BOOL,id,id,id,SEL);
static id DY778GuestJSON(id self, SEL cmd, id url, id params, id method, BOOL common, id headers,
                        Class serializer, Class response, BOOL resume, BOOL verify, BOOL cookie, id cb, id cbResponse, id queue, SEL entry) {
    NSDictionary *context=DY778GuestConstruction(url,params,nil);
    id identity=context[@"identity"];
    if ([identity isKindOfClass:NSString.class]) {
        headers=DY778GuestHeaders(headers,identity); params=DY778GuestRequestParams(params,url);
        url=DY778GuestCleanURL(url); cookie=YES;
    }
    id previous=DY778GuestBeginConstruction(context);
    @try { return ((DY778GuestJSONFn)DY778GuestOriginalJSON)(self,cmd,url,params,method,common,headers,
        serializer,response,resume,verify,cookie,cb,cbResponse,queue,entry); }
    @finally { DY778GuestEndConstruction(previous); }
}
typedef id (*DY778GuestJSONLevelFn)(id,SEL,id,id,id,BOOL,int,id,Class,Class,BOOL,BOOL,BOOL,id,id,id,SEL);
static id DY778GuestJSONLevel(id self, SEL cmd, id url, id params, id method, BOOL common, int level, id headers,
                             Class serializer, Class response, BOOL resume, BOOL verify, BOOL cookie, id cb, id cbResponse, id queue, SEL entry) {
    NSDictionary *context=DY778GuestConstruction(url,params,nil);
    id identity=context[@"identity"];
    if ([identity isKindOfClass:NSString.class]) {
        headers=DY778GuestHeaders(headers,identity); params=DY778GuestRequestParams(params,url);
        url=DY778GuestCleanURL(url); cookie=YES;
    }
    id previous=DY778GuestBeginConstruction(context);
    @try { return ((DY778GuestJSONLevelFn)DY778GuestOriginalJSONLevel)(self,cmd,url,params,method,common,level,headers,
        serializer,response,resume,verify,cookie,cb,cbResponse,queue,entry); }
    @finally { DY778GuestEndConstruction(previous); }
}
typedef id (*DY778GuestBinaryFn)(id,SEL,id,id,id,BOOL,id,BOOL,id,Class,Class,BOOL,BOOL,id,id,id,id,id,id __autoreleasing *,id,SEL);
static id DY778GuestBinary(id self, SEL cmd, id url, id params, id method, BOOL common, id headers, BOOL cache,
                          id former, Class serializer, Class response, BOOL resume, BOOL cookie,
                          id headCB, id dataCB, id cb, id cbResponse, id redirectCB, id __autoreleasing *progress, id queue, SEL entry) {
    NSDictionary *context=DY778GuestConstruction(url,params,former);
    id pinned=context[@"identity"];
    NSString *previousCookie=[pinned isKindOfClass:NSString.class] ? pinned : nil;
    if (previousCookie!=nil) {
        headers=DY778GuestHeaders(headers,DY778GuestEndpoint(url) ? previousCookie : @"");
        params=DY778GuestRequestParams(params,url);
        url=DY778GuestCleanURL(url); cookie=YES; cache=NO;
    }
    id previous=DY778GuestBeginConstruction(context);
    if (former) DY778GuestBindConstruction(former,url);
    @try { return ((DY778GuestBinaryFn)DY778GuestOriginalBinary)(self,cmd,url,params,method,common,headers,cache,former,
        serializer,response,resume,cookie,headCB,dataCB,cb,cbResponse,redirectCB,progress,queue,entry); }
    @finally { DY778GuestEndConstruction(previous); }
}

static void DY778GuestObjectGetter(NSString *className, NSString *name, id (^transform)(id,id)) {
    Class cls=NSClassFromString(className); SEL sel=NSSelectorFromString(name);
    NSString *key=[NSString stringWithFormat:@"%@.%@",className,name];
    if ([DY778GuestInstalled containsObject:key] || !DY778GuestSignature(cls,sel,"@","")) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^id(id object) {
        id value=((id (*)(id,SEL))original)(object,sel);
        return transform(object,value);
    });
    if (!DY778GuestInstall(cls,name,replacement,&original,"@","")) imp_removeBlock(replacement);
}
static void DY778GuestBoolGetter(NSString *className, NSString *name, BOOL guestValue, BOOL requestScoped) {
    Class cls=NSClassFromString(className); SEL sel=NSSelectorFromString(name);
    NSString *key=[NSString stringWithFormat:@"%@.%@",className,name];
    if ([DY778GuestInstalled containsObject:key] || !DY778GuestSignature(cls,sel,"Bc","")) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^BOOL(id object) {
        BOOL guest=requestScoped ? DY778GuestCookieForRequest(object)!=nil : DY778GuestCookieForMessageObject(object)!=nil;
        return guest ? guestValue : ((BOOL (*)(id,SEL))original)(object,sel);
    });
    if (!DY778GuestInstall(cls,name,replacement,&original,"Bc","")) imp_removeBlock(replacement);
}
static void DY778GuestRequestGetters(NSString *className) {

    for (NSString *name in @[@"setUrlString:",@"setURL:"]) {
        Class target=NSClassFromString(className); SEL selector=NSSelectorFromString(name);
        NSString *key=[NSString stringWithFormat:@"%@.%@",className,name];
        if ([DY778GuestInstalled containsObject:key] || !DY778GuestSignature(target,selector,"v","@")) continue;
        __block IMP originalSetter=NULL;
        IMP setter=imp_implementationWithBlock(^(id request,id value) {
            DY778GuestBindConstruction(request,value);
            if ([objc_getAssociatedObject(request,&DY778GuestCookieKey) isKindOfClass:NSString.class])
                value=DY778GuestCleanURL(value);
            ((void (*)(id,SEL,id))originalSetter)(request,selector,value);
        });
        if (!DY778GuestInstall(target,name,setter,&originalSetter,"v","@")) imp_removeBlock(setter);
    }

    for (NSString *name in @[@"valueForHTTPHeaderField:",@"ignoreCaseValueForHTTPHeaderField:"]) {
        Class target=NSClassFromString(className); SEL selector=NSSelectorFromString(name);
        NSString *key=[NSString stringWithFormat:@"%@.%@",className,name];
        if ([DY778GuestInstalled containsObject:key] || !DY778GuestSignature(target,selector,"@","@")) continue;
        __block IMP originalHeader=NULL;
        IMP header=imp_implementationWithBlock(^id(id request,id field) {
            NSString *cookie=DY778GuestCookieForRequest(request);
            if (cookie!=nil && [field isKindOfClass:NSString.class]) {
                NSString *lower=[field lowercaseString];
                if ([lower isEqualToString:@"cookie"]) return cookie;
                if ([lower isEqualToString:@"cli_need_drop_request"] && !cookie.length) return @"1";
                if ([lower isEqualToString:@"content-length"]) return nil;
                if (DY778GuestSecretField(lower.UTF8String)) return nil;
            }
            return ((id (*)(id,SEL,id))originalHeader)(request,selector,field);
        });
        if (!DY778GuestInstall(target,name,header,&originalHeader,"@","@")) imp_removeBlock(header);
    }

    Class cls=NSClassFromString(className);
    NSString *copyKey=[className stringByAppendingString:@".copyWithZone:"];
    if (![DY778GuestInstalled containsObject:copyKey] && DY778GuestSignature(cls,@selector(copyWithZone:),"@","^")) {
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^id(id object, NSZone *zone) {
            DY778GuestCookieForRequest(object);
            id identity=objc_getAssociatedObject(object,&DY778GuestCookieKey);
            id copy=((id (*)(id,SEL,NSZone *))original)(object,@selector(copyWithZone:),zone);

            if (copy && identity) objc_setAssociatedObject(copy,&DY778GuestCookieKey,identity,OBJC_ASSOCIATION_RETAIN);
            return copy;
        });
        if (!DY778GuestInstall(cls,@"copyWithZone:",replacement,&original,"@","^")) imp_removeBlock(replacement);
    }

    for (NSString *name in @[@"URL",@"urlString"])
        DY778GuestObjectGetter(className,name,^id(id object,id value) {
            return DY778GuestCookieForURL(object,value)!=nil ? DY778GuestCleanURL(value) : value;
        });
    for (NSString *name in @[@"allHTTPHeaderFields"]) {
        DY778GuestObjectGetter(className,name,^id(id object,id value) {
            NSString *cookie=DY778GuestCookieForRequest(object);
            if (cookie==nil) return value;
            NSMutableDictionary *headers=[DY778GuestHeaders(value,cookie) mutableCopy];

            if (!cookie.length) headers[@"cli_need_drop_request"]=@"1";
            return headers;
        });
    }
    DY778GuestObjectGetter(className,@"params",^id(id object,id value) {
        return DY778GuestCookieForRequest(object)!=nil ? DY778GuestRequestParams(value,DY778Read(object,@"URL")) : value;
    });
    DY778GuestObjectGetter(className,@"HTTPBody",^id(id object,id value) {
        return DY778GuestCookieForRequest(object)!=nil ? DY778GuestRequestBody(value,DY778Read(object,@"allHTTPHeaderFields"),DY778Read(object,@"URL")) : value;
    });
    for (NSString *name in @[@"ttaccount_token",@"authCredentials",@"ttaccount_useTokenCluster"]) {
        DY778GuestObjectGetter(className,name,^id(id object,id value) {
            return DY778GuestCookieForRequest(object)!=nil ? nil : value;
        });
    }
    DY778GuestBoolGetter(className,@"forceIgnore_X_TT_TOKEN",YES,YES);
}

static void DY778GuestMessageFactory(NSString *className,NSString *name) {
    Class cls=object_getClass(NSClassFromString(className)); SEL sel=NSSelectorFromString(name);
    NSString *key=[NSString stringWithFormat:@"%@.%@",className,name];
    if ([DY778GuestInstalled containsObject:key] || !DY778GuestSignature(cls,sel,"@","@")) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^id(id object,id config) {

        NSString *room=DY778LiveContextRoomID(config);
        DY778LiveIdentityAssociateRoom(config,room);
        id identity=room.length && DY778LiveIdentityGuestForRoom(room) ? (id)DY778GuestCookie() : (id)NSNull.null;
        id value=((id (*)(id,SEL,id))original)(object,sel,config);
        DY778LiveIdentityAssociateRoom(value,room);

        if (value && room.length)
            objc_setAssociatedObject(value,&DY778GuestMessageCookieKey,identity,OBJC_ASSOCIATION_RETAIN);
        return value;
    });
    if (!DY778GuestInstall(cls,name,replacement,&original,"@","@")) imp_removeBlock(replacement);
}

static void DY778GuestMessageParams(NSString *name, BOOL headers) {
    Class cls=NSClassFromString(@"IESLiveIMBaseActionCreator"); SEL sel=NSSelectorFromString(name);
    NSString *key=[@"IESLiveIMBaseActionCreator." stringByAppendingString:name];
    if ([DY778GuestInstalled containsObject:key] || !DY778GuestSignature(cls,sel,"@","@")) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^id(id object,id context) {
        id value=((id (*)(id,SEL,id))original)(object,sel,context);
        if (!DY778LiveIdentityGuestForObjects(object,context)) return value;
        if (headers) return DY778GuestHeaders(value,DY778GuestCookie());
        id sanitized=DY778GuestParams(value);
        if (![sanitized isKindOfClass:NSDictionary.class]) return sanitized;
        NSMutableDictionary *params=[sanitized mutableCopy];

        for (NSString *field in @[@"user_id",@"user_unique_id",@"uid"])
            if (params[field]) params[field]=@"0";
        if (params[@"sec_user_id"]) params[@"sec_user_id"]=@"";
        return params;
    });
    if (!DY778GuestInstall(cls,name,replacement,&original,"@","@")) imp_removeBlock(replacement);
}

static void DY778GuestEntryGate(NSString *className, NSString *name) {
    Class cls=NSClassFromString(className); SEL sel=NSSelectorFromString(name);
    NSString *key=[NSString stringWithFormat:@"%@.%@",className,name];
    if ([DY778GuestInstalled containsObject:key] || !DY778GuestSignature(cls,sel,"v","@")) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(id object,id argument) {
        NSString *room=DY778LiveContextRoomID(argument) ?: DY778LiveContextRoomID(object);
        DY778PrepareLiveCardIdentity(room);
        NSString *problem=DY778LiveIdentityGuestForObjects(object,argument) ? DY778LiveGuestConfigurationProblem() : nil;
        if (problem) {
            if ([argument respondsToSelector:NSSelectorFromString(@"cancelRoomAisle")])
                ((void (*)(id,SEL))objc_msgSend)(argument,NSSelectorFromString(@"cancelRoomAisle"));
            dispatch_async(dispatch_get_main_queue(),^{ DY778ShowToast(@"liveTools",problem,NO,NO); });
            return;
        }
        ((void (*)(id,SEL,id))original)(object,sel,argument);
    });
    if (!DY778GuestInstall(cls,name,replacement,&original,"v","@")) imp_removeBlock(replacement);
}

static NSString *const DY778GuestAudienceContextKey=@"DY778.liveGuest.audienceContext";
static id DY778GuestBeginAudience(id fragment) {
    NSMutableDictionary *thread=NSThread.currentThread.threadDictionary;
    id previous=thread[DY778GuestAudienceContextKey];
    NSString *room=DY778Identifier(DY778Read(DY778Read(fragment,@"room"),@"roomID"));
    BOOL guest=room.length && DY778LiveIdentityHasRoom(room) && DY778LiveIdentityGuestForRoom(room);
    thread[DY778GuestAudienceContextKey]=@(guest);
    return previous;
}
static void DY778GuestEndAudience(id previous) {
    NSMutableDictionary *thread=NSThread.currentThread.threadDictionary;
    if (previous) thread[DY778GuestAudienceContextKey]=previous;
    else [thread removeObjectForKey:DY778GuestAudienceContextKey];
}
static BOOL DY778GuestBuildingAudience(void) {
    return [NSThread.currentThread.threadDictionary[DY778GuestAudienceContextKey] boolValue];
}
static void DY778GuestInstallAudienceScope(void) {
    DY778GuestObjectGetter(@"IESLiveUserServiceImpl",@"currentLoginUser",^id(id object,id value) {
        return DY778GuestBuildingAudience() ? nil : value;
    });
    Class user=NSClassFromString(@"IESLiveUserServiceImpl");
    if (![DY778GuestInstalled containsObject:@"IESLiveUserServiceImpl.isLogin"] && DY778GuestSignature(user,NSSelectorFromString(@"isLogin"),"Bc","")) {
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^BOOL(id object) {
            return DY778GuestBuildingAudience() ? NO : ((BOOL(*)(id,SEL))original)(object,NSSelectorFromString(@"isLogin"));
        });
        if (!DY778GuestInstall(user,@"isLogin",replacement,&original,"Bc","")) imp_removeBlock(replacement);
    }
    Class cls=NSClassFromString(@"IESLiveAudienceRankListSwiftFragment");
    for (NSString *name in @[@"showAudienceRankList",@"showAudienceRankListWithCustomParam:",
        @"showLynxAudienceListWith:",@"showLynxAudienceListWith:customParam:useKrossRouter:"]) {
        NSString *key=[@"IESLiveAudienceRankListSwiftFragment." stringByAppendingString:name];
        if ([DY778GuestInstalled containsObject:key]) continue;
        SEL sel=NSSelectorFromString(name); __block IMP original=NULL;
        const char *result; const char *args; id block;
        if ([name isEqualToString:@"showAudienceRankList"]) {
            result="v"; args="";
            block=^(id object) { id previous=DY778GuestBeginAudience(object);
                @try { ((void(*)(id,SEL))original)(object,sel); }
                @finally { DY778GuestEndAudience(previous); }
            };
        } else if ([name isEqualToString:@"showAudienceRankListWithCustomParam:"]) {
            result="@"; args="@";
            block=^id(id object,id params) { id previous=DY778GuestBeginAudience(object);
                @try { return ((id(*)(id,SEL,id))original)(object,sel,params); }
                @finally { DY778GuestEndAudience(previous); }
            };
        } else if ([name isEqualToString:@"showLynxAudienceListWith:"]) {
            result="v"; args="q";
            block=^(id object,long long kind) { id previous=DY778GuestBeginAudience(object);
                @try { ((void(*)(id,SEL,long long))original)(object,sel,kind); }
                @finally { DY778GuestEndAudience(previous); }
            };
        } else {
            result="@"; args="q@B";
            block=^id(id object,long long kind,id params,BOOL router) { id previous=DY778GuestBeginAudience(object);
                @try { return ((id(*)(id,SEL,long long,id,BOOL))original)(object,sel,kind,params,router); }
                @finally { DY778GuestEndAudience(previous); }
            };
        }
        if (!DY778GuestSignature(cls,sel,result,args)) continue;
        IMP replacement=imp_implementationWithBlock(block);
        if (!DY778GuestInstall(cls,name,replacement,&original,result,args)) imp_removeBlock(replacement);
    }
}

NSString *DY778LiveGuestConfigurationProblem(void) {
    if (!DY778LiveGuestNormalizeTTWID(DY778String(@"liveTools.ttwid"))) return @"请先填写独立游客会话的 ttwid；不接受完整登录 Cookie。";
    BOOL json=DY778GuestOriginalJSON || DY778GuestOriginalJSONLevel;
    BOOL transport=YES,messages=YES;
    for (NSString *key in @[@"TTHttpRequestChromium.allHTTPHeaderFields",@"TTHttpRequestChromium.URL",
        @"TTHttpRequestChromium.HTTPBody",@"TTHttpRequestChromium.params",@"TTHttpRequest.forceIgnore_X_TT_TOKEN",
        @"TTHttpRequest.ttaccount_token",@"TTHttpRequest.authCredentials",@"TTHttpRequest.ttaccount_useTokenCluster",
        @"TTHttpRequestChromium.setUrlString:",@"TTHttpRequestChromium.urlString"])
        transport=transport && [DY778GuestInstalled containsObject:key];
    for (NSString *key in @[@"IESLiveIMConfig.enableWS",@"IESLiveIMConfig.forceUseWS",@"IESLiveIMConfig.disableExtraLink",
        @"IESLiveIMConfig.useTwoWayBackup",@"IESLiveIMBaseActionCreator.useUnifiedClient",
        @"IESLiveIMConfig.configWithBizConfig:",@"IESLiveIMAppInfo.appInfoForUniversal:",@"IESLiveIMAppInfo.sessionId",
        @"IESLiveIMAppInfo.ttToken",@"IESLiveIMAppInfo.extraHeaders",@"HTSLiveMessageConfigImp.useUnifiedChannel",
        @"HTSLiveMessageConfigImp.enableExtraFrontier",@"HTSLiveMessageConfigImp.enableWS",
        @"HTSLiveMessageConfigImp.websocketFirst",@"HTSLiveMessageConfigImp.customParams",@"HTSLiveMessageConfigImp.customHeaders"])
        messages=messages && [DY778GuestInstalled containsObject:key];
    if (!json || !DY778GuestOriginalBinary || !transport || !messages)
        return @"当前版本的游客网络接口尚未匹配，请更新适配后再开启。";
    return nil;
}
void DY778InstallLiveGuestHooks(void) {
    if (!DY778GuestInstalled) DY778GuestInstalled=[NSMutableSet set];
    Class manager=NSClassFromString(@"TTNetworkManagerChromium");
    DY778GuestInstall(manager,@"buildJSONHttpTask:params:method:needCommonParams:headerField:requestSerializer:responseSerializer:autoResume:verifyRequest:isCustomizedCookie:callback:callbackWithResponse:dispatch_queue:entrySelector:",
        (IMP)DY778GuestJSON,&DY778GuestOriginalJSON,"@","@@@B@##BBB@@@:");
    DY778GuestInstall(manager,@"buildJSONHttpTask:params:method:needCommonParams:commonParamLevel:headerField:requestSerializer:responseSerializer:autoResume:verifyRequest:isCustomizedCookie:callback:callbackWithResponse:dispatch_queue:entrySelector:",
        (IMP)DY778GuestJSONLevel,&DY778GuestOriginalJSONLevel,"@","@@@Bi@##BBB@@@:");
    DY778GuestInstall(manager,@"buildBinaryHttpTask:params:method:needCommonParams:headerField:enableHttpCache:formerRequest:requestSerializer:responseSerializer:autoResume:isCustomizedCookie:headerCallback:dataCallback:callback:callbackWithResponse:redirectCallback:progress:dispatch_queue:entrySelector:",
        (IMP)DY778GuestBinary,&DY778GuestOriginalBinary,"@","@@@B@B@##BB@@@@@^@:");
    DY778GuestRequestGetters(@"TTHttpRequest");
    DY778GuestRequestGetters(@"TTHttpRequestChromium");
    DY778GuestEntryGate(@"AWELiveNewPreStreamViewController",@"enterLiveRoom:");
    DY778GuestEntryGate(@"IESLiveEnterRoomHandleManager",@"enterNewRoom:");

    DY778GuestMessageFactory(@"IESLiveIMAppInfo",@"appInfoForUniversal:");
    DY778GuestMessageFactory(@"IESLiveIMConfig",@"configWithBizConfig:");
    for (NSString *name in @[@"enableWS",@"enableExtraFrontier",@"useUnifiedChannel",@"websocketFirst"])
        DY778GuestBoolGetter(@"HTSLiveMessageConfigImp",name,NO,NO);
    DY778GuestObjectGetter(@"HTSLiveMessageConfigImp",@"customParams",^id(id object,id value) {
        return DY778LiveIdentityGuestForObjects(object,nil) ?
            DY778GuestRequestParams(value,@"https://webcast.amemv.com/webcast/im/fetch/") : value;
    });
    DY778GuestObjectGetter(@"HTSLiveMessageConfigImp",@"customHeaders",^id(id object,id value) {
        return DY778LiveIdentityGuestForObjects(object,nil) ? DY778GuestHeaders(value,DY778GuestCookie()) : value;
    });
    DY778GuestBoolGetter(@"IESLiveIMConfig",@"enableWS",NO,NO);
    DY778GuestBoolGetter(@"IESLiveIMConfig",@"forceUseWS",NO,NO);
    DY778GuestBoolGetter(@"IESLiveIMConfig",@"disableExtraLink",YES,NO);
    DY778GuestBoolGetter(@"IESLiveIMConfig",@"useTwoWayBackup",NO,NO);
    DY778GuestBoolGetter(@"IESLiveIMBaseActionCreator",@"useUnifiedClient",NO,NO);
    Class creator=NSClassFromString(@"IESLiveIMBaseActionCreator");
    if (![DY778GuestInstalled containsObject:@"IESLiveIMBaseActionCreator.useUnifiedClient:"] &&
        DY778GuestSignature(creator,NSSelectorFromString(@"useUnifiedClient:"),"Bc","@")) {
        __block IMP originalUnified=NULL;
        IMP unified=imp_implementationWithBlock(^BOOL(id object,id config) {
            if (DY778LiveIdentityGuestForObjects(object,config)) return NO;
            return ((BOOL (*)(id,SEL,id))originalUnified)(object,NSSelectorFromString(@"useUnifiedClient:"),config);
        });
        if (!DY778GuestInstall(creator,@"useUnifiedClient:",unified,&originalUnified,"Bc","@")) imp_removeBlock(unified);
    }
    DY778GuestBoolGetter(@"IESLiveIMByteLinkApiHandler",@"forceHttp",YES,NO);
    for (NSString *name in @[@"sessionId",@"ttToken"]) {
        DY778GuestObjectGetter(@"IESLiveIMAppInfo",name,^id(__unused id object,id value) {
            return DY778GuestCookieForMessageObject(object)!=nil ? @"" : value;
        });
    }
    DY778GuestObjectGetter(@"IESLiveIMAppInfo",@"extraHeaders",^id(__unused id object,id value) {
        NSString *cookie=DY778GuestCookieForMessageObject(object);
        return cookie!=nil ? DY778GuestHeaders(value,cookie) : value;
    });
    DY778GuestMessageParams(@"httpParams:",NO);
    DY778GuestMessageParams(@"httpQuerys:",NO);
    DY778GuestMessageParams(@"websocketParams:",NO);
    DY778GuestMessageParams(@"websocketHeaders:",YES);
    DY778GuestInstallAudienceScope();

}
