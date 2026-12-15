// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
#import "DY778SuperLuckyRecords.h"
FOUNDATION_EXPORT DY778SLRecords *DY778SLRecordStore(void);
@interface DY778SLPanel : UIViewController
@property(nonatomic,copy) NSDictionary *(^snapshotProvider)(void);
@property(nonatomic,copy) dispatch_block_t dismissed;
- (void)refresh;
@end
