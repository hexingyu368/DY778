// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778FeedPresentation.h"
#import "DY778TabBarStyle.h"
#import "DY778Core.h"
#import <math.h>
#import <stdlib.h>
#import <string.h>
#import <stdatomic.h>

static char DY778FeedGeometryKey;
static char DY778FeedChromeKey;
static char DY778FeedClippingKey;
static char DY778FeedOwnedClippingKey;
static char DY778FeedBarAppearanceKey;
static char DY778FeedPendingLayoutKey;
static char DY778FeedTransitionPendingKey;
static char DY778FeedSettledRefreshKey;
static char DY778FeedDecorationKey;
static char DY778FeedProgressBackingKey;
static char DY778FeedAccessoryOwnerKey;
static char DY778FeedPageRootKey;
static char DY778FeedSurfaceKey;
static char DY778FeedTabSelectionKey;
static char DY778FeedSnapshotKey;
static char DY778FeedAlbumRootKey;
static char DY778FeedLiveHandoffKey;
static NSHashTable<UIView *> *DY778FeedChangedViews;
static NSHashTable<UIView *> *DY778FeedTabBars;
static NSHashTable<UIView *> *DY778FeedSnapshots;
static NSHashTable<UIViewController *> *DY778FeedControllers;
static NSHashTable *DY778FeedProgressObjects;
static NSHashTable *DY778FeedDetailBottomCoordinators;
static NSHashTable<UIView *> *DY778FeedBottomAccessories;
static BOOL DY778FeedRefreshPending;
static BOOL DY778FeedLifecycleRefreshPending;
static BOOL DY778FeedTreeRefreshPending;
static BOOL DY778FeedTreeRefreshNeedsRetry;
static NSUInteger DY778FeedTreeRefreshGeneration;
static atomic_bool DY778FeedFullscreenEnabled;
static IMP DY778FeedOriginalPreference;
static _Thread_local BOOL DY778FeedUpdatingBar;
static _Thread_local BOOL DY778FeedWritingChrome;
static _Thread_local BOOL DY778FeedWritingFrame;
static _Thread_local BOOL DY778FeedWritingClipping;
static _Thread_local BOOL DY778FeedUpdatingProgress;
static _Thread_local BOOL DY778FeedUpdatingController;
static _Thread_local BOOL DY778FeedSurfaceLayoutActive;

@interface DY778FeedGeometry : NSObject
@property(nonatomic, weak) UIView *parent;
@property(nonatomic, weak) UIWindow *window;
@property(nonatomic) CGRect windowBounds;
@property(nonatomic) CGRect original;
@property(nonatomic) CGRect applied;
@end
@implementation DY778FeedGeometry @end

@interface DY778FeedClipping : NSObject
@property(nonatomic) BOOL original;
@property(nonatomic, strong) NSHashTable<UIView *> *owners;
@end
@implementation DY778FeedClipping @end

@interface DY778FeedDecoration : NSObject
@property(nonatomic, weak) UIView *tabBar;
@property(nonatomic, strong) CALayer *originalMask;
@property(nonatomic, strong) CALayer *mask;
@property(nonatomic, weak) UIView *view;
@property(nonatomic, weak) UIView *anchor;
@end
@implementation DY778FeedDecoration @end

@interface DY778FeedSnapshotState : NSObject
@property(nonatomic, weak) UIViewController *controller;
@end
@implementation DY778FeedSnapshotState @end

@interface DY778FeedSurface : NSObject
@property(nonatomic, weak) UIView *root;
@property(nonatomic, weak) UIView *liveStream;
@property(nonatomic) BOOL gradient;
@property(nonatomic) BOOL shifted;
@property(nonatomic) CGAffineTransform originalTransform;
@property(nonatomic) CGAffineTransform appliedTransform;
@end
@implementation DY778FeedSurface @end

@interface DY778FeedRefreshBatch : NSObject
@property(nonatomic, weak) UIWindow *window;
@property(nonatomic, strong) NSMutableArray<UIView *> *pendingViews;
@property(nonatomic) NSUInteger visited;
@property(nonatomic) NSUInteger generation;
@end
@implementation DY778FeedRefreshBatch @end

static void DY778FeedScheduleRefresh(void);
static void DY778FeedLayoutController(UIViewController *controller);
static void DY778FeedUpdateDetailBottom(id coordinator);
static void DY778FeedUpdateBottomAccessory(UIView *view);
static void DY778FeedHideDecoration(UIView *view);
static void DY778FeedUpdatePlayerDecorations(UIViewController *controller);
static BOOL DY778FeedChromeActive(UIView *view);
static void DY778FeedUpdateSnapshot(UIViewController *controller);
static NSMutableSet<NSString *> *DY778FeedInstalledHooks;
static NSHashTable *DY778FeedGuideInstances;
static int DY778FeedKnownClassCount;
static atomic_bool DY778FeedClassInstallScheduled;
static BOOL DY778FeedInstallScheduled;
static BOOL DY778FeedInstallNeedsRetry;
static NSUInteger DY778FeedInstallGeneration;
static NSUInteger DY778FeedCompletedOptions;
static NSUInteger DY778FeedInstallPlanOptions;
static BOOL DY778FeedGuideScanPending;
static char DY778FeedAutoEnableRequestsKey;
static NSHashTable *DY778FeedAutoEnableInstances;
static BOOL DY778FeedLastBlockAutoLive;
static BOOL DY778FeedHideLiveTip;
static char DY778FeedTipMaskKey, DY778FeedGuidePartsKey;
static NSHashTable<UIView *> *DY778FeedMaskedTips;
static _Thread_local __unsafe_unretained id DY778FeedAutoEnableRefreshObject;
static _Thread_local SEL DY778FeedAutoEnableRefreshSelector;
static void DY778FeedScheduleAvailableClassInstall(void);
static void DY778FeedInstallAvailableClasses(void);
static void DY778FeedStartWindowRefresh(UIWindow *window, BOOL forceRetry);
static void DY778FeedProcessWindowRefreshBatch(DY778FeedRefreshBatch *batch);
static void DY778FeedRefreshVisibleControllers(UIWindow *window);
static dispatch_queue_t DY778FeedHookInstallQueue(void);

static dispatch_queue_t DY778FeedHookInstallQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("com.dy778.feed-hook-install",
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_UTILITY,0));
    });
    return queue;
}

static NSMutableDictionary *DY778FeedCapabilities;
static NSArray *DY778FeedCachedGuideNames;
static NSString *DY778FeedCapabilityIdentity;
static NSURL *DY778FeedCapabilityURL;
static BOOL DY778FeedCapabilityLoaded;
static BOOL DY778FeedCapabilityDirty;
static NSUInteger DY778FeedCapabilityHits;
static NSMutableArray<void (^)(void)> *DY778FeedInstallWork;
static NSUInteger DY778FeedInstallWorkIndex;
static NSUInteger DY778FeedInstallWorkOptions;
static double DY778FeedLongestInstallSlice;
static NSString *DY778FeedCapabilityFingerprint(void) {
    NSBundle *app=NSBundle.mainBundle;
    return [NSString stringWithFormat:@"plan-6|%@|%@|%@|%@",app.bundleIdentifier ?: @"",
        [app objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"",
        [app objectForInfoDictionaryKey:@"CFBundleVersion"] ?: @"",NSProcessInfo.processInfo.operatingSystemVersionString];
}
static void DY778FeedLoadCapabilities(void) {
    if (DY778FeedCapabilityLoaded) return;
    DY778FeedCapabilityLoaded=YES; DY778FeedCapabilities=[NSMutableDictionary new];
    DY778FeedCapabilityIdentity=DY778FeedCapabilityFingerprint();
    NSURL *base=[NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    if (!DY778FeedCapabilityURL) DY778FeedCapabilityURL=[[base URLByAppendingPathComponent:@"DY778/FeedAdaptation" isDirectory:YES] URLByAppendingPathComponent:@"manifest.plist"];
    NSNumber *size=nil; [DY778FeedCapabilityURL getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
    if (!size || size.unsignedLongLongValue>512*1024) return;
    NSDictionary *record=[NSDictionary dictionaryWithContentsOfURL:DY778FeedCapabilityURL];
    if (![record isKindOfClass:NSDictionary.class] || ![record[@"identity"] isEqual:DY778FeedCapabilityIdentity]) return;
    NSDictionary *classes=record[@"classes"];
    if (![classes isKindOfClass:NSDictionary.class] || classes.count>512) return;
    for (NSString *name in classes) {
        NSDictionary *methods=classes[name];
        if (![name isKindOfClass:NSString.class] || ![methods isKindOfClass:NSDictionary.class] || methods.count>256) continue;
        NSMutableDictionary *valid=[NSMutableDictionary new];
        for (NSString *selector in methods)
            if ([selector isKindOfClass:NSString.class] && [methods[selector] isKindOfClass:NSString.class]) valid[selector]=methods[selector];
        DY778FeedCapabilities[name]=valid;
    }
    NSArray *guides=record[@"guide_classes"];
    if ([guides isKindOfClass:NSArray.class] && guides.count<512) {
        NSMutableArray *valid=[NSMutableArray new];
        for (id name in guides) if ([name isKindOfClass:NSString.class]) [valid addObject:name];
        DY778FeedCachedGuideNames=valid;
    }
}
static void DY778FeedSaveCapabilities(void) {
    if (!DY778FeedCapabilityDirty || !DY778FeedCapabilityURL) return;
    DY778FeedCapabilityDirty=NO;
    [NSFileManager.defaultManager createDirectoryAtURL:DY778FeedCapabilityURL.URLByDeletingLastPathComponent
        withIntermediateDirectories:YES attributes:nil error:nil];
    NSMutableDictionary *record=[@{@"identity":DY778FeedCapabilityIdentity,@"classes":DY778FeedCapabilities,
        @"cache_hits":@(DY778FeedCapabilityHits),@"max_install_slice_ms":@(DY778FeedLongestInstallSlice*1000)} mutableCopy];
    if (DY778FeedCachedGuideNames) record[@"guide_classes"]=DY778FeedCachedGuideNames;
    [record writeToURL:DY778FeedCapabilityURL atomically:YES];
}
static Method DY778FeedCachedMethod(Class cls, SEL selector) {
    if (!cls || !selector) return NULL;
    DY778FeedLoadCapabilities();
    NSString *name=NSStringFromClass(cls), *key=NSStringFromSelector(selector);
    NSMutableDictionary *methods=DY778FeedCapabilities[name];
    if ([methods[key] isEqual:@""]) { DY778FeedCapabilityHits++; return NULL; }
    Method method=class_getInstanceMethod(cls,selector);
    NSString *encoding=method ? [NSString stringWithUTF8String:method_getTypeEncoding(method)] : @"";
    if (!methods) { methods=[NSMutableDictionary new]; DY778FeedCapabilities[name]=methods; }
    if (![methods[key] isEqual:encoding]) { methods[key]=encoding; DY778FeedCapabilityDirty=YES; }
    return method;
}
static void DY778FeedQueueInstall(void (^work)(void)) {
    if (DY778FeedInstallWork) [DY778FeedInstallWork addObject:[work copy]];
    else work();
}

static BOOL DY778FeedMethodMatches(Method method, BOOL booleanResult) {
    if (!method || method_getNumberOfArguments(method) != 2) return NO;
    char *type = method_copyReturnType(method);
    const char *result = type;
    while (result && *result && strchr("rnNoORV", *result)) result++;
    BOOL matches = result && (booleanResult ?
        (!strcmp(result, "B") || !strcmp(result, "c")) : !strcmp(result, "v"));
    free(type);
    return matches;
}

static void DY778FeedStopAutoEntry(id element) {
    for (NSString *key in @[@"autoEnterTimer", @"autoEnterNewTimer"]) {
        id timer = DY778Read(element, key);
        if ([timer isKindOfClass:NSTimer.class]) [timer invalidate];
    }
    for (NSString *name in @[@"p_stopNewAutoEnter", @"invalidNewEnterTimer", @"removeAutoEnterAnimationView"]) {
        SEL selector = NSSelectorFromString(name);
        if (DY778FeedMethodMatches(class_getInstanceMethod(object_getClass(element), selector), NO))
            ((void (*)(id, SEL))objc_msgSend)(element, selector);
    }
}

static BOOL DY778FeedIsClass(id object, NSString *name) {
    Class cls = NSClassFromString(name);
    return cls && [object isKindOfClass:cls];
}

static NSArray<NSString *> *DY778FeedPageClasses(void) {
    static NSArray *names;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        names = @[@"AWEDPlayerFeedPlayerViewController", @"AWEAwemePlayVideoViewController",
            @"AWEDPlayerViewController_Merge", @"AWEPlayVideoViewController", @"AWEImageAwemeDisplayViewController",
            @"AWEFeedTableViewController", @"AWEAwemeDetailTableViewController", @"AWEFeedCellViewController",
            @"AWEAwemeDetailCellViewController", @"AWEPlayInteractionViewController",
            @"AWELiveNewPreStreamViewController", @"AWEFeedLiveMultiTabPreviewStreamViewController",
            @"AWEStoryPlayerViewController", @"_TtC19AWEMultiContentImpl32RichContentNewListViewController"];
    });
    return names;
}

static BOOL DY778FeedPageController(id controller) {
    for (NSString *name in DY778FeedPageClasses())
        if (DY778FeedIsClass(controller, name)) return YES;
    return NO;
}

static UIViewController *DY778FeedControllerForView(UIView *view) {
    UIResponder *responder = view;
    for (NSUInteger depth = 0; responder && depth < 48; depth++, responder = responder.nextResponder)
        if ([responder isKindOfClass:UIViewController.class]) return (UIViewController *)responder;
    return nil;
}

static BOOL DY778FeedLiveHandoffActive(UIViewController *controller) {
    if (!controller || !DY778FeedIsClass(controller,@"AWELiveNewPreStreamViewController")) return NO;
    return objc_getAssociatedObject(controller,&DY778FeedLiveHandoffKey)!=nil ||
        [DY778Read(controller,@"willEnterLiveRoom") boolValue] || [DY778Read(controller,@"roomEntered") boolValue] ||
        [DY778Read(DY778Read(controller,@"pageContext"),@"roomEntered") boolValue];
}

static BOOL DY778FeedRichController(id controller) {
    return DY778FeedIsClass(controller,@"_TtC19AWEMultiContentImpl32RichContentNewListViewController");
}

static BOOL DY778FeedAlbumShrunk(UIViewController *controller) {

    for (NSUInteger depth=0;controller && depth<16;depth++,controller=controller.parentViewController) {
        if (!DY778FeedRichController(controller)) continue;
        SEL selector=NSSelectorFromString(@"getShrinkState:");
        Method method=class_getInstanceMethod(object_getClass(controller),selector);
        if (!method) return NO;
        NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
        const char *result=signature.methodReturnType;
        if (signature.numberOfArguments!=3 || (strcmp(result,"B") && strcmp(result,"c")) ||
            strcmp([signature getArgumentTypeAtIndex:2],@encode(UIEdgeInsets *))) return NO;
        UIEdgeInsets insets={0};
        return ((BOOL (*)(id,SEL,UIEdgeInsets *))objc_msgSend)(controller,selector,&insets);
    }
    return NO;
}

static NSArray<NSValue *> *DY778FeedRouteStorage(Class cls) {
    static NSMapTable *cache;
    if (!cache) cache=[NSMapTable strongToStrongObjectsMapTable];
    NSArray *stored=[cache objectForKey:cls];
    if (stored) return stored;
    NSMutableArray *slots=[NSMutableArray new];
    for (NSString *key in @[@"referString",@"enterFrom",@"scene"]) {
        for (NSString *name in @[[@"_" stringByAppendingString:key],key]) {
            Ivar ivar=class_getInstanceVariable(cls,name.UTF8String);
            const char *type=ivar ? ivar_getTypeEncoding(ivar) : NULL;
            if (!type || type[0]!='@' || type[1]=='?') continue;
            [slots addObject:[NSValue valueWithPointer:ivar]];
            break;
        }
    }
    stored=slots.copy; [cache setObject:stored forKey:cls];
    return stored;
}

static BOOL DY778FeedNormalContext(UIViewController *controller) {
    if (!controller) return NO;
    UIViewController *child = controller;
    for (NSUInteger depth = 0; controller && depth < 32; depth++, controller = controller.parentViewController) {
        NSString *name = NSStringFromClass(controller.class);
        for (NSString *part in @[@"Search", @"Comment", @"Panel", @"Mini", @"FloatWindow", @"RemoteFeed", @"LiveRoom", @"Audience", @"PureMode", @"ImageBrowser", @"PhotoBrowser", @"Landscape", @"VideoEdit"]) {
            if ([part isEqualToString:@"Panel"] && [name isEqualToString:@"AWEMixVideoPanelDetailTableViewController"] &&
                ![DY778Read(controller, @"isShowingRelatedMixViewController") boolValue]) continue;
            if ([name rangeOfString:part options:NSCaseInsensitiveSearch].location != NSNotFound) return NO;
        }

        for (NSValue *slot in DY778FeedRouteStorage(object_getClass(controller))) {
            id source=object_getIvar(controller,(Ivar)slot.pointerValue);
            if ([source isKindOfClass:NSString.class] &&
                ([source rangeOfString:@"search" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                 [source isEqualToString:@"co_play_watch"])) return NO;
        }
        if ([controller isKindOfClass:UINavigationController.class] &&
            ((UINavigationController *)controller).visibleViewController != child) return NO;
        if ([controller isKindOfClass:UITabBarController.class] &&
            ((UITabBarController *)controller).selectedViewController != child) return NO;
        child = controller;
    }
    return controller==nil;
}

static BOOL DY778FeedTransitionContext(UIViewController *controller) {
    if (!controller) return NO;
    for (NSUInteger depth=0; controller && depth<32; depth++, controller=controller.parentViewController) {
        NSString *name=NSStringFromClass(controller.class);
        for (NSString *part in @[@"Search", @"CommentPanel", @"Mini", @"FloatWindow", @"RemoteFeed", @"LiveRoom", @"Audience"]) {
            if ([name rangeOfString:part options:NSCaseInsensitiveSearch].location!=NSNotFound) return NO;
        }
    }
    return YES;
}

static UIViewController *DY778FeedDetailOwnerForView(UIView *view) {

    for (UIView *ancestor=view; ancestor && ancestor!=view.window; ancestor=ancestor.superview) {
        UIResponder *responder=ancestor.nextResponder;
        if (![responder isKindOfClass:UIViewController.class]) continue;
        UIViewController *controller=(UIViewController *)responder;
        for (NSUInteger depth=0; controller && depth<32; depth++, controller=controller.parentViewController) {
            if (DY778FeedIsClass(controller,@"AWEAwemeDetailTableViewController") ||
                DY778FeedIsClass(controller,@"AWEAwemeDetailCellViewController")) return controller;
            NSString *name=NSStringFromClass(controller.class);
            if ([name rangeOfString:@"CommentPanel" options:NSCaseInsensitiveSearch].location!=NSNotFound ||
                [name rangeOfString:@"Search" options:NSCaseInsensitiveSearch].location!=NSNotFound) return nil;
        }
    }
    return nil;
}

static BOOL DY778FeedVisible(UIView *view) {
    if (!view.window || view.window != DY778ActiveWindow()) return NO;
    for (UIView *ancestor = view; ancestor; ancestor = ancestor.superview)
        if (ancestor.hidden || ancestor.alpha < .01) return NO;
    return YES;
}

static BOOL DY778FeedCoveredByModal(UIViewController *controller) {
    UIWindow *window=DY778ActiveWindow();
    for (UIViewController *owner=controller; owner; owner=owner.parentViewController) {
        UIViewController *presented=owner.presentedViewController;
        for (NSUInteger depth=0; presented && depth<8; depth++,presented=presented.presentedViewController) {
            if (presented==controller || [presented isBeingDismissed] || ![presented isViewLoaded]) continue;
            if (presented.view.window==window && window) return YES;
        }
    }
    return NO;
}

static BOOL DY778FeedCanExpand(UIView *view) {
    if (!DY778FeedFullscreenEnabled || !NSThread.isMainThread ||
        UIApplication.sharedApplication.applicationState!=UIApplicationStateActive || !view.window) return NO;
    UIWindow *window = view.window;
    for (UIView *ancestor=view;ancestor && ancestor!=window;ancestor=ancestor.superview) {
        if (DY778FeedIsClass(ancestor,@"AFDSlidesView") &&
            ([DY778Read(ancestor,@"isPinching") boolValue] || [DY778Read(ancestor,@"albumContentShrink") boolValue])) return NO;
        CGAffineTransform t=ancestor.transform;

        if (!isfinite(t.tx) || fabs(t.a-1)>.001 || fabs(t.d-1)>.001 ||
            fabs(t.b)>.001 || fabs(t.c)>.001 || fabs(t.ty)>1) return NO;
    }
    UIViewController *owner=DY778FeedControllerForView(view);
    if (DY778FeedLiveHandoffActive(owner)) return NO;

    if (owner.transitionCoordinator || owner.navigationController.transitionCoordinator) return NO;
    return DY778FeedVisible(view) && CGRectGetHeight(window.bounds) > CGRectGetWidth(window.bounds) &&
        DY778FeedNormalContext(owner) && !DY778FeedAlbumShrunk(owner);
}

static BOOL DY778FeedHorizontalPage(UIView *view) {
    if (!DY778FeedFullscreenEnabled || !NSThread.isMainThread || !DY778FeedVisible(view)) return NO;
    UIWindow *window=view.window;
    if (CGRectGetWidth(window.bounds)>=CGRectGetHeight(window.bounds)) return NO;
    UIViewController *owner=DY778FeedControllerForView(view);
    if (!DY778FeedPageController(owner) || !DY778FeedTransitionContext(owner)) return NO;
    UIView *root=owner.viewIfLoaded;
    if (!root.window) return NO;
    CGRect frame=[root convertRect:root.bounds toView:window];
    BOOL translated=fabs(CGRectGetMinX(frame)-CGRectGetMinX(window.bounds))>1;
    for (UIView *v=view; v && v!=window; v=v.superview) {
        CGAffineTransform t=v.transform;
        if (fabs(t.a-1)>.001 || fabs(t.d-1)>.001 || fabs(t.b)>.001 || fabs(t.c)>.001 || fabs(t.ty)>1) return NO;
        if (fabs(t.tx)>1) translated=YES;
    }
    if (!translated && !owner.transitionCoordinator) return NO;
    return fabs(CGRectGetWidth(frame)-CGRectGetWidth(window.bounds))<=2 &&
        CGRectGetMaxX(frame)>CGRectGetMinX(window.bounds) && CGRectGetMinX(frame)<CGRectGetMaxX(window.bounds);
}

static BOOL DY778FeedResumingProgressPage(UIView *anchor) {
    if (!DY778FeedFullscreenEnabled || !NSThread.isMainThread) return NO;
    UIWindow *window=anchor.window;
    if (!window || CGRectGetHeight(window.bounds)<=CGRectGetWidth(window.bounds)) return NO;
    UIWindow *active=DY778ActiveWindow();
    if (active && (active!=window || UIApplication.sharedApplication.applicationState==UIApplicationStateActive)) return NO;
    UIViewController *owner=DY778FeedControllerForView(anchor);
    if (!DY778FeedNormalContext(owner)) return NO;
    for (UIViewController *page=owner; page; page=page.parentViewController)
        if (DY778FeedPageController(page)) return YES;
    return NO;
}

static BOOL DY778FeedProgressActive(UIView *anchor) {
    return DY778FeedCanExpand(anchor) || DY778FeedHorizontalPage(anchor) || DY778FeedResumingProgressPage(anchor);
}

static CGRect DY778FeedNativeFrame(UIView *view) {
    DY778FeedGeometry *saved = objc_getAssociatedObject(view, &DY778FeedGeometryKey);
    if (saved && saved.parent == view.superview && saved.window == view.window &&
        CGRectEqualToRect(saved.windowBounds, view.window.bounds) && CGRectEqualToRect(saved.applied, view.frame))
        return saved.original;
    return view.frame;
}

static void DY778FeedRememberFrame(UIView *view, CGRect original, CGRect applied) {
    if (CGRectEqualToRect(original, applied)) return;
    DY778FeedGeometry *saved = [DY778FeedGeometry new];
    saved.parent = view.superview;
    saved.window = view.window;
    saved.windowBounds = view.window.bounds;
    saved.original = original;
    saved.applied = applied;
    objc_setAssociatedObject(view, &DY778FeedGeometryKey, saved, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [DY778FeedChangedViews addObject:view];
}

static void DY778FeedApplyFrame(UIView *view, CGRect frame) {
    if (!view || CGRectEqualToRect(view.frame, frame)) return;
    CGRect original = DY778FeedNativeFrame(view);
    DY778FeedRememberFrame(view, original, frame);
    BOOL writing=DY778FeedWritingFrame;
    DY778FeedWritingFrame=YES;
    @try { [UIView performWithoutAnimation:^{ view.frame=frame; [view setNeedsLayout]; }]; }
    @finally { DY778FeedWritingFrame=writing; }
}

static void DY778FeedRestoreFrame(UIView *view) {
    DY778FeedGeometry *saved = objc_getAssociatedObject(view, &DY778FeedGeometryKey);
    if (!saved) return;
    CGRect original = DY778FeedNativeFrame(view);
    objc_setAssociatedObject(view, &DY778FeedGeometryKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (CGRectEqualToRect(original, view.frame)) return;
    BOOL writing=DY778FeedWritingFrame;
    DY778FeedWritingFrame=YES;
    @try { [UIView performWithoutAnimation:^{ view.frame=original; [view setNeedsLayout]; }]; }
    @finally { DY778FeedWritingFrame=writing; }
}

static CGRect DY778FeedPageCanvas(UIView *view) {
    UIWindow *window=view.window;
    CGRect canvas=window.bounds;
    UIView *page=nil;
    for (UIView *ancestor=view;ancestor && ancestor!=window;ancestor=ancestor.superview) {
        if (DY778FeedIsClass(ancestor,@"AWEFeedTableView") || DY778FeedIsClass(ancestor,@"AWEAwemeDetailTableView")) {
            CGRect viewport=[ancestor convertRect:ancestor.bounds toView:window];
            CGRect pageFrame=[page convertRect:page.bounds toView:window];
            CGFloat top=CGRectGetMinY(viewport)-CGRectGetMinY(window.bounds);
            if (!page || !DY778FeedCanExpand(ancestor) ||
                fabs(CGRectGetWidth(viewport)-CGRectGetWidth(canvas))>1 ||
                top< -1 || top>window.safeAreaInsets.top+64 ||
                CGRectGetHeight(viewport)<CGRectGetHeight(canvas)*.65 ||
                CGRectGetHeight(pageFrame)<CGRectGetHeight(viewport)*.65) return canvas;
            canvas.origin.x=CGRectGetMinX(viewport);
            canvas.origin.y=CGRectGetMinY(pageFrame);
            canvas.size.height=CGRectGetMaxY(window.bounds)-CGRectGetMinY(viewport);
            return canvas;
        }
        UIResponder *owner=ancestor.nextResponder;
        if ([owner isKindOfClass:UIViewController.class] && DY778FeedPageController(owner)) {
            page=ancestor;
            CGRect viewport=[ancestor convertRect:ancestor.bounds toView:window];
            if (fabs(CGRectGetWidth(viewport)-CGRectGetWidth(canvas))<=1) canvas.origin.x=CGRectGetMinX(viewport);
        }
    }
    return canvas;
}

static CGRect DY778FeedViewportFrame(UIView *view, CGRect requested) {
    if (!view.superview || !DY778FeedCanExpand(view)) return requested;
    UIWindow *window = view.window;
    CGRect inWindow = [view.superview convertRect:requested toView:window];
    CGRect canvas=DY778FeedPageCanvas(view);
    CGFloat height = CGRectGetHeight(window.bounds), width = CGRectGetWidth(window.bounds);
    CGFloat top = CGRectGetMinY(inWindow) - CGRectGetMinY(canvas);
    CGFloat gap = CGRectGetMaxY(canvas) - CGRectGetMaxY(inWindow);
    if (!isfinite(gap) || gap < -1 || gap > 192 || top < -1 || top > window.safeAreaInsets.top + 64 ||
        fabs(CGRectGetMinX(inWindow) - CGRectGetMinX(canvas)) > 1 ||
        fabs(CGRectGetWidth(inWindow) - width) > 1 || CGRectGetHeight(inWindow) < height * .65) return requested;
    CGRect full = inWindow;
    full.size.height = CGRectGetMaxY(canvas) - CGRectGetMinY(full);
    return [view.superview convertRect:full fromView:window];
}

static void DY778FeedReleaseClipping(UIView *root, UIView *view) {
    DY778FeedClipping *saved = objc_getAssociatedObject(view, &DY778FeedClippingKey);
    if (!saved) return;
    [saved.owners removeObject:root];
    if (saved.owners.count) return;
    objc_setAssociatedObject(view, &DY778FeedClippingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view.layer, &DY778FeedClippingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!view.clipsToBounds) view.clipsToBounds = saved.original;
}

static void DY778FeedRestoreClipping(UIView *root) {
    NSHashTable<UIView *> *owned = objc_getAssociatedObject(root, &DY778FeedOwnedClippingKey);
    for (UIView *view in owned.allObjects) DY778FeedReleaseClipping(root, view);
    objc_setAssociatedObject(root, &DY778FeedOwnedClippingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void DY778FeedAllowMediaOverflow(UIView *root, CGRect canvas) {

    NSMutableArray<UIView *> *needed = [NSMutableArray new];
    UIView *ancestor = root;
    for (NSUInteger depth = 0; ancestor && ancestor != root.window && depth < 24; depth++, ancestor = ancestor.superview) {
        CGRect bounds = [ancestor convertRect:ancestor.bounds toView:root.window];
        if (CGRectGetMaxY(bounds) >= CGRectGetMaxY(canvas) - .5) continue;
        if (ancestor.clipsToBounds || objc_getAssociatedObject(ancestor, &DY778FeedClippingKey)) [needed addObject:ancestor];
    }
    NSHashTable<UIView *> *owned = objc_getAssociatedObject(root, &DY778FeedOwnedClippingKey);
    for (UIView *view in owned.allObjects) {
        if ([needed containsObject:view]) continue;
        DY778FeedReleaseClipping(root, view);
        [owned removeObject:view];
    }
    if (!owned && needed.count) {
        owned = [NSHashTable weakObjectsHashTable];
        objc_setAssociatedObject(root, &DY778FeedOwnedClippingKey, owned, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [DY778FeedChangedViews addObject:root];
    }
    for (UIView *view in needed) {
        DY778FeedClipping *saved = objc_getAssociatedObject(view, &DY778FeedClippingKey);
        if (!saved) {
            saved = [DY778FeedClipping new];
            saved.original = view.clipsToBounds;
            saved.owners = [NSHashTable weakObjectsHashTable];
            objc_setAssociatedObject(view, &DY778FeedClippingKey, saved, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(view.layer, &DY778FeedClippingKey, saved, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        [saved.owners addObject:root];
        [owned addObject:view];
        BOOL writing = DY778FeedWritingClipping;
        DY778FeedWritingClipping = YES;
        @try { view.clipsToBounds = NO; }
        @finally { DY778FeedWritingClipping = writing; }
    }
}

static BOOL DY778FeedIsVideoRenderer(UIView *view) {
    return DY778FeedIsClass(view,@"TTPlayerView") || DY778FeedIsClass(view,@"TTPlayerView2") || DY778FeedIsClass(view,@"TVLPlayerView");
}

static UIView *DY778FeedRenderRoot(UIView *view, UIView *root) {
    if (view!=root || !DY778FeedIsVideoRenderer(view)) return root;
    for (UIView *v=view.superview; v && v!=view.window; v=v.superview) {
        if (DY778FeedIsClass(v,@"AWEAwemeDetailTableViewCell")) return v;
        if ([v isKindOfClass:UITableView.class]) break;
    }
    return root;
}

static void DY778FeedTrackSurface(UIView *view, UIView *root, BOOL gradient) {
    if (![view isKindOfClass:UIView.class] || !root || view==root) return;
    DY778FeedSurface *surface=objc_getAssociatedObject(view,&DY778FeedSurfaceKey);
    if (!surface) {
        surface=[DY778FeedSurface new];
        objc_setAssociatedObject(view,&DY778FeedSurfaceKey,surface,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (surface.root!=root) {

        DY778FeedRestoreFrame(view);
        DY778FeedRestoreClipping(view);
        surface.liveStream=nil;
    }
    surface.root=root;
    surface.gradient=gradient;
}

static BOOL DY778FeedLiveControlHost(UIView *view) {
    if (![view isKindOfClass:UIView.class]) return NO;
    UIView *stream=((DY778FeedSurface *)objc_getAssociatedObject(view,&DY778FeedSurfaceKey)).liveStream;
    if (!stream) return NO;
    if (view==stream) return YES;

    for (NSString *key in @[@"controlContainer",@"leftContainer",@"centerContainer",@"bottomContainer",@"contentContainer"]) {
        id part=DY778Read(stream,key);
        if ([part isKindOfClass:UIView.class] && (part==view || [part isDescendantOfView:view])) return YES;
    }
    return NO;
}

static BOOL DY778FeedRoomIsComposed(id room) {
    return room && ([DY778Read(room,@"isMultiPKOnGoing") boolValue] ||
        [DY778Read(room,@"isPKOnGoing") boolValue] || [DY778Read(room,@"withLinkmic") boolValue] ||
        [DY778Read(room,@"liveTypeLinkmic") boolValue] || [DY778Read(room,@"linkerMap_Count") unsignedIntegerValue]>1);
}

static BOOL DY778FeedLiveNativeLayout(UIView *stream, UIView *writingView, CGRect requested) {
    UIViewController *owner=DY778FeedControllerForView(stream);
    while (owner && !DY778FeedIsClass(owner,@"AWELiveNewPreStreamViewController"))
        owner=owner.parentViewController;
    if (DY778FeedLiveHandoffActive(owner)) return YES;
    id model=DY778Read(owner,@"viewModel");
    if ([DY778Read(model,@"isPkOrMultiLink") boolValue] ||
        [DY778Read(model,@"isPKOrMultilinkerScene") boolValue] ||
        [DY778Read(model,@"isUserLinkMicRoom") boolValue]) return YES;
    id room=DY778Read(model,@"room"), streamRoom=DY778Read(stream,@"room");
    if (DY778FeedRoomIsComposed(room) || (streamRoom!=room && DY778FeedRoomIsComposed(streamRoom))) return YES;
    id users=DY778Read(DY778Read(model,@"interactListModel"),@"users");
    if ([users isKindOfClass:NSArray.class] && [users count]>1) return YES;
    UIView *player=DY778Read(stream,@"streamPlayerView");
    if (![player isKindOfClass:UIView.class] || player==stream || ![player isDescendantOfView:stream]) return NO;
    CGRect native=player==writingView ? requested : DY778FeedNativeFrame(player);
    if (CGRectGetHeight(native)<=0 || CGRectGetWidth(native)<=0) return NO;
    CGRect frame=[player.superview convertRect:native toView:stream];
    CGRect bounds=stream.bounds;

    return CGRectGetMinX(frame)>CGRectGetMinX(bounds)+1 || CGRectGetMaxX(frame)<CGRectGetMaxX(bounds)-1 ||
        CGRectGetMinY(frame)>CGRectGetMinY(bounds)+1 || CGRectGetMaxY(frame)<CGRectGetMaxY(bounds)-1;
}

static UIView *DY778FeedLiveStreamForSurface(UIView *view) {
    UIView *namedStream=((DY778FeedSurface *)objc_getAssociatedObject(view,&DY778FeedSurfaceKey)).liveStream;
    if (namedStream && [view isDescendantOfView:namedStream]) return namedStream;
    if (!DY778FeedIsVideoRenderer(view)) return nil;
    for (UIView *stream=view.superview; stream; stream=stream.superview) {
        if (!DY778FeedIsClass(stream,@"AWELivePreStreamView") &&
            !DY778FeedIsClass(stream,@"AWELivePreStream4LayerContainerView")) continue;
        UIView *player=DY778Read(stream,@"streamPlayerView");
        if ([player isKindOfClass:UIView.class] && [view isDescendantOfView:player]) return stream;
    }
    return nil;
}

static void DY778FeedRestoreRendererDrawables(UIView *render) {
    if (!DY778FeedIsVideoRenderer(render)) return;
    for (UIView *child in render.subviews)
        if (DY778FeedIsClass(child,@"TTMetalViewVP")) DY778FeedRestoreFrame(child);
}

static void DY778FeedFillMediaPath(UIView *content, UIView *root) {

    if (![content isKindOfClass:UIView.class] || !root) return;
    root=DY778FeedRenderRoot(content,root);
    if (content.superview && ![content isDescendantOfView:root]) return;
    DY778FeedTrackSurface(content,root,NO);
    UIView *stream=DY778FeedLiveStreamForSurface(content);
    if (stream) ((DY778FeedSurface *)objc_getAssociatedObject(content,&DY778FeedSurfaceKey)).liveStream=stream;
    if (DY778FeedLiveControlHost(content) || (stream && DY778FeedLiveNativeLayout(stream,nil,(CGRect){0}))) {
        DY778FeedRestoreRendererDrawables(content);
        DY778FeedRestoreFrame(content); DY778FeedRestoreClipping(content); return;
    }
    if (![content isKindOfClass:UIView.class] || content == root || ![content isDescendantOfView:root] ||
        !root.superview || !DY778FeedCanExpand(root)) return;

    NSMutableArray<UIView *> *pending = [content.subviews mutableCopy];
    NSUInteger visited = 0;
    while (pending.count && visited++ < 256) {
        UIView *child = pending.lastObject;
        [pending removeLastObject];
        UIResponder *owner = child.nextResponder;
        if ([owner isKindOfClass:UIViewController.class] && ((UIViewController *)owner).viewIfLoaded == child &&
            (DY778FeedIsClass(owner, @"AWEDPlayerFeedPlayerViewController") ||
             DY778FeedIsClass(owner, @"AWEDPlayerViewController_Merge"))) {
            DY778FeedRestoreFrame(content);
            DY778FeedRestoreClipping(content);
            objc_setAssociatedObject(content,&DY778FeedSurfaceKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return;
        }
        [pending addObjectsFromArray:child.subviews];
    }
    CGRect original = DY778FeedNativeFrame(content);
    CGRect target = DY778FeedViewportFrame(content, original);
    CGRect canvas = [content.superview convertRect:target toView:content.window];
    if (fabs(CGRectGetMaxY(canvas) - CGRectGetMaxY(DY778FeedPageCanvas(content))) > 1) {
        DY778FeedRestoreFrame(content);
        DY778FeedRestoreClipping(content);
        return;
    }
    DY778FeedApplyFrame(content, target);
    DY778FeedAllowMediaOverflow(content, canvas);
}

static void DY778FeedFillRenderer(UIView *render) {
    DY778FeedGeometry *geometry=objc_getAssociatedObject(render,&DY778FeedGeometryKey);
    if (!geometry || !DY778FeedCanExpand(render) || !DY778FeedIsVideoRenderer(render)) {
        DY778FeedRestoreRendererDrawables(render);
        return;
    }
    CGFloat originalHeight=CGRectGetHeight(geometry.original), height=CGRectGetHeight(render.bounds);
    if (originalHeight<=0 || height<=originalHeight+1) return;

    for (UIView *child in render.subviews) {
        if (!DY778FeedIsClass(child,@"TTMetalViewVP") || !CGAffineTransformIsIdentity(child.transform)) continue;
        CGRect native=DY778FeedNativeFrame(child);
        if (fabs(native.origin.y)>1 || fabs(native.size.height-originalHeight)>1 ||
            native.size.width+1<render.bounds.size.width ||
            fabs(CGRectGetMidX(native)-CGRectGetMidX(render.bounds))>1) continue;
        CGFloat width=native.size.width*height/originalHeight;
        DY778FeedApplyFrame(child,CGRectMake(CGRectGetMidX(render.bounds)-width/2,0,width,height));
    }
}

static BOOL DY778FeedAlbumSurface(UIView *view) {
    return DY778FeedIsClass(view,@"AFDImageContentView") ||
        DY778FeedIsClass(view,@"_TtC23BDMultiContentContainer16ImageContentView") ||
        DY778FeedIsClass(view,@"_TtC23BDMultiContentContainer20LivePhotoContentView");
}

static void DY778FeedFillAlbumMedia(UIView *container, UIView *root) {
    if (!container || !root || ![container isDescendantOfView:root]) return;

    NSMutableArray<UIView *> *pending=[NSMutableArray arrayWithObject:container];
    NSUInteger visited=0;
    while (pending.count && visited++<160) {
        UIView *view=pending.lastObject; [pending removeLastObject];
        if (DY778FeedAlbumSurface(view)) {
            if (DY778FeedCanExpand(view)) DY778FeedFillMediaPath(view,root);
            else { DY778FeedRestoreFrame(view); DY778FeedRestoreClipping(view); }
            continue;
        }
        UIResponder *owner=view.nextResponder;
        if (view!=container && [owner isKindOfClass:UIViewController.class] &&
            ((UIViewController *)owner).viewIfLoaded==view && !DY778FeedPageController(owner)) continue;
        [pending addObjectsFromArray:view.subviews];
    }
}

static void DY778FeedRestoreGradient(UIView *view) {
    DY778FeedSurface *surface=objc_getAssociatedObject(view,&DY778FeedSurfaceKey);
    if (!surface.shifted) return;
    BOOL writing=DY778FeedWritingFrame;
    DY778FeedWritingFrame=YES;
    @try {
        if (CGAffineTransformEqualToTransform(view.transform,surface.appliedTransform))
            [UIView performWithoutAnimation:^{ view.transform=surface.originalTransform; }];
    } @finally { DY778FeedWritingFrame=writing; }
    surface.shifted=NO;
}

static void DY778FeedAlignLiveGradient(UIView *gradient, UIView *root) {
    DY778FeedTrackSurface(gradient,root,YES);
    if (![gradient isKindOfClass:UIView.class] || gradient==root) return;
    DY778FeedSurface *surface=objc_getAssociatedObject(gradient,&DY778FeedSurfaceKey);
    UIView *stream=DY778FeedLiveStreamForSurface(gradient);
    if (!DY778FeedCanExpand(root) || ![gradient isDescendantOfView:root] || DY778FeedLiveControlHost(gradient) ||
        (stream && DY778FeedLiveNativeLayout(stream,nil,(CGRect){0}))) {
        DY778FeedRestoreGradient(gradient);
        DY778FeedRestoreClipping(gradient);
        return;
    }
    CGAffineTransform current=gradient.transform;
    CGAffineTransform native=surface.shifted && CGAffineTransformEqualToTransform(current,surface.appliedTransform)
        ? surface.originalTransform : current;
    CGRect frame=[gradient convertRect:gradient.bounds toView:root.window];
    frame.origin.y-=current.ty-native.ty;
    CGFloat delta=CGRectGetMaxY(root.window.bounds)-CGRectGetMaxY(frame);
    BOOL supported=native.a==1 && native.b==0 && native.c==0 && native.d==1 &&
        CGRectGetHeight(frame)>0 && CGRectGetHeight(frame)<=CGRectGetHeight(root.window.bounds) &&
        fabs(CGRectGetMinX(frame)-CGRectGetMinX(root.window.bounds))<=1 &&
        fabs(CGRectGetWidth(frame)-CGRectGetWidth(root.window.bounds))<=1 &&
        isfinite(delta) && delta>=-1 && delta<=192;
    if (!supported) {
        DY778FeedRestoreGradient(gradient);
        DY778FeedRestoreClipping(gradient);
        return;
    }

    CGAffineTransform target=native;
    target.ty+=delta;
    surface.originalTransform=native;
    surface.appliedTransform=target;
    surface.shifted=YES;
    [DY778FeedChangedViews addObject:gradient];
    BOOL writing=DY778FeedWritingFrame;
    DY778FeedWritingFrame=YES;
    @try {
        if (!CGAffineTransformEqualToTransform(current,target))
            [UIView performWithoutAnimation:^{ gradient.transform=target; }];
    } @finally { DY778FeedWritingFrame=writing; }
    frame.origin.y+=delta;
    DY778FeedAllowMediaOverflow(gradient,frame);
}

static void DY778FeedFillPlayer(UIViewController *controller) {
    UIView *root=controller.viewIfLoaded;
    id player=DY778Read(controller,@"playerController"),inner=DY778Read(controller,@"playerViewController");
    id video=DY778Read(controller,@"videoController"),general=DY778Read(controller,@"generalPlayer");
    id innerPlayer=DY778Read(inner,@"playerController"),videoView=DY778Read(video,@"playerViewController");
    id videoPlayer=DY778Read(video,@"playerController"),generalView=DY778Read(general,@"playerViewController");
    id generalPlayer=DY778Read(general,@"playerController");

    NSMutableArray *owners=[NSMutableArray new],*surfaces=[NSMutableArray new];
    id content=DY778Read(controller,@"contentView");
    if ([content isKindOfClass:UIView.class]) [surfaces addObject:content];
    for (id owner in @[controller,player ?: NSNull.null,inner ?: NSNull.null,innerPlayer ?: NSNull.null,
        video ?: NSNull.null,videoView ?: NSNull.null,videoPlayer ?: NSNull.null,
        general ?: NSNull.null,generalView ?: NSNull.null,generalPlayer ?: NSNull.null]) {
        if (owner==NSNull.null || [owners indexOfObjectIdenticalTo:owner]!=NSNotFound) continue;
        [owners addObject:owner];
    }

    for (id owner in @[player ?: NSNull.null,inner ?: NSNull.null,innerPlayer ?: NSNull.null,
        videoView ?: NSNull.null,videoPlayer ?: NSNull.null,generalView ?: NSNull.null,generalPlayer ?: NSNull.null]) {
        if (owner==NSNull.null) continue;
        id view=[owner isKindOfClass:UIViewController.class] ? ((UIViewController *)owner).viewIfLoaded : DY778Read(owner,@"view");
        if ([view isKindOfClass:UIView.class] && [surfaces indexOfObjectIdenticalTo:view]==NSNotFound) [surfaces addObject:view];
    }
    for (UIView *surface in surfaces) DY778FeedFillMediaPath(surface,root);
    NSArray *keys=@[@"coverImageView",@"playerBackgroundView",@"getPlayerBackgroundView",
        @"gradientBackgroundView",@"firstFrameBackgroundView",@"firstFrameImageView",
        @"staticCoverImageView",@"placeholderImageView"];
    for (id owner in owners) for (NSString *key in keys) {
        UIView *background=DY778Read(owner,key);
        if (![background isKindOfClass:UIView.class] || background==root ||
            ![background isDescendantOfView:root]) continue;
        DY778FeedHideDecoration(background);
        ((DY778FeedDecoration *)objc_getAssociatedObject(background,&DY778FeedDecorationKey)).anchor=root;
    }
}

static void DY778FeedRestoreChrome(UIView *view) {
    DY778FeedDecoration *decoration = objc_getAssociatedObject(view, &DY778FeedDecorationKey);
    if (decoration) {
        objc_setAssociatedObject(view, &DY778FeedDecorationKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(view.layer, &DY778FeedDecorationKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        if (view.layer.mask == decoration.mask) view.layer.mask = decoration.originalMask;
        [CATransaction commit];
    }
    NSDictionary *appearance=objc_getAssociatedObject(view,&DY778FeedBarAppearanceKey);
    if (appearance && [view isKindOfClass:UITabBar.class]) {
        UITabBar *bar=(UITabBar *)view;
        if ([bar.standardAppearance isEqual:appearance[@"appliedStandard"]]) bar.standardAppearance=appearance[@"standard"];
        if (@available(iOS 15.0,*)) {
            if ([bar.scrollEdgeAppearance isEqual:appearance[@"appliedScroll"]])
                bar.scrollEdgeAppearance=appearance[@"scroll"]==NSNull.null ? nil : appearance[@"scroll"];
        }
        objc_setAssociatedObject(view,&DY778FeedBarAppearanceKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSDictionary *saved = objc_getAssociatedObject(view, &DY778FeedChromeKey);
    objc_setAssociatedObject(view,&DY778FeedAccessoryOwnerKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!saved) return;
    objc_setAssociatedObject(view, &DY778FeedChromeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if ([saved[@"hide"] boolValue]) {
        if (view.hidden) view.hidden = [saved[@"hidden"] boolValue];
    } else if ([view.backgroundColor isEqual:UIColor.clearColor]) {
        id color = saved[@"background"];
        view.backgroundColor = color == NSNull.null ? nil : color;
    }
    objc_setAssociatedObject(view, &DY778FeedChromeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void DY778FeedHideDecoration(UIView *view) {
    if (![view isKindOfClass:UIView.class]) return;
    DY778FeedDecoration *saved = objc_getAssociatedObject(view, &DY778FeedDecorationKey);
    if (!saved) {
        saved = [DY778FeedDecoration new];
        saved.mask = [CALayer layer];
        saved.mask.opacity = 0;
        saved.view = view;
        objc_setAssociatedObject(view, &DY778FeedDecorationKey, saved, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(view.layer, &DY778FeedDecorationKey, saved, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [DY778FeedChangedViews addObject:view];
    }

    if (view.layer.mask != saved.mask) {
        saved.originalMask = view.layer.mask;
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        view.layer.mask = saved.mask;
        [CATransaction commit];
    }
}

static void DY778FeedUpdatePlayerDecorations(UIViewController *controller) {
    UIView *root=controller.viewIfLoaded;
    if (!root || !root.window) return;
    BOOL active=DY778FeedCanExpand(root);

    for (NSString *key in @[@"topGauissianBlurView", @"bottomGaussianBlurView"]) {
        id value=DY778Read(controller,key);
        if (![value isKindOfClass:UIView.class] || ((UIView *)value).window!=root.window) continue;
        if (active) DY778FeedHideDecoration((UIView *)value);
        else DY778FeedRestoreChrome((UIView *)value);
    }
}

static void DY778FeedClearBarAppearance(UITabBar *bar) {
    NSDictionary *saved=objc_getAssociatedObject(bar,&DY778FeedBarAppearanceKey);
    UITabBarAppearance *standard=bar.standardAppearance;
    UITabBarAppearance *scroll=nil;
    if (@available(iOS 15.0,*)) scroll=bar.scrollEdgeAppearance;
    id nativeStandard=saved && [standard isEqual:saved[@"appliedStandard"]] ? saved[@"standard"] : standard;
    id nativeScroll=saved && [scroll isEqual:saved[@"appliedScroll"]] ? saved[@"scroll"] : scroll ?: NSNull.null;
    if (saved && [standard isEqual:saved[@"appliedStandard"]] &&
        [(scroll ?: NSNull.null) isEqual:saved[@"appliedScroll"]]) return;
    UITabBarAppearance *clearStandard=[nativeStandard copy];
    clearStandard.backgroundColor=UIColor.clearColor; clearStandard.backgroundEffect=nil;
    clearStandard.backgroundImage=nil; clearStandard.shadowColor=UIColor.clearColor; clearStandard.shadowImage=nil;
    UITabBarAppearance *clearScroll=nativeScroll==NSNull.null ? [clearStandard copy] : [nativeScroll copy];
    clearScroll.backgroundColor=UIColor.clearColor; clearScroll.backgroundEffect=nil;
    clearScroll.backgroundImage=nil; clearScroll.shadowColor=UIColor.clearColor; clearScroll.shadowImage=nil;
    bar.standardAppearance=clearStandard;
    id appliedScroll=NSNull.null;
    if (@available(iOS 15.0,*)) { bar.scrollEdgeAppearance=clearScroll; appliedScroll=bar.scrollEdgeAppearance; }
    objc_setAssociatedObject(bar,&DY778FeedBarAppearanceKey,@{@"standard":nativeStandard,@"scroll":nativeScroll,
        @"appliedStandard":bar.standardAppearance,@"appliedScroll":appliedScroll},OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [DY778FeedChangedViews addObject:bar];
}

static void DY778FeedTransparent(UIView *view, BOOL hide) {
    if (!view) return;
    NSDictionary *saved = objc_getAssociatedObject(view, &DY778FeedChromeKey);
    BOOL stillApplied = hide ? view.hidden : [view.backgroundColor isEqual:UIColor.clearColor];
    if (!saved || !stillApplied) {
        objc_setAssociatedObject(view, &DY778FeedChromeKey, @{
            @"hide": @(hide), @"hidden": @(view.hidden), @"background": view.backgroundColor ?: NSNull.null
        }, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [DY778FeedChangedViews addObject:view];
    }
    BOOL writing=DY778FeedWritingChrome;
    DY778FeedWritingChrome=YES;
    @try {
        [UIView performWithoutAnimation:^{
            if (hide) view.hidden=YES;
            else view.backgroundColor=UIColor.clearColor;
        }];
    } @finally { DY778FeedWritingChrome=writing; }
}

static void DY778FeedRestoreSubtree(UIView *root) {

    NSMutableArray<UIView *> *affected=[NSMutableArray new];
    for (UIView *view in DY778FeedChangedViews.allObjects)
        if (!root || [view isDescendantOfView:root]) [affected addObject:view];
    NSArray<UIView *> *views = [affected sortedArrayUsingComparator:^NSComparisonResult(UIView *first, UIView *second) {
        NSUInteger firstDepth = 0, secondDepth = 0;
        for (UIView *view = first.superview; view; view = view.superview) firstDepth++;
        for (UIView *view = second.superview; view; view = view.superview) secondDepth++;
        if (firstDepth == secondDepth) return NSOrderedSame;
        return firstDepth > secondDepth ? NSOrderedAscending : NSOrderedDescending;
    }];
    for (UIView *view in views) {
        if (root && ![view isDescendantOfView:root]) continue;
        DY778FeedRestoreFrame(view);
        DY778FeedRestoreGradient(view);
        DY778FeedRestoreChrome(view);
        DY778FeedRestoreClipping(view);
        if ([view isKindOfClass:UITableView.class]) [view setNeedsLayout];
        [DY778FeedChangedViews removeObject:view];
    }
}

static BOOL DY778FeedHasVisiblePage(void) {
    for (UIViewController *controller in DY778FeedControllers.allObjects) {
        UIView *root = controller.viewIfLoaded;
        if (!root || !DY778FeedPageController(controller) || !root.window ||
            root.window != DY778ActiveWindow() || !DY778FeedTransitionContext(controller)) continue;
        BOOL visible=YES;
        for (UIView *ancestor=root; ancestor; ancestor=ancestor.superview)
            if (ancestor.hidden || ancestor.alpha<.01) { visible=NO; break; }
        if (!visible) continue;
        CGRect frame = [root convertRect:root.bounds toView:root.window];
        CGRect windowBounds=root.window.bounds;
        BOOL intersects=CGRectGetMaxX(frame)>CGRectGetMinX(windowBounds) &&
            CGRectGetMinX(frame)<CGRectGetMaxX(windowBounds) &&
            CGRectGetMaxY(frame)>CGRectGetMinY(windowBounds) &&
            CGRectGetMinY(frame)<CGRectGetMaxY(windowBounds);
        if (CGRectGetWidth(frame)>0 && CGRectGetHeight(frame)>0 && intersects &&
            CGRectGetWidth(frame)>=CGRectGetWidth(windowBounds)*.65 &&
            CGRectGetHeight(frame)>=CGRectGetHeight(windowBounds)*.65) return YES;
    }
    return NO;
}

static BOOL DY778FeedHasTransitionPage(void) {
    for (UIViewController *controller in DY778FeedControllers.allObjects) {
        UIView *root=controller.viewIfLoaded;
        if (!root || !root.window || root.window!=DY778ActiveWindow() || !DY778FeedPageController(controller) ||
            !DY778FeedTransitionContext(controller)) continue;
        BOOL transformed=NO;
        for (UIView *ancestor=root; ancestor && ancestor!=root.window; ancestor=ancestor.superview)
            if (!CGAffineTransformIsIdentity(ancestor.transform) && fabs(ancestor.transform.tx)>1) { transformed=YES; break; }
        CGRect frame=[root convertRect:root.bounds toView:root.window];
        UIWindow *window=root.window;
        BOOL shifted=fabs(CGRectGetMinX(frame)-CGRectGetMinX(window.bounds))>1 &&
            fabs(CGRectGetWidth(frame)-CGRectGetWidth(window.bounds))<2;
        if (controller.transitionCoordinator) transformed=YES;
        UIViewController *navigation=controller.navigationController;
        if (navigation.transitionCoordinator) transformed=YES;
        if ((!transformed && !shifted) || CGRectGetWidth(frame)<=0 || CGRectGetHeight(frame)<=0) continue;
        if (CGRectGetMaxX(frame)>CGRectGetMinX(window.bounds) &&
            CGRectGetMinX(frame)<CGRectGetMaxX(window.bounds)) return YES;
    }
    return NO;
}

static BOOL DY778FeedTabChromeActive(UIView *bar) {
    if (!NSThread.isMainThread) return NO;
    if (DY778TabBarStyleMode()) return YES;
    if (!DY778FeedFullscreenEnabled) return NO;
    NSMutableArray *pending=[NSMutableArray arrayWithArray:bar.subviews];
    id buttons=DY778Read(bar,@"tabBarButtons");
    if ([buttons isKindOfClass:NSArray.class]) [pending addObjectsFromArray:buttons];
    NSUInteger visited=0;
    while (pending.count && visited++<96) {
        id button=pending.lastObject; [pending removeLastObject];
        if (DY778FeedIsClass(button,@"AWENormalModeTabBarGeneralButton") &&
            [DY778Read(button,@"status") integerValue]==2) {
            NSString *label=DY778Read(button,@"accessibilityLabel");
            BOOL feed=[label isEqualToString:@"首页"] || [label isEqualToString:@"朋友"];

            BOOL active=feed || DY778FeedHasTransitionPage();
            objc_setAssociatedObject(bar,&DY778FeedTabSelectionKey,@(active ? 2 : -1),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return active;
        }
        if ([button isKindOfClass:UIView.class]) [pending addObjectsFromArray:[button subviews]];
    }
    if (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive || bar.hidden || bar.alpha<.01)
        return [objc_getAssociatedObject(bar,&DY778FeedTabSelectionKey) integerValue]>0;
    BOOL active=DY778FeedVisible(bar) && DY778FeedHasVisiblePage();
    objc_setAssociatedObject(bar,&DY778FeedTabSelectionKey,@(active),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return active;
}

static void DY778FeedUpdateTabBar(UIView *bar) {
    if (!NSThread.isMainThread || DY778FeedUpdatingBar) return;
    DY778FeedUpdatingBar=YES;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    @try {
    BOOL active=DY778FeedTabChromeActive(bar);
    NSMutableArray *backgrounds = [NSMutableArray new];
    for (NSString *key in @[@"backgroundView", @"skinContainerView", @"separatorLine", @"awe_blurView",
        @"darkBackgroundImageView", @"lightBackgroundImageView", @"compactModeBackgroundView"]) {

        Ivar ivar = class_getInstanceVariable(object_getClass(bar), [[@"_" stringByAppendingString:key] UTF8String]);
        const char *type = ivar ? ivar_getTypeEncoding(ivar) : NULL;
        id view = type && type[0] == '@' ? object_getIvar(bar, ivar) : nil;
        if ([view isKindOfClass:UIView.class] && view != bar) [backgrounds addObject:view];
    }
    for (UIView *view in bar.subviews) {
        CGRect frame=view.frame;
        BOOL plainBackground=view.class==UIView.class && view.subviews.count==0 &&
            !view.gestureRecognizers.count && view!=DY778Read(bar,@"customCoverView") &&
            CGRectGetHeight(bar.bounds)>0 && fabs(CGRectGetMinX(frame)-CGRectGetMinX(bar.bounds))<=1 &&
            fabs(CGRectGetWidth(frame)-CGRectGetWidth(bar.bounds))<=1 &&
            (fabs(CGRectGetHeight(frame)-CGRectGetHeight(bar.bounds))<=1 ||
             (CGRectGetHeight(frame)>0 && CGRectGetHeight(frame)<=1));
        if ((plainBackground || [NSStringFromClass(view.class) containsString:@"BarBackground"]) && ![backgrounds containsObject:view])
            [backgrounds addObject:view];
    }
    if (active) {
        if ([bar isKindOfClass:UITabBar.class]) DY778FeedClearBarAppearance((UITabBar *)bar);
        DY778FeedTransparent(bar, NO);
        for (UIView *view in backgrounds) {
            DY778FeedHideDecoration(view);
            ((DY778FeedDecoration *)objc_getAssociatedObject(view,&DY778FeedDecorationKey)).tabBar=bar;
        }
    } else {
        DY778FeedRestoreChrome(bar);
        for (UIView *view in backgrounds) DY778FeedRestoreChrome(view);
    }
    DY778ApplyTabBarStyle(bar,DY778TabBarStyleMode());
    for (UIView *snapshot in DY778FeedSnapshots.allObjects) {
        DY778FeedSnapshotState *state=objc_getAssociatedObject(snapshot,&DY778FeedSnapshotKey);
        if (snapshot.window==bar.window) DY778FeedUpdateSnapshot(state.controller);
    }
    } @finally { [CATransaction commit]; DY778FeedUpdatingBar=NO; }
}

static BOOL DY778FeedSnapshotCovered(UIView *snapshot, UIView *root) {
    if (!snapshot.window || snapshot.window!=root.window || !DY778FeedCanExpand(root)) return NO;
    CGRect frame=[snapshot convertRect:snapshot.bounds toView:snapshot.window];
    for (UIView *bar in DY778FeedTabBars.allObjects) {
        if (bar.window!=snapshot.window || !DY778FeedVisible(bar) || !DY778FeedTabChromeActive(bar)) continue;
        CGRect barFrame=[bar convertRect:bar.bounds toView:bar.window];
        if (fabs(frame.origin.x-barFrame.origin.x)<=1 && fabs(frame.origin.y-barFrame.origin.y)<=1 &&
            fabs(frame.size.width-barFrame.size.width)<=1 && fabs(frame.size.height-barFrame.size.height)<=1) return YES;
    }
    return NO;
}

static void DY778FeedUpdateSnapshot(UIViewController *controller) {
    UIView *snapshot=DY778Read(controller,@"tabbarSnapshotView");
    UIView *root=controller.viewIfLoaded;
    if (![snapshot isKindOfClass:UIView.class] || snapshot==root) return;
    DY778FeedSnapshotState *state=objc_getAssociatedObject(snapshot,&DY778FeedSnapshotKey);
    if (!state && DY778FeedFullscreenEnabled) {
        state=[DY778FeedSnapshotState new]; state.controller=controller;
        objc_setAssociatedObject(snapshot,&DY778FeedSnapshotKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [DY778FeedSnapshots addObject:snapshot];
    }

    if (DY778FeedSnapshotCovered(snapshot,root)) {
        DY778FeedHideDecoration(snapshot);
        ((DY778FeedDecoration *)objc_getAssociatedObject(snapshot,&DY778FeedDecorationKey)).anchor=root;
    } else DY778FeedRestoreChrome(snapshot);
}

static void DY778FeedUpdateProgressBacking(id progress, UIView *backing) {
    if (![backing isKindOfClass:UIView.class] || !NSThread.isMainThread) return;
    objc_setAssociatedObject(backing, &DY778FeedProgressBackingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (objc_getAssociatedObject(backing, &DY778FeedChromeKey)) DY778FeedRestoreChrome(backing);
    [DY778FeedProgressObjects addObject:progress];

    id interaction = DY778Read(progress, @"interactionController");
    UIView *anchor = [interaction isKindOfClass:UIViewController.class] ? [interaction viewIfLoaded] : nil;
    if (!anchor.window && backing.superview.window) anchor=backing.superview;
    if (!anchor) anchor=backing.superview ?: ((DY778FeedDecoration *)objc_getAssociatedObject(backing,&DY778FeedDecorationKey)).anchor;
    BOOL active=DY778FeedProgressActive(anchor);

    if (active) {
        DY778FeedHideDecoration(backing);
        DY778FeedDecoration *state=objc_getAssociatedObject(backing,&DY778FeedDecorationKey);
        state.anchor=anchor;
    }
    else DY778FeedRestoreChrome(backing);

}

static void DY778FeedUpdateProgress(id progress) {
    if (!progress || !NSThread.isMainThread || DY778FeedUpdatingProgress) return;
    DY778FeedUpdatingProgress = YES;
    @try {
    [DY778FeedProgressObjects addObject:progress];
    UIView *backing=DY778Read(progress,@"progressSliderUnderView");
    UIView *container=DY778Read(progress,@"progressContainerView");
    UIView *anchor=[container isKindOfClass:UIView.class] ? container :
        ([backing isKindOfClass:UIView.class] ? backing.superview : nil);
    BOOL active=DY778FeedProgressActive(anchor);

    if ([backing isKindOfClass:UIView.class]) {

        DY778FeedUpdateProgressBacking(progress,backing);
    }
    for (NSString *key in @[@"progressContainerView",@"progressSlider",@"fakeProgressSlider",@"playBackSlider"]) {
        id view=DY778Read(progress,key);
        if (![view isKindOfClass:UIView.class]) continue;
        if (active) DY778FeedTransparent(view,NO);
        else DY778FeedRestoreChrome(view);
    }
    } @finally { DY778FeedUpdatingProgress = NO; }
}

static void DY778FeedClearBoundaryViews(UIView *root) {
    for (UIView *view in root.subviews) {
        if (objc_getAssociatedObject(view, &DY778FeedProgressBackingKey)) continue;
        CGRect frame=view.frame;
        CGFloat red=0,green=0,blue=0,alpha=0;
        BOOL dark=[view.backgroundColor getRed:&red green:&green blue:&blue alpha:&alpha] &&
            red<.15 && green<.15 && blue<.15 && alpha>.5;
        BOOL seam=view.class==UIView.class && CGRectGetWidth(frame)>=CGRectGetWidth(root.bounds)-2 &&
            CGRectGetHeight(frame)>0 && CGRectGetHeight(frame)<=8 &&
            fabs(CGRectGetMaxY(frame)-CGRectGetMaxY(root.bounds))<=8;
        if (seam && dark) DY778FeedTransparent(view,NO);
    }
}

static void DY778FeedLayoutController(UIViewController *controller) {
    if (!DY778FeedFullscreenEnabled || !controller || !NSThread.isMainThread || DY778FeedUpdatingController) return;
    objc_setAssociatedObject(controller,&DY778FeedPendingLayoutKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DY778FeedUpdatingController=YES;
    @try {
    [DY778FeedControllers addObject:controller];
    UIView *root = controller.viewIfLoaded;
    if (![root isKindOfClass:UIView.class]) return;
    objc_setAssociatedObject(root, &DY778FeedPageRootKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    if (DY778FeedFullscreenEnabled && UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    if (!DY778FeedCanExpand(root)) {

        BOOL keepTransitionPresentation=DY778FeedPageController(controller) &&
            DY778FeedTransitionContext(controller) && DY778FeedHasTransitionPage();
        if (!keepTransitionPresentation) DY778FeedRestoreSubtree(root);
    } else if (DY778FeedIsClass(controller, @"AWEDPlayerFeedPlayerViewController") ||
               DY778FeedIsClass(controller, @"AWEDPlayerViewController_Merge") ||
               DY778FeedIsClass(controller, @"AWEAwemePlayVideoViewController") ||
               DY778FeedIsClass(controller, @"AWEPlayVideoViewController") ||
               DY778FeedIsClass(controller, @"AWEStoryPlayerViewController")) {
        DY778FeedFillPlayer(controller);
        DY778FeedUpdatePlayerDecorations(controller);
        if (DY778FeedIsClass(controller,@"AWEStoryPlayerViewController")) DY778FeedFillAlbumMedia(root,root);
    } else if (DY778FeedRichController(controller)) {
        DY778FeedFillAlbumMedia(root,root);
    } else if (DY778FeedIsClass(controller,@"AWEImageAwemeDisplayViewController")) {
        DY778FeedFillMediaPath(DY778Read(controller,@"imageView"),root);
        DY778FeedFillMediaPath(DY778Read(controller,@"backgroundImageView"),root);
    } else if (DY778FeedIsClass(controller, @"AWELiveNewPreStreamViewController") ||
               DY778FeedIsClass(controller, @"AWEFeedLiveMultiTabPreviewStreamViewController")) {
        id stream = DY778Read(controller, @"streamView");
        if ([stream isKindOfClass:UIView.class] && [stream isDescendantOfView:root]) {
            for (NSString *key in @[@"streamPlayerView",@"liveBackgroundView",@"liveCoverImageView",@"liveCoverBlurView",@"gaussMaskView",@"bottomGradientView"]) {
                UIView *surface=DY778Read(stream,key);
                if (![surface isKindOfClass:UIView.class] || surface==root ||
                    (surface.superview && ![surface isDescendantOfView:root])) continue;
                DY778FeedTrackSurface(surface,root,[key isEqual:@"bottomGradientView"]);
                ((DY778FeedSurface *)objc_getAssociatedObject(surface,&DY778FeedSurfaceKey)).liveStream=stream;
                if ([key isEqual:@"bottomGradientView"]) DY778FeedAlignLiveGradient(surface,root);
                else DY778FeedFillMediaPath(surface,root);
            }
        }
    } else if (DY778FeedIsClass(controller, @"AWEPlayInteractionViewController")) {
        DY778FeedUpdateProgress(DY778Read(controller,@"progressController"));
        DY778FeedClearBoundaryViews(root);
    }
    if (DY778FeedIsClass(controller,@"AWEAwemeDetailTableViewController")) {
        for (UIView *sibling in root.subviews)
            if (DY778FeedIsClass(sibling,@"AWECommentInputBackgroundView") || DY778FeedIsClass(sibling,@"AWECommentInputLynxBackgroundView"))
                DY778FeedUpdateBottomAccessory(sibling);
        DY778FeedUpdateDetailBottom(DY778Read(controller,@"bottomBarCoordinator"));
    }
    if (DY778FeedIsClass(controller,@"AWEFeedTableViewController")) DY778FeedUpdateSnapshot(controller);
    } @finally {
        DY778FeedUpdatingController=NO;

    }
}

static void DY778FeedScheduleController(UIViewController *controller) {
    if (!DY778FeedFullscreenEnabled || !controller || !NSThread.isMainThread ||
        objc_getAssociatedObject(controller,&DY778FeedPendingLayoutKey)) return;
    NSObject *token=[NSObject new];
    objc_setAssociatedObject(controller,&DY778FeedPendingLayoutKey,token,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIViewController *weakController=controller;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *current=weakController;
        if (!current || objc_getAssociatedObject(current,&DY778FeedPendingLayoutKey)!=token) return;
        objc_setAssociatedObject(current,&DY778FeedPendingLayoutKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if ([DY778FeedControllers containsObject:current]) DY778FeedLayoutController(current);
    });
}

static BOOL DY778FeedReadPreference(id preferences, SEL selector, NSString *key) {
    if (DY778FeedFullscreenEnabled && preferences == NSUserDefaults.standardUserDefaults &&
        [key isEqualToString:@"DYYYEnableFullScreen"]) return NO;
    return ((BOOL (*)(id, SEL, id))DY778FeedOriginalPreference)(preferences, selector, key);
}

static void DY778FeedInstallMethod(Class cls, SEL selector, BOOL booleanResult, BOOL playerLayout) {
    NSString *key = [NSString stringWithFormat:@"%@.%@", NSStringFromClass(cls), NSStringFromSelector(selector)];
    if ([DY778FeedInstalledHooks containsObject:key]) return;
    Method method = DY778FeedCachedMethod(cls, selector);
    if (!DY778FeedMethodMatches(method, booleanResult)) {
        DY778RecordHook([@"视频播放 / " stringByAppendingString:key], NO);
        return;
    }
    __block IMP original = NULL;
    IMP replacement;
    if (booleanResult) {
        replacement = imp_implementationWithBlock(^BOOL(id element) {
            [DY778FeedGuideInstances addObject:element];
            if (DY778Bool(@"playback.blockAutoLive")) return NO;
            return ((BOOL (*)(id, SEL))original)(element, selector);
        });
    } else if (playerLayout) {
        replacement = imp_implementationWithBlock(^(id controller) {
            if (sel_isEqual(selector, @selector(viewWillLayoutSubviews))) {
                ((void (*)(id, SEL))original)(controller, selector);
                return;
            }
            ((void (*)(id, SEL))original)(controller, selector);
            [DY778FeedControllers addObject:controller];
            if (sel_isEqual(selector,@selector(viewDidLayoutSubviews)) || sel_isEqual(selector,NSSelectorFromString(@"willDisplay")) ||
                sel_isEqual(selector,NSSelectorFromString(@"prepareForDisplay"))) DY778FeedLayoutController(controller);
            else DY778FeedScheduleController(controller);
        });
    } else {
        replacement = imp_implementationWithBlock(^(id element) {
            [DY778FeedGuideInstances addObject:element];
            if (DY778Bool(@"playback.blockAutoLive")) return;
            ((void (*)(id, SEL))original)(element, selector);
        });
    }
    BOOL installed = DY778Hook(cls, selector, replacement, &original);
    if (installed) [DY778FeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
    DY778RecordHook([@"视频播放 / " stringByAppendingString:key], installed);
}

static BOOL DY778FeedOwnMethod(Class cls, SEL selector) {
    unsigned count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    BOOL found = NO;
    for (unsigned index = 0; index < count; index++)
        if (sel_isEqual(method_getName(methods[index]), selector)) { found = YES; break; }
    free(methods);
    return found;
}

static BOOL DY778FeedGuideClass(Class cls, Class guide) {
    if (!guide) return NO;
    for (Class current = cls; current; current = class_getSuperclass(current))
        if (current == guide) return YES;
    return NO;
}

static void DY778FeedRefreshAutoEnableRequests(void) {
    BOOL blocked = DY778Bool(@"playback.blockAutoLive");
    if (blocked == DY778FeedLastBlockAutoLive) return;
    DY778FeedLastBlockAutoLive = blocked;
    NSArray *objects;
    @synchronized (DY778FeedAutoEnableInstances) { objects = DY778FeedAutoEnableInstances.allObjects; }
    for (id object in objects) {
        NSDictionary *requests;
        @synchronized (DY778FeedAutoEnableInstances) {
            requests = [objc_getAssociatedObject(object, &DY778FeedAutoEnableRequestsKey) copy];
        }
        for (NSString *name in requests) {
            SEL selector = NSSelectorFromString(name);
            NSMethodSignature *signature = [object methodSignatureForSelector:selector];
            if (!signature || signature.numberOfArguments != 3 || strcmp(signature.methodReturnType, "v")) continue;
            const char *argument = [signature getArgumentTypeAtIndex:2];
            if (strcmp(argument, "B") && strcmp(argument, "c")) continue;
            id previousObject = DY778FeedAutoEnableRefreshObject;
            SEL previousSelector = DY778FeedAutoEnableRefreshSelector;
            DY778FeedAutoEnableRefreshObject = object;
            DY778FeedAutoEnableRefreshSelector = selector;

            @try { ((void (*)(id, SEL, BOOL))objc_msgSend)(object, selector, [requests[name] boolValue]); }
            @finally {
                DY778FeedAutoEnableRefreshObject = previousObject;
                DY778FeedAutoEnableRefreshSelector = previousSelector;
            }
        }
    }
}

static void DY778FeedInstallAutoControl(NSString *className, NSString *methodName,
                                       NSUInteger objectArguments, BOOL classMethod, BOOL booleanSetter) {
    Class cls = NSClassFromString(className);
    Class target = classMethod ? object_getClass(cls) : cls;
    if (!target) return;
    SEL selector = NSSelectorFromString(methodName);
    NSString *key = [NSString stringWithFormat:@"%@%@.%@", classMethod ? @"+" : @"-", className, methodName];
    if ([DY778FeedInstalledHooks containsObject:key]) return;
    Method method = DY778FeedCachedMethod(target, selector);
    NSMethodSignature *signature = method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
    const char *result = signature.methodReturnType;
    NSUInteger arguments = booleanSetter ? 1 : objectArguments;
    BOOL compatible = signature && signature.numberOfArguments == arguments + 2 &&
        (booleanSetter ? !strcmp(result, "v") : (!strcmp(result, "B") || !strcmp(result, "c")));
    for (NSUInteger index = 0; compatible && index < arguments; index++) {
        const char *type = [signature getArgumentTypeAtIndex:index + 2];
        compatible = booleanSetter ? (!strcmp(type, "B") || !strcmp(type, "c")) : type[0] == '@';
    }
    if (!compatible || objectArguments > 3) {
        DY778RecordHook([@"视频播放 / " stringByAppendingString:key], NO);
        return;
    }
    __block IMP original = NULL;
    IMP replacement;
    if (booleanSetter) {
        replacement = imp_implementationWithBlock(^(id object, BOOL enabled) {
            if (object != DY778FeedAutoEnableRefreshObject || !sel_isEqual(selector, DY778FeedAutoEnableRefreshSelector)) {
                @synchronized (DY778FeedAutoEnableInstances) {
                    NSMutableDictionary *requests = [objc_getAssociatedObject(object, &DY778FeedAutoEnableRequestsKey) mutableCopy] ?: [NSMutableDictionary new];
                    requests[methodName] = @(enabled);
                    objc_setAssociatedObject(object, &DY778FeedAutoEnableRequestsKey, requests, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    [DY778FeedAutoEnableInstances addObject:object];
                }
            }
            ((void (*)(id, SEL, BOOL))original)(object, selector,
                DY778Bool(@"playback.blockAutoLive") ? NO : enabled);
        });
    } else if (objectArguments == 1) {
        replacement = imp_implementationWithBlock(^BOOL(id object, id first) {
            if (DY778Bool(@"playback.blockAutoLive")) return NO;
            return ((BOOL (*)(id, SEL, id))original)(object, selector, first);
        });
    } else if (objectArguments == 2) {
        replacement = imp_implementationWithBlock(^BOOL(id object, id first, id second) {
            if (DY778Bool(@"playback.blockAutoLive")) return NO;
            return ((BOOL (*)(id, SEL, id, id))original)(object, selector, first, second);
        });
    } else if (objectArguments == 3) {
        replacement = imp_implementationWithBlock(^BOOL(id object, id first, id second, id third) {
            if (DY778Bool(@"playback.blockAutoLive")) return NO;
            return ((BOOL (*)(id, SEL, id, id, id))original)(object, selector, first, second, third);
        });
    } else {
        replacement = imp_implementationWithBlock(^BOOL(id object) {
            if (DY778Bool(@"playback.blockAutoLive")) return NO;
            return ((BOOL (*)(id, SEL))original)(object, selector);
        });
    }
    BOOL installed = DY778Hook(target, selector, replacement, &original);
    if (installed) [DY778FeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
    DY778RecordHook([@"视频播放 / " stringByAppendingString:key], installed);
}

static BOOL DY778FeedChromeActive(UIView *view) {
    if (!NSThread.isMainThread) return NO;
    for (UIView *ancestor=view;ancestor;ancestor=ancestor.superview)
        if (DY778FeedIsClass(ancestor,@"AWENormalModeTabBar"))
            return DY778FeedTabChromeActive(ancestor);
    DY778FeedDecoration *decoration=objc_getAssociatedObject(view,&DY778FeedDecorationKey);

    UIView *bar=decoration.tabBar;
    if (bar && bar.window && bar.window==view.window) return DY778FeedTabChromeActive(bar);
    if (!DY778FeedFullscreenEnabled) return NO;
    DY778FeedSnapshotState *snapshot=objc_getAssociatedObject(view,&DY778FeedSnapshotKey);
    if (snapshot) return DY778FeedSnapshotCovered(view,snapshot.controller.viewIfLoaded);
    if (objc_getAssociatedObject(view,&DY778FeedProgressBackingKey) && decoration.anchor)
        return DY778FeedProgressActive(decoration.anchor);
    if (objc_getAssociatedObject(view,&DY778FeedAccessoryOwnerKey)) {
        UIViewController *detail=DY778FeedDetailOwnerForView(view);
        return detail && DY778FeedNormalContext(detail) && DY778FeedVisible(view) &&
            ![DY778Read(detail,@"keyboardShow") boolValue];
    }
    if (decoration.anchor) {
        UIView *anchor=decoration.anchor;
        UIViewController *detail=DY778FeedDetailOwnerForView(anchor);
        return anchor.window && CGRectGetHeight(anchor.window.bounds)>CGRectGetWidth(anchor.window.bounds) &&
            ((detail && DY778FeedTransitionContext(detail)) ||
             DY778FeedNormalContext(DY778FeedControllerForView(anchor)));
    }
    return DY778FeedProgressActive(DY778FeedControllerForView(view).viewIfLoaded);
}

static BOOL DY778FeedNeedsOverflow(DY778FeedClipping *saved) {
    if (!DY778FeedFullscreenEnabled || !NSThread.isMainThread) return NO;
    for (UIView *owner in saved.owners.allObjects) {
        DY778FeedSurface *surface=objc_getAssociatedObject(owner,&DY778FeedSurfaceKey);
        UIView *stream=surface.liveStream;
        if (stream && DY778FeedLiveNativeLayout(stream,nil,(CGRect){0})) continue;
        if (surface.gradient && surface.shifted && DY778FeedCanExpand(surface.root) &&
            [owner isDescendantOfView:surface.root] &&
            fabs(CGRectGetMaxY([owner convertRect:owner.bounds toView:owner.window])-CGRectGetMaxY(owner.window.bounds))<=1)
            return YES;
        DY778FeedGeometry *geometry=objc_getAssociatedObject(owner,&DY778FeedGeometryKey);
        if ((UIApplication.sharedApplication.applicationState!=UIApplicationStateActive || DY778FeedHorizontalPage(owner)) && geometry &&
            geometry.parent==owner.superview && geometry.window==owner.window &&
            CGRectEqualToRect(geometry.windowBounds,owner.window.bounds) &&
            CGRectEqualToRect(geometry.applied,owner.frame)) return YES;
        if (!DY778FeedCanExpand(owner)) continue;
        CGRect native = DY778FeedNativeFrame(owner);
        CGRect target = DY778FeedViewportFrame(owner, native);
        CGRect canvas = [owner.superview convertRect:target toView:owner.window];
        if (CGRectEqualToRect(owner.frame, target) &&
            fabs(CGRectGetMaxY(canvas) - CGRectGetMaxY(DY778FeedPageCanvas(owner))) <= 1 &&
            CGRectGetHeight(canvas) >= CGRectGetHeight(owner.window.bounds) * .65) return YES;
    }
    return NO;
}

static void DY778FeedMaskTip(UIView *view, BOOL hide) {
    CALayer *layer=view.layer;
    DY778FeedDecoration *state=objc_getAssociatedObject(layer,&DY778FeedTipMaskKey);
    if (!view || (hide == (state!=nil))) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (hide) {
        state=[DY778FeedDecoration new];
        state.originalMask=layer.mask;
        state.mask=[CALayer layer];
        state.mask.opacity=0;
        objc_setAssociatedObject(layer,&DY778FeedTipMaskKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        layer.mask=state.mask;
        [DY778FeedMaskedTips addObject:view];
    } else {
        objc_setAssociatedObject(layer,&DY778FeedTipMaskKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (layer.mask==state.mask) layer.mask=state.originalMask;
        [DY778FeedMaskedTips removeObject:view];
    }
    [CATransaction commit];
}

static void DY778FeedUpdateTip(UIView *view, BOOL guide) {
    if (!NSThread.isMainThread) return;
    BOOL hide=DY778FeedHideLiveTip && view.window!=nil;
    if (!guide) { DY778FeedMaskTip(view,hide); return; }
    NSArray *old=objc_getAssociatedObject(view,&DY778FeedGuidePartsKey);
    if (!hide && !old.count) return;
    NSMutableArray *parts=[NSMutableArray array];
    if (hide) {
        UIView *landscape=DY778Read(view,@"landscapeContainer");
        for (NSString *key in @[@"lableContainer",@"leftLine",@"rightLine"]) {
            UIView *part=DY778Read(view,key);
            if ([part isKindOfClass:UIView.class] && part!=view && [part isDescendantOfView:view] &&
                ![landscape isDescendantOfView:part]) [parts addObject:part];
        }
    }
    if ([old isEqualToArray:parts]) {
        for (UIView *part in parts) DY778FeedMaskTip(part,YES);
        return;
    }
    for (UIView *part in old) if (![parts containsObject:part]) DY778FeedMaskTip(part,NO);
    for (UIView *part in parts) DY778FeedMaskTip(part,YES);
    objc_setAssociatedObject(view,&DY778FeedGuidePartsKey,hide ? parts : nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void DY778FeedInstallTip(NSString *name, SEL selector, BOOL guide) {
    Class cls=NSClassFromString(name);
    NSString *key=[NSString stringWithFormat:@"%@.tip.%@",name,NSStringFromSelector(selector)];
    if (!cls || [DY778FeedInstalledHooks containsObject:key] ||
        !DY778FeedMethodMatches(DY778FeedCachedMethod(cls,selector),NO)) return;
    __block IMP original=NULL;
    IMP hook=imp_implementationWithBlock(^(UIView *view) {
        ((void (*)(id,SEL))original)(view,selector);
        DY778FeedUpdateTip(view,guide);
    });
    if (DY778Hook(cls,selector,hook,&original)) [DY778FeedInstalledHooks addObject:key];
    else imp_removeBlock(hook);
}

static void DY778FeedInstallChromeWrites(void) {
    NSString *key=@"feedChromeWrites";
    if ([DY778FeedInstalledHooks containsObject:key]) return;
    __block IMP colorOriginal=NULL, hiddenOriginal=NULL, clipsOriginal=NULL, masksOriginal=NULL;
    __block IMP transformOriginal=NULL, alphaOriginal=NULL, maskOriginal=NULL;
    SEL colorSelector=@selector(setBackgroundColor:), hiddenSelector=@selector(setHidden:);
    IMP colorHook=imp_implementationWithBlock(^(UIView *view,UIColor *color) {
        NSDictionary *saved=objc_getAssociatedObject(view,&DY778FeedChromeKey);
        if (saved && ![saved[@"hide"] boolValue] && !DY778FeedWritingChrome && DY778FeedChromeActive(view)) {
            NSMutableDictionary *latest=[saved mutableCopy]; latest[@"background"]=color ?: NSNull.null;
            objc_setAssociatedObject(view,&DY778FeedChromeKey,latest,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            color=UIColor.clearColor;
        }
        ((void (*)(id,SEL,id))colorOriginal)(view,colorSelector,color);
    });
    IMP hiddenHook=imp_implementationWithBlock(^(UIView *view,BOOL hidden) {
        BOOL pageRoot = objc_getAssociatedObject(view, &DY778FeedPageRootKey) != nil;
        BOOL wasHidden = pageRoot && view.hidden;
        NSDictionary *saved=objc_getAssociatedObject(view,&DY778FeedChromeKey);
        if (saved && [saved[@"hide"] boolValue] && !DY778FeedWritingChrome && DY778FeedChromeActive(view)) {
            NSMutableDictionary *latest=[saved mutableCopy]; latest[@"hidden"]=@(hidden);
            objc_setAssociatedObject(view,&DY778FeedChromeKey,latest,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            hidden=YES;
        }
        ((void (*)(id,SEL,BOOL))hiddenOriginal)(view,hiddenSelector,hidden);
        if (wasHidden && !hidden) {
            DY778FeedLayoutController(DY778FeedControllerForView(view));
            DY778FeedScheduleRefresh();
        }
    });
    IMP transformHook = imp_implementationWithBlock(^(UIView *view, CGAffineTransform transform) {
        BOOL pageRoot = objc_getAssociatedObject(view, &DY778FeedPageRootKey) != nil;
        BOOL wasTransformed = pageRoot && !CGAffineTransformIsIdentity(view.transform);
        ((void (*)(id, SEL, CGAffineTransform))transformOriginal)(view, @selector(setTransform:), transform);
        DY778FeedSurface *surface=objc_getAssociatedObject(view,&DY778FeedSurfaceKey);
        if (surface.gradient && !DY778FeedWritingFrame && NSThread.isMainThread)
            DY778FeedAlignLiveGradient(view,surface.root);
        if (wasTransformed && CGAffineTransformIsIdentity(transform)) {
            DY778FeedLayoutController(DY778FeedControllerForView(view));
            DY778FeedScheduleRefresh();
        }
    });
    IMP alphaHook = imp_implementationWithBlock(^(UIView *view, CGFloat alpha) {
        BOOL pageRoot = objc_getAssociatedObject(view, &DY778FeedPageRootKey) != nil;
        BOOL wasTransparent = pageRoot && view.alpha < .01;
        ((void (*)(id, SEL, CGFloat))alphaOriginal)(view, @selector(setAlpha:), alpha);
        if (wasTransparent && alpha >= .01) {
            DY778FeedLayoutController(DY778FeedControllerForView(view));
            DY778FeedScheduleRefresh();
        }
    });
    IMP clipsHook = imp_implementationWithBlock(^(UIView *view, BOOL clips) {
        DY778FeedClipping *saved = objc_getAssociatedObject(view, &DY778FeedClippingKey);
        if (saved && !DY778FeedWritingClipping && NSThread.isMainThread) {
            saved.original = clips;
            if (DY778FeedNeedsOverflow(saved)) clips = NO;
        }
        BOOL writing = DY778FeedWritingClipping;
        DY778FeedWritingClipping = YES;
        @try { ((void (*)(id, SEL, BOOL))clipsOriginal)(view, @selector(setClipsToBounds:), clips); }
        @finally { DY778FeedWritingClipping = writing; }
    });
    IMP masksHook = imp_implementationWithBlock(^(CALayer *layer, BOOL clips) {
        DY778FeedClipping *saved = objc_getAssociatedObject(layer, &DY778FeedClippingKey);
        if (saved && !DY778FeedWritingClipping && NSThread.isMainThread) {
            saved.original = clips;
            if (DY778FeedNeedsOverflow(saved)) clips = NO;
        }
        ((void (*)(id, SEL, BOOL))masksOriginal)(layer, @selector(setMasksToBounds:), clips);
    });
    IMP maskHook=imp_implementationWithBlock(^(CALayer *layer,CALayer *mask) {
        DY778FeedDecoration *tip=objc_getAssociatedObject(layer,&DY778FeedTipMaskKey);
        if (tip && mask!=tip.mask) { tip.originalMask=mask; mask=tip.mask; }
        DY778FeedDecoration *saved=objc_getAssociatedObject(layer,&DY778FeedDecorationKey);
        if (saved && mask!=saved.mask && DY778FeedChromeActive(saved.view)) {
            saved.originalMask=mask;
            mask=saved.mask;
        }
        if (saved) { [CATransaction begin]; [CATransaction setDisableActions:YES]; }
        ((void (*)(id,SEL,id))maskOriginal)(layer,@selector(setMask:),mask);
        if (saved) [CATransaction commit];
    });
    BOOL colorInstalled=DY778Hook(UIView.class,colorSelector,colorHook,&colorOriginal);
    BOOL hiddenInstalled=DY778Hook(UIView.class,hiddenSelector,hiddenHook,&hiddenOriginal);
    if (!colorInstalled) imp_removeBlock(colorHook);
    if (!hiddenInstalled) imp_removeBlock(hiddenHook);
    if (!DY778Hook(UIView.class, @selector(setClipsToBounds:), clipsHook, &clipsOriginal)) imp_removeBlock(clipsHook);
    if (!DY778Hook(CALayer.class, @selector(setMasksToBounds:), masksHook, &masksOriginal)) imp_removeBlock(masksHook);
    if (!DY778Hook(CALayer.class, @selector(setMask:), maskHook, &maskOriginal)) imp_removeBlock(maskHook);
    if (!DY778Hook(UIView.class, @selector(setTransform:), transformHook, &transformOriginal)) imp_removeBlock(transformHook);
    if (!DY778Hook(UIView.class, @selector(setAlpha:), alphaHook, &alphaOriginal)) imp_removeBlock(alphaHook);
    [DY778FeedInstalledHooks addObject:key];
}

static UIViewController *DY778FeedMediaOwner(UIView *view) {
    UIViewController *owner=DY778FeedControllerForView(view);
    for (NSUInteger depth=0;owner && depth<16;depth++,owner=owner.parentViewController) {
        if (DY778FeedIsClass(owner,@"AWEPlayVideoViewController") ||
            DY778FeedIsClass(owner,@"AWEDPlayerFeedPlayerViewController") ||
            DY778FeedIsClass(owner,@"AWEDPlayerViewController_Merge") ||
            DY778FeedIsClass(owner,@"AWEAwemePlayVideoViewController") ||
            DY778FeedIsClass(owner,@"AWEStoryPlayerViewController") || DY778FeedRichController(owner) ||
            DY778FeedIsClass(owner,@"AWEImageAwemeDisplayViewController") ||
            DY778FeedIsClass(owner,@"AWELiveNewPreStreamViewController") ||
            DY778FeedIsClass(owner,@"AWEFeedLiveMultiTabPreviewStreamViewController")) return owner;
    }
    return nil;
}

static void DY778FeedWriteMediaFrame(UIView *view, CGRect requested, UIView *root, void (^write)(CGRect)) {
    DY778FeedGeometry *saved=objc_getAssociatedObject(view,&DY778FeedGeometryKey);
    if (saved && CGRectEqualToRect(requested,saved.applied) && CGRectEqualToRect(view.frame,saved.applied))
        requested=DY778FeedNativeFrame(view);
    CGRect target=requested;
    UIView *stream=DY778FeedLiveStreamForSurface(view);
    BOOL protected=DY778FeedLiveControlHost(view) || (stream && DY778FeedLiveNativeLayout(stream,view,requested));
    if (protected) DY778FeedRestoreRendererDrawables(view);
    BOOL keepPresentation=!protected && DY778FeedFullscreenEnabled && saved &&
        (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive || DY778FeedHorizontalPage(view)) &&
        saved.parent==view.superview && saved.window==view.window &&
        CGRectEqualToRect(saved.windowBounds,view.window.bounds) && CGRectEqualToRect(requested,saved.original);
    if (keepPresentation) target=saved.applied;
    else if (!protected && root && view!=root && [view isDescendantOfView:root] && DY778FeedCanExpand(view))
        target=DY778FeedViewportFrame(view,requested);
    objc_setAssociatedObject(view,&DY778FeedGeometryKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DY778FeedRememberFrame(view,requested,target);
    BOOL writing=DY778FeedWritingFrame;
    DY778FeedWritingFrame=YES;
    @try {
        if (CGRectEqualToRect(target,requested)) write(target);
        else [UIView performWithoutAnimation:^{ write(target); }];
    } @finally { DY778FeedWritingFrame=writing; }
    if (!CGRectEqualToRect(requested,target))
        DY778FeedAllowMediaOverflow(view,[view.superview convertRect:target toView:view.window]);
    else DY778FeedRestoreClipping(view);
}

static void DY778FeedInstallSurfaceWrites(void) {
    NSString *key=@"feedNamedSurfaceWrites";
    if ([DY778FeedInstalledHooks containsObject:key]) return;
    __block IMP frameOriginal=NULL,boundsOriginal=NULL,centerOriginal=NULL,windowOriginal=NULL,parentOriginal=NULL,attachedOriginal=NULL;
    IMP frameHook=imp_implementationWithBlock(^(UIView *view,CGRect frame) {
        DY778FeedSurface *surface=objc_getAssociatedObject(view,&DY778FeedSurfaceKey);
        if (!surface || DY778FeedWritingFrame || !NSThread.isMainThread) {
            ((void (*)(id,SEL,CGRect))frameOriginal)(view,@selector(setFrame:),frame);
            if (NSThread.isMainThread && !DY778FeedWritingFrame) {
                DY778FeedSnapshotState *snapshot=objc_getAssociatedObject(view,&DY778FeedSnapshotKey);
                if (snapshot) DY778FeedUpdateSnapshot(snapshot.controller);
            }
            return;
        }
        if (surface.gradient) {
            if (surface.shifted && CGAffineTransformEqualToTransform(view.transform,surface.appliedTransform) &&
                CGRectEqualToRect(frame,view.frame)) frame.origin.y-=surface.appliedTransform.ty-surface.originalTransform.ty;
            DY778FeedRestoreGradient(view);
            DY778FeedWritingFrame=YES;
            @try { ((void (*)(id,SEL,CGRect))frameOriginal)(view,@selector(setFrame:),frame); }
            @finally { DY778FeedWritingFrame=NO; }
            DY778FeedAlignLiveGradient(view,surface.root);
            return;
        }
        DY778FeedWriteMediaFrame(view,frame,surface.root,^(CGRect target) {
            ((void (*)(id,SEL,CGRect))frameOriginal)(view,@selector(setFrame:),target);
        });
    });
    IMP boundsHook=imp_implementationWithBlock(^(UIView *view,CGRect bounds) {
        DY778FeedSurface *surface=objc_getAssociatedObject(view,&DY778FeedSurfaceKey);
        if (!surface || surface.gradient || DY778FeedWritingFrame || !NSThread.isMainThread ||
            !CGAffineTransformIsIdentity(view.transform)) {
            ((void (*)(id,SEL,CGRect))boundsOriginal)(view,@selector(setBounds:),bounds);
            if (surface.gradient && !DY778FeedWritingFrame && NSThread.isMainThread)
                DY778FeedAlignLiveGradient(view,surface.root);
            return;
        }
        CGRect native=DY778FeedNativeFrame(view),requested=native;
        DY778FeedGeometry *saved=objc_getAssociatedObject(view,&DY778FeedGeometryKey);
        if (saved && CGRectEqualToRect(view.frame,saved.applied) &&
            CGSizeEqualToSize(bounds.size,saved.applied.size)) bounds.size=native.size;
        requested.origin.x+=(native.size.width-bounds.size.width)/2;
        requested.origin.y+=(native.size.height-bounds.size.height)/2;
        requested.size=bounds.size;
        DY778FeedWriteMediaFrame(view,requested,surface.root,^(CGRect target) {
            CGRect adjusted=bounds; adjusted.size=target.size;
            ((void (*)(id,SEL,CGRect))boundsOriginal)(view,@selector(setBounds:),adjusted);
            view.center=CGPointMake(CGRectGetMidX(target),CGRectGetMidY(target));
        });
    });
    IMP centerHook=imp_implementationWithBlock(^(UIView *view,CGPoint center) {
        DY778FeedSurface *surface=objc_getAssociatedObject(view,&DY778FeedSurfaceKey);
        if (!surface || surface.gradient || DY778FeedWritingFrame || !NSThread.isMainThread ||
            !CGAffineTransformIsIdentity(view.transform)) {
            ((void (*)(id,SEL,CGPoint))centerOriginal)(view,@selector(setCenter:),center);
            if (surface.gradient && !DY778FeedWritingFrame && NSThread.isMainThread)
                DY778FeedAlignLiveGradient(view,surface.root);
            return;
        }
        CGRect requested=DY778FeedNativeFrame(view);
        DY778FeedGeometry *saved=objc_getAssociatedObject(view,&DY778FeedGeometryKey);
        if (saved && CGRectEqualToRect(view.frame,saved.applied) &&
            CGPointEqualToPoint(center,CGPointMake(CGRectGetMidX(saved.applied),CGRectGetMidY(saved.applied))))
            center=CGPointMake(CGRectGetMidX(requested),CGRectGetMidY(requested));
        requested.origin=CGPointMake(center.x-requested.size.width/2,center.y-requested.size.height/2);
        DY778FeedWriteMediaFrame(view,requested,surface.root,^(CGRect target) {
            CGRect bounds=view.bounds; bounds.size=target.size; view.bounds=bounds;
            ((void (*)(id,SEL,CGPoint))centerOriginal)(view,@selector(setCenter:),
                CGPointMake(CGRectGetMidX(target),CGRectGetMidY(target)));
        });
    });
    IMP windowHook=imp_implementationWithBlock(^(UIView *view) {
        ((void (*)(id,SEL))windowOriginal)(view,@selector(didMoveToWindow));
        if (!NSThread.isMainThread) return;
        DY778FeedSnapshotState *snapshot=objc_getAssociatedObject(view,&DY778FeedSnapshotKey);
        if (snapshot) DY778FeedUpdateSnapshot(snapshot.controller);
        DY778FeedSurface *surface=objc_getAssociatedObject(view,&DY778FeedSurfaceKey);
        if (!view.window) {
            if (surface) DY778FeedRestoreClipping(view);
            return;
        }
        if (!DY778FeedFullscreenEnabled) return;
        if (surface) {
            if (surface.gradient) DY778FeedAlignLiveGradient(view,surface.root);
            else DY778FeedFillMediaPath(view,surface.root);
        }
        UIResponder *owner=view.nextResponder;
        if ([owner isKindOfClass:UIViewController.class] && DY778FeedPageController(owner)) {
            DY778FeedLayoutController((UIViewController *)owner);
            for (UIView *bar in DY778FeedTabBars.allObjects)
                if (bar.window==view.window) DY778FeedUpdateTabBar(bar);
        }
    });
    IMP parentHook=imp_implementationWithBlock(^(UIView *view,UIView *parent) {
        if (NSThread.isMainThread && view.superview && parent!=view.superview) {
            if (objc_getAssociatedObject(view,&DY778FeedSnapshotKey)) DY778FeedRestoreChrome(view);
            if (objc_getAssociatedObject(view,&DY778FeedPageRootKey) || objc_getAssociatedObject(view,&DY778FeedAlbumRootKey))
                DY778FeedRestoreSubtree(view);
            else if (objc_getAssociatedObject(view,&DY778FeedSurfaceKey)) {
                DY778FeedSurface *surface=objc_getAssociatedObject(view,&DY778FeedSurfaceKey);
                DY778FeedRestoreRendererDrawables(view);
                DY778FeedRestoreFrame(view);
                DY778FeedRestoreGradient(view);
                DY778FeedRestoreClipping(view);
                if (surface.liveStream && parent && ![parent isDescendantOfView:surface.liveStream])
                    objc_setAssociatedObject(view,&DY778FeedSurfaceKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
        ((void (*)(id,SEL,id))parentOriginal)(view,@selector(willMoveToSuperview:),parent);
    });
    IMP attachedHook=imp_implementationWithBlock(^(UIView *view) {
        ((void (*)(id,SEL))attachedOriginal)(view,@selector(didMoveToSuperview));
        if (!NSThread.isMainThread) return;
        DY778FeedSurface *surface=objc_getAssociatedObject(view,&DY778FeedSurfaceKey);
        if (surface.liveStream && view.superview && ![view isDescendantOfView:surface.liveStream])
            objc_setAssociatedObject(view,&DY778FeedSurfaceKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!DY778FeedFullscreenEnabled || !view.window || DY778FeedUpdatingController) return;

        UIView *root=view;
        for (NSUInteger depth=0;root && depth<8;depth++,root=root.superview) {
            if (!objc_getAssociatedObject(root,&DY778FeedPageRootKey) && !objc_getAssociatedObject(root,&DY778FeedSurfaceKey)) continue;
            UIViewController *owner=DY778FeedMediaOwner(root);
            if (owner) { [DY778FeedControllers addObject:owner]; DY778FeedScheduleController(owner); }
            break;
        }
    });
    if (!DY778Hook(UIView.class,@selector(didMoveToSuperview),attachedHook,&attachedOriginal)) imp_removeBlock(attachedHook);
    if (!DY778Hook(UIView.class,@selector(setFrame:),frameHook,&frameOriginal)) imp_removeBlock(frameHook);
    if (!DY778Hook(UIView.class,@selector(setBounds:),boundsHook,&boundsOriginal)) imp_removeBlock(boundsHook);
    if (!DY778Hook(UIView.class,@selector(setCenter:),centerHook,&centerOriginal)) imp_removeBlock(centerHook);
    if (!DY778Hook(UIView.class,@selector(didMoveToWindow),windowHook,&windowOriginal)) imp_removeBlock(windowHook);
    if (!DY778Hook(UIView.class,@selector(willMoveToSuperview:),parentHook,&parentOriginal)) imp_removeBlock(parentHook);
    [DY778FeedInstalledHooks addObject:key];
}

static void DY778FeedInstallMediaFrame(NSString *name) {
    Class cls=NSClassFromString(name);
    SEL selector=@selector(setFrame:);
    NSString *key=[name stringByAppendingString:@".mediaFrame"];
    Method method=DY778FeedCachedMethod(cls,selector);
    if (!method || [DY778FeedInstalledHooks containsObject:key]) return;
    NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.numberOfArguments!=3 || strcmp(signature.methodReturnType,"v") ||
        strcmp([signature getArgumentTypeAtIndex:2],@encode(CGRect))) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(UIView *view,CGRect requested) {
        if (DY778FeedWritingFrame || !NSThread.isMainThread) {
            ((void (*)(id,SEL,CGRect))original)(view,selector,requested); return;
        }
        UIViewController *owner=DY778FeedMediaOwner(view);
        UIView *root=DY778FeedRenderRoot(view,owner.viewIfLoaded);
        DY778FeedTrackSurface(view,root,NO);
        DY778FeedWriteMediaFrame(view,requested,root,^(CGRect target) {
            ((void (*)(id,SEL,CGRect))original)(view,selector,target);
        });
        if (owner) [DY778FeedControllers addObject:owner];
    });
    if (DY778Hook(cls,selector,replacement,&original)) [DY778FeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DY778FeedInstallBarLayout(NSString *name, SEL selector) {
    Class cls = NSClassFromString(name);
    NSString *key = [NSString stringWithFormat:@"%@.%@", name, NSStringFromSelector(selector)];
    if (!cls || [DY778FeedInstalledHooks containsObject:key] ||
        !DY778FeedMethodMatches(DY778FeedCachedMethod(cls, selector), NO)) return;
    __block IMP original = NULL;
    IMP replacement = imp_implementationWithBlock(^(UIView *view) {
        [DY778FeedTabBars addObject:view];
        DY778FeedUpdateTabBar(view);
        ((void (*)(id, SEL))original)(view, selector);
        DY778FeedUpdateTabBar(view);
    });
    if (DY778Hook(cls, selector, replacement, &original)) [DY778FeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DY778FeedInstallSurfaceLayout(NSString *name, SEL selector, BOOL barDecoration) {
    Class cls=NSClassFromString(name);
    NSString *key=[NSString stringWithFormat:@"%@.surface.%@",name,NSStringFromSelector(selector)];
    if (!cls || [DY778FeedInstalledHooks containsObject:key] || !DY778FeedMethodMatches(DY778FeedCachedMethod(cls,selector),NO)) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(UIView *view) {

        if (!NSThread.isMainThread || DY778FeedSurfaceLayoutActive) {
            ((void (*)(id,SEL))original)(view,selector); return;
        }
        DY778FeedSurfaceLayoutActive=YES;
        @try {
        ((void (*)(id,SEL))original)(view,selector);
        if (!barDecoration) {
            UIViewController *owner=DY778FeedMediaOwner(view);
            if (owner && DY778FeedCanExpand(view)) {
                DY778FeedFillMediaPath(view,owner.viewIfLoaded);
                DY778FeedFillRenderer(view);
                if (sel_isEqual(selector,@selector(didMoveToWindow))) {
                    DY778FeedLayoutController(owner);
                    DY778FeedScheduleController(owner);
                }
            } else if (!DY778FeedHorizontalPage(view)) {
                DY778FeedRestoreFrame(view); DY778FeedRestoreClipping(view);
            }
        }
        if (barDecoration) {
            BOOL found=NO;
            for (UIView *ancestor=view.superview;ancestor;ancestor=ancestor.superview)
                if (DY778FeedIsClass(ancestor,@"AWENormalModeTabBar")) { DY778FeedUpdateTabBar(ancestor); found=YES; break; }
            if (!found && DY778FeedIsClass(view,@"AWENormalModeTabBarBlurView")) {
                UIView *bar=DY778Read(view,@"delegate");
                if (DY778FeedIsClass(bar,@"AWENormalModeTabBar") && bar.window && bar.window==view.window &&
                    DY778Read(bar,@"awe_blurView")==view) {
                    [DY778FeedTabBars addObject:bar]; DY778FeedUpdateTabBar(bar);
                } else DY778FeedRestoreChrome(view);
            }
        }
        } @finally { DY778FeedSurfaceLayoutActive=NO; }
    });
    if (DY778Hook(cls,selector,replacement,&original)) [DY778FeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DY778FeedInstallAlbumLayout(NSString *name, SEL selector) {
    Class cls=NSClassFromString(name);
    NSString *key=[NSString stringWithFormat:@"%@.album.%@",name,NSStringFromSelector(selector)];
    if (!cls || [DY778FeedInstalledHooks containsObject:key] ||
        !DY778FeedMethodMatches(DY778FeedCachedMethod(cls,selector),NO)) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(UIView *view) {
        if (sel_isEqual(selector,NSSelectorFromString(@"prepareForReuse"))) DY778FeedRestoreSubtree(view);
        ((void (*)(id,SEL))original)(view,selector);
        if (!NSThread.isMainThread || !DY778FeedFullscreenEnabled) return;
        UIViewController *owner=DY778FeedMediaOwner(view);
        if (!owner || !DY778FeedCanExpand(view)) { DY778FeedRestoreSubtree(view); return; }
        if (sel_isEqual(selector,NSSelectorFromString(@"prepareForReuse"))) return;
        [DY778FeedControllers addObject:owner];
        objc_setAssociatedObject(view,&DY778FeedAlbumRootKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DY778FeedFillAlbumMedia(view,owner.viewIfLoaded);
        if (sel_isEqual(selector,@selector(didMoveToWindow)) || sel_isEqual(selector,NSSelectorFromString(@"willDisplay")))
            for (UIView *bar in DY778FeedTabBars.allObjects) if (bar.window==view.window) DY778FeedUpdateTabBar(bar);
    });
    if (DY778Hook(cls,selector,replacement,&original)) [DY778FeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DY778FeedInstallSnapshot(void) {
    Class cls=NSClassFromString(@"AWEFeedTableViewController");
    SEL selector=NSSelectorFromString(@"setTabbarSnapshotView:");
    NSString *key=@"AWEFeedTableViewController.tabbarSnapshot";
    Method method=DY778FeedCachedMethod(cls,selector);
    if (!method || [DY778FeedInstalledHooks containsObject:key]) return;
    NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.numberOfArguments!=3 || strcmp(signature.methodReturnType,"v") ||
        [signature getArgumentTypeAtIndex:2][0]!='@') return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(UIViewController *controller,id snapshot) {
        id previous=DY778Read(controller,@"tabbarSnapshotView");
        if (NSThread.isMainThread && previous!=snapshot && [previous isKindOfClass:UIView.class]) {
            DY778FeedRestoreChrome(previous);
            objc_setAssociatedObject(previous,&DY778FeedSnapshotKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [DY778FeedSnapshots removeObject:previous];
        }
        ((void (*)(id,SEL,id))original)(controller,selector,snapshot);
        if (!NSThread.isMainThread) return;
        DY778FeedUpdateSnapshot(controller);
        if (DY778FeedFullscreenEnabled) {
            [DY778FeedControllers addObject:controller];
            DY778FeedScheduleController(controller);
        }
    });
    if (DY778Hook(cls,selector,replacement,&original)) [DY778FeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DY778FeedInstallStreamLayout(NSString *className, NSString *name) {
    Class cls=NSClassFromString(className); SEL selector=NSSelectorFromString(name);
    NSString *key=[NSString stringWithFormat:@"%@.liveStream.%@",className,name];
    if ([DY778FeedInstalledHooks containsObject:key] || !DY778FeedMethodMatches(DY778FeedCachedMethod(cls,selector),NO)) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(UIView *stream) {
        ((void (*)(id,SEL))original)(stream,selector);
        UIViewController *owner=DY778FeedMediaOwner(stream);
        if (owner && NSThread.isMainThread) DY778FeedLayoutController(owner);
    });
    if (DY778Hook(cls,selector,replacement,&original)) [DY778FeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DY778FeedInstallLiveHandoff(NSString *name) {
    NSString *className=@"AWELiveNewPreStreamViewController";
    Class cls=NSClassFromString(className);
    SEL selector=NSSelectorFromString(name);
    NSString *key=[className stringByAppendingFormat:@".handoff.%@",name];
    if ([DY778FeedInstalledHooks containsObject:key]) return;
    Method method=DY778FeedCachedMethod(cls,selector);
    NSMethodSignature *signature=method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
    if (signature.numberOfArguments!=3 || strcmp(signature.methodReturnType,"v") ||
        strcmp([signature getArgumentTypeAtIndex:2],"@")) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(UIViewController *controller,id context) {
        if (!NSThread.isMainThread || !DY778FeedFullscreenEnabled ||
            objc_getAssociatedObject(controller,&DY778FeedLiveHandoffKey)) {
            ((void (*)(id,SEL,id))original)(controller,selector,context);
            return;
        }

        objc_setAssociatedObject(controller,&DY778FeedLiveHandoffKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UIView *root=controller.viewIfLoaded;
        if (root) DY778FeedRestoreSubtree(root);
        @try { ((void (*)(id,SEL,id))original)(controller,selector,context); }
        @finally { objc_setAssociatedObject(controller,&DY778FeedLiveHandoffKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }

        DY778FeedScheduleController(controller);
    });
    if (DY778Hook(cls,selector,replacement,&original)) [DY778FeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DY778FeedInstallMediaAttachment(NSString *className, NSString *methodName) {
    Class cls=NSClassFromString(className); SEL selector=NSSelectorFromString(methodName);
    NSString *key=[NSString stringWithFormat:@"%@.attachment.%@",className,methodName];
    Method method=DY778FeedCachedMethod(cls,selector);
    if (!method || [DY778FeedInstalledHooks containsObject:key]) return;
    NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.numberOfArguments!=3 || strcmp(signature.methodReturnType,"v") ||
        strcmp([signature getArgumentTypeAtIndex:2],"@")) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(id object,id value) {
        ((void (*)(id,SEL,id))original)(object,selector,value);
        if (!NSThread.isMainThread) return;
        UIViewController *controller=[object isKindOfClass:UIViewController.class] ? object : DY778FeedMediaOwner(object);
        if (!controller) return;
        DY778FeedLayoutController(controller);
        DY778FeedScheduleController(controller);
    });
    if (DY778Hook(cls,selector,replacement,&original)) [DY778FeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DY778FeedInstallTabSelection(void) {
    Class cls=NSClassFromString(@"AWENormalModeTabBarGeneralButton");
    SEL selector=NSSelectorFromString(@"setStatus:");
    NSString *key=@"tabSelection.status";
    Method method=DY778FeedCachedMethod(cls,selector);
    if (!method || [DY778FeedInstalledHooks containsObject:key]) return;
    NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.numberOfArguments!=3 || strcmp(signature.methodReturnType,"v") ||
        strcmp([signature getArgumentTypeAtIndex:2],@encode(long long))) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(UIView *button,long long status) {
        ((void (*)(id,SEL,long long))original)(button,selector,status);
        for (UIView *ancestor=button.superview;ancestor;ancestor=ancestor.superview)
            if (DY778FeedIsClass(ancestor,@"AWENormalModeTabBar")) { DY778FeedUpdateTabBar(ancestor); break; }
    });
    if (DY778Hook(cls,selector,replacement,&original)) [DY778FeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DY778FeedInstallBarStyleUpdate(NSString *name) {
    Class cls=NSClassFromString(@"AWENormalModeTabBar"); SEL selector=NSSelectorFromString(name);
    NSString *key=[@"tabStyle." stringByAppendingString:name];
    Method method=DY778FeedCachedMethod(cls,selector);
    if (!method || [DY778FeedInstalledHooks containsObject:key]) return;
    NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (!signature || strcmp(signature.methodReturnType,"v")) return;
    if (signature.numberOfArguments==4 && [name isEqual:@"showBackgroundImagesByHambWithProgress:needReloadRenderer:"] &&
        !strcmp([signature getArgumentTypeAtIndex:2],"d") &&
        (!strcmp([signature getArgumentTypeAtIndex:3],"B") || !strcmp([signature getArgumentTypeAtIndex:3],"c"))) {
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(UIView *bar,double progress,BOOL reload) {
            ((void(*)(id,SEL,double,BOOL))original)(bar,selector,progress,reload);DY778FeedUpdateTabBar(bar);
        });
        if (DY778Hook(cls,selector,replacement,&original)) [DY778FeedInstalledHooks addObject:key];
        else imp_removeBlock(replacement);
        return;
    }
    if (signature.numberOfArguments!=3) return;
    const char *type=[signature getArgumentTypeAtIndex:2];
    BOOL boolean=!strcmp(type,"B") || !strcmp(type,"c");
    BOOL object=type[0]=='@';
    if (!boolean && !object && strcmp(type,"d")) return;
    __block IMP original=NULL;
    IMP replacement;
    if (object) replacement=imp_implementationWithBlock(^(UIView *bar,id value) {
        ((void (*)(id,SEL,id))original)(bar,selector,value); DY778FeedUpdateTabBar(bar);
    });
    else if (boolean) replacement=imp_implementationWithBlock(^(UIView *bar,BOOL value) {
        ((void (*)(id,SEL,BOOL))original)(bar,selector,value); DY778FeedUpdateTabBar(bar);
    });
    else replacement=imp_implementationWithBlock(^(UIView *bar,double value) {
        ((void (*)(id,SEL,double))original)(bar,selector,value); DY778FeedUpdateTabBar(bar);
    });
    if (DY778Hook(cls,selector,replacement,&original)) [DY778FeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static BOOL DY778FeedAccessoryBackgroundCandidate(UIView *view, UIView *root) {
    if (!view || view==root || [view isKindOfClass:NSClassFromString(@"UIControl")] ||
        [view isKindOfClass:NSClassFromString(@"UITextView")] || [view isKindOfClass:NSClassFromString(@"UIScrollView")]) return NO;
    CGRect frame=view.frame;
    CGFloat width=CGRectGetWidth(root.bounds), height=CGRectGetHeight(root.bounds);
    if (CGRectGetWidth(frame)<width-2 || CGRectGetHeight(frame)<=0 || CGRectGetHeight(frame)>MAX(height,128)) return NO;
    if (view.gestureRecognizers.count) return NO;
    NSString *name=NSStringFromClass(view.class);
    BOOL named=view.class==UIView.class || [name rangeOfString:@"Background" options:NSCaseInsensitiveSearch].location!=NSNotFound ||
        [name rangeOfString:@"Blur" options:NSCaseInsensitiveSearch].location!=NSNotFound ||
        [name rangeOfString:@"Separator" options:NSCaseInsensitiveSearch].location!=NSNotFound ||
        [name rangeOfString:@"Shadow" options:NSCaseInsensitiveSearch].location!=NSNotFound;
    return named;
}

static void DY778FeedUpdateAccessoryTree(UIView *root, UIView *view, BOOL active, NSUInteger depth) {
    if (!view || depth>8) return;
    for (UIView *child in view.subviews) {
        if ([child isKindOfClass:NSClassFromString(@"UIControl")] || [child isKindOfClass:NSClassFromString(@"UITextView")] ||
            [child isKindOfClass:NSClassFromString(@"UILabel")] || [child isKindOfClass:NSClassFromString(@"UIScrollView")]) continue;
        BOOL wrapper=DY778FeedIsClass(child,@"AWECommentInputViewSwiftImpl.CommentInputContainerView") ||
            DY778FeedIsClass(child,@"AWECommentInputViewSwiftImpl.CommentInputViewMiddleContainer");
        if (wrapper || DY778FeedAccessoryBackgroundCandidate(child,root)) {
            if (active) {
                if (wrapper || child.subviews.count) DY778FeedTransparent(child,NO);
                else DY778FeedHideDecoration(child);
                objc_setAssociatedObject(child,&DY778FeedAccessoryOwnerKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            } else DY778FeedRestoreChrome(child);
        }
        if (child.subviews.count) DY778FeedUpdateAccessoryTree(root,child,active,depth+1);
    }
}

static void DY778FeedUpdateBottomAccessory(UIView *view) {
    if (![view isKindOfClass:UIView.class] || !NSThread.isMainThread) return;

    for (UIView *ancestor=view.superview; ancestor; ancestor=ancestor.superview) {
        if (DY778FeedIsClass(ancestor,@"AWECommentInputBackgroundView") || DY778FeedIsClass(ancestor,@"AWECommentInputLynxBackgroundView")) {
            view=ancestor; break;
        }
    }
    [DY778FeedBottomAccessories addObject:view];
    UIViewController *detail=DY778FeedDetailOwnerForView(view);
    if (detail) [DY778FeedControllers addObject:detail];
    UIViewController *controller=detail ?: DY778FeedControllerForView(view);
    UIView *input=DY778Read(view,@"currentCommentInputView");
    BOOL editing=[DY778Read(detail,@"keyboardShow") boolValue] || [DY778Read(input,@"isShowingKeyboard") boolValue] ||
        [DY778Read(input,@"isContainerFullScreen") boolValue];
    CGRect frame=view.window ? [view convertRect:view.bounds toView:view.window] : CGRectMake(0,0,0,0);
    CGFloat bottom=view.window ? CGRectGetMaxY(view.window.bounds) : 0;
    BOOL accessory=DY778FeedIsClass(view,@"AWEMixVideoPanelMoreView");
    BOOL active=DY778FeedFullscreenEnabled && !editing && DY778FeedVisible(view) &&
        CGRectGetHeight(view.window.bounds)>CGRectGetWidth(view.window.bounds) &&
        (DY778FeedNormalContext(controller) || (detail && DY778FeedHorizontalPage(detail.viewIfLoaded))) &&
        CGRectGetHeight(frame)>0 && CGRectGetHeight(frame)<=128 &&
        CGRectGetMinY(frame)>=bottom-(accessory ? 330 : 150) && fabs(CGRectGetMaxY(frame)-bottom)<=(accessory ? 250 : 36) &&
        fabs(CGRectGetWidth(frame)-CGRectGetWidth(view.window.bounds))<=1;
    if (active) {
        DY778FeedTransparent(view,NO);
        if (detail) objc_setAssociatedObject(view,&DY778FeedAccessoryOwnerKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else DY778FeedRestoreChrome(view);
    DY778FeedUpdateAccessoryTree(view,view,active,0);

    BOOL story=DY778FeedIsClass(view,@"AFDViewedBottomView");
    if (story) {
        for (NSString *key in @[@"effectView",@"lineView"]) {
            id decoration=DY778Read(view,key);
            if (![decoration isKindOfClass:UIView.class] || ![decoration isDescendantOfView:view]) continue;
            if (active) DY778FeedTransparent(decoration,YES);
            else DY778FeedRestoreChrome(decoration);
        }
    }
}

static void DY778FeedUpdateDetailBottom(id coordinator) {
    if (!coordinator || !NSThread.isMainThread) return;
    [DY778FeedDetailBottomCoordinators addObject:coordinator];
    UIView *container=DY778Read(coordinator,@"containerView");
    if (![container isKindOfClass:UIView.class]) return;
    Ivar ivar=class_getInstanceVariable(object_getClass(coordinator),"_bottomBarBackgroundView");
    const char *encoding=ivar ? ivar_getTypeEncoding(ivar) : NULL;
    UIView *background=encoding && encoding[0]=='@' ? object_getIvar(coordinator,ivar) : nil;
    if (![background isKindOfClass:UIView.class]) return;
    UIViewController *detail=DY778FeedDetailOwnerForView(container);
    if (detail) [DY778FeedControllers addObject:detail];
    BOOL active=DY778FeedFullscreenEnabled && container.window &&
        CGRectGetHeight(container.window.bounds)>CGRectGetWidth(container.window.bounds) &&
        (detail ? DY778FeedTransitionContext(detail) : DY778FeedNormalContext(DY778FeedControllerForView(container)));
    if (active) {
        DY778FeedHideDecoration(background);
        DY778FeedDecoration *decoration=objc_getAssociatedObject(background,&DY778FeedDecorationKey);
        decoration.anchor=container;
    } else DY778FeedRestoreChrome(background);
    id bar=DY778Read(DY778Read(coordinator,@"activeBottomBarController"),@"bottomBarView");
    if ([bar isKindOfClass:UIView.class]) DY778FeedUpdateBottomAccessory(bar);
}

static void DY778FeedInstallDetailBottom(void) {
    Class cls=NSClassFromString(@"AWEAwemeDetailBottomBarCoordinator");
    for (NSString *name in @[@"bottomBarBackgroundView",@"setBottomBarBackgroundView:",
        @"updateBottomBarBackgroundViewWithBottomBarView:",@"detailVCViewDidAppear",@"detailVCViewDidDisappear"]) {
        SEL selector=NSSelectorFromString(name);
        NSString *key=[@"detailBottom." stringByAppendingString:name];
        Method method=DY778FeedCachedMethod(cls,selector);
        if (!method || [DY778FeedInstalledHooks containsObject:key]) continue;
        NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
        BOOL getter=signature.numberOfArguments==2 && signature.methodReturnType[0]=='@';
        BOOL noArgument=signature.numberOfArguments==2 && !strcmp(signature.methodReturnType,"v");
        BOOL objectArgument=signature.numberOfArguments==3 && !strcmp(signature.methodReturnType,"v") &&
            [signature getArgumentTypeAtIndex:2][0]=='@';
        if (!getter && !noArgument && !objectArgument) continue;
        __block IMP original=NULL;
        IMP replacement;
        if (getter) replacement=imp_implementationWithBlock(^id(id coordinator) {
            id view=((id (*)(id,SEL))original)(coordinator,selector);
            DY778FeedUpdateDetailBottom(coordinator); return view;
        });
        else if (noArgument) replacement=imp_implementationWithBlock(^(id coordinator) {
            ((void (*)(id,SEL))original)(coordinator,selector); DY778FeedUpdateDetailBottom(coordinator);
        });
        else replacement=imp_implementationWithBlock(^(id coordinator,id view) {
            ((void (*)(id,SEL,id))original)(coordinator,selector,view); DY778FeedUpdateDetailBottom(coordinator);
        });
        if (DY778Hook(cls,selector,replacement,&original)) [DY778FeedInstalledHooks addObject:key];
        else imp_removeBlock(replacement);
    }
}

static void DY778FeedInstallBottomAccessory(NSString *name, SEL selector) {
    Class cls=NSClassFromString(name);
    NSString *key=[NSString stringWithFormat:@"%@.bottomAccessory.%@",name,NSStringFromSelector(selector)];
    if (!cls || [DY778FeedInstalledHooks containsObject:key] || !DY778FeedMethodMatches(DY778FeedCachedMethod(cls,selector),NO)) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(UIView *view) {
        ((void (*)(id,SEL))original)(view,selector);
        [DY778FeedBottomAccessories addObject:view];
        DY778FeedUpdateBottomAccessory(view);
    });
    if (DY778Hook(cls,selector,replacement,&original)) [DY778FeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DY778FeedUpdateProgressContainer(UIView *container) {
        if (!NSThread.isMainThread || ![container isKindOfClass:UIView.class]) return;
        BOOL active=(DY778FeedCanExpand(container) && DY778FeedHasVisiblePage()) ||
            DY778FeedHorizontalPage(container) || DY778FeedResumingProgressPage(container);
        if (active) DY778FeedTransparent(container,NO);
        else DY778FeedRestoreChrome(container);

        for (UIView *view in container.subviews) {
            if (objc_getAssociatedObject(view, &DY778FeedProgressBackingKey)) continue;
            CGFloat red=0,green=0,blue=0,alpha=0;
            BOOL dark=[view.backgroundColor getRed:&red green:&green blue:&blue alpha:&alpha] &&
                red<.2 && green<.2 && blue<.2 && alpha>.5;
            BOOL backing=view.class==UIView.class && CGRectGetWidth(view.bounds)>=CGRectGetWidth(container.window.bounds)-2 &&
                CGRectGetHeight(view.bounds)>0 && CGRectGetHeight(view.bounds)<=128;
            if (active && backing && dark) DY778FeedTransparent(view,NO);
            else if (!active) DY778FeedRestoreChrome(view);
        }
}

static void DY778FeedInstallProgressContainer(NSString *name) {
    Class cls=NSClassFromString(name); SEL selector=@selector(layoutSubviews);
    NSString *key=[name stringByAppendingString:@".progressBacking"];
    if ([DY778FeedInstalledHooks containsObject:key] || !DY778FeedMethodMatches(DY778FeedCachedMethod(cls,selector),NO)) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(UIView *container) {
        ((void (*)(id,SEL))original)(container,selector);
        DY778FeedUpdateProgressContainer(container);
    });
    if (DY778Hook(cls,selector,replacement,&original)) [DY778FeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DY778FeedInstallProgressUpdate(NSString *className, NSString *name) {
    Class cls=NSClassFromString(className);
    SEL selector=NSSelectorFromString(name);
    NSString *key=[NSString stringWithFormat:@"%@.progress.%@",className,name];
    Method method=DY778FeedCachedMethod(cls,selector);
    if (!method || [DY778FeedInstalledHooks containsObject:key]) return;
    NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    BOOL getter=[name isEqualToString:@"progressSliderUnderView"] &&
        signature.numberOfArguments==2 && !strcmp(signature.methodReturnType,"@");
    BOOL boolean=DY778FeedMethodMatches(method,YES);
    if (!getter && !boolean && !DY778FeedMethodMatches(method,NO)) return;
    __block IMP original=NULL;
    IMP replacement;
    if (getter) replacement=imp_implementationWithBlock(^id(id progress) {
        id backing=((id (*)(id,SEL))original)(progress,selector);
        DY778FeedUpdateProgressBacking(progress,backing);
        return backing;
    });
    else if (boolean) replacement=imp_implementationWithBlock(^BOOL(id progress) {
        BOOL result=((BOOL (*)(id,SEL))original)(progress,selector);
        DY778FeedUpdateProgress(progress);
        return result;
    });
    else replacement=imp_implementationWithBlock(^(id progress) {
        ((void (*)(id,SEL))original)(progress,selector);
        DY778FeedUpdateProgress(progress);
    });
    if (DY778Hook(cls,selector,replacement,&original)) [DY778FeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DY778FeedInstallTableLayout(NSString *name) {
    Class cls=NSClassFromString(name); SEL selector=@selector(layoutSubviews);
    NSString *key=[name stringByAppendingString:@".mediaLayout"];
    if ([DY778FeedInstalledHooks containsObject:key] || !DY778FeedMethodMatches(DY778FeedCachedMethod(cls,selector),NO)) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(UIView *table) {
        ((void (*)(id,SEL))original)(table,selector);
        if (!DY778FeedFullscreenEnabled || !NSThread.isMainThread) return;
        for (UIViewController *controller in DY778FeedControllers.allObjects)
            if ([controller.viewIfLoaded isDescendantOfView:table]) DY778FeedLayoutController(controller);
    });
    if (DY778Hook(cls,selector,replacement,&original)) [DY778FeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DY778FeedInstallVisibility(NSString *name, SEL selector) {
    Class cls = NSClassFromString(name);
    if (!cls) return;
    NSString *key = [NSString stringWithFormat:@"%@.%@", name, NSStringFromSelector(selector)];
    if ([DY778FeedInstalledHooks containsObject:key]) return;
    Method method = DY778FeedCachedMethod(cls, selector);
    NSMethodSignature *signature = method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
    if (!signature || signature.numberOfArguments != 3 || strcmp(signature.methodReturnType, "v")) return;
    const char *type = [signature getArgumentTypeAtIndex:2];
    if (strcmp(type, "B") && strcmp(type, "c")) return;
    BOOL disappearing = sel_isEqual(selector, @selector(viewDidDisappear:));
    BOOL willDisappear = sel_isEqual(selector, @selector(viewWillDisappear:));
    __block IMP original = NULL;
    IMP replacement = imp_implementationWithBlock(^(UIViewController *controller, BOOL animated) {
        ((void (*)(id, SEL, BOOL))original)(controller, selector, animated);
        if (willDisappear) {
            objc_setAssociatedObject(controller,&DY778FeedSettledRefreshKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            id<UIViewControllerTransitionCoordinator> coordinator = controller.transitionCoordinator ?: controller.navigationController.transitionCoordinator;
            if (coordinator) {
                NSObject *transitionToken=[NSObject new];
                objc_setAssociatedObject(controller, &DY778FeedTransitionPendingKey, transitionToken, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                BOOL registered=[coordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {

                    BOOL transitionCancelled = context.isCancelled;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (objc_getAssociatedObject(controller, &DY778FeedTransitionPendingKey)!=transitionToken) return;
                        objc_setAssociatedObject(controller, &DY778FeedTransitionPendingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                        UIView *root = controller.viewIfLoaded;
                        BOOL returned = transitionCancelled && root.window == DY778ActiveWindow();
                        BOOL keepFullscreenBehindModal=DY778FeedCoveredByModal(controller) && root.window==DY778ActiveWindow();
                        if ((returned || keepFullscreenBehindModal) && DY778FeedPageController(controller)) {
                            [DY778FeedControllers addObject:controller];
                            DY778FeedLayoutController(controller);
                        } else if (!DY778FeedHorizontalPage(root)) {
                            [DY778FeedControllers removeObject:controller];
                            DY778FeedRestoreSubtree(root);
                        }
                        for (UIView *bar in DY778FeedTabBars.allObjects) DY778FeedUpdateTabBar(bar);
                        DY778FeedRefreshVisibleControllers(DY778ActiveWindow());
                    });
                }];
                if (!registered) objc_setAssociatedObject(controller, &DY778FeedTransitionPendingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            return;
        }
        if (disappearing) {
            if (objc_getAssociatedObject(controller, &DY778FeedTransitionPendingKey)) return;
            BOOL keep=DY778FeedFullscreenEnabled && controller.viewIfLoaded.window &&
                (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive || DY778FeedHorizontalPage(controller.viewIfLoaded) ||
                 DY778FeedCoveredByModal(controller));
            for (UIView *bar in DY778FeedTabBars.allObjects)
                if (controller.viewIfLoaded.window==bar.window && DY778FeedTabChromeActive(bar) &&
                    [objc_getAssociatedObject(bar,&DY778FeedTabSelectionKey) integerValue]==2) keep=YES;
            if (!keep) {
                [DY778FeedControllers removeObject:controller];
                DY778FeedRestoreSubtree(controller.viewIfLoaded);
            }
        } else {
            DY778FeedLayoutController(controller);
            [controller.viewIfLoaded setNeedsLayout];
            DY778FeedScheduleController(controller);
            if (sel_isEqual(selector,@selector(viewDidAppear:)) && DY778FeedFullscreenEnabled && DY778FeedPageController(controller)) {
                NSObject *token=[NSObject new];
                objc_setAssociatedObject(controller,&DY778FeedSettledRefreshKey,token,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                __weak UIViewController *weakController=controller;
                for (NSNumber *delay in @[@0.08,@0.35,@0.75]) {
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay.doubleValue*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                        UIViewController *current=weakController; UIView *root=current.viewIfLoaded;
                        if (!current || objc_getAssociatedObject(current,&DY778FeedSettledRefreshKey)!=token ||
                            !DY778FeedFullscreenEnabled || !DY778FeedVisible(root) || !DY778FeedNormalContext(current)) return;
                        DY778FeedRefreshVisibleControllers(DY778ActiveWindow());
                        for (id progress in DY778FeedProgressObjects.allObjects) DY778FeedUpdateProgress(progress);
                        for (UIView *bar in DY778FeedTabBars.allObjects) DY778FeedUpdateTabBar(bar);
                    });
                }
            }
        }
        for (UIView *bar in DY778FeedTabBars.allObjects) DY778FeedUpdateTabBar(bar);
    });
    if (DY778Hook(cls, selector, replacement, &original)) [DY778FeedInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DY778FeedInstallPreference(void) {
    if (DY778FeedOriginalPreference) return;
    Class cls = object_getClass(NSUserDefaults.standardUserDefaults);
    SEL selector = @selector(boolForKey:);
    Method method = DY778FeedCachedMethod(cls, selector);
    NSMethodSignature *signature = method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
    if (!signature || signature.numberOfArguments != 3 || [signature getArgumentTypeAtIndex:2][0] != '@') return;
    const char *type = signature.methodReturnType;
    if (strcmp(type, "B") && strcmp(type, "c")) return;
    DY778Hook(cls, selector, (IMP)DY778FeedReadPreference, &DY778FeedOriginalPreference);
}

static void DY778FeedInstallTabBarGroup(void) {
        DY778FeedQueueInstall(^{ DY778FeedInstallTabSelection(); });
        DY778FeedQueueInstall(^{ DY778FeedInstallBarLayout(@"AWENormalModeTabBar", @selector(layoutSubviews)); });
        DY778FeedQueueInstall(^{ DY778FeedInstallBarLayout(@"AWENormalModeTabBar", @selector(didMoveToWindow)); });
        for (NSString *name in @[@"didMoveToSuperview", @"p_setupUI", @"p_initBackgroundView", @"p_loadSkinContainerView", @"recoverDelayedUI"])
            DY778FeedQueueInstall(^{ DY778FeedInstallBarLayout(@"AWENormalModeTabBar", NSSelectorFromString(name)); });
        for (NSString *name in @[@"setBackgroundImagesHidden:",@"updateBackgroundImagesByHambLightModeWithProgress:",
            @"updateCompactModeViewToLightModeWithProgress:",@"setCompactBGColorFill:",@"setAwe_compactBGColorFill:",
            @"showBackgroundImagesByHambWithProgress:needReloadRenderer:",@"didAddSubview:",
            @"setBackgroundView:",@"setAwe_blurView:",@"setSkinContainerView:",@"setCompactModeBackgroundView:",
            @"setDarkBackgroundImageView:",@"setLightBackgroundImageView:",@"setSeparatorLine:",
            @"setStandardAppearance:",@"setScrollEdgeAppearance:",@"setBackgroundImage:",@"setShadowImage:",
            @"setBarTintColor:",@"setTabBarButtons:",@"setHidden:",@"setAlpha:"])
            DY778FeedQueueInstall(^{ DY778FeedInstallBarStyleUpdate(name); });
        for (NSString *name in @[@"AWENormalModeTabBarBlurView",@"AWETabBarSkinContainerView",@"_UIBarBackground"])
            DY778FeedQueueInstall(^{ DY778FeedInstallSurfaceLayout(name,@selector(layoutSubviews),YES); });
        for (NSString *name in @[@"didMoveToSuperview",@"didMoveToWindow"])
            DY778FeedQueueInstall(^{ DY778FeedInstallSurfaceLayout(@"AWENormalModeTabBarBlurView",NSSelectorFromString(name),YES); });
}

static void DY778FeedInstallFullscreenGroup(NSUInteger group) {
    if (!(DY778Bool(@"playback.homeFullscreen") || DY778TabBarStyleMode()==1)) return;
    if (group == 0) {
        DY778FeedQueueInstall(^{ DY778FeedInstallPreference(); });
        DY778FeedQueueInstall(^{ DY778FeedInstallChromeWrites(); });
        DY778FeedQueueInstall(^{ DY778FeedInstallSurfaceWrites(); });
        return;
    }
    if (group == 1) { DY778FeedInstallTabBarGroup(); return; }
    if (group == 2) {
        for (NSString *name in @[@"TTPlayerView",@"TTPlayerView2",@"TVLPlayerView"]) {
            DY778FeedQueueInstall(^{ DY778FeedInstallMediaFrame(name); });
            for (NSString *method in @[@"layoutSubviews",@"didMoveToWindow",@"didMoveToSuperview",@"updateVideoFrame"])
                DY778FeedQueueInstall(^{ DY778FeedInstallSurfaceLayout(name,NSSelectorFromString(method),NO); });
        }
        for (NSString *name in @[@"AFDImageContentView",@"_TtC23BDMultiContentContainer16ImageContentView",
            @"_TtC23BDMultiContentContainer20LivePhotoContentView"]) {
            DY778FeedQueueInstall(^{ DY778FeedInstallMediaFrame(name); });
            for (NSString *method in @[@"layoutSubviews",@"didMoveToWindow",@"didMoveToSuperview"])
                DY778FeedQueueInstall(^{ DY778FeedInstallSurfaceLayout(name,NSSelectorFromString(method),NO); });
        }
        for (NSString *name in @[@"AFDSlidesView",@"AFDSlidesClipCell",
            @"_TtC19AWEMultiContentImpl27ImageContentAdapterCellView",@"AWELivePhotoContentAdapterCellView"])
            for (NSString *method in @[@"layoutSubviews",@"didMoveToWindow",@"willDisplay",@"prepareForReuse"])
                DY778FeedQueueInstall(^{ DY778FeedInstallAlbumLayout(name,NSSelectorFromString(method)); });
        DY778FeedQueueInstall(^{ DY778FeedInstallSnapshot(); });
        for (NSString *name in @[@"AWEDPlayerFeedPlayerViewController",@"AWEDPlayerViewController_Merge",@"AWEAwemePlayVideoViewController",@"AWEPlayVideoViewController",@"AWEStoryPlayerViewController"])
            for (NSString *method in @[@"setPlayerController:",@"setPlayerViewController:",@"setGeneralPlayer:",@"setVideoController:",@"playerDidReadyForDisplay:",@"didMoveToParentViewController:"])
                DY778FeedQueueInstall(^{ DY778FeedInstallMediaAttachment(name,method); });
        for (NSString *className in @[@"AWELivePreStreamView",@"AWELivePreStream4LayerContainerView"]) {
            for (NSString *method in @[@"layoutSubviews",@"didMoveToWindow",@"reusePlayerFromLiveRoom"])
                DY778FeedQueueInstall(^{ DY778FeedInstallStreamLayout(className,method); });
            for (NSString *method in @[@"setupReuseSubViews:",@"setStreamPlayerView:",@"setBottomGradientView:",@"setGaussMaskView:",@"streamPlayerPlay:"])
                DY778FeedQueueInstall(^{ DY778FeedInstallMediaAttachment(className,method); });
        }
        for (NSString *className in @[@"AWELiveNewPreStreamViewController",@"AWEFeedLiveMultiTabPreviewStreamViewController"])
            DY778FeedQueueInstall(^{ DY778FeedInstallMediaAttachment(className,@"setStreamView:"); });
        for (NSString *method in @[@"enterLiveRoom:",@"p_preProcessPlayerBeforeEnterLiveRoom:"])
            DY778FeedQueueInstall(^{ DY778FeedInstallLiveHandoff(method); });
        return;
    }
    if (group == 3) {
        DY778FeedQueueInstall(^{ DY778FeedInstallDetailBottom(); });
        for (NSString *name in @[@"AWECommentInputViewSwiftImpl.CommentInputContainerView",
            @"AWECommentInputBackgroundView",@"AWECommentInputLynxBackgroundView",
            @"AWECommentInputViewSwiftImpl.CommentInputViewMiddleContainer",
            @"AWEMixVideoPanelMoreView",@"AWEIMFeedBottomQuickEmojiInputBar",@"AFDViewedBottomView"])
            DY778FeedQueueInstall(^{ DY778FeedInstallBottomAccessory(name,@selector(layoutSubviews)); });
        for (NSString *name in @[@"AWECommentInputBackgroundView",@"AWECommentInputLynxBackgroundView"]) {
            DY778FeedQueueInstall(^{ DY778FeedInstallBottomAccessory(name,@selector(didMoveToWindow)); });
            DY778FeedQueueInstall(^{ DY778FeedInstallBottomAccessory(name,NSSelectorFromString(@"refreshLayout")); });
        }
        for (NSString *name in @[@"AWEDPlayerProgressContainerView",@"AWEPlayInteractionProgressContainerView"])
            DY778FeedQueueInstall(^{ DY778FeedInstallProgressContainer(name); });
        DY778FeedQueueInstall(^{ DY778FeedInstallTableLayout(@"AWEFeedTableView"); });
        DY778FeedQueueInstall(^{ DY778FeedInstallTableLayout(@"AWEAwemeDetailTableView"); });
        for (NSString *className in @[@"AWEPlayInteractionProgressController", @"AWEDProgressFeedContainer", @"AWEDProgressStateChangeContainer"])
            for (NSString *name in @[@"progressSliderUnderView", @"viewDidLayoutSubviews", @"viewDidAppear",
                @"setProgressUnderViewColor", @"updateProgressSliderUnderView", @"updateProgressSlider",
                @"updateProgressSliderPositionIfNeeded", @"updateProgressSliderToStableState", @"updateProgressSliderToNormal",
                @"updateProgressSliderToWakeup", @"updateProgressSliderToStrongState", @"reapplyCurrentStateAppearance"])
                DY778FeedQueueInstall(^{ DY778FeedInstallProgressUpdate(className,name); });
        return;
    }
    NSArray<NSString *> *pageClasses = DY778FeedPageClasses();
    NSUInteger batchStart = (group - 4) * 3;
    NSUInteger batchEnd = MIN(batchStart + 3, pageClasses.count);
    for (NSUInteger index = batchStart; index < batchEnd; index++) {
        NSString *name = pageClasses[index];
        Class cls = NSClassFromString(name);
        if (!cls) continue;
        DY778FeedQueueInstall(^{ DY778FeedInstallMethod(cls, @selector(viewWillLayoutSubviews), NO, YES); });
        DY778FeedQueueInstall(^{ DY778FeedInstallMethod(cls, @selector(viewDidLayoutSubviews), NO, YES); });
        for (NSString *method in @[@"updatePlayerControllerFrame",@"updatePlayerViewLayout",@"prepareForDisplay",
            @"prepareForDisplayWithoutCoverImage",@"updatePlayerIfNeeded",@"playerUpdateLayout",@"deceleratingEndToDisplay",
            @"willDisplay",@"viewWillDisplay",@"initSlidesContentIfNeeded",@"feed_viewWillLayoutSubviews",@"insertPlayerViewDidSuccess",@"feed_insertPlayerViewDidSuccess",@"feed_afterViewDidLoad"])

                DY778FeedQueueInstall(^{ DY778FeedInstallMethod(cls,NSSelectorFromString(method),NO,YES); });
        DY778FeedQueueInstall(^{ DY778FeedInstallVisibility(name, @selector(viewWillAppear:)); });
        DY778FeedQueueInstall(^{ DY778FeedInstallVisibility(name, @selector(viewWillDisappear:)); });
        DY778FeedQueueInstall(^{ DY778FeedInstallVisibility(name, @selector(viewDidAppear:)); });
        DY778FeedQueueInstall(^{ DY778FeedInstallVisibility(name, NSSelectorFromString(@"feed_viewDidAppear:")); });
        DY778FeedQueueInstall(^{ DY778FeedInstallVisibility(name, @selector(viewDidDisappear:)); });
    }
}
static void DY778FeedInstallTipHooks(void) {
    if (!DY778Bool(@"playback.hideLiveEntryTip")) return;
    for (NSString *name in @[@"AWELiveFeedStatusLabel",@"AWELivePrestreamGuideView"])
        for (NSString *method in @[@"layoutSubviews",@"didMoveToWindow"])
            DY778FeedInstallTip(name,NSSelectorFromString(method),[name isEqualToString:@"AWELivePrestreamGuideView"]);
}

static void DY778FeedInstallGuideClassNames(NSArray<NSString *> *names, NSUInteger start) {
    if (!DY778Bool(@"playback.blockAutoLive")) return;
    NSUInteger end = MIN(start + 8, names.count);
    NSArray *decisions = @[@"enableAutoEnterRoom", @"enableNewAutoEnter", @"enableNewAutoEnterCountdownTimer"];
    NSArray *starts = @[@"p_startAutoEnter", @"p_startNewAutoEnter", @"startAutoEnterTimerIfNeed",
        @"startNewAutoEnterTimerIfNeed", @"startAutoEnterProgressIfNeed"];
    for (NSUInteger index = start; index < end; index++) {
        Class cls = NSClassFromString(names[index]);
        if (!cls) continue;
        for (NSString *name in decisions) {
            SEL selector = NSSelectorFromString(name);
            if (DY778FeedOwnMethod(cls, selector)) DY778FeedInstallMethod(cls, selector, YES, NO);
        }
        for (NSString *name in starts) {
            SEL selector = NSSelectorFromString(name);
            if (DY778FeedOwnMethod(cls, selector)) DY778FeedInstallMethod(cls, selector, NO, NO);
        }
    }
    if (end < names.count) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.025 * NSEC_PER_SEC)),
        DY778FeedHookInstallQueue(), ^{ DY778FeedInstallGuideClassNames(names, end); });
}

static NSDictionary *DY778FeedBuildGuideClassSnapshot(BOOL force, int knownCount) {
    int count = objc_getClassList(NULL, 0);
    if (count <= 0 || (!force && count == knownCount)) return nil;
    Class *classes = (__unsafe_unretained Class *)calloc((size_t)count, sizeof(Class));
    if (!classes) return nil;
    int actual = MIN(count, objc_getClassList(classes, count));
    Class guide = objc_getClass("AWELiveGuideElement");
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (int index = 0; index < actual; index++)
        if (DY778FeedGuideClass(classes[index], guide)) [names addObject:NSStringFromClass(classes[index])];
    free(classes);
    return @{@"count": @(actual), @"classes": [names copy]};
}

static void DY778FeedScheduleGuideClassScan(BOOL force) {
    if (!DY778Bool(@"playback.blockAutoLive") || DY778FeedGuideScanPending) return;
    DY778FeedLoadCapabilities();
    if (DY778FeedCachedGuideNames) { DY778FeedInstallGuideClassNames(DY778FeedCachedGuideNames,0); return; }
    DY778FeedGuideScanPending = YES;
    int knownCount = DY778FeedKnownClassCount;
    __block NSDictionary *snapshot = nil;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        snapshot = DY778FeedBuildGuideClassSnapshot(force, knownCount);
        dispatch_async(DY778FeedHookInstallQueue(), ^{
            DY778FeedGuideScanPending = NO;
            if (!snapshot || !DY778Bool(@"playback.blockAutoLive")) return;
            DY778FeedKnownClassCount = [snapshot[@"count"] intValue];
            DY778FeedCachedGuideNames=snapshot[@"classes"]; DY778FeedCapabilityDirty=YES;
            DY778FeedSaveCapabilities();
            DY778FeedInstallGuideClassNames(snapshot[@"classes"], 0);
        });
    });
}

static void DY778FeedInstallAutomaticEntryHooks(void) {
    if (!DY778Bool(@"playback.blockAutoLive")) return;
    DY778FeedScheduleGuideClassScan(DY778FeedKnownClassCount == 0);

    DY778FeedInstallAutoControl(@"AWELiveAutoEnterFrequencyControll", @"enableAutoEnter:", 1, YES, NO);
    DY778FeedInstallAutoControl(@"AWELiveAutoEnterFrequencyControll", @"canStartAutoEnterByStrongControl:", 1, YES, NO);
    DY778FeedInstallAutoControl(@"AWELiveAutoEnterFrequencyControll", @"canStartAutoEnter:with:", 2, YES, NO);
    DY778FeedInstallAutoControl(@"AWELiveNewAutoEnterFrequencyControll", @"canStartAutoEnterWithRoom:enterFrom:configDict:", 3, YES, NO);
    DY778FeedInstallAutoControl(@"AWELiveEntry", @"canPreviewLiveAutoEnter:", 1, NO, NO);
    DY778FeedInstallAutoControl(@"AWELiveFeedStatusViewModel", @"enableAutoEnterLive", 0, NO, NO);
    DY778FeedInstallAutoControl(@"AWEFeedLiveMultiTabPreviewStreamViewController", @"enableTriggerAutoEnter:", 0, NO, YES);
    DY778FeedInstallAutoControl(@"AWELiveNewPreStreamViewController", @"setAutoEnterEnable:", 0, NO, YES);}

static void DY778FeedFinishAvailableClassInstall(NSUInteger generation);
static void DY778FeedInstallFullscreenStep(NSUInteger step, NSUInteger generation) {
    if (generation != DY778FeedInstallGeneration) return;

    NSUInteger current=((DY778Bool(@"playback.homeFullscreen") || DY778TabBarStyleMode()==1) ? 1 : 0) |
        (DY778Bool(@"playback.blockAutoLive") ? 2 : 0) | (DY778Bool(@"playback.hideLiveEntryTip") ? 4 : 0) |
        (DY778TabBarStyleMode() ? 8 : 0);
    DY778FeedInstallPlanOptions &= current;
    if (!DY778FeedInstallWork) {
        DY778FeedInstallWork=[NSMutableArray new]; DY778FeedInstallWorkIndex=0;
        DY778FeedInstallWorkOptions=step==0 ? DY778FeedInstallPlanOptions&6 : 0;
        if (step==1 && (DY778FeedInstallPlanOptions&1))
            DY778FeedInstallWorkOptions |= DY778FeedInstallPlanOptions&8;
        if (DY778FeedInstallPlanOptions&1) DY778FeedInstallFullscreenGroup(step);
        if (step==0) {
            if ((DY778FeedInstallPlanOptions&8) && !(DY778FeedInstallPlanOptions&1)) {
                DY778FeedQueueInstall(^{ DY778FeedInstallChromeWrites(); });
                DY778FeedInstallTabBarGroup();
                DY778FeedInstallWorkOptions |= 8;
            }
            if (DY778FeedInstallPlanOptions&4) DY778FeedQueueInstall(^{ DY778FeedInstallTipHooks(); });
            if (DY778FeedInstallPlanOptions&2) DY778FeedQueueInstall(^{ DY778FeedInstallAutomaticEntryHooks(); });
        }
    }
    NSTimeInterval start=NSProcessInfo.processInfo.systemUptime;
    NSUInteger completed=0;
    while (DY778FeedInstallWorkIndex<DY778FeedInstallWork.count && completed<4) {
        void (^work)(void)=DY778FeedInstallWork[DY778FeedInstallWorkIndex++]; work(); completed++;
        if (NSProcessInfo.processInfo.systemUptime-start>=.002) break;
    }
    NSTimeInterval slice=NSProcessInfo.processInfo.systemUptime-start;

    DY778FeedLongestInstallSlice=MAX(DY778FeedLongestInstallSlice,slice);
    if (DY778FeedInstallWorkIndex<DY778FeedInstallWork.count) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.016*NSEC_PER_SEC)),DY778FeedHookInstallQueue(),
            ^{ DY778FeedInstallFullscreenStep(step,generation); });
        return;
    }
    DY778FeedInstallWork=nil;

    DY778FeedCompletedOptions |= DY778FeedInstallWorkOptions&DY778FeedInstallPlanOptions;
    NSUInteger lastStep=3+(DY778FeedPageClasses().count+2)/3;
    if (step==lastStep) DY778FeedCompletedOptions |= DY778FeedInstallPlanOptions&1;
    if (step < lastStep && (DY778FeedInstallPlanOptions&1)) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), DY778FeedHookInstallQueue(),
            ^{ DY778FeedInstallFullscreenStep(step + 1, generation); });
        return;
    }
    DY778FeedFinishAvailableClassInstall(generation);
}

static void DY778FeedFinishAvailableClassInstall(NSUInteger generation) {
    if (generation != DY778FeedInstallGeneration) return;
    DY778FeedInstallScheduled = NO;
    DY778FeedSaveCapabilities();
    dispatch_async(dispatch_get_main_queue(), ^{
        if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
        if (DY778TabBarStyleMode()) DY778RefreshFeedPresentation();
        else if ((DY778Bool(@"playback.homeFullscreen") || DY778TabBarStyleMode()==1)) DY778FeedRefreshVisibleControllers(DY778ActiveWindow());
    });
    DY778FeedInstallNeedsRetry = NO;
    DY778FeedScheduleAvailableClassInstall();
}

static void DY778FeedScheduleAvailableClassInstall(void) {
    dispatch_async(DY778FeedHookInstallQueue(), ^{
        NSUInteger desired=((DY778Bool(@"playback.homeFullscreen") || DY778TabBarStyleMode()==1) ? 1 : 0) |
            (DY778Bool(@"playback.blockAutoLive") ? 2 : 0) | (DY778Bool(@"playback.hideLiveEntryTip") ? 4 : 0) |
            (DY778TabBarStyleMode() ? 8 : 0);
        if (!desired || (desired & DY778FeedCompletedOptions)==desired) return;
        if (DY778FeedInstallScheduled) { DY778FeedInstallNeedsRetry = YES; return; }
        DY778FeedInstallScheduled = YES;
        DY778FeedInstallPlanOptions=desired;
        NSUInteger generation = ++DY778FeedInstallGeneration;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), DY778FeedHookInstallQueue(),
            ^{ DY778FeedInstallFullscreenStep(0, generation); });
    });
}

static void DY778FeedInstallAvailableClasses(void) {
    DY778FeedScheduleAvailableClassInstall();
}

void DY778RefreshFeedPresentation(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DY778RefreshFeedPresentation(); });
        return;
    }
    BOOL previousTip=DY778FeedHideLiveTip;
    DY778FeedHideLiveTip=DY778Bool(@"playback.hideLiveEntryTip");
    BOOL visualPreferenceChanged = previousTip != DY778FeedHideLiveTip;
    if (previousTip && !DY778FeedHideLiveTip)
        for (UIView *part in DY778FeedMaskedTips.allObjects) DY778FeedMaskTip(part,NO);
    BOOL wasFullscreen = DY778FeedFullscreenEnabled;
    BOOL fullscreenPreference = (DY778Bool(@"playback.homeFullscreen") || DY778TabBarStyleMode()==1);
    visualPreferenceChanged |= wasFullscreen != fullscreenPreference;
    DY778FeedFullscreenEnabled = fullscreenPreference;
    if (wasFullscreen != DY778FeedFullscreenEnabled) {
        [NSNotificationCenter.defaultCenter postNotificationName:NSUserDefaultsDidChangeNotification
            object:NSUserDefaults.standardUserDefaults];
        DY778FeedRestoreSubtree(nil);
        for (UIViewController *controller in DY778FeedControllers.allObjects) {
            [controller.viewIfLoaded setNeedsLayout];
        }
    }
    DY778FeedInstallAvailableClasses();
    DY778FeedRefreshAutoEnableRequests();
    if (DY778Bool(@"playback.blockAutoLive"))
        for (id element in DY778FeedGuideInstances.allObjects) DY778FeedStopAutoEntry(element);

    if (DY778TabBarStyleMode()) {
        UIWindow *styleWindow=DY778ActiveWindow();
        NSMutableArray *pending=styleWindow ? [NSMutableArray arrayWithObject:styleWindow] : [NSMutableArray new];
        NSUInteger visited=0;
        while (pending.count && visited++<2048) {
            UIView *view=pending.lastObject; [pending removeLastObject];
            if (DY778FeedIsClass(view,@"AWENormalModeTabBar")) [DY778FeedTabBars addObject:view];
            else [pending addObjectsFromArray:view.subviews];
        }
    }
    for (UIView *bar in DY778FeedTabBars.allObjects) DY778FeedUpdateTabBar(bar);
    if (!DY778FeedFullscreenEnabled && !DY778FeedHideLiveTip) return;
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    UIWindow *window = DY778ActiveWindow();
    if (!window) return;
    if (DY778FeedFullscreenEnabled) DY778FeedRefreshVisibleControllers(window);
    if (DY778FeedHideLiveTip) DY778FeedStartWindowRefresh(window, visualPreferenceChanged);
}

static BOOL DY778FeedMountedController(UIViewController *controller, UIWindow *window) {
    UIView *root=controller.viewIfLoaded;
    if (!root || root.window!=window || !DY778FeedVisible(root)) return NO;
    CGRect frame=[root convertRect:root.bounds toView:window], bounds=window.bounds;
    CGFloat width=MIN(CGRectGetMaxX(frame),CGRectGetMaxX(bounds))-MAX(CGRectGetMinX(frame),CGRectGetMinX(bounds));
    CGFloat height=MIN(CGRectGetMaxY(frame),CGRectGetMaxY(bounds))-MAX(CGRectGetMinY(frame),CGRectGetMinY(bounds));
    return width>=CGRectGetWidth(bounds)*.65 && height>=MIN(CGRectGetHeight(frame),CGRectGetHeight(bounds))*.5 && height>0;
}

static void DY778FeedDiscoverMountedState(UIWindow *window, UIViewController *top) {
    NSMutableArray<UIViewController *> *pending=[NSMutableArray new];
    for (UIViewController *owner=top;owner && pending.count<32;owner=owner.parentViewController) [pending addObject:owner];
    id windowRoot=DY778Read(window,@"rootViewController");
    if ([windowRoot isKindOfClass:UIViewController.class]) [pending addObject:windowRoot];
    NSHashTable *seen=[NSHashTable weakObjectsHashTable];
    NSMutableArray<UIView *> *pageViews=[NSMutableArray new];
    NSUInteger inspected=0;
    while (pending.count && inspected++<64) {
        UIViewController *controller=pending.firstObject; [pending removeObjectAtIndex:0];
        if ([seen containsObject:controller]) continue;
        [seen addObject:controller];
        if (!DY778FeedMountedController(controller,window)) continue;
        BOOL page=DY778FeedPageController(controller);
        if (page && !DY778FeedNormalContext(controller)) continue;

        if (DY778FeedIsClass(controller,@"AWENormalModeTabBarController")) {
            id bar=DY778Read(controller,@"awe_tabBar");
            if ([bar isKindOfClass:UIView.class] && [bar window]==window) [DY778FeedTabBars addObject:bar];
        }
        if (page) {
            DY778FeedLayoutController(controller);
            [pageViews addObject:controller.viewIfLoaded];
            [controller.viewIfLoaded setNeedsLayout];

            id cell=DY778Read(controller,@"currentCell");
            id cellController=DY778Read(cell,@"viewController");
            if ([cellController isKindOfClass:UIViewController.class]) [pending addObject:cellController];
            for (NSString *key in @[@"playerViewController",@"videoController",@"interactionController",@"currentInteractionController",@"generalPlayer"]) {
                id child=DY778Read(controller,key);
                if ([child isKindOfClass:UIViewController.class] && child!=controller) [pending addObject:child];
            }
        } else if (DY778FeedIsClass(controller,@"AWEFeedCellViewController") || DY778FeedIsClass(controller,@"AWEAwemeDetailCellViewController")) {
            id interaction=DY778Read(controller,@"interactionController");
            if ([interaction isKindOfClass:UIViewController.class]) [pending addObject:interaction];
        }
        if ([controller isKindOfClass:UINavigationController.class]) {
            UIViewController *child=((UINavigationController *)controller).visibleViewController;
            if (child) [pending addObject:child];
        } else if ([controller isKindOfClass:UITabBarController.class]) {
            UIViewController *child=((UITabBarController *)controller).selectedViewController;
            if (child) [pending addObject:child];
        } else {
            id children=DY778Read(controller,@"childViewControllers");
            if ([children isKindOfClass:NSArray.class])
                for (id child in children) if ([child isKindOfClass:UIViewController.class] && [pending count]<96) [pending addObject:child];
        }
        for (UIView *view in controller.viewIfLoaded.subviews)
            if (DY778FeedIsClass(view,@"AWENormalModeTabBar")) [DY778FeedTabBars addObject:view];
    }

    NSHashTable *seenViews=[NSHashTable weakObjectsHashTable];
    NSUInteger visited=0;
    while (pageViews.count && visited++<512) {
        UIView *view=pageViews.lastObject; [pageViews removeLastObject];
        if ([seenViews containsObject:view] || !DY778FeedVisible(view)) continue;
        [seenViews addObject:view];
        if (DY778FeedIsClass(view,@"AWEDPlayerProgressContainerView") || DY778FeedIsClass(view,@"AWEPlayInteractionProgressContainerView"))
            DY778FeedUpdateProgressContainer(view);
        [pageViews addObjectsFromArray:view.subviews];
    }
}

static void DY778FeedRefreshVisibleControllers(UIWindow *window) {
    if (!NSThread.isMainThread || !DY778FeedFullscreenEnabled || !window) return;
    UIViewController *controller = DY778TopController();
    DY778FeedDiscoverMountedState(window,controller);
    NSUInteger inspected = 0;
    NSUInteger refreshed = 0;
    while (controller && inspected < 32 && refreshed < 4) {
        inspected++;
        UIView *root = controller.viewIfLoaded;
        if (root && root.window == window && DY778FeedPageController(controller)) {
            DY778FeedLayoutController(controller);
            [root setNeedsLayout];
            refreshed++;
        }
        controller = controller.parentViewController;
    }

    for (id progress in DY778FeedProgressObjects.allObjects) DY778FeedUpdateProgress(progress);
    for (UIView *bar in DY778FeedTabBars.allObjects) DY778FeedUpdateTabBar(bar);
}

static void DY778FeedStartWindowRefresh(UIWindow *window, BOOL forceRetry) {
    if (!window || !NSThread.isMainThread) return;
    if (DY778FeedTreeRefreshPending) {
        DY778FeedTreeRefreshNeedsRetry |= forceRetry;
        return;
    }
    DY778FeedTreeRefreshPending = YES;
    DY778FeedRefreshBatch *batch = [DY778FeedRefreshBatch new];
    batch.window = window;
    batch.pendingViews = [NSMutableArray arrayWithObject:window];
    batch.generation = ++DY778FeedTreeRefreshGeneration;
    dispatch_async(dispatch_get_main_queue(), ^{ DY778FeedProcessWindowRefreshBatch(batch); });
}

static void DY778FeedProcessWindowRefreshBatch(DY778FeedRefreshBatch *batch) {
    if (batch.generation != DY778FeedTreeRefreshGeneration) return;
    if (!DY778FeedHideLiveTip) {
        DY778FeedTreeRefreshPending = NO;
        DY778FeedTreeRefreshNeedsRetry = NO;
        return;
    }
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
        !batch.window || batch.window != DY778ActiveWindow()) {
        DY778FeedTreeRefreshPending = NO;
        DY778FeedTreeRefreshNeedsRetry = NO;
        return;
    }
    NSUInteger processed = 0;
    while (batch.pendingViews.count && batch.visited < 2048 && processed++ < 128) {
        UIView *view = batch.pendingViews.lastObject;
        [batch.pendingViews removeLastObject];
        batch.visited++;
        if (DY778FeedHideLiveTip) {
            if (DY778FeedIsClass(view,@"AWELiveFeedStatusLabel")) DY778FeedUpdateTip(view,NO);
            else if (DY778FeedIsClass(view,@"AWELivePrestreamGuideView")) DY778FeedUpdateTip(view,YES);
        }
        [batch.pendingViews addObjectsFromArray:view.subviews];
    }
    if (batch.pendingViews.count && batch.visited < 2048) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.01 * NSEC_PER_SEC)), dispatch_get_main_queue(),
            ^{ DY778FeedProcessWindowRefreshBatch(batch); });
        return;
    }
    DY778FeedTreeRefreshPending = NO;
    if (DY778FeedTreeRefreshNeedsRetry) {
        DY778FeedTreeRefreshNeedsRetry = NO;
        DY778FeedStartWindowRefresh(DY778ActiveWindow(), YES);
    }
}

static void DY778FeedScheduleRefresh(void) {
    if (!NSThread.isMainThread || !DY778FeedFullscreenEnabled || DY778FeedRefreshPending) return;
    DY778FeedRefreshPending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        DY778FeedRefreshPending = NO;
        DY778RefreshFeedPresentation();
    });
}

static void DY778FeedScheduleLifecycleRefresh(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DY778FeedScheduleLifecycleRefresh(); });
        return;
    }
    if (DY778FeedLifecycleRefreshPending) return;
    DY778FeedLifecycleRefreshPending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DY778FeedLifecycleRefreshPending = NO;
        if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
        if ((DY778Bool(@"playback.homeFullscreen") || DY778TabBarStyleMode()==1) || DY778Bool(@"playback.hideLiveEntryTip") || DY778TabBarStyleMode())
            DY778RefreshFeedPresentation();
        else
            DY778FeedRefreshAutoEnableRequests();
    });
}

void DY778InstallFeedPresentationHooks(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DY778InstallFeedPresentationHooks(); });
        return;
    }
    DY778FeedFullscreenEnabled = (DY778Bool(@"playback.homeFullscreen") || DY778TabBarStyleMode()==1);
    DY778FeedHideLiveTip = DY778Bool(@"playback.hideLiveEntryTip");
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        DY778FeedChangedViews = [NSHashTable weakObjectsHashTable];
        DY778FeedTabBars = [NSHashTable weakObjectsHashTable];
        DY778FeedSnapshots = [NSHashTable weakObjectsHashTable];
        DY778FeedControllers = [NSHashTable weakObjectsHashTable];
        DY778FeedProgressObjects = [NSHashTable weakObjectsHashTable];
        DY778FeedDetailBottomCoordinators = [NSHashTable weakObjectsHashTable];
        DY778FeedBottomAccessories = [NSHashTable weakObjectsHashTable];
        DY778FeedInstalledHooks = [NSMutableSet new];
        DY778FeedGuideInstances = [NSHashTable weakObjectsHashTable];
        DY778FeedMaskedTips = [NSHashTable weakObjectsHashTable];
        DY778FeedAutoEnableInstances = [NSHashTable weakObjectsHashTable];
        DY778FeedLastBlockAutoLive = DY778Bool(@"playback.blockAutoLive");
        [NSNotificationCenter.defaultCenter addObserverForName:DY778PreferencesChangedNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                NSString *key = note.userInfo[@"key"];
                if (!key.length || [key isEqualToString:@"playback.homeFullscreen"] || [key isEqualToString:@"playback.tabBarStyle"]) DY778RefreshFeedPresentation();
                else if ([key isEqualToString:@"playback.blockAutoLive"]) {
                    DY778FeedInstallAvailableClasses();
                    DY778FeedRefreshAutoEnableRequests();
                    if (DY778Bool(@"playback.blockAutoLive"))
                        for (id element in DY778FeedGuideInstances.allObjects) DY778FeedStopAutoEntry(element);
                } else if ([key isEqualToString:@"playback.hideLiveEntryTip"]) DY778RefreshFeedPresentation();
            }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil
            queue:nil usingBlock:^(NSNotification *note) {
                NSArray *names=note.userInfo[NSLoadedClasses];
                BOOL relevant=names.count==0;
                for (NSString *name in names)
                    if ([name hasPrefix:@"AWE"] || [name hasPrefix:@"AWED"] || [name hasPrefix:@"TTPlayer"] || [name hasPrefix:@"TVLPlayer"] || [name hasPrefix:@"Feed"]) { relevant=YES; break; }

                if (!relevant) return;
                dispatch_async(DY778FeedHookInstallQueue(), ^{
                    DY778FeedLoadCapabilities();
                    if (!names.count) [DY778FeedCapabilities removeAllObjects];
                    else for (NSString *name in names) [DY778FeedCapabilities removeObjectForKey:name];
                    DY778FeedCachedGuideNames=nil; DY778FeedKnownClassCount=0;
                    DY778FeedCompletedOptions=0;
                    DY778FeedCapabilityDirty=YES;
                    if (atomic_exchange(&DY778FeedClassInstallScheduled,true)) return;
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.0*NSEC_PER_SEC)),DY778FeedHookInstallQueue(), ^{
                        DY778FeedClassInstallScheduled=NO;
                        DY778FeedCompletedOptions=0;
                        DY778FeedInstallAvailableClasses();
                    });
                });
            }];
        for (NSNotificationName name in @[UIApplicationWillEnterForegroundNotification, UISceneWillEnterForegroundNotification]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
                usingBlock:^(__unused NSNotification *note) {
                    if (!DY778FeedFullscreenEnabled) return;
                    for (id progress in DY778FeedProgressObjects.allObjects) DY778FeedUpdateProgress(progress);
                }];
        }
        for (NSNotificationName name in @[UIApplicationDidBecomeActiveNotification, UISceneDidActivateNotification,
            UIWindowDidBecomeVisibleNotification, UIWindowDidBecomeKeyNotification]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil
                usingBlock:^(__unused NSNotification *note) {
                    if (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return;
                    DY778FeedScheduleLifecycleRefresh();
                }];
        }
    });
    if (DY778FeedFullscreenEnabled) {
        DY778FeedInstallPreference();
        DY778FeedInstallBarLayout(@"AWENormalModeTabBar",@selector(layoutSubviews));
        DY778FeedInstallBarLayout(@"AWENormalModeTabBar",@selector(didMoveToWindow));
        DY778FeedInstallSurfaceLayout(@"_UIBarBackground",@selector(layoutSubviews),YES);
        DY778FeedInstallSnapshot();
        DY778FeedInstallBottomAccessory(@"AWEMixVideoPanelMoreView",@selector(layoutSubviews));
    }
    DY778FeedInstallAvailableClasses();
    DY778FeedRefreshAutoEnableRequests();
    if ((DY778Bool(@"playback.homeFullscreen") || DY778TabBarStyleMode()==1) || DY778Bool(@"playback.hideLiveEntryTip") || DY778TabBarStyleMode())
        DY778FeedScheduleLifecycleRefresh();
}
