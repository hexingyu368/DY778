// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778AccountSwitch.h"
#import "DY778AccountScope.h"
#import "DY778Core.h"
#import "DY778QuickSettings.h"

void DY778InstallAccountSwitchUI(void);
static NSHashTable<UIView *> *DY778AccountBars;
static char DY778AccountGestureKey, DY778AccountTargetKey;
static BOOL DY778AccountLayoutInstalled;
static void (*DY778AccountOriginalLayout)(id, SEL);
static BOOL DY778AccountPresenting;
static BOOL DY778AccountMethod(id object, SEL selector, const char *result, const char *arguments) {
    Method method = class_getInstanceMethod(object_getClass(object), selector);
    if (!method || method_getNumberOfArguments(method) != strlen(arguments) + 2) return NO;
    char type[64]; method_getReturnType(method, type, sizeof(type));
    if (strcmp(type, result)) return NO;
    for (NSUInteger i = 0; arguments[i]; i++) {
        method_getArgumentType(method, (unsigned)i + 2, type, sizeof(type));
        if (type[0] != arguments[i] || (type[0] == '@' && type[1] == '?')) return NO;
    }
    return YES;
}
static BOOL DY778AccountSwitcherVisible(UIViewController *controller) {
    for (NSUInteger depth = 0; controller && depth < 16; depth++, controller = controller.parentViewController) {
        NSString *name = NSStringFromClass(controller.class);
        if ([name containsString:@"AccountSwitch"] || [name containsString:@"SwitchMultiAccount"] ||
            [name containsString:@"AccountManagement"]) return YES;
    }
    return NO;
}
void DY778PresentAccountSwitcher(UIViewController *source) {
    if (!NSThread.isMainThread) {
        __weak UIViewController *weakSource = source;
        dispatch_async(dispatch_get_main_queue(), ^{ DY778PresentAccountSwitcher(weakSource); }); return;
    }
    UIViewController *top = source ?: DY778TopController();
    if (!top.viewIfLoaded.window || top.isBeingDismissed || top.isBeingPresented ||
        top.presentedViewController || DY778AccountPresenting || DY778AccountSwitcherVisible(top)) return;
    Class cls = NSClassFromString(@"AWEUserService"); SEL shared = NSSelectorFromString(@"sharedService");
    if (!DY778AccountMethod(cls, shared, "@", "")) { DY778Toast(@"当前版本的账号切换入口不可用"); return; }
    DY778InstallAccountSwitchUI();
    DY778AccountPresenting = YES;
    @try {
        id service = ((id (*)(id, SEL))objc_msgSend)(cls, shared);
        SEL quick = NSSelectorFromString(@"showQuickSwitchViewControllerWithExtraDict:");
        SEL full = NSSelectorFromString(@"showAccountSwitchPage:enterFrom:");
        if (DY778AccountMethod(service, quick, "v", "@")) {

            ((void (*)(id, SEL, id))objc_msgSend)(service, quick, @{@"enter_from": @"homepage_me", @"enter_method": @"long_press", @"dy778_compact": @YES});
        } else if (DY778AccountMethod(service, full, "v", "@@")) {
            ((void (*)(id, SEL, id, id))objc_msgSend)(service, full, top, @"homepage_me");
        } else DY778Toast(@"当前版本的账号切换入口不可用");
    } @catch (__unused NSException *exception) { DY778Toast(@"账号列表暂时无法打开，请稍后重试"); }
    @finally {

        dispatch_async(dispatch_get_main_queue(), ^{ DY778AccountPresenting = NO; });
    }
}
@interface DY778AccountLongPressTarget : NSObject
@property(nonatomic, weak) UIView *bar;
- (void)pressed:(UILongPressGestureRecognizer *)gesture;
@end
@implementation DY778AccountLongPressTarget
- (void)pressed:(UILongPressGestureRecognizer *)gesture {
    UIView *button = gesture.view, *bar = self.bar;
    if (gesture.state != UIGestureRecognizerStateBegan || !DY778Bool(@"account.quickSwitch") ||
        !bar.window || button.window != bar.window || ![button isDescendantOfView:bar] ||
        bar.hidden || button.hidden || bar.alpha < .01 || button.alpha < .01) return;
    if (DY778HandleQuickSettingsAccountLongPress(gesture)) return;
    DY778PresentAccountSwitcher(nil);
}
@end
static BOOL DY778AccountMineButton(UIView *button, UIView *bar) {
    Class cls = NSClassFromString(@"AWENormalModeTabBarGeneralButton");
    if (!cls || ![button isKindOfClass:cls] || ![button isDescendantOfView:bar]) return NO;
    NSString *label = [button.accessibilityLabel stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];

    return [@[@"我", @"Me", @"Profile"] containsObject:label ?: @""];
}
static void DY778AccountConfigureBar(UIView *bar) {
    if (![bar isKindOfClass:UIView.class]) return;
    [DY778AccountBars addObject:bar];
    NSMutableArray *buttons = [NSMutableArray arrayWithArray:bar.subviews];
    id native = DY778Read(bar, @"tabBarButtons");
    if ([native isKindOfClass:NSArray.class] && [native count] <= 16)
        for (id button in native) if ([button isKindOfClass:UIView.class] && ![buttons containsObject:button]) [buttons addObject:button];
    for (UIView *button in buttons) {
        if (![button isKindOfClass:UIView.class]) continue;
        UILongPressGestureRecognizer *gesture = objc_getAssociatedObject(button, &DY778AccountGestureKey);
        BOOL wanted = DY778Bool(@"account.quickSwitch") && DY778AccountMineButton(button, bar);
        if (!wanted) {
            if (gesture) [button removeGestureRecognizer:gesture];
            objc_setAssociatedObject(button, &DY778AccountGestureKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(button, &DY778AccountTargetKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            continue;
        }
        if (gesture) continue;
        DY778AccountLongPressTarget *target = [DY778AccountLongPressTarget new]; target.bar = bar;
        gesture = [[UILongPressGestureRecognizer alloc] initWithTarget:target action:@selector(pressed:)];
        gesture.minimumPressDuration = .5; gesture.cancelsTouchesInView = YES;
        objc_setAssociatedObject(button, &DY778AccountTargetKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(button, &DY778AccountGestureKey, gesture, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [button addGestureRecognizer:gesture];
    }
    DY778ConfigureQuickSettingsTabBar(bar);
}
static void DY778AccountLayout(id self, SEL selector) {
    DY778AccountOriginalLayout(self, selector); DY778AccountConfigureBar(self);
}
static void DY778AccountInstallLayout(void) {
    if (DY778AccountLayoutInstalled) return;
    Class cls = NSClassFromString(@"AWENormalModeTabBar");
    Method method = class_getInstanceMethod(cls, @selector(layoutSubviews));
    if (!method || method_getNumberOfArguments(method) != 2) return;
    char type[16]; method_getReturnType(method, type, sizeof(type)); if (strcmp(type, "v")) return;
    DY778AccountLayoutInstalled = DY778Hook(cls, @selector(layoutSubviews), (IMP)DY778AccountLayout, (IMP *)&DY778AccountOriginalLayout);
    DY778RecordHook(@"AccountSwitch.layoutSubviews", DY778AccountLayoutInstalled);
}
void DY778InstallAccountSwitch(void) {
    DY778InstallAccountScope();
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DY778InstallAccountSwitch(); }); return; }
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        DY778AccountBars = [NSHashTable weakObjectsHashTable];
        [NSNotificationCenter.defaultCenter addObserverForName:DY778PreferencesChangedNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{
                DY778AccountInstallLayout();
                for (UIView *bar in DY778AccountBars.allObjects) DY778AccountConfigureBar(bar);
            });
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            if ([note.userInfo[NSLoadedClasses] containsObject:@"AWENormalModeTabBar"])
                dispatch_async(dispatch_get_main_queue(), ^{ DY778AccountInstallLayout(); });
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
            (void)DY778AccountScopeCurrentID();
        }];
    });
    DY778InstallQuickSettings();
    DY778AccountInstallLayout();
}
