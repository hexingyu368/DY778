// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
void DY778LivePointsBind(UIViewController *host,NSString *room);
void DY778LivePointsUnbind(UIViewController *host);
void DY778LivePointsRegisterPanel(UIViewController *source, UIViewController *panel);
void DY778LivePointsPauseOrUnbind(UIViewController *host);

NSString *DY778LivePointsStatus(void);
