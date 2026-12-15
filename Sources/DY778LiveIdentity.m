// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveIdentity.h"
#import "DY778LiveIdentityPolicy.h"
#import "DY778LiveIdentityScope.h"
#import "DY778LiveIdentityPresentation.h"
#import "DY778AccountScope.h"
#import "DY778LiveTools.h"
#import "DY778LiveInfo.h"
#import "DY778LiveRoomContext.h"
#import "DY778LiveGuest.h"
#import "DY778LivePreviewSession.h"
#import "DY778Core.h"
#import "DY778LiveFloatingButton.h"
#import "DY778LiveOverlays.h"
#import <QuartzCore/QuartzCore.h>
#import <stdatomic.h>
#import <string.h>

@protocol DY778IdentityClient <NSObject>
- (instancetype)initWithConfig:(id)config netConfig:(id)net decoder:(id)decoder;
- (instancetype)initWithConfig:(id)config receiver:(id)receiver diContext:(id)context;
@end

typedef void (^DY778IdentityEntryFinish)(id room, id error);
typedef void (^DY778IdentityExitFinish)(BOOL success);
static char DY778IdentityStateKey, DY778IdentityDecoderKey, DY778IdentitySuspendedKey, DY778IdentityRequestKey, DY778IdentityObjectSessionKey, DY778IdentityEntryAllowedKey, DY778IdentityServiceIdentityKey, DY778IdentityRoomScopeKey;
static char DY778IdentityEntryContextKey;
static NSString *const DY778IdentityEntryThreadKey=@"DY778.liveIdentity.entry";
static NSHashTable *DY778IdentityStates;
static NSMutableSet *DY778IdentityInstalled;
static atomic_bool DY778IdentityAutomationBlocked;
static NSSet<NSString *> *DY778IdentityBlockedRooms;
static DY778LiveIdentityScope *DY778IdentityScope(void) {
    static DY778LiveIdentityScope *scope; static dispatch_once_t once;
    dispatch_once(&once, ^{ scope=[DY778LiveIdentityScope new]; });
    return scope;
}
void DY778LiveIdentityPerformForRoom(NSString *roomID, BOOL guest, dispatch_block_t action) {
    if (!action) return;
    id previous=[DY778IdentityScope() pushRequestGuest:guest roomID:roomID];
    @try { action(); }
    @finally { [DY778IdentityScope() restoreRequestContext:previous]; }
}
static NSString *DY778IdentityRoom(id obj);
static BOOL DY778IdentityDefaultGuest(void) {
    return DY778Bool(@"liveTools.stealth") &&
        [DY778String(@"liveTools.defaultIdentity") isEqualToString:@"guest"];
}
BOOL DY778LiveIdentityGuestForRoom(NSString *roomID) {
    return [DY778IdentityScope() guestForRoomID:roomID defaultGuest:DY778IdentityDefaultGuest()];
}
void DY778LiveIdentityForgetRoomID(NSString *roomID) {
    [DY778IdentityScope() forgetRoomID:roomID];
}
void DY778LiveIdentityAssociateRoom(id object, NSString *roomID) {
    if (!object || !roomID.length) return;
    objc_setAssociatedObject(object,&DY778IdentityRoomScopeKey,roomID,OBJC_ASSOCIATION_COPY_NONATOMIC);
    for (NSString *key in @[@"appInfo",@"imAppInfo",@"applicationInfo",@"imConfig",@"bizConfig",@"messageConfig",@"config"]) {
        id nested=DY778LiveRoomValue(object,key);
        NSString *className=nested ? NSStringFromClass([nested class]) : @"";
        if (nested && ([className containsString:@"IESLiveIMAppInfo"] ||
            [className containsString:@"IESLiveIMConfig"] || [className containsString:@"IESLiveIMMessageConfig"]))
            objc_setAssociatedObject(nested,&DY778IdentityRoomScopeKey,roomID,OBJC_ASSOCIATION_COPY_NONATOMIC);
    }
}
static NSString *DY778IdentityRoomScope(id object) {
    if (!object) return nil;
    id scoped=objc_getAssociatedObject(object,&DY778IdentityRoomScopeKey);
    if ([scoped isKindOfClass:NSString.class] && [scoped length]) return scoped;
    NSString *room=DY778IdentityRoom(object);
    if (room.length) return room;
    for (NSString *key in @[@"roomModel",@"room",@"context"]) {
        room=DY778IdentityRoom(DY778LiveRoomValue(object,key));
        if (room.length) return room;
    }
    return nil;
}
BOOL DY778LiveIdentityGuestForObjects(id object, id context) {
    NSString *room=DY778IdentityRoomScope(object) ?: DY778IdentityRoomScope(context);

    if (!room.length) {
        NSString *name=object ? NSStringFromClass(object_getClass(object)) : @"";
        if ([name hasPrefix:@"IESLiveIM"] || [name hasPrefix:@"HTSLiveMessageActionCreator"])
            room=[DY778IdentityScope() currentRoomID];
    }
    return room.length && DY778LiveIdentityGuestForRoom(room);
}
BOOL DY778LiveIdentitySetNextRoomGuest(NSString *roomID, BOOL guest) {
    return [DY778IdentityScope() setNextRoomGuest:guest roomID:roomID];
}
id DY778LiveIdentityPrepareNextRoom(NSString *roomID, BOOL guest) {
    return [DY778IdentityScope() prepareNextRoomGuest:guest roomID:roomID];
}
void DY778LiveIdentityCancelNextRoom(NSString *roomID, id token) {
    [DY778IdentityScope() cancelNextRoomID:roomID token:token];
}
void DY778LiveIdentityAbandonNextRoom(NSString *roomID, id token) {
    [DY778IdentityScope() abandonNextRoomID:roomID token:token];
}
id DY778LiveIdentityRetainPlaybackRoom(NSString *roomID, BOOL guest) {
    return [DY778IdentityScope() retainPlaybackRoomID:roomID guest:guest];
}
void DY778LiveIdentityReleasePlaybackRoom(id token) { [DY778IdentityScope() releasePlaybackToken:token]; }
BOOL DY778LiveIdentityHasRoom(NSString *roomID) { return [DY778IdentityScope() hasRoom:roomID]; }
static BOOL DY778IdentitySignature(Class cls, SEL sel, const char *result, const char *args) {
    Method method=cls ? class_getInstanceMethod(cls,sel) : NULL;
    if (!method || method_getNumberOfArguments(method)!=strlen(args)+2) return NO;
    char type[64]; method_getReturnType(method,type,sizeof(type));
    if (!strchr(result,type[0])) return NO;
    for (size_t i=0;i<strlen(args);i++) {
        method_getArgumentType(method,(unsigned)i+2,type,sizeof(type));
        if (args[i]=='B' ? (type[0]!='B' && type[0]!='c') : type[0]!=args[i]) return NO;
    }
    return YES;
}
static BOOL DY778IdentityCan(id obj, NSString *selector, const char *result, const char *args) {
    if (!obj) return NO;
    SEL sel=NSSelectorFromString(selector);

    @try {
        if (![obj respondsToSelector:sel]) return NO;
        NSMethodSignature *sig=[obj methodSignatureForSelector:sel];
        if (!sig || sig.numberOfArguments!=strlen(args)+2 || !strchr(result,sig.methodReturnType[0])) return NO;
        for (size_t i=0;i<strlen(args);i++) {
            char t=[sig getArgumentTypeAtIndex:i+2][0];
            if (args[i]=='B' ? t!='B' && t!='c' : t!=args[i]) return NO;
        }
        return YES;
    } @catch (__unused NSException *e) { return NO; }
}
static void DY778IdentityCall(id obj, NSString *selector) {
    if (DY778IdentityCan(obj,selector,"v","")) ((void (*)(id,SEL))objc_msgSend)(obj,NSSelectorFromString(selector));
}

static void DY778IdentityStartMessages(id creator) {
    DY778IdentityCall(creator,@"start");
    DY778IdentityCall(creator,@"startMessageDispatch");
    DY778IdentityCall(creator,@"startMessageDispatchSync");
}
static void DY778IdentitySet(id obj, NSString *selector, id value) {
    if (DY778IdentityCan(obj,selector,"v","@")) ((void (*)(id,SEL,id))objc_msgSend)(obj,NSSelectorFromString(selector),value);
}
static void DY778IdentityMain(dispatch_block_t block) {
    if (NSThread.isMainThread) block(); else dispatch_async(dispatch_get_main_queue(),block);
}
static BOOL DY778IdentityAccountMatches(NSString *account, NSUInteger generation) {
    (void)DY778CurrentAccountID();
    NSUInteger current=0;
    NSString *identifier=DY778AccountScopeCaptureKnownID(&current);
    return current==generation && [(account ?: @"") isEqual:(identifier ?: @"")];
}
static NSString *DY778IdentityRoom(id obj) { return DY778LiveContextRoomID(obj); }

static BOOL DY778IdentityClaimSuspension(id object, id __autoreleasing *session) {
    @synchronized (object) {
        if ([objc_getAssociatedObject(object,&DY778IdentitySuspendedKey) boolValue]) return NO;
        if (session) *session=objc_getAssociatedObject(object,&DY778IdentityObjectSessionKey);
        objc_setAssociatedObject(object,&DY778IdentitySuspendedKey,@YES,OBJC_ASSOCIATION_RETAIN);
        return YES;
    }
}
static BOOL DY778IdentitySuspensionMatches(id object, id session) {
    return objc_getAssociatedObject(object,&DY778IdentityObjectSessionKey)==session &&
        [objc_getAssociatedObject(object,&DY778IdentitySuspendedKey) boolValue];
}
@interface DY778IdentityState : NSObject {
@public DY778IdentityTransaction _transaction;
}
@property(nonatomic,weak) UIViewController *owner;
@property(nonatomic,copy) NSString *roomID;
@property(nonatomic,strong) NSObject *identityToken;
@property(nonatomic,strong) DY778LiveFloatingButton *button;
@property(nonatomic,strong) NSTimer *deadlineTimer;
@property(nonatomic,strong) id creator;
@property(nonatomic,strong) id service;
@property(nonatomic,strong) id decoder;
@property(nonatomic,strong) id config;
@property(nonatomic,strong) id receiver, previousClient, diContext;
@property(nonatomic) BOOL usesMessageClient;
@property(nonatomic,copy) NSString *accountID;
@property(nonatomic) NSUInteger accountGeneration;
@property(nonatomic) BOOL targetGuest;
@property(nonatomic) BOOL entryCaptured;
@property(nonatomic) BOOL riskNotified;
@property(nonatomic) BOOL failureHandled;
- (void)refresh;
- (void)switchIdentity;
- (void)stopConnections;
- (void)setConnectionsSuspended:(BOOL)suspended;
- (void)fail:(NSString *)message;
- (BOOL)isCurrent;
- (void)receivedEntry:(id)room error:(id)error ticket:(uint64_t)ticket;
- (void)invalidate;
@end
static void DY778IdentityPublish(void) {
    NSMutableSet<NSString *> *rooms=[NSMutableSet set];
    for (DY778IdentityState *s in DY778IdentityStates.allObjects)
        if (s.owner && s.roomID.length && (DY778IdentityBusy(s->_transaction) || s->_transaction.phase==DY778IdentityBlocked))
            [rooms addObject:s.roomID];
    BOOL roomsChanged;
    @synchronized(DY778IdentityScope()) {
        roomsChanged=![DY778IdentityBlockedRooms isEqualToSet:rooms];
        DY778IdentityBlockedRooms=[rooms copy];
    }
    BOOL blocked=rooms.count!=0;
    BOOL changed=atomic_exchange(&DY778IdentityAutomationBlocked,blocked)!=blocked;
    if (!changed && !roomsChanged) return;
    [NSNotificationCenter.defaultCenter postNotificationName:DY778PreferencesChangedNotification object:nil userInfo:@{@"key":@"liveTools.identityState"}];
}
BOOL DY778LiveIdentityBlocksAutomation(void) { return atomic_load(&DY778IdentityAutomationBlocked); }
BOOL DY778LiveIdentityBlocksAutomationForRoom(NSString *roomID) {
    if (!roomID.length) return DY778LiveIdentityBlocksAutomation();
    if (DY778LiveIdentityGuestForRoom(roomID)) return YES;

    @synchronized(DY778IdentityScope()) {
        return [DY778IdentityBlockedRooms containsObject:roomID];
    }
}
BOOL DY778LiveIdentityAutomaticActionsPaused(void) {

    return atomic_load(&DY778IdentityAutomationBlocked) || DY778LiveToolsStealthActive();
}
@implementation DY778IdentityState
- (instancetype)init {
    if ((self=[super init])) [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(overlaysChanged:) name:DY778LiveOverlaysVisibilityDidChangeNotification object:nil];
    return self;
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [DY778IdentityScope() clearToken:self.identityToken];
    [self.deadlineTimer invalidate]; [self.button removeFromSuperview];
}
- (void)overlaysChanged:(NSNotification *)notification {
    if (notification.object==self.owner.viewIfLoaded) [self refresh];
}
- (BOOL)isCurrent { return DY778LiveToolsOwnerIsCurrent(self.owner,self.roomID); }
- (void)refresh {
    if (!DY778IdentityBusy(_transaction) && _transaction.phase!=DY778IdentityBlocked)
        DY778LiveIdentityPresentationBind(self.owner,self.roomID,self.identityToken,DY778LiveIdentityGuestForRoom(self.roomID));
    UIView *view=self.owner.viewIfLoaded;

    BOOL show=DY778Bool(@"liveTools.identityButton") && self.roomID.length && view.window &&
        !self.owner.isBeingDismissed && UIApplication.sharedApplication.applicationState==UIApplicationStateActive;
    if (!show) { [self.button removeFromSuperview]; return; }
    if (!self.button) {
        self.button=[[DY778LiveFloatingButton alloc] initWithFrame:CGRectZero];
        self.button.positionKey=@"liveTools.identityPosition"; self.button.overlayRole=DY778LiveOverlayRoleIdentity;
        self.button.accessibilityHint=@"点按切换当前直播间身份，可拖动位置";
        [self.button addTarget:self action:@selector(switchIdentity) forControlEvents:UIControlEventTouchUpInside];
    }
    BOOL guest=DY778LiveIdentityGuestForRoom(self.roomID);
    self.button.symbol.image=[UIImage systemImageNamed:guest ? @"eye.slash" : @"person.crop.circle"];
    self.button.detail.text=guest ? @"游客" : @"账号";
    self.button.symbol.tintColor=guest ? [DY778Accent() resolvedColorWithTraitCollection:[UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark]] : UIColor.whiteColor;
    self.button.accessibilityLabel=guest ? @"当前游客身份，切换为账号" : @"当前账号身份，切换为游客";
    self.button.busy=DY778IdentityBusy(_transaction);
    BOOL modal=NO;
    for (UIViewController *owner=self.owner; owner; owner=owner.parentViewController)
        if (owner.presentedViewController && !owner.presentedViewController.isBeingDismissed) { modal=YES; break; }
    self.button.hidden=![self isCurrent] || modal || DY778LiveOverlaysHidden(self.owner);
    if (_transaction.phase==DY778IdentityBlocked) {
        self.button.symbol.image=[UIImage systemImageNamed:@"exclamationmark.circle"];
        self.button.detail.text=@"暂停";
        self.button.accessibilityLabel=@"直播连接已暂停";
    }
    if (self.button.superview!=view) [view addSubview:self.button];
    [self.button fitInParent]; [view bringSubviewToFront:self.button];
}

- (void)setConnectionsSuspended:(BOOL)suspended {
    id creator=self.creator ?: DY778LiveRoomValue(self.owner,@"messageActionCreator");
    id process=DY778LiveRoomValue(self.owner,@"enterProcess"), guarder=DY778LiveRoomValue(process,@"roomGuarder");
    for (id object in @[creator ?: NSNull.null, process ?: NSNull.null, guarder ?: NSNull.null,
                        DY778LiveRoomValue(guarder,@"audiencePing") ?: NSNull.null,
                        DY778LiveRoomValue(creator,@"imClient") ?: NSNull.null]) {
        if (object==NSNull.null) continue;
        objc_setAssociatedObject(object,&DY778IdentitySuspendedKey,suspended ? @YES : nil,OBJC_ASSOCIATION_RETAIN);
        objc_setAssociatedObject(object,&DY778IdentityObjectSessionKey,self.identityToken,OBJC_ASSOCIATION_RETAIN);
    }
    if (process) objc_setAssociatedObject(process,&DY778IdentityEntryAllowedKey,nil,OBJC_ASSOCIATION_RETAIN);
}
- (void)stopConnections {
    id creator=self.creator ?: DY778LiveRoomValue(self.owner,@"messageActionCreator");
    DY778IdentityCall(creator,@"stop");
    id guarder=DY778LiveRoomValue(DY778LiveRoomValue(self.owner,@"enterProcess"),@"roomGuarder");
    DY778IdentityCall(guarder,@"cancelPermissionTimer");
    DY778IdentityCall(DY778LiveRoomValue(guarder,@"audiencePing"),@"stopAudiencePing");
}
- (void)fail:(NSString *)message {
    if (!self.roomID.length || self.failureHandled ||
        ![self.roomID isEqualToString:DY778IdentityRoom(self.owner)]) return;
    self.failureHandled=YES;
    DY778LiveIdentityPresentationSuspend(self.owner);
    [self setConnectionsSuspended:YES];
    _transaction.phase=DY778IdentityBlocked; ++_transaction.generation;
    [self.deadlineTimer invalidate]; self.deadlineTimer=nil;
    [self stopConnections];
    [self refresh]; DY778IdentityPublish();
    if (!self.riskNotified) {
        self.riskNotified=YES;
        DY778ShowToast(@"liveIdentity",message,NO,NO);
        [[[UINotificationFeedbackGenerator alloc] init] notificationOccurred:UINotificationFeedbackTypeWarning];
    }
}
- (void)switchIdentity {
    if (!DY778Bool(@"liveTools.identityButton")) { [self refresh]; return; }
    if (_transaction.phase==DY778IdentityBlocked) { DY778Toast(@"当前连接已暂停，请退出直播间后重新进入"); return; }
    if (DY778IdentityBusy(_transaction)) { DY778Toast(@"正在切换身份，请稍候"); return; }
    if (![self isCurrent]) { DY778Toast(@"直播间尚未就绪，请稍后再试"); return; }
    if (self.owner.presentedViewController) { DY778Toast(@"请先关闭当前弹窗"); return; }
    [DY778IdentityScope() bindRoomID:self.roomID token:self.identityToken defaultGuest:DY778IdentityDefaultGuest()];
    BOOL target=!DY778LiveIdentityGuestForRoom(self.roomID);
    NSString *problem=target ? DY778LiveGuestConfigurationProblem() : nil;
    if (problem.length) { DY778Toast(problem); return; }
    if (!target && !DY778CurrentAccountID().length) { DY778Toast(@"请先返回首页登录账号"); return; }
    id process=DY778LiveRoomValue(self.owner,@"enterProcess");
    id creator=DY778LiveRoomValue(self.owner,@"messageActionCreator");
    id service=DY778LiveRoomValue(self.owner,@"roomModel");
    id oldClient=DY778LiveRoomValue(creator,@"imClient");
    id decoder=objc_getAssociatedObject(creator,&DY778IdentityDecoderKey) ?: objc_getAssociatedObject(oldClient,&DY778IdentityDecoderKey);
    if (!decoder) decoder=DY778LiveRoomValue(DY778LiveRoomValue(oldClient,@"imConfig"),@"decoder");
    id config=DY778LiveRoomValue(creator,@"messageConfig") ?: DY778LiveRoomValue(oldClient,@"bizConfig");
    Class messageClass=NSClassFromString(@"IESLiveIMMessageClient");
    BOOL messageClient=messageClass && [oldClient isKindOfClass:messageClass];
    id receiver=messageClient ? DY778LiveRoomValue(oldClient,@"receiver") : creator;
    id context=DY778LiveRoomValue(oldClient,@"attachingDIContext") ?: DY778LiveRoomValue(creator,@"attachingDIContext");
    Class clientClass=messageClient ? messageClass : NSClassFromString(@"IESLiveIMBaseClient");
    BOOL clientReady=messageClient ?
        DY778IdentitySignature(clientClass,NSSelectorFromString(@"initWithConfig:receiver:diContext:"),"@","@@@") :
        (DY778IdentityCan(creator,@"setUseUnifiedClient:","v","B") &&
         DY778IdentitySignature(clientClass,NSSelectorFromString(@"initWithConfig:netConfig:decoder:"),"@","@@@") &&
         DY778IdentitySignature(clientClass,NSSelectorFromString(@"setDataReceiver:"),"v","@"));
    BOOL ready=clientReady && DY778IdentityCan(service,@"exitRoom:","v","@") &&
        DY778IdentityCan(process,@"enterRoomWithoutDispatch","v","") &&
        DY778IdentityCan(creator,@"stop","v","") && DY778IdentityCan(creator,@"start","v","") &&
        DY778IdentityCan(creator,@"startMessageDispatch","v","") &&
        DY778IdentityCan(creator,@"setImClient:","v","@") &&
        [DY778IdentityInstalled containsObject:@"IESLiveRoomService.enterRoomWithRequestModel:finish:"];
    BOOL decoderReady=messageClient ? context!=nil : decoder!=nil;
    DY778RecordHook(@"LiveIdentity.currentRoomSwitch",ready && decoderReady && config && receiver);
    if (!ready || !decoderReady || !config || !receiver || ![DY778IdentityRoom(service) isEqualToString:self.roomID]) {
        DY778Toast(@"当前直播连接尚未就绪，请稍后重试"); return;
    }
    self.creator=creator; self.service=service; self.decoder=decoder; self.config=config;
    self.receiver=receiver; self.previousClient=oldClient; self.diContext=context; self.usesMessageClient=messageClient;
    for (id object in @[creator ?: NSNull.null,oldClient ?: NSNull.null,config ?: NSNull.null,
                        process ?: NSNull.null,service ?: NSNull.null,receiver ?: NSNull.null])
        if (object!=NSNull.null) DY778LiveIdentityAssociateRoom(object,self.roomID);
    (void)DY778CurrentAccountID();
    NSUInteger accountGeneration=0;
    self.accountID=DY778AccountScopeCaptureKnownID(&accountGeneration); self.accountGeneration=accountGeneration;
    self.targetGuest=target; self.entryCaptured=NO;
    self.failureHandled=NO; self.riskNotified=NO;
    uint64_t ticket=DY778IdentityBegin(&_transaction,CACurrentMediaTime()); if (!ticket) return;
    DY778LiveIdentityPresentationSuspend(self.owner);

    [self setConnectionsSuspended:YES];
    [self stopConnections]; DY778IdentityPublish(); [self refresh];
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    DY778ShowToast(@"liveIdentity",@"正在结束旧连接并切换身份…",YES,NO);
    __weak typeof(self) weakSelf=self;
    self.deadlineTimer=[NSTimer scheduledTimerWithTimeInterval:.5 repeats:YES block:^(NSTimer *timer) {
        DY778IdentityState *s=weakSelf;
        if (!s) { [timer invalidate]; return; }
        if (DY778IdentityExpire(&s->_transaction,CACurrentMediaTime())) [s fail:@"切换超时，已暂停自动请求。请退出直播间后重试"];
    }];
    ((void (*)(id,SEL,DY778IdentityExitFinish))objc_msgSend)(service,NSSelectorFromString(@"exitRoom:"),[^(BOOL success) {
        DY778IdentityMain(^{
            DY778IdentityState *s=weakSelf;
            if (!s || s->_transaction.generation!=ticket || s->_transaction.phase!=DY778IdentityLeaving) return;
            if (![s isCurrent] || !DY778IdentityAccountMatches(s.accountID,s.accountGeneration)) {
                [s fail:@"房间或账号已变化，本次切换已停止"]; return;
            }
            if (!DY778IdentityLeft(&s->_transaction,ticket,success,CACurrentMediaTime())) {
                [s fail:@"旧连接退出未确认，已停止切换。请退出直播间后重试"]; return;
            }

            if (![DY778IdentityScope() setGuest:s.targetGuest token:s.identityToken]) {
                [s fail:@"房间已变化，本次切换已停止"]; return;
            }
            id previous=[DY778IdentityScope() pushRequestGuest:s.targetGuest roomID:s.roomID];
            @try {

            id<DY778IdentityClient> client=s.usesMessageClient ?
                [(id<DY778IdentityClient>)[clientClass alloc] initWithConfig:s.config receiver:s.receiver diContext:s.diContext] :
                [(id<DY778IdentityClient>)[clientClass alloc] initWithConfig:s.config netConfig:s.creator decoder:s.decoder];
            if (!client) { [s fail:@"直播连接未能重建，请退出直播间后重新进入"]; return; }
            DY778LiveIdentityAssociateRoom(client,s.roomID);
            DY778LiveIdentityAssociateRoom(s.config,s.roomID);
            objc_setAssociatedObject(client,&DY778IdentityObjectSessionKey,s.identityToken,OBJC_ASSOCIATION_RETAIN);
            objc_setAssociatedObject(client,&DY778IdentitySuspendedKey,@YES,OBJC_ASSOCIATION_RETAIN);
            if (s.usesMessageClient) {

                for (NSString *key in @[@"httpFetchParamsCallback",@"wsFetchParamsCallback",@"heartbeatData",
                    @"firstFetchProcess",@"wrdsPreloadRoomIdArray",@"wrdsPreloadRangeN",@"enableStartEarlier",
                    @"memberEnterFilter",@"memberEnterDiscard",@"messageFrequency"]) {
                    id value=DY778LiveRoomValue(s.previousClient,key); if (value) DY778Write(client,key,value);
                }
                if (!s.targetGuest && DY778LiveRoomValue(s.previousClient,@"decisionService"))
                    DY778IdentityCall(client,@"setupDecisionService");
            } else {
                ((void (*)(id,SEL,BOOL))objc_msgSend)(s.creator,NSSelectorFromString(@"setUseUnifiedClient:"),NO);
                DY778IdentitySet(client,@"setDataReceiver:",s.creator);
            }
            DY778IdentitySet(s.creator,@"setImClient:",client);

            s.previousClient=nil;
            objc_setAssociatedObject(process,&DY778IdentityEntryAllowedKey,@YES,OBJC_ASSOCIATION_RETAIN);
            DY778IdentityCall(process,@"enterRoomWithoutDispatch");
            } @catch (__unused NSException *error) {
                [s fail:@"直播连接刷新失败，请退出直播间后重新进入"];
            } @finally { [DY778IdentityScope() restoreRequestContext:previous]; }

        });
    } copy]);
}
- (void)receivedEntry:(id)room error:(id)error ticket:(uint64_t)ticket {
    if (_transaction.generation!=ticket || _transaction.phase!=DY778IdentityEntering) return;
    if (![self isCurrent] || !DY778IdentityAccountMatches(self.accountID,self.accountGeneration)) {
        [self fail:@"房间或账号已变化，本次切换已停止"]; return;
    }
    NSString *returned=DY778IdentityRoom(room);
    BOOL success=room && !error && (!returned.length || [returned isEqualToString:self.roomID]);
    if (!DY778IdentityEntered(&_transaction,ticket,success,CACurrentMediaTime())) {
        [self fail:(self.targetGuest && DY778PreviewVerificationFailure(error)) ? @"游客连接需要验证，自动请求已暂停。请更新游客会话后重新进入" : @"新身份进房未成功，请退出直播间后重试"]; return;
    }
    [self setConnectionsSuspended:NO];
    DY778IdentityStartMessages(self.creator);
    id ping=DY778LiveRoomValue(DY778LiveRoomValue(DY778LiveRoomValue(self.owner,@"enterProcess"),@"roomGuarder"),@"audiencePing");
    if (DY778IdentityCan(ping,@"startAudiencePingImmediately:","v","B"))
        ((void (*)(id,SEL,BOOL))objc_msgSend)(ping,NSSelectorFromString(@"startAudiencePingImmediately:"),NO);
    [self.deadlineTimer invalidate]; self.deadlineTimer=nil;
    DY778LiveToolsIdentityDidEnter(self.owner,self.targetGuest);

    DY778LiveIdentityPresentationRefresh(self.owner,self.roomID,self.identityToken,self.targetGuest);
    [self refresh]; DY778IdentityPublish();
    DY778DismissToast(@"liveGuestEntry");
    __weak typeof(self) weakSelf=self;
    DY778ShowToastInWindow(@"liveIdentity",self.targetGuest ? @"已切换为游客身份 · 部分互动暂不可用" : @"已切换为账号身份进入直播间",
        self.owner.viewIfLoaded.window,^BOOL { return [weakSelf isCurrent]; },nil);
    [[[UINotificationFeedbackGenerator alloc] init] notificationOccurred:UINotificationFeedbackTypeSuccess];
    self.creator=nil; self.service=nil; self.decoder=nil; self.config=nil; self.receiver=nil; self.previousClient=nil; self.diContext=nil;
}
- (void)invalidate {
    DY778LiveIdentityPresentationSuspend(self.owner);
    if (DY778IdentityBusy(_transaction) || _transaction.phase==DY778IdentityBlocked) {
        [self setConnectionsSuspended:YES]; [self stopConnections];
    }

    [DY778IdentityScope() clearToken:self.identityToken];
    DY778IdentityCancel(&_transaction);
    [self.deadlineTimer invalidate]; self.deadlineTimer=nil; [self.button removeFromSuperview];
    self.roomID=nil; self.creator=nil; self.service=nil; self.decoder=nil; self.config=nil; self.receiver=nil; self.previousClient=nil; self.diContext=nil;
}
@end
static DY778IdentityState *DY778IdentityFind(id object, NSString *key) {
    for (DY778IdentityState *s in DY778IdentityStates.allObjects) {
        id candidate=[key isEqualToString:@"guarder"] ? DY778LiveRoomValue(DY778LiveRoomValue(s.owner,@"enterProcess"),@"roomGuarder") : DY778LiveRoomValue(s.owner,key);
        if (candidate==object && s.roomID.length) return s;
    }
    return nil;
}
@interface DY778IdentityEntryContext : NSObject
@property(nonatomic,weak) id service;
@property(nonatomic,weak) DY778IdentityState *state;
@property(nonatomic,strong) id session, requestToken;
@property(nonatomic,copy) NSString *roomID, *accountID;
@property(nonatomic) NSUInteger accountGeneration;
@property(nonatomic) uint64_t ticket, stateGeneration;
@property(nonatomic) BOOL guest, hadState;
@end
@implementation DY778IdentityEntryContext @end
static BOOL DY778IdentityEntryContextValid(DY778IdentityEntryContext *context, id room) {
    if (!context || !context.service ||
        objc_getAssociatedObject(context.service,&DY778IdentityRequestKey)!=context.requestToken ||
        !DY778IdentityAccountMatches(context.accountID,context.accountGeneration)) return NO;
    NSString *returned=DY778IdentityRoom(room);
    if (returned.length && context.roomID.length && ![returned isEqual:context.roomID]) return NO;
    DY778IdentityState *state=context.state ?: DY778IdentityFind(context.service,@"roomModel");
    if (context.hadState && (!state || state.identityToken!=context.session ||
        state->_transaction.generation!=context.stateGeneration)) return NO;
    if (context.ticket && (!state || state->_transaction.generation!=context.ticket ||
        state->_transaction.phase!=DY778IdentityEntering || ![state isCurrent])) return NO;
    if (state && (![state.roomID isEqual:context.roomID] ||
        DY778LiveRoomValue(state.owner,@"roomModel")!=context.service ||
        state->_transaction.phase==DY778IdentityLeaving || state->_transaction.phase==DY778IdentityBlocked)) return NO;

    return !context.roomID.length || DY778LiveIdentityGuestForRoom(context.roomID)==context.guest;
}
void DY778LiveIdentityRefresh(UIViewController *owner, NSString *roomID) {
    if (!owner || !roomID.length) return;
    DY778IdentityState *s=objc_getAssociatedObject(owner,&DY778IdentityStateKey);
    if (s && ![s.roomID isEqualToString:roomID]) {
        [DY778IdentityScope() clearRoomGuest:s.roomID token:s.identityToken];
        [s invalidate]; s=nil;
    }
    if (!s) {
        s=[DY778IdentityState new]; s.owner=owner; s.roomID=roomID; s.identityToken=[NSObject new];
        objc_setAssociatedObject(owner,&DY778IdentityStateKey,s,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [DY778IdentityStates addObject:s];
        id process=DY778LiveRoomValue(owner,@"enterProcess"), creator=DY778LiveRoomValue(owner,@"messageActionCreator");
        id guarder=DY778LiveRoomValue(process,@"roomGuarder");
        BOOL pendingFailure=NO;
        for (id object in @[creator ?: NSNull.null,process ?: NSNull.null,guarder ?: NSNull.null,
                            DY778LiveRoomValue(guarder,@"audiencePing") ?: NSNull.null,
                            DY778LiveRoomValue(creator,@"imClient") ?: NSNull.null]) {
            if (object==NSNull.null) continue;
            id previous=objc_getAssociatedObject(object,&DY778IdentityObjectSessionKey);
            if (!previous && [objc_getAssociatedObject(object,&DY778IdentitySuspendedKey) boolValue]) pendingFailure=YES;
            if (previous && previous!=s.identityToken)
                objc_setAssociatedObject(object,&DY778IdentitySuspendedKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(object,&DY778IdentityObjectSessionKey,s.identityToken,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            DY778LiveIdentityAssociateRoom(object,roomID);
        }
        DY778LiveIdentityAssociateRoom(owner,roomID);
        DY778LiveIdentityAssociateRoom(DY778LiveRoomValue(creator,@"imClient"),roomID);
        if (pendingFailure) [s fail:@"游客连接需要验证，已暂停自动请求。请更新游客会话后重新进入"];
    }
    if ([s isCurrent]) [DY778IdentityScope() bindRoomID:roomID token:s.identityToken defaultGuest:DY778IdentityDefaultGuest()];
    [s refresh];
    DY778IdentityPublish();
}
void DY778LiveIdentityDeactivate(UIViewController *owner) {
    DY778IdentityState *s=objc_getAssociatedObject(owner,&DY778IdentityStateKey);
    NSString *roomID=s.roomID ?: DY778IdentityRoom(owner);
    [DY778IdentityScope() clearRoomGuest:roomID token:s.identityToken];
    [s invalidate]; objc_setAssociatedObject(owner,&DY778IdentityStateKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (s) DY778IdentityPublish();
}
void DY778LiveIdentityDeactivateTemporarily(UIViewController *owner) {
    DY778IdentityState *s=objc_getAssociatedObject(owner,&DY778IdentityStateKey);

    [s.button removeFromSuperview];
    if (s) DY778IdentityPublish();
}
void DY778LiveIdentityPause(UIViewController *owner) {
    DY778IdentityState *s=objc_getAssociatedObject(owner,&DY778IdentityStateKey);
    if (s && DY778IdentityBusy(s->_transaction)) [s fail:@"切换已暂停，请返回直播间后退出重进"];
    [s refresh];
}
static void DY778IdentityInstall(NSString *className, NSString *name, const char *result, const char *args, id block, IMP *original) {
    NSString *key=[NSString stringWithFormat:@"%@.%@",className,name];
    Class cls=NSClassFromString(className); SEL sel=NSSelectorFromString(name);
    if ([DY778IdentityInstalled containsObject:key] || !DY778IdentitySignature(cls,sel,result,args)) return;
    IMP replacement=imp_implementationWithBlock(block);
    BOOL ok=DY778Hook(cls,sel,replacement,original);
    if (ok) [DY778IdentityInstalled addObject:key]; else imp_removeBlock(replacement);
    DY778RecordHook([@"LiveIdentity." stringByAppendingString:key],ok);
}
void DY778InstallLiveIdentityHooks(void) {
    if (!DY778IdentityInstalled) { DY778IdentityInstalled=[NSMutableSet set]; DY778IdentityStates=[NSHashTable weakObjectsHashTable]; }
    DY778InstallLiveIdentityPresentationHooks();
    for (NSArray *pair in @[@[@"HTSLiveMessageActionCreator",@"start"],
                           @[@"HTSLiveMessageActionCreator",@"startMessageDispatch"], @[@"HTSLiveMessageActionCreator",@"startMessageDispatchSync"],
                           @[@"IESLiveIMBaseActionCreator",@"startMessageDispatch"],
                           @[@"IESLiveIMMessageClient",@"start"], @[@"IESLiveIMMessageClient",@"reconnect"],
                           @[@"IESLiveIMBaseActionCreator",@"start"], @[@"IESLiveIMBaseActionCreator",@"reconnect"],
                           @[@"IESLiveIMClientWrapper",@"start"], @[@"IESLiveIMClientWrapper",@"reconnect"],
                           @[@"IESLiveAudienceRoomStateGuarder",@"checkLiveRoomAlive"],
                           @[@"HTSLiveAudiencePingApi",@"checkLiveRoomAlive"],
                           @[@"IESLiveAudienceRoomEnterProcess",@"enterRoomWithoutDispatch"]]) {
        NSString *selector=pair[1]; __block IMP original=NULL;
        DY778IdentityInstall(pair[0],selector,"v","",^(id obj) {
            BOOL entryAllowed=[selector isEqualToString:@"enterRoomWithoutDispatch"] &&
                [objc_getAssociatedObject(obj,&DY778IdentityEntryAllowedKey) boolValue];
            if ([objc_getAssociatedObject(obj,&DY778IdentitySuspendedKey) boolValue] && !entryAllowed) return;
            NSString *room=DY778IdentityRoom(obj) ?: DY778IdentityRoomScope(obj) ?: [DY778IdentityScope() currentRoomID];
            DY778LiveIdentityAssociateRoom(obj,room);
            DY778LiveIdentityAssociateRoom(DY778LiveRoomValue(obj,@"imClient"),room);
            id previous=[DY778IdentityScope() pushRequestGuest:DY778LiveIdentityGuestForRoom(room) roomID:room];
            @try { ((void (*)(id,SEL))original)(obj,NSSelectorFromString(selector)); }
            @finally { [DY778IdentityScope() restoreRequestContext:previous]; }
        },&original);
    }
    static IMP retry,permission,pingRequest;
    DY778IdentityInstall(@"IESLiveAudienceRoomEnterProcess",@"tryEnterRoom:retryIndex:","v","qQ",^(id obj,long long kind,unsigned long long index) {
        BOOL firstEntry=index==0 && [objc_getAssociatedObject(obj,&DY778IdentityEntryAllowedKey) boolValue];
        if ([objc_getAssociatedObject(obj,&DY778IdentitySuspendedKey) boolValue] && !firstEntry) return;
        ((void (*)(id,SEL,long long,unsigned long long))retry)(obj,NSSelectorFromString(@"tryEnterRoom:retryIndex:"),kind,index);
    },&retry);
    DY778IdentityInstall(@"IESLiveAudienceRoomStateGuarder",@"fetchPermissionaWithSyncData:","v","@",^(id obj,id data) {
        if ([objc_getAssociatedObject(obj,&DY778IdentitySuspendedKey) boolValue]) return;
        ((void (*)(id,SEL,id))permission)(obj,NSSelectorFromString(@"fetchPermissionaWithSyncData:"),data);
    },&permission);
    DY778IdentityInstall(@"HTSLiveAudiencePingApi",@"requestWithOnlyStatus:","v","B",^(id obj,BOOL onlyStatus) {
        if ([objc_getAssociatedObject(obj,&DY778IdentitySuspendedKey) boolValue]) return;
        ((void (*)(id,SEL,BOOL))pingRequest)(obj,NSSelectorFromString(@"requestWithOnlyStatus:"),onlyStatus);
    },&pingRequest);
    static IMP setup,noRetry,remoteError;
    DY778IdentityInstall(@"IESLiveIMBaseActionCreator",@"setupWithMessageConfig:decoder:","v","@@",^(id obj,id config,id decoder) {
        NSString *room=DY778IdentityRoomScope(config) ?: DY778IdentityRoomScope(obj) ?: [DY778IdentityScope() currentRoomID];
        DY778LiveIdentityAssociateRoom(obj,room);
        DY778LiveIdentityAssociateRoom(config,room);
        DY778LiveIdentityAssociateRoom(decoder,room);
        objc_setAssociatedObject(obj,&DY778IdentityDecoderKey,decoder,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        ((void (*)(id,SEL,id,id))setup)(obj,NSSelectorFromString(@"setupWithMessageConfig:decoder:"),config,decoder);
    },&setup);
    for (NSString *className in @[@"IESLiveRoomService",@"HTSLiveRoomAPI"]) {
        __block IMP entry=NULL,exit=NULL;
        BOOL serviceBoundary=[className isEqualToString:@"IESLiveRoomService"];
        DY778IdentityInstall(className,@"enterRoomWithRequestModel:finish:","v","@@",^(id obj,id request,DY778IdentityEntryFinish finish) {
            DY778IdentityEntryFinish nativeFinish=[finish copy];
            NSString *requestRoom=DY778IdentityRoom(request) ?: DY778IdentityRoom(obj);
            DY778PrepareLiveCardIdentity(requestRoom);
            BOOL guest=[DY778IdentityScope() prepareRoomID:requestRoom defaultGuest:DY778IdentityDefaultGuest()];
            DY778LiveIdentityAssociateRoom(obj,requestRoom);
            DY778LiveIdentityAssociateRoom(request,requestRoom);
            NSDictionary *snapshot=@{@"room":requestRoom ?: @"",@"guest":@(guest)};
            objc_setAssociatedObject(obj,&DY778IdentityServiceIdentityKey,snapshot,OBJC_ASSOCIATION_RETAIN);
            DY778IdentityState *s=serviceBoundary && NSThread.isMainThread ? DY778IdentityFind(obj,@"roomModel") : nil;
            uint64_t ticket=0;
            if (s && s->_transaction.phase==DY778IdentityEntering && !s.entryCaptured) {
                s.entryCaptured=YES; ticket=s->_transaction.generation;
                objc_setAssociatedObject(DY778LiveRoomValue(s.owner,@"enterProcess"),&DY778IdentityEntryAllowedKey,nil,OBJC_ASSOCIATION_RETAIN);
            }
            NSObject *requestToken=[NSObject new];
            objc_setAssociatedObject(obj,&DY778IdentityRequestKey,requestToken,OBJC_ASSOCIATION_RETAIN);
            DY778IdentityEntryContext *context=nil;
            if (serviceBoundary) {
                context=[DY778IdentityEntryContext new]; context.service=obj; context.state=s;
                context.session=s.identityToken; context.hadState=s!=nil;
                context.stateGeneration=s ? s->_transaction.generation : 0;
                context.requestToken=requestToken; context.roomID=requestRoom; context.guest=guest; context.ticket=ticket;
                (void)DY778CurrentAccountID(); NSUInteger generation=0;
                context.accountID=DY778AccountScopeCaptureKnownID(&generation); context.accountGeneration=generation;
                if (request) objc_setAssociatedObject(request,&DY778IdentityEntryContextKey,context,OBJC_ASSOCIATION_RETAIN);
            } else {
                context=objc_getAssociatedObject(request,&DY778IdentityEntryContextKey) ?:
                    NSThread.currentThread.threadDictionary[DY778IdentityEntryThreadKey];
                if (context && context.roomID.length && requestRoom.length && ![context.roomID isEqual:requestRoom]) context=nil;
            }
            __block BOOL completionDelivered=NO;
            DY778IdentityEntryFinish completion=nativeFinish;

            if (serviceBoundary || context) completion=[^(id room,id error) {
                @synchronized (requestToken) {
                    if (completionDelivered) return;
                    completionDelivered=YES;
                }
                DY778IdentityMain(^{
                    if (objc_getAssociatedObject(obj,&DY778IdentityRequestKey)!=requestToken) return;
                    if (!DY778IdentityEntryContextValid(context,room)) return;
                    DY778IdentityState *state=context.state ?: DY778IdentityFind(context.service,@"roomModel");

                    id previous=[DY778IdentityScope() pushRequestGuest:guest roomID:requestRoom];
                    @try {
                        if (nativeFinish) nativeFinish(room,error);
                        if (serviceBoundary && ticket) [state receivedEntry:room error:error ticket:ticket];
                        else if (serviceBoundary && guest && DY778LiveIdentityGuestForRoom(requestRoom) && DY778PreviewVerificationFailure(error))
                            [state fail:@"游客连接需要验证，已暂停自动请求。请更新游客会话后重新进入"];
                    }
                    @finally { [DY778IdentityScope() restoreRequestContext:previous]; }
                });
            } copy];
            id previous=[DY778IdentityScope() pushRequestGuest:guest roomID:requestRoom];
            NSMutableDictionary *thread=NSThread.currentThread.threadDictionary;
            id previousEntry=thread[DY778IdentityEntryThreadKey];
            if (context) thread[DY778IdentityEntryThreadKey]=context;
            @try { ((void (*)(id,SEL,id,DY778IdentityEntryFinish))entry)(obj,NSSelectorFromString(@"enterRoomWithRequestModel:finish:"),request,completion); }
            @finally {
                if (previousEntry) thread[DY778IdentityEntryThreadKey]=previousEntry; else [thread removeObjectForKey:DY778IdentityEntryThreadKey];
                [DY778IdentityScope() restoreRequestContext:previous];
            }
        },&entry);
        DY778IdentityInstall(className,@"exitRoom:","v","@",^(id obj,DY778IdentityExitFinish finish) {
            DY778IdentityExitFinish nativeFinish=[finish copy];
            NSDictionary *snapshot=objc_getAssociatedObject(obj,&DY778IdentityServiceIdentityKey);
            NSString *room=snapshot[@"room"] ?: DY778IdentityRoom(obj);
            BOOL guest=snapshot ? [snapshot[@"guest"] boolValue] : DY778LiveIdentityGuestForRoom(room);

            id previous=[DY778IdentityScope() pushRequestGuest:guest roomID:room];
            @try { ((void (*)(id,SEL,DY778IdentityExitFinish))exit)(obj,NSSelectorFromString(@"exitRoom:"),nativeFinish); }
            @finally { [DY778IdentityScope() restoreRequestContext:previous]; }
        },&exit);
    }
    DY778IdentityInstall(@"IESLiveAudienceRoomEnterProcess",@"noNeedRetryEnterRoom:","Bc","@",^BOOL(id obj,id error) {
        if ([objc_getAssociatedObject(obj,&DY778IdentitySuspendedKey) boolValue]) return YES;
        if (DY778LiveToolsStealthActive() && DY778PreviewVerificationFailure(error)) {
            DY778IdentityClaimSuspension(obj,NULL);
            return YES;
        }
        return ((BOOL (*)(id,SEL,id))noRetry)(obj,NSSelectorFromString(@"noNeedRetryEnterRoom:"),error);
    },&noRetry);
    DY778IdentityInstall(@"IESLiveAudienceRoomStateGuarder",@"handleRemoteError:","v","@",^(id obj,id error) {
        if ([objc_getAssociatedObject(obj,&DY778IdentitySuspendedKey) boolValue]) return;
        if (DY778LiveToolsStealthActive() && DY778PreviewVerificationFailure(error)) {
            id session=nil;
            if (!DY778IdentityClaimSuspension(obj,&session)) return;
            DY778IdentityMain(^{
                if (!DY778IdentitySuspensionMatches(obj,session)) return;
                DY778IdentityCall(obj,@"cancelPermissionTimer");
                DY778IdentityCall(DY778LiveRoomValue(obj,@"audiencePing"),@"stopAudiencePing");
                DY778IdentityState *state=DY778IdentityFind(obj,@"guarder");
                if (session && state.identityToken!=session) return;
                [state fail:@"游客连接需要验证，已暂停自动请求。请更新游客会话后重新进入"];
            });
        }
        ((void (*)(id,SEL,id))remoteError)(obj,NSSelectorFromString(@"handleRemoteError:"),error);
    },&remoteError);
    for (NSString *clientName in @[@"IESLiveIMClientWrapper",@"IESLiveIMMessageClient"]) {
        __block IMP channelClosed=NULL;
        DY778IdentityInstall(clientName,@"channel:closed:","v","@@",^(id obj,id channel,id error) {
        if ([objc_getAssociatedObject(obj,&DY778IdentitySuspendedKey) boolValue]) return;
        BOOL rejected=DY778LiveToolsStealthActive() && DY778PreviewVerificationFailure(error);
        id session=nil;
        if (rejected && !DY778IdentityClaimSuspension(obj,&session)) return;
        ((void (*)(id,SEL,id,id))channelClosed)(obj,NSSelectorFromString(@"channel:closed:"),channel,error);
        if (rejected) DY778IdentityMain(^{
            if (!DY778IdentitySuspensionMatches(obj,session)) return;
            DY778IdentityCall(obj,@"stop");
            for (DY778IdentityState *s in DY778IdentityStates.allObjects)
                if ((!session || s.identityToken==session) && DY778LiveRoomValue(DY778LiveRoomValue(s.owner,@"messageActionCreator"),@"imClient")==obj)
                    [s fail:@"游客消息连接需要验证，已暂停自动请求。请更新游客会话后重新进入"];
        });
    },&channelClosed);
    }

    for (NSArray *pair in @[@[@"IESLiveIMClientWrapper",@"channel:opened:"],
                           @[@"IESLiveIMClientWrapper",@"channel:received:"],
                           @[@"IESLiveIMBaseClient",@"channel:opened:"],
                           @[@"IESLiveIMMessageClient",@"channel:received:"]]) {
        __block IMP callback=NULL; SEL selector=NSSelectorFromString(pair[1]);
        DY778IdentityInstall(pair[0],pair[1],"v","@@",^(id obj,id channel,id payload) {
            if ([objc_getAssociatedObject(obj,&DY778IdentitySuspendedKey) boolValue]) return;
            ((void (*)(id,SEL,id,id))callback)(obj,selector,channel,payload);
        },&callback);
    }
}
