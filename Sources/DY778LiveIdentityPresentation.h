// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT void DY778LiveIdentityPresentationBind(id owner, NSString *roomID, id session, BOOL guest);
FOUNDATION_EXPORT void DY778LiveIdentityPresentationSuspend(id owner);
FOUNDATION_EXPORT void DY778LiveIdentityPresentationRefresh(id owner, NSString *roomID, id session, BOOL guest);
FOUNDATION_EXPORT void DY778InstallLiveIdentityPresentationHooks(void);
