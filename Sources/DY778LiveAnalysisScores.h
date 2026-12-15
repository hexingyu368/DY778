// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

NSString *DY778LAGroupedNumber(NSString *digits);
NSString *DY778LAPopularityDisplay(NSDictionary *reading);
NSDictionary *DY778LAPopularityReading(NSDictionary *rank);

NSArray<NSDictionary *> *DY778LAPKRankedSeats(NSArray *seats, NSArray<NSString *> *previousUIDs);

NSArray<NSDictionary *> *DY778LAPKStableTeams(NSArray *teams, NSArray<NSString *> *previousUIDs);

NSDictionary *DY778LAPKGap(NSArray *seats, NSArray *teamScores);

NSDictionary *DY778LAPKBarScores(NSString *battle, NSString *anchor, NSArray *seats, NSArray *teamScores);

NSArray *DY778LAPKTeamsIncludingSeats(NSArray *teams, NSArray *seats);
