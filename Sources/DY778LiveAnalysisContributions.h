// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
@class DY778LAPush;

NSArray *DY778LAMergeContributionRows(NSArray *exact, NSDictionary *roomScores, NSArray *giftRows);

@interface DY778LAPKContributions : NSObject
@property(nonatomic,copy) void (^changed)(void);
- (instancetype)initWithPrimary:(DY778LAPush *)primary;
- (NSArray *)teamsForAnchor:(NSDictionary *)anchor profiles:(NSDictionary *)profiles;
- (NSDictionary *)giftDetailsForAnchor:(NSString *)anchor user:(NSDictionary *)user;
- (void)retry;
- (void)stop;
@end
