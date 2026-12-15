// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
@interface DY778FansRowCell : UITableViewCell
@property(nonatomic,copy,readonly) NSString *representedID;
- (void)configureEntry:(NSDictionary *)entry detail:(NSString *)detail;
- (void)configureCheckinRow:(NSDictionary *)row account:(NSString *)account selected:(BOOL)selected;
- (void)configureRelation:(NSDictionary *)row;
@end
