// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSNotificationName const DY778AccountScopeChangedNotification;

FOUNDATION_EXPORT NSString *DY778AccountScopeCurrentID(void);

FOUNDATION_EXPORT NSString *DY778AccountScopeKnownID(void);

FOUNDATION_EXPORT NSString *DY778AccountScopeCaptureKnownID(NSUInteger *generation);
FOUNDATION_EXPORT NSUInteger DY778AccountScopeGeneration(void);
FOUNDATION_EXPORT BOOL DY778AccountScopeMatches(NSString *account, NSUInteger generation);
FOUNDATION_EXPORT void DY778InstallAccountScope(void);
