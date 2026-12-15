// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
void DY778BackupExport(UIViewController *source);
void DY778BackupImport(UIViewController *source);
void DY778BackupClear(UIViewController *source);

BOOL DY778BackupHasPendingOperation(void);

BOOL DY778BackupApplyPending(void);
NSString *DY778BackupStatus(void);

NSString *DY778BackupTakeCompletion(void);
