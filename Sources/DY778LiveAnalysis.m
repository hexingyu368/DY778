// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778DrawReminder.h"
#import "DY778LiveAnalysis.h"
#import "DY778LiveAnalysisBoard.h"
#import "DY778LiveAnalysisClub.h"
#import "DY778LiveAnalysisModel.h"
#import "DY778LiveAnalysisTransport.h"
#import "DY778LiveAnalysisGifts.h"
#import "DY778LiveAnalysisNative.h"
#import "DY778LiveAnalysisSession.h"
#import "DY778LiveAnalysisViews.h"
#import "DY778LiveAnalysisPK.h"
#import "DY778LivePKBar.h"
#import "DY778LiveAnalysisAudience.h"
#import "DY778LiveRoomContext.h"
#import "DY778LiveFloatingButton.h"
#import "DY778LiveTools.h"
#import "DY778LiveIdentity.h"
#import "DY778LiveRoomRoute.h"
#import "DY778Avatar.h"
#import "DY778Core.h"
#import "DY778LivePoints.h"
#import "DY778LiveAnalysisDisplay.h"

static id LARoomObjectWalk(id object,NSUInteger depth,NSHashTable *seen,NSUInteger *remaining) {
    if (!object || depth>5 || !*remaining || [seen containsObject:object]) return nil;
    (*remaining)--; [seen addObject:object];
    if (DY778LiveRoomValue(object,@"owner") || DY778LiveRoomValue(object,@"ownerUser")) return object;
    for (NSString *key in @[@"roomModel",@"roomGuarder",@"room",@"currentRoom",@"roomConfig",@"rawRoom",@"rawHTSLiveRoomModel",@"liveRoom",@"roomAisle",@"originRoom"]) {
        id nested=DY778LiveRoomValue(object,key); if (!nested || nested==object) continue;
        id found=LARoomObjectWalk(nested,depth+1,seen,remaining); if (found) return found;
    } return nil;
}
static id LARoomObject(id object,NSUInteger depth) {
    NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    NSUInteger remaining=64;
    return LARoomObjectWalk(object,depth,seen,&remaining);
}
static NSString *LARead(id object,NSArray *keys,BOOL numeric) {
    for (NSString *key in keys) {
        id raw=DY778LiveRoomValue(object,key); NSString *s=numeric ? DY778LAInteger(raw) : DY778LAText(raw);
        if (s.length) return s;
    } return @"";
}
static NSDictionary *LASeed(UIViewController *host,NSString *room) {
    id model=LARoomObject(host,0), user=DY778LiveRoomValue(model,@"owner") ?: DY778LiveRoomValue(model,@"ownerUser");
    id stats=DY778LiveRoomValue(model,@"stats");
    NSString *uid=nil;
    for (NSString *key in @[@"id_str",@"idStr",@"id_p",@"userID",@"userId",@"uid",@"id",@"identifier"]) {
        uid=DY778LAIdentifier(DY778LiveRoomValue(user,key)); if (uid) break;
    }
    if (!uid) uid=DY778LAIdentifier(DY778LiveRoomValue(model,@"ownerUserID")) ?: DY778LAIdentifier(DY778LiveRoomValue(model,@"owner_user_id"));
    NSMutableOrderedSet *avatars=[NSMutableOrderedSet orderedSet];
    for (NSString *key in @[@"avatarThumb",@"avatar_thumb",@"avatarMedium",@"avatar_medium",@"avatarURLList",@"avatarURL",@"avatar"]) {
        [avatars addObjectsFromArray:DY778AvatarURLs(DY778LiveRoomValue(user,key))]; if (avatars.count) break;
    }
    return @{@"uid":uid ?: @"",@"room":room,@"name":LARead(user,@[@"nickname",@"nickName",@"name"],NO),
        @"sec":LARead(user,@[@"sec_uid",@"secUserID",@"secUid",@"secUID"],NO),@"handle":LARead(user,@[@"display_id",@"displayID",@"uniqueID",@"unique_id"],NO),
        @"avatarURLs":avatars.array,@"online":LARead(model,@[@"user_count",@"userCount"],YES),@"likes":LARead(model,@[@"like_count",@"likeCount"],YES),
        @"total":LARead(stats,@[@"total_user",@"totalUser"],YES),

        @"newFollowers":DY778LiveIdentityGuestForRoom(room) ? @"" : LARead(stats,@[@"follow_count",@"followCount"],YES)};
}

@interface DY778LARoomTransfer : NSObject
@property(nonatomic,weak) UIViewController *source;
@property(nonatomic,weak) UIWindow *window;
@property(nonatomic,copy) NSString *room,*account;
@property(nonatomic,copy) NSDictionary *target;
@property(nonatomic,strong) DY778LiveRoomRoute *route;
@property(nonatomic,copy) NSString *toastToken;
@property(nonatomic) NSTimeInterval deadline;
@property(nonatomic) NSUInteger revision;
- (void)check;
@end
static DY778LARoomTransfer *LATransfer;
@implementation DY778LARoomTransfer
- (void)finishToast:(NSString *)message success:(BOOL)success {
    if (!self.toastToken.length) return;
    DY778FinishProgressToast(@"liveJump",self.toastToken,message,success);
    self.toastToken=nil;
}
- (void)cancel {
    [self.route cancel]; self.route=nil;
    if (self.toastToken.length) DY778DismissProgressToast(@"liveJump",self.toastToken);
    self.toastToken=nil;
    if (LATransfer==self) LATransfer=nil;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)check {
    if (LATransfer!=self) return;
    if (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive || !self.window ||
        ![self.account isEqual:DY778CurrentAccountID() ?: @""] || self.revision!=DY778LACredentialRevision() || !DY778Bool(@"liveAnalysis.enabled")) { [self cancel]; return; }
    BOOL arrived=self.route.arrived;
    if (self.route.finished || arrived) {
        if (arrived) [self finishToast:@"跳转成功，已进入所选直播间" success:YES];
        [self cancel]; return;
    }
    if (!self.route.sourceAvailable) { [self cancel]; return; }
    if (self.route.error) {
        [self finishToast:@"直播间切换失败，可重试或返回上一房间" success:NO];
        [self cancel]; return;
    }
    if (NSProcessInfo.processInfo.systemUptime>=self.deadline) {
        [self finishToast:@"切换超时，可重试或返回上一房间" success:NO];
        [self cancel]; return;
    }
    __weak typeof(self) weak=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,50*NSEC_PER_MSEC),dispatch_get_main_queue(),^{ [weak check]; });
}
@end
NSString *DY778LiveAnalysisClosingRoom(UIViewController *owner,id room) {
    if (!LATransfer || LATransfer.source!=owner) return nil;
    return DY778LiveContextRoomID(room) ?: DY778LiveContextRoomID(owner);
}
void DY778LiveAnalysisDidCloseRoom(UIViewController *owner,NSString *roomID) {
    DY778LARoomTransfer *transfer=LATransfer;
    if (transfer && transfer.route && !transfer.route.sourceExited && transfer.source==owner && [transfer.room isEqual:roomID]) [transfer cancel];
}
static void LATransferRoom(UIViewController *host, NSString *room, NSDictionary *target, NSString *toastToken) {
    if (LATransfer && [LATransfer.toastToken isEqual:toastToken]) return;
    if (LATransfer || !DY778LiveToolsOwnerIsCurrent(host,room) || !DY778LiveToolsCanJumpToRoom(host) ||
        !DY778LAIdentifier(target[@"room"]) || !DY778LAIdentifier(target[@"ownerID"])) {
        DY778FinishProgressToast(@"liveJump",toastToken,@"当前无法切换直播间，请稍后再试",NO); return;
    }
    DY778LARoomTransfer *transfer=[DY778LARoomTransfer new];
    transfer.source=host; transfer.window=host.viewIfLoaded.window; transfer.room=room; transfer.target=target;
    transfer.account=DY778CurrentAccountID() ?: @""; transfer.revision=DY778LACredentialRevision();
    transfer.deadline=NSProcessInfo.processInfo.systemUptime+12; transfer.toastToken=toastToken; LATransfer=transfer;
    [NSNotificationCenter.defaultCenter addObserver:transfer selector:@selector(cancel) name:UIApplicationWillResignActiveNotification object:nil];
    DY778ShowProgressToast(@"liveJump",transfer.toastToken,@"正在切换直播间…",nil);
    transfer.route=DY778LiveToolsJumpToRoom(host,target);
    if (!transfer.route) { [transfer finishToast:@"暂时无法启动直播间切换，请稍后重试" success:NO]; [transfer cancel]; return; }
    [transfer check];
}
@class DY778LAPanel;
@interface DY778LAEntry : NSObject
@property(nonatomic,weak) UIViewController *host;
@property(nonatomic,strong) DY778LiveFloatingButton *button;
@property(nonatomic,copy) NSString *owner,*room;
@property(nonatomic,copy) NSString *kind;
@property(nonatomic,copy) NSString *audienceUID;
@property(nonatomic,strong) DY778LivePKBar *pkBar;
@property(nonatomic,strong) DY778LAGiftLedger *roomGifts;
- (void)recordGifts:(BOOL)enabled;
@property(nonatomic) NSUInteger revision;
@property(nonatomic,strong) DY778LABoard *board;
@property(nonatomic,weak) DY778LAOverlay *overlay;
@property(nonatomic,weak) DY778LAPanel *panel;
- (BOOL)contextValid;
- (void)show;
@end

@interface DY778LAPanel : DY778LAPage
@property(nonatomic,strong) DY778LAEntry *entry;
@property(nonatomic,strong) DY778LAClient *client,*hotClient;
@property(nonatomic,strong) DY778LAClubSession *clubSession;
@property(nonatomic,copy) NSDictionary *displaySnapshot;
@property(nonatomic,strong) NSTimer *hotTimer;
@property(nonatomic) NSTimeInterval nextHotRefresh;
@property(nonatomic) NSTimeInterval nextPKRoomRefresh;
@property(nonatomic,strong) UIButton *refresh;
@property(nonatomic,strong) DY778LAJumpPrompt *prompt;
@property(nonatomic,strong) DY778LAClient *jumpClient;
@property(nonatomic,strong) DY778LAPKMonitor *pkMonitor;
@property(nonatomic,copy) NSString *jumpToastToken;
@property(nonatomic) NSUInteger jumpRevision;
@property(nonatomic,weak) DY778LAPKPage *pk;
@property(nonatomic) BOOL started,stopped,interrupted,hasRankRows;
@property(nonatomic) BOOL renderQueued,renderReordered,displayDirty;
- (void)refreshAll;
- (void)refreshClub:(BOOL)force;
- (void)beginVisibleWork;
- (void)stop;
- (NSArray<NSDictionary *> *)displayRows;
@end
@implementation DY778LAPanel
- (void)viewDidLoad {
    [super viewDidLoad];
    self.heading.text=@"直播数据分析";
    self.client=[DY778LAClient new]; self.hotClient=[DY778LAClient new];
    self.refresh=DY778LAPill(@"全部刷新",@"arrow.clockwise",nil,self,@selector(refreshTapped));
    [self.actions addArrangedSubview:self.refresh];
    [self addCloseAction];
    [self.table registerClass:DY778LAAnchorCell.class forCellReuseIdentifier:@"anchor"];
    [self.table registerClass:DY778LAStateCell.class forCellReuseIdentifier:@"empty"];
    __weak typeof(self) weak=self;
    self.entry.board.changed=^(BOOL reordered) { [weak scheduleRender:reordered]; };
    self.pkMonitor=[DY778LAPKMonitor new];
    self.pkMonitor.changed=^(NSString *room,NSDictionary *state) {
        if (!weak.stopped && [weak.entry contextValid]) [weak.entry.board applyPK:state room:room];
    };
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(background) name:UIApplicationWillResignActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(foreground) name:UIApplicationDidBecomeActiveNotification object:nil];
    self.displaySnapshot=DY778LADisplaySnapshot();
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(displayPreferencesChanged:) name:DY778PreferencesChangedNotification object:nil];
    [self render:NO];
}

- (void)displayPreferencesChanged:(NSNotification *)note {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ [self displayPreferencesChanged:note]; }); return; }
    NSDictionary *next=DY778LADisplaySnapshot();
    if ([next isEqual:self.displaySnapshot]) return;
    self.displaySnapshot=next; self.displayDirty=YES;
    [self scheduleRender:YES];
}
- (NSArray<NSDictionary *> *)displayRows { return DY778LADisplayEnabled(@"top100") ? self.entry.board.rows : @[]; }
- (NSDictionary *)displayRow:(NSDictionary *)row { return row; }
- (void)scheduleRender:(BOOL)reordered {
    if (self.stopped) return;
    self.renderReordered |= reordered;
    if (self.renderQueued) return;
    self.renderQueued=YES;
    __weak typeof(self) weak=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,100*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        DY778LAPanel *panel=weak; if (!panel) return;
        panel.renderQueued=NO;
        BOOL changed=panel.renderReordered; panel.renderReordered=NO;
        if (!panel.stopped && panel.viewIfLoaded.window) [panel render:changed];
    });
}
- (void)beginVisibleWork {
    if (self.stopped || !self.viewIfLoaded.window) return;
    BOOL first=!self.started;
    if (!first && self.displayDirty) [self render:YES];
    if (first) {
        self.started=YES;

        [self.view layoutIfNeeded]; [self render:YES];
        [self refreshAll];
        __weak typeof(self) weakSelf=self;
        dispatch_async(dispatch_get_main_queue(),^{
            DY778LAPanel *panel=weakSelf;
            if (!panel || panel.stopped || !panel.viewIfLoaded.window) return;
            [panel.view setNeedsLayout]; [panel.view layoutIfNeeded];
            [panel.table reloadData]; [panel.table layoutIfNeeded];
            [panel render:NO];
        });
    }
    if (!self.hotTimer) [self startHotUpdates:first];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated]; [self beginVisibleWork];
}
- (void)viewWillDisappear:(BOOL)animated { [super viewWillDisappear:animated]; [self stopHotUpdates]; }
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; [_hotTimer invalidate]; [_hotClient cancel]; [_client cancel]; }
- (void)background {
    if (self.stopped) return;
    [self cancelPrompt]; [self stopHotUpdates];
    self.interrupted=self.interrupted || self.entry.board.busy || self.entry.board.awaitingIdentity;
    [self.client cancel]; [self.entry.board cancel];
}
- (void)foreground {
    if (!self.stopped && self.interrupted && self.entry.overlay.viewIfLoaded.window && [self.entry contextValid]) {
        self.interrupted=NO; [self refreshAll];
    }
    [self startHotUpdates:NO];
}
- (void)stop {
    if (self.stopped) return;
    self.stopped=YES; self.entry.board.changed=nil; self.pkMonitor.changed=nil;
    [self stopHotUpdates]; [self cancelPrompt]; [self.pk stop];
    [self.client cancel]; [self.entry.board cancel];
}
- (void)lostContext {
    if (self.stopped) return;
    if (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) [self background];
    else { [self stop]; [self.entry.overlay closeAnimated:NO]; }
}
- (void)refreshTapped {

    if (self.stopped) return;
    if (![self.entry contextValid]) { [self lostContext]; return; }

    [self.client cancel]; [self.entry.board cancel];
    DY778LARetryVisitorOnNextRequest(); [self refreshAll]; [self refreshClub:YES];
}
- (void)refreshAll {

    if (self.stopped || self.entry.board.busy || ![self.entry contextValid]) return;
    [self.pkMonitor refresh];
    [self.entry.board updateSeed:LASeed(self.entry.host,self.entry.room)]; __weak typeof(self) weak=self;
    [self.entry.board refresh:^(NSString *route,NSDictionary *params,DY778LABoardReply reply) {
        DY778LAPanel *panel=weak; if (!panel || panel.stopped || ![panel.entry contextValid]) { [panel lostContext]; return; }

        [panel.client get:route params:params completion:^(NSDictionary *v,NSError *e) {

            DY778LAPanel *live=weak; if (!live || live.stopped || ![live.entry contextValid]) { [live lostContext]; return; }
            reply(v,e);
        }];
    }];
}
- (void)refreshClub:(BOOL)force {
    if (self.stopped || !self.viewIfLoaded.window || ![self.entry contextValid]) return;
    if (!self.clubSession) {
        self.clubSession=[[DY778LAClubSession alloc] initWithRoom:self.entry.room]; __weak typeof(self) weak=self;
        self.clubSession.changed=^(NSDictionary *state) {
            DY778LAPanel *panel=weak;
            if (panel && !panel.stopped && panel.viewIfLoaded.window && [panel.entry contextValid]) [panel.entry.board applyClub:state];
        };
    }
    NSMutableArray *anchors=[NSMutableArray arrayWithObject:self.entry.board.current];
    [anchors addObjectsFromArray:self.entry.board.rows];
    [self.clubSession updateAnchors:anchors force:force];
}
- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
    if (!decelerate) [self updatePKRooms];
}
- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView { [self updatePKRooms]; }
- (void)stopHotUpdates {
    [self.clubSession stop]; self.clubSession=nil;
    [self.pkMonitor stop];
    [self.hotTimer invalidate]; self.hotTimer=nil; [self.hotClient cancel]; [self.entry.board cancelHot];
}
- (void)startHotUpdates:(BOOL)defer {
    [self stopHotUpdates];
    if (self.stopped || self.navigationController.topViewController!=self || !self.viewIfLoaded.window || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return;
    self.nextHotRefresh=NSProcessInfo.processInfo.systemUptime+(defer ? 10 : 0);
    __weak typeof(self) weak=self;
    self.hotTimer=[NSTimer timerWithTimeInterval:2 repeats:YES block:^(NSTimer *timer) { if (weak) [weak tickHot]; else [timer invalidate]; }];
    [NSRunLoop.mainRunLoop addTimer:self.hotTimer forMode:NSRunLoopCommonModes]; [self tickHot];
}
- (void)tickHot {
    if (self.stopped || self.navigationController.topViewController!=self || !self.viewIfLoaded.window || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) { [self stopHotUpdates]; return; }
    if (![self.entry contextValid]) { [self lostContext]; return; }
    [self refreshClub:NO];
    [self.entry.board expireHour];
    NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
    if (now>=self.nextPKRoomRefresh) {
        self.nextPKRoomRefresh=now+5;
        [self updatePKRooms];
    }
    if (now<self.nextHotRefresh) return; self.nextHotRefresh=now+10;
    __weak typeof(self) weak=self;
    [self.entry.board refreshHot:^(NSString *route,NSDictionary *params,DY778LABoardReply reply) {
        DY778LAPanel *panel=weak; if (!panel || panel.stopped || !panel.hotTimer || ![panel.entry contextValid]) return;
        [panel.hotClient get:route params:params completion:^(NSDictionary *value,NSError *error) {
            DY778LAPanel *live=weak; if (!live || live.stopped || !live.hotTimer || ![live.entry contextValid]) return;
            reply(value,error);
        }];
    }];
}
- (void)updatePKRooms {
    if (self.stopped || ![self.entry contextValid]) return;
    DY778LABoard *board=self.entry.board;
    NSDictionary *hint=DY778LivePKRoomHint(self.entry.host,self.entry.room,board.current);
    if (hint) [board applyPK:hint room:self.entry.room];
    NSMutableArray *rows=[NSMutableArray arrayWithObject:board.current];
    for (NSIndexPath *path in self.table.indexPathsForVisibleRows)
        if (path.section==1 && path.row>=0 && (NSUInteger)path.row<board.rows.count) [rows addObject:board.rows[path.row]];

    NSMutableArray *rooms=[NSMutableArray new];
    for (NSDictionary *row in rows) if ((!row[@"live"] || [row[@"live"] boolValue]) && DY778LAIdentifier(row[@"room"])) [rooms addObject:row[@"room"]];
    [self.pkMonitor updateRooms:rooms];
}
- (void)cancelPrompt {
    self.jumpRevision++;
    if (self.jumpToastToken.length) DY778DismissProgressToast(@"liveJump",self.jumpToastToken);
    self.jumpToastToken=nil;
    [self.jumpClient cancel]; self.jumpClient=nil;
    [self.prompt removeFromSuperview]; self.prompt=nil;
}
- (void)jumpFailed:(NSString *)message prompt:(DY778LAJumpPrompt *)prompt retry:(BOOL)retry {
    DY778FinishProgressToast(@"liveJump",self.jumpToastToken,message,NO); self.jumpToastToken=nil;
    [prompt setMessage:message canJump:retry];
}
- (NSDictionary *)rowForAnchor:(NSDictionary *)anchor {
    for (NSDictionary *row in self.entry.board.rows) if ([row[@"key"] isEqual:anchor[@"key"]]) return row;
    return nil;
}
- (void)jumpFrom:(DY778LAJumpPrompt *)prompt anchor:(NSDictionary *)selected {
    if (self.prompt!=prompt || self.stopped || self.jumpToastToken.length || ![self.entry contextValid]) return;
    if (LATransfer) { [prompt setMessage:@"上一次直播间切换尚未结束，请稍后重试" canJump:YES]; return; }
    NSUInteger jumpRevision=++self.jumpRevision;
    self.jumpToastToken=NSUUID.UUID.UUIDString;
    DY778BeginProgressToast(@"liveJump",self.jumpToastToken,@"跳转中，正在确认直播间…",nil);
    [prompt setMessage:@"正在确认直播间…" canJump:NO];
    __weak typeof(self) weak=self; __weak DY778LAJumpPrompt *weakPrompt=prompt;
    void (^verified)(NSDictionary *)=^(NSDictionary *room) {
        DY778LAPanel *panel=weak; DY778LAJumpPrompt *view=weakPrompt;
        if (!view || panel.prompt!=view || panel.jumpRevision!=jumpRevision || panel.stopped || ![panel.entry contextValid]) return;
        panel.jumpRevision++;
        NSDictionary *latest=[panel rowForAnchor:selected];
        NSString *issue=DY778LAJumpIssue(selected,latest,room,panel.entry.room);
        if (issue) { [panel jumpFailed:issue prompt:view retry:NO]; return; }
        DY778LAEntry *entry=panel.entry;
        NSString *sec=DY778LAText(room[@"sec"]); if (!sec.length) sec=DY778LAText(latest[@"sec"]);
        NSDictionary *target=@{@"room":room[@"room"],@"ownerID":DY778LAIdentifier(room[@"uid"]) ?: DY778LAText(latest[@"uid"]),@"secOwnerID":sec};
        NSString *jumpIssue=LATransfer ? @"上一次直播间切换尚未结束，请稍后重试" : [DY778LiveRoomRoute startIssueFrom:entry.host];
        if (jumpIssue) { [panel jumpFailed:jumpIssue prompt:view retry:YES]; return; }
        UIViewController *presenter=entry.overlay.presentingViewController ?: entry.host;
        NSString *toastToken=panel.jumpToastToken; panel.jumpToastToken=nil;
        [entry.overlay closeAnimated:NO completion:^{
            if (![entry contextValid] || !presenter.viewIfLoaded.window || presenter.presentedViewController) {
                DY778FinishProgressToast(@"liveJump",toastToken,@"当前界面已变化，请重新选择直播间",NO); return;
            }
            LATransferRoom(entry.host,entry.room,target,toastToken);
        }];
    };
    NSDictionary *latest=[self rowForAnchor:selected];
    if (!latest) { [self jumpFailed:@"榜单已更新，请重新选择主播" prompt:prompt retry:NO]; return; }
    NSTimeInterval age=NSDate.date.timeIntervalSince1970-[latest[@"checked"] doubleValue];
    if (latest[@"checked"] && !latest[@"error"] && age>=0 && age<30) { verified(latest); return; }
    NSString *sec=DY778LAText(latest[@"sec"]);
    if (!sec.length) { [self jumpFailed:@"房间归属尚未确认，请刷新榜单" prompt:prompt retry:NO]; return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,12*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        DY778LAPanel *panel=weak; DY778LAJumpPrompt *view=weakPrompt;
        if (!view || panel.prompt!=view || panel.jumpRevision!=jumpRevision || panel.stopped) return;
        panel.jumpRevision++; [panel.jumpClient cancel]; panel.jumpClient=nil;
        [panel jumpFailed:@"确认直播间超时，请重试" prompt:view retry:YES];
    });
    if ([self.entry.board joinRoom:sec reply:verified]) return;
    self.jumpClient=[DY778LAClient new];
    [self.jumpClient get:@"room" params:@{@"sec_user_id":sec} completion:^(NSDictionary *v,NSError *e){
        verified(e ? @{@"error":e.localizedDescription} : DY778LARoom(v));
    }];
}
- (void)showRoom:(NSDictionary *)anchor current:(BOOL)current {
    if (self.prompt || self.stopped || ![self.entry contextValid] || self.navigationController.topViewController!=self || self.navigationController.transitionCoordinator) return;
    DY778LAJumpPrompt *prompt=[[DY778LAJumpPrompt alloc] initWithAnchor:anchor]; self.prompt=prompt;
    if (current || [self.entry.room isEqual:anchor[@"room"]]) [prompt setMessage:@"你已在这个直播间" canJump:NO];
    else if (anchor[@"live"] && ![anchor[@"live"] boolValue]) [prompt setMessage:@"这位主播已下播" canJump:NO];
    __weak typeof(self) weak=self; __weak DY778LAJumpPrompt *weakPrompt=prompt;
    prompt.cancel=^{ [weak cancelPrompt]; UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification,weak.table); };
    prompt.confirm=^{ [weak jumpFrom:weakPrompt anchor:anchor]; };
    [prompt showIn:self.entry.overlay.view];
}
- (void)openPK:(NSDictionary *)row {
    NSDictionary *latest=[row[@"room"] isEqual:self.entry.room] ? self.entry.board.current : [self rowForAnchor:row];
    NSTimeInterval pkAge=NSDate.date.timeIntervalSince1970-[latest[@"pkChecked"] doubleValue];
    if (![latest[@"pkActive"] boolValue] || pkAge<0 || pkAge>45 || ![latest[@"room"] isEqual:row[@"room"]] || (latest[@"live"] && ![latest[@"live"] boolValue])) return;
    row=latest;
    if (self.stopped || ![self.entry contextValid] || self.navigationController.topViewController!=self || self.navigationController.transitionCoordinator) return;
    DY778LAPKPage *page=[DY778LAPKPage new]; page.anchor=row; self.pk=page; __weak typeof(self) weak=self;
    NSMutableDictionary *profiles=[NSMutableDictionary new];
    for (NSDictionary *candidate in self.entry.board.rows) if (DY778LAIdentifier(candidate[@"uid"])) profiles[candidate[@"uid"]]=candidate;
    page.knownProfiles=profiles;
    page.contextValid=^BOOL { return weak && !weak.stopped && [weak.entry contextValid]; };
    page.joinRoom=^BOOL(NSString *sec,void (^reply)(NSDictionary *)) { return [weak.entry.board joinRoom:sec reply:reply]; };
    [self.navigationController pushViewController:page animated:!UIAccessibilityIsReduceMotionEnabled()];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 2; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    if (!DY778LADisplayEnabled(s==0 ? @"currentAnchor" : @"top100")) return 0;
    return s==0 ? 1 : MAX(1,[self displayRows].count);
}
- (UIView *)tableView:(UITableView *)t viewForHeaderInSection:(NSInteger)s {
    if (!DY778LADisplayEnabled(s==0 ? @"currentAnchor" : @"top100")) return nil;
    if (s==0) return DY778LASection(@"当前主播",@"dot.radiowaves.left.and.right",nil);
    NSUInteger count=[self displayRows].count;
    return DY778LASection(@"人气榜百强",@"chart.bar.fill",count ? [NSString stringWithFormat:@"%lu 位",(unsigned long)count] : nil);
}
- (CGFloat)tableView:(UITableView *)t heightForHeaderInSection:(NSInteger)s { return DY778LADisplayEnabled(s==0 ? @"currentAnchor" : @"top100") ? UITableViewAutomaticDimension : .01; }
- (CGFloat)tableView:(UITableView *)t estimatedHeightForHeaderInSection:(NSInteger)s { return DY778LADisplayEnabled(s==0 ? @"currentAnchor" : @"top100") ? 36 : .01; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (s || !DY778LADisplayEnabled(@"currentAnchor")) return nil;
    return @"点主播卡片可进入直播间。精确人气达到一万显示两位小数；“下限”表示接口只公开档位。";
}
- (CGFloat)tableView:(UITableView *)t heightForFooterInSection:(NSInteger)s { return s || !DY778LADisplayEnabled(@"currentAnchor") ? .01 : UITableViewAutomaticDimension; }
- (void)bind:(DY778LAAnchorCell *)cell path:(NSIndexPath *)p {
    DY778LABoard *board=self.entry.board; NSArray *rows=[self displayRows];
    if (p.row<0 || (p.section==1 && (NSUInteger)p.row>=rows.count)) return;
    NSDictionary *row=p.section==0 ? [self displayRow:board.current] : [self displayRow:rows[p.row]];
    BOOL loading=board.loadingSec.length && ([board.loadingSec isEqual:row[@"sec"]] ||
        [board.loadingSec isEqual:[@"room:" stringByAppendingString:DY778LAText(row[@"room"])]]);
    [cell bind:row current:p.section==0 rankLoading:board.rankLoading roomLoading:loading];
    __weak typeof(self) weak=self; cell.openPK=^{ [weak openPK:row]; };
    BOOL current=p.section==0;
    cell.openRoom=^{
        [weak showRoom:row current:current];
    };
}
- (void)bindEmpty:(UITableViewCell *)cell {
    DY778LABoard *board=self.entry.board; BOOL loading=board.rankLoading;
    NSString *title=loading ? @"正在加载主播" : board.rankTime ? @"本次未返回上榜主播" : @"尚未取得人气榜";
    NSString *detail=loading ? @"榜单与房间数据将陆续显示" : board.status.length ? board.status : @"可点击右上角全部刷新再试";
    [(DY778LAStateCell *)cell setTitle:title detail:detail loading:loading];
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    if (p.section==1 && ![self displayRows].count) { UITableViewCell *c=[t dequeueReusableCellWithIdentifier:@"empty" forIndexPath:p]; [self bindEmpty:c]; return c; }
    DY778LAAnchorCell *cell=[t dequeueReusableCellWithIdentifier:@"anchor" forIndexPath:p]; [self bind:cell path:p]; return cell;
}
- (void)render:(BOOL)reordered {
    if (self.stopped) return;
    self.displayDirty=NO;
    DY778LABoard *board=self.entry.board; self.refresh.accessibilityValue=board.busy ? @"正在刷新" : nil;
    NSString *time=DY778LADisplayEnabled(@"updatedAt") ? DY778LATimeLabel(board.rankTime) : @"";
    NSString *status=board.status;
    self.subtitle.text=(!board.busy && time.length) ? [NSString stringWithFormat:@"北京时间 %@ · %@",time,status] : status;
    BOOL warning=[board.status containsString:@"暂停"] || [board.status containsString:@"失败"] || [board.status containsString:@"未更新"] || [board.status containsString:@"未返回"];
    DY778LAStyleStatus(self.subtitle,board.busy ? 0 : (warning ? 2 : 1));
    NSArray *visibleRows=[self displayRows];
    BOOL reveal=visibleRows.count && !self.hasRankRows; self.hasRankRows=visibleRows.count>0;
    if (reordered) {

        NSIndexPath *first=self.table.indexPathsForVisibleRows.firstObject;
        DY778LAAnchorCell *cell=first.section==1 ? (id)[self.table cellForRowAtIndexPath:first] : nil;
        NSString *key=[cell isKindOfClass:DY778LAAnchorCell.class] ? cell.rowKey : nil;
        CGFloat y=self.table.contentOffset.y, delta=first ? y-CGRectGetMinY([self.table rectForRowAtIndexPath:first]) : 0;
        void (^reload)(void)=^{
            [self.table reloadData]; [self.table layoutIfNeeded]; CGFloat target=y;
            NSUInteger idx=key ? [[visibleRows valueForKey:@"key"] indexOfObject:key] : NSNotFound;
            if (idx!=NSNotFound) target=CGRectGetMinY([self.table rectForRowAtIndexPath:[NSIndexPath indexPathForRow:idx inSection:1]])+delta;
            target=MIN(MAX(0,target),MAX(0,self.table.contentSize.height-self.table.bounds.size.height));
            [self.table setContentOffset:CGPointMake(0,target) animated:NO];
        };
        if (reveal && self.table.window && !UIAccessibilityIsReduceMotionEnabled())
            [UIView transitionWithView:self.table duration:.24 options:UIViewAnimationOptionTransitionCrossDissolve|UIViewAnimationOptionAllowUserInteraction animations:reload completion:nil];
        else [UIView performWithoutAnimation:reload];
        return;
    }
    for (NSIndexPath *p in self.table.indexPathsForVisibleRows) {
        UITableViewCell *c=[self.table cellForRowAtIndexPath:p];
        if ([c isKindOfClass:DY778LAAnchorCell.class] && (!p.section || (NSUInteger)p.row<visibleRows.count)) [self bind:(id)c path:p];
        else if (p.section==1 && !visibleRows.count) [self bindEmpty:c];
    }

    [UIView performWithoutAnimation:^{ [self.table beginUpdates]; [self.table endUpdates]; [self.table layoutIfNeeded]; }];
}
@end

@implementation DY778LAEntry
- (instancetype)init {
    if ((self=[super init])) [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(visibilityChanged:) name:DY778LiveOverlaysVisibilityDidChangeNotification object:nil];
    return self;
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    if (_roomGifts) DY778LANativeObserve(NO);
}
- (void)recordGifts:(BOOL)enabled {
    if (enabled == (self.roomGifts != nil)) return;
    if (enabled) {
        self.roomGifts=[[DY778LAGiftLedger alloc] initWithRoom:self.room];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(recordGiftMessage:) name:DY778LANativeMessageNotification object:nil];
    } else {
        [NSNotificationCenter.defaultCenter removeObserver:self name:DY778LANativeMessageNotification object:nil];
        self.roomGifts=nil;
    }
    DY778LANativeObserve(enabled);
}
- (void)recordGiftMessage:(NSNotification *)note {
    if (![note.userInfo[@"method"] isEqual:@"WebcastGiftMessage"] || !self.roomGifts ||
        !DY778Bool(@"liveAnalysis.localGiftRank") || ![self contextValid]) return;
    NSData *payload=note.userInfo[@"payload"];
    if ([payload isKindOfClass:NSData.class]) [self.roomGifts consumePayload:payload];
}
- (BOOL)contextValid {
    return self.host && self.revision==DY778LACredentialRevision() && DY778Bool(@"liveAnalysis.enabled") &&
        [self.owner isEqual:DY778CurrentAccountID() ?: @""] && DY778LiveToolsOwnerIsCurrent(self.host,self.room);
}
- (void)visibilityChanged:(NSNotification *)note { if (note.object==self.host.viewIfLoaded) DY778LiveAnalysisRefresh(self.host,self.room); }
- (void)show {
    if (self.overlay || ![self contextValid] || DY778LiveOverlaysHidden(self.host)) return;
    UIViewController *top=DY778TopController(); if (!top || top.presentedViewController || top.isBeingDismissed || ![top.viewIfLoaded.window isEqual:self.host.viewIfLoaded.window]) return;
    if (!self.board) self.board=[[DY778LABoard alloc] initWithRoom:self.room seed:LASeed(self.host,self.room)];
    else [self.board updateSeed:LASeed(self.host,self.room)];
    DY778LAPanel *page=[DY778LAPanel new]; page.entry=self; self.panel=page;
    DY778LAOverlay *overlay=[[DY778LAOverlay alloc] initWithPage:page]; self.overlay=overlay;
    __weak typeof(self) weak=self; __weak DY778LAPanel *weakPage=page;
    overlay.willClose=^{ [weakPage stop]; };
    overlay.didClose=^{ DY778LAEntry *entry=weak; if (!entry || entry.panel!=weakPage) return;
        entry.overlay=nil; entry.panel=nil;
        if (entry.button.superview && [entry contextValid]) DY778LiveAnalysisRefresh(entry.host,entry.room);
    };
    DY778LiveAssistantPanelRegister(overlay,self.host); self.button.hidden=YES;

    if ([overlay showFromController:top]) [page beginVisibleWork];
    else { [overlay closeAnimated:NO]; self.overlay=nil; self.panel=nil; self.button.hidden=NO; DY778Toast(@"直播面板未能显示，请重新打开"); }
}
@end
static char LAEntryKey;
static NSHashTable<DY778LAEntry *> *LAEntries;
static NSDictionary<NSString *,DY778LAEntry *> *LAEntriesForHost(UIViewController *host) {
    id stored=objc_getAssociatedObject(host,&LAEntryKey);
    if ([stored isKindOfClass:NSDictionary.class]) return stored;
    if ([stored isKindOfClass:DY778LAEntry.class]) {
        DY778LAEntry *entry=stored;
        return @{(entry.kind ?: @"data"):entry};
    }
    return @{};
}
static void LARemoveEntry(DY778LAEntry *entry) {
    if (!entry) return;
    [entry recordGifts:NO];
    [entry.pkBar stop]; entry.pkBar=nil;
    [LAEntries removeObject:entry]; [entry.button removeFromSuperview]; [entry.panel stop]; [entry.overlay closeAnimated:NO];
}
static void LAInstallCredentialObserver(void) {
    static dispatch_once_t once;
    dispatch_once(&once,^{
        [NSNotificationCenter.defaultCenter addObserverForName:DY778LAWillInvalidateCredentialsNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            for (DY778LAEntry *entry in LAEntries.allObjects) DY778LiveAnalysisDeactivate(entry.host);
        }];
    });
}

static BOOL LAAudienceWindowsMatch(UIWindow *source,UIWindow *popup) {
    if (!source || !popup) return NO;
    if (source==popup) return YES;
    if (source.screen!=popup.screen) return NO;
    UIWindowScene *a=source.windowScene,*b=popup.windowScene;
    if (a && b) return a==b;
    if (!a && !b) return YES;
    Class mask=NSClassFromString(@"AWEMaskWindow");
    return a && !b && mask && [popup isKindOfClass:mask] && a.activationState==UISceneActivationStateForegroundActive;
}
NSDictionary *DY778LAAudienceContextForWindow(UIWindow *popupWindow,NSString *expectedRoom) {
    if (![popupWindow isKindOfClass:UIWindow.class]) return nil;
    DY778LAEntry *match=nil;
    for (DY778LAEntry *entry in LAEntries.allObjects) {
        UIWindow *window=entry.host.viewIfLoaded.window;
        if (!LAAudienceWindowsMatch(window,popupWindow) || (expectedRoom.length && ![expectedRoom isEqual:entry.room]) || ![entry contextValid]) continue;
        if (match && match.host!=entry.host) return nil;
        if (!match) match=entry;
    }
    if (!match) return nil;
    NSDictionary *seed=LASeed(match.host,match.room);
    if (!match.audienceUID.length) match.audienceUID=DY778LAIdentifier(seed[@"uid"]);
    return @{@"room":match.room,@"uid":match.audienceUID ?: @"",@"sec":seed[@"sec"] ?: @""};
}
NSDictionary *DY778LAAudienceContext(UIView *sheet,NSString *expectedRoom) {
    return DY778LAAudienceContextForWindow(sheet.window,expectedRoom);
}
DY778LAGiftLedger *DY778LARoomGifts(UIView *sheet,NSString *room) {
    if (!room.length || !sheet.window || !DY778Bool(@"liveAnalysis.localGiftRank")) return nil;
    DY778LAEntry *match=nil;
    for (DY778LAEntry *entry in LAEntries.allObjects) {
        if (![entry.room isEqual:room] || !LAAudienceWindowsMatch(entry.host.viewIfLoaded.window,sheet.window) || ![entry contextValid]) continue;
        if (match && match!=entry) return nil;
        match=entry;
    }
    return match.roomGifts;
}
static void LAClearEntries(UIViewController *host) {
    NSDictionary *entries=LAEntriesForHost(host); if (!entries.count) return;
    objc_setAssociatedObject(host,&LAEntryKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (DY778LAEntry *entry in entries.allValues) LARemoveEntry(entry);
}
void DY778LiveAnalysisDeactivate(UIViewController *host) {
    if (!host) return;
    DY778LivePointsPauseOrUnbind(host);
    LAClearEntries(host);
}

void DY778LiveAnalysisRefresh(UIViewController *host,NSString *room) {
    LAInstallCredentialObserver();
    if (!host) return;
    if (!room.length) { DY778LiveAnalysisDeactivate(host); return; }
    DY778LivePointsBind(host,room);
    if (!DY778Bool(@"liveAnalysis.enabled")) { LAClearEntries(host); return; }
    NSString *owner=DY778CurrentAccountID() ?: @""; NSUInteger revision=DY778LACredentialRevision();
    NSDictionary<NSString *,DY778LAEntry *> *old=LAEntriesForHost(host);
    NSArray<NSString *> *kinds=@[@"data"];
    if (!LAEntries) LAEntries=[NSHashTable weakObjectsHashTable];
    NSMutableDictionary<NSString *,DY778LAEntry *> *next=[NSMutableDictionary new];
    for (NSString *kind in kinds) {
        DY778LAEntry *entry=old[kind];
        if (entry && (![entry.room isEqual:room] || ![entry.owner isEqual:owner] || entry.revision!=revision)) entry=nil;
        if (!entry) {
            DY778LAInstallAudienceHooks();
            entry=[DY778LAEntry new]; [LAEntries addObject:entry]; entry.host=host; entry.room=room; entry.owner=owner; entry.revision=revision; entry.kind=kind;
            entry.button=[[DY778LiveFloatingButton alloc] initWithFrame:CGRectZero]; entry.button.overlayRole=DY778LiveOverlayRoleAnalysis;
            entry.button.positionKey=@"liveAnalysis.entryPosition";
            entry.button.defaultPosition=CGPointMake(1,.35);
            entry.button.symbol.image=DY778MenuIcon(@"chart.bar.fill"); entry.button.accessibilityLabel=@"直播数据";
            [entry.button addTarget:entry action:@selector(show) forControlEvents:UIControlEventTouchUpInside];
        }
        entry.kind=kind;
        next[kind]=entry;
    }
    objc_setAssociatedObject(host,&LAEntryKey,[next copy],OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (DY778LAEntry *entry in old.allValues) if (![next.allValues containsObject:entry]) LARemoveEntry(entry);
    for (DY778LAEntry *entry in next.allValues) {
        if (entry.button.superview!=host.view) [host.view addSubview:entry.button];
        entry.button.symbol.tintColor=[DY778Accent() resolvedColorWithTraitCollection:[UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark]];
        NSString *detail=@"数据";
        entry.button.detail.text=DY778Bool(@"liveAnalysis.compact") ? @"" : detail;
        BOOL modal=entry.overlay!=nil;
        for (UIViewController *v=host;v && !modal;v=v.parentViewController) modal=v.presentedViewController && !v.presentedViewController.isBeingDismissed;
        BOOL current=DY778LiveToolsOwnerIsCurrent(host,room);
        BOOL record=DY778Bool(@"liveAnalysis.localGiftRank");
        if (current || !record) [entry recordGifts:record];
        entry.button.hidden=modal || !current || DY778LiveOverlaysHidden(host);
        if (current && DY778Bool(@"livePK.enabled") && DY778LAAccountReady()) {
            if (!entry.audienceUID.length) entry.audienceUID=DY778LAIdentifier(LASeed(host,room)[@"uid"]);
            if (!entry.pkBar)
                entry.pkBar=[[DY778LivePKBar alloc] initWithHost:host room:room anchor:entry.audienceUID];
            else [entry.pkBar updateAnchor:entry.audienceUID];
            [entry.pkBar refresh];
        } else if (entry.pkBar) {
            [entry.pkBar stop]; entry.pkBar=nil;
        }
        [entry.button setNeedsLayout]; if (!entry.button.hidden) [entry.button fitInParent];
        if (entry.overlay && entry.board.awaitingIdentity && [entry contextValid]) {
            NSDictionary *seed=LASeed(host,room);
            if (DY778LAText(seed[@"uid"]).length || (DY778LAText(seed[@"sec"]).length && ![DY778LAText(seed[@"sec"]) isEqual:entry.board.current[@"sec"]])) [entry.panel refreshAll];
        }
    }
}
