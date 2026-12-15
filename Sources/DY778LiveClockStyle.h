// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveInfo.h"

FOUNDATION_EXPORT NSDictionary *DY778CurrentLiveClockStyle(void);
FOUNDATION_EXPORT NSDictionary *DY778NormalizeLiveClockStyle(id value);
FOUNDATION_EXPORT void DY778PresentLiveClockStyle(UIViewController *source);

@interface DY778LiveClockBadge : UIView
- (void)applyStyle:(NSDictionary *)style digits:(NSString *)digits;
@end