// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

@interface DY778LAPKDisclosure : NSObject
- (void)updateScope:(NSString *)scope teams:(NSArray<NSDictionary *> *)teams;
- (BOOL)isExpanded:(NSString *)key;
- (BOOL)toggle:(NSString *)key;
- (NSUInteger)rowCount:(NSDictionary *)team;
@end
