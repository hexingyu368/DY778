// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^DY778ShareMediaProgress)(NSUInteger completed, NSUInteger total, NSString *phase, double fraction);
typedef void (^DY778ShareMediaCompletion)(NSDictionary *summary);

@interface DY778ShareMediaSaver : NSObject
+ (instancetype)saveResult:(NSDictionary *)result
                  indexes:(nullable NSIndexSet *)indexes
                 progress:(nullable DY778ShareMediaProgress)progress
               completion:(DY778ShareMediaCompletion)completion;
- (void)cancel;
@end

NS_ASSUME_NONNULL_END
