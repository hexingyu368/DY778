// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778SearchCapture.h"
#import "DY778Core.h"
#import "DY778RadarModel.h"
#import <objc/message.h>

// 1.1-15：侦查确认 TTNet 另有 requestModel/requestWithConfig 入口，搜索请求未经 requestForJSONWithResponse；
// 加 hook 这两个入口，记录 model/config 类名与 url/path/params 等属性（脱敏截断）。
// 类与方法名，确认真实入口。cookie/token/密码/session/device id 等敏感字段
// 一律打码，值截断。不记录请求头，不记录响应，不读用户数据。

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

// description 脱敏：敏感键值打码、长串（疑似 token）打码、截断 120 字。
static NSString *DY778CaptureSanitize(NSString *text) {
    NSMutableString *result = [NSMutableString stringWithString:text ?: @""];
    NSRegularExpression *pair = [NSRegularExpression regularExpressionWithPattern:
        @"(?i)(token|cookie|session|password|passwd|device|uuid|idfa|idfv|ttwid|bogus|sign|auth|secret|openudid|cdid|install_id|user_id|sec_uid|account|phone|mobile|uid|iid|did|key|sid|mid)(\\s*[:=]\\s*)[^\\s&,;\\]]+"
        options:0 error:nil];
    [pair replaceMatchesInString:result options:0
        range:NSMakeRange(0, result.length) withTemplate:@"$1$2<masked>"];
    NSRegularExpression *longRun = [NSRegularExpression regularExpressionWithPattern:
        @"[A-Za-z0-9_\\-]{33,}" options:0 error:nil];
    [longRun replaceMatchesInString:result options:0
        range:NSMakeRange(0, result.length) withTemplate:@"<masked>"];
    if (result.length > 120)
        return [[result substringToIndex:120] stringByAppendingString:@"…"];
    return result;
}

static void DY778CaptureRecord(NSURLRequest *request) {
    if (!request.URL || !DY778Bool(@"searchCapture.enabled")) return;
    if (!request.URL.host.length && !request.URL.path.length) return;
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


static NSString *DY778CaptureDictParams(id params) {
    if (![params isKindOfClass:NSDictionary.class]) return @"";
    NSDictionary *dict = params;
    NSMutableArray<NSString *> *parts = [NSMutableArray new];
    for (id rawName in dict.allKeys) {
        if (![rawName isKindOfClass:NSString.class]) continue;
        NSString *name = rawName;
        id value = [dict objectForKey:name];
        NSString *shown = [value isKindOfClass:NSString.class] ? value
            : [value isKindOfClass:NSNumber.class] ? [value stringValue]
            : [NSString stringWithFormat:@"<%@>", NSStringFromClass([value class])];
        [parts addObject:[NSString stringWithFormat:@"%@=%@", name,
            DY778CaptureValue(name, shown)]];
        if (parts.count >= 60) break;
    }
    return [parts componentsJoinedByString:@"&"];
}

static void DY778CaptureRecordURL(NSString *method, id urlValue, id params) {
    if (!DY778Bool(@"searchCapture.enabled")) return;
    NSString *urlText = [urlValue isKindOfClass:NSString.class] ? urlValue
        : [urlValue isKindOfClass:NSURL.class] ? [(NSURL *)urlValue absoluteString] : @"";
    if (!urlText.length) {
        // url 不是字符串/NSURL：记类名与脱敏 description，不写空行；空值跳过。
        if (!urlValue) return;
        NSString *desc = DY778CaptureSanitize([urlValue description]);
        if (!desc.length) return;
        DY778CaptureAppend([NSString stringWithFormat:@"%@ <url:%@> %@",
            method.length ? method : @"GET",
            NSStringFromClass([urlValue class]), desc]);
        return;
    }
    NSURL *url = [NSURL URLWithString:urlText];
    NSMutableString *line = [NSMutableString stringWithFormat:@"%@ %@%@",
        method.length ? method : @"GET", url.host ?: @"", url.path ?: urlText];
    NSString *query = DY778CaptureParams(
        [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO].queryItems);
    if (query.length) [line appendFormat:@"?%@", query];
    NSString *dictParams = DY778CaptureDictParams(params);
    if (dictParams.length) [line appendFormat:@" params:%@", dictParams];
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


typedef id (*DY778CaptureTTNetIMP)(id, SEL, id, id, id, BOOL, id);
static DY778CaptureTTNetIMP DY778CaptureOriginalTTNet;
static id DY778CaptureTTNet(id self, SEL _cmd, id url, id params, id method,
    BOOL needCommonParams, id callback) {
    @try {
        DY778CaptureRecordURL([method isKindOfClass:NSString.class] ? method : @"GET",
            url, params);
    } @catch (__unused NSException *exception) {}
    return DY778CaptureOriginalTTNet
        ? DY778CaptureOriginalTTNet(self, _cmd, url, params, method, needCommonParams, callback)
        : nil;
}


// model/config 对象描述：尝试读 url/path/requestURL/params/parameters/method 等
// 对象型属性（先查返回类型编码为 @ 才调用，@try 保护），值脱敏截断；
// 一个都读不到就记类名 + 脱敏 description 截断。
static NSString *DY778CaptureObjectValue(NSString *name, id value) {
    if (!value) return @"<nil>";
    if ([value isKindOfClass:NSString.class])
        return DY778CaptureSensitiveName(name) ? @"<masked>"
            : DY778CaptureSanitize(value);
    if ([value isKindOfClass:NSURL.class])
        return DY778CaptureSensitiveName(name) ? @"<masked>"
            : DY778CaptureSanitize([(NSURL *)value absoluteString]);
    if ([value isKindOfClass:NSDictionary.class]) {
        NSString *params = DY778CaptureDictParams(value);
        return params.length ? params : @"<empty dict>";
    }
    if ([value isKindOfClass:NSNumber.class])
        return DY778CaptureValue(name, [(NSNumber *)value stringValue]);
    if ([value isKindOfClass:NSArray.class])
        return [NSString stringWithFormat:@"<NSArray %lu>",
            (unsigned long)[(NSArray *)value count]];
    return [NSString stringWithFormat:@"<%@> %@",
        NSStringFromClass([value class]),
        DY778CaptureSanitize([value description])];
}

static void DY778CaptureRecordObject(NSString *label, id object) {
    if (!object || !DY778Bool(@"searchCapture.enabled")) return;
    NSMutableArray<NSString *> *parts = [NSMutableArray new];
    for (NSString *name in @[@"url", @"URL", @"path", @"requestURL",
            @"requestUrl", @"params", @"parameters", @"method", @"httpMethod"]) {
        @try {
            SEL sel = NSSelectorFromString(name);
            if (![object respondsToSelector:sel]) continue;
            Method method = class_getInstanceMethod([object class], sel);
            if (!method) continue;
            char *returnType = method_copyReturnType(method);
            BOOL objectReturn = returnType && returnType[0] == '@';
            if (returnType) free(returnType);
            if (!objectReturn) continue;
            id value = ((id (*)(id, SEL))objc_msgSend)(object, sel);
            if (!value) continue;
            [parts addObject:[NSString stringWithFormat:@"%@=%@",
                name, DY778CaptureObjectValue(name, value)]];
        } @catch (__unused NSException *exception) { continue; }
    }
    if (parts.count) {
        DY778CaptureAppend([NSString stringWithFormat:@"[%@] %@ %@",
            label, NSStringFromClass([object class]),
            [parts componentsJoinedByString:@" "]]);
    } else {
        DY778CaptureAppend([NSString stringWithFormat:@"[%@] %@ %@",
            label, NSStringFromClass([object class]),
            DY778CaptureSanitize([object description])]);
    }
}

typedef id (*DY778CaptureTTModelIMP)(id, SEL, id, id);
static DY778CaptureTTModelIMP DY778CaptureOriginalTTModel;
static id DY778CaptureTTModel(id self, SEL _cmd, id model, id callback) {
    @try { DY778CaptureRecordObject(@"model", model); }
    @catch (__unused NSException *exception) {}
    return DY778CaptureOriginalTTModel
        ? DY778CaptureOriginalTTModel(self, _cmd, model, callback) : nil;
}

typedef id (*DY778CaptureTTConfigIMP)(id, SEL, id, id, id, BOOL);
static DY778CaptureTTConfigIMP DY778CaptureOriginalTTConfig;
static id DY778CaptureTTConfig(id self, SEL _cmd, id config, id completion,
    id completionObserver, BOOL autoResume) {
    @try { DY778CaptureRecordObject(@"config", config); }
    @catch (__unused NSException *exception) {}
    return DY778CaptureOriginalTTConfig
        ? DY778CaptureOriginalTTConfig(self, _cmd, config, completion,
            completionObserver, autoResume) : nil;
}

// 验方法存在且参数个数吻合（不估返回类型，model/config 入口返回型未知）。
static BOOL DY778CaptureMethodExists(Class cls, NSString *name,
        unsigned int argumentCount) {
    if (!cls || !name.length) return NO;
    Method method = class_getInstanceMethod(cls, NSSelectorFromString(name));
    return method && method_getNumberOfArguments(method) == argumentCount + 2;
}

typedef id (*DY778CaptureAWEIMP)(id, SEL, id, id, BOOL, id);
static DY778CaptureAWEIMP DY778CaptureOriginalAWEGet;
static id DY778CaptureAWEGet(id self, SEL _cmd, id url, id params,
    BOOL needCommonParams, id completion) {
    @try { DY778CaptureRecordURL(@"GET", url, params); }
    @catch (__unused NSException *exception) {}
    return DY778CaptureOriginalAWEGet
        ? DY778CaptureOriginalAWEGet(self, _cmd, url, params, needCommonParams, completion)
        : nil;
}

typedef id (*DY778CaptureAWEModelIMP)(id, SEL, id, id, Class, id);
static DY778CaptureAWEModelIMP DY778CaptureOriginalAWEGetModel;
static DY778CaptureAWEModelIMP DY778CaptureOriginalAWEPostModel;
static id DY778CaptureAWEGetModel(id self, SEL _cmd, id url, id params,
    Class modelClass, id completion) {
    @try { DY778CaptureRecordURL(@"GET", url, params); }
    @catch (__unused NSException *exception) {}
    return DY778CaptureOriginalAWEGetModel
        ? DY778CaptureOriginalAWEGetModel(self, _cmd, url, params, modelClass, completion)
        : nil;
}
static id DY778CaptureAWEPostModel(id self, SEL _cmd, id url, id params,
    Class modelClass, id completion) {
    @try { DY778CaptureRecordURL(@"POST", url, params); }
    @catch (__unused NSException *exception) {}
    return DY778CaptureOriginalAWEPostModel
        ? DY778CaptureOriginalAWEPostModel(self, _cmd, url, params, modelClass, completion)
        : nil;
}


@interface DY778SearchCaptureController : UIViewController
@property(nonatomic, strong) UITextView *textView;
@end

// 类名侦查（1.1-14 修闪退）：背景队列执行、逐类 @try 保护、分批写入。
// 只列类名/方法名，不实例化、不读用户数据。类方法经 metaclass 的
// class_copyMethodList 枚举（只读 runtime 元数据），不调用任何类方法。

// 分批追加：一次 NSUserDefaults 写入一批，避免逐行写入卡死/被杀。
static void DY778CaptureAppendBatch(NSArray<NSString *> *lines) {
    if (!lines.count) return;
    NSUserDefaults *prefs = DY778Preferences();
    @synchronized (prefs) {
        id stored = [prefs objectForKey:@"searchCapture.log"];
        NSMutableArray *log = [stored isKindOfClass:NSArray.class]
            ? [stored mutableCopy] : [NSMutableArray new];
        for (NSString *line in lines) {
            if (!line.length || [log.lastObject isEqual:line]) continue;
            [log addObject:[line copy]];
        }
        while (log.count > 200) [log removeObjectAtIndex:0];
        [prefs setObject:[log copy] forKey:@"searchCapture.log"];
        [prefs synchronize];
    }
}

// 安全枚举一个类的方法名：instanceMethods=YES 列实例方法，NO 列类方法。
// 逐个 @try 保护，出错返回已收集部分，绝不崩。
static NSArray<NSString *> *DY778CaptureSafeMethodNames(Class cls, BOOL instanceMethods,
        NSArray<NSString *> *keywords, NSUInteger limit) {
    NSMutableArray<NSString *> *names = [NSMutableArray new];
    if (!cls) return names;
    @try {
        Class target = instanceMethods ? cls : object_getClass(cls);
        if (!target) return names;
        unsigned int count = 0;
        Method *methods = class_copyMethodList(target, &count);
        if (!methods) return names;
        for (unsigned int i = 0; i < count && names.count < limit; i++) {
            @try {
                SEL sel = method_getName(methods[i]);
                if (!sel) continue;
                const char *raw = sel_getName(sel);
                if (!raw) continue;
                NSString *name = [NSString stringWithUTF8String:raw];
                if (!name.length) continue;
                NSString *lower = name.lowercaseString;
                for (NSString *word in keywords) {
                    if ([lower hasPrefix:word] || [lower containsString:word]) {
                        [names addObject:name];
                        break;
                    }
                }
            } @catch (__unused NSException *exception) { continue; }
        }
        free(methods);
    } @catch (__unused NSException *exception) {}
    return names;
}

static void DY778CaptureClassDumpWork(void) {
    // 先写 start 并落盘，闪退也知行到边。
    DY778CaptureAppendBatch(@[@"[class dump start]"]);
    NSMutableArray<NSString *> *batch = [NSMutableArray new];
    NSUInteger totalLines = 1;
    // 网络入口类：全部 request/get/post 开头方法。
    for (NSString *className in @[@"TTNetworkManagerChromium", @"AWENetworkService"]) {
        @try {
            Class cls = NSClassFromString(className);
            if (!cls) {
                [batch addObject:[NSString stringWithFormat:@"[net] %@ <not loaded>", className]];
                totalLines++;
                continue;
            }
            for (NSNumber *flag in @[@YES, @NO]) {
                BOOL instance = flag.boolValue;
                NSArray<NSString *> *methods = DY778CaptureSafeMethodNames(cls, instance,
                    @[@"request", @"get", @"post"], 60);
                for (NSString *name in methods) {
                    if (totalLines >= 198) break;
                    [batch addObject:[NSString stringWithFormat:@"[net] %@ %@%@",
                        className, instance ? @"-" : @"+", name]];
                    totalLines++;
                }
            }
        } @catch (__unused NSException *exception) { continue; }
        if (batch.count >= 40) { DY778CaptureAppendBatch(batch); [batch removeAllObjects]; }
    }
    DY778CaptureAppendBatch(batch); [batch removeAllObjects];
    // 搜索/直播相关类：限制扫描总数，逐类保护。
    NSArray<NSString *> *methodWords = @[@"search", @"live", @"keyword",
        @"request", @"fetch", @"load"];
    unsigned int classCount = 0;
    Class *classes = NULL;
    @try { classes = objc_copyClassList(&classCount); }
    @catch (__unused NSException *exception) { classes = NULL; }
    unsigned int scanLimit = classCount > 60000 ? 60000 : classCount;
    for (unsigned int i = 0; classes && i < scanLimit && totalLines < 198; i++) {
        @autoreleasepool {
            @try {
                Class cls = classes[i];
                if (!cls) continue;
                const char *rawName = class_getName(cls);
                if (!rawName) continue;
                NSString *name = [NSString stringWithUTF8String:rawName];
                if (!name.length) continue;
                BOOL hit = ([name containsString:@"Search"] && [name containsString:@"Live"]) ||
                    [name containsString:@"AWESearch"] || [name containsString:@"IESLive"] ||
                    [name containsString:@"SearchLive"];
                if (!hit) continue;
                NSMutableArray<NSString *> *methods = [NSMutableArray new];
                [methods addObjectsFromArray:DY778CaptureSafeMethodNames(cls, YES, methodWords, 30)];
                [methods addObjectsFromArray:DY778CaptureSafeMethodNames(cls, NO, methodWords, 30)];
                [batch addObject:[NSString stringWithFormat:@"[cls] %@ (%lu methods)",
                    name, (unsigned long)methods.count]];
                totalLines++;
                for (NSString *method in methods) {
                    if (totalLines >= 198) break;
                    [batch addObject:[NSString stringWithFormat:@"[cls] %@ %@", name, method]];
                    totalLines++;
                }
                if (batch.count >= 40) { DY778CaptureAppendBatch(batch); [batch removeAllObjects]; }
            } @catch (__unused NSException *exception) { continue; }
        }
    }
    if (classes) free(classes);
    [batch addObject:@"[class dump end]"];
    DY778CaptureAppendBatch(batch);
}

static BOOL DY778CaptureDumpRunning;
static void DY778CaptureClassDump(void (^completion)(void)) {
    @synchronized ([DY778SearchCaptureController class]) {
        if (DY778CaptureDumpRunning) {
            if (completion) dispatch_async(dispatch_get_main_queue(), completion);
            return;
        }
        DY778CaptureDumpRunning = YES;
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        @try { DY778CaptureClassDumpWork(); }
        @catch (__unused NSException *exception) {
            DY778CaptureAppendBatch(@[@"[class dump error]"]);
        }
        @synchronized ([DY778SearchCaptureController class]) {
            DY778CaptureDumpRunning = NO;
        }
        if (completion) dispatch_async(dispatch_get_main_queue(), completion);
    });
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

        // TTNet 自研栈：先检查类/方法/签名存在才 hook，不估 selector。
        BOOL ttnet = NO, awe = NO, aweGetModel = NO, awePostModel = NO;
        BOOL model = NO, config = NO;
        Class ttClass = NSClassFromString(@"TTNetworkManagerChromium");
        NSString *ttName = @"requestForJSONWithResponse:params:method:needCommonParams:callback:";
        id ttInstance = nil;
        if (ttClass && DY778RadarHasMethod(ttClass, @"shareInstance", "@", ""))
            ttInstance = ((id (*)(id, SEL))objc_msgSend)(ttClass,
                NSSelectorFromString(@"shareInstance"));
        if (ttInstance && (DY778RadarHasMethod(ttInstance, ttName, "@", "@@@B@") ||
                DY778RadarHasMethod(ttInstance, ttName, "@", "@@@C@")))
            ttnet = DY778Hook(ttClass, NSSelectorFromString(ttName),
                (IMP)DY778CaptureTTNet, (IMP *)&DY778CaptureOriginalTTNet);
        // 1.1-15：搜索疑走 model/config 入口，先验存在+参数个数才 hook。
        NSString *modelName = @"requestModel:callback:";
        if (DY778CaptureMethodExists(ttClass, modelName, 2))
            model = DY778Hook(ttClass, NSSelectorFromString(modelName),
                (IMP)DY778CaptureTTModel, (IMP *)&DY778CaptureOriginalTTModel);
        NSString *configName =
            @"requestWithConfig:completion:completionObserver:autoResume:";
        if (DY778CaptureMethodExists(ttClass, configName, 4))
            config = DY778Hook(ttClass, NSSelectorFromString(configName),
                (IMP)DY778CaptureTTConfig, (IMP *)&DY778CaptureOriginalTTConfig);
        Class aweClass = NSClassFromString(@"AWENetworkService");
        if (aweClass) {
            Class aweMeta = object_getClass(aweClass);
            NSString *getName = @"getWithURLString:params:needCommonParams:completion:";
            if (DY778RadarHasMethod(aweClass, getName, "@", "@@B@") ||
                    DY778RadarHasMethod(aweClass, getName, "@", "@@C@"))
                awe = DY778Hook(aweMeta, NSSelectorFromString(getName),
                    (IMP)DY778CaptureAWEGet, (IMP *)&DY778CaptureOriginalAWEGet);
            NSString *getModelName = @"getWithURLString:params:modelClass:completion:";
            if (DY778RadarHasMethod(aweClass, getModelName, "@", "@@#@"))
                aweGetModel = DY778Hook(aweMeta, NSSelectorFromString(getModelName),
                    (IMP)DY778CaptureAWEGetModel, (IMP *)&DY778CaptureOriginalAWEGetModel);
            NSString *postModelName = @"postWithURLString:params:modelClass:completion:";
            if (DY778RadarHasMethod(aweClass, postModelName, "@", "@@#@"))
                awePostModel = DY778Hook(aweMeta, NSSelectorFromString(postModelName),
                    (IMP)DY778CaptureAWEPostModel, (IMP *)&DY778CaptureOriginalAWEPostModel);
        }
        DY778RecordHook(@"searchCapture.ttnet", ttnet);
        DY778RecordHook(@"searchCapture.model", model);
        DY778RecordHook(@"searchCapture.config", config);
        DY778RecordHook(@"searchCapture.awe", awe);
        DY778RecordHook(@"searchCapture.aweGetModel", aweGetModel);
        DY778RecordHook(@"searchCapture.awePostModel", awePostModel);
        // 安装标记：不受开关过滤，只写一次（dispatch_once），
        // 令用户在记录页能确认 hook 是否装上。
        DY778CaptureAppend([NSString stringWithFormat:
            @"[hook installed resume=%d dataTask=%d dataTaskURL=%d upload=%d connAsync=%d connSync=%d ttnet=%d model=%d config=%d awe=%d aweGetModel=%d awePostModel=%d]",
            resume, dataTask, dataTaskURL, upload, connAsync, connSync,
            ttnet, model, config, awe, aweGetModel, awePostModel]);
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
        [[UIBarButtonItem alloc] initWithTitle:@"侦查" style:UIBarButtonItemStylePlain
            target:self action:@selector(classDump)],
        [[UIBarButtonItem alloc] initWithTitle:@"清空" style:UIBarButtonItemStylePlain
            target:self action:@selector(clearLog)]];
}
- (void)copyLog {
    UIPasteboard.generalPasteboard.string = DY778SearchCaptureExportText();
    DY778SuccessToast(@"抓包记录已复制");
}
- (void)classDump {
    DY778SuccessToast(@"侦查进行中…");
    __weak typeof(self) weakSelf = self;
    DY778CaptureClassDump(^{
        weakSelf.textView.text = DY778SearchCaptureExportText();
        DY778SuccessToast(@"类名侦查已写入记录");
    });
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
