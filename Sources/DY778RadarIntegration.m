// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778Enhancements.h"
#import "DY778RadarUI.h"
#import "DY778AccountScope.h"

static NSMutableArray<NSDictionary *> *DY778RadarDeferredNoticeEvents;
static BOOL DY778RadarNoticeScheduled;
static NSUInteger DY778RadarNoticeGeneration;
static NSString *DY778RadarNoticeAccount;

static void DY778RadarClearPendingNotice(void) {
    DY778RadarNoticeGeneration++; DY778RadarNoticeScheduled = NO;
    [DY778RadarDeferredNoticeEvents removeAllObjects]; DY778RadarNoticeAccount = nil;
    DY778RadarDismissNotice();
}
static BOOL DY778RadarNoticeEnabled(void) {
    return DY778RadarStore.shared.accountID.length && [DY778RadarStore.shared.options[@"enabled"] boolValue] &&
        [DY778RadarStore.shared.options[@"alerts"] boolValue] &&
        [DY778RadarNoticeAccount isEqual:DY778RadarStore.shared.accountID] &&
        [DY778RadarNoticeAccount isEqual:DY778AccountScopeCurrentID()];
}

static void DY778RadarScheduleNotice(void) {
    if (DY778RadarNoticeScheduled || !DY778RadarDeferredNoticeEvents.count) return;
    if (!DY778RadarNoticeEnabled()) { DY778RadarClearPendingNotice(); return; }
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    DY778RadarNoticeScheduled = YES;

    NSUInteger generation = DY778RadarNoticeGeneration;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (generation != DY778RadarNoticeGeneration) return;
        DY778RadarNoticeScheduled = NO;
        if (!DY778RadarNoticeEnabled()) { DY778RadarClearPendingNotice(); return; }
        if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
        if (!DY778RadarActiveWindow()) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (generation == DY778RadarNoticeGeneration) DY778RadarScheduleNotice(); });
            return;
        }
        NSArray *events = [DY778RadarDeferredNoticeEvents copy];
        [DY778RadarDeferredNoticeEvents removeAllObjects];
        DY778RadarShowNotice(events);
    });
}

@protocol DY778RadarChatItem <NSObject>
- (instancetype)initWithIdentifier:(NSString *)identifier;
@end

static NSDictionary *DY778RadarChatPerson(id provider) {
    id context = DY778Read(provider, @"context");
    id conversation = DY778Read(context, @"conversation") ?: DY778Read(context, @"con");
    if ([DY778Read(conversation, @"isGroupChat") boolValue] || [DY778Read(conversation, @"isGroup") boolValue]) return nil;
    NSDictionary *person = DY778RadarProfile(DY778Read(context, @"peerUser"));
    return [person[@"uid"] isEqual:DY778CurrentAccountID()] ? nil : person;
}
void DY778RadarAppendChatItem(id provider, NSMutableArray *items) {
    [DY778RadarMonitor.shared synchronizeAccount];
    NSDictionary *person = DY778RadarChatPerson(provider);
    NSString *uid = person[@"uid"], *account = DY778RadarStore.shared.accountID;
    if (!uid.length || !account.length) return;
    Class cls = NSClassFromString(@"IESIMChatSettingsItemSwitchViewModel");
    Method initializer = class_getInstanceMethod(cls, @selector(initWithIdentifier:));
    if (!initializer || method_getNumberOfArguments(initializer) != 3) return;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(initializer)];
    if (signature.methodReturnType[0] != '@' || [signature getArgumentTypeAtIndex:2][0] != '@') return;
    id toggle = [(id<DY778RadarChatItem>)[cls alloc] initWithIdentifier:@"com.dy778.radar-switch"];
    NSDictionary *target = [DY778RadarStore.shared target:uid];
    BOOL master = [DY778RadarStore.shared.options[@"enabled"] boolValue];
    DY778Write(toggle, @"title", @"对此人特别关注");
    DY778Write(toggle, @"describe", master ? @"前台检测可见数据变化，记录新发现的喜欢作品" : @"先在 DY778 → 特别关注开启总开关");
    DY778Write(toggle, @"isOn", @(master && target && ![target[@"paused"] boolValue]));
    __weak id weakProvider = provider, weakToggle = toggle;
    void (^changed)(BOOL) = ^(BOOL on) {
        [DY778RadarMonitor.shared synchronizeAccount];
        if (![account isEqual:DY778RadarStore.shared.accountID] || ![uid isEqual:DY778RadarChatPerson(weakProvider)[@"uid"]]) return;
        if (![DY778RadarStore.shared.options[@"enabled"] boolValue]) {
            DY778Write(weakToggle, @"isOn", @NO);
            DY778Toast(@"请先在 DY778 → 特别关注开启总开关"); return;
        }
        NSError *error = nil;
        if (on && ![DY778RadarStore.shared target:uid] && ![DY778RadarStore.shared addProfiles:@[person] error:&error]) {
            DY778Write(weakToggle, @"isOn", @NO); DY778Toast(error.localizedDescription ?: @"暂时无法添加此人"); return;
        }
        [DY778RadarStore.shared updateTarget:uid values:@{@"paused": @(!on)}];
        DY778Write(weakToggle, @"isOn", @(on));
        DY778Toast(on ? @"已开启对此人的特别关注" : @"已暂停对此人的特别关注");
    };
    if (toggle && DY778Write(toggle, @"manualSwitchChanged", changed)) [items addObject:toggle];
}
void DY778InstallRadar(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DY778InstallRadar(); }); return; }
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        DY778RadarDeferredNoticeEvents = [NSMutableArray array];
        [NSNotificationCenter.defaultCenter addObserverForName:DY778RadarMonitorAlert object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            NSString *account = DY778RadarStore.shared.accountID;
            NSUInteger generation = DY778RadarNoticeGeneration;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (generation != DY778RadarNoticeGeneration || ![account isEqual:DY778RadarStore.shared.accountID] || ![account isEqual:DY778AccountScopeCurrentID()]) return;
                DY778RadarNoticeAccount = account;
                if ([note.object isKindOfClass:NSArray.class]) [DY778RadarDeferredNoticeEvents addObjectsFromArray:note.object];
                if (DY778RadarDeferredNoticeEvents.count > 100) [DY778RadarDeferredNoticeEvents removeObjectsInRange:NSMakeRange(0, DY778RadarDeferredNoticeEvents.count - 100)];
                DY778RadarScheduleNotice();
            });
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{ DY778RadarScheduleNotice(); });
        }];
        for (NSString *name in @[DY778AccountScopeChangedNotification, UIApplicationWillResignActiveNotification])
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
                DY778RadarClearPendingNotice();
            }];
        [NSNotificationCenter.defaultCenter addObserverForName:DY778RadarStoreChanged object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            if (![DY778RadarStore.shared.options[@"enabled"] boolValue] || ![DY778RadarStore.shared.options[@"alerts"] boolValue]) DY778RadarClearPendingNotice();
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:DY778PreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            [NSNotificationCenter.defaultCenter postNotificationName:DY778RadarThemeChanged object:nil];
        }];
    });
    [DY778RadarMonitor.shared start];
}
void DY778ResetEnhancementSettings(void) {
    [DY778RadarMonitor.shared synchronizeAccount];
    for (NSString *key in @[@"enabled", @"alerts", @"interval", @"retentionDays", @"recordLimit"]) {
        NSDictionary *defaults = @{@"enabled": @NO, @"alerts": @YES, @"interval": @300, @"retentionDays": @7, @"recordLimit": @500};
        [DY778RadarStore.shared setOption:key value:defaults[key]];
    }
    DY778RadarDismissNotice();
    DY778ResetLiveClockPosition();
}
