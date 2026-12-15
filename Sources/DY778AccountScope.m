// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778AccountScope.h"
#import <objc/runtime.h>
#import <objc/message.h>
#include <string.h>

NSNotificationName const DY778AccountScopeChangedNotification = @"DY778.AccountScopeChanged";
static NSString *DY778ScopeAccount;
static NSUInteger DY778ScopeEpoch = 1;
static NSUInteger DY778ScopeMutations;
static BOOL DY778ScopeNotificationPending;
static _Thread_local BOOL DY778ScopeReading;
static NSObject *DY778ScopeLock(void) {
    static NSObject *lock; static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSObject new]; }); return lock;
}
static const char *DY778ScopeType(const char *type) {
    while (*type && strchr("rnNoORV", *type)) type++;
    return type;
}
static BOOL DY778ScopeMethod(id receiver, SEL selector, const char *result, const char *argument) {
    Method method = class_getInstanceMethod(object_getClass(receiver), selector);
    if (!method || method_getNumberOfArguments(method) != (argument ? 3u : 2u)) return NO;
    char type[64]; method_getReturnType(method, type, sizeof(type));
    if (strcmp(DY778ScopeType(type), result)) return NO;
    if (argument) { method_getArgumentType(method, 2, type, sizeof(type)); if (strcmp(DY778ScopeType(type), argument)) return NO; }
    return YES;
}
static BOOL DY778ScopeBool(id service, NSString *name, BOOL *value) {
    SEL selector = NSSelectorFromString(name);
    if (!DY778ScopeMethod(service, selector, "B", NULL) && !DY778ScopeMethod(service, selector, "c", NULL)) return NO;
    *value = ((BOOL (*)(id, SEL))objc_msgSend)(service, selector); return YES;
}
static BOOL DY778ScopeReady(id service) {
    BOOL login = NO, switching = YES, logout = YES, loginFlow = YES;
    return DY778ScopeBool(service, @"isLogin", &login) && login &&
        DY778ScopeBool(service, @"isSwitchingAccount", &switching) && !switching &&
        DY778ScopeBool(service, @"inLogoutProcedure", &logout) && !logout &&
        DY778ScopeBool(service, @"inLoginProcedureOpt", &loginFlow) && !loginFlow;
}
static NSString *DY778ScopeReadNative(void) {
    Class cls = NSClassFromString(@"AWEUserService"); SEL shared = NSSelectorFromString(@"sharedService");
    if (!DY778ScopeMethod(cls, shared, "@", NULL)) return @"";
    @try {
        id service = ((id (*)(id, SEL))objc_msgSend)(cls, shared);
        SEL selector = NSSelectorFromString(@"userID");
        if (!DY778ScopeReady(service) || !DY778ScopeMethod(service, selector, "@", NULL)) return @"";
        id value = ((id (*)(id, SEL))objc_msgSend)(service, selector);
        NSString *uid = [value isKindOfClass:NSString.class] ? [value copy] :
            [value isKindOfClass:NSNumber.class] ? [value stringValue] : @"";
        if (!uid.length || uid.length > 80 || [uid isEqual:@"0"] ||
            [uid rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet]].location != NSNotFound) return @"";

        id checked = ((id (*)(id, SEL))objc_msgSend)(service, selector);
        NSString *check = [checked isKindOfClass:NSString.class] ? checked :
            [checked isKindOfClass:NSNumber.class] ? [checked stringValue] : @"";
        return [uid isEqual:check] && DY778ScopeReady(service) ? uid : @"";
    } @catch (__unused NSException *exception) { return @""; }
}
static void DY778ScopeQueueNotification(void) {
    @synchronized (DY778ScopeLock()) {
        if (DY778ScopeNotificationPending) return;
        DY778ScopeNotificationPending = YES;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        @synchronized (DY778ScopeLock()) { DY778ScopeNotificationPending = NO; }
        [NSNotificationCenter.defaultCenter postNotificationName:DY778AccountScopeChangedNotification object:nil];
    });
}
NSString *DY778AccountScopeCurrentID(void) {
    if (DY778ScopeReading) return @"";
    DY778ScopeReading = YES;
    @try {
        NSUInteger epoch;
        @synchronized (DY778ScopeLock()) {
            if (DY778ScopeMutations) return @"";
            epoch = DY778ScopeEpoch;
        }

        NSString *account = DY778ScopeReadNative();
        BOOL changed = NO;
        @synchronized (DY778ScopeLock()) {
            if (DY778ScopeMutations || epoch != DY778ScopeEpoch) return @"";
            changed = ![(DY778ScopeAccount ?: @"") isEqual:account];
            if (changed) { DY778ScopeAccount = [account copy]; DY778ScopeEpoch++; }
        }
        if (changed) DY778ScopeQueueNotification();
        return account;
    } @finally { DY778ScopeReading = NO; }
}
NSString *DY778AccountScopeKnownID(void) {
    return DY778AccountScopeCaptureKnownID(NULL);
}
NSString *DY778AccountScopeCaptureKnownID(NSUInteger *generation) {
    @synchronized (DY778ScopeLock()) {
        if (generation) *generation = DY778ScopeEpoch;
        return DY778ScopeAccount ?: @"";
    }
}
NSUInteger DY778AccountScopeGeneration(void) {
    (void)DY778AccountScopeCurrentID();
    @synchronized (DY778ScopeLock()) { return DY778ScopeEpoch; }
}
BOOL DY778AccountScopeMatches(NSString *account, NSUInteger generation) {
    if (!account.length || ![account isEqual:DY778AccountScopeCurrentID()]) return NO;
    @synchronized (DY778ScopeLock()) { return generation == DY778ScopeEpoch && [account isEqual:DY778ScopeAccount]; }
}
static NSMutableSet *DY778ScopeHooks;
static void DY778ScopeBeginMutation(void) {
    @synchronized (DY778ScopeLock()) {
        DY778ScopeMutations++; DY778ScopeAccount = @""; DY778ScopeEpoch++;
    }
    DY778ScopeQueueNotification();
}
static void DY778ScopeEndMutation(void) {
    @synchronized (DY778ScopeLock()) { if (DY778ScopeMutations) DY778ScopeMutations--; }
    (void)DY778AccountScopeCurrentID();
}
static void DY778ScopeHook(NSString *className, NSString *selectorName, BOOL booleanArgument) {
    Class cls = NSClassFromString(className); SEL selector = NSSelectorFromString(selectorName);
    NSString *key = [className stringByAppendingFormat:@".%@", selectorName];
    if ([DY778ScopeHooks containsObject:key]) return;
    Method method = class_getInstanceMethod(cls, selector);
    if (!method || method_getNumberOfArguments(method) != 3) return;
    char type[64]; method_getReturnType(method, type, sizeof(type));
    if (strcmp(DY778ScopeType(type), "v")) return;
    method_getArgumentType(method, 2, type, sizeof(type));
    if (booleanArgument ? strcmp(DY778ScopeType(type), "B") && strcmp(DY778ScopeType(type), "c") : strcmp(DY778ScopeType(type), "@")) return;
    IMP original = method_getImplementation(method), replacement;
    if (booleanArgument) replacement = imp_implementationWithBlock(^(id receiver, BOOL value) {
        DY778ScopeBeginMutation();
        @try { ((void (*)(id, SEL, BOOL))original)(receiver, selector, value); }
        @finally { DY778ScopeEndMutation(); }
    });
    else replacement = imp_implementationWithBlock(^(id receiver, id value) {
        DY778ScopeBeginMutation();
        @try { ((void (*)(id, SEL, id))original)(receiver, selector, value); }
        @finally { DY778ScopeEndMutation(); }
    });
    if (!class_addMethod(cls, selector, replacement, method_getTypeEncoding(method)))
        method_setImplementation(class_getInstanceMethod(cls, selector), replacement);
    [DY778ScopeHooks addObject:key];
}
static void DY778ScopeInstallHooks(void) {
    @synchronized (DY778ScopeLock()) {
        if (!DY778ScopeHooks) DY778ScopeHooks = [NSMutableSet new];
        DY778ScopeHook(@"DYUserServiceImp", @"setIsSwitchingAccount:", YES);
        DY778ScopeHook(@"AWEUserContextManager", @"setInLoginProcedure:", YES);
        DY778ScopeHook(@"AWEUserContextManager", @"setInLogoutProcedure:", YES);
        DY778ScopeHook(@"DYUserServiceImp", @"didFinishLoginWithUid:", NO);
        DY778ScopeHook(@"DYUserServiceImp", @"didFinishLogoutWithUid:", NO);
    }
    (void)DY778AccountScopeCurrentID();
}
void DY778InstallAccountScope(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            for (NSString *name in note.userInfo[NSLoadedClasses])
                if ([@[@"AWEUserService", @"DYUserServiceImp", @"AWEUserContextManager"] containsObject:name]) {
                    dispatch_async(dispatch_get_main_queue(), ^{ DY778ScopeInstallHooks(); }); break;
                }
        }];
    });
    DY778ScopeInstallHooks();
}
