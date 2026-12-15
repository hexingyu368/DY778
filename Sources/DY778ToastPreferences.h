// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
@class UIViewController;

FOUNDATION_EXPORT NSString *const DY778ToastEnabledKey;

FOUNDATION_EXPORT NSArray<NSDictionary *> *DY778ToastCategories(void);
FOUNDATION_EXPORT NSDictionary<NSString *, NSNumber *> *DY778ToastDefaultValues(void);
FOUNDATION_EXPORT NSString *DY778ToastCategoryForChannel(NSString *channel, NSString *message);
FOUNDATION_EXPORT NSString *DY778ToastPreferenceKeyForChannel(NSString *channel, NSString *message);

FOUNDATION_EXPORT BOOL DY778ToastAllowedByPreferences(NSDictionary *preferences, NSString *channel, NSString *message);
FOUNDATION_EXPORT BOOL DY778ToastEnabledForChannel(NSString *channel, NSString *message);
FOUNDATION_EXPORT UIViewController *DY778ToastSettingsController(void);

FOUNDATION_EXPORT void DY778RefreshToastVisibility(void);
