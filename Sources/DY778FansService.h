// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778FansModel.h"
#import "DY778FansLibrary.h"

typedef void (^DY778FansReply)(id value, NSError *error);
NSNumber *DY778FansCachedLevel(NSDictionary *person);
NSDictionary *DY778FansCachedGrade(NSDictionary *person);
void DY778FansCacheLevel(NSDictionary *person, NSNumber *level);
void DY778StartFansLibraryWarmup(void);
@interface DY778FansService : NSObject
@property(nonatomic) BOOL backgroundWork;
@property(nonatomic, copy) void (^progress)(NSString *text);
@property(nonatomic, copy) void (^partialResult)(DY778FansResult *result);
- (void)queryInput:(NSString *)input mode:(DY778FansInputMode)mode target:(NSDictionary *)target anchor:(NSDictionary *)anchor completion:(void (^)(DY778FansResult *, NSError *))completion;
- (void)resolveInput:(NSString *)input mode:(DY778FansInputMode)mode completion:(DY778FansReply)completion;
- (void)resolveProfileInput:(NSString *)input enabled:(BOOL (^)(void))enabled completion:(DY778FansReply)completion;
- (void)refreshPerson:(NSDictionary *)person completion:(DY778FansReply)completion;
- (void)queryProfileLevel:(NSDictionary *)person completion:(void (^)(NSNumber *level))completion;
- (void)resolveLibraryEntry:(NSDictionary *)entry enabled:(BOOL (^)(void))enabled completion:(DY778FansReply)completion;
- (void)queryLibraryForTarget:(NSDictionary *)target entries:(NSArray<NSDictionary *> *)entries completion:(void (^)(DY778FansResult *, NSError *))completion;
- (void)resumeLibraryForTarget:(NSDictionary *)target entries:(NSArray<NSDictionary *> *)entries result:(DY778FansResult *)previous completion:(void (^)(DY778FansResult *, NSError *))completion;
- (void)cancel;
@end
