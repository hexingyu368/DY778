#import <Foundation/Foundation.h>

@interface DY778LAPKDisclosure : NSObject
- (void)updateScope:(NSString *)scope teams:(NSArray<NSDictionary *> *)teams;
- (BOOL)isExpanded:(NSString *)key;
- (BOOL)toggle:(NSString *)key;
- (NSUInteger)rowCount:(NSDictionary *)team;
@end
