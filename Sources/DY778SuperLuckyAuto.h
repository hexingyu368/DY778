// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveTaskTiming.h"
#import <Foundation/Foundation.h>

@interface DY778SLAuto : NSObject {
    NSMutableDictionary *_records;
    NSMutableArray *_order;
    NSString *_account, *_room, *_key, *_watchAccount, *_watchRoom;
    NSTimeInterval _watchSeconds, _watchAt;
    BOOL _watchRunning;
    DY778TaskTiming _timing;
    NSDictionary *_seed, *_pending;
    NSSet *_candidateKeys;
    BOOL _active;
    unsigned long long _serial;
    NSTimeInterval _now, _operationDelay, _nextWakeTime;
}
@property(nonatomic,readonly,copy) NSDictionary *snapshot;
@property(nonatomic) NSTimeInterval operationDelay;
@property(nonatomic) DY778TaskTiming timing;
- (NSTimeInterval)watchedAtTime:(NSTimeInterval)now;

@property(nonatomic,readonly) NSTimeInterval nextWakeTime;

- (void)observeViewingAccount:(NSString *)account room:(NSString *)room
                    watching:(BOOL)watching now:(NSTimeInterval)now;
- (void)synchronizeAccount:(NSString *)account room:(NSString *)room seed:(NSDictionary *)seed
                   active:(BOOL)active now:(NSTimeInterval)now;
- (NSDictionary *)seedFromCandidates:(NSArray *)seeds account:(NSString *)account room:(NSString *)room now:(NSTimeInterval)now;
- (NSDictionary *)nextCommandAtTime:(NSTimeInterval)now;
- (BOOL)acceptResponse:(NSDictionary *)response error:(NSError *)error
              command:(NSDictionary *)command now:(NSTimeInterval)now;
@end
