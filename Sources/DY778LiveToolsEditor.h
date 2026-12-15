// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

@interface DY778LiveToolsEditorController : UIViewController
@property(nonatomic, copy) NSString *initialText;
@property(nonatomic) NSTimeInterval initialInterval;
@property(nonatomic) BOOL scheduleActive;
@property(nonatomic, copy) void (^startAction)(NSString *, NSTimeInterval);
@property(nonatomic, copy) dispatch_block_t stopAction;
@end
