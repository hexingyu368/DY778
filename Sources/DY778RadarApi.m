// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778RadarApi.h"
#import "DY778AccountScope.h"
@protocol DY778RadarHostListInitializer <NSObject>
- (instancetype)initWithUserID:(NSString *)uid;
@end
static id DY778RadarLikesManager(NSString *uid) {
    id<DY778RadarHostListInitializer> allocated = [NSClassFromString(@"AWEUserLikesDataManager") alloc];
    if (!DY778RadarHasMethod(allocated, @"initWithUserID:", "@", "@")) return nil;
    @try { return [allocated initWithUserID:uid]; } @catch (__unused NSException *exception) { return nil; }
}
static NSString *DY778RadarOrigin(id raw) {
    NSString *value = [raw isKindOfClass:NSURL.class] ? [raw absoluteString] : DY778RadarString(raw);
    if (!value.length || [value hasPrefix:@"/"]) return nil;
    if (![value containsString:@"://"]) value = [@"https://" stringByAppendingString:value];
    NSURLComponents *parts = [NSURLComponents componentsWithString:value];
    if (![parts.scheme isEqualToString:@"https"] || !parts.host.length || parts.user || parts.password) return nil;
    parts.path = @""; parts.query = nil; parts.fragment = nil;
    return parts.string;
}
static NSString *DY778RadarApiURL(NSString *path) {
    Class domain = NSClassFromString(@"NetworkProviderDomain");
    NSString *origin = DY778RadarOrigin(DY778RadarCall(domain, @"apiDomain", @[])) ?: DY778RadarOrigin(DY778RadarCall(domain, @"apiHost", @[]));
    // 宿主未暴露 API 域名时，回退到收藏接口。
    if (!origin) origin = DY778RadarOrigin(DY778RadarCall(DY778RadarLikesManager(DY778RadarCurrentAccount()), @"likeRequestURL", @[]));
    return [(origin ?: @"https://aweme.snssdk.com") stringByAppendingString:path];
}
static NSString *DY778RadarNativeURL(id raw, NSString *fallbackPath) {
    NSString *value = [raw isKindOfClass:NSURL.class] ? [raw absoluteString] : DY778RadarString(raw);
    NSURL *url = [NSURL URLWithString:value];
    if ([url.scheme isEqualToString:@"https"] && url.host.length) return value;
    return DY778RadarApiURL([value hasPrefix:@"/aweme/"] ? value : fallbackPath);
}
static NSDictionary *DY778RadarPayload(id value) {
    if (![value isKindOfClass:NSDictionary.class]) return nil;
    return [value[@"data"] isKindOfClass:NSDictionary.class] ? value[@"data"] : value;
}
static id DY778RadarContactDatabase(void) {
    Class cls = NSClassFromString(@"AWEIMUserDBManager");
    for (NSString *selector in @[@"sharedInstance", @"defaultManager", @"manager"]) {
        id manager = DY778RadarCall(cls, selector, @[]); if (manager) return manager;
    }
    id center = DY778RadarCall(NSClassFromString(@"HTSServiceCenter"), @"defaultCenter", @[]);
    id manager = cls ? DY778RadarCall(center, @"getService:", @[cls]) : nil;
    if (!manager) { @try { manager = [cls new]; } @catch (__unused NSException *exception) { } }
    return manager;
}
static NSArray *DY778RadarLocalContacts(id database) {
    // 同步的数据库读取在非主线程执行。
    id value = DY778RadarCall(database, @"localContactList", @[]);
    NSArray *empty = [value isKindOfClass:NSArray.class] ? value : nil;
    if (empty.count) return [empty copy];
    if (DY778RadarHasMethod(database, @"localContactListWithReadScene:", "@", "q")) {
        for (NSInteger scene = 0; scene <= 6; scene++) {
            value = DY778RadarCall(database, @"localContactListWithReadScene:", @[@(scene)]);
            if ([value isKindOfClass:NSArray.class]) { empty = value; if (empty.count) return [empty copy]; }
        }
    }
    return empty;
}
static NSArray *DY778RadarFollowedContacts(id database) {
    if (!DY778RadarHasMethod(database, @"fetchFriendAndFollowedUsersWithLimits:readScene:", "@", "qq")) return nil;
    NSArray *empty;
    for (NSNumber *limit in @[@10000, @5000, @2000]) for (NSNumber *scene in @[@0, @1]) {
        id value = DY778RadarCall(database, @"fetchFriendAndFollowedUsersWithLimits:readScene:", @[limit, scene]);
        if ([value isKindOfClass:NSArray.class]) { empty = value; if (empty.count) return [empty copy]; }
    }
    return empty;
}
static NSDictionary *DY778RadarContactPage(NSArray *contacts, NSString *account) {
    NSMutableArray *all = [NSMutableArray array], *friends = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (id user in contacts) {
        NSDictionary *profile = DY778RadarProfile(user);
        if (!profile || [profile[@"uid"] isEqual:account] || [seen containsObject:profile[@"uid"]]) continue;
        if ([DY778RadarCount(DY778RadarRead(user, @"blockStatus")) boolValue]) continue;
        [seen addObject:profile[@"uid"]]; [all addObject:profile];
        // 互关要求 followStatus=2 且 followerStatus=1。
        if ([DY778RadarCount(DY778RadarRead(user, @"followStatus")) integerValue] == 2 &&
            [DY778RadarCount(DY778RadarRead(user, @"followerStatus")) integerValue] == 1) [friends addObject:profile];
    }
    return @{@"contacts": all, @"users": friends};
}
static void DY778RadarLoadContacts(NSString *owner, DY778RadarReply completion) {
    [DY778RadarNetwork.shared perform:@"AWEIMUserDBManager.localContactList" owner:owner start:^dispatch_block_t(DY778RadarReply reply, DY778RadarIsCurrent current) {
        id database = DY778RadarContactDatabase();
        if (!database) { reply(nil, DY778RadarError(503, @"当前抖音版本的联系人服务不可用。")); return nil; }
        NSString *account = DY778RadarCurrentAccount();
        NSUInteger accountGeneration = DY778AccountScopeGeneration();
        BOOL (^ownerMatches)(void) = ^BOOL {
            NSString *databaseOwner = DY778RadarString(DY778RadarRead(database, @"currentDataBaseUid"));
            return databaseOwner.length && [databaseOwner isEqual:account] && DY778AccountScopeMatches(account,accountGeneration);
        };
        if (!ownerMatches()) { reply(nil, DY778RadarError(-999, @"联系人仍在切换账号，请稍后刷新。")); return nil; }
        // 联系人回调只接受一个数组参数。
        void (^finishRead)(id) = ^(id raw) {
            NSArray *snapshot = [raw isKindOfClass:NSArray.class] ? [raw copy] : nil;
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                if (!ownerMatches()) { reply(nil, DY778RadarError(-999, @"联系人读取已暂停。")); return; }
                NSArray *contacts = snapshot.count ? snapshot : (DY778RadarFollowedContacts(database) ?: snapshot);
                NSDictionary *page = contacts && ownerMatches() ? DY778RadarContactPage(contacts, account) : nil;
                reply(page, page ? nil : DY778RadarError(502, @"联系人尚未就绪，可先打开抖音消息页，再返回刷新。"));
            });
        };
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSArray *local = ownerMatches() ? DY778RadarLocalContacts(database) : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!current()) { reply(nil, DY778RadarError(-999, @"联系人读取已暂停。")); return; }
                if (local.count) { finishRead(local); return; }
                if (DY778RadarHasMethod(database, @"localContactListWithReadScene:completion:", "v", "q@")) {
                    DY778RadarCall(database, @"localContactListWithReadScene:completion:", @[@0, [^(id contacts) {
                        dispatch_async(dispatch_get_main_queue(), ^{
                            if (!current()) { reply(nil, DY778RadarError(-999, @"联系人读取已暂停。")); return; }
                            finishRead(contacts ?: local);
                        });
                    } copy]]);
                } else finishRead(local);
            });
        });
        // 取消不得影响宿主共享的数据库服务。
        return nil;
    } completion:completion];
}

@interface DY778RadarLinkResolver : NSObject <NSURLSessionDataDelegate>
@property(nonatomic, copy) DY778RadarReply completion;
@property(nonatomic, copy) DY778RadarIsCurrent current;
@property(nonatomic, strong) NSURLSession *session;
@property(nonatomic, strong) NSURLSessionDataTask *task;
@property(nonatomic) NSUInteger redirects;
- (void)open:(NSURL *)url current:(DY778RadarIsCurrent)current completion:(DY778RadarReply)completion;
- (void)cancel;
@end
@implementation DY778RadarLinkResolver
- (void)open:(NSURL *)url current:(DY778RadarIsCurrent)current completion:(DY778RadarReply)completion {
    self.completion = completion; self.current = current;
    if (!current() || !DY778RadarLookupURLAllowed(url)) { [self finish:nil error:DY778RadarError(-999, @"链接解析已暂停。")]; return; }
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.timeoutIntervalForRequest = 12; config.timeoutIntervalForResource = 14;
    config.HTTPCookieStorage = nil; config.HTTPShouldSetCookies = NO; config.URLCache = nil;
    config.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    self.session = [NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:NSOperationQueue.mainQueue];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPShouldHandleCookies = NO;
    [request setValue:@"Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148" forHTTPHeaderField:@"User-Agent"];
    self.task = [self.session dataTaskWithRequest:request]; [self.task resume];
}
- (void)finish:(NSDictionary *)target error:(NSError *)error {
    DY778RadarReply callback = self.completion;
    if (self.current && !self.current()) { target = nil; error = DY778RadarError(-999, @"链接解析已暂停。"); }
    [self cancel]; if (callback) callback(target, error);
}
- (void)cancel { self.completion = nil; self.current = nil; [self.session invalidateAndCancel]; self.session = nil; self.task = nil; }
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completionHandler {
    NSError *error; NSDictionary *target = DY778RadarLookupURLTarget(request.URL, &error);
    if (!self.completion || !self.current || !self.current()) { completionHandler(nil); [self finish:nil error:DY778RadarError(-999, @"链接解析已暂停。")]; return; }
    if (!target || ++self.redirects > 8) { completionHandler(nil); [self finish:nil error:error ?: DY778RadarError(400, @"分享链接跳转过多，请重新复制主页链接。")]; return; }
    if (target.count) { completionHandler(nil); [self finish:target error:nil]; return; }

    NSMutableURLRequest *next = [NSMutableURLRequest requestWithURL:request.URL]; next.HTTPShouldHandleCookies = NO;
    [next setValue:[request valueForHTTPHeaderField:@"User-Agent"] forHTTPHeaderField:@"User-Agent"];
    completionHandler(next);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler {
    completionHandler(NSURLSessionResponseCancel);
    NSInteger code = [response isKindOfClass:NSHTTPURLResponse.class] ? [(NSHTTPURLResponse *)response statusCode] : 0;
    NSError *error; NSDictionary *target = DY778RadarLookupURLTarget(response.URL, &error);
    if (code < 200 || code >= 400) error = DY778RadarError(code ?: 502, @"分享链接暂不可用，请检查链接后重试。");
    if (!error && !target.count) error = DY778RadarError(404, @"链接未返回用户标识，请从对方主页重新复制分享链接。");
    [self finish:error ? nil : target error:error];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (self.completion) [self finish:nil error:error ?: DY778RadarError(502, @"无法展开主页分享链接。")];
}
@end

static void DY778RadarFetchProfile(NSDictionary *target, NSString *handle, NSString *owner, DY778RadarReply completion) {
    NSString *uid = DY778RadarString(target[@"uid"]), *secUID = DY778RadarString(target[@"secUID"]);
    if ((!uid.length && !secUID.length) || (uid.length && (!DY778RadarIdentifier(uid) || [uid isEqual:@"0"])) ||
        (secUID.length && !DY778RadarLookupSecUIDValid(secUID))) {
        completion(nil, DY778RadarError(400, @"用户标识无效，请重新输入。")); return;
    }
    NSMutableDictionary *params = [@{@"source": @"other_profile"} mutableCopy];
    if (uid.length) params[@"user_id"] = uid;
    if (secUID.length) params[@"sec_user_id"] = secUID;
    [DY778RadarNetwork.shared get:DY778RadarApiURL(@"/aweme/v1/user/profile/other/") parameters:params owner:owner completion:^(id value, NSError *error) {
        NSDictionary *profile = error ? nil : DY778RadarLookupVerify(value, target, handle, &error);
        completion(profile, error);
    }];
}

@interface DY778RadarLookupRequest : NSObject
@property(nonatomic, copy) NSString *account;
@property(nonatomic) NSUInteger accountGeneration;
@property(nonatomic, copy) NSString *owner;
@property(nonatomic, copy) NSString *handle;
@property(nonatomic, copy) NSString *searchID;
@property(nonatomic, copy) DY778RadarReply completion;
@property(nonatomic, strong) id manager;
@property(nonatomic) NSUInteger recognized;
@property(nonatomic) BOOL finished;
- (BOOL)current;
- (void)finish:(id)value error:(NSError *)error;
- (void)profile:(NSDictionary *)target;
- (void)nativePage:(NSUInteger)page;
- (void)rawPage:(NSUInteger)page cursor:(NSNumber *)cursor;
- (void)link:(NSURL *)url;
@end
@implementation DY778RadarLookupRequest
- (BOOL)current {
    return !self.finished && UIApplication.sharedApplication.applicationState == UIApplicationStateActive && DY778AccountScopeMatches(self.account, self.accountGeneration);
}
- (void)finish:(id)value error:(NSError *)error {
    if (self.finished) return;
    if (![self current]) { value = nil; error = DY778RadarError(-999, @"账号或前台状态已变化，请重新查找。"); }
    self.finished = YES; self.manager = nil;
    DY778RadarReply completion = self.completion; self.completion = nil;
    if (completion) completion(error ? nil : value, error);
}
- (void)profile:(NSDictionary *)target {
    if (![self current]) { [self finish:nil error:nil]; return; }
    DY778RadarFetchProfile(target, self.handle, self.owner, ^(id value, NSError *error) { [self finish:value error:error]; });
}
- (void)link:(NSURL *)url {
    if (![self current]) { [self finish:nil error:nil]; return; }
    [DY778RadarNetwork.shared perform:@"DY778Radar.homepageRedirect" owner:self.owner start:^dispatch_block_t(DY778RadarReply reply, DY778RadarIsCurrent current) {
        DY778RadarLinkResolver *resolver = [DY778RadarLinkResolver new];
        [resolver open:url current:current completion:reply];
        return ^{ [resolver cancel]; };
    } completion:^(id target, NSError *error) {
        if (error || ![self current]) { [self finish:nil error:error]; return; }
        [self profile:target];
    }];
}
- (void)nativePage:(NSUInteger)page {
    if (![self current]) { [self finish:nil error:nil]; return; }
    id manager = self.manager; NSString *selector = @"fetchUsersWithKeyword:cursor:isPullToRefresh:completion:";
    if (!(DY778RadarHasMethod(manager, selector, "v", "@@B@") || DY778RadarHasMethod(manager, selector, "v", "@@c@"))) { [self rawPage:0 cursor:@0]; return; }
    NSNumber *cursor = DY778RadarCount(DY778RadarRead(manager, @"cursor")) ?: @0;
    [DY778RadarNetwork.shared perform:@"AWESearchUserManager.fetchUsersWithKeyword" owner:self.owner start:^dispatch_block_t(DY778RadarReply reply, DY778RadarIsCurrent current) {
        if (!page) {
            DY778RadarSet(manager, @"count", @20); DY778RadarSet(manager, @"cursor", @0);
            DY778RadarSet(manager, @"searchSource", @"normal_search"); DY778RadarSet(manager, @"initialSearchSource", @"normal_search");
        }
        __weak id weakManager = manager;

        void (^ready)(id, id) = ^(id users, id rawError) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!current() || ![self current]) { reply(nil, DY778RadarError(-999, @"用户搜索已暂停。")); return; }
                NSError *error = [rawError isKindOfClass:NSError.class] ? rawError : rawError ? DY778RadarError(502, @"抖音搜索回调格式不可识别。") : nil;
                if (error) { reply(nil, error); return; }
                id live = weakManager;
                NSDictionary *parsed = DY778RadarLookupSearchPage(@{@"users":users ?: @[], @"userArray":DY778RadarRead(live, @"userArray") ?: @[]}, self.handle, &error);
                if (error) { reply(nil, error); return; }
                NSMutableDictionary *result = [parsed mutableCopy];
                result[@"more"] = @([DY778RadarRead(live, @"hasMore") boolValue]);
                result[@"cursor"] = DY778RadarCount(DY778RadarRead(live, @"cursor")) ?: @0;
                reply(result, nil);
            });
        };
        DY778RadarCall(manager, selector, @[self.handle, cursor, @(page == 0), ready]);
        return ^{ DY778RadarCall(DY778RadarRead(manager, @"task"), @"cancel", @[]); };
    } completion:^(id result, NSError *error) {
        if (![self current]) { [self finish:nil error:error]; return; }
        if (error) {
            if (DY778RadarLookupNativeFailureRecoverable(error)) [self rawPage:0 cursor:@0];
            else [self finish:nil error:error];
            return;
        }
        self.recognized += [result[@"count"] unsignedIntegerValue];
        NSDictionary *profile = result[@"profile"];
        if (DY778RadarIdentifier(profile[@"uid"])) { [self profile:profile]; return; }
        if (page < 2 && [result[@"more"] boolValue] && [result[@"cursor"] longLongValue] > cursor.longLongValue) { [self nativePage:page + 1]; return; }
        [self rawPage:0 cursor:@0];
    }];
}
- (void)rawPage:(NSUInteger)page cursor:(NSNumber *)cursor {
    if (![self current]) { [self finish:nil error:nil]; return; }
    NSDictionary *params = DY778RadarLookupCachalotParameters(self.handle, cursor, self.searchID);
    NSString *url = DY778RadarApiURL(DY778RadarLookupCachalotPath);
    [DY778RadarNetwork.shared get:url parameters:params owner:self.owner completion:^(id value, NSError *error) {
        if (error || ![self current]) { [self finish:nil error:error]; return; }
        NSDictionary *parsed = DY778RadarLookupSearchPage(value, self.handle, &error);
        if (error) { [self finish:nil error:error]; return; }
        self.recognized += [parsed[@"count"] unsignedIntegerValue];
        NSDictionary *profile = parsed[@"profile"];
        if (DY778RadarIdentifier(profile[@"uid"])) { [self profile:profile]; return; }
        NSDictionary *pagination = DY778RadarLookupPagination(value); NSNumber *next = pagination[@"cursor"];
        if ([pagination[@"searchID"] length]) self.searchID = pagination[@"searchID"];
        if (page < 2 && [pagination[@"more"] boolValue] && next.longLongValue > cursor.longLongValue) { [self rawPage:page + 1 cursor:next]; return; }
        [self finish:nil error:DY778RadarError(self.recognized ? 404 : 502, self.recognized ? @"搜索结果中未匹配到完整抖音号，可改用用户 UID 或主页分享链接。" : @"抖音搜索暂未返回可核对的用户资料，可改用用户 UID 或主页分享链接。")];
    }];
}
@end
@implementation DY778RadarApi
+ (void)profile:(NSDictionary *)target owner:(NSString *)owner completion:(DY778RadarReply)completion {
    DY778RadarFetchProfile(target, nil, owner, completion);
}
+ (void)resolveHandle:(NSString *)handle owner:(NSString *)owner completion:(DY778RadarReply)completion {
    [self resolveInput:handle mode:DY778RadarLookupHandle owner:owner completion:completion];
}
+ (void)resolveInput:(NSString *)input mode:(DY778RadarLookupMode)mode owner:(NSString *)owner completion:(DY778RadarReply)completion {
    DY778RadarLookupRequest *request = [DY778RadarLookupRequest new];
    request.account = DY778RadarCurrentAccount(); request.accountGeneration = DY778AccountScopeGeneration();
    request.owner = owner; request.completion = completion;
    NSError *error; NSDictionary *parsed = DY778RadarLookupParse(input, mode, &error);
    if (!parsed || ![request current]) { [request finish:nil error:error]; return; }
    if (mode == DY778RadarLookupHandle) {
        request.handle = parsed[@"handle"];
        @try { request.manager = [NSClassFromString(@"AWESearchUserManager") new]; } @catch (__unused NSException *exception) { }
        [request nativePage:0];
    } else if (parsed[@"uid"] || parsed[@"secUID"]) [request profile:parsed];
    else [request link:[NSURL URLWithString:parsed[@"url"]]];
}
+ (void)friendsForOwner:(NSString *)owner completion:(DY778RadarReply)completion {
    DY778RadarLoadContacts(owner, ^(id page, NSError *error) { completion(error ? nil : page[@"users"], error); });
}
+ (void)likes:(NSDictionary *)target cursor:(NSNumber *)cursor owner:(NSString *)owner completion:(DY778RadarReply)completion {
    if (!DY778RadarIdentifier(target[@"uid"])) { completion(nil, DY778RadarError(400, @"账号标识无效，请重新添加。")); return; }
    id manager = DY778RadarLikesManager(target[@"uid"]);
    DY778RadarSet(manager, @"pageSize", @30); DY778RadarSet(manager, @"count", @30);
    DY778RadarSet(manager, @"maxCursor", cursor); DY778RadarSet(manager, @"minCursor", @0);
    NSString *url = DY778RadarNativeURL(DY778RadarCall(manager, @"likeRequestURL", @[]), @"/aweme/v1/aweme/favorite/");
    id native = DY778RadarCall(manager, @"paramsIsRefresh:", @[@(cursor.longLongValue == 0)]);
    NSMutableDictionary *params = [native isKindOfClass:NSDictionary.class] ? [native mutableCopy] : [NSMutableDictionary dictionary];
    params[@"user_id"] = target[@"uid"]; params[@"count"] = @30; params[@"max_cursor"] = cursor; params[@"min_cursor"] = @0;
    if (DY778RadarString(target[@"secUID"]).length) params[@"sec_user_id"] = target[@"secUID"];
    [DY778RadarNetwork.shared get:url parameters:params owner:owner completion:^(id value, NSError *error) {
        NSDictionary *payload = DY778RadarPayload(value);
        id list = DY778RadarFirst(payload, @[@"aweme_list", @"awemes"]);
        if (error || ![list isKindOfClass:NSArray.class]) { completion(nil, error ?: DY778RadarError(502, @"喜欢列表暂不可读，保留上次记录。")); return; }
        NSMutableArray *videos = [NSMutableArray array]; NSMutableSet *ids = [NSMutableSet set];
        for (id raw in list) {
            NSDictionary *video = DY778RadarVideo(raw);
            if (!video) { completion(nil, DY778RadarError(502, @"喜欢作品资料不完整，保留上次基线。")); return; }
            if (![ids containsObject:video[@"id"]]) { [ids addObject:video[@"id"]]; [videos addObject:video]; }
        }
        NSNumber *next = DY778RadarCount(payload[@"max_cursor"]), *hasMore = DY778RadarCount(payload[@"has_more"]);
        if (!hasMore || (hasMore.boolValue && (!next || [next isEqual:cursor]))) {
            completion(nil, DY778RadarError(502, @"喜欢列表分页暂不可用，保留上次基线。")); return;
        }
        completion(@{@"videos": videos, @"cursor": next ?: cursor, @"more": @(hasMore.boolValue)}, nil);
    }];
}
@end
