// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LivePoints.h"
#import "DY778Core.h"
#import "DY778LiveTools.h"
#import "DY778DrawDismiss.h"
#import "DY778LiveLike.h"
#import "DY778Lamp.h"
#import "DY778LiveAnalysis.h"
#import "DY778LiveRoomContext.h"
#import "DY778SeatAudience.h"
#import "DY778LiveRoomRoute.h"
#import "DY778LiveToolsPolicy.h"
#import "DY778LiveToolsPresets.h"
#import "DY778LiveToolsEditor.h"
#import "DY778LiveGuest.h"
#import "DY778LiveIdentity.h"
#import "DY778LiveOverlays.h"
#import "DY778LiveFloatingButton.h"
#import <UIKit/UIGestureRecognizerSubclass.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <math.h>
#import <string.h>
#import <stdatomic.h>

static char DY778LiveToolsStateKey;
static char DY778LiveToolsFragmentRoomKey;
static NSHashTable *DY778LiveToolsStates;
static NSHashTable *DY778LiveToolsFragments;
static NSMutableSet<NSString *> *DY778LiveToolsInstalledHooks;
static CFTimeInterval DY778LiveToolsLastAuthFeedback;
static atomic_bool DY778LiveToolsRoomOpen;

static IMP DY778LiveToolsOriginalRequestIsLogin;
static IMP DY778LiveToolsOriginalBuildRequestParams;
static IMP DY778LiveToolsOriginalBuildPreloadRequestParams;
static IMP DY778LiveToolsOriginalHTSEnterWithLogin;
static IMP DY778LiveToolsOriginalHTSEnterWithRequest;
static IMP DY778LiveToolsOriginalHTSEnterPreload;
static IMP DY778LiveToolsOriginalIESLiveEnter;
static IMP DY778LiveToolsOriginalIESLiveEnterPreload;
static IMP DY778LiveToolsOriginalIESLiveEnterPrivate;

static IMP DY778LiveToolsOriginalSendComment;
static IMP DY778LiveToolsOriginalSendBarrage;
static IMP DY778LiveToolsOriginalSendBarrageTrack;
static IMP DY778LiveToolsOriginalSendCommentWithTrack;
static IMP DY778LiveToolsOriginalSendCommentWithContext;
static IMP DY778LiveToolsOriginalSendBarrageWithContext;

static IMP DY778LiveToolsOriginalModuleSendGift;
static IMP DY778LiveToolsOriginalModuleAdapterSendGift;
static IMP DY778LiveToolsOriginalGiftSend0;
static IMP DY778LiveToolsOriginalGiftSend1;
static IMP DY778LiveToolsOriginalGiftSend2;
static IMP DY778LiveToolsOriginalGiftSend3;
static IMP DY778LiveToolsOriginalGiftSend4;
static IMP DY778LiveToolsOriginalGiftStoreSend;
static IMP DY778LiveToolsOriginalGiftStoreSendConfig;

static IMP DY778LiveToolsOriginalLiveLogin0;
static IMP DY778LiveToolsOriginalLiveLogin1;
static IMP DY778LiveToolsOriginalLiveLogin2;
static IMP DY778LiveToolsOriginalLiveLogin3;
static IMP DY778LiveToolsOriginalUserLogin0;
static IMP DY778LiveToolsOriginalUserLogin1;
static IMP DY778LiveToolsOriginalUserLogin2;
static IMP DY778LiveToolsOriginalUserLogin3;

static void DY778LiveToolsMain(dispatch_block_t block) {
    if (NSThread.isMainThread) block();
    else dispatch_async(dispatch_get_main_queue(), block);
}

BOOL DY778LiveToolsStealthActive(void) {
    return DY778LiveIdentityGuestForRoom(nil);
}

BOOL DY778LiveToolsGuardAuthenticatedAction(__unused NSString *action) {
    if (!DY778LiveIdentityBlocksAutomation() && (!DY778LiveToolsStealthActive() || !DY778LiveToolsHasOpenRoom())) return NO;
    DY778LiveToolsMain(^{
        CFTimeInterval now = CACurrentMediaTime();
        if (now - DY778LiveToolsLastAuthFeedback < .45) return;
        DY778LiveToolsLastAuthFeedback = now;
        DY778ShowToast(@"liveTools", DY778LiveIdentityBlocksAutomation() ? @"直播身份尚未确认，互动操作已暂停" : @"当前为游客身份，暂不支持此操作", NO, NO);
        UIImpactFeedbackGenerator *feedback = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
        [feedback prepare];
        [feedback impactOccurred];
    });
    return YES;
}

static NSString *DY778LiveToolsRoomID(id object, __unused NSUInteger depth) {
    return DY778LiveContextRoomID(object);
}

static BOOL DY778LiveToolsValidSignature(Class cls, SEL selector, const char *result, const char *arguments) {
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    if (!method || method_getNumberOfArguments(method) != strlen(arguments) + 2) return NO;
    char buffer[32] = {0};
    method_getReturnType(method, buffer, sizeof(buffer));
    if (!strchr(result, buffer[0])) return NO;
    for (NSUInteger index = 0; index < strlen(arguments); index++) {
        method_getArgumentType(method, (unsigned int)index + 2, buffer, sizeof(buffer));
        char actual = buffer[0], expected = arguments[index];
        if (expected == 'B') {
            if (actual != 'B' && actual != 'c') return NO;
        } else if (expected == 'Q') {
            if (actual != 'Q' && actual != 'q') return NO;
        } else if (actual != expected) return NO;
    }
    return YES;
}

static BOOL DY778LiveToolsCanCall(id object, SEL selector, const char *result, const char *arguments) {
    if (!object || !DY778LiveToolsValidSignature(object_getClass(object), selector, result, arguments)) return NO;
    return YES;
}

static id DY778LiveToolsGuestParams(id params) {
    if (![params isKindOfClass:NSDictionary.class]) return params;
    NSString *room=DY778LiveToolsRoomID(params,0);
    BOOL guest=DY778LiveIdentityGuestForRoom(room);
    BOOL account=!guest && DY778LiveIdentityHasRoom(room) && DY778CurrentAccountID().length;
    if (!guest && !account) return params;
    NSMutableDictionary *copy = [params mutableCopy];
    copy[@"is_login"] = @(!guest);
    if (copy[@"isLogin"] != nil) copy[@"isLogin"] = @(!guest);
    return copy;
}

static BOOL DY778LiveToolsRequestIsLogin(id self, SEL cmd) {
    NSString *room=DY778LiveToolsRoomID(self,0);
    if (DY778LiveIdentityGuestForRoom(room)) return NO;
    if (DY778LiveIdentityHasRoom(room) && DY778CurrentAccountID().length) return YES;
    return ((BOOL (*)(id, SEL))DY778LiveToolsOriginalRequestIsLogin)(self, cmd);
}

static id DY778LiveToolsBuildRequestParams(id self, SEL cmd) {
    id params = ((id (*)(id, SEL))DY778LiveToolsOriginalBuildRequestParams)(self, cmd);
    return DY778LiveToolsGuestParams(params);
}

static id DY778LiveToolsBuildPreloadRequestParams(id self, SEL cmd) {
    id params = ((id (*)(id, SEL))DY778LiveToolsOriginalBuildPreloadRequestParams)(self, cmd);
    return DY778LiveToolsGuestParams(params);
}

static void DY778LiveToolsHTSEnterWithLogin(id self, SEL cmd, BOOL login, id room, id source, id finish) {
    NSString *roomID=DY778LiveToolsRoomID(room,0);
    BOOL guest=DY778LiveIdentityGuestForRoom(roomID);
    BOOL effectiveLogin=guest ? NO : (DY778LiveIdentityHasRoom(roomID) && DY778CurrentAccountID().length ? YES : login);
    ((void (*)(id, SEL, BOOL, id, id, id))DY778LiveToolsOriginalHTSEnterWithLogin)(self, cmd,
        effectiveLogin, room, source, finish);
}

static void DY778LiveToolsHTSEnterWithRequest(id self, SEL cmd, id request, id finish) {
    ((void (*)(id, SEL, id, id))DY778LiveToolsOriginalHTSEnterWithRequest)(self, cmd, request, finish);
}

static void DY778LiveToolsHTSEnterPreload(id self, SEL cmd, id request, id finish) {
    ((void (*)(id, SEL, id, id))DY778LiveToolsOriginalHTSEnterPreload)(self, cmd, request, finish);
}

static void DY778LiveToolsIESLiveEnter(id self, SEL cmd, id request, id finish) {
    ((void (*)(id, SEL, id, id))DY778LiveToolsOriginalIESLiveEnter)(self, cmd, request, finish);
}

static void DY778LiveToolsIESLiveEnterPreload(id self, SEL cmd, id request, id finish) {
    ((void (*)(id, SEL, id, id))DY778LiveToolsOriginalIESLiveEnterPreload)(self, cmd, request, finish);
}

static void DY778LiveToolsIESLiveEnterPrivate(id self, SEL cmd, id request, BOOL preload, id finish) {
    ((void (*)(id, SEL, id, BOOL, id))DY778LiveToolsOriginalIESLiveEnterPrivate)(self, cmd, request, preload, finish);
}

static BOOL DY778LiveToolsFragmentCanSend(id fragment) {
    if (!fragment) return NO;
    if (DY778LiveToolsCanCall(fragment, NSSelectorFromString(@"sendComment:commentContext:completion:"), "v", "@@@") ||
        DY778LiveToolsCanCall(fragment, NSSelectorFromString(@"sendBarrage:commentContext:completion:"), "v", "@@@")) return YES;
    id store = DY778Read(fragment, @"store");
    return DY778LiveToolsCanCall(store, NSSelectorFromString(@"sendCommentWithCommentContext:completion:"), "v", "@@");
}

static void DY778LiveToolsSendComment(id self, SEL cmd, id text, id context, id completion) {
    if (DY778LiveToolsGuardAuthenticatedAction(@"评论")) return;
    ((void (*)(id, SEL, id, id, id))DY778LiveToolsOriginalSendComment)(self, cmd, text, context, completion);
}

static void DY778LiveToolsSendBarrage(id self, SEL cmd, id text, id context, id completion) {
    if (DY778LiveToolsGuardAuthenticatedAction(@"弹幕")) return;
    ((void (*)(id, SEL, id, id, id))DY778LiveToolsOriginalSendBarrage)(self, cmd, text, context, completion);
}

static void DY778LiveToolsSendBarrageTrack(id self, SEL cmd, id text, id track, id completion) {
    if (DY778LiveToolsGuardAuthenticatedAction(@"弹幕")) return;
    ((void (*)(id, SEL, id, id, id))DY778LiveToolsOriginalSendBarrageTrack)(self, cmd, text, track, completion);
}

static void DY778LiveToolsSendCommentWithTrack(id self, SEL cmd, id text, long long enterSource,
                                               id requestSource, id trackParams, id completion) {
    if (DY778LiveToolsGuardAuthenticatedAction(@"评论")) return;
    ((void (*)(id, SEL, id, long long, id, id, id))DY778LiveToolsOriginalSendCommentWithTrack)(self, cmd,
        text, enterSource, requestSource, trackParams, completion);
}

static void DY778LiveToolsSendCommentWithContext(id self, SEL cmd, id context, id completion) {
    if (DY778LiveToolsGuardAuthenticatedAction(@"评论")) return;
    ((void (*)(id, SEL, id, id))DY778LiveToolsOriginalSendCommentWithContext)(self, cmd, context, completion);
}

static void DY778LiveToolsSendBarrageWithContext(id self, SEL cmd, id context, id completion) {
    if (DY778LiveToolsGuardAuthenticatedAction(@"弹幕")) return;
    ((void (*)(id, SEL, id, id))DY778LiveToolsOriginalSendBarrageWithContext)(self, cmd, context, completion);
}

static void DY778LiveToolsModuleSendGift(id self, SEL cmd, id params, long long diamondCount, id completion) {
    if (DY778LiveToolsGuardAuthenticatedAction(@"送礼")) return;
    ((void (*)(id, SEL, id, long long, id))DY778LiveToolsOriginalModuleSendGift)(self, cmd, params, diamondCount, completion);
}

static void DY778LiveToolsModuleAdapterSendGift(id self, SEL cmd, id params, long long diamondCount, id completion) {
    if (DY778LiveToolsGuardAuthenticatedAction(@"送礼")) return;
    ((void (*)(id, SEL, id, long long, id))DY778LiveToolsOriginalModuleAdapterSendGift)(self, cmd,
        params, diamondCount, completion);
}

static void DY778LiveToolsGiftSend0(id self, SEL cmd, id gift) {
    if (DY778LiveToolsGuardAuthenticatedAction(@"送礼")) return;
    ((void (*)(id, SEL, id))DY778LiveToolsOriginalGiftSend0)(self, cmd, gift);
}

static void DY778LiveToolsGiftSend1(id self, SEL cmd, id gift, unsigned long long count) {
    if (DY778LiveToolsGuardAuthenticatedAction(@"送礼")) return;
    ((void (*)(id, SEL, id, unsigned long long))DY778LiveToolsOriginalGiftSend1)(self, cmd, gift, count);
}

static void DY778LiveToolsGiftSend2(id self, SEL cmd, id gift, unsigned long long count, id extraTrack) {
    if (DY778LiveToolsGuardAuthenticatedAction(@"送礼")) return;
    ((void (*)(id, SEL, id, unsigned long long, id))DY778LiveToolsOriginalGiftSend2)(self, cmd,
        gift, count, extraTrack);
}

static void DY778LiveToolsGiftSend3(id self, SEL cmd, id gift, unsigned long long count, id toUser, id extraTrack) {
    if (DY778LiveToolsGuardAuthenticatedAction(@"送礼")) return;
    ((void (*)(id, SEL, id, unsigned long long, id, id))DY778LiveToolsOriginalGiftSend3)(self, cmd,
        gift, count, toUser, extraTrack);
}

static void DY778LiveToolsGiftSend4(id self, SEL cmd, id gift, unsigned long long count, id toUser, id params,
                                    id extraTrack, id success, id error) {
    if (DY778LiveToolsGuardAuthenticatedAction(@"送礼")) return;
    ((void (*)(id, SEL, id, unsigned long long, id, id, id, id, id))DY778LiveToolsOriginalGiftSend4)(self, cmd,
        gift, count, toUser, params, extraTrack, success, error);
}

static void DY778LiveToolsGiftStoreSend(id self, SEL cmd, id gift, unsigned long long count, id toUser, id params,
                                        id extraTrack, id success, id error) {
    if (DY778LiveToolsGuardAuthenticatedAction(@"送礼")) return;
    ((void (*)(id, SEL, id, unsigned long long, id, id, id, id, id))DY778LiveToolsOriginalGiftStoreSend)(self, cmd,
        gift, count, toUser, params, extraTrack, success, error);
}

static void DY778LiveToolsGiftStoreSendConfig(id self, SEL cmd, id gift, id config, long long count,
                                              long long sendType, unsigned long long sendScene, id traceTool,
                                              id extraParams, id callback) {
    if (DY778LiveToolsGuardAuthenticatedAction(@"送礼")) return;
    ((void (*)(id, SEL, id, id, long long, long long, unsigned long long, id, id, id))DY778LiveToolsOriginalGiftStoreSendConfig)(self,
        cmd, gift, config, count, sendType, sendScene, traceTool, extraParams, callback);
}

static void DY778LiveToolsLiveLogin0(id self, SEL cmd, id userInfo) {
    if (DY778LiveToolsGuardAuthenticatedAction(@"登录")) return;
    ((void (*)(id, SEL, id))DY778LiveToolsOriginalLiveLogin0)(self, cmd, userInfo);
}

static void DY778LiveToolsLiveLogin1(id self, SEL cmd, id userInfo, id completion) {
    if (DY778LiveToolsGuardAuthenticatedAction(@"登录")) return;
    ((void (*)(id, SEL, id, id))DY778LiveToolsOriginalLiveLogin1)(self, cmd, userInfo, completion);
}

static void DY778LiveToolsLiveLogin2(id self, SEL cmd, id userInfo, BOOL fifa, id completion) {
    if (DY778LiveToolsGuardAuthenticatedAction(@"登录")) return;
    ((void (*)(id, SEL, id, BOOL, id))DY778LiveToolsOriginalLiveLogin2)(self, cmd, userInfo, fifa, completion);
}

static void DY778LiveToolsLiveLogin3(id self, SEL cmd, id userInfo, id themeID, id loginDesc, id completion) {
    if (DY778LiveToolsGuardAuthenticatedAction(@"登录")) return;
    ((void (*)(id, SEL, id, id, id, id))DY778LiveToolsOriginalLiveLogin3)(self, cmd,
        userInfo, themeID, loginDesc, completion);
}

static void DY778LiveToolsUserLogin0(id self, SEL cmd, id userInfo) {
    if (DY778LiveToolsGuardAuthenticatedAction(@"登录")) return;
    ((void (*)(id, SEL, id))DY778LiveToolsOriginalUserLogin0)(self, cmd, userInfo);
}

static void DY778LiveToolsUserLogin1(id self, SEL cmd, id userInfo, id completion) {
    if (DY778LiveToolsGuardAuthenticatedAction(@"登录")) return;
    ((void (*)(id, SEL, id, id))DY778LiveToolsOriginalUserLogin1)(self, cmd, userInfo, completion);
}

static void DY778LiveToolsUserLogin2(id self, SEL cmd, id userInfo, BOOL fifa, id completion) {
    if (DY778LiveToolsGuardAuthenticatedAction(@"登录")) return;
    ((void (*)(id, SEL, id, BOOL, id))DY778LiveToolsOriginalUserLogin2)(self, cmd, userInfo, fifa, completion);
}

static void DY778LiveToolsUserLogin3(id self, SEL cmd, id userInfo, id themeID, id loginDesc, id completion) {
    if (DY778LiveToolsGuardAuthenticatedAction(@"登录")) return;
    ((void (*)(id, SEL, id, id, id, id))DY778LiveToolsOriginalUserLogin3)(self, cmd,
        userInfo, themeID, loginDesc, completion);
}

static void DY778LiveToolsSetContextValue(id context, NSString *key, id value) {
    if (context && value) DY778Write(context, key, value);
}

static id DY778LiveToolsCommentContext(NSString *text) {
    Class contextClass = NSClassFromString(@"IESLiveCommentContext");
    SEL initializer = NSSelectorFromString(@"initWithState:enterSource:type:");
    Method method = class_getInstanceMethod(contextClass, initializer);
    if (!contextClass || !method || method_getNumberOfArguments(method) != 5) return nil;
    id context = ((id (*)(id, SEL, long long, long long, long long))objc_msgSend)(
        [contextClass alloc], initializer, 0, 0, 0);
    if (!context) return nil;
    DY778LiveToolsSetContextValue(context, @"plainText", text);
    DY778LiveToolsSetContextValue(context, @"displayedText", [[NSAttributedString alloc] initWithString:text]);
    DY778LiveToolsSetContextValue(context, @"currentState", @1);
    DY778LiveToolsSetContextValue(context, @"publicScreenID", @(-1));
    DY778LiveToolsSetContextValue(context, @"publicScreenType", @0);
    DY778LiveToolsSetContextValue(context, @"requestSource", @"DY778LiveTools");
    return context;
}

static BOOL DY778LiveToolsSendText(id fragment, NSString *text) {
    if (DY778LiveToolsGuardAuthenticatedAction(@"弹幕")) return NO;
    if (!fragment || !text.length) return NO;
    id context = DY778LiveToolsCommentContext(text);
    if (!context) return NO;
    SEL sendComment = NSSelectorFromString(@"sendComment:commentContext:completion:");
    if (DY778LiveToolsCanCall(fragment, sendComment, "v", "@@@")) {
        ((void (*)(id, SEL, id, id, id))objc_msgSend)(fragment, sendComment, text, context, nil);
        return YES;
    }
    SEL sendBarrage = NSSelectorFromString(@"sendBarrage:commentContext:completion:");
    if (DY778LiveToolsCanCall(fragment, sendBarrage, "v", "@@@")) {
        ((void (*)(id, SEL, id, id, id))objc_msgSend)(fragment, sendBarrage, text, context, nil);
        return YES;
    }
    id store = DY778Read(fragment, @"store");
    SEL sendStore = NSSelectorFromString(@"sendCommentWithCommentContext:completion:");
    if (DY778LiveToolsCanCall(store, sendStore, "v", "@@")) {
        ((void (*)(id, SEL, id, id))objc_msgSend)(store, sendStore, context, nil);
        return YES;
    }
    return NO;
}

static void DY778LiveToolsRegisterFragment(id fragment, id room) {
    if (!fragment || !DY778LiveToolsFragments) return;
    [DY778LiveToolsFragments addObject:fragment];
    NSString *roomID = DY778LiveToolsRoomID(room, 0);
    if (!roomID.length) roomID = DY778LiveToolsRoomID(fragment, 0);
    objc_setAssociatedObject(fragment, &DY778LiveToolsFragmentRoomKey, roomID, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

static id DY778LiveToolsFragmentForRoom(NSString *roomID) {
    if (!roomID.length) return nil;
    for (id fragment in DY778LiveToolsFragments.allObjects.reverseObjectEnumerator) {
        if (!DY778LiveToolsFragmentCanSend(fragment)) continue;
        NSString *fragmentRoom = DY778LiveToolsRoomID(fragment, 0);
        if (!fragmentRoom.length) continue;
        NSString *boundRoom = objc_getAssociatedObject(fragment, &DY778LiveToolsFragmentRoomKey);
        if (boundRoom.length && ![boundRoom isEqualToString:fragmentRoom]) continue;
        if ([roomID isEqualToString:fragmentRoom]) return fragment;
    }
    return nil;
}

static BOOL DY778LiveToolsThreeFingerGesture(UIGestureRecognizer *gesture) {
    if ([gesture isKindOfClass:UITapGestureRecognizer.class]) return ((UITapGestureRecognizer *)gesture).numberOfTouchesRequired>=3;
    if ([gesture isKindOfClass:UILongPressGestureRecognizer.class]) return ((UILongPressGestureRecognizer *)gesture).numberOfTouchesRequired>=3;
    if ([gesture isKindOfClass:UIPanGestureRecognizer.class]) return ((UIPanGestureRecognizer *)gesture).minimumNumberOfTouches>=3;
    return gesture.numberOfTouches>=3;
}
@interface DY778LiveToolsLongPress : UILongPressGestureRecognizer
@property(nonatomic,strong) NSMutableSet<UITouch *> *contacts;
@end
@implementation DY778LiveToolsLongPress
- (void)reset { [super reset]; [self.contacts removeAllObjects]; }
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!self.contacts) self.contacts=[NSMutableSet new];
    [self.contacts unionSet:touches];
    if (self.contacts.count>2) {
        self.state=self.state==UIGestureRecognizerStatePossible ? UIGestureRecognizerStateFailed : UIGestureRecognizerStateCancelled;
        return;
    }
    [super touchesBegan:touches withEvent:event];
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self.contacts minusSet:touches]; [super touchesEnded:touches withEvent:event];
}
- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)other {
    return !DY778LiveToolsThreeFingerGesture(other) && [super canPreventGestureRecognizer:other];
}
@end

@interface DY778LiveToolsState : NSObject <UIGestureRecognizerDelegate>
@property(nonatomic, copy) NSString *guestNoticeRoomID;
@property(nonatomic, weak) UIViewController *owner;
@property(nonatomic, strong) UILongPressGestureRecognizer *gesture;
@property(nonatomic, strong) DY778LiveFloatingButton *entryButton;
@property(nonatomic, weak) DY778LiveToolsEditorController *editor;
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic, strong) NSTimer *roomRefreshTimer;
@property(nonatomic) BOOL guestNoticePending;
@property(nonatomic) BOOL refreshingRoom;
@property(nonatomic) CFTimeInterval lastRoomRefresh;
@property(nonatomic) CGSize lastRoomSize;
@property(nonatomic, copy) NSString *roomID;
@property(nonatomic, copy) NSString *preservedIdentityRoomID;
@property(nonatomic, copy) NSString *accountID;
@property(nonatomic, copy) NSString *scheduleText;
@property(nonatomic, copy) NSArray<NSString *> *schedulePresets;
@property(nonatomic) DY778LiveSendMode sendMode;
@property(nonatomic) NSUInteger scheduleIndex;
@property(nonatomic) NSTimeInterval scheduleInterval;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) NSUInteger sentCount;
@property(nonatomic) BOOL active;
@property(nonatomic) BOOL scheduleActive;
@property(nonatomic) BOOL gestureArmed;
@property(nonatomic) BOOL editorPending;
@property(nonatomic) BOOL preserveIdentityOnDeactivate;
- (void)temporarilyDisappear;
- (instancetype)initWithOwner:(UIViewController *)owner;
- (void)activate;
- (void)enterRoom:(id)room;
- (void)deactivate;
- (void)leaveRoom;
- (void)closeRoomKeepingIdentity;
- (void)refresh;
- (void)openEditor;
- (void)startScheduleWithText:(NSString *)text interval:(NSTimeInterval)interval;
- (void)sendScheduledText;
- (NSString *)intervalText:(NSTimeInterval)interval;
- (void)stopSchedule;
@end

@implementation DY778LiveToolsState

- (instancetype)initWithOwner:(UIViewController *)owner {
    if ((self = [super init])) {
        _owner = owner;
        _scheduleText = DY778String(@"liveTools.text");
        _scheduleInterval = DY778LiveToolsInterval(DY778Number(@"liveTools.interval"));
    }
    return self;
}

- (void)dealloc {
    [self.roomRefreshTimer invalidate];
    [self stopSchedule];
    [self.gesture.view removeGestureRecognizer:self.gesture];
    [self.entryButton removeFromSuperview];
}

- (void)activate {
    self.active = YES;
    if (!self.roomRefreshTimer) {
        __weak typeof(self) weakSelf=self;
        self.roomRefreshTimer=[NSTimer timerWithTimeInterval:.4 repeats:YES block:^(__unused NSTimer *timer) { [weakSelf refresh]; }];
        [NSRunLoop.mainRunLoop addTimer:self.roomRefreshTimer forMode:NSRunLoopCommonModes];
    }
    if (!self.accountID.length) self.accountID = DY778CurrentAccountID();
    if (!self.roomID.length) self.roomID = DY778LiveToolsRoomID(self.owner, 0);
    if (self.preservedIdentityRoomID.length && self.roomID.length && ![self.preservedIdentityRoomID isEqualToString:self.roomID]) {
        DY778LiveIdentityDeactivate(self.owner);
        self.preservedIdentityRoomID=nil;
    } else if ([self.preservedIdentityRoomID isEqualToString:self.roomID]) {
        self.preservedIdentityRoomID=nil;
    }
    [self refresh];
}

- (void)enterRoom:(id)room {
    NSString *roomID = DY778LiveToolsRoomID(room, 0) ?: DY778LiveToolsRoomID(self.owner, 0);
    if (self.preservedIdentityRoomID.length && roomID.length && ![self.preservedIdentityRoomID isEqualToString:roomID]) {
        DY778LiveIdentityDeactivate(self.owner);
        self.preservedIdentityRoomID=nil;
    } else if ([self.preservedIdentityRoomID isEqualToString:roomID]) {
        self.preservedIdentityRoomID=nil;
    }
    if (roomID.length && self.roomID.length && ![roomID isEqualToString:self.roomID]) [self deactivate];
    if (roomID.length) self.roomID = roomID;
    self.accountID = DY778CurrentAccountID();
    [self activate];
}

- (void)deactivate {
    if (!self.active && !self.roomID.length) return;
    NSString *endingRoom=self.roomID;
    self.editorPending = NO;
    self.gestureArmed = NO;
    self.active = NO;
    [self.roomRefreshTimer invalidate]; self.roomRefreshTimer=nil;
    self.guestNoticePending=NO;
    DY778LiveToolsHasOpenRoom();
    if (self.preserveIdentityOnDeactivate) {
        if (endingRoom.length) self.preservedIdentityRoomID=endingRoom;
        DY778LiveIdentityDeactivateTemporarily(self.owner);
    } else {
        DY778LiveIdentityDeactivate(self.owner);
        self.preservedIdentityRoomID=nil;
    }
    self.preserveIdentityOnDeactivate=NO;
    [self stopSchedule];
    DY778LampDeactivate(self.owner);
    DY778LiveAnalysisDeactivate(self.owner);
    DY778SeatAudienceStop(self.owner);
    DY778LiveOverlaysDeactivate(self.owner);
    [self.gesture.view removeGestureRecognizer:self.gesture];
    self.gesture = nil;
    [self.entryButton removeFromSuperview]; self.entryButton=nil;
    self.roomID = nil;
    self.guestNoticeRoomID = nil;
    self.accountID = nil;
    self.editor.startAction = nil;
    self.editor.stopAction = nil;
    if (self.editor.presentingViewController) [self.editor dismissViewControllerAnimated:NO completion:nil];
}

- (void)leaveRoom {
    DY778LivePointsUnbind(self.owner);
    self.preserveIdentityOnDeactivate=NO;
    [self deactivate];
    DY778LiveIdentityDeactivate(self.owner);
    self.preservedIdentityRoomID=nil;
}

- (void)closeRoomKeepingIdentity {
    DY778LivePointsUnbind(self.owner);
    self.preserveIdentityOnDeactivate=YES;
    [self deactivate];
}

- (void)temporarilyDisappear {
    // 展示自己的编辑器不等于退房；真实退房由专用回调处理。
    if (!self.active) return;

    if (!self.owner.isBeingDismissed && !self.owner.isMovingFromParentViewController &&
        DY778LiveAssistantPanelIsPresented(self.owner)) return;
    if (DY778LiveToolsKeepEditor(self.editorPending, self.editor.presentingViewController != nil,
                                self.owner.isBeingDismissed || self.owner.isMovingFromParentViewController)) return;
    [self stopSchedule];
    DY778LiveIdentityPause(self.owner);

    self.preserveIdentityOnDeactivate=YES;
    [self deactivate];
}

- (void)refreshAfterLayout {

    if (!CGSizeEqualToSize(self.lastRoomSize,self.owner.viewIfLoaded.bounds.size) ||
        CACurrentMediaTime()-self.lastRoomRefresh>=.25) [self refresh];
}
- (void)refresh {
    if (self.refreshingRoom) return;
    self.refreshingRoom=YES;
    self.lastRoomRefresh=CACurrentMediaTime();
    self.lastRoomSize=self.owner.viewIfLoaded.bounds.size;
    @try { [self refreshRoom]; } @finally { self.refreshingRoom=NO; }
}
- (void)refreshRoom {
    if (self.active) {
        NSString *room=DY778LiveContextRoomID(self.owner);
        if (room.length && ![room isEqualToString:self.roomID]) {
            if (self.roomID.length) { [self deactivate]; [self activate]; return; }
            if (self.preservedIdentityRoomID.length) {
                if (![self.preservedIdentityRoomID isEqualToString:room])
                    DY778LiveIdentityDeactivate(self.owner);
                self.preservedIdentityRoomID=nil;
            }
            self.roomID=room;
        }
    }
    DY778LiveToolsHasOpenRoom();
    if (self.active && self.roomID.length) DY778LiveOverlaysRefresh(self.owner,self.roomID);
    DY778LiveAnalysisRefresh(self.owner,self.active ? self.roomID : nil);
    DY778SeatAudienceRefresh(self.owner, self.active ? self.roomID : nil);
    if (self.active) DY778CheckDrawResults(self.owner,self.roomID);
    if (self.active && self.roomID.length) DY778LiveIdentityRefresh(self.owner,self.roomID);
    DY778LampRefresh(self.owner,self.active ? self.roomID : nil);
    if (!DY778LiveToolsStealthActive() && !DY778LiveIdentityBlocksAutomation()) self.guestNoticeRoomID=nil;
    if (DY778LiveIdentityGuestForRoom(self.roomID) && !DY778LiveIdentityBlocksAutomation() &&
        DY778LiveToolsOwnerIsCurrent(self.owner,self.roomID) && DY778LiveIdentityHasRoom(self.roomID) &&
        !self.guestNoticePending && ![self.guestNoticeRoomID isEqualToString:self.roomID]) {
        self.guestNoticePending=YES;
        NSString *room=[self.roomID copy]; __weak typeof(self) weakSelf=self;
        DY778ShowToastInWindow(@"liveGuestEntry",@"已以游客身份进入 · 评论、送礼、福袋和红包等互动暂不可用",
            self.owner.viewIfLoaded.window,^BOOL {
                DY778LiveToolsState *state=weakSelf;
                BOOL valid=state && [room isEqualToString:state.roomID] && DY778LiveToolsOwnerIsCurrent(state.owner,room) &&
                    DY778LiveIdentityGuestForRoom(room) && !DY778LiveIdentityBlocksAutomation();
                if (!valid) state.guestNoticePending=NO;
                return valid;
            },^{ weakSelf.guestNoticeRoomID=room; weakSelf.guestNoticePending=NO; });
    }
    if (DY778LiveIdentityAutomaticActionsPaused() || !self.active || !DY778Bool(@"liveTools.scheduler")) {
        [self stopSchedule];
        [self.gesture.view removeGestureRecognizer:self.gesture];
        self.gesture = nil;
        [self.entryButton removeFromSuperview]; self.entryButton=nil;
        self.editorPending = NO;
        self.gestureArmed = NO;
        self.editor.startAction = nil;
        self.editor.stopAction = nil;
        if (self.editor.presentingViewController) [self.editor dismissViewControllerAnimated:NO completion:nil];
        return;
    }
    UIView *root = self.owner.viewIfLoaded;
    if (!root.window || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) { self.entryButton.hidden=YES; return; }
    if (!DY778Bool(@"liveTools.longPressEntry")) {
        [self.gesture.view removeGestureRecognizer:self.gesture]; self.gesture=nil; self.gestureArmed=NO;
    } else if (!self.gesture || self.gesture.view != root) {
        [self.gesture.view removeGestureRecognizer:self.gesture];
        self.gesture = [[DY778LiveToolsLongPress alloc] initWithTarget:self action:@selector(handleGesture:)];
        self.gesture.minimumPressDuration = .65;
        self.gesture.numberOfTouchesRequired = 2;
        self.gesture.cancelsTouchesInView = YES;
        self.gesture.allowableMovement = 18;
        self.gesture.delegate = self;
        self.gesture.accessibilityLabel = @"双指长按打开定时弹幕";
        [root addGestureRecognizer:self.gesture];
    }
    if (DY778Bool(@"liveTools.floatingEntry")) {
        if (!self.entryButton) {
            self.entryButton=[[DY778LiveFloatingButton alloc] initWithFrame:CGRectZero];
            self.entryButton.positionKey=@"liveTools.schedulerPosition";
            self.entryButton.defaultPosition=CGPointMake(0,.45);
            self.entryButton.symbol.image=[UIImage systemImageNamed:@"clock.badge.checkmark"];
            self.entryButton.accessibilityLabel=@"直播定时弹幕";
            [self.entryButton addTarget:self action:@selector(openEditor) forControlEvents:UIControlEventTouchUpInside];
        }
        if (self.entryButton.superview!=root) [root addSubview:self.entryButton];
        self.entryButton.detail.text=self.scheduleActive ? @"发送中" : @"弹幕";
        self.entryButton.hidden=DY778LiveOverlaysHidden(root) || !DY778LiveToolsOwnerIsCurrent(self.owner,self.roomID) || !DY778LiveOverlayTouchAllowed(self.owner,nil);
        [self.entryButton setNeedsLayout]; [self.entryButton fitInParent];
        [root bringSubviewToFront:self.entryButton];
    } else { [self.entryButton removeFromSuperview]; self.entryButton=nil; }
}

- (void)openEditor {
    if (DY778LiveToolsGuardAuthenticatedAction(@"定时弹幕")) {
        [self stopSchedule];
        return;
    }
    if (!self.active || !DY778Bool(@"liveTools.scheduler") || self.editorPending || self.editor.presentingViewController ||
        !self.owner.viewIfLoaded.window || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    UIViewController *presenter = self.owner;
    if (presenter.presentedViewController) return;
    self.editorPending = YES;
    NSString *editorRoom = [self.roomID copy];
    DY778LiveToolsEditorController *editor = [DY778LiveToolsEditorController new];
    editor.initialText = self.scheduleText ?: DY778String(@"liveTools.text");
    editor.initialInterval = self.scheduleInterval;
    editor.scheduleActive = self.scheduleActive;
    __weak typeof(self) weakSelf = self;
    editor.startAction = ^(NSString *text, NSTimeInterval interval) {
        DY778LiveToolsState *state = weakSelf;
        if (state.active && DY778LiveToolsRoomMatches(editorRoom.UTF8String, state.roomID.UTF8String))
            [state startScheduleWithText:text interval:interval];
    };
    editor.stopAction = ^{
        DY778LiveToolsState *state = weakSelf;
        if (state) [state stopSchedule];
    };
    editor.modalPresentationStyle = UIModalPresentationOverFullScreen;
    editor.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    self.editor = editor;
    DY778LivePointsRegisterPanel(presenter,editor);
    [presenter presentViewController:editor animated:!UIAccessibilityIsReduceMotionEnabled() completion:^{
        weakSelf.editorPending = NO;
    }];
}

- (void)startScheduleWithText:(NSString *)text interval:(NSTimeInterval)interval {
    if (DY778LiveToolsGuardAuthenticatedAction(@"定时弹幕")) {
        [self stopSchedule];
        return;
    }
    NSString *account = DY778CurrentAccountID();
    NSString *currentRoom = DY778LiveToolsRoomID(self.owner, 0);
    if (!self.active || !DY778LiveIdentityHasRoom(self.roomID) || !DY778Bool(@"liveTools.scheduler") || !self.owner.viewIfLoaded.window ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
        !account.length || [account isEqualToString:@"0"] ||
        !DY778LiveToolsRoomMatches(self.roomID.UTF8String, currentRoom.UTF8String) ||
        !DY778LiveToolsFragmentForRoom(self.roomID)) {
        DY778ShowToast(@"liveTools", @"当前房间或评论通道尚未就绪，请稍后再试", NO, NO);
        return;
    }
    self.accountID = account;
    NSString *normalized = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!normalized.length) return;
    normalized = DY778LiveToolsLimitText(normalized);
    [self stopSchedule];
    self.scheduleText = normalized;
    double mode=DY778Number(@"liveTools.sendMode");
    self.sendMode=mode==1 ? DY778LiveSendOrdered : mode==2 ? DY778LiveSendRandom : DY778LiveSendSingle;
    NSArray *presets=DY778LiveToolsRestorePresets([DY778Preferences() objectForKey:@"liveTools.presets"],nil,YES);
    self.schedulePresets=self.sendMode!=DY778LiveSendSingle && [presets containsObject:normalized] ? presets : @[normalized];
    self.scheduleIndex=self.sendMode==DY778LiveSendRandom ? NSNotFound : [self.schedulePresets indexOfObject:normalized];
    self.scheduleInterval = DY778LiveToolsInterval(interval);
    self.scheduleActive = YES;
    self.sentCount = 0;
    DY778Set(@"liveTools.text", normalized);
    DY778Set(@"liveTools.interval", @(self.scheduleInterval));
    NSUInteger generation = self.generation;
    __weak typeof(self) weakSelf = self;
    self.timer = [NSTimer timerWithTimeInterval:self.scheduleInterval repeats:YES block:^(__unused NSTimer *timer) {
        DY778LiveToolsState *state = weakSelf;
        if (!state || state.generation != generation) return;
        [state sendScheduledText];
    }];
    self.timer.tolerance = MIN(3, self.scheduleInterval * .08);
    [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes];
    DY778ShowToast(@"liveTools", [NSString stringWithFormat:@"定时弹幕已启动 · 每 %@", [self intervalText:self.scheduleInterval]], NO, NO);
}

- (NSString *)intervalText:(NSTimeInterval)interval {
    return [NSString stringWithFormat:@"%.0f 秒", interval];
}

- (void)sendScheduledText {
    if (DY778LiveIdentityAutomaticActionsPaused() || !self.active || !self.scheduleActive || !DY778Bool(@"liveTools.scheduler") ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
        [self stopSchedule];
        return;
    }
    NSString *account = DY778CurrentAccountID();
    if (!account.length || !self.accountID.length || ![self.accountID isEqualToString:account]) {
        [self stopSchedule];
        return;
    }
    NSString *currentRoom = DY778LiveToolsRoomID(self.owner, 0);
    if (!DY778LiveIdentityHasRoom(self.roomID) || !DY778LiveToolsRoomMatches(self.roomID.UTF8String, currentRoom.UTF8String) || !self.owner.viewIfLoaded.window) {
        [self stopSchedule];
        return;
    }
    id fragment = DY778LiveToolsFragmentForRoom(self.roomID);
    NSArray<NSString *> *presets=self.schedulePresets;
    NSUInteger index=self.scheduleIndex;
    if (self.sentCount || self.sendMode==DY778LiveSendRandom) {
        NSUInteger choices=presets.count-(index<presets.count ? 1 : 0);
        NSUInteger draw=self.sendMode==DY778LiveSendRandom && choices>1 ? arc4random_uniform((uint32_t)choices) : 0;
        index=DY778LiveToolsNextIndex(self.sendMode,presets.count,index,draw);
    }
    if (!fragment || index>=presets.count || !DY778LiveToolsSendText(fragment, presets[index])) {
        [self stopSchedule];
        DY778ShowToast(@"liveTools", @"评论通道不可用，定时任务已停止", NO, NO);
        return;
    }
    self.scheduleIndex=index;
    self.sentCount += 1;
    DY778ShowToast(@"liveTools", @"已提交定时弹幕", NO, NO);
    UIImpactFeedbackGenerator *feedback = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [feedback impactOccurred];
}

- (void)stopSchedule {
    self.generation += 1;
    [self.timer invalidate];
    self.timer = nil;
    self.scheduleActive = NO;
    self.schedulePresets = nil;
    self.editor.scheduleActive = NO;
}

- (void)handleGesture:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateBegan) {
        self.gestureArmed = YES;
        UIImpactFeedbackGenerator *feedback = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
        [feedback impactOccurred];
    } else if (gesture.state == UIGestureRecognizerStateEnded) {
        BOOL armed = self.gestureArmed;
        self.gestureArmed = NO;
        if (armed) dispatch_async(dispatch_get_main_queue(), ^{ [self openEditor]; });
    } else if (gesture.state == UIGestureRecognizerStateCancelled || gesture.state == UIGestureRecognizerStateFailed) {
        self.gestureArmed = NO;
    }
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
    return self.active && DY778Bool(@"liveTools.longPressEntry") && gestureRecognizer.numberOfTouches==2 && DY778LiveOverlayTouchAllowed(self.owner,nil) && DY778Bool(@"liveTools.scheduler") && !DY778LiveIdentityAutomaticActionsPaused() &&
        !self.editorPending && !self.editor.presentingViewController && !self.owner.presentedViewController;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    BOOL allowed=DY778LiveOverlayTouchAllowed(self.owner,touch);
    if (!allowed) gesture.state=gesture.state==UIGestureRecognizerStatePossible ? UIGestureRecognizerStateFailed : UIGestureRecognizerStateCancelled;
    return allowed;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return DY778LiveToolsThreeFingerGesture(other);
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    return [other isKindOfClass:UILongPressGestureRecognizer.class] &&
           ((UILongPressGestureRecognizer *)other).numberOfTouchesRequired == 1;
}

@end

static DY778LiveToolsState *DY778LiveToolsStateForOwner(UIViewController *owner, BOOL create) {
    if (!owner) return nil;
    DY778LiveToolsState *state = objc_getAssociatedObject(owner, &DY778LiveToolsStateKey);
    if (!state && create) {
        state = [[DY778LiveToolsState alloc] initWithOwner:owner];
        objc_setAssociatedObject(owner, &DY778LiveToolsStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [DY778LiveToolsStates addObject:state];
    }
    return state;
}

static IMP DY778LiveToolsOriginalFragmentBind;
static IMP DY778LiveToolsOriginalFragmentRoom;
static IMP DY778LiveToolsOriginalCloseButton;
static IMP DY778LiveToolsOriginalExitRoom;
static IMP DY778LiveToolsOriginalGestureExit;

static void DY778LiveToolsCloseButton(id owner, SEL selector) {
    if (!DY778LiveRoomRouteHandleClose(owner)) {
        [DY778LiveToolsStateForOwner(owner,NO) leaveRoom];
        ((void (*)(id,SEL))DY778LiveToolsOriginalCloseButton)(owner,selector);
    }
}

static void DY778LiveToolsGestureExit(id process, SEL selector) {
    UIViewController *owner=DY778Read(process,@"delegate");
    if (!DY778LiveRoomRouteHandleClose(owner)) {
        [DY778LiveToolsStateForOwner(owner,NO) leaveRoom];
        ((void (*)(id,SEL))DY778LiveToolsOriginalGestureExit)(process,selector);
    }
}

static BOOL DY778LiveToolsExitRoom(id process, SEL selector, id context) {
    UIViewController *owner=DY778Read(process,@"delegate");
    if (DY778LiveRoomRouteHandleClose(owner)) return YES;
    return ((BOOL (*)(id,SEL,id))DY778LiveToolsOriginalExitRoom)(process,selector,context);
}

static void DY778LiveToolsFragmentBind(id self, SEL cmd) {
    ((void (*)(id, SEL))DY778LiveToolsOriginalFragmentBind)(self, cmd);
    DY778LiveToolsMain(^{ DY778LiveToolsRegisterFragment(self, DY778Read(self, @"room") ?: DY778Read(self, @"roomModel")); });
}

static void DY778LiveToolsFragmentRoom(id self, SEL cmd, id room, id context, id track) {
    ((void (*)(id, SEL, id, id, id))DY778LiveToolsOriginalFragmentRoom)(self, cmd, room, context, track);
    DY778LiveToolsMain(^{ DY778LiveToolsRegisterFragment(self, room); });
}

static void DY778LiveToolsInstallLifecycleHook(NSString *method, const char *arguments, NSInteger transition) {
    NSString *key = [NSString stringWithFormat:@"IESLiveAudienceViewController.%@", method];
    if ([DY778LiveToolsInstalledHooks containsObject:key]) return;
    Class cls = NSClassFromString(@"IESLiveAudienceViewController");
    SEL selector = NSSelectorFromString(method);
    if (!DY778LiveToolsValidSignature(cls, selector, "v", arguments)) return;
    BOOL confirmsExit=[method isEqualToString:@"didCloseRoom:closeType:"];
    BOOL willDisappear=[method isEqualToString:@"viewWillDisappear:"];
    BOOL didDisappear=[method isEqualToString:@"viewDidDisappear:"];
    __block IMP original = NULL;
    void (^perform)(id, id, BOOL, unsigned long long) = ^(id owner, id object, BOOL flag, unsigned long long type) {
        DY778LiveToolsState *state = DY778LiveToolsStateForOwner(owner, transition != 2);
        NSString *closingRoom=confirmsExit && NSThread.isMainThread ? DY778LiveAnalysisClosingRoom(owner,object) : nil;
        if (transition == 2) DY778LiveToolsMain(^{
            NSString *activeRoom=state.roomID ?: state.preservedIdentityRoomID;
            if (!closingRoom.length || !activeRoom.length || [closingRoom isEqualToString:activeRoom])
                [state closeRoomKeepingIdentity];
        });
        if (willDisappear) DY778LiveRoomRouteOwnerWillDisappear(owner);
        if (!strcmp(arguments, "B")) ((void (*)(id, SEL, BOOL))original)(owner, selector, flag);
        else if (!strcmp(arguments, "@Q")) ((void (*)(id, SEL, id, unsigned long long))original)(owner, selector, object, type);
        else if (!strcmp(arguments, "@")) ((void (*)(id, SEL, id))original)(owner, selector, object);
        else ((void (*)(id, SEL))original)(owner, selector);
        DY778LiveToolsMain(^{
            DY778LiveToolsState *current = DY778LiveToolsStateForOwner(owner, transition != 2);
            if (confirmsExit) DY778LiveAnalysisDidCloseRoom(owner,closingRoom ?: DY778LiveAnalysisClosingRoom(owner,object));
            if (transition == 1 || transition == 3) DY778LiveRoomRouteOwnerDidAppear(owner);
            if (transition == 3) [current enterRoom:object];
            else if (transition == 1) [current activate];
            else if (transition == 4) [current refreshAfterLayout];
            else if (transition == 5) {
                [current temporarilyDisappear];
                if (didDisappear) DY778LiveRoomRouteOwnerDidDisappear(owner);
            }
        });
    };
    IMP replacement;
    if (!strcmp(arguments, "B")) replacement = imp_implementationWithBlock(^(id owner, BOOL flag) { perform(owner, nil, flag, 0); });
    else if (!strcmp(arguments, "@Q")) replacement = imp_implementationWithBlock(^(id owner, id object, unsigned long long type) { perform(owner, object, NO, type); });
    else if (!strcmp(arguments, "@")) replacement = imp_implementationWithBlock(^(id owner, id object) { perform(owner, object, NO, 0); });
    else replacement = imp_implementationWithBlock(^(id owner) { perform(owner, nil, NO, 0); });
    if (DY778Hook(cls, selector, replacement, &original)) [DY778LiveToolsInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DY778LiveToolsInstallMethod(NSString *className, NSString *selectorName,
                                        const char *result, const char *arguments,
                                        IMP replacement, IMP *original) {
    NSString *key = [NSString stringWithFormat:@"%@.%@", className, selectorName];
    if (!replacement || !original || *original || [DY778LiveToolsInstalledHooks containsObject:key]) return;
    Class cls = NSClassFromString(className);
    SEL selector = NSSelectorFromString(selectorName);
    if (!DY778LiveToolsValidSignature(cls, selector, result, arguments)) return;
    BOOL installed = DY778Hook(cls, selector, replacement, original);
    if (installed) [DY778LiveToolsInstalledHooks addObject:key];
    DY778RecordHook([@"直播间工具 / " stringByAppendingString:key], installed);
}

static void DY778LiveToolsInstallGuestEntryHooks(void) {
    DY778LiveToolsInstallMethod(@"LiveEnterRoomRequestModel", @"isLogin", "Bc", "",
        (IMP)DY778LiveToolsRequestIsLogin, &DY778LiveToolsOriginalRequestIsLogin);
    DY778LiveToolsInstallMethod(@"LiveEnterRoomRequestModel", @"buildRequestParams", "@", "",
        (IMP)DY778LiveToolsBuildRequestParams, &DY778LiveToolsOriginalBuildRequestParams);
    DY778LiveToolsInstallMethod(@"LiveEnterRoomRequestModel", @"buildPreloadRequestParams", "@", "",
        (IMP)DY778LiveToolsBuildPreloadRequestParams, &DY778LiveToolsOriginalBuildPreloadRequestParams);

    DY778LiveToolsInstallMethod(@"HTSLiveRoomAPI", @"enterRoomWithLogin:roomModel:sourcePage:finish:", "v", "B@@@",
        (IMP)DY778LiveToolsHTSEnterWithLogin, &DY778LiveToolsOriginalHTSEnterWithLogin);
    DY778LiveToolsInstallMethod(@"HTSLiveRoomAPI", @"enterRoomWithRequestModel:finish:", "v", "@@",
        (IMP)DY778LiveToolsHTSEnterWithRequest, &DY778LiveToolsOriginalHTSEnterWithRequest);
    DY778LiveToolsInstallMethod(@"HTSLiveRoomAPI", @"enterRoomPreloadWithRequestModel:finish:", "v", "@@",
        (IMP)DY778LiveToolsHTSEnterPreload, &DY778LiveToolsOriginalHTSEnterPreload);

    DY778LiveToolsInstallMethod(@"IESLiveRoomService", @"enterRoomWithRequestModel:finish:", "v", "@@",
        (IMP)DY778LiveToolsIESLiveEnter, &DY778LiveToolsOriginalIESLiveEnter);
    DY778LiveToolsInstallMethod(@"IESLiveRoomService", @"enterRoomPreloadWithRequestModel:finish:", "v", "@@",
        (IMP)DY778LiveToolsIESLiveEnterPreload, &DY778LiveToolsOriginalIESLiveEnterPreload);
    DY778LiveToolsInstallMethod(@"IESLiveRoomService", @"_enterRoomWithRequestModel:preload:finish:", "v", "@B@",
        (IMP)DY778LiveToolsIESLiveEnterPrivate, &DY778LiveToolsOriginalIESLiveEnterPrivate);
}

static void DY778LiveToolsInstallAuthenticatedActionHooks(void) {
    DY778InstallLiveLikeIdentityGuards();
    DY778LiveToolsInstallMethod(@"HTSLiveCommentFragment", @"sendComment:commentContext:completion:", "v", "@@@",
        (IMP)DY778LiveToolsSendComment, &DY778LiveToolsOriginalSendComment);
    DY778LiveToolsInstallMethod(@"HTSLiveCommentFragment", @"sendBarrage:commentContext:completion:", "v", "@@@",
        (IMP)DY778LiveToolsSendBarrage, &DY778LiveToolsOriginalSendBarrage);
    DY778LiveToolsInstallMethod(@"HTSLiveCommentFragment", @"sendBarrage:trackParams:completion:", "v", "@@@",
        (IMP)DY778LiveToolsSendBarrageTrack, &DY778LiveToolsOriginalSendBarrageTrack);
    DY778LiveToolsInstallMethod(@"HTSLiveCommentFragment", @"sendComment:enterSource:requestSource:trackParams:completion:", "v", "@q@@@",
        (IMP)DY778LiveToolsSendCommentWithTrack, &DY778LiveToolsOriginalSendCommentWithTrack);
    DY778LiveToolsInstallMethod(@"HTSLiveCommentStore", @"sendCommentWithCommentContext:completion:", "v", "@@",
        (IMP)DY778LiveToolsSendCommentWithContext, &DY778LiveToolsOriginalSendCommentWithContext);
    DY778LiveToolsInstallMethod(@"HTSLiveCommentStore", @"sendBarrageWithCommentContext:completion:", "v", "@@",
        (IMP)DY778LiveToolsSendBarrageWithContext, &DY778LiveToolsOriginalSendBarrageWithContext);

    DY778LiveToolsInstallMethod(@"AWELiveModuleService", @"sendGiftWithParams:diamondCount:completion:", "v", "@q@",
        (IMP)DY778LiveToolsModuleSendGift, &DY778LiveToolsOriginalModuleSendGift);
    DY778LiveToolsInstallMethod(@"AWELiveModuleServiceCommonAdaperDefault", @"sendGiftWithParams:diamondCount:completion:", "v", "@q@",
        (IMP)DY778LiveToolsModuleAdapterSendGift, &DY778LiveToolsOriginalModuleAdapterSendGift);
    DY778LiveToolsInstallMethod(@"IESLiveGiveGiftFragment", @"sendGift:", "v", "@",
        (IMP)DY778LiveToolsGiftSend0, &DY778LiveToolsOriginalGiftSend0);
    DY778LiveToolsInstallMethod(@"IESLiveGiveGiftFragment", @"sendGift:count:", "v", "@Q",
        (IMP)DY778LiveToolsGiftSend1, &DY778LiveToolsOriginalGiftSend1);
    DY778LiveToolsInstallMethod(@"IESLiveGiveGiftFragment", @"sendGift:count:extraTrack:", "v", "@Q@",
        (IMP)DY778LiveToolsGiftSend2, &DY778LiveToolsOriginalGiftSend2);
    DY778LiveToolsInstallMethod(@"IESLiveGiveGiftFragment", @"sendGift:count:toUser:extraTrack:", "v", "@Q@@",
        (IMP)DY778LiveToolsGiftSend3, &DY778LiveToolsOriginalGiftSend3);
    DY778LiveToolsInstallMethod(@"IESLiveGiveGiftFragment", @"sendGift:count:toUser:params:extraTrack:successCallback:errorCallback:", "v", "@Q@@@@@",
        (IMP)DY778LiveToolsGiftSend4, &DY778LiveToolsOriginalGiftSend4);
    DY778LiveToolsInstallMethod(@"IESLiveGiveGiftStore", @"sendGift:count:toUser:params:extraTrack:successCallback:errorCallback:", "v", "@Q@@@@@",
        (IMP)DY778LiveToolsGiftStoreSend, &DY778LiveToolsOriginalGiftStoreSend);
    DY778LiveToolsInstallMethod(@"IESLiveGiveGiftStore", @"sendGift:config:count:sendType:sendScene:traceTool:extraParams:callback:", "v", "@@qqQ@@@",
        (IMP)DY778LiveToolsGiftStoreSendConfig, &DY778LiveToolsOriginalGiftStoreSendConfig);

    DY778LiveToolsInstallMethod(@"AWELiveLoginServiceImpl", @"loginWithUserInfo:", "v", "@",
        (IMP)DY778LiveToolsLiveLogin0, &DY778LiveToolsOriginalLiveLogin0);
    DY778LiveToolsInstallMethod(@"AWELiveLoginServiceImpl", @"loginWithUserInfo:completion:", "v", "@@",
        (IMP)DY778LiveToolsLiveLogin1, &DY778LiveToolsOriginalLiveLogin1);
    DY778LiveToolsInstallMethod(@"AWELiveLoginServiceImpl", @"loginWithUserInfo:isFIFARoom:completion:", "v", "@B@",
        (IMP)DY778LiveToolsLiveLogin2, &DY778LiveToolsOriginalLiveLogin2);
    DY778LiveToolsInstallMethod(@"AWELiveLoginServiceImpl", @"loginWithUserInfo:themeId:loginDesc:completion:", "v", "@@@@",
        (IMP)DY778LiveToolsLiveLogin3, &DY778LiveToolsOriginalLiveLogin3);
    DY778LiveToolsInstallMethod(@"IESLiveUserServiceImpl", @"loginWithUserInfo:", "v", "@",
        (IMP)DY778LiveToolsUserLogin0, &DY778LiveToolsOriginalUserLogin0);
    DY778LiveToolsInstallMethod(@"IESLiveUserServiceImpl", @"loginWithUserInfo:completion:", "v", "@@",
        (IMP)DY778LiveToolsUserLogin1, &DY778LiveToolsOriginalUserLogin1);
    DY778LiveToolsInstallMethod(@"IESLiveUserServiceImpl", @"loginWithUserInfo:isFIFARoom:completion:", "v", "@B@",
        (IMP)DY778LiveToolsUserLogin2, &DY778LiveToolsOriginalUserLogin2);
    DY778LiveToolsInstallMethod(@"IESLiveUserServiceImpl", @"loginWithUserInfo:themeId:loginDesc:completion:", "v", "@@@@",
        (IMP)DY778LiveToolsUserLogin3, &DY778LiveToolsOriginalUserLogin3);
}

void DY778LiveToolsIdentityDidEnter(UIViewController *owner, BOOL guest) {
    DY778LiveToolsState *state=objc_getAssociatedObject(owner,&DY778LiveToolsStateKey);
    state.guestNoticeRoomID=guest ? state.roomID : nil;
}

static void DY778LiveToolsPreferencesChanged(NSNotification *notification) {
    NSString *key = notification.userInfo[@"key"];
    if ([key hasPrefix:@"liveAnalysis."] || [key hasPrefix:@"livePK."]) {
        for (DY778LiveToolsState *state in DY778LiveToolsStates.allObjects) DY778LiveAnalysisRefresh(state.owner,state.active ? state.roomID : nil);
    } else if (!key.length || [key hasPrefix:@"liveTools."]) {
        for (DY778LiveToolsState *state in DY778LiveToolsStates.allObjects) [state refresh];
    }
}

BOOL DY778LiveToolsCanCloseRoom(UIViewController *owner) {
    return [DY778LiveToolsInstalledHooks containsObject:@"IESLiveAudienceViewController.didCloseRoom:closeType:"] &&
        DY778LiveToolsCanCall(owner,NSSelectorFromString(@"closeButtonAction"),"v","");
}
BOOL DY778LiveToolsCanJumpToRoom(UIViewController *owner) {
    return [DY778LiveRoomRoute canStartFrom:owner];
}
DY778LiveRoomRoute *DY778LiveToolsJumpToRoom(UIViewController *owner, NSDictionary *target) {
    return [DY778LiveRoomRoute startFrom:owner target:target];
}
BOOL DY778LiveToolsOwnerIsCurrent(UIViewController *owner, NSString *roomID) {
    DY778LiveToolsState *state=objc_getAssociatedObject(owner,&DY778LiveToolsStateKey);
    UIView *view=owner.viewIfLoaded; UIWindow *window=view.window;
    if (!state.active || !roomID.length || ![state.roomID isEqualToString:roomID] ||
        ![roomID isEqualToString:DY778LiveContextRoomID(owner)] || !window || window.hidden ||
        CGRectIsEmpty(view.bounds) || owner.isBeingDismissed || owner.isMovingFromParentViewController ||
        UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return NO;
    for (UIView *v=view;v;v=v.superview) if (v.hidden || v.alpha<.05) return NO;
    CGRect visible=CGRectIntersection([view convertRect:view.bounds toView:window],window.bounds);
    return !CGRectIsNull(visible) && visible.size.width>=MIN(window.bounds.size.width,view.bounds.size.width)*.85 &&
        visible.size.height>=MIN(window.bounds.size.height,view.bounds.size.height)*.65;
}
BOOL DY778LiveToolsHasOpenRoom(void) {
    if (!NSThread.isMainThread) return atomic_load(&DY778LiveToolsRoomOpen);
    BOOL open=NO;
    for (DY778LiveToolsState *state in DY778LiveToolsStates.allObjects) {
        if (state.active && state.owner && state.roomID.length && (DY778LiveToolsOwnerIsCurrent(state.owner,state.roomID) || DY778LiveIdentityHasRoom(state.roomID))) { open=YES; break; }
    }
    atomic_store(&DY778LiveToolsRoomOpen,open);
    return open;
}
BOOL DY778LiveToolsIsRoomVisible(NSString *roomID) {
    if (!NSThread.isMainThread || !roomID.length) return NO;
    for (DY778LiveToolsState *state in DY778LiveToolsStates.allObjects)
        if ([state.roomID isEqual:roomID] && DY778LiveToolsOwnerIsCurrent(state.owner,roomID)) return YES;
    return NO;
}

static void DY778LiveToolsPause(void) {
    for (DY778LiveToolsState *state in DY778LiveToolsStates.allObjects) { [state stopSchedule]; DY778LiveIdentityPause(state.owner); }
}

void DY778InstallLiveToolsHooks(void) {
    static dispatch_once_t setupOnce;
    dispatch_once(&setupOnce, ^{
        DY778LiveToolsStates = [NSHashTable weakObjectsHashTable];
        DY778LiveToolsFragments = [NSHashTable weakObjectsHashTable];
        DY778LiveToolsInstalledHooks = [NSMutableSet set];
        [NSNotificationCenter.defaultCenter addObserverForName:DY778PreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *notification) {
            DY778LiveToolsPreferencesChanged(notification);
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *notification) {
            DY778LiveToolsPause();
        }];
    });
    DY778InstallLiveGuestHooks();
    DY778LiveToolsInstallGuestEntryHooks();
    DY778LiveToolsInstallAuthenticatedActionHooks();

    DY778LiveToolsInstallMethod(@"IESLiveAudienceRoomExitProcess", @"fullScreenPopEnd", "v", "",
        (IMP)DY778LiveToolsGestureExit, &DY778LiveToolsOriginalGestureExit);
    DY778LiveToolsInstallMethod(@"IESLiveAudienceRoomExitProcess", @"processExitRoomWithContext:", "Bc", "@",
        (IMP)DY778LiveToolsExitRoom, &DY778LiveToolsOriginalExitRoom);
    DY778LiveToolsInstallLifecycleHook(@"viewDidAppear:", "B", 1);
    DY778LiveToolsInstallLifecycleHook(@"didEnterRoom:", "@", 3);
    DY778LiveToolsInstallLifecycleHook(@"roomDidBecomeActive:", "@", 1);
    DY778LiveToolsInstallLifecycleHook(@"roomWillEnterForeground:", "@", 1);
    DY778LiveToolsInstallLifecycleHook(@"viewDidLayoutSubviews", "", 4);
    DY778LiveToolsInstallLifecycleHook(@"viewWillDisappear:", "B", 5);
    DY778LiveToolsInstallLifecycleHook(@"viewDidDisappear:", "B", 5);

    DY778LiveToolsInstallLifecycleHook(@"roomWillResignActive:", "@", 5);
    DY778LiveToolsInstallLifecycleHook(@"roomDidEnterBackground:", "@", 5);

    DY778LiveToolsInstallLifecycleHook(@"onStartLeaveRoomAnimation", "", 5);
    DY778LiveToolsInstallLifecycleHook(@"didCloseRoom:closeType:", "@Q", 2);
    DY778LiveToolsInstallMethod(@"IESLiveAudienceViewController", @"closeButtonAction", "v", "",
        (IMP)DY778LiveToolsCloseButton, &DY778LiveToolsOriginalCloseButton);

    DY778LiveToolsInstallMethod(@"HTSLiveCommentFragment", @"componentBindService", "v", "",
        (IMP)DY778LiveToolsFragmentBind, &DY778LiveToolsOriginalFragmentBind);
    DY778LiveToolsInstallMethod(@"HTSLiveCommentFragment", @"setRoom:componentContext:trackContext:", "v", "@@@",
        (IMP)DY778LiveToolsFragmentRoom, &DY778LiveToolsOriginalFragmentRoom);
}
