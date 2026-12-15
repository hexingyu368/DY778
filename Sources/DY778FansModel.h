// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778FansRuntime.h"

typedef NS_ENUM(NSInteger, DY778FansInputMode) { DY778FansInputAutomatic, DY778FansInputHandle, DY778FansInputUID };
NSDictionary *DY778FansParseInput(NSString *input, DY778FansInputMode mode, NSError **error);
BOOL DY778FansShareURL(NSURL *url);
NSString *DY778FansImageURL(id object);
NSDictionary *DY778FansPerson(id object);
BOOL DY778FansSamePerson(NSDictionary *expected, NSDictionary *actual);
NSString *DY778FansPersonName(NSDictionary *person);
NSString *DY778FansDiamondRangeText(NSNumber *minimum, NSNumber *maximum);
BOOL DY778FansHandleMatches(id object, NSString *handle);
NSArray<NSDictionary *> *DY778FansSearchPeople(id response);

NSDictionary *DY778FansLibraryRow(NSDictionary *entry, NSString *state, NSString *reason);
NSDictionary *DY778FansRelationRow(id response, NSDictionary *target, NSDictionary *entry, BOOL authenticated);

@interface DY778FansResult : NSObject
@property(nonatomic, copy) NSDictionary *person;
@property(nonatomic, copy) NSDictionary *anchor;
@property(nonatomic, strong) NSNumber *level;
@property(nonatomic, strong) NSNumber *minimum;
@property(nonatomic, strong) NSNumber *maximum;
@property(nonatomic, copy) NSArray<NSDictionary *> *clubs;
@property(nonatomic, strong) NSDate *date;
@property(nonatomic, copy) NSString *notice;
@property(nonatomic, copy) NSString *source;
@property(nonatomic, copy) NSArray<NSDictionary *> *libraryRows;
@property(nonatomic) NSUInteger libraryTotal;
@property(nonatomic) NSUInteger libraryCompleted;
@property(nonatomic) NSUInteger libraryUnknown;
@property(nonatomic) BOOL libraryComplete;
+ (instancetype)fromUser:(id)user target:(NSDictionary *)target error:(NSError **)error;
+ (instancetype)fromUser:(id)user target:(NSDictionary *)target anchor:(NSDictionary *)anchor error:(NSError **)error;
+ (instancetype)fromProfileResponse:(id)response target:(NSDictionary *)target anchor:(NSDictionary *)anchor error:(NSError **)error;
- (void)mergeGradeFromResult:(DY778FansResult *)result;
- (NSString *)shareText;
@end
