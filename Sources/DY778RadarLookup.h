// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778RadarModel.h"
NS_ASSUME_NONNULL_BEGIN
typedef NS_ENUM(NSInteger, DY778RadarLookupMode) {
    DY778RadarLookupHandle = 0,
    DY778RadarLookupUID = 1,
    DY778RadarLookupProfileLink = 2
};
BOOL DY778RadarLookupUIDValid(id _Nullable value);
BOOL DY778RadarLookupSecUIDValid(id _Nullable value);
BOOL DY778RadarLookupURLAllowed(NSURL * _Nullable url);
extern NSString *const DY778RadarLookupCachalotPath;
NSInteger DY778RadarLookupBlockingErrorCode(NSError * _Nullable error);
BOOL DY778RadarLookupNativeFailureRecoverable(NSError *error);
NSDictionary *DY778RadarLookupCachalotParameters(NSString *handle, NSNumber *cursor, NSString * _Nullable searchID);
NSDictionary *DY778RadarLookupPagination(id _Nullable value);
BOOL DY778RadarLookupHandleMatches(NSDictionary * _Nullable profile, NSString *handle);

NSDictionary * _Nullable DY778RadarLookupParse(NSString *input, DY778RadarLookupMode mode, NSError * _Nullable * _Nullable error);

NSDictionary * _Nullable DY778RadarLookupURLTarget(NSURL * _Nullable url, NSError * _Nullable * _Nullable error);
NSDictionary * _Nullable DY778RadarLookupSearchPage(id _Nullable value, NSString *handle, NSError * _Nullable * _Nullable error);
NSDictionary * _Nullable DY778RadarLookupVerify(id _Nullable value, NSDictionary *target, NSString * _Nullable handle, NSError * _Nullable * _Nullable error);
NS_ASSUME_NONNULL_END
