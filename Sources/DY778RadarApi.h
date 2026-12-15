// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778RadarNetwork.h"
#import "DY778RadarLookup.h"
NS_ASSUME_NONNULL_BEGIN
@interface DY778RadarApi : NSObject
+ (void)profile:(NSDictionary *)target owner:(NSString *)owner completion:(DY778RadarReply)completion;
+ (void)resolveHandle:(NSString *)handle owner:(NSString *)owner completion:(DY778RadarReply)completion;
+ (void)resolveInput:(NSString *)input mode:(DY778RadarLookupMode)mode owner:(NSString *)owner completion:(DY778RadarReply)completion;
+ (void)friendsForOwner:(NSString *)owner completion:(DY778RadarReply)completion;
+ (void)likes:(NSDictionary *)target cursor:(NSNumber *)cursor owner:(NSString *)owner completion:(DY778RadarReply)completion;
@end
NS_ASSUME_NONNULL_END
