// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778SearchCapture.h"
#import "DY778Core.h"

// 1.1-11：去掉路径关键字过滤，开关开启时记录所有 NSURLSession/NSURLConnection
// 请求，用于判断抖音搜索是否走系统网络栈。cookie/token/密码/session/
// device id 等敏感字段一律打码，值截断。不记录请求头，不记录响应。

static BOOL DY778CaptureSensitiveName(NSString *name) {
    NSString *lower = name.lowercaseString ?: @"";
    for (NSString *word in @[@"token", @"cookie", @"session", @"password", @"passwd",
            @"device", @"uuid", @"idfa", @"idfv", @"ttwid", @"bogus", @"sign",
            @"auth", @"secret", @"openudid", @"cdid", @"install_id", @"user_id",
            @"uid", @"sec_uid", @"account", @"phone", @"mobile"]) {
        if ([lower containsString:word]) return YES;
    }
    return [@[@"iid", @"did", @"key", @"sid", @"mid"] containsObject:lower];
}

static NSString *DY778CaptureValue(NSString *name, NSString *value) {
    if (DY778CaptureSensitiveName(name)) return @"<masked>";
    NSString *text = value ?: @"";
    if (text.length > 80) text = [[text substringToIndex:80] stringByAppendingString:@"…"];
    return text;
}

static NSString *DY778CaptureParams(NSArray<NSURLQueryItem *> *items) {
    NSMutableArray<NSString *> *parts = [NSMutableArray new];
    for (NSURLQueryItem *item in items ?: @[]) {
        if (![item isKindOfClass:NSURLQueryItem.class] || !item.name.length) continue;
        [parts addObject:[NSString stringWithFormat:@"%@=%@", item.name,
            DY778CaptureValue(item.name, item.value)]];
        if (parts.count >= 60) break;
    }
    return [parts componentsJoinedByString:@"&"];
}

static NSString *DY778CaptureBody(NSData *body) {
    if (!body.length || body.length > 65536) return @"";
    NSString *text = [[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding];
    if (!text.length) return @"<non-text body>";
    // JSON body：只列键名与脱敏/截断后的标量值。
    id json = [NSJSONSerialization JSONObjectWithData:body options:0 error:nil];
    if ([json isKindOfClass:NSDictionary.class]) {
        NSDictionary *object = json;
        NSMutableArray<NSString *> *parts = [NSMutableArray new];
        for (id rawName in object.allKeys) {
            if (![rawName isKindOfClass:NSString.class]) continue;
            NSString *name = rawName;
            id value = [object objectForKey:name];
            NSString *shown = [value isKindOfClass:NSString.class] ? value
                : [value isKindOfClass:NSNumber.class] ? [value stringValue]
                : [NSString stringWithFormat:@"<%@>", NSStringFromClass([value class])];
            [parts addObject:[NSString stringWithFormat:@"%@=%@", name,
                DY778CaptureValue(name, shown)]];
            if (parts.count >= 60) break;
        }
        return [parts componentsJoinedByString:@"&"];
    }
    // 表单 body：按 query 方式脱敏。
    NSURLComponents *components = [NSURLComponents new];
    components.query = text;
    if (components.queryItems.count) return DY778CaptureParams(components.queryItems);
    return @"<unparsed body>";
}

static void DY778CaptureAppend(NSString *line) {
    if (!line.length) return;
    NSUserDefaults *prefs = DY778Preferences();
    @synchronized (prefs) {
        id stored = [prefs objectForKey:@"searchCapture.log"];
        NSMutableArray *log = [stored isKindOfClass:NSArray.class]
            ? [stored mutableCopy] : [NSMutableArray new];
        if ([log.lastObject isEqual:line]) return;
        [log addObject:[line copy]];
        while (log.count > 200) [log removeObjectAtIndex:0];
        [prefs setObject:[log copy] forKey:@"searchCapture.log"];
    }
    NSLog(@"[DY778SearchCapture] %@", line);
}

static void DY778CaptureRecord(NSURLRequest *request) {
    if (!request.URL || !DY778Bool(@"searchCapture.enabled")) return;
    NSURLComponents *components = [NSURLComponents componentsWithURL:request.URL
        resolvingAgainstBaseURL:NO];
    NSMutableString *line = [NSMutableString stringWithFormat:@"%@ %@%@",
        request.HTTPMethod ?: @"GET", request.URL.host ?: @"", request.URL.path ?: @""];
    NSString *query = DY778CaptureParams(components.queryItems);
    if (query.length) [line appendFormat:@"?%@", query];
    NSString *body = DY778CaptureBody(request.HTTPBody);
    if (body.length) [line appendFormat:@" body:%@", body];
    DY778CaptureAppend(line);
}

typedef void (*DY778CaptureResumeIMP)(id, SEL);
static DY778CaptureResumeIMP DY778CaptureOriginalResume;
static void DY778CaptureResume(id self, SEL _cmd) {
    @try {
        if ([self isKindOfClass:NSURLSessionTask.class])
            DY778CaptureRecord([(NSURLSessionTask *)self currentRequest]
                ?: [(NSURLSessionTask *)self originalRequest]);
    } @catch (__unused NSException *exception) {}
    if (DY778CaptureOriginalResume) DY778CaptureOriginalResume(self, _cmd);
}

typedef NSURLSessionDataTask *(*DY778CaptureDataTaskIMP)(id, SEL, NSURLRequest *, id);
static DY778CaptureDataTaskIMP DY778CaptureOriginalDataTask;
static NSURLSessionDataTask *DY778CaptureDataTask(id self, SEL _cmd,
    NSURLRequest *request, id completionHandler) {
    @try { DY778CaptureRecord(request); } @catch (__unused NSException *exception) {}
    return DY778CaptureOriginalDataTask
        ? DY778CaptureOriginalDataTask(self, _cmd, request, completionHandler) : nil;
}


typedef NSURLSessionDataTask *(*DY778CaptureDataTaskURLIMP)(id, SEL, NSURL *, id);
static DY778CaptureDataTaskURLIMP DY778CaptureOriginalDataTaskURL;
static NSURLSessionDataTask *DY778CaptureDataTaskURL(id self, SEL _cmd,
    NSURL *url, id completionHandler) {
    @try {
        if (url) DY778CaptureRecord([NSURLRequest requestWithURL:url]);
    } @catch (__unused NSException *exception) {}
    return DY778CaptureOriginalDataTaskURL
        ? DY778CaptureOriginalDataTaskURL(self, _cmd, url, completionHandler) : nil;
}

typedef NSURLSessionUploadTask *(*DY778CaptureUploadIMP)(id, SEL, NSURLRequest *, NSData *, id);
static DY778CaptureUploadIMP DY778CaptureOriginalUpload;
static NSURLSessionUploadTask *DY778CaptureUpload(id self, SEL _cmd,
    NSURLRequest *request, NSData *bodyData, id completionHandler) {
    @try {
        if (request && bodyData.length && !request.HTTPBody) {
            NSMutableURLRequest *copy = [request mutableCopy];
            copy.HTTPBody = bodyData;
            DY778CaptureRecord(copy);
        } else {
            DY778CaptureRecord(request);
        }
    } @catch (__unused NSException *exception) {}
    return DY778CaptureOriginalUpload
        ? DY778CaptureOriginalUpload(self, _cmd, request, bodyData, completionHandler) : nil;
}

typedef void (*DY778CaptureConnAsyncIMP)(id, SEL, NSURLRequest *, NSOperationQueue *, id);
static DY778CaptureConnAsyncIMP DY778CaptureOriginalConnAsync;
static void DY778CaptureConnAsync(id self, SEL _cmd, NSURLRequest *request,
    NSOperationQueue *queue, id completionHandler) {
    @try { DY778CaptureRecord(request); } @catch (__unused NSException *exception) {}
    if (DY778CaptureOriginalConnAsync)
        DY778CaptureOriginalConnAsync(self, _cmd, request, queue, completionHandler);
}

typedef NSData *(*DY778CaptureConnSyncIMP)(id, SEL, NSURLRequest *, NSURLResponse **, NSError **);
static DY778CaptureConnSyncIMP DY778CaptureOriginalConnSync;
static NSData *DY778CaptureConnSync(id self, SEL _cmd, NSURLRequest *request,
    NSURLResponse **response, NSError **error) {
    @try { DY778CaptureRecord(request); } @catch (__unused NSException *exception) {}
    return DY778CaptureOriginalConnSync
        ? DY778CaptureOriginalConnSync(self, _cmd, request, response, error) : nil;
}

void DY778InstallSearchCaptureHooks(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        BOOL resume = DY778Hook(NSURLSessionTask.class, @selector(resume),
            (IMP)DY778CaptureResume, (IMP *)&DY778CaptureOriginalResume);
        BOOL dataTask = DY778Hook(NSURLSession.class,
            @selector(dataTaskWithRequest:completionHandler:),
            (IMP)DY778CaptureDataTask, (IMP *)&DY778CaptureOriginalDataTask);
        BOOL dataTaskURL = DY778Hook(NSURLSession.class,
            @selector(dataTaskWithURL:completionHandler:),
            (IMP)DY778CaptureDataTaskURL, (IMP *)&DY778CaptureOriginalDataTaskURL);
        BOOL upload = DY778Hook(NSURLSession.class,
            @selector(uploadTaskWithRequest:fromData:completionHandler:),
            (IMP)DY778CaptureUpload, (IMP *)&DY778CaptureOriginalUpload);
        Class connMeta = object_getClass(NSURLConnection.class);
        BOOL connAsync = DY778Hook(connMeta,
            @selector(sendAsynchronousRequest:queue:completionHandler:),
            (IMP)DY778CaptureConnAsync, (IMP *)&DY778CaptureOriginalConnAsync);
        BOOL connSync = DY778Hook(connMeta,
            @selector(sendSynchronousRequest:returningResponse:error:),
            (IMP)DY778CaptureConnSync, (IMP *)&DY778CaptureOriginalConnSync);
        DY778RecordHook(@"searchCapture.resume", resume);
        DY778RecordHook(@"searchCapture.dataTask", dataTask);
        DY778RecordHook(@"searchCapture.dataTaskURL", dataTaskURL);
        DY778RecordHook(@"searchCapture.upload", upload);
        DY778RecordHook(@"searchCapture.connAsync", connAsync);
        DY778RecordHook(@"searchCapture.connSync", connSync);
        // 安装标记：不受开关过滤，只写一次（dispatch_once），
        // 令用户在记录页能确认 hook 是否装上。
        DY778CaptureAppend([NSString stringWithFormat:
            @"[hook installed resume=%d dataTask=%d dataTaskURL=%d upload=%d connAsync=%d connSync=%d]",
            resume, dataTask, dataTaskURL, upload, connAsync, connSync]);
    });
}

NSString *DY778SearchCaptureExportText(void) {
    id stored = [DY778Preferences() objectForKey:@"searchCapture.log"];
    NSArray *log = [stored isKindOfClass:NSArray.class] ? stored : @[];
    if (!log.count)
        return @"暂无抓包记录。开启「搜索抓包模式」后，手动在抖音搜索关键词并点「直播」分页面，再回来查看。";
    return [log componentsJoinedByString:@"\n"];
}

void DY778SearchCaptureClear(void) {
    [DY778Preferences() removeObjectForKey:@"searchCapture.log"];
}

@interface DY778SearchCaptureController : UIViewController
@property(nonatomic, strong) UITextView *textView;
@end
@implementation DY778SearchCaptureController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"搜索抓包记录";
    DY778StyleController(self);
    self.textView = [UITextView new];
    self.textView.editable = NO;
    self.textView.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    self.textView.text = DY778SearchCaptureExportText();
    self.textView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.textView];
    [NSLayoutConstraint activateConstraints:@[
        [self.textView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.textView.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],
        [self.textView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:12],
        [self.textView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-12]]];
    self.navigationItem.rightBarButtonItems = @[
        [[UIBarButtonItem alloc] initWithTitle:@"复制" style:UIBarButtonItemStylePlain
            target:self action:@selector(copyLog)],
        [[UIBarButtonItem alloc] initWithTitle:@"清空" style:UIBarButtonItemStylePlain
            target:self action:@selector(clearLog)]];
}
- (void)copyLog {
    UIPasteboard.generalPasteboard.string = DY778SearchCaptureExportText();
    DY778SuccessToast(@"抓包记录已复制");
}
- (void)clearLog {
    DY778SearchCaptureClear();
    self.textView.text = DY778SearchCaptureExportText();
    DY778SuccessToast(@"抓包记录已清空");
}
@end

void DY778PresentSearchCapture(UIViewController *source) {
    DY778PresentController(source, [DY778SearchCaptureController new]);
}
