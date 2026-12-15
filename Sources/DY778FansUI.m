// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778FansUI.h"
#import "DY778FansLevelBadge.h"
#import "DY778RadarUI.h"
#import "DY778FansLibrary.h"
#import "DY778FansLibraryUI.h"
#import "DY778FansRowCell.h"
#import "DY778FansPresentationModel.h"
#import "DY778AccountScope.h"
#import "DY778FansQuerySession.h"

@interface DY778FansQueryController : UITableViewController
@property(nonatomic,copy) NSDictionary *person,*anchor;
@property(nonatomic,copy) NSString *account,*status;
@property(nonatomic,strong) DY778FansResult *result;
@property(nonatomic,strong) DY778FansService *service;
@property(nonatomic,strong) DY778FansQuerySession *session;
@property(nonatomic,strong) UITableViewDiffableDataSource<NSNumber *,NSString *> *rows;
@property(nonatomic,copy) NSArray<NSDictionary *> *visibleRelations,*librarySnapshot;
@property(nonatomic,strong) NSDictionary<NSString *,NSDictionary *> *relationByID;
@property(nonatomic) BOOL busy,renderPending,invalidated,needsLibraryRefresh,appeared;
@property(nonatomic) NSUInteger generation,accountGeneration;
@end
@implementation DY778FansQueryController
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title=@"星牌查询"; self.account=DY778CurrentAccountID() ?: @"";
    self.accountGeneration=DY778AccountScopeGeneration(); self.service=[DY778FansService new];
    self.tableView.rowHeight=UITableViewAutomaticDimension; self.tableView.estimatedRowHeight=94;
    self.tableView.sectionHeaderHeight=UITableViewAutomaticDimension; self.tableView.sectionFooterHeight=UITableViewAutomaticDimension;
    DY778StyleController(self); self.tableView.backgroundColor=DY778Background(); self.tableView.separatorInset=UIEdgeInsetsMake(0,20,0,20);
    [self.tableView registerClass:DY778FansRowCell.class forCellReuseIdentifier:@"relation"];
    [self.tableView registerClass:UITableViewCell.class forCellReuseIdentifier:@"info"];
    if (@available(iOS 15.0,*)) self.tableView.sectionHeaderTopPadding=6;
    __weak typeof(self) weakSelf=self;
    self.rows=[[UITableViewDiffableDataSource alloc] initWithTableView:self.tableView cellProvider:^UITableViewCell *(UITableView *table,NSIndexPath *path,NSString *identity) {
        if ([identity hasPrefix:@"relation/"]) {
            DY778FansRowCell *cell=[table dequeueReusableCellWithIdentifier:@"relation" forIndexPath:path];
            [cell configureRelation:weakSelf.relationByID[identity] ?: @{}]; return cell;
        }
        UITableViewCell *cell=[table dequeueReusableCellWithIdentifier:@"info" forIndexPath:path]; [weakSelf configureInfo:cell identity:identity]; return cell;
    }];
    self.rows.defaultRowAnimation=UITableViewRowAnimationNone;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(preferencesChanged) name:DY778PreferencesChangedNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(preferencesChanged) name:DY778AccountScopeChangedNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(preferencesChanged) name:UIApplicationDidBecomeActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(sessionChanged:) name:DY778FansQuerySessionChanged object:nil];
    [self attachSession:[DY778FansQuerySession sessionForPerson:self.person anchor:self.anchor]];
    [self render];
}
- (void)dealloc { [self.service cancel]; [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (BOOL)current {
    return !self.invalidated && DY778Bool(@"fans.enabled") && [self.account isEqual:DY778CurrentAccountID() ?: @""] && self.accountGeneration==DY778AccountScopeGeneration();
}
- (void)attachSession:(DY778FansQuerySession *)session {
    self.session=session; self.anchor=session.anchor; self.librarySnapshot=session.entries;
    [self sessionChanged:nil];
}
- (void)sessionChanged:(NSNotification *)notification {
    if (notification && notification.object!=self.session) return;
    if (![self current]) return;
    self.busy=self.session.busy; self.result=self.session.result; self.status=self.session.status;
    if (self.result) DY778FansRememberLevel(self.result.person,self.result.level);
    [self updateQueryControls]; [self queueRender];
}
- (void)pause {
    if (!self.busy) return; self.generation++; [self.service cancel];
    [self.session pause]; [self sessionChanged:nil];
    DY778DismissToast(@"fans"); [self render];
}
- (void)preferencesChanged {
    DY778StyleController(self);
    if (![self current]) {
        self.invalidated=YES; self.generation++; [self.service cancel]; self.busy=NO; self.result=nil;
        self.status=@"账号或设置已变化，请返回主页重新查询"; DY778DismissToast(@"fans"); [self render]; return;
    }
    if (!self.anchor && self.librarySnapshot && ![DY778FansLibrarySelection(self.librarySnapshot) isEqual:DY778FansLibrarySelection(DY778FansLibraryEntries(self.account))]) self.needsLibraryRefresh=YES;
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated]; [self preferencesChanged]; [self render];
    if (!self.appeared) { self.appeared=YES; if (!self.session.startedAt) [self.session resume]; }
    [self sessionChanged:nil];
}
- (void)queueRender {
    if (self.renderPending) return; self.renderPending=YES;
    __weak typeof(self) weakSelf=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.2*NSEC_PER_SEC)),dispatch_get_main_queue(),^{ weakSelf.renderPending=NO; [weakSelf render]; });
}
- (void)query {
    if (self.busy || ![self current]) return;
    self.needsLibraryRefresh=NO;
    [self attachSession:[DY778FansQuerySession newSessionForPerson:self.person anchor:self.anchor]];
    [self.session resume]; [self sessionChanged:nil]; [self render];
}
- (void)refreshPressed {
    if (self.busy) [self pause];
    else if (self.session && !self.session.complete) { [self.session resume]; [self sessionChanged:nil]; [self render]; }
    else [self query];
}
- (void)showHistory {
    NSArray *history=[DY778FansQuerySession historyForPerson:self.person];
    UIAlertController *sheet=[UIAlertController alertControllerWithTitle:@"查询记录" message:@"按查询开始时间保存，以下时间均为北京时间。" preferredStyle:UIAlertControllerStyleActionSheet];
    sheet.overrideUserInterfaceStyle=DY778InterfaceStyle(); __weak typeof(self) weakSelf=self;
    for (NSDictionary *record in history) {
        NSString *title=[NSString stringWithFormat:@"%@ · %@",DY778FansBeijingTime(record[@"started"]),[record[@"complete"] boolValue] ? @"完成" : @"未完成"];
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            if (![weakSelf current]) return;
            DY778FansQuerySession *session=[DY778FansQuerySession sessionWithRecord:record];
            if (session) { [weakSelf attachSession:session]; [weakSelf render]; }
        }]];
        if (sheet.actions.count>=30) break;
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView=self.view; sheet.popoverPresentationController.sourceRect=CGRectMake(CGRectGetMidX(self.view.bounds),CGRectGetMidY(self.view.bounds),1,1);
    [self presentViewController:sheet animated:YES completion:nil];
}
- (NSString *)summaryText {
    if (!self.result) return self.status ?: @"等待查询";
    NSMutableArray *parts=[NSMutableArray arrayWithObject:[NSString stringWithFormat:@"已查询 %lu/%lu · 查到 %lu 位主播",(unsigned long)self.result.libraryCompleted,(unsigned long)self.result.libraryTotal,(unsigned long)self.visibleRelations.count]];
    if (self.result.libraryUnknown) [parts addObject:[NSString stringWithFormat:@"%lu 位资料暂未确认，不代表未加入",(unsigned long)self.result.libraryUnknown]];
    NSMutableOrderedSet *reasons=[NSMutableOrderedSet new];
    for (NSDictionary *row in self.result.libraryRows) if ([row[@"state"] isEqual:@"unknown"] && [row[@"reason"] length]) [reasons addObject:row[@"reason"]];
    for (NSString *reason in reasons) { if (parts.count>=5) break; [parts addObject:reason]; }
    if (self.session.startedAt) [parts addObject:[@"查询时间：" stringByAppendingString:DY778FansBeijingTime(self.session.startedAt)]];
    if (self.session.updatedAt) [parts addObject:[@"结果更新：" stringByAppendingString:DY778FansBeijingTime(self.session.updatedAt)]];
    if (self.needsLibraryRefresh) [parts addObject:@"主播库已调整，本次继续使用原查询范围，新查询时生效"];
    if (self.status.length && (self.busy || !self.result.libraryComplete)) [parts insertObject:self.status atIndex:0];
    return [parts componentsJoinedByString:@"\n"];
}
- (NSDictionary *)displayGrade {
    NSDictionary *cached=DY778FansCachedGrade(self.result.person ?: self.person);
    NSNumber *level=self.result.level ?: cached[@"level"],*minimum=self.result.minimum,*maximum=self.result.maximum;
    if (!minimum && !maximum && [level isEqual:cached[@"level"]]) { minimum=cached[@"minimum"]; maximum=cached[@"maximum"]; }
    NSMutableDictionary *grade=[NSMutableDictionary new];
    if (level) grade[@"level"]=level;
    if (minimum) grade[@"minimum"]=minimum;
    if (maximum) grade[@"maximum"]=maximum;
    return grade;
}
- (void)configureInfo:(UITableViewCell *)cell identity:(NSString *)identity {
    NSDictionary *person=self.result.person ?: self.person; NSString *title=@"",*detail=@"",*symbol=@"info.circle";
    BOOL disclosure=NO;
    if ([identity isEqual:@"user"]) { title=DY778FansPersonName(person); detail=[NSString stringWithFormat:@"抖音号：%@",[person[@"handle"] length] ? person[@"handle"] : @"暂未提供"]; symbol=@"person.crop.circle"; }
    else if ([identity isEqual:@"level"]) {
        NSDictionary *grade=[self displayGrade]; NSNumber *level=grade[@"level"];
        title=level ? [NSString stringWithFormat:@"消费等级 Lv.%@",level] : @"消费等级暂未返回";
        detail=DY778FansDiamondRangeText(grade[@"minimum"],grade[@"maximum"]); symbol=@"diamond";
    } else if ([identity isEqual:@"bio"]) { title=@"个人简介"; detail=[person[@"signature"] length] ? person[@"signature"] : @"暂无可展示的简介"; symbol=@"text.alignleft"; }
    else if ([identity isEqual:@"scope"]) { title=self.anchor ? DY778FansPersonName(self.anchor) : @"主播库全部主播"; detail=@"默认按主播库查询，也可单独选择主播"; symbol=@"person.3.fill"; disclosure=YES; }
    else if ([identity isEqual:@"library"]) { title=@"管理主播库"; detail=@"头像与昵称 · 批量添加 · 搜索与删除"; symbol=@"person.crop.rectangle.stack"; disclosure=YES; }
    else if ([identity isEqual:@"empty"]) {
        title=self.busy ? @"正在核对灯牌与会员" : @"暂未查到可展示的主播";
        detail=self.busy ? @"查到后逐步显示，按灯牌等级从高到低排列" : @"仅展示已确认的粉丝灯牌或专属会员；未返回的资料不代表未加入。"; symbol=@"star.circle";
    } else if ([identity isEqual:@"summary"]) { title=self.busy ? @"查询进行中" : self.status ?: @"本次结果"; detail=[self summaryText]; symbol=@"checklist"; }
    else if ([identity isEqual:@"history"]) { title=@"历史查询记录"; detail=@"独立保存 · 北京时间 · 点击查看"; symbol=@"clock.arrow.circlepath"; disclosure=YES; }
    else if ([identity isEqual:@"copy"]) { title=@"复制查询结果"; detail=self.busy ? @"可复制已确认的结果" : @"包含已显示主播与查询完成情况"; symbol=@"doc.on.doc"; }
    UIListContentConfiguration *content=[UIListContentConfiguration subtitleCellConfiguration];
    content.text=title; content.secondaryText=detail; content.textProperties.numberOfLines=0; content.secondaryTextProperties.numberOfLines=0;
    content.textProperties.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody]; content.textProperties.color=UIColor.labelColor;
    content.secondaryTextProperties.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]; content.secondaryTextProperties.color=UIColor.secondaryLabelColor;
    content.textProperties.adjustsFontForContentSizeCategory=YES; content.secondaryTextProperties.adjustsFontForContentSizeCategory=YES;
    if ([identity isEqual:@"level"]) {
        content.textProperties.lineBreakMode=NSLineBreakByCharWrapping; content.secondaryTextProperties.lineBreakMode=NSLineBreakByCharWrapping;
        content.prefersSideBySideTextAndSecondaryText=NO;
    }
    content.textToSecondaryTextVerticalPadding=6; content.image=DY778MenuIcon(symbol); content.imageProperties.tintColor=DY778Accent(); content.imageProperties.maximumSize=CGSizeMake(26,26);

    if ([identity isEqual:@"level"]) content.image=nil;
    content.directionalLayoutMargins=NSDirectionalEdgeInsetsMake(14,18,14,18); cell.contentConfiguration=content;
    cell.backgroundColor=DY778CardBackground(); cell.accessoryType=disclosure ? UITableViewCellAccessoryDisclosureIndicator : UITableViewCellAccessoryNone;
}
- (void)updateQueryControls {
    NSString *title=self.busy ? @"停止" : self.session.complete ? @"重新查询" : @"继续";
    if (!self.navigationItem.rightBarButtonItem) self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:title style:UIBarButtonItemStylePlain target:self action:@selector(refreshPressed)];
    self.navigationItem.rightBarButtonItem.title=title;
    self.navigationItem.rightBarButtonItem.enabled=[self current];

    self.navigationItem.prompt=nil;
}
- (void)updateVisibleRows {
    if (!self.viewIfLoaded.window || self.navigationController.transitionCoordinator) return;
    [UIView performWithoutAnimation:^{
        for (NSIndexPath *path in self.tableView.indexPathsForVisibleRows) {
            NSString *key=[self.rows itemIdentifierForIndexPath:path]; UITableViewCell *cell=[self.tableView cellForRowAtIndexPath:path];
            if (!key || !cell) continue;
            if ([cell isKindOfClass:DY778FansRowCell.class]) [(DY778FansRowCell *)cell configureRelation:self.relationByID[key] ?: @{}];
            else [self configureInfo:cell identity:key];
        }

        if (!self.tableView.hasUncommittedUpdates && !self.tableView.dragging && !self.tableView.decelerating) {
            [self.tableView beginUpdates]; [self.tableView endUpdates];
        }
    }];
}
- (void)render {

    [self updateQueryControls];
    if (!self.rows) return;
    self.visibleRelations=DY778FansVisibleRelations(self.result.libraryRows ?: @[]);
    NSMutableDictionary *mapping=[NSMutableDictionary new]; NSMutableArray *identifiers=[NSMutableArray new];
    for (NSDictionary *row in self.visibleRelations) { NSString *key=[@"relation/" stringByAppendingString:DY778FansRelationIdentity(row)]; mapping[key]=row; [identifiers addObject:key]; }
    self.relationByID=mapping;
    NSDiffableDataSourceSnapshot *snapshot=[NSDiffableDataSourceSnapshot new]; [snapshot appendSectionsWithIdentifiers:@[@0,@1,@2,@3]];
    [snapshot appendItemsWithIdentifiers:@[@"user",@"level",@"bio"] intoSectionWithIdentifier:@0];
    [snapshot appendItemsWithIdentifiers:@[@"scope",@"library"] intoSectionWithIdentifier:@1];
    [snapshot appendItemsWithIdentifiers:identifiers.count ? identifiers : @[@"empty"] intoSectionWithIdentifier:@2];
    [snapshot appendItemsWithIdentifiers:@[@"summary",@"history",@"copy"] intoSectionWithIdentifier:@3];
    NSDiffableDataSourceSnapshot *previous=self.rows.snapshot;
    if (![previous.itemIdentifiers isEqual:snapshot.itemIdentifiers] || ![previous.sectionIdentifiers isEqual:snapshot.sectionIdentifiers]) {
        __weak typeof(self) weakSelf=self;
        [UIView performWithoutAnimation:^{
            [self.rows applySnapshot:snapshot animatingDifferences:NO completion:^{ [weakSelf updateVisibleRows]; }];
        }];
    }
    [self updateVisibleRows];
}
- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section { return 38; }
- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    UIView *view=[UIView new]; UILabel *label=DY778RadarLabel(@[@"当前用户",@"查询范围",@"灯牌与专属会员 · 等级降序",@"查询汇总"][(NSUInteger)section],13,UIFontWeightSemibold);
    label.textColor=UIColor.secondaryLabelColor; label.translatesAutoresizingMaskIntoConstraints=NO; [view addSubview:label];
    [NSLayoutConstraint activateConstraints:@[[label.leadingAnchor constraintEqualToAnchor:view.leadingAnchor constant:20],[label.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-20],[label.centerYAnchor constraintEqualToAnchor:view.centerYAnchor]]]; return view;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES]; if (![self current]) return;
    NSString *key=[self.rows itemIdentifierForIndexPath:path];
    if ([key isEqual:@"library"]) { DY778PresentController(self,DY778FansLibraryController()); }
    else if ([key isEqual:@"history"]) [self showHistory];
    else if ([key isEqual:@"scope"] && !self.busy) [self selectAnchor];
    else if ([key isEqual:@"copy"] && self.result) {
        NSMutableArray *lines=[NSMutableArray arrayWithObject:DY778FansPersonName(self.result.person)];
        NSDictionary *grade=[self displayGrade];
        if (grade[@"level"]) [lines addObject:[NSString stringWithFormat:@"消费等级 Lv.%@\n%@",grade[@"level"],DY778FansDiamondRangeText(grade[@"minimum"],grade[@"maximum"])]];
        for (NSDictionary *row in self.visibleRelations) [lines addObject:[NSString stringWithFormat:@"%@\n%@\n%@",DY778FansPersonName(row[@"entry"]),DY778FansRelationBadgeText(row),DY778FansRelationMemberText(row)]];
        [lines addObject:[self summaryText]]; UIPasteboard.generalPasteboard.string=[lines componentsJoinedByString:@"\n\n"]; DY778SuccessToast(@"查询结果已复制");
    } else if ([key isEqual:@"bio"] && [self.result.person[@"signature"] length]) { UIPasteboard.generalPasteboard.string=self.result.person[@"signature"]; DY778SuccessToast(@"个人简介已复制"); }
}
- (NSString *)anchorKey { return [@"fans.anchors." stringByAppendingString:self.account ?: @""]; }
- (void)useAnchor:(NSDictionary *)person {
    if (![self current] || !person) return;
    self.anchor = person;
    id stored = [DY778Preferences() objectForKey:self.anchorKey]; NSMutableArray *recent = [NSMutableArray array];
    [recent addObject:person];
    if ([stored isKindOfClass:NSArray.class]) for (NSDictionary *old in stored) if ([old isKindOfClass:NSDictionary.class] && !DY778FansSamePerson(person,old) && recent.count < 8) [recent addObject:old];
    [DY778Preferences() setObject:recent forKey:self.anchorKey]; [self query];
}
- (void)selectAnchor {
    id value = [DY778Preferences() objectForKey:self.anchorKey]; NSArray *recent = [value isKindOfClass:NSArray.class] ? value : @[];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"选择主播" message:@"核对粉丝灯牌、亮灭状态和专属会员。" preferredStyle:UIAlertControllerStyleActionSheet];
    sheet.overrideUserInterfaceStyle = DY778InterfaceStyle(); sheet.view.tintColor = DY778Accent();
    __weak typeof(self) weakSelf = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"主播库全部主播" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) { if (![weakSelf current]) return; weakSelf.anchor=nil; [weakSelf query]; }]];
    for (NSDictionary *person in recent) if ([person isKindOfClass:NSDictionary.class] && DY778FansUID(person[@"uid"]))
        [sheet addAction:[UIAlertAction actionWithTitle:DY778FansPersonName(person) style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) { [weakSelf useAnchor:person]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"通过抖音号选择主播" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) { [weakSelf enterAnchor]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.view; sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds),CGRectGetMidY(self.view.bounds),1,1);
    [self presentViewController:sheet animated:YES completion:nil];
}
- (void)enterAnchor {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"选择主播" message:@"输入主播的完整抖音号，查询后核对身份。" preferredStyle:UIAlertControllerStyleAlert];
    alert.overrideUserInterfaceStyle = DY778InterfaceStyle(); alert.view.tintColor = DY778Accent();
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) { field.placeholder = @"主播抖音号"; field.autocorrectionType = UITextAutocorrectionTypeNo; field.autocapitalizationType = UITextAutocapitalizationTypeNone; }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self; __weak UIAlertController *weakAlert=alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"查询主播" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        DY778FansQueryController *self = weakSelf; if (![self current]) return;
        self.busy = YES; NSUInteger generation = ++self.generation; DY778ShowToast(@"fans",@"正在查找主播",YES,NO);
        [self.service resolveInput:weakAlert.textFields.firstObject.text mode:DY778FansInputHandle completion:^(id person,NSError *error) {
            if (![weakSelf current] || weakSelf.generation != generation) return;
            weakSelf.busy = NO; DY778DismissToast(@"fans");
            NSArray *candidates = error.userInfo[@"DY778FansCandidates"];
            if ([candidates isKindOfClass:NSArray.class] && candidates.count) { [weakSelf chooseCandidate:candidates]; return; }
            if (!person || error) { DY778Toast(error.localizedDescription ?: @"暂未找到该主播"); return; }
            [weakSelf chooseCandidate:@[person]];
        }];
    }]]; [self presentViewController:alert animated:YES completion:nil];
}
- (void)chooseCandidate:(NSArray *)people {
    if (![self current]) return;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"核对主播身份" message:@"请选择正确的主播。" preferredStyle:UIAlertControllerStyleActionSheet];
    sheet.overrideUserInterfaceStyle = DY778InterfaceStyle(); sheet.view.tintColor = DY778Accent(); __weak typeof(self) weakSelf = self;
    for (NSDictionary *person in people) [sheet addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"%@ · %@",DY778FansPersonName(person),person[@"handle"] ?: @""] style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) { [weakSelf useAnchor:person]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.view; sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds),CGRectGetMidY(self.view.bounds),1,1);
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];

}
@end
void DY778FansOpenQuery(NSDictionary *person) {
    if (!DY778Bool(@"fans.enabled") || !person) return;
    DY778FansReuseDisplayedLevel(person);
    DY778FansQueryController *controller=[DY778FansQueryController new]; controller.person=person;
    DY778PresentController(DY778TopController(),controller);
}
