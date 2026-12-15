// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveAnalysisAppearance.h"
#import "DY778LiveAnalysisViews.h"
#import <QuartzCore/QuartzCore.h>

NSString *const DY778LAPanelPreferenceKey=@"liveAnalysis.appearance";
static char LAContentScaleKey;
DY778LAPanelStyle DY778LAPanelReadStyle(id value) {
    DY778LAPanelStyle s=DY778LAPanelDefault();
    if (![value isKindOfClass:NSDictionary.class]) return s;
    double *fields[]={&s.width,&s.height,&s.opacity,&s.radius,&s.dim};
    NSArray *keys=@[@"width",@"height",@"opacity",@"radius",@"dim"];
    for (NSUInteger i=0;i<keys.count;i++) if ([value[keys[i]] isKindOfClass:NSNumber.class]) *fields[i]=[value[keys[i]] doubleValue];
    if ([value[@"draggable"] isKindOfClass:NSNumber.class]) s.draggable=[value[@"draggable"] boolValue];
    return DY778LAPanelNormalize(s);
}
NSDictionary *DY778LAPanelStoreStyle(DY778LAPanelStyle style) {
    DY778LAPanelStyle s=DY778LAPanelNormalize(style);
    return @{@"width":@(s.width),@"height":@(s.height),@"opacity":@(s.opacity),@"radius":@(s.radius),@"dim":@(s.dim),@"draggable":@(s.draggable)};
}
CGFloat DY778LAPanelContentScale(UIView *view) {
    for (UIView *v=view;v;v=v.superview) {
        NSNumber *scale=objc_getAssociatedObject(v,&LAContentScaleKey);
        if (scale) return MAX(.5,MIN(1,scale.doubleValue));
    }
    return 1;
}
@interface DY778LAPanelCanvas () <UIGestureRecognizerDelegate>
@property(nonatomic,strong) UIView *card,*content,*handle;
@property(nonatomic,strong) UIButton *outside;
@property(nonatomic,strong) UIPanGestureRecognizer *drag;
@property(nonatomic) CGPoint dragOrigin,dragPosition;
@property(nonatomic) CGRect dragSafe;
@property(nonatomic) CGFloat lastScale;
@end
@implementation DY778LAPanelCanvas
- (instancetype)initWithContent:(UIView *)content {
    if ((self=[super initWithFrame:CGRectZero])) {
        _style=DY778LAPanelDefault(); _normalizedPosition=CGPointMake(.5,.5);
        self.backgroundColor=UIColor.clearColor;
        _outside=[UIButton buttonWithType:UIButtonTypeCustom]; _outside.isAccessibilityElement=NO;
        [_outside addTarget:self action:@selector(outsideTapped) forControlEvents:UIControlEventTouchUpInside]; [self addSubview:_outside];
        _card=[UIView new]; _card.backgroundColor=DY778CardBackground(); _card.clipsToBounds=YES;
        _card.layer.cornerCurve=kCACornerCurveContinuous; [self addSubview:_card];
        _content=content; [_card addSubview:content];
        _handle=[UIView new]; _handle.backgroundColor=[UIColor.secondaryLabelColor colorWithAlphaComponent:.4];
        _handle.layer.cornerRadius=2; _handle.userInteractionEnabled=NO; [_card addSubview:_handle];
        _drag=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragPanel:)];
        _drag.maximumNumberOfTouches=1; _drag.delegate=self; [_card addGestureRecognizer:_drag];
    } return self;
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous]; self.card.backgroundColor=DY778CardBackground(); [self setNeedsLayout];
}
- (void)setStyle:(DY778LAPanelStyle)style { _style=DY778LAPanelNormalize(style); self.drag.enabled=_style.draggable; [self setNeedsLayout]; }
- (void)setNormalizedPosition:(CGPoint)position {
    _normalizedPosition=CGPointMake(DY778LAPanelClamp(position.x,0,1,.5),DY778LAPanelClamp(position.y,0,1,.5)); [self setNeedsLayout];
}
- (CGRect)safeBounds { return UIEdgeInsetsInsetRect(self.bounds,self.safeAreaInsets); }
- (void)layoutSubviews {
    [super layoutSubviews]; self.outside.frame=self.bounds;
    self.outside.backgroundColor=[UIColor colorWithWhite:0 alpha:self.style.dim];
    CGRect safe=[self safeBounds];
    DY778LAPanelGeometry g=DY778LAPanelLayout(safe.size.width,safe.size.height,self.style,self.normalizedPosition.x,self.normalizedPosition.y,
        UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory));
    self.card.hidden=!g.valid; if (!g.valid) return;
    self.card.frame=CGRectMake(safe.origin.x+g.x,safe.origin.y+g.y,g.width,g.height);
    self.card.layer.cornerRadius=MIN(self.style.radius,MIN(g.width,g.height)/2); self.card.alpha=self.style.opacity;
    CGFloat grip=self.style.draggable ? 14 : 0;
    self.handle.hidden=!self.style.draggable; self.handle.frame=CGRectMake((g.width-32)/2,5,32,3);
    if (fabs(self.lastScale-g.scale)>.0001) {
        objc_setAssociatedObject(self.content,&LAContentScaleKey,@(g.scale),OBJC_ASSOCIATION_RETAIN_NONATOMIC); self.lastScale=g.scale;

        NSMutableArray<UIView *> *pending=[NSMutableArray arrayWithObject:self.content];
        while (pending.count) {
            UIView *view=pending.lastObject; [pending removeLastObject];
            if ([view isKindOfClass:UIControl.class]) [view setNeedsLayout];
            [pending addObjectsFromArray:view.subviews];
        }
    }

    self.content.bounds=CGRectMake(0,0,g.width/g.scale,(g.height-grip)/g.scale);
    self.content.center=CGPointMake(g.width/2,grip+(g.height-grip)/2);
    self.content.transform=CGAffineTransformMakeScale(g.scale,g.scale);
    [self.content setNeedsLayout];
}
- (void)outsideTapped { if (self.outsideAction) self.outsideAction(); }
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    if (!self.style.draggable) return NO;
    CGPoint p=[touch locationInView:self.card]; if (p.y>96 || p.y<0) return NO;
    for (UIView *v=touch.view;v && v!=self.card;v=v.superview)
        if ([v isKindOfClass:UIControl.class] || [v isKindOfClass:UIScrollView.class]) return NO;
    return gesture==self.drag;
}
- (void)dragPanel:(UIPanGestureRecognizer *)gesture {
    if (gesture.state==UIGestureRecognizerStateBegan) {
        self.dragOrigin=self.card.frame.origin; self.dragPosition=self.normalizedPosition; self.dragSafe=[self safeBounds];
    }
    if (!CGRectEqualToRect(self.dragSafe,[self safeBounds])) { gesture.enabled=NO; gesture.enabled=self.style.draggable; return; }
    if (gesture.state==UIGestureRecognizerStateChanged || gesture.state==UIGestureRecognizerStateEnded) {
        CGPoint delta=[gesture translationInView:self]; CGRect safe=[self safeBounds];
        self.normalizedPosition=CGPointMake(DY778LAPanelPosition(self.dragOrigin.x+delta.x-safe.origin.x,safe.size.width,self.card.bounds.size.width),
            DY778LAPanelPosition(self.dragOrigin.y+delta.y-safe.origin.y,safe.size.height,self.card.bounds.size.height));
        [self layoutIfNeeded];
        if (gesture.state==UIGestureRecognizerStateEnded && self.positionChanged) self.positionChanged(self.normalizedPosition);
    } else if (gesture.state==UIGestureRecognizerStateCancelled || gesture.state==UIGestureRecognizerStateFailed) self.normalizedPosition=self.dragPosition;
}
@end

@interface DY778LAAppearanceSample : DY778LAPage @end
@implementation DY778LAAppearanceSample
- (void)viewDidLoad {
    [super viewDidLoad]; self.heading.text=@"直播数据分析"; self.subtitle.text=@"样式预览 · 示例数据";
    [self.actions addArrangedSubview:DY778LAPill(@"全部刷新",@"arrow.clockwise",nil,nil,NULL)]; [self addCloseAction];
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return 2; }
- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section { return DY778LASection(@"当前主播",@"antenna.radiowaves.left.and.right",nil); }
- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section { return 44; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    DY778LAAnchorCell *cell=[[DY778LAAnchorCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    [cell bind:@{@"key":@"appearance-preview",@"name":path.row ? @"人气榜示例主播" : @"当前主播",@"rank":@"1",@"handle":@"preview",@"live":@YES,
        @"online":@"2399",@"newFollowers":@"117",@"help":@"6",@"total":@"10000",@"likes":@"11000",@"avatarURLs":@[]}
        current:path.row==0 rankLoading:NO roomLoading:NO]; return cell;
}
@end
@interface DY778LAAppearanceEditor : UITableViewController
@property(nonatomic) DY778LAPanelStyle draft;
@property(nonatomic,strong) DY778LAAppearanceSample *sample;
@property(nonatomic,strong) DY778LAPanelCanvas *preview;
@property(nonatomic,strong) UIView *previewHost,*previewShade;
@property(nonatomic,strong) NSArray<UISlider *> *sliders;
@property(nonatomic,strong) NSArray<UILabel *> *labels;
@property(nonatomic,strong) UISwitch *dragSwitch;
@property(nonatomic) BOOL saved,resetPositions;
@end
@implementation DY778LAAppearanceEditor
- (instancetype)init {
    if ((self=[super initWithStyle:UITableViewStyleInsetGrouped])) {
        self.title=@"直播数据弹窗样式"; _draft=DY778LAPanelReadStyle([DY778Preferences() objectForKey:DY778LAPanelPreferenceKey]);
    } return self;
}
- (void)viewDidLoad {
    [super viewDidLoad]; DY778StyleController(self); self.tableView.backgroundColor=DY778Background();
    self.tableView.rowHeight=UITableViewAutomaticDimension; self.tableView.estimatedRowHeight=90;
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"保存" style:UIBarButtonItemStyleDone target:self action:@selector(save)];
    self.sample=[DY778LAAppearanceSample new]; [self addChildViewController:self.sample];
    self.preview=[[DY778LAPanelCanvas alloc] initWithContent:self.sample.view]; [self.sample didMoveToParentViewController:self];
    self.sample.view.userInteractionEnabled=NO; self.preview.userInteractionEnabled=NO;
    self.previewHost=[UIView new]; self.previewHost.backgroundColor=UIColor.secondarySystemBackgroundColor; self.previewHost.clipsToBounds=YES; self.previewHost.layer.cornerRadius=16;

    self.preview.outside.hidden=YES;
    self.previewShade=[UIView new]; self.previewShade.userInteractionEnabled=NO;
    self.previewShade.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    [self.previewHost addSubview:self.previewShade];
    [self.previewHost addSubview:self.preview];
    NSMutableArray *sliders=[NSMutableArray new],*labels=[NSMutableArray new];
    double minima[]={.78,.65,.65,0,0},maxima[]={1.25,1.25,1,36,.6};
    NSArray *names=@[@"弹窗宽度",@"弹窗高度",@"弹窗不透明度",@"弹窗圆角",@"背景遮罩"];
    for (NSUInteger i=0;i<5;i++) {
        UISlider *s=[UISlider new]; s.minimumValue=minima[i]; s.maximumValue=maxima[i]; s.tag=i; s.accessibilityLabel=names[i];
        [s addTarget:self action:@selector(change:) forControlEvents:UIControlEventValueChanged]; [sliders addObject:s];
        UILabel *l=[UILabel new]; l.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody]; l.adjustsFontForContentSizeCategory=YES; l.textColor=UIColor.labelColor; l.numberOfLines=0; [labels addObject:l];
    }
    self.sliders=sliders; self.labels=labels; self.dragSwitch=[UISwitch new];
    [self.dragSwitch addTarget:self action:@selector(change:) forControlEvents:UIControlEventValueChanged]; [self refreshPreview];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; DY778StyleController(self); }
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];

    CGSize screen=self.view.window.bounds.size; if (screen.width<1 || screen.height<1) screen=CGSizeMake(390,760);
    self.previewShade.frame=self.previewHost.bounds;
    double factor=MIN(self.previewHost.bounds.size.width/screen.width,self.previewHost.bounds.size.height/screen.height);
    self.preview.bounds=CGRectMake(0,0,screen.width,screen.height);
    self.preview.center=CGPointMake(self.previewHost.bounds.size.width/2,self.previewHost.bounds.size.height/2);
    self.preview.transform=CGAffineTransformMakeScale(factor,factor); [self.preview setNeedsLayout];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 4; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return section==1 ? 5 : section==3 ? 2 : 1; }
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section { return @[@"实时预览",@"大小与外观",@"移动",@""][section]; }
- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
    if (section==0) return @"缩略显示实际弹窗布局，数据为示例，不发起查询。";
    if (section==1) return @"缩小宽度时内容同步缩放，列表仍可滚动；辅助功能大字体保留原字号。保存后生效，返回放弃本次修改。";
    if (section==2) return @"拖动弹窗顶部空白处或横条，横竖屏位置分别记忆；列表区域仍用于滚动。";
    return nil;
}
- (CGFloat)tableView:(UITableView *)table heightForRowAtIndexPath:(NSIndexPath *)path { return path.section==0 ? 290 : UITableViewAutomaticDimension; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.backgroundColor=DY778CardBackground(); cell.selectionStyle=UITableViewCellSelectionStyleNone; cell.textLabel.numberOfLines=0;
    cell.textLabel.adjustsFontForContentSizeCategory=YES;
    if (path.section==2) { cell.textLabel.text=@"允许拖动弹窗"; cell.accessoryView=self.dragSwitch; return cell; }
    if (path.section==3) {
        cell.textLabel.text=path.row==0 ? @"恢复默认样式" : self.resetPositions ? @"保存时恢复居中位置" : @"恢复弹窗居中位置";
        cell.textLabel.textColor=DY778Accent(); cell.selectionStyle=UITableViewCellSelectionStyleDefault; return cell;
    }
    UIView *body=path.section==0 ? self.previewHost : self.sliders[path.row]; body.translatesAutoresizingMaskIntoConstraints=NO;
    [cell.contentView addSubview:body];
    NSLayoutYAxisAnchor *top=cell.contentView.topAnchor;
    if (path.section==1) {
        UILabel *label=self.labels[path.row]; label.translatesAutoresizingMaskIntoConstraints=NO; [cell.contentView addSubview:label];
        [NSLayoutConstraint activateConstraints:@[[label.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:16],
            [label.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-16],[label.topAnchor constraintEqualToAnchor:top constant:12]]]; top=label.bottomAnchor;
    }
    [NSLayoutConstraint activateConstraints:@[[body.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:12],
        [body.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-12],[body.topAnchor constraintEqualToAnchor:top constant:12],
        [body.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-12]]]; return cell;
}
- (void)refreshPreview {
    DY778LAPanelStyle s=DY778LAPanelNormalize(self.draft); self.draft=s; self.preview.style=s;
    self.previewShade.backgroundColor=[UIColor colorWithWhite:0 alpha:s.dim];
    double values[]={s.width,s.height,s.opacity,s.radius,s.dim}; NSArray *names=@[@"宽度",@"高度",@"不透明度",@"圆角",@"背景遮罩"];
    for (NSUInteger i=0;i<5;i++) {
        self.sliders[i].value=values[i]; NSString *v=[NSString stringWithFormat:i==3 ? @"%.0f pt" : @"%.0f%%",i==3 ? values[i] : values[i]*100];
        self.labels[i].text=[NSString stringWithFormat:@"%@  %@",names[i],v]; self.sliders[i].accessibilityValue=v;
    }
    self.dragSwitch.on=s.draggable;
}
- (void)change:(UIControl *)sender {
    DY778LAPanelStyle s=self.draft;
    if (sender==self.dragSwitch) s.draggable=self.dragSwitch.on;
    else { double *fields[]={&s.width,&s.height,&s.opacity,&s.radius,&s.dim}; NSInteger i=sender.tag;
        if (i>=0 && i<5) *fields[i]=round(self.sliders[i].value*(i==3 ? 1 : 100))/(i==3 ? 1 : 100); }
    self.draft=s; [self refreshPreview];
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:YES]; if (path.section!=3) return;
    if (path.row==0) { self.draft=DY778LAPanelDefault(); [self refreshPreview]; }
    else { self.resetPositions=YES; [table reloadRowsAtIndexPaths:@[path] withRowAnimation:UITableViewRowAnimationNone]; }
}
- (void)save {
    if (self.saved) return; self.saved=YES;
    if (self.resetPositions) for (NSString *key in @[@"liveAnalysis.panelPosition.portrait",@"liveAnalysis.panelPosition.landscape"]) [DY778Preferences() removeObjectForKey:key];
    DY778Set(DY778LAPanelPreferenceKey,DY778LAPanelStoreStyle(self.draft)); DY778SuccessToast(@"直播数据弹窗样式已保存");
    if (self.navigationController.viewControllers.count>1) [self.navigationController popViewControllerAnimated:YES];
    else [self.navigationController dismissViewControllerAnimated:YES completion:nil];
}
@end
UIViewController *DY778LiveAnalysisAppearanceController(void) { return [DY778LAAppearanceEditor new]; }
