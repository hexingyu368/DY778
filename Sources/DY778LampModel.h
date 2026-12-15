// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSString *DY778LampInteger(id value);
FOUNDATION_EXPORT id DY778LampValue(id object, NSString *key);
FOUNDATION_EXPORT NSDictionary *DY778LampSnapshot(id response, NSString *anchor);
FOUNDATION_EXPORT NSDictionary *DY778LampTask(NSDictionary *snapshot, NSInteger type);
FOUNDATION_EXPORT BOOL DY778LampTaskDone(NSDictionary *snapshot, NSInteger type);
FOUNDATION_EXPORT NSDictionary *DY778LampGiftParameters(NSDictionary *snapshot, NSDictionary *task);
FOUNDATION_EXPORT NSNumber *DY778LampWalletBalance(id response, NSString *account);
FOUNDATION_EXPORT NSNumber *DY778LampReceiptBalance(id response, NSString *gift);
FOUNDATION_EXPORT NSNumber *DY778LampActualCost(NSNumber *before, NSNumber *receipt, NSNumber *after, long long quote, BOOL uncontended);
FOUNDATION_EXPORT NSString *DY778LampCostText(long long tenths);
