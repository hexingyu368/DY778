// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

FOUNDATION_EXPORT void DY778InstallListClear(void);
FOUNDATION_EXPORT UIViewController *DY778ListClearSettingsController(void);
FOUNDATION_EXPORT void DY778ResetListClear(void);

FOUNDATION_EXPORT NSNotificationName const DY778ListClearChangedNotification;
FOUNDATION_EXPORT NSDictionary *DY778ListCollectionTaskState(void);
typedef NS_ENUM(NSUInteger, DY778ListCollectionScope) {
    DY778ListCollectionAll, DY778ListCollectionUnclassified, DY778ListCollectionFolders
};
FOUNDATION_EXPORT BOOL DY778ListStartCollectionClear(NSArray *folders, DY778ListCollectionScope scope, UIViewController *source);
FOUNDATION_EXPORT void DY778ListShowClearTask(UIViewController *source);
FOUNDATION_EXPORT void DY778ListStopCollectionClear(void);
