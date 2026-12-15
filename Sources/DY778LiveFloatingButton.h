// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778Core.h"
#import "DY778LiveOverlays.h"

@interface DY778LiveFloatingButton : UIControl
@property(nonatomic,copy) NSString *positionKey;
@property(nonatomic) CGPoint defaultPosition;

@property(nonatomic) DY778LiveOverlayRole overlayRole;
@property(nonatomic,strong,readonly) UIImageView *symbol;
@property(nonatomic,strong,readonly) UILabel *detail;
@property(nonatomic) BOOL busy;
- (void)fitInParent;
@end
