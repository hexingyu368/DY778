// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
@class UIViewController;

FOUNDATION_EXPORT void DY778InstallSeatAudience(void);
FOUNDATION_EXPORT void DY778SeatAudienceRefresh(UIViewController *owner, NSString *roomID);
FOUNDATION_EXPORT void DY778SeatAudienceStop(UIViewController *owner);
FOUNDATION_EXPORT void DY778SeatAudienceInvalidateLayout(void);
