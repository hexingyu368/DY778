// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778ListFolders.h"
#import "DY778ListNative.h"
#import "DY778ListClear.h"
#import <QuartzCore/QuartzCore.h>

@interface DY778ListFolderPrivacyBadge : UILabel
@end
@implementation DY778ListFolderPrivacyBadge
- (CGSize)intrinsicContentSize { CGSize size=[super intrinsicContentSize]; return CGSizeMake(ceil(size.width)+20,ceil(size.height)+8); }
- (CGSize)sizeThatFits:(CGSize)size { CGSize content=[super sizeThatFits:size]; return CGSizeMake(ceil(content.width)+20,ceil(content.height)+8); }
- (void)drawTextInRect:(CGRect)rect { [super drawTextInRect:UIEdgeInsetsInsetRect(rect,UIEdgeInsetsMake(4,10,4,10))]; }
- (void)layoutSubviews { [super layoutSubviews]; self.layer.cornerRadius=CGRectGetHeight(self.bounds)/2; }
@end

@interface DY778ListFolderViewController : UIViewController <UITableViewDataSource,UITableViewDelegate>
@property(nonatomic, copy) NSString *account, *message, *resultMessage, *taskID;
@property(nonatomic, strong) id reader;
@property(nonatomic, strong) DY778ListNativeRequest *request;
@property(nonatomic, strong) NSMutableArray *folders;
@property(nonatomic, strong) NSMutableSet *seen, *cursors, *selectedIDs;
@property(nonatomic, strong) NSDictionary *checkpoint;
@property(nonatomic, strong) UITableView *table;
@property(nonatomic, strong) UIActivityIndicatorView *spinner;
@property(nonatomic, strong) UILabel *status, *count;
@property(nonatomic, strong) UIButton *clearButton, *taskButton;
@property(nonatomic, strong) UIProgressView *progress;
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic) BOOL waiting, more, failed, first, allWorks, unclassified, allFolders, wasRunning;
@property(nonatomic) NSUInteger generation, pages;
@property(nonatomic) NSTimeInterval nextAt, waitingAt;
@end
@implementation DY778ListFolderViewController
- (void)viewDidLoad {
    [super viewDidLoad]; self.title=@"收藏清理"; DY778StyleController(self);
    self.account=DY778CurrentAccountID(); self.folders=[NSMutableArray new]; self.seen=[NSMutableSet new];
    self.cursors=[NSMutableSet new]; self.selectedIDs=[NSMutableSet new];
    self.status=[UILabel new]; self.status.font=[UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    self.status.textColor=UIColor.secondaryLabelColor; self.status.numberOfLines=0; self.status.adjustsFontForContentSizeCategory=YES;
    self.table=[[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.table.backgroundColor=DY778Background(); self.table.dataSource=self; self.table.delegate=self;
    self.table.rowHeight=UITableViewAutomaticDimension; self.table.estimatedRowHeight=76;
    self.count=[UILabel new]; self.count.font=[UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
    self.count.textColor=UIColor.secondaryLabelColor; self.count.textAlignment=NSTextAlignmentCenter; self.count.numberOfLines=0; self.count.adjustsFontForContentSizeCategory=YES;
    self.clearButton=[UIButton buttonWithType:UIButtonTypeSystem]; self.clearButton.backgroundColor=UIColor.systemRedColor;
    [self.clearButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal]; self.clearButton.layer.cornerRadius=14;
    self.clearButton.titleLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline]; self.clearButton.titleLabel.adjustsFontForContentSizeCategory=YES;
    self.clearButton.titleLabel.numberOfLines=0; self.clearButton.titleLabel.textAlignment=NSTextAlignmentCenter;
    self.clearButton.contentEdgeInsets=UIEdgeInsetsMake(12,16,12,16); [self.clearButton addTarget:self action:@selector(clearTapped) forControlEvents:UIControlEventTouchUpInside];
    self.taskButton=[UIButton buttonWithType:UIButtonTypeSystem]; self.taskButton.titleLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    self.taskButton.titleLabel.adjustsFontForContentSizeCategory=YES; [self.taskButton addTarget:self action:@selector(taskTapped) forControlEvents:UIControlEventTouchUpInside];
    self.progress=[[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault]; self.progress.progressTintColor=UIColor.systemRedColor;
    self.spinner=[[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge]; self.spinner.color=DY778Accent();
    UIStackView *footer=[[UIStackView alloc] initWithArrangedSubviews:@[self.progress,self.count,self.taskButton,self.clearButton]];
    footer.axis=UILayoutConstraintAxisVertical; footer.spacing=8;
    for (UIView *v in @[self.status,self.table,footer,self.spinner]) { v.translatesAutoresizingMaskIntoConstraints=NO; [self.view addSubview:v]; }
    UILayoutGuide *safe=self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.status.topAnchor constraintEqualToAnchor:safe.topAnchor constant:12], [self.status.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20], [self.status.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20],
        [self.table.topAnchor constraintEqualToAnchor:self.status.bottomAnchor constant:4], [self.table.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor], [self.table.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [footer.topAnchor constraintEqualToAnchor:self.table.bottomAnchor constant:8], [footer.leadingAnchor constraintEqualToAnchor:self.status.leadingAnchor], [footer.trailingAnchor constraintEqualToAnchor:self.status.trailingAnchor], [footer.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-10],
        [self.clearButton.heightAnchor constraintGreaterThanOrEqualToConstant:50], [self.taskButton.heightAnchor constraintGreaterThanOrEqualToConstant:36],
        [self.spinner.centerXAnchor constraintEqualToAnchor:self.table.centerXAnchor], [self.spinner.centerYAnchor constraintEqualToAnchor:self.table.centerYAnchor]]];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(background) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(taskChanged) name:DY778ListClearChangedNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(render) name:DY778PreferencesChangedNotification object:nil];
    NSDictionary *task=DY778ListCollectionTaskState();
    if ([task[@"active"] boolValue]) {
        self.taskID=task[@"taskID"]; self.wasRunning=YES; self.allWorks=[task[@"allWorks"] boolValue]; self.unclassified=[task[@"unclassified"] boolValue];
        [self.selectedIDs addObjectsFromArray:task[@"folderIDs"]]; [self.folders addObjectsFromArray:task[@"folders"]];
    } else [self reloadFolders];
    __weak typeof(self) weakSelf=self;
    self.timer=[NSTimer timerWithTimeInterval:1 repeats:YES block:^(__unused NSTimer *t){ [weakSelf tick]; }];
    [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes]; [self render];
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; [self.timer invalidate]; [self.request cancel]; }
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.isMovingFromParentViewController || self.isBeingDismissed || self.navigationController.isBeingDismissed) {
        self.generation++; [self.request cancel]; self.request=nil; [self.timer invalidate]; self.timer=nil;
        [NSNotificationCenter.defaultCenter removeObserver:self];
    }
}
- (void)reloadFolders {
    if (self.waiting || [DY778ListCollectionTaskState()[@"active"] boolValue] || ![self.account isEqual:DY778CurrentAccountID()]) return;
    self.generation++; [self.request cancel]; self.request=nil; self.first=YES; self.more=YES; self.failed=NO; self.pages=0;
    self.checkpoint=nil; [self.folders removeAllObjects]; [self.seen removeAllObjects]; [self.cursors removeAllObjects];
    [self.selectedIDs removeAllObjects]; self.allFolders=NO; self.allWorks=NO; self.unclassified=NO;
    id user=DY778ListCurrentUser(); self.reader=[NSClassFromString(@"AWEFavoriteFileDataController") new];
    if (!user || !self.reader || !DY778Write(self.reader,@"toUserID",self.account) || !DY778Write(self.reader,@"toUserSecID",DY778Read(user,@"secUserID"))) {
        self.message=@"账号资料或收藏分类接口不可用，请回到主页刷新后重试"; self.failed=YES;
    } else self.message=@"正在读取收藏文件夹…";
    self.nextAt=CACurrentMediaTime(); [self render]; [self tick];
}
- (void)background {
    self.generation++; [self.request cancel]; self.request=nil; self.waiting=NO;
    if (self.more) { self.failed=YES; self.message=@"分类读取已暂停，可回到前台后继续"; }
    [self render];
}
- (void)taskChanged {
    NSDictionary *task=DY778ListCollectionTaskState(); BOOL active=[task[@"active"] boolValue];
    if (active) { self.taskID=task[@"taskID"]; self.wasRunning=YES; }
    else if (self.wasRunning) {
        self.wasRunning=NO; self.resultMessage=[self.taskID isEqual:task[@"taskID"]] ? task[@"message"] : @"账号或任务已变化，请重新进入";
        [self.selectedIDs removeAllObjects]; self.allWorks=NO; self.unclassified=NO; self.allFolders=NO;
        if (self.view.window && [self.account isEqual:DY778CurrentAccountID()]) {
            __weak typeof(self) weakSelf=self;
            dispatch_async(dispatch_get_main_queue(),^{ [weakSelf reloadFolders]; });
        }
    }
    [self render];
}
- (void)render {
    if (!self.isViewLoaded) return;
    DY778StyleController(self); self.table.backgroundColor=DY778Background();
    NSDictionary *task=DY778ListCollectionTaskState(); BOOL active=[task[@"active"] boolValue], same=[self.account isEqual:DY778CurrentAccountID()];
    self.status.text=!same ? @"账号已变化，请退出后重新进入" : active ? task[@"message"] : self.message;
    if (!active && self.resultMessage.length) self.status.text=[NSString stringWithFormat:@"%@\n%@",self.resultMessage,self.status.text ?: @""];
    self.progress.hidden=!active || ![task[@"removing"] boolValue];
    self.progress.progress=[task[@"total"] unsignedIntegerValue] ? [task[@"confirmed"] floatValue]/[task[@"total"] floatValue] : 0;
    self.count.text=active ? [NSString stringWithFormat:@"已读取 %@ 项 · 已确认取消 %@ 项",task[@"total"],task[@"confirmed"]] : self.allWorks ? @"已选择全部作品收藏，包含未分类作品" : self.unclassified ? (self.more || self.failed ? @"已选未分类，需先完整读取文件夹目录" : @"已选未分类 · 核对分类归属后清理") : [NSString stringWithFormat:@"已选 %lu 个文件夹 · 重复作品只处理一次",(unsigned long)self.selectedIDs.count];
    [self.clearButton setTitle:active ? @"停止本次清理" : @"清理选中收藏" forState:UIControlStateNormal];
    self.clearButton.enabled=same && (active || (!self.waiting && (self.allWorks || (self.unclassified && !self.more && !self.failed) || (self.selectedIDs.count && (!self.allFolders || !self.more)))));
    self.clearButton.alpha=self.clearButton.enabled ? 1 : .45;
    BOOL delayed=self.waiting && CACurrentMediaTime()-self.waitingAt>=30;
    self.taskButton.hidden=!active && !self.failed && !delayed;
    [self.taskButton setTitle:active ? @"查看清理进度 / 处理暂停" : delayed ? @"停止分类读取，保留已读" : @"继续读取分类" forState:UIControlStateNormal];
    self.taskButton.enabled=same && (active || delayed || !self.waiting);
    BOOL all=self.allFolders || (!self.allWorks && self.folders.count && self.selectedIDs.count==self.folders.count);
    UIBarButtonItem *select=[[UIBarButtonItem alloc] initWithTitle:all ? @"取消全选" : @"全选文件夹" style:UIBarButtonItemStylePlain target:self action:@selector(selectAll)];
    select.enabled=same && !active && self.folders.count>0;
    UIBarButtonItem *refresh=[[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"arrow.clockwise"] style:UIBarButtonItemStylePlain target:self action:@selector(reloadFolders)];
    refresh.accessibilityLabel=@"重新读取收藏分类"; refresh.enabled=same && !active && !self.waiting && (!self.more || self.failed);
    self.navigationItem.rightBarButtonItems=@[select,refresh];
    if (!active && !self.failed && self.more && !self.folders.count) [self.spinner startAnimating]; else [self.spinner stopAnimating];
    [self.table reloadData];
}
- (void)tick {
    if (![self.account isEqual:DY778CurrentAccountID()]) {
        self.generation++; [self.request cancel]; self.request=nil; self.waiting=NO; self.failed=YES;
        self.message=@"账号已变化，请重新进入"; [self.timer invalidate]; self.timer=nil; [self render]; return;
    }
    if ([DY778ListCollectionTaskState()[@"active"] boolValue]) return;
    if (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return;
    if (self.waiting && CACurrentMediaTime()-self.waitingAt>=30) { self.message=@"仍在等待分类回执，已读文件夹保留"; [self render]; return; }
    if (DY778ListVerificationVisible()) { self.message=@"请完成抖音验证，已读分类保留"; self.nextAt=CACurrentMediaTime()+3; [self render]; return; }
    if (self.waiting || self.failed || !self.more || CACurrentMediaTime()<self.nextAt) return;
    [self loadPage];
}
- (void)resume {
    if (self.waiting || !self.failed || ![self.account isEqual:DY778CurrentAccountID()]) return;
    id user=DY778ListCurrentUser(); id reader=[NSClassFromString(@"AWEFavoriteFileDataController") new];
    if (!user || !reader || !DY778Write(reader,@"toUserID",self.account) || !DY778Write(reader,@"toUserSecID",DY778Read(user,@"secUserID"))) return;
    for (NSString *key in self.checkpoint) if (!DY778Write(reader,key,self.checkpoint[key])) return;
    self.reader=reader; self.failed=NO; self.nextAt=CACurrentMediaTime()+2; self.message=@"即将继续读取分类"; [self render];
}
- (void)loadPage {
    NSString *name=self.first ? @"refreshWithPlayTime:videoTIme:itemID:block:" : @"loadMoreWithPlayTime:videoTIme:itemID:block:";
    if (!DY778ListMethod(self.reader,name,"v","@@@@")) { self.failed=YES; self.message=@"当前版本的分类读取接口不可用"; [self render]; return; }
    NSMutableDictionary *checkpoint=[NSMutableDictionary new];
    for (NSString *key in @[@"cursor",@"hasMore"]) { id v=DY778Read(self.reader,key); if (v) checkpoint[key]=v; } self.checkpoint=checkpoint;
    self.waiting=YES; self.waitingAt=CACurrentMediaTime(); self.message=@"正在读取收藏分类…"; [self render]; NSUInteger generation=++self.generation;
    __weak typeof(self) weakSelf=self; id reader=self.reader;
    self.request=[DY778ListNativeRequest account:self.account target:nil model:NSClassFromString(@"AWEProfileFavoriteCollectsListResponseModel") invoke:^{
        ((void (*)(id,SEL,id,id,id,id))objc_msgSend)(reader,NSSelectorFromString(name),nil,nil,nil,^{ });
    } completion:^(id response,NSError *error) {
        DY778ListFolderViewController *c=weakSelf; if (!c || generation!=c.generation) return;
        c.waiting=NO; c.request=nil;
        if (error) { c.failed=YES; c.message=DY778ListVerificationVisible() ? @"检测到抖音验证，分类目录读取已暂停；完成验证后可继续" : @"分类目录读取请求未成功，已读内容保留；请检查网络后重试"; [c render]; return; }
        NSArray *items=DY778Read(response,@"collectsInfoData") ?: DY778Read(response,@"favoriteFolderList"); NSNumber *more=DY778ListMore(response);
        if (![items isKindOfClass:NSArray.class] || !more) { c.failed=YES; c.message=@"分类数据暂不可用，已保留已读分类"; [c render]; return; }
        BOOL incomplete=NO;
        for (id folder in items) {
            NSString *fid=DY778ListID(DY778Read(folder,@"favoriteFolderID"));
            NSString *author=DY778ListID(DY778Read(folder,@"authorID"));
            if (author && ![author isEqual:c.account]) continue;
            if (fid && [c.seen containsObject:fid]) continue;
            if (!fid || c.folders.count>=2000) { incomplete=YES; continue; }
            [c.seen addObject:fid]; [c.folders addObject:folder];
            if (c.allFolders) [c.selectedIDs addObject:fid];
        }
        NSString *cursor=DY778Identifier(DY778Read(response,@"cursor"));
        c.more=more.boolValue || incomplete; c.pages++;
        if (incomplete || (c.more && (!cursor.length || [c.cursors containsObject:cursor] || c.pages>=100 || c.folders.count>=2000))) {
            c.failed=YES; c.message=@"已读分类可使用，后续分页暂未完成";
        } else { if (cursor) [c.cursors addObject:cursor]; c.first=NO; c.message=c.more ? [NSString stringWithFormat:@"已读取 %lu 个文件夹，继续读取中…",(unsigned long)c.folders.count] : [NSString stringWithFormat:@"已读取 %lu 个文件夹 · 点击勾选需要清理的分类",(unsigned long)c.folders.count]; }
        c.nextAt=CACurrentMediaTime()+1.5; [c render];
    }];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 2; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return section==0 ? 2 : self.folders.count; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section { return section==0 ? @"清理范围" : @"按收藏文件夹选择"; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return section==0 ? @"全部包含所有作品收藏；未分类仅包含未放入任何文件夹的作品。全选文件夹不包含未分类作品。" : @"可多选。清理会取消作品收藏，同时从其他收藏位置移除；文件夹保留。读取所选范围并去重后再批量处理。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell=[tableView dequeueReusableCellWithIdentifier:@"folder"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"folder"];
    cell.backgroundColor=DY778CardBackground(); cell.textLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody]; cell.textLabel.numberOfLines=2;
    cell.textLabel.adjustsFontForContentSizeCategory=YES; cell.textLabel.textColor=UIColor.labelColor;
    cell.detailTextLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleCaption1]; cell.detailTextLabel.numberOfLines=0; cell.detailTextLabel.adjustsFontForContentSizeCategory=YES; cell.detailTextLabel.textColor=UIColor.secondaryLabelColor;
    cell.accessoryView=nil; NSString *privacyText=@"";
    BOOL chosen=indexPath.row==0 ? self.allWorks : self.unclassified;
    if (!indexPath.section) {
        cell.textLabel.text=indexPath.row==0 ? @"全部" : @"未分类";
        cell.detailTextLabel.text=indexPath.row==0 ? @"所有作品收藏，含文件夹内及未分类作品" : @"仅清理未加入任何收藏文件夹的作品";
    }
    else {
        id folder=self.folders[indexPath.row]; NSString *fid=DY778ListID(DY778Read(folder,@"favoriteFolderID")); chosen=[self.selectedIDs containsObject:fid];
        id name=DY778Read(folder,@"favoriteFolderName"); cell.textLabel.text=[name isKindOfClass:NSString.class] ? name : @"未命名收藏夹";
        id privacy=DY778Read(folder,@"isSecret");
        if ([privacy isKindOfClass:NSNumber.class]) {
            BOOL secret=[privacy boolValue]; privacyText=secret ? @"私密" : @"公开";
            DY778ListFolderPrivacyBadge *badge=[DY778ListFolderPrivacyBadge new]; badge.text=privacyText;
            badge.font=[[UIFontMetrics metricsForTextStyle:UIFontTextStyleCaption1] scaledFontForFont:[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold]];
            badge.adjustsFontForContentSizeCategory=YES; badge.textAlignment=NSTextAlignmentCenter;
            badge.textColor=secret ? UIColor.systemOrangeColor : UIColor.systemBlueColor;
            badge.backgroundColor=[badge.textColor colorWithAlphaComponent:.14]; badge.clipsToBounds=YES;
            [badge sizeToFit]; cell.accessoryView=badge;
        }
        NSString *count=DY778Identifier(DY778Read(folder,@"totalItemsNumber"));
        cell.detailTextLabel.text=count.length ? [NSString stringWithFormat:@"%@ 项",count] : @"作品数量待核对";
    }
    cell.imageView.image=DY778MenuIcon(chosen ? @"checkmark.circle.fill" : @"circle"); cell.imageView.tintColor=chosen ? UIColor.systemRedColor : UIColor.tertiaryLabelColor;
    cell.accessoryType=UITableViewCellAccessoryNone;
    cell.accessibilityTraits=UIAccessibilityTraitButton | (chosen ? UIAccessibilityTraitSelected : 0);
    cell.accessibilityLabel=[NSString stringWithFormat:@"%@，%@，%@",cell.textLabel.text,privacyText.length ? [NSString stringWithFormat:@"%@，%@",cell.detailTextLabel.text,privacyText] : cell.detailTextLabel.text,chosen ? @"已选择" : @"未选择"];
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if ([DY778ListCollectionTaskState()[@"active"] boolValue] || ![self.account isEqual:DY778CurrentAccountID()]) return;
    self.resultMessage=nil; self.allFolders=NO;
    if (!indexPath.section) {
        if (indexPath.row==0) { self.allWorks=!self.allWorks; self.unclassified=NO; }
        else { self.unclassified=!self.unclassified; self.allWorks=NO; }
        [self.selectedIDs removeAllObjects];
    } else {
        self.allWorks=NO; self.unclassified=NO; NSString *fid=DY778ListID(DY778Read(self.folders[indexPath.row],@"favoriteFolderID"));
        if ([self.selectedIDs containsObject:fid]) [self.selectedIDs removeObject:fid]; else if (fid) [self.selectedIDs addObject:fid];
    }
    [self render];
}
- (void)selectAll {
    if ([DY778ListCollectionTaskState()[@"active"] boolValue] || ![self.account isEqual:DY778CurrentAccountID()]) return;
    BOOL all=self.allFolders || (!self.allWorks && self.selectedIDs.count==self.folders.count);
    self.allWorks=NO; self.unclassified=NO; self.allFolders=!all; self.resultMessage=nil; [self.selectedIDs removeAllObjects];
    if (!all) for (id folder in self.folders) { NSString *fid=DY778ListID(DY778Read(folder,@"favoriteFolderID")); if (fid) [self.selectedIDs addObject:fid]; }
    [self render];
}
- (void)taskTapped {
    if ([DY778ListCollectionTaskState()[@"active"] boolValue]) DY778ListShowClearTask(self);
    else if (self.waiting && CACurrentMediaTime()-self.waitingAt>=30) {
        self.generation++; [self.request cancel]; self.request=nil; self.waiting=NO; self.failed=YES;
        self.message=@"分类读取已暂停，可选择已读文件夹或继续读取"; [self render];
    } else [self resume];
}
- (void)clearTapped {
    if ([DY778ListCollectionTaskState()[@"active"] boolValue]) { DY778ListStopCollectionClear(); return; }
    if (!self.clearButton.enabled || ![self.account isEqual:DY778CurrentAccountID()]) return;
    NSMutableArray *selected=[NSMutableArray new];
    for (id folder in self.folders) if ([self.selectedIDs containsObject:DY778ListID(DY778Read(folder,@"favoriteFolderID"))]) [selected addObject:folder];
    DY778ListCollectionScope collectionScope=self.allWorks ? DY778ListCollectionAll : self.unclassified ? DY778ListCollectionUnclassified : DY778ListCollectionFolders;
    if (self.unclassified) { if (self.more || self.failed) return; selected=[self.folders mutableCopy]; }
    NSString *account=self.account;
    NSString *scope=self.allWorks ? @"全部作品收藏（包含未分类作品）" : self.unclassified ? @"未分类的作品收藏" : [NSString stringWithFormat:@"选中的 %lu 个收藏文件夹",(unsigned long)selected.count];
    NSString *message=[NSString stringWithFormat:@"将读取%@，去重后批量取消作品收藏。不会删除文件夹，作品也会从其他收藏位置移除，此操作不能一键撤销。\n\n单次最多读取30000项，超出或读取中断会暂停，由你决定继续还是仅清理已读范围。\n\n进度保留在当前页面，也可以返回抖音浏览；退后台、切账号或关闭功能会停止。",scope];
    if (self.unclassified) message=[@"先核对全部收藏文件夹，再筛选未分类作品。核对不完整时会暂停，期间请勿调整收藏分类。\n\n" stringByAppendingString:message];
    __weak typeof(self) weakSelf=self;
    DY778Confirm(self,@"清理选中收藏？",message,@"确认清理",YES,^{
        DY778ListFolderViewController *c=weakSelf;
        if (!c || ![account isEqual:DY778CurrentAccountID()] || [DY778ListCollectionTaskState()[@"active"] boolValue]) return;
        c.generation++; [c.request cancel]; c.request=nil; c.waiting=NO; c.resultMessage=nil;
        if (!DY778ListStartCollectionClear(selected,collectionScope,c)) [c render];
    });
}
@end
UIViewController *DY778ListFoldersController(void) { return [DY778ListFolderViewController new]; }
