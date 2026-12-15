// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778PinchGuard.h"
#import "DY778Core.h"
#import <math.h>
#import <string.h>

static char DY778PinchEntryKey;
static NSMutableSet<NSString *> *DY778PinchHooks;

static BOOL DY778PinchMethod(Method method,const char *result,NSArray<NSString *> *arguments) {
    if (!method || method_getNumberOfArguments(method)!=arguments.count+2) return NO;
    char type[128]={0}; method_getReturnType(method,type,sizeof(type));
    if (strcmp(type,result)) return NO;
    for (NSUInteger i=0;i<arguments.count;i++) {
        method_getArgumentType(method,(unsigned)i+2,type,sizeof(type));
        if (![arguments[i] isEqualToString:[NSString stringWithUTF8String:type]]) return NO;
    }
    return YES;
}
static BOOL DY778PinchPage(id page) {
    return [page isKindOfClass:NSClassFromString(@"AFDPureModePageContainerViewController")];
}
static UIViewController *DY778PinchOwner(UICollectionView *collection) {
    Class listClass=NSClassFromString(@"AFDPureModePageListViewController");
    UIResponder *responder=collection;
    UIViewController *list=nil;
    for (NSUInteger depth=0;responder && depth<64;depth++,responder=responder.nextResponder) {
        if ([responder isKindOfClass:listClass]) { list=(id)responder; break; }
    }
    if (!list.viewIfLoaded || ![collection isDescendantOfView:list.viewIfLoaded]) return nil;
    UIViewController *page=list.parentViewController;
    for (NSUInteger depth=0;page && depth<32;depth++,page=page.parentViewController) {
        if (DY778PinchPage(page)) return page;
    }
    return nil;
}
static BOOL DY778PinchBlocksVertical(UICollectionView *collection,UIGestureRecognizer *gesture) {
    if (!NSThread.isMainThread || !DY778Bool(@"playback.pinchLock") ||
        UIApplication.sharedApplication.applicationState!=UIApplicationStateActive || !collection.window ||
        collection.hidden || collection.alpha<=.01 || !collection.userInteractionEnabled || !collection.scrollEnabled) return NO;
    UIPanGestureRecognizer *pan=collection.panGestureRecognizer;
    if (gesture!=pan || gesture.view!=collection || !pan.enabled || pan.numberOfTouches!=1 ||
        (pan.state!=UIGestureRecognizerStatePossible && pan.state!=UIGestureRecognizerStateBegan)) return NO;

    CGPoint direction=[pan translationInView:collection];
    if (direction.x==0 && direction.y==0) direction=[pan velocityInView:collection];
    if (!isfinite(direction.x) || !isfinite(direction.y) || fabs(direction.y)<=fabs(direction.x)) return NO;
    UIViewController *page=DY778PinchOwner(collection);
    if (!page || ![objc_getAssociatedObject(page,&DY778PinchEntryKey) boolValue] ||
        page.viewIfLoaded.window!=collection.window || ![collection isDescendantOfView:page.viewIfLoaded] ||
        page.viewIfLoaded.hidden || page.viewIfLoaded.alpha<=.01 || page.isBeingDismissed || page.isBeingPresented ||
        page.isMovingFromParentViewController || page.presentedViewController) return NO;
    id context=DY778Read(page,@"currentCellVCContext");
    if (![context isKindOfClass:NSClassFromString(@"AFDPureModePageContext")]) return NO;

    if ([DY778Read(context,@"isInScaleMode") boolValue] || [DY778Read(context,@"isInAlbumPreview") boolValue] ||
        [DY778Read(context,@"isEnteringPureMode") boolValue] || [DY778Read(context,@"isHorizontalScrolling") boolValue] ||
        [DY778Read(DY778Read(page,@"context"),@"isEnteringPureMode") boolValue]) return NO;
    return YES;
}
static void DY778PinchInstallKnownHooks(void) {
    if (!DY778Bool(@"playback.pinchLock")) return;
    NSString *entryName=@"AFDPinchZoomEventTracker";
    Class tracker=NSClassFromString(entryName);
    SEL entry=NSSelectorFromString(@"configWithPureModeVC:isEnterPinchView:isPinchTransition:");
    if (![DY778PinchHooks containsObject:entryName] &&
        DY778PinchMethod(class_getInstanceMethod(tracker,entry),"v",@[@"@",@(@encode(BOOL)),@(@encode(BOOL))])) {
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id owner,id page,BOOL entering,BOOL interactive) {
            ((void (*)(id,SEL,id,BOOL,BOOL))original)(owner,entry,page,entering,interactive);

            if (NSThread.isMainThread && entering && DY778PinchPage(page))
                objc_setAssociatedObject(page,&DY778PinchEntryKey,@(interactive),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        });
        BOOL installed=DY778Hook(tracker,entry,replacement,&original);
        if (installed) [DY778PinchHooks addObject:entryName]; else imp_removeBlock(replacement);
        DY778RecordHook(@"PinchGuard.NativeEntry",installed);
    }
    if (![DY778PinchHooks containsObject:entryName]) return;
    for (NSString *name in @[@"AWEFeedPlayControlImpl.PureModePageCollectionView",@"_TtC22AWEFeedPlayControlImpl26PureModePageCollectionView"]) {
        Class cls=NSClassFromString(name); if (!cls || ![cls isSubclassOfClass:UICollectionView.class]) continue;
        NSString *key=NSStringFromClass(cls); if ([DY778PinchHooks containsObject:key]) continue;
        SEL begin=@selector(gestureRecognizerShouldBegin:);
        if (!DY778PinchMethod(class_getInstanceMethod(cls,begin),@encode(BOOL),@[@"@"])) continue;
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^BOOL(UICollectionView *owner,UIGestureRecognizer *gesture) {
            BOOL allowed=((BOOL (*)(id,SEL,id))original)(owner,begin,gesture);
            return allowed && !DY778PinchBlocksVertical(owner,gesture);
        });
        BOOL installed=DY778Hook(cls,begin,replacement,&original);
        if (installed) [DY778PinchHooks addObject:key]; else imp_removeBlock(replacement);
        DY778RecordHook(@"PinchGuard.VerticalSwipe",installed);
    }
}
void DY778InstallPinchGuard(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DY778InstallPinchGuard(); }); return; }
    static dispatch_once_t once;
    dispatch_once(&once,^{
        DY778PinchHooks=[NSMutableSet new];
        [NSNotificationCenter.defaultCenter addObserverForName:DY778PreferencesChangedNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                NSString *key=note.userInfo[@"key"];
                if (!key.length || [key isEqualToString:@"playback.pinchLock"]) DY778PinchInstallKnownHooks();
            }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            for (NSString *name in note.userInfo[NSLoadedClasses]) {
                if ([name isEqualToString:@"AFDPinchZoomEventTracker"] ||
                    [name isEqualToString:@"AWEFeedPlayControlImpl.PureModePageCollectionView"] ||
                    [name isEqualToString:@"_TtC22AWEFeedPlayControlImpl26PureModePageCollectionView"]) {
                    dispatch_async(dispatch_get_main_queue(),^{ DY778PinchInstallKnownHooks(); }); break;
                }
            }
        }];
    });
    DY778PinchInstallKnownHooks();
}
