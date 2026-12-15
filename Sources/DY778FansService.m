// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778FansService.h"
#import "DY778FansPolicy.h"
#import "DY778FansWeb.h"
#import "DY778FansPrivate.h"
#import "DY778AccountScope.h"
#import "DY778RadarLookup.h"
#import <UIKit/UIKit.h>

static void DY778FansCancelNative(id native) {
    id pool=DY778FansRead(native,@"requestPool");
    if ([pool isKindOfClass:NSDictionary.class]) for (id request in [[pool allValues] copy]) {
        DY778FansCall(request,@"cancel",@[]); DY778FansCall(DY778FansRead(request,@"task"),@"cancel",@[]);
    }
}

static NSString *DY778FansAPIOrigin(void) {
    Class provider = NSClassFromString(@"NetworkProviderDomain");
    for (NSString *selector in @[@"apiDomain", @"apiHost"]) {
        id raw = DY778FansCall(provider, selector, @[]);
        NSString *text = [raw isKindOfClass:NSURL.class] ? [raw absoluteString] : DY778FansString(raw);
        if (!text.length) continue;
        if (![text containsString:@"://"]) text = [@"https://" stringByAppendingString:text];
        NSURLComponents *parts = [NSURLComponents componentsWithString:text];
        if (![parts.scheme.lowercaseString isEqual:@"https"] || !parts.host.length || parts.user.length || parts.password.length) continue;
        parts.path = @""; parts.query = nil; parts.fragment = nil; return parts.string;
    }
    return DY778FansPrivate(DY778FansAppOrigin);
}

static BOOL DY778FansSearchRiskMessage(id raw) {
    if (![raw isKindOfClass:NSString.class]) return NO;
    NSString *text = [raw lowercaseString];
    for (NSString *marker in @[@"too many requests", @"rate limit", @"rate_limit", @"risk control", @"risk_control", @"操作频繁", @"操作过于频繁", @"请求频繁", @"请求过于频繁", @"搜索频繁", @"搜索过于频繁", @"访问频繁", @"访问过于频繁", @"触发风控", @"风控限制", @"请完成验证", @"需要验证码"]) {
        if ([text containsString:marker]) return YES;
    }
    return NO;
}
static NSInteger DY778FansSearchStatus(id raw) {
    if ([raw isKindOfClass:NSNumber.class]) return [raw integerValue];
    if (![raw isKindOfClass:NSString.class]) return 0;
    NSScanner *scanner = [NSScanner scannerWithString:raw]; NSInteger code = 0;
    return [scanner scanInteger:&code] && scanner.isAtEnd ? code : 0;
}
static NSError *DY778FansSearchFailure(id response, NSError *error) {
    BOOL limited = NO;
    NSInteger blocking = 0;
    NSError *failure = error;

    id data = DY778FansRead(response,@"data");
    for (id envelope in @[response ?: NSNull.null, data ?: NSNull.null]) {
        if (![envelope isKindOfClass:NSDictionary.class]) continue;
        NSInteger status = DY778FansSearchStatus(DY778FansFirst(envelope,@[@"status_code",@"statusCode",@"httpStatus"]));
        if (!status) continue;
        if (!failure) failure = DY778FansError(status,@"搜索暂未完成，请稍后重试。");
        if (status == 429) limited = YES;
        if (status == 401 || status == 403 || status == 20003 || status == -999) blocking = status;
        for (NSString *key in @[@"status_msg",@"statusMsg",@"message",@"error_msg",@"description"])
            if (DY778FansSearchRiskMessage(envelope[key])) limited = YES;
    }
    NSError *nested = error;
    for (NSUInteger depth = 0; nested && depth < 4; depth++) {
        for (id raw in @[@(nested.code), nested.userInfo[@"status_code"] ?: @0, nested.userInfo[@"statusCode"] ?: @0, nested.userInfo[@"httpStatus"] ?: @0]) {
            NSInteger code = DY778FansSearchStatus(raw);
            if (code == 429) limited = YES;
            if (code == 401 || code == 403 || code == 20003 || code == -999) blocking = code;
        }
        for (NSString *key in @[NSLocalizedDescriptionKey,NSLocalizedFailureReasonErrorKey,@"status_msg",@"statusMsg",@"message",@"error_msg"])
            if (DY778FansSearchRiskMessage(nested.userInfo[key])) limited = YES;
        id underlying = nested.userInfo[NSUnderlyingErrorKey];
        nested = [underlying isKindOfClass:NSError.class] ? underlying : nil;
    }
    if (limited || blocking) {
        NSInteger code = limited ? 429 : blocking;
        NSMutableDictionary *info = [@{NSLocalizedDescriptionKey:limited ? @"搜索频率受限，请等待 30 秒后重试，或使用 UID / 主页链接。" : @"搜索未获通过，请确认登录状态后重试。"} mutableCopy];
        if (limited) info[@"DY778FansSearchBackoff"] = @YES;
        if (error) info[NSUnderlyingErrorKey] = error;
        return [NSError errorWithDomain:@"DY778Fans" code:code userInfo:info];
    }
    return failure;
}
static NSString *DY778FansSearchBackoffAccount;
static NSUInteger DY778FansSearchBackoffGeneration;
static NSTimeInterval DY778FansSearchBackoffUntil;
static NSError *DY778FansSearchBackoff(NSString *account, NSUInteger generation, NSError *error) {
    @synchronized (DY778FansService.class) {
        if (![account isEqual:DY778FansSearchBackoffAccount] || generation != DY778FansSearchBackoffGeneration) {
            DY778FansSearchBackoffAccount = [account copy];
            DY778FansSearchBackoffGeneration = generation;
            DY778FansSearchBackoffUntil = 0;
        }
        NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
        if (error.code == 429) DY778FansSearchBackoffUntil = now + 30.0;
        if (error.code == -999 || error.code == 401 || error.code == 403 || error.code == 20003) return error;
        if (DY778FansSearchBackoffUntil > now) return error.code == 429 ? error : [NSError errorWithDomain:@"DY778Fans" code:429 userInfo:@{NSLocalizedDescriptionKey:@"搜索正在短暂退避，请稍后重试，或使用 UID / 主页链接。",@"DY778FansSearchBackoff":@YES}];
    }
    return nil;
}

static NSMutableDictionary *DY778FansProfiles;
static NSString *DY778FansProfilesAccount;
static NSMutableDictionary *DY778FansProfileStore(void) {
    NSString *account = DY778FansAccount() ?: @"";
    if (!DY778FansProfiles || ![account isEqual:DY778FansProfilesAccount]) { DY778FansProfiles = [NSMutableDictionary dictionary]; DY778FansProfilesAccount = account; }
    return DY778FansProfiles;
}
static NSDictionary *DY778FansCachedProfile(NSDictionary *person) {
    NSDictionary *cached = DY778FansProfileStore()[DY778FansString(person[@"uid"])] ?: DY778FansProfileStore()[DY778FansString(person[@"secUID"])];
    return cached && NSDate.date.timeIntervalSince1970 - [cached[@"time"] doubleValue] < 120 && DY778FansSamePerson(person,cached[@"person"]) ? cached[@"person"] : nil;
}
static void DY778FansCacheProfile(NSDictionary *person) {
    NSMutableDictionary *store = DY778FansProfileStore(); if (store.count >= 160) [store removeAllObjects];
    NSDictionary *record = @{@"person":person,@"time":@(NSDate.date.timeIntervalSince1970)};
    if (DY778FansUID(person[@"uid"])) store[person[@"uid"]] = record;
    if (DY778FansSecUID(person[@"secUID"])) store[person[@"secUID"]] = record;
}

static NSMutableDictionary *DY778FansLevels;
static NSString *DY778FansLevelsAccount;
static NSUInteger DY778FansLevelsGeneration;
static NSMutableDictionary *DY778FansLevelStore(void) {
    NSString *account=DY778FansAccount() ?: @"";
    NSUInteger generation=DY778AccountScopeGeneration();
    if (!DY778FansLevels || ![account isEqual:DY778FansLevelsAccount] || generation!=DY778FansLevelsGeneration) {
        DY778FansLevels=[NSMutableDictionary new]; DY778FansLevelsAccount=account; DY778FansLevelsGeneration=generation;
    }
    return DY778FansLevels;
}
NSDictionary *DY778FansCachedGrade(NSDictionary *person) {
    NSDictionary *record=DY778FansLevelStore()[DY778FansString(person[@"uid"])] ?: DY778FansLevelStore()[DY778FansString(person[@"secUID"])];
    return [record[@"expires"] doubleValue]>NSDate.date.timeIntervalSince1970 && DY778FansSamePerson(person,record[@"person"]) ? record : nil;
}
NSNumber *DY778FansCachedLevel(NSDictionary *person) { return DY778FansCachedGrade(person)[@"level"]; }
static void DY778FansStoreGrade(NSDictionary *person,NSNumber *level,NSNumber *minimum,NSNumber *maximum,BOOL rangeRead) {
    level=DY778FansInteger(level);
    minimum=DY778FansInteger(minimum); maximum=DY778FansInteger(maximum);
    if (!person || !level || level.integerValue>1000 || !DY778FansUID(DY778FansAccount())) return;
    if (minimum && maximum && maximum.longLongValue<=minimum.longLongValue) { minimum=nil; maximum=nil; }
    NSDictionary *previous=DY778FansCachedGrade(person);
    NSMutableDictionary *store=DY778FansLevelStore(); if (store.count>192) [store removeAllObjects];
    NSMutableDictionary *identity=[previous[@"person"] mutableCopy] ?: [NSMutableDictionary new];
    for (NSString *key in person) if (DY778FansString(person[key]).length) identity[key]=person[key];
    NSMutableDictionary *record=[@{@"person":[identity copy],@"level":level,@"expires":@(NSDate.date.timeIntervalSince1970+120)} mutableCopy];
    if ([level isEqual:previous[@"level"]]) {
        for (NSString *key in @[@"minimum",@"maximum",@"rangeRead"]) if (previous[key]) record[key]=previous[key];
    }
    if (rangeRead) record[@"rangeRead"]=@YES;
    if (minimum || maximum) {
        NSNumber *combinedMinimum=minimum ?: record[@"minimum"],*combinedMaximum=maximum ?: record[@"maximum"];
        if (combinedMinimum && combinedMaximum && combinedMaximum.longLongValue<=combinedMinimum.longLongValue) {
            [record removeObjectForKey:@"minimum"]; [record removeObjectForKey:@"maximum"];
        }
        if (minimum) record[@"minimum"]=minimum;
        if (maximum) record[@"maximum"]=maximum;
    }
    NSDictionary *snapshot=[record copy];
    if (DY778FansUID(identity[@"uid"])) store[identity[@"uid"]]=snapshot;
    if (DY778FansSecUID(identity[@"secUID"])) store[identity[@"secUID"]]=snapshot;
}
void DY778FansCacheLevel(NSDictionary *person,NSNumber *level) { DY778FansStoreGrade(person,level,nil,nil,NO); }
static void DY778FansCacheGrade(DY778FansResult *result) { DY778FansStoreGrade(result.person,result.level,result.minimum,result.maximum,YES); }

@interface DY778FansRedirector : NSObject <NSURLSessionDataDelegate>
@property(nonatomic, copy) DY778FansReply completion;
@property(nonatomic, strong) NSURLSession *session;
@property(nonatomic, strong) NSURLSessionDataTask *task;
@property(nonatomic) NSUInteger redirects;
- (void)open:(NSURL *)url completion:(DY778FansReply)completion;
- (void)cancel;
@end
@implementation DY778FansRedirector
- (void)open:(NSURL *)url completion:(DY778FansReply)completion {
    self.completion = completion;
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.timeoutIntervalForRequest = 12; config.timeoutIntervalForResource = 18;
    config.HTTPCookieStorage = nil; config.URLCache = nil;
    self.session = [NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:NSOperationQueue.mainQueue];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    [request setValue:@"Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148" forHTTPHeaderField:@"User-Agent"];
    self.task = [self.session dataTaskWithRequest:request]; [self.task resume];
}
- (void)finish:(NSURL *)url error:(NSError *)error {
    DY778FansReply callback = self.completion; self.completion = nil;
    [self.session invalidateAndCancel]; self.session = nil; self.task = nil;
    if (callback) callback(url, error);
}
- (void)cancel { self.completion = nil; [self.session invalidateAndCancel]; self.session = nil; self.task = nil; }
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completionHandler {
    if (!DY778FansShareURL(request.URL) || ++self.redirects > 8) {
        completionHandler(nil); [self finish:nil error:DY778FansError(400, @"分享链接跳转异常，请重新复制链接。")]; return;
    }
    NSDictionary *parsed = DY778FansParseInput(request.URL.absoluteString, DY778FansInputAutomatic, nil);
    if (parsed && ![parsed[@"kind"] isEqual:@"url"]) { completionHandler(nil); [self finish:request.URL error:nil]; return; }
    completionHandler(request);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler {
    completionHandler(NSURLSessionResponseCancel);
    NSInteger code = [response isKindOfClass:NSHTTPURLResponse.class] ? [(NSHTTPURLResponse *)response statusCode] : 0;
    if (code >= 400) [self finish:nil error:DY778FansError(code, @"分享链接暂不可用，请检查链接后重试。")];
    else [self finish:response.URL error:nil];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (self.completion) [self finish:nil error:error ?: DY778FansError(502, @"无法展开分享链接。")];
}
@end

@interface DY778FansService ()
@property(nonatomic, copy) NSString *account;
@property(nonatomic, copy) DY778FansReply terminal;
@property(nonatomic, strong) id task;
@property(nonatomic, strong) id native;
@property(nonatomic, strong) id search;
@property(nonatomic, strong) NSMutableDictionary *searchCandidates;
@property(nonatomic, strong) NSTimer *deadline;
@property(nonatomic, strong) DY778FansRedirector *redirector;
@property(nonatomic, strong) DY778FansWebClient *web;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) NSUInteger operation;
@property(nonatomic) NSUInteger accountGeneration;
@property(nonatomic, strong) DY778FansResult *libraryResult;
@property(nonatomic, copy) NSArray<NSDictionary *> *libraryEntries;
@property(nonatomic, strong) NSMutableArray<NSDictionary *> *libraryRows;
@property(nonatomic, copy) BOOL (^enabledCheck)(void);
@end

@implementation DY778FansService
- (instancetype)init {
    if ((self = [super init])) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(background) name:UIApplicationDidEnterBackgroundNotification object:nil];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(accountChanged) name:DY778AccountScopeChangedNotification object:nil];
    }
    return self;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; [self.web cancel]; [self.deadline invalidate]; [self.redirector cancel]; DY778FansCall(self.task, @"cancel", @[]); DY778FansCancelNative(self.native); DY778FansCall(DY778FansRead(self.search,@"task"),@"cancel",@[]); }
- (void)background { if (self.terminal) [self finish:nil error:DY778FansError(-999, @"查询已暂停，返回后可重新查询。")]; }
- (void)accountChanged { if (self.terminal && !DY778AccountScopeMatches(self.account,self.accountGeneration)) [self finish:nil error:DY778FansError(-999,@"账号已变化，请重新查询。")]; }
- (void)cancel {
    self.generation++; self.operation++; [self.web cancel]; self.web = nil;
    [self.deadline invalidate]; self.deadline = nil; [self.redirector cancel]; self.redirector = nil;
    DY778FansCall(self.task, @"cancel", @[]); self.task = nil;
    DY778FansCall(DY778FansRead(self.search, @"task"), @"cancel", @[]); self.search = nil; self.searchCandidates = nil;
    DY778FansCancelNative(self.native);
    self.native = nil; self.terminal = nil; self.enabledCheck = nil;
    self.libraryResult = nil; self.libraryEntries = nil; self.libraryRows = nil;
}
- (void)finish:(id)value error:(NSError *)error {
    DY778FansReply completion = self.terminal;
    [self cancel];
    if (completion) completion(value, error);
}
- (BOOL)prepare:(DY778FansReply)completion { return [self prepare:completion enabled:^{ return DY778FansEnabled(@"DY778FansC.Enabled"); }]; }
- (BOOL)prepare:(DY778FansReply)completion enabled:(BOOL (^)(void))enabled {
    if (!self.backgroundWork) [NSNotificationCenter.defaultCenter postNotificationName:@"DY778FansInteractiveWork" object:self];
    [self cancel]; self.terminal = completion; self.account = DY778FansAccount(); self.enabledCheck = enabled;
    self.accountGeneration = DY778AccountScopeGeneration();
    if (!enabled || !enabled()) { [self finish:nil error:DY778FansError(403, @"请先在 DY778 设置中开启星牌查询。")]; return NO; }
    if (!DY778FansUID(self.account)) { [self finish:nil error:DY778FansError(401, @"请先登录抖音，再进行查询。")]; return NO; }
    if (!DY778AccountScopeMatches(self.account,self.accountGeneration)) { [self finish:nil error:DY778FansError(401,@"请等待账号登录完成后重试。")]; return NO; }
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) { [self background]; return NO; }
    return YES;
}
- (void)stage:(NSString *)name start:(void (^)(DY778FansReply))start reply:(DY778FansReply)reply {
    if (!self.terminal) return;
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) { [self background]; return; }
    if (!DY778AccountScopeMatches(self.account,self.accountGeneration) || !self.enabledCheck || !self.enabledCheck()) { [self finish:nil error:DY778FansError(-999,@"账号或设置已变化，请重新查询。")]; return; }
    NSUInteger generation = self.generation, operation = ++self.operation;
    [self.deadline invalidate]; self.deadline = nil;
    if (self.progress) self.progress(name);
    if (!DY778FansCallbackCurrent(generation,self.generation,operation,self.operation,self.terminal != nil)) return;
    __weak typeof(self) weakSelf = self;
    DY778FansReply receive = ^(id value, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            DY778FansService *self = weakSelf;
            if (!self || !DY778FansCallbackCurrent(generation, self.generation, operation, self.operation, self.terminal != nil)) return;
            self.operation++; [self.deadline invalidate]; self.deadline = nil; self.task = nil; self.native = nil;
            if (!DY778AccountScopeMatches(self.account,self.accountGeneration) || ![self.account isEqual:DY778FansAccount()] || !self.enabledCheck || !self.enabledCheck()) { [self finish:nil error:DY778FansError(-999, @"账号或设置已变化，请重新查询。")]; return; }
            reply(value, error);
        });
    };
    self.deadline = [NSTimer timerWithTimeInterval:self.libraryResult ? 8 : 18 repeats:NO block:^(NSTimer *timer) {
        DY778FansService *self = weakSelf;
        if (!self || !DY778FansCallbackCurrent(generation,self.generation,operation,self.operation,self.terminal!=nil)) return;
        DY778FansCall(self.task, @"cancel", @[]); [self.redirector cancel]; [self.web cancel];
        DY778FansCancelNative(self.native); DY778FansCall(DY778FansRead(self.search,@"task"),@"cancel",@[]);
        receive(nil, DY778FansError(408, @"请求超时，请稍后重试。"));
    }];
    [[NSRunLoop mainRunLoop] addTimer:self.deadline forMode:NSRunLoopCommonModes];
    @try { start(receive); }
    @catch (__unused NSException *exception) { receive(nil, DY778FansError(503, @"当前版本的数据服务暂不可用。")); }
}
- (void)get:(NSString *)path params:(NSDictionary *)params reply:(DY778FansReply)reply {
    [self getURL:[DY778FansAPIOrigin() stringByAppendingString:path] params:params progress:@"正在读取用户资料…" reply:reply];
}
- (void)getURL:(NSString *)url params:(NSDictionary *)params progress:(NSString *)progress reply:(DY778FansReply)reply {
    [self stage:progress start:^(DY778FansReply receive) {
        Class network = NSClassFromString(@"AWENetworkService");
        if (!DY778FansHas(network, @"getWithURLString:params:timeout:completion:", "@", "@@d@")) { receive(nil, DY778FansError(503, @"当前抖音版本不支持资料查询。")); return; }
        void (^callback)(id, NSError *) = ^(id value, NSError *error) {
            if (!error) {
                NSNumber *status = DY778FansInteger(DY778FansFirst(value, @[@"status_code", @"statusCode"]));
                if (status.longLongValue != 0) error = DY778FansError(status.integerValue, @"抖音暂未返回可用资料，请稍后重试。");
                if (!value || value == NSNull.null) error = DY778FansError(502, @"抖音返回了空数据。");
            }
            receive(value, error);
        };
        self.task = DY778FansCall(network, @"getWithURLString:params:timeout:completion:", @[url, params, @14.0, callback]);
    } reply:reply];
}
- (void)resolveParsed:(NSDictionary *)parsed completion:(DY778FansReply)completion {
    NSString *kind = parsed[@"kind"], *value = parsed[@"value"];
    if ([kind isEqual:@"url"]) {
        [self stage:@"正在展开分享链接…" start:^(DY778FansReply receive) {
            self.redirector = [DY778FansRedirector new]; [self.redirector open:[NSURL URLWithString:value] completion:receive];
        } reply:^(NSURL *url, NSError *error) {
            self.redirector = nil;
            NSDictionary *next = url ? DY778FansParseInput(url.absoluteString, DY778FansInputAutomatic, nil) : nil;
            if (error || !next || [next[@"kind"] isEqual:@"url"]) { completion(nil, error ?: DY778FansError(404, @"链接中没有可识别的作者或作品，请重新复制分享链接。")); return; }
            [self resolveParsed:next completion:completion];
        }]; return;
    }
    if ([kind isEqual:@"handle"]) {
        if ([self stopSearchForError:nil completion:completion]) return;
        self.searchCandidates = [NSMutableDictionary dictionary];
        [self web:@"lookup" params:@{@"unique_id":value} reply:^(id response,NSError *error) {
            error = DY778FansSearchFailure(response,error);
            if ([self stopSearchForError:error completion:completion]) return;
            if (!error && [self acceptSearch:response handle:value completion:completion]) return;
            self.search = [NSClassFromString(@"AWESearchUserManager") new];
            if (!DY778FansHas(self.search, @"fetchUsersWithKeyword:cursor:isPullToRefresh:completion:", "v", "@@B@")) { [self searchWeb:value route:0 cursor:@0 page:0 completion:completion]; return; }
            DY778FansSet(self.search,@"count",@30); DY778FansSet(self.search,@"cursor",@0); DY778FansSet(self.search,@"searchSource",@"normal_search"); DY778FansSet(self.search,@"initialSearchSource",@"normal_search");
            [self searchHandle:value cursor:@0 page:0 completion:completion];
        }]; return;
    }
    if ([kind isEqual:@"video"]) {
        [self get:DY778FansPrivate(DY778FansVideoPath) params:@{@"aweme_id": value} reply:^(id response, NSError *error) {
            id video = DY778FansFirst(response, @[@"aweme_detail", @"awemeDetail"]);
            NSDictionary *person = DY778FansPerson(DY778FansRead(video, @"author"));
            completion(person, error ?: (person ? nil : DY778FansError(404, @"作品不可用或未返回作者信息。")));
        }]; return;
    }
    NSDictionary *expected = @{[kind isEqual:@"uid"] ? @"uid" : @"secUID":value};
    [self loadAnchor:expected completion:completion];
}
- (BOOL)stopSearchForError:(NSError *)error completion:(DY778FansReply)completion {
    if (self.backgroundWork) {
        completion(nil,DY778FansError(409,@"自动任务不会搜索抖音号，请在星牌查询中手动确认账号。"));
        return YES;
    }
    NSError *blocked = DY778FansSearchBackoff(self.account,self.accountGeneration,error);
    if (!blocked) return NO;

    completion(nil,blocked);
    return YES;
}
- (BOOL)acceptSearch:(id)value handle:(NSString *)handle completion:(DY778FansReply)completion {
    NSMutableDictionary *matches = [NSMutableDictionary dictionary];
    for (NSDictionary *entry in DY778FansSearchPeople(value)) {
        NSDictionary *person = entry[@"person"]; NSString *key = [person[@"uid"] length] ? person[@"uid"] : person[@"secUID"];
        if (!key.length) continue;
        if (self.searchCandidates.count < 60 || self.searchCandidates[key]) self.searchCandidates[key] = person;
        if (DY778FansHandleMatches(entry[@"raw"],handle)) matches[key] = person;
    }
    if (matches.count == 1) { [self loadAnchor:matches.allValues.firstObject completion:completion]; return YES; }
    if (matches.count > 1) { completion(nil,[NSError errorWithDomain:@"DY778Fans" code:300 userInfo:@{NSLocalizedDescriptionKey:@"请选择要查询的账号。",@"DY778FansCandidates":matches.allValues}]); return YES; }
    return NO;
}
- (void)finishSearch:(DY778FansReply)completion error:(NSError *)error {
    if (self.searchCandidates.count) {
        NSArray *people = [self.searchCandidates.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) { return [DY778FansPersonName(a) compare:DY778FansPersonName(b)]; }];
        completion(nil,[NSError errorWithDomain:@"DY778Fans" code:300 userInfo:@{NSLocalizedDescriptionKey:@"请选择对应账号，确认头像与抖音号后继续。",@"DY778FansCandidates":people}]);
    } else completion(nil,error ?: DY778FansError(404,@"未匹配到该抖音号，请核对后重试；数字 UID 请使用 UID 模式。"));
}
- (void)searchHandle:(NSString *)handle cursor:(id)cursor page:(NSUInteger)page completion:(DY778FansReply)completion {
    if ([self stopSearchForError:nil completion:completion]) return;
    [self stage:@"正在匹配抖音号…" start:^(DY778FansReply receive) {
        void (^callback)(id,NSError *) = ^(id users,NSError *error) { receive(users,error); };
        DY778FansCall(self.search,@"fetchUsersWithKeyword:cursor:isPullToRefresh:completion:",@[handle,cursor,@(page == 0),callback]);
    } reply:^(id value,NSError *error) {
        error = DY778FansSearchFailure(value,error);
        if ([self stopSearchForError:error completion:completion]) return;
        if (!error && [self acceptSearch:value handle:handle completion:completion]) return;
        id data = DY778FansRead(value,@"data");
        id next = DY778FansRead(value,@"cursor") ?: DY778FansRead(data,@"cursor") ?: DY778FansRead(self.search,@"cursor");
        id more = DY778FansRead(value,@"has_more") ?: DY778FansRead(data,@"has_more") ?: DY778FansRead(self.search,@"hasMore");
        if (!error && page < 2 && [more boolValue] && [DY778FansInteger(next) longLongValue] > [DY778FansInteger(cursor) longLongValue]) {
            NSUInteger generation = self.generation;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(2.0*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                if (self.terminal && self.generation == generation) [self searchHandle:handle cursor:next page:page+1 completion:completion];
            }); return;
        }
        [self searchWeb:handle route:0 cursor:@0 page:0 completion:completion];
    }];
}
- (void)searchWeb:(NSString *)handle route:(NSUInteger)route cursor:(NSNumber *)cursor page:(NSUInteger)page completion:(DY778FansReply)completion {
    if ([self stopSearchForError:nil completion:completion]) return;
    if (route >= 2) { [self finishSearch:completion error:nil]; return; }
    NSDictionary *params = @{@"keyword":handle,@"search_id":[NSUUID.UUID.UUIDString stringByReplacingOccurrencesOfString:@"-" withString:@""],@"search_channel":route == 0 ? @"aweme_user" : @"aweme_user_web",@"search_type":@"1",@"offset":cursor.stringValue,@"count":@"20",@"sort_type":@"0",@"publish_time":@"0",@"search_source":@"normal_search",@"query_correct_type":@"1",@"is_filter_search":@"0",@"pc_search_type":@"1",@"from_group_id":@"",@"need_filter_settings":@"1",@"list_type":@"single"};
    [self web:route == 0 ? @"search" : @"discover" params:params reply:^(id value,NSError *error) {
        error = DY778FansSearchFailure(value,error);
        if ([self stopSearchForError:error completion:completion]) return;
        if (!error && [self acceptSearch:value handle:handle completion:completion]) return;
        id data = DY778FansRead(value,@"data"); NSNumber *next = DY778FansInteger(DY778FansRead(value,@"cursor") ?: DY778FansRead(data,@"cursor"));
        BOOL more = [(DY778FansRead(value,@"has_more") ?: DY778FansRead(data,@"has_more")) boolValue];
        if (!error && page < 2 && more && next.longLongValue > cursor.longLongValue) {
            NSUInteger generation = self.generation;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(2.0*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                if (self.terminal && self.generation == generation) [self searchWeb:handle route:route cursor:next page:page+1 completion:completion];
            }); return;
        }
        if (route == 1) { [self finishSearch:completion error:error]; return; }
        [self searchWeb:handle route:route+1 cursor:@0 page:0 completion:completion];
    }];
}
- (void)resolveInput:(NSString *)input mode:(DY778FansInputMode)mode completion:(DY778FansReply)completion {
    if (![self prepare:completion]) return;
    NSError *error; NSDictionary *parsed = DY778FansParseInput(input, mode, &error);
    if (!parsed) { [self finish:nil error:error]; return; }
    [self resolveParsed:parsed completion:^(id person,NSError *failure) { if (failure) [self finish:nil error:failure]; else [self loadAnchor:person completion:^(id complete,NSError *error) { [self finish:complete error:error]; }]; }];
}
- (void)resolveProfileInput:(NSString *)input enabled:(BOOL (^)(void))enabled completion:(DY778FansReply)completion {
    if (![self prepare:completion enabled:enabled]) return;
    NSError *error = nil; NSDictionary *parsed = DY778FansParseInput(input,DY778FansInputAutomatic,&error);
    if (!parsed) { [self finish:nil error:error]; return; }
    [self resolveParsed:parsed completion:^(id person,NSError *failure) { if (failure) [self finish:nil error:failure]; else [self loadAnchor:person completion:^(id complete,NSError *error) { [self finish:complete error:error]; }]; }];
}
- (void)queryInput:(NSString *)input mode:(DY778FansInputMode)mode target:(NSDictionary *)target anchor:(NSDictionary *)anchor completion:(void (^)(DY778FansResult *, NSError *))completion {
    if (![self prepare:^(id value, NSError *error) { completion(value, error); }]) return;
    DY778FansReply resolved = ^(NSDictionary *person, NSError *error) {
        if (error || !person) { [self finish:nil error:error ?: DY778FansError(404, @"未找到作者。")]; return; }
        if (anchor) {
            [self loadAnchor:anchor completion:^(NSDictionary *resolvedAnchor, NSError *failure) {
                if (failure) { [self finish:nil error:failure]; return; }
                [self fetchLive:person anchor:resolvedAnchor];
            }];
        } else [self fetchLive:person anchor:nil];
    };
    if (target && DY778FansUID(target[@"uid"])) [self loadAnchor:target completion:resolved];
    else {
        NSError *error; NSDictionary *parsed = target && DY778FansSecUID(target[@"secUID"]) ? @{@"kind": @"secUID", @"value": target[@"secUID"]} : DY778FansParseInput(input, mode, &error);
        if (!parsed) { [self finish:nil error:error]; return; }
        [self resolveParsed:parsed completion:^(NSDictionary *person,NSError *failure) { if (failure) resolved(nil,failure); else [self loadAnchor:person completion:resolved]; }];
    }
}
- (void)refreshPerson:(NSDictionary *)person completion:(DY778FansReply)completion {
    if (![self prepare:completion]) return;
    [self loadAnchor:person force:YES completion:^(id value,NSError *error) { [self finish:value error:error]; }];
}
- (void)loadAnchor:(NSDictionary *)anchor completion:(DY778FansReply)completion { [self loadAnchor:anchor force:NO completion:completion]; }
- (void)loadAnchor:(NSDictionary *)anchor force:(BOOL)force completion:(DY778FansReply)completion {
    NSDictionary *cached = force ? nil : DY778FansCachedProfile(anchor); if (cached) { completion(cached,nil); return; }
    NSMutableDictionary *params = [NSMutableDictionary dictionary];
    if (DY778FansUID(anchor[@"uid"])) params[@"user_id"] = anchor[@"uid"];
    if (DY778FansSecUID(anchor[@"secUID"])) params[@"sec_user_id"] = anchor[@"secUID"];
    if (!params.count) { completion(nil,DY778FansError(400,@"账号标识无效，请重新复制主页链接。")); return; }
    DY778FansReply accept = ^(id response,NSError *error) {
        NSDictionary *profile = DY778FansPerson(DY778FansRead(response,@"user") ?: DY778FansRead(DY778FansRead(response,@"data"),@"user") ?: response);
        if (error || !DY778FansSamePerson(anchor,profile)) { completion(nil,error ?: DY778FansError(409,@"返回资料与账号不一致，请重新选择。")); return; }
        NSMutableDictionary *complete = [anchor mutableCopy];
        for (NSString *key in profile) if ((![key isEqual:@"uid"] && ![key isEqual:@"secUID"]) || [profile[key] length]) complete[key] = profile[key];
        DY778FansCacheProfile(complete); completion(complete,nil);
    };
    [self get:DY778FansPrivate(DY778FansNativeProfilePath) params:params reply:^(id response,NSError *error) {
        NSDictionary *profile = DY778FansPerson(DY778FansRead(response,@"user") ?: response);
        if (!error && DY778FansSamePerson(anchor,profile)) { accept(response,nil); return; }
        NSMutableDictionary *webParams = [params mutableCopy]; webParams[@"publish_video_strategy_type"] = @"2";
        [self web:@"profile" params:webParams reply:accept];
    }];
}
- (DY778FansResult *)emptyResult:(NSDictionary *)person anchor:(NSDictionary *)anchor {
    DY778FansResult *result = [DY778FansResult new]; result.person = person; result.anchor = anchor; result.clubs = @[]; result.date = NSDate.date; return result;
}
- (BOOL)hasBadge:(DY778FansResult *)result anchor:(NSDictionary *)anchor {
    if (!anchor) return result.clubs.count > 0;
    for (NSDictionary *club in result.clubs) if ([club[@"anchorUID"] isEqual:anchor[@"uid"]] && [club[@"level"] integerValue] > 0) return YES;
    return NO;
}
- (BOOL)hasStrongBadge:(DY778FansResult *)result anchor:(NSDictionary *)anchor {
    if (!anchor) return [self hasBadge:result anchor:nil];
    for (NSDictionary *club in result.clubs) if ([club[@"anchorUID"] isEqual:anchor[@"uid"]] && [club[@"level"] integerValue]>1) return YES;
    return NO;
}
- (void)merge:(DY778FansResult *)extra into:(DY778FansResult *)result {
    if (!extra || !DY778FansSamePerson(result.person,extra.person)) return;
    [result mergeGradeFromResult:extra];
    NSMutableDictionary *person = [result.person mutableCopy];
    for (NSString *key in extra.person) if (DY778FansString(extra.person[key]).length) person[key] = extra.person[key];
    result.person = person;
    NSMutableDictionary *clubs = [NSMutableDictionary dictionary];
    for (NSDictionary *club in [result.clubs arrayByAddingObjectsFromArray:extra.clubs ?: @[]]) {
        NSString *key = [club[@"anchorUID"] length] ? club[@"anchorUID"] : [@"name:" stringByAppendingString:club[@"clubName"]];
        NSDictionary *old=clubs[key];
        if (!old || [club[@"level"] integerValue]>=[old[@"level"] integerValue]) clubs[key] = club;
    }
    result.clubs = clubs.allValues;
}
- (void)web:(NSString *)route params:(NSDictionary *)params reply:(DY778FansReply)reply {
    BOOL profile = [@[@"lookup",@"profile",@"search",@"discover"] containsObject:route];
    [self stage:profile ? @"正在查找账号资料…" : @"正在查询灯牌资料…" start:^(DY778FansReply receive) {
        self.web = [DY778FansWebClient new]; [self.web get:route params:params completion:receive];
    } reply:reply];
}
- (NSDictionary *)cardParams:(NSDictionary *)person anchor:(NSDictionary *)anchor {
    NSString *room=DY778FansString(anchor[@"roomID"]);
    if (!room.length || !DY778FansUID(room)) room=@"0";
    return @{@"target_uid":person[@"uid"] ?: @"0",@"sec_target_uid":person[@"secUID"] ?: @"",@"anchor_id":anchor[@"uid"] ?: @"0",@"sec_anchor_id":anchor[@"secUID"] ?: @"",@"current_room_id":room};
}
- (void)fetchLive:(NSDictionary *)person anchor:(NSDictionary *)anchor {
    DY778FansResult *result = [self emptyResult:person anchor:anchor];
    if (anchor && DY778FansWebConnected()) {
        [self web:anchor ? @"card" : @"user" params:[self cardParams:person anchor:anchor] reply:^(id response,NSError *error) {
            DY778FansResult *card = !error ? [DY778FansResult fromProfileResponse:response target:person anchor:anchor error:nil] : nil;
            [self merge:card into:result];

            if ([self hasStrongBadge:result anchor:anchor]) [self completeBadge:result anchor:anchor];
            else [self nativeUser:person anchor:anchor result:result triedWeb:YES];
        }];
    } else [self nativeUser:person anchor:anchor result:result triedWeb:NO];
}
- (void)readNativeUser:(NSDictionary *)person anchor:(NSDictionary *)anchor reply:(DY778FansReply)reply {
    [self stage:@"正在读取消费等级…" start:^(DY778FansReply receive) {
        self.native = [NSClassFromString(@"HTSLiveUserAPI") new];
        if (!DY778FansHas(self.native,@"fetchUserInfoWithParams:tintTags:finished:","v","@@@")) { receive(nil,DY778FansError(503,@"暂时无法读取资料。")); return; }
        NSMutableDictionary *params = [[self cardParams:person anchor:anchor] mutableCopy];
        [params addEntriesFromDictionary:@{@"room_id":params[@"current_room_id"],@"packed_level":@2,@"with_host_info":@1,@"source":@0,@"request_from":@"",@"target_display_role":@0}];
        void (^callback)(id,NSError *) = ^(id value,NSError *error) { receive(value,error); };
        DY778FansCall(self.native,@"fetchUserInfoWithParams:tintTags:finished:",@[params,@{},callback]);
    } reply:reply];
}
- (void)queryProfileLevel:(NSDictionary *)person completion:(void (^)(NSNumber *))completion {

    if (![self prepare:^(id value,NSError *error) {
        DY778FansResult *result=[value isKindOfClass:DY778FansResult.class] ? value : nil;

        if (!error && result.level) DY778FansCacheGrade(result);
        if (completion) completion(error ? nil : result.level);
    }]) return;
    if (DY778FansUID(person[@"uid"])) [self fetchLive:person anchor:nil];
    else [self loadAnchor:person completion:^(id resolved,NSError *error) {
        if (error || !resolved) [self finish:nil error:error ?: DY778FansError(404,@"未取得用户标识")];
        else [self fetchLive:resolved anchor:nil];
    }];
}
- (void)nativeUser:(NSDictionary *)person anchor:(NSDictionary *)anchor result:(DY778FansResult *)result triedWeb:(BOOL)triedWeb {
    [self readNativeUser:person anchor:anchor reply:^(id user,NSError *error) {
        DY778FansResult *extra = !error ? [DY778FansResult fromUser:user target:person anchor:anchor error:nil] : nil;
        if (!extra && !error) extra=[DY778FansResult fromProfileResponse:user target:person anchor:anchor error:nil];
        [self merge:extra into:result];
        if (!anchor && self.partialResult && result.level) self.partialResult(result);
        if ([self hasStrongBadge:result anchor:anchor] || (!anchor && result.level)) { [self completeBadge:result anchor:anchor]; return; }
        if (!triedWeb && DY778FansWebConnected()) {
            [self web:anchor ? @"card" : @"user" params:[self cardParams:person anchor:anchor] reply:^(id response,NSError *failure) {
                DY778FansResult *card = !failure ? (anchor ? [DY778FansResult fromProfileResponse:response target:person anchor:anchor error:nil] : [DY778FansResult fromUser:DY778FansRead(response,@"data") target:person error:nil]) : nil;
                [self merge:card into:result];
                if ([self hasStrongBadge:result anchor:anchor] || (!anchor && result.level)) [self completeBadge:result anchor:anchor];
                else [self nativeCard:person anchor:anchor result:result];
            }];
        } else [self nativeCard:person anchor:anchor result:result];
    }];
}
- (void)nativeCard:(NSDictionary *)person anchor:(NSDictionary *)anchor result:(DY778FansResult *)result {
    id request = [NSClassFromString(@"HTSLiveApiRequest") new]; id api = [NSClassFromString(@"HTSLiveApi") new];
    DY778FansSet(request,@"path",@"/user/profile/");
    NSString *url = DY778FansString(DY778FansCall(api,@"urlWithRequest:",request ? @[request] : @[]));
    if (!url.length || ![[NSURL URLWithString:url].path isEqual:DY778FansPrivate(DY778FansCardPath)]) url = [DY778FansPrivate(DY778FansNativeOrigin) stringByAppendingString:DY778FansPrivate(DY778FansCardPath)];
    NSMutableDictionary *params = [[self cardParams:person anchor:anchor] mutableCopy]; [params addEntriesFromDictionary:@{@"packed_level":@2,@"scene":@0,@"request_from":@""}];
    [self getURL:url params:params progress:@"正在查询主播灯牌…" reply:^(id response,NSError *error) {
        DY778FansResult *card = !error ? [DY778FansResult fromProfileResponse:response target:person anchor:anchor error:nil] : nil;
        [self merge:card into:result];
        if ([self hasStrongBadge:result anchor:anchor] || !anchor) [self completeBadge:result anchor:anchor];
        else [self members:result anchor:anchor offset:0 page:0 previous:@""];
    }];
}
- (void)members:(DY778FansResult *)result anchor:(NSDictionary *)anchor offset:(NSUInteger)offset page:(NSUInteger)page previous:(NSString *)previous {
    NSDictionary *params = @{@"anchor_id":anchor[@"uid"],@"sec_anchor_id":anchor[@"secUID"] ?: @"",@"source":@"1",@"type":@"1",@"offset":@(offset),@"count":@20};
    DY778FansReply reply=^(id response,NSError *error) {
        id data = DY778FansRead(response,@"data"); id rows = DY778FansFirst(data,@[@"club_user_list",@"user_list",@"members"]);
        if (error || ![rows isKindOfClass:NSArray.class]) { [self completeBadge:result anchor:anchor]; return; }
        NSMutableArray *fingerprints = [NSMutableArray array]; NSUInteger readable = 0, visited = 0;
        for (id row in rows) {
            if (++visited > 100) break;
            id raw = DY778FansFirst(row,@[@"user_info",@"user"] ) ?: row; NSDictionary *person = DY778FansPerson(raw);
            if (!person) continue; readable++; [fingerprints addObject:person[@"uid"] ?: person[@"secUID"]];
            if (!DY778FansSamePerson(result.person,person)) continue;
            id info = DY778FansFirst(row,@[@"user_fansclub_info",@"user_fans_club_info",@"fans_club"]) ?: DY778FansRead(raw,@"fans_club") ?: row;
            id inner = DY778FansRead(info,@"data"); if ([inner isKindOfClass:NSDictionary.class]) info = inner;
            if (![info isKindOfClass:NSDictionary.class]) continue;
            NSMutableDictionary *badge = [info mutableCopy]; NSString *owner = DY778FansString(DY778FansFirst(info,@[@"anchor_id",@"anchor_uid"]));
            if (DY778FansUID(owner) && ![owner isEqual:anchor[@"uid"]]) continue;
            badge[@"anchor_id"] = anchor[@"uid"];
            if (!DY778FansString(badge[@"club_name"]).length) badge[@"club_name"] = DY778FansString(DY778FansFirst(DY778FansRead(data,@"club_info"),@[@"name",@"club_name"]));
            DY778FansResult *match = [DY778FansResult fromUser:@{@"uid":person[@"uid"],@"secUID":person[@"secUID"],@"fans_club":@{@"data":badge}} target:result.person anchor:anchor error:nil];
            [self merge:match into:result];
            if ([self hasBadge:result anchor:anchor]) { [self completeBadge:result anchor:anchor]; return; }
        }
        NSString *fingerprint = [fingerprints componentsJoinedByString:@"|"];
        id more = DY778FansFirst(data,@[@"has_more",@"hasMore"]); NSNumber *cursor = DY778FansInteger(DY778FansFirst(data,@[@"next_offset",@"offset",@"cursor"]));
        NSUInteger next = cursor ? cursor.unsignedIntegerValue : offset + [rows count];
        if (!readable || ![rows count] || [fingerprint isEqual:previous] || (more && ![more boolValue]) || next <= offset || page >= 2) { [self completeBadge:result anchor:anchor]; return; }
        NSUInteger generation = self.generation;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.65*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            if (self.terminal && self.generation == generation) [self members:result anchor:anchor offset:next page:page+1 previous:fingerprint];
        });
    };
    if (DY778FansWebConnected()) [self web:@"members" params:params reply:reply];
    else [self getURL:[DY778FansPrivate(DY778FansNativeOrigin) stringByAppendingString:DY778FansPrivate(DY778FansMembersPath)]
        params:params progress:@"正在核对主播灯牌…" reply:reply];
}
- (void)completeBadge:(DY778FansResult *)result anchor:(NSDictionary *)anchor {
    if (anchor) {
        NSMutableArray *clubs = [NSMutableArray array];
        for (NSDictionary *club in result.clubs) if ([club[@"anchorUID"] isEqual:anchor[@"uid"]] && [club[@"level"] integerValue] > 0) {
            NSMutableDictionary *copy = [club mutableCopy]; copy[@"anchorName"] = DY778FansPersonName(anchor); copy[@"avatarURL"] = anchor[@"avatarURL"] ?: @""; copy[@"profile"] = anchor; [clubs addObject:copy];
        }
        result.clubs = clubs; result.anchor = anchor;
        if (clubs.count && ![clubs.firstObject[@"clubName"] length] && DY778FansWebConnected()) {
            [self web:@"members" params:@{@"anchor_id":anchor[@"uid"],@"sec_anchor_id":anchor[@"secUID"] ?: @"",@"source":@"1",@"type":@"1",@"offset":@0,@"count":@1} reply:^(id response,NSError *error) {
                NSString *name = DY778FansString(DY778FansFirst(DY778FansRead(DY778FansRead(response,@"data"),@"club_info"),@[@"name",@"club_name"]));
                if (!error && name.length) { NSMutableDictionary *updated = [result.clubs.firstObject mutableCopy]; updated[@"clubName"] = name; result.clubs = @[updated]; }
                [self finishLiveResult:result anchor:anchor];
            }]; return;
        }
    }
    [self finishLiveResult:result anchor:anchor];
}
- (void)finishLiveResult:(DY778FansResult *)result anchor:(NSDictionary *)anchor {
    result.date = NSDate.date;
    result.notice = anchor ? (result.clubs.count ? @"已查到指定主播的灯牌。" : @"暂未取得可确认的灯牌，不代表未加入。") : @"选择主播后，可以查询对应的粉丝灯牌。";
    if (!result.level && !result.clubs.count && !anchor) { [self finish:nil error:DY778FansError(424,@"暂未取得可确认的资料，请稍后重试。")]; return; }
    [self finish:result error:nil];
}
- (void)loadLibraryProfile:(NSDictionary *)expected completion:(DY778FansReply)completion {
    [self loadLibraryProfile:expected handle:nil completion:completion];
}
- (void)loadLibraryProfile:(NSDictionary *)expected handle:(NSString *)handle completion:(DY778FansReply)completion {
    NSMutableDictionary *params = [NSMutableDictionary dictionary];
    if (DY778FansUID(expected[@"uid"])) params[@"user_id"] = expected[@"uid"];
    if (DY778FansSecUID(expected[@"secUID"])) params[@"sec_user_id"] = expected[@"secUID"];
    if (!params.count) { completion(nil,DY778FansError(400,@"缺少可核对的主播标识。")); return; }
    [self get:DY778FansPrivate(DY778FansNativeProfilePath) params:params reply:^(id response,NSError *error) {
        id raw = DY778FansRead(response,@"user") ?: DY778FansRead(response,@"data") ?: response;
        NSDictionary *person = !error ? DY778FansPerson(raw) : nil;
        if (!person || !DY778FansSamePerson(expected,person) || !DY778FansUID(person[@"uid"])) { completion(nil,error ?: DY778FansError(409,@"主播资料与查询对象不一致。")); return; }
        NSDictionary *verified = handle.length ? DY778RadarLookupVerify(response,expected,handle,&error) : nil;
        if (handle.length && !verified) { completion(nil,error); return; }
        NSMutableDictionary *merged = [expected mutableCopy];
        for (NSString *key in person) if (DY778FansString(person[key]).length) merged[key]=person[key];
        if (verified[@"lookupHandles"]) merged[@"lookupHandles"] = verified[@"lookupHandles"];
        completion(merged,nil);
    }];
}
- (void)searchLibraryRaw:(NSString *)handle cursor:(NSNumber *)cursor searchID:(NSString *)searchID page:(NSUInteger)page completion:(DY778FansReply)completion {
    if ([self stopSearchForError:nil completion:completion]) return;
    NSDictionary *params = DY778RadarLookupCachalotParameters(handle,cursor,searchID);
    [self get:DY778RadarLookupCachalotPath params:params reply:^(id response,NSError *error) {
        error = DY778FansSearchFailure(response,error);
        if ([self stopSearchForError:error completion:completion]) return;
        NSDictionary *parsed = error ? nil : DY778RadarLookupSearchPage(response,handle,&error);
        if (error) { completion(nil,error); return; }
        NSDictionary *profile = parsed[@"profile"];
        if (DY778FansUID(profile[@"uid"])) { [self loadLibraryProfile:profile handle:handle completion:completion]; return; }
        NSDictionary *pagination = DY778RadarLookupPagination(response); NSNumber *next = pagination[@"cursor"];
        if (page < 2 && [pagination[@"more"] boolValue] && next.longLongValue > cursor.longLongValue) {
            NSUInteger generation=self.generation;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(2.0*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                if (self.terminal && self.generation==generation) [self searchLibraryRaw:handle cursor:next searchID:pagination[@"searchID"] page:page+1 completion:completion];
            }); return;
        }
        completion(nil,DY778FansError(404,@"未精确匹配到该抖音号，可改用用户 UID 或主页分享链接。"));
    }];
}
- (void)searchLibraryHandle:(NSString *)handle cursor:(NSNumber *)cursor page:(NSUInteger)page completion:(DY778FansReply)completion {
    if ([self stopSearchForError:nil completion:completion]) return;
    [self stage:@"正在核对主播抖音号…" start:^(DY778FansReply receive) {
        void (^callback)(id,id) = ^(id value,id rawError) {
            NSError *error = [rawError isKindOfClass:NSError.class] ? rawError : rawError ? DY778RadarError(502,@"抖音搜索回调格式不可识别。") : nil;
            receive(value,error);
        };
        DY778FansCall(self.search,@"fetchUsersWithKeyword:cursor:isPullToRefresh:completion:",@[handle,cursor,@(page==0),callback]);
    } reply:^(id response,NSError *error) {
        error = DY778FansSearchFailure(response,error);
        if ([self stopSearchForError:error completion:completion]) return;
        if (error) {
            if (DY778RadarLookupNativeFailureRecoverable(error)) [self searchLibraryRaw:handle cursor:@0 searchID:nil page:0 completion:completion];
            else completion(nil,error);
            return;
        }
        NSDictionary *parsed = DY778RadarLookupSearchPage(@{@"users":response ?: @[],@"userArray":DY778FansRead(self.search,@"userArray") ?: @[]},handle,&error);
        if (error) { completion(nil,error); return; }
        NSDictionary *profile = parsed[@"profile"];
        if (DY778FansUID(profile[@"uid"])) { [self loadLibraryProfile:profile handle:handle completion:completion]; return; }
        id data=DY778FansRead(response,@"data");
        NSNumber *next=DY778FansInteger(DY778FansRead(response,@"cursor") ?: DY778FansRead(data,@"cursor") ?: DY778FansRead(self.search,@"cursor"));
        id more=DY778FansRead(response,@"has_more") ?: DY778FansRead(data,@"has_more") ?: DY778FansRead(self.search,@"hasMore");
        if (page < 2 && [more boolValue] && next.longLongValue > cursor.longLongValue) {
            NSUInteger generation=self.generation;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(2.0*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                if (self.terminal && self.generation==generation) [self searchLibraryHandle:handle cursor:next page:page+1 completion:completion];
            }); return;
        }
        [self searchLibraryRaw:handle cursor:@0 searchID:nil page:0 completion:completion];
    }];
}
- (void)resolveLibrary:(NSDictionary *)entry completion:(DY778FansReply)completion {
    NSError *normalError; NSArray *normalized=DY778FansLibraryNormalize(@[entry ?: @{}],&normalError);
    if (!normalized.count) { completion(nil,normalError); return; }
    entry=normalized.firstObject; NSError *cooldown; NSDictionary *cached=DY778FansLibraryCachedProfile(entry,self.account,&cooldown);
    if (cached || cooldown) { completion(cached,cooldown); return; }
    NSString *account=self.account; NSUInteger accountGeneration=self.accountGeneration;
    DY778FansReply resolved=^(NSDictionary *person,NSError *error) {
        if (!DY778AccountScopeMatches(account,accountGeneration)) { [self finish:nil error:DY778FansError(-999,@"账号已变化，请重新查询。")]; return; }
        if (!error && !DY778FansUID(person[@"uid"])) error=DY778FansError(404,@"未取得主播数字标识。" );
        if (!error && (DY778FansUID(entry[@"uid"]) || DY778FansSecUID(entry[@"secUID"])) && !DY778FansSamePerson(entry,person)) error=DY778FansError(409,@"主播标识与缓存不一致。");
        if (!error && !DY778FansUID(entry[@"uid"]) && !DY778FansSecUID(entry[@"secUID"]) && !DY778FansHandleMatches(person,entry[@"handle"])) error=DY778FansError(409,@"抖音号与返回资料不一致。");

        if (![error.userInfo[@"DY778FansSearchBackoff"] boolValue]) DY778FansLibraryCacheProfile(entry,account,error ? nil : person,error);
        completion(error ? nil : DY778FansLibraryEnrichedEntry(entry,account),error);
    };
    if (DY778FansUID(entry[@"uid"]) || DY778FansSecUID(entry[@"secUID"])) { [self loadLibraryProfile:entry completion:resolved]; return; }
    if(self.backgroundWork){completion(nil,DY778FansError(409,@"未缓存的抖音号需要手动查询，自动任务不会调用搜索。"));return;}
    if ([self stopSearchForError:nil completion:completion]) return;
    self.search=[NSClassFromString(@"AWESearchUserManager") new];
    if (!DY778FansHas(self.search,@"fetchUsersWithKeyword:cursor:isPullToRefresh:completion:","v","@@B@") && !DY778FansHas(self.search,@"fetchUsersWithKeyword:cursor:isPullToRefresh:completion:","v","@@c@")) { [self searchLibraryRaw:entry[@"handle"] cursor:@0 searchID:nil page:0 completion:resolved]; return; }
    DY778FansSet(self.search,@"count",@30); DY778FansSet(self.search,@"cursor",@0); DY778FansSet(self.search,@"searchSource",@"normal_search"); DY778FansSet(self.search,@"initialSearchSource",@"normal_search");
    [self searchLibraryHandle:entry[@"handle"] cursor:@0 page:0 completion:resolved];
}
- (void)resolveLibraryEntry:(NSDictionary *)entry enabled:(BOOL (^)(void))enabled completion:(DY778FansReply)completion {
    if (![self prepare:completion enabled:enabled]) return;
    [self resolveLibrary:entry completion:^(id value,NSError *error) { [self finish:value error:error]; }];
}
- (void)readLibraryCard:(NSDictionary *)person entry:(NSDictionary *)entry reply:(DY778FansReply)reply {
    [self stage:[NSString stringWithFormat:@"正在查询 %@ 的灯牌与专属会员…",DY778FansPersonName(entry)] start:^(DY778FansReply receive) {
        self.native=[NSClassFromString(@"HTSLiveUserAPI") new];
        id params=DY778FansCall([NSClassFromString(@"IESLiveProfileParamsModel") alloc],@"initWithTargetUid:anchorID:",@[person[@"uid"],entry[@"uid"]]);
        if (!params || !DY778FansHas(self.native,@"fetchUserProfileWithParamsModel:completion:","v","@@")) { receive(nil,DY778FansError(503,@"当前版本暂不支持主播关系查询。")); return; }
        BOOL configured=DY778FansSet(params,@"secTargetUid",person[@"secUID"] ?: @"") &&
            DY778FansSet(params,@"roomID",@([entry[@"roomID"] longLongValue])) &&
            DY778FansSet(params,@"secAnchorID",entry[@"secUID"] ?: @"") &&
            DY778FansSet(params,@"requestFromStr",@"") && DY778FansSet(params,@"isPreload",@NO);
        if (!configured) { receive(nil,DY778FansError(503,@"当前版本的主播关系参数不兼容。")); return; }
        void (^callback)(id,NSError *)=^(id value,NSError *error) { receive(value,error); };
        DY778FansCall(self.native,@"fetchUserProfileWithParamsModel:completion:",@[params,callback]);
    } reply:reply];
}
- (DY778FansResult *)librarySnapshot:(BOOL)complete {
    DY778FansResult *source=self.libraryResult, *snapshot=[DY778FansResult new];
    snapshot.person=source.person; snapshot.level=source.level; snapshot.minimum=source.minimum; snapshot.maximum=source.maximum;
    snapshot.clubs=@[]; snapshot.date=NSDate.date; snapshot.source=@"抖音原生直播资料"; snapshot.libraryRows=[self.libraryRows copy];
    snapshot.libraryTotal=self.libraryRows.count; snapshot.libraryComplete=complete;
    NSUInteger confirmed=0;
    for (NSDictionary *row in snapshot.libraryRows) {
        if (![row[@"state"] isEqual:@"pending"]) snapshot.libraryCompleted++;
        if ([row[@"state"] isEqual:@"unknown"]) snapshot.libraryUnknown++;
        if ([row[@"state"] isEqual:@"confirmed"]) confirmed++;
    }
    snapshot.notice=[NSString stringWithFormat:@"已查询 %lu/%lu 位主播，确认 %lu 位，暂未确认 %lu 位。未确认不代表未加入。",(unsigned long)snapshot.libraryCompleted,(unsigned long)snapshot.libraryTotal,(unsigned long)confirmed,(unsigned long)snapshot.libraryUnknown];
    return snapshot;
}
- (void)emitLibrary {
    if (self.partialResult && self.terminal) self.partialResult([self librarySnapshot:NO]);
}
- (BOOL)stopLibraryForFailure:(NSError *)error {
    NSInteger code=DY778RadarLookupBlockingErrorCode(error);
    if (!code || [error.userInfo[@"DY778FansCachedFailure"] boolValue]) return NO;
    if (!self.libraryResult || !self.terminal) return NO;
    if (code==-999) { [self finish:nil error:DY778FansError(-999,@"查询已取消，可稍后重新查询。")]; return YES; }
    NSString *reason=code==429 ? @"查询频率受限，本次剩余主播暂未查询。" : @"登录状态失效，本次剩余主播暂未查询。";
    for (NSUInteger i=0;i<self.libraryRows.count;i++) if ([self.libraryRows[i][@"state"] isEqual:@"pending"]) self.libraryRows[i]=DY778FansLibraryRow(self.libraryEntries[i],@"unknown",reason);
    NSUInteger generation=self.generation;
    [self emitLibrary]; if (self.terminal && self.generation==generation) [self finish:[self librarySnapshot:YES] error:nil]; return YES;
}
- (void)completeLibraryEntry:(NSDictionary *)row index:(NSUInteger)index {
    if (!self.terminal || index >= self.libraryRows.count) return;
    NSUInteger generation=self.generation;
    self.libraryRows[index]=row; [self emitLibrary];
    if (!self.terminal || self.generation!=generation) return;
    if (index+1 >= self.libraryEntries.count) { [self finish:[self librarySnapshot:YES] error:nil]; return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(2.0*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if (self.terminal && self.generation==generation) [self queryLibraryIndex:index+1];
    });
}
- (void)queryLibraryIndex:(NSUInteger)index {
    if (!self.terminal) return;
    while (index<self.libraryRows.count && ![self.libraryRows[index][@"state"] isEqual:@"pending"]) index++;
    if (index>=self.libraryEntries.count) { [self finish:[self librarySnapshot:YES] error:nil]; return; }
    if (!DY778AccountScopeMatches(self.account,self.accountGeneration) || !self.enabledCheck || !self.enabledCheck()) { [self finish:nil error:DY778FansError(-999,@"账号或设置已变化，请重新查询。")]; return; }
    NSDictionary *entry=self.libraryEntries[index];
    NSUInteger generation=self.generation;
    if (self.progress) self.progress([NSString stringWithFormat:@"正在查询 %lu/%lu · %@",(unsigned long)(index+1),(unsigned long)self.libraryEntries.count,DY778FansPersonName(entry)]);
    if (!self.terminal || self.generation!=generation) return;
    [self resolveLibrary:entry completion:^(NSDictionary *resolved,NSError *error) {
        if (!self.terminal) return;
        if ([self stopLibraryForFailure:error]) return;
        if (error || !resolved) { [self completeLibraryEntry:DY778FansLibraryRow(entry,@"unknown",error.localizedDescription ?: @"未取得主播资料。") index:index]; return; }
        DY778FansReply query=^(NSDictionary *anchor,NSError *profileError) {

            if (!anchor) { NSMutableDictionary *withoutRoom=[resolved mutableCopy]; withoutRoom[@"roomID"]=@"0"; anchor=withoutRoom; }
            [self readLibraryCard:self.libraryResult.person entry:anchor reply:^(id response,NSError *failure) {
                if ([self stopLibraryForFailure:failure]) return;
                NSDictionary *row;
                if (failure) row=DY778FansLibraryRow(anchor,@"unknown",failure.localizedDescription);
                else {

                    row=DY778FansRelationRow(response,self.libraryResult.person,anchor,NO);
                    DY778FansResult *extra=[DY778FansResult fromProfileResponse:response target:self.libraryResult.person anchor:anchor error:nil];
                    if (extra.level && (!self.libraryResult.level || [self.libraryResult.level isEqual:extra.level])) {
                        [self merge:extra into:self.libraryResult]; DY778FansCacheGrade(self.libraryResult);
                    }
                }
                [self completeLibraryEntry:row index:index];
            }];
        };
        NSTimeInterval age=NSDate.date.timeIntervalSince1970-[resolved[@"cachedAt"] doubleValue];
        if (age>120) [self loadLibraryProfile:resolved completion:^(NSDictionary *fresh,NSError *failure) {
            if ([self stopLibraryForFailure:failure]) return;
            if (fresh) DY778FansLibraryCacheProfile(entry,self.account,fresh,nil);
            query(fresh ? DY778FansLibraryEnrichedEntry(entry,self.account) : nil,failure);
        }];
        else query(resolved,nil);
    }];
}
- (void)queryLibraryForTarget:(NSDictionary *)target entries:(NSArray<NSDictionary *> *)entries completion:(void (^)(DY778FansResult *, NSError *))completion {
    [self resumeLibraryForTarget:target entries:entries result:nil completion:completion];
}
- (void)resumeLibraryForTarget:(NSDictionary *)target entries:(NSArray<NSDictionary *> *)entries result:(DY778FansResult *)previous completion:(void (^)(DY778FansResult *, NSError *))completion {
    if (![self prepare:^(id value,NSError *error) { if (completion) completion(value,error); }]) return;
    NSError *error; NSArray *normalized=DY778FansLibraryNormalize(entries ?: DY778FansLibraryEntries(self.account),&error);
    if (!normalized) { [self finish:nil error:error]; return; }
    NSMutableArray *enabled=[NSMutableArray array];
    for (NSDictionary *entry in normalized) if ([entry[@"enabled"] boolValue]) [enabled addObject:entry];
    self.libraryEntries=[enabled copy]; self.libraryRows=[NSMutableArray array];
    NSMutableDictionary *completed=[NSMutableDictionary new];
    if (previous && DY778FansSamePerson(target,previous.person))
        for (NSDictionary *row in previous.libraryRows) if (![row[@"state"] isEqual:@"pending"] && [row[@"entry"][@"id"] length]) completed[row[@"entry"][@"id"]]=row;
    for (NSDictionary *entry in enabled) [self.libraryRows addObject:completed[entry[@"id"]] ?: DY778FansLibraryRow(entry,@"pending",@"")];
    self.libraryResult=[DY778FansResult new]; self.libraryResult.person=target; self.libraryResult.clubs=@[];
    NSDictionary *cached=DY778FansCachedGrade(target);
    BOOL samePrevious=DY778FansSamePerson(target,previous.person);
    self.libraryResult.level=cached[@"level"] ?: (samePrevious ? previous.level : nil);
    self.libraryResult.minimum=cached[@"minimum"]; self.libraryResult.maximum=cached[@"maximum"];
    if (!self.libraryResult.minimum && !self.libraryResult.maximum && samePrevious && [self.libraryResult.level isEqual:previous.level]) {
        self.libraryResult.minimum=previous.minimum; self.libraryResult.maximum=previous.maximum;
    }
    NSUInteger generation=self.generation;
    DY778FansReply resolved=^(NSDictionary *person,NSError *failure) {
        if (failure || !DY778FansUID(person[@"uid"])) { [self finish:nil error:failure ?: DY778FansError(400,@"请先确认查询用户。")]; return; }
        self.libraryResult.person=person;
        NSDictionary *grade=DY778FansCachedGrade(person);
        if (!self.libraryResult.level) {
            self.libraryResult.level=grade[@"level"]; self.libraryResult.minimum=grade[@"minimum"]; self.libraryResult.maximum=grade[@"maximum"];
        }
        [self emitLibrary];
        if (!self.terminal || self.generation!=generation) return;

        BOOL readGrade=[self.libraryResult.level isEqual:grade[@"level"]] && [grade[@"rangeRead"] boolValue];
        if (self.libraryResult.level && (readGrade || (self.libraryResult.minimum && self.libraryResult.maximum))) {
            if (self.libraryEntries.count) [self queryLibraryIndex:0];
            else [self finish:[self librarySnapshot:YES] error:nil];
            return;
        }
        [self readNativeUser:person anchor:nil reply:^(id response,NSError *levelError) {
            if ([self stopLibraryForFailure:levelError]) return;
            DY778FansResult *level=!levelError ? [DY778FansResult fromUser:response target:person error:nil] : nil;
            if (!level && !levelError) level=[DY778FansResult fromProfileResponse:response target:person anchor:nil error:nil];
            if (level.level) { [self merge:level into:self.libraryResult]; DY778FansCacheGrade(self.libraryResult); [self emitLibrary]; }
            if (!self.terminal || self.generation!=generation) return;
            if (!self.libraryEntries.count) { [self finish:[self librarySnapshot:YES] error:nil]; return; }
            [self queryLibraryIndex:0];
        }];
    };
    NSDictionary *person=DY778FansPerson(target);
    if (!person) resolved(nil,DY778FansError(400,@"请先确认查询用户。"));
    else if (DY778FansUID(person[@"uid"])) resolved(person,nil);
    else [self loadLibraryProfile:person completion:resolved];
}

@end
