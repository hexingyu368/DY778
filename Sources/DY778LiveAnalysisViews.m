// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveAnalysisScores.h"
#import "DY778LiveAnalysisViews.h"
#import "DY778LiveAnalysisDisplay.h"
#import "DY778LiveAnalysisAppearance.h"
#import "DY778Core.h"
#import "DY778Avatar.h"
#import "DY778LiveAnalysisModel.h"

static UILabel *LALabel(CGFloat size,UIFontWeight weight,UIColor *color,BOOL numeric) {
    size=MAX(9,size*.95);
    UILabel *l=[UILabel new]; UIFont *base=numeric ? [UIFont monospacedDigitSystemFontOfSize:size weight:weight] : [UIFont systemFontOfSize:size weight:weight];
    l.font=[[UIFontMetrics metricsForTextStyle:size>=16 ? UIFontTextStyleHeadline : UIFontTextStyleFootnote] scaledFontForFont:base];
    l.adjustsFontForContentSizeCategory=YES; l.textColor=color; return l;
}
static UIStackView *LAStack(NSArray *views,BOOL vertical,CGFloat spacing) {
    UIStackView *s=[[UIStackView alloc] initWithArrangedSubviews:views]; s.axis=vertical ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    s.spacing=spacing*.95; if (!vertical) s.alignment=UIStackViewAlignmentCenter; return s;
}
static void LAPin(UIView *child,UIView *parent,CGFloat side,CGFloat top,CGFloat bottom) {
    side*=.95; top*=.95; bottom*=.95;
    child.translatesAutoresizingMaskIntoConstraints=NO; [parent addSubview:child];
    [NSLayoutConstraint activateConstraints:@[[child.leadingAnchor constraintEqualToAnchor:parent.leadingAnchor constant:side],
        [child.trailingAnchor constraintEqualToAnchor:parent.trailingAnchor constant:-side], [child.topAnchor constraintEqualToAnchor:parent.topAnchor constant:top],
        [child.bottomAnchor constraintEqualToAnchor:parent.bottomAnchor constant:-bottom]]];
}
NSString *DY778LATimeLabel(id timestamp) {
    NSDate *date=[timestamp isKindOfClass:NSDate.class] ? timestamp : [timestamp doubleValue]>0 ? [NSDate dateWithTimeIntervalSince1970:[timestamp doubleValue]] : nil;
    if (!date) return @"";
    static NSDateFormatter *f; static dispatch_once_t once; dispatch_once(&once,^{ f=[NSDateFormatter new]; f.locale=[NSLocale localeWithLocaleIdentifier:@"zh_CN"]; f.timeZone=[NSTimeZone timeZoneWithName:@"Asia/Shanghai"]; f.dateFormat=@"HH:mm:ss"; }); return [f stringFromDate:date];
}

static void LASetAnimatedText(UILabel *label, NSString *text) {
    if ([label.text isEqual:text]) return;
    BOOL animated=label.window && label.text.length && !UIAccessibilityIsReduceMotionEnabled();
    if (animated) [UIView transitionWithView:label duration:.20 options:UIViewAnimationOptionTransitionCrossDissolve|UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction animations:^{ label.text=text; } completion:nil];
    else label.text=text;
}
static void LAPulse(UIView *view, BOOL loading) {
    NSString *key=@"dy778.loading";
    if (!loading || UIAccessibilityIsReduceMotionEnabled() || !view.window) { [view.layer removeAnimationForKey:key]; return; }
    if ([view.layer animationForKey:key]) return;
    CABasicAnimation *pulse=[CABasicAnimation animationWithKeyPath:@"opacity"];
    pulse.fromValue=@1; pulse.toValue=@.42; pulse.duration=.85; pulse.autoreverses=YES; pulse.repeatCount=HUGE_VALF;
    pulse.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [view.layer addAnimation:pulse forKey:key];
}
@interface DY778LAStateView ()
@property(nonatomic,strong) UILabel *titleLabel,*detailLabel;
@property(nonatomic,strong) UIActivityIndicatorView *spinner;
@property(nonatomic,strong) UIImageView *icon;
@property(nonatomic,strong) UIView *halo;
@property(nonatomic) BOOL loading;
- (instancetype)initCompact:(BOOL)compact;
@end
@implementation DY778LAStateView
- (instancetype)initWithFrame:(CGRect)frame { self=[self initCompact:NO]; if (self) self.frame=frame; return self; }
- (instancetype)initCompact:(BOOL)compact {
    if ((self=[super initWithFrame:CGRectZero])) {
        self.userInteractionEnabled=NO; self.isAccessibilityElement=YES; self.backgroundColor=UIColor.clearColor; self.opaque=NO;
        CGFloat size=compact ? 32 : 56;
        _halo=[UIView new]; _halo.backgroundColor=[DY778Accent() colorWithAlphaComponent:.10]; _halo.layer.cornerRadius=size/2;
        [_halo.widthAnchor constraintEqualToConstant:size].active=YES; [_halo.heightAnchor constraintEqualToConstant:size].active=YES;
        _spinner=[[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:compact ? UIActivityIndicatorViewStyleMedium : UIActivityIndicatorViewStyleLarge];
        _spinner.color=DY778Accent(); _spinner.hidesWhenStopped=YES;
        _icon=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"person.2"]]; _icon.tintColor=DY778Accent(); _icon.contentMode=UIViewContentModeScaleAspectFit;
        for (UIView *v in @[_spinner,_icon]) { v.translatesAutoresizingMaskIntoConstraints=NO; [_halo addSubview:v];
            [NSLayoutConstraint activateConstraints:@[[v.centerXAnchor constraintEqualToAnchor:_halo.centerXAnchor],[v.centerYAnchor constraintEqualToAnchor:_halo.centerYAnchor]]]; }
        [_icon.widthAnchor constraintEqualToConstant:compact ? 19 : 26].active=YES; [_icon.heightAnchor constraintEqualToConstant:compact ? 19 : 26].active=YES;
        _titleLabel=LALabel(compact ? 12 : 15,UIFontWeightSemibold,UIColor.labelColor,NO); _titleLabel.numberOfLines=0;
        _detailLabel=LALabel(compact ? 11 : 12,UIFontWeightRegular,UIColor.secondaryLabelColor,NO); _detailLabel.numberOfLines=0;
        _titleLabel.textAlignment=compact ? NSTextAlignmentLeft : NSTextAlignmentCenter; _detailLabel.textAlignment=_titleLabel.textAlignment;
        UIStackView *labels=LAStack(@[_titleLabel,_detailLabel],YES,compact ? 4 : 10);
        UIView *indicator=_halo;
        if (!compact) { UIStackView *center=LAStack(@[_halo],YES,0); center.alignment=UIStackViewAlignmentCenter; indicator=center; }
        UIStackView *stack=LAStack(@[indicator,labels],!compact,compact ? 10 : 12);
        stack.alignment=compact ? UIStackViewAlignmentCenter : UIStackViewAlignmentFill;
        stack.translatesAutoresizingMaskIntoConstraints=NO; [self addSubview:stack];
        [NSLayoutConstraint activateConstraints:@[[stack.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
            [stack.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [stack.topAnchor constraintGreaterThanOrEqualToAnchor:self.topAnchor constant:12],
            [stack.bottomAnchor constraintLessThanOrEqualToAnchor:self.bottomAnchor constant:-12],
            [stack.widthAnchor constraintEqualToAnchor:self.widthAnchor multiplier:compact ? 1 : .85]]];
    } return self;
}
- (void)setTitle:(NSString *)title detail:(NSString *)detail loading:(BOOL)loading {
    self.loading=loading; LASetAnimatedText(self.titleLabel,title); LASetAnimatedText(self.detailLabel,detail);
    self.icon.hidden=loading; if (loading && self.window) [self.spinner startAnimating]; else [self.spinner stopAnimating];
    LAPulse(self.halo,loading); self.accessibilityLabel=[NSString stringWithFormat:@"%@，%@",title ?: @"",detail ?: @""];
}
- (void)didMoveToWindow { [super didMoveToWindow];
    if (self.window && self.loading) [self.spinner startAnimating]; else [self.spinner stopAnimating]; LAPulse(self.halo,self.loading);
}
@end

@interface DY778LAGroupSurface : UIView
@property(nonatomic,strong) NSLayoutConstraint *topInset,*bottomInset;
@property(nonatomic,strong) UIView *divider;
- (instancetype)initIn:(UIView *)parent;
- (void)setGrouped:(BOOL)grouped last:(BOOL)last;
@end
@implementation DY778LAGroupSurface
- (instancetype)initIn:(UIView *)parent {
    if ((self=[super initWithFrame:CGRectZero])) {
        self.translatesAutoresizingMaskIntoConstraints=NO; self.backgroundColor=DY778CardBackground();
        self.layer.cornerCurve=kCACornerCurveContinuous; self.clipsToBounds=YES; [parent addSubview:self];
        _topInset=[self.topAnchor constraintEqualToAnchor:parent.topAnchor constant:4];
        _bottomInset=[self.bottomAnchor constraintEqualToAnchor:parent.bottomAnchor constant:-5];
        [NSLayoutConstraint activateConstraints:@[_topInset,_bottomInset,[self.leadingAnchor constraintEqualToAnchor:parent.leadingAnchor constant:8],[self.trailingAnchor constraintEqualToAnchor:parent.trailingAnchor constant:-8]]];
        _divider=[UIView new]; _divider.translatesAutoresizingMaskIntoConstraints=NO; _divider.backgroundColor=[UIColor.separatorColor colorWithAlphaComponent:.22]; [self addSubview:_divider];
        [NSLayoutConstraint activateConstraints:@[[_divider.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:14],[_divider.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-14],[_divider.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],[_divider.heightAnchor constraintEqualToConstant:.5]]];
        [self setGrouped:NO last:YES];
    } return self;
}
- (void)setGrouped:(BOOL)grouped last:(BOOL)last {
    self.topInset.constant=grouped ? 0 : 4; self.bottomInset.constant=grouped ? 0 : -5;
    self.layer.cornerRadius=grouped && !last ? 0 : 20;
    self.layer.maskedCorners=grouped ? kCALayerMinXMaxYCorner|kCALayerMaxXMaxYCorner : kCALayerMinXMinYCorner|kCALayerMaxXMinYCorner|kCALayerMinXMaxYCorner|kCALayerMaxXMaxYCorner;
    self.divider.hidden=!grouped || last;
}
@end

@interface DY778LAStateCell ()
@property(nonatomic,strong) DY778LAStateView *state;
@property(nonatomic,strong) DY778LAGroupSurface *card;
@end
@implementation DY778LAStateCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuse {
    if ((self=[super initWithStyle:style reuseIdentifier:reuse])) {
        self.backgroundColor=UIColor.clearColor; self.contentView.backgroundColor=UIColor.clearColor; self.selectionStyle=UITableViewCellSelectionStyleNone;
        self.backgroundConfiguration=UIBackgroundConfiguration.clearConfiguration;
        self.backgroundView=[UIView new]; self.backgroundView.backgroundColor=UIColor.clearColor;
        _card=[[DY778LAGroupSurface alloc] initIn:self.contentView]; UIView *card=_card;
        _state=[[DY778LAStateView alloc] initCompact:YES]; LAPin(_state,card,12,4,4);
        NSLayoutConstraint *height=[_state.heightAnchor constraintGreaterThanOrEqualToConstant:76]; height.priority=999; height.active=YES;
    } return self;
}
- (void)setGrouped:(BOOL)grouped last:(BOOL)last { [self.card setGrouped:grouped last:last]; }
- (void)setTitle:(NSString *)title detail:(NSString *)detail loading:(BOOL)loading { [self.state setTitle:title detail:detail loading:loading]; }
- (void)prepareForReuse { [super prepareForReuse]; [self.state setTitle:nil detail:nil loading:NO]; }
@end

@interface DY778LAStatusLabel : UILabel
@property(nonatomic) UIEdgeInsets textInsets;
@end
@implementation DY778LAStatusLabel
- (CGSize)intrinsicContentSize { CGSize size=[super intrinsicContentSize]; return CGSizeMake(size.width+self.textInsets.left+self.textInsets.right,size.height+self.textInsets.top+self.textInsets.bottom); }
- (void)drawTextInRect:(CGRect)rect { [super drawTextInRect:UIEdgeInsetsInsetRect(rect,self.textInsets)]; }
@end
void DY778LAStyleStatus(UILabel *label, NSInteger state) {
    UIColor *tint=state==2 ? UIColor.systemOrangeColor : state==1 ? UIColor.systemTealColor : DY778Accent();
    label.textColor=tint; label.backgroundColor=[tint colorWithAlphaComponent:.12]; label.layer.cornerRadius=10; label.clipsToBounds=YES;
    label.font=[UIFont systemFontOfSize:10.5 weight:UIFontWeightSemibold];
}

@interface DY778LAPillButton : UIButton
@property(nonatomic,strong) UIView *fill;
@property(nonatomic) BOOL roundIcon;
@property(nonatomic,strong) NSLayoutConstraint *hitWidth,*hitHeight;
@end
@implementation DY778LAPillButton
- (void)layoutSubviews {
    CGFloat minimum=44/DY778LAPanelContentScale(self);
    if (fabs(self.hitHeight.constant-minimum)>.01) { self.hitHeight.constant=minimum; self.hitWidth.constant=minimum; }
    [super layoutSubviews]; CGRect box=self.bounds; CGFloat size=28; self.fill.frame=self.roundIcon ? CGRectMake(CGRectGetMidX(box)-size/2,CGRectGetMidY(box)-size/2,size,size) : CGRectInset(box,0,6); self.fill.layer.cornerRadius=CGRectGetHeight(self.fill.bounds)/2; }
- (void)setHighlighted:(BOOL)highlighted { [super setHighlighted:highlighted]; self.fill.alpha=highlighted ? .55 : 1; }
@end
UIButton *DY778LAPill(NSString *title,NSString *symbol,NSString *accessibility,id target,SEL action) {
    DY778LAPillButton *b=[[DY778LAPillButton alloc] initWithFrame:CGRectZero];
    b.roundIcon=!title.length;
    b.hitWidth=b.roundIcon ? [b.widthAnchor constraintEqualToConstant:44] : [b.widthAnchor constraintGreaterThanOrEqualToConstant:44];
    b.hitHeight=[b.heightAnchor constraintGreaterThanOrEqualToConstant:44];
    b.hitWidth.active=YES; b.hitHeight.active=YES;
    [b setContentHuggingPriority:UILayoutPriorityRequired-1 forAxis:UILayoutConstraintAxisHorizontal];
    b.fill=[UIView new]; b.fill.userInteractionEnabled=NO; b.fill.backgroundColor=[DY778Accent() colorWithAlphaComponent:.13]; [b insertSubview:b.fill atIndex:0];
    b.contentEdgeInsets=UIEdgeInsetsMake(4,title.length ? 8 : 6,4,title.length ? 8 : 6); b.tintColor=DY778Accent();
    b.titleLabel.font=[UIFont systemFontOfSize:11.5 weight:UIFontWeightSemibold]; [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:DY778Accent() forState:UIControlStateNormal]; [b setTitleColor:UIColor.secondaryLabelColor forState:UIControlStateDisabled];
    if (symbol.length) [b setImage:[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
    if (symbol.length && title.length) b.titleEdgeInsets=UIEdgeInsetsMake(0,3,0,-3);
    b.accessibilityLabel=accessibility ?: title; [b addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    [b setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal]; return b;
}

@interface DY778LAOverlay () <UINavigationControllerDelegate>
@property(nonatomic,strong) UINavigationController *pages;
@property(nonatomic,strong) UIWindow *assistantWindow;
@property(nonatomic,strong) DY778LAPanelCanvas *canvas;
@property(nonatomic,copy) NSString *panelPositionKey;
@property(nonatomic) BOOL closing,notified,dismissalRequested;
@property(nonatomic,copy) dispatch_block_t closeCompletion;
@end
@implementation DY778LAOverlay
- (instancetype)initWithPage:(UIViewController *)page {
    if ((self=[super init])) { _pages=[[UINavigationController alloc] initWithRootViewController:page]; _pages.navigationBarHidden=YES; _pages.delegate=self;
        self.modalPresentationStyle=UIModalPresentationOverFullScreen; self.modalTransitionStyle=UIModalTransitionStyleCrossDissolve; self.overrideUserInterfaceStyle=DY778InterfaceStyle(); }
    return self;
}
- (void)navigationController:(UINavigationController *)navigation willShowViewController:(UIViewController *)page animated:(BOOL)animated {
    [navigation setNavigationBarHidden:[page isKindOfClass:DY778LAPage.class] animated:animated];
    navigation.navigationBar.tintColor=DY778Accent();
}
- (BOOL)showFromController:(UIViewController *)source {
    UIWindow *host=source.viewIfLoaded.window;
    if (!host || self.assistantWindow) return NO;
    UIWindow *window=host.windowScene ? [[UIWindow alloc] initWithWindowScene:host.windowScene] : [[UIWindow alloc] initWithFrame:host.bounds];
    window.frame=host.bounds; window.windowLevel=host.windowLevel+1;
    window.backgroundColor=UIColor.clearColor;
    self.assistantWindow=window; window.rootViewController=self;

    window.hidden=NO;
    [self.view setNeedsLayout]; [self.view layoutIfNeeded];

    return self.view.window==window;
}
- (void)viewDidLoad {
    [super viewDidLoad]; self.view.backgroundColor=UIColor.clearColor; self.view.accessibilityViewIsModal=YES;
    [self addChildViewController:self.pages];
    self.canvas=[[DY778LAPanelCanvas alloc] initWithContent:self.pages.view];
    LAPin(self.canvas,self.view,0,0,0); [self.pages didMoveToParentViewController:self];
    __weak typeof(self) weak=self;
    self.canvas.outsideAction=^{ [weak exitCard]; };
    self.canvas.positionChanged=^(CGPoint position) {
        __strong typeof(weak) strong=weak;
        if (!strong || strong.closing || !strong.panelPositionKey.length) return;
        [DY778Preferences() setObject:@{@"x":@(position.x),@"y":@(position.y)} forKey:strong.panelPositionKey];
    };
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(panelPreferencesChanged:) name:DY778PreferencesChangedNotification object:nil];
    [self panelPreferencesChanged:nil];
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)panelPreferencesChanged:(NSNotification *)notification {
    NSString *key=notification.userInfo[@"key"];
    if (key.length && ![key isEqual:DY778LAPanelPreferenceKey]) return;
    if (!NSThread.isMainThread) { __weak typeof(self) weak=self; dispatch_async(dispatch_get_main_queue(),^{ [weak panelPreferencesChanged:notification]; }); return; }
    if (self.closing) return;
    self.canvas.style=DY778LAPanelReadStyle([DY778Preferences() objectForKey:DY778LAPanelPreferenceKey]);
    self.panelPositionKey=nil; [self.view setNeedsLayout];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    NSString *key=self.view.bounds.size.width>self.view.bounds.size.height ? @"liveAnalysis.panelPosition.landscape" : @"liveAnalysis.panelPosition.portrait";
    if (![self.panelPositionKey isEqual:key]) {
        self.panelPositionKey=key; id value=[DY778Preferences() objectForKey:key];
        CGPoint position=CGPointMake(.5,.5);
        if ([value isKindOfClass:NSDictionary.class]) {
            if ([value[@"x"] isKindOfClass:NSNumber.class]) position.x=[value[@"x"] doubleValue];
            if ([value[@"y"] isKindOfClass:NSNumber.class]) position.y=[value[@"y"] doubleValue];
        }
        self.canvas.normalizedPosition=position;
    }
}
- (void)exitCard { [self closeAnimated:!UIAccessibilityIsReduceMotionEnabled()]; }
- (BOOL)accessibilityPerformEscape {
    if ([self.view.subviews.lastObject isKindOfClass:DY778LAJumpPrompt.class]) return [self.view.subviews.lastObject accessibilityPerformEscape];
    if (self.pages.viewControllers.count>1) [self.pages popViewControllerAnimated:!UIAccessibilityIsReduceMotionEnabled()]; else [self exitCard]; return YES;
}
- (void)endWork { if (!self.closing) { self.closing=YES; if (self.willClose) self.willClose(); } }
- (void)closeAnimated:(BOOL)animated { [self closeAnimated:animated completion:nil]; }
- (void)finishClose {
    if (!self.notified) { self.notified=YES; if (self.didClose) self.didClose(); }
    dispatch_block_t completion=self.closeCompletion; self.closeCompletion=nil;
    if (completion) completion();
}
- (void)performClose {
    if (!self.dismissalRequested) return;
    if (self.assistantWindow) {
        UIWindow *window=self.assistantWindow;
        [self beginAppearanceTransition:NO animated:NO];
        window.hidden=YES; window.rootViewController=nil; self.assistantWindow=nil;
        [self endAppearanceTransition];

        [self finishClose]; return;
    }
    if (self.isBeingPresented) return;
    if (!self.presentingViewController && !self.viewIfLoaded.window) { [self finishClose]; return; }

    __weak typeof(self) weak=self;
    [self dismissViewControllerAnimated:NO completion:^{ [weak finishClose]; }];
}
- (void)closeAnimated:(BOOL)animated completion:(dispatch_block_t)completion {
    if (self.notified) { if (completion) completion(); return; }
    if (completion && !self.closeCompletion) self.closeCompletion=[completion copy];
    [self endWork];
    if (self.dismissalRequested) return;
    self.dismissalRequested=YES;
    [self performClose];
}
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; if (self.dismissalRequested) [self performClose]; }
- (void)viewWillDisappear:(BOOL)animated { [super viewWillDisappear:animated]; if (self.isBeingDismissed) [self endWork]; }
- (void)viewDidDisappear:(BOOL)animated { [super viewDidDisappear:animated]; if (self.closing && !self.presentingViewController) [self finishClose]; }
@end

@interface DY778LAPage ()
@property(nonatomic,strong) UITableView *table;
@property(nonatomic,strong) UILabel *heading,*subtitle;
@property(nonatomic,strong) UIStackView *actions,*titleLine,*topBar;
@property(nonatomic,strong) UIActivityIndicatorView *subtitleSpinner;
@end
@implementation DY778LAPage
- (void)viewDidLoad {
    [super viewDidLoad]; self.view.backgroundColor=DY778CardBackground(); self.view.tintColor=DY778Accent();
    _heading=LALabel(19,UIFontWeightBold,UIColor.labelColor,NO); _heading.accessibilityTraits|=UIAccessibilityTraitHeader;
    _actions=LAStack(@[],NO,4); _titleLine=LAStack(@[_heading,_actions],NO,5);
    _subtitle=[[DY778LAStatusLabel alloc] initWithFrame:CGRectZero]; _subtitle.font=[UIFont systemFontOfSize:10.5 weight:UIFontWeightSemibold]; _subtitle.textColor=DY778Accent(); _subtitle.numberOfLines=2;
    ((DY778LAStatusLabel *)_subtitle).textInsets=UIEdgeInsetsMake(4,7,4,7);
    [_heading setContentHuggingPriority:UILayoutPriorityDefaultLow-1 forAxis:UILayoutConstraintAxisHorizontal];
    [_actions setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
    _topBar=LAStack(@[_titleLine],NO,2); _topBar.alignment=UIStackViewAlignmentTop;
    UIStackView *header=LAStack(@[_topBar,_subtitle],YES,5); header.alignment=UIStackViewAlignmentLeading; header.translatesAutoresizingMaskIntoConstraints=NO; [self.view addSubview:header];
    _table=[[UITableView alloc] initWithFrame:CGRectZero style:[self analysisTableStyle]];
    if (@available(iOS 15.0,*)) _table.sectionHeaderTopPadding=0; _table.backgroundColor=DY778Background();
    _table.dataSource=self; _table.delegate=self; _table.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
    _table.separatorStyle=UITableViewCellSeparatorStyleNone; _table.rowHeight=UITableViewAutomaticDimension; _table.estimatedRowHeight=140;
    _table.tableHeaderView=[[UIView alloc] initWithFrame:CGRectMake(0,0,1,.01)]; _table.tableFooterView=[[UIView alloc] initWithFrame:CGRectMake(0,0,1,6)];
    _table.sectionFooterHeight=.01; _table.translatesAutoresizingMaskIntoConstraints=NO; [self.view addSubview:_table];
    [NSLayoutConstraint activateConstraints:@[[header.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:8],
        [header.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:14],[header.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-12],
        [_topBar.widthAnchor constraintEqualToAnchor:self.view.widthAnchor constant:-26],[_subtitle.widthAnchor constraintLessThanOrEqualToAnchor:self.view.widthAnchor constant:-26],
        [_table.topAnchor constraintEqualToAnchor:header.bottomAnchor constant:6],[_table.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_table.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],[_table.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]]];
}
- (void)viewWillLayoutSubviews { [super viewWillLayoutSubviews];
    BOOL wrap=UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory) || self.view.bounds.size.width<305;
    UILayoutConstraintAxis axis=wrap ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    UIStackViewAlignment alignment=wrap ? UIStackViewAlignmentLeading : UIStackViewAlignmentCenter;
    if (self.titleLine.axis!=axis) self.titleLine.axis=axis;
    if (self.titleLine.alignment!=alignment) self.titleLine.alignment=alignment;
}
- (void)setSubtitleSpinning:(BOOL)spinning {
    DY778LAStatusLabel *label=(DY778LAStatusLabel *)self.subtitle;
    if (spinning && !self.subtitleSpinner) {
        UIActivityIndicatorView *indicator=[[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        indicator.transform=CGAffineTransformMakeScale(.65,.65);
        indicator.hidesWhenStopped=YES; indicator.translatesAutoresizingMaskIntoConstraints=NO;
        [label addSubview:indicator];
        [NSLayoutConstraint activateConstraints:@[
            [indicator.leadingAnchor constraintEqualToAnchor:label.leadingAnchor constant:2],
            [indicator.centerYAnchor constraintEqualToAnchor:label.centerYAnchor]]];
        self.subtitleSpinner=indicator;
    }
    label.textInsets=UIEdgeInsetsMake(4,spinning ? 25 : 7,4,7);
    [label invalidateIntrinsicContentSize]; [label setNeedsDisplay];
    self.subtitleSpinner.color=label.textColor;
    if (spinning) [self.subtitleSpinner startAnimating]; else [self.subtitleSpinner stopAnimating];
}
- (UITableViewStyle)analysisTableStyle { return UITableViewStyleGrouped; }
- (void)addCloseAction { [self.topBar addArrangedSubview:DY778LAPill(nil,@"xmark",@"关闭直播数据分析",self,@selector(exitCard))]; }
- (void)exitCard {

    UIViewController *controller=self;
    for (NSUInteger depth=0;controller && depth<16;depth++,controller=controller.parentViewController) {
        if ([controller isKindOfClass:DY778LAOverlay.class]) { [(DY778LAOverlay *)controller closeAnimated:NO]; return; }
    }
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return 0; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p { return [UITableViewCell new]; }
@end

@interface DY778LABand : UITableViewHeaderFooterView
@property(nonatomic,strong) UILabel *title,*badge;
@property(nonatomic,copy) dispatch_block_t toggle;
@end
@implementation DY778LABand
- (void)togglePressed { if (self.toggle) self.toggle(); }
- (BOOL)accessibilityActivate { if (!self.toggle) return NO; self.toggle(); return YES; }
@end
void DY778LASetSectionBadge(UITableViewHeaderFooterView *view,NSString *badge) {
    if (![view isKindOfClass:DY778LABand.class]) return;
    DY778LABand *band=(id)view; band.badge.text=badge; band.badge.hidden=!badge.length;
    band.accessibilityLabel=badge.length ? [NSString stringWithFormat:@"%@，%@",band.title.text,badge] : band.title.text;
}
static UIView *LAHeader(NSString *title,NSString *symbol,NSString *badge,NSArray *urls,NSString *uid) {
    DY778LABand *band=[[DY778LABand alloc] initWithReuseIdentifier:nil]; band.contentView.backgroundColor=DY778Background();
    band.backgroundConfiguration=UIBackgroundConfiguration.clearConfiguration;
    UIImageView *icon=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol]]; icon.tintColor=DY778Accent(); icon.contentMode=UIViewContentModeScaleAspectFit;
    CGFloat size=urls ? 34 : 15; [icon.widthAnchor constraintEqualToConstant:size].active=YES;
    if (urls) {
        [icon.heightAnchor constraintEqualToConstant:size].active=YES; icon.layer.cornerRadius=size/2; icon.clipsToBounds=YES; icon.contentMode=UIViewContentModeScaleAspectFill;
        DY778LoadAvatarURLs(icon,urls,uid ?: @"");
    }
    UILabel *label=LALabel(urls ? 16 : 15,UIFontWeightBold,UIColor.labelColor,NO); label.numberOfLines=0; label.text=title;
    UILabel *meta=LALabel(urls ? 12 : 11,UIFontWeightSemibold,DY778Accent(),YES); meta.text=badge; meta.numberOfLines=0;
    [meta setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
    if (urls) {
        UIView *surface=[UIView new]; surface.backgroundColor=DY778CardBackground(); surface.layer.cornerRadius=20; surface.layer.cornerCurve=kCACornerCurveContinuous; surface.clipsToBounds=YES;
        surface.layer.maskedCorners=kCALayerMinXMinYCorner|kCALayerMaxXMinYCorner; LAPin(surface,band.contentView,8,12,0);
        UIView *tint=[UIView new]; tint.backgroundColor=[DY778Accent() colorWithAlphaComponent:.14]; LAPin(tint,surface,0,0,0);
        UIStackView *names=LAStack(@[label,meta],YES,4); LAPin(LAStack(@[icon,names],NO,10),tint,12,11,11);
    } else {
        meta.textAlignment=NSTextAlignmentRight; LAPin(LAStack(@[icon,label,meta],NO,8),band.contentView,14,7,7);
    }
    band.isAccessibilityElement=YES; band.accessibilityTraits=UIAccessibilityTraitHeader;
    band.title=label; band.badge=meta; DY778LASetSectionBadge(band,badge); return band;
}

UIView *DY778LASection(NSString *title,NSString *symbol,NSString *badge) { return LAHeader(title,symbol,badge,nil,nil); }
UIView *DY778LATeamHeader(NSString *title,NSString *badge,NSArray *urls,NSString *uid) { return LAHeader(title,@"person.crop.circle",badge,urls ?: @[],uid); }
UIView *DY778LACollapsibleTeamHeader(NSString *title,NSString *badge,NSArray *urls,NSString *uid,BOOL expanded,dispatch_block_t toggle) {
    DY778LABand *band=(id)DY778LATeamHeader(title,badge,urls,uid);
    band.toggle=toggle; band.userInteractionEnabled=YES;
    band.accessibilityTraits=UIAccessibilityTraitHeader|UIAccessibilityTraitButton;
    band.accessibilityValue=expanded ? @"已展开" : @"已收起";
    band.accessibilityHint=expanded ? @"点按收起此主播的贡献名单" : @"点按展开此主播的贡献名单";
    [band addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:band action:@selector(togglePressed)]];
    return band;
}
static NSString *LAStringOrNil(id v) { NSString *s=DY778LAText(v); return s.length ? s : nil; }
static NSString *LACompactCount(NSString *s) {
    if (!DY778LAInteger(s).length || s.length<5) return s;
    NSUInteger digits=s.length>=9 ? 8 : 4, n=s.length-digits;
    NSString *part=[s substringToIndex:n], *decimal=[s substringWithRange:NSMakeRange(n,1)];
    return [NSString stringWithFormat:@"%@%@%@",part,[decimal isEqual:@"0"] ? @"" : [@"." stringByAppendingString:decimal],digits==8 ? @"亿" : @"万"];
}

static NSArray<NSString *> *LAMetricTitles(void) { return @[@"人气",@"在线",@"新增粉丝",@"助力",@"累计观看",@"点赞",@"粉丝团人数"]; }
static UIImageView *LAAvatar(CGFloat size) {
    size*=.95;
    UIImageView *view=[UIImageView new]; view.contentMode=UIViewContentModeScaleAspectFill;
    view.layer.cornerRadius=size/2; view.clipsToBounds=YES; view.backgroundColor=DY778Background(); view.tintColor=UIColor.secondaryLabelColor;
    [NSLayoutConstraint activateConstraints:@[[view.widthAnchor constraintEqualToConstant:size],[view.heightAnchor constraintEqualToConstant:size]]];
    return view;
}
static UIView *LACard(UIView *parent) {
    UIView *card=[UIView new]; card.backgroundColor=DY778CardBackground(); card.layer.cornerRadius=20; card.layer.cornerCurve=kCACornerCurveContinuous;
    LAPin(card,parent,8,4,5); return card;
}
@interface DY778LATag : UILabel @end
@implementation DY778LATag
- (CGSize)intrinsicContentSize { CGSize size=[super intrinsicContentSize]; size.width+=12; size.height+=6; return size; }
- (void)drawTextInRect:(CGRect)rect { [super drawTextInRect:CGRectInset(rect,6,3)]; }
- (void)layoutSubviews { [super layoutSubviews]; self.layer.cornerRadius=CGRectGetHeight(self.bounds)/2; }
@end
static DY778LATag *LATag(CGFloat size) {
    size=MAX(10,size*.95);
    DY778LATag *label=[DY778LATag new]; label.textAlignment=NSTextAlignmentCenter; label.clipsToBounds=YES;
    label.font=[[UIFontMetrics metricsForTextStyle:UIFontTextStyleCaption1] scaledFontForFont:[UIFont monospacedDigitSystemFontOfSize:size weight:UIFontWeightBold] maximumPointSize:21];
    label.adjustsFontForContentSizeCategory=YES; label.adjustsFontSizeToFitWidth=YES; label.minimumScaleFactor=.8;
    [label setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal]; return label;
}
static void LASetRank(UILabel *label,NSString *rank,BOOL current) {
    NSInteger n=rank.integerValue; UIColor *tint=n==1 ? UIColor.systemOrangeColor : n==2 ? UIColor.systemIndigoColor : n==3 ? UIColor.systemTealColor : UIColor.secondaryLabelColor;
    label.text=n>0 ? [@"#" stringByAppendingString:rank] : current ? @"本场" : @"—";
    label.textColor=n>3 || n<=0 ? UIColor.labelColor : tint; label.backgroundColor=[tint colorWithAlphaComponent:.15];
}
@interface DY778LAMetric : UIStackView
@property(nonatomic,strong) UILabel *caption,*value;
@property(nonatomic,strong) UIActivityIndicatorView *spinner;
@property(nonatomic) BOOL loading;
- (instancetype)initWithTitle:(NSString *)title tint:(UIColor *)tint;
- (void)setDisplay:(NSString *)text loading:(BOOL)loading;
@end
@implementation DY778LAMetric
- (instancetype)initWithTitle:(NSString *)title tint:(UIColor *)tint {
    if ((self=[super initWithFrame:CGRectZero])) {
        self.axis=UILayoutConstraintAxisVertical; self.spacing=2;
        self.layoutMarginsRelativeArrangement=YES; self.insetsLayoutMarginsFromSafeArea=NO; self.layoutMargins=UIEdgeInsetsMake(5,9,5,9);
        self.backgroundColor=[UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
            return [[tint resolvedColorWithTraitCollection:traits] colorWithAlphaComponent:traits.userInterfaceStyle==UIUserInterfaceStyleDark ? .21 : .115];
        }];
        _caption=LALabel(11,UIFontWeightMedium,UIColor.secondaryLabelColor,NO); _caption.text=title;
        _spinner=[[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium]; _spinner.color=tint;
        _spinner.hidesWhenStopped=YES; _spinner.transform=CGAffineTransformMakeScale(.56,.56); _spinner.translatesAutoresizingMaskIntoConstraints=NO;
        UIView *slot=[UIView new]; [slot addSubview:_spinner];
        [NSLayoutConstraint activateConstraints:@[[slot.widthAnchor constraintEqualToConstant:12],[slot.heightAnchor constraintEqualToConstant:12],[_spinner.centerXAnchor constraintEqualToAnchor:slot.centerXAnchor],[_spinner.centerYAnchor constraintEqualToAnchor:slot.centerYAnchor]]];
        _value=LALabel(13,UIFontWeightSemibold,UIColor.labelColor,YES); _value.adjustsFontSizeToFitWidth=YES; _value.minimumScaleFactor=.72;
        [_value setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        [self addArrangedSubview:LAStack(@[_caption,slot],NO,2)]; [self addArrangedSubview:_value];
        self.isAccessibilityElement=NO;
    } return self;
}
- (void)layoutSubviews { [super layoutSubviews]; self.layer.cornerRadius=MIN(24,CGRectGetHeight(self.bounds)/2); }
- (void)setDisplay:(NSString *)text loading:(BOOL)loading {
    self.loading=loading; LASetAnimatedText(self.value,text.length ? text : loading ? @"获取中" : @"—");
    self.value.textColor=text.length ? UIColor.labelColor : UIColor.tertiaryLabelColor;
    if (loading && self.window) [self.spinner startAnimating]; else [self.spinner stopAnimating];
    LAPulse(self.value,loading && !text.length);
}
- (void)didMoveToWindow { [super didMoveToWindow];
    if (self.window && self.loading) [self.spinner startAnimating]; else [self.spinner stopAnimating];
    LAPulse(self.value,self.loading && [self.value.text isEqual:@"获取中"]);
}
@end
@interface DY778LAIdentity : UIStackView
@property(nonatomic,copy) dispatch_block_t activate;
@end
@implementation DY778LAIdentity
- (BOOL)accessibilityActivate { if (!self.activate) return NO; self.activate(); return YES; }
@end
@interface DY778LAAnchorCell () <UIGestureRecognizerDelegate>
@property(nonatomic,copy) NSString *rowKey;
@property(nonatomic,strong) NSDictionary *boundRow;
@property(nonatomic,copy) NSDictionary *boundDisplayPreferences;
@property(nonatomic) BOOL boundCurrent,boundRankLoading,boundRoomLoading;
@property(nonatomic,strong) UILabel *rank,*name,*detail;
@property(nonatomic,strong) UIImageView *avatar;
@property(nonatomic,strong) UIButton *pk;
@property(nonatomic,strong) NSArray<DY778LAMetric *> *metrics;
@property(nonatomic,strong) UIStackView *metricTop,*metricBottom,*metricClub;
@property(nonatomic,strong) DY778LAIdentity *identity;
@end
@implementation DY778LAAnchorCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuse {
    if ((self=[super initWithStyle:style reuseIdentifier:reuse])) {
        self.backgroundColor=UIColor.clearColor; self.selectionStyle=UITableViewCellSelectionStyleNone; self.isAccessibilityElement=NO;
        UIView *card=LACard(self.contentView); UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapRoom)]; tap.delegate=self; [card addGestureRecognizer:tap];
        _rank=LATag(11); _avatar=LAAvatar(34); _name=LALabel(15,UIFontWeightSemibold,UIColor.labelColor,NO); _detail=LALabel(11,UIFontWeightRegular,UIColor.secondaryLabelColor,NO);
        UIStackView *names=LAStack(@[_name,_detail],YES,2); _identity=[[DY778LAIdentity alloc] initWithArrangedSubviews:@[_rank,_avatar,names]];
        _identity.spacing=7; _identity.alignment=UIStackViewAlignmentCenter; _identity.isAccessibilityElement=YES; _identity.accessibilityTraits=UIAccessibilityTraitButton;
        __weak typeof(self) weak=self; _identity.activate=^{ [weak tapRoom]; };
        [_rank setContentCompressionResistancePriority:UILayoutPriorityRequired-1 forAxis:UILayoutConstraintAxisHorizontal];
        [names setContentHuggingPriority:UILayoutPriorityDefaultLow-1 forAxis:UILayoutConstraintAxisHorizontal];
        _pk=DY778LAPill(@"PK",@"bolt.fill",nil,self,@selector(tapPK)); NSLayoutConstraint *pkWidth=[_pk.widthAnchor constraintEqualToConstant:54]; pkWidth.priority=UILayoutPriorityRequired-1; pkWidth.active=YES;
        UIStackView *line=LAStack(@[_identity,_pk],NO,6);
        NSMutableArray *values=[NSMutableArray new]; NSArray *tints=@[UIColor.systemIndigoColor, UIColor.systemTealColor, UIColor.systemPinkColor, UIColor.systemOrangeColor, UIColor.systemBlueColor, UIColor.systemPurpleColor,UIColor.systemPinkColor];
        for (NSUInteger i=0;i<tints.count;i++) [values addObject:[[DY778LAMetric alloc] initWithTitle:LAMetricTitles()[i] tint:tints[i]]];
        _metrics=values; _metricTop=LAStack(@[_metrics[0],_metrics[1],_metrics[2]],NO,6); _metricBottom=LAStack(@[_metrics[3],_metrics[4],_metrics[5]],NO,6);
        _metricClub=LAStack(@[_metrics[6]],NO,6);
        UIStackView *all=LAStack(@[line,_metricTop,_metricBottom,_metricClub],YES,6); [all setCustomSpacing:8 afterView:line]; LAPin(all,card,10,8,10);
        self.accessibilityElements=@[_identity,_pk]; [self adaptMetrics];
    } return self;
}
- (void)adaptMetrics {
    BOOL large=UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    for (UIStackView *row in @[self.metricTop,self.metricBottom,self.metricClub]) {
        row.axis=large ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
        row.alignment=UIStackViewAlignmentFill; row.distribution=large ? UIStackViewDistributionFill : UIStackViewDistributionFillEqually;
    }
    self.name.numberOfLines=large ? 2 : 1;
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous { [super traitCollectionDidChange:previous]; [self adaptMetrics]; }
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    for (UIView *v=touch.view;v && v!=gesture.view;v=v.superview) if ([v isKindOfClass:UIControl.class]) return NO;
    return YES;
}
- (void)tapPK { if (!self.pk.hidden && self.pk.enabled && self.openPK) self.openPK(); }
- (void)tapRoom { if (self.openRoom) self.openRoom(); }
- (void)prepareForReuse { [super prepareForReuse]; self.openPK=nil; self.openRoom=nil; self.rowKey=nil; self.boundRow=nil; DY778LoadAvatarURLs(self.avatar,@[],@""); }
- (void)bind:(NSDictionary *)row current:(BOOL)current rankLoading:(BOOL)rankLoading roomLoading:(BOOL)roomLoading {
    NSDictionary *display=DY778LADisplaySnapshot();
    if (self.boundRow==row && self.boundCurrent==current && self.boundRankLoading==rankLoading && self.boundRoomLoading==roomLoading && [self.boundDisplayPreferences isEqual:display]) return;
    self.boundDisplayPreferences=display;
    self.boundRow=row; self.boundCurrent=current; self.boundRankLoading=rankLoading; self.boundRoomLoading=roomLoading;
    NSString *nextKey=DY778LAText(row[@"key"]);
    if (![nextKey isEqual:self.rowKey]) for (DY778LAMetric *metric in self.metrics) { metric.value.text=nil; LAPulse(metric.value,NO); }
    self.rowKey=nextKey; LASetRank(self.rank,row[@"rank"],current);
    self.rank.hidden=!DY778LADisplayEnabled(@"anchorRank"); self.avatar.hidden=!DY778LADisplayEnabled(@"anchorAvatar");
    self.name.text=LAStringOrNil(row[@"name"]) ?: (current ? @"当前主播" : @"昵称未公开");
    NSString *state=row[@"live"] && DY778LADisplayEnabled(@"anchorStatus") ? ([row[@"live"] boolValue] ? @"直播中" : @"已下播") : nil;
    NSMutableArray *parts=[NSMutableArray new];
    if (row[@"error"]) { if (row[@"checked"] && DY778LADisplayEnabled(@"updatedAt")) [parts addObject:[@"上次 " stringByAppendingString:DY778LATimeLabel(row[@"checked"])]]; [parts addObject:row[@"error"]]; }
    else {
        if (DY778LADisplayEnabled(@"anchorHandle") && LAStringOrNil(row[@"handle"])) [parts addObject:[@"@" stringByAppendingString:row[@"handle"]]];
        if (state) [parts addObject:state];
    }
    self.detail.text=[parts componentsJoinedByString:@" · "]; self.detail.hidden=!parts.count; self.detail.textColor=row[@"error"] ? UIColor.systemOrangeColor : UIColor.secondaryLabelColor;
    DY778LoadAvatarURLs(self.avatar,DY778LAArray(row[@"avatarURLs"]),self.rowKey);
    NSArray *keys=@[@"popularity",@"online",@"newFollowers",@"help",@"total",@"likes"];
    NSDictionary *reading=row[@"popularityReading"];
    self.metrics[0].caption.text=reading[@"label"] ?: @"人气";
    self.metrics[0].value.numberOfLines=0; self.metrics[0].value.lineBreakMode=NSLineBreakByCharWrapping;
    NSArray *displayKeys=[keys arrayByAddingObject:@"fanClubTotal"];
    for (NSUInteger i=0;i<displayKeys.count;i++) self.metrics[i].hidden=!DY778LADisplayEnabled(displayKeys[i]);
    NSMutableArray *spoken=[NSMutableArray arrayWithObject:self.name.text]; if (!self.rank.hidden) [spoken addObject:self.rank.text]; if (self.detail.text.length) [spoken addObject:self.detail.text];
    for (NSUInteger i=0;i<keys.count;i++) {
        NSString *raw=DY778LAText(row[keys[i]]); NSString *value=raw; BOOL loading=(i==0 || i==3) ? rankLoading : roomLoading;
        if (!i) value=[DY778LAPopularityDisplay(reading) stringByReplacingOccurrencesOfString:@"–" withString:@"–\n"];
        else if (i==1) value=DY778LAGroupedNumber(raw);
        else if (i==3 && [raw hasSuffix:@"人助力"]) value=[raw substringToIndex:raw.length-3];
        if (i!=0 && i!=1) value=LACompactCount(value);
        BOOL rankMetric=i==0 || i==3;
        BOOL needsLogin=rankMetric ? [row[@"rankNeedsLogin"] boolValue] :
            ([row[@"roomNeedsLogin"] boolValue] && (row[@"checked"] || !value.length));
        if (needsLogin) { value=@"登录状态未就绪"; loading=NO; }
        else if (!i && !value.length && !loading && !row[@"error"]) value=@"未公开";
        else if (i==2 && !value.length && !loading) value=row[@"error"] ? @"暂不可用" : @"未公开";
        [self.metrics[i] setDisplay:value loading:loading];
        NSString *spokenValue=needsLogin || (!i && [value isEqual:@"未公开"]) ? value : LAStringOrNil(!i ? reading[@"text"] : raw);
        if (!self.metrics[i].hidden) [spoken addObject:[NSString stringWithFormat:@"%@ %@",self.metrics[i].caption.text,spokenValue ?: (loading ? @"加载中" : @"未取得")]];
    }
    if (!self.metrics[0].hidden && ![row[@"rankNeedsLogin"] boolValue] && [reading[@"lowerBound"] length]) [spoken addObject:[@"人气至少 " stringByAppendingString:reading[@"lowerBound"]]];
    BOOL clubLoading=[row[@"fanClubLoading"] boolValue];
    NSString *clubTotal=DY778LAInteger(row[@"fanClubTotal"]);
    NSString *missing=[row[@"fanClubGuest"] boolValue] ? @"游客不可用" : @"未取得";
    [self.metrics[6] setDisplay:clubTotal.length ? DY778LAGroupedNumber(clubTotal) : clubLoading ? @"" : missing loading:clubLoading];
    if (!self.metrics[6].hidden) [spoken addObject:[NSString stringWithFormat:@"粉丝团人数 %@",clubLoading ? @"加载中" : self.metrics[6].value.text]];
    if (!self.metrics[6].hidden && [row[@"fanClubError"] length]) [spoken addObject:row[@"fanClubError"]];
    for (UIStackView *line in @[self.metricTop,self.metricBottom,self.metricClub]) {
        BOOL any=NO; for (UIView *item in line.arrangedSubviews) if (!item.hidden) { any=YES; break; }
        line.hidden=!any;
    }
    self.identity.accessibilityLabel=[spoken componentsJoinedByString:@"，"]; self.identity.accessibilityHint=@"查看进入该主播直播间的选项";
    self.pk.accessibilityLabel=[NSString stringWithFormat:@"查看%@的 PK 与贡献",self.name.text];
    NSTimeInterval pkAge=NSDate.date.timeIntervalSince1970-[row[@"pkChecked"] doubleValue];
    self.pk.hidden=!DY778LADisplayEnabled(@"pkEntry") || ![row[@"pkActive"] boolValue] || pkAge<0 || pkAge>45 || (row[@"live"] && ![row[@"live"] boolValue]);
    self.pk.enabled=!self.pk.hidden && (LAStringOrNil(row[@"room"]) || LAStringOrNil(row[@"sec"]));
    self.accessibilityElements=self.pk.hidden ? @[self.identity] : @[self.identity,self.pk];
}
@end

@interface DY778LAValuePill : UIView @end
@implementation DY778LAValuePill
- (void)layoutSubviews {
    [super layoutSubviews];
    self.layer.cornerRadius = CGRectGetHeight(self.bounds) / 2;
}
@end

@interface DY778LAContributorCell ()
@property(nonatomic,strong) DY778LATag *rank;
@property(nonatomic,strong) UILabel *score,*sourceLabel,*groupLabel;
@property(nonatomic,strong) DY778LAGroupSurface *card;
@property(nonatomic,strong) UIActivityIndicatorView *spinner;
@property(nonatomic,strong) DY778LAValuePill *scorePill;
@property(nonatomic,copy) NSString *boundUID;
@property(nonatomic) BOOL pending;
@property(nonatomic,strong) UIImageView *avatar;
@property(nonatomic,strong) UILabel *name;
@end
@implementation DY778LAContributorCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuse {
    if ((self=[super initWithStyle:style reuseIdentifier:reuse])) {
        self.selectionStyle=UITableViewCellSelectionStyleNone; self.backgroundColor=UIColor.clearColor; self.isAccessibilityElement=YES;
        self.backgroundView=[UIView new]; self.backgroundView.backgroundColor=UIColor.clearColor;
        self.backgroundConfiguration=UIBackgroundConfiguration.clearConfiguration;
        _card=[[DY778LAGroupSurface alloc] initIn:self.contentView]; UIView *card=_card; _rank=LATag(11); _avatar=LAAvatar(32); _name=LALabel(14,UIFontWeightSemibold,UIColor.labelColor,NO);
        _name.numberOfLines=2; [_name setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        [_name setContentHuggingPriority:UILayoutPriorityDefaultLow-1 forAxis:UILayoutConstraintAxisHorizontal];
        _scorePill = [DY778LAValuePill new];
        _score = LALabel(12, UIFontWeightBold, UIColor.labelColor, YES);
        _score.numberOfLines = 0;
        _score.lineBreakMode = NSLineBreakByCharWrapping;
        _score.textAlignment = NSTextAlignmentCenter;
        [_score setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
        _spinner=[[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        _spinner.hidesWhenStopped=YES; _spinner.color=DY778Accent(); _spinner.hidden=YES;
        _sourceLabel=LALabel(9,UIFontWeightMedium,UIColor.secondaryLabelColor,NO);
        _sourceLabel.textAlignment=NSTextAlignmentCenter; _sourceLabel.hidden=YES;
        LAPin(LAStack(@[LAStack(@[_spinner,_score],NO,4),_sourceLabel],YES,1), _scorePill, 8, 4, 4);
        [_rank setContentCompressionResistancePriority:UILayoutPriorityRequired-1 forAxis:UILayoutConstraintAxisHorizontal];
        _groupLabel=LALabel(10,UIFontWeightMedium,DY778Accent(),NO); _groupLabel.hidden=YES;
        UIStackView *identity=LAStack(@[_name,_groupLabel],YES,3);
        [identity setContentHuggingPriority:UILayoutPriorityDefaultLow-1 forAxis:UILayoutConstraintAxisHorizontal];
        LAPin(LAStack(@[_rank, _avatar, identity, _scorePill], NO, 6), card, 10, 8, 8);
        [_scorePill.widthAnchor constraintLessThanOrEqualToAnchor:card.widthAnchor multiplier:.44].active = YES;
    } return self;
}
- (void)setGrouped:(BOOL)grouped last:(BOOL)last { [self.card setGrouped:grouped last:last]; }
- (void)bind:(NSDictionary *)row avatarURLs:(NSArray *)urls rank:(NSString *)rank pk:(BOOL)pk {
    NSString *uid=DY778LAText(row[@"uid"]);
    if (![self.boundUID isEqual:uid]) { self.score.text=nil; LAPulse(self.score,NO); } self.boundUID=uid;
    LASetRank(self.rank,rank,NO); self.rank.hidden=!DY778LADisplayEnabled(@"contributorRank"); self.avatar.hidden=!DY778LADisplayEnabled(@"contributorAvatar"); self.scorePill.hidden=!DY778LADisplayEnabled(@"contributorScore"); self.name.text=LAStringOrNil(row[@"name"]) ?: @"昵称未公开";
    DY778LoadAvatarURLs(self.avatar,urls,DY778LAText(row[@"uid"]));
    NSString *score = pk ? DY778LASignedInteger(row[@"contribution"]) : DY778LAInteger(row[@"contribution"]);
    BOOL pending=!score.length && [row[@"pending"] boolValue];
    self.pending=pending; self.spinner.hidden=!pending;
    if (pending && self.window) [self.spinner startAnimating]; else [self.spinner stopAnimating];
    NSString *unit=[row[@"source"] isEqual:@"gift_observed"] ? @" 钻" : @" 分";
    LASetAnimatedText(self.score,score.length ? [DY778LAGroupedNumber(score) stringByAppendingString:unit] : pending ? @"获取中" : @"暂无分值");
    self.sourceLabel.text=DY778LAText(row[@"sourceLabel"]); self.sourceLabel.hidden=!self.sourceLabel.text.length || !DY778LADisplayEnabled(@"contributorSource");
    self.groupLabel.text=DY778LAText(row[@"groupLabel"]); self.groupLabel.hidden=!self.groupLabel.text.length || !DY778LADisplayEnabled(@"contributorGroup");
    LAPulse(self.score,pending);
    UIColor *tint=score.length ? (pk ? UIColor.systemIndigoColor : UIColor.systemTealColor) : UIColor.secondaryLabelColor;
    self.score.textColor=[score hasPrefix:@"-"] ? UIColor.systemRedColor : score.length ? UIColor.labelColor : UIColor.secondaryLabelColor;
    self.scorePill.backgroundColor=[tint colorWithAlphaComponent:.14];
    NSMutableArray *spoken=[NSMutableArray arrayWithObject:self.name.text];
    if (!self.rank.hidden) [spoken insertObject:[NSString stringWithFormat:@"第 %@ 名",rank] atIndex:0];
    if (!self.sourceLabel.hidden) [spoken addObject:self.sourceLabel.text];
    if (!self.scorePill.hidden) [spoken addObject:self.score.text];
    if (!self.groupLabel.hidden) [spoken insertObject:self.groupLabel.text atIndex:0];
    self.accessibilityLabel=[spoken componentsJoinedByString:@"，"];
}
- (void)prepareForReuse { [super prepareForReuse]; self.pending=NO; [self.spinner stopAnimating]; self.score.text=nil; self.boundUID=nil; self.groupLabel.text=nil; self.groupLabel.hidden=YES; self.sourceLabel.text=nil; self.sourceLabel.hidden=YES; LAPulse(self.score,NO); DY778LoadAvatarURLs(self.avatar,@[],@""); }
- (void)didMoveToWindow { [super didMoveToWindow];
    if (self.window && self.pending) [self.spinner startAnimating]; else [self.spinner stopAnimating]; LAPulse(self.score,self.pending);
}
@end

@interface DY778LAPKScoreRow : UIView
@property(nonatomic,strong) UILabel *rank,*name,*value;
@property(nonatomic,strong) UIImageView *avatar;
@property(nonatomic,strong) UIView *valuePill;
@property(nonatomic,copy) NSString *uid;
- (instancetype)initWithTeam:(BOOL)team;
@end
@implementation DY778LAPKScoreRow
- (instancetype)initWithTeam:(BOOL)team {
    if ((self=[super initWithFrame:CGRectZero])) {
        self.isAccessibilityElement=YES; _rank=LATag(11); _avatar=LAAvatar(26);
        _name=LALabel(12,UIFontWeightMedium,UIColor.labelColor,NO); _name.numberOfLines=2;

        _value=LALabel(13,UIFontWeightBold,UIColor.labelColor,YES); _value.numberOfLines=0;
        _value.font=[[UIFontMetrics metricsForTextStyle:UIFontTextStyleCaption1] scaledFontForFont:[UIFont monospacedDigitSystemFontOfSize:12.5 weight:UIFontWeightBold] maximumPointSize:21];
        _value.lineBreakMode=NSLineBreakByCharWrapping; _value.textAlignment=NSTextAlignmentCenter;
        _valuePill=[UIView new]; _valuePill.layer.cornerCurve=kCACornerCurveContinuous;
        _valuePill.backgroundColor=[(team ? DY778Accent() : UIColor.systemIndigoColor) colorWithAlphaComponent:.12];
        LAPin(_value,_valuePill,8,4,4);
        [_name setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        [_name setContentHuggingPriority:UILayoutPriorityDefaultLow-1 forAxis:UILayoutConstraintAxisHorizontal];
        [_rank setContentCompressionResistancePriority:UILayoutPriorityRequired-1 forAxis:UILayoutConstraintAxisHorizontal];
        [_value setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
        [_value setContentCompressionResistancePriority:UILayoutPriorityRequired-1 forAxis:UILayoutConstraintAxisHorizontal];
        NSArray *items=team ? @[_name,_valuePill] : @[_rank,_avatar,_name,_valuePill];
        LAPin(LAStack(items,NO,7),self,0,2,2);
        [_valuePill.widthAnchor constraintLessThanOrEqualToAnchor:self.widthAnchor multiplier:.44].active=YES;
    } return self;
}
- (void)layoutSubviews { [super layoutSubviews]; self.valuePill.layer.cornerRadius=MIN(20,CGRectGetHeight(self.valuePill.bounds)/2); }
@end
@interface DY778LAPKScoreView ()
@property(nonatomic,strong) UIStackView *stack;
@property(nonatomic,strong) UILabel *titleLabel,*gapLabel;
@property(nonatomic,strong) DY778LAValuePill *gapPill;
@property(nonatomic,strong) UIStackView *titleLine;
@property(nonatomic,strong) NSMutableDictionary<NSString *,DY778LAPKScoreRow *> *rowViews;
@property(nonatomic,copy) NSArray *shape,*seatOrder;
@end
@implementation DY778LAPKScoreView
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        self.backgroundColor=UIColor.clearColor; UIView *card=LACard(self);
        _titleLabel=LALabel(13,UIFontWeightBold,DY778Accent(),NO); _titleLabel.accessibilityTraits|=UIAccessibilityTraitHeader;
        _titleLabel.numberOfLines=2;
        _gapLabel=LALabel(12,UIFontWeightBold,UIColor.labelColor,YES); _gapLabel.numberOfLines=0; _gapLabel.textAlignment=NSTextAlignmentCenter;
        _gapPill=[DY778LAValuePill new]; _gapPill.backgroundColor=[UIColor.systemOrangeColor colorWithAlphaComponent:.22]; _gapPill.hidden=YES;
        LAPin(_gapLabel,_gapPill,8,5,5); _gapPill.isAccessibilityElement=YES;
        _titleLine=LAStack(@[_titleLabel,_gapPill],NO,8);
        [_titleLabel setContentHuggingPriority:UILayoutPriorityDefaultLow-1 forAxis:UILayoutConstraintAxisHorizontal];
        _stack=LAStack(@[_titleLine],YES,7); LAPin(_stack,card,11,10,10); _rowViews=[NSMutableDictionary new];

        [_gapPill.widthAnchor constraintLessThanOrEqualToAnchor:card.widthAnchor multiplier:.55].active=YES;
    } return self;
}
- (void)bindSeats:(NSArray *)seats teamScores:(NSArray *)teams anchor:(NSDictionary *)anchor profiles:(NSDictionary *)profiles finished:(BOOL)finished settled:(BOOL)settled {
    NSArray *ranked=DY778LAPKRankedSeats(seats,self.seatOrder); self.seatOrder=[ranked valueForKey:@"uid"];
    NSDictionary *gap=DY778LAPKGap(ranked,teams); self.gapPill.hidden=!gap || !DY778LADisplayEnabled(@"pkGap");
    LASetAnimatedText(self.gapLabel,gap[@"text"]); self.gapPill.accessibilityLabel=gap[@"accessibility"];
    NSMutableArray *rows=[NSMutableArray new];
    for (NSDictionary *seat in ranked) {
        NSString *uid=seat[@"uid"]; NSDictionary *profile=[uid isEqual:anchor[@"uid"]] ? anchor : profiles[uid];
        NSString *name=DY778LAText(profile[@"name"]);
        if (!name.length) name=@"主播资料加载中";
        [rows addObject:@{@"key":[@"anchor:" stringByAppendingString:uid],@"uid":uid,@"name":name,
            @"score":DY778LASignedInteger(seat[@"score"]),@"rank":seat[@"displayRank"],@"avatarURLs":DY778LAArray(profile[@"avatarURLs"]),@"team":@NO}];
    }
    NSArray *teamOrder=[teams sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
        unsigned long long x=[a[@"side"] longLongValue],y=[b[@"side"] longLongValue];
        return x<y ? NSOrderedAscending : x>y ? NSOrderedDescending : NSOrderedSame;
    }];
    for (NSDictionary *team in DY778LADisplayEnabled(@"pkTeamTotals") ? teamOrder : @[]) {
        NSString *score=DY778LASignedInteger(team[@"score"]),*side=DY778LAText(team[@"side"]); if (!score.length || !side.length) continue;
        [rows addObject:@{@"key":[@"team:" stringByAppendingString:side],@"uid":@"",@"name":[NSString stringWithFormat:@"第 %@ 队总分",side],
            @"score":score,@"rank":@"",@"avatarURLs":@[],@"team":@YES}];
    }
    NSArray *shape=[rows valueForKey:@"key"];
    if (![shape isEqual:self.shape]) {
        self.shape=shape;
        for (NSString *key in self.rowViews.allKeys) if (![shape containsObject:key]) { [self.rowViews[key] removeFromSuperview]; [self.rowViews removeObjectForKey:key]; }
        for (NSDictionary *row in rows) if (!self.rowViews[row[@"key"]]) self.rowViews[row[@"key"]]=[[DY778LAPKScoreRow alloc] initWithTeam:[row[@"team"] boolValue]];

        NSUInteger index=1;
        for (NSString *key in shape) {
            UIView *view=self.rowViews[key];
            if (index>=self.stack.arrangedSubviews.count || self.stack.arrangedSubviews[index]!=view) {
                [self.stack removeArrangedSubview:view]; [self.stack insertArrangedSubview:view atIndex:index];
            }
            index++;
        }
    }
    LASetAnimatedText(self.titleLabel,settled ? @"本场 PK · 结算排名" : finished ? @"PK 已结束 · 最后排名" : @"本场 PK · 实时排名");
    for (NSDictionary *row in rows) {
        DY778LAPKScoreRow *view=self.rowViews[row[@"key"]]; view.name.text=row[@"name"];
        if (![row[@"team"] boolValue]) {
            LASetRank(view.rank,row[@"rank"],NO);
            if (![view.uid isEqual:row[@"uid"]]) view.value.text=nil;
            view.uid=row[@"uid"]; DY778LoadAvatarURLs(view.avatar,row[@"avatarURLs"],view.uid);
        }
        NSString *score=DY778LASignedInteger(row[@"score"]); LASetAnimatedText(view.value,score.length ? DY778LAGroupedNumber(score) : @"—");
        view.value.textColor=[score hasPrefix:@"-"] ? UIColor.systemRedColor : UIColor.labelColor;
        NSString *place=![row[@"team"] boolValue] && [row[@"rank"] length] ? [NSString stringWithFormat:@"第 %@ 名，",row[@"rank"]] : @"";
        view.accessibilityLabel=[NSString stringWithFormat:@"%@%@，%@",place,row[@"name"],score.length ? [score stringByAppendingString:@" 分"] : @"分值未取得"];
    }
}
@end

@interface DY778LAJumpPrompt ()
@property(nonatomic,strong) UILabel *message;
@property(nonatomic,strong) UIButton *jump;
@property(nonatomic,strong) UIView *card;
@property(nonatomic,strong) UIActivityIndicatorView *spinner;
@end
@implementation DY778LAJumpPrompt
- (instancetype)initWithAnchor:(NSDictionary *)anchor {
    if ((self=[super initWithFrame:CGRectZero])) {
        self.accessibilityViewIsModal=YES; self.backgroundColor=[UIColor colorWithWhite:0 alpha:.45];
        UIButton *outside=[UIButton buttonWithType:UIButtonTypeCustom]; outside.isAccessibilityElement=NO;
        [outside addTarget:self action:@selector(tapCancel) forControlEvents:UIControlEventTouchUpInside]; LAPin(outside,self,0,0,0);
        UIScrollView *card=[UIScrollView new]; card.translatesAutoresizingMaskIntoConstraints=NO; card.backgroundColor=DY778CardBackground(); card.layer.cornerRadius=24; card.layer.cornerCurve=kCACornerCurveContinuous;
        card.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever; [self addSubview:card]; self.card=card;
        UIImageView *avatar=LAAvatar(60); DY778LoadAvatarURLs(avatar,DY778LAArray(anchor[@"avatarURLs"]),anchor[@"key"]);
        UILabel *name=LALabel(19,UIFontWeightBold,UIColor.labelColor,NO); name.text=LAStringOrNil(anchor[@"name"]) ?: @"这位主播"; name.numberOfLines=2; name.textAlignment=NSTextAlignmentCenter;
        _message=LALabel(14,UIFontWeightRegular,UIColor.secondaryLabelColor,NO); _message.numberOfLines=0; _message.textAlignment=NSTextAlignmentCenter;
        UIButton *back=DY778LAPill(@"取消",nil,nil,self,@selector(tapCancel)); _jump=DY778LAPill(@"一键跳转",nil,nil,self,@selector(tapJump));
        ((DY778LAPillButton *)_jump).fill.backgroundColor=DY778Accent(); [_jump setTitleColor:DY778AccentForeground() forState:UIControlStateNormal];
        UIStackView *buttons=LAStack(@[back,_jump],NO,10); buttons.distribution=UIStackViewDistributionFillEqually;
        _spinner=[[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium]; _spinner.color=DY778Accent(); _spinner.hidesWhenStopped=YES;
        UIStackView *stack=LAStack(@[avatar,name,_message,_spinner,buttons],YES,11); stack.translatesAutoresizingMaskIntoConstraints=NO; stack.alignment=UIStackViewAlignmentCenter; [card addSubview:stack];
        UILayoutGuide *safe=self.safeAreaLayoutGuide;
        NSLayoutConstraint *width=[card.widthAnchor constraintEqualToConstant:336]; width.priority=999;
        NSLayoutConstraint *height=[card.heightAnchor constraintEqualToAnchor:stack.heightAnchor constant:32]; height.priority=999;
        [NSLayoutConstraint activateConstraints:@[width,height,[card.widthAnchor constraintLessThanOrEqualToAnchor:safe.widthAnchor constant:-24],
            [card.heightAnchor constraintLessThanOrEqualToAnchor:safe.heightAnchor constant:-20],[card.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],[card.centerYAnchor constraintEqualToAnchor:safe.centerYAnchor],
            [stack.leadingAnchor constraintEqualToAnchor:card.contentLayoutGuide.leadingAnchor constant:18],[stack.trailingAnchor constraintEqualToAnchor:card.contentLayoutGuide.trailingAnchor constant:-18],
            [stack.topAnchor constraintEqualToAnchor:card.contentLayoutGuide.topAnchor constant:16],[stack.bottomAnchor constraintEqualToAnchor:card.contentLayoutGuide.bottomAnchor constant:-16],
            [stack.widthAnchor constraintEqualToAnchor:card.frameLayoutGuide.widthAnchor constant:-36],[buttons.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
            [_message.widthAnchor constraintEqualToAnchor:stack.widthAnchor],[name.widthAnchor constraintEqualToAnchor:stack.widthAnchor]]];
        [self setMessage:@"要进入这位主播的直播间吗？" canJump:YES];
    } return self;
}
- (void)showIn:(UIView *)host {
    LAPin(self,host,0,0,0); [host layoutIfNeeded];
    if (!UIAccessibilityIsReduceMotionEnabled()) { self.alpha=0; self.card.transform=CGAffineTransformMakeScale(.94,.94);
        [UIView animateWithDuration:.24 delay:0 usingSpringWithDamping:.90 initialSpringVelocity:0 options:UIViewAnimationOptionBeginFromCurrentState|UIViewAnimationOptionAllowUserInteraction animations:^{ self.alpha=1; self.card.transform=CGAffineTransformIdentity; } completion:nil]; }
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification,self.message);
}
- (void)setMessage:(NSString *)text canJump:(BOOL)enabled {
    LASetAnimatedText(self.message,text); self.jump.enabled=enabled; self.jump.alpha=enabled ? 1 : .55;
    BOOL waiting=!enabled && [text hasPrefix:@"正在"]; self.spinner.hidden=!waiting;
    if (waiting) [self.spinner startAnimating]; else [self.spinner stopAnimating];
}
- (void)tapCancel { if (self.cancel) self.cancel(); }
- (void)tapJump { if (self.jump.enabled && self.confirm) self.confirm(); }
- (BOOL)accessibilityPerformEscape { [self tapCancel]; return YES; }
@end
