// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778AudioPlaybackScope.h"
#import "DY778Core.h"
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <stdatomic.h>

static __weak id MixPlayer;
static NSString *MixOwnedMode;
static AVAudioSessionCategoryOptions MixOriginal;
static BOOL MixWriting;
static atomic_bool MixWatching, MixArmed;
static NSTimer *MixTimer;
static atomic_uint MixEpoch;

static BOOL MixEligible(AVAudioSession *session) {
    return [session.category isEqual:AVAudioSessionCategoryPlayback] &&
        ([session.mode isEqual:AVAudioSessionModeDefault] || [session.mode isEqual:AVAudioSessionModeMoviePlayback]) &&
        session.routeSharingPolicy==AVAudioSessionRouteSharingPolicyDefault &&

        !(session.categoryOptions & ((AVAudioSessionCategoryOptionDuckOthers |
            AVAudioSessionCategoryOptionInterruptSpokenAudioAndMixWithOthers) & ~AVAudioSessionCategoryOptionMixWithOthers));
}

static void MixReconcile(BOOL deactivated) {
    if (MixWriting) return;
    AVAudioSession *session=AVAudioSession.sharedInstance;
    AVAudioSessionCategoryOptions options=session.categoryOptions;
    AVAudioSessionCategoryOptions bit=AVAudioSessionCategoryOptionMixWithOthers;
    NSString *mode=session.mode;
    BOOL eligible=MixEligible(session);
    if (!eligible || ![MixOwnedMode isEqual:mode] || options!=(MixOriginal|bit)) MixOwnedMode=nil;
    if (!eligible && ![session.category isEqual:AVAudioSessionCategoryPlayback]) MixPlayer=nil;
    BOOL want=eligible && MixPlayer && DY778Bool(@"playback.backgroundMix") && !deactivated;
    atomic_store(&MixArmed,want);

    BOOL change=want ? !(options & bit) : MixOwnedMode && (deactivated || !session.otherAudioPlaying);
    if (change) {
        MixWriting=YES;
        @try {
            if ([session setCategory:AVAudioSessionCategoryPlayback mode:mode options:want ? options|bit : MixOriginal error:NULL]) {
                MixOwnedMode=want ? [mode copy] : nil;
                if (want) MixOriginal=options;
            }
        } @finally { MixWriting=NO; }
    }
    atomic_store(&MixWatching,MixPlayer!=nil || MixOwnedMode!=nil);
}

static void MixRefreshPlayer(void) {
    if (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return;
    MixPlayer=DY778Bool(@"playback.backgroundMix") ? DY778AudioMixCandidate() : nil;
    if (MixPlayer || atomic_load(&MixWatching)) MixReconcile(NO);
}
static void MixUpdateTimer(void) {
    if (!DY778Bool(@"playback.backgroundMix") || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) {
        [MixTimer invalidate]; MixTimer=nil;
        return;
    }
    if (!MixTimer) {
        MixTimer=[NSTimer timerWithTimeInterval:.35 repeats:YES block:^(__unused NSTimer *t){ MixRefreshPlayer(); }];
        MixTimer.tolerance=.06;
        [NSRunLoop.mainRunLoop addTimer:MixTimer forMode:NSRunLoopCommonModes];
    }
    MixRefreshPlayer();
}
static BOOL MixCanPrepare(NSString *category,NSString *mode,NSUInteger options,NSUInteger policy) {
    return atomic_load(&MixArmed) && [category isEqual:AVAudioSessionCategoryPlayback] &&
        ([mode isEqual:AVAudioSessionModeDefault] || [mode isEqual:AVAudioSessionModeMoviePlayback]) &&
        policy==AVAudioSessionRouteSharingPolicyDefault && !(options &
            (AVAudioSessionCategoryOptionDuckOthers|AVAudioSessionCategoryOptionInterruptSpokenAudioAndMixWithOthers));
}
static void MixDidConfigure(BOOL added, NSUInteger original, NSString *mode);
static void MixBeforeActivation(AVAudioSession *session,BOOL active) {
    if (!active || !atomic_load(&MixArmed) || !MixEligible(session)) return;
    AVAudioSessionCategoryOptions options=session.categoryOptions;
    if (!(options & AVAudioSessionCategoryOptionMixWithOthers) &&
        [session setCategory:session.category mode:session.mode options:options|AVAudioSessionCategoryOptionMixWithOthers error:NULL])
        MixDidConfigure(YES,options,session.mode);
}

static void MixChanged(BOOL deactivated) {
    if (!atomic_load(&MixWatching)) return;
    if (NSThread.isMainThread) {
        if (MixWriting) return;
        if (deactivated) MixPlayer=nil;
        MixReconcile(deactivated);
    } else {
        unsigned epoch=atomic_load(&MixEpoch);
        dispatch_async(dispatch_get_main_queue(),^{
            if (epoch!=atomic_load(&MixEpoch) || !atomic_load(&MixWatching)) return;

            if (deactivated) MixPlayer=nil;
            MixReconcile(NO);
        });
    }
}

static void MixDidConfigure(BOOL added, NSUInteger original, NSString *mode) {
    if (!atomic_load(&MixWatching)) return;
    unsigned epoch=atomic_load(&MixEpoch);
    void (^apply)(void)=^{
        if (MixWriting || epoch!=atomic_load(&MixEpoch)) return;
        AVAudioSession *s=AVAudioSession.sharedInstance;
        if ([s.mode isEqual:mode] && s.categoryOptions==(original | AVAudioSessionCategoryOptionMixWithOthers)) {
            MixOwnedMode=added ? [mode copy] : nil;
            if (added) MixOriginal=original;
        }
        MixChanged(NO);
    };
    if (NSThread.isMainThread) apply(); else dispatch_async(dispatch_get_main_queue(),apply);
}

typedef NSUInteger MixFlags;
typedef NSError *__autoreleasing *MixError;
static void MixObserveSetter(SEL sel,const char *types) {
    Class cls=AVAudioSession.sharedInstance.class;
    Method m=class_getInstanceMethod(cls,sel);
    if (!m) return;
    NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(m)];
    if (strcmp(sig.methodReturnType,@encode(BOOL)) || sig.numberOfArguments!=strlen(types)+2) return;
    for (NSUInteger i=0;types[i];i++) {
        const char *type=[sig getArgumentTypeAtIndex:i+2];
        if (types[i]=='B' ? strcmp(type,@encode(BOOL))!=0 : type[0]!=types[i]) return;
    }
    __block IMP original=NULL;
    IMP replacement=NULL;
    if (!strcmp(types,"@^")) replacement=imp_implementationWithBlock(^BOOL(id s,id c,MixError e) {
        BOOL ok=((BOOL(*)(id,SEL,id,MixError))original)(s,sel,c,e);
        if (ok) MixChanged(NO);
        return ok;
    });
    else if (!strcmp(types,"@Q^")) replacement=imp_implementationWithBlock(^BOOL(id s,id c,MixFlags f,MixError e) {
        BOOL add=MixCanPrepare(c,[(AVAudioSession *)s mode],f,[(AVAudioSession *)s routeSharingPolicy]);
        BOOL ok=((BOOL(*)(id,SEL,id,MixFlags,MixError))original)(s,sel,c,add ? f|AVAudioSessionCategoryOptionMixWithOthers : f,e);
        if (ok) MixDidConfigure(add,f,[(AVAudioSession *)s mode]);
        return ok;
    });
    else if (!strcmp(types,"@@Q^")) replacement=imp_implementationWithBlock(^BOOL(id s,id c,id mode,MixFlags f,MixError e) {
        BOOL add=MixCanPrepare(c,mode,f,[s routeSharingPolicy]);
        BOOL ok=((BOOL(*)(id,SEL,id,id,MixFlags,MixError))original)(s,sel,c,mode,add ? f|AVAudioSessionCategoryOptionMixWithOthers : f,e);
        if (ok) MixDidConfigure(add,f,mode);
        return ok;
    });
    else if (!strcmp(types,"@@QQ^")) replacement=imp_implementationWithBlock(^BOOL(id s,id c,id mode,MixFlags policy,MixFlags f,MixError e) {
        BOOL add=MixCanPrepare(c,mode,f,policy);
        BOOL ok=((BOOL(*)(id,SEL,id,id,MixFlags,MixFlags,MixError))original)(s,sel,c,mode,policy,add ? f|AVAudioSessionCategoryOptionMixWithOthers : f,e);
        if (ok) MixDidConfigure(add,f,mode);
        return ok;
    });
    else if (!strcmp(types,"B^")) replacement=imp_implementationWithBlock(^BOOL(id s,BOOL active,MixError e) {
        MixBeforeActivation(s,active);
        BOOL ok=((BOOL(*)(id,SEL,BOOL,MixError))original)(s,sel,active,e);
        if (ok) MixChanged(!active);
        return ok;
    });
    else if (!strcmp(types,"BQ^")) replacement=imp_implementationWithBlock(^BOOL(id s,BOOL active,MixFlags f,MixError e) {
        MixBeforeActivation(s,active);
        BOOL ok=((BOOL(*)(id,SEL,BOOL,MixFlags,MixError))original)(s,sel,active,f,e);
        if (ok) MixChanged(!active);
        return ok;
    });
    if (replacement && !DY778Hook(cls,sel,replacement,&original)) imp_removeBlock(replacement);
}

void DY778InstallBackgroundMix(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DY778InstallBackgroundMix(); }); return; }
    static dispatch_once_t once;
    dispatch_once(&once,^{
        DY778InstallAudioPlaybackScope();
        DY778ObserveMixPlayerExit(^(id player){
            if (!player || player==MixPlayer) { MixPlayer=nil; MixReconcile(NO); }
        });
        MixObserveSetter(@selector(setCategory:error:),"@^");
        MixObserveSetter(@selector(setCategory:withOptions:error:),"@Q^");
        MixObserveSetter(@selector(setCategory:mode:options:error:),"@@Q^");
        MixObserveSetter(@selector(setCategory:mode:routeSharingPolicy:options:error:),"@@QQ^");
        MixObserveSetter(@selector(setMode:error:),"@^");
        MixObserveSetter(@selector(setActive:error:),"B^");
        MixObserveSetter(@selector(setActive:withOptions:error:),"BQ^");
        for (NSString *name in @[UIApplicationWillResignActiveNotification,UIApplicationDidEnterBackgroundNotification,
              UIApplicationDidBecomeActiveNotification,AVAudioSessionMediaServicesWereLostNotification,
              AVAudioSessionRouteChangeNotification,AVAudioSessionInterruptionNotification,AVAudioSessionSilenceSecondaryAudioHintNotification,DY778PreferencesChangedNotification]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *n) {
                void (^transition)(void)=^{
                    if ([name isEqual:DY778PreferencesChangedNotification]) {
                        NSString *key=n.userInfo[@"key"];
                        if (key.length && ![key isEqual:@"playback.backgroundMix"]) return;
                        if (!DY778Bool(@"playback.backgroundMix")) MixPlayer=nil;
                        MixUpdateTimer();
                    } else if ([name isEqual:UIApplicationWillResignActiveNotification]) {
                        atomic_fetch_add(&MixEpoch,1);
                        [MixTimer invalidate]; MixTimer=nil;
                        if (DY778Bool(@"playback.backgroundMix")) MixPlayer=DY778AudioMixCandidate();
                        else MixPlayer=nil;
                    } else if ([name isEqual:AVAudioSessionMediaServicesWereLostNotification]) {
                        MixPlayer=nil; MixOwnedMode=nil; atomic_store(&MixArmed,false); atomic_store(&MixWatching,false); return;
                    } else if ([name isEqual:UIApplicationDidBecomeActiveNotification]) {
                        atomic_fetch_add(&MixEpoch,1); MixUpdateTimer();
                    } else if ([name isEqual:AVAudioSessionInterruptionNotification]) {
                        MixPlayer=nil;
                    }
                    if (MixPlayer || atomic_load(&MixWatching)) MixReconcile(NO);
                };
                if (NSThread.isMainThread) transition(); else dispatch_async(dispatch_get_main_queue(),transition);
            }];
        }
        MixUpdateTimer();
    });
}
