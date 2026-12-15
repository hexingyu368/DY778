// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778ListNative.h"

BOOL DY778ListMethod(id object, NSString *name, const char *result, const char *arguments) {
    if (!object) return NO;
    NSMethodSignature *signature = [object methodSignatureForSelector:NSSelectorFromString(name)];
    if (!signature || !strchr(result,signature.methodReturnType[0]) || signature.numberOfArguments != strlen(arguments)+2) return NO;
    for (NSUInteger i=0;i<strlen(arguments);i++) if ([signature getArgumentTypeAtIndex:i+2][0]!=arguments[i]) return NO;
    return YES;
}
NSString *DY778ListID(id value) {
    NSString *text=DY778Identifier(value);
    if (!text.length || [text isEqual:@"0"] || [text rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location!=NSNotFound) return nil;
    return text;
}
id DY778ListCurrentUser(void) {
    Class cls=NSClassFromString(@"AWEUserService");
    if (!DY778ListMethod(cls,@"sharedService","@","")) return nil;
    id service=((id (*)(id,SEL))objc_msgSend)(cls,NSSelectorFromString(@"sharedService"));
    id user=DY778Read(service,@"currentLoginUser");
    return [DY778ListID(DY778Read(user,@"userID")) isEqual:DY778CurrentAccountID()] ? user : nil;
}
NSNumber *DY778ListMore(id controller) {
    for (NSString *key in @[@"hasMore",@"loadmoreHasMore"]) {
        if (!DY778ListMethod(controller,key,"Bc","")) continue;
        @try { return @(((BOOL (*)(id,SEL))objc_msgSend)(controller,NSSelectorFromString(key))); }
        @catch (__unused NSException *exception) { return nil; }
    }
    return nil;
}
static __weak id DY778ListOwner;
BOOL DY778ListAcquire(id owner) {
    if (!NSThread.isMainThread || !owner || (DY778ListOwner && DY778ListOwner!=owner)) return NO;
    DY778ListOwner=owner; return YES;
}
void DY778ListRelease(id owner) { if (DY778ListOwner==owner) DY778ListOwner=nil; }
BOOL DY778ListVerificationVisible(void) {
    Class cls=NSClassFromString(@"BDTuringVerifyView"); if (!cls) return NO;
    UIWindow *active=DY778ActiveWindow();
    NSMutableArray *views=[NSMutableArray arrayWithArray:active.windowScene.windows ?: (active ? @[active] : @[])];
    NSUInteger budget=1500;
    while (views.count && budget--) {
        UIView *view=views.lastObject; [views removeLastObject];
        if (view.hidden || view.alpha<.01) continue;
        if ([view isKindOfClass:cls]) { id shown=DY778Read(view,@"isShow"); if (!shown || [shown boolValue]) return YES; }
        for (UIView *child in view.subviews) { if (views.count>=1500) break; [views addObject:child]; }
    }
    return NO;
}
static NSString *const DY778ListNativeScope=@"DY778.List.NativeScope";
@interface DY778ListNativeRequest ()
@property(nonatomic, copy) NSString *account, *target;
@property(nonatomic, copy) void (^completion)(id,NSError *);
@property(nonatomic, strong) id task;
@property(nonatomic) Class responseClass;
@property(nonatomic) BOOL submitted, captured, finished, cancelled, received;
@end
static NSError *DY778ListNativeError(NSString *text) {
    return [NSError errorWithDomain:@"DY778.List" code:1 userInfo:@{NSLocalizedDescriptionKey:text}];
}
@implementation DY778ListNativeRequest
+ (instancetype)account:(NSString *)account target:(NSString *)target model:(Class)model invoke:(dispatch_block_t)invoke completion:(void (^)(id,NSError *))completion {
    DY778ListNativeRequest *request=[self new]; request.account=account; request.target=target; request.responseClass=model; request.completion=completion;
    if (!model || !account.length || ![account isEqual:DY778CurrentAccountID()] || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) {
        request.finished=YES; request.completion=nil; dispatch_async(dispatch_get_main_queue(),^{ if (!request.cancelled) completion(nil,DY778ListNativeError(@"账号、接口或前台状态已变化")); }); return request;
    }
    NSMutableDictionary *state=NSThread.currentThread.threadDictionary; id previous=state[DY778ListNativeScope]; state[DY778ListNativeScope]=request;
    @try { invoke(); } @catch (__unused NSException *exception) { }
    @finally { if (previous) state[DY778ListNativeScope]=previous; else [state removeObjectForKey:DY778ListNativeScope]; }
    if (!request.captured) dispatch_async(dispatch_get_main_queue(),^{
        if (request.finished) return; request.finished=YES; request.completion=nil;
        completion(nil,DY778ListNativeError(@"当前版本未返回可核对的请求，请刷新后重试"));
    });
    return request;
}
- (void)cancel {
    self.cancelled=YES; self.finished=YES; self.completion=nil;
    if (DY778ListMethod(self.task,@"cancel","v","")) ((void (*)(id,SEL))objc_msgSend)(self.task,NSSelectorFromString(@"cancel"));
    self.task=nil;
}
@end

typedef id (*DY778ListNativeIMP)(id,SEL,id,id,Class,id);
static DY778ListNativeIMP DY778ListNativeGetOriginal,DY778ListNativePostOriginal;
static id DY778ListNativeNetwork(DY778ListNativeIMP original,id object,SEL selector,id url,id params,Class model,id completion) {
    DY778ListNativeRequest *request=NSThread.currentThread.threadDictionary[DY778ListNativeScope];
    if (![request isKindOfClass:DY778ListNativeRequest.class]) return original(object,selector,url,params,model,completion);
    if (request.captured) return nil;
    request.captured=YES;
    BOOL current=[request.account isEqual:DY778CurrentAccountID()] && UIApplication.sharedApplication.applicationState==UIApplicationStateActive;
    BOOL sameModel=model==request.responseClass || (request.responseClass==NSClassFromString(@"AWEProfileFavoriteCollectsListResponseModel") && model==NSClassFromString(@"AFDFavoriteFolderListModel"));
    BOOL allowed=current && completion && model && sameModel;
    if (request.target.length) {
        NSString *uid=[params isKindOfClass:NSDictionary.class] ? DY778ListID(params[@"user_id"] ?: params[@"to_user_id"]) : nil;
        id type=[params isKindOfClass:NSDictionary.class] ? (params[@"type"] ?: params[@"follow_type"]) : nil;
        NSString *typeText=DY778Identifier(type);
        allowed=allowed && [uid isEqual:request.target] && [typeText isEqual:@"0"] && model==NSClassFromString(@"AWEUserFollowResponseModel");
    } else allowed=allowed && selector==NSSelectorFromString(@"getWithURLString:params:modelClass:completion:");
    void (^host)(id,id)=[completion copy];
    void (^reply)(id,id)=^(id first,id second) {
        dispatch_async(dispatch_get_main_queue(),^{
            if (request.received) return;
            request.received=YES; request.task=nil;
            id response=[first isKindOfClass:model] ? first : ([second isKindOfClass:model] ? second : nil);
            NSError *failure=[first isKindOfClass:NSError.class] ? first : ([second isKindOfClass:NSError.class] ? second : nil);
            BOOL sameAccount=[request.account isEqual:DY778CurrentAccountID()];
            @try {
                if (host && sameAccount) host(first,second);
                else if (host) host(nil,DY778ListNativeError(@"账号已切换"));
            } @catch (__unused NSException *exception) { }
            if (request.finished) return;
            request.finished=YES;
            if (!sameAccount) failure=DY778ListNativeError(@"账号已切换");
            id code=DY778Read(response,@"statusCode"), favoriteCode=DY778Read(response,@"favoriteStatusCode");
            if (!failure && (!allowed || !response || ![code isKindOfClass:NSNumber.class] || [code longLongValue]!=0 ||
                (favoriteCode && (![favoriteCode isKindOfClass:NSNumber.class] || [favoriteCode longLongValue]!=0))))
                failure=DY778ListNativeError(@"官方请求未成功，进度已保留，请稍后继续");
            void (^done)(id,NSError *)=request.completion; request.completion=nil;
            dispatch_async(dispatch_get_main_queue(),^{
                if (done && !request.cancelled) done(response,[request.account isEqual:DY778CurrentAccountID()] ? failure : DY778ListNativeError(@"账号已切换"));
            });
        });
    };
    if (!allowed) { reply(nil,DY778ListNativeError(@"请求范围无法核对，未执行操作")); return nil; }
    request.submitted=YES; request.task=original(object,selector,url,params,model,reply); return request.task;
}
static id DY778ListNativeGet(id o,SEL s,id u,id p,Class m,id c) { return DY778ListNativeNetwork(DY778ListNativeGetOriginal,o,s,u,p,m,c); }
static id DY778ListNativePost(id o,SEL s,id u,id p,Class m,id c) { return DY778ListNativeNetwork(DY778ListNativePostOriginal,o,s,u,p,m,c); }
void DY778InstallListNative(void) {
    Class cls=NSClassFromString(@"AWENetworkService");
    if (!DY778ListNativeGetOriginal && DY778ListMethod(cls,@"getWithURLString:params:modelClass:completion:","@","@@#@"))
        DY778Hook(object_getClass(cls),NSSelectorFromString(@"getWithURLString:params:modelClass:completion:"),(IMP)DY778ListNativeGet,(IMP *)&DY778ListNativeGetOriginal);
    if (!DY778ListNativePostOriginal && DY778ListMethod(cls,@"postWithURLString:params:modelClass:completion:","@","@@#@"))
        DY778Hook(object_getClass(cls),NSSelectorFromString(@"postWithURLString:params:modelClass:completion:"),(IMP)DY778ListNativePost,(IMP *)&DY778ListNativePostOriginal);
}
