// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
typedef void (^DY778LAReply)(NSDictionary *value,NSError *error);
@interface DY778LAClient : NSObject
- (instancetype)initForPublicAudience;
- (void)get:(NSString *)route params:(NSDictionary *)params completion:(DY778LAReply)reply;
- (void)cancel;
@end
@class DY778LAGiftLedger;
@interface DY778LAPush : NSObject
@property(nonatomic,copy) void (^changed)(void);
@property(nonatomic,readonly,copy) NSString *status;
@property(nonatomic,readonly,copy) NSString *battle;
@property(nonatomic,readonly,copy) NSArray *teams;
@property(nonatomic,readonly,copy) NSArray *seats, *teamScores;
@property(nonatomic,readonly) BOOL battleSettled;
@property(nonatomic,readonly,copy) NSDictionary *profiles;
@property(nonatomic,readonly) BOOL receiving;
@property(nonatomic,readonly) BOOL battleFinished;

@property(nonatomic,readonly,copy) NSNumber *pkActive;
@property(nonatomic,readonly,strong) NSDate *pkUpdated;
@property(nonatomic,readonly,copy) NSDictionary *audienceScores;
@property(nonatomic,readonly,strong) DY778LAGiftLedger *giftLedger;
- (void)connectAudienceRoom:(NSString *)room;
- (void)connectAudienceRoom:(NSString *)room anchor:(NSString *)anchor;
@property(nonatomic,readonly,strong) NSDate *updated;
@property(nonatomic,readonly) BOOL connecting;
- (void)connectRoom:(NSString *)room;

- (void)close;
@end

@interface DY778LAPKMonitor : NSObject
@property(nonatomic,copy) void (^changed)(NSString *room, NSDictionary *state);
- (void)updateRooms:(NSArray<NSString *> *)rooms;
- (void)refresh;
- (void)stop;
@end
