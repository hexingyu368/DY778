// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
FOUNDATION_EXPORT NSDictionary *DY778LampNativeContext(UIViewController *owner,NSString *room);
FOUNDATION_EXPORT NSDictionary *DY778LampNativePrepare(NSDictionary *context,NSDictionary *snapshot,NSDictionary *task);

FOUNDATION_EXPORT BOOL DY778LampNativeSend(NSDictionary *context,NSDictionary *prepared,void (^completion)(BOOL,id,NSError *));
FOUNDATION_EXPORT BOOL DY778LampNativeWallet(void (^completion)(id,NSError *));
FOUNDATION_EXPORT void DY778LampNativeRefreshWallet(void);
FOUNDATION_EXPORT BOOL DY778LampNativeObserve(void);
FOUNDATION_EXPORT BOOL DY778LampNativeFollowed(NSDictionary *context);
FOUNDATION_EXPORT unsigned long DY778LampNativeMutation(void);
FOUNDATION_EXPORT BOOL DY778LampNativeBusy(void);
FOUNDATION_EXPORT NSDictionary *DY778LampNativeCheck(NSDictionary *context,NSDictionary *snapshot,NSDictionary *task);
FOUNDATION_EXPORT NSString *DY778LampNativeIssueText(NSString *reason);
FOUNDATION_EXPORT NSString *DY778LampNativeLastIssue(void);
FOUNDATION_EXPORT NSDictionary *DY778LampNativeLastPreparation(void);
