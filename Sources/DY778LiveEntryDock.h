// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778Core.h"

FOUNDATION_EXPORT void DY778LiveEntryDockConfigure(UIControl *entry, NSString *identifier);
FOUNDATION_EXPORT void DY778LiveEntryDockRefresh(UIControl *entry);
FOUNDATION_EXPORT void DY778LiveEntryPlace(UIControl *entry, CGRect frame, BOOL animated);
FOUNDATION_EXPORT void DY778LiveEntryInteract(UIControl *entry, BOOL interacting);
FOUNDATION_EXPORT void DY778LiveEntryKeepAwake(UIControl *entry, BOOL awake);
FOUNDATION_EXPORT CGRect DY778LiveEntryRestingFrame(UIView *entry);
