// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT BOOL DY778SeatSupportsVersion(NSString *version, NSString *build);
FOUNDATION_EXPORT NSString *DY778SeatRoomID(id room);
FOUNDATION_EXPORT id DY778SeatResolveRoomModel(id source, NSString *roomID);
FOUNDATION_EXPORT NSString *DY778SeatOwnerID(id room);
FOUNDATION_EXPORT NSString *DY778SeatParticipantID(id participant);
FOUNDATION_EXPORT id DY778SeatProviderContainer(id seatProviderView);
FOUNDATION_EXPORT NSString *DY778SeatCandidateRoom(id participant, id viewingRoom, NSString *viewingRoomID);
FOUNDATION_EXPORT NSString *DY778SeatCandidateRoomReason(id participant, id viewingRoom, NSString *viewingRoomID, NSString **reason);

FOUNDATION_EXPORT BOOL DY778SeatRoomIsLive(id room, BOOL visibleOwner);
FOUNDATION_EXPORT BOOL DY778SeatRoomEnded(id room);
FOUNDATION_EXPORT NSString *DY778SeatOnlineText(id room);
FOUNDATION_EXPORT NSString *DY778SeatFormatCount(NSString *value, BOOL compact);

@interface DY778SeatAudienceReading : NSObject
@property(nonatomic, copy, readonly) NSString *uid;
@property(nonatomic, copy, readonly) NSString *roomID;
@property(nonatomic, strong, readonly) id request;
@property(nonatomic, readonly) BOOL verifiedLive;
- (instancetype)initWithUser:(NSString *)uid room:(NSString *)roomID;
- (void)observeRoom:(id)model visibleOwner:(BOOL)own at:(NSTimeInterval)now;
- (NSString *)textAt:(NSTimeInterval)now;
@property(nonatomic) NSTimeInterval refreshInterval;
- (BOOL)readyAt:(NSTimeInterval)now;
- (void)begin:(id)request at:(NSTimeInterval)now;
- (BOOL)finish:(id)request room:(id)room error:(id)error at:(NSTimeInterval)now;
@end
