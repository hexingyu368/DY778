// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778HomeInteraction.h"
#import "DY778Core.h"
#import "DY778QuickSettings.h"
#import <string.h>

static NSString *const DY778HomeRetap = @"playback.keepHomeOnRetap";
static NSString *const DY778HomePullRefresh = @"playback.disableRecommendPullRefresh";
static NSString *const DY778HomeSingleColumn = @"playback.disableHomeDoubleColumn";

typedef NS_ENUM(NSUInteger, DY778HomeRule) {
    DY778HomeTabSelection, DY778HomeRefreshType, DY778HomeEntryAllowed,
    DY778HomeEntryIcon, DY778HomePreviewClick, DY778HomeSquareRoute,
    DY778HomeRefreshIcons, DY778HomeTeenTabs, DY778HomeTeenRoute,
    DY778HomeTeenSwitch, DY778HomeTeenIcon, DY778HomeRecommendPan
};

typedef struct {
    const char *className;
    const char *selectorName;
    DY778HomeRule rule;
    BOOL classMethod;
    IMP original;
} DY778HomeMethod;

static DY778HomeMethod DY778HomeRefreshGesture = {
    "AWEFeedContainerViewController", "shouldBeginVerticalPanGesture:reason:", DY778HomeRecommendPan, NO, NULL
};
static DY778HomeMethod DY778HomeMethods[] = {
    {"AWEBizTabBarFeedItemConfig", "bottomChannel:didSelectItemFromPreviousSelectedType:isByTap:clickContext:", DY778HomeTabSelection, NO, NULL},
    {"AWEHPSwitchPreviewController", "refreshCurrentChannelWithType:", DY778HomeRefreshType, NO, NULL},
    {"AWEHPSwitchPreviewController", "hpHandleTabBarDidSingleClick", DY778HomePreviewClick, NO, NULL},
    {"AWEHPSwitchPreviewController", "switchToHomepageSquareChannel:source:", DY778HomeSquareRoute, NO, NULL},
    {"AWEFeedDoubleColumnService", "canShowC2IconAndEnterDoubleColumnChannel", DY778HomeEntryAllowed, YES, NULL},
    {"AWEFeedDoubleColumnService", "canEnterDoubleColumnChannelByC2Entrance", DY778HomeEntryAllowed, YES, NULL},
    {"AWEFeedDoubleColumnManager", "canShowC2IconAndEnterDoubleColumnChannel", DY778HomeEntryAllowed, NO, NULL},
    {"AWEFeedDoubleColumnManager", "canEnterDoubleColumnChannelByC2Entrance", DY778HomeEntryAllowed, NO, NULL},
    {"AWEDCFeedSwitchPreViewViewSettingManager", "isDoubleColumnEntrySwitchON", DY778HomeEntryAllowed, NO, NULL},
    {"AWEAwemeBaseViewController", "shouldHandlePinchToDoubleColumn", DY778HomeEntryAllowed, NO, NULL},
    {"AWEAwemeBaseViewController", "flexPinch_shouldHandlePinchToDoubleColumn", DY778HomeEntryAllowed, NO, NULL},
    {"AWEFeedFlexPinchAnimator", "shouldEnterDoubleColumn", DY778HomeEntryAllowed, NO, NULL},
    {"AWEFeedFlexPinchAnimator", "canEnterDoubleColumn", DY778HomeEntryAllowed, NO, NULL},
    {"AWEFeedRecommendChannelController", "updateTabBarDoubleColumnWithHide:", DY778HomeEntryIcon, NO, NULL},
    {"AWEFeedRecommendChannelController", "processTabBarDoubleColumnIconWithHide:", DY778HomeEntryIcon, NO, NULL},
    {"AWEFeedRecommendChannelController", "updateTopTabDoubleColumnWithHide:", DY778HomeEntryIcon, NO, NULL},
    {"AWEHPRecommendDoubleColumnChannelController", "updateTabBarDoubleColumnWithHide:", DY778HomeEntryIcon, NO, NULL},
    {"AWEHPRecommendDoubleColumnChannelController", "processTabBarDoubleColumnIconWithHide:", DY778HomeEntryIcon, NO, NULL},
    {"AWEHPRecommendDoubleColumnChannelController", "updateTopTabDoubleColumnWithHide:", DY778HomeEntryIcon, NO, NULL},
    {"AWEFeedRecommendChannelController", "c2HomepageViewEntryChange:", DY778HomeRefreshIcons, NO, NULL},
    {"AWEHPRecommendDoubleColumnChannelController", "c2HomepageViewEntryChange:", DY778HomeRefreshIcons, NO, NULL},
    {"AWETeenFeedRootViewController", "subTabVCTypeList", DY778HomeTeenTabs, NO, NULL},
    {"AWETeenFeedRootViewController", "switchHomepageContentVCType:", DY778HomeTeenRoute, NO, NULL},
    {"AWETeenHomepageChannelContainerViewController", "p_switchTo:animated:completion:", DY778HomeTeenSwitch, NO, NULL},
    {"AWEBizTabBarTeenFeedItemConfig", "doubleColumnSwitchIcon:", DY778HomeTeenIcon, NO, NULL},
    {"AWETeenFeedDoubleColumnGuidePopoverManager", "canShow", DY778HomeEntryAllowed, NO, NULL}
};

static BOOL DY778HomeMatches(Method method, char result, const char *arguments) {
    if (!method || method_getNumberOfArguments(method) != strlen(arguments) + 2) return NO;
    char type[32];
    method_getReturnType(method, type, sizeof(type));
    if (type[0] != (result == 'T' ? @encode(BOOL)[0] : result) || type[1]) return NO;
    for (unsigned i = 0; arguments[i]; i++) {
        method_getArgumentType(method, i + 2, type, sizeof(type));
        if (arguments[i] == '*') {
            if (strcmp(type, "@?")) return NO;
        } else if (arguments[i] == '^') {
            if (strcmp(type, "^@")) return NO;
        } else if (type[0] != (arguments[i] == 'T' ? @encode(BOOL)[0] : arguments[i]) || type[1]) return NO;
    }
    return YES;
}

static BOOL DY778HomeFlag(id owner, const char *selectorName) {
    SEL selector = sel_registerName(selectorName);
    if (!owner || !DY778HomeMatches(class_getInstanceMethod(object_getClass(owner), selector), 'T', "")) return NO;
    return ((BOOL (*)(id, SEL))objc_msgSend)(owner, selector);
}

static id DY778HomeObject(id owner, const char *name) {
    SEL selector = sel_registerName(name);
    if (!owner || !DY778HomeMatches(class_getInstanceMethod(object_getClass(owner), selector), '@', "")) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(owner, selector);
}

static BOOL DY778HomeTeenDoublePage(id page) {
    SEL selector = sel_registerName("vcType");
    return page && DY778HomeMatches(class_getInstanceMethod(object_getClass(page), selector), 'q', "") &&
        ((long long (*)(id, SEL))objc_msgSend)(page, selector) == 19;
}

static BOOL DY778HomeShowingDoubleColumn(id owner) {
    if (DY778HomeFlag(owner, "withinDoubleColumnChannel") || DY778HomeFlag(owner, "isInTargetHomepageSquareChannel")) return YES;
    Class manager = objc_lookUpClass("AWEFeedDoubleColumnManager");
    SEL shared = sel_registerName("sharedInstance");
    if (!manager || !DY778HomeMatches(class_getClassMethod(manager, shared), '@', "")) return NO;
    id instance = ((id (*)(id, SEL))objc_msgSend)(manager, shared);
    return DY778HomeFlag(instance, "isInSwitchPreviewPage");
}

static char DY778HomeNativeTopHide;
static NSObject *DY778HomeIconUpdate;
static NSString *const DY778HomeEntryChange = @"kAWEStoreC2HomepageViewEntryChangeNotification";

static BOOL DY778HomeHasSpecialEntry(id owner) {
    return DY778HomeFlag(DY778HomeObject(owner, "p_tryGetBottomTabEntryPluginController"), "hasSpecialEntry");
}

static void DY778HomeSetIcon(id owner, const char *name, BOOL hidden) {
    SEL selector = sel_registerName(name);
    if (DY778HomeMatches(class_getInstanceMethod(object_getClass(owner), selector), 'v', "T"))
        ((void (*)(id, SEL, BOOL))objc_msgSend)(owner, selector, hidden);
}

static void DY778HomeUpdateIcons(void) {
    static BOOL previousSingleColumn;
    BOOL single = DY778Bool(DY778HomeSingleColumn);
    if (single == previousSingleColumn) return;
    previousSingleColumn = single;
    [NSNotificationCenter.defaultCenter postNotificationName:DY778HomeEntryChange object:DY778HomeIconUpdate];
    if (single) {
        id guide = DY778HomeObject(objc_lookUpClass("AWETeenFeedDoubleColumnGuidePopoverManager"), "sharedManager");
        SEL dismiss = sel_registerName("dismissPopoverIfNeeded");
        if (DY778HomeFlag(guide, "isPopoverShowing") &&
            DY778HomeMatches(class_getInstanceMethod(object_getClass(guide), dismiss), 'v', ""))
            ((void (*)(id, SEL))objc_msgSend)(guide, dismiss);
    }
}

static IMP DY778HomeReplacement(DY778HomeMethod *spec, SEL selector, Method method) {
    switch (spec->rule) {
        case DY778HomeTabSelection:
            if (!DY778HomeMatches(method, 'v', "@qT@")) return NULL;
            return imp_implementationWithBlock(^(id owner, id channel, long long previous, BOOL byTap, id context) {

                if (previous == 0 && byTap && DY778Bool(DY778HomeRetap)) byTap = NO;
                ((void (*)(id, SEL, id, long long, BOOL, id))spec->original)(owner, selector, channel, previous, byTap, context);
            });
        case DY778HomeRecommendPan:
            if (!DY778HomeMatches(method, 'T', "@^")) return NULL;
            return imp_implementationWithBlock(^BOOL(id owner, id pan, id __autoreleasing *reason) {
                UIWindow *window=((UIViewController *)owner).viewIfLoaded.window;
                if ((window && DY778QuickCardIsOpen(window)) ||
                    (DY778Bool(DY778HomePullRefresh) &&
                     [DY778HomeObject(owner, "hpTopTabGetCurrentChannelID") isEqual:@"homepage_hot"])) {
                    if (reason) *reason = @"DY778 已暂停下拉刷新";
                    return NO;
                }
                return ((BOOL (*)(id, SEL, id, id __autoreleasing *))spec->original)(owner, selector, pan, reason);
            });
        case DY778HomeRefreshType:
            if (!DY778HomeMatches(method, 'v', "q")) return NULL;
            return imp_implementationWithBlock(^(id owner, long long type) {

                if (type == 1 && DY778Bool(DY778HomeRetap)) return;
                ((void (*)(id, SEL, long long))spec->original)(owner, selector, type);
            });
        case DY778HomeEntryAllowed:
            if (!DY778HomeMatches(method, 'T', "")) return NULL;
            return imp_implementationWithBlock(^BOOL(id owner) {
                return !DY778Bool(DY778HomeSingleColumn) && ((BOOL (*)(id, SEL))spec->original)(owner, selector);
            });
        case DY778HomeEntryIcon:
            if (!DY778HomeMatches(method, 'v', "T")) return NULL;
            return imp_implementationWithBlock(^(id owner, BOOL hide) {
                BOOL top = sel_isEqual(selector, sel_registerName("updateTopTabDoubleColumnWithHide:"));
                if (top) objc_setAssociatedObject(owner, &DY778HomeNativeTopHide, @(hide), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                if (!hide && DY778Bool(DY778HomeSingleColumn) && !DY778HomeShowingDoubleColumn(owner)) {

                    if (!top && DY778HomeHasSpecialEntry(owner)) {
                        ((void (*)(id, SEL, BOOL))spec->original)(owner, selector, hide);
                        return;
                    }
                    hide = YES;
                }
                ((void (*)(id, SEL, BOOL))spec->original)(owner, selector, hide);
            });
        case DY778HomePreviewClick:
            if (!DY778HomeMatches(method, 'T', "")) return NULL;
            return imp_implementationWithBlock(^BOOL(id owner) {
                if (DY778Bool(DY778HomeSingleColumn) && DY778HomeFlag(owner, "isInTargetHomepageHotChannel") &&
                    !DY778HomeShowingDoubleColumn(owner)) return NO;
                return ((BOOL (*)(id, SEL))spec->original)(owner, selector);
            });
        case DY778HomeRefreshIcons:
            if (!DY778HomeMatches(method, 'v', "@")) return NULL;
            return imp_implementationWithBlock(^(id owner, NSNotification *note) {
                if (note.object != DY778HomeIconUpdate) {
                    ((void (*)(id, SEL, id))spec->original)(owner, selector, note);
                    return;
                }
                if (!DY778HomeFlag(owner, "isMainTabSelected") || !DY778HomeFlag(owner, "isRecommendChannelSelected") ||
                    DY778HomeShowingDoubleColumn(owner)) return;
                BOOL single = DY778Bool(DY778HomeSingleColumn);
                if (!DY778HomeHasSpecialEntry(owner)) {
                    if (single) DY778HomeSetIcon(owner, "processTabBarDoubleColumnIconWithHide:", YES);
                    else DY778HomeSetIcon(owner, "updateTabBarDoubleColumnWithHide:", NO);
                }

                BOOL nativeHide = [objc_getAssociatedObject(owner, &DY778HomeNativeTopHide) boolValue];
                DY778HomeSetIcon(owner, "updateTopTabDoubleColumnWithHide:", nativeHide);
            });
        case DY778HomeTeenTabs:
            if (!DY778HomeMatches(method, '@', "")) return NULL;
            return imp_implementationWithBlock(^id(id owner) {
                id tabs = ((id (*)(id, SEL))spec->original)(owner, selector);
                if (!DY778Bool(DY778HomeSingleColumn) || ![tabs isKindOfClass:NSArray.class] ||
                    DY778HomeTeenDoublePage(DY778HomeObject(owner, "currentViewController"))) return tabs;
                NSUInteger index = [tabs indexOfObject:@19];
                if (index == NSNotFound) return tabs;

                NSMutableArray *singleTabs = [tabs mutableCopy];
                singleTabs[index] = @0;
                return singleTabs.copy;
            });
        case DY778HomeTeenRoute:
            if (!DY778HomeMatches(method, 'v', "q")) return NULL;
            return imp_implementationWithBlock(^(id owner, long long type) {
                if (type == 19 && DY778Bool(DY778HomeSingleColumn)) return;
                ((void (*)(id, SEL, long long))spec->original)(owner, selector, type);
            });
        case DY778HomeTeenSwitch:
            if (!DY778HomeMatches(method, 'v', "@T*")) return NULL;
            return imp_implementationWithBlock(^(id owner, id target, BOOL animated, void (^completion)(void)) {
                if (DY778Bool(DY778HomeSingleColumn) && DY778HomeTeenDoublePage(target)) return;
                ((void (*)(id, SEL, id, BOOL, void (^)(void)))spec->original)(owner, selector, target, animated, completion);
            });
        case DY778HomeTeenIcon:
            if (!DY778HomeMatches(method, 'v', "T")) return NULL;
            return imp_implementationWithBlock(^(id owner, BOOL show) {
                if (show && DY778Bool(DY778HomeSingleColumn)) {
                    id root = DY778HomeObject(owner, "teenFeedController");
                    show = DY778HomeTeenDoublePage(DY778HomeObject(root, "currentViewController"));
                }
                ((void (*)(id, SEL, BOOL))spec->original)(owner, selector, show);
            });
        case DY778HomeSquareRoute:
            if (!DY778HomeMatches(method, 'v', "@@")) return NULL;
            return imp_implementationWithBlock(^(id owner, id channel, id source) {
                if (DY778Bool(DY778HomeSingleColumn)) return;
                ((void (*)(id, SEL, id, id))spec->original)(owner, selector, channel, source);
            });
    }
    return NULL;
}

static void DY778HomeInstallMethod(DY778HomeMethod *spec) {
    if (spec->original) return;
    Class cls = objc_lookUpClass(spec->className);
    if (!cls) return;
    if (spec->classMethod) cls = object_getClass(cls);
    SEL selector = sel_registerName(spec->selectorName);
    IMP replacement = DY778HomeReplacement(spec, selector, class_getInstanceMethod(cls, selector));
    if (!replacement) return;
    BOOL installed = DY778Hook(cls, selector, replacement, &spec->original);
    DY778RecordHook([NSString stringWithFormat:@"HomeInteraction.%s.%s", spec->className, spec->selectorName], installed);
    if (!installed) imp_removeBlock(replacement);
}

void DY778InstallHomeRefreshGesture(void) { DY778HomeInstallMethod(&DY778HomeRefreshGesture); }

static void DY778HomeScan(void) {
    DY778InstallHomeRefreshGesture();
    for (NSUInteger i = 0; i < sizeof(DY778HomeMethods)/sizeof(DY778HomeMethods[0]); i++)
        DY778HomeInstallMethod(&DY778HomeMethods[i]);
}

void DY778InstallHomeInteraction(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DY778InstallHomeInteraction(); });
        return;
    }
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        DY778HomeIconUpdate = [NSObject new];
        [NSNotificationCenter.defaultCenter addObserverForName:DY778PreferencesChangedNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                NSString *key = note.userInfo[@"key"];
                if (!key.length || [key isEqual:DY778HomeSingleColumn]) DY778HomeUpdateIcons();
            }];
        NSMutableSet *names = [NSMutableSet setWithObject:@(DY778HomeRefreshGesture.className)];
        for (NSUInteger i = 0; i < sizeof(DY778HomeMethods)/sizeof(DY778HomeMethods[0]); i++) {
            [names addObject:@(DY778HomeMethods[i].className)];
        }
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil
            usingBlock:^(NSNotification *note) {
                for (NSString *name in note.userInfo[NSLoadedClasses]) {
                    if ([names containsObject:name]) {
                        dispatch_async(dispatch_get_main_queue(), ^{ DY778HomeScan(); });
                        break;
                    }
                }
            }];
    });
    DY778HomeScan();
    DY778HomeUpdateIcons();
}
