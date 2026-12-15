// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveAnalysisPK.h"
#import "DY778LiveAnalysisModel.h"
#import "DY778LiveAnalysisBattle.h"
#import "DY778LiveAnalysisScores.h"
#import "DY778LiveAnalysisContributions.h"
#import "DY778LiveAnalysisGiftView.h"
#import "DY778Avatar.h"
#import "DY778LiveAnalysisTransport.h"
#import "DY778Core.h"
#include <float.h>
#import "DY778LiveAnalysisDisclosure.h"
#import "DY778LiveAnalysisDisplay.h"

@interface DY778LAPKPage ()
@property(nonatomic,strong) DY778LAPush *push;
@property(nonatomic,strong) DY778LAPKDisclosure *disclosure;
@property(nonatomic,copy) NSDictionary *displayPreferences;
@property(nonatomic,strong) DY778LAPKContributions *contributions;
@property(nonatomic,strong) DY778LAGiftDetailView *giftDetail;
@property(nonatomic,copy) NSDictionary *giftUser;
@property(nonatomic,copy) NSString *giftAnchor;
@property(nonatomic,strong) NSTimer *contributionTimer;
@property(nonatomic,strong) DY778LAClient *client;
@property(nonatomic,strong) DY778LAClient *audienceClient;
@property(nonatomic,strong) DY778LAStateView *stateView;
@property(nonatomic,strong) DY778LAPKScoreView *scoreCard;
@property(nonatomic) BOOL renderQueued;
@property(nonatomic) BOOL showAudience,showingRows,displayFinished;
@property(nonatomic) NSTimeInterval initialDeadline;
@property(nonatomic) NSUInteger resolveTicket;
@property(nonatomic,copy) NSArray *layoutSignature, *displayTeams, *displaySeats;
@property(nonatomic,copy) NSArray *audienceRows;
@property(nonatomic,copy) NSString *displayBattle, *roomStatus;
@property(nonatomic,copy) NSString *audienceStatus;
@property(nonatomic,strong) NSDate *audienceUpdated;
@property(nonatomic,strong) UIButton *reconnect;
@property(nonatomic,strong) NSMutableDictionary *localProfiles;
@property(nonatomic,strong) NSMutableSet *lookedUp;
@property(nonatomic,strong) NSMutableDictionary<NSString *,DY778LAClient *> *profileRequests;
@property(nonatomic,strong) NSMutableDictionary *scoreDeadlines;
@property(nonatomic,strong) NSTimer *waitTimer;
@property(nonatomic) NSTimeInterval rosterDeadline;
@property(nonatomic) BOOL active,resolving,resolved,audienceRequested,audienceLoading;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) NSUInteger audienceGeneration;
@end
@implementation DY778LAPKPage
- (UITableViewStyle)analysisTableStyle { return UITableViewStylePlain; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.push=[DY778LAPush new]; self.client=[DY778LAClient new]; self.audienceClient=[DY778LAClient new];
    self.heading.text=@"本场 PK 贡献"; self.localProfiles=[NSMutableDictionary new]; self.lookedUp=[NSMutableSet new]; self.profileRequests=[NSMutableDictionary new];
    [self.actions addArrangedSubview:DY778LAPill(nil,@"chevron.backward",@"返回主播榜单",self,@selector(back))];
    self.reconnect=DY778LAPill(@"重连",nil,@"重连这位主播的 PK",self,@selector(connect));
    [self.actions addArrangedSubview:self.reconnect]; [self addCloseAction];
    self.scoreDeadlines=[NSMutableDictionary new]; self.disclosure=[DY778LAPKDisclosure new]; self.displayPreferences=DY778LADisplaySnapshot();
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(displayChanged:) name:DY778PreferencesChangedNotification object:nil];
    [self.table registerClass:DY778LAContributorCell.class forCellReuseIdentifier:@"contributor"];
    [self.table registerClass:DY778LAStateCell.class forCellReuseIdentifier:@"status"];
    self.stateView=[DY778LAStateView new]; self.table.backgroundView=self.stateView;
    self.scoreCard=[DY778LAPKScoreView new];
    self.table.estimatedRowHeight=60;
    self.contributions=[[DY778LAPKContributions alloc] initWithPrimary:self.push];
    __weak typeof(self) weak=self; self.push.changed=^{ [weak scheduleRender]; };
    self.contributions.changed=^{ [weak scheduleRender]; };
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(stop) name:UIApplicationWillResignActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(resume) name:UIApplicationDidBecomeActiveNotification object:nil];
}
- (void)displayChanged:(NSNotification *)note {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ [self displayChanged:note]; }); return; }
    NSDictionary *next=DY778LADisplaySnapshot(); if ([next isEqual:self.displayPreferences]) return;
    self.displayPreferences=next;
    if (self.isViewLoaded && [self valid]) { self.layoutSignature=nil; [UIView performWithoutAnimation:^{ [self render]; }]; }
}
- (void)toggleTeam:(NSString *)key {
    if (![self valid] || ![self.disclosure toggle:key]) return;
    NSUInteger section=[self.displayTeams indexOfObjectPassingTest:^BOOL(NSDictionary *team,NSUInteger idx,BOOL *stop) { return [team[@"id"] isEqual:key]; }];
    if (section==NSNotFound) return;

    self.layoutSignature=nil;
    [UIView performWithoutAnimation:^{
        [self render]; [self.table layoutIfNeeded];
        CGFloat y=CGRectGetMinY([self.table rectForHeaderInSection:section]);
        CGFloat minimum=-self.table.adjustedContentInset.top;
        CGFloat maximum=MAX(minimum,self.table.contentSize.height-self.table.bounds.size.height+self.table.adjustedContentInset.bottom);
        [self.table setContentOffset:CGPointMake(0,MAX(minimum,MIN(maximum,y))) animated:NO];
    }];
}
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; [self resume]; }
- (void)viewWillDisappear:(BOOL)animated { [super viewWillDisappear:animated]; [self stop]; }
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; [_waitTimer invalidate]; [_contributionTimer invalidate]; [_contributions stop]; [_push close]; [_client cancel]; [_audienceClient cancel]; }
- (BOOL)valid { return self.active && self.contextValid && self.contextValid(); }
- (void)resume {
    if (self.active || !self.viewIfLoaded.window || self.navigationController.topViewController!=self || !self.contextValid || !self.contextValid()) return;
    self.active=YES; [self resolveRoom];
}
- (void)closeGiftDetails {
    self.giftDetail.close=nil; [self.giftDetail removeFromSuperview];
    self.giftDetail=nil; self.giftUser=nil; self.giftAnchor=nil;
}
- (void)stop {
    [self.waitTimer invalidate]; self.waitTimer=nil; [self.scoreDeadlines removeAllObjects];
    [self.contributionTimer invalidate]; self.contributionTimer=nil; [self.contributions stop];
    [self closeGiftDetails];
    self.active=NO; self.renderQueued=NO; self.generation++; self.resolveTicket++; self.resolving=NO; self.resolved=NO;
    [self.push close]; [self.client cancel]; [self.audienceClient cancel];
    for (DY778LAClient *request in self.profileRequests.allValues) [request cancel];
    [self.profileRequests removeAllObjects]; [self.lookedUp removeAllObjects];
}
- (void)scheduleRender {
    if (![self valid] || self.renderQueued) return;
    self.renderQueued=YES; NSUInteger generation=self.generation; __weak typeof(self) weak=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
        if (weak.generation!=generation) return; weak.renderQueued=NO; if ([weak valid]) [weak render];
    });
}
- (void)viewDidLayoutSubviews { [super viewDidLayoutSubviews]; [self layoutScoreSummary]; }
- (void)layoutScoreSummary {
    if (!self.displaySeats.count || !DY778LADisplayEnabled(@"pkSummary")) {
        if (self.table.tableHeaderView==self.scoreCard) self.table.tableHeaderView=[[UIView alloc] initWithFrame:CGRectMake(0,0,1,.01)];
        return;
    }
    CGFloat width=CGRectGetWidth(self.table.bounds); if (width<1) return;
    CGSize fit=[self.scoreCard systemLayoutSizeFittingSize:CGSizeMake(width,UILayoutFittingCompressedSize.height) withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    CGFloat height=ceil(fit.height);
    if (self.table.tableHeaderView!=self.scoreCard || fabs(self.scoreCard.frame.size.height-height)>.5 || fabs(self.scoreCard.frame.size.width-width)>.5) {
        self.scoreCard.frame=CGRectMake(0,0,width,height); self.table.tableHeaderView=self.scoreCard;
    }
}
- (void)back { [self.navigationController popViewControllerAnimated:!UIAccessibilityIsReduceMotionEnabled()]; }
- (void)acceptRoom:(NSDictionary *)room error:(NSString *)error {
    self.resolving=NO; self.resolveTicket++;
    if (error.length) { self.roomStatus=error; [self render]; return; }
    if (DY778LAText(room[@"uid"]).length && DY778LAText(self.anchor[@"uid"]).length && ![room[@"uid"] isEqual:self.anchor[@"uid"]]) {
        self.roomStatus=@"主播标识已变化，请返回榜单"; [self render]; return;
    }
    if (![room[@"live"] boolValue] || !DY778LAInteger(room[@"room"]).length) { self.roomStatus=@"主播当前未开播或房间未公开"; [self render]; return; }
    NSMutableDictionary *fresh=[self.anchor mutableCopy];
    for (NSString *k in @[@"room",@"uid",@"sec",@"name",@"checked",@"live"]) if (DY778LAText(room[k]).length) fresh[k]=room[k];
    self.anchor=fresh; self.resolved=YES; self.roomStatus=nil; [self connect];
}
- (void)resolveRoom {
    if (![self valid] || self.resolving) return;
    NSString *room=DY778LAIdentifier(self.anchor[@"room"]), *uid=DY778LAIdentifier(self.anchor[@"uid"]);

    if (room && uid && (!self.anchor[@"live"] || [self.anchor[@"live"] boolValue])) {
        self.resolved=YES; self.roomStatus=nil; [self connect]; return;
    }
    NSString *sec=DY778LAText(self.anchor[@"sec"]);
    if (!sec.length && !uid && !room) { self.roomStatus=@"缺少主播与房间标识"; [self render]; return; }
    self.roomStatus=@"正在确认主播房间…"; self.resolving=YES; [self render];
    NSUInteger generation=self.generation,ticket=++self.resolveTicket; __weak typeof(self) weak=self;
    void (^reply)(NSDictionary *)=^(NSDictionary *row) {
        if (weak.generation==generation && weak.resolveTicket==ticket && [weak valid]) [weak acceptRoom:row error:row[@"error"]];
    };

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,14*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        if (weak.generation!=generation || weak.resolveTicket!=ticket || ![weak valid] || !weak.resolving) return;
        [weak.client cancel]; [weak acceptRoom:nil error:@"确认房间超时，请点击重连再试"];
    });
    if (sec.length && self.joinRoom && self.joinRoom(sec,reply)) return;
    NSString *route=room ? @"room-detail" : @"room";
    NSDictionary *params=room ? @{@"room_id":room} : sec.length ? @{@"sec_user_id":sec} : @{@"user_id":uid};
    [self.client get:route params:params completion:^(NSDictionary *v,NSError *e) { reply(e ? @{@"error":e.localizedDescription ?: @"房间查询失败"} : DY778LARoom(v)); }];
}
- (BOOL)waitingForConnection {
    return self.push.connecting && NSProcessInfo.processInfo.systemUptime<self.initialDeadline;
}
- (void)connect {
    if (![self valid] || self.resolving || [self waitingForConnection]) return;
    if (!self.resolved) { [self resolveRoom]; return; }
    [self closeGiftDetails];
    self.generation++; self.renderQueued=NO; self.displayBattle=nil; self.roomStatus=nil; [self.scoreDeadlines removeAllObjects];
    self.audienceGeneration++; [self.audienceClient cancel]; self.audienceRequested=NO; self.audienceLoading=NO; self.audienceRows=nil; self.audienceStatus=nil; self.audienceUpdated=nil;
    self.rosterDeadline=NSProcessInfo.processInfo.systemUptime+15; self.initialDeadline=self.rosterDeadline;
    [self.push connectRoom:DY778LAText(self.anchor[@"room"])]; [self.contributions retry];
    [self.contributionTimer invalidate]; __weak typeof(self) weak=self;
    self.contributionTimer=[NSTimer scheduledTimerWithTimeInterval:5 repeats:YES block:^(__unused NSTimer *timer) { if ([weak valid]) [weak scheduleRender]; }];
    [self loadAudience]; [self render];
}
- (void)loadAudience {
    if (self.audienceRequested || ![self valid] || !DY778LAIdentifier(self.anchor[@"uid"]).length) return;
    self.audienceRequested=YES; self.audienceLoading=YES; self.audienceStatus=@"正在读取在线观众…";
    NSUInteger ticket=++self.audienceGeneration; __weak typeof(self) weak=self;
    [self.audienceClient get:@"audience" params:@{@"room_id":DY778LAText(self.anchor[@"room"]),@"anchor_id":DY778LAText(self.anchor[@"uid"]),@"sec_anchor_id":DY778LAText(self.anchor[@"sec"]),@"rank_type":@"30",@"count":@"100",@"req_from":@"2"} completion:^(NSDictionary *value,NSError *error) {
        DY778LAPKPage *page=weak; if (![page valid] || page.audienceGeneration!=ticket) return;
        page.audienceLoading=NO; page.audienceUpdated=NSDate.date;
        if (error) page.audienceStatus=(error.code==401 && [error.domain isEqual:@"DY778.LiveAnalysis"]) ? @"当前账号登录状态未就绪" : error.localizedDescription ?: @"在线观众贡献榜暂不可用";
        else if (!DY778LAAudienceResponseMatches(value,page.anchor[@"room"])) page.audienceStatus=@"房间数据已变化，请重新进入榜单";
        else { page.audienceRows=DY778LAContributors(value); page.audienceStatus=page.audienceRows.count ? @"在线观众已更新，精确贡献随推送补全" : @"暂未返回在线观众"; }
        [page scheduleRender];
    }];
}
- (void)readLocalProfile:(NSString *)uid {
    if (!uid.length || [self.lookedUp containsObject:uid] || self.lookedUp.count>=32) return;
    [self.lookedUp addObject:uid]; __weak typeof(self) weak=self; NSUInteger ticket=self.generation;
    DY778GetLocalUserProfile(DY778CurrentAccountID(),uid,^(NSDictionary *profile) {
        if (![weak valid] || weak.generation!=ticket) return;
        if ([profile[@"uid"] isEqual:uid]) {
            NSString *avatar=DY778LAText(profile[@"avatar"]);
            weak.localProfiles[uid]=@{@"name":DY778LAText(profile[@"name"]),@"avatarURLs":avatar.length ? @[avatar] : @[]};
            if (avatar.length && [profile[@"name"] length]) { [weak scheduleRender]; return; }
        }
        BOOL stillListed=NO;
        for (NSDictionary *team in weak.push.teams) if ([team[@"id"] isEqual:uid]) { stillListed=YES; break; }
        if (!stillListed) for (NSDictionary *seat in weak.push.seats) if ([seat[@"uid"] isEqual:uid]) { stillListed=YES; break; }
        if (!stillListed) return;
        DY778LAClient *request=[DY778LAClient new]; weak.profileRequests[uid]=request;
        [request get:@"room" params:@{@"user_id":uid} completion:^(NSDictionary *value,NSError *error) {
            if (weak.generation!=ticket || ![weak valid]) return;
            [weak.profileRequests removeObjectForKey:uid]; NSDictionary *room=error ? nil : DY778LARoom(value);
            if ([room[@"uid"] isEqual:uid] && [room[@"live"] boolValue]) {
                NSDictionary *local=weak.localProfiles[uid];
                weak.localProfiles[uid]=@{@"name":[room[@"name"] length] ? room[@"name"] : DY778LAText(local[@"name"]),
                    @"avatarURLs":[room[@"avatarURLs"] count] ? room[@"avatarURLs"] : DY778LAArray(local[@"avatarURLs"])};
                [weak scheduleRender];
            }
        }];
    });
}

- (void)updateDeadlines {
    NSTimeInterval now=NSProcessInfo.processInfo.systemUptime, next=self.initialDeadline>NSProcessInfo.processInfo.systemUptime ? self.initialDeadline : DBL_MAX;
    NSMutableDictionary *live=[NSMutableDictionary new];
    if (self.push.receiving) for (NSDictionary *team in self.displayTeams) {
        for (NSDictionary *row in team[@"members"]) {
            if (DY778LAInteger(row[@"contribution"]).length || DY778LASignedInteger(row[@"contribution"]).length) continue;
            NSArray *key=@[team[@"id"],row[@"uid"]]; NSNumber *end=self.scoreDeadlines[key] ?: @(now+15);
            live[key]=end; if (end.doubleValue>now) next=MIN(next,end.doubleValue);
        }
        if (![team[@"members"] count] && self.rosterDeadline>now) next=MIN(next,self.rosterDeadline);
    }
    self.scoreDeadlines=live;
    [self.waitTimer invalidate]; self.waitTimer=nil;
    if (next==DBL_MAX) return;
    __weak typeof(self) weak=self;
    self.waitTimer=[NSTimer scheduledTimerWithTimeInterval:MAX(.05,next-now) repeats:NO block:^(__unused NSTimer *t) { if ([weak valid]) [weak scheduleRender]; }];
}
- (void)render {
    if (self.push.seats.count || !self.push.battleFinished) self.displaySeats=[self.push.seats copy] ?: @[];
    NSString *battle=self.push.battle;
    BOOL noBattle=self.push.battleFinished;
    BOOL initialExpired=self.initialDeadline>0 && NSProcessInfo.processInfo.systemUptime>=self.initialDeadline;
    if (self.displayBattle.length && !battle.length && !noBattle) {
        self.audienceGeneration++; [self.audienceClient cancel]; self.audienceRequested=NO; self.audienceLoading=NO; self.audienceRows=nil; self.audienceStatus=nil; self.audienceUpdated=nil;
    }
    self.showAudience=!self.roomStatus && !self.resolving && !noBattle && !self.push.seats.count && !battle.length && !self.push.teams.count && initialExpired && self.audienceRows.count;
    if (battle.length && ![battle isEqual:self.displayBattle]) {
        [self.scoreDeadlines removeAllObjects]; self.rosterDeadline=NSProcessInfo.processInfo.systemUptime+15;
    }
    BOOL sameBattle=(!self.displayBattle.length && !battle.length) || [self.displayBattle isEqual:battle];
    if ((!sameBattle && self.displayBattle.length && (battle.length || !noBattle)) || (self.displayFinished && !noBattle)) [self closeGiftDetails];
    self.displayBattle=battle; self.displayFinished=noBattle;
    NSMutableDictionary *profiles=[NSMutableDictionary dictionary];
    NSMutableOrderedSet *profileIDs=[NSMutableOrderedSet new];
    for (NSDictionary *team in self.push.teams) { NSString *uid=DY778LAIdentifier(team[@"id"]); if (uid) [profileIDs addObject:uid]; }
    for (NSDictionary *seat in self.push.seats) { NSString *uid=DY778LAIdentifier(seat[@"uid"]); if (uid) [profileIDs addObject:uid]; }
    for (NSString *uid in profileIDs) { if (!uid || [uid isEqual:self.anchor[@"uid"]]) continue;
        NSMutableDictionary *person=[NSMutableDictionary new];
        for (NSDictionary *source in @[self.push.profiles ?: @{},self.knownProfiles ?: @{},self.localProfiles]) {
            NSDictionary *profile=source[uid];
            if (![person[@"name"] length] && [profile[@"name"] length]) person[@"name"]=profile[@"name"];
            if (![person[@"avatarURLs"] count] && [profile[@"avatarURLs"] count]) person[@"avatarURLs"]=profile[@"avatarURLs"];
        }
        if (![person[@"name"] length] || ![person[@"avatarURLs"] count]) [self readLocalProfile:uid];
        profiles[uid]=person;
    }
    NSArray *teams=[self.contributions teamsForAnchor:self.anchor profiles:profiles];
    if (self.showAudience) {
        if (!self.audienceRequested) [self loadAudience];
        NSArray *members=DY778LAAudienceDisplayRows(self.audienceRows,self.push.audienceScores);
        NSMutableArray *scores=[NSMutableArray new];
        for (NSDictionary *member in members) { NSString *score=DY778LAInteger(member[@"contribution"]); if (score.length) [scores addObject:score]; }
        self.displayTeams=@[@{@"id":DY778LAIdentifier(self.anchor[@"uid"]) ?: DY778LAText(self.anchor[@"room"]),@"name":DY778LAText(self.anchor[@"name"]),
            @"avatarURLs":DY778LAArray(self.anchor[@"avatarURLs"]),@"members":members,@"visibleSum":scores.count ? DY778LADecimalSum(scores) : @"",@"title":@"在线观众 · 房间贡献"}];
    } else {
        NSArray *previous=sameBattle ? [self.displayTeams valueForKey:@"id"] : nil;
        self.displayTeams=DY778LAPKSections(DY778LAPKStableTeams(teams,previous),self.anchor,profiles);
    }
    [self.disclosure updateScope:[NSString stringWithFormat:@"%@:%@",self.anchor[@"room"],self.displayBattle ?: @""] teams:self.displayTeams];
    [self updateDeadlines];
    NSString *name=DY778LAText(self.anchor[@"name"]); if (!name.length) name=@"当前主播";
    NSString *time=DY778LADisplayEnabled(@"updatedAt") ? DY778LATimeLabel(self.push.updated) : @"";
    if (self.showAudience) {
        NSString *updated=self.audienceUpdated && DY778LADisplayEnabled(@"updatedAt") ? [NSString stringWithFormat:@" · 北京时间 %@ 更新",DY778LATimeLabel(self.audienceUpdated)] : @"";
        self.subtitle.text=[NSString stringWithFormat:@"%@ · %@%@",@"暂未收到 PK 数据",self.audienceLoading ? @"正在加载在线观众" : @"当前显示在线观众",updated];
        DY778LAStyleStatus(self.subtitle,self.audienceLoading ? 0 : 1);
    } else {
        self.subtitle.text=time.length ? [NSString stringWithFormat:@"%@  ·  北京时间 %@ 更新",name,time] : self.push.teams.count && !battle.length ? [NSString stringWithFormat:@"%@ · 场次待确认",name] : name;
        if (noBattle) self.subtitle.text=[NSString stringWithFormat:@"%@ · %@%@",name,self.push.battleSettled ? @"本场已结算" : @"PK 已结束",time.length ? [NSString stringWithFormat:@" · %@",time] : @""];
        DY778LAStyleStatus(self.subtitle,noBattle ? 1 : 0);
    }
    NSMutableDictionary *scoreProfiles=[self.knownProfiles mutableCopy] ?: [NSMutableDictionary new];
    [scoreProfiles addEntriesFromDictionary:profiles];
    [self.scoreCard bindSeats:self.displaySeats teamScores:self.push.teamScores anchor:self.anchor profiles:scoreProfiles finished:noBattle settled:self.push.battleSettled];
    [self layoutScoreSummary];
    BOOL hasRows=NO; for (NSDictionary *team in self.displayTeams) if ([team[@"members"] count]) { hasRows=YES; break; }
    BOOL oldRows=self.showingRows; self.showingRows=hasRows || self.push.seats.count>0; self.stateView.hidden=self.showingRows;
    BOOL waitingRoster=!noBattle && self.push.receiving && NSProcessInfo.processInfo.systemUptime<self.rosterDeadline;
    BOOL waitingConnection=[self waitingForConnection];
    BOOL loading=self.resolving || (!self.roomStatus && (waitingConnection || waitingRoster || (!noBattle && !initialExpired && self.push.receiving) || (self.showAudience && self.audienceLoading)));
    NSString *title=self.resolving ? @"正在确认主播房间" : self.roomStatus ? @"暂时无法读取榜单" : waitingConnection ? @"正在连接直播间" : loading ? @"正在加载贡献榜" : @"暂未取得贡献榜";
    NSString *detail=self.roomStatus ?: (loading ? @"数据到达后会自动显示，请稍候" : self.showAudience ? self.audienceStatus : self.push.status) ?: @"可点击右上角重连再试";
    if (!loading && !self.roomStatus && !self.showAudience && self.push.receiving && !noBattle) {
        title=@"等待贡献榜推送";
        detail=@"连接正常，尚未收到本场贡献快照；收到后自动显示";
    } else if (!loading && !self.roomStatus && !noBattle && initialExpired && !self.push.receiving) {
        title=@"连接暂不可用"; detail=self.push.status.length ? self.push.status : @"尚未收到有效响应，可点击右上角重连";
    } else if (noBattle && !hasRows) {
        title=@"本场未收到贡献名单"; detail=@"PK 已结束，当前没有可显示的本场贡献快照";
    }
    [self.stateView setTitle:title detail:detail loading:loading && !self.showingRows];
    self.reconnect.enabled=!self.resolving && !waitingConnection;
    if (self.giftDetail) [self.giftDetail updateDetails:[self.contributions giftDetailsForAnchor:self.giftAnchor user:self.giftUser]];
    NSMutableArray *shape=[NSMutableArray arrayWithObjects:battle ?: @"",@(self.showAudience),@(hasRows),@(self.showingRows),self.displayPreferences ?: @{},nil];
    for (NSDictionary *team in self.displayTeams) [shape addObject:@[team[@"id"],team[@"name"],team[@"avatarURLs"],@([team[@"members"] count]),@([self.disclosure isExpanded:team[@"id"]])]];
    if ([shape isEqual:self.layoutSignature]) {
        for (NSIndexPath *p in self.table.indexPathsForVisibleRows) [self bindCell:[self.table cellForRowAtIndexPath:p] path:p];
        for (NSInteger section=0;section<self.table.numberOfSections;section++) DY778LASetSectionBadge([self.table headerViewForSection:section],[self badgeForSection:section]);
        [self resizeVisibleRowsIfNeeded]; return;
    }
    self.layoutSignature=shape; CGPoint pos=self.table.contentOffset;
    void (^reload)(void)=^{ [self.table reloadData]; [self.table layoutIfNeeded];
        [self.table setContentOffset:CGPointMake(pos.x,MIN(MAX(0,pos.y),MAX(0,self.table.contentSize.height-self.table.bounds.size.height))) animated:NO]; };
    if (self.table.window && !UIAccessibilityIsReduceMotionEnabled() && oldRows!=self.showingRows)
        [UIView transitionWithView:self.table duration:.24 options:UIViewAnimationOptionTransitionCrossDissolve|UIViewAnimationOptionAllowUserInteraction animations:reload completion:nil];
    else [UIView performWithoutAnimation:reload];
}

- (void)resizeVisibleRowsIfNeeded {
    BOOL changed=NO;
    NSMutableArray<UIView *> *contents=[NSMutableArray new];
    for (UITableViewCell *cell in self.table.visibleCells) [contents addObject:cell.contentView];
    for (NSInteger section=0;section<self.table.numberOfSections;section++) {
        UITableViewHeaderFooterView *header=[self.table headerViewForSection:section];
        if (header) [contents addObject:header.contentView];
    }
    for (UIView *content in contents) {
        CGFloat width=CGRectGetWidth(content.bounds), height=CGRectGetHeight(content.bounds); if (width<1 || height<1) continue;
        CGSize fit=[content systemLayoutSizeFittingSize:CGSizeMake(width,UILayoutFittingCompressedSize.height)
            withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
        if (fit.height>0 && fabs(ceil(fit.height)-height)>1) { changed=YES; break; }
    }
    if (!changed) return;
    NSIndexPath *anchor=self.table.indexPathsForVisibleRows.firstObject; CGPoint offset=self.table.contentOffset;
    CGFloat relative=anchor ? CGRectGetMinY([self.table rectForRowAtIndexPath:anchor])-offset.y : 0;
    [UIView performWithoutAnimation:^{
        [self.table beginUpdates]; [self.table endUpdates]; [self.table layoutIfNeeded];
        if (!self.table.dragging && !self.table.decelerating) {
            CGFloat y=anchor ? CGRectGetMinY([self.table rectForRowAtIndexPath:anchor])-relative : offset.y;
            y=MIN(MAX(0,y),MAX(0,self.table.contentSize.height-self.table.bounds.size.height));
            if (fabs(y-self.table.contentOffset.y)>.5) [self.table setContentOffset:CGPointMake(offset.x,y) animated:NO];
        }
    }];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return self.showingRows && DY778LADisplayEnabled(@"pkContributions") ? self.displayTeams.count : 0; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return [self.disclosure rowCount:self.displayTeams[section]]; }
- (NSString *)badgeForSection:(NSInteger)section {
    NSDictionary *team=self.displayTeams[section]; NSMutableArray *parts=[NSMutableArray new];
    if (DY778LADisplayEnabled(@"contributorCount")) [parts addObject:[NSString stringWithFormat:@"%lu 位观众",(unsigned long)[team[@"members"] count]]];
    NSString *sum=DY778LAText(team[@"visibleSum"]);
    if ([team[@"mixedSources"] boolValue]) [parts addObject:@"不同来源，未合计"];
    else if (DY778LADisplayEnabled(@"contributorScore") && sum.length && ![sum isEqual:@"未取得"])
        [parts addObject:[NSString stringWithFormat:@"%@ %@",DY778LAText(team[@"sourceLabel"]).length ? team[@"sourceLabel"] : @"本场 PK",DY778LAGroupedNumber(sum)]];
    [parts addObject:[self.disclosure isExpanded:team[@"id"]] ? @"收起 ▴" : @"展开 ▾"];
    return [parts componentsJoinedByString:@" · "];
}
- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section {
    NSDictionary *team=self.displayTeams[section]; NSString *name=team[@"name"], *title=team[@"title"];
    if (!title.length && [team[@"home"] boolValue]) title=name.length ? [@"本方 · " stringByAppendingString:name] : @"本方贡献榜";
    else if (!title.length && name.length) title=[name stringByAppendingString:@"的贡献榜"];
    else if (!title.length) title=[team[@"id"] length] ? @"对方主播贡献榜" : @"主播归属待确认";
    __weak typeof(self) weak=self; NSString *key=team[@"id"];
    return DY778LACollapsibleTeamHeader(title,[self badgeForSection:section],team[@"avatarURLs"],key,[self.disclosure isExpanded:key],^{ [weak toggleTeam:key]; });
}
- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section { return UITableViewAutomaticDimension; }
- (CGFloat)tableView:(UITableView *)table estimatedHeightForHeaderInSection:(NSInteger)section { return 92; }
- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section { return 10; }
- (UIView *)tableView:(UITableView *)table viewForFooterInSection:(NSInteger)section { UIView *spacer=[UIView new]; spacer.backgroundColor=UIColor.clearColor; return spacer; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    BOOL hasRows=[self.displayTeams[path.section][@"members"] count]>0;
    UITableViewCell *cell=[table dequeueReusableCellWithIdentifier:hasRows ? @"contributor" : @"status" forIndexPath:path];
    [self bindCell:cell path:path]; return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:NO];
    if (![self valid] || self.giftDetail || (NSUInteger)path.section>=self.displayTeams.count) return;
    NSDictionary *team=self.displayTeams[path.section]; NSArray *members=team[@"members"];
    if ((NSUInteger)path.row>=members.count) return;
    self.giftUser=members[path.row]; self.giftAnchor=team[@"id"];
    self.giftDetail=[[DY778LAGiftDetailView alloc] initWithFrame:self.view.bounds];
    self.giftDetail.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    __weak typeof(self) weak=self;
    self.giftDetail.close=^{ [weak closeGiftDetails]; };
    [self.giftDetail updateDetails:[self.contributions giftDetailsForAnchor:self.giftAnchor user:self.giftUser]];
    [self.view addSubview:self.giftDetail];
    if (!UIAccessibilityIsReduceMotionEnabled()) { self.giftDetail.alpha=0; [UIView animateWithDuration:.18 animations:^{ weak.giftDetail.alpha=1; }]; }
}
- (void)bindCell:(UITableViewCell *)cell path:(NSIndexPath *)path {
    NSArray *members=self.displayTeams[path.section][@"members"];
    BOOL noBattle=self.showAudience;
    BOOL receiving=self.push.receiving && !noBattle && !self.push.battleFinished;
    NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
    if ([cell isKindOfClass:DY778LAContributorCell.class] && (NSUInteger)path.row<members.count) {
        NSMutableDictionary *row=[members[path.row] mutableCopy];
        NSDictionary *group=self.displayTeams[path.section];
        NSString *owner=DY778LAText(group[@"name"]);
        if (owner.length) row[@"groupLabel"]=[NSString stringWithFormat:@"%@ · %@",[group[@"home"] boolValue] ? @"本方" : @"主播",owner];
        else row[@"groupLabel"]=[group[@"id"] length] ? [@"主播 UID " stringByAppendingString:group[@"id"]] : @"主播归属待确认";
        if (!DY778LAText(row[@"sourceLabel"]).length) { NSMutableDictionary *copy=[row mutableCopy]; copy[@"sourceLabel"]=noBattle ? @"房间贡献" : @"本场 PK"; row=copy; }
        NSArray *key=@[self.displayTeams[path.section][@"id"],row[@"uid"]];
        if (DY778LAPKContributionPending(row[@"contribution"],receiving,[self.scoreDeadlines[key] doubleValue],now)) {
            NSMutableDictionary *copy=[row mutableCopy]; copy[@"pending"]=@YES; row=copy;
        }
        [(DY778LAContributorCell *)cell setGrouped:YES last:(NSUInteger)path.row+1==members.count];
        [(DY778LAContributorCell *)cell bind:row avatarURLs:row[@"avatarURLs"] rank:DY778LAIdentifier(row[@"rank"]) ?: [@(path.row+1) stringValue] pk:[row[@"source"] isEqual:@"pk_contribution"]];
        cell.accessibilityHint=@"点按查看该观众已记录的礼物明细"; return;
    }
    BOOL waiting=now<self.rosterDeadline;
    BOOL loading=(noBattle ? self.audienceLoading : receiving && waiting);
    NSString *message=self.roomStatus ?: (noBattle ? self.audienceStatus : receiving ?
        (loading ? @"正在等待本场名单，收到后自动显示" : @"尚未收到该主播的本场名单；新数据到达后自动显示") : self.push.status);
    [(DY778LAStateCell *)cell setGrouped:YES last:YES];
    [(DY778LAStateCell *)cell setTitle:loading ? @"正在加载贡献名单" : self.push.battleFinished ? @"本场未收到贡献名单" : @"暂无可显示的成员" detail:message ?: @"收到名单后会自动显示" loading:loading];
}
@end
