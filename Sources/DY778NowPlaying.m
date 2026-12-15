// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778NowPlaying.h"
#import "DY778Core.h"
#import <dlfcn.h>
#import <string.h>

static NSString *const DY778NowPlayingPreferenceKey = @"playback.hideNowPlaying";
static BOOL DY778NowPlayingHidden;
static _Thread_local BOOL DY778NowPlayingClearing;
static NSRecursiveLock *DY778NowPlayingLock;
static NSHashTable *DY778NowPlayingCenters;
static IMP DY778NowPlayingOriginalSetter;
static BOOL DY778NowPlayingHookInstalled;

static const char *DY778NowPlayingSkipTypeQualifiers(const char *type) {
    while (*type && strchr("rnNoORV", *type)) type++;
    return type;
}

static BOOL DY778NowPlayingTypeIs(Method method, char resultType, const char *argumentTypes) {
    if (!method || method_getNumberOfArguments(method) != strlen(argumentTypes) + 2) return NO;

    char type[32] = {0};
    method_getReturnType(method, type, sizeof(type));
    char actualResult = DY778NowPlayingSkipTypeQualifiers(type)[0];
    if (resultType == 'B' ? (actualResult != 'B' && actualResult != 'c') : actualResult != resultType) return NO;

    for (unsigned int index = 0; argumentTypes[index]; index++) {
        memset(type, 0, sizeof(type));
        method_getArgumentType(method, index + 2, type, sizeof(type));
        char actualArgument = DY778NowPlayingSkipTypeQualifiers(type)[0];
        if (argumentTypes[index] == 'B' ? (actualArgument != 'B' && actualArgument != 'c') : actualArgument != argumentTypes[index]) return NO;
    }
    return YES;
}

static BOOL DY778NowPlayingObjectFactoryIsValid(Class cls, SEL selector) {
    Method method = class_getClassMethod(cls, selector);
    return DY778NowPlayingTypeIs(method, '@', "");
}

static id DY778NowPlayingFactoryInstance(Class cls) {
    for (NSString *name in @[@"sharedManager", @"sharedInstance", @"defaultCenter", @"shared", @"defaultManager"]) {
        SEL selector = NSSelectorFromString(name);
        if (!DY778NowPlayingObjectFactoryIsValid(cls, selector)) continue;

        @try {
            id instance = ((id (*)(id, SEL))objc_msgSend)(cls, selector);
            if (instance) return instance;
        } @catch (__unused NSException *exception) {
        }
    }
    return nil;
}

static BOOL DY778NowPlayingInvokeRefresh(id instance, NSString *name, BOOL force) {
    if (!instance) return NO;
    SEL selector = NSSelectorFromString(name);
    Method method = class_getInstanceMethod(object_getClass(instance), selector);
    if (!method) method = class_getInstanceMethod([instance class], selector);

    BOOL takesForce = [name isEqualToString:@"refreshNowPlayingInfoIsForce:"];
    if (takesForce ? !DY778NowPlayingTypeIs(method, 'v', "B") : !DY778NowPlayingTypeIs(method, 'v', "")) {
        return NO;
    }

    @try {
        if (takesForce) ((void (*)(id, SEL, BOOL))objc_msgSend)(instance, selector, force);
        else ((void (*)(id, SEL))objc_msgSend)(instance, selector);
        return YES;
    } @catch (__unused NSException *exception) {
        return NO;
    }
}

static void DY778NowPlayingRefreshHost(void) {
    NSArray<NSArray<NSString *> *> *refreshMethods = @[
        @[@"AWENowPlayingInfoCenter", @"refreshNowPlayingInfo"],
        @[@"AWEFeedBackgroundPlayManager", @"refreshNowPlayingInfoIsForce:", @"refreshNowPlayingInfo", @"updateNowPlayingInfoPlayback"],
        @[@"AWEAwemeBackgroundPlayModule", @"refreshNowPlayingInfoIfNeeded", @"updateNowPlayingInfoPlayback"]
    ];

    for (NSArray<NSString *> *provider in refreshMethods) {
        Class cls = NSClassFromString(provider.firstObject);
        id instance = DY778NowPlayingFactoryInstance(cls);
        for (NSUInteger index = 1; index < provider.count; index++) {
            if (DY778NowPlayingInvokeRefresh(instance, provider[index], YES)) return;
        }
    }
}

static void DY778NowPlayingClearSystemInfo(void) {
    if (!DY778NowPlayingOriginalSetter || DY778NowPlayingClearing) return;

    Class centerClass = NSClassFromString(@"MPNowPlayingInfoCenter");
    SEL factory = @selector(defaultCenter);
    if (!centerClass || !DY778NowPlayingObjectFactoryIsValid(centerClass, factory)) return;

    @try {
        id center = ((id (*)(id, SEL))objc_msgSend)(centerClass, factory);
        if (center) [DY778NowPlayingCenters addObject:center];

        DY778NowPlayingClearing = YES;
        @try {
            for (id activeCenter in DY778NowPlayingCenters.allObjects) {
                ((void (*)(id, SEL, id))DY778NowPlayingOriginalSetter)(activeCenter, @selector(setNowPlayingInfo:), nil);
            }
        } @finally {
            DY778NowPlayingClearing = NO;
        }
    } @catch (__unused NSException *exception) {
        DY778NowPlayingClearing = NO;
    }
}

static void DY778NowPlayingApplyCurrentPreference(void) {
    [DY778NowPlayingLock lock];
    BOOL hidden = DY778Bool(DY778NowPlayingPreferenceKey);
    BOOL wasHidden = DY778NowPlayingHidden;
    DY778NowPlayingHidden = hidden;
    if (hidden) DY778NowPlayingClearSystemInfo();
    [DY778NowPlayingLock unlock];
    if (wasHidden && !hidden) DY778NowPlayingRefreshHost();
}

void DY778RefreshNowPlaying(void) {
    if (NSThread.isMainThread) {
        DY778NowPlayingApplyCurrentPreference();
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{ DY778NowPlayingApplyCurrentPreference(); });
    }
}

void DY778InstallNowPlayingHooks(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DY778InstallNowPlayingHooks(); });
        return;
    }

    static dispatch_once_t once;
    dispatch_once(&once, ^{
        DY778NowPlayingLock = [NSRecursiveLock new];
        DY778NowPlayingCenters = [NSHashTable weakObjectsHashTable];

        (void)dlopen("/System/Library/Frameworks/MediaPlayer.framework/MediaPlayer", RTLD_LAZY | RTLD_LOCAL);

        Class centerClass = NSClassFromString(@"MPNowPlayingInfoCenter");
        SEL selector = @selector(setNowPlayingInfo:);
        Method method = class_getInstanceMethod(centerClass, selector);
        BOOL validSignature = DY778NowPlayingTypeIs(method, 'v', "@");
        if (validSignature) {
            __block IMP original = NULL;
            IMP replacement = imp_implementationWithBlock(^void(id center, NSDictionary *info) {
                [DY778NowPlayingLock lock];
                @try {
                    [DY778NowPlayingCenters addObject:center];
                    if (DY778NowPlayingClearing) return;
                    if (!DY778NowPlayingHidden) {
                        ((void (*)(id, SEL, id))original)(center, selector, info);
                        return;
                    }

                    BOOL wasClearing = DY778NowPlayingClearing;
                    DY778NowPlayingClearing = YES;
                    @try {
                        ((void (*)(id, SEL, id))original)(center, selector, nil);
                    } @finally {
                        DY778NowPlayingClearing = wasClearing;
                    }
                } @finally {
                    [DY778NowPlayingLock unlock];
                }
            });

            DY778NowPlayingHookInstalled = DY778Hook(centerClass, selector, replacement, &original);
            if (DY778NowPlayingHookInstalled) DY778NowPlayingOriginalSetter = original;
            else imp_removeBlock(replacement);
        }
        DY778RecordHook(@"DY778 播放 / 隐藏系统播放信息", DY778NowPlayingHookInstalled);

        [NSNotificationCenter.defaultCenter addObserverForName:DY778PreferencesChangedNotification
            object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                NSString *key = note.userInfo[@"key"];
                if (!key.length || [key isEqualToString:DY778NowPlayingPreferenceKey]) {
                    DY778NowPlayingApplyCurrentPreference();
                }
            }];

        DY778NowPlayingApplyCurrentPreference();
    });
}
