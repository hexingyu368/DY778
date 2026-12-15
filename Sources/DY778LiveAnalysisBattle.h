// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

NSArray *DY778LAPKSections(NSArray *teams, NSDictionary *anchor, NSDictionary *profiles);
BOOL DY778LAPKContributionPending(id score, BOOL receiving, NSTimeInterval deadline, NSTimeInterval now);
@interface DY778LABattle : NSObject
@property(nonatomic,readonly,copy) NSString *battle, *status;
@property(nonatomic,readonly,copy) NSArray *teams;
@property(nonatomic,readonly) BOOL finished, settled;

@property(nonatomic,readonly,copy) NSArray *seats, *teamScores;

- (NSDictionary *)contributionIndexForAnchor:(NSString *)anchor;
@property(nonatomic,readonly,strong) NSDate *updated;
@property(nonatomic,readonly,copy) NSDictionary *profiles;
- (BOOL)consume:(NSString *)method payload:(NSData *)payload room:(NSString *)room;
@end
