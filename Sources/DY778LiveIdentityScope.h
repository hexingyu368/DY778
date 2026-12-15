// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

@interface DY778LiveIdentityScope : NSObject {
    NSDictionary *_playbackOverride;
    NSString *_roomID;
    id _token;
    NSNumber *_guestOverride;
    NSMutableDictionary<NSString *, NSDictionary *> *_pendingOverrides;
    NSMutableDictionary<NSString *, NSNumber *> *_sessionOverrides;
    NSMutableDictionary<NSString *, id> *_sessionTokens;
    NSMutableDictionary<NSString *, id> *_provisionalTickets;
}

- (id)pushRequestGuest:(BOOL)guest roomID:(NSString *)roomID;
- (void)restoreRequestContext:(id)context;

- (id)retainPlaybackRoomID:(NSString *)roomID guest:(BOOL)guest;
- (void)releasePlaybackToken:(id)token;
- (void)bindRoomID:(NSString *)roomID token:(id)token defaultGuest:(BOOL)defaultGuest;
- (BOOL)prepareRoomID:(NSString *)roomID defaultGuest:(BOOL)defaultGuest;
- (NSString *)currentRoomID;
- (BOOL)hasRoom:(NSString *)roomID;
- (BOOL)setGuest:(BOOL)guest token:(id)token;
- (BOOL)setNextRoomGuest:(BOOL)guest roomID:(NSString *)roomID;

- (id)prepareNextRoomGuest:(BOOL)guest roomID:(NSString *)roomID;
- (void)cancelNextRoomID:(NSString *)roomID token:(id)token;

- (void)abandonNextRoomID:(NSString *)roomID token:(id)token;
- (void)clearToken:(id)token;
- (void)clearRoomGuest:(NSString *)roomID token:(id)token;
- (void)forgetRoomID:(NSString *)roomID;
- (BOOL)guestForRoomID:(NSString *)roomID defaultGuest:(BOOL)defaultGuest;
@end
