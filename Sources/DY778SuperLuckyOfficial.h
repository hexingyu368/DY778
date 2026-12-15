// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT BOOL DY778SLOpenOfficialEntry(UIView *entry, UIViewController *host, NSString *room);

FOUNDATION_EXPORT BOOL DY778SLOPerformBoundTask(UIView *page, UIViewController *host, NSString *room, NSString *label);

typedef NS_ENUM(NSInteger, DY778SLRoomFollowResult) {
    DY778SLRoomFollowUnavailable = 0,
    DY778SLRoomFollowAlreadySatisfied = 1,
    DY778SLRoomFollowDispatched = 2,
};

FOUNDATION_EXPORT DY778SLRoomFollowResult DY778SLFollowCurrentRoomOwner(UIView *roomView, NSString *ownerID);
NS_ASSUME_NONNULL_END
