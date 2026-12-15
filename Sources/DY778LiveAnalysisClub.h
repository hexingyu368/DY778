#import <Foundation/Foundation.h>

@interface DY778LAClubSession : NSObject
@property(nonatomic,copy) void (^changed)(NSDictionary *state);
- (instancetype)initWithRoom:(NSString *)room;
- (void)updateAnchors:(NSArray<NSDictionary *> *)anchors force:(BOOL)force;
- (void)stop;
@end
