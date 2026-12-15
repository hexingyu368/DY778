// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778AudioPlaybackScope.h"
#import "DY778Core.h"
#import "DY778QuickSettings.h"
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <stdatomic.h>
#import <time.h>

static atomic_uint_fast64_t DY778APGeneration=1, DY778APGrant, DY778APDeadline, DY778APResumeFloor;
static atomic_bool DY778APInterrupted, DY778APMediaLost, DY778APInactive, DY778APRegistration;
static NSHashTable *DY778APCreationPages;
static __weak id DY778APCurrent;
static NSString *DY778APReason=@"等待前台视频或非互动直播";
@interface DY778APOwner : NSObject { @public atomic_bool released; }
@property(nonatomic,weak) id owner;
@property(nonatomic) BOOL displayed;
@property(nonatomic) uint64_t evidence;
@end
@implementation DY778APOwner
@end
static NSMutableArray<DY778APOwner *> *DY778APOwners;
static NSTimer *DY778APTimer;
static const NSUInteger DY778APOwnerLimit=32;
static BOOL DY778APOwnerOverflow;
static char DY778APOwnerLifetimeKey;
static atomic_bool DY778APCleanupPending;
static void DY778APRefresh(void);
static BOOL DY778APReconcileTimer(void);

@interface DY778APOwnerLifetime : NSObject
@property(nonatomic,weak) DY778APOwner *record;
@end
@implementation DY778APOwnerLifetime
- (void)dealloc {
    DY778APOwner *record=_record;
    if (!record) return;
    atomic_store_explicit(&record->released,true,memory_order_release);
    DY778AudioPlaybackScopeInvalidate();
    if (!atomic_exchange_explicit(&DY778APCleanupPending,true,memory_order_acq_rel))
        dispatch_async(dispatch_get_main_queue(),^{
            atomic_store_explicit(&DY778APCleanupPending,false,memory_order_release);
            DY778APReconcileTimer();
        });
}
@end
static void DY778APPruneOwners(void) {
    for (NSUInteger i=DY778APOwners.count;i>0;i--) {
        DY778APOwner *record=DY778APOwners[i-1];
        if (!record.owner || !record.displayed || atomic_load_explicit(&record->released,memory_order_acquire))
            [DY778APOwners removeObjectAtIndex:i-1];
    }
}
static BOOL DY778APReconcileTimer(void) {
    if (!NSThread.isMainThread) return NO;
    DY778APPruneOwners();
    double boost=DY778Number(@"playback.audioBoost");
    BOOL enabled=isfinite(boost) && boost>=30 && boost<=300 && floor(boost)==boost;
    BOOL active=UIApplication.sharedApplication.applicationState==UIApplicationStateActive &&
        !atomic_load_explicit(&DY778APInactive,memory_order_acquire);
    BOOL running=enabled && active && DY778APOwners.count && !DY778APOwnerOverflow &&
        !atomic_load_explicit(&DY778APInterrupted,memory_order_acquire) &&
        !atomic_load_explicit(&DY778APMediaLost,memory_order_acquire);
    if (!running) {
        [DY778APTimer invalidate];DY778APTimer=nil;
        atomic_store_explicit(&DY778APGrant,0,memory_order_release);
        DY778APCurrent=nil;
        DY778APReason=DY778APOwnerOverflow ? @"可见播放器过多，本次启动保持原声" :
            !enabled ? @"声音增强已关闭" : !active ? @"非前台，声音增强旁路" : @"等待前台视频或非互动直播";
        return NO;
    }
    if (!DY778APTimer) {
        DY778APTimer=[NSTimer timerWithTimeInterval:0.1 repeats:YES block:^(__unused NSTimer *t){ DY778APRefresh(); }];
        [NSRunLoop.mainRunLoop addTimer:DY778APTimer forMode:NSRunLoopCommonModes];
    }
    return YES;
}
static uint64_t DY778APNow(void) {
    struct timespec t={0};
    if (clock_gettime(CLOCK_MONOTONIC,&t)!=0) return UINT64_MAX;
    return (uint64_t)t.tv_sec*1000000000ull+(uint64_t)t.tv_nsec;
}
void DY778AudioPlaybackScopeInvalidate(void) {
    atomic_fetch_add_explicit(&DY778APGeneration,1,memory_order_acq_rel);
    atomic_store_explicit(&DY778APGrant,0,memory_order_release);
}
uint64_t DY778AudioPlaybackScopeToken(void) {
    uint64_t token=atomic_load_explicit(&DY778APGrant,memory_order_acquire);
    if (!token || token!=atomic_load_explicit(&DY778APGeneration,memory_order_acquire) ||
        atomic_load_explicit(&DY778APInterrupted,memory_order_acquire) ||
        atomic_load_explicit(&DY778APMediaLost,memory_order_acquire) ||
        atomic_load_explicit(&DY778APInactive,memory_order_acquire) ||
        DY778APNow()>atomic_load_explicit(&DY778APDeadline,memory_order_acquire)) return 0;
    return token;
}
static id DY778APRead(id owner,NSString *key) {
    if (!owner || ![owner respondsToSelector:NSSelectorFromString(key)]) return nil;
    @try { return [owner valueForKey:key]; } @catch (__unused NSException *e) { return nil; }
}
static BOOL DY778APTrue(id owner,NSString *key) {
    id value=DY778APRead(owner,key);
    return [value isKindOfClass:NSNumber.class] && [value boolValue];
}
static BOOL DY778APFalse(id owner,NSString *key) {
    id value=DY778APRead(owner,key);
    return [value isKindOfClass:NSNumber.class] && ![value boolValue];
}
static BOOL DY778APClass(id object,NSString *name) {
    Class cls=NSClassFromString(name); return cls && [object isKindOfClass:cls];
}
static BOOL DY778APVisible(UIView *view,UIWindow *window) {
    if (!view || view.window!=window || CGRectIsEmpty(view.bounds)) return NO;
    for (UIView *v=view;v;v=v.superview) if (v.hidden || v.alpha<0.99) return NO;
    CGRect rect=[view convertRect:view.bounds toView:window];
    CGRect visible=CGRectIntersection(rect,window.bounds);
    double area=rect.size.width*rect.size.height;
    return isfinite(area) && area>0 && !CGRectIsNull(visible) &&
        visible.size.width*visible.size.height>=area*0.60;
}
static BOOL DY778APExcludedPage(UIViewController *controller) {
    if (!controller) return NO;
    NSString *name=NSStringFromClass(controller.class);
    for (NSString *prefix in @[@"ACC",@"AWERecord",@"AWEEdit",@"AWEStudio",@"AWEIM",@"AWEVoIP",@"HTSVideo"])
        if ([name hasPrefix:prefix]) return YES;
    NSString *lower=name.lowercaseString;
    for (NSString *part in @[@"edit",@"record",@"voice",@"call",@"camera",@"capture",@"studio",@"compose",@"publish",@"draft",@"soundtrack",@"musicselect",@"musicpicker",@"shoot",@"karaoke"])
        if ([lower containsString:part]) return YES;
    return NO;
}
static BOOL DY778APForbidden(UIViewController *controller,UIWindow *window,unsigned depth,unsigned *remaining,BOOL *consumer) {
    if (!controller || !*remaining || depth>16) return YES;
    --*remaining;
    if (controller.presentedViewController || controller.isBeingDismissed || controller.isBeingPresented || DY778APExcludedPage(controller)) return YES;
    if (consumer && (DY778APClass(controller,@"AWEFeedCellViewController") || DY778APClass(controller,@"AWEFeedGeneralCellViewController") ||
        DY778APClass(controller,@"IESLiveAudienceViewController"))) *consumer=YES;
    for (UIViewController *child in controller.childViewControllers)
        if (child.isViewLoaded && child.view.window==window && !child.view.hidden && child.view.alpha>0.01 &&
            !CGRectIsEmpty(CGRectIntersection([child.view convertRect:child.view.bounds toView:window],window.bounds)) &&
            DY778APForbidden(child,window,depth+1,remaining,consumer)) return YES;
    return NO;
}
BOOL DY778AudioPlaybackAllowsRegistration(void) {
    return atomic_load_explicit(&DY778APRegistration,memory_order_acquire) &&
        !atomic_load_explicit(&DY778APInactive,memory_order_acquire) &&
        !atomic_load_explicit(&DY778APInterrupted,memory_order_acquire) &&
        !atomic_load_explicit(&DY778APMediaLost,memory_order_acquire);
}
static BOOL DY778APPlaybackSession(AVAudioSession *session) {
    return [session.category isEqual:AVAudioSessionCategoryPlayback] && !session.otherAudioPlaying &&
        ([session.mode isEqual:AVAudioSessionModeDefault] || [session.mode isEqual:AVAudioSessionModeMoviePlayback]);
}
static void DY778APUpdateRegistration(void) {
    BOOL consumer=NO;
    UIApplication *app=UIApplication.sharedApplication;
    if (!DY778APCreationPages.allObjects.count && app.applicationState==UIApplicationStateActive && DY778Number(@"playback.audioBoost")>=30) {
        for (UIWindow *window in app.windows) if (window.isKeyWindow && !window.hidden && window.alpha>.01) {
            unsigned budget=128;
            // 输出可能先于画面创建。预接入不改变音量，增益仍需可见播放器。
            BOOL forbidden=DY778APForbidden(window.rootViewController,window,0,&budget,&consumer);
            consumer=!forbidden && (consumer || DY778APPlaybackSession(AVAudioSession.sharedInstance));
            break;
        }
    }
    atomic_store_explicit(&DY778APRegistration,consumer,memory_order_release);
}
static BOOL DY778APFeedAnchor(UIView *view) {

    unsigned budget=96;
    for (UIResponder *r=view;r && budget--;r=r.nextResponder)
        if (DY778APClass(r,@"AWEFeedCellViewController") || DY778APClass(r,@"AWEFeedGeneralCellViewController")) return YES;
    if ([view.nextResponder isKindOfClass:UIViewController.class]) {
        budget=32;
        for (UIViewController *c=(id)view.nextResponder;c && budget--;c=c.parentViewController)
            if (DY778APClass(c,@"AWEFeedCellViewController") || DY778APClass(c,@"AWEFeedGeneralCellViewController")) return YES;
    }
    return NO;
}
static void (^DY778APExit)(id);
void DY778ObserveMixPlayerExit(void (^handler)(id)) { DY778APExit=[handler copy]; }
static UIView *DY778APConsumerView(id owner,id __autoreleasing *identity) {
    *identity=nil;
    if (DY778APClass(owner,@"IESLivePlayerController")) {

        if (!DY778APTrue(owner,@"playStarted") || !DY778APFalse(owner,@"playPaused") ||
            !DY778APFalse(owner,@"isInteractRunning") || !DY778APFalse(owner,@"interrputed") ||
            !DY778APFalse(owner,@"muted") || !DY778APFalse(owner,@"shouldMuted") ||
            ![owner respondsToSelector:NSSelectorFromString(@"rtcPlayerController")] || DY778APRead(owner,@"rtcPlayerController")) return nil;
        id backend=DY778APRead(owner,@"tvlManager") ?: DY778APRead(owner,@"livePlayer");
        if (!DY778APTrue(backend,@"isPlaying")) return nil;
        id view=DY778APRead(owner,@"view");
        if (![view isKindOfClass:UIView.class]) return nil;
        *identity=backend;return view;
    }
    if (![owner isKindOfClass:UIViewController.class] || ![(UIViewController *)owner isViewLoaded]) return nil;
    id player=DY778APRead(owner,@"playerController");
    if (!player || DY778APTrue(owner,@"muted") || DY778APTrue(player,@"muted")) return nil;
    id playing=DY778APRead(owner,@"isPlaying") ?: DY778APRead(owner,@"audioIsPlaying") ?: DY778APRead(player,@"isPlaying");
    if (![playing isKindOfClass:NSNumber.class] || ![playing boolValue]) return nil;
    UIView *view=[(UIViewController *)owner view];
    if (!DY778APFeedAnchor(view)) return nil;
    *identity=player;return view;
}
id DY778AudioMixCandidate(void) {
    if (!NSThread.isMainThread || DY778APOwnerOverflow || DY778APCreationPages.allObjects.count ||
        atomic_load(&DY778APInterrupted) || atomic_load(&DY778APMediaLost)) return nil;
    id candidate=nil;
    for (DY778APOwner *record in [DY778APOwners copy]) {
        id owner=record.owner, player=nil;
        if (!record.displayed || !owner) continue;
        UIView *view=DY778APConsumerView(owner,&player);
        UIWindow *window=view.window;
        if (!player || !record.evidence || record.evidence<atomic_load(&DY778APResumeFloor) || !window || !DY778APVisible(view,window)) continue;
        if (!window.isKeyWindow && UIApplication.sharedApplication.applicationState==UIApplicationStateActive) continue;
        unsigned budget=128;
        if (DY778APForbidden(window.rootViewController,window,0,&budget,NULL) || (candidate && player!=candidate)) return nil;
        candidate=player;
    }
    return candidate;
}
static void DY778APRefresh(void) {
    if (!NSThread.isMainThread) return;
    if (!DY778APReconcileTimer()) return;
    uint64_t generation=atomic_load_explicit(&DY778APGeneration,memory_order_acquire);
    AVAudioSession *session=AVAudioSession.sharedInstance;
    UIApplication *app=UIApplication.sharedApplication;
    NSString *reason=@"等待视频或直播恢复播放";
    BOOL safe=!DY778APCreationPages.allObjects.count && app.applicationState==UIApplicationStateActive &&
        !atomic_load_explicit(&DY778APInactive,memory_order_acquire) &&
        !atomic_load_explicit(&DY778APInterrupted,memory_order_acquire) &&
        !atomic_load_explicit(&DY778APMediaLost,memory_order_acquire) &&
        DY778APPlaybackSession(session);
    id selected=nil,selectedPlayback=nil;
    NSMapTable<UIWindow *,NSNumber *> *windowSafety=[NSMapTable strongToStrongObjectsMapTable];
    for (DY778APOwner *record in [DY778APOwners copy]) {
        id owner=record.owner;
        if (!owner) { [DY778APOwners removeObjectIdenticalTo:record]; continue; }

        if (!safe || !record.displayed || !record.evidence || record.evidence<atomic_load(&DY778APResumeFloor)) continue;
        id identity=nil;
        UIView *view=DY778APConsumerView(owner,&identity); UIWindow *window=view.window;

        if (!view) continue;
        reason=@"播放器所在窗口未激活或画面不可见";
        if (!window || !window.isKeyWindow || !DY778APVisible(view,window) ||
            ![app.windows containsObject:window] ||
            (window.windowScene && window.windowScene.activationState!=UISceneActivationStateForegroundActive)) continue;
        NSNumber *safeWindow=[windowSafety objectForKey:window];
        if (!safeWindow) {
            BOOL obscured=NO;
            for (UIWindow *other in app.windows)
                if (other!=window && !other.hidden && other.alpha>0.01 && other.windowLevel>=window.windowLevel &&
                    (other.userInteractionEnabled || DY778APExcludedPage(other.rootViewController)) &&
                    other.windowScene==window.windowScene) { obscured=YES; break; }
            unsigned budget=128;
            safeWindow=@(!obscured && !DY778APForbidden(window.rootViewController,window,0,&budget,NULL));
            [windowSafety setObject:safeWindow forKey:window];
        }
        if (!safeWindow.boolValue) { reason=@"其他窗口或页面遮挡，暂时保留原声"; continue; }
        record.evidence=generation;
        if (selected && selectedPlayback!=identity) { selected=nil;reason=@"多个消费播放器同时活动，保守旁路";break; }

        selected=owner;selectedPlayback=identity;
    }
    if (!selected) {
        atomic_store_explicit(&DY778APGrant,0,memory_order_release);
        DY778APCurrent=nil;
        DY778APReason=safe ? reason : DY778APCreationPages.allObjects.count ? @"拍摄、草稿或编辑中，保留原声" :
            session.otherAudioPlaying ? @"检测到其他音频，保留原声" : @"音频会话暂不适合增强";
        return;
    }
    if (generation!=atomic_load_explicit(&DY778APGeneration,memory_order_acquire)) return;
    if (DY778APCurrent!=selectedPlayback) {

        uint64_t next=generation+1;
        if (!atomic_compare_exchange_strong_explicit(&DY778APGeneration,&generation,next,memory_order_acq_rel,memory_order_acquire)) return;
        atomic_store_explicit(&DY778APGrant,0,memory_order_release);
        for (DY778APOwner *record in DY778APOwners) if (record.evidence==generation) record.evidence=next;
        generation=next;DY778APCurrent=selectedPlayback;
    }
    atomic_store_explicit(&DY778APRegistration,true,memory_order_release);
    DY778APReason=DY778APClass(selected,@"IESLivePlayerController") ? @"前台直播正在播放" : @"前台视频正在播放";
    atomic_store_explicit(&DY778APDeadline,DY778APNow()+250000000ull,memory_order_release);
    atomic_store_explicit(&DY778APGrant,generation,memory_order_release);
}

static void DY778APEvent(id owner,unsigned event) {
    if (!event || event==3) DY778AudioPlaybackScopeInvalidate();
    if (!NSThread.isMainThread) return;
    DY778APPruneOwners();
    DY778APOwner *record=nil;
    for (DY778APOwner *r in DY778APOwners) if (r.owner==owner) { record=r;break; }
    if (DY778APExit && (!event || event==3) && record) {
        id backend=DY778APClass(owner,@"IESLivePlayerController") ?
            (DY778APRead(owner,@"tvlManager") ?: DY778APRead(owner,@"livePlayer")) : DY778APRead(owner,@"playerController");
        if (backend) DY778APExit(backend);
    }
    if (!event) {
        if (record) [DY778APOwners removeObjectIdenticalTo:record];
        DY778APOwnerLifetime *lifetime=objc_getAssociatedObject(owner,&DY778APOwnerLifetimeKey);
        lifetime.record=nil;
        objc_setAssociatedObject(owner,&DY778APOwnerLifetimeKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DY778APReconcileTimer();return;
    }
    if (!record) {

        if (event!=1) { DY778APReconcileTimer();return; }
        if (DY778APOwnerOverflow || DY778APOwners.count>=DY778APOwnerLimit) {

            DY778APOwnerOverflow=YES;DY778AudioPlaybackScopeInvalidate();
            DY778APReconcileTimer();return;
        }
        record=[DY778APOwner new];record.owner=owner;atomic_init(&record->released,false);
        [DY778APOwners addObject:record];
        DY778APOwnerLifetime *lifetime=[DY778APOwnerLifetime new];lifetime.record=record;
        objc_setAssociatedObject(owner,&DY778APOwnerLifetimeKey,lifetime,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (event==1) record.displayed=YES;
    record.evidence=event==3 ? 0 : atomic_load_explicit(&DY778APGeneration,memory_order_acquire);
    if (event==1 || event==2) DY778APUpdateRegistration();
    if (event!=3) DY778APRefresh(); else DY778APReconcileTimer();
}
static void DY778APHook(Class cls,NSString *name,unsigned event) {
    SEL selector=NSSelectorFromString(name); Method method=class_getInstanceMethod(cls,selector);
    if (!method) return;
    NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    const char *result=signature.methodReturnType;
    BOOL boolean=strcmp(result,@encode(BOOL))==0 || strcmp(result,"c")==0 || strcmp(result,"B")==0;
    BOOL noArgument=signature.numberOfArguments==2;
    BOOL flagArgument=signature.numberOfArguments==3 &&
        (strcmp([signature getArgumentTypeAtIndex:2],@encode(BOOL))==0 || strcmp([signature getArgumentTypeAtIndex:2],"c")==0);
    if ((!boolean && strcmp(result,"v")!=0) || (!noArgument && !flagArgument)) return;
    __block IMP original=NULL;IMP replacement;
    if (boolean && noArgument) replacement=imp_implementationWithBlock(^BOOL(id owner) {
        if (!event || event==3) DY778APEvent(owner,event);
        else if (NSThread.isMainThread) DY778APUpdateRegistration();
        BOOL value=((BOOL (*)(id,SEL))original)(owner,selector);
        if (event && event!=3) DY778APEvent(owner,event);return value;
    });
    else if (!boolean && noArgument) replacement=imp_implementationWithBlock(^(id owner) {
        if (!event || event==3) DY778APEvent(owner,event);
        else if (NSThread.isMainThread) DY778APUpdateRegistration();
        ((void (*)(id,SEL))original)(owner,selector);
        if (event && event!=3) DY778APEvent(owner,event);
    });
    else if (!boolean && flagArgument) replacement=imp_implementationWithBlock(^(id owner,BOOL flag) {
        if (!event || event==3) DY778APEvent(owner,event);
        else if (NSThread.isMainThread) DY778APUpdateRegistration();
        ((void (*)(id,SEL,BOOL))original)(owner,selector,flag);
        if (event && event!=3) DY778APEvent(owner,event);
    });
    else return;
    if (!DY778Hook(cls,selector,replacement,&original)) imp_removeBlock(replacement);
}
static void DY778APGuardLiveSetter(NSString *name,BOOL objectArgument) {
    Class cls=NSClassFromString(@"IESLivePlayerController");SEL selector=NSSelectorFromString(name);
    Method method=class_getInstanceMethod(cls,selector);if (!method) return;
    NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (strcmp(signature.methodReturnType,"v") || signature.numberOfArguments!=3) return;
    const char *argument=[signature getArgumentTypeAtIndex:2];
    __block IMP original=NULL;IMP replacement;
    if (objectArgument && argument[0]=='@') replacement=imp_implementationWithBlock(^(id owner,id value) {
        if (value) DY778APEvent(owner,3);
        ((void (*)(id,SEL,id))original)(owner,selector,value);
        if (!value) DY778APEvent(owner,2);
    });
    else if (!objectArgument && (!strcmp(argument,@encode(BOOL)) || !strcmp(argument,"c"))) replacement=imp_implementationWithBlock(^(id owner,BOOL value) {
        if (value) DY778APEvent(owner,3);
        ((void (*)(id,SEL,BOOL))original)(owner,selector,value);
        if (!value) DY778APEvent(owner,2);
    });
    else return;
    if (!DY778Hook(cls,selector,replacement,&original)) imp_removeBlock(replacement);
}
static void DY778APObserveNavigation(SEL selector,BOOL entering,BOOL before) {
    Class cls=UIViewController.class;
    if (!class_getInstanceMethod(cls,selector)) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(UIViewController *owner,BOOL animated) {
        if (NSThread.isMainThread && !DY778APExcludedPage(owner) && DY778QuickOwnsController(owner)) {
            ((void (*)(id,SEL,BOOL))original)(owner,selector,animated);
            return;
        }
        if (before) {
            atomic_store_explicit(&DY778APRegistration,false,memory_order_release);
            if (entering && NSThread.isMainThread && DY778APExcludedPage(owner)) {
                [DY778APCreationPages addObject:owner];
                if (DY778APExit) DY778APExit(nil);
            }
            DY778APEvent(owner,0);
        }
        ((void (*)(id,SEL,BOOL))original)(owner,selector,animated);
        if (!before && NSThread.isMainThread) {
            if (!entering) [DY778APCreationPages removeObject:owner];
            DY778APUpdateRegistration();
        }
    });
    if (!DY778Hook(cls,selector,replacement,&original)) imp_removeBlock(replacement);
}
void DY778InstallAudioPlaybackScope(void) {

    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DY778InstallAudioPlaybackScope(); }); return; }
    static dispatch_once_t once;
    dispatch_once(&once,^{
        DY778APOwners=[NSMutableArray new];
        DY778APCreationPages=[NSHashTable weakObjectsHashTable];
        NSNotificationCenter *center=NSNotificationCenter.defaultCenter;
        for (NSNotificationName name in @[AVAudioSessionInterruptionNotification,AVAudioSessionRouteChangeNotification,
            AVAudioSessionMediaServicesWereLostNotification,AVAudioSessionMediaServicesWereResetNotification,
            AVAudioSessionSilenceSecondaryAudioHintNotification,UIApplicationWillResignActiveNotification,UIApplicationDidEnterBackgroundNotification,UIApplicationDidBecomeActiveNotification]) {
            [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *note) {
                if ([note.name isEqual:AVAudioSessionInterruptionNotification]) {
                    id type=note.userInfo[AVAudioSessionInterruptionTypeKey];
                    BOOL ended=[type isKindOfClass:NSNumber.class] && [type unsignedIntegerValue]==AVAudioSessionInterruptionTypeEnded;
                    atomic_store_explicit(&DY778APInterrupted,!ended,memory_order_release);
                }
                if ([note.name isEqual:AVAudioSessionMediaServicesWereLostNotification]) atomic_store(&DY778APMediaLost,true);
                if ([note.name isEqual:AVAudioSessionMediaServicesWereResetNotification]) atomic_store(&DY778APMediaLost,false);
                if ([note.name isEqual:UIApplicationWillResignActiveNotification] || [note.name isEqual:UIApplicationDidEnterBackgroundNotification]) atomic_store(&DY778APInactive,true);
                if ([note.name isEqual:UIApplicationDidBecomeActiveNotification]) atomic_store(&DY778APInactive,false);
                DY778AudioPlaybackScopeInvalidate();
                if ([note.name isEqual:AVAudioSessionInterruptionNotification] ||
                    [note.name isEqual:AVAudioSessionMediaServicesWereLostNotification] ||
                    [note.name isEqual:AVAudioSessionMediaServicesWereResetNotification])
                    atomic_store(&DY778APResumeFloor,atomic_load(&DY778APGeneration));
                dispatch_async(dispatch_get_main_queue(),^{ DY778APUpdateRegistration(); DY778APRefresh(); });
            }];
        }
        [center addObserverForName:DY778PreferencesChangedNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            NSString *key=note.userInfo[@"key"];
            if (key.length && ![key isEqual:@"playback.audioBoost"]) return;
            uint64_t previous=atomic_fetch_add_explicit(&DY778APGeneration,1,memory_order_acq_rel);
            atomic_store_explicit(&DY778APGrant,0,memory_order_release);
            void (^reconcile)(void)=^{

                if (atomic_load_explicit(&DY778APGeneration,memory_order_acquire)==previous+1)
                    for (DY778APOwner *record in DY778APOwners)
                        if (record.evidence==previous) record.evidence=previous+1;
                DY778APUpdateRegistration();
                DY778APRefresh();
            };
            if (NSThread.isMainThread) reconcile(); else dispatch_async(dispatch_get_main_queue(),reconcile);
        }];
        for (NSString *name in @[@"AWEDPlayerViewController",@"AWEDPlayerViewController_Merge",@"AWEDPlayerFeedPlayerViewController",@"AWEAwemePlayVideoViewController",@"IESLivePlayerController"]) {
            Class cls=NSClassFromString(name);if (!cls) continue;
            for (NSString *sel in @[@"willDisplay",@"didDisplay",@"viewDidAppear:",@"viewDidAppear"]) DY778APHook(cls,sel,1);
            for (NSString *sel in @[@"play",@"replay"]) DY778APHook(cls,sel,2);
            for (NSString *sel in @[@"pause",@"stop"]) DY778APHook(cls,sel,3);
            for (NSString *sel in @[@"viewWillDisappear:",@"viewWillDisappear",@"didEndDisplaying",@"reset",@"prepareForReuse",@"_clear"]) DY778APHook(cls,sel,0);
        }
        for (NSString *setter in @[@"setIsInteractRunning:",@"setPlayPaused:",@"setInterrputed:"]) DY778APGuardLiveSetter(setter,NO);
        DY778APGuardLiveSetter(@"setRtcPlayerController:",YES);

        DY778APObserveNavigation(@selector(viewWillAppear:),YES,YES);
        DY778APObserveNavigation(@selector(viewWillDisappear:),NO,YES);
        DY778APObserveNavigation(@selector(viewDidAppear:),YES,NO);
        DY778APObserveNavigation(@selector(viewDidDisappear:),NO,NO);
        DY778APUpdateRegistration();
        DY778APReconcileTimer();
    });
}
NSString *DY778AudioPlaybackScopeStatus(void) {
    if (!NSThread.isMainThread) return DY778AudioPlaybackScopeToken() ? @"消费播放已授权" : @"消费播放旁路";
    DY778APRefresh();return DY778APReason;
}
