// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778Core.h"

FOUNDATION_EXPORT BOOL DY778ListMethod(id object, NSString *name, const char *result, const char *arguments);
FOUNDATION_EXPORT id DY778ListCurrentUser(void);
FOUNDATION_EXPORT NSNumber *DY778ListMore(id controller);
FOUNDATION_EXPORT NSString *DY778ListID(id value);
FOUNDATION_EXPORT BOOL DY778ListVerificationVisible(void);
FOUNDATION_EXPORT BOOL DY778ListAcquire(id owner);
FOUNDATION_EXPORT void DY778ListRelease(id owner);
FOUNDATION_EXPORT void DY778InstallListNative(void);

@interface DY778ListNativeRequest : NSObject
@property(nonatomic, readonly) BOOL submitted;
+ (instancetype)account:(NSString *)account target:(NSString *)target model:(Class)model invoke:(dispatch_block_t)invoke completion:(void (^)(id, NSError *))completion;
- (void)cancel;
@end
