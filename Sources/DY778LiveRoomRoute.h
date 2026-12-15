// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
@class UIViewController;

@interface DY778LiveRoomRoute : NSObject
@property(nonatomic,readonly) BOOL arrived,finished,sourceAvailable,sourceExited;
@property(nonatomic,readonly) NSError *error;
+ (BOOL)canStartFrom:(UIViewController *)source;
+ (NSString *)startIssueFrom:(UIViewController *)source;
+ (instancetype)startFrom:(UIViewController *)source target:(NSDictionary *)target;
- (void)cancel;
@end

FOUNDATION_EXPORT BOOL DY778LiveRoomRouteCanLeaveCurrentRoom(UIViewController *owner);
FOUNDATION_EXPORT BOOL DY778LiveRoomRouteCloseCurrentRoom(UIViewController *owner);

FOUNDATION_EXPORT BOOL DY778LiveRoomRouteDismissCancelledEntry(UIViewController *owner,id aisle);
FOUNDATION_EXPORT BOOL DY778LiveRoomRouteHandleClose(UIViewController *owner);
FOUNDATION_EXPORT void DY778LiveRoomRouteOwnerWillDisappear(UIViewController *owner);
FOUNDATION_EXPORT void DY778LiveRoomRouteOwnerDidDisappear(UIViewController *owner);

FOUNDATION_EXPORT void DY778LiveRoomRouteOwnerDidAppear(UIViewController *owner);
