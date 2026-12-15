// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LivePreviewModel.h"
#import "DY778LiveInfoPolicy.h"
#import <objc/runtime.h>
#include <errno.h>
#include <limits.h>
#include <stdlib.h>
#include <string.h>

id DY778PreviewValueForKey(id object, NSString *key) {
    if (!object || object == [NSNull null]) {
        return nil;
    }
    if ([object isKindOfClass:[NSDictionary class]]) {
        id value = [object objectForKey:key];
        return value == [NSNull null] ? nil : value;
    }
    // 私有字段在不同版本中可能缺失，读取时避免抛出异常。
    Class objectClass = [object class];
    if (![object respondsToSelector:NSSelectorFromString(key)] &&
        !class_getInstanceVariable(objectClass, key.UTF8String) &&
        !class_getInstanceVariable(objectClass, [@"_" stringByAppendingString:key].UTF8String)) {
        return nil;
    }
    @try {
        id value = [object valueForKey:key];
        return value == [NSNull null] ? nil : value;
    } @catch (__unused NSException *exception) {
        return nil;
    }
}

NSNumber *DY778PreviewOnlineCount(id value) {
    if ([value isKindOfClass:[NSNumber class]]) {
        value = [value stringValue];
    }
    if (![value isKindOfClass:[NSString class]] || [value length] == 0) {
        return nil;
    }
    const char *digits = [value UTF8String];
    if (!digits || strlen(digits) != [value lengthOfBytesUsingEncoding:NSUTF8StringEncoding]) {
        return nil;
    }
    for (const char *cursor = digits; *cursor; ++cursor) {
        if (*cursor < '0' || *cursor > '9') {
            return nil;
        }
    }
    errno = 0;
    char *end = NULL;
    unsigned long long count = strtoull(digits, &end, 10);
    if (errno == ERANGE || end == digits || *end || count > LLONG_MAX) {
        return nil;
    }
    return @((long long)count);
}

static id DY778PreviewDecodeRoomData(id object) {
    NSData *data = nil;
    if ([object isKindOfClass:[NSString class]]) {
        data = [object dataUsingEncoding:NSUTF8StringEncoding];
    } else if ([object isKindOfClass:[NSData class]]) {
        data = object;
    } else {
        return object;
    }
    if (data.length == 0 || data.length > 1024 * 1024) {
        return nil;
    }
    id decoded = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    return [decoded isKindOfClass:[NSDictionary class]] ? decoded : nil;
}

NSString *DY778PreviewRoomID(id room) {
    for (NSString *key in @[@"roomID", @"roomId", @"room_id", @"idStr", @"id_str", @"id"]) {
        NSNumber *number = DY778PreviewOnlineCount(DY778PreviewValueForKey(room, key));
        if (number.longLongValue > 0) {
            return number.stringValue;
        }
    }
    return nil;
}

static void DY778PreviewAppendRoom(NSMutableArray *rooms, id room) {
    if (room && room != [NSNull null] && [rooms indexOfObjectIdenticalTo:room] == NSNotFound) {
        [rooms addObject:room];
    }
}

static NSString *DY778PreviewExplicitRoomID(id model) {
    for (NSString *key in @[@"roomID", @"roomId", @"room_id"]) {
        NSNumber *value = DY778PreviewOnlineCount(DY778PreviewValueForKey(model, key));
        if (value.longLongValue > 0) return value.stringValue;
    }
    return nil;
}

static void DY778PreviewCollectRooms(NSMutableArray *rooms, NSMutableArray *visited, id model, NSUInteger depth) {
    model = DY778PreviewDecodeRoomData(model);
    if (!model || model == NSNull.null || depth > 5 || visited.count >= 64 ||
        [visited indexOfObjectIdenticalTo:model] != NSNotFound) return;
    [visited addObject:model];

    for (NSString *key in @[@"rawHTSLiveRoomModel", @"rawDataRoomModel", @"rawRoom", @"roomModel", @"room",
                            @"liveRoom", @"live_room", @"liveModel", @"roomService", @"roomInfo", @"room_info", @"liveRoomInfo",
                            @"liveRoomRawData", @"roomData", @"cellRoom"]) {
        id nested = DY778PreviewDecodeRoomData(DY778PreviewValueForKey(model, key));
        if (nested && nested != NSNull.null) {
            DY778PreviewAppendRoom(rooms, nested);
            DY778PreviewCollectRooms(rooms, visited, nested, depth + 1);
        }
    }
    if (DY778PreviewExplicitRoomID(model)) DY778PreviewAppendRoom(rooms, model);
    for (NSString *key in @[@"model", @"viewModel", @"awemeModel", @"aweModel", @"cellModel", @"customCellModel", @"liveInfo", @"content", @"data"])
        DY778PreviewCollectRooms(rooms, visited, DY778PreviewValueForKey(model, key), depth + 1);
}

NSArray *DY778PreviewPreviewRooms(id owner, id statusLabel, NSString *__autoreleasing *currentRoomID) {
    *currentRoomID = nil;
    NSMutableArray *rooms = [NSMutableArray array];
    NSMutableArray *visited = [NSMutableArray array];

    for (NSString *key in @[@"model", @"awemeModel", @"cellModel", @"viewModel"])
        DY778PreviewCollectRooms(rooms, visited, DY778PreviewValueForKey(owner, key), 0);
    DY778PreviewCollectRooms(rooms, visited, owner, 0);

    BOOL hasBoundModel = NO;
    for (NSString *key in @[@"model", @"awemeModel", @"cellModel"])
        if (DY778PreviewValueForKey(owner, key)) hasBoundModel = YES;
    if (!rooms.count && !hasBoundModel)
        DY778PreviewCollectRooms(rooms, visited, DY778PreviewValueForKey(owner, @"streamView"), 0);
    NSString *roomID = nil;
    for (id room in rooms) if ((roomID = DY778PreviewExplicitRoomID(room) ?: DY778PreviewRoomID(room))) break;
    if (!roomID) return @[];
    *currentRoomID = roomID;
    DY778PreviewCollectRooms(rooms, visited, DY778PreviewValueForKey(statusLabel, @"viewModel"), 0);
    DY778PreviewCollectRooms(rooms, visited, DY778PreviewValueForKey(owner, @"streamView"), 0);
    NSMutableArray *matchingRooms = [NSMutableArray array];
    for (id room in rooms) {
        NSString *candidate = DY778PreviewExplicitRoomID(room) ?: DY778PreviewRoomID(room);
        if ([candidate isEqualToString:roomID]) [matchingRooms addObject:room];
    }
    return matchingRooms;
}

NSArray *DY778PreviewRoomsForSources(NSArray *owners, id statusLabel, NSString *__autoreleasing *currentRoomID) {
    *currentRoomID = nil;
    NSMutableArray *rooms = [NSMutableArray array];
    for (id owner in owners) {
        NSString *candidateID = nil;
        NSArray *candidates = DY778PreviewPreviewRooms(owner, statusLabel, &candidateID);
        if (!(*currentRoomID).length && candidateID.length) *currentRoomID = candidateID;
        if ((*currentRoomID).length && [candidateID isEqualToString:*currentRoomID])
            for (id room in candidates) DY778PreviewAppendRoom(rooms, room);

        if (!(*currentRoomID).length) for (NSString *key in @[@"model", @"awemeModel", @"cellModel"])
            if (DY778PreviewValueForKey(owner, key)) return @[];
    }
    return rooms;
}

NSNumber *DY778PreviewViewerCount(NSArray *rooms) {
    NSArray<NSString *> *keys = @[
        @"onlineCountByIM", @"userCount", @"user_count"
    ];
    for (NSString *key in keys) {
        for (id room in rooms) {
            NSNumber *count = DY778PreviewOnlineCount(DY778PreviewValueForKey(room, key));
            // 预览模型可能先返回零，在线人数填充后再使用有效值。
            if (count.longLongValue > 0) {
                return count;
            }
        }
    }
    return nil;
}

static void DY778PreviewCollectResponse(NSMutableArray *matches, NSMutableArray *visited, id object,
                                       NSString *roomID, NSString *inheritedID, BOOL roomEdge, NSUInteger depth) {
    object = DY778PreviewDecodeRoomData(object);
    if (!object || object == NSNull.null || [object isKindOfClass:NSError.class] || depth > 7 || visited.count >= 96 ||
        [visited indexOfObjectIdenticalTo:object] != NSNotFound) return;
    [visited addObject:object];
    id status = DY778PreviewValueForKey(object, @"status_code");
    if ([status respondsToSelector:@selector(integerValue)] && [status integerValue] != 0) return;
    if ([object isKindOfClass:NSArray.class]) {
        for (id item in object) {
            if (visited.count >= 96) break;
            DY778PreviewCollectResponse(matches, visited, item, roomID, inheritedID, roomEdge, depth + 1);
        }
        return;
    }
    BOOL envelope = NO;
    for (NSString *key in @[@"data", @"response", @"result", @"rooms", @"data_list"])
        if (DY778PreviewValueForKey(object, key)) envelope = YES;
    BOOL hasRoomFields = NO;
    for (NSString *key in @[@"onlineCountByIM", @"userCount", @"user_count", @"startTime", @"start_time"])
        if (DY778PreviewValueForKey(object, key)) hasRoomFields = YES;
    NSString *identifier = DY778PreviewExplicitRoomID(object);
    if (!identifier && (roomEdge || (!envelope && hasRoomFields))) identifier = DY778PreviewRoomID(object);
    if (identifier && ![identifier isEqualToString:roomID]) return;
    NSString *contextID = identifier ?: inheritedID;

    if ([contextID isEqualToString:roomID]) DY778PreviewAppendRoom(matches, object);
    for (NSString *key in @[@"room", @"roomModel", @"room_info", @"roomInfo", @"liveRoom", @"live_room",
                            @"rawRoom", @"rawHTSLiveRoomModel", @"rawDataRoomModel"])
        DY778PreviewCollectResponse(matches, visited, DY778PreviewValueForKey(object, key), roomID, contextID, YES, depth + 1);
    for (NSString *key in @[@"data", @"response", @"result", @"data_list", @"rooms", @"stats", @"roomViewStats"])
        DY778PreviewCollectResponse(matches, visited, DY778PreviewValueForKey(object, key), roomID, contextID, NO, depth + 1);
}

static NSArray *DY778PreviewResponseRooms(id object, NSString *roomID) {
    if (!roomID.length) return @[];
    NSMutableArray *rooms = [NSMutableArray array];
    DY778PreviewCollectResponse(rooms, [NSMutableArray array], object, roomID, nil, NO, 0);
    return rooms;
}

NSNumber *DY778PreviewNetworkViewerCount(id object, NSString *roomID) {
    NSArray *rooms = DY778PreviewResponseRooms(object, roomID);
    NSNumber *positive = DY778PreviewViewerCount(rooms);
    if (positive) return positive;

    for (id room in rooms) if ([room isKindOfClass:NSDictionary.class]) {
        for (NSString *key in @[@"onlineCountByIM", @"userCount", @"user_count"]) {
            NSNumber *count = DY778PreviewOnlineCount(DY778PreviewValueForKey(room, key));
            if (count) return count;
        }
    }
    return nil;
}

double DY778PreviewNetworkRoomStart(id object, NSString *roomID, double now) {
    for (id room in DY778PreviewResponseRooms(object, roomID)) {
        for (NSString *key in @[@"startTime", @"start_time", @"liveStartTime", @"createTime", @"create_time"]) {
            id value = DY778PreviewValueForKey(room, key);
            double start = [value respondsToSelector:@selector(doubleValue)] ? DY778LiveTimestamp([value doubleValue]) : 0;
            if (DY778LiveElapsed(start, now) >= 0) return start;
        }
    }
    return 0;
}
