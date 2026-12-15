// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSDictionary *DY778SLParticipationPlan(id detail,
    NSString *roomID, NSString *activityID, NSTimeInterval now, NSTimeInterval serverTime);

FOUNDATION_EXPORT NSDictionary *DY778SLParticipationPlanWithWatchTime(id detail,
    NSString *roomID, NSString *activityID, NSTimeInterval now, NSTimeInterval serverTime,
    NSTimeInterval watchedSeconds);
