// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSString *DY778SparkProjectionLevel(id flame, id chatData);
FOUNDATION_EXPORT id DY778SparkProjectFlameModel(id flame, NSDictionary *options, NSString *level);
FOUNDATION_EXPORT id DY778SparkProjectChatModel(id chatData, id nativeFlame, NSDictionary *options, NSString *level);
FOUNDATION_EXPORT NSDictionary *DY778SparkProjectDetail(NSDictionary *data, NSDictionary *options);
FOUNDATION_EXPORT NSDictionary *DY778SparkMergeDetailEnvelope(NSDictionary *data, NSDictionary *server, NSDictionary *client);
