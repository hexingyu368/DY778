// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

typedef void (^DY778SeatPKVisitor)(UIView *seat, UIView *gift, UIView *name, id participant,
                                   CGRect seatBounds, NSArray<UIView *> *avoidViews);

FOUNDATION_EXPORT void DY778SeatPKInstall(void);
FOUNDATION_EXPORT void DY778SeatPKEnumerate(UIViewController *owner, NSString *viewingRoomID, DY778SeatPKVisitor emit);
