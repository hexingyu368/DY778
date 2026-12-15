// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveInfo.h"
#import "DY778LiveAppearance.h"
#import "DY778LivePreviewModel.h"
#import "DY778LivePreviewSession.h"
#import "DY778LiveIdentity.h"
#import "DY778LiveGuest.h"
#import <QuartzCore/QuartzCore.h>
#import <errno.h>
#import <limits.h>
#import <stdlib.h>
#import <string.h>
static char DY778PreviewMountedBadgeKey, DY778PreviewHostStateKey;
static DY778PreviewMountRegistry *DY778PreviewMounts;
typedef NS_ENUM(NSInteger, DY778PreviewDisplayMode) { DY778PreviewDisplayModeDisabled, DY778PreviewDisplayModeFormatted, DY778PreviewDisplayModePrecise };
@interface DY778PreviewFormatter : NSObject
+ (NSString *)formatViewerCount:(long long)count;
+ (NSString *)preciseViewerCount:(long long)count;
@end
@implementation DY778PreviewFormatter

+ (NSString *)formatViewerCount:(long long)count {
    char text[40]; DY778LiveViewerCountLabel(text,sizeof(text),count,true);
    return [NSString stringWithUTF8String:text];
}

+ (NSString *)preciseViewerCount:(long long)count {
    char text[40]; DY778LiveViewerCountLabel(text,sizeof(text),count,false);
    return [NSString stringWithUTF8String:text];
}

@end

@interface DY778PreviewPassThroughContainer : UIView
@property(nonatomic) BOOL passesBackgroundTouches;
@end
@implementation DY778PreviewPassThroughContainer
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *target=[super hitTest:point withEvent:event];
    return target==self && self.passesBackgroundTouches ? nil : target;
}
@end

static NSArray<Class> *DY778PreviewCardClasses;
static UIView *DY778PreviewRootView(id owner) {
    if ([owner isKindOfClass:UIViewController.class]) return [owner viewIfLoaded];
    if ([owner isKindOfClass:UITableViewCell.class]) return [owner contentView];
    if ([owner isKindOfClass:UICollectionViewCell.class]) return [owner contentView];
    return [owner isKindOfClass:UIView.class] ? owner : nil;
}
static UIViewController *DY778PreviewOwningController(id owner) {
    if ([owner isKindOfClass:UIViewController.class]) return owner;
    for (UIResponder *responder = DY778PreviewRootView(owner); responder; responder = responder.nextResponder)
        if ([responder isKindOfClass:UIViewController.class]) return (UIViewController *)responder;
    return nil;
}
static BOOL DY778PreviewIsCardView(UIView *view) {
    for (Class cls in DY778PreviewCardClasses) if ([view isKindOfClass:cls]) return YES;
    return NO;
}

@interface UIView (DY778PreviewHost) <DY778PreviewHostNode>
@end
@implementation UIView (DY778PreviewHost)
- (id<DY778PreviewHostNode>)dy778_previewParent { return self.superview; }
- (id<DY778PreviewHostNode>)dy778_previewContent {
    if ([self isKindOfClass:UITableViewCell.class]) return ((UITableViewCell *)self).contentView;
    if ([self isKindOfClass:UICollectionViewCell.class]) return ((UICollectionViewCell *)self).contentView;
    return self;
}
- (BOOL)dy778_previewIsCard { return DY778PreviewIsCardView(self); }
- (BOOL)dy778_previewIsCell { return [self isKindOfClass:UITableViewCell.class] || [self isKindOfClass:UICollectionViewCell.class]; }
- (BOOL)dy778_previewIsScroll { return [self isKindOfClass:UIScrollView.class]; }
- (BOOL)dy778_previewIsVisible { return !self.hidden && self.alpha > .01; }
- (id)dy778_previewMount { return objc_getAssociatedObject(self, &DY778PreviewHostStateKey); }
- (void)dy778_setPreviewMount:(id)mount { objc_setAssociatedObject(self, &DY778PreviewHostStateKey, mount, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
@end

static BOOL DY778PreviewSourceVisibleInHost(id owner, UIView *host) {
    UIView *view = DY778PreviewRootView(owner);
    return DY778PreviewCanonicalHost(view) == host && DY778PreviewNodeVisibleInHost(view, host);
}

static DY778PreviewDisplayMode DY778PreviewCurrentDisplayMode(void) {
    return !DY778Bool(@"liveInfo.viewers") ? DY778PreviewDisplayModeDisabled : [DY778String(@"liveInfo.countFormat") isEqual:@"exact"] ? DY778PreviewDisplayModePrecise : DY778PreviewDisplayModeFormatted;
}

#pragma mark - 预览徽章生命周期

static UIViewController *DY778PreviewPreviewControllerForView(UIView *view) {
    Class previewClass = NSClassFromString(@"AWELiveNewPreStreamViewController");
    if (!previewClass) {
        return nil;
    }
    for (UIResponder *responder = view; responder; responder = responder.nextResponder) {
        if (![responder isKindOfClass:[UIViewController class]]) {
            continue;
        }
        for (UIViewController *controller = (UIViewController *)responder;
             controller; controller = controller.parentViewController) {
            if ([controller isKindOfClass:previewClass]) {
                return controller;
            }
        }
    }
    return nil;
}

static UIView *DY778PreviewFindStatusLabel(UIView *root, NSUInteger depth) {
    if (!root || depth > 20 || root.hidden || root.alpha <= .01) {
        return nil;
    }
    Class labelClass = NSClassFromString(@"AWELiveFeedStatusLabel");
    if (labelClass && [root isKindOfClass:labelClass]) {
        return root;
    }
    for (UIView *subview in root.subviews) {
        UIView *label = DY778PreviewFindStatusLabel(subview, depth + 1);
        if (label) {
            return label;
        }
    }
    return nil;
}

static BOOL DY778PreviewUsableRect(CGRect rect) {
    return !CGRectIsNull(rect) && !CGRectIsInfinite(rect) && !CGRectIsEmpty(rect) &&
           isfinite(rect.origin.x) && isfinite(rect.origin.y) &&
           isfinite(rect.size.width) && isfinite(rect.size.height);
}

static CGRect DY778PreviewSeparateFrame(CGRect frame,CGRect obstacle,CGRect available) {
    CGRect candidates[]={CGRectMake(frame.origin.x,CGRectGetMaxY(obstacle)+6,frame.size.width,frame.size.height),
        CGRectMake(frame.origin.x,CGRectGetMinY(obstacle)-frame.size.height-6,frame.size.width,frame.size.height),
        CGRectMake(CGRectGetMinX(obstacle)-frame.size.width-6,frame.origin.y,frame.size.width,frame.size.height),
        CGRectMake(CGRectGetMaxX(obstacle)+6,frame.origin.y,frame.size.width,frame.size.height)};
    CGRect best=CGRectZero; double distance=INFINITY;
    for (NSUInteger i=0;i<sizeof(candidates)/sizeof(candidates[0]);i++) {
        CGRect candidate=candidates[i];
        if (!DY778PreviewUsableRect(candidate) || !CGRectContainsRect(available,candidate) ||
            CGRectIntersectsRect(CGRectInset(obstacle,-3,-3),candidate)) continue;
        double dx=candidate.origin.x-frame.origin.x,dy=candidate.origin.y-frame.origin.y;
        if (dx*dx+dy*dy<distance) { best=candidate; distance=dx*dx+dy*dy; }
    }
    return best;
}

static CGRect DY778PreviewCompactBounds(UIView *root) {
    CGRect bounds=UIEdgeInsetsInsetRect(root.bounds,root.safeAreaInsets);
    id owner=DY778PreviewIsCardView(root.superview) ? root.superview : root;
    id avatar=nil;

    if ([owner isKindOfClass:NSClassFromString(@"AWESkylightLiveCell")])
        avatar=DY778PreviewValueForKey(DY778PreviewValueForKey(owner,@"entranceView"),@"topImageView");
    else if ([owner isKindOfClass:NSClassFromString(@"AWEFeedLiveTabHistoryCollectionViewCell")])
        avatar=DY778PreviewValueForKey(owner,@"icon");
    if ([avatar isKindOfClass:UIView.class] && [avatar isDescendantOfView:root]) {
        CGRect frame=CGRectIntersection(bounds,[avatar convertRect:[avatar bounds] toView:root]);
        if (DY778PreviewUsableRect(frame) && DY778LivePreviewCompactHost(frame.size.width,frame.size.height)) return frame;
    }
    return DY778LivePreviewCompactHost(bounds.size.width,bounds.size.height) ? bounds : CGRectNull;
}

// 滑动转场的回调可能早于手势最终结果。
// 结合裁剪区域和容器控制器状态确认卡片是否真正离开。
static BOOL DY778PreviewPreviewIsMostlyVisible(id owner, UIView *root) {
    UIViewController *controller = DY778PreviewOwningController(owner);
    UIWindow *window = root.window;
    if (!window) {
        return NO;
    }
    for (UIViewController *child = controller; child; child = child.parentViewController) {
        UIViewController *parent = child.parentViewController;
        if ([parent isKindOfClass:UINavigationController.class] &&
            ((UINavigationController *)parent).visibleViewController != child) {
            return NO;
        }
        if ([parent isKindOfClass:UITabBarController.class] &&
            ((UITabBarController *)parent).selectedViewController != child) {
            return NO;
        }
        UIViewController *presented = child.presentedViewController;
        if (presented.viewIfLoaded.window && !presented.isBeingDismissed) {
            return NO;
        }
    }
    CGRect frame = [root convertRect:root.bounds toView:window];
    if (!DY778PreviewUsableRect(frame)) {
        return NO;
    }
    CGRect visible = CGRectIntersection(frame, window.bounds);
    for (UIView *view = root; view; view = view.superview) {
        if (view.hidden || view.alpha <= 0.01) {
            return NO;
        }
        if (view.clipsToBounds) {
            CGRect clip = [view convertRect:view.bounds toView:window];
            if (!DY778PreviewUsableRect(clip)) {
                return NO;
            }
            visible = CGRectIntersection(visible, clip);
        }
    }
    return DY778PreviewUsableRect(visible) &&
        visible.size.width >= frame.size.width * 0.5 &&
        visible.size.height >= frame.size.height * 0.5;
}

static BOOL DY778PreviewPlacementAnimating(UIView *root) {
    for (UIView *view = root; view && ![view isKindOfClass:UIWindow.class]; view = view.superview) {
        CALayer *presentation = view.layer.presentationLayer;
        if (!presentation) continue;
        CGRect shown = presentation.frame, target = view.layer.frame;
        if (!DY778LivePreviewGeometrySettled(shown.origin.x - target.origin.x, shown.origin.y - target.origin.y,
                                             shown.size.width - target.size.width, shown.size.height - target.size.height)) return YES;
    }
    return NO;
}

static BOOL DY778PreviewScrollIsMoving(UIScrollView *scrollView) {
    return scrollView.tracking || scrollView.dragging || scrollView.decelerating;
}

static UIScrollView *DY778PreviewPreviewScrollView(UIView *root) {
    UIScrollView *nearest = nil;
    for (UIView *view = root.superview; view; view = view.superview) {
        if ([view isKindOfClass:UIScrollView.class]) {
            UIScrollView *scrollView = (UIScrollView *)view;
            if (DY778PreviewScrollIsMoving(scrollView)) {
                return scrollView;
            }
            if (!nearest) nearest = scrollView;
        }
    }
    return nearest;
}

@interface DY778PreviewPreviewState : NSObject <DY778PreviewMount, UIGestureRecognizerDelegate>
@property (nonatomic, weak) id controller;
@property (nonatomic, weak) UIView *hostView;
@property (nonatomic, strong) NSHashTable *sourceOwners;
@property (nonatomic, strong) DY778PreviewRoomSession *session;
@property (nonatomic) BOOL retired;
@property (nonatomic, weak) UIView *statusLabel;
@property (nonatomic, strong) DY778LiveCapsule *badge;
@property(nonatomic, strong) DY778LiveCapsule *durationBadge;
@property(nonatomic) double stableAt;
@property(nonatomic) UIEdgeInsets stableInsets;
@property(nonatomic) CGRect stableRect;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, strong) NSTimer *visibilityTimer;
@property (nonatomic, strong) NSTimer *layoutRetryTimer;
@property (nonatomic, weak) UIScrollView *disappearingScrollView;
@property (nonatomic, assign) BOOL disappearancePending;
@property (nonatomic, assign) BOOL transitionInProgress;
@property (nonatomic, assign) NSUInteger disappearanceGeneration;
@property (nonatomic, assign) NSUInteger settledVisibilityPasses;
@property (nonatomic, assign) NSUInteger layoutRetriesRemaining;
@property (nonatomic, assign) CGRect lastVisibilityRect;
@property (nonatomic, strong) UIView *badgeContainer;
@property (nonatomic, strong) UIView *identityChoiceControl;
@property (nonatomic, strong) UITapGestureRecognizer *overlayToggle;
@property (nonatomic) BOOL overlaysCollapsed;
@property (nonatomic, strong) NSNumber *cardGuestChoice;
@property (nonatomic, copy) NSString *cardGuestChoiceRoomID;
@property (nonatomic, strong) UIButton *guestIdentityButton;
@property (nonatomic, strong) UIButton *accountIdentityButton;
@property (nonatomic, strong) UIPanGestureRecognizer *badgePan;
@property (nonatomic, strong) UILongPressGestureRecognizer *badgeHold;
@property (nonatomic, strong) UIPanGestureRecognizer *identityPan;
@property (nonatomic, strong) UILongPressGestureRecognizer *identityHold;
@property (nonatomic, assign) CGPoint identityDragOrigin;
@property (nonatomic, assign) CGSize identityDragBounds;
@property (nonatomic, assign) BOOL identityDragging;
@property (nonatomic, assign) CGPoint badgeDragOrigin;
@property (nonatomic, assign) CGSize badgeDragBounds;
@property (nonatomic, assign) BOOL badgeDragging;
@property (nonatomic, strong) id defaultsObserver;
@property (nonatomic, strong) id backgroundObserver;
@property (nonatomic, strong) id foregroundObserver;
@property (nonatomic, strong) id roomAPI;
@property (nonatomic, strong) NSTimer *requestTimeoutTimer;
@property (nonatomic, assign) BOOL active;
@property (nonatomic, assign) BOOL refreshScheduled;
- (instancetype)initWithController:(id)controller host:(UIView *)host;
- (void)scheduleRefresh;
- (void)refresh;
- (void)activate;
- (void)beginDisappearance;
- (void)deactivate;
- (void)clearContent;
- (void)resetViewerCount;
- (void)hideBadges;
- (void)updateBadgeInteraction;
- (void)updateIdentityChoiceSelection:(BOOL)guest;
@end

static DY778PreviewPreviewState *DY778PreviewStateForController(id controller, BOOL create);

@implementation DY778PreviewPreviewState

- (instancetype)initWithController:(id)controller host:(UIView *)host {
    self = [super init];
    if (self) {
        _controller = controller;
        _hostView = host;
        _sourceOwners = [NSHashTable weakObjectsHashTable];
        [_sourceOwners addObject:controller];
        _session = [DY778PreviewRoomSession new];
        _layoutRetriesRemaining = 45;
        __weak DY778PreviewPreviewState *weakSelf = self;
        _defaultsObserver = [[NSNotificationCenter defaultCenter]
            addObserverForName:DY778PreferencesChangedNotification
                        object:nil
                         queue:nil
                    usingBlock:^(__unused NSNotification *notification) {
                        dispatch_async(dispatch_get_main_queue(), ^{
                            [weakSelf updateBadgeInteraction];
                            [weakSelf scheduleRefresh];
                        });
                    }];
        _backgroundObserver = [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationWillResignActiveNotification
                        object:nil
                         queue:nil
                    usingBlock:^(__unused NSNotification *notification) {
                        dispatch_async(dispatch_get_main_queue(), ^{
                            [weakSelf pauseForApplicationState];
                        });
                    }];
        _foregroundObserver = [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationDidBecomeActiveNotification
                        object:nil
                         queue:nil
                    usingBlock:^(__unused NSNotification *notification) {
                        dispatch_async(dispatch_get_main_queue(), ^{
                            [weakSelf resumeForApplicationState];
                        });
                    }];
    }
    return self;
}

- (void)dealloc {
    [_timer invalidate];
    [_visibilityTimer invalidate];
    [_layoutRetryTimer invalidate];
    [_requestTimeoutTimer invalidate];
    if (_defaultsObserver) {
        [[NSNotificationCenter defaultCenter] removeObserver:_defaultsObserver];
    }
    if (_backgroundObserver) {
        [[NSNotificationCenter defaultCenter] removeObserver:_backgroundObserver];
    }
    if (_foregroundObserver) {
        [[NSNotificationCenter defaultCenter] removeObserver:_foregroundObserver];
    }
    [_badge removeFromSuperview]; [_durationBadge removeFromSuperview];
    [_badgeHold.view removeGestureRecognizer:_badgeHold];
    [_identityHold.view removeGestureRecognizer:_identityHold];
    [_overlayToggle.view removeGestureRecognizer:_overlayToggle];
    [_identityChoiceControl removeFromSuperview];
    [_badgeContainer removeFromSuperview];
}

- (void)stopLayoutRetry {
    [self.layoutRetryTimer invalidate];
    self.layoutRetryTimer = nil;
}

- (id<DY778PreviewHostNode>)previewHost { return self.hostView; }

- (void)retirePreviewMount {
    self.retired = YES;
    [self deactivate];
}

- (void)hideBadges {
    self.badgeContainer.hidden = YES;
    self.identityChoiceControl.hidden = YES;
    self.badge.hidden = YES;
    self.durationBadge.hidden = YES;
}

- (void)removeBadge {
    [self stopLayoutRetry];
    if (objc_getAssociatedObject(self.hostView, &DY778PreviewMountedBadgeKey) == self.badgeContainer)
        objc_setAssociatedObject(self.hostView, &DY778PreviewMountedBadgeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self.badge removeFromSuperview];
    self.badge = nil; [self.durationBadge removeFromSuperview]; self.durationBadge = nil;
    [self.identityChoiceControl removeFromSuperview]; self.identityChoiceControl=nil;
    self.guestIdentityButton=nil; self.accountIdentityButton=nil;
    [self.badgeHold.view removeGestureRecognizer:self.badgeHold]; self.badgeHold=nil;
    [self.identityHold.view removeGestureRecognizer:self.identityHold]; self.identityHold=nil; self.identityPan=nil;
    [self.badgeContainer removeFromSuperview]; self.badgeContainer = nil; self.badgePan = nil;
    self.badgeDragging = NO; self.identityDragging=NO;
}

- (void)stopTimer {
    [self.timer invalidate];
    self.timer = nil;
}

- (void)cancelDisappearance {
    [self.visibilityTimer invalidate];
    self.visibilityTimer = nil;
    self.disappearancePending = NO;
    self.transitionInProgress = NO;
    self.disappearingScrollView = nil;
    self.settledVisibilityPasses = 0;
    self.disappearanceGeneration += 1;
}

- (void)activate {
    if (self.retired) return;
    [self cancelDisappearance];
    self.active = YES;
    [self scheduleRefresh];
}

- (void)checkVisibilityAfterTransition {
    if (!self.active || !self.disappearancePending) {
        return;
    }
    UIView *root = self.hostView;
    UIScrollView *scrollView = DY778PreviewPreviewScrollView(root);
    if (self.transitionInProgress || DY778PreviewScrollIsMoving(scrollView) ||
        DY778PreviewScrollIsMoving(self.disappearingScrollView)) {
        self.settledVisibilityPasses = 0;
        return;
    }
    CGRect frame = root.window ? [root convertRect:root.bounds toView:root.window] : CGRectNull;
    self.settledVisibilityPasses = CGRectEqualToRect(frame, self.lastVisibilityRect)
        ? self.settledVisibilityPasses + 1 : 1;
    self.lastVisibilityRect = frame;
    // 等待两个稳定布局周期，给取消的拖动或转场留出回调时间。
    if (self.settledVisibilityPasses < 2) {
        return;
    }
    if (DY778PreviewPreviewIsMostlyVisible(self.controller, self.hostView)) {
        [self cancelDisappearance];
        [self scheduleRefresh];
    } else {
        [self deactivate];
    }
}

- (void)beginDisappearance {
    if (!self.active) {
        return;
    }
    if (!self.disappearancePending) {
        self.disappearancePending = YES;
        self.disappearanceGeneration += 1;
        self.settledVisibilityPasses = 0;
        self.lastVisibilityRect = CGRectNull;
    }
    self.disappearingScrollView = DY778PreviewPreviewScrollView(self.hostView)
        ?: self.disappearingScrollView;
    if ([UIApplication sharedApplication].applicationState != UIApplicationStateActive) {
        return;
    }
    __weak DY778PreviewPreviewState *weakSelf = self;
    if (!self.visibilityTimer) {
        self.visibilityTimer = [NSTimer timerWithTimeInterval:0.05 repeats:YES block:^(NSTimer *timer) {
            DY778PreviewPreviewState *state = weakSelf;
            if (!state) {
                [timer invalidate];
                return;
            }
            [state checkVisibilityAfterTransition];
        }];
        [[NSRunLoop mainRunLoop] addTimer:self.visibilityTimer forMode:NSRunLoopCommonModes];
    }
    id<UIViewControllerTransitionCoordinator> coordinator = DY778PreviewOwningController(self.controller).transitionCoordinator;
    if (coordinator.isAnimated && !self.transitionInProgress) {
        self.transitionInProgress = YES;
        NSUInteger generation = self.disappearanceGeneration;
        BOOL registered = [coordinator animateAlongsideTransition:nil
            completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
                DY778PreviewPreviewState *state = weakSelf;
                if (!state.active || state.disappearanceGeneration != generation) return;
                state.transitionInProgress = NO;
                if (context.isCancelled) {
                    [state cancelDisappearance];
                    [state scheduleRefresh];
                } else {
                    [state checkVisibilityAfterTransition];
                }
            }];
        if (!registered) self.transitionInProgress = NO;
    }
}

- (void)deactivate {
    self.active = NO;
    [self cancelDisappearance];
    [self stopTimer];
    [self clearContent];
}

- (void)resetViewerCount {
    [self.requestTimeoutTimer invalidate];
    self.requestTimeoutTimer = nil;
    [self.session invalidateRequest];
    [self.session bindRoomID:nil];
    self.roomAPI = nil;
}

- (void)clearContent {
    self.cardGuestChoice=nil; self.cardGuestChoiceRoomID=nil;
    self.overlaysCollapsed=NO;
    [self resetViewerCount];
    self.stableAt = 0;
    [self removeBadge];
    self.statusLabel = nil;
    self.layoutRetriesRemaining = 45;
}

- (void)scheduleRefresh {
    if (!self.active || self.retired || self.refreshScheduled) {
        return;
    }
    self.refreshScheduled = YES;
    __weak DY778PreviewPreviewState *weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        DY778PreviewPreviewState *state = weakSelf;

        @try { if (state.active) [state refresh]; }
        @finally { state.refreshScheduled = NO; }
    });
}

- (void)startTimer {
    NSTimeInterval interval = 1;
    if (self.timer.isValid && fabs(self.timer.timeInterval - interval) < 0.01) {
        return;
    }
    [self stopTimer];
    __weak DY778PreviewPreviewState *weakSelf = self;
    self.timer = [NSTimer timerWithTimeInterval:interval repeats:YES block:^(NSTimer *timer) {
        DY778PreviewPreviewState *state = weakSelf;
        if (!state) {
            [timer invalidate];
            return;
        }
        [state scheduleRefresh];
    }];
    self.timer.tolerance = 0.25;
    [[NSRunLoop mainRunLoop] addTimer:self.timer forMode:NSRunLoopCommonModes];
}

- (void)pauseForApplicationState {
    [self stopTimer];
    [self.visibilityTimer invalidate];
    self.visibilityTimer = nil;
    self.transitionInProgress = NO;
    self.disappearanceGeneration += 1;
    [self.requestTimeoutTimer invalidate];
    self.requestTimeoutTimer = nil;
    [self.session invalidateRequest];
    self.roomAPI = nil;
    self.stableAt = 0;
    [self removeBadge];
}

- (void)resumeForApplicationState {
    if (self.active && !self.retired) {
        if (self.disappearancePending) [self beginDisappearance];
        [self scheduleRefresh];
    }
}

- (void)requestViewerCountForRoomID:(NSString *)roomID {
    if (!self.active || self.retired || self.session.requestInFlight || !roomID.length) return;
    NSNumber *roomNumber = DY778PreviewOnlineCount(roomID);
    Class apiClass = NSClassFromString(@"HTSLiveRoomAPI");
    if (roomNumber.longLongValue <= 0 || !DY778LiveRoomAPIAvailable(apiClass)) return;
    NSUInteger generation = [self.session beginRequestAt:CACurrentMediaTime()
                                               interval:DY778LiveRefreshInterval(DY778Number(@"liveInfo.refresh"))];
    if (!generation) return;
    id<DY778NativeRoomAPI> api = [(id<DY778NativeRoomAPI>)[apiClass alloc] initWithRoomID:roomNumber];
    if (!api) {
        [self.session finishRequest:generation roomID:roomID count:nil start:0 at:CACurrentMediaTime()];
        return;
    }
    self.roomAPI = api;
    __weak DY778PreviewPreviewState *weakSelf = self;
    self.requestTimeoutTimer = [NSTimer timerWithTimeInterval:6 repeats:NO block:^(__unused NSTimer *timer) {
        DY778PreviewPreviewState *state = weakSelf;
        if ([state.session finishRequest:generation roomID:roomID count:nil start:0 at:CACurrentMediaTime()]) {
            state.roomAPI = nil;
            state.requestTimeoutTimer = nil;
            [state scheduleRefresh];
        }
    }];
    [[NSRunLoop mainRunLoop] addTimer:self.requestTimeoutTimer forMode:NSRunLoopCommonModes];
    DY778RoomInfoCompletion completion = ^(id room, __unused id serverTime, id error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            DY778PreviewPreviewState *state = weakSelf;
            if (!state.active || state.retired || ![DY778PreviewMounts ownsMount:state] ||
                !state.session.requestInFlight || state.session.generation != generation ||
                ![state.session.roomID isEqualToString:roomID]) return;
            if (DY778PreviewVerificationFailure(error) || DY778PreviewVerificationFailure(room)) {
                [state.session suspendRequestsForVerificationAt:CACurrentMediaTime()];
                [state.requestTimeoutTimer invalidate]; state.requestTimeoutTimer=nil; state.roomAPI=nil;
                [state scheduleRefresh];
                return;
            }
            NSNumber *count = error ? nil : DY778PreviewNetworkViewerCount(room, roomID);
            double now = NSDate.date.timeIntervalSince1970;
            double start = error ? 0 : DY778PreviewNetworkRoomStart(room, roomID, now);
            if ([state.session finishRequest:generation roomID:roomID count:count start:start at:CACurrentMediaTime()]) {
                [state.requestTimeoutTimer invalidate];
                state.requestTimeoutTimer = nil;
                state.roomAPI = nil;
                [state scheduleRefresh];
            }
        });
    };
    [api fetchRoomInfoWithRoomID:roomNumber completion:completion];
}

- (void)retryInitialLayout {
    if (self.layoutRetryTimer || self.layoutRetriesRemaining == 0) {
        return;
    }
    __weak DY778PreviewPreviewState *weakSelf = self;
    // 初始位置缺失时短暂重试，后续由正常布局回调更新。
    self.layoutRetryTimer = [NSTimer timerWithTimeInterval:1.0 / 30.0 repeats:YES block:^(NSTimer *timer) {
        DY778PreviewPreviewState *state = weakSelf;
        if (!state) {
            [timer invalidate];
            return;
        }
        if (!state.active || !state.hostView.window ||
            [UIApplication sharedApplication].applicationState != UIApplicationStateActive ||
            state.layoutRetriesRemaining == 0) {
            [state stopLayoutRetry];
            return;
        }
        state.layoutRetriesRemaining -= 1;
        [state scheduleRefresh];
    }];
    [[NSRunLoop mainRunLoop] addTimer:self.layoutRetryTimer forMode:NSRunLoopCommonModes];
}

- (UIView *)ensureBadgeContainerInView:(UIView *)root {
    if (!self.badgeContainer) {
        self.badgeContainer = [DY778PreviewPassThroughContainer new];
        self.badgeContainer.backgroundColor = UIColor.clearColor;
        self.badgeContainer.userInteractionEnabled = YES;
        self.badgeContainer.hidden = YES;
        self.badgePan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragBadges:)];
        self.badgePan.maximumNumberOfTouches = 1;
        self.badgePan.cancelsTouchesInView = YES;
        self.badgePan.delegate = self;
        [self.badgeContainer addGestureRecognizer:self.badgePan];
        self.badgeHold = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(toggleBadgePin:)];
        self.badgeHold.minimumPressDuration = .38;
        self.badgeHold.allowableMovement = 10;
        self.badgeHold.cancelsTouchesInView = YES;
        self.badgeHold.delaysTouchesBegan = NO;
        self.badgeHold.delaysTouchesEnded = NO;
        self.badgeHold.delegate = self;
        [self updateBadgeInteraction];
    }

    UIView *arena=[self gestureArenaForRoot:root];
    if (self.badgeHold.view!=arena) {
        [self.badgeHold.view removeGestureRecognizer:self.badgeHold];
        [arena addGestureRecognizer:self.badgeHold];
    }
    [self prioritizeDrag:self.badgePan inRoot:root];
    return self.badgeContainer;
}
- (void)prioritizeDrag:(UIPanGestureRecognizer *)pan inRoot:(UIView *)root {
    for (UIView *parent=root;parent;parent=parent.superview)
        for (UIGestureRecognizer *gesture in parent.gestureRecognizers)
            if (gesture!=pan && [gesture isKindOfClass:UIPanGestureRecognizer.class] &&
                ((UIPanGestureRecognizer *)gesture).minimumNumberOfTouches==1)
                [gesture requireGestureRecognizerToFail:pan];
}
- (UIView *)gestureArenaForRoot:(UIView *)root {
    UIView *arena=root.superview && root.superview!=root.window ? root.superview : root;
    for (UIView *parent=root;parent && parent!=root.window;parent=parent.superview) {
        if ([parent isKindOfClass:UITableViewCell.class] || [parent isKindOfClass:UICollectionViewCell.class]) {
            arena=parent; break;
        }
        if ([parent isKindOfClass:UIScrollView.class]) break;
    }
    return arena;
}
- (void)ensureIdentityGestures {
    if (!self.identityChoiceControl) return;
    if (!self.identityPan) {
        self.identityPan=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragIdentity:)];
        self.identityPan.maximumNumberOfTouches=1; self.identityPan.cancelsTouchesInView=YES; self.identityPan.delegate=self;
        self.identityHold=[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(toggleIdentityPin:)];
        self.identityHold.minimumPressDuration=.38; self.identityHold.allowableMovement=10;
        self.identityHold.cancelsTouchesInView=YES; self.identityHold.delaysTouchesBegan=NO;
        self.identityHold.delaysTouchesEnded=NO; self.identityHold.delegate=self;
    }
    if (self.identityPan.view!=self.identityChoiceControl) [self.identityChoiceControl addGestureRecognizer:self.identityPan];
    UIView *arena=[self gestureArenaForRoot:self.hostView];
    if (self.identityHold.view!=arena) {
        [self.identityHold.view removeGestureRecognizer:self.identityHold]; [arena addGestureRecognizer:self.identityHold];
    }
    [self prioritizeDrag:self.identityPan inRoot:self.hostView];
    [self updateBadgeInteraction];
}

- (NSString *)badgePositionPrefix {
    UIView *root = self.hostView;
    UIInterfaceOrientation orientation = root.window.windowScene.interfaceOrientation;
    BOOL landscape = UIInterfaceOrientationIsLandscape(orientation);
    if (orientation == UIInterfaceOrientationUnknown) {
        CGRect bounds = root.window ? root.window.bounds : root.bounds;
        landscape = CGRectGetWidth(bounds) > CGRectGetHeight(bounds);
    }
    if (!CGRectIsNull(DY778PreviewCompactBounds(root)))
        return landscape ? @"liveInfo.avatarLandscape" : @"liveInfo.avatarPortrait";
    return landscape ? @"liveInfo.cardLandscape" : @"liveInfo.cardPortrait";
}

- (CGRect)badgeAvailableRectForRoot:(UIView *)root {
    CGRect compact=DY778PreviewCompactBounds(root);
    if (!CGRectIsNull(compact)) return CGRectInset(compact,2,2);
    return CGRectInset(UIEdgeInsetsInsetRect(root.bounds, root.safeAreaInsets), 12, 8);
}

- (BOOL)badgePinned {
    return [DY778Preferences() boolForKey:[[self badgePositionPrefix] stringByAppendingString:@".pinned"]];
}
- (NSString *)identityPositionPrefix {
    return [[self badgePositionPrefix] stringByReplacingOccurrencesOfString:@"liveInfo." withString:@"liveTools.cardIdentity."];
}
- (BOOL)identityPinned {
    return [DY778Preferences() boolForKey:[[self identityPositionPrefix] stringByAppendingString:@".pinned"]];
}

- (void)updateBadgeInteraction {
    BOOL pinned=[self badgePinned];
    if (pinned) self.badgeDragging=NO;
    self.badgePan.enabled=!pinned;

    self.badgeContainer.userInteractionEnabled=!pinned;
    self.badgeContainer.accessibilityLabel=pinned ? @"直播卡片信息，位置已固定" : @"直播卡片信息，可拖动调整位置";
    self.badgeContainer.accessibilityHint=pinned ? @"长按取消固定" : @"长按固定位置";
    BOOL identityPinned=[self identityPinned];
    if (identityPinned) self.identityDragging=NO;
    self.identityPan.enabled=!identityPinned;
    ((DY778PreviewPassThroughContainer *)self.identityChoiceControl).passesBackgroundTouches=identityPinned;
    self.identityChoiceControl.userInteractionEnabled=YES;
    self.identityChoiceControl.accessibilityHint=identityPinned ? @"身份入口已固定，长按取消固定" : @"选择进入身份；拖动调整位置，长按固定";
}

- (void)updateIdentityChoiceSelection:(BOOL)guest {
    for (UIButton *button in @[self.guestIdentityButton ?: (id)NSNull.null,
                               self.accountIdentityButton ?: (id)NSNull.null]) {
        if (![button isKindOfClass:UIButton.class]) continue;
        BOOL selected=(button==self.guestIdentityButton)==guest;
        UIColor *selectedColor=DY778ColorFromHex(DY778String(@"liveTools.cardIdentity.selectedColor"),DY778Accent());
        double opacity=DY778Number(@"liveTools.cardIdentity.backgroundOpacity");
        if (!isfinite(opacity) || opacity<0 || opacity>1) opacity=.92;
        button.backgroundColor=selected ? [selectedColor colorWithAlphaComponent:opacity] : UIColor.clearColor;
        [button setTitleColor:DY778ColorFromHex(DY778String(selected ? @"liveTools.cardIdentity.selectedTextColor" : @"liveTools.cardIdentity.textColor"),selected ? UIColor.whiteColor : UIColor.labelColor) forState:UIControlStateNormal];
        button.tintColor=selected ? UIColor.whiteColor : DY778Accent();
        button.accessibilityTraits=UIAccessibilityTraitButton|(selected ? UIAccessibilityTraitSelected : 0);
    }
}

- (void)identityChoiceChanged:(UIButton *)button {
    NSString *roomID=self.session.roomID;
    BOOL guest=button==self.guestIdentityButton;
    if (guest) {
        NSString *problem=DY778LiveGuestConfigurationProblem();
        if (problem.length) { DY778Toast(problem); [self updateIdentityChoiceSelection:DY778LiveIdentityGuestForRoom(roomID)]; return; }
    }
    if (!DY778LiveIdentitySetNextRoomGuest(roomID,guest)) return;
    self.cardGuestChoice=@(guest); self.cardGuestChoiceRoomID=roomID;
    [self updateIdentityChoiceSelection:guest];
    [UISelectionFeedbackGenerator.new selectionChanged];
    DY778Toast(guest ? @"已选游客身份，轻点卡片进入" : @"已选当前账号，轻点卡片进入");
}

- (BOOL)savePositionForContainer:(UIView *)container prefix:(NSString *)prefix {
    UIView *root=self.hostView;
    if (!root || container.superview!=root || !DY778PreviewUsableRect(container.frame)) return NO;
    CGRect available=[self badgeAvailableRectForRoot:root];
    if (!DY778PreviewUsableRect(available)) return NO;
    CGFloat widthRange=MAX(1,available.size.width-container.bounds.size.width);
    CGFloat heightRange=MAX(1,available.size.height-container.bounds.size.height);
    [DY778Preferences() setDouble:DY778LivePosition((container.frame.origin.x-available.origin.x)/widthRange)
                          forKey:[prefix stringByAppendingString:@".x"]];
    [DY778Preferences() setDouble:DY778LivePosition((container.frame.origin.y-available.origin.y)/heightRange)
                          forKey:[prefix stringByAppendingString:@".y"]];
    return YES;
}
- (BOOL)saveBadgePosition { return [self savePositionForContainer:self.badgeContainer prefix:self.badgePositionPrefix]; }
- (BOOL)identityGesture:(UIGestureRecognizer *)gesture { return gesture==self.identityPan || gesture==self.identityHold; }
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    BOOL identity=[self identityGesture:gesture];
    UIView *container=identity ? self.identityChoiceControl : self.badgeContainer;
    if (!self.active || self.retired || !self.hostView.window || container.superview!=self.hostView ||
        container.hidden || container.alpha<=.01) return NO;
    if (gesture==self.badgePan || gesture==self.identityPan) return identity ? !self.identityPinned : !self.badgePinned;
    if (gesture!=self.badgeHold && gesture!=self.identityHold) return NO;
    UIView *other=identity ? self.badgeContainer : self.identityChoiceControl;
    if (other.superview==self.hostView && !other.hidden && CGRectContainsPoint(other.bounds,[touch locationInView:other])) return NO;
    CGFloat dx=MAX(3,(44-CGRectGetWidth(container.bounds))/2);
    CGFloat dy=MAX(3,(44-CGRectGetHeight(container.bounds))/2);
    return CGRectContainsPoint(CGRectInset(container.bounds,-dx,-dy),[touch locationInView:container]);
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    BOOL identity=[self identityGesture:gesture];
    UIView *container=identity ? self.identityChoiceControl : self.badgeContainer;
    if (!self.active || self.retired || !container || container.hidden || !self.hostView.window) return NO;
    if (gesture==self.badgePan || gesture==self.identityPan) return identity ? !self.identityPinned : !self.badgePinned;
    UIScrollView *scroll=DY778PreviewPreviewScrollView(self.hostView);
    return (gesture==self.badgeHold || gesture==self.identityHold) && !self.badgeDragging && !self.identityDragging && !scroll.dragging && !scroll.decelerating;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return (gesture==self.badgeHold || gesture==self.identityHold) && other!=self.badgePan && other!=self.identityPan && [other isKindOfClass:UIPanGestureRecognizer.class];
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    if ((gesture!=self.badgeHold && gesture!=self.identityHold) || other==gesture || ![other isKindOfClass:UILongPressGestureRecognizer.class]) return NO;
    UILongPressGestureRecognizer *hold=(UILongPressGestureRecognizer *)other;
    return hold.numberOfTouchesRequired==1 && !hold.numberOfTapsRequired &&
        ![hold.delegate isKindOfClass:DY778PreviewPreviewState.class];
}
- (void)togglePreviewPin:(UILongPressGestureRecognizer *)gesture identity:(BOOL)identity {
    UIView *container=identity ? self.identityChoiceControl : self.badgeContainer;
    if (gesture!=(identity ? self.identityHold : self.badgeHold) || gesture.state!=UIGestureRecognizerStateBegan ||
        !self.active || self.retired || !container || container.hidden || !self.hostView.window) return;
    NSString *prefix=identity ? self.identityPositionPrefix : self.badgePositionPrefix;
    BOOL pinned=!(identity ? self.identityPinned : self.badgePinned);
    if (pinned && ![self savePositionForContainer:container prefix:prefix]) return;
    [DY778Preferences() setBool:pinned forKey:[prefix stringByAppendingString:@".pinned"]];
    [self updateBadgeInteraction];
    [NSNotificationCenter.defaultCenter postNotificationName:DY778PreferencesChangedNotification object:nil
                                                   userInfo:@{@"key":identity ? @"liveTools.cardIdentity.position" : @"liveInfo.cardPosition"}];
    DY778ShowToast(@"liveCardPosition",pinned ? @"位置已固定，再次长按可取消" : @"已取消固定，可拖动调整位置",NO,YES);
}
- (void)toggleBadgePin:(UILongPressGestureRecognizer *)gesture { [self togglePreviewPin:gesture identity:NO]; }
- (void)toggleIdentityPin:(UILongPressGestureRecognizer *)gesture { [self togglePreviewPin:gesture identity:YES]; }
- (void)dragPreview:(UIPanGestureRecognizer *)pan identity:(BOOL)identity {
    if (identity ? self.identityPinned : self.badgePinned) {
        if (identity) self.identityDragging=NO; else self.badgeDragging=NO;
        return;
    }
    UIView *root=self.hostView, *container=identity ? self.identityChoiceControl : self.badgeContainer;
    if (!self.active || self.retired || !root.window || !container || container.hidden || container.superview!=root) return;
    CGRect available=[self badgeAvailableRectForRoot:root];
    if (!DY778PreviewUsableRect(available) || container.bounds.size.width<=0 || container.bounds.size.height<=0) return;
    if (pan.state==UIGestureRecognizerStateBegan) {
        if (identity) { self.identityDragging=YES; self.identityDragOrigin=container.frame.origin; self.identityDragBounds=root.bounds.size; }
        else { self.badgeDragging=YES; self.badgeDragOrigin=container.frame.origin; self.badgeDragBounds=root.bounds.size; }
        [root bringSubviewToFront:container];
    }
    if (!CGSizeEqualToSize(identity ? self.identityDragBounds : self.badgeDragBounds,root.bounds.size)) {
        self.identityDragging=NO; self.badgeDragging=NO; [self layoutBadgeInView:root]; return;
    }
    CGPoint origin=identity ? self.identityDragOrigin : self.badgeDragOrigin;
    CGPoint translation=[pan translationInView:root]; CGSize size=container.bounds.size;
    CGFloat x=MAX(CGRectGetMinX(available),MIN(origin.x+translation.x,CGRectGetMaxX(available)-size.width));
    CGFloat y=MAX(CGRectGetMinY(available),MIN(origin.y+translation.y,CGRectGetMaxY(available)-size.height));
    CGRect movedFrame=CGRectMake(round(x),round(y),size.width,size.height);
    UIView *other=identity ? self.badgeContainer : self.identityChoiceControl;
    if (other.superview==root && !other.hidden && DY778PreviewUsableRect(other.frame) &&
        CGRectIntersectsRect(CGRectInset(other.frame,-3,-3),movedFrame)) {
        CGRect separated=DY778PreviewSeparateFrame(movedFrame,other.frame,available);
        movedFrame=DY778PreviewUsableRect(separated) ? separated : container.frame;
    }
    container.frame=movedFrame;
    if (pan.state==UIGestureRecognizerStateEnded) {
        [self savePositionForContainer:container prefix:identity ? self.identityPositionPrefix : self.badgePositionPrefix];
        if (identity) self.identityDragging=NO; else self.badgeDragging=NO;
        [self layoutBadgeInView:root];
    } else if (pan.state==UIGestureRecognizerStateCancelled || pan.state==UIGestureRecognizerStateFailed) {
        if (identity) self.identityDragging=NO; else self.badgeDragging=NO;
        [self layoutBadgeInView:root];
    }
}
- (void)dragBadges:(UIPanGestureRecognizer *)pan { [self dragPreview:pan identity:NO]; }
- (void)dragIdentity:(UIPanGestureRecognizer *)pan { [self dragPreview:pan identity:YES]; }
- (CGRect)frameForSize:(CGSize)size prefix:(NSString *)prefix available:(CGRect)available defaultY:(CGFloat)defaultY {
    id x=[DY778Preferences() objectForKey:[prefix stringByAppendingString:@".x"]];
    id y=[DY778Preferences() objectForKey:[prefix stringByAppendingString:@".y"]];
    BOOL saved=[x isKindOfClass:NSNumber.class] && [y isKindOfClass:NSNumber.class] && isfinite([x doubleValue]) && isfinite([y doubleValue]);
    return CGRectMake(round(available.origin.x+DY778LivePreviewPositionOffset(available.size.width,size.width,saved,saved?[x doubleValue]:0,.5)),
        round(available.origin.y+DY778LivePreviewPositionOffset(available.size.height,size.height,saved,saved?[y doubleValue]:0,defaultY)),ceil(size.width),ceil(size.height));
}

- (void)layoutBadgeInView:(UIView *)root {
    if (![DY778PreviewMounts ownsMount:self]) { [self retirePreviewMount]; return; }
    if (self.badgeDragging || self.identityDragging) return;
    CGRect available=[self badgeAvailableRectForRoot:root];
    if (!DY778PreviewUsableRect(available)) { [self hideBadges]; [self retryInitialLayout]; return; }
    DY778LiveAppearance appearance=DY778CurrentLiveAppearance();
    BOOL compact=!CGRectIsNull(DY778PreviewCompactBounds(root));
    BOOL quickHide=DY778Bool(@"liveTools.cardIdentity.quickHide") && !compact;
    if (quickHide && !self.overlayToggle) {
        self.overlayToggle=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(toggleCardOverlays:)];
        self.overlayToggle.numberOfTapsRequired=2; self.overlayToggle.numberOfTouchesRequired=2;
        self.overlayToggle.cancelsTouchesInView=NO;
    }
    self.overlayToggle.enabled=quickHide;
    if (quickHide && self.overlayToggle.view!=root) [root addGestureRecognizer:self.overlayToggle];
    if (!quickHide) self.overlaysCollapsed=NO;
    self.badge.compact=compact; self.durationBadge.compact=compact;
    if (compact) appearance.scale=.75;
    BOOL hasBadges=self.badge || self.durationBadge;
    DY778LiveAppearanceLayout layout={0};
    if (hasBadges) layout=DY778MeasureLiveCapsules(appearance,self.badge,self.durationBadge,available.size);
    BOOL showBadges=hasBadges && layout.fits;
    BOOL showIdentityChoice=DY778Bool(@"liveTools.cardIdentity") && self.session.roomID.length && available.size.width>=88 && available.size.height>=28;
    CGFloat choiceWidth=MIN(132,available.size.width);
    if (showIdentityChoice) {
        if (!self.identityChoiceControl) {
            UIView *choice=[[DY778PreviewPassThroughContainer alloc] initWithFrame:CGRectZero];
            choice.layer.cornerRadius=15; choice.layer.cornerCurve=kCACornerCurveContinuous;
            choice.layer.borderWidth=.5; choice.layer.borderColor=[UIColor.separatorColor colorWithAlphaComponent:.7].CGColor;
            choice.clipsToBounds=YES; choice.accessibilityLabel=@"直播卡片进入身份";
            choice.accessibilityHint=@"选择游客或账号后，轻点直播卡片进入该直播间";
            self.identityChoiceControl=choice;
            self.guestIdentityButton=[UIButton buttonWithType:UIButtonTypeSystem];
            self.accountIdentityButton=[UIButton buttonWithType:UIButtonTypeSystem];
            for (UIButton *button in @[self.guestIdentityButton,self.accountIdentityButton]) {
                button.titleLabel.font=[UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
                button.layer.cornerRadius=12; button.layer.cornerCurve=kCACornerCurveContinuous;
                button.clipsToBounds=YES;
                [button addTarget:self action:@selector(identityChoiceChanged:) forControlEvents:UIControlEventTouchUpInside];
                [choice addSubview:button];
            }
            [self.guestIdentityButton setImage:nil forState:UIControlStateNormal];
            [self.accountIdentityButton setImage:nil forState:UIControlStateNormal];
            [self.guestIdentityButton setTitle:@"游客" forState:UIControlStateNormal];
            [self.accountIdentityButton setTitle:@"账号" forState:UIControlStateNormal];
            self.guestIdentityButton.accessibilityLabel=@"选择游客身份进入直播间";
            self.accountIdentityButton.accessibilityLabel=@"选择当前账号进入直播间";
        }
        [self ensureIdentityGestures];
        BOOL hasChoice=self.cardGuestChoice && [self.cardGuestChoiceRoomID isEqualToString:self.session.roomID];
        [self updateIdentityChoiceSelection:hasChoice ? self.cardGuestChoice.boolValue : DY778LiveIdentityGuestForRoom(self.session.roomID)];
    } else {
        [self.identityChoiceControl removeFromSuperview]; self.identityChoiceControl=nil;
        self.guestIdentityButton=nil; self.accountIdentityButton=nil;
    }
    CGRect infoFrame=showBadges ? [self frameForSize:CGSizeMake(layout.size.width,layout.size.height) prefix:self.badgePositionPrefix available:available defaultY:.65] : CGRectZero;

    CGRect identityFrame=showIdentityChoice ? [self frameForSize:CGSizeMake(choiceWidth,28) prefix:self.identityPositionPrefix available:available defaultY:.76] : CGRectZero;
    if (showBadges && showIdentityChoice && CGRectIntersectsRect(CGRectInset(infoFrame,-3,-3),identityFrame)) {
        if (self.identityPinned && !self.badgePinned) infoFrame=DY778PreviewSeparateFrame(infoFrame,identityFrame,available);
        else identityFrame=DY778PreviewSeparateFrame(identityFrame,infoFrame,available);
        showBadges=DY778PreviewUsableRect(infoFrame); showIdentityChoice=DY778PreviewUsableRect(identityFrame);
    }
    UIView *container=showBadges ? [self ensureBadgeContainerInView:root] : self.badgeContainer;
    [UIView performWithoutAnimation:^{
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        if (showBadges) {
            container.frame=infoFrame; DY778ApplyLiveCapsuleLayout(layout,self.badge,self.durationBadge);
            UIView *previous=objc_getAssociatedObject(root,&DY778PreviewMountedBadgeKey);
            if (previous && previous!=container) [previous removeFromSuperview];
            objc_setAssociatedObject(root,&DY778PreviewMountedBadgeKey,container,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (container.superview!=root) [root addSubview:container];
            [root bringSubviewToFront:container];
        }
        container.hidden=!showBadges || self.overlaysCollapsed;
        if (showIdentityChoice) {
            self.identityChoiceControl.frame=identityFrame;
            double opacity=DY778Number(@"liveTools.cardIdentity.backgroundOpacity");
            if (!isfinite(opacity) || opacity<0 || opacity>1) opacity=.92;
            self.identityChoiceControl.backgroundColor=[DY778ColorFromHex(DY778String(@"liveTools.cardIdentity.backgroundColor"),DY778CardBackground()) colorWithAlphaComponent:opacity];
            self.identityChoiceControl.layer.borderColor=[UIColor.separatorColor colorWithAlphaComponent:opacity*.7].CGColor;
            CGFloat segmentWidth=(choiceWidth-6)/2;
            self.guestIdentityButton.frame=CGRectMake(2,2,segmentWidth,24);
            self.accountIdentityButton.frame=CGRectMake(segmentWidth+4,2,segmentWidth,24);
            if (self.identityChoiceControl.superview!=root) [root addSubview:self.identityChoiceControl];
            [root bringSubviewToFront:self.identityChoiceControl];
        }
        self.identityChoiceControl.hidden=!showIdentityChoice || self.overlaysCollapsed;
        [self updateBadgeInteraction]; [CATransaction commit];
    }];
    [self stopLayoutRetry];
}

- (void)toggleCardOverlays:(UITapGestureRecognizer *)gesture {
    if (gesture.state!=UIGestureRecognizerStateRecognized || !self.active || self.retired ||
        !DY778Bool(@"liveTools.cardIdentity.quickHide") || ![DY778PreviewMounts ownsMount:self]) return;
    self.overlaysCollapsed=!self.overlaysCollapsed;
    [self layoutBadgeInView:self.hostView];
    DY778ShowToast(@"liveCardVisibility",self.overlaysCollapsed ? @"已隐藏卡片插件信息，双指双击可恢复" : @"已显示卡片插件信息",NO,NO);
}

- (NSArray *)currentSources {
    UIView *root = self.hostView;
    NSMutableArray *sources = [NSMutableArray array];
    id hostOwner = DY778PreviewIsCardView(root.superview) ? root.superview : root;
    [sources addObject:hostOwner];
    for (NSString *key in @[@"preStreamController", @"currentController", @"viewController"]) {
        id child = DY778PreviewValueForKey(hostOwner, key);
        UIView *view = DY778PreviewRootView(child);
        if (view && DY778PreviewSourceVisibleInHost(child, root)) [self.sourceOwners addObject:child];
    }
    if (self.controller && DY778PreviewSourceVisibleInHost(self.controller, root) &&
        [sources indexOfObjectIdenticalTo:self.controller] == NSNotFound) [sources addObject:self.controller];
    for (id owner in self.sourceOwners.allObjects) {
        if (DY778PreviewCanonicalHost(DY778PreviewRootView(owner)) != root) { [self.sourceOwners removeObject:owner]; continue; }
        if (DY778PreviewSourceVisibleInHost(owner, root) && [sources indexOfObjectIdenticalTo:owner] == NSNotFound) [sources addObject:owner];
    }
    return sources;
}

- (void)refresh {
    if (!self.active || self.retired) return;
    if (![DY778PreviewMounts ownsMount:self]) {
        id owner = self.controller;
        [self retirePreviewMount];
        if (DY778PreviewRootView(owner).window) [DY778PreviewStateForController(owner, YES) activate];
        return;
    }
    UIView *root = self.hostView;
    if (!root.window || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
        [self pauseForApplicationState];
        return;
    }
    DY778PreviewDisplayMode mode = DY778PreviewCurrentDisplayMode();
    BOOL showCount = mode != DY778PreviewDisplayModeDisabled, showDuration = DY778Bool(@"liveInfo.cardDuration");
    BOOL showIdentityChoice = DY778Bool(@"liveTools.cardIdentity");
    if (!showCount && !showDuration && !showIdentityChoice) { [self stopTimer]; [self clearContent]; return; }
    if (showCount || showDuration) [self startTimer]; else [self stopTimer];
    NSArray *sources = [self currentSources];
    if (!DY778PreviewSourceVisibleInHost(self.controller, root)) self.controller = sources.firstObject;
    if (!DY778PreviewPreviewIsMostlyVisible(self.controller, root)) {
        self.stableAt = 0;
        [self hideBadges];
        [self stopLayoutRetry];
        return;
    }
    for (id owner in sources) {
        if ([DY778PreviewValueForKey(owner, @"roomEntered") boolValue] ||
            [DY778PreviewValueForKey(owner, @"willEnterLiveRoom") boolValue] ||
            [DY778PreviewValueForKey(DY778PreviewValueForKey(owner, @"viewModel"), @"didEndedLive") boolValue]) {
            [self clearContent]; return;
        }
    }
    if (!DY778PreviewNodeVisibleInHost(self.statusLabel, root)) self.statusLabel = DY778PreviewFindStatusLabel(root, 0);
    NSString *roomID = nil;
    NSArray *rooms = DY778PreviewRoomsForSources(sources, self.statusLabel, &roomID);
    if (!roomID.length) { [self hideBadges]; [self retryInitialLayout]; return; }
    if (![self.session.roomID isEqualToString:roomID]) {
        [self clearContent];
        [self.session bindRoomID:roomID];
    }
    double start = 0, now = NSDate.date.timeIntervalSince1970;
    if (showDuration && !self.session.roomStart) for (id room in rooms) {
        start = DY778PreviewNetworkRoomStart(room, roomID, now);
        if (start) break;
    }
    [self.session observeModelCount:DY778PreviewViewerCount(rooms) start:start];
    if (showCount || showDuration) [self requestViewerCountForRoomID:roomID];
    NSNumber *count = self.session.viewerCount;
    NSString *elapsed = showDuration ? DY778LiveElapsedDigits(self.session.roomStart) : nil;
    if ((showCount || showDuration) && !DY778LivePreviewDataReady(showCount, count != nil, showDuration, elapsed.length > 0)) {
        [self.badge removeFromSuperview]; self.badge=nil;
        [self.durationBadge removeFromSuperview]; self.durationBadge=nil;
        self.badgeContainer.hidden=YES;
        showCount=NO; showDuration=NO;
    }

    CGRect windowRect = [root convertRect:root.bounds toView:root.window];
    UIScrollView *scroll=DY778PreviewPreviewScrollView(root);
    BOOL holding=self.badgeHold.numberOfTouches==1 && self.badgeHold.state!=UIGestureRecognizerStateFailed &&
        self.badgeHold.state!=UIGestureRecognizerStateCancelled;
    holding=holding || (self.identityHold.numberOfTouches==1 && self.identityHold.state!=UIGestureRecognizerStateFailed && self.identityHold.state!=UIGestureRecognizerStateCancelled);
    BOOL moving=scroll.dragging || scroll.decelerating || (scroll.tracking && !holding && !self.badgeDragging && !self.identityDragging) || DY778PreviewPlacementAnimating(root);
    double clock = CACurrentMediaTime();
    if (!DY778PreviewUsableRect(windowRect) || moving || !self.stableAt ||
        !CGRectEqualToRect(self.stableRect, windowRect) || !UIEdgeInsetsEqualToEdgeInsets(self.stableInsets, root.safeAreaInsets)) {
        self.stableRect = windowRect;
        self.stableInsets = root.safeAreaInsets;
        self.stableAt = clock;
        [self hideBadges];
        [self retryInitialLayout];
        return;
    }
    if (clock - self.stableAt < .25) { [self hideBadges]; [self retryInitialLayout]; return; }
    if (showCount && count) {
        if (!self.badge) { self.badge = [[DY778LiveCapsule alloc] initWithFrame:CGRectZero]; self.badge.hidden = YES; }
        [self ensureBadgeContainerInView:root];
        if (self.badge.superview != self.badgeContainer) [self.badgeContainer addSubview:self.badge];
        BOOL compact=!CGRectIsNull(DY778PreviewCompactBounds(root));
        NSString *text = mode == DY778PreviewDisplayModePrecise && !compact ? [DY778PreviewFormatter preciseViewerCount:count.longLongValue] : [DY778PreviewFormatter formatViewerCount:count.longLongValue];
        [self.badge setViewerCountString:text];
    } else { [self.badge removeFromSuperview]; self.badge = nil; }
    if (showDuration && elapsed.length) {
        if (!self.durationBadge) { self.durationBadge = [[DY778LiveCapsule alloc] initWithFrame:CGRectZero]; self.durationBadge.hidden = YES; }
        [self ensureBadgeContainerInView:root];
        if (self.durationBadge.superview != self.badgeContainer) [self.badgeContainer addSubview:self.durationBadge];
        [self.durationBadge setElapsedString:elapsed];
    } else { [self.durationBadge removeFromSuperview]; self.durationBadge = nil; }
    [self layoutBadgeInView:root];
}

@end

static DY778PreviewPreviewState *DY778PreviewStateForController(id controller, BOOL create) {
    UIView *view = DY778PreviewRootView(controller);
    if (!view) return nil;
    if (!DY778PreviewMounts) DY778PreviewMounts = [DY778PreviewMountRegistry new];
    DY778PreviewPreviewState *state = (id)[DY778PreviewMounts mountForNode:view];
    if (!state && create) {
        state = [[DY778PreviewPreviewState alloc] initWithController:controller host:(UIView *)DY778PreviewCanonicalHost(view)];
        [DY778PreviewMounts attachMount:state];
    }
    if (state) {
        [state.sourceOwners addObject:controller];
        if (!state.controller || [controller isKindOfClass:UIViewController.class]) state.controller = controller;
    }
    return state;
}

void DY778PrepareLiveCardIdentity(NSString *roomID) {
    if (!NSThread.isMainThread || !roomID.length || !DY778Bool(@"liveTools.cardIdentity")) return;
    for (DY778PreviewPreviewState *state in DY778PreviewMounts.allMounts) {
        if (state.retired || !state.hostView.window || !state.cardGuestChoice ||
            ![state.cardGuestChoiceRoomID isEqualToString:roomID] ||
            ![state.session.roomID isEqualToString:roomID] ||
            !DY778PreviewPreviewIsMostlyVisible(state.controller,state.hostView)) continue;

        DY778LiveIdentitySetNextRoomGuest(roomID,state.cardGuestChoice.boolValue);
        break;
    }
}
static void DY778PreviewStatusLabelDidChange(UIView *label) {
    UIViewController *controller = DY778PreviewPreviewControllerForView(label);
    DY778PreviewPreviewState *state = DY778PreviewStateForController(controller, YES);
    state.statusLabel = label;
    [state scheduleRefresh];
}

void DY778ResetLivePreviewPosition(void) {
    for (NSString *group in @[@"liveInfo",@"liveTools.cardIdentity"])
        for (NSString *prefix in @[@"cardPortrait",@"cardLandscape",@"avatarPortrait",@"avatarLandscape"])
            for (NSString *axis in @[@"x", @"y", @"pinned"])
                [DY778Preferences() removeObjectForKey:[NSString stringWithFormat:@"%@.%@.%@",group,prefix,axis]];
    [NSNotificationCenter.defaultCenter postNotificationName:DY778PreferencesChangedNotification
                                                        object:nil
                                                      userInfo:@{@"key": @"liveInfo.cardPosition"}];
}

static void DY778PreviewActivatePreview(id controller) {
    DY778PreviewPreviewState *state = DY778PreviewStateForController(controller, YES);
    [state activate];
}

static void DY778PreviewActivateCard(UIView *view) {
    DY778PreviewPreviewState *existing = DY778PreviewStateForController(view, NO);
    if (!view.window) {
        if (!existing.hostView.window) [existing deactivate];
        return;
    }
    BOOL showIdentityChoice=DY778Bool(@"liveTools.cardIdentity");
    if (DY778PreviewCurrentDisplayMode() == DY778PreviewDisplayModeDisabled && !DY778Bool(@"liveInfo.cardDuration") && !showIdentityChoice) {
        [existing deactivate]; return;
    }
    DY778PreviewActivatePreview(view);
}

static NSMutableSet *DY778PreviewInstalled;
static void DY778PreviewHook(NSString *className, NSString *method, char argument, NSInteger mode) {
    Class cls = NSClassFromString(className); SEL selector = NSSelectorFromString(method);
    NSString *key = [className stringByAppendingFormat:@".%@",method]; Method m = class_getInstanceMethod(cls,selector);
    if (!m || [DY778PreviewInstalled containsObject:key]) return;
    NSMethodSignature *sig = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(m)];
    if (sig.methodReturnType[0] != 'v' || sig.numberOfArguments != (argument ? 3u : 2u)) return;
    if (argument && [sig getArgumentTypeAtIndex:2][0] != argument) return;
    __block IMP original = NULL;
    void (^perform)(id,id,BOOL) = ^(id owner,id object,BOOL flag) {
        BOOL label = [className isEqual:@"AWELiveFeedStatusLabel"];
        if (NSThread.isMainThread && !label && mode == 4) {
            DY778PreviewPreviewState *state = DY778PreviewStateForController(owner, NO);
            if (DY778PreviewSourceVisibleInHost(owner, state.hostView)) [state deactivate];
        }
        if (argument == '@') ((void (*)(id,SEL,id))original)(owner,selector,object);
        else if (argument == 'B') ((void (*)(id,SEL,BOOL))original)(owner,selector,flag);
        else ((void (*)(id,SEL))original)(owner,selector);
        if (!NSThread.isMainThread) return;
        if (!label && mode == 3) {
            DY778PreviewPreviewState *state = DY778PreviewStateForController(owner, NO);
            if (state && DY778PreviewSourceVisibleInHost(owner, state.hostView)) {
                NSString *boundRoomID = nil;
                DY778PreviewRoomsForSources([state currentSources], state.statusLabel, &boundRoomID);

                if (boundRoomID.length && ![boundRoomID isEqualToString:state.session.roomID]) [state clearContent];
                else if (!boundRoomID.length) [state hideBadges];
            }
        }
        if (label) DY778PreviewStatusLabelDidChange(owner);
        else if ([owner isKindOfClass:UIView.class]) { if (mode != 4) DY778PreviewActivateCard(owner); }
        else if (mode == 1 || mode == 3) DY778PreviewActivatePreview(owner);
        else if (mode == 2) [DY778PreviewStateForController(owner,NO) beginDisappearance];
        else if (mode != 4) [DY778PreviewStateForController(owner,NO) scheduleRefresh];
    };
    IMP replacement;
    if (argument == '@') replacement = imp_implementationWithBlock(^(id owner,id object) { perform(owner,object,NO); });
    else if (argument == 'B') replacement = imp_implementationWithBlock(^(id owner,BOOL flag) { perform(owner,nil,flag); });
    else replacement = imp_implementationWithBlock(^(id owner) { perform(owner,nil,NO); });
    if (DY778Hook(cls,selector,replacement,&original)) [DY778PreviewInstalled addObject:key]; else imp_removeBlock(replacement);
}
static BOOL DY778PreviewViewClass(Class cls) {
    for (Class cursor=cls;cursor;cursor=class_getSuperclass(cursor)) if (cursor==UIView.class) return YES;
    return NO;
}
static dispatch_queue_t DY778PreviewInstallQueue;
static NSMutableArray<dispatch_block_t> *DY778PreviewInstallTasks;
static NSUInteger DY778PreviewInstallIndex;
static BOOL DY778PreviewInstalling,DY778PreviewInstallAgain;
static void DY778PreviewStartInstallPass(void);
static void DY778PreviewEnqueueHook(NSString *className,NSString *method,char argument,NSInteger mode) {
    [DY778PreviewInstallTasks addObject:^{ DY778PreviewHook(className,method,argument,mode); }];
}
static NSArray<NSString *> *DY778PreviewCardClassNames(void) {
    return @[
        @"AWEAwemeLiveTableViewCell", @"AWEAwemeLiveCollectionViewCell", @"AWEFeedLiveStreamTableViewCell",
        @"AWELivePreviewStreamCardView", @"AWELivePreviewStreamOptCardView", @"AWELivePreCardView",
        @"AWENearbyC2FeedLiveCardContainerView", @"AWENearbyCardLiveCell", @"AWEUserLiveCollectionViewCell",
        @"AWEProfileMixLiveListCell", @"AWEPostWorkCustomLiveStreamCollectionViewCell",
        @"AWELiveAcqCastSearchLiveStreamCell", @"AWELiveAcqCastLiveStreamCell",
        @"AWEFeedLiveTabHistoryCollectionViewCell", @"AWESkylightLiveCell", @"AWEIMShareLiveCardView",
        @"IESECMallLiveCardView", @"AWEAdChanllengeLiveCardCell", @"AWEPadPolymericChannelBannerLiveCellView",
        @"AWETheaterBannerLiveContentCell", @"IESLiveNewFinishAudienceRecommendCell"
    ];
}
static void DY778PreviewBuildInstallPlan(void) {
    if (!DY778PreviewInstalled) DY778PreviewInstalled = [NSMutableSet set];
    NSString *name = @"AWELiveNewPreStreamViewController";
    for (NSString *method in @[@"configureWithModel:",@"setModel:",@"setViewModel:"]) DY778PreviewEnqueueHook(name,method,'@',3);
    for (NSString *method in @[@"setRoomEntered:",@"setWillEnterLiveRoom:"]) DY778PreviewEnqueueHook(name,method,'B',0);
    for (NSString *method in @[@"prepareForDisplay"]) DY778PreviewEnqueueHook(name,method,0,1);
    for (NSString *method in @[@"pageWillAppear:",@"pageDidAppear:",@"viewWillAppear:",@"viewDidAppear:"]) DY778PreviewEnqueueHook(name,method,'B',1);
    for (NSString *method in @[@"pageWillDisappear:",@"pageDidDisappear:",@"viewWillDisappear:",@"viewDidDisappear:"]) DY778PreviewEnqueueHook(name,method,'B',2);
    DY778PreviewEnqueueHook(name,@"didEndDisplaying",0,2); DY778PreviewEnqueueHook(name,@"viewDidLayoutSubviews",0,0);
    for (NSString *method in @[@"prepareForReuse",@"reset"]) DY778PreviewEnqueueHook(name,method,0,4);
    DY778PreviewEnqueueHook(@"AWELiveFeedStatusLabel",@"setViewModel:",'@',0);
    for (NSString *method in @[@"layoutSubviews",@"didMoveToWindow",@"didMoveToSuperview"]) DY778PreviewEnqueueHook(@"AWELiveFeedStatusLabel",method,0,0);
    NSArray<NSString *> *cardNames=DY778PreviewCardClassNames();
    NSMutableArray<Class> *cardClasses = [NSMutableArray array];
    for (NSString *cardName in cardNames) {
        Class cls = NSClassFromString(cardName);
        if (cls && DY778PreviewViewClass(cls)) [cardClasses addObject:cls];
    }
    dispatch_async(dispatch_get_main_queue(), ^{ DY778PreviewCardClasses=[cardClasses copy]; });
    for (NSString *cardName in cardNames) {
        Class cls = NSClassFromString(cardName);
        if (!cls || !DY778PreviewViewClass(cls)) continue;
        for (NSString *method in @[@"layoutSubviews", @"didMoveToWindow", @"didMoveToSuperview"])
            DY778PreviewEnqueueHook(cardName, method, 0, 0);
        for (NSString *method in @[@"setModel:", @"setViewModel:", @"setRoomModel:", @"setAwemeModel:", @"setCellModel:", @"configureWithModel:", @"updateWithModel:", @"updateWithViewModel:"])
            DY778PreviewEnqueueHook(cardName, method, '@', 3);
        DY778PreviewEnqueueHook(cardName, @"prepareForReuse", 0, 4);
    }

}

static void DY778PreviewInstallNext(void) {
    @autoreleasepool {
        if (DY778PreviewInstallIndex>=DY778PreviewInstallTasks.count) {
            DY778PreviewInstallTasks=nil; DY778PreviewInstalling=NO;
            if (DY778PreviewInstallAgain) { DY778PreviewInstallAgain=NO; DY778PreviewStartInstallPass(); }
            return;
        }
        DY778PreviewInstallTasks[DY778PreviewInstallIndex++]();
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,8*NSEC_PER_MSEC),DY778PreviewInstallQueue,^{ DY778PreviewInstallNext(); });
}
static void DY778PreviewStartInstallPass(void) {
    if (DY778PreviewInstalling) { DY778PreviewInstallAgain=YES; return; }
    DY778PreviewInstalling=YES; DY778PreviewInstallIndex=0; DY778PreviewInstallTasks=[NSMutableArray new];
    DY778PreviewBuildInstallPlan(); DY778PreviewInstallNext();
}
void DY778InstallPreviewHooks(void) {
    static dispatch_once_t once;
    dispatch_once(&once,^{
        DY778PreviewInstallQueue=dispatch_queue_create("com.dy778.preview-install",
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_UTILITY,0));
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            for (NSString *name in note.userInfo[NSLoadedClasses]) {
                if ([name isEqual:@"AWELiveNewPreStreamViewController"] || [name isEqual:@"AWELiveFeedStatusLabel"] ||
                    [DY778PreviewCardClassNames() containsObject:name]) { DY778InstallPreviewHooks(); break; }
            }
        }];
    });
    dispatch_async(DY778PreviewInstallQueue,^{ DY778PreviewStartInstallPass(); });
}
