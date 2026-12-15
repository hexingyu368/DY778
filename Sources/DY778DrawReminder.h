// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
FOUNDATION_EXPORT void DY778InstallDrawReminders(void);
FOUNDATION_EXPORT NSDictionary *DY778DrawReminderOwner(id owner);
FOUNDATION_EXPORT void DY778RememberDraw(NSString *kind, NSString *account, NSString *room, NSString *activity, NSString *prize, NSDictionary *owner, NSTimeInterval remaining);

FOUNDATION_EXPORT NSString *DY778NavigateToLiveRoom(NSDictionary *target);
FOUNDATION_EXPORT BOOL DY778LiveRoomRouteAvailable(NSDictionary *target);
