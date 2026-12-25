// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
FOUNDATION_EXPORT void DY778InstallSuperLuckyHooks(void);
FOUNDATION_EXPORT void DY778PresentSuperLucky(UIViewController *source);
FOUNDATION_EXPORT void DY778PresentSuperLuckyHistory(UIViewController *source);
FOUNDATION_EXPORT NSString *DY778SuperLuckyStatusSummary(void);
// 当前超级福袋筛选资料 @{title,anchor,remaining,total}，未发现/未开启回 nil。
FOUNDATION_EXPORT NSDictionary *DY778SuperLuckyFilterInfo(void);
