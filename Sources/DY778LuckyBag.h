// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
FOUNDATION_EXPORT BOOL DY778LuckyDismissLynxMiss(UIView *panel,NSString *room,unsigned mask);
FOUNDATION_EXPORT void DY778InstallLuckyBagHooks(void);
FOUNDATION_EXPORT void DY778LuckyPreferencesChanged(void);
FOUNDATION_EXPORT NSString *DY778LuckyStatusSummary(void);
// 当前普通福袋筛选资料 @{title,anchor,remaining,total}，未发现/未开启回 nil。
FOUNDATION_EXPORT NSDictionary *DY778LuckyFilterInfo(void);
FOUNDATION_EXPORT void DY778PresentLuckyPanel(UIViewController *source);
FOUNDATION_EXPORT void DY778PresentLuckyHistory(UIViewController *source);
