// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
@class UIViewController, DY778LiveRoomRoute;

FOUNDATION_EXPORT BOOL DY778LiveToolsStealthActive(void);
FOUNDATION_EXPORT BOOL DY778LiveToolsGuardAuthenticatedAction(NSString *action);

FOUNDATION_EXPORT BOOL DY778LiveToolsHasOpenRoom(void);
FOUNDATION_EXPORT BOOL DY778LiveToolsIsRoomVisible(NSString *roomID);
FOUNDATION_EXPORT BOOL DY778LiveToolsOwnerIsCurrent(UIViewController *owner, NSString *roomID);

FOUNDATION_EXPORT void DY778LiveToolsIdentityDidEnter(UIViewController *owner, BOOL guest);

FOUNDATION_EXPORT BOOL DY778LiveToolsCanCloseRoom(UIViewController *owner);
FOUNDATION_EXPORT BOOL DY778LiveToolsCanJumpToRoom(UIViewController *owner);
FOUNDATION_EXPORT DY778LiveRoomRoute *DY778LiveToolsJumpToRoom(UIViewController *owner, NSDictionary *target);
