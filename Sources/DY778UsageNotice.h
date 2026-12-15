#import <UIKit/UIKit.h>

FOUNDATION_EXPORT BOOL DY778UsageNoticeAccepted(void);
FOUNDATION_EXPORT BOOL DY778PresentUsageNotice(UIViewController *source, void (^completion)(BOOL accepted));
