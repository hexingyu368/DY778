// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
extern NSNotificationName const DY778LANativeMessageNotification;
NSString *DY778LANativeAPIOrigin(void);
NSString *DY778LANativeSecUserID(void);
BOOL DY778LANativeGet(NSString *path, NSDictionary *params, NSTimeInterval timeout, void (^reply)(id,NSError *), id *task);
void DY778LANativeCancel(id task);
void DY778LANativeObserve(BOOL start);
