// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

@interface DY778LiveRoomPlayerProbe : NSObject
@property(nonatomic,readonly,copy) NSString *roomID,*streamData;
@property(nonatomic,readonly) BOOL stopped;
@property(nonatomic,readonly,strong) NSNumber *rendered;
+ (instancetype)captureFromOwner:(id)owner room:(NSString *)room;
+ (instancetype)captureForRetirementFromOwner:(id)owner room:(NSString *)room;
- (BOOL)matchesOwner:(id)owner room:(NSString *)room;
@end
