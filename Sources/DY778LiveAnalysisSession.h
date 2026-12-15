// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
FOUNDATION_EXPORT NSNotificationName const DY778LAWillInvalidateCredentialsNotification;
extern NSString *const DY778LAUA;
NSUInteger DY778LACredentialRevision(void);
BOOL DY778LAAccountReady(void);
BOOL DY778LAPublicAudienceReady(void);
void DY778LAAccountTransition(BOOL switching);
void DY778LARetryVisitorOnNextRequest(void);
void DY778LAPrepareSession(void (^ready)(void));
NSString *DY778LAVisitorID(void);

BOOL DY778LAConfigureSession(NSURLSessionConfiguration *config, NSURL *destination, BOOL *hasLogin);
void DY778LAAcceptSiteCookies(NSHTTPURLResponse *response, NSString *owner);
NSString *DY778LACredentialSummary(BOOL authenticated);
void DY778LAAcquireCredential(UIViewController *source, BOOL authenticated);
void DY778LAClearCredential(BOOL authenticated);
