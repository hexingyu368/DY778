// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778Core.h"

void DY778InstallFansLevelBadge(void);
void DY778PresentFansLevelStyle(UIViewController *source);
void DY778FansRememberLevel(NSDictionary *person, NSNumber *level);
void DY778FansResetProfileLevel(id owner);
void DY778FansBindProfileLevel(id owner, NSDictionary *person);

@interface DY778FansLevelLabel : UILabel
- (void)configureLevel:(NSNumber *)level style:(NSDictionary *)style;
- (void)configureLoadingWithStyle:(NSDictionary *)style;
@end

NSDictionary *DY778FansLevelStyle(void);

void DY778FansReuseDisplayedLevel(NSDictionary *person);
