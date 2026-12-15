// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, DY778LiveOverlayRole) {
    DY778LiveOverlayRoleNone = -1,
    DY778LiveOverlayRoleIdentity = 0,
    DY778LiveOverlayRoleLuckyBag = 1,
    DY778LiveOverlayRoleRedEnvelope = 2,
    DY778LiveOverlayRoleSuperLucky = 3,
    DY778LiveOverlayRoleAnalysis = 4,
};

FOUNDATION_EXPORT CGRect DY778LiveOverlayDefaultFrame(DY778LiveOverlayRole role, UIView *parent, CGSize size);

FOUNDATION_EXPORT CGRect DY778LiveOverlayAvoidOverlap(UIView *entry, CGRect proposed);

FOUNDATION_EXPORT BOOL DY778LiveOverlaysHidden(id hostOrParent);

FOUNDATION_EXPORT NSNotificationName const DY778LiveOverlaysVisibilityDidChangeNotification;

FOUNDATION_EXPORT void DY778LiveOverlaysRefresh(UIViewController *host, NSString *roomID);
FOUNDATION_EXPORT void DY778LiveOverlaysDeactivate(UIViewController *host);
FOUNDATION_EXPORT BOOL DY778LiveOverlayTouchAllowed(UIViewController *host, UITouch *touch);

FOUNDATION_EXPORT void DY778LiveAssistantPanelRegister(UIViewController *panel, UIViewController *host);
FOUNDATION_EXPORT BOOL DY778LiveAssistantPanelMatches(UIViewController *panel, UIViewController *host);
FOUNDATION_EXPORT BOOL DY778LiveAssistantPanelIsPresented(UIViewController *host);
FOUNDATION_EXPORT BOOL DY778LiveAssistantPresentationBlocksAutomation(UIViewController *host);
