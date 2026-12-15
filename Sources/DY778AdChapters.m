// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778AdChapters.h"
#import "DY778AdChapterPlan.h"
#import "DY778Core.h"
#import <math.h>
#import <string.h>

static BOOL DY778AdChapterEnabled;
static NSUInteger DY778AdChapterEpoch;
static char DY778AdChapterStateKey;
static NSMutableSet *DY778AdChapterHooks;
static _Thread_local const void *DY778AdChapterIssuingSeek;

@interface DY778AdChapterSession : NSObject
@property(nonatomic, weak) id owner, model, player, context;
@property(nonatomic, copy) NSString *itemID;
@property(nonatomic, strong) NSArray *sourceChapters, *sourceAdIndices, *ranges, *chapterSnapshot, *indexSnapshot;
@property(nonatomic) NSUInteger chapterCount, indexCount, generation, epoch;
@property(nonatomic) double duration, target, beganAt, planCheckedAt;
@property(nonatomic, strong) DY778AdChapterRange *suppressed, *pendingRange;
@property(nonatomic) BOOL pending, completed, danmakuSynced, resumeRequested;
@end
@implementation DY778AdChapterSession @end

static BOOL DY778ChapterClassSignature(Class cls, SEL selector, char result, const char *arguments) {
    Method method=class_getInstanceMethod(cls,selector);
    if (!method || method_getNumberOfArguments(method)!=strlen(arguments)+2) return NO;
    char type[96]={0}; method_getReturnType(method,type,sizeof(type));
    const char *actual=type+strspn(type,"rnNoORV");
    if (!*actual || (result=='B' ? !strchr("BcC",*actual) : *actual!=result)) return NO;
    for (unsigned i=0;arguments[i];i++) {
        method_getArgumentType(method,i+2,type,sizeof(type)); actual=type+strspn(type,"rnNoORV");
        if (arguments[i]=='B') { if (!*actual || !strchr("BcC",*actual)) return NO; }
        else if (arguments[i]=='?') { if (actual[0]!='@' || actual[1]!='?') return NO; }
        else if (*actual!=arguments[i]) return NO;
    }
    return YES;
}
static BOOL DY778ChapterSignature(id object, SEL selector, char result, const char *arguments) {
    return DY778ChapterClassSignature(object_getClass(object),selector,result,arguments);
}
static id DY778ChapterObject(id object, NSString *name) {
    SEL selector=NSSelectorFromString(name);
    return DY778ChapterSignature(object,selector,'@',"") ? ((id (*)(id,SEL))objc_msgSend)(object,selector) : nil;
}
static BOOL DY778ChapterBool(id object, NSString *name, BOOL fallback) {
    SEL selector=NSSelectorFromString(name);
    return DY778ChapterSignature(object,selector,'B',"") ? ((BOOL (*)(id,SEL))objc_msgSend)(object,selector) : fallback;
}
static double DY778ChapterDouble(id object, NSString *name) {
    SEL selector=NSSelectorFromString(name);
    return DY778ChapterSignature(object,selector,'d',"") ? ((double (*)(id,SEL))objc_msgSend)(object,selector) : NAN;
}
static void DY778AdChapterCancel(DY778AdChapterSession *state) {
    state.generation++; state.pending=NO; state.completed=NO; state.pendingRange=nil;
    state.danmakuSynced=NO; state.resumeRequested=NO;
}
static BOOL DY778AdChapterScope(DY778AdChapterSession *state) {
    id owner=state.owner, model=state.model, player=state.player, context=state.context;
    if (!NSThread.isMainThread || !DY778AdChapterEnabled || state.epoch!=DY778AdChapterEpoch ||
        !owner || !model || !player || !context ||
        objc_getAssociatedObject(owner,&DY778AdChapterStateKey)!=state ||
        UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return NO;
    if (DY778ChapterObject(owner,@"model")!=model || DY778ChapterObject(player,@"model")!=model ||
        DY778ChapterObject(owner,@"context")!=context || DY778ChapterObject(context,@"model")!=model ||
        DY778ChapterObject(owner,@"videoDelegate")!=player || DY778ChapterObject(context,@"videoDelegate")!=player ||
        ![DY778Identifier(DY778ChapterObject(model,@"itemID")) isEqualToString:state.itemID]) return NO;
    if (!DY778ChapterBool(owner,@"isDisplaying",NO) || DY778ChapterBool(owner,@"isPreload",YES) ||
        DY778ChapterBool(owner,@"isSlidingPorgressSlider",YES) || DY778ChapterBool(context,@"isSlidingVertically",NO) ||
        DY778ChapterBool(context,@"isSlideingProgressbar",NO) || DY778ChapterBool(context,@"isScreenCasting",NO) ||
        DY778ChapterBool(player,@"pauseBySingleClick",YES)) return NO;
    if (![owner isKindOfClass:UIViewController.class]) return NO;
    UIView *view=((UIViewController *)owner).viewIfLoaded;
    return view.window && !view.hidden && view.alpha>0.01;
}
static id DY778AdChapterDanmaku(DY778AdChapterSession *state) {
    id dispatcher=DY778ChapterObject(state.owner,@"dispatcherManager");
    SEL lookup=NSSelectorFromString(@"controllerByClassName:");
    if (!DY778ChapterSignature(dispatcher,lookup,'@',"@")) return nil;
    id feed=((id (*)(id,SEL,id))objc_msgSend)(dispatcher,lookup,@"AWEDanmakuFeedController");
    Class feedClass=NSClassFromString(@"AWEDanmakuFeedController");
    if (!feedClass || ![feed isKindOfClass:feedClass] ||
        DY778ChapterObject(feed,@"model")!=state.model || DY778ChapterObject(feed,@"context")!=state.context) return nil;
    id danmaku=DY778ChapterObject(feed,@"danmakuController");
    if (DY778ChapterObject(danmaku,@"model")!=state.model ||
        !DY778ChapterSignature(danmaku,NSSelectorFromString(@"onPlayerSeekProgressUpdate:"),'v',"@")) return nil;
    return danmaku;
}
static NSArray *DY778AdChapterNormalize(NSArray *chapters) {
    if (![chapters isKindOfClass:NSArray.class] || chapters.count>8192) return @[];
    NSMutableArray *rows=[NSMutableArray arrayWithCapacity:chapters.count];
    for (id chapter in chapters) {
        id start=DY778ChapterObject(chapter,@"timestamp"), end=DY778ChapterObject(chapter,@"endTime");
        if (![start isKindOfClass:NSNumber.class]) return @[];
        NSMutableDictionary *row=[@{@"timestamp":start,@"isFake":@(DY778ChapterBool(chapter,@"isFake",YES))} mutableCopy];
        if (end) row[@"endTime"]=end;
        [rows addObject:row];
    }
    return rows;
}
static BOOL DY778AdChapterRefresh(DY778AdChapterSession *state, NSArray *chapters, NSArray *indices, double duration) {
    NSArray *normalized=DY778AdChapterNormalize(chapters);
    NSArray *snapshot=[indices isKindOfClass:NSArray.class] ? [indices copy] : @[];
    BOOL changed=fabs(state.duration-duration)>0.05 ||
        ![state.chapterSnapshot isEqualToArray:normalized] || ![state.indexSnapshot isEqualToArray:snapshot];
    state.sourceChapters=chapters; state.sourceAdIndices=indices;
    state.chapterCount=chapters.count; state.indexCount=indices.count;
    state.planCheckedAt=NSProcessInfo.processInfo.systemUptime;
    if (changed) {
        DY778AdChapterCancel(state); state.suppressed=nil; state.duration=duration;
        state.chapterSnapshot=normalized; state.indexSnapshot=snapshot;
        state.ranges=DY778AdChapterBuildRanges(normalized,snapshot,duration);
    }
    return changed;
}
static BOOL DY778AdChapterMetadataCurrent(DY778AdChapterSession *state) {
    NSArray *chapters=DY778ChapterObject(state.model,@"chapterList");
    NSArray *indices=DY778ChapterObject(DY778ChapterObject(state.model,@"chapterData"),@"adChapterIndexArray");
    if (![chapters isKindOfClass:NSArray.class] || ![indices isKindOfClass:NSArray.class]) return NO;
    return [state.chapterSnapshot isEqualToArray:DY778AdChapterNormalize(chapters)] &&
           [state.indexSnapshot isEqualToArray:indices];
}
static void DY778AdChapterConfirm(DY778AdChapterSession *state, NSUInteger generation) {
    if (!state.pending || state.generation!=generation || !state.completed) return;
    if (!DY778AdChapterScope(state) || !DY778AdChapterMetadataCurrent(state) || NSProcessInfo.processInfo.systemUptime-state.beganAt>4) {
        DY778AdChapterCancel(state); return;
    }
    id player=state.player;
    double actual=DY778ChapterDouble(player,@"currentPlaybackTime");

    DY778AdChapterRange *range=state.pendingRange;

    BOOL nativeLoop=range.end>=state.duration && state.target>1 && actual>=0 && actual<1 &&
        DY778ChapterBool(player,@"isPlaying",NO);
    if (!isfinite(actual) || (!nativeLoop && (actual<state.target-0.06 || actual>state.target+3.0))) return;
    if (!state.danmakuSynced) {
        id danmaku=DY778AdChapterDanmaku(state);
        if (DY778ChapterBool(state.context,@"isShowingDanmakuView",NO) && !danmaku) {
            DY778AdChapterCancel(state); return;
        }
        if (danmaku) ((void (*)(id,SEL,id))objc_msgSend)(danmaku,NSSelectorFromString(@"onPlayerSeekProgressUpdate:"),@(actual));
        state.danmakuSynced=YES;
    }

    if (!state.resumeRequested && !DY778ChapterBool(player,@"isPlaying",NO) &&
        DY778ChapterSignature(player,NSSelectorFromString(@"playState"),'q',"") &&
        ((long long (*)(id,SEL))objc_msgSend)(player,NSSelectorFromString(@"playState"))==2) {
        state.resumeRequested=YES;
        if (DY778ChapterSignature(state.owner,NSSelectorFromString(@"pause:"),'v',"B"))
            ((void (*)(id,SEL,BOOL))objc_msgSend)(state.owner,NSSelectorFromString(@"pause:"),NO);
        if (DY778AdChapterScope(state) && DY778ChapterSignature(player,NSSelectorFromString(@"playWithAnimation"),'v',""))
            ((void (*)(id,SEL))objc_msgSend)(player,NSSelectorFromString(@"playWithAnimation"));
    }
    if (!DY778AdChapterScope(state) || !state.pending || state.generation!=generation ||
        !DY778ChapterBool(player,@"isPlaying",NO)) return;
    state.pending=NO; state.completed=NO; state.pendingRange=nil;
    NSString *message=[NSString stringWithFormat:@"已跳过 %lu 个广告章节",(unsigned long)range.chapterCount];
    __weak DY778AdChapterSession *weakState=state;
    UIWindow *window=((UIViewController *)state.owner).viewIfLoaded.window;
    DY778ShowSuccessToastInWindow(@"adChapter",message,window,^BOOL {
        DY778AdChapterSession *current=weakState;
        return current && current.generation==generation && DY778AdChapterScope(current);
    },nil);
}
static void DY778AdChapterSeek(DY778AdChapterSession *state, DY778AdChapterRange *range) {
    if (!DY778AdChapterScope(state) || !DY778ChapterBool(state.player,@"isPlaying",NO)) return;
    NSArray *chapters=DY778ChapterObject(state.model,@"chapterList");
    NSArray *indices=DY778ChapterObject(DY778ChapterObject(state.model,@"chapterData"),@"adChapterIndexArray");
    if (![chapters isKindOfClass:NSArray.class] || ![indices isKindOfClass:NSArray.class] ||
        DY778AdChapterRefresh(state,chapters,indices,state.duration)) return;
    SEL seek=NSSelectorFromString(@"setPlayerSeekTime:completion:");
    if (!DY778ChapterSignature(state.player,seek,'v',"d?")) return;

    if (DY778ChapterBool(state.context,@"isShowingDanmakuView",NO) && !DY778AdChapterDanmaku(state)) return;
    double actual=DY778ChapterDouble(state.player,@"currentPlaybackTime");
    if (!isfinite(actual) || actual<range.start || actual>=range.end) return;

    double target=MIN(range.end,MAX(0,state.duration-0.03));
    if (target-actual<0.15) return;
    state.target=target; state.beganAt=NSProcessInfo.processInfo.systemUptime;
    state.pending=YES; state.completed=NO; state.danmakuSynced=NO; state.resumeRequested=NO;
    state.pendingRange=range; state.suppressed=range;
    NSUInteger generation=++state.generation;
    __weak DY778AdChapterSession *weakState=state;

    void (^completion)(BOOL)=^(BOOL finished) {
        dispatch_async(dispatch_get_main_queue(),^{
            DY778AdChapterSession *current=weakState;
            if (!current.pending || current.generation!=generation) return;
            if (!finished || !DY778AdChapterScope(current)) { DY778AdChapterCancel(current); return; }
            current.completed=YES;
            @try { DY778AdChapterConfirm(current,generation); } @catch (__unused NSException *e) { DY778AdChapterCancel(current); }
            for (NSNumber *delay in @[@0.12,@0.4,@1.0]) {
                if (!current.pending) break;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay.doubleValue*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                    DY778AdChapterSession *later=weakState;
                    @try { DY778AdChapterConfirm(later,generation); } @catch (__unused NSException *e) { DY778AdChapterCancel(later); }
                });
            }
        });
    };
    const void *previous=DY778AdChapterIssuingSeek;
    DY778AdChapterIssuingSeek=(__bridge const void *)state;
    @try { ((void (*)(id,SEL,double,id))objc_msgSend)(state.player,seek,target,completion); }
    @catch (__unused NSException *e) { DY778AdChapterCancel(state); return; }
    @finally { DY778AdChapterIssuingSeek=previous; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,4*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        DY778AdChapterSession *current=weakState;
        if (current.pending && current.generation==generation) DY778AdChapterCancel(current);
    });
}
static void DY778AdChapterObserve(id owner, double time, double duration) {
    if (!NSThread.isMainThread || !DY778AdChapterEnabled || !isfinite(time) || !isfinite(duration) || duration<=0) return;
    DY778AdChapterSession *state=objc_getAssociatedObject(owner,&DY778AdChapterStateKey);
    id model=DY778ChapterObject(owner,@"model"), player=DY778ChapterObject(owner,@"videoDelegate");
    id context=DY778ChapterObject(owner,@"context");
    NSString *itemID=DY778Identifier(DY778ChapterObject(model,@"itemID"));
    if (!model || !player || !context || !itemID.length) { DY778AdChapterCancel(state); return; }
    if (!state || state.model!=model || state.player!=player || state.context!=context || ![state.itemID isEqualToString:itemID]) {
        DY778AdChapterCancel(state); state=[DY778AdChapterSession new];
        state.owner=owner; state.model=model; state.player=player; state.context=context; state.itemID=itemID;
        state.epoch=DY778AdChapterEpoch;
        objc_setAssociatedObject(owner,&DY778AdChapterStateKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(context,&DY778AdChapterStateKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(player,&DY778AdChapterStateKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (state.epoch!=DY778AdChapterEpoch) { DY778AdChapterCancel(state); state.epoch=DY778AdChapterEpoch; }
    if (!DY778AdChapterScope(state)) { DY778AdChapterCancel(state); return; }
    NSArray *chapters=DY778ChapterObject(model,@"chapterList");
    id data=DY778ChapterObject(model,@"chapterData");
    NSArray *indices=DY778ChapterObject(data,@"adChapterIndexArray");
    if (![chapters isKindOfClass:NSArray.class] || ![indices isKindOfClass:NSArray.class]) { DY778AdChapterCancel(state); return; }
    if (state.sourceChapters!=chapters || state.sourceAdIndices!=indices || state.chapterCount!=chapters.count ||
        state.indexCount!=indices.count || fabs(state.duration-duration)>0.05 ||
        NSProcessInfo.processInfo.systemUptime-state.planCheckedAt>=1.0) {

        DY778AdChapterRefresh(state,chapters,indices,duration);
    }
    if (state.pending) { DY778AdChapterConfirm(state,state.generation); return; }
    DY778AdChapterRange *range=DY778AdChapterRangeAtTime(state.ranges,time);
    BOOL fullVideo=state.suppressed && state.suppressed.start==0 && state.suppressed.end>=state.duration;
    if (state.suppressed && !fullVideo && (time<state.suppressed.start || time>=state.suppressed.end)) state.suppressed=nil;
    if (!range || range==state.suppressed) return;
    DY778AdChapterSeek(state,range);
}
static BOOL DY778AdChapterHook(Class cls, SEL selector, IMP replacement, IMP *original) {
    NSString *key=[NSString stringWithFormat:@"%@.%@",NSStringFromClass(cls),NSStringFromSelector(selector)];
    if ([DY778AdChapterHooks containsObject:key]) { imp_removeBlock(replacement); return NO; }
    BOOL installed=DY778Hook(cls,selector,replacement,original);
    if (installed) [DY778AdChapterHooks addObject:key]; else imp_removeBlock(replacement);
    DY778RecordHook([@"AdChapters." stringByAppendingString:key],installed); return installed;
}
static void DY778AdChapterInstallKnown(void) {
    if (!DY778AdChapterEnabled) return;
    Class cls=NSClassFromString(@"AWEPlayInteractionViewController"); if (!cls) return;
    SEL periodic=NSSelectorFromString(@"videoPlayPeriodObserver:duration:");
    NSString *key=[NSString stringWithFormat:@"%@.%@",NSStringFromClass(cls),NSStringFromSelector(periodic)];
    if (![DY778AdChapterHooks containsObject:key] && DY778ChapterClassSignature(cls,periodic,'v',"dd")) {
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id owner,double time,double duration) {
            ((void (*)(id,SEL,double,double))original)(owner,periodic,time,duration);
            @try { DY778AdChapterObserve(owner,time,duration); }
            @catch (__unused NSException *e) { DY778AdChapterCancel(objc_getAssociatedObject(owner,&DY778AdChapterStateKey)); }
        });
        DY778AdChapterHook(cls,periodic,replacement,&original);
    }
    for (NSString *name in @[@"pause:",@"viewWillDisappear:",@"setIsDisplaying:"]) {
        SEL selector=NSSelectorFromString(name);
        key=[NSString stringWithFormat:@"%@.%@",NSStringFromClass(cls),name];
        if ([DY778AdChapterHooks containsObject:key] || !DY778ChapterClassSignature(cls,selector,'v',"B")) continue;
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id owner,BOOL value) {
            if ([name isEqualToString:@"setIsDisplaying:"] ? !value : ([name isEqualToString:@"viewWillDisappear:"] || value))
                DY778AdChapterCancel(objc_getAssociatedObject(owner,&DY778AdChapterStateKey));
            ((void (*)(id,SEL,BOOL))original)(owner,selector,value);
        });
        DY778AdChapterHook(cls,selector,replacement,&original);
    }

    SEL setModel=NSSelectorFromString(@"setModel:");
    key=[NSString stringWithFormat:@"%@.%@",NSStringFromClass(cls),NSStringFromSelector(setModel)];
    if (![DY778AdChapterHooks containsObject:key] && DY778ChapterClassSignature(cls,setModel,'v',"@")) {
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id owner,id model) {
            DY778AdChapterSession *state=objc_getAssociatedObject(owner,&DY778AdChapterStateKey);
            if (state && state.model!=model) {
                DY778AdChapterCancel(state);
                objc_setAssociatedObject(owner,&DY778AdChapterStateKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            ((void (*)(id,SEL,id))original)(owner,setModel,model);
        });
        DY778AdChapterHook(cls,setModel,replacement,&original);
    }
    Class playerClass=NSClassFromString(@"AWEPlayVideoViewController");
    SEL seek=NSSelectorFromString(@"setPlayerSeekTime:completion:");
    key=@"AWEPlayVideoViewController.setPlayerSeekTime:completion:";
    if (![DY778AdChapterHooks containsObject:key] && DY778ChapterClassSignature(playerClass,seek,'v',"d?")) {
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id player,double time,id completion) {
            DY778AdChapterSession *state=objc_getAssociatedObject(player,&DY778AdChapterStateKey);

            if (state.pending && DY778AdChapterIssuingSeek!=(__bridge const void *)state) DY778AdChapterCancel(state);
            ((void (*)(id,SEL,double,id))original)(player,seek,time,completion);
        });
        DY778AdChapterHook(playerClass,seek,replacement,&original);
    }
    for (NSArray *binding in @[@[@"AWEPlayInteractionContext",@"setIsSlideingProgressbar:"],
                               @[@"AWEPlayVideoViewController",@"setPauseBySingleClick:"]]) {
        Class target=NSClassFromString(binding[0]); SEL selector=NSSelectorFromString(binding[1]);
        key=[NSString stringWithFormat:@"%@.%@",binding[0],binding[1]];
        if ([DY778AdChapterHooks containsObject:key] || !DY778ChapterClassSignature(target,selector,'v',"B")) continue;
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id object,BOOL value) {
            if (value) DY778AdChapterCancel(objc_getAssociatedObject(object,&DY778AdChapterStateKey));
            ((void (*)(id,SEL,BOOL))original)(object,selector,value);
        });
        DY778AdChapterHook(target,selector,replacement,&original);
    }
}
void DY778InstallAdChapters(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DY778InstallAdChapters(); }); return; }
    static dispatch_once_t once;
    dispatch_once(&once,^{
        DY778AdChapterHooks=[NSMutableSet new];
        [NSNotificationCenter.defaultCenter addObserverForName:DY778PreferencesChangedNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                NSString *key=note.userInfo[@"key"];
                if (!key.length || [key isEqualToString:@"playback.skipAdChapters"]) {
                    DY778AdChapterEnabled=DY778Bool(@"playback.skipAdChapters"); DY778AdChapterEpoch++;
                    DY778DismissToast(@"adChapter"); DY778AdChapterInstallKnown();
                }
            }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillResignActiveNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
                DY778AdChapterEpoch++; DY778DismissToast(@"adChapter");
            }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            for (NSString *name in note.userInfo[NSLoadedClasses]) {
                if ([@[@"AWEPlayInteractionViewController",@"AWEPlayInteractionContext",@"AWEPlayVideoViewController"] containsObject:name]) {
                    dispatch_async(dispatch_get_main_queue(),^{ DY778AdChapterInstallKnown(); }); break;
                }
            }
        }];
    });
    DY778AdChapterEnabled=DY778Bool(@"playback.skipAdChapters"); DY778AdChapterInstallKnown();
}
