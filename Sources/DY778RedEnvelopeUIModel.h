// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
FOUNDATION_EXPORT NSString *DY778RELynxText(id ui);
#import "DY778RedEnvelopePolicy.h"

FOUNDATION_EXPORT NSSet<NSString *> *DY778REPayloadBoxIDs(id payload, NSString *roomID);

FOUNDATION_EXPORT NSSet<NSString *> *DY778REPageBoxIDs(id payload, NSString *roomID);

FOUNDATION_EXPORT NSSet<NSString *> *DY778RENodeBoxIDs(id payload, NSString *roomID);
FOUNDATION_EXPORT NSString *DY778REUIIdentifier(id value);
FOUNDATION_EXPORT DY778REProof DY778REModernModelProof(id model);

FOUNDATION_EXPORT NSString *DY778REPageConditionText(id payload, NSString *box, NSString *room);

FOUNDATION_EXPORT double DY778REPageCountdown(NSString *text, BOOL *untilClaim);
typedef NS_ENUM(NSInteger, DY778REPageState) {
    DY778REPageUnknown, DY778REPageWaiting, DY778REPageMissed, DY778REPageEmpty, DY778REPageWon,
    DY778REPageError
};
FOUNDATION_EXPORT DY778REPageState DY778REReadPageState(NSString *text);

FOUNDATION_EXPORT BOOL DY778REPageStateIsDecisive(DY778REPageState state, NSUInteger claimTargets, BOOL submitted);

FOUNDATION_EXPORT NSString *DY778REPageStatusText(DY778REPageState state);

FOUNDATION_EXPORT id DY778RELynxClaimReceiver(id hit, NSString *event, NSArray *listeners, NSArray *cardNodes);

FOUNDATION_EXPORT NSString *DY778REProgressText(NSUInteger grabbed, NSUInteger total, NSUInteger conditional);
FOUNDATION_EXPORT NSString *DY778RECostNotice(const DY778REEntry *entry, NSDictionary *receipt, BOOL *verified);

FOUNDATION_EXPORT NSString *DY778REManualClaimBox(id target, NSString *event, NSSet<NSString *> *knownIDs);

FOUNDATION_EXPORT BOOL DY778REConfirmParticipation(DY778REEntry *entry, DY778REPageState state, NSUInteger claimTargets, double now);
