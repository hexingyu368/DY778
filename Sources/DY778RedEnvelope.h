// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT void DY778InstallRedEnvelopeHooks(void);
FOUNDATION_EXPORT void DY778RefreshRedEnvelopes(void);
FOUNDATION_EXPORT void DY778StopRedEnvelopes(void);
FOUNDATION_EXPORT NSString *DY778RedEnvelopeStatusSummary(void);
FOUNDATION_EXPORT void DY778PresentRedEnvelopeHistory(UIViewController *source);
NS_ASSUME_NONNULL_END
