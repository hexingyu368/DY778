// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

@interface DY778CommentSortOrder : NSObject
@property(nonatomic,copy) NSArray<NSString *> *baseline;
- (NSArray<NSDictionary *> *)arrange:(NSArray<NSDictionary *> *)entries mode:(NSString *)mode reset:(BOOL)reset;
@end
FOUNDATION_EXPORT BOOL DY778CommentSortModeValid(NSString *mode);
