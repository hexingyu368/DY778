// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

@interface DY778LAOverlay : UIViewController
- (instancetype)initWithPage:(UIViewController *)page;
@property(nonatomic,copy) dispatch_block_t willClose, didClose;
- (BOOL)showFromController:(UIViewController *)source;
- (void)closeAnimated:(BOOL)animated;
- (void)closeAnimated:(BOOL)animated completion:(dispatch_block_t)completion;
@end

@interface DY778LAPage : UIViewController <UITableViewDataSource,UITableViewDelegate>
@property(nonatomic,readonly,strong) UITableView *table;
@property(nonatomic,readonly,strong) UILabel *heading,*subtitle;
@property(nonatomic,readonly,strong) UIStackView *actions;
- (UITableViewStyle)analysisTableStyle;
- (void)addCloseAction;
- (void)setSubtitleSpinning:(BOOL)spinning;
- (void)exitCard;
@end
UIButton *DY778LAPill(NSString *title,NSString *symbol,NSString *accessibility,id target,SEL action);
UIView *DY778LASection(NSString *title,NSString *symbol,NSString *badge);
UIView *DY778LATeamHeader(NSString *title, NSString *badge, NSArray *urls, NSString *uid);
UIView *DY778LACollapsibleTeamHeader(NSString *title, NSString *badge, NSArray *urls, NSString *uid, BOOL expanded, dispatch_block_t toggle);
void DY778LASetSectionBadge(UITableViewHeaderFooterView *view,NSString *badge);
NSString *DY778LATimeLabel(id timestamp);
void DY778LAStyleStatus(UILabel *label, NSInteger state);

@interface DY778LAAnchorCell : UITableViewCell
@property(nonatomic,copy) dispatch_block_t openPK, openRoom;
@property(nonatomic,readonly,copy) NSString *rowKey;
- (void)bind:(NSDictionary *)row current:(BOOL)current rankLoading:(BOOL)rankLoading roomLoading:(BOOL)roomLoading;
@end

@interface DY778LAContributorCell : UITableViewCell
- (void)setGrouped:(BOOL)grouped last:(BOOL)last;
- (void)bind:(NSDictionary *)row avatarURLs:(NSArray *)urls rank:(NSString *)rank pk:(BOOL)pk;
@end

@interface DY778LAJumpPrompt : UIView
- (instancetype)initWithAnchor:(NSDictionary *)anchor;
- (void)showIn:(UIView *)host;
- (void)setMessage:(NSString *)text canJump:(BOOL)enabled;
@property(nonatomic,copy) dispatch_block_t confirm,cancel;
@end

@interface DY778LAStateView : UIView
- (void)setTitle:(NSString *)title detail:(NSString *)detail loading:(BOOL)loading;
@end
@interface DY778LAStateCell : UITableViewCell
- (void)setGrouped:(BOOL)grouped last:(BOOL)last;
- (void)setTitle:(NSString *)title detail:(NSString *)detail loading:(BOOL)loading;
@end

@interface DY778LAPKScoreView : UIView
- (void)bindSeats:(NSArray *)seats teamScores:(NSArray *)teams anchor:(NSDictionary *)anchor profiles:(NSDictionary *)profiles finished:(BOOL)finished settled:(BOOL)settled;
@end
