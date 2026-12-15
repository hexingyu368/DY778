// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveLike.h"
#import "DY778Core.h"
#import "DY778LiveTools.h"
#import "DY778LiveIdentity.h"
#import "DY778LiveLikePolicy.h"
#import <QuartzCore/QuartzCore.h>

// 绑定当前直播间真实手势的原生调用；调用次数与上传回执分开。
// Swift 兼容路径只记录调用返回，不推断内部计数或服务器接受。
static NSString *const DY778LikeChannel = @"liveLike";
static char DY778LikeReceiptKey;

static bool DY778LikeCanEmit(const DY778LiveLikeProgress *p, bool nativeReplay, double now) {
    if (!nativeReplay) return DY778LiveLikeCanEmit(p, now);
    return !p->failed && p->emitted < p->target && now >= p->nextAction;
}
static bool DY778LikeRecordEmission(DY778LiveLikeProgress *p, bool nativeReplay, double now) {
    if (!nativeReplay) return DY778LiveLikeAccept(p, now);
    if (!DY778LikeCanEmit(p, true, now)) return false;
    p->emitted++;
    double delay = DY778LiveLikeInterval(p->interval);
    if (p->emitted % 20 == 0) delay = fmax(delay, DY778LiveLikePause(p->pause));
    p->nextAction = now + delay;
    return true;
}
static bool DY778LikeTimedOut(const DY778LiveLikeProgress *p, bool nativeReplay, double now) {
    return !nativeReplay && DY778LiveLikeTimedOut(p, now);
}
static bool DY778LikeFinished(const DY778LiveLikeProgress *p, bool nativeReplay) {
    return nativeReplay ? !p->failed && p->target > 0 && p->emitted == p->target : DY778LiveLikeComplete(p);
}
static Class DY778LikeSwiftStoreClass(void) {
    return NSClassFromString(@"IESLiveCommunitySwiftImpl.HTSLiveDiggStore") ?:
        NSClassFromString(@"_TtC25IESLiveCommunitySwiftImpl16HTSLiveDiggStore");
}
static BOOL DY778LikeIsSwiftStore(id store) {
    Class cls = DY778LikeSwiftStoreClass();
    return cls && [store isKindOfClass:cls];
}
typedef NS_ENUM(NSUInteger, DY778LikeCallForm) {
    DY778LikeCallCount, DY778LikeCallShort, DY778LikeCallPositionCount, DY778LikeCallPositionShort, DY778LikeCallPlain
};
static SEL DY778LikeSelector(DY778LikeCallForm form) {
    switch (form) {
        case DY778LikeCallPlain: return NSSelectorFromString(@"diggClicked");
        case DY778LikeCallCount: return NSSelectorFromString(@"diggClicked:touchPoint:gapTime:isCountDigg:");
        case DY778LikeCallShort: return NSSelectorFromString(@"diggClicked:touchPoint:gapTime:");
        case DY778LikeCallPositionCount: return NSSelectorFromString(@"diggClicked:touchPoint:gapTime:isCountDigg:normalizedPosition:");
        case DY778LikeCallPositionShort: return NSSelectorFromString(@"diggClicked:touchPoint:gapTime:normalizedPosition:");
    }
    return NULL;
}
static SEL DY778LikeCountSelector(BOOL normalized) {
    return DY778LikeSelector(normalized ? DY778LikeCallPositionCount : DY778LikeCallCount);
}
static NSArray<NSString *> *DY778LikeArguments(DY778LikeCallForm form) {
    switch (form) {
        case DY778LikeCallPlain: return @[];
        case DY778LikeCallCount: return @[@"B", @"CGPoint", @"d", @"B"];
        case DY778LikeCallShort: return @[@"B", @"CGPoint", @"d"];
        case DY778LikeCallPositionCount: return @[@"B", @"CGPoint", @"d", @"B", @"@"];
        case DY778LikeCallPositionShort: return @[@"B", @"CGPoint", @"d", @"@"];
    }
    return nil;
}
static const char *DY778LikeType(const char *type) {
    while (type && *type && strchr("rnNoORV", *type)) type++;
    return type ?: "";
}
static BOOL DY778LikeMatchesSignature(NSMethodSignature *s, const char *result, NSArray<NSString *> *arguments) {
    if (!s || strcmp(DY778LikeType(s.methodReturnType), result) || s.numberOfArguments != arguments.count + 2) return NO;
    for (NSUInteger i = 0; i < arguments.count; i++) {
        const char *actual = DY778LikeType([s getArgumentTypeAtIndex:i + 2]), *expected = arguments[i].UTF8String;
        if (!strcmp(expected, "B")) { if (strcmp(actual, "B") && strcmp(actual, "c")) return NO; }
        else if (!strcmp(expected, "@")) { if (actual[0] != '@') return NO; }
        else if (!strcmp(expected, "CGPoint")) { if (strcmp(actual, @encode(CGPoint))) return NO; }
        else if (strcmp(actual, expected)) return NO;
    }
    return YES;
}
static BOOL DY778LikeSignature(Class cls, SEL selector, const char *result, NSArray<NSString *> *arguments) {
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    return method && DY778LikeMatchesSignature([NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)], result, arguments);
}
static BOOL DY778LikeCanCall(id object, SEL selector, const char *result, NSArray<NSString *> *arguments) {
    if (!object || !selector) return NO;
    if (DY778LikeSignature(object_getClass(object), selector, result, arguments)) return YES;
    @try { return DY778LikeMatchesSignature([object methodSignatureForSelector:selector], result, arguments); }
    @catch (__unused NSException *exception) { return NO; }
}

static BOOL DY778LikeResolveCall(id store, DY778LikeCallForm observed, DY778LikeCallForm *selected) {

    if (DY778LikeIsSwiftStore(store) || observed == DY778LikeCallPlain) {
        if (!DY778LikeCanCall(store, DY778LikeSelector(observed), "v", DY778LikeArguments(observed))) return NO;
        if (selected) *selected = observed;
        return YES;
    }
    DY778LikeCallForm candidates[] = { observed, DY778LikeCallPositionCount,
        DY778LikeCallPositionShort, DY778LikeCallCount, DY778LikeCallShort };
    BOOL hasPosition = observed == DY778LikeCallPositionCount || observed == DY778LikeCallPositionShort;
    for (NSUInteger i=0; i<sizeof(candidates)/sizeof(candidates[0]); i++) {
        DY778LikeCallForm form=candidates[i];
        if (!hasPosition && (form==DY778LikeCallPositionCount || form==DY778LikeCallPositionShort)) continue;
        if (!DY778LikeCanCall(store,DY778LikeSelector(form),"v",DY778LikeArguments(form))) continue;
        if (selected) *selected=form;
        return YES;
    }
    return NO;
}
static BOOL DY778LikeSend(id store, DY778LikeCallForm form, BOOL start, CGPoint point, double gap, id position) {
    SEL selector=DY778LikeSelector(form);
    if (!DY778LikeCanCall(store,selector,"v",DY778LikeArguments(form))) return NO;
    switch (form) {
        case DY778LikeCallPlain:
            ((void (*)(id,SEL))objc_msgSend)(store,selector); break;
        case DY778LikeCallCount:
            ((void (*)(id,SEL,BOOL,CGPoint,double,BOOL))objc_msgSend)(store,selector,start,point,gap,YES); break;
        case DY778LikeCallShort:
            ((void (*)(id,SEL,BOOL,CGPoint,double))objc_msgSend)(store,selector,start,point,gap); break;
        case DY778LikeCallPositionCount:
            ((void (*)(id,SEL,BOOL,CGPoint,double,BOOL,id))objc_msgSend)(store,selector,start,point,gap,YES,position); break;
        case DY778LikeCallPositionShort:
            ((void (*)(id,SEL,BOOL,CGPoint,double,id))objc_msgSend)(store,selector,start,point,gap,position); break;
    }
    return YES;
}
static id DY778LikeObject(id object, NSString *key) {
    id value = DY778LikeIsSwiftStore(object) ? nil : DY778Read(object, key); if (value) return value;
    SEL selector = NSSelectorFromString(key);
    if (!DY778LikeCanCall(object, selector, "@", @[])) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, selector); }
    @catch (__unused NSException *exception) { return nil; }
}
static NSString *DY778LikeDirectRoomID(id object) {
    for (NSString *key in @[@"roomID", @"roomIdStr", @"roomId"]) {
        NSString *identifier = DY778Identifier(DY778LikeObject(object, key));
        if (identifier.length && ![identifier isEqualToString:@"0"]) return identifier;
    }
    return nil;
}
static NSString *DY778LikeRoomID(id object) {
    return DY778LikeDirectRoomID(object) ?: DY778LikeDirectRoomID(DY778LikeObject(object, @"roomModel"));
}
static BOOL DY778LikeIdentityBlockedForObject(id object) {
    NSString *room = DY778LikeRoomID(object) ?: DY778LikeRoomID(DY778LikeObject(object, @"room")) ?:
        DY778LikeRoomID(DY778LikeObject(object, @"roomService"));
    if (room.length) {
        if (!DY778LiveIdentityHasRoom(room)) return NO;
        BOOL blocked = DY778LiveIdentityGuestForRoom(room) ||
            DY778LiveIdentityBlocksAutomationForRoom(room);
        if (blocked) DY778LiveToolsGuardAuthenticatedAction(@"点赞");
        return blocked;
    }

    return DY778LiveToolsGuardAuthenticatedAction(@"点赞");
}
static NSString *DY778LikeContextRoom(id fragment, id store, UIViewController *host) {
    NSArray<NSString *> * __attribute__((objc_precise_lifetime)) rooms = @[
        DY778LikeRoomID(DY778LikeObject(fragment, @"room")) ?: @"",
        DY778LikeRoomID(DY778LikeObject(fragment, @"roomService")) ?: @"",
        DY778LikeRoomID(DY778LikeObject(fragment, @"roomModel")) ?: @"",
        DY778LikeRoomID(DY778LikeObject(store, @"roomModel")) ?: @"",
        DY778LikeRoomID(DY778LikeObject(host, @"roomModel")) ?: @"",
        DY778LikeRoomID(DY778LikeObject(DY778LikeObject(host, @"roomConfig"), @"roomModel")) ?: @""];
    const char *candidates[6];
    for (NSUInteger i = 0; i < sizeof(candidates) / sizeof(candidates[0]); i++) candidates[i] = rooms[i].UTF8String;
    const char *room = DY778LiveLikeResolveRoom(candidates, sizeof(candidates) / sizeof(candidates[0]));
    return room ? [NSString stringWithUTF8String:room] : nil;
}
static UIViewController *DY778LikeHost(UIView *view) {
    Class audience = NSClassFromString(@"IESLiveAudienceViewController");
    for (UIResponder *r = view; r; r = r.nextResponder) {
        if (![r isKindOfClass:UIViewController.class]) continue;
        UIViewController *c = (UIViewController *)r;
        for (NSUInteger i = 0; c && i < 20; i++, c = c.parentViewController)
            if ([c isKindOfClass:audience]) return c;
    }
    return nil;
}
static BOOL DY778LikeVisible(UIView *view) {
    if (!view.window || view.window != DY778ActiveWindow()) return NO;
    for (UIView *v = view; v; v = v.superview) if (v.hidden || v.alpha < .01) return NO;
    return YES;
}

@interface DY778LikeRun : NSObject {
@public DY778LiveLikeProgress progress;
}
@property(nonatomic, weak) id store;
@property(nonatomic, weak) id fragment;
@property(nonatomic, weak) UIViewController *host;
@property(nonatomic, weak) UIView *surface;
@property(nonatomic, copy) NSString *roomID;
@property(nonatomic, copy) NSString *accountID;
@property(nonatomic) CGPoint point;
@property(nonatomic) BOOL normalized;
@property(nonatomic) DY778LikeCallForm form;
@property(nonatomic, strong) id normalizedPosition;
@property(nonatomic) NSUInteger misses;
@property(nonatomic) BOOL nativeReplay;
@property(nonatomic) BOOL start;
@property(nonatomic) double nativeGap;
@end
@implementation DY778LikeRun
@end

@interface DY778LikeCapture : NSObject
@property(nonatomic, strong) id store;
@property(nonatomic, strong) id fragment;
@property(nonatomic) CGPoint point;
@property(nonatomic) BOOL counting;
@property(nonatomic) BOOL generated;
@property(nonatomic) BOOL accepted;
@property(nonatomic) BOOL nativeReplay;
@property(nonatomic) BOOL start;
@property(nonatomic) BOOL reactionObserved;
@property(nonatomic) BOOL sawCountingCall;
@property(nonatomic) BOOL sawNonCountingCall;
@property(nonatomic) double nativeGap;
@property(nonatomic) NSUInteger callDepth;
@property(nonatomic) BOOL nativeCountReadable;
@property(nonatomic) long long nativeCountBefore;
@property(nonatomic) BOOL normalized;
@property(nonatomic) DY778LikeCallForm form;
@property(nonatomic, strong) id normalizedPosition;
@end
@implementation DY778LikeCapture
@end
// 仅在主线程使用，对应同步的原生调用栈。
static DY778LikeCapture *DY778LikeCurrentCapture;
static _Thread_local NSUInteger DY778LikeOwnedCallDepth;
static IMP DY778LikeOriginalPreference;
static BOOL DY778LikeReceiptReady;
static void DY778LikeRefreshEffects(void);

static BOOL DY778LikeHelperPreference(id preferences, SEL cmd, NSString *key) {
    if (DY778LikeOwnedCallDepth && NSThread.isMainThread &&
        preferences == NSUserDefaults.standardUserDefaults && [key isEqualToString:@"XUUZAutoLike"]) return NO;
    return ((BOOL (*)(id, SEL, id))DY778LikeOriginalPreference)(preferences, cmd, key);
}

@interface DY778LikeReceipt : NSObject
@property(nonatomic) unsigned credit;
@property(nonatomic) BOOL handled;
@end
@implementation DY778LikeReceipt
@end

@interface DY778LikeCoordinator : NSObject
@property(atomic, strong) DY778LikeRun *run;
@property(nonatomic, strong) NSTimer *timer;
+ (instancetype)shared;
- (void)stop:(NSString *)message;
- (void)start:(DY778LikeCapture *)capture gesture:(UITapGestureRecognizer *)gesture;
- (void)tick;
- (void)showProgress;
- (void)received:(DY778LikeReceipt *)receipt run:(DY778LikeRun *)run success:(BOOL)success;
@end

@implementation DY778LikeCoordinator
+ (instancetype)shared {
    static DY778LikeCoordinator *value; static dispatch_once_t once;
    dispatch_once(&once, ^{ value = [self new]; }); return value;
}
- (BOOL)valid:(DY778LikeRun *)run {
    return run && run.store && DY778Bool(@"liveLike.enabled") && UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
        DY778LikeVisible(run.surface) && DY778LikeVisible(run.host.viewIfLoaded) && !run.host.isBeingDismissed &&
        !run.host.isMovingFromParentViewController && !run.host.presentedViewController &&
        [DY778LikeContextRoom(run.fragment, run.store, run.host) isEqualToString:run.roomID] &&
        DY778LiveLikeSameAccount(run.accountID.UTF8String, DY778CurrentAccountID().UTF8String);
}
- (void)stop:(NSString *)message {
    BOOL hadRun = self.run != nil;
    self.run = nil; [self.timer invalidate]; self.timer = nil;
    DY778LikeRefreshEffects();
    DY778DismissToast(DY778LikeChannel);
    if (hadRun && message.length) DY778ShowToast(DY778LikeChannel, message, NO, NO);
}
- (void)start:(DY778LikeCapture *)capture gesture:(UITapGestureRecognizer *)gesture {
    if (DY778LiveToolsGuardAuthenticatedAction(@"点赞")) return;
    if (self.run) return;
    if (!capture.accepted || !capture.store) {
        DY778ShowToast(DY778LikeChannel, @"本次未能开始自动点赞，请稍后重试", NO, NO); return;
    }
    UIViewController *host = DY778LikeHost(gesture.view);
    NSString *room = DY778LikeContextRoom(capture.fragment, capture.store, host);
    NSString *account = DY778CurrentAccountID() ?: @"";
    if (!host || !room.length) {
        DY778ShowToast(DY778LikeChannel, @"尚未取得当前直播间信息\n请重新进入直播后重试", NO, NO); return;
    }
    if (!capture.nativeReplay && !DY778LikeReceiptReady) {
        DY778ShowToast(DY778LikeChannel, @"当前版本的点赞回执接口暂不可用", NO, NO); return;
    }
    DY778LikeCallForm form;
    if (!DY778LikeResolveCall(capture.store, capture.form, &form)) {
        DY778ShowToast(DY778LikeChannel, @"当前版本的点赞接口暂不可用", NO, NO); return;
    }
    DY778LikeRun *run = [DY778LikeRun new];
    run.store = capture.store; run.fragment = capture.fragment; run.host = host;
    run.surface = gesture.view; run.roomID = room; run.accountID = account; run.point = capture.point;
    run.form = form; run.normalized = capture.normalized; run.normalizedPosition = capture.normalizedPosition;
    run.nativeReplay = capture.nativeReplay; run.start = capture.start; run.nativeGap = capture.nativeGap;
    run->progress.target = DY778LiveLikeTarget(DY778Number(@"liveLike.target"));
    run->progress.interval = DY778LiveLikeInterval(DY778Number(@"liveLike.interval"));
    run->progress.pause = DY778LiveLikePause(DY778Number(@"liveLike.pause"));

    run->progress.nextAction = CACurrentMediaTime() + (run.nativeReplay ? run->progress.interval :
        DY778LiveLikeInitialDelay(run->progress.interval, capture.nativeGap));
    if (![self valid:run]) {
        DY778ShowToast(DY778LikeChannel, @"请在直播画面双击开始\n如有弹出面板，请先收起", NO, NO); return;
    }
    self.run = run;
    DY778LikeRefreshEffects();
    __weak typeof(self) weakSelf = self;
    self.timer = [NSTimer timerWithTimeInterval:.1 repeats:YES block:^(__unused NSTimer *timer) { [weakSelf tick]; }];
    [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes];
    [self showProgress];
}
- (void)showProgress {
    DY778LikeRun *run = self.run; if (!run) return;
    NSString *format = @"自动点赞中 %u/%u";
    DY778ShowToast(DY778LikeChannel, [NSString stringWithFormat:format, run->progress.emitted, run->progress.target], YES, NO);
}
- (void)tick {
    if (DY778LikeCurrentCapture) return;
    DY778LikeRun *run = self.run; if (!run) return;
    if (![self valid:run]) { [self stop:nil]; return; }
    double now = CACurrentMediaTime();
    if (DY778LikeTimedOut(&run->progress, run.nativeReplay, now)) { [self stop:@"点赞提交暂未完成，已停止本轮"]; return; }
    if (!DY778LikeCanEmit(&run->progress, run.nativeReplay, now)) return;
    DY778LikeCapture *capture = [DY778LikeCapture new]; capture.generated = YES;
    DY778LikeCapture *previous = DY778LikeCurrentCapture; DY778LikeCurrentCapture = capture;
    DY778LikeOwnedCallDepth++;
    @try {
        if (!DY778LikeSend(run.store, run.form, run.start, run.point,
            run.nativeReplay ? run.nativeGap : DY778LiveLikeNativeGap(run->progress.interval), run.normalizedPosition))
            [self stop:@"当前直播点赞接口已变化，已停止本轮"];
    } @catch (__unused NSException *exception) {
        [self stop:@"当前直播点赞暂不可用，已停止本轮"];
    } @finally { DY778LikeOwnedCallDepth--; DY778LikeCurrentCapture = previous; }
    if (self.run != run) return;
    if (!capture.accepted) {
        run->progress.nextAction = now + run->progress.interval;
        if (++run.misses >= 3) [self stop:@"当前直播未响应点赞，已停止本轮"];
        return;
    }
    run.misses = 0;
    if (run.nativeReplay && DY778LikeFinished(&run->progress, YES)) {
        [self stop:[NSString stringWithFormat:@"本轮已完成 %u 次点赞操作\n实际计数以直播间显示为准", run->progress.emitted]];
        return;
    }
    [self showProgress];
}
- (void)received:(DY778LikeReceipt *)receipt run:(DY778LikeRun *)run success:(BOOL)success {
    if (self.run != run || run.nativeReplay || receipt.handled || !receipt.credit) return;
    receipt.handled = YES;
    if (![self valid:run]) { [self stop:nil]; return; }
    if (!DY778LiveLikeConfirm(&run->progress, receipt.credit, success, CACurrentMediaTime())) {
        if (!success) [self stop:@"点赞提交未成功，已停止本轮"];
        return;
    }
    if (DY778LiveLikeComplete(&run->progress)) {
        [self stop:nil];
    } else [self showProgress];
}
@end

static NSHashTable *DY778LikeEffectViews;
static NSMapTable *DY778LikeHiddenViews;
static IMP DY778LikeOriginalIconImage;
static IMP DY778LikeOriginalEffectMount[4], DY778LikeOriginalEffectLayout[4], DY778LikeOriginalEffectHidden[4];
static IMP DY778LikeOriginalTouchEffect[2];
static BOOL DY778LikeShouldHideEffects(void) {
    return NSThread.isMainThread && DY778Bool(@"liveLike.hideEffects");
}
static void DY778LikeTrackEffect(UIView *view) {
    if (!DY778LikeEffectViews) DY778LikeEffectViews = [NSHashTable weakObjectsHashTable];
    if (!DY778LikeHiddenViews) DY778LikeHiddenViews = [NSMapTable weakToStrongObjectsMapTable];
    [DY778LikeEffectViews addObject:view];
}
static NSUInteger DY778LikeEffectFamily(id view) {
    Class split = NSClassFromString(@"IESLiveDiggSpiltAnimationView");
    if (split && [view isKindOfClass:split]) return 1;
    Class own = NSClassFromString(@"IESLiveDiggOwnAnimationView");
    if (own && [view isKindOfClass:own]) return 2;
    Class count = NSClassFromString(@"IESLiveDiggOwnCountView");
    return count && [view isKindOfClass:count] ? 3 : 0;
}
static void DY778LikeSetEffectHidden(UIView *view, BOOL hidden, NSUInteger family) {
    IMP original = DY778LikeOriginalEffectHidden[family];
    if (original) ((void (*)(id, SEL, BOOL))original)(view, @selector(setHidden:), hidden);
    else view.hidden = hidden;
}
static void DY778LikeUpdateEffect(id view) {
    if (!NSThread.isMainThread || ![view isKindOfClass:UIView.class]) return;
    DY778LikeTrackEffect(view);
    NSNumber *original = [DY778LikeHiddenViews objectForKey:view];
    if (DY778LikeShouldHideEffects()) {
        if (!original) [DY778LikeHiddenViews setObject:@([view isHidden]) forKey:view];
        DY778LikeSetEffectHidden(view, YES, DY778LikeEffectFamily(view));
    } else if (original) {
        [DY778LikeHiddenViews removeObjectForKey:view];
        DY778LikeSetEffectHidden(view, original.boolValue, DY778LikeEffectFamily(view));
    }
}
static void DY778LikeRefreshEffects(void) {
    if (!NSThread.isMainThread) return;
    for (UIView *view in DY778LikeEffectViews.allObjects) DY778LikeUpdateEffect(view);
}
static void DY778LikeIconImage(id view, SEL cmd, id image) {
    ((void (*)(id, SEL, id))DY778LikeOriginalIconImage)(view, cmd, image);
    DY778LikeUpdateEffect(view);
}
static void DY778LikeEffectHiddenCall(id view, SEL cmd, BOOL hidden, NSUInteger family) {
    if (NSThread.isMainThread) {
        DY778LikeTrackEffect(view);

        if (DY778LikeShouldHideEffects()) { [DY778LikeHiddenViews setObject:@(hidden) forKey:view]; hidden = YES; }
        else [DY778LikeHiddenViews removeObjectForKey:view];
    }
    ((void (*)(id, SEL, BOOL))DY778LikeOriginalEffectHidden[family])(view, cmd, hidden);
}
static void DY778LikeTouchEffectCall(id fragment, SEL cmd, CGPoint point, BOOL combo, NSUInteger family) {
    ((void (*)(id, SEL, CGPoint, BOOL))DY778LikeOriginalTouchEffect[family])(fragment, cmd, point, combo);
    DY778LikeRefreshEffects();
}
#define DY778_LIKE_EFFECT_WRAPPERS(N) \
static void DY778LikeEffectMount##N(id view, SEL cmd) { \
    ((void (*)(id, SEL))DY778LikeOriginalEffectMount[N])(view, cmd); DY778LikeUpdateEffect(view); \
} \
static void DY778LikeEffectLayout##N(id view, SEL cmd) { \
    ((void (*)(id, SEL))DY778LikeOriginalEffectLayout[N])(view, cmd); DY778LikeUpdateEffect(view); \
} \
static void DY778LikeEffectHidden##N(id view, SEL cmd, BOOL hidden) { DY778LikeEffectHiddenCall(view, cmd, hidden, N); }
DY778_LIKE_EFFECT_WRAPPERS(0)
DY778_LIKE_EFFECT_WRAPPERS(1)
DY778_LIKE_EFFECT_WRAPPERS(2)
DY778_LIKE_EFFECT_WRAPPERS(3)
#undef DY778_LIKE_EFFECT_WRAPPERS
static void DY778LikeTouchEffect0(id fragment, SEL cmd, CGPoint point, BOOL combo) { DY778LikeTouchEffectCall(fragment, cmd, point, combo, 0); }
static void DY778LikeTouchEffect1(id fragment, SEL cmd, CGPoint point, BOOL combo) { DY778LikeTouchEffectCall(fragment, cmd, point, combo, 1); }
static IMP DY778LikeOriginalGesture, DY778LikeOriginalPost;
static IMP DY778LikeOriginalCount[2], DY778LikeOriginalClick[2], DY778LikeOriginalReaction[2], DY778LikeOriginalPlain[2];
static IMP DY778LikeOriginalPositionCount[2], DY778LikeOriginalPositionClick[2];
static IMP DY778LikeOriginalUnmount[2], DY778LikeOriginalDisappear[2];
static IMP DY778LikeOriginalSetRoom[2];
static IMP DY778LikeOriginalAudienceDisappear, DY778LikeOriginalAudienceResign, DY778LikeOriginalAudienceLeave;
static BOOL DY778LikeReady;

static void DY778LikeGesture(id service, SEL cmd, id argument) {
    if (!NSThread.isMainThread || !DY778Bool(@"liveLike.enabled") || DY778LikeCurrentCapture ||
        ![argument isKindOfClass:UITapGestureRecognizer.class]) {
        ((void (*)(id, SEL, id))DY778LikeOriginalGesture)(service, cmd, argument); return;
    }
    UITapGestureRecognizer *gesture = argument;
    if (gesture.numberOfTapsRequired != 2 || gesture.state != UIGestureRecognizerStateRecognized || !DY778LikeHost(gesture.view)) {
        ((void (*)(id, SEL, id))DY778LikeOriginalGesture)(service, cmd, argument); return;
    }
    if (DY778LiveToolsGuardAuthenticatedAction(@"点赞")) return;
    if (!DY778LikeReady) {
        ((void (*)(id, SEL, id))DY778LikeOriginalGesture)(service, cmd, argument);
        DY778ShowToast(DY778LikeChannel, @"当前版本暂不支持直播自动点赞", NO, NO); return;
    }
    DY778LikeCoordinator *coordinator = DY778LikeCoordinator.shared;
    BOOL stopping = coordinator.run != nil;
    if (stopping) [coordinator stop:@"已停止自动点赞"];
    DY778LikeCapture *capture = [DY778LikeCapture new], *previous = DY778LikeCurrentCapture;
    DY778LikeCurrentCapture = capture;
    DY778LikeOwnedCallDepth++;
    @try { ((void (*)(id, SEL, id))DY778LikeOriginalGesture)(service, cmd, argument); }
    @finally { DY778LikeOwnedCallDepth--; DY778LikeCurrentCapture = previous; }
    if (!stopping) [coordinator start:capture gesture:gesture];
}

static BOOL DY778LikeNativeCount(id store, long long *count) {
    if (!store || !count) return NO;
    SEL selector = NSSelectorFromString(@"diggCount");
    @try {
        if (DY778LikeCanCall(store,selector,"q",@[])) {
            *count=((long long (*)(id,SEL))objc_msgSend)(store,selector); return *count>=0;
        }
        if (DY778LikeIsSwiftStore(store)) return NO;

        Class cls=object_getClass(store);
        for (NSString *name in @[@"_diggCount",@"diggCount"]) {
            Ivar ivar=class_getInstanceVariable(cls,name.UTF8String);
            if (!ivar || strcmp(DY778LikeType(ivar_getTypeEncoding(ivar)),"q")) continue;
            ptrdiff_t offset=ivar_getOffset(ivar);
            size_t size=class_getInstanceSize(cls);
            if (offset<0 || size<sizeof(*count) || (size_t)offset>size-sizeof(*count)) continue;
            memcpy(count,(const unsigned char *)(__bridge const void *)store+offset,sizeof(*count));
            return *count>=0;
        }
    } @catch (__unused NSException *exception) {}
    return NO;
}
static void DY778LikeCaptureAccept(DY778LikeCapture *capture) {
    if (!capture || capture.accepted) return;
    if (!capture.generated) { capture.accepted = YES; return; }
    DY778LikeRun *run = DY778LikeCoordinator.shared.run;
    if (run && run.store == capture.store && run.nativeReplay == capture.nativeReplay &&
        (!capture.fragment || !run.fragment || run.fragment == capture.fragment))
        capture.accepted = DY778LikeRecordEmission(&run->progress, run.nativeReplay, CACurrentMediaTime());
}
static void DY778LikeCountCall(id store, SEL cmd, BOOL start, CGPoint point, double gap, BOOL count,
                              id position, IMP original, DY778LikeCallForm form) {
    DY778LikeCapture *capture = NSThread.isMainThread ? DY778LikeCurrentCapture : nil;
    if (DY778LikeIdentityBlockedForObject(store)) return;
    BOOL previousCounting = capture.counting, outer = capture && capture.callDepth == 0;
    DY778LikeCapture *savedCapture = capture;
    BOOL suppressCapture = outer && (capture.accepted || !count);
    if (suppressCapture) { DY778LikeCurrentCapture=nil; capture=nil; outer=NO; }
    long long before = 0;
    if (capture) {
        capture.callDepth++; capture.counting = count;
        if (outer) {
            capture.store = store; capture.point = point; capture.nativeGap = gap; capture.form = form;
            capture.start = start; capture.nativeReplay = DY778LikeIsSwiftStore(store);
            capture.reactionObserved = NO; capture.sawCountingCall = NO; capture.sawNonCountingCall = NO;
            capture.normalized = form == DY778LikeCallPositionCount || form == DY778LikeCallPositionShort;
            capture.normalizedPosition = capture.normalized ? position : nil;
            capture.fragment = DY778LikeObject(store, @"reaction");
            capture.nativeCountReadable = DY778LikeNativeCount(store, &before);
            capture.nativeCountBefore = before;
        }

        if (!outer && (store != capture.store || !previousCounting)) capture.counting = NO;
        if (store == capture.store && (outer || previousCounting) &&
            (form == DY778LikeCallCount || form == DY778LikeCallPositionCount)) {
            if (count) capture.sawCountingCall = YES; else capture.sawNonCountingCall = YES;
        }
    }
    BOOL returned = NO;
    @try {
        switch (form) {
            case DY778LikeCallPlain: ((void (*)(id, SEL))original)(store, cmd); break;
            case DY778LikeCallShort: ((void (*)(id, SEL, BOOL, CGPoint, double))original)(store, cmd, start, point, gap); break;
            case DY778LikeCallCount: ((void (*)(id, SEL, BOOL, CGPoint, double, BOOL))original)(store, cmd, start, point, gap, count); break;
            case DY778LikeCallPositionShort: ((void (*)(id, SEL, BOOL, CGPoint, double, id))original)(store, cmd, start, point, gap, position); break;
            case DY778LikeCallPositionCount: ((void (*)(id, SEL, BOOL, CGPoint, double, BOOL, id))original)(store, cmd, start, point, gap, count, position); break;
        }
        returned = YES;
    } @finally {
        capture.counting = previousCounting; if (capture) capture.callDepth--;

        if (outer && count && returned) {
            long long after = 0;
            BOOL eligible = capture.sawCountingCall || !capture.sawNonCountingCall;
            if (capture.nativeCountReadable) {
                if (DY778LikeNativeCount(store, &after) && after > before) DY778LikeCaptureAccept(capture);
            } else if (eligible && (capture.nativeReplay || capture.reactionObserved)) {

                DY778LikeCaptureAccept(capture);
            }
        }
        if (suppressCapture) DY778LikeCurrentCapture=savedCapture;
    }
}
static void DY778LikeReactionCall(id fragment, SEL cmd, CGPoint point, IMP original) {
    DY778LikeCapture *capture = NSThread.isMainThread ? DY778LikeCurrentCapture : nil;
    if (DY778LikeIdentityBlockedForObject(fragment)) return;
    if (capture.callDepth && capture.counting && !capture.accepted) {
        capture.fragment = fragment;
        capture.reactionObserved = YES;
    }
    ((void (*)(id, SEL, CGPoint))original)(fragment, cmd, point);
}
static void DY778LikeFragmentLeaving(id fragment) {
    if (!NSThread.isMainThread) return;
    if (DY778LikeCoordinator.shared.run.fragment == fragment) [DY778LikeCoordinator.shared stop:nil];
}
static void DY778LikeFragmentSetRoom(id fragment, id room) {
    if (!NSThread.isMainThread) return;
    DY778LikeRun *run = DY778LikeCoordinator.shared.run;
    if (run.fragment == fragment && ![DY778LikeRoomID(room) isEqualToString:run.roomID])
        [DY778LikeCoordinator.shared stop:nil];
}
#define DY778_LIKE_VARIANT(N) \
static void DY778LikePlain##N(id s, SEL c) { DY778LikeCountCall(s,c,NO,CGPointZero,0,YES,nil,DY778LikeOriginalPlain[N],DY778LikeCallPlain); } \
static void DY778LikeCount##N(id s, SEL c, BOOL b, CGPoint p, double d, BOOL count) { DY778LikeCountCall(s,c,b,p,d,count,nil,DY778LikeOriginalCount[N],DY778LikeCallCount); } \
static void DY778LikeClick##N(id s, SEL c, BOOL b, CGPoint p, double d) { DY778LikeCountCall(s,c,b,p,d,YES,nil,DY778LikeOriginalClick[N],DY778LikeCallShort); } \
static void DY778LikePositionCount##N(id s, SEL c, BOOL b, CGPoint p, double d, BOOL count, id position) { DY778LikeCountCall(s,c,b,p,d,count,position,DY778LikeOriginalPositionCount[N],DY778LikeCallPositionCount); } \
static void DY778LikePositionClick##N(id s, SEL c, BOOL b, CGPoint p, double d, id position) { DY778LikeCountCall(s,c,b,p,d,YES,position,DY778LikeOriginalPositionClick[N],DY778LikeCallPositionShort); } \
static void DY778LikeReaction##N(id s, SEL c, CGPoint p) { DY778LikeReactionCall(s,c,p,DY778LikeOriginalReaction[N]); } \
static void DY778LikeUnmount##N(id s, SEL c) { DY778LikeFragmentLeaving(s); ((void (*)(id,SEL))DY778LikeOriginalUnmount[N])(s,c); } \
static void DY778LikeDisappear##N(id s, SEL c) { DY778LikeFragmentLeaving(s); ((void (*)(id,SEL))DY778LikeOriginalDisappear[N])(s,c); } \
static void DY778LikeSetRoom##N(id s, SEL c, id r, id context, id track) { DY778LikeFragmentSetRoom(s,r); ((void (*)(id,SEL,id,id,id))DY778LikeOriginalSetRoom[N])(s,c,r,context,track); }
DY778_LIKE_VARIANT(0)
DY778_LIKE_VARIANT(1)
#undef DY778_LIKE_VARIANT

// HTSLiveApiRequest.callback 收到 (解析后的模型, NSError)。包装前先校验
// block 的 ABI；保留原始回调与请求数据。
typedef struct { void *isa; int flags, reserved; void *invoke; void *descriptor; } DY778LikeBlockLayout;
static BOOL DY778LikeCallbackCompatible(id callback) {
    if (!callback || ![callback isKindOfClass:NSClassFromString(@"NSBlock")]) return NO;
    const DY778LikeBlockLayout *block = (__bridge const void *)callback;
    if (!(block->flags & (1 << 30)) || !block->descriptor) return NO;
    const uint8_t *descriptor = block->descriptor;
    descriptor += sizeof(unsigned long) * 2;
    if (block->flags & (1 << 25)) descriptor += sizeof(void *) * 2;
    const char *types = *(const char *const *)descriptor;
    if (!types) return NO;
    NSMethodSignature *s = [NSMethodSignature signatureWithObjCTypes:types];
    return !strcmp(s.methodReturnType, "v") && s.numberOfArguments == 3 &&
        [s getArgumentTypeAtIndex:1][0] == '@' && [s getArgumentTypeAtIndex:2][0] == '@';
}
static void DY778LikeOnMain(dispatch_block_t block) {
    if (NSThread.isMainThread) block(); else dispatch_async(dispatch_get_main_queue(), block);
}

static IMP DY778LikeOriginalFakeDigg, DY778LikeOriginalFakeLikeMessage;
static void DY778LikeFakeDigg(id store, SEL cmd) {
    if (DY778LikeIdentityBlockedForObject(store)) return;
    ((void (*)(id, SEL))DY778LikeOriginalFakeDigg)(store, cmd);
}
static void DY778LikeFakeLikeMessage(id store, SEL cmd) {
    if (DY778LikeIdentityBlockedForObject(store)) return;
    ((void (*)(id, SEL))DY778LikeOriginalFakeLikeMessage)(store, cmd);
}
static char DY778LikeRejectedRequestKey;
static void DY778LikeRejectGuestRequest(__unused id api, id request) {
    if (!request) return;
    @synchronized (request) {
        if (objc_getAssociatedObject(request, &DY778LikeRejectedRequestKey)) return;
        objc_setAssociatedObject(request, &DY778LikeRejectedRequestKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSError *error = [NSError errorWithDomain:@"DY778.LiveIdentity" code:1
                                    userInfo:@{NSLocalizedDescriptionKey:@"游客身份不可点赞"}];

    id callback = DY778Read(request, @"responseCallback") ?: DY778Read(request, @"callback");
    if (!DY778LikeCallbackCompatible(callback)) return;
    void (^finished)(id, id) = [callback copy];
    dispatch_async(dispatch_get_main_queue(), ^{ finished(nil, error); });
}
static id DY778LikePost(id api, SEL cmd, id request) {
    NSString *path = DY778Read(request, @"path");
    if ([path isKindOfClass:NSString.class] &&
        ([path isEqual:@"/room/like/"] || [path isEqual:@"/room/digg/"])) {
        NSDictionary *parameters = DY778Read(request, @"parameters");
        NSString *room = [parameters isKindOfClass:NSDictionary.class] ? DY778Identifier(parameters[@"room_id"]) : nil;
        @synchronized (request) {
            if (objc_getAssociatedObject(request, &DY778LikeRejectedRequestKey)) return nil;
        }

        if (room.length && DY778LiveIdentityHasRoom(room)) {
            BOOL blocked = DY778LiveIdentityGuestForRoom(room);

            blocked |= DY778LiveIdentityBlocksAutomationForRoom(room);
            if (blocked) { DY778LikeRejectGuestRequest(api, request); return nil; }
        }
    }
    if (!DY778Bool(@"liveLike.enabled")) return ((id (*)(id, SEL, id))DY778LikeOriginalPost)(api, cmd, request);
    DY778LikeRun *run = DY778LikeCoordinator.shared.run;
    if (!run || run.nativeReplay) return ((id (*)(id, SEL, id))DY778LikeOriginalPost)(api, cmd, request);
    if (run && !objc_getAssociatedObject(request, &DY778LikeReceiptKey) && [path isKindOfClass:NSString.class] &&
        ([path isEqual:@"/room/like/"] || [path isEqual:@"/room/digg/"])) {
        NSDictionary *parameters = DY778Read(request, @"parameters");
        NSString *room = [parameters isKindOfClass:NSDictionary.class] ? DY778Identifier(parameters[@"room_id"]) : nil;
        id count = [parameters isKindOfClass:NSDictionary.class] ? parameters[@"count"] : nil;
        id callback = DY778Read(request, @"callback");
        if ([room isEqual:run.roomID] && [count respondsToSelector:@selector(longLongValue)] &&
            [count longLongValue] > 0 && DY778LikeCallbackCompatible(callback)) {
            unsigned batch = (unsigned)MIN([count longLongValue], DY778LiveLikeMaximumTarget);
            DY778LikeReceipt *receipt = [DY778LikeReceipt new];
            void (^original)(id, id) = [callback copy];
            void (^wrapped)(id, id) = ^(id model, id error) {
                @try { original(model, error); }
                @finally {
                    BOOL success = model != nil && error == nil;
                    DY778LikeOnMain(^{ [DY778LikeCoordinator.shared received:receipt run:run success:success]; });
                }
            };
            if (DY778Write(request, @"callback", [wrapped copy])) {
                objc_setAssociatedObject(request, &DY778LikeReceiptKey, receipt, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                DY778LikeOnMain(^{
                    if (DY778LikeCoordinator.shared.run == run)
                        receipt.credit = DY778LiveLikeAssign(&run->progress, batch);
                });
            }
        }
    }
    return ((id (*)(id, SEL, id))DY778LikeOriginalPost)(api, cmd, request);
}
static void DY778LikeAudienceLeaving(id host) {
    if (NSThread.isMainThread && DY778LikeCoordinator.shared.run.host == host) [DY778LikeCoordinator.shared stop:nil];
}
static void DY778LikeAudienceDisappear(id host, SEL cmd, BOOL animated) {
    DY778LikeAudienceLeaving(host);
    ((void (*)(id, SEL, BOOL))DY778LikeOriginalAudienceDisappear)(host, cmd, animated);
}
static void DY778LikeAudienceResign(id host, SEL cmd, id room) {
    DY778LikeAudienceLeaving(host);
    ((void (*)(id, SEL, id))DY778LikeOriginalAudienceResign)(host, cmd, room);
}
static void DY778LikeAudienceLeave(id host, SEL cmd) {
    DY778LikeAudienceLeaving(host);
    ((void (*)(id, SEL))DY778LikeOriginalAudienceLeave)(host, cmd);
}
static void DY778LikeInstall(NSString *name, NSString *selector, const char *result, NSArray *arguments, IMP replacement, IMP *original) {
    if (*original) return;
    Class cls = NSClassFromString(name); SEL sel = NSSelectorFromString(selector);
    BOOL installed = DY778LikeSignature(cls, sel, result, arguments) && DY778Hook(cls, sel, replacement, original);
    DY778RecordHook([NSString stringWithFormat:@"直播点赞 / %@.%@", name, selector], installed);
}
static BOOL DY778LikeIdentityHooksMissing(void) {
    Class api = NSClassFromString(@"HTSLiveApi");
    if (!DY778LikeOriginalPost && DY778LikeSignature(api, NSSelectorFromString(@"post:"), "@", @[@"@"])) return YES;
    Class store = NSClassFromString(@"HTSLiveDiggStore");
    if (!DY778LikeOriginalFakeDigg && DY778LikeSignature(store, NSSelectorFromString(@"fakeDigg"), "v", @[])) return YES;
    if (!DY778LikeOriginalFakeLikeMessage && DY778LikeSignature(store, NSSelectorFromString(@"fakeLikeMessage"), "v", @[])) return YES;
    Class stores[] = {NSClassFromString(@"HTSLiveDiggStore"), DY778LikeSwiftStoreClass()};
    NSArray *fragments = @[@"HTSLiveDiggFragment", @"HTSLiveDiggSwiftFragment"];
    DY778LikeCallForm forms[] = {DY778LikeCallPlain, DY778LikeCallCount, DY778LikeCallShort, DY778LikeCallPositionCount, DY778LikeCallPositionShort};
    IMP *originals[] = {DY778LikeOriginalPlain, DY778LikeOriginalCount, DY778LikeOriginalClick, DY778LikeOriginalPositionCount, DY778LikeOriginalPositionClick};
    for (NSUInteger i = 0; i < 2; i++) {
        for (NSUInteger j = 0; j < 5; j++) {
            if (!originals[j][i] && DY778LikeSignature(stores[i], DY778LikeSelector(forms[j]), "v", DY778LikeArguments(forms[j]))) return YES;
        }
        if (!DY778LikeOriginalReaction[i] && DY778LikeSignature(NSClassFromString(fragments[i]),
            NSSelectorFromString(@"dispatchOwnDiggMessageWithTouchPoint:"), "v", @[@"CGPoint"])) return YES;
    }
    return NO;
}
void DY778InstallLiveLikeIdentityGuards(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DY778InstallLiveLikeIdentityGuards(); }); return; }
    DY778LikeInstall(@"HTSLiveApi", @"post:", "@", @[@"@"], (IMP)DY778LikePost, &DY778LikeOriginalPost);
    DY778LikeInstall(@"HTSLiveDiggStore", @"fakeDigg", "v", @[], (IMP)DY778LikeFakeDigg, &DY778LikeOriginalFakeDigg);
    DY778LikeInstall(@"HTSLiveDiggStore", @"fakeLikeMessage", "v", @[], (IMP)DY778LikeFakeLikeMessage, &DY778LikeOriginalFakeLikeMessage);
    NSArray *stores = @[@"HTSLiveDiggStore", NSStringFromClass(DY778LikeSwiftStoreClass()) ?:
        @"IESLiveCommunitySwiftImpl.HTSLiveDiggStore"];
    NSArray *fragments = @[@"HTSLiveDiggFragment", @"HTSLiveDiggSwiftFragment"];
    IMP plains[] = {(IMP)DY778LikePlain0, (IMP)DY778LikePlain1};
    IMP counts[] = {(IMP)DY778LikeCount0, (IMP)DY778LikeCount1}, clicks[] = {(IMP)DY778LikeClick0, (IMP)DY778LikeClick1};
    IMP positionCounts[] = {(IMP)DY778LikePositionCount0, (IMP)DY778LikePositionCount1};
    IMP positionClicks[] = {(IMP)DY778LikePositionClick0, (IMP)DY778LikePositionClick1};
    IMP reactions[] = {(IMP)DY778LikeReaction0, (IMP)DY778LikeReaction1};
    for (NSUInteger i = 0; i < sizeof(counts) / sizeof(counts[0]); i++) {
        DY778LikeInstall(stores[i], @"diggClicked", "v", @[], plains[i], &DY778LikeOriginalPlain[i]);
        DY778LikeInstall(stores[i], NSStringFromSelector(DY778LikeCountSelector(NO)), "v", @[@"B", @"CGPoint", @"d", @"B"], counts[i], &DY778LikeOriginalCount[i]);
        DY778LikeInstall(stores[i], @"diggClicked:touchPoint:gapTime:", "v", @[@"B", @"CGPoint", @"d"], clicks[i], &DY778LikeOriginalClick[i]);
        DY778LikeInstall(stores[i], NSStringFromSelector(DY778LikeCountSelector(YES)), "v", @[@"B", @"CGPoint", @"d", @"B", @"@"], positionCounts[i], &DY778LikeOriginalPositionCount[i]);
        DY778LikeInstall(stores[i], @"diggClicked:touchPoint:gapTime:normalizedPosition:", "v", @[@"B", @"CGPoint", @"d", @"@"], positionClicks[i], &DY778LikeOriginalPositionClick[i]);
        DY778LikeInstall(fragments[i], @"dispatchOwnDiggMessageWithTouchPoint:", "v", @[@"CGPoint"], reactions[i], &DY778LikeOriginalReaction[i]);
    }
    static dispatch_once_t observeOnce;
    dispatch_once(&observeOnce, ^{
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:NSOperationQueue.mainQueue
            usingBlock:^(__unused NSNotification *note) {

                if (DY778LikeIdentityHooksMissing()) DY778InstallLiveLikeIdentityGuards();
            }];
    });
}
void DY778InstallLiveLikeHooks(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DY778InstallLiveLikeHooks(); }); return; }
    DY778InstallLiveLikeIdentityGuards();
    if (!DY778LikeOriginalPreference) {
        Class defaultsClass = object_getClass(NSUserDefaults.standardUserDefaults);
        SEL selector = @selector(boolForKey:);
        BOOL compatible = DY778LikeSignature(defaultsClass, selector, "B", @[@"@"]) ||
            DY778LikeSignature(defaultsClass, selector, "c", @[@"@"]);
        BOOL installed = compatible && DY778Hook(defaultsClass, selector,
            (IMP)DY778LikeHelperPreference, &DY778LikeOriginalPreference);
        DY778RecordHook(@"直播点赞 / 自动任务调用隔离", installed);
    }
    DY778LikeInstall(@"IESLiveRoomAllGestureService", @"respondAction:", "v", @[@"@"], (IMP)DY778LikeGesture, &DY778LikeOriginalGesture);
    DY778LikeInstall(@"HTSLiveDiggView", @"setIconImageView:", "v", @[@"@"], (IMP)DY778LikeIconImage, &DY778LikeOriginalIconImage);
    NSArray *effectViews = @[@"HTSLiveDiggView", @"IESLiveDiggSpiltAnimationView", @"IESLiveDiggOwnAnimationView", @"IESLiveDiggOwnCountView"];
    IMP mounts[] = {(IMP)DY778LikeEffectMount0, (IMP)DY778LikeEffectMount1, (IMP)DY778LikeEffectMount2, (IMP)DY778LikeEffectMount3};
    IMP layouts[] = {(IMP)DY778LikeEffectLayout0, (IMP)DY778LikeEffectLayout1, (IMP)DY778LikeEffectLayout2, (IMP)DY778LikeEffectLayout3};
    IMP hidden[] = {(IMP)DY778LikeEffectHidden0, (IMP)DY778LikeEffectHidden1, (IMP)DY778LikeEffectHidden2, (IMP)DY778LikeEffectHidden3};
    IMP touches[] = {(IMP)DY778LikeTouchEffect0, (IMP)DY778LikeTouchEffect1};
    for (NSUInteger i = 0; i < sizeof(hidden) / sizeof(hidden[0]); i++) {
        DY778LikeInstall(effectViews[i], @"setHidden:", "v", @[@"B"], hidden[i], &DY778LikeOriginalEffectHidden[i]);
        DY778LikeInstall(effectViews[i], @"didMoveToWindow", "v", @[], mounts[i], &DY778LikeOriginalEffectMount[i]);
        DY778LikeInstall(effectViews[i], @"layoutSubviews", "v", @[], layouts[i], &DY778LikeOriginalEffectLayout[i]);
    }
    NSArray *fragments = @[@"HTSLiveDiggFragment", @"HTSLiveDiggSwiftFragment"];
    IMP unmounts[] = {(IMP)DY778LikeUnmount0, (IMP)DY778LikeUnmount1}, disappears[] = {(IMP)DY778LikeDisappear0, (IMP)DY778LikeDisappear1};
    IMP setRooms[] = {(IMP)DY778LikeSetRoom0, (IMP)DY778LikeSetRoom1};
    for (NSUInteger i = 0; i < 2; i++) {
        DY778LikeInstall(fragments[i], @"componentUnmount", "v", @[], unmounts[i], &DY778LikeOriginalUnmount[i]);
        DY778LikeInstall(fragments[i], @"componentDidDisappear", "v", @[], disappears[i], &DY778LikeOriginalDisappear[i]);
        DY778LikeInstall(fragments[i], @"showDiggTouchViewFromStartPoint:comboDigg:", "v", @[@"CGPoint", @"B"], touches[i], &DY778LikeOriginalTouchEffect[i]);
        DY778LikeInstall(fragments[i], @"setRoom:componentContext:trackContext:", "v", @[@"@", @"@", @"@"], setRooms[i], &DY778LikeOriginalSetRoom[i]);
    }
    DY778LikeInstall(@"IESLiveAudienceViewController", @"viewWillDisappear:", "v", @[@"B"], (IMP)DY778LikeAudienceDisappear, &DY778LikeOriginalAudienceDisappear);
    DY778LikeInstall(@"IESLiveAudienceViewController", @"roomWillResignActive:", "v", @[@"@"], (IMP)DY778LikeAudienceResign, &DY778LikeOriginalAudienceResign);
    DY778LikeInstall(@"IESLiveAudienceViewController", @"onStartLeaveRoomAnimation", "v", @[], (IMP)DY778LikeAudienceLeave, &DY778LikeOriginalAudienceLeave);
    DY778LikeReceiptReady = DY778LikeOriginalPost != NULL;
    DY778LikeReady = DY778LikeOriginalGesture &&
        (DY778LikeOriginalPlain[0] || DY778LikeOriginalPlain[1] || DY778LikeOriginalCount[0] || DY778LikeOriginalPositionCount[0] || DY778LikeOriginalClick[0] || DY778LikeOriginalPositionClick[0] ||
         DY778LikeOriginalCount[1] || DY778LikeOriginalPositionCount[1] || DY778LikeOriginalClick[1] || DY778LikeOriginalPositionClick[1]);
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserverForName:NSBundleDidLoadNotification object:nil queue:NSOperationQueue.mainQueue
            usingBlock:^(NSNotification *note) {
                if (!DY778Bool(@"liveLike.enabled") && !DY778Bool(@"liveLike.hideEffects")) return;
                for (NSString *name in note.userInfo[NSLoadedClasses])
                    if ([@[@"HTSLiveDiggStore",@"IESLiveCommunitySwiftImpl.HTSLiveDiggStore",
                        @"_TtC25IESLiveCommunitySwiftImpl16HTSLiveDiggStore",@"IESLiveRoomAllGestureService",
                        @"HTSLiveDiggFragment",@"HTSLiveDiggSwiftFragment",@"IESLiveAudienceViewController"] containsObject:name]) {
                        DY778InstallLiveLikeHooks();break;
                    }
            }];
        [center addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue
                       usingBlock:^(__unused NSNotification *note) { [DY778LikeCoordinator.shared stop:nil]; }];
        [center addObserverForName:DY778PreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            NSString *key = note.userInfo[@"key"];
            if ([key isEqual:@"liveLike.hideEffects"]) { DY778LikeRefreshEffects(); return; }
            if (!key.length || [key hasPrefix:@"liveLike."] || [key hasPrefix:@"liveTools."]) {
                [DY778LikeCoordinator.shared stop:nil];
                DY778LikeRefreshEffects();
            }
        }];
    });
}
