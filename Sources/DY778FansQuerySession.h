// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
@class DY778FansResult;
FOUNDATION_EXPORT NSNotificationName const DY778FansQuerySessionChanged;
NSString *DY778FansBeijingTime(NSDate *date);
@interface DY778FansQuerySession : NSObject
@property(nonatomic,copy) NSString *identifier,*account,*status;
@property(nonatomic,copy) NSDictionary *person,*anchor;
@property(nonatomic,copy) NSArray<NSDictionary *> *entries;
@property(nonatomic,strong) DY778FansResult *result;
@property(nonatomic,strong) NSDate *startedAt,*updatedAt;
@property(nonatomic) BOOL busy,complete;
+ (instancetype)sessionForPerson:(NSDictionary *)person anchor:(NSDictionary *)anchor;
+ (instancetype)newSessionForPerson:(NSDictionary *)person anchor:(NSDictionary *)anchor;
+ (NSArray<NSDictionary *> *)historyForPerson:(NSDictionary *)person;
+ (instancetype)sessionWithRecord:(NSDictionary *)record;
- (void)resume;
- (void)pause;
- (NSDictionary *)record;
@end
