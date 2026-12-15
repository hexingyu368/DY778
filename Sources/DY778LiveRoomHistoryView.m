// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveRoomHistoryView.h"

@interface DY778LiveRoomHistoryView ()
@property(nonatomic,strong) UIActivityIndicatorView *spinner;
@property(nonatomic,strong) UILabel *message;
@property(nonatomic,strong) UIButton *retry,*back;
@property(nonatomic,copy) NSString *status;
@property(nonatomic) BOOL loading,canRetry;
@property(nonatomic,strong) UIView *transitionCover;
@property(nonatomic,weak) UIWindow *transitionWindow;
@property(nonatomic) BOOL returnTransitionPrepared;
@end
@implementation DY778LiveRoomHistoryView
- (void)captureTransitionFromView:(UIView *)view {
    [self captureTransitionFromView:view forReturn:NO];
}
- (void)prepareReturnTransitionFromView:(UIView *)view {
    [self captureTransitionFromView:view forReturn:YES];
}
- (void)captureTransitionFromView:(UIView *)view forReturn:(BOOL)prepare {
    UIWindow *window=view.window;
    if (!window || CGRectIsEmpty(view.bounds)) return;
    UIView *snapshot=[view snapshotViewAfterScreenUpdates:NO];
    if (!snapshot) return;
    [self finishTransitionAnimated:NO];
    UIView *cover=[[UIView alloc] initWithFrame:[view convertRect:view.bounds toView:window]];
    cover.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    cover.backgroundColor=view.backgroundColor ?: UIColor.systemBackgroundColor;
    cover.accessibilityElementsHidden=YES;
    snapshot.frame=cover.bounds; snapshot.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    [cover addSubview:snapshot];

    if (prepare) {
        cover.frame=self.view.bounds; [self.view insertSubview:cover atIndex:0];
    } else [window addSubview:cover];
    self.transitionCover=cover; self.transitionWindow=window; self.returnTransitionPrepared=prepare;
}
- (void)showPreparedReturnTransition {
    if (!self.returnTransitionPrepared) return;
    UIWindow *window=self.transitionWindow;
    if (!window) { [self finishTransitionAnimated:NO]; return; }
    UIView *cover=self.transitionCover;
    cover.frame=[self.view convertRect:self.view.bounds toView:window];
    [window addSubview:cover]; self.returnTransitionPrepared=NO;
}
- (void)finishTransitionAnimated:(BOOL)animated {
    UIView *cover=self.transitionCover; self.transitionCover=nil;
    self.transitionWindow=nil; self.returnTransitionPrepared=NO;
    if (!cover) return;
    if (!animated || UIAccessibilityIsReduceMotionEnabled()) { [cover removeFromSuperview]; return; }
    cover.userInteractionEnabled=NO;
    [UIView animateWithDuration:.18 animations:^{ cover.alpha=0; } completion:^(__unused BOOL finished){ [cover removeFromSuperview]; }];
}
- (void)dealloc { [_transitionCover removeFromSuperview]; }
- (void)loadView {
    self.view=[UIView new]; self.view.backgroundColor=UIColor.clearColor; self.view.opaque=NO;
    self.spinner=[[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    self.spinner.color=UIColor.whiteColor; self.spinner.hidesWhenStopped=YES;
    self.message=[UILabel new]; self.message.textColor=UIColor.whiteColor;
    self.message.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody]; self.message.adjustsFontForContentSizeCategory=YES;
    self.message.numberOfLines=0; self.message.textAlignment=NSTextAlignmentCenter;
    self.retry=[UIButton buttonWithType:UIButtonTypeSystem]; [self.retry setTitle:@"重新进入" forState:UIControlStateNormal];
    [self.retry addTarget:self action:@selector(retryTapped) forControlEvents:UIControlEventTouchUpInside];
    self.back=[UIButton buttonWithType:UIButtonTypeSystem]; [self.back setTitle:@"返回上一直播间" forState:UIControlStateNormal];
    [self.back addTarget:self action:@selector(backTapped) forControlEvents:UIControlEventTouchUpInside];
    for (UIButton *button in @[self.retry,self.back]) {
        button.tintColor=UIColor.whiteColor; button.titleLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
        button.titleLabel.adjustsFontForContentSizeCategory=YES; button.layer.cornerRadius=14;
        button.backgroundColor=[UIColor colorWithWhite:1 alpha:.10];
        [button.heightAnchor constraintGreaterThanOrEqualToConstant:48].active=YES;
    }
    UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:@[self.spinner,self.message,self.retry,self.back]];
    stack.axis=UILayoutConstraintAxisVertical; stack.alignment=UIStackViewAlignmentFill; stack.spacing=18;
    stack.translatesAutoresizingMaskIntoConstraints=NO; [self.view addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[[stack.centerYAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerYAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:32],
        [stack.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-32]]];
    [self showStatus:self.status ?: @"正在切换直播间…" loading:self.loading canRetry:self.canRetry];
}
- (void)showStatus:(NSString *)message loading:(BOOL)loading canRetry:(BOOL)canRetry {
    self.status=message; self.loading=loading; self.canRetry=canRetry;
    if (!loading) [self finishTransitionAnimated:NO];
    if (!self.isViewLoaded) return;
    void (^update)(void)=^{
        self.view.backgroundColor=loading ? UIColor.clearColor : [UIColor colorWithWhite:.055 alpha:1];
        self.view.opaque=!loading;
        self.spinner.hidden=loading;
        self.message.hidden=loading;
        self.message.text=message; self.retry.hidden=loading || !canRetry;
        self.back.hidden=loading;
        [self.back setTitle:loading ? @"取消并返回上一直播间" : @"返回上一直播间" forState:UIControlStateNormal];
        [self.spinner stopAnimating];
        [self.view layoutIfNeeded];
    };
    update();
}
- (void)retryTapped { if (self.retryAction) self.retryAction(); }
- (void)backTapped { if (self.backAction) self.backAction(); }
- (BOOL)prefersStatusBarHidden { return YES; }
@end
