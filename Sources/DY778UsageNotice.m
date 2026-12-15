// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778UsageNotice.h"
#import "DY778UsageNoticePolicy.h"
#import "DY778Core.h"
#import <QuartzCore/QuartzCore.h>

static NSString *const DY778UsageRevision = @"1.0-6.usage.v1";
static NSString *const DY778UsageAcceptedOnceKey = @"usage.acceptedOnce";
static NSString *const DY778UsageAcceptedKey = @"usage.acceptedRevision";

BOOL DY778UsageNoticeAccepted(void) {
    NSUserDefaults *prefs = DY778Preferences();
    BOOL accepted = DY778UsagePreviouslyAccepted([prefs boolForKey:DY778UsageAcceptedOnceKey], [prefs stringForKey:DY778UsageAcceptedKey].UTF8String);
    if (accepted && ![prefs boolForKey:DY778UsageAcceptedOnceKey]) [prefs setBool:YES forKey:DY778UsageAcceptedOnceKey];
    return accepted;
}

@interface DY778UsageNoticeController : UIViewController <UITextViewDelegate> {
    DY778UsageReadingClock _readingClock;
}
@property(nonatomic) BOOL requiresAcknowledgement;
@property(nonatomic) BOOL visible;
@property(nonatomic) BOOL finishing;
@property(nonatomic, copy) void (^completion)(BOOL accepted);
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic, strong) UIButton *confirmButton;
@property(nonatomic, strong) UITextView *bodyView;
@property(nonatomic, strong) NSLayoutConstraint *bodyHeight;
@end

@implementation DY778UsageNoticeController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = DY778InterfaceStyle();
    self.view.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:.46];
    self.view.accessibilityViewIsModal = YES;
    UIView *card = [UIView new];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = DY778CardBackground();
    card.layer.cornerRadius = 26;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.clipsToBounds = YES;
    [self.view addSubview:card];

    UILabel *title = [UILabel new];
    title.text = @"使用须知";
    title.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleTitle2] scaledFontForFont:[UIFont boldSystemFontOfSize:22] maximumPointSize:30];
    title.adjustsFontForContentSizeCategory = YES;
    title.textColor = UIColor.labelColor;
    title.textAlignment = NSTextAlignmentCenter;
    title.numberOfLines = 0;
    title.accessibilityTraits |= UIAccessibilityTraitHeader;
    UILabel *subtitle = [UILabel new];
    subtitle.text = @"DY778 · 免费使用";
    subtitle.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    subtitle.adjustsFontForContentSizeCategory = YES;
    subtitle.textColor = DY778Accent();
    subtitle.textAlignment = NSTextAlignmentCenter;
    subtitle.numberOfLines = 0;

    UITextView *body = [UITextView new];
    self.bodyView = body;
    body.delegate = self;
    body.editable = NO;
    body.selectable = YES;
    body.backgroundColor = UIColor.clearColor;
    body.textContainerInset = UIEdgeInsetsZero;
    body.textContainer.lineFragmentPadding = 0;
    body.scrollEnabled = NO;
    body.linkTextAttributes = @{NSForegroundColorAttributeName: DY778Accent(), NSUnderlineStyleAttributeName: @(NSUnderlineStyleSingle)};
    [body setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisVertical];
    [self updateBody];

    UIButton *confirm = [UIButton buttonWithType:UIButtonTypeSystem];
    self.confirmButton = confirm;
    confirm.titleLabel.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleHeadline] scaledFontForFont:[UIFont boldSystemFontOfSize:17] maximumPointSize:26];
    confirm.titleLabel.adjustsFontForContentSizeCategory = YES;
    confirm.titleLabel.numberOfLines = 0;
    confirm.titleLabel.textAlignment = NSTextAlignmentCenter;
    confirm.contentEdgeInsets = UIEdgeInsetsMake(13, 10, 13, 10);
    confirm.layer.cornerRadius = 15;
    [confirm addTarget:self action:@selector(confirm) forControlEvents:UIControlEventTouchUpInside];
    UIButton *cancel = [UIButton buttonWithType:UIButtonTypeSystem];
    [cancel setTitle:self.requiresAcknowledgement ? @"暂不进入" : @"返回设置" forState:UIControlStateNormal];
    cancel.titleLabel.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline] scaledFontForFont:[UIFont systemFontOfSize:15] maximumPointSize:22];
    cancel.titleLabel.adjustsFontForContentSizeCategory = YES;
    cancel.tintColor = UIColor.secondaryLabelColor;
    [cancel addTarget:self action:@selector(cancel) forControlEvents:UIControlEventTouchUpInside];

    UIScrollView *scroll = [UIScrollView new];
    scroll.alwaysBounceVertical = NO;
    scroll.showsVerticalScrollIndicator = YES;
    scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    UIStackView *content = [[UIStackView alloc] initWithArrangedSubviews:@[title, subtitle, body]];
    content.axis = UILayoutConstraintAxisVertical;
    content.spacing = 18;
    [content setCustomSpacing:5 afterView:title];
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:content];
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[scroll, confirm, cancel]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 16;
    [stack setCustomSpacing:2 afterView:confirm];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:stack];
    NSLayoutConstraint *width = [card.widthAnchor constraintEqualToConstant:460];
    width.priority = UILayoutPriorityDefaultHigh;
    self.bodyHeight = [body.heightAnchor constraintEqualToConstant:360];
    NSLayoutConstraint *scrollHeight = [scroll.heightAnchor constraintEqualToAnchor:content.heightAnchor];
    scrollHeight.priority = UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[
        width,
        [card.centerXAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerXAnchor],
        [card.centerYAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerYAnchor],
        [card.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:16],
        [card.trailingAnchor constraintLessThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-16],
        [card.topAnchor constraintGreaterThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:12],
        [card.bottomAnchor constraintLessThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-12],
        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:22],
        [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-22],
        [stack.topAnchor constraintEqualToAnchor:card.topAnchor constant:20],
        [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],
        self.bodyHeight, scrollHeight,
        [content.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor],
        [content.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor],
        [content.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor],
        [content.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor],
        [content.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor],
        [scroll.heightAnchor constraintGreaterThanOrEqualToConstant:40],
        [confirm.heightAnchor constraintGreaterThanOrEqualToConstant:50],
        [cancel.heightAnchor constraintGreaterThanOrEqualToConstant:44]
    ]];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(pauseReading) name:UIApplicationWillResignActiveNotification object:nil];
    [center addObserver:self selector:@selector(updateReading) name:UIApplicationDidBecomeActiveNotification object:nil];
    [center addObserver:self selector:@selector(contentSizeChanged) name:UIContentSizeCategoryDidChangeNotification object:nil];
    [self updateReading];
}
- (void)updateBody {
    UIFont *font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody] scaledFontForFont:[UIFont systemFontOfSize:15] maximumPointSize:28];
    NSMutableParagraphStyle *paragraph = [NSMutableParagraphStyle new];
    paragraph.lineSpacing = 5;
    paragraph.paragraphSpacing = 14;
    NSString *warning = @"本插件仅用于个人学习与交流，不得用于商业用途。";
    NSString *consent = @"点击“我已知晓”并继续使用，即表示本人已阅读并知悉以上内容。";
    NSString *text = [NSString stringWithFormat:@"%@\n本插件免费提供，请勿购买或付费获取。请遵守平台规则，按需开启功能；自动互动等功能的使用结果以平台实际处理为准。\n版本说明\n仅在抖音 39.9.0 版本测试使用，其他版本可能存在兼容性差异。如遇异常，请先关闭相关功能。\n开源项目 · GitHub\n交流与更新 · TG 频道\n%@", warning, consent];
    NSMutableAttributedString *body = [[NSMutableAttributedString alloc] initWithString:text attributes:@{
        NSFontAttributeName: font, NSForegroundColorAttributeName: UIColor.secondaryLabelColor,
        NSParagraphStyleAttributeName: paragraph
    }];
    UIFont *emphasis = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleHeadline] scaledFontForFont:[UIFont boldSystemFontOfSize:17] maximumPointSize:30];
    [body addAttributes:@{NSFontAttributeName: emphasis, NSForegroundColorAttributeName: UIColor.systemRedColor} range:[text rangeOfString:warning]];
    [body addAttributes:@{NSFontAttributeName: [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline], NSForegroundColorAttributeName: UIColor.labelColor} range:[text rangeOfString:@"版本说明"]];
    [body addAttribute:NSLinkAttributeName value:@"https://github.com/jijiang2333/DY778" range:[text rangeOfString:@"开源项目 · GitHub"]];
    [body addAttribute:NSLinkAttributeName value:@"https://t.me/JiJiang_778" range:[text rangeOfString:@"交流与更新 · TG 频道"]];
    [body addAttribute:NSForegroundColorAttributeName value:UIColor.labelColor range:[text rangeOfString:consent]];
    self.bodyView.attributedText = body;
}
- (void)contentSizeChanged {
    [self updateBody];
    [self.view setNeedsLayout];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat width = CGRectGetWidth(self.bodyView.bounds);
    if (width <= 0) return;
    CGFloat desired = ceil([self.bodyView sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
    if (fabs(self.bodyHeight.constant - desired) > .5) self.bodyHeight.constant = desired;
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    self.visible = YES;
    [self updateReading];
    if (self.requiresAcknowledgement && !self.timer) {
        __weak typeof(self) weakSelf = self;
        self.timer = [NSTimer timerWithTimeInterval:.1 repeats:YES block:^(__unused NSTimer *timer) { [weakSelf updateReading]; }];
        [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes];
    }
}
- (void)viewWillDisappear:(BOOL)animated {
    [self pauseReading];
    self.visible = NO;
    [self.timer invalidate];
    self.timer = nil;
    [super viewWillDisappear:animated];
}
- (void)pauseReading {
    DY778UsageReadingUpdate(&_readingClock, CACurrentMediaTime(), false);
    [self updateButton];
}
- (void)updateReading {
    BOOL reading = self.visible && !self.finishing && self.view.window && UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    DY778UsageReadingUpdate(&_readingClock, CACurrentMediaTime(), reading);
    [self updateButton];
}
- (void)updateButton {
    unsigned remaining = self.requiresAcknowledgement ? DY778UsageReadingRemaining(&_readingClock) : 0;
    BOOL enabled = !self.finishing && (!self.requiresAcknowledgement || DY778UsageReadingCanConfirm(&_readingClock));
    self.confirmButton.enabled = enabled;
    [self.confirmButton setTitle:remaining ? [NSString stringWithFormat:@"请阅读（%u 秒）", remaining] : @"我已知晓" forState:UIControlStateNormal];
    self.confirmButton.backgroundColor = enabled ? DY778Accent() : UIColor.tertiarySystemFillColor;
    [self.confirmButton setTitleColor:DY778AccentForeground() forState:UIControlStateNormal];
    [self.confirmButton setTitleColor:UIColor.secondaryLabelColor forState:UIControlStateDisabled];
    self.confirmButton.accessibilityHint = remaining ? @"请在前台阅读满五秒后确认" : @"确认已阅读并继续使用";
}
- (void)confirm {
    if (self.finishing) return;
    [self updateReading];
    if (self.requiresAcknowledgement && !DY778UsageReadingCanConfirm(&_readingClock)) return;
    [DY778Preferences() setObject:DY778UsageRevision forKey:DY778UsageAcceptedKey];
    [DY778Preferences() setBool:YES forKey:DY778UsageAcceptedOnceKey];
    [self finish:YES];
}
- (void)cancel { [self finish:!self.requiresAcknowledgement]; }
- (void)finish:(BOOL)accepted {
    if (self.finishing) return;
    self.finishing = YES;
    [self pauseReading];
    [self.timer invalidate];
    self.timer = nil;
    void (^completion)(BOOL) = self.completion;
    self.completion = nil;
    [self dismissViewControllerAnimated:!UIAccessibilityIsReduceMotionEnabled() completion:^{ if (completion) completion(accepted); }];
}
- (BOOL)textView:(UITextView *)textView shouldInteractWithURL:(NSURL *)url inRange:(NSRange)range interaction:(UITextItemInteraction)interaction {
    if (![@[@"https://github.com/jijiang2333/DY778", @"https://t.me/JiJiang_778"] containsObject:url.absoluteString]) return NO;
    [self pauseReading];
    [UIApplication.sharedApplication openURL:url options:@{} completionHandler:^(BOOL success) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self updateReading];
            if (!success) DY778Toast(@"暂时无法打开链接，请稍后重试");
        });
    }];
    return NO;
}
- (UIStatusBarStyle)preferredStatusBarStyle { return DY778InterfaceStyle() == UIUserInterfaceStyleDark ? UIStatusBarStyleLightContent : UIStatusBarStyleDarkContent; }
- (void)dealloc { [self.timer invalidate]; [NSNotificationCenter.defaultCenter removeObserver:self]; }
@end

BOOL DY778PresentUsageNotice(UIViewController *source, void (^completion)(BOOL accepted)) {
    if (!NSThread.isMainThread || !source.view.window || source.presentedViewController || source.isBeingDismissed || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return NO;
    DY778UsageNoticeController *notice = [DY778UsageNoticeController new];
    notice.requiresAcknowledgement = !DY778UsageNoticeAccepted();
    notice.completion = completion;
    notice.modalPresentationStyle = UIModalPresentationOverFullScreen;
    notice.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    notice.modalInPresentation = YES;
    [source presentViewController:notice animated:!UIAccessibilityIsReduceMotionEnabled() completion:nil];
    return YES;
}
