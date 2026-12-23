// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSDictionary *DY778ShareParserMappedResult(id json, NSString *sourceURL);
FOUNDATION_EXPORT NSDictionary *DY778ShareParserApplyingPostMetadata(NSDictionary *result, id aweme);
FOUNDATION_EXPORT NSArray<NSString *> *DY778ShareParserAvatarURLs(NSDictionary *result, BOOL original);
FOUNDATION_EXPORT NSDictionary *DY778ShareParserAvatarProfileResult(NSDictionary *result, id response);

FOUNDATION_EXPORT NSArray<NSDictionary *> *DY778ShareParserMediaItems(NSDictionary *result);
FOUNDATION_EXPORT NSString *DY778ShareParserAlbumDescription(NSDictionary *result);

FOUNDATION_EXPORT NSString *DY778ShareParserDisplayCount(NSString *value, BOOL exact);

NSString *DY778ShareParserMusicFilename(NSDictionary *result);

FOUNDATION_EXPORT BOOL DY778ShareParserAllowsExternalParsing(id aweme);
FOUNDATION_EXPORT BOOL DY778ShareParserIsDailyWork(id aweme);
FOUNDATION_EXPORT NSDictionary *DY778ShareParserDailyMedia(id aweme);
FOUNDATION_EXPORT NSDictionary *DY778ShareParserLocalMedia(id aweme, NSString *sourceURL);
