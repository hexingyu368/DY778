// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
FOUNDATION_EXPORT NSNotificationName const DY778FansCheckinChanged;
void DY778StartFansCheckin(void);
NSDictionary *DY778FansCheckinSnapshot(void);
BOOL DY778FansCheckinRemoveMember(NSString *account,NSUInteger generation,NSString *uid);
BOOL DY778FansCheckinSave(NSString *account,NSUInteger generation,NSArray *selected,NSInteger minutes,BOOL enabled);

void DY778PresentFansCheckin(UIViewController *source);
NSString *DY778FansCheckinGuide(void);
NSArray<NSArray<NSString *> *> *DY778FansCheckinStages(void);

void DY778FansCheckinObserveContext(id schema);

void DY778FansRosterInstall(void);
void DY778FansCheckinLearnRoster(NSString *account,NSUInteger generation,id url,id body);

void DY778FansCheckinRefreshRoster(NSString *account,NSUInteger generation,void (^completion)(BOOL complete,NSString *message));
void DY778FansCheckinCatchUp(NSString *account, NSUInteger generation);
