// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
typedef void (^DY778SLNativeResponse)(NSDictionary * _Nullable response, NSError * _Nullable error);
typedef void (^DY778SLNativeActionResponse)(BOOL success, NSError * _Nullable error);

FOUNDATION_EXPORT NSString * _Nullable DY778SLNativeRoomTitle(UIViewController * _Nullable host);
FOUNDATION_EXPORT BOOL DY778SLNativeOfficialPageURL(id value);
FOUNDATION_EXPORT NSDictionary * _Nullable DY778SLNativeTaskContext(UIViewController *host, NSString *roomID, NSString *accountID);
FOUNDATION_EXPORT BOOL DY778SLNativeEntryHasActivity(UIView *entry, NSString *roomID);
FOUNDATION_EXPORT id _Nullable DY778SLNativeGroupFragment(UIViewController *host, NSString *roomID);
FOUNDATION_EXPORT NSArray<NSDictionary *> *DY778SLNativeSeeds(UIViewController *host, UIView * _Nullable entry, NSString *roomID);
FOUNDATION_EXPORT BOOL DY778SLNativeRequest(UIViewController *host, NSString *roomID, NSDictionary *seed,
    NSString *operation, NSDictionary * _Nullable body, DY778SLNativeResponse completion);
FOUNDATION_EXPORT BOOL DY778SLNativeWatchHandoff(UIViewController *host, NSString *roomID, NSDictionary *seed, NSDictionary *body, DY778SLNativeResponse completion);
FOUNDATION_EXPORT BOOL DY778SLNativeComment(UIViewController *host, NSString *roomID, NSString *text,
    DY778SLNativeActionResponse completion);
FOUNDATION_EXPORT NSDictionary *DY778SLNativeReminderOwner(UIViewController *host, NSString *room);
NS_ASSUME_NONNULL_END
