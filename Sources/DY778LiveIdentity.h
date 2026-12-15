// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
FOUNDATION_EXPORT void DY778InstallLiveIdentityHooks(void);
FOUNDATION_EXPORT void DY778LiveIdentityRefresh(UIViewController *owner, NSString *roomID);
FOUNDATION_EXPORT void DY778LiveIdentityDeactivate(UIViewController *owner);
FOUNDATION_EXPORT void DY778LiveIdentityDeactivateTemporarily(UIViewController *owner);
FOUNDATION_EXPORT void DY778LiveIdentityPause(UIViewController *owner);
FOUNDATION_EXPORT BOOL DY778LiveIdentityBlocksAutomation(void);
FOUNDATION_EXPORT BOOL DY778LiveIdentityAutomaticActionsPaused(void);

FOUNDATION_EXPORT BOOL DY778LiveIdentityBlocksAutomationForRoom(NSString *roomID);

FOUNDATION_EXPORT BOOL DY778LiveIdentityGuestForRoom(NSString *roomID);
FOUNDATION_EXPORT BOOL DY778LiveIdentitySetNextRoomGuest(NSString *roomID, BOOL guest);

FOUNDATION_EXPORT id DY778LiveIdentityPrepareNextRoom(NSString *roomID, BOOL guest);
FOUNDATION_EXPORT void DY778LiveIdentityCancelNextRoom(NSString *roomID, id token);

FOUNDATION_EXPORT void DY778LiveIdentityAbandonNextRoom(NSString *roomID, id token);

FOUNDATION_EXPORT id DY778LiveIdentityRetainPlaybackRoom(NSString *roomID, BOOL guest);
FOUNDATION_EXPORT void DY778LiveIdentityReleasePlaybackRoom(id token);
FOUNDATION_EXPORT BOOL DY778LiveIdentityHasRoom(NSString *roomID);
FOUNDATION_EXPORT void DY778LiveIdentityForgetRoomID(NSString *roomID);
FOUNDATION_EXPORT void DY778LiveIdentityAssociateRoom(id object, NSString *roomID);
FOUNDATION_EXPORT BOOL DY778LiveIdentityGuestForObjects(id object, id context);

FOUNDATION_EXPORT void DY778LiveIdentityPerformForRoom(NSString *roomID, BOOL guest, dispatch_block_t action);
