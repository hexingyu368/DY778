// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

@interface DY778LivePKBar : NSObject
- (instancetype)initWithHost:(UIViewController *)host room:(NSString *)room anchor:(NSString *)anchor;
- (void)updateAnchor:(NSString *)anchor;
- (void)refresh;
- (void)stop;
@end

FOUNDATION_EXPORT UIView *DY778SeatPKTrack(UIViewController *host, NSString *room);
FOUNDATION_EXPORT BOOL DY778SeatIsSplitTrack(UIView *view, UIView *root);
FOUNDATION_EXPORT NSDictionary *DY778LivePKBarDiagnosticSnapshot(NSString *room);
FOUNDATION_EXPORT NSDictionary *DY778LivePKRoomHint(UIViewController *host, NSString *room, NSDictionary *row);
