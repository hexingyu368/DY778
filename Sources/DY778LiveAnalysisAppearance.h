// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778Core.h"
#import "DY778LiveAnalysisAppearancePolicy.h"
FOUNDATION_EXPORT NSString *const DY778LAPanelPreferenceKey;
FOUNDATION_EXPORT DY778LAPanelStyle DY778LAPanelReadStyle(id value);
FOUNDATION_EXPORT NSDictionary *DY778LAPanelStoreStyle(DY778LAPanelStyle style);
FOUNDATION_EXPORT CGFloat DY778LAPanelContentScale(UIView *view);
FOUNDATION_EXPORT UIViewController *DY778LiveAnalysisAppearanceController(void);

@interface DY778LAPanelCanvas : UIView
- (instancetype)initWithContent:(UIView *)content;
@property(nonatomic) DY778LAPanelStyle style;
@property(nonatomic) CGPoint normalizedPosition;
@property(nonatomic,copy) dispatch_block_t outsideAction;
@property(nonatomic,copy) void (^positionChanged)(CGPoint position);
@end
