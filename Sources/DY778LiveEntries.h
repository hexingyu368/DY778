// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778Core.h"
#import "DY778LiveEntryDock.h"

FOUNDATION_EXPORT BOOL DY778LiveEntryHidden(UIControl *entry, BOOL requestedHidden, NSString *identifier, UIImage *icon, NSString *detail);
FOUNDATION_EXPORT void DY778LiveEntryRefresh(UIControl *entry);
FOUNDATION_EXPORT void DY778LiveEntriesRefresh(UIViewController *host, NSString *roomID);
FOUNDATION_EXPORT BOOL DY778LiveClockIsCollected(void);
FOUNDATION_EXPORT void DY778LiveEntriesClockReady(void);
FOUNDATION_EXPORT void DY778LiveEntriesUpdateClock(UIViewController *host, NSString *roomID, NSString *digits);
FOUNDATION_EXPORT BOOL DY778LiveEntriesMenuVisible(UIViewController *host);
FOUNDATION_EXPORT void DY778LiveEntriesDeactivate(UIViewController *host);
FOUNDATION_EXPORT CGFloat DY778LiveEntryOpacity(void);
FOUNDATION_EXPORT CGFloat DY778LiveEntryIconScale(NSString *identifier);
FOUNDATION_EXPORT NSString *DY778LiveEntryIconKey(NSString *identifier);
FOUNDATION_EXPORT NSString *DY778LiveEntryTransparentKey(NSString *identifier);
FOUNDATION_EXPORT UIImage *DY778LiveEntryCustomizedIcon(NSString *identifier, UIImage *fallback);
FOUNDATION_EXPORT BOOL DY778LiveEntryTransparent(NSString *identifier);
FOUNDATION_EXPORT NSString *DY778LiveEntryHideTextKey(NSString *identifier);
FOUNDATION_EXPORT BOOL DY778LiveEntryTextHidden(NSString *identifier);
FOUNDATION_EXPORT BOOL DY778LiveEntryApplyAppearance(UIView *entry, NSString *identifier);
FOUNDATION_EXPORT void DY778LiveEntryLayoutIcon(UIImageView *symbol, UIImage *customIcon, CGRect frame, BOOL hidden);
FOUNDATION_EXPORT void DY778LiveEntryRefreshPlayback(UIImageView *symbol);
FOUNDATION_EXPORT CGRect DY778LiveEntrySnap(CGRect frame, CGRect available);
FOUNDATION_EXPORT void DY778ResetLiveEntryPositions(void);
