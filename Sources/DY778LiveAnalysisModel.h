// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
NSString *DY778LAText(id value);
NSString *DY778LAInteger(id value);

NSString *DY778LASignedInteger(id value);
NSString *DY778LAIdentifier(id value);
NSDictionary *DY778LAObject(id value);
NSArray *DY778LAArray(id value);
NSDictionary *DY778LAUser(id value);
NSArray *DY778LARanks(id response);

NSDictionary *DY778LARoom(id response);

NSDictionary *DY778LAClubInfo(id response, NSString *room, NSString *anchor);
NSArray *DY778LAContributors(id response);

NSDictionary *DY778LAAudienceBinding(NSArray *rowDictionaries);
NSString *DY778LAAudienceItemUID(id itemKey, NSDictionary *authorizedIndex, BOOL allowLabeledUID);
BOOL DY778LAAudienceResponseMatches(NSDictionary *response, NSString *room);
NSDictionary *DY778LAAudienceScoreIndex(id response);
NSDictionary *DY778LARoomContributionFrame(NSData *payload, NSString *room, uint64_t *lastClock);
NSDictionary *DY778LARoomContributionFrameForSchema(NSData *payload, NSString *room, uint64_t *lastClock, BOOL appSchema);
NSDictionary *DY778LARankFrameEvidence(NSData *payload);
NSArray *DY778LAAudienceDisplayRows(NSArray *snapshot, NSDictionary *pushRows);
NSDictionary<NSNumber *,NSArray *> *DY778LAProto(NSData *data);
NSData *DY778LAProtoBytes(NSDictionary *map, NSUInteger field);
NSString *DY778LAProtoText(NSDictionary *map, NSUInteger field);
NSString *DY778LAProtoInteger(NSDictionary *map, NSUInteger field);
NSString *DY778LAProtoSignedInteger(NSDictionary *map, NSUInteger field);
NSData *DY778LAFrame(NSString *type, NSNumber *logID, NSData *payload);
NSData *DY778LAInflate(NSData *data);
NSArray *DY778LAImageURLs(NSData *image);
NSDictionary *DY778LAProtoUser(NSData *user);
NSArray *DY778LATeams(NSData *payload);
NSString *DY778LADecimalSum(NSArray<NSString *> *values);
