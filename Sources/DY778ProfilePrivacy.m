// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778ProfilePrivacy.h"
#import "DY778ViewHistory.h"
#import "DY778Core.h"
#import <string.h>

static NSMutableSet<NSString *> *DY778ProfileHooks;

static const char *DY778ProfileUnqualified(const char *type) {
    return type ? type + strspn(type,"rnNoORV") : "";
}
static BOOL DY778ProfileMethodMatches(Method method, char result, NSUInteger arguments, BOOL completion) {
    if (!method || method_getNumberOfArguments(method)!=arguments+2) return NO;
    char type[96]={0};
    method_getReturnType(method,type,sizeof(type));

    if (*DY778ProfileUnqualified(type)!=result) return NO;
    for (NSUInteger i=0;i<arguments;i++) {
        method_getArgumentType(method,(unsigned int)i+2,type,sizeof(type));
        const char *actual=DY778ProfileUnqualified(type);
        if (*actual!='@' || (completion && i==arguments-1 && actual[1]!='?')) return NO;
    }
    return YES;
}
static BOOL DY778ProfileIsBlock(id object) {
    for (Class cls=object_getClass(object);cls;cls=class_getSuperclass(cls)) {
        const char *name=class_getName(cls);
        if (!strcmp(name,"NSBlock") || !strcmp(name,"GSBlock") ||
            !strcmp(name,"__NSGlobalBlock__") || !strcmp(name,"__NSMallocBlock__") || !strcmp(name,"__NSStackBlock__") ||
            !strcmp(name,"_NSConcreteGlobalBlock") || !strcmp(name,"_NSConcreteMallocBlock") || !strcmp(name,"_NSConcreteStackBlock")) return YES;
    }
    return NO;
}
static BOOL DY778ProfileBooleanCompletion(id completion) {
    if (!completion) return YES;
    if (!DY778ProfileIsBlock(completion)) return NO;

    struct BlockLayout { void *isa; int flags,reserved; void *invoke; void *descriptor; };
    const struct BlockLayout *block=(__bridge const void *)completion;
    if (!(block->flags&(1U<<30)) || !block->descriptor) return NO;
    const unsigned char *descriptor=block->descriptor;
    descriptor+=sizeof(unsigned long)*2;
    if (block->flags&(1U<<25)) descriptor+=sizeof(void *)*2;
    const char *type=*(const char *const *)descriptor;
    if (!type || strnlen(type,128)==128) return NO;
    type=DY778ProfileUnqualified(type);
    if (*type++!='v') return NO;
    type+=strspn(type,"0123456789");
    if (*type!='@' || type[1]!='?') return NO;
    type+=2; type+=strspn(type,"0123456789");
    type=DY778ProfileUnqualified(type);
    if (*type!='B' && *type!='c') return NO;
    type++; type+=strspn(type,"0123456789");
    return !*type;
}
static BOOL DY778ProfileCancelUpload(id completion) {
    if (!DY778Bool(@"privacy.disableVisitUpload")) return NO;

    if (completion && DY778ProfileBooleanCompletion(completion)) {

        void (^finished)(BOOL)=[completion copy];
        dispatch_async(dispatch_get_main_queue(),^{ finished(NO); });
    }
    return YES;
}
static void DY778ProfileInstallLanding(NSString *className, NSString *methodName) {
    NSString *key=[NSString stringWithFormat:@"%@.%@",className,methodName];
    if ([DY778ProfileHooks containsObject:key]) return;
    Class cls=NSClassFromString(className); SEL selector=NSSelectorFromString(methodName);
    if (!DY778ProfileMethodMatches(class_getInstanceMethod(cls,selector),'q',0,NO)) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^long long(id owner) {
        if (DY778Bool(@"profile.defaultWorks")) return 0;
        return ((long long (*)(id,SEL))original)(owner,selector);
    });
    BOOL installed=DY778Hook(cls,selector,replacement,&original);
    if (installed) [DY778ProfileHooks addObject:key]; else imp_removeBlock(replacement);
    DY778RecordHook([@"ProfilePrivacy." stringByAppendingString:key],installed);
}
static void DY778ProfileInstallUpload(NSString *className, NSString *methodName, BOOL classMethod, NSUInteger arguments, BOOL completion) {
    NSString *key=[NSString stringWithFormat:@"%@.%@",className,methodName];
    if ([DY778ProfileHooks containsObject:key]) return;
    Class cls=NSClassFromString(className); if (classMethod) cls=object_getClass(cls);
    SEL selector=NSSelectorFromString(methodName);
    if (!DY778ProfileMethodMatches(class_getInstanceMethod(cls,selector),'v',arguments,completion)) return;
    __block IMP original=NULL; IMP replacement=NULL;
    if (arguments==1) {
        replacement=imp_implementationWithBlock(^(id owner,id value) {
            if (DY778ProfileCancelUpload(nil)) return;
            ((void (*)(id,SEL,id))original)(owner,selector,value);
        });
    } else if (arguments==2) {
        replacement=imp_implementationWithBlock(^(id owner,id first,id second) {
            if (DY778ProfileCancelUpload(completion ? second : nil)) return;
            ((void (*)(id,SEL,id,id))original)(owner,selector,first,second);
        });
    } else if (arguments==3 && completion) {
        replacement=imp_implementationWithBlock(^(id owner,id first,id second,id finished) {
            if (DY778ProfileCancelUpload(finished)) return;
            ((void (*)(id,SEL,id,id,id))original)(owner,selector,first,second,finished);
        });
    }
    if (!replacement) return;
    BOOL installed=DY778Hook(cls,selector,replacement,&original);
    if (installed) [DY778ProfileHooks addObject:key]; else imp_removeBlock(replacement);
    DY778RecordHook([@"ProfilePrivacy." stringByAppendingString:key],installed);
}
static void DY778ProfileInstallKnownHooks(void) {
    if (DY778Bool(@"profile.defaultWorks")) {
        DY778ProfileInstallLanding(@"AWEUserTabListModel",@"profileLandingTab");

        DY778ProfileInstallLanding(@"AWEUserProfileTabHelper",@"landingTabType");
    }
    if (!DY778Bool(@"privacy.disableVisitUpload")) return;

    static BOOL transportInstalled=NO;
    if (!transportInstalled) { DY778InstallViewHistory(); transportInstalled=YES; }

    DY778ProfileInstallUpload(@"AWEProfileUserDetailComponent",@"reportUserDetailVisitIfNeeded:",NO,1,NO);
    DY778ProfileInstallUpload(@"AWEProfileRecordHelper",@"postProfileRecordWithParams:",YES,1,NO);
    DY778ProfileInstallUpload(@"AWEProfileRecordHelper",@"postProfileRecordWithParams:completionBlock:",YES,2,YES);
    DY778ProfileInstallUpload(@"AWEProfileRecordHelper",@"postProfileRecordWithKey:valueDic:",YES,2,NO);
    DY778ProfileInstallUpload(@"AWEProfileRecordHelper",@"postProfileRecordWithKey:valueDic:completionBlock:",YES,3,YES);
}
void DY778InstallProfilePrivacy(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DY778InstallProfilePrivacy(); }); return; }
    static dispatch_once_t once;
    dispatch_once(&once,^{
        DY778ProfileHooks=[NSMutableSet new];
        [NSNotificationCenter.defaultCenter addObserverForName:DY778PreferencesChangedNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                NSString *key=note.userInfo[@"key"];
                if (!key.length || [key isEqual:@"profile.defaultWorks"] || [key isEqual:@"privacy.disableVisitUpload"])
                    DY778ProfileInstallKnownHooks();
            }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            for (NSString *name in note.userInfo[NSLoadedClasses]) {
                if ([name isEqual:@"AWEUserTabListModel"] || [name isEqual:@"AWEUserProfileTabHelper"] ||
                    [name isEqual:@"AWEProfileRecordHelper"] || [name isEqual:@"AWEProfileUserDetailComponent"]) {
                    dispatch_async(dispatch_get_main_queue(),^{ DY778ProfileInstallKnownHooks(); }); break;
                }
            }
        }];
    });
    DY778ProfileInstallKnownHooks();
}
