// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

typedef void (^DY778LABoardReply)(NSDictionary *value, NSError *error);
typedef void (^DY778LABoardRead)(NSString *route, NSDictionary *params, DY778LABoardReply reply);

@interface DY778LABoard : NSObject
- (instancetype)initWithRoom:(NSString *)room seed:(NSDictionary *)seed;
@property(nonatomic,readonly,copy) NSString *room, *status, *loadingSec;
@property(nonatomic,readonly) BOOL busy, rankLoading, awaitingIdentity, hotLoading;
@property(nonatomic,readonly,copy) NSDictionary *current;
@property(nonatomic,readonly) NSArray<NSDictionary *> *rows;
@property(nonatomic,readonly,strong) NSDate *rankTime;
@property(nonatomic,copy) void (^changed)(BOOL orderChanged);
- (void)updateSeed:(NSDictionary *)seed;
- (void)applyPK:(NSDictionary *)state room:(NSString *)room;
- (void)applyClub:(NSDictionary *)state;
- (void)refresh:(DY778LABoardRead)read;

- (void)refreshHot:(DY778LABoardRead)read;

- (void)expireHour;

- (void)cancelHot;
- (BOOL)joinRoom:(NSString *)sec reply:(void (^)(NSDictionary *row))reply;
- (void)cancel;
@end

NSString *DY778LAJumpIssue(NSDictionary *selected, NSDictionary *latest, NSDictionary *verified, NSString *hostRoom);
