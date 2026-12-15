// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveTaskTiming.h"
#import "DY778LivePoints.h"
#import "DY778LivePointsPolicy.h"
#import "DY778Core.h"
#import "DY778LiveRequest.h"
#import "DY778AccountScope.h"
#import "DY778LiveTools.h"
#import "DY778LiveOverlays.h"
#import "DY778LiveEntries.h"
#import "DY778LiveRoomContext.h"
#import "DY778QuickSettings.h"

static NSString *const LPOwner = @"DY778.LivePoints";
static NSString *const LPCompletedKey = @"livePoints.completedDay";
static const NSUInteger LPMaxScopes = 128, LPMaxAttempts = 64;

@interface DY778LivePointsRecord : NSObject
@property(nonatomic,copy) NSString *failureReason;
@property(nonatomic,strong) NSDate *failedAt;
@property(nonatomic,strong) NSDate *retryAfter;
@property(nonatomic) NSUInteger failures;
@end
@implementation DY778LivePointsRecord
@end

@interface DY778LivePointsRunner : NSObject
@property(nonatomic,weak) UIViewController *host;
@property(nonatomic,copy) NSString *room, *account, *day, *scope, *status, *ledgerDay;
@property(nonatomic) NSUInteger epoch, requestID, accountGeneration;
@property(nonatomic) BOOL busy, enabledSnapshot, waitingVisibility, waitingConfirmation;
@property(nonatomic,strong) NSHashTable<UIViewController *> *panels;
@property(nonatomic) BOOL pausedForPanel;
@property(nonatomic) NSUInteger intervalMinutes;
@property(nonatomic) DY778TaskTiming timing;
@property(nonatomic) NSTimeInterval enteredAt;
@property(nonatomic,strong) NSDate *roundEndedAt;
@property(nonatomic,strong) NSDate *requestDeadline;
@property(nonatomic,copy) NSNumber *lastTotal;
@property(nonatomic) BOOL awaitingClaim, unverifiedClaim;
@property(nonatomic) long long gained;
@property(nonatomic,strong) NSMutableDictionary<NSString *,DY778LivePointsRecord *> *records;
@property(nonatomic,strong) DY778LivePointsRecord *record;
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic,strong) NSMutableSet<NSString *> *deferredBoxes;
@property(nonatomic,copy) NSString *initializedScope;
@property(nonatomic,copy) NSString *lastResult;
@property(nonatomic,strong) NSDate *lastResultAt;
@end
static DY778LivePointsRunner *LP;

static BOOL LPPanelCoversRoom(UIViewController *host) {
    if (!host || host != LP.host || host.isBeingDismissed || host.isMovingFromParentViewController) return NO;
    BOOL visible = DY778LiveEntriesMenuVisible(host) || DY778LiveAssistantPanelIsPresented(host);
    if (!visible) for (UIViewController *panel in LP.panels) {
        if (panel.isBeingPresented || panel.presentingViewController || panel.viewIfLoaded.window) { visible=YES; break; }
    }
    return visible && [LP.room isEqual:DY778LiveContextRoomID(host)];
}
void DY778LivePointsRegisterPanel(UIViewController *source, UIViewController *panel) {
    if (!NSThread.isMainThread || !panel || !LP.host) return;
    UIWindow *sourceWindow=source.viewIfLoaded.window, *roomWindow=LP.host.viewIfLoaded.window;
    if (!sourceWindow || !roomWindow || DY778QuickOwnsController(source) || (roomWindow!=sourceWindow &&
        (!roomWindow.windowScene || roomWindow.windowScene!=sourceWindow.windowScene))) return;
    if (!DY778LiveToolsOwnerIsCurrent(LP.host,LP.room)) return;
    [LP.panels addObject:panel];
}
@implementation DY778LivePointsRunner
- (void)setStatus:(NSString *)status {
    _status = [status copy];
    // 离开直播间后仍保留最后一次真实结果，设置页可据此判断是否已检查或领取。
    if (self.host && status.length) { self.lastResult = status; self.lastResultAt = NSDate.date; }
}

- (BOOL)canWaitForVisibility {
    return DY778Bool(@"livePoints.enabled") && UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
        self.host && self.room.length && DY778AccountScopeMatches(self.account,self.accountGeneration) && !DY778LiveToolsStealthActive();
}
- (BOOL)current {
    return [self canWaitForVisibility] && !LPPanelCoversRoom(self.host) && DY778LiveToolsOwnerIsCurrent(self.host,self.room) && DY778LiveToolsIsRoomVisible(self.room);
}
- (BOOL)pauseIfCovered {
    if (![self canWaitForVisibility] || !LPPanelCoversRoom(self.host)) return NO;

    self.pausedForPanel = YES;
    self.waitingVisibility = YES;
    [self.timer invalidate]; self.timer = nil;
    return YES;
}
- (void)notify { [NSNotificationCenter.defaultCenter postNotificationName:@"DY778LivePointsChanged" object:nil]; }
- (void)finishBatch {
    if (self.gained > 0) {
        DY778ShowToast(@"livePoints",[NSString stringWithFormat:@"本次自动领取 %lld 积分",self.gained],NO,YES);
        self.gained = 0;
    }
}
- (void)stop {
    self.epoch++; self.waitingVisibility = NO; self.pausedForPanel = NO;
    [self.timer invalidate]; self.timer = nil; self.busy = NO;
    if ([self current]) [self finishBatch];
    self.gained = 0;
    [DY778RadarNetwork.shared cancelOwner:LPOwner];
}
- (void)schedule:(NSTimeInterval)delay {
    [self.timer invalidate]; self.timer = nil;
    if (![self canWaitForVisibility] || [self pauseIfCovered]) return;
    __weak typeof(self) weak = self;
    self.timer = [NSTimer timerWithTimeInterval:MAX(2,delay) repeats:NO block:^(__unused NSTimer *timer){ weak.timer = nil; [weak tick]; }];
    self.timer.tolerance = 1;
    [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes];
}

- (double)startWait {
    double daySeconds=fmod(NSDate.date.timeIntervalSince1970+8*3600,86400);
    return DY778TaskWait(self.timing,86400-daySeconds,NSProcessInfo.processInfo.systemUptime-self.enteredAt);
}
- (BOOL)waitingForStart {
    double wait=[self startWait];
    if (wait<=0) return NO;
    self.status=self.timing.mode==DY778TaskRemaining ? @"等待当日结束前的领取时段（北京时间）" : @"等待入场延时结束";
    [self schedule:wait];

    self.timer.fireDate=[NSDate.date dateByAddingTimeInterval:MAX(0.05,wait)];
    self.timer.tolerance=0.05;
    [self notify]; return YES;
}
- (void)waitAfterRound {
    NSTimeInterval delay=[self.roundEndedAt timeIntervalSinceDate:NSDate.date]+self.intervalMinutes*60;
    if (delay<=0) { self.roundEndedAt=nil; [self tick]; return; }
    NSString *reason = self.waitingConfirmation ? @"该档已提交，等候任务回读" : @"等待下一轮检查";
    self.status=[NSString stringWithFormat:@"%@（间隔 %lu 分钟）",reason,(unsigned long)self.intervalMinutes];

    [self schedule:delay]; [self notify];
}
- (void)preferencesChanged {
    if (self.enabledSnapshot != DY778Bool(@"livePoints.enabled")) { self.roundEndedAt=nil; [self refresh]; return; }
    NSUInteger minutes=DY778LivePointsMinutes(DY778Number(@"livePoints.checkMinutes"));
    DY778TaskTiming timing=DY778TimingFor(@"livePoints");
    BOOL changed=timing.mode!=self.timing.mode || timing.seconds!=self.timing.seconds;
    self.timing=timing;
    if (!changed && self.intervalMinutes==minutes) return;
    self.intervalMinutes=minutes;

    if (!self.busy && [self current]) {
        if (changed || self.record.failedAt) [self tick];
        else if (self.roundEndedAt) [self waitAfterRound];
    }
}
- (void)refresh {
    self.timing=DY778TimingFor(@"livePoints");
    if (self.accountGeneration!=DY778AccountScopeGeneration() || ![self.account isEqual:DY778AccountScopeCurrentID()]) self.enteredAt=0;
    self.enabledSnapshot = DY778Bool(@"livePoints.enabled");
    self.intervalMinutes = DY778LivePointsMinutes(DY778Number(@"livePoints.checkMinutes"));
    [self stop];
    self.account = DY778AccountScopeCurrentID(); self.accountGeneration = DY778AccountScopeGeneration();
    self.status = !self.enabledSnapshot ? @"自动领取已关闭" : @"等待可见直播间；在前台自动检查";

    if ([self canWaitForVisibility]) {
        [self tick];
    } else {
        [self notify];
    }
}
- (NSTimeInterval)remainingRetryForRecord:(DY778LivePointsRecord *)record {
    if (!record.failedAt) return 0;
    NSTimeInterval elapsed = [NSDate.date timeIntervalSinceDate:record.failedAt];
    NSTimeInterval minimum = MAX(self.intervalMinutes * 60, [record.retryAfter timeIntervalSinceDate:record.failedAt]);
    return MAX(0, minimum - elapsed);
}
- (void)failed:(NSString *)status {
    self.record.failures = MIN(self.record.failures + 1, 4);
    NSTimeInterval delay = MIN(900,60 * (1 << self.record.failures));
    self.record.failedAt = NSDate.date; self.record.failureReason=status;
    self.record.retryAfter = [self.record.failedAt dateByAddingTimeInterval:delay];
    self.status = status;

    [self finishBatch]; [self notify]; [self schedule:[self remainingRetryForRecord:self.record]];
}

- (NSDictionary *)completionLedger {
    return [DY778Preferences() dictionaryForKey:LPCompletedKey];
}
- (NSMutableDictionary *)editableLedger {
    NSDictionary *ledger = [self completionLedger];
    return [self.day isEqual:ledger[@"day"]] ? [ledger mutableCopy] : [@{@"day":self.day} mutableCopy];
}
- (NSArray<NSString *> *)submittedBoxes {
    NSDictionary *ledger = [self completionLedger];
    id byAccount = ledger[@"submitted"];
    if (![self.day isEqual:ledger[@"day"]] || ![byAccount isKindOfClass:NSDictionary.class] || !self.account.length) return @[];
    id boxes = byAccount[self.account];
    return [boxes isKindOfClass:NSArray.class] ? boxes : @[];
}
- (BOOL)hasUnconfirmedSubmission {
    NSArray *confirmed=[self confirmedBoxes];
    for (NSString *box in [self submittedBoxes]) if (![confirmed containsObject:box]) return YES;
    return NO;
}
- (NSArray<NSString *> *)confirmedBoxes {
    NSDictionary *ledger=[self completionLedger];
    id byAccount=ledger[@"confirmed"];
    if (![self.day isEqual:ledger[@"day"]] || ![byAccount isKindOfClass:NSDictionary.class] || !self.account.length) return @[];
    id boxes=byAccount[self.account];
    return [boxes isKindOfClass:NSArray.class] ? boxes : @[];
}
- (BOOL)reserveBox:(NSString *)box {
    NSArray *boxes = [self submittedBoxes];
    if (boxes.count >= LPMaxAttempts || [boxes containsObject:box]) return NO;
    NSMutableDictionary *ledger = [self editableLedger];
    id saved = ledger[@"submitted"];
    NSMutableDictionary *byAccount = [saved isKindOfClass:NSDictionary.class] ? [saved mutableCopy] : [NSMutableDictionary new];
    byAccount[self.account] = [boxes arrayByAddingObject:box];
    ledger[@"submitted"] = byAccount;
    [DY778Preferences() setObject:ledger forKey:LPCompletedKey];
    return YES;
}
- (void)reconcileSubmitted:(NSDictionary *)state allowRetry:(BOOL)allowRetry {
    NSMutableArray *remaining=[[self submittedBoxes] mutableCopy];
    NSMutableDictionary *ledger=[self editableLedger];
    NSMutableDictionary *confirmed=[ledger[@"confirmed"] isKindOfClass:NSDictionary.class] ? [ledger[@"confirmed"] mutableCopy] : [NSMutableDictionary new];
    NSMutableSet *finished=[NSMutableSet setWithArray:[confirmed[self.account] isKindOfClass:NSArray.class] ? confirmed[self.account] : @[]];
    for (NSString *box in state[@"states"])
        if ([state[@"states"][box] integerValue]==3) [finished addObject:box];
    for (NSString *box in [remaining copy]) {
        NSNumber *status=state[@"states"][box];

        if (allowRetry && status.integerValue==2 && ![finished containsObject:box]) [remaining removeObject:box];
    }
    confirmed[self.account]=finished.allObjects; ledger[@"confirmed"]=confirmed;
    NSMutableDictionary *accounts=[ledger[@"submitted"] isKindOfClass:NSDictionary.class] ? [ledger[@"submitted"] mutableCopy] : [NSMutableDictionary new];
    accounts[self.account]=remaining;
    ledger[@"submitted"]=accounts;
    [DY778Preferences() setObject:ledger forKey:LPCompletedKey];
}
- (BOOL)completedForDay:(NSString *)day {
    NSDictionary *ledger=[self completionLedger]; id accounts=ledger[@"accounts"];
    return [day isEqual:ledger[@"day"]] && [accounts isKindOfClass:NSArray.class] && [accounts containsObject:self.account];
}
- (void)finishDayWithUnverifiedCredit:(BOOL)unverified {
    NSDictionary *saved=[self completionLedger];
    BOOL sameDay=[self.day isEqual:saved[@"day"]];
    NSArray *accounts=sameDay && [saved[@"accounts"] isKindOfClass:NSArray.class] ? saved[@"accounts"] : @[];
    NSArray *pending=sameDay && [saved[@"unverifiedCredit"] isKindOfClass:NSArray.class] ? saved[@"unverifiedCredit"] : @[];
    BOOL wasPending=[pending containsObject:self.account];
    if (![accounts containsObject:self.account] || (unverified && !wasPending)) {
        NSMutableDictionary *ledger=[self editableLedger];
        if (![accounts containsObject:self.account]) ledger[@"accounts"]=[accounts arrayByAddingObject:self.account];
        if (unverified && !wasPending) ledger[@"unverifiedCredit"]=[pending arrayByAddingObject:self.account];
        [DY778Preferences() setObject:ledger forKey:LPCompletedKey];
    }
    NSString *status=(unverified || wasPending) ? @"今日任务已全部领取，最后一档到账金额待核实" : @"今日积分已全部领取，不再检查";

    if (!self.timer && [self.status isEqual:status]) return;
    self.roundEndedAt=nil; self.waitingVisibility=NO; self.status=status;
    [self.timer invalidate]; self.timer = nil;
    [self finishBatch]; [self notify];

}
- (void)consume:(NSDictionary *)state {
    self.lastTotal = state[@"total"];
    self.record.failures = 0; self.record.retryAfter = nil; self.record.failedAt = nil; self.record.failureReason=nil;
    if ([state[@"done"] boolValue]) {
        [self finishDayWithUnverifiedCredit:self.unverifiedClaim]; return;
    }
    if ([self pauseIfCovered]) { [self notify]; return; }
    NSArray *submitted = [self submittedBoxes];
    NSArray *confirmed=[self confirmedBoxes];
    self.waitingConfirmation = NO;
    for (NSString *box in state[@"ready"]) {
        if ([confirmed containsObject:box]) continue;
        if ([submitted containsObject:box] || [self.deferredBoxes containsObject:box]) { self.waitingConfirmation = YES; continue; }
        if (submitted.count >= LPMaxAttempts) break;
        if ([self waitingForStart]) { [self finishBatch]; return; }

        [self request:@"click" box:box]; return;
    }

    self.roundEndedAt=NSDate.date;
    [self finishBatch]; [self waitAfterRound];
}
- (void)request:(NSString *)operation box:(NSString *)box {
    if ([self pauseIfCovered]) return;
    if (![self current] || self.busy || !self.record || ![self.day isEqual:DY778LivePointsDay(NSDate.date)]) {

        return;
    }

    self.busy = YES; self.awaitingClaim = box != nil;
    self.requestDeadline = [NSDate.date dateByAddingTimeInterval:60];
    NSUInteger epoch = self.epoch, requestID = ++self.requestID;
    NSString *scope = self.scope, *day = self.day;
    if ([operation isEqual:@"enter"]) self.initializedScope=scope;
    NSMutableDictionary *params = [@{@"room_id":self.room} mutableCopy];
    if (box) params[@"box_id"] = @([box longLongValue]);
    NSString *url = [@"https://webcast.amemv.com/webcast/quiz/box/" stringByAppendingString:operation];

    [self schedule:60];
    DY778RadarIsCurrent guard = ^BOOL{
        return epoch == self.epoch && requestID == self.requestID && self.busy &&
            [scope isEqual:self.scope] && [day isEqual:DY778LivePointsDay(NSDate.date)] &&
            ([self current] || ([self canWaitForVisibility] && LPPanelCoversRoom(self.host)));
    };
    DY778RadarIsCurrent beginSubmission = nil;
    __block BOOL handedOff = NO;
    if (box) beginSubmission = ^BOOL{
        if (!guard() || ![self current] || [self startWait]>0 || ![self reserveBox:box]) return NO;
        handedOff = YES;
        return YES;
    };
    DY778LiveRequestWithSubmission(url,@"GET",params,LPOwner,guard,beginSubmission,^(id body,NSError *error){

        if (epoch != self.epoch || requestID != self.requestID || !self.busy || ![scope isEqual:self.scope]) return;
        self.busy = NO;
        BOOL covered = [self pauseIfCovered];
        if (![self current] && !covered) return;
        if (covered && box && !handedOff) return;
        if (![day isEqual:DY778LivePointsDay(NSDate.date)]) { [self tick]; return; }
        if ([operation isEqual:@"enter"]) {

            NSDictionary *entered = (covered && !error) ? DY778LivePointsParse(body) : nil;
            if (entered) {
                self.lastTotal=entered[@"total"];
                [self reconcileSubmitted:entered allowRetry:NO];
                if ([entered[@"done"] boolValue]) { [self finishDayWithUnverifiedCredit:NO]; return; }
            }
            [self request:@"refresh" box:nil];
            return;
        }
        NSDictionary *state = error ? nil : DY778LivePointsParse(body);
        NSNumber *score = box && state ? DY778LivePointsReceipt(body,box) : nil;
        NSNumber *total = state[@"total"];
        BOOL balanceMismatch = score && ((total && total.longLongValue < score.longLongValue) ||
            (self.lastTotal && (!total || total.longLongValue - self.lastTotal.longLongValue != score.longLongValue)));
        if (box) {

            if (!self.deferredBoxes) self.deferredBoxes=[NSMutableSet new];
            [self.deferredBoxes addObject:box];
            self.unverifiedClaim=!score || balanceMismatch;
            if (score && !balanceMismatch) self.gained += score.longLongValue;
            if (state) {
                self.lastTotal=state[@"total"];
                [self reconcileSubmitted:state allowRetry:NO];
            }

            self.status=@"正在核对领取结果"; [self notify];
            // 官方 status 读取带固定 box_id，refresh 只需 room_id 且返回完整档位，用它核对领取结果。
            [self request:@"refresh" box:nil];
            return;
        }
        if (!state) {

            NSString *reason=error ? [NSString stringWithFormat:@"积分任务请求失败（%ld）",(long)error.code] : @"积分任务列表无法识别";
            [self failed:[reason stringByAppendingString:@"，稍后重试"]];
            return;
        }
        [self reconcileSubmitted:state allowRetry:YES];
        [self consume:state];
    });
}
- (void)tick {
    if ([self pauseIfCovered]) return;
    BOOL resumingPanel = self.pausedForPanel;
    self.pausedForPanel = NO;
    if (![self current]) {

        if (self.busy) [self stop];
        self.waitingVisibility=YES;
        [self schedule:5];
        return;
    }
    self.waitingVisibility=NO;
    if (self.enteredAt<=0) self.enteredAt=NSProcessInfo.processInfo.systemUptime;
    NSString *day = DY778LivePointsDay(NSDate.date);
    if (self.day && ![day isEqual:self.day]) [self stop];
    if (self.busy) {
        NSTimeInterval remaining = [self.requestDeadline timeIntervalSinceDate:NSDate.date];
        if (remaining > 0) { [self schedule:remaining]; return; }
        self.requestID++; self.busy = NO;
        [DY778RadarNetwork.shared cancelOwner:LPOwner];
        if (self.awaitingClaim) {
            self.unverifiedClaim=YES;
            if (!self.deferredBoxes) self.deferredBoxes=[NSMutableSet new];
            [self.deferredBoxes addObjectsFromArray:[self submittedBoxes]];

            [self request:@"refresh" box:nil];
        } else {  [self failed:@"积分任务列表请求超时，稍后重试"]; }
        return;
    }

    id savedDay=[self completionLedger][@"day"];
    if ((self.ledgerDay && [day compare:self.ledgerDay] == NSOrderedAscending) ||
        ([savedDay isKindOfClass:NSString.class] && [day compare:savedDay]==NSOrderedAscending)) {
        self.status = @"系统日期已回退，等待日期恢复后检查"; [self notify]; [self schedule:60]; return;
    }
    if (![day isEqual:self.ledgerDay]) { [self.records removeAllObjects]; self.ledgerDay = day; }
    self.day = day;
    NSString *scope=[NSString stringWithFormat:@"%@/%@/%@",self.account,day,self.room];
    if (![scope isEqual:self.scope]) {
        self.roundEndedAt=nil;
        self.deferredBoxes=[NSMutableSet new]; // 进入新房间时清空已提交记录
    }
    self.scope=scope;
    if ([self completedForDay:day]) {
        self.record=nil;
        [self finishDayWithUnverifiedCredit:NO];
        return;
    }
    self.record = self.records[self.scope];
    if (!self.record && self.records.count >= LPMaxScopes) {

        for (NSString *oldScope in self.records.allKeys) {
            if ([self remainingRetryForRecord:self.records[oldScope]] <= 0) {
                [self.records removeObjectForKey:oldScope]; break;
            }
        }
    }
    if (!self.record && self.records.count < LPMaxScopes) {
        self.record = [DY778LivePointsRecord new]; self.records[self.scope] = self.record;
    }
    if (!self.record) {

        self.status = @"其他直播间正在等待重试，稍后检查"; [self notify]; [self schedule:60]; return;
    }
    NSTimeInterval wait = [self remainingRetryForRecord:self.record];
    if (wait > 0) {

        self.status = @"积分检查暂缓，稍后自动重试"; [self notify]; [self schedule:wait]; return;
    }
    if (self.roundEndedAt && [self.roundEndedAt timeIntervalSinceDate:NSDate.date]+self.intervalMinutes*60>0) {
        [self waitAfterRound]; return;
    }
    if ([self waitingForStart]) return;

    if (!resumingPanel || self.roundEndedAt) {
        self.unverifiedClaim=NO;
        [self.deferredBoxes removeAllObjects];
    }
    self.roundEndedAt=nil;
    self.status = @"正在静默检查可领取积分"; [self notify];
    NSString *operation=![self.initializedScope isEqual:self.scope] ? @"enter" : @"refresh";

    [self request:operation box:nil];
}
@end
static void LPStart(void) {
    if (LP) return;
    LP = [DY778LivePointsRunner new]; LP.records = [NSMutableDictionary new];
    [NSNotificationCenter.defaultCenter addObserver:LP selector:@selector(preferencesChanged) name:DY778PreferencesChangedNotification object:nil];
    for (NSString *name in @[UIApplicationDidBecomeActiveNotification,UIApplicationSignificantTimeChangeNotification,DY778AccountScopeChangedNotification])
        [NSNotificationCenter.defaultCenter addObserver:LP selector:@selector(refresh) name:name object:nil];
    [NSNotificationCenter.defaultCenter addObserver:LP selector:@selector(stop) name:UIApplicationWillResignActiveNotification object:nil];
}
void DY778LivePointsBind(UIViewController *host,NSString *room) {
    if (!NSThread.isMainThread || !host || !room.length) return;
    LPStart(); NSString *account = DY778AccountScopeCurrentID(); NSUInteger generation = DY778AccountScopeGeneration();
    if (LP.host == host && [LP.room isEqual:room] && [LP.account isEqual:account] && LP.accountGeneration == generation) {
        if ([LP pauseIfCovered]) return;
        if ((LP.pausedForPanel || LP.waitingVisibility) && [LP current]) [LP tick];
        else if (!LP.busy && !LP.timer && DY778Bool(@"livePoints.enabled") && [LP current] &&
                 ![LP completedForDay:DY778LivePointsDay(NSDate.date)]) [LP refresh];
        return;
    }

    if (LP.host && !DY778LiveToolsOwnerIsCurrent(host,room) && (LPPanelCoversRoom(LP.host) ||
        (DY778LiveToolsOwnerIsCurrent(LP.host,LP.room) && DY778LiveToolsIsRoomVisible(LP.room)))) {

        return;
    }

    [LP stop]; LP.enteredAt=0; LP.panels = [NSHashTable weakObjectsHashTable]; LP.roundEndedAt=nil; LP.host = host; LP.room = room; [LP refresh];
}
void DY778LivePointsUnbind(UIViewController *host) {
    if (!NSThread.isMainThread || LP.host != host) return;

    [LP stop]; [LP.panels removeAllObjects]; LP.roundEndedAt=nil; LP.enteredAt=0; LP.host = nil; LP.status = @"等待进入直播间"; [LP notify];
}
void DY778LivePointsPauseOrUnbind(UIViewController *host) {
    if (!NSThread.isMainThread || !host || LP.host != host) return;
    if (![LP pauseIfCovered]) DY778LivePointsUnbind(host);
}

static NSString *LPClock(NSDate *date) {
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:8*3600];
    formatter.dateFormat = @"HH:mm";
    return [formatter stringFromDate:date];
}
NSString *DY778LivePointsStatus(void) {
    if (LP.pausedForPanel && DY778Bool(@"livePoints.enabled"))
        return [NSString stringWithFormat:@"插件面板已打开，检查已暂停 · %@",LP.lastResult ?: @"返回直播间后继续"];
    if (LP && !LP.host && LP.lastResult.length && LP.lastResultAt && DY778Bool(@"livePoints.enabled"))
        return [NSString stringWithFormat:@"直播间不在前台，已暂停 · %@ 上次：%@",LPClock(LP.lastResultAt),LP.lastResult];
    return LP.status ?: @"开启后，进入直播间自动检查；后台暂停";
}
