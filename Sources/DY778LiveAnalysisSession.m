// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveAnalysisSession.h"
#import "DY778LiveAnalysis.h"
#import "DY778Core.h"
#import "DY778LiveAnalysisCookies.h"
#import <Security/Security.h>
NSString *const DY778LAUA=@"Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/135.0.0.0 Safari/537.36";
NSNotificationName const DY778LAWillInvalidateCredentialsNotification=@"DY778LAWillInvalidateCredentialsNotification";
static NSUInteger LARevision, LAAccountGeneration;
static BOOL LAAccountSwitching;
static NSMutableArray *LAAccountWaiters;
NSUInteger DY778LACredentialRevision(void){return LARevision;}
BOOL DY778LAAccountReady(void) { return !LAAccountSwitching && DY778Bool(@"liveAnalysis.enabled"); }
BOOL DY778LAPublicAudienceReady(void) { return !LAAccountSwitching && DY778Bool(@"liveAnalysis.enabled"); }
static NSDictionary *LAQuery(NSString *owner){return @{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,(__bridge id)kSecAttrService:@"com.dy778.live-analysis.session",(__bridge id)kSecAttrAccount:owner?:@""};}
static NSDictionary *LARecord(void){
    NSString *owner=@"guest";if(!owner.length)return nil;NSMutableDictionary *q=[LAQuery(owner) mutableCopy];q[(__bridge id)kSecReturnData]=@YES;
    CFTypeRef found=NULL;OSStatus s=SecItemCopyMatching((__bridge CFDictionaryRef)q,&found);NSData *d=CFBridgingRelease(found);
    id v=s==errSecSuccess && d.length<=65536?[NSPropertyListSerialization propertyListWithData:d options:NSPropertyListImmutable format:NULL error:nil]:nil;
    return [v isKindOfClass:NSDictionary.class] && [v[@"owner"] isEqual:owner]?v:nil;
}
static NSURL *LALiveURL(void) { return [NSURL URLWithString:@"https://live.douyin.com/"]; }
static NSDictionary *LARecordCookies(NSDictionary *record, NSURL *url) {
    NSMutableArray *cookies=[NSMutableArray new];
    for (id props in record[@"cookies"]) {
        if (![props isKindOfClass:NSDictionary.class]) continue;
        NSHTTPCookie *c=[NSHTTPCookie cookieWithProperties:props]; if (c) [cookies addObject:c];
    }
    return DY778LAMatchingCookies(cookies,url);
}
static BOOL LAWriteRecord(NSString *owner, NSDictionary *record) {
    NSData *data=[NSPropertyListSerialization dataWithPropertyList:record format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    if (!owner.length || !data.length || data.length>65536) return NO;
    NSDictionary *attributes=@{(__bridge id)kSecValueData:data,(__bridge id)kSecAttrAccessible:(__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly};
    OSStatus result=SecItemUpdate((__bridge CFDictionaryRef)LAQuery(owner),(__bridge CFDictionaryRef)attributes);
    if (result==errSecItemNotFound) {
        NSMutableDictionary *item=[LAQuery(owner) mutableCopy]; [item addEntriesFromDictionary:attributes];
        result=SecItemAdd((__bridge CFDictionaryRef)item,NULL);
    }
    return result==errSecSuccess;
}
static void LANotifyCredentials(BOOL invalidate) {
    if (invalidate) {
        LARevision++;
        [NSNotificationCenter.defaultCenter postNotificationName:DY778LAWillInvalidateCredentialsNotification object:nil];
    }
    [NSNotificationCenter.defaultCenter postNotificationName:DY778PreferencesChangedNotification object:nil userInfo:@{@"key":@"liveAnalysis.credentials"}];
}
void DY778LAAccountTransition(BOOL switching) {
    if (switching) {
        if (LAAccountSwitching) return;
        LAAccountSwitching=YES; LAAccountGeneration++; LARevision++;
        [NSNotificationCenter.defaultCenter postNotificationName:DY778LAWillInvalidateCredentialsNotification object:nil];
        return;
    }
    NSUInteger generation=++LAAccountGeneration;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(750*NSEC_PER_MSEC)),dispatch_get_main_queue(),^{
        if (generation!=LAAccountGeneration) return;
        LAAccountSwitching=NO;
        LARevision++; LANotifyCredentials(NO);
        NSArray *waiters=[LAAccountWaiters copy]; [LAAccountWaiters removeAllObjects];
        for (void (^ready)(void) in waiters) ready();
    });
}

// 登录榜单由抖音原生接口处理，网页请求只使用独立访客标识。
BOOL DY778LAConfigureSession(NSURLSessionConfiguration *config, NSURL *destination, BOOL *hasLogin) {
    if (hasLogin) *hasLogin=NO;
    if (!DY778LAPublicAudienceReady() || !config.HTTPCookieStorage) return NO;
    NSHTTPCookie *visitor=LARecordCookies(LARecord(),destination)[@"ttwid"];
    if (!visitor) return NO;
    [config.HTTPCookieStorage setCookie:visitor];
    config.HTTPShouldSetCookies=YES;
    return YES;
}
NSString *DY778LACredentialSummary(BOOL auth) {
    if ([LARecord()[@"paused"] boolValue]) return @"已清除 · 点按重新获取";
    return DY778LAVisitorID().length ? @"直播访客标识已就绪" : @"开启时自动获取，也可点按获取";
}
static BOOL LAStoreVisitor(NSArray *cookies) {
    NSHTTPCookie *visitor=DY778LAMatchingCookies(cookies,LALiveURL())[@"ttwid"];
    if (!visitor || [LARecord()[@"paused"] boolValue]) return NO;
    if (!LAWriteRecord(@"guest",@{@"owner":@"guest",@"cookies":@[DY778LACookieProperties(visitor)]})) return NO;
    LANotifyCredentials(NO);
    return YES;
}
void DY778LAAcceptSiteCookies(NSHTTPURLResponse *response, NSString *owner) {
    if (!response || ![response.URL.host isEqual:@"live.douyin.com"] || response.statusCode!=200 ||
        !DY778Bool(@"liveAnalysis.enabled") || ![owner isEqual:DY778CurrentAccountID() ?: @""]) return;
    NSArray *issued=[NSHTTPCookie cookiesWithResponseHeaderFields:response.allHeaderFields forURL:response.URL];
    if (!issued.count) return;
    NSDictionary *newVisitor=DY778LAMatchingCookies(issued,LALiveURL());
    NSHTTPCookie *visitor=newVisitor[@"ttwid"];
    if (visitor) {
        NSDictionary *record=LARecord(); NSHTTPCookie *old=LARecordCookies(record,LALiveURL())[@"ttwid"];
        if (![record[@"paused"] boolValue] && (!old || ![DY778LACookieProperties(visitor) isEqual:DY778LACookieProperties(old)])) LAStoreVisitor(issued);
    }
}
void DY778LAClearCredential(BOOL auth) {
    if (LAWriteRecord(@"guest",@{@"owner":@"guest",@"paused":@YES})) LANotifyCredentials(YES);
    else DY778Toast(@"未能清除本机副本，请解锁后重试");
}
@interface DY778LAVisitorBootstrap : NSObject <NSURLSessionDataDelegate>
@property(nonatomic,strong) NSURLSession *session;
@property(nonatomic,strong) NSMutableArray *waiters;
@property(nonatomic) NSUInteger revision;
@property(nonatomic) BOOL responseAccepted,registration;
@property(nonatomic) NSUInteger bodyBytes;
@end
static DY778LAVisitorBootstrap *LABootstrap;
static BOOL LAVisitorAttempted;
static NSTimeInterval LAVisitorRetryAfter;
NSString *DY778LAVisitorID(void) {
    if (!DY778Bool(@"liveAnalysis.enabled")) return nil;
    NSHTTPCookie *cookie=LARecordCookies(LARecord(),LALiveURL())[@"ttwid"];
    return cookie.value;
}
static BOOL LAStoreRegisteredVisitor(NSHTTPURLResponse *response) {
    if (![response.URL.host.lowercaseString isEqual:@"ttwid.bytedance.com"] ||
        ![[response.URL.path stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]] isEqual:@"ttwid/union/register"] || response.statusCode!=200) return NO;
    NSArray *cookies=[NSHTTPCookie cookiesWithResponseHeaderFields:response.allHeaderFields forURL:response.URL];
    for (NSHTTPCookie *cookie in cookies) {
        if (![cookie.name isEqual:@"ttwid"] || ![cookie.domain.lowercaseString isEqual:@".bytedance.com"]) continue;
        NSMutableDictionary *props=[DY778LACookieProperties(cookie) mutableCopy];
        props[NSHTTPCookieDomain]=@".douyin.com"; props[NSHTTPCookiePath]=@"/"; props[NSHTTPCookieSecure]=@"TRUE";
        if (!cookie.expiresDate) props[NSHTTPCookieExpires]=[NSDate dateWithTimeIntervalSinceNow:365*24*60*60];
        NSHTTPCookie *visitor=[NSHTTPCookie cookieWithProperties:props];
        if (visitor && LAStoreVisitor(@[visitor])) return YES;
    } return NO;
}
@implementation DY778LAVisitorBootstrap
- (void)start:(BOOL)registration {
    self.registration=registration; self.responseAccepted=NO; self.bodyBytes=0;
    NSURLSessionConfiguration *config=NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.URLCache=nil; config.URLCredentialStorage=nil; config.timeoutIntervalForRequest=4; config.timeoutIntervalForResource=6;
    self.session=[NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:NSOperationQueue.mainQueue];
    NSURL *url=registration ? [NSURL URLWithString:@"https://ttwid.bytedance.com/ttwid/union/register/"] : LALiveURL();
    NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:url];
    [request setValue:DY778LAUA forHTTPHeaderField:@"User-Agent"];
    if (registration) {
        request.HTTPMethod=@"POST";
        [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
        request.HTTPBody=[NSJSONSerialization dataWithJSONObject:@{@"region":@"cn",@"aid":@1768,@"needFid":@NO,@"service":@"www.ixigua.com",
            @"migrate_info":@{@"ticket":@"",@"source":@"node"},@"cbUrlProtocol":@"https",@"union":@YES} options:0 error:nil];
    } else [request setValue:@"bytes=0-0" forHTTPHeaderField:@"Range"];
    [[self.session dataTaskWithRequest:request] resume];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))done { done(nil); }
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))done {
    NSHTTPURLResponse *http=[response isKindOfClass:NSHTTPURLResponse.class] ? (id)response : nil;
    NSString *host=self.registration ? @"ttwid.bytedance.com" : LALiveURL().host;
    self.responseAccepted=session==self.session && http && (http.statusCode==200 || (!self.registration && http.statusCode==206)) && [http.URL.host isEqual:host];
    done(self.responseAccepted ? NSURLSessionResponseAllow : NSURLSessionResponseCancel);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    if (session!=self.session) return;
    self.bodyBytes+=data.length; if (self.bodyBytes>65536) [task cancel];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (LABootstrap!=self || session!=self.session) return;
    NSHTTPURLResponse *http=[task.response isKindOfClass:NSHTTPURLResponse.class] ? (id)task.response : nil;
    BOOL current=self.revision==LARevision && DY778Bool(@"liveAnalysis.enabled"), stored=NO;
    if (current && self.responseAccepted && http) {
        stored=self.registration ? LAStoreRegisteredVisitor(http) : LAStoreVisitor([session.configuration.HTTPCookieStorage cookiesForURL:LALiveURL()]);
    }
    [session finishTasksAndInvalidate]; self.session=nil;
    if (current && !stored && self.registration) { [self start:NO]; return; }
    LAVisitorRetryAfter=stored ? 0 : NSProcessInfo.processInfo.systemUptime+30;
    NSArray *waiters=[self.waiters copy]; [self.waiters removeAllObjects]; LABootstrap=nil;
    for (void (^ready)(void) in waiters) ready();
}
@end
void DY778LARetryVisitorOnNextRequest(void) { if (!LABootstrap) { LAVisitorAttempted=NO; LAVisitorRetryAfter=0; } }
void DY778LAPrepareSession(void (^ready)(void)) {
    if (!DY778Bool(@"liveAnalysis.enabled") || [LARecord()[@"paused"] boolValue]) { if (ready) ready(); return; }
    if (LAAccountSwitching) { if (ready) { if (!LAAccountWaiters) LAAccountWaiters=[NSMutableArray new]; [LAAccountWaiters addObject:[ready copy]]; } return; }
    if (LABootstrap) { if (ready) [LABootstrap.waiters addObject:[ready copy]]; return; }
    if (DY778LAVisitorID().length) { if (ready) ready(); return; }
    if (LAVisitorAttempted && NSProcessInfo.processInfo.systemUptime<LAVisitorRetryAfter) { if (ready) ready(); return; }
    LAVisitorAttempted=YES;
    DY778LAVisitorBootstrap *bootstrap=[DY778LAVisitorBootstrap new]; LABootstrap=bootstrap;
    bootstrap.revision=LARevision; bootstrap.waiters=[NSMutableArray new]; if (ready) [bootstrap.waiters addObject:[ready copy]];
    [bootstrap start:YES];
}
void DY778LiveAnalysisClearCredentials(void) {
    NSMutableDictionary *q=[LAQuery(@"") mutableCopy]; [q removeObjectForKey:(__bridge id)kSecAttrAccount];
    SecItemDelete((__bridge CFDictionaryRef)q); LAVisitorAttempted=NO; LANotifyCredentials(YES);
    [LABootstrap.session invalidateAndCancel];
}
void DY778LAAcquireCredential(UIViewController *source,BOOL auth) {
    if (!DY778LAAccountReady()) { DY778Toast(@"请先开启直播数据分析，等待账号切换完成"); return; }
    if (LABootstrap) { DY778Toast(@"正在更新访客标识"); return; }
    if (!LAWriteRecord(@"guest",@{@"owner":@"guest"})) { DY778Toast(@"请解锁后重试"); return; }
    LANotifyCredentials(YES);
    DY778LARetryVisitorOnNextRequest();
    DY778LAPrepareSession(^{
        if (DY778LAAccountReady()) DY778Toast(DY778LAVisitorID().length ? @"直播访客标识已更新" : @"访客标识暂不可用，请稍后重试");
    });
}
