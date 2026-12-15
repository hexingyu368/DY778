// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778CredentialPage.h"
#import "DY778Core.h"
#import <QuartzCore/QuartzCore.h>

@interface DY778CredentialCard : UIView
@property(nonatomic,strong) UIButton *saveButton;
@property(nonatomic,copy) dispatch_block_t confirm;
- (instancetype)initWithTitle:(NSString *)title detail:(NSString *)detail;
- (void)showIn:(UIView *)host;
@end

@implementation DY778CredentialCard {
    CAShapeLayer *_check;
    UIScrollView *_card;
    UILabel *_title;
}
- (instancetype)initWithTitle:(NSString *)title detail:(NSString *)detail {
    if (!(self=[super initWithFrame:CGRectZero])) return nil;
    self.accessibilityViewIsModal=YES;
    self.backgroundColor=[UIColor colorWithWhite:0 alpha:.36];
    _card=[UIScrollView new]; _card.backgroundColor=DY778CardBackground();
    _card.layer.cornerRadius=22; _card.layer.cornerCurve=kCACornerCurveContinuous;
    _card.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
    _card.translatesAutoresizingMaskIntoConstraints=NO; [self addSubview:_card];
    UIView *mark=[UIView new]; mark.backgroundColor=[UIColor.systemGreenColor colorWithAlphaComponent:.14];
    mark.layer.cornerRadius=22;
    _check=[CAShapeLayer layer]; _check.fillColor=nil; _check.strokeColor=UIColor.systemGreenColor.CGColor;
    _check.lineWidth=3.5; _check.lineCap=kCALineCapRound; _check.lineJoin=kCALineJoinRound;
    UIBezierPath *tick=[UIBezierPath bezierPath]; [tick moveToPoint:CGPointMake(11,22)];
    [tick addLineToPoint:CGPointMake(19,30)]; [tick addLineToPoint:CGPointMake(33,14)];
    _check.path=tick.CGPath; [mark.layer addSublayer:_check];
    _title=[UILabel new]; _title.text=title; _title.font=[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    _title.textColor=UIColor.labelColor; _title.textAlignment=NSTextAlignmentCenter; _title.numberOfLines=0;
    _title.adjustsFontForContentSizeCategory=YES; _title.accessibilityTraits|=UIAccessibilityTraitHeader;
    UILabel *body=[UILabel new]; body.text=detail; body.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    body.textColor=UIColor.secondaryLabelColor; body.textAlignment=NSTextAlignmentCenter; body.numberOfLines=0; body.adjustsFontForContentSizeCategory=YES;
    _saveButton=[UIButton buttonWithType:UIButtonTypeSystem]; [_saveButton setTitle:@"保存" forState:UIControlStateNormal];
    _saveButton.backgroundColor=DY778Accent(); [_saveButton setTitleColor:DY778AccentForeground() forState:UIControlStateNormal];
    _saveButton.layer.cornerRadius=22; _saveButton.titleLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    [_saveButton addTarget:self action:@selector(save) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:@[mark,_title,body,_saveButton]];
    stack.axis=UILayoutConstraintAxisVertical; stack.alignment=UIStackViewAlignmentCenter; stack.spacing=10;
    stack.translatesAutoresizingMaskIntoConstraints=NO; [_card addSubview:stack];
    UILayoutGuide *safe=self.safeAreaLayoutGuide, *content=_card.contentLayoutGuide;
    NSLayoutConstraint *width=[_card.widthAnchor constraintEqualToConstant:286], *height=[_card.heightAnchor constraintEqualToAnchor:stack.heightAnchor constant:36];
    width.priority=height.priority=999;
    [NSLayoutConstraint activateConstraints:@[width,height,[_card.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],[_card.centerYAnchor constraintEqualToAnchor:safe.centerYAnchor],
        [_card.widthAnchor constraintLessThanOrEqualToAnchor:safe.widthAnchor constant:-24],[_card.heightAnchor constraintLessThanOrEqualToAnchor:safe.heightAnchor constant:-16],
        [stack.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:18],[stack.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-18],
        [stack.topAnchor constraintEqualToAnchor:content.topAnchor constant:18],[stack.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-18],
        [stack.widthAnchor constraintEqualToAnchor:_card.frameLayoutGuide.widthAnchor constant:-36],
        [mark.widthAnchor constraintEqualToConstant:44],[mark.heightAnchor constraintEqualToConstant:44],[_title.widthAnchor constraintEqualToAnchor:stack.widthAnchor],
        [body.widthAnchor constraintEqualToAnchor:stack.widthAnchor],[_saveButton.widthAnchor constraintEqualToAnchor:stack.widthAnchor],[_saveButton.heightAnchor constraintGreaterThanOrEqualToConstant:44]]];
    return self;
}
- (void)showIn:(UIView *)host {
    [host endEditing:YES]; self.translatesAutoresizingMaskIntoConstraints=NO; [host addSubview:self];
    [NSLayoutConstraint activateConstraints:@[[self.leadingAnchor constraintEqualToAnchor:host.leadingAnchor],[self.trailingAnchor constraintEqualToAnchor:host.trailingAnchor],
        [self.topAnchor constraintEqualToAnchor:host.topAnchor],[self.bottomAnchor constraintEqualToAnchor:host.bottomAnchor]]];
    if (!UIAccessibilityIsReduceMotionEnabled()) {
        _card.transform=CGAffineTransformMakeScale(.96,.96); self.alpha=0;
        [UIView animateWithDuration:.20 animations:^{ self.alpha=1; self->_card.transform=CGAffineTransformIdentity; }];
        CABasicAnimation *draw=[CABasicAnimation animationWithKeyPath:@"strokeEnd"]; draw.fromValue=@0; draw.toValue=@1; draw.duration=.35;
        [_check addAnimation:draw forKey:@"draw"];
    }
    [[UINotificationFeedbackGenerator new] notificationOccurred:UINotificationFeedbackTypeSuccess];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification,_title);
}
- (void)save { if (self.saveButton.enabled && self.confirm) self.confirm(); }
@end

@interface DY778CredentialPage ()
@property(nonatomic,strong) WKWebView *web;
@property(nonatomic,strong) UILabel *status;
@property(nonatomic,strong) DY778CredentialCard *card;
@property(nonatomic,copy) id candidateID;
@property(nonatomic) BOOL visible, closed, reading, dirty, saving, started;
@property(nonatomic) NSUInteger epoch;
@end
@implementation DY778CredentialPage
- (void)viewDidLoad {
    [super viewDidLoad]; DY778StyleController(self); self.view.backgroundColor=DY778Background();
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(refreshWebsite)];
    self.navigationItem.rightBarButtonItem.accessibilityLabel=@"刷新获取网页";
    self.status=[UILabel new]; self.status.text=self.instructions; self.status.numberOfLines=0;
    self.status.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]; self.status.textColor=UIColor.secondaryLabelColor; self.status.adjustsFontForContentSizeCategory=YES;
    WKWebViewConfiguration *config=[WKWebViewConfiguration new]; config.websiteDataStore=WKWebsiteDataStore.nonPersistentDataStore;
    self.web=[[WKWebView alloc] initWithFrame:CGRectZero configuration:config]; self.web.navigationDelegate=self;
    if (self.browserUserAgent.length) self.web.customUserAgent=self.browserUserAgent;
    for (UIView *v in @[self.status,self.web]) { v.translatesAutoresizingMaskIntoConstraints=NO; [self.view addSubview:v]; }
    UILayoutGuide *safe=self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[[self.status.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],[self.status.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [self.status.topAnchor constraintEqualToAnchor:safe.topAnchor constant:10],[self.web.topAnchor constraintEqualToAnchor:self.status.bottomAnchor constant:10],
        [self.web.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],[self.web.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],[self.web.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor]]];
    [config.websiteDataStore.httpCookieStore addObserver:self];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(pause) name:UIApplicationWillResignActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(inspect) name:UIApplicationDidBecomeActiveNotification object:nil];
}
- (BOOL)isCurrent {
    return self.visible && !self.closed && self.viewIfLoaded.window && !self.isBeingDismissed && !self.isMovingFromParentViewController &&
        !self.navigationController.isBeingDismissed && self.navigationController.topViewController==self && UIApplication.sharedApplication.applicationState==UIApplicationStateActive;
}
- (void)dropCard { self.card.confirm=nil; [self.card removeFromSuperview]; self.card=nil; self.candidateID=nil; }
- (void)pause { ++self.epoch; self.reading=NO; self.saving=NO; self.dirty=NO; [self dropCard]; }
- (void)viewDidAppear:(BOOL)animated { [super viewDidAppear:animated]; self.visible=YES; [self inspect]; }
- (void)viewWillDisappear:(BOOL)animated { [super viewWillDisappear:animated]; self.visible=NO; [self pause]; }
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; [_web.configuration.websiteDataStore.httpCookieStore removeObserver:self]; [_web stopLoading]; }
- (void)readCandidate:(void (^)(NSDictionary *,NSString *))reply { reply(nil,nil); }
- (BOOL)storeCandidate:(NSDictionary *)candidate { return NO; }
- (void)startWebsite { [self.web loadRequest:[NSURLRequest requestWithURL:self.startURL]]; }
- (void)refreshWebsite {
    if (![self isCurrent] || self.saving) return;
    [self pause]; self.status.text=self.instructions;
    self.started=YES; [self startWebsite]; [self inspect];
}
- (void)inspect {
    if (![self isCurrent] || self.saving || self.card) return;
    if (self.reading) { self.dirty=YES; return; }
    self.reading=YES; NSUInteger epoch=self.epoch; __weak typeof(self) weak=self;
    [self readCandidate:^(NSDictionary *candidate,NSString *reason) {
        DY778CredentialPage *page=weak; if (!page || page.epoch!=epoch || ![page isCurrent]) return;
        page.reading=NO;
        BOOL reread=page.dirty; page.dirty=NO;
        if (!candidate[@"identity"]) {
            [page dropCard]; page.status.text=reason ?: page.instructions;
            if (!page.started) { page.started=YES; [page startWebsite]; }
            else if (reread) [page inspect];
            return;
        }
        [page dropCard]; page.candidateID=candidate[@"identity"];
        page.card=[[DY778CredentialCard alloc] initWithTitle:page.resultTitle detail:page.resultDetail];
        page.card.confirm=^{ [weak save]; }; [page.card showIn:page.view];
    }];
}
- (void)save {
    if (![self isCurrent] || self.saving || !self.candidateID) return;
    self.saving=YES; self.card.saveButton.enabled=NO; self.reading=NO; self.dirty=NO;
    NSUInteger epoch=++self.epoch; __weak typeof(self) weak=self;
    [self readCandidate:^(NSDictionary *candidate,NSString *reason) {
        DY778CredentialPage *page=weak;
        if (!page || page.epoch!=epoch || !page.saving || ![page isCurrent]) return;
        page.saving=NO;
        if (![page.candidateID isEqual:candidate[@"identity"]]) {
            [page dropCard]; page.status.text=reason ?: @"会话发生变化，正在重新确认。"; [page inspect]; return;
        }
        if (![page storeCandidate:candidate]) {
            page.card.saveButton.enabled=YES; DY778Toast(@"保存未完成，请检查当前会话后重试"); return;
        }
        DY778SuccessToast(page.savedMessage); [page close];
    }];
}
- (void)close {
    if (self.closed) return;
    self.closed=YES; [self pause]; [self.web stopLoading];
    UINavigationController *nav=self.navigationController;
    if (nav.topViewController==self && nav.viewControllers.count>1) [nav popViewControllerAnimated:YES];
    else if (nav.viewControllers.firstObject==self && nav.presentingViewController) [nav dismissViewControllerAnimated:YES completion:nil];
    else if (!nav && self.presentingViewController) [self dismissViewControllerAnimated:YES completion:nil];
}
- (void)cookiesDidChange:(WKHTTPCookieStore *)store { [self inspect]; }
- (void)webView:(WKWebView *)web didFinishNavigation:(WKNavigation *)navigation { [self inspect]; }
- (void)webView:(WKWebView *)web didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    if ([self isCurrent] && error.code!=NSURLErrorCancelled) self.status.text=@"网页暂时无法打开，请检查网络后点右上角刷新。";
}
- (void)webView:(WKWebView *)web decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))done {
    NSURL *url=action.request.URL; NSString *host=url.host.lowercaseString;
    BOOL official=[url.scheme.lowercaseString isEqual:@"https"] && !url.user && !url.password && (!url.port || url.port.integerValue==443) && ([host isEqual:@"douyin.com"] || [host hasSuffix:@".douyin.com"]);
    done(official && action.targetFrame ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
    if (official && !action.targetFrame) [web loadRequest:action.request];
}
@end
