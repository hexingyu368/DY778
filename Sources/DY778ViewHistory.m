// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778ViewHistory.h"
#import "DY778Core.h"
#include <string.h>

static NSMutableSet *VHInstalled;
static BOOL VHSignature(Class cls,SEL sel,const char *result,NSArray *args) {
    Method m=class_getInstanceMethod(cls,sel);
    if (!m || method_getNumberOfArguments(m)!=args.count+2) return NO;
    NSMethodSignature *s=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(m)];
    if (strcmp(s.methodReturnType,result)) return NO;
    for (NSUInteger i=0;i<args.count;i++) {
        const char *a=[s getArgumentTypeAtIndex:i+2],*b=[args[i] UTF8String];
        if (!strcmp(b,"B")) { if (!strchr("BcC",a[0]) || a[1]) return NO; }
        else if (!strcmp(b,"@")) { if (a[0]!='@' || a[1]=='?') return NO; }
        else if (strcmp(a,b)) return NO;
    }
    return YES;
}

static NSString *VHRecordKind(id raw) {
    NSString *url=[raw isKindOfClass:NSString.class] ? raw : [raw isKindOfClass:NSURL.class] ? [raw absoluteString] : nil;
    if (!url.length || url.length>8192) return nil;
    NSString *path=[NSURLComponents componentsWithString:url].path;
    while (path.length>1 && [path hasSuffix:@"/"]) path=[path substringToIndex:path.length-1];
    NSArray *parts=[path componentsSeparatedByString:@"/"];
    if (parts.count<4 || ![parts[0] isEqual:@""] || ![parts[1] isEqual:@"aweme"]) return nil;
    NSString *version=parts[2];
    if (![version hasPrefix:@"v"] || version.length<2 ||
        [[version substringFromIndex:1] rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet]].location!=NSNotFound) return nil;
    NSString *route=[[parts subarrayWithRange:NSMakeRange(3,parts.count-3)] componentsJoinedByString:@"/"];
    if ([route isEqual:@"profile/record"]) return @"privacy.disableVisitUpload";
    if ([route isEqual:@"familiar/video/stats"]) return @"privacy.disableViewUpload";
    return nil;
}
static BOOL VHMatches(id raw) { return [VHRecordKind(raw) isEqual:@"privacy.disableViewUpload"]; }
static BOOL VHCompletionArity(id object,NSUInteger arity) {
    if (!object) return NO;
    BOOL isBlock=NO;
    for (Class c=object_getClass(object);c;c=class_getSuperclass(c)) {
        const char *name=class_getName(c);
        if (!strcmp(name,"NSBlock") || !strcmp(name,"GSBlock") || !strcmp(name,"__NSGlobalBlock__") ||
            !strcmp(name,"__NSMallocBlock__") || !strcmp(name,"__NSStackBlock__") || !strcmp(name,"_NSConcreteGlobalBlock") ||
            !strcmp(name,"_NSConcreteMallocBlock") || !strcmp(name,"_NSConcreteStackBlock")) {isBlock=YES;break;}
    }
    if (!isBlock) return NO;
    struct Layout { void *isa; int flags,reserved; void *invoke; void *descriptor; };
    const struct Layout *block=(__bridge const void *)object;
    if (!(block->flags&(1U<<30)) || !block->descriptor) return NO;
    const unsigned char *d=block->descriptor;d+=2*sizeof(unsigned long);
    if (block->flags&(1U<<25)) d+=2*sizeof(void *);
    const char *encoding=*(const char *const *)d;
    if (!encoding || strnlen(encoding,160)>=160) return NO;
    NSMethodSignature *s=[NSMethodSignature signatureWithObjCTypes:encoding];
    if (strcmp(s.methodReturnType,"v") || s.numberOfArguments!=arity+1 || strcmp([s getArgumentTypeAtIndex:0],"@?")) return NO;
    for (NSUInteger i=1;i<=arity;i++) {
        const char *type=[s getArgumentTypeAtIndex:i];if(type[0]!='@' || type[1]=='?')return NO;
    }
    return YES;
}
static BOOL VHCompletion(id object) {return VHCompletionArity(object,2);}
static void VHCancel(id callback) {
    if (!VHCompletion(callback)) return;
    void (^finished)(id,id)=[callback copy];
    dispatch_async(dispatch_get_main_queue(),^{ finished(nil,[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]); });
}
static BOOL VHBlocked(id url) {
    if (!DY778Bool(@"privacy.disableVisitUpload") && !DY778Bool(@"privacy.disableViewUpload")) return NO;
    NSString *key=VHRecordKind(url);
    return key && (VHMatches(url) ? DY778Bool(@"privacy.disableViewUpload") : DY778Bool(key));
}
static void VHCancelRequest(id request) {
    id response=DY778Read(request,@"completionWithRespBlock");
    if (response) {

        if (VHCompletionArity(response,3)) {
            void (^finished)(id,id,id)=[response copy];
            dispatch_async(dispatch_get_main_queue(),^{finished(nil,nil,[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]);});
        }
    } else VHCancel(DY778Read(request,@"completionBlock"));
}
static void VHHook(Class cls,NSString *name,const char *result,NSArray *args,id block,IMP *old) {
    @synchronized (VHInstalled) {
        NSString *key=[NSStringFromClass(cls) ?: @"" stringByAppendingFormat:@".%@",name];
        if ([VHInstalled containsObject:key] || !VHSignature(cls,NSSelectorFromString(name),result,args)) return;
        IMP imp=imp_implementationWithBlock(block);
        BOOL ok=DY778Hook(cls,NSSelectorFromString(name),imp,old);
        if (ok) [VHInstalled addObject:key];else imp_removeBlock(imp);
        DY778RecordHook([@"ViewHistory." stringByAppendingString:key],ok);
    }
}
static char VHTaskURLKey,VHTaskCancelledKey;

static id VHRequestURL(id request,NSUInteger depth) {
    if (!request || depth>3) return nil;
    if ([request isKindOfClass:NSString.class] || [request isKindOfClass:NSURL.class]) return request;
    for (NSString *key in @[@"URL",@"urlString"]) {
        id value=DY778Read(request,key);
        if ([value isKindOfClass:NSString.class] || [value isKindOfClass:NSURL.class]) return value;
    }
    id nested=DY778Read(request,@"currentRequest") ?: DY778Read(request,@"request") ?: DY778Read(request,@"originalRequest");
    return nested && nested!=request ? VHRequestURL(nested,depth+1) : nil;
}
static BOOL VHStopTask(id task) {
    if ([objc_getAssociatedObject(task,&VHTaskCancelledKey) boolValue]) return YES;
    if (!DY778Bool(@"privacy.disableVisitUpload") && !DY778Bool(@"privacy.disableViewUpload")) return NO;
    id url=VHRequestURL(task,0) ?: objc_getAssociatedObject(task,&VHTaskURLKey);
    if (!VHBlocked(url) || !VHSignature(object_getClass(task),@selector(cancel),"v",@[])) return NO;

    BOOL cancel=NO;
    @synchronized (task) {
        if (![objc_getAssociatedObject(task,&VHTaskCancelledKey) boolValue]) {
            objc_setAssociatedObject(task,&VHTaskCancelledKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            cancel=YES;
        }
    }
    if (cancel) ((void (*)(id,SEL))objc_msgSend)(task,@selector(cancel));
    return YES;
}
static void VHInstallTaskClass(Class cls) {
    if (!cls) return;
    @synchronized (VHInstalled) {
        for (NSString *name in @[@"resume",@"runRequestFiltersAndStart"]) {
            SEL sel=NSSelectorFromString(name); __block IMP old=NULL;
            VHHook(cls,name,"v",@[],^(id task){
                if (!VHStopTask(task)) ((void (*)(id,SEL))old)(task,sel);
            },&old);
        }
    }
}
static id VHPrepareTask(id task,id request) {
    if (task) {
        id url=VHRequestURL(request,0);
        if (url) objc_setAssociatedObject(task,&VHTaskURLKey,url,OBJC_ASSOCIATION_RETAIN_NONATOMIC);

        VHInstallTaskClass(object_getClass(task));
    }
    return task;
}
static void VHInstallSessionFactories(Class cls) {
    if (!cls) return;
    for (NSString *stem in @[@"dataTaskWithURL:",@"dataTaskWithRequest:",@"downloadTaskWithURL:",@"downloadTaskWithRequest:",@"uploadTaskWithStreamedRequest:"]) {
        SEL sel=NSSelectorFromString(stem); __block IMP old=NULL;
        VHHook(cls,stem,"@",@[@"@"],^id(id owner,id request){
            return VHPrepareTask(((id (*)(id,SEL,id))old)(owner,sel,request),request);
        },&old);
        NSString *name=[stem stringByAppendingString:@"completionHandler:"];
        SEL withCompletion=NSSelectorFromString(name); __block IMP completionOld=NULL;
        VHHook(cls,name,"@",@[@"@",@"@?"],^id(id owner,id request,id completion){
            return VHPrepareTask(((id (*)(id,SEL,id,id))completionOld)(owner,withCompletion,request,completion),request);
        },&completionOld);
    }
    for (NSString *name in @[@"uploadTaskWithRequest:fromData:",@"uploadTaskWithRequest:fromFile:"]) {
        SEL sel=NSSelectorFromString(name); __block IMP old=NULL;
        VHHook(cls,name,"@",@[@"@",@"@"],^id(id owner,id request,id body){
            return VHPrepareTask(((id (*)(id,SEL,id,id))old)(owner,sel,request,body),request);
        },&old);
    }
    for (NSString *name in @[@"uploadTaskWithRequest:fromData:completionHandler:",@"uploadTaskWithRequest:fromFile:completionHandler:"]) {
        SEL sel=NSSelectorFromString(name); __block IMP old=NULL;
        VHHook(cls,name,"@",@[@"@",@"@",@"@?"],^id(id owner,id request,id body,id completion){
            return VHPrepareTask(((id (*)(id,SEL,id,id,id))old)(owner,sel,request,body,completion),request);
        },&old);
    }
}

static void VHInstallSessionCreators(Class cls) {
    Class meta=object_getClass(cls);
    NSString *name=@"sessionWithConfiguration:"; SEL sel=NSSelectorFromString(name); __block IMP old=NULL;
    VHHook(meta,name,"@",@[@"@"],^id(id owner,id configuration){
        id session=((id (*)(id,SEL,id))old)(owner,sel,configuration);
        VHInstallSessionFactories(object_getClass(session)); return session;
    },&old);
    NSString *full=@"sessionWithConfiguration:delegate:delegateQueue:"; SEL fullSel=NSSelectorFromString(full); __block IMP fullOld=NULL;
    VHHook(meta,full,"@",@[@"@",@"@",@"@"],^id(id owner,id configuration,id delegate,id queue){
        id session=((id (*)(id,SEL,id,id,id))fullOld)(owner,fullSel,configuration,delegate,queue);
        VHInstallSessionFactories(object_getClass(session)); return session;
    },&fullOld);
}

static void VHInstallKnownHooks(void) {
    if (!VHInstalled) VHInstalled=[NSMutableSet new];
    Class player=NSClassFromString(@"AFDPlayerAndInteractionService");
    NSString *shortName=@"statisticsVideoViewedWithID:scene:";SEL shortSel=NSSelectorFromString(shortName);
    __block IMP shortOld=NULL;
    VHHook(player,shortName,"v",@[@"@",@"@"],^(id owner,id item,id scene){
        if (!DY778Bool(@"privacy.disableViewUpload")) ((void (*)(id,SEL,id,id))shortOld)(owner,shortSel,item,scene);
    },&shortOld);
    NSString *full=@"statisticsVideoViewedWithID:authorID:followStatus:followerStatus:isStory:isRequestDirectly:scene:";SEL fullSel=NSSelectorFromString(full);
    __block IMP fullOld=NULL;

    VHHook(player,full,"v",@[@"@",@"@",@"q",@"q",@"B",@"B",@"@"],^(id owner,id item,id author,long long follow,long long follower,BOOL story,BOOL direct,id scene){
        if (!DY778Bool(@"privacy.disableViewUpload")) ((void (*)(id,SEL,id,id,long long,long long,BOOL,BOOL,id))fullOld)(owner,fullSel,item,author,follow,follower,story,direct,scene);
    },&fullOld);
    Class net=object_getClass(NSClassFromString(@"AWENetworkService"));
    for (NSString *name in @[@"postWithURLString:params:completion:",@"getWithURLString:params:completion:"]) {
        SEL sel=NSSelectorFromString(name);__block IMP old=NULL;
        VHHook(net,name,"@",@[@"@",@"@",@"@?"],^id(id owner,id url,id params,id completion){
            if (VHBlocked(url)) { VHCancel(completion);return nil; }
            return ((id (*)(id,SEL,id,id,id))old)(owner,sel,url,params,completion);
        },&old);
    }
    for (NSString *name in @[@"postWithURLString:params:headers:completion:",@"getWithURLString:params:headers:completion:",@"requestWithURLString:params:method:completion:"]) {
        SEL sel=NSSelectorFromString(name); __block IMP old=NULL;
        VHHook(net,name,"@",@[@"@",@"@",@"@",@"@?"],^id(id owner,id url,id params,id extra,id completion){
            if (VHBlocked(url)) { VHCancel(completion); return nil; }
            return ((id (*)(id,SEL,id,id,id,id))old)(owner,sel,url,params,extra,completion);
        },&old);
    }

    for (NSString *name in @[@"requestWithRequest:",@"perf_requestWithRequest:",@"_requestWithRequest:"]) {
        SEL sel=NSSelectorFromString(name);__block IMP old=NULL;
        VHHook(net,name,"@",@[@"@"],^id(id owner,id request){
            if (VHBlocked(DY778Read(request,@"urlString"))) {
                VHCancelRequest(request);return nil;
            }
            return ((id (*)(id,SEL,id))old)(owner,sel,request);
        },&old);
    }

    for (NSString *name in @[@"TTHttpTask",@"TTHttpTaskChromium",@"TTConcurrentHttpTask",@"NSURLSessionTask"])
        VHInstallTaskClass(NSClassFromString(name));
    Class sessionClass=NSClassFromString(@"NSURLSession");
    VHInstallSessionFactories(sessionClass);
    VHInstallSessionCreators(sessionClass);
    SEL shared=NSSelectorFromString(@"sharedSession");
    if (VHSignature(object_getClass(sessionClass),shared,"@",@[])) {
        id session=((id (*)(id,SEL))objc_msgSend)(sessionClass,shared);
        VHInstallSessionFactories(object_getClass(session));
    }
}

void DY778InstallViewHistory(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DY778InstallViewHistory(); }); return; }
    static dispatch_once_t once;
    dispatch_once(&once,^{
        VHInstalled=[NSMutableSet new];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note){
            for (NSString *name in note.userInfo[NSLoadedClasses]) {
                if ([@[@"AFDPlayerAndInteractionService",@"AWENetworkService",@"TTHttpTask",@"TTHttpTaskChromium",@"TTConcurrentHttpTask",@"NSURLSession",@"NSURLSessionTask"] containsObject:name]) {
                    dispatch_async(dispatch_get_main_queue(),^{ VHInstallKnownHooks(); }); break;
                }
            }
        }];
    });
    VHInstallKnownHooks();
}
