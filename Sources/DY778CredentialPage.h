// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

@interface DY778CredentialPage : UIViewController <WKNavigationDelegate, WKHTTPCookieStoreObserver>
@property(nonatomic,readonly,strong) WKWebView *web;
@property(nonatomic,copy) NSURL *startURL;
@property(nonatomic,copy) NSString *instructions, *resultTitle, *resultDetail, *savedMessage, *browserUserAgent;

- (void)readCandidate:(void (^)(NSDictionary *candidate, NSString *reason))reply;
- (BOOL)storeCandidate:(NSDictionary *)candidate;
- (void)startWebsite;
- (void)refreshWebsite;
@end
