// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778DrawReminder.h"
#import "DY778DrawReminderPolicy.h"
#import "DY778Core.h"
#import "DY778Avatar.h"
#import "DY778LiveRoomContext.h"
#import "DY778LiveTools.h"
#import "DY778LuckyFilter.h"
#include <math.h>
#include <string.h>
#include <mach/mach_time.h>
BOOL DY778LiveRoomRouteAvailable(NSDictionary *target) {
    NSString *route=DY778DrawReminderRoute(target);
    Class router=NSClassFromString(@"AWERouter"); SEL sel=NSSelectorFromString(@"transferToURLString:");
    NSMethodSignature *sig=[router methodSignatureForSelector:sel];
    return route.length && sig.numberOfArguments==3 && strchr("Bc",*sig.methodReturnType) && *[sig getArgumentTypeAtIndex:2]=='@';
}
NSString *DY778NavigateToLiveRoom(NSDictionary *target) {
    if (!DY778LiveRoomRouteAvailable(target)) return @"当前版本暂不支持快捷进入直播间";
    NSString *route=DY778DrawReminderRoute(target);
    Class router=NSClassFromString(@"AWERouter"); SEL sel=NSSelectorFromString(@"transferToURLString:");
    return ((BOOL (*)(id,SEL,id))objc_msgSend)(router,sel,route) ? nil : @"未能打开直播入口，请稍后从主播主页进入";
}
static double DRClock(void) { static mach_timebase_info_data_t scale; static dispatch_once_t once; dispatch_once(&once,^{ mach_timebase_info(&scale); }); return (double)mach_continuous_time()*scale.numer/scale.denom/1e9; }
@interface DY778DrawCard : UIViewController
@property(nonatomic,strong) NSDictionary *record;
@property(nonatomic,strong) UILabel *countdown;
@property(nonatomic,copy) void (^choice)(BOOL);
- (void)updateRemaining:(double)remaining;
@end
@implementation DY778DrawCard
- (void)viewDidLoad {
    [super viewDidLoad]; DY778StyleController(self); self.view.backgroundColor=[UIColor.blackColor colorWithAlphaComponent:.35];
    UIView *card=[UIView new]; card.backgroundColor=DY778CardBackground(); card.layer.cornerRadius=22; card.clipsToBounds=YES; card.translatesAutoresizingMaskIntoConstraints=NO; [self.view addSubview:card];
    UIScrollView *scroll=[UIScrollView new]; scroll.translatesAutoresizingMaskIntoConstraints=NO; [card addSubview:scroll];
    UIStackView *stack=[UIStackView new]; stack.axis=UILayoutConstraintAxisVertical; stack.spacing=11; stack.translatesAutoresizingMaskIntoConstraints=NO; [scroll addSubview:stack];
    UILabel *heading=[self label:[self.record[@"kind"] isEqual:@"lucky"] ? @"福袋即将开奖" : @"超级福袋即将开奖" style:UIFontTextStyleHeadline]; [stack addArrangedSubview:heading];
    UIImageView *avatar=[UIImageView new]; avatar.clipsToBounds=YES; avatar.layer.cornerRadius=25; avatar.contentMode=UIViewContentModeScaleAspectFill;
    [NSLayoutConstraint activateConstraints:@[[avatar.widthAnchor constraintEqualToConstant:50],[avatar.heightAnchor constraintEqualToConstant:50]]];
    DY778LoadAvatar(avatar,self.record[@"avatar"],self.record[@"room"]);
    UILabel *name=[self label:[self.record[@"name"] length] ? self.record[@"name"] : @"已参与的直播间" style:UIFontTextStyleBody];
    NSString *handle=[self.record[@"handle"] length] ? [@"抖音号：" stringByAppendingString:self.record[@"handle"]] : @"抖音号暂未返回";
    UILabel *account=[self label:handle style:UIFontTextStyleCaption1]; account.textColor=UIColor.secondaryLabelColor;
    UIStackView *person=[[UIStackView alloc] initWithArrangedSubviews:@[name,account]]; person.axis=UILayoutConstraintAxisVertical; person.spacing=4;
    UIStackView *host=[[UIStackView alloc] initWithArrangedSubviews:@[avatar,person]]; host.spacing=12; host.alignment=UIStackViewAlignmentCenter; [stack addArrangedSubview:host];
    UIView *prizeCard=[UIView new]; prizeCard.backgroundColor=[UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        return traits.userInterfaceStyle==UIUserInterfaceStyleDark ? [UIColor colorWithRed:.24 green:.18 blue:.09 alpha:1] : [UIColor colorWithRed:1 green:.94 blue:.81 alpha:1];
    }]; prizeCard.layer.cornerRadius=14; [stack addArrangedSubview:prizeCard];
    UILabel *prizeTitle=[self label:@"本轮奖品" style:UIFontTextStyleCaption1]; prizeTitle.textAlignment=NSTextAlignmentCenter; prizeTitle.textColor=UIColor.secondaryLabelColor;
    UILabel *prize=[self label:[self.record[@"prize"] length] ? self.record[@"prize"] : @"本场福袋" style:UIFontTextStyleHeadline]; prize.textAlignment=NSTextAlignmentCenter;
    UIStackView *prizes=[[UIStackView alloc] initWithArrangedSubviews:@[prizeTitle,prize]]; prizes.axis=UILayoutConstraintAxisVertical; prizes.spacing=6; prizes.translatesAutoresizingMaskIntoConstraints=NO; [prizeCard addSubview:prizes];
    [NSLayoutConstraint activateConstraints:@[[prizes.leadingAnchor constraintEqualToAnchor:prizeCard.leadingAnchor constant:12],
        [prizes.trailingAnchor constraintEqualToAnchor:prizeCard.trailingAnchor constant:-12],
        [prizes.topAnchor constraintEqualToAnchor:prizeCard.topAnchor constant:12],[prizes.bottomAnchor constraintEqualToAnchor:prizeCard.bottomAnchor constant:-12]]];
    self.countdown=[self label:@"即将开奖" style:UIFontTextStyleSubheadline]; self.countdown.textColor=DY778Accent(); [stack addArrangedSubview:self.countdown];
    UIButton *jump=[UIButton buttonWithType:UIButtonTypeSystem]; [jump setTitle:@"一键跳转直播间" forState:UIControlStateNormal];
    jump.backgroundColor=DY778Accent(); [jump setTitleColor:DY778AccentForeground() forState:UIControlStateNormal]; jump.layer.cornerRadius=13;
    jump.titleLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline]; jump.titleLabel.adjustsFontForContentSizeCategory=YES;
    jump.contentEdgeInsets=UIEdgeInsetsMake(12,10,12,10); [jump.heightAnchor constraintGreaterThanOrEqualToConstant:46].active=YES;
    [jump addTarget:self action:@selector(jump) forControlEvents:UIControlEventTouchUpInside]; [stack addArrangedSubview:jump];
    UIButton *ignore=[UIButton buttonWithType:UIButtonTypeSystem]; [ignore setTitle:@"忽略" forState:UIControlStateNormal]; [ignore setTitleColor:UIColor.systemRedColor forState:UIControlStateNormal];
    ignore.titleLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody]; ignore.titleLabel.adjustsFontForContentSizeCategory=YES;
    [ignore.heightAnchor constraintGreaterThanOrEqualToConstant:44].active=YES; [ignore addTarget:self action:@selector(ignore) forControlEvents:UIControlEventTouchUpInside]; [stack addArrangedSubview:ignore];
    NSLayoutConstraint *width=[card.widthAnchor constraintEqualToConstant:330]; width.priority=999;
    NSLayoutConstraint *height=[scroll.heightAnchor constraintEqualToAnchor:stack.heightAnchor constant:36]; height.priority=999;
    [NSLayoutConstraint activateConstraints:@[width,height,[card.widthAnchor constraintLessThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.widthAnchor constant:-32],
        [card.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],[card.centerYAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerYAnchor],
        [card.heightAnchor constraintLessThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.heightAnchor constant:-28],
        [scroll.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],[scroll.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:card.topAnchor],[scroll.bottomAnchor constraintEqualToAnchor:card.bottomAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:20],[stack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-20],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:18],[stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-18],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-40]]];
}
- (UILabel *)label:(NSString *)text style:(UIFontTextStyle)style { UILabel *v=[UILabel new]; v.text=text; v.numberOfLines=0; v.font=[UIFont preferredFontForTextStyle:style]; v.adjustsFontForContentSizeCategory=YES; v.textColor=UIColor.labelColor; return v; }
- (void)updateRemaining:(double)remaining { self.countdown.text=[NSString stringWithFormat:@"还剩 %ld 秒开奖",(long)ceil(MAX(0,remaining))]; }
- (void)jump { if (self.choice) self.choice(YES); }
- (void)ignore { if (self.choice) self.choice(NO); }
@end
@interface DY778DrawCenter : NSObject
@property(nonatomic,strong) NSMutableDictionary *records;
@property(nonatomic,strong) NSMutableDictionary *monotonic;
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic,strong) DY778DrawCard *card;
@property(nonatomic) BOOL keyboardVisible;
@property(nonatomic) BOOL dismissing;
// 1.1-48：已轉跳嗰場係「當前」，未開完之前較長倒計時嘅彈窗排隊等；
// 較短嘅可以插隊，之前嗰場重新排隊。時間用 monotonic 秒，同 remaining: 一致。
@property(nonatomic,copy) NSString *activeKey;
@property(nonatomic,copy) NSString *activeAccount;
@property(nonatomic,copy) NSString *activeName;
@property(nonatomic) double activeDeadline;
@property(nonatomic,copy) NSString *lastQueueLog;
@property(nonatomic,strong) NSMutableDictionary *requeueSuppressUntil;
+ (instancetype)shared;
- (void)tick;
- (void)remember:(NSDictionary *)record;
@end
@implementation DY778DrawCenter
+ (instancetype)shared { static id v; static dispatch_once_t once; dispatch_once(&once,^{v=[self new];}); return v; }
- (instancetype)init {
    if ((self=[super init])) {
        _records=[NSMutableDictionary new]; _monotonic=[NSMutableDictionary new]; _requeueSuppressUntil=[NSMutableDictionary new];
        double now=NSDate.date.timeIntervalSince1970,mono=DRClock();
        id saved=[DY778Preferences() objectForKey:@"drawReminders.records"];
        if ([saved isKindOfClass:NSArray.class]) for (id row in saved) {
            if (_records.count>=128) break; NSDictionary *r=DY778DrawReminderRecord(row,now); if (!r) continue;
            NSString *key=DY778DrawReminderKey(r); _records[key]=r; _monotonic[key]=@(mono+[r[@"deadline"] doubleValue]-now);
        }
        NSNotificationCenter *nc=NSNotificationCenter.defaultCenter;
        for (NSString *name in @[UIApplicationDidBecomeActiveNotification,UIApplicationDidEnterBackgroundNotification,DY778PreferencesChangedNotification]) [nc addObserver:self selector:@selector(changed:) name:name object:nil];
        [nc addObserver:self selector:@selector(keyboard:) name:UIKeyboardWillShowNotification object:nil];
        [nc addObserver:self selector:@selector(keyboard:) name:UIKeyboardWillHideNotification object:nil];
    } return self;
}
- (void)armTimer {
    if (self.timer) return;
    __weak typeof(self) weak=self; self.timer=[NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *t){[weak tick];}];
    self.timer.tolerance=.1; [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes];
}
- (void)save { [DY778Preferences() setObject:self.records.allValues forKey:@"drawReminders.records"]; }
- (BOOL)enabled:(NSDictionary *)r { return DY778Bool([r[@"kind"] stringByAppendingString:@".drawReminder"]); }
- (double)remaining:(NSString *)key { return [self.monotonic[key] doubleValue]-DRClock(); }
- (void)clearActive {
    self.activeKey=nil; self.activeAccount=nil; self.activeName=nil; self.activeDeadline=0; self.lastQueueLog=nil;
}
- (void)requeue:(NSString *)key {
    // 插隊時之前嗰場未開獎，shown 重置返未提醒，開完短嗰場再跳返去。
    // 轉跳途中畫面仲喺舊房，suppress 幾秒，免 tick 當「已喺房」標 shown 食咗排隊。
    NSDictionary *r=self.records[key]; if (!r || [self remaining:key]<=0) return;
    NSMutableDictionary *row=[r mutableCopy]; row[@"shown"]=@NO; self.records[key]=row;
    self.requeueSuppressUntil[key]=@(DRClock()+5); [self save];
}
- (NSString *)queueText:(NSArray<NSString *> *)keys {
    NSMutableArray *parts=[NSMutableArray new];
    if (self.activeKey.length) {
        double left=self.activeDeadline-DRClock();
        [parts addObject:[NSString stringWithFormat:@"當前 %@（%@）", self.activeName.length ? self.activeName : @"直播間",
            left>0 ? [NSString stringWithFormat:@"剩 %.0f 秒",left] : @"開獎中"]];
    }
    NSUInteger index=1;
    for (NSString *key in keys) {
        NSDictionary *r=self.records[key];
        [parts addObject:[NSString stringWithFormat:@"%lu. %@（剩 %.0f 秒）",(unsigned long)index++,
            [r[@"name"] length] ? r[@"name"] : @"直播間",MAX(0,[self remaining:key])]];
    }
    return [parts componentsJoinedByString:@" → "];
}
- (void)logQueue:(NSArray<NSString *> *)keys reason:(NSString *)reason {
    NSString *signature=[NSString stringWithFormat:@"%@|%@",self.activeKey ?: @"",[keys componentsJoinedByString:@","]];
    if ([signature isEqual:self.lastQueueLog]) return;
    self.lastQueueLog=signature;
    DY778LuckyFilterLog([NSString stringWithFormat:@"[巡房] 開獎彈窗排隊（%@）：%@",reason,[self queueText:keys]]);
}
- (void)keyboard:(NSNotification *)n { self.keyboardVisible=[n.name isEqual:UIKeyboardWillShowNotification]; }
- (void)changed:(NSNotification *)n { dispatch_async(dispatch_get_main_queue(),^{ [self tick]; }); }
- (void)remember:(NSDictionary *)record {
    NSDictionary *r=DY778DrawReminderRecord(record,NSDate.date.timeIntervalSince1970); if (!r || ![self enabled:r]) return;
    NSString *key=DY778DrawReminderKey(r); NSDictionary *old=self.records[key];
    if ([old[@"shown"] boolValue]) return;
    NSMutableDictionary *row=[r mutableCopy];
    if (old && fabs([old[@"deadline"] doubleValue]-[row[@"deadline"] doubleValue])<2) return;
    self.records[key]=row; self.monotonic[key]=@(DRClock()+[row[@"deadline"] doubleValue]-NSDate.date.timeIntervalSince1970);
    if (self.records.count>128) {
        NSString *earliest=[self.records.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a,NSString *b){ return [self.records[a][@"deadline"] compare:self.records[b][@"deadline"]]; }].firstObject;
        [self.records removeObjectForKey:earliest]; [self.monotonic removeObjectForKey:earliest];
    }
    [self save]; [self tick];
}
- (BOOL)canPresent:(UIViewController *)top {
    if (!top || !top.viewIfLoaded.window || top.presentedViewController || top.isBeingPresented || top.isBeingDismissed || self.keyboardVisible || self.dismissing || [top isKindOfClass:UIAlertController.class]) return NO;
    for (UIViewController *c=top;c;c=c.parentViewController ?: c.presentingViewController) {
        NSString *name=NSStringFromClass(c.class).lowercaseString;
        for (NSString *term in @[@"pay",@"cashier",@"orderconfirm",@"captcha",@"verify",@"camera",@"record",@"auth"]) if ([name containsString:term]) return NO;
    }
    return YES;
}
- (void)close:(BOOL)jump {
    if (!self.card || self.dismissing) return; self.dismissing=YES;
    NSDictionary *r=self.card.record; BOOL current=[r[@"account"] isEqual:DY778CurrentAccountID()] && [self remaining:DY778DrawReminderKey(r)]>0; // 1.1-47：自動轉跳唔受巡房/超級福袋/提醒開關限制
    [self.card dismissViewControllerAnimated:YES completion:^{
        self.card=nil; self.dismissing=NO;
        if (jump && current && [r[@"account"] isEqual:DY778CurrentAccountID()] && [self remaining:DY778DrawReminderKey(r)]>0) {
            NSString *key=DY778DrawReminderKey(r);
            NSString *issue=DY778NavigateToLiveRoom(r);
            if (!issue) {
                // 轉跳成功先算當前；之後較長倒計時嘅彈窗要等呢場開完。
                self.activeKey=key; self.activeAccount=r[@"account"];
                self.activeName=[r[@"name"] length] ? r[@"name"] : @"直播間";
                self.activeDeadline=[self.monotonic[key] doubleValue]; self.lastQueueLog=nil;
            }
            DY778LuckyFilterLog([NSString stringWithFormat:@"[巡房] 開獎彈窗自動一鍵轉跳%@（%@，剩 %.0f 秒）", issue ? [@"失敗：" stringByAppendingString:issue] : @"已派發", r[@"name"] ?: @"直播間", [self remaining:key]]); if (issue) DY778Toast(issue);
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.4*NSEC_PER_SEC)),dispatch_get_main_queue(),^{[self tick];});
    }];
}
- (void)tick {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{[self tick];}); return; }
    BOOL active=UIApplication.sharedApplication.applicationState==UIApplicationStateActive,dirty=NO;
    NSString *account=DY778CurrentAccountID();
    if (!account.length) {
        BOOL pending=NO;
        for (NSString *key in self.records.allKeys) {
            NSDictionary *r=self.records[key];
            if ([self remaining:key]<=0 || ![self enabled:r]) { [self.records removeObjectForKey:key]; [self.monotonic removeObjectForKey:key]; dirty=YES; }
            else if (![r[@"shown"] boolValue]) pending=YES;
        }
        if (dirty) [self save]; if (self.card) [self close:NO];
        if (active && pending) [self armTimer]; else { [self.timer invalidate]; self.timer=nil; }
        return;
    }
    NSMutableArray *due=[NSMutableArray new]; BOOL pending=NO;
    for (NSString *key in self.records.allKeys) {
        NSDictionary *r=self.records[key]; double remaining=[self remaining:key];
        if ([self.requeueSuppressUntil[key] doubleValue]<=DRClock()) [self.requeueSuppressUntil removeObjectForKey:key];
        if (remaining<=0 || ![r[@"account"] isEqual:account] || ![self enabled:r]) { [self.records removeObjectForKey:key]; [self.monotonic removeObjectForKey:key]; [self.requeueSuppressUntil removeObjectForKey:key]; dirty=YES; continue; }
        if (![r[@"shown"] boolValue]) {
            BOOL dueNow=DY778DrawReminderDueWithLead(r,account,[r[@"deadline"] doubleValue]-remaining,[DY778Preferences() objectForKey:[r[@"kind"] stringByAppendingString:@".drawReminderSeconds"]]);
            BOOL requeued=[self.requeueSuppressUntil[key] doubleValue]>DRClock();
            if (active && dueNow && !requeued && DY778LiveToolsIsRoomVisible(r[@"room"])) {
                NSMutableDictionary *seen=[r mutableCopy]; seen[@"shown"]=@YES; self.records[key]=seen; dirty=YES;
            } else { pending=YES; if (dueNow) [due addObject:key]; }
        }
    }
    if (dirty) [self save];
    // 隊列永遠按開獎時間排：最早開獎先跳。
    [due sortUsingComparator:^NSComparisonResult(NSString *a,NSString *b){return [self.monotonic[a] compare:self.monotonic[b]];}];
    if (self.activeKey.length && (![self.activeAccount isEqual:account] ||
        (!self.records[self.activeKey] && DRClock()<self.activeDeadline))) [self clearActive];
    if (self.card) {
        NSString *key=DY778DrawReminderKey(self.card.record);
        if (!active || !self.records[key] || [self remaining:key]<=0 || DY778LiveToolsIsRoomVisible(self.card.record[@"room"])) [self close:NO];
        else if (!self.dismissing && due.count && ![due.firstObject isEqual:key] &&
                 [self.monotonic[due.firstObject] doubleValue]<[self.monotonic[key] doubleValue]-0.5) {
            // 彈窗出咗但未跳，後面有更早開獎嘅：短嘅先，呢張重新排隊。
            NSMutableArray *queue=[due mutableCopy]; [queue addObject:key];
            [queue sortUsingComparator:^NSComparisonResult(NSString *a,NSString *b){return [self.monotonic[a] compare:self.monotonic[b]];}];
            [self logQueue:queue reason:@"有更早開獎，短嘅先跳，呢張重新排隊"];
            [self requeue:key]; [self close:NO];
        }
        else if (!self.dismissing) { [self.card updateRemaining:[self remaining:key]];
            // 1.1-47：彈窗一出現就自動撳綠色一键跳转直播间，唔等用戶，
            // 唔受巡房/超級福袋開關限制（任何畫面每秒 tick 都行到呢度）。
            DY778LuckyFilterLog([NSString stringWithFormat:@"[巡房] 偵測到開獎彈窗（%@，剩 %.0f 秒），自動一鍵轉跳直播間", self.card.record[@"name"] ?: @"直播間", [self remaining:key]]);
            [self close:YES]; }
    }
    if (!active || (!pending && !self.card)) { [self.timer invalidate]; self.timer=nil; return; }
    [self armTimer];
    if (self.card || !due.count) return;
    NSString *key=due.firstObject; BOOL queueLogged=NO;
    if (self.activeKey.length && ![key isEqual:self.activeKey]) {
        double now=DRClock(),candidateDeadline=[self.monotonic[key] doubleValue];
        if (candidateDeadline<self.activeDeadline-0.5 && now<self.activeDeadline) {
            // 後彈出但倒計時短過當前：短嘅先跳，當前重新排隊等短嗰場開完再返。
            NSString *previous=self.activeKey;
            [self clearActive];
            NSMutableArray *queue=[due mutableCopy]; [queue addObject:previous];
            [queue sortUsingComparator:^NSComparisonResult(NSString *a,NSString *b){return [self.monotonic[a] compare:self.monotonic[b]];}];
            [self logQueue:queue reason:@"後彈出但更早開獎，短嘅先跳，當前重新排隊"]; queueLogged=YES;
            [self requeue:previous];
            // requeue 令 previous 下一 tick 入 due；今次先跳最早嗰張。
        } else if (now<self.activeDeadline || (now<self.activeDeadline+3 && candidateDeadline-now>4)) {
            // 後彈出倒計時較長：等當前開完（開獎後留 3 秒睇結果）先跳；
            // 若下一場得返 <=4 秒就放行，免等到佢都開埋。
            [self logQueue:due reason:@"等當前福袋開完先跳"];
            return;
        } else {
            DY778LuckyFilterLog([NSString stringWithFormat:@"[巡房] 當前福袋已開完（%@），跳下一場排隊彈窗",self.activeName ?: @"直播間"]);
            [self clearActive];
        }
    } else if (self.activeKey.length && DRClock()>=self.activeDeadline+3) [self clearActive];
    if (due.count>1 && !queueLogged) [self logQueue:due reason:@"按開獎時間排隊，最早先跳"];
    if (![self canPresent:DY778TopController()]) return;
    NSMutableDictionary *r=[self.records[key] mutableCopy];
    if (DY778LiveToolsIsRoomVisible(r[@"room"])) return;
    DY778DrawCard *card=[DY778DrawCard new]; card.record=r; card.modalPresentationStyle=UIModalPresentationOverFullScreen; card.modalTransitionStyle=UIModalTransitionStyleCrossDissolve;
    __weak typeof(self) weak=self; card.choice=^(BOOL jump){[weak close:jump];}; self.card=card;
    [DY778TopController() presentViewController:card animated:YES completion:^{
        if (self.card!=card || self.dismissing || !card.view.window || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive || DY778LiveToolsIsRoomVisible(r[@"room"])) { if (self.card==card) [self close:NO]; return; }
        r[@"shown"]=@YES; if (self.records[key]) self.records[key]=r; [self save];
        [card updateRemaining:[self remaining:key]];
        if (DY778Bool([r[@"kind"] stringByAppendingString:@".haptics"])) [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    }];
}
@end
NSDictionary *DY778DrawReminderOwner(id owner) {
    NSString *(^text)(NSArray *)=^NSString *(NSArray *keys){ for(NSString *key in keys) { id v=DY778Read(owner,key); if ([v isKindOfClass:NSString.class] && [v length]) return v; } return @""; };
    NSString *ownerID=@"";
    for (NSString *key in @[@"idStr",@"id_p",@"userID",@"uid"]) { id v=DY778Read(owner,key); if ([v isKindOfClass:NSNumber.class]) v=[v stringValue]; if ([v isKindOfClass:NSString.class] && [v length]) { ownerID=v; break; } }
    return @{@"ownerID":ownerID,@"name":text(@[@"nickname",@"name"]),@"handle":text(@[@"uniqueID",@"uniqueId",@"unique_id",@"displayID",@"displayId",@"shortID"]),@"avatar":DY778AvatarURL(DY778Read(owner,@"avatarMedium") ?: DY778Read(owner,@"avatarThumb")) ?: @""};
}
void DY778RememberDraw(NSString *kind,NSString *account,NSString *room,NSString *activity,NSString *prize,NSDictionary *owner,NSTimeInterval remaining) {
    if (!isfinite(remaining) || remaining<=0 || remaining>86400 || !kind.length || !account.length || !room.length || !activity.length) return;
    NSMutableDictionary *r=[(owner ?: @{}) mutableCopy]; [r addEntriesFromDictionary:@{@"kind":kind,@"account":account,@"room":room,@"activity":activity,@"prize":prize ?: @"",@"deadline":@(NSDate.date.timeIntervalSince1970+remaining),@"confirmed":@YES}];
    dispatch_async(dispatch_get_main_queue(),^{[[DY778DrawCenter shared] remember:r];});
}
void DY778InstallDrawReminders(void) { dispatch_async(dispatch_get_main_queue(),^{[[DY778DrawCenter shared] tick];}); }
