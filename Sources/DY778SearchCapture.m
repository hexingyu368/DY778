// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778SearchCapture.h"
#import "DY778Core.h"

// 只记录路径含 search/live/webcast 的请求；cookie/token/密码/session/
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

static void DY778CaptureRecord(NSURLRequest *request) {
    if (!request.URL || !DY778Bool(@"searchCapture.enabled")) return;
    NSString *path = request.URL.path.lowercaseString ?: @"";
    if (![path containsString:@"search"] && ![path containsString:@"live"] &&
        ![path containsString:@"webcast"]) return;
    NSURLComponents *components = [NSURLComponents componentsWithURL:request.URL
        resolvingAgainstBaseURL:NO];
    NSMutableString *line = [NSMutableString stringWithFormat:@"%@ %@%@",
        request.HTTPMethod ?: @"GET", request.URL.host ?: @"", request.URL.path ?: @""];
    NSString *query = DY778CaptureParams(components.queryItems);
    if (query.length) [line appendFormat:@"?%@", query];
    NSString *body = DY778CaptureBody(request.HTTPBody);
    if (body.length) [line appendFormat:@" body:%@", body];
    NSUserDefaults *prefs = DY778Preferences();
    @synchronized (prefs) {
        id stored = [prefs objectForKey:@"searchCapture.log"];
        NSMutableArray *log = [stored isKindOfClass:NSArray.class]
            ? [stored mutableCopy] : [NSMutableArray new];
        if ([log.lastObject isEqual:line]) return;
        [log addObject:[line copy]];
        while (log.count > 100) [log removeObjectAtIndex:0];
        [prefs setObject:[log copy] forKey:@"searchCapture.log"];
    }
    NSLog(@"[DY778SearchCapture] %@", line);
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

void DY778InstallSearchCaptureHooks(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        BOOL resume = DY778Hook(NSURLSessionTask.class, @selector(resume),
            (IMP)DY778CaptureResume, (IMP *)&DY778CaptureOriginalResume);
        BOOL dataTask = DY778Hook(NSURLSession.class,
            @selector(dataTaskWithRequest:completionHandler:),
            (IMP)DY778CaptureDataTask, (IMP *)&DY778CaptureOriginalDataTask);
        DY778RecordHook(@"searchCapture.resume", resume);
        DY778RecordHook(@"searchCapture.dataTask", dataTask);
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
