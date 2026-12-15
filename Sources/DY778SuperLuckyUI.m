// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778SuperLuckyUI.h"
#import "DY778SuperLucky.h"
#import "DY778Core.h"
#import <QuartzCore/QuartzCore.h>
DY778SLRecords *DY778SLRecordStore(void) {
    static DY778SLRecords *store; static dispatch_once_t once;
    dispatch_once(&once,^{ store=[[DY778SLRecords alloc] initWithDefaults:DY778Preferences()]; }); return store;
}
static UILabel *SLUILabel(UIFontTextStyle style,UIColor *color) {
    UILabel *label=[UILabel new]; label.font=[UIFont preferredFontForTextStyle:style]; label.numberOfLines=0;
    label.adjustsFontForContentSizeCategory=YES; label.textColor=color; return label;
}
static UIView *SLUIBlock(UILabel *label,NSString *symbol,UIColor *color) {
    UIView *box=[UIView new]; box.backgroundColor=[color colorWithAlphaComponent:.10]; box.layer.cornerRadius=14;
    UIImageView *icon=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol]]; icon.tintColor=color;
    icon.contentMode=UIViewContentModeScaleAspectFit; icon.translatesAutoresizingMaskIntoConstraints=NO; label.translatesAutoresizingMaskIntoConstraints=NO;
    [box addSubview:icon]; [box addSubview:label];
    [NSLayoutConstraint activateConstraints:@[[icon.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:12],
        [icon.topAnchor constraintEqualToAnchor:box.topAnchor constant:14],[icon.widthAnchor constraintEqualToConstant:20],[icon.heightAnchor constraintEqualToConstant:22],
        [label.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:10],[label.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-12],
        [label.topAnchor constraintEqualToAnchor:box.topAnchor constant:12],[label.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-12],
        [box.heightAnchor constraintGreaterThanOrEqualToConstant:48]]]; return box;
}
@interface DY778SLPanel ()
@property(nonatomic,strong) UILabel *roomLabel,*prizeLabel,*infoLabel,*clockLabel,*conditionsLabel,*stateLabel;
@property(nonatomic,strong) UIImageView *stateIcon;
@end
@implementation DY778SLPanel
- (void)viewDidLoad {
    [super viewDidLoad]; self.overrideUserInterfaceStyle=DY778InterfaceStyle();
    self.view.backgroundColor=[UIColor colorWithWhite:0 alpha:.38]; self.view.accessibilityViewIsModal=YES;
    UIView *card=[UIView new]; card.translatesAutoresizingMaskIntoConstraints=NO; card.backgroundColor=DY778Background();
    card.layer.cornerRadius=24; card.layer.cornerCurve=kCACornerCurveContinuous; card.clipsToBounds=YES; [self.view addSubview:card];
    UIScrollView *scroll=[UIScrollView new]; scroll.translatesAutoresizingMaskIntoConstraints=NO; scroll.alwaysBounceVertical=NO; [card addSubview:scroll];
    UIStackView *body=[UIStackView new]; body.axis=UILayoutConstraintAxisVertical; body.spacing=12; body.translatesAutoresizingMaskIntoConstraints=NO; [scroll addSubview:body];
    _roomLabel=SLUILabel(UIFontTextStyleSubheadline,UIColor.secondaryLabelColor); _roomLabel.textAlignment=NSTextAlignmentCenter;
    _prizeLabel=SLUILabel(UIFontTextStyleHeadline,UIColor.labelColor); _prizeLabel.textAlignment=NSTextAlignmentCenter;
    _prizeLabel.accessibilityTraits|=UIAccessibilityTraitHeader;
    _infoLabel=SLUILabel(UIFontTextStyleSubheadline,UIColor.systemOrangeColor); _infoLabel.textAlignment=NSTextAlignmentCenter;
    _clockLabel=SLUILabel(UIFontTextStyleTitle3,DY778Accent()); _clockLabel.textAlignment=NSTextAlignmentCenter;
    _clockLabel.font=[[UIFontMetrics metricsForTextStyle:UIFontTextStyleTitle3] scaledFontForFont:[UIFont monospacedDigitSystemFontOfSize:21 weight:UIFontWeightSemibold] maximumPointSize:28];
    for (UIView *label in @[_roomLabel,_prizeLabel,_infoLabel,_clockLabel]) [body addArrangedSubview:label];
    UILabel *heading=SLUILabel(UIFontTextStyleCaption1,UIColor.secondaryLabelColor); heading.text=@"参与条件"; heading.accessibilityTraits|=UIAccessibilityTraitHeader; [body addArrangedSubview:heading];
    _conditionsLabel=SLUILabel(UIFontTextStyleSubheadline,UIColor.labelColor); [body addArrangedSubview:SLUIBlock(_conditionsLabel,@"text.bubble",UIColor.systemBlueColor)];
    _stateLabel=SLUILabel(UIFontTextStyleSubheadline,UIColor.labelColor);
    UIView *stateBox=SLUIBlock(_stateLabel,@"clock",DY778Accent()); _stateIcon=(UIImageView *)stateBox.subviews.firstObject; [body addArrangedSubview:stateBox];
    UILabel *footnote=SLUILabel(UIFontTextStyleFootnote,UIColor.secondaryLabelColor); footnote.text=@"关闭弹窗不影响自动参与。报名确认不代表中奖，开奖与领取请点按直播间原有福袋入口查看。"; [body addArrangedSubview:footnote];
    UIButton *close=[UIButton buttonWithType:UIButtonTypeSystem]; close.translatesAutoresizingMaskIntoConstraints=NO;
    [close setImage:[UIImage systemImageNamed:@"xmark.circle.fill"] forState:UIControlStateNormal]; close.tintColor=UIColor.secondaryLabelColor; close.accessibilityLabel=@"关闭超级福袋助手";
    [close addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside]; [card addSubview:close];
    NSLayoutConstraint *width=[card.widthAnchor constraintEqualToConstant:360]; width.priority=999;
    NSLayoutConstraint *height=[scroll.heightAnchor constraintEqualToAnchor:body.heightAnchor]; height.priority=749;
    [NSLayoutConstraint activateConstraints:@[width,height,[card.widthAnchor constraintLessThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.widthAnchor constant:-32],
        [card.centerXAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerXAnchor],[card.centerYAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerYAnchor],
        [card.topAnchor constraintGreaterThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:12],[card.bottomAnchor constraintLessThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-12],
        [scroll.topAnchor constraintEqualToAnchor:card.topAnchor constant:40],[scroll.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:18],[scroll.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-18],
        [scroll.heightAnchor constraintGreaterThanOrEqualToConstant:44],
        [body.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor],[body.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor],
        [body.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor],[body.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor],[body.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-18],
        [close.topAnchor constraintEqualToAnchor:card.topAnchor constant:2],[close.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:2],[close.widthAnchor constraintEqualToConstant:44],[close.heightAnchor constraintEqualToConstant:44]]];
    [self refresh];
}
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification,_prizeLabel); }
- (void)viewDidDisappear:(BOOL)animated { [super viewDidDisappear:animated]; if (!self.presentingViewController && self.dismissed) self.dismissed(); }
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)refresh {
    if (!self.isViewLoaded) return;
    NSDictionary *display=self.snapshotProvider ? self.snapshotProvider() : @{}, *summary=DY778SLSummary(display[@"snapshot"] ?: @{});
    _roomLabel.text=display[@"roomTitle"] ?: @"当前直播间"; _prizeLabel.text=summary[@"title"];
    _infoLabel.text=[summary[@"information"] componentsJoinedByString:@" · "]; _infoLabel.hidden=!_infoLabel.text.length;
    _clockLabel.text=summary[@"countdown"];
    _conditionsLabel.text=[summary[@"conditions"] count] ? [summary[@"conditions"] componentsJoinedByString:@"\n\n"] : @"等待本轮详情；未确认的条件不会自动处理。";
    BOOL confirmed=[summary[@"confirmed"] boolValue];
    _stateLabel.text=confirmed ? @"已确认参与 · 请留在直播间等待开奖" : [summary[@"message"] length] ? summary[@"message"] : @"开启助手后，将自动读取当前直播间活动。";
    _stateLabel.textColor=confirmed ? UIColor.systemGreenColor : UIColor.labelColor;
    _stateIcon.image=[UIImage systemImageNamed:confirmed ? @"checkmark.circle.fill" : @"clock"]; _stateIcon.tintColor=confirmed ? UIColor.systemGreenColor : DY778Accent();
}
@end
@interface DY778SLHistoryController : UITableViewController
@property(nonatomic,copy) NSArray *items;
@property(nonatomic,copy) NSString *account;
@property(nonatomic,strong) NSTimer *accountTimer;
@end
@implementation DY778SLHistoryController
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title=@"超级福袋记录"; DY778StyleController(self); self.tableView.rowHeight=UITableViewAutomaticDimension; self.tableView.estimatedRowHeight=88;
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"清空" style:UIBarButtonItemStylePlain target:self action:@selector(clear)]; [self reload];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated]; [self reload]; __weak typeof(self) weakSelf=self;
    [_accountTimer invalidate]; _accountTimer=[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(__unused NSTimer *timer){
        if (![weakSelf.account isEqual:DY778CurrentAccountID() ?: @""]) { [weakSelf.presentedViewController dismissViewControllerAnimated:NO completion:nil]; [weakSelf reload]; }
    }];
}
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (!self.presentedViewController || self.isBeingDismissed || self.navigationController.isBeingDismissed) { [_accountTimer invalidate]; _accountTimer=nil; }
}
- (void)dealloc { [_accountTimer invalidate]; }
- (void)reload {
    _account=DY778CurrentAccountID() ?: @""; _items=[DY778SLRecordStore() recordsForAccount:_account]; [self.tableView reloadData];
    self.navigationItem.rightBarButtonItem.enabled=_items.count>0;
    UILabel *empty=SLUILabel(UIFontTextStyleBody,UIColor.secondaryLabelColor); empty.textAlignment=NSTextAlignmentCenter; empty.text=@"暂无超级福袋记录\n参与或跳过活动后会显示在这里";
    self.tableView.backgroundView=_items.count ? nil : empty;
}
- (NSString *)dateText:(id)value {
    if (![value isKindOfClass:NSNumber.class]) return @"";
    NSDateFormatter *formatter=[NSDateFormatter new]; formatter.dateFormat=@"MM-dd HH:mm:ss"; return [formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:[value doubleValue]]];
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return _items.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)index {
    NSDictionary *row=_items[index.row]; UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.text=row[@"title"]; cell.textLabel.numberOfLines=0; cell.detailTextLabel.numberOfLines=0;
    cell.detailTextLabel.text=[NSString stringWithFormat:@"%@ · %@\n%@",[self dateText:row[@"updated"]],row[@"roomTitle"] ?: @"直播间",row[@"message"] ?: @""];
    cell.imageView.image=[UIImage systemImageNamed:[row[@"confirmed"] boolValue] ? @"checkmark.seal.fill" : @"gift.circle"];
    cell.imageView.tintColor=[row[@"confirmed"] boolValue] ? UIColor.systemGreenColor : DY778Accent(); cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator; return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)index {
    [tableView deselectRowAtIndexPath:index animated:YES]; if (![_account isEqual:DY778CurrentAccountID() ?: @""]) { [self reload]; return; }
    NSDictionary *row=_items[index.row]; NSMutableString *body=[NSMutableString stringWithFormat:@"%@\n\n参与条件\n%@\n\n处理记录\n",row[@"roomTitle"] ?: @"直播间",[row[@"conditions"] componentsJoinedByString:@"\n"] ?: @"未记录"];
    for (NSDictionary *event in row[@"events"]) [body appendFormat:@"%@  %@\n",[self dateText:event[@"time"]],event[@"message"] ?: @""];
    [body appendString:@"\n这是历史记录，不会再次发送评论或报名。报名确认不代表中奖，开奖与领取请查看官方界面。"];
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:row[@"title"] message:body preferredStyle:UIAlertControllerStyleAlert]; [alert addAction:[UIAlertAction actionWithTitle:@"关闭" style:UIAlertActionStyleCancel handler:nil]]; [self presentViewController:alert animated:YES completion:nil];
}
- (void)clear {
    NSString *account=[_account copy]; __weak typeof(self) weakSelf=self;
    DY778Confirm(self,@"清空超级福袋记录",@"仅清空当前账号的历史记录，不影响本轮参与和操作去重。",@"清空",YES,^{
        if (![account isEqual:DY778CurrentAccountID() ?: @""]) { [weakSelf reload]; return; }
        [DY778SLRecordStore() clearAccount:account]; [weakSelf reload];
    });
}
@end
void DY778PresentSuperLuckyHistory(UIViewController *source) { DY778PresentController(source,[DY778SLHistoryController new]); }
