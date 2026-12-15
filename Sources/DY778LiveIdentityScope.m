// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveIdentityScope.h"
static NSString * const DY778IdentityRequestContextKey = @"DY778.liveIdentity.requestContext";
static const NSTimeInterval DY778IdentityCardSelectionLifetime = 30.0;
@implementation DY778LiveIdentityScope
- (id)retainPlaybackRoomID:(NSString *)roomID guest:(BOOL)guest {
    if (!roomID.length) return nil;
    @synchronized (self) {
        id token=[NSObject new];
#if !__has_feature(objc_arc)
        [_playbackOverride release];
#endif
        _playbackOverride=@{@"room":[roomID copy], @"guest":@(guest), @"token":token};
#if !__has_feature(objc_arc)
        [_playbackOverride retain]; [token autorelease];
#endif
        return token;
    }
}
- (void)releasePlaybackToken:(id)token {
    @synchronized (self) {
        if (token && [_playbackOverride objectForKey:@"token"]==token) {
#if !__has_feature(objc_arc)
            [_playbackOverride release];
#endif
            _playbackOverride=nil;
        }
    }
}
- (NSMutableDictionary *)pendingOverrides {
    if (!_pendingOverrides) _pendingOverrides = [NSMutableDictionary dictionary];
    return _pendingOverrides;
}
- (NSMutableDictionary *)sessionOverrides {
    if (!_sessionOverrides) _sessionOverrides = [NSMutableDictionary dictionary];
    return _sessionOverrides;
}
- (id)pushRequestGuest:(BOOL)guest roomID:(NSString *)roomID {
    NSMutableDictionary *thread = NSThread.currentThread.threadDictionary;
    id previous = [thread objectForKey:DY778IdentityRequestContextKey];
#if !__has_feature(objc_arc)
    previous = [[previous retain] autorelease];
#endif
    [thread setObject:@{@"guest":@(guest), @"room":roomID ?: @""} forKey:DY778IdentityRequestContextKey];
    return previous;
}
- (void)restoreRequestContext:(id)context {
    NSMutableDictionary *thread = NSThread.currentThread.threadDictionary;
    if (context) [thread setObject:context forKey:DY778IdentityRequestContextKey];
    else [thread removeObjectForKey:DY778IdentityRequestContextKey];
}
- (NSString *)currentRoomID {
    NSString *request=[[NSThread.currentThread.threadDictionary objectForKey:DY778IdentityRequestContextKey] objectForKey:@"room"];
    if (request.length) return request;
    @synchronized (self) { return _roomID; }
}
- (BOOL)prepareRoomID:(NSString *)roomID defaultGuest:(BOOL)defaultGuest {
    if (!roomID.length) return [self guestForRoomID:nil defaultGuest:defaultGuest];
    @synchronized (self) {
        NSNumber *saved=[self.sessionOverrides objectForKey:roomID];
        if (!saved) {
            NSDictionary *pending=[self.pendingOverrides objectForKey:roomID];
            BOOL fresh=pending && NSDate.date.timeIntervalSince1970-[[pending objectForKey:@"time"] doubleValue]<=DY778IdentityCardSelectionLifetime;
            NSNumber *playback=[[_playbackOverride objectForKey:@"room"] isEqual:roomID] ? [_playbackOverride objectForKey:@"guest"] : nil;
            saved=fresh ? [pending objectForKey:@"guest"] : (playback ?: @(defaultGuest));
            [self.sessionOverrides setObject:saved forKey:roomID];
            id ticket=fresh ? [pending objectForKey:@"ticket"] : nil;
            if (ticket) {
                if (!_provisionalTickets) _provisionalTickets=[NSMutableDictionary dictionary];
                [_provisionalTickets setObject:ticket forKey:roomID];
            } else [_provisionalTickets removeObjectForKey:roomID];
        }
        [self.pendingOverrides removeObjectForKey:roomID];
        while (self.sessionOverrides.count>16) {
            NSString *remove=nil;
            for (NSString *key in self.sessionOverrides.allKeys)
                if (![key isEqualToString:_roomID] && ![key isEqualToString:roomID]) { remove=key; break; }
            if (!remove) break;
            [self.sessionOverrides removeObjectForKey:remove];
            [_sessionTokens removeObjectForKey:remove];
            [_provisionalTickets removeObjectForKey:remove];
        }
        return saved.boolValue;
    }
}
- (void)bindRoomID:(NSString *)roomID token:(id)token defaultGuest:(BOOL)defaultGuest {
    if (!roomID.length || !token) return;
    @synchronized (self) {
        if (_token == token && [_roomID isEqualToString:roomID] && _guestOverride) return;

        if (_roomID.length && ![_roomID isEqualToString:roomID]) {
            [self.sessionOverrides removeObjectForKey:_roomID];
            [_sessionTokens removeObjectForKey:_roomID];
            [_provisionalTickets removeObjectForKey:_roomID];
        }
        BOOL guest=[self prepareRoomID:roomID defaultGuest:defaultGuest];
        [self.pendingOverrides removeAllObjects];
        _roomID=[roomID copy]; _token=token; _guestOverride=@(guest);
        if (!_sessionTokens) _sessionTokens=[NSMutableDictionary dictionary];
        [_sessionTokens setObject:token forKey:roomID];

        [_provisionalTickets removeAllObjects];

        for (NSString *savedRoom in self.sessionOverrides.allKeys)
            if (![savedRoom isEqualToString:roomID]) {
                [self.sessionOverrides removeObjectForKey:savedRoom];
                [_sessionTokens removeObjectForKey:savedRoom];
            }
    }
}
- (BOOL)storeNextRoomGuest:(BOOL)guest roomID:(NSString *)roomID ticket:(id)ticket {
    if (!roomID.length) return NO;
    @synchronized (self) {
        if ([_roomID isEqualToString:roomID] && [self.sessionOverrides objectForKey:roomID]) return NO;

        [self.sessionOverrides removeObjectForKey:roomID];
        [_sessionTokens removeObjectForKey:roomID];
        [_provisionalTickets removeObjectForKey:roomID];
        NSNumber *time = @(NSDate.date.timeIntervalSince1970);
        NSDictionary *pending = ticket ? @{@"guest":@(guest), @"time":time, @"ticket":ticket} : @{@"guest":@(guest), @"time":time};
        [self.pendingOverrides setObject:pending forKey:roomID];
        while (self.pendingOverrides.count > 16) [self.pendingOverrides removeObjectForKey:self.pendingOverrides.allKeys.firstObject];
    }
    return YES;
}
- (BOOL)setNextRoomGuest:(BOOL)guest roomID:(NSString *)roomID {
    return [self storeNextRoomGuest:guest roomID:roomID ticket:nil];
}
- (id)prepareNextRoomGuest:(BOOL)guest roomID:(NSString *)roomID {
    id ticket = [NSObject new];
    BOOL prepared = [self storeNextRoomGuest:guest roomID:roomID ticket:ticket];
#if !__has_feature(objc_arc)
    [ticket autorelease];
#endif
    return prepared ? ticket : nil;
}
- (void)cancelNextRoomID:(NSString *)roomID token:(id)token {
    if (!roomID.length || !token) return;
    @synchronized (self) {

        NSDictionary *pending = [self.pendingOverrides objectForKey:roomID];
        if ([pending objectForKey:@"ticket"] == token) [self.pendingOverrides removeObjectForKey:roomID];
    }
}
- (void)abandonNextRoomID:(NSString *)roomID token:(id)token {
    if (!roomID.length || !token) return;
    @synchronized (self) {
        [self cancelNextRoomID:roomID token:token];

        if ([_provisionalTickets objectForKey:roomID] != token ||
            [_sessionTokens objectForKey:roomID] || [_roomID isEqualToString:roomID]) return;
        [self.sessionOverrides removeObjectForKey:roomID];
        [_provisionalTickets removeObjectForKey:roomID];
    }
}
- (BOOL)hasRoom:(NSString *)roomID {
    @synchronized (self) {
        NSDictionary *pending = roomID.length ? [self.pendingOverrides objectForKey:roomID] : nil;
        if (pending) return NSDate.date.timeIntervalSince1970 - [[pending objectForKey:@"time"] doubleValue] <= DY778IdentityCardSelectionLifetime;
        if (!roomID.length) return _token && _roomID.length && _guestOverride != nil;
        if ([_sessionOverrides objectForKey:roomID] || [[_playbackOverride objectForKey:@"room"] isEqual:roomID]) return YES;
        return _token && _roomID.length && [_roomID isEqualToString:roomID];
    }
}
- (BOOL)setGuest:(BOOL)guest token:(id)token {
    @synchronized (self) {
        if (!token || _token != token || !_roomID.length) return NO;
        _guestOverride = @(guest);
        [self.sessionOverrides setObject:_guestOverride forKey:_roomID];
        while (self.sessionOverrides.count > 16) {
            NSString *remove=self.sessionOverrides.allKeys.firstObject;
            [self.sessionOverrides removeObjectForKey:remove];
            [_provisionalTickets removeObjectForKey:remove];
        }
        return YES;
    }
}
- (void)clearRoomGuest:(NSString *)roomID token:(id)token {
    if (!roomID.length || !token) return;
    @synchronized (self) {

        if ([_sessionTokens objectForKey:roomID] != token) return;
        [self.sessionOverrides removeObjectForKey:roomID];
        [_sessionTokens removeObjectForKey:roomID];
        [_provisionalTickets removeObjectForKey:roomID];
        if ([_roomID isEqualToString:roomID]) {
            _guestOverride=nil; _token=nil; _roomID=nil;
        }
    }
}
- (void)forgetRoomID:(NSString *)roomID {
    if (!roomID.length) return;
    @synchronized (self) {
        [self.sessionOverrides removeObjectForKey:roomID];
        [_sessionTokens removeObjectForKey:roomID];
        [_provisionalTickets removeObjectForKey:roomID];
        [self.pendingOverrides removeObjectForKey:roomID];
        if ([_roomID isEqualToString:roomID]) {
            _guestOverride = nil;
            _token = nil;
            _roomID = nil;
        }
    }
}
- (void)clearToken:(id)token {
    @synchronized (self) {
        if (!token || _token != token) return;

        _token = nil;
    }
}
- (BOOL)guestForRoomID:(NSString *)roomID defaultGuest:(BOOL)defaultGuest {
    NSDictionary *context = [NSThread.currentThread.threadDictionary objectForKey:DY778IdentityRequestContextKey];
    NSString *requestRoom = [context objectForKey:@"room"];
    if (context && (!roomID.length || !requestRoom.length || [requestRoom isEqualToString:roomID]))
        return [[context objectForKey:@"guest"] boolValue];
    @synchronized (self) {
        NSNumber *session=roomID.length ? [self.sessionOverrides objectForKey:roomID] : nil;
        if (session) return session.boolValue;
        NSDictionary *pending = roomID.length ? [self.pendingOverrides objectForKey:roomID] : nil;
        if (pending) {
            if (NSDate.date.timeIntervalSince1970 - [[pending objectForKey:@"time"] doubleValue] <= DY778IdentityCardSelectionLifetime) return [[pending objectForKey:@"guest"] boolValue];
            [self.pendingOverrides removeObjectForKey:roomID];
        }
        if (roomID.length && [[_playbackOverride objectForKey:@"room"] isEqual:roomID])
            return [[_playbackOverride objectForKey:@"guest"] boolValue];
        if (!_guestOverride || (roomID.length && ![roomID isEqualToString:_roomID])) {
            NSNumber *saved = roomID.length ? [self.sessionOverrides objectForKey:roomID] : nil;
            return saved ? saved.boolValue : defaultGuest;
        }
        return _guestOverride.boolValue;
    }
}
@end
