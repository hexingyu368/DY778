// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778FeedGesture.h"
#import "DY778FeedGesturePolicy.h"
#import "DY778Core.h"
#import <string.h>

static IMP DY778GestureOriginalAuthor,DY778GestureOriginalRoute,DY778GestureOriginalEdge,DY778GestureOriginalWidthPolicy,DY778GestureOriginalTouch;
static BOOL DY778GestureReady;

@interface DY778FeedTouchSession : NSObject
@property(nonatomic,weak) UITouch *touch;
@property(nonatomic,weak) UIViewController *owner,*page;
@property(nonatomic,weak) UIWindow *window;
@property(nonatomic,weak) UIView *hit;
@property(nonatomic) CGPoint origin;
@property(nonatomic) CGRect bounds;
@property(nonatomic) UIEdgeInsets safeArea;
@property(nonatomic) NSTimeInterval beganTimestamp;
@property(nonatomic) BOOL upperProfile,lowerProfile,blocked,locked;
@property(nonatomic) DY778FeedGestureRegion region;
@end
@implementation DY778FeedTouchSession @end
static char DY778GestureSessionKey;

static __unsafe_unretained id DY778GesturePermissionOwner,DY778GesturePermissionPan;
static BOOL DY778GestureClassCan(Class cls,NSString *name,const char *result,NSArray<NSString *> *arguments) {
    Method method=cls ? class_getInstanceMethod(cls,NSSelectorFromString(name)) : NULL;
    if (!method || method_getNumberOfArguments(method)!=arguments.count+2) return NO;
    char type[96]={0}; method_getReturnType(method,type,sizeof(type));
    if (!strchr(result,type[0])) return NO;
    for (NSUInteger i=0;i<arguments.count;i++) {
        method_getArgumentType(method,(unsigned)i+2,type,sizeof(type));
        if (strcmp(type,arguments[i].UTF8String)) return NO;
    }
    return YES;
}
static BOOL DY778GestureCan(id object,NSString *name,const char *result,NSArray<NSString *> *arguments) {
    return object && DY778GestureClassCan(object_getClass(object),name,result,arguments);
}
static id DY778GestureObject(id object,NSString *name) {
    if (!DY778GestureCan(object,name,"@",@[])) return nil;
    @try { return ((id (*)(id,SEL))objc_msgSend)(object,NSSelectorFromString(name)); }
    @catch (__unused NSException *exception) { return nil; }
}
static BOOL DY778GestureFlag(id object,NSString *name) {
    if (!DY778GestureCan(object,name,"Bc",@[])) return NO;
    @try { return ((BOOL (*)(id,SEL))objc_msgSend)(object,NSSelectorFromString(name)); }
    @catch (__unused NSException *exception) { return NO; }
}
static BOOL DY778GestureClass(id object,NSString *name) {
    Class target=NSClassFromString(name);
    for (Class cls=object ? object_getClass(object) : Nil;cls && target;cls=class_getSuperclass(cls)) if (cls==target) return YES;
    return NO;
}
static UIViewController *DY778GestureUnwrapChannel(id current) {

    for (NSUInteger depth=0;[current isKindOfClass:UIViewController.class] && depth<4;depth++) {
        if (!DY778GestureClass(current,@"AWEHPChannelContainerViewController") &&
            !DY778GestureClass(current,@"AWEHPNormalChannelPageViewController")) return current;
        id next=DY778GestureObject(current,@"getCurrentChannelController");
        if (!next || next==current) return nil;
        current=next;
    }
    return nil;
}
static BOOL DY778GestureChannelPosition(id container,UIViewController *page,NSUInteger *position,NSUInteger *count) {
    if (!DY778GestureCan(container,@"currentIndex","q",@[])) return NO;
    id ordered=DY778GestureObject(container,@"orderedViewControllers");
    if (![ordered isKindOfClass:NSArray.class]) return NO;
    long long index=-1;
    @try { index=((long long (*)(id,SEL))objc_msgSend)(container,NSSelectorFromString(@"currentIndex")); }
    @catch (__unused NSException *exception) { return NO; }
    if (index<0 || (unsigned long long)index>=[ordered count] ||
        DY778GestureUnwrapChannel(ordered[(NSUInteger)index])!=page) return NO;
    if (position) *position=(NSUInteger)index;
    if (count) *count=[ordered count];
    return YES;
}
static UIViewController *DY778GestureTable(id container) {
    id current=DY778GestureObject(container,@"currentViewController");

    for (NSUInteger depth=0;current && depth<5;depth++) {
        if (DY778GestureClass(current,@"AWEFeedTableViewController")) return current;
        if (DY778GestureClass(current,@"AWEFollowContainerViewController")) current=DY778GestureObject(current,@"currentViewController");
        else if (DY778GestureClass(current,@"AFDMultiTabBaseFeedViewController")) current=DY778GestureObject(current,@"feedTableVC");
        else if (DY778GestureClass(current,@"AWEHPChannelContainerViewController") ||
                 DY778GestureClass(current,@"AWEHPNormalChannelPageViewController")) current=DY778GestureUnwrapChannel(current);
        else current=DY778GestureObject(current,@"getHandleLeftSlideToUserTableVC");
    }
    return nil;
}
static BOOL DY778GestureBlockedTouch(UIView *hit,UIView *root) {
    if (!hit || ![hit isDescendantOfView:root]) return YES;
    NSUInteger depth=0;
    for (UIView *v=hit;v && v!=root;v=v.superview) {
        if (depth++>=64) return YES;
        if ([v isKindOfClass:UIControl.class] || [v isKindOfClass:UITextView.class]) return YES;
        if ([v isKindOfClass:UIScrollView.class] && !DY778GestureClass(v,@"AWEFeedSlidingScrollView")) {
            UIScrollView *scroll=(UIScrollView *)v;

            if (scroll.scrollEnabled && scroll.contentSize.width>CGRectGetWidth(scroll.bounds)+1) return YES;
        }
        NSString *name=NSStringFromClass(v.class);
        for (NSString *part in @[@"Progress",@"Slider",@"Seek",@"Comment",@"TextView",@"Input",@"PhotoAlbum",@"ImageAlbum",@"SlidesView"])
            if ([name rangeOfString:part options:NSCaseInsensitiveSearch].location!=NSNotFound) return YES;
    }
    return NO;
}
static BOOL DY778GestureTouchActive(UITouch *touch) {
    return touch && (touch.phase==UITouchPhaseBegan || touch.phase==UITouchPhaseMoved || touch.phase==UITouchPhaseStationary);
}
static BOOL DY778GestureProfileOption(BOOL upper) {
    NSString *value=DY778String(upper ? @"playback.upperLeftSwipe" : @"playback.lowerLeftSwipe");
    if ([value isEqual:@"profile"]) return YES;
    if ([value isEqual:@"tabs"]) return NO;
    return !upper;
}
static void DY778GestureReceiveTouch(id owner,SEL selector,id gesture,id input) {
    if (DY778GestureReady && DY778Bool(@"playback.splitHorizontalSwipe") && NSThread.isMainThread &&
        DY778GestureClass(owner,@"AWEFeedContainerViewController") &&
        [gesture isKindOfClass:UIPanGestureRecognizer.class] && [input isKindOfClass:UITouch.class]) {
        UIPanGestureRecognizer *pan=gesture;UITouch *touch=input;
        DY778FeedTouchSession *previous=objc_getAssociatedObject(owner,&DY778GestureSessionKey);
        if (previous.touch==touch && previous.beganTimestamp==touch.timestamp && DY778GestureTouchActive(touch)) {
            objc_setAssociatedObject(pan,&DY778GestureSessionKey,previous,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        } else {
            UIViewController *controller=owner;UIView *root=controller.viewIfLoaded;UIWindow *window=root.window;
            DY778FeedTouchSession *session=[DY778FeedTouchSession new];
            session.touch=touch;session.owner=owner;session.page=DY778GestureObject(owner,@"currentViewController");session.window=window;
            session.origin=[touch locationInView:window];session.bounds=window.bounds;session.safeArea=window.safeAreaInsets;session.hit=touch.view;session.beganTimestamp=touch.timestamp;
            session.upperProfile=DY778GestureProfileOption(YES);session.lowerProfile=DY778GestureProfileOption(NO);
            session.blocked=(previous.touch!=touch && DY778GestureTouchActive(previous.touch)) || touch.phase!=UITouchPhaseBegan ||
                !window || touch.window!=window || pan.numberOfTouches>1 ||
                UIApplication.sharedApplication.applicationState!=UIApplicationStateActive ||
                controller.transitionCoordinator || DY778GestureFlag(owner,@"isSliding") ||
                DY778GestureBlockedTouch(session.hit,root);
            NSUInteger depth=0;
            for (UIViewController *v=DY778GestureTable(owner) ?: session.page;v && depth++<32;v=v.parentViewController)
                if (v.transitionCoordinator) session.blocked=YES;
            objc_setAssociatedObject(owner,&DY778GestureSessionKey,session,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(pan,&DY778GestureSessionKey,session,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    ((void (*)(id,SEL,id,id))DY778GestureOriginalTouch)(owner,selector,gesture,input);
}
static DY778FeedTouchSession *DY778GestureSession(id owner,UIPanGestureRecognizer *pan) {
    DY778FeedTouchSession *current=objc_getAssociatedObject(owner,&DY778GestureSessionKey);
    DY778FeedTouchSession *session=objc_getAssociatedObject(pan,&DY778GestureSessionKey);
    if (session==current) return session;

    if (current && DY778GestureTouchActive(current.touch) && pan.numberOfTouches==1 &&
        pan.view.window==current.window && pan.state<=UIGestureRecognizerStateChanged) {
        CGPoint finger=[current.touch locationInView:current.window],point=[pan locationInView:current.window];
        if (hypot(finger.x-point.x,finger.y-point.y)<=4) {
            objc_setAssociatedObject(pan,&DY778GestureSessionKey,current,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return current;
        }
    }
    return nil;
}
static DY778FeedGestureRegion DY778GestureRegion(id container,id gesture) {
    if (!DY778GestureReady || !DY778Bool(@"playback.splitHorizontalSwipe") || !NSThread.isMainThread ||
        UIApplication.sharedApplication.applicationState!=UIApplicationStateActive ||
        !DY778GestureClass(container,@"AWEFeedContainerViewController") || ![gesture isKindOfClass:UIPanGestureRecognizer.class]) return DY778FeedGestureNative;
    UIPanGestureRecognizer *pan=gesture;
    DY778FeedTouchSession *session=DY778GestureSession(container,pan);
    if (!session.locked) {

        CGPoint delta=[pan translationInView:pan.view.window];
        if (session && DY778GestureTouchActive(session.touch)) {
            CGPoint point=[session.touch locationInView:session.window];
            delta=CGPointMake(point.x-session.origin.x,point.y-session.origin.y);
        }
        if (!isfinite(delta.x) || !isfinite(delta.y) || fabs(delta.x)<2 || fabs(delta.x)<fabs(delta.y)*1.5)
            return DY778FeedGestureNative;
    }
    UIViewController *owner=container;
    UIViewController *page=DY778GestureObject(container,@"currentViewController");
    UIView *root=owner.viewIfLoaded; UIWindow *window=root.window;
    if (session && (session.blocked || !DY778GestureTouchActive(session.touch) || session.owner!=owner ||
        session.page!=page || session.window!=window)) return DY778FeedGestureNative;
    NSUInteger position=0,count=0;

    if (!DY778GestureChannelPosition(container,page,&position,&count) || position+1==count) return DY778FeedGestureNative;
    if (![page isKindOfClass:UIViewController.class] || !window || window!=DY778ActiveWindow() || window.hidden || root.hidden || root.alpha<=.01 ||
        !root.userInteractionEnabled || pan.numberOfTouches>1 ||
        pan.state>(session ? UIGestureRecognizerStateChanged : UIGestureRecognizerStateBegan) ||
        !pan.enabled || !pan.view || pan.view.window!=window ||
        (![pan.view isDescendantOfView:root] && ![root isDescendantOfView:pan.view]) ||
        owner.isBeingDismissed || owner.isMovingFromParentViewController ||
        owner.presentedViewController || (!session && (owner.transitionCoordinator || DY778GestureFlag(owner,@"isSliding"))) ||
        ![page.viewIfLoaded isDescendantOfView:root]) return DY778FeedGestureNative;
    UIViewController *table=DY778GestureTable(container);
    UIViewController *top=DY778TopController(); BOOL found=NO,ownerReached=NO,pageReached=NO; NSUInteger ancestors=0;
    for (UIViewController *v=table ?: page,*child=nil;v && ancestors++<32;child=v,v=v.parentViewController) {
        if (v.presentedViewController || v.isBeingDismissed || v.isMovingFromParentViewController || (!session && v.transitionCoordinator) ||
            DY778GestureFlag(v,@"isShowingFollowGroupSelectionPanel") || DY778GestureFlag(v,@"isShowingFollowGroupPanel") ||
            DY778GestureFlag(v,@"isCommentPanelShowing") || DY778GestureFlag(v,@"isLikeUserPanelShowing") ||
            DY778GestureFlag(v,@"isRelatedVideoPanelShowing")) return DY778FeedGestureNative;
        if ([v isKindOfClass:UINavigationController.class] && child && ((UINavigationController *)v).visibleViewController!=child) return DY778FeedGestureNative;
        if ([v isKindOfClass:UITabBarController.class] && child && ((UITabBarController *)v).selectedViewController!=child) return DY778FeedGestureNative;
        if (v==page) pageReached=YES;
        if (v==owner) ownerReached=YES;
        if (v==top) found=YES;
    }
    if (!found || !ownerReached || !pageReached || DY778GestureFlag(table,@"isCommentPanelShowing")) return DY778FeedGestureNative;
    for (UIView *v=page.viewIfLoaded;v;v=v.superview) {
        if (v.hidden || v.alpha<=.01 || !v.userInteractionEnabled) return DY778FeedGestureNative;
        if (v==root) break;
    }
    id interaction=DY778GestureObject(table,@"currentInteractionController");
    if (DY778GestureFlag(interaction,@"sharePanelShowed") || DY778GestureFlag(interaction,@"isSlidingPorgressSlider")) return DY778FeedGestureNative;
    if (DY778GestureClass(page,@"AFDMultiTabBaseFeedViewController")) {

        id mask=DY778GestureObject(DY778GestureObject(table,@"currentCell"),@"feedTableViewCellMaskView");
        if ([mask isKindOfClass:UIView.class] && [(UIView *)mask superview]) return DY778FeedGestureNative;
    }
    CGPoint translation=[pan translationInView:window],point=[pan locationInView:window];
    CGRect bounds=window.bounds;UIEdgeInsets safeArea=window.safeAreaInsets;
    if (session) {
        point=session.origin;CGPoint current=[session.touch locationInView:window];
        translation=CGPointMake(current.x-point.x,current.y-point.y);bounds=session.bounds;safeArea=session.safeArea;
    } else { point.x-=translation.x;point.y-=translation.y; }
    DY778FeedGestureRegion region=session.locked ? session.region : DY778FeedGestureClassify(CGRectGetWidth(bounds),CGRectGetHeight(bounds),
        safeArea.top,safeArea.bottom,point.x-bounds.origin.x,point.y-bounds.origin.y,translation.x,translation.y);
    if (!session.locked && region!=DY778FeedGestureNative && translation.x<0) {
        BOOL upper=region==DY778FeedGestureTopTabs;
        BOOL profile=session ? (upper ? session.upperProfile : session.lowerProfile) : DY778GestureProfileOption(upper);
        region=profile ? DY778FeedGestureAuthor : DY778FeedGestureTopTabs;
    }
    if (region==DY778FeedGestureTopTabs && translation.x>0 && position==0) return DY778FeedGestureNative;
    UIView *hit=session ? session.hit : [root hitTest:[root convertPoint:point fromView:window] withEvent:nil];
    if (region==DY778FeedGestureNative || DY778GestureBlockedTouch(hit,root)) return DY778FeedGestureNative;
    if (region==DY778FeedGestureAuthor && (!table || ![table.viewIfLoaded isDescendantOfView:page.viewIfLoaded] ||
        table.viewIfLoaded.hidden || table.viewIfLoaded.alpha<=.01)) return DY778FeedGestureNative;
    if (session && !session.locked) { session.region=region;session.locked=YES; }
    return region;
}
static NSUInteger DY778GestureWidthPolicy(id policy,SEL selector,id gesture,id __autoreleasing *reason) {

    if (NSThread.isMainThread && DY778GesturePermissionOwner && gesture==DY778GesturePermissionPan &&
        object_getClass(policy)==NSClassFromString(@"AWEHPLeftSlideToUserController") &&
        DY778GestureObject(policy,@"container")==DY778GesturePermissionOwner &&
        DY778GestureRegion(DY778GesturePermissionOwner,gesture)==DY778FeedGestureAuthor) {
        if (reason) *reason=nil;
        return 1;
    }
    return ((NSUInteger (*)(id,SEL,id,id __autoreleasing *))DY778GestureOriginalWidthPolicy)(policy,selector,gesture,reason);
}
static BOOL DY778GestureAuthorSupported(id container,id gesture) {
    UIViewController *table=DY778GestureTable(container);
    if (!table || !DY778GestureFlag(table,@"canLeftPanToUserProfile") ||
        !DY778GestureCan(table,@"transition_destinatedViewControllerForSlideDirection:gestureRecognizer:","@",@[@"Q",@"@"])) return NO;
    id page=DY778GestureObject(container,@"currentViewController");
    if (!DY778GestureCan(page,@"transition_destinatedViewControllerForSlideDirection:gestureRecognizer:","@",@[@"Q",@"@"])) return NO;
    id model=DY778GestureObject(table,@"currentAweme"),visible=DY778GestureObject(page,@"currentAweme");
    id author=DY778GestureObject(table,@"currentAwemeAuthorID");

    if (!model || (visible && model!=visible)) return NO;
    if (![author isKindOfClass:NSString.class] || ![author length]) {
        if (!DY778GestureFlag(model,@"isLive")) return NO;
        id room=DY778GestureObject(model,@"liveRoomModel");
        author=DY778GestureObject(DY778GestureObject(room,@"owner"),@"userID");
        if (!(([author isKindOfClass:NSString.class] && [author length]) ||
            ([author isKindOfClass:NSNumber.class] && [author longLongValue]>0))) return NO;
    }
    id manager=DY778GestureObject(container,@"controllerManager");
    if (!DY778GestureCan(manager,@"hpCanLeftSlideToUserPageWithPan:reason:","Q",@[@"@",@"^@"])) return NO;
    id reason=nil;
    NSUInteger decision=2;
    id previousOwner=DY778GesturePermissionOwner,previousPan=DY778GesturePermissionPan;
    DY778GesturePermissionOwner=container;DY778GesturePermissionPan=gesture;
    @try { decision=((NSUInteger (*)(id,SEL,id,id __autoreleasing *))objc_msgSend)(manager,
        NSSelectorFromString(@"hpCanLeftSlideToUserPageWithPan:reason:"),gesture,&reason); }
    @catch (__unused NSException *exception) { return NO; }
    @finally { DY778GesturePermissionOwner=previousOwner;DY778GesturePermissionPan=previousPan; }

    return decision<2;
}
static BOOL DY778GestureCanAuthor(id owner,SEL selector,id gesture,id __autoreleasing *reason) {
    DY778FeedGestureRegion region=DY778GestureRegion(owner,gesture);
    if (region==DY778FeedGestureTopTabs) return NO;
    BOOL original=((BOOL (*)(id,SEL,id,id __autoreleasing *))DY778GestureOriginalAuthor)(owner,selector,gesture,reason);
    if (original || region!=DY778FeedGestureAuthor || !DY778GestureAuthorSupported(owner,gesture)) return original;
    if (reason) *reason=nil;
    return YES;
}
static id DY778GestureRoute(id owner,SEL selector,NSUInteger direction,id gesture,id __autoreleasing *reason) {
    DY778FeedGestureRegion region=DY778GestureRegion(owner,gesture);
    if ((direction==4 || direction==8) && region==DY778FeedGestureTopTabs) return nil;
    if (direction==4 && region==DY778FeedGestureAuthor && DY778GestureAuthorSupported(owner,gesture)) {
        id destination=nil;
        @try { destination=((id (*)(id,SEL,NSUInteger,id))objc_msgSend)(DY778GestureObject(owner,@"currentViewController"),
            NSSelectorFromString(@"transition_destinatedViewControllerForSlideDirection:gestureRecognizer:"),direction,gesture); }
        @catch (__unused NSException *exception) {}
        if (destination) { if (reason) *reason=nil; return destination; }
    }
    return ((id (*)(id,SEL,NSUInteger,id,id __autoreleasing *))DY778GestureOriginalRoute)(owner,selector,direction,gesture,reason);
}
static BOOL DY778GestureRightEdge(id scroll,SEL selector,id gesture) {
    id owner=DY778GestureObject(scroll,@"homepageDelegate");
    DY778FeedGestureRegion region=DY778GestureRegion(owner,gesture);
    if (region==DY778FeedGestureTopTabs) return NO;

    if (region==DY778FeedGestureAuthor && [scroll isKindOfClass:UIScrollView.class] &&
        gesture==[(UIScrollView *)scroll panGestureRecognizer] && DY778GestureAuthorSupported(owner,gesture)) return YES;
    return ((BOOL (*)(id,SEL,id))DY778GestureOriginalEdge)(scroll,selector,gesture);
}
static void DY778GestureInstallAvailable(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DY778GestureInstallAvailable(); }); return; }
    if (!DY778Bool(@"playback.splitHorizontalSwipe") || DY778GestureReady) return;
    Class container=NSClassFromString(@"AWEFeedContainerViewController"),scroll=NSClassFromString(@"AWEFeedSlidingScrollView");
    Class widthPolicy=NSClassFromString(@"AWEHPLeftSlideToUserController");
    SEL author=NSSelectorFromString(@"p_canLeftSlideToUserWithPan:reason:");
    SEL route=NSSelectorFromString(@"transition_destinatedViewControllerForSlideDirection:gestureRecognizer:reason:");
    SEL edge=NSSelectorFromString(@"rightEdgePan:");
    SEL permission=NSSelectorFromString(@"hpCanLeftSlideToUserPageWithPan:reason:");
    SEL touch=NSSelectorFromString(@"awe_slidingScrollViewWithPan:shouldReceiveTouch:");

    if (!container || !scroll) return;
    BOOL compatible=DY778GestureClassCan(container,NSStringFromSelector(author),"Bc",@[@"@",@"^@"]) &&
        DY778GestureClassCan(container,NSStringFromSelector(route),"@",@[@"Q",@"@",@"^@"]) &&
        DY778GestureClassCan(scroll,NSStringFromSelector(edge),"Bc",@[@"@"]) &&
        DY778GestureClassCan(widthPolicy,NSStringFromSelector(permission),"Q",@[@"@",@"^@"]) &&
        DY778GestureClassCan(container,NSStringFromSelector(touch),"v",@[@"@",@"@"]);
    if (!compatible) return;
    if (!DY778GestureOriginalAuthor) DY778Hook(container,author,(IMP)DY778GestureCanAuthor,&DY778GestureOriginalAuthor);
    if (!DY778GestureOriginalRoute) DY778Hook(container,route,(IMP)DY778GestureRoute,&DY778GestureOriginalRoute);
    if (!DY778GestureOriginalEdge) DY778Hook(scroll,edge,(IMP)DY778GestureRightEdge,&DY778GestureOriginalEdge);
    if (!DY778GestureOriginalWidthPolicy) DY778Hook(widthPolicy,permission,(IMP)DY778GestureWidthPolicy,&DY778GestureOriginalWidthPolicy);
    if (!DY778GestureOriginalTouch) DY778Hook(container,touch,(IMP)DY778GestureReceiveTouch,&DY778GestureOriginalTouch);
    DY778GestureReady=DY778GestureOriginalAuthor && DY778GestureOriginalRoute && DY778GestureOriginalEdge && DY778GestureOriginalWidthPolicy && DY778GestureOriginalTouch;
}
void DY778InstallFeedGestureHooks(void) {
    static dispatch_once_t once;
    dispatch_once(&once,^{
        [NSNotificationCenter.defaultCenter addObserverForName:DY778PreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            NSString *key=note.userInfo[@"key"];
            if (!key.length || [key isEqual:@"playback.splitHorizontalSwipe"]) DY778GestureInstallAvailable();
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(),^{ DY778GestureInstallAvailable(); });
        }];
    });
    DY778GestureInstallAvailable();
}
