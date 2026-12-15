// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
void DY778LiveAnalysisRefresh(UIViewController *host, NSString *roomID);
void DY778LiveAnalysisDeactivate(UIViewController *host);
void DY778LiveAnalysisClearCredentials(void);

NSString *DY778LiveAnalysisClosingRoom(UIViewController *owner, id room);
void DY778LiveAnalysisDidCloseRoom(UIViewController *owner, NSString *roomID);
