// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778QuickSettings.h"
#import "DY778Core.h"
#import "DY778AccountSwitch.h"
#import <QuartzCore/QuartzCore.h>

NSString *const DY778QuickSettingsLongPressKey = @"quickSettings.longPressMe";
NSString *const DY778QuickSettingsThreeFingerKey = @"quickSettings.threeFingerDoubleTap";
static char DY778QuickTapKey, DY778QuickTapTargetKey;
static char DY778QuickPressKey, DY778QuickPressTargetKey;
static NSHashTable<UIView *> *DY778QuickBars;

NSDictionary<NSString *, NSNumber *> *DY778QuickSettingsDefaultValues(void) {
    return @{DY778QuickSettingsLongPressKey: @YES, DY778QuickSettingsThreeFingerKey: @YES};
}
static BOOL DY778QuickEnabled(NSString *key) {
    id value = [DY778Preferences() objectForKey:key];
    return [value isKindOfClass:NSNumber.class] ? [value boolValue] : YES;
}
static BOOL DY778QuickWindowEligible(UIWindow *window) {
    return window && !DY778QuickCardIsOpen(window) && window.rootViewController && !window.hidden && window.alpha >= .01 &&
        window.windowLevel >= UIWindowLevelNormal && window.windowLevel < UIWindowLevelAlert &&
        UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
        (!window.windowScene || window.windowScene.activationState == UISceneActivationStateForegroundActive);
}
static UIViewController *DY778QuickFront(UIViewController *controller) {

    for (NSUInteger i = 0; controller && i < 32; i++) {
        UIViewController *next = controller.presentedViewController;
        if (!next && [controller isKindOfClass:UINavigationController.class]) next = ((UINavigationController *)controller).visibleViewController;
        if (!next && [controller isKindOfClass:UITabBarController.class]) next = ((UITabBarController *)controller).selectedViewController;
        if (!next || next == controller) break;
        controller = next;
    }
    return controller;
}
void DY778PresentQuickSettings(UIViewController *source) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DY778PresentQuickSettings(source); }); return;
    }
    UIWindow *window = source ? source.viewIfLoaded.window : DY778ActiveWindow();
    if (!DY778QuickWindowEligible(window)) return;
    UIViewController *top = DY778QuickFront(window.rootViewController);
    if (!top || top.isBeingPresented || top.isBeingDismissed || top.transitionCoordinator ||
        [top isKindOfClass:UIAlertController.class] || DY778QuickOwnsController(top)) return;
    DY778OpenQuickCard(window,top,nil);
}

#pragma mark - Unified DY778 settings page
UIViewController *DY778QuickSettingsPreferencesController(void) {
    return DY778SettingsPageController(@"quickSettings.preferences");
}

#pragma mark - Gesture ownership
static BOOL DY778QuickMineButton(UIView *button, UIView *bar) {
    Class cls = NSClassFromString(@"AWENormalModeTabBarGeneralButton");
    if (!cls || ![button isKindOfClass:cls] || ![button isDescendantOfView:bar]) return NO;
    NSString *label = [button.accessibilityLabel stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return [@[@"我", @"Me", @"Profile"] containsObject:label ?: @""];
}
static BOOL DY778QuickVisible(UIView *view) {
    if (!view || !DY778QuickWindowEligible(view.window)) return NO;
    for (UIView *ancestor = view; ancestor; ancestor = ancestor.superview)
        if (ancestor.hidden || ancestor.alpha < .01 || !ancestor.userInteractionEnabled) return NO;
    return YES;
}

@interface DY778QuickThreeFingerTap : UITapGestureRecognizer
@end
@implementation DY778QuickThreeFingerTap
- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
@end
static UIWindow *DY778QuickGestureWindow(UIGestureRecognizer *gesture) {
    UIView *view=gesture.view;
    return [view isKindOfClass:UIWindow.class] ? (UIWindow *)view : view.window;
}
@interface DY778QuickGestureTarget : NSObject <UIGestureRecognizerDelegate>
@property(nonatomic, weak) UIWindow *window;
@property(nonatomic, weak) UIView *bar;
@end
@implementation DY778QuickGestureTarget
- (void)tapped:(UITapGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateRecognized && DY778QuickEnabled(DY778QuickSettingsThreeFingerKey) &&
        !UIAccessibilityIsVoiceOverRunning() && gesture.view == self.window && DY778QuickWindowEligible(self.window))
        DY778PresentQuickSettings(DY778QuickFront(self.window.rootViewController));
}
- (void)pressed:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateBegan && DY778QuickEnabled(DY778QuickSettingsLongPressKey) &&
        !DY778Bool(@"account.quickSwitch") && DY778QuickMineButton(gesture.view, self.bar) && DY778QuickVisible(gesture.view))
        DY778PresentQuickSettings(DY778QuickFront(gesture.view.window.rootViewController));
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    UIWindow *window=DY778QuickGestureWindow(gesture);
    if (!DY778QuickWindowEligible(window) || (touch.window && touch.window!=window)) return NO;
    UIViewController *top = DY778QuickFront(window.rootViewController);
    return ![top isKindOfClass:UIAlertController.class] && !DY778QuickOwnsController(top);
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return [gesture isKindOfClass:UITapGestureRecognizer.class];
}
@end
void DY778ConfigureQuickSettingsTabBar(UIView *bar) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DY778ConfigureQuickSettingsTabBar(bar); }); return; }
    Class cls = NSClassFromString(@"AWENormalModeTabBar");
    if (!cls || ![bar isKindOfClass:cls]) return;
    if (!DY778QuickBars) DY778QuickBars = [NSHashTable weakObjectsHashTable];
    [DY778QuickBars addObject:bar];
    NSMutableArray *buttons = [bar.subviews mutableCopy];
    id native = DY778Read(bar, @"tabBarButtons");
    if ([native isKindOfClass:NSArray.class] && [native count] <= 16)
        for (id button in native) if ([button isKindOfClass:UIView.class] && ![buttons containsObject:button]) [buttons addObject:button];
    for (UIView *button in buttons) {
        UILongPressGestureRecognizer *gesture = objc_getAssociatedObject(button, &DY778QuickPressKey);
        BOOL wanted = DY778QuickEnabled(DY778QuickSettingsLongPressKey) && !DY778Bool(@"account.quickSwitch") && DY778QuickMineButton(button, bar);
        if (!wanted) {
            if (gesture) [button removeGestureRecognizer:gesture];
            objc_setAssociatedObject(button, &DY778QuickPressKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(button, &DY778QuickPressTargetKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            continue;
        }
        if (gesture) continue;
        DY778QuickGestureTarget *target = [DY778QuickGestureTarget new]; target.bar = bar;
        gesture = [[UILongPressGestureRecognizer alloc] initWithTarget:target action:@selector(pressed:)];
        gesture.minimumPressDuration = .5; gesture.numberOfTouchesRequired = 1;
        gesture.cancelsTouchesInView = YES; gesture.delegate = target;
        objc_setAssociatedObject(button, &DY778QuickPressTargetKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(button, &DY778QuickPressKey, gesture, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [button addGestureRecognizer:gesture];
    }
}
BOOL DY778HandleQuickSettingsAccountLongPress(UILongPressGestureRecognizer *gesture) {
    if (!NSThread.isMainThread || !DY778QuickEnabled(DY778QuickSettingsLongPressKey)) return NO;
    if (gesture.state != UIGestureRecognizerStateBegan || !DY778QuickVisible(gesture.view)) return YES;
    UIWindow *window = gesture.view.window;
    UIViewController *source = DY778QuickFront(window.rootViewController);
    if (!source || source.isBeingPresented || source.isBeingDismissed || source.transitionCoordinator || [source isKindOfClass:UIAlertController.class]) return YES;
    if (!DY778Bool(@"account.quickSwitch")) { DY778PresentQuickSettings(source); return YES; }
    DY778OpenQuickCard(window,source,gesture.view);
    return YES;
}
static void DY778QuickDiscoverBar(UIWindow *window) {
    if (!DY778QuickWindowEligible(window)) return;
    Class cls = NSClassFromString(@"AWENormalModeTabBar");
    if (!cls) return;
    NSMutableArray<UIView *> *pending = [NSMutableArray arrayWithObject:window];
    for (NSUInteger visited = 0; pending.count && visited < 1024; visited++) {
        UIView *view = pending.lastObject; [pending removeLastObject];
        if ([view isKindOfClass:cls]) { DY778ConfigureQuickSettingsTabBar(view); continue; }
        if (!view.hidden && view.alpha >= .01 && pending.count + view.subviews.count <= 1024)
            [pending addObjectsFromArray:view.subviews];
    }
}
static void DY778QuickConfigureWindow(UIWindow *window) {
    if (!window.rootViewController || window.windowLevel < UIWindowLevelNormal || window.windowLevel >= UIWindowLevelAlert) return;
    DY778QuickDiscoverBar(window);
    UITapGestureRecognizer *gesture = objc_getAssociatedObject(window, &DY778QuickTapKey);
    BOOL wanted = DY778QuickEnabled(DY778QuickSettingsThreeFingerKey) && !UIAccessibilityIsVoiceOverRunning();
    if (!wanted) {
        if (gesture) [window removeGestureRecognizer:gesture];
        objc_setAssociatedObject(window, &DY778QuickTapKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(window, &DY778QuickTapTargetKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (gesture && gesture.view == window) { gesture.enabled=YES; return; }
    if (gesture) [gesture.view removeGestureRecognizer:gesture];
    objc_setAssociatedObject(window, &DY778QuickTapKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(window, &DY778QuickTapTargetKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DY778QuickGestureTarget *target = [DY778QuickGestureTarget new]; target.window = window;
    gesture = [[DY778QuickThreeFingerTap alloc] initWithTarget:target action:@selector(tapped:)];
    gesture.numberOfTouchesRequired = 3; gesture.numberOfTapsRequired = 2;
    gesture.cancelsTouchesInView = NO; gesture.delaysTouchesBegan = NO; gesture.delaysTouchesEnded = NO; gesture.delegate = target;
    objc_setAssociatedObject(window, &DY778QuickTapKey, gesture, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(window, &DY778QuickTapTargetKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [window addGestureRecognizer:gesture];
}
void DY778InstallQuickSettings(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DY778InstallQuickSettings(); }); return; }
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        for (NSNotificationName name in @[UIWindowDidBecomeVisibleNotification, UIWindowDidBecomeKeyNotification,
              UIApplicationDidBecomeActiveNotification, UIAccessibilityVoiceOverStatusDidChangeNotification, DY778PreferencesChangedNotification]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                NSString *key = note.userInfo[@"key"];
                if ([note.name isEqual:DY778PreferencesChangedNotification] && key && ![key isEqual:DY778QuickSettingsLongPressKey] && ![key isEqual:DY778QuickSettingsThreeFingerKey] && ![key isEqual:@"account.quickSwitch"]) return;
                DY778InstallQuickSettings();
            }];
        }
    });
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes)
        if ([scene isKindOfClass:UIWindowScene.class])
            for (UIWindow *window in ((UIWindowScene *)scene).windows) DY778QuickConfigureWindow(window);

    for (UIWindow *window in UIApplication.sharedApplication.windows) DY778QuickConfigureWindow(window);
    for (UIView *bar in DY778QuickBars.allObjects) DY778ConfigureQuickSettingsTabBar(bar);
}
