// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
#import "DY778RedEnvelopePolicy.h"
FOUNDATION_EXPORT id DY778REModelValue(id object, NSString *key);
FOUNDATION_EXPORT NSNumber *DY778REModelFlag(id object, NSString *key);
FOUNDATION_EXPORT NSString *DY778REModelID(id model);

FOUNDATION_EXPORT NSArray *DY778REListModels(id response);

FOUNDATION_EXPORT double DY778REListRemaining(id model, NSNumber *serverNowMilliseconds);

FOUNDATION_EXPORT NSDictionary *DY778REMergeModels(NSArray *models);
FOUNDATION_EXPORT DY778REProof DY778REModelProof(id model);
FOUNDATION_EXPORT NSString *DY778REModelConditionText(id model);

FOUNDATION_EXPORT NSDictionary *DY778REMergeRecord(NSDictionary *previous, NSDictionary *candidate, NSTimeInterval now);
FOUNDATION_EXPORT NSArray *DY778RERecentRecords(id records, NSTimeInterval now);

FOUNDATION_EXPORT NSDictionary *DY778REReadResult(id result);
