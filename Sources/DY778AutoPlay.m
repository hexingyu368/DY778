// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778AutoPlay.h"
#import "DY778Core.h"
#import <stdatomic.h>

static BOOL DY778AutoEnabled;
static BOOL DY778AutoRecommend;
static BOOL DY778AutoSearch;
static BOOL DY778AutoProfile;
static NSInteger DY778AutoLiveSeconds;
static NSMutableSet<NSString *> *DY778AutoHooks;
static char DY778AutoScrollSerialKey,DY778AutoLastWorkKey,DY778AutoHiddenKey;
static char DY778AutoFinishScopeKey,DY778AutoPendingKey,DY778AutoProgressKey;
static atomic_ulong DY778AutoEpoch;
static BOOL DY778AutoHasService, DY778AutoSyncing;
static __weak id DY778AutoLastService, DY778AutoLastComponent;
static NSString *const DY778AutoOwnedKey=@"autoPlay.nativeOwned";

static NSInteger DY778AutoSurfaceForRefer(id refer) {
    if (![refer isKindOfClass:NSString.class] || ![refer length]) return 0;
    NSString *source = [refer lowercaseString];
    if ([source containsString:@"search"]) return 2;
    if ([source containsString:@"profile"] || [source isEqual:@"personal_homepage"] ||
        [source isEqual:@"others_homepage"]) return 3;
    if ([source isEqual:@"homepage_hot"] || [source isEqual:@"homepage_hot_container"]) return 1;
    return 0;
}

static BOOL DY778AutoSurfaceEnabled(NSInteger surface) {
    if (!DY778AutoEnabled) return NO;
    if (surface == 1) return DY778AutoRecommend;
    if (surface == 2) return DY778AutoSearch;
    if (surface == 3) return DY778AutoProfile;
    return NO;
}

static NSString *DY778AutoControllerRefer(id owner) {
    for (NSString *key in @[@"realReferString", @"currentReferString", @"referString", @"enterFrom"]) {
        id value = DY778Read(owner, key);
        if ([value isKindOfClass:NSString.class] && [value length]) return value;
    }
    for (NSString *parentKey in @[@"container", @"feedTrackController", @"viewController", @"pageInfo", @"detailPageInfo", @"context"]) {
        id parent = DY778Read(owner, parentKey);
        for (NSString *key in @[@"realReferString", @"currentReferString", @"referString", @"enterFrom"]) {
            id value = DY778Read(parent, key);
            if ([value isKindOfClass:NSString.class] && [value length]) return value;
        }
    }
    id model = DY778Read(owner, @"currentAweme") ?: DY778Read(owner, @"currentModel");
    id value = DY778Read(model, @"referString") ?: DY778Read(model, @"enterFrom");
    return [value isKindOfClass:NSString.class] ? value : @"";
}

static BOOL DY778AutoSignature(Class cls, SEL selector, char result, const char *arguments) {
    Method method = class_getInstanceMethod(cls, selector);
    if (!method || method_getNumberOfArguments(method) != strlen(arguments) + 2) return NO;
    char type[64];
    method_getReturnType(method, type, sizeof(type));
    if (result == 'B' ? (type[0] != 'B' && type[0] != 'c') : type[0] != result) return NO;
    for (unsigned i = 0; arguments[i]; ++i) {
        method_getArgumentType(method, i + 2, type, sizeof(type));
        if (arguments[i] == 'B' ? (type[0] != 'B' && type[0] != 'c') : type[0] != arguments[i]) return NO;
    }
    return YES;
}

static BOOL DY778AutoCommentPanelVisible(id panel) {
    return [panel isKindOfClass:UIView.class] && [(UIView *)panel window] &&
        ![DY778Read(panel,@"hidden") boolValue] && [(UIView *)panel alpha] > .01;
}
static BOOL DY778AutoCommentOpen(id roots) {
    NSMutableArray *pending=[NSMutableArray array];
    if ([roots isKindOfClass:NSArray.class]) [pending addObjectsFromArray:roots];
    else if (roots) [pending addObject:roots];
    NSHashTable *visited=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    NSArray *relations=@[@"parentViewController",@"presentedViewController",@"viewController",
        @"playerViewController",@"playerController",@"container",@"currentVideoController",
        @"currentCellViewController",@"currentCellController",@"commentController",@"commentComponent",
        @"children",@"childViewControllers"];
    NSArray *panels=@[@"commentV3PanelView",@"commentPanelView",@"commentListView"];
    for (NSUInteger index=0;index<pending.count && index<48;index++) {
        id object=pending[index];
        if (!object || object==NSNull.null || [visited containsObject:object]) continue;
        [visited addObject:object];
        if ([DY778Read(object,@"isPausedByComment") boolValue]) return YES;
        for (NSString *name in @[@"isCommentPanelShowing", @"isCommentListShowing"]) {
            SEL showing=NSSelectorFromString(name);
            if (DY778AutoSignature(object_getClass(object),showing,'B',"") &&
                ((BOOL(*)(id,SEL))objc_msgSend)(object,showing)) return YES;
        }
        for (NSString *key in panels) if (DY778AutoCommentPanelVisible(DY778Read(object,key))) return YES;
        for (NSString *key in relations) {
            id related=DY778Read(object,key);
            if ([related isKindOfClass:NSArray.class] || [related isKindOfClass:NSSet.class]) {
                for (id child in related) if (child && pending.count<48) [pending addObject:child];
            } else if (related && related!=object && pending.count<48) [pending addObject:related];
        }
    }
    return NO;
}
static BOOL DY778AutoInstall(Class cls, NSString *methodName, char result, const char *arguments,
                             id (^replacementBlock)(IMP original, SEL selector)) {
    if (!cls) return NO;
    SEL selector = NSSelectorFromString(methodName);
    NSString *key = [NSString stringWithFormat:@"%@/%@", NSStringFromClass(cls), methodName];
    if ([DY778AutoHooks containsObject:key] ||
        !DY778AutoSignature(cls, selector, result, arguments)) return NO;
    Method method = class_getInstanceMethod(cls, selector);
    IMP original = method_getImplementation(method);
    IMP replacement = imp_implementationWithBlock(replacementBlock(original, selector));
    if (!DY778Hook(cls, selector, replacement, &original)) {
        imp_removeBlock(replacement);
        return NO;
    }
    [DY778AutoHooks addObject:key];
    DY778RecordHook([@"DY778 自动播放 / " stringByAppendingString:key], YES);
    return YES;
}

static NSString *DY778AutoWorkID(id model) {
    id value=DY778Read(model,@"awemeID") ?: DY778Read(model,@"awemeId") ?: DY778Read(model,@"itemID");
    if ([value isKindOfClass:NSNumber.class]) value=[value stringValue];
    return [value isKindOfClass:NSString.class] && [value length] && ![value isEqual:@"0"] ? value : nil;
}
static id DY778AutoCurrentModel(id page) { return DY778Read(page,@"currentAweme") ?: DY778Read(page,@"currentModel"); }
static id DY778AutoSourceModel(id source) {
    return DY778Read(source,@"model") ?: DY778Read(source,@"aweme") ?: DY778Read(source,@"awemeModel") ?: DY778Read(source,@"data");
}
static UIViewController *DY778AutoSourceController(id source) {
    if ([source isKindOfClass:UIViewController.class]) return source;
    for (NSString *key in @[@"playerViewController",@"viewController",@"parentViewController"]) {
        id controller=DY778Read(source,key);
        if ([controller isKindOfClass:UIViewController.class] && [(UIViewController *)controller viewIfLoaded].window) return controller;
    }
    return nil;
}
static UIViewController *DY778AutoPage(id source) {
    if (!source) return nil;
    NSMutableArray *pending=[NSMutableArray arrayWithObject:source];
    NSHashTable *visited=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (NSUInteger index=0;index<pending.count && index<24;index++) {
        id object=pending[index];if ([visited containsObject:object]) continue;[visited addObject:object];
        if ([object isKindOfClass:UIViewController.class] &&
            ([object isKindOfClass:NSClassFromString(@"AWEFeedTableViewController")] ||
             [object isKindOfClass:NSClassFromString(@"AWEAwemeDetailTableViewController")])) return object;
        for (NSString *key in @[@"parentViewController",@"container",@"viewController",@"playerViewController"] ) {
            id parent=DY778Read(object,key);if (parent && parent!=object && pending.count<48) [pending addObject:parent];
        }
    }
    return nil;
}
static BOOL DY778AutoUserHold(id player) {
    return [DY778Read(player,@"pauseBySingleClick") boolValue] || [DY778Read(player,@"isPausedVideoByHand") boolValue];
}
static BOOL DY778AutoCanAdvance(UIViewController *page,id emitter,NSString *work) {
    UIViewController *source=DY778AutoSourceController(emitter);
    UIViewController *top=DY778TopController();
    if (!page || !source || [objc_getAssociatedObject(source,&DY778AutoHiddenKey) boolValue] ||
        [objc_getAssociatedObject(page,&DY778AutoHiddenKey) boolValue] || !DY778AutoSurfaceEnabled(DY778AutoSurfaceForRefer(DY778AutoControllerRefer(page))) ||
        UIApplication.sharedApplication.applicationState!=UIApplicationStateActive ||
        ![DY778AutoWorkID(DY778AutoCurrentModel(page)) isEqual:work] ||
        !source.viewIfLoaded.window || source.viewIfLoaded.window!=DY778ActiveWindow() ||
        !page.viewIfLoaded.window || page.isBeingDismissed || page.isMovingFromParentViewController) return NO;
    if (!top || ![source.viewIfLoaded isDescendantOfView:top.viewIfLoaded] ||
        DY778AutoUserHold(page) || DY778AutoUserHold(source) || DY778AutoUserHold(DY778Read(page,@"currentVideoController"))) return NO;
    for (UIView *view=source.viewIfLoaded;view;view=view.superview) if (view.hidden || view.alpha<.01) return NO;
    for (UIViewController *owner=page;owner;owner=owner.parentViewController) if (owner.presentedViewController) return NO;
    id table=DY778Read(page,@"tableView");
    if ([DY778Read(table,@"dragging") boolValue] || [DY778Read(table,@"decelerating") boolValue] ||
        [DY778Read(table,@"tracking") boolValue] || [DY778Read(page,@"keyboardShow") boolValue] ||
        (DY778Read(page,@"isActive") && ![DY778Read(page,@"isActive") boolValue])) return NO;
    return !DY778AutoCommentOpen(@[page,emitter,source,top]);
}
static void DY778AutoCompleted(id source,UIViewController *page,NSString *work,NSUInteger serial,BOOL album) {
    if (!work.length || !page) return;
    NSDictionary *last=objc_getAssociatedObject(page,&DY778AutoLastWorkKey);
    NSUInteger epoch=atomic_load_explicit(&DY778AutoEpoch,memory_order_relaxed);
    BOOL sameAttempt=[last[@"work"] isEqual:work] && [last[@"epoch"] unsignedIntegerValue]==epoch;
    if (sameAttempt && (![last[@"retry"] boolValue] || [last[@"attempts"] unsignedIntegerValue]>=2)) return;
    NSDictionary *pending=objc_getAssociatedObject(page,&DY778AutoPendingKey);
    if ([pending[@"work"] isEqual:work] && [pending[@"epoch"] unsignedIntegerValue]==epoch) return;
    id model=DY778AutoSourceModel(source);

    id images=DY778Read(model,@"images");
    BOOL photoAlbum=([images isKindOfClass:NSArray.class] && [images count]) ||
        [DY778Read(model,@"awemeType") integerValue]==68;
    if (album!=photoAlbum || ![DY778AutoWorkID(model) isEqual:work] || !DY778AutoCanAdvance(page,source,work)) return;
    if ([objc_getAssociatedObject(page,&DY778AutoScrollSerialKey) unsignedIntegerValue]!=serial) {

        NSDictionary *attempt=@{@"work":work,@"epoch":@(epoch)};
        objc_setAssociatedObject(page,&DY778AutoPendingKey,attempt,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        __weak id weakSource=source;
        __weak UIViewController *weakPage=page;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.45*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            UIViewController *current=weakPage;
            if (!current || objc_getAssociatedObject(current,&DY778AutoPendingKey)!=attempt) return;
            objc_setAssociatedObject(current,&DY778AutoPendingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (epoch!=atomic_load_explicit(&DY778AutoEpoch,memory_order_relaxed)) return;
            DY778AutoCompleted(weakSource,current,work,
                [objc_getAssociatedObject(current,&DY778AutoScrollSerialKey) unsignedIntegerValue],album);
        });
        return;
    }
    SEL next=NSSelectorFromString(@"scrollToNextVideo");
    SEL animated=NSSelectorFromString(@"scrollToNextVideo:");
    BOOL useAnimated=(sameAttempt || !DY778AutoSignature(object_getClass(page),next,'v',"")) &&
        DY778AutoSignature(object_getClass(page),animated,'v',"B");
    if (!useAnimated && !DY778AutoSignature(object_getClass(page),next,'v',"")) return;

    NSUInteger attempts=sameAttempt ? [last[@"attempts"] unsignedIntegerValue]+1 : 1;
    NSDictionary *issued=@{@"work":work,@"epoch":@(epoch),@"attempts":@(attempts)};
    objc_setAssociatedObject(page,&DY778AutoLastWorkKey,issued,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (useAnimated) ((void(*)(id,SEL,BOOL))objc_msgSend)(page,animated,YES);
    else ((void(*)(id,SEL))objc_msgSend)(page,next);
    if (attempts>=2 || ![DY778AutoWorkID(DY778AutoCurrentModel(page)) isEqual:work]) return;
    __weak id weakSource=source;
    __weak UIViewController *weakPage=page;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.32*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        UIViewController *current=weakPage;
        NSDictionary *attempt=objc_getAssociatedObject(current,&DY778AutoLastWorkKey);
        if (attempt!=issued || epoch!=atomic_load_explicit(&DY778AutoEpoch,memory_order_relaxed) ||
            ![DY778AutoWorkID(DY778AutoCurrentModel(current)) isEqual:work]) return;
        objc_setAssociatedObject(current,&DY778AutoLastWorkKey,@{@"work":work,@"epoch":@(epoch),@"attempts":@(attempts),@"retry":@YES},OBJC_ASSOCIATION_RETAIN_NONATOMIC);

        DY778AutoCompleted(weakSource,current,work,[objc_getAssociatedObject(current,&DY778AutoScrollSerialKey) unsignedIntegerValue],album);
    });
}

static BOOL DY778AutoPlayerMatches(id source,id player) {
    if (!player) return YES;
    return source==player || DY778Read(source,@"playerController")==player ||
        DY778Read(source,@"playerViewController")==player || DY778Read(source,@"videoController")==player;
}
static id DY778AutoPageEmitter(id page,id callback) {
    if (DY778AutoSourceModel(callback) && DY778AutoPage(callback)==page) return callback;
    for (NSString *key in @[@"currentVideoController",@"currentCellViewController",@"currentCellController"]) {
        id current=DY778Read(page,key);
        if (DY778AutoSourceModel(current) && DY778AutoPlayerMatches(current,callback)) return current;
        id player=DY778Read(current,@"playerViewController");
        if (DY778AutoSourceModel(player) && DY778AutoPlayerMatches(player,callback)) return player;
    }
    return nil;
}
static void DY778AutoRunNativeCompletion(UIViewController *page,id source,id model,void (^callback)(void)) {
    NSString *work=page ? DY778AutoWorkID(model) : nil;
    if (!work.length ||
        !DY778AutoSurfaceEnabled(DY778AutoSurfaceForRefer(DY778AutoControllerRefer(page)))) {
        callback();
        return;
    }
    NSDictionary *previous=objc_getAssociatedObject(page,&DY778AutoFinishScopeKey);
    NSNumber *epoch=@(atomic_load_explicit(&DY778AutoEpoch,memory_order_relaxed));
    NSDictionary *scope=@{@"work":work,@"epoch":epoch};
    objc_setAssociatedObject(page,&DY778AutoFinishScopeKey,@{@"item":scope,@"source":source},OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try {
        callback();
        if (![DY778AutoWorkID(DY778AutoCurrentModel(page)) isEqual:work])
            objc_setAssociatedObject(page,&DY778AutoLastWorkKey,scope,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } @finally {
        objc_setAssociatedObject(page,&DY778AutoFinishScopeKey,previous,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}
static BOOL DY778AutoHoldNativeScroll(id page) {
    NSDictionary *scope=objc_getAssociatedObject(page,&DY778AutoFinishScopeKey);
    NSDictionary *item=scope[@"item"], *last=objc_getAssociatedObject(page,&DY778AutoLastWorkKey);
    BOOL completed=[item[@"work"] isEqual:last[@"work"]] && [item[@"epoch"] isEqual:last[@"epoch"]] &&
        (![last[@"retry"] boolValue] || [last[@"attempts"] unsignedIntegerValue]>=2);
    return scope && (![scope[@"item"][@"work"] isEqual:DY778AutoWorkID(DY778AutoCurrentModel(page))] ||
        completed ||
        [scope[@"item"] isEqual:objc_getAssociatedObject(page,&DY778AutoPendingKey)] ||
        DY778AutoCommentOpen(@[page,scope[@"source"]]));
}
static void DY778AutoInstallFinish(Class cls,NSString *name,BOOL pageEvent,BOOL album) {
    BOOL noArgument=![name hasSuffix:@":"];
    DY778AutoInstall(cls,name,'v',noArgument ? "" : "@",^id(IMP original,SEL selector) {
        if (noArgument) return ^(id source) {
            id model=DY778AutoSourceModel(source);
            UIViewController *page=NSThread.isMainThread && DY778AutoEnabled ? DY778AutoPage(source) : nil;
            NSUInteger serial=page ? [objc_getAssociatedObject(page,&DY778AutoScrollSerialKey) unsignedIntegerValue] : 0;
            DY778AutoRunNativeCompletion(page,source,model,^{ ((void(*)(id,SEL))original)(source,selector); });
            if (!page || DY778AutoSourceModel(source)!=model) return;
            if (album) DY778AutoCompleted(source,page,DY778AutoWorkID(model),serial,YES);
            else {

                NSUInteger epoch=atomic_load_explicit(&DY778AutoEpoch,memory_order_relaxed);
                __weak id weakSource=source;
                __weak UIViewController *weakPage=page;
                dispatch_async(dispatch_get_main_queue(),^{
                    if (epoch==atomic_load_explicit(&DY778AutoEpoch,memory_order_relaxed) && DY778AutoSourceModel(weakSource)==model)
                        DY778AutoCompleted(weakSource,weakPage,DY778AutoWorkID(model),serial,NO);
                });
            }
        };
        return ^(id owner,id callback) {
            id source=pageEvent ? DY778AutoPageEmitter(owner,callback) : owner;
            id model=DY778AutoSourceModel(source);
            BOOL matches=pageEvent || DY778AutoPlayerMatches(source,callback);
            NSUInteger epoch=atomic_load_explicit(&DY778AutoEpoch,memory_order_relaxed);
            BOOL main=NSThread.isMainThread;
            UIViewController *page=main && DY778AutoEnabled && matches ? (pageEvent ? owner : DY778AutoPage(source)) : nil;
            NSUInteger serial=page ? [objc_getAssociatedObject(page,&DY778AutoScrollSerialKey) unsignedIntegerValue] : 0;
            DY778AutoRunNativeCompletion(page,source,model,^{ ((void(*)(id,SEL,id))original)(owner,selector,callback); });
            if (!matches || !model || !source || epoch!=atomic_load_explicit(&DY778AutoEpoch,memory_order_relaxed)) return;
            if (main) {
                if (page && DY778AutoSourceModel(source)==model)
                    DY778AutoCompleted(source,page,DY778AutoWorkID(model),serial,NO);
            } else {
                __weak id weakSource=source;
                dispatch_async(dispatch_get_main_queue(),^{
                    id current=weakSource;
                    if (epoch!=atomic_load_explicit(&DY778AutoEpoch,memory_order_relaxed) ||
                        !DY778AutoEnabled || DY778AutoSourceModel(current)!=model || !DY778AutoPlayerMatches(current,callback)) return;
                    UIViewController *currentPage=DY778AutoPage(current);
                    NSUInteger currentSerial=currentPage ? [objc_getAssociatedObject(currentPage,&DY778AutoScrollSerialKey) unsignedIntegerValue] : 0;
                    DY778AutoCompleted(current,currentPage,DY778AutoWorkID(model),currentSerial,NO);
                });
            }
        };
    });
}
static void DY778AutoInstallLifecycle(Class cls) {
    for (NSString *name in @[@"viewWillDisappear:",@"viewDidAppear:"]) {
        BOOL hiding=[name isEqual:@"viewWillDisappear:"];
        DY778AutoInstall(cls,name,'v',"B",^id(IMP original,SEL selector) {
            return ^(id owner,BOOL animated) {
                if (NSThread.isMainThread) {
                    objc_setAssociatedObject(owner,&DY778AutoHiddenKey,@(hiding),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    if (hiding) atomic_fetch_add_explicit(&DY778AutoEpoch,1,memory_order_relaxed);
                }
                ((void(*)(id,SEL,BOOL))original)(owner,selector,animated);
            };
        });
    }
}
@interface DY778AutoTail : NSObject
@property(nonatomic,weak) id model,player;
@property(nonatomic) NSUInteger epoch,generation,serial,progressChanges;
@property(nonatomic) double time,duration;
@property(nonatomic) BOOL sampled,enteredNaturally,checking,preciseClock;
@end
@implementation DY778AutoTail @end

static BOOL DY778AutoInteractionBusy(id owner,id player) {
    id context=DY778Read(owner,@"context");
    return ![DY778Read(owner,@"isDisplaying") boolValue] || [DY778Read(owner,@"isPreload") boolValue] ||
        [DY778Read(owner,@"isSlidingPorgressSlider") boolValue] || [DY778Read(context,@"isSlideingProgressbar") boolValue] ||
        [DY778Read(context,@"isSlidingVertically") boolValue] || [DY778Read(context,@"isScreenCasting") boolValue] ||
        DY778AutoUserHold(player) || [DY778Read(player,@"isPlayerInStall") boolValue];
}
static void DY778AutoCancelTail(DY778AutoTail *tail) {
    if (tail) { tail.generation++; tail.checking=NO; tail.enteredNaturally=NO; tail.sampled=NO; }
}

static NSNumber *DY778AutoDecoderTime(id player,double *duration) {
    id engine=DY778Read(player,@"playerController");
    NSNumber *clock=DY778Read(engine,@"currentPlaybackTime"), *length=DY778Read(engine,@"duration");

    NSValue *media=DY778Read(engine,@"currentMediaTime");
    if ([media isKindOfClass:NSValue.class] && media.objCType && media.objCType[0]=='{' && strchr(media.objCType,'=') && !strcmp(strchr(media.objCType,'='),"=qiIq}")) {
        struct { int64_t value; int32_t scale; uint32_t flags; int64_t epoch; } stamp={0};
        [media getValue:&stamp];
        if (stamp.scale>0 && stamp.value>=0 && (stamp.flags&1) && !(stamp.flags&28) && !stamp.epoch)
            clock=@((double)stamp.value/stamp.scale);
    }
    if (![clock isKindOfClass:NSNumber.class] || ![length isKindOfClass:NSNumber.class] ||
        !isfinite(length.doubleValue) || length.doubleValue<=0 || fabs(length.doubleValue-*duration)>1.01 ||
        !isfinite(clock.doubleValue) || clock.doubleValue<=0 || clock.doubleValue>length.doubleValue+.10) return nil;
    *duration=length.doubleValue;
    return clock;
}
static void DY778AutoConfirmTail(id owner,DY778AutoTail *tail,double previous,NSUInteger stillSamples,NSUInteger remaining,double delay) {
    __weak id weakOwner=owner;
    NSUInteger generation=tail.generation, changes=tail.progressChanges;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        id view=weakOwner, player=tail.player, model=tail.model;
        if (tail.generation!=generation) return;
        tail.checking=NO;
        if (!view || !player || !model || tail.epoch!=atomic_load_explicit(&DY778AutoEpoch,memory_order_relaxed) ||
            DY778AutoSourceModel(view)!=model || DY778AutoSourceModel(player)!=model || DY778Read(view,@"videoDelegate")!=player ||
            DY778AutoInteractionBusy(view,player)) return;
        double duration=tail.duration;
        NSNumber *decoder=DY778AutoDecoderTime(player,&duration);
        NSNumber *clock=decoder ?: DY778Read(player,@"currentPlaybackTime");
        double time=clock.doubleValue;
        double window=MIN(1.0,tail.duration*.25);
        if (![clock isKindOfClass:NSNumber.class] || !isfinite(time) || time<duration-window || time>duration+.25) return;
        UIViewController *page=DY778AutoPage(player) ?: DY778AutoPage(view);
        NSString *work=DY778AutoWorkID(model);
        if (!DY778AutoCanAdvance(page,player,work)) return;

        NSNumber *buffered=DY778Read(player,@"getCurrPlayableDuration");
        BOOL bufferedEnd=[buffered isKindOfClass:NSNumber.class] && isfinite(buffered.doubleValue) && buffered.doubleValue>=duration-.05;
        BOOL reached=time>=duration-.001 || (decoder && bufferedEnd && duration-time<=1.0/30);
        NSUInteger still=(changes==tail.progressChanges && isfinite(previous) && fabs(time-previous)<.0001) ? stillSamples+1 : 0;

        NSUInteger required=!tail.preciseClock && fabs(time-round(time))<.0001 ? 14 : 3;
        if (decoder && fabs(time-round(time))>.0001) tail.preciseClock=YES;
        NSNumber *playing=decoder ? DY778Read(DY778Read(player,@"playerController"),@"isPlaying") : nil;
        BOOL decoderStopped=[playing isKindOfClass:NSNumber.class] && !playing.boolValue && still>=2;
        BOOL stationary=(still>=required || decoderStopped) && bufferedEnd;
        if (reached || stationary) {
            tail.enteredNaturally=NO;
            DY778AutoCompleted(player,page,work,tail.serial,NO);
        } else if (remaining) {
            tail.checking=YES;
            DY778AutoConfirmTail(view,tail,time,still,remaining-1,.08);
        }
    });
}
static void DY778AutoProgress(id owner,double time,double duration) {
    if (!DY778AutoEnabled || !NSThread.isMainThread || !isfinite(time) || !isfinite(duration) ||
        duration<=0 || time<0 || time>duration+.25) return;
    DY778AutoTail *tail=objc_getAssociatedObject(owner,&DY778AutoProgressKey);
    double window=MIN(1.0,duration*.25);
    if (time<duration-window-2) {
        if (tail && tail.sampled) DY778AutoCancelTail(tail);
        return;
    }
    id model=DY778AutoSourceModel(owner), player=DY778Read(owner,@"videoDelegate");
    if (!model || !player || DY778AutoSourceModel(player)!=model || DY778AutoInteractionBusy(owner,player)) { DY778AutoCancelTail(tail); return; }
    NSUInteger epoch=atomic_load_explicit(&DY778AutoEpoch,memory_order_relaxed);
    if (!tail || tail.model!=model || tail.player!=player || tail.duration!=duration || tail.epoch!=epoch) {
        DY778AutoCancelTail(tail);
        tail=[DY778AutoTail new]; tail.model=model; tail.player=player; tail.duration=duration; tail.epoch=epoch;
        objc_setAssociatedObject(owner,&DY778AutoProgressKey,tail,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(player,&DY778AutoProgressKey,tail,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        id context=DY778Read(owner,@"context");
        if (context) objc_setAssociatedObject(context,&DY778AutoProgressKey,tail,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!tail.preciseClock) {
        NSNumber *clock=DY778Read(player,@"currentPlaybackTime");
        if ([clock isKindOfClass:NSNumber.class] && isfinite(clock.doubleValue) && fabs(clock.doubleValue-round(clock.doubleValue))>.0001)
            tail.preciseClock=YES;
    }
    if (tail.sampled && (time<tail.time-.025 || time-tail.time>1.5)) DY778AutoCancelTail(tail);
    if (tail.sampled && tail.time<duration-window && time>tail.time) tail.enteredNaturally=YES;
    if (!tail.sampled || fabs(time-tail.time)>.0001) tail.progressChanges++;
    tail.time=time; tail.sampled=YES;
    if (time<duration-window || !tail.enteredNaturally) return;
    if (tail.checking) {
        if (time<duration-.001) return;

        tail.generation++;
    }
    UIViewController *page=DY778AutoPage(player) ?: DY778AutoPage(owner);
    if (!page || !DY778AutoSurfaceEnabled(DY778AutoSurfaceForRefer(DY778AutoControllerRefer(page)))) return;
    tail.checking=YES;
    tail.serial=[objc_getAssociatedObject(page,&DY778AutoScrollSerialKey) unsignedIntegerValue];
    DY778AutoConfirmTail(owner,tail,time,0,32,time>=duration-.001 ? 0 : .08);
}
static void DY778AutoUserChangedPlayback(id object) {
    DY778AutoTail *tail=objc_getAssociatedObject(object,&DY778AutoProgressKey);
    DY778AutoCancelTail(tail);
    id source=tail.player ?: object;
    UIViewController *page=DY778AutoPage(source);
    NSString *work=DY778AutoWorkID(DY778AutoSourceModel(source));
    if (!page || !work.length || ![DY778AutoWorkID(DY778AutoCurrentModel(page)) isEqual:work]) return;
    objc_setAssociatedObject(page,&DY778AutoLastWorkKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(page,&DY778AutoPendingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void DY778AutoInstallCompletionHooks(void) {
    DY778AutoInstall(NSClassFromString(@"AWEPlayInteractionViewController"),@"videoPlayPeriodObserver:duration:",'v',"dd",^id(IMP original,SEL selector) {
        return ^(id owner,double time,double duration) {
            ((void(*)(id,SEL,double,double))original)(owner,selector,time,duration);
            DY778AutoProgress(owner,time,duration);
        };
    });

    for (NSString *name in @[@"updatePlayProgressWithTime:totalDuration:model:",@"setPlayProgressWithTime:totalDuration:model:"])
        DY778AutoInstall(NSClassFromString(@"AWEPlayInteractionViewController"),name,'v',"dd@",^id(IMP original,SEL selector) {
            return ^(id owner,double time,double duration,id model) {
                ((void(*)(id,SEL,double,double,id))original)(owner,selector,time,duration,model);
                if (DY778AutoEnabled && NSThread.isMainThread && model && DY778AutoSourceModel(owner)==model)
                    DY778AutoProgress(owner,time,duration);
            };
        });
    for (NSArray *binding in @[@[@"AWEPlayVideoViewController",@"setPauseBySingleClick:"],
                              @[@"AWEPlayVideoViewController",@"setIsPausedVideoByHand:"],
                              @[@"AWEPlayInteractionContext",@"setIsSlideingProgressbar:"]]) {
        DY778AutoInstall(NSClassFromString(binding[0]),binding[1],'v',"B",^id(IMP original,SEL selector) {
            return ^(id object,BOOL active) {
                if (active && DY778AutoEnabled && NSThread.isMainThread) DY778AutoUserChangedPlayback(object);
                ((void(*)(id,SEL,BOOL))original)(object,selector,active);
            };
        });
    }
    DY778AutoInstall(NSClassFromString(@"AWEPlayVideoViewController"),@"setPlayerSeekTime:completion:",'v',"d@",^id(IMP original,SEL selector) {
        return ^(id player,double position,id completion) {
            if (DY778AutoEnabled && NSThread.isMainThread) DY778AutoUserChangedPlayback(player);
            ((void(*)(id,SEL,double,id))original)(player,selector,position,completion);
        };
    });
    for (NSString *name in @[@"AWEFeedTableViewController",@"AWEAwemeDetailTableViewController"]) {
        Class cls=NSClassFromString(name);
        DY778AutoInstallLifecycle(cls);
        for (NSString *method in @[@"videoControllerWillStartNextLoop:",@"playerWillStartNextLoop:"])
            DY778AutoInstallFinish(cls,method,YES,NO);
        DY778AutoInstall(cls,@"scrollToNextVideo",'v',"",^id(IMP original,SEL selector) {
            return ^(id owner) {
                if (DY778AutoHoldNativeScroll(owner)) return;
                NSUInteger serial=[objc_getAssociatedObject(owner,&DY778AutoScrollSerialKey) unsignedIntegerValue]+1;
                objc_setAssociatedObject(owner,&DY778AutoScrollSerialKey,@(serial),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                ((void(*)(id,SEL))original)(owner,selector);
            };
        });
        DY778AutoInstall(cls,@"scrollToNextVideo:",'v',"B",^id(IMP original,SEL selector) {
            return ^(id owner,BOOL animated) {
                if (DY778AutoHoldNativeScroll(owner)) return;
                NSUInteger serial=[objc_getAssociatedObject(owner,&DY778AutoScrollSerialKey) unsignedIntegerValue]+1;
                objc_setAssociatedObject(owner,&DY778AutoScrollSerialKey,@(serial),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                ((void(*)(id,SEL,BOOL))original)(owner,selector,animated);
            };
        });
    }
    for (NSString *name in @[@"AWEDPlayerVideoController",@"AWEDPlayerVideoController_Merge",@"AWEDPlayerViewController",
            @"AWEDPlayerViewController_Merge",@"AWEDPlayerFeedPlayerViewController",@"AWEPlayVideoViewController",
            @"AWEAwemePlayVideoViewController",@"AWEDPlayerComponentVideoPlayer"]) {
        Class cls=NSClassFromString(name);
        DY778AutoInstallLifecycle(cls);

        for (NSString *tick in @[@"player:updatePlayTime:canPlayTime:totalTime:",@"playerController:updatePlayTime:canPlayTime:totalTime:"])
            DY778AutoInstall(cls,tick,'v',"@ddd",^id(IMP original,SEL sel) {
                return ^(id owner,id engine,double time,double playable,double length) {
                    BOOL finalFrame=DY778AutoEnabled && engine && length>0 && time>0 && time<=length+.05 &&
                        time>=length-MIN(.032,length*.02) && playable>=length-.05 &&
                        isfinite(length) && isfinite(time) && isfinite(playable) && NSThread.isMainThread;
                    id model=finalFrame ? DY778AutoSourceModel(owner) : nil;
                    ((void(*)(id,SEL,id,double,double,double))original)(owner,sel,engine,time,playable,length);
                    if (!model || model!=DY778AutoSourceModel(owner) || engine!=DY778Read(owner,@"playerController") ||
                        [DY778Read(owner,@"isPlayerInStall") boolValue]) return;
                    id source=DY778Read(owner,@"playerViewController") ?: owner;
                    DY778AutoTail *tail=objc_getAssociatedObject(source,&DY778AutoProgressKey) ?: objc_getAssociatedObject(owner,&DY778AutoProgressKey);
                    if (!tail.enteredNaturally || tail.model!=model || tail.epoch!=atomic_load_explicit(&DY778AutoEpoch,memory_order_relaxed)) return;
                    DY778AutoCompleted(source,DY778AutoPage(source),DY778AutoWorkID(model),tail.serial,NO);
                };
            });

        DY778AutoInstall(cls,@"willDisplay",'v',"",^id(IMP original,SEL selector) {
            return ^(id owner) {
                ((void(*)(id,SEL))original)(owner,selector);
                if (DY778AutoEnabled && NSThread.isMainThread) {
                    objc_setAssociatedObject(owner,&DY778AutoHiddenKey,@NO,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    UIViewController *page=DY778AutoPage(owner);
                    if (page) objc_setAssociatedObject(page,&DY778AutoLastWorkKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
            };
        });
        for (NSString *method in @[@"playerWillLoopPlaying:",@"playerWillStartNextLoop:"])
            DY778AutoInstallFinish(cls,method,NO,NO);
        DY778AutoInstallFinish(cls,@"trackAlbumPlayFinishEvent",NO,YES);
        DY778AutoInstallFinish(cls,@"trackVideoPlayFinishEvent",NO,NO);
    }
}

static id DY778AutoFeedService(void) {
    if (UIDevice.currentDevice.userInterfaceIdiom==UIUserInterfaceIdiomPad) return nil;
    Class centerClass=NSClassFromString(@"HTSServiceCenter"), serviceClass=NSClassFromString(@"AWEFeedModuleService");
    SEL shared=NSSelectorFromString(@"defaultCenter"), get=NSSelectorFromString(@"getService:");
    if (!serviceClass || !DY778AutoSignature(object_getClass(centerClass),shared,'@',"")) return nil;
    id center=((id(*)(id,SEL))objc_msgSend)(centerClass,shared);
    if (!DY778AutoSignature(object_getClass(center),get,'@',"#") && !DY778AutoSignature(object_getClass(center),get,'@',"@")) return nil;
    id service=((id(*)(id,SEL,Class))objc_msgSend)(center,get,serviceClass);
    return DY778AutoSignature(object_getClass(service),NSSelectorFromString(@"getFeedIphoneAutoPlayState"),'B',"") &&
        DY778AutoSignature(object_getClass(service),NSSelectorFromString(@"setFeedIphoneAutoPlayState:"),'v',"B") ? service : nil;
}
static void DY778AutoSyncNative(id component) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DY778AutoSyncNative(component); }); return; }
    if (DY778AutoSyncing) return;
    BOOL wanted=DY778AutoEnabled && DY778AutoRecommend;
    BOOL owned=[[DY778Preferences() objectForKey:DY778AutoOwnedKey] boolValue];
    if (!wanted && !owned) { DY778AutoLastService=nil; DY778AutoLastComponent=nil; return; }
    DY778AutoSyncing=YES;
    @try {
        id service=DY778AutoFeedService(); DY778AutoHasService=service!=nil;
        if (!service) return;
        SEL get=NSSelectorFromString(@"getFeedIphoneAutoPlayState"), set=NSSelectorFromString(@"setFeedIphoneAutoPlayState:");
        BOOL on=((BOOL(*)(id,SEL))objc_msgSend)(service,get);
        if (wanted) {
            if (on && DY778AutoLastService==service && (!component || component==DY778AutoLastComponent)) return;
            ((void(*)(id,SEL,BOOL))objc_msgSend)(service,set,YES);
            if (((BOOL(*)(id,SEL))objc_msgSend)(service,get)) {
                if (!on) [DY778Preferences() setObject:@YES forKey:DY778AutoOwnedKey];
                DY778AutoLastService=service;
                if (component) DY778AutoLastComponent=component;
            }
        } else {
            if (on) ((void(*)(id,SEL,BOOL))objc_msgSend)(service,set,NO);
            if (!((BOOL(*)(id,SEL))objc_msgSend)(service,get)) [DY778Preferences() removeObjectForKey:DY778AutoOwnedKey];
            DY778AutoLastService=nil; DY778AutoLastComponent=nil;
        }
    } @finally { DY778AutoSyncing=NO; }
}
static void DY778AutoInstallHooks(void) {
    DY778AutoInstallCompletionHooks();
    DY778AutoInstall(NSClassFromString(@"AWEFeedKMPAutoPlayComponent"),@"containerDidLoad",'v',"",^id(IMP original,SEL sel) {
        return ^(id owner) {
            ((void(*)(id,SEL))original)(owner,sel);
            DY778AutoSyncNative(owner);
        };
    });
    DY778AutoInstall(NSClassFromString(@"AWEKMPHostSettingsServiceImpl"),@"getSettingsDictionaryJSONKey:isAB:default:",'@',"@B@",^id(IMP original,SEL sel) {
        return ^id(id owner,id key,BOOL ab,id fallback) {
            id raw=((id(*)(id,SEL,id,BOOL,id))original)(owner,sel,key,ab,fallback);
            if (!DY778AutoEnabled || !DY778AutoRecommend || ![key isEqual:@"feed_auto_play_config"] ||
                ![raw isKindOfClass:NSString.class] || [raw length]>65536) return raw;
            id config=[NSJSONSerialization JSONObjectWithData:[raw dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
            if (![config isKindOfClass:NSDictionary.class]) return raw;
            NSMutableDictionary *patched=[config mutableCopy];
            patched[@"main_switch"]=@YES; patched[@"live_idle_second"]=@(DY778AutoLiveSeconds);
            NSData *json=[NSJSONSerialization dataWithJSONObject:patched options:0 error:NULL];
            return json ? [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] : raw;
        };
    });
    DY778AutoInstall(NSClassFromString(@"AWELongPressPaneliPhoneAutoPlayViewModel"),@"switchDidChange:",'v',"@",^id(IMP original,SEL sel) {
        return ^(id owner,id sender) {
            SEL isOn=NSSelectorFromString(@"isOn");
            BOOL off=DY778AutoEnabled && DY778AutoRecommend && DY778AutoSignature(object_getClass(sender),isOn,'B',"") &&
                !((BOOL(*)(id,SEL))objc_msgSend)(sender,isOn);
            ((void(*)(id,SEL,id))original)(owner,sel,sender);
            if (off && !DY778AutoSyncing) {
                [DY778Preferences() removeObjectForKey:DY778AutoOwnedKey];
                DY778Set(@"autoPlay.enabled",@NO);
            }
        };
    });
    Class manager = NSClassFromString(@"AWEFeedIPhoneAutoPlayManager");
    DY778AutoInstall(manager, @"isAutoPlayOpen", 'B', "", ^id(IMP original, SEL selector) {
        return ^BOOL(id owner) {
            if (DY778AutoEnabled && !DY778AutoHasService && !DY778AutoSyncing) return YES;
            return ((BOOL (*)(id, SEL))original)(owner, selector);
        };
    });
    DY778AutoInstall(manager, @"getFeedIphoneAutoPlayState", 'B', "", ^id(IMP original, SEL selector) {
        return ^BOOL(id owner) {
            if (DY778AutoEnabled && !DY778AutoHasService && !DY778AutoSyncing) return DY778AutoRecommend || DY778AutoSearch || DY778AutoProfile;
            return ((BOOL (*)(id, SEL))original)(owner, selector);
        };
    });
    DY778AutoInstall(manager, @"autoPlayEnableWithReferString:", 'B', "@", ^id(IMP original, SEL selector) {
        return ^BOOL(id owner, id refer) {
            NSInteger surface = DY778AutoSurfaceForRefer(refer);
            if (DY778AutoEnabled && surface) return DY778AutoSurfaceEnabled(surface);
            return ((BOOL (*)(id, SEL, id))original)(owner, selector, refer);
        };
    });

    Class service = NSClassFromString(@"AWEFeedModuleService");
    DY778AutoInstall(service, @"getFeedIphoneAutoPlayState", 'B', "", ^id(IMP original, SEL selector) {
        return ^BOOL(id owner) {
            if (DY778AutoEnabled && !DY778AutoHasService && !DY778AutoSyncing) return DY778AutoRecommend || DY778AutoSearch || DY778AutoProfile;
            return ((BOOL (*)(id, SEL))original)(owner, selector);
        };
    });

    Class detail = NSClassFromString(@"AWEAwemeDetailTableViewController");
    DY778AutoInstall(detail, @"hasIphoneAutoPlaySwitch", 'B', "", ^id(IMP original, SEL selector) {
        return ^BOOL(id owner) {
            if (DY778AutoEnabled) return DY778AutoSurfaceEnabled(DY778AutoSurfaceForRefer(DY778AutoControllerRefer(owner)));
            return ((BOOL (*)(id, SEL))original)(owner, selector);
        };
    });
    DY778AutoInstall(detail, @"enableAutoPlayNextVideo", 'B', "", ^id(IMP original, SEL selector) {
        return ^BOOL(id owner) {
            if (DY778AutoEnabled) return DY778AutoSurfaceEnabled(DY778AutoSurfaceForRefer(DY778AutoControllerRefer(owner)));
            return ((BOOL (*)(id, SEL))original)(owner, selector);
        };
    });
    Class detailContainer=NSClassFromString(@"AWEDetailFeedAutoNextContainer");
    for (NSString *name in @[@"hasIphoneAutoPlaySwitch",@"isIphoneAutoPlayEnable",@"enableAutoPlayNextVideo",@"enableUserProfilePostAutoPlay"])
        DY778AutoInstall(detailContainer,name,'B',"",^id(IMP original,SEL selector) {
            return ^BOOL(id owner) {
                if (DY778AutoEnabled) return DY778AutoSurfaceEnabled(DY778AutoSurfaceForRefer(DY778AutoControllerRefer(owner)));
                return ((BOOL(*)(id,SEL))original)(owner,selector);
            };
        });

    Class playConfig = NSClassFromString(@"AWEAwemeDetailContainerPlayControlConfig");
    DY778AutoInstall(playConfig, @"enableUserProfilePostAutoPlay", 'B', "", ^id(IMP original, SEL selector) {
        return ^BOOL(id owner) {
            if (DY778AutoEnabled) return DY778AutoProfile;
            return ((BOOL (*)(id, SEL))original)(owner, selector);
        };
    });

    Class phoneController = NSClassFromString(@"AWEFeedIPhoneAutoPlayController");
    DY778AutoInstall(phoneController, @"getLiveStandingTime", 'i', "", ^id(IMP original, SEL selector) {
        return ^int(id owner) {
            NSInteger surface = DY778AutoSurfaceForRefer(DY778AutoControllerRefer(owner));
            if (DY778AutoSurfaceEnabled(surface))
                return (int)DY778AutoLiveSeconds;
            return ((int (*)(id, SEL))original)(owner, selector);
        };
    });
    Class feedController = NSClassFromString(@"AWEFeedAutoPlayController");
    DY778AutoInstall(feedController, @"getLiveStandingTime", 'i', "", ^id(IMP original, SEL selector) {
        return ^int(id owner) {
            NSInteger surface = DY778AutoSurfaceForRefer(DY778AutoControllerRefer(owner));
            if (DY778AutoSurfaceEnabled(surface))
                return (int)DY778AutoLiveSeconds;
            return ((int (*)(id, SEL))original)(owner, selector);
        };
    });
}

static void DY778AutoInstallHooks(void);

static void DY778AutoReload(void) {
    DY778AutoEpoch++;
    DY778AutoEnabled = DY778Bool(@"autoPlay.enabled");
    DY778AutoRecommend = DY778Bool(@"autoPlay.recommend");
    DY778AutoSearch = DY778Bool(@"autoPlay.search");
    DY778AutoProfile = DY778Bool(@"autoPlay.profile");
    double seconds = DY778Number(@"autoPlay.liveSeconds");
    DY778AutoLiveSeconds = isfinite(seconds) ? (NSInteger)MAX(3, MIN(15, round(seconds))) : 5;
    if (DY778AutoEnabled) DY778AutoInstallHooks();
    DY778AutoSyncNative(nil);
}

void DY778InstallAutoPlay(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        DY778AutoHooks = [NSMutableSet set];
        DY778AutoReload();
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { DY778AutoSyncNative(nil); }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillResignActiveNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { DY778AutoEpoch++; }];
        [NSNotificationCenter.defaultCenter addObserverForName:DY778PreferencesChangedNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                NSString *key = note.userInfo[@"key"];
                if (!key.length || [key hasPrefix:@"autoPlay."] || [key isEqual:@"playback.stopAtEnd"]) DY778AutoReload();
            }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(),^{
                static BOOL retryScheduled;
                if (retryScheduled) return;
                retryScheduled=YES;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
                    retryScheduled=NO;
                    if (DY778AutoEnabled) DY778AutoInstallHooks();
                    DY778AutoSyncNative(nil);
                });
            });
        }];
    });
}
