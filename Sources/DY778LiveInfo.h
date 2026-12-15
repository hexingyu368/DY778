// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778Enhancements.h"
#import "DY778LiveInfoPolicy.h"
FOUNDATION_EXPORT NSString *DY778LiveRoomIdentifier(id room);
FOUNDATION_EXPORT double DY778LiveRoomStart(id room, NSString *roomID, NSUInteger depth);
FOUNDATION_EXPORT NSString *DY778LiveElapsedText(double start);
FOUNDATION_EXPORT NSString *DY778LiveElapsedDigits(double start);
FOUNDATION_EXPORT void DY778LiveClockActivateIfNeeded(UIViewController *host, NSString *roomID);
FOUNDATION_EXPORT NSString *DY778LiveClockDigits(UIViewController *host, NSString *roomID);
FOUNDATION_EXPORT void DY778InstallPreviewHooks(void);
FOUNDATION_EXPORT void DY778PrepareLiveCardIdentity(NSString *roomID);

typedef void (^DY778RoomInfoCompletion)(id room, id serverTime, id error);
@protocol DY778NativeRoomAPI <NSObject>
- (instancetype)initWithRoomID:(NSNumber *)roomID;
- (void)fetchRoomInfoWithRoomID:(NSNumber *)roomID completion:(DY778RoomInfoCompletion)completion;
@end
FOUNDATION_EXPORT BOOL DY778LiveRoomAPIAvailable(Class cls);
@interface DY778LiveCapsule : UIView
@property(nonatomic, strong) UILabel *label;
@property(nonatomic, strong) UIImageView *symbol;
@property(nonatomic) BOOL clock;

@property(nonatomic) BOOL compact;

@property(nonatomic) CGFloat appearanceScale;
- (void)setViewerCountString:(NSString *)text;
- (void)setElapsedString:(NSString *)text;
@end
