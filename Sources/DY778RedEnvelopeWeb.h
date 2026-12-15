// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

NS_ASSUME_NONNULL_BEGIN
@interface DY778REWebPage : NSObject
@property(nonatomic, weak, readonly, nullable) WKWebView *webView;
@property(nonatomic, copy, readonly) NSString *box, *room, *text, *conditionText;
@property(nonatomic, copy, readonly) NSString *fingerprint, *documentToken, *reason, *errorText;
@property(nonatomic, copy, readonly) NSArray<NSString *> *texts;
@property(nonatomic, readonly) BOOL identified, complete, blocked;
@property(nonatomic, readonly) NSUInteger targets;
@end

FOUNDATION_EXPORT WKWebView * _Nullable DY778REFindWebView(UIView * _Nullable root);

FOUNDATION_EXPORT void DY778REReadWebPage(WKWebView * _Nullable webView,
    NSString *box, NSString *room, void (^completion)(DY778REWebPage *page));

FOUNDATION_EXPORT void DY778REClaimWebPage(DY778REWebPage *page, void (^completion)(BOOL delivered));

FOUNDATION_EXPORT void DY778REConfirmTicket(DY778REWebPage *page, void (^completion)(BOOL delivered));

FOUNDATION_EXPORT void DY778RECancelWebPage(DY778REWebPage *page);
NS_ASSUME_NONNULL_END
