// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778FansModel.h"
#import "DY778FansPolicy.h"

static NSString *DY778FansTrim(NSString *text) { return [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]; }
BOOL DY778FansShareURL(NSURL *url) {
    if (![url.scheme.lowercaseString isEqual:@"https"] || url.user.length || url.password.length || (url.port && url.port.integerValue != 443)) return NO;
    NSString *host = url.host.lowercaseString;
    for (NSString *domain in @[@"douyin.com", @"iesdouyin.com", @"amemv.com"]) {
        if ([host isEqual:domain] || [host hasSuffix:[@"." stringByAppendingString:domain]]) return YES;
    }
    return NO;
}
static NSDictionary *DY778FansURLTarget(NSURL *url) {
    NSURLComponents *parts = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
    NSMutableDictionary *query = [NSMutableDictionary dictionary];
    for (NSURLQueryItem *item in parts.queryItems) if (item.value.length) query[item.name] = item.value;
    NSArray *path = [parts.path componentsSeparatedByString:@"/"];
    for (NSUInteger i = 0; i + 1 < path.count; i++) {
        NSString *kind = path[i], *value = path[i + 1];
        if (([kind isEqual:@"video"] || [kind isEqual:@"note"] || [kind isEqual:@"slides"]) && DY778FansUID(value)) return @{@"kind": @"video", @"value": value};
        if ([kind isEqual:@"user"]) {
            if (DY778FansSecUID(value)) return @{@"kind": @"secUID", @"value": value};
            if (DY778FansUID(value)) return @{@"kind": @"uid", @"value": value};
        }
    }
    for (NSString *key in @[@"modal_id", @"aweme_id", @"item_id"]) if (DY778FansUID(query[key])) return @{@"kind": @"video", @"value": query[key]};
    for (NSString *key in @[@"sec_uid", @"sec_user_id"]) if (DY778FansSecUID(query[key])) return @{@"kind": @"secUID", @"value": query[key]};
    if (DY778FansUID(query[@"user_id"])) return @{@"kind": @"uid", @"value": query[@"user_id"]};
    return @{@"kind": @"url", @"value": url.absoluteString};
}
NSDictionary *DY778FansParseInput(NSString *input, DY778FansInputMode mode, NSError **error) {
    NSString *text = [input isKindOfClass:NSString.class] ? DY778FansTrim(input) : @"";
    if (!text.length || text.length > 8192) { if (error) *error = DY778FansError(400, @"请输入分享链接、抖音号或 UID。"); return nil; }
    if (mode == DY778FansInputUID || [text.lowercaseString hasPrefix:@"uid:"]) {
        NSString *uid = [text.lowercaseString hasPrefix:@"uid:"] ? DY778FansTrim([text substringFromIndex:4]) : text;
        if (DY778FansUID(uid)) return @{@"kind": @"uid", @"value": uid};
        if (error) *error = DY778FansError(400, @"UID 应为纯数字；主页显示的抖音号请使用“抖音号”模式。"); return nil;
    }
    if ([text.lowercaseString hasPrefix:@"sec_uid:"]) text = DY778FansTrim([text substringFromIndex:8]);
    if (DY778FansSecUID(text)) return @{@"kind": @"secUID", @"value": text};
    if (mode != DY778FansInputHandle) {
        NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"https?://[^\\s<>\\\"，。]+" options:NSRegularExpressionCaseInsensitive error:nil];
        NSTextCheckingResult *match = [regex firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
        if (match) {
            NSString *link = [[text substringWithRange:match.range] stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@".,;!?)）】〕}]"]];
            NSURLComponents *parts = [NSURLComponents componentsWithString:link];
            if ([parts.scheme.lowercaseString isEqual:@"http"]) parts.scheme = @"https";
            if (DY778FansShareURL(parts.URL)) return DY778FansURLTarget(parts.URL);
            if (error) *error = DY778FansError(400, @"请使用抖音作品或用户主页的分享链接。"); return nil;
        }
    }
    if ([text hasPrefix:@"抖音号："] || [text hasPrefix:@"抖音号:"]) text = DY778FansTrim([text substringFromIndex:4]);
    if ([text hasPrefix:@"@"]) text = [text substringFromIndex:1];
    if (DY778FansASCIIHandle(text.UTF8String, [text lengthOfBytesUsingEncoding:NSUTF8StringEncoding])) return @{@"kind": @"handle", @"value": text};
    if (error) *error = DY778FansError(400, @"无法识别输入，请粘贴完整分享内容，或输入准确的抖音号。");
    return nil;
}
NSString *DY778FansImageURL(id object) {
    if ([object isKindOfClass:NSURL.class]) object = [object absoluteString];
    if ([object isKindOfClass:NSString.class]) {
        NSURL *url = [NSURL URLWithString:object];
        return [url.scheme.lowercaseString isEqual:@"https"] && url.host.length && [object length] <= 4096 ? object : @"";
    }
    id list = [object isKindOfClass:NSArray.class] ? object : DY778FansFirst(object, @[@"url_list", @"urlListArray", @"originURLList", @"URLList", @"urlList"]);
    if ([list isKindOfClass:NSArray.class]) for (id item in list) {
        if (![item isKindOfClass:NSString.class]) continue;
        NSString *url = DY778FansImageURL(item); if (url.length) return url;
    }
    return @"";
}
NSDictionary *DY778FansPerson(id object) {
    if (!object) return nil;
    id nested = DY778FansFirst(object, @[@"user", @"user_info", @"userInfo"]); if (nested) object = nested;
    if ([DY778FansString(DY778FansFirst(object,@[@"secUID",@"sec_uid",@"sec_user_id",@"secUserID",@"secUid"])) isEqual:@"111111"]) return nil;
    NSString *uid = @"", *sec = @"";
    for (NSString *key in @[@"uid", @"userID", @"id_str", @"idStr", @"id_p", @"id"]) {
        NSString *value = DY778FansString(DY778FansRead(object, key)); if (DY778FansUID(value)) { uid = value; break; }
    }
    for (NSString *key in @[@"secUID", @"sec_uid", @"sec_user_id", @"secUserID", @"secUid"]) {
        NSString *value = DY778FansString(DY778FansRead(object, key)); if (DY778FansSecUID(value)) { sec = value; break; }
    }
    if ((!uid.length && !sec.length) || [uid isEqual:@"111111"] || [sec isEqual:@"111111"] || [DY778FansRead(object,@"is_anonymous") boolValue]) return nil;
    NSString *handle = @"";
    for (NSString *key in @[@"handle", @"unique_id", @"uniqueIDForShow", @"uniqueID", @"display_id", @"customID", @"short_id", @"shortID", @"shortId"]) {
        NSString *value = DY778FansTrim(DY778FansString(DY778FansRead(object, key)));
        if (value.length && ![value isEqual:@"0"]) { handle = value; break; }
    }
    if (!handle.length) {
        NSString *display = DY778FansTrim(DY778FansString(DY778FansCall(object, @"uniqueIDForShow", @[])));
        if (display.length && ![display isEqual:@"0"]) handle = display;
    }
    NSString *avatar = DY778FansImageURL(DY778FansFirst(object, @[@"avatarURL", @"avatar_medium", @"avatarMedium", @"avatar_thumb", @"avatarThumb"]));
    NSString *room = DY778FansString(DY778FansFirst(object, @[@"roomID", @"room_id", @"roomId"]));
    if (!DY778FansUID(room)) {
        id details = DY778FansFirst(object, @[@"roomDict", @"room_data", @"roomData", @"roomDataInfo"]);
        if ([details isKindOfClass:NSString.class] && [details length] < 131072) details = [NSJSONSerialization JSONObjectWithData:[details dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        room = DY778FansString(DY778FansFirst(details, @[@"id_str", @"id", @"id_p", @"room_id", @"roomID"]));
    }
    NSMutableDictionary *person = [@{@"uid": uid, @"secUID": sec, @"name": DY778FansString(DY778FansFirst(object, @[@"name", @"nickname", @"nickName"])), @"handle": handle, @"avatarURL": avatar, @"roomID": DY778FansUID(room) ? room : @"0", @"signature": DY778FansString(DY778FansFirst(object,@[@"signature",@"bio"])), @"ipLocation": DY778FansString(DY778FansFirst(object,@[@"ip_location",@"ipLocation"]))} mutableCopy];
    id aliases = DY778FansRead(object,@"lookupHandles");
    if ([aliases isKindOfClass:NSArray.class] && [aliases count] <= 16) {
        NSMutableArray *valid=[NSMutableArray array];
        for (id value in aliases) if ([value isKindOfClass:NSString.class] && DY778FansASCIIHandle([value UTF8String],[value lengthOfBytesUsingEncoding:NSUTF8StringEncoding])) [valid addObject:value];
        if (valid.count) person[@"lookupHandles"]=[valid copy];
    }
    NSDictionary *keys = @{@"followers":@[@"followers",@"follower_count",@"followerCount"], @"following":@[@"following",@"following_count",@"followingCount"], @"likes":@[@"likes",@"total_favorited",@"totalFavorited"], @"works":@[@"works",@"aweme_count",@"awemeCount"]};
    for (NSString *key in keys) { NSNumber *value = DY778FansInteger(DY778FansFirst(object,keys[key])); if (value) person[key] = value; }
    return person;
}
BOOL DY778FansHandleMatches(id object, NSString *handle) {
    if (!handle.length) return NO;
    NSDictionary *person = DY778FansPerson(object);
    if (!person) return NO;
    if ([DY778FansString(person[@"handle"]) caseInsensitiveCompare:handle] == NSOrderedSame) return YES;
    for (NSString *value in person[@"lookupHandles"]) if ([value caseInsensitiveCompare:handle] == NSOrderedSame) return YES;
    for (NSString *key in @[@"short_id", @"shortID", @"shortId", @"customID", @"unique_id", @"uniqueIDForShow", @"uniqueID"]) {
        NSString *value = DY778FansTrim(DY778FansString(DY778FansRead(object, key)));
        if (value.length && ![value isEqual:@"0"] && [value caseInsensitiveCompare:handle] == NSOrderedSame) return YES;
    }
    return NO;
}
static void DY778FansCollectSearchPeople(id value, NSMutableDictionary *people, NSUInteger depth, NSUInteger *budget) {
    if (!value || depth > 6 || !*budget) return;
    (*budget)--;
    if ([value isKindOfClass:NSArray.class]) {
        for (id item in value) { if (!*budget) break; DY778FansCollectSearchPeople(item, people, depth + 1, budget); }
        return;
    }
    NSDictionary *person = DY778FansPerson(value);
    if (person) {
        NSString *key = [person[@"uid"] length] ? person[@"uid"] : person[@"secUID"];
        if (key.length) people[key] = @{ @"person": person, @"raw": DY778FansFirst(value, @[@"userInfo", @"user_info", @"user"]) ?: value };
    }
    for (NSString *key in @[@"user_list", @"users", @"data", @"items", @"user_info", @"userInfo", @"user"]) {
        if (!*budget) break; DY778FansCollectSearchPeople(DY778FansRead(value, key), people, depth + 1, budget);
    }
}
NSArray<NSDictionary *> *DY778FansSearchPeople(id response) {
    NSMutableDictionary *people = [NSMutableDictionary dictionary]; NSUInteger budget = 800;
    DY778FansCollectSearchPeople(response, people, 0, &budget); return people.allValues;
}
BOOL DY778FansSamePerson(NSDictionary *expected, NSDictionary *actual) {
    if (!expected || !actual) return NO;
    if ([actual[@"uid"] isEqual:@"111111"] || [actual[@"secUID"] isEqual:@"111111"]) return NO;
    BOOL uid = DY778FansUID(expected[@"uid"]) && DY778FansUID(actual[@"uid"]);
    BOOL sec = DY778FansSecUID(expected[@"secUID"]) && DY778FansSecUID(actual[@"secUID"]);
    if (uid && ![expected[@"uid"] isEqual:actual[@"uid"]]) return NO;
    if (sec && ![expected[@"secUID"] isEqual:actual[@"secUID"]]) return NO;
    return uid || sec;
}
NSString *DY778FansPersonName(NSDictionary *person) {
    for (NSString *key in @[@"name", @"handle", @"uid", @"secUID"]) if (DY778FansString(person[key]).length) return person[key];
    return @"用户";
}
static NSDictionary *DY778FansClub(id raw) {
    if (!raw) return nil;
    NSNumber *level = DY778FansInteger(DY778FansRead(raw, @"level"));
    NSNumber *membership = DY778FansInteger(DY778FansFirst(raw, @[@"user_fans_club_status", @"userFansClubStatus"]));
    if (membership && membership.integerValue == 0) return nil;
    if (DY778FansRead(raw,@"hasLevel") && ![DY778FansRead(raw,@"hasLevel") boolValue]) level=nil;
    NSString *anchor = DY778FansString(DY778FansFirst(raw, @[@"anchor_id", @"anchorId", @"anchorID"]));
    NSString *name = DY778FansString(DY778FansFirst(raw, @[@"club_name", @"clubName"]));
    if ((!DY778FansUID(anchor) && !name.length) || (level && level.integerValue > 1000)) return nil;
    if ((!level || !level.integerValue) && !name.length) return nil;
    NSMutableDictionary *club = [@{@"anchorUID": DY778FansUID(anchor) ? anchor : @"", @"clubName": name, @"anchorName": @"", @"avatarURL": @""} mutableCopy];
    if (level) club[@"level"] = level;
    NSNumber *status = DY778FansInteger(DY778FansFirst(raw, @[@"user_fans_club_status", @"userFansClubStatus"]));
    if (status) club[@"status"] = status;
    return club;
}
NSDictionary *DY778FansLibraryRow(NSDictionary *entry, NSString *state, NSString *reason) {
    return @{@"entry":entry ?: @{},@"id":DY778FansString(entry[@"id"]),@"state":state ?: @"unknown",@"clubState":@"unknown",@"light":@"unknown",@"memberState":@"unknown",@"reason":reason ?: @"",@"source":@""};
}
static id DY778FansPresent(id object, NSArray *keys, NSString *presence) {
    id present = presence.length ? DY778FansRead(object,presence) : nil;
    return present && ![present boolValue] ? nil : DY778FansFirst(object,keys);
}
static id DY778FansResponseData(id response) {
    if ([response isKindOfClass:NSDictionary.class]) return DY778FansRead(response,@"data") ?: response;
    id present = DY778FansRead(response,@"hasData_p");
    return present ? ([present boolValue] ? DY778FansRead(response,@"data_p") : nil) : response;
}
static NSNumber *DY778FansBoolean(id value) {
    if ([value isKindOfClass:NSNumber.class] && ([value doubleValue] == 0 || [value doubleValue] == 1)) return @([value boolValue]);
    if ([value isKindOfClass:NSString.class]) {
        if ([value isEqual:@"true"] || [value isEqual:@"1"]) return @YES;
        if ([value isEqual:@"false"] || [value isEqual:@"0"]) return @NO;
    }
    return nil;
}
NSDictionary *DY778FansRelationRow(id response, NSDictionary *target, NSDictionary *entry, BOOL authenticated) {
    NSMutableDictionary *row = [DY778FansLibraryRow(entry,@"unknown",@"") mutableCopy];
    NSNumber *statusCode = DY778FansInteger(DY778FansFirst(response,@[@"status_code",@"statusCode"]));
    if (statusCode.longLongValue) { row[@"reason"] = @"直播服务未返回有效资料。"; return row; }
    id data = DY778FansResponseData(response);
    if ([DY778FansFirst(data,@[@"is_cache",@"isCache"]) boolValue]) { row[@"reason"] = @"返回的是旧缓存，暂不确认当前关系。"; return row; }
    id raw = DY778FansPresent(data,@[@"user_data",@"userData",@"user"],@"hasUserData");
    if (!raw && DY778FansSamePerson(target,DY778FansPerson(data))) raw=data;
    id profile = DY778FansPresent(data,@[@"user_profile",@"userProfile"],@"hasUserProfile");
    id base = DY778FansPresent(profile,@[@"base_info",@"baseInfo"],@"hasBaseInfo");
    BOOL rawMatches = raw && DY778FansSamePerson(target,DY778FansPerson(raw));
    BOOL profileMatches = base && DY778FansSamePerson(target,DY778FansPerson(base));
    if ((raw && !rawMatches) || (base && !profileMatches) || (!rawMatches && !profileMatches)) {
        row[@"reason"] = @"未取得对应目标用户的资料。"; return row;
    }
    NSString *anchor = DY778FansString(entry[@"uid"]);
    if (!DY778FansUID(anchor)) { row[@"reason"] = @"未确认主播标识。"; return row; }
    BOOL roomBound = DY778FansUID(entry[@"roomID"]);
    NSMutableArray *badges = [NSMutableArray array];
    for (id user in @[rawMatches ? raw : NSNull.null,profileMatches ? profile : NSNull.null]) {
        if (user == NSNull.null) continue;
        id fans = DY778FansPresent(user,@[@"fans_club",@"fansClub"],@"hasFansClub");
        id current = [fans isKindOfClass:NSDictionary.class] ? DY778FansRead(fans,@"data") : DY778FansPresent(fans,@[@"data_p"],@"hasData_p");
        if (current) [badges addObject:@{@"raw":current,@"current":@YES}];
        id preferred = DY778FansFirst(fans,@[@"prefer_data",@"preferData"]);
        if ([preferred isKindOfClass:NSDictionary.class]) for (id value in [preferred allValues]) { if (badges.count >= 300) break; [badges addObject:@{@"raw":value,@"current":@NO}]; }
        else if (DY778FansHas(preferred,@"enumerateKeysAndObjectsUsingBlock:","v","@")) {
            void (^each)(int32_t,id,BOOL *) = ^(int32_t key,id value,BOOL *stop) { if (value) [badges addObject:@{@"raw":value,@"current":@NO}]; if (badges.count >= 300) *stop=YES; };
            DY778FansCall(preferred,@"enumerateKeysAndObjectsUsingBlock:",@[each]);
        }
    }
    BOOL sawNegative = NO, conflict = NO; NSNumber *chosenStatus = nil;
    for (NSDictionary *candidate in badges) {
        id badge = candidate[@"raw"];
        NSString *owner = DY778FansString(DY778FansFirst(badge,@[@"anchor_id",@"anchorId",@"anchorID"]));
        BOOL explicitOwner = DY778FansUID(owner), current = [candidate[@"current"] boolValue];
        if ((explicitOwner && ![owner isEqual:anchor]) || (!explicitOwner && (!current || !roomBound))) continue;
        NSNumber *level = DY778FansInteger(DY778FansRead(badge,@"level"));
        NSNumber *status = DY778FansInteger(DY778FansFirst(badge,@[@"user_fans_club_status",@"userFansClubStatus"]));
        if ((level && level.integerValue > 1000) || (status && status.integerValue > 2)) continue;
        if (status && status.integerValue == 0 && level.integerValue > 0) { conflict = YES; continue; }
        BOOL joined = (status && status.integerValue == 1) || (level.integerValue > 0 && (!status || status.integerValue == 2));
        if (joined) {
            BOOL replace = ![row[@"clubState"] isEqual:@"joined"] || level.integerValue > [row[@"clubLevel"] integerValue];
            if (replace) {
                row[@"clubState"] = @"joined"; if (level.integerValue > 0) row[@"clubLevel"] = level;
                row[@"clubName"] = DY778FansString(DY778FansFirst(badge,@[@"club_name",@"clubName"])); chosenStatus = status;
            } else if (status && chosenStatus && ![status isEqual:chosenStatus]) chosenStatus=nil;
        } else if (status && status.integerValue == 0 && level && level.integerValue == 0 && authenticated) sawNegative=YES;
    }
    if ([row[@"clubState"] isEqual:@"joined"]) {

        if (chosenStatus) row[@"light"] = chosenStatus.integerValue == 1 ? @"lit" : @"unlit";
    } else if (sawNegative && !conflict) row[@"clubState"] = @"not_joined";
    id subscription = rawMatches ? DY778FansPresent(raw,@[@"subscribe"],@"hasSubscribe") : nil;
    NSString *memberOwner = DY778FansString(DY778FansFirst(subscription,@[@"anchor_id",@"anchorId",@"anchorID"]));
    BOOL memberBound = DY778FansUID(memberOwner) ? [memberOwner isEqual:anchor] : roomBound;
    NSNumber *member = DY778FansBoolean(DY778FansFirst(subscription,@[@"is_member",@"isMember"]));
    if (memberBound && member && (member.boolValue || authenticated)) {
        row[@"memberState"] = member.boolValue ? @"member" : @"not_member";
        NSNumber *level = DY778FansInteger(DY778FansRead(subscription,@"level"));
        if (member.boolValue && level && level.integerValue <= 1000) row[@"memberLevel"] = level;
    }
    BOOL confirmed = [row[@"clubState"] isEqual:@"joined"] || [row[@"memberState"] isEqual:@"member"];
    BOOL absent = [row[@"clubState"] isEqual:@"not_joined"] && [row[@"memberState"] isEqual:@"not_member"];
    row[@"state"] = confirmed ? @"confirmed" : absent ? @"absent" : @"unknown";
    NSMutableArray *reasons = [NSMutableArray array];
    if ([row[@"clubState"] isEqual:@"unknown"]) [reasons addObject:conflict ? @"灯牌字段不一致" : @"灯牌关系未确认"];
    else if ([row[@"clubState"] isEqual:@"joined"] && [row[@"light"] isEqual:@"unknown"]) [reasons addObject:@"亮灭状态未返回"];
    if ([row[@"memberState"] isEqual:@"unknown"]) [reasons addObject:!memberBound ? @"缺少可确认的主播房间上下文" : !authenticated && !member.boolValue ? @"登录状态未确认，空值不代表未加入" : @"专属会员关系未返回"];
    row[@"reason"] = [reasons componentsJoinedByString:@"；"]; row[@"source"] = @"抖音原生直播资料";
    return [row copy];
}

static NSDictionary *DY778FansDiamondBounds(id rawMinimum,id rawMaximum) {
    NSNumber *minimum=DY778FansInteger(rawMinimum),*maximum=DY778FansInteger(rawMaximum);
    if (minimum && maximum && maximum.longLongValue>minimum.longLongValue) return @{@"minimum":minimum,@"maximum":maximum};
    if (minimum.longLongValue>0 && (!maximum || maximum.longLongValue==0)) return @{@"minimum":minimum};
    if (!minimum && maximum.longLongValue>0) return @{@"maximum":maximum};
    return @{};
}
static NSString *DY778FansDiamondNumber(NSNumber *number) {
    NSMutableString *digits=[number.stringValue mutableCopy];
    for (NSInteger index=(NSInteger)digits.length-3;index>0;index-=3) [digits insertString:@"," atIndex:(NSUInteger)index];
    return [digits stringByAppendingString:@" 钻石"];
}
NSString *DY778FansDiamondRangeText(NSNumber *minimum,NSNumber *maximum) {
    NSDictionary *bounds=DY778FansDiamondBounds(minimum,maximum);
    if (!bounds.count) return @"等级钻石区间暂未返回\n非实际消费金额";

    return [NSString stringWithFormat:@"等级钻石区间\n下限：%@\n上限：%@\n非实际消费金额",
        bounds[@"minimum"] ? DY778FansDiamondNumber(bounds[@"minimum"]) : @"暂未返回",
        bounds[@"maximum"] ? DY778FansDiamondNumber(bounds[@"maximum"]) : @"暂未返回"];
}

@implementation DY778FansResult
- (void)mergeGradeFromResult:(DY778FansResult *)result {
    NSNumber *level=DY778FansInteger(result.level);
    if (!level || level.integerValue>1000 || !DY778FansSamePerson(self.person,result.person)) return;
    BOOL same=[DY778FansInteger(self.level) isEqual:level];
    NSNumber *newMinimum=DY778FansInteger(result.minimum),*newMaximum=DY778FansInteger(result.maximum);
    NSNumber *minimum=newMinimum ?: (same ? DY778FansInteger(self.minimum) : nil),*maximum=newMaximum ?: (same ? DY778FansInteger(self.maximum) : nil);
    if (minimum && maximum && maximum.longLongValue<=minimum.longLongValue) { minimum=newMinimum; maximum=newMaximum; }
    NSDictionary *bounds=DY778FansDiamondBounds(minimum,maximum);
    self.level=level; self.minimum=bounds[@"minimum"]; self.maximum=bounds[@"maximum"];
}
+ (instancetype)fromUser:(id)user target:(NSDictionary *)target error:(NSError **)error {
    return [self fromUser:user target:target anchor:nil error:error];
}
+ (instancetype)fromUser:(id)user target:(NSDictionary *)target anchor:(NSDictionary *)anchor error:(NSError **)error {
    NSDictionary *identity = DY778FansPerson(user);
    if (!DY778FansSamePerson(target, identity)) { if (error) *error = DY778FansError(409, @"返回的用户与查询对象不一致，已忽略这次结果。"); return nil; }
    DY778FansResult *result = [self new];
    NSMutableDictionary *person = [target mutableCopy];
    for (NSString *key in identity) if (DY778FansString(identity[key]).length) person[key] = identity[key];
    result.person = person; result.anchor = anchor; result.date = NSDate.date;
    id grade = DY778FansFirst(user, @[@"pay_grade", @"payGrade"]);
    if (DY778FansRead(user, @"hasPayGrade") && ![DY778FansRead(user, @"hasPayGrade") boolValue]) grade = nil;
    NSNumber *level = DY778FansInteger(DY778FansRead(grade, @"level"));
    if (level && level.integerValue <= 1000) result.level = level;
    NSDictionary *bounds=DY778FansDiamondBounds(DY778FansFirst(grade,@[@"this_grade_min_diamond",@"thisGradeMinDiamond"]),DY778FansFirst(grade,@[@"this_grade_max_diamond",@"thisGradeMaxDiamond"]));
    if (result.level) { result.minimum=bounds[@"minimum"]; result.maximum=bounds[@"maximum"]; }
    id fans = DY778FansFirst(user, @[@"fans_club", @"fansClub"]);
    if (DY778FansRead(user, @"hasFansClub") && ![DY778FansRead(user, @"hasFansClub") boolValue]) fans = nil;
    NSMutableArray *rawClubs = [NSMutableArray array];
    BOOL currentPresent = !DY778FansRead(fans, @"hasData_p") || [DY778FansRead(fans, @"hasData_p") boolValue];
    id current = currentPresent ? ([fans isKindOfClass:NSDictionary.class] ? DY778FansRead(fans, @"data") : DY778FansRead(fans, @"data_p")) : nil;
    if (current) [rawClubs addObject:current];
    id preferred = DY778FansFirst(fans, @[@"prefer_data", @"preferData"]);
    if ([preferred isKindOfClass:NSDictionary.class]) [rawClubs addObjectsFromArray:[preferred allValues]];
    else if (DY778FansHas(preferred, @"enumerateKeysAndObjectsUsingBlock:", "v", "@")) {
        void (^each)(int32_t, id, BOOL *) = ^(int32_t key, id value, BOOL *stop) {
            if (value) [rawClubs addObject:value]; if (rawClubs.count >= 300) *stop = YES;
        };
        DY778FansCall(preferred, @"enumerateKeysAndObjectsUsingBlock:", @[each]);
    }
    NSMutableDictionary *clubs = [NSMutableDictionary dictionary];
    for (id raw in rawClubs) {
        NSDictionary *club = DY778FansClub(raw); if (!club) continue;
        if (raw == current && anchor && DY778FansUID(anchor[@"uid"]) && DY778FansUID(anchor[@"roomID"]) && ![club[@"anchorUID"] length] && [club[@"level"] integerValue] > 0) {
            NSMutableDictionary *contextual = [club mutableCopy]; contextual[@"anchorUID"] = anchor[@"uid"]; contextual[@"anchorName"] = DY778FansPersonName(anchor); contextual[@"avatarURL"] = anchor[@"avatarURL"] ?: @""; club = contextual;
        }
        NSString *key = [club[@"anchorUID"] length] ? club[@"anchorUID"] : [@"name:" stringByAppendingString:club[@"clubName"]];
        NSDictionary *old = clubs[key];
        if (!old || [club[@"level"] integerValue] > [old[@"level"] integerValue]) clubs[key] = club;
    }
    result.clubs = [clubs.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSComparisonResult order = [@( [b[@"level"] integerValue]) compare:@([a[@"level"] integerValue])];
        return order == NSOrderedSame ? [a[@"clubName"] compare:b[@"clubName"]] : order;
    }];
    result.source = @"抖音直播服务";
    result.notice = result.clubs.count ? @"已取得本次可查询的灯牌。" : @"暂未取得可确认的灯牌，不代表未加入。";
    return result;
}
+ (instancetype)fromProfileResponse:(id)response target:(NSDictionary *)target anchor:(NSDictionary *)anchor error:(NSError **)error {
    id data = DY778FansResponseData(response);
    id raw = DY778FansPresent(data,@[@"user_data",@"userData",@"user"],@"hasUserData");
    if (!raw && DY778FansSamePerson(target,DY778FansPerson(data))) raw=data;
    DY778FansResult *result = raw ? [self fromUser:raw target:target anchor:anchor error:nil] : nil;
    id profile = DY778FansPresent(data,@[@"user_profile",@"userProfile"],@"hasUserProfile");
    id base = DY778FansPresent(profile,@[@"base_info",@"baseInfo"],@"hasBaseInfo") ?: profile;
    NSDictionary *identity = DY778FansPerson(base);
    if (DY778FansSamePerson(target,identity)) {
        NSMutableDictionary *combined = [identity mutableCopy];
        id fans = DY778FansFirst(profile,@[@"fans_club",@"fansClub"]); if (fans) combined[@"fans_club"] = fans;
        id grade = DY778FansFirst(profile,@[@"pay_grade",@"payGrade"]); if (grade) combined[@"pay_grade"] = grade;
        DY778FansResult *card = [self fromUser:combined target:target anchor:anchor error:nil];
        if (!result) result = card;
        else {
            if (!result.level || [result.level isEqual:card.level]) [result mergeGradeFromResult:card];
            NSMutableDictionary *clubs = [NSMutableDictionary dictionary];
            for (NSDictionary *club in [result.clubs arrayByAddingObjectsFromArray:card.clubs ?: @[]]) {
                NSString *key = [club[@"anchorUID"] length] ? club[@"anchorUID"] : [@"name:" stringByAppendingString:club[@"clubName"]];
                clubs[key] = club;
            }
            result.clubs = clubs.allValues;
        }
    }
    if (!result && error) *error = DY778FansError(409,@"暂未取得对应用户的资料，请稍后重试。");
    return result;
}
- (NSString *)shareText {
    NSMutableArray *lines = [NSMutableArray arrayWithObjects:DY778FansPersonName(self.person), [@"UID：" stringByAppendingString:DY778FansString(self.person[@"uid"])], nil];
    if ([self.person[@"handle"] length]) [lines addObject:[@"抖音号：" stringByAppendingString:self.person[@"handle"]]];
    [lines addObject:self.level ? [NSString stringWithFormat:@"消费等级：Lv.%@", self.level] : @"消费等级：未返回"];
    if (self.level) [lines addObject:DY778FansDiamondRangeText(self.minimum,self.maximum)];
    for (NSDictionary *club in self.clubs) {
        NSString *name = [club[@"anchorName"] length] ? club[@"anchorName"] : [club[@"clubName"] length] ? club[@"clubName"] : club[@"anchorUID"];
        [lines addObject:[NSString stringWithFormat:@"%@ · 灯牌 %@", name, club[@"level"] ? [@"Lv." stringByAppendingString:[club[@"level"] stringValue]] : @"未返回"]];
    }
    NSArray *relations = [self.libraryRows sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
        NSComparisonResult order = [@([b[@"clubLevel"] integerValue]) compare:@([a[@"clubLevel"] integerValue])];
        return order == NSOrderedSame ? [DY778FansString(a[@"id"]) compare:DY778FansString(b[@"id"])] : order;
    }];
    for (NSDictionary *row in relations) {
        if (![row[@"state"] isEqual:@"confirmed"]) continue;
        NSMutableArray *details = [NSMutableArray arrayWithObject:DY778FansPersonName(row[@"entry"])];
        if ([row[@"clubState"] isEqual:@"joined"]) {
            [details addObject:row[@"clubLevel"] ? [NSString stringWithFormat:@"灯牌 Lv.%@",row[@"clubLevel"]] : @"已加入粉丝团"];
            [details addObject:[row[@"light"] isEqual:@"lit"] ? @"已点亮" : [row[@"light"] isEqual:@"unlit"] ? @"未点亮" : @"亮灭未确认"];
        }
        if ([row[@"memberState"] isEqual:@"member"]) [details addObject:row[@"memberLevel"] ? [NSString stringWithFormat:@"专属会员 Lv.%@",row[@"memberLevel"]] : @"专属会员"];
        [lines addObject:[details componentsJoinedByString:@" · "]];
    }
    if (self.notice.length) [lines addObject:self.notice];

    NSDateFormatter *format = [NSDateFormatter new]; format.dateFormat = @"yyyy-MM-dd HH:mm:ss";
    if (self.date) [lines addObject:[@"查询时间：" stringByAppendingString:[format stringFromDate:self.date]]];
    return [lines componentsJoinedByString:@"\n"];
}
@end
