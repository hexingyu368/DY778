// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

FOUNDATION_EXPORT NSString *const DY778QuickSettingsLongPressKey;
FOUNDATION_EXPORT NSString *const DY778QuickSettingsThreeFingerKey;
FOUNDATION_EXPORT NSDictionary<NSString *, NSNumber *> *DY778QuickSettingsDefaultValues(void);
FOUNDATION_EXPORT void DY778InstallQuickSettings(void);
FOUNDATION_EXPORT void DY778PresentQuickSettings(UIViewController *source);
FOUNDATION_EXPORT BOOL DY778QuickCardIsOpen(UIWindow *window);
FOUNDATION_EXPORT BOOL DY778CloseQuickCard(UIViewController *controller);
FOUNDATION_EXPORT void DY778OpenQuickCard(UIWindow *host, UIViewController *parent, UIView *menuAnchor);
FOUNDATION_EXPORT UIViewController *DY778QuickNavigationController(void);
FOUNDATION_EXPORT BOOL DY778QuickOwnsController(UIViewController *controller);
FOUNDATION_EXPORT UIViewController *DY778QuickSettingsPreferencesController(void);

FOUNDATION_EXPORT void DY778ConfigureQuickSettingsTabBar(UIView *bar);

FOUNDATION_EXPORT BOOL DY778HandleQuickSettingsAccountLongPress(UILongPressGestureRecognizer *gesture);
