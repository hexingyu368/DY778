// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778SeatAudienceModel.h"
#import "DY778LivePreviewModel.h"
#import "DY778LiveRoomContext.h"
#include <string.h>

BOOL DY778SeatSupportsVersion(NSString *version, NSString *build) {
    return ([version isEqual:@"39.9.0"] && [build isEqual:@"399017"]) || [version isEqual:@"41.4.0"];
}

static NSString *SeatID(id value) {
    if ([value isKindOfClass:NSNumber.class] && strchr("fd", [value objCType][0])) return nil;
    NSNumber *number = DY778PreviewOnlineCount(value);
    return number.longLongValue > 0 ? number.stringValue : nil;
}

static NSString *SeatUserID(id user) {
    for (NSString *key in @[@"userID", @"idStr", @"id_p", @"id_str", @"id"]) {
        NSString *uid = SeatID(DY778LiveRoomValue(user, key));
        if (uid) return uid;
    }
    return nil;
}

NSString *DY778SeatRoomID(id room) {
    for (NSString *key in @[@"roomID", @"roomIdStr", @"roomId", @"room_id_str", @"room_id", @"idStr", @"id_p", @"id_str", @"id"]) {
        NSString *rid = SeatID(DY778LiveRoomValue(room, key));
        if (rid) return rid;
    }
    return nil;
}

static BOOL SeatRoomLeaf(id model) {
    return [model isKindOfClass:NSClassFromString(@"HTSLiveRoom")] ||
        ([model isKindOfClass:NSDictionary.class] && (model[@"status"] || model[@"owner"] || model[@"ownerUserId"] ||
            model[@"ownerUserID"] || model[@"owner_user_id"] || model[@"isFinished"]));
}

static id SeatRoomWalk(id source, NSString *roomID, NSUInteger depth, NSHashTable *seen, NSUInteger *budget) {
    if (!source || depth>5 || !*budget || [seen containsObject:source]) return nil;
    --*budget;
    [seen addObject:source];
    if ([source isKindOfClass:NSArray.class]) {
        if (!roomID.length || [source count]>24) return nil;
        for (id element in source) {
            id match=SeatRoomWalk(element,roomID,depth+1,seen,budget);
            if (match) return match;
        }
        return nil;
    }
    if ([source isKindOfClass:NSNumber.class] || [source isKindOfClass:NSString.class] || source==NSNull.null) return nil;
    NSString *rid=DY778SeatRoomID(source);
    if (rid && roomID.length && ![rid isEqual:roomID]) return nil;
    if (rid && SeatRoomLeaf(source)) return source;
    for (NSString *key in @[@"roomModel",@"roomGuarder",@"room",@"currentRoom",@"roomConfig",@"rawHTSLiveRoomModel",
                            @"rawDataRoomModel",@"rawRoom",@"liveRoom",@"liveRoomModel",@"roomInfo",@"room_info",@"data",@"rooms"]) {
        if (!*budget) break;
        id child=DY778LiveRoomValue(source,key);
        id match=child && child!=source ? SeatRoomWalk(child,roomID ?: rid,depth+1,seen,budget) : nil;
        if (match) return match;
    }
    return nil;
}

static id SeatUnwrapRoom(id source, NSString *roomID) {
    if (!source) return nil;
    if (SeatRoomLeaf(source)) {
        NSString *rid=DY778SeatRoomID(source);
        if (rid) return !roomID || [rid isEqual:roomID] ? source : nil;
    }
    NSUInteger budget=32;
    return SeatRoomWalk(source,roomID,0,[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality],&budget);
}

id DY778SeatResolveRoomModel(id source, NSString *roomID) {
    return roomID.length ? SeatUnwrapRoom(source,roomID) : nil;
}

static NSString *SeatRoomOwner(id room, BOOL *conflict) {
    NSString *fromUser = SeatUserID(DY778LiveRoomValue(room, @"owner"));
    NSString *fromRoom = SeatID(DY778LiveRoomValue(room, @"ownerUserId")) ?:
        SeatID(DY778LiveRoomValue(room, @"ownerUserID")) ?: SeatID(DY778LiveRoomValue(room, @"owner_user_id"));
    *conflict = fromUser && fromRoom && ![fromUser isEqual:fromRoom];
    return *conflict ? nil : fromUser ?: fromRoom;
}

NSString *DY778SeatOwnerID(id room) {
    BOOL conflict;
    return SeatRoomOwner(room, &conflict);
}

NSString *DY778SeatParticipantID(id participant) {
    NSString *declared = SeatID(DY778LiveRoomValue(participant, @"userID"));
    NSString *embedded = SeatUserID(DY778LiveRoomValue(participant, @"user"));
    if (declared && embedded && ![declared isEqual:embedded]) return nil;
    return declared ?: embedded;
}

id DY778SeatProviderContainer(id seatProviderView) {
    id container = DY778LiveRoomValue(seatProviderView, @"seatContainer");
    return container ?: DY778LiveRoomValue(seatProviderView, @"seatContaienr");
}

static NSString *SeatReject(NSString **reason, NSString *value) {
    if (reason) *reason = value;
    return nil;
}

NSString *DY778SeatCandidateRoomReason(id participant, id viewingRoom, NSString *viewingRoomID, NSString **reason) {
    if (reason) *reason = nil;
    NSString *uid = DY778SeatParticipantID(participant);
    if (!uid) return SeatReject(reason, @"participant_uid_missing_or_conflict");
    if (![DY778SeatRoomID(viewingRoom) isEqual:viewingRoomID]) return SeatReject(reason, @"viewing_room_mismatch");
    if ([DY778LiveRoomValue(participant, @"preLink") boolValue]) return SeatReject(reason, @"pre_link");
    if ([DY778LiveRoomValue(participant, @"inWaitingList") boolValue]) return SeatReject(reason, @"in_waiting_list");
    id room = DY778LiveRoomValue(participant, @"room");
    NSString *declared = SeatID(DY778LiveRoomValue(participant, @"roomID"));
    NSString *outer = DY778SeatRoomID(room);
    if (outer && declared && ![outer isEqual:declared]) return SeatReject(reason, @"declared_and_embedded_room_conflict");
    room = SeatUnwrapRoom(room,nil) ?: room;
    NSString *embedded = DY778SeatRoomID(room);
    if (embedded && declared && ![embedded isEqual:declared]) return SeatReject(reason, @"declared_and_embedded_room_conflict");
    NSString *claimed = declared ?: embedded;
    NSString *viewingOwner = DY778SeatOwnerID(viewingRoom);
    if ([uid isEqual:viewingOwner]) return SeatReject(reason, @"is_viewing_room_owner");
    BOOL usedOwnRoom = NO;
    if (!claimed || [claimed isEqual:viewingRoomID]) {
        NSString *own = SeatID(DY778LiveRoomValue(DY778LiveRoomValue(participant, @"user"), @"currentRoomID"));
        if ([DY778LiveRoomValue(participant, @"isAnchor") boolValue] && own && ![own isEqual:viewingRoomID]) { claimed=own; usedOwnRoom = YES; }
    }
    if (!claimed) return SeatReject(reason, @"no_room_claimed");
    if ([claimed isEqual:viewingRoomID]) return SeatReject(reason, @"claimed_room_is_viewing_room");
    if (DY778SeatRoomEnded(room)) return SeatReject(reason, @"participant_room_ended");
    BOOL conflict;
    NSString *owner = SeatRoomOwner(room, &conflict);
    if (conflict) return SeatReject(reason, @"participant_room_owner_conflict");
    if (owner && ![owner isEqual:uid]) return SeatReject(reason, @"participant_room_owner_differs");
    if (reason) *reason = usedOwnRoom ? @"accepted_via_user_current_room" : @"accepted";

    return claimed;
}

NSString *DY778SeatCandidateRoom(id participant, id viewingRoom, NSString *viewingRoomID) {
    return DY778SeatCandidateRoomReason(participant, viewingRoom, viewingRoomID, NULL);
}

BOOL DY778SeatRoomEnded(id room) {
    return [DY778LiveRoomValue(room, @"isFinished") boolValue] || [DY778LiveRoomValue(room, @"status") integerValue] >= 3;
}

BOOL DY778SeatRoomIsLive(id room, BOOL visibleOwner) {
    NSInteger status = [DY778LiveRoomValue(room, @"status") integerValue];
    return room && !DY778SeatRoomEnded(room) && (status == 2 || (status == 0 && visibleOwner));
}

static NSString *SeatDisplayNumber(id value) {
    if ([value isKindOfClass:NSString.class] && [value length]<=32 && [value containsString:@","] &&
        [value rangeOfString:@"^[0-9]{1,3}(,[0-9]{3})+$" options:NSRegularExpressionSearch].location!=NSNotFound)
        value=[value stringByReplacingOccurrencesOfString:@"," withString:@""];
    NSNumber *number = DY778PreviewOnlineCount(value);
    if (number) return number.stringValue;
    if (![value isKindOfClass:NSString.class] || ![value length] || [value length] > 32) return nil;

    static NSRegularExpression *approximate;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        approximate = [NSRegularExpression regularExpressionWithPattern:
            @"^(?:[0-9]+(?:[.][0-9]+)?[万亿千萬億kKwW][+]?|[0-9]+[+])$" options:0 error:NULL];
    });
    NSRange all = NSMakeRange(0, [value length]);
    return NSEqualRanges([approximate rangeOfFirstMatchInString:value options:0 range:all], all) ? value : nil;
}

NSString *DY778SeatOnlineText(id room) {
    NSString *im = SeatDisplayNumber(DY778LiveRoomValue(room, @"onlineCountByIM"));
    if (DY778PreviewOnlineCount(im)) return im;
    id stats = DY778LiveRoomValue(room, @"stats");
    NSString *label = SeatDisplayNumber(DY778LiveRoomValue(stats, @"userCountStr") ?: DY778LiveRoomValue(stats, @"user_count_str"));
    if (DY778PreviewOnlineCount(label)) return label;
    id raw = DY778LiveRoomValue(room, @"userCount") ?: DY778LiveRoomValue(room, @"user_count");
    NSNumber *number = DY778PreviewOnlineCount(raw);
    if (number && (number.longLongValue>0 || [room isKindOfClass:NSDictionary.class] ||
        [DY778LiveRoomValue(room, @"hasUserCount") boolValue])) return number.stringValue;
    return im ?: label;
}

NSString *DY778SeatFormatCount(NSString *value, BOOL compact) {
    NSNumber *count=DY778PreviewOnlineCount(value);
    if (!count) return value;
    long long n=count.longLongValue;
    if (compact && n>=100000000) return [NSString stringWithFormat:@"%lld亿+",n/100000000];
    if (compact && n>=10000) return [NSString stringWithFormat:@"%lld万+",n/10000];
    if (compact || value.length<=3) return value;
    NSMutableString *grouped=[value mutableCopy];
    for (NSInteger i=(NSInteger)grouped.length-3;i>0;i-=3) [grouped insertString:@"," atIndex:(NSUInteger)i];
    return grouped;
}

@implementation DY778SeatAudienceReading {
    __weak id _observedModel;
    NSString *_observedText;
    NSString *_countText;
    NSTimeInterval _validUntil, _nextRead, _deadline, _lastSuccess;
    NSUInteger _misses;
    BOOL _rejected;
    BOOL _ended;
}

- (instancetype)initWithUser:(NSString *)uid room:(NSString *)roomID {
    if ((self = [super init])) { _uid = [uid copy]; _roomID = [roomID copy]; _refreshInterval = 5; }
    return self;
}

- (void)observeRoom:(id)model visibleOwner:(BOOL)own at:(NSTimeInterval)now {
    if (_ended || !model) return;
    if (!SeatRoomLeaf(model)) model=DY778SeatResolveRoomModel(model,_roomID) ?: model;
    if (![DY778SeatRoomID(model) isEqual:_roomID]) return;
    if (DY778SeatRoomEnded(model)) {
        _countText = nil; _verifiedLive = NO; _ended = YES; _request = nil;

        return;
    }
    if (_rejected || ![DY778SeatOwnerID(model) isEqual:_uid] || !DY778SeatRoomIsLive(model, own)) {

        return;
    }
    NSString *text = DY778SeatOnlineText(model);
    if (_observedModel == model && (text == _observedText || [text isEqual:_observedText])) return;
    _observedModel = model;
    _observedText = text;
    _verifiedLive = YES;
    if (text) { _countText = text; _validUntil = now + 28; }

}

- (NSString *)textAt:(NSTimeInterval)now { return _verifiedLive && now < _validUntil ? _countText : nil; }

- (void)setRefreshInterval:(NSTimeInterval)seconds {
    NSTimeInterval interval=isfinite(seconds) && seconds>=2 && seconds<=10 ? round(seconds) : 5;
    if (_refreshInterval==interval) return;
    _refreshInterval=interval;
    if (!_misses && _validUntil && _nextRead) _nextRead=_lastSuccess+interval;
}

- (BOOL)readyAt:(NSTimeInterval)now {
    if (_request && now >= _deadline) {

        [self finish:_request room:nil error:nil at:now];
    }
    return !_ended && !_request && now >= _nextRead;
}

- (void)begin:(id)request at:(NSTimeInterval)now { _request = request; _deadline = now + 7; }

- (BOOL)finish:(id)request room:(id)model error:(id)error at:(NSTimeInterval)now {
    if (!request || request != _request) return NO;
    _request = nil;
    if (!error && model && !SeatRoomLeaf(model)) model=DY778SeatResolveRoomModel(model,_roomID) ?: model;
    BOOL matches = !error && [DY778SeatRoomID(model) isEqual:_roomID];
    if (matches) {
        BOOL conflict;
        NSString *owner = SeatRoomOwner(model, &conflict);
        _ended = DY778SeatRoomEnded(model);
        if (_ended || conflict || (owner && ![owner isEqual:_uid])) {
            _verifiedLive = NO;
            _rejected = YES;
            _countText = nil;
        } else if ([owner isEqual:_uid] && DY778SeatRoomIsLive(model, NO)) {
            _verifiedLive = YES;
            _rejected = NO;
            _countText = DY778SeatOnlineText(model);
            _validUntil = _countText ? now + 28 : 0;
        } else {
            matches = NO;
        }
    }
    if (matches && _countText) { _misses = 0; _lastSuccess = now; _nextRead = now + _refreshInterval; }
    else { _misses = MIN(_misses + 1, (NSUInteger)4); _nextRead = now + (4u << _misses); }

    return YES;
}
@end
