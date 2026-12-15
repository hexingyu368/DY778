// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778QuickSettings.h"
#import "DY778Core.h"
#import "DY778HomeInteraction.h"
#import "DY778AccountSwitch.h"
#import <UIKit/UIGestureRecognizerSubclass.h>

static char QuickCardKey;
static NSMapTable *QuickCards;

@interface DY778QuickContentPan : UIPanGestureRecognizer
@end
@implementation DY778QuickContentPan
- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)other {
    UIView *ancestor=other.view;
    return ancestor && ancestor!=self.view && [self.view isDescendantOfView:ancestor] &&
        ([other isKindOfClass:UIPanGestureRecognizer.class] || [other isKindOfClass:UISwipeGestureRecognizer.class]);
}
- (BOOL)shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    return [self canPreventGestureRecognizer:other];
}
- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
@end

@interface DY778QuickCard : UIViewController <UIPopoverPresentationControllerDelegate, UIGestureRecognizerDelegate>
@property(nonatomic,weak) UIWindow *host;
@property(nonatomic,strong) UIView *card;
@property(nonatomic,strong) UIControl *shade;
@property(nonatomic,strong) UIViewController *content;
@property(nonatomic,strong) UIAlertController *menu;
@property(nonatomic) CGRect keyboard;
@property(nonatomic) CGPoint dragStart;
@property(nonatomic) BOOL dragging;
@property(nonatomic) CGRect available;
@property(nonatomic,strong) UIView *grip;
@property(nonatomic,strong) UIView *gripLine;
@property(nonatomic) BOOL mounted;
- (void)close;
@end

BOOL DY778QuickCardIsOpen(UIWindow *host) {
    DY778QuickCard *card=[QuickCards objectForKey:(id)host.windowScene ?: UIApplication.sharedApplication];
    if (card.mounted && card.viewIfLoaded.window!=card.host &&
        !card.presentedViewController && !card.content.presentedViewController &&
        !card.parentViewController.presentedViewController) {
        [card close];
        return NO;
    }
    return card!=nil;
}
BOOL DY778QuickOwnsController(UIViewController *controller) {
    for (NSUInteger i=0;controller && i<32;i++) {
        if ([controller isKindOfClass:DY778QuickCard.class]) return YES;
        controller=controller.parentViewController ?: controller.presentingViewController;
    }
    return NO;
}
BOOL DY778CloseQuickCard(UIViewController *controller) {
    for (;controller;controller=controller.parentViewController) {
        if ([controller isKindOfClass:DY778QuickCard.class]) {
            [(DY778QuickCard *)controller close];
            return YES;
        }
    }
    return NO;
}
static CGRect DY778QuickCardFrame(CGRect available, CGFloat width, CGFloat height, CGFloat x, CGFloat y, CGFloat contentHeight) {
    CGFloat maxWidth=MAX(1,available.size.width-8), maxHeight=MAX(1,available.size.height-8);
    CGFloat w=MIN(maxWidth,MAX(276,MIN(560,available.size.width)*MIN(1,MAX(.72,width))));
    CGFloat h=MIN(maxHeight,MAX(220,MIN(760,available.size.height)*MIN(1,MAX(.5,height))));
    if (contentHeight>0) h=MIN(h,MAX(220,ceil(contentHeight)));
    return CGRectMake(available.origin.x+4+(maxWidth-w)*MIN(1,MAX(0,x)),
                      available.origin.y+4+(maxHeight-h)*MIN(1,MAX(0,y)),w,h);
}
@implementation DY778QuickCard
- (void)viewDidLoad {
    [super viewDidLoad];
    self.definesPresentationContext=YES;
    self.overrideUserInterfaceStyle=DY778InterfaceStyle();
    self.view.backgroundColor=UIColor.clearColor;
    DY778QuickContentPan *pan=[[DY778QuickContentPan alloc] initWithTarget:nil action:NULL];
    pan.delegate=self;
    pan.cancelsTouchesInView=NO;
    pan.delaysTouchesBegan=NO;
    pan.delaysTouchesEnded=NO;
    [self.view addGestureRecognizer:pan];
    UIControl *shade=[UIControl new];
    self.shade=shade;
    shade.frame=self.view.bounds;
    shade.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    shade.backgroundColor=[UIColor colorWithWhite:0 alpha:.42];
    shade.accessibilityLabel=@"关闭快捷设置";
    [shade addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:shade];
    self.card=[UIView new];
    self.card.backgroundColor=DY778Background();
    self.card.layer.cornerRadius=22;
    self.card.layer.cornerCurve=kCACornerCurveContinuous;
    self.card.clipsToBounds=YES;
    self.view.accessibilityViewIsModal=YES;
    [self.view addSubview:self.card];
    self.grip=[UIView new];
    self.grip.backgroundColor=DY778Background();
    self.gripLine=[UIView new];
    self.gripLine.backgroundColor=UIColor.tertiaryLabelColor;
    self.gripLine.layer.cornerRadius=2.5;
    [self.grip addSubview:self.gripLine];
    [self.card addSubview:self.grip];
    UIPanGestureRecognizer *move=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(moveCard:)];
    [self.grip addGestureRecognizer:move];
    self.card.hidden=YES;
    self.shade.hidden=YES;
    NSNotificationCenter *center=NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(preferencesChanged:) name:DY778PreferencesChangedNotification object:nil];
    [center addObserver:self selector:@selector(hostHidden:) name:UIWindowDidBecomeHiddenNotification object:self.host];
    if (self.host.windowScene) [center addObserver:self selector:@selector(hostHidden:) name:UISceneDidDisconnectNotification object:self.host.windowScene];
    for (NSString *name in @[UIKeyboardWillChangeFrameNotification,UIKeyboardWillHideNotification])
        [center addObserver:self selector:@selector(keyboardChanged:) name:name object:nil];
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return [gesture isKindOfClass:DY778QuickContentPan.class] && [other.view isDescendantOfView:self.card];
}
- (void)hostHidden:(NSNotification *)note { [self close]; }
- (void)keyboardChanged:(NSNotification *)note {
    self.keyboard=[note.name isEqual:UIKeyboardWillHideNotification] ? CGRectZero : [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    [self.view setNeedsLayout];
}
- (void)preferencesChanged:(NSNotification *)note {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ [self preferencesChanged:note]; }); return; }
    NSString *key=note.userInfo[@"key"];
    if (!key.length || [key isEqual:@"appearance"]) {
        self.overrideUserInterfaceStyle=DY778InterfaceStyle();
        self.content.overrideUserInterfaceStyle=self.overrideUserInterfaceStyle;
    }
    if (!key.length || [key hasPrefix:@"quickSettings."]) [self.view setNeedsLayout];
}
- (void)moveCard:(UIPanGestureRecognizer *)pan {
    self.dragging=pan.state==UIGestureRecognizerStateBegan || pan.state==UIGestureRecognizerStateChanged;
    if (pan.state==UIGestureRecognizerStateBegan) self.dragStart=self.card.frame.origin;
    if (pan.state==UIGestureRecognizerStateCancelled || pan.state==UIGestureRecognizerStateFailed) {
        [self.view setNeedsLayout]; return;
    }
    CGPoint delta=[pan translationInView:self.view];
    CGRect frame=self.card.frame;
    CGFloat dx=MAX(0,self.available.size.width-8-frame.size.width);
    CGFloat dy=MAX(0,self.available.size.height-8-frame.size.height);
    CGFloat left=self.available.origin.x+4, top=self.available.origin.y+4;
    frame.origin.x=MIN(left+dx,MAX(left,self.dragStart.x+delta.x));
    frame.origin.y=MIN(top+dy,MAX(top,self.dragStart.y+delta.y));
    self.card.frame=frame;
    if (pan.state==UIGestureRecognizerStateEnded) {
        if (dx>0) DY778Set(@"quickSettings.x",@((frame.origin.x-left)/dx));
        if (dy>0) DY778Set(@"quickSettings.y",@((frame.origin.y-top)/dy));
    }
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect available=UIEdgeInsetsInsetRect(self.view.bounds,self.view.safeAreaInsets);
    if (!CGRectIsEmpty(self.keyboard)) {
        CGRect kb=[self.view convertRect:self.keyboard fromCoordinateSpace:self.host.screen.coordinateSpace];
        if (CGRectIntersectsRect(kb,available) && CGRectGetMaxY(kb)>=CGRectGetMaxY(available)-1)
            available.size.height=MAX(1,CGRectGetMinY(kb)-CGRectGetMinY(available));
    }
    self.available=available;
    CGFloat handleHeight=26, bottomPadding=12, fitted=0;
    UINavigationController *navigation=(UINavigationController *)self.content;
    UIViewController *page=navigation.topViewController;

    if ((navigation.transitionCoordinator.isInteractive || (navigation.transitionCoordinator.isAnimated && navigation.transitionCoordinator.containerView.window==self.card.window && [navigation.transitionCoordinator.containerView isDescendantOfView:navigation.view])) && !CGRectIsEmpty(self.card.frame) && CGRectContainsRect(available,self.card.frame)) return;
    if ([page.viewIfLoaded isKindOfClass:UITableView.class] && !page.transitionCoordinator) {
        UITableView *table=(UITableView *)page.viewIfLoaded;

        CGFloat top=navigation.navigationBarHidden ? 0 : CGRectGetMaxY(navigation.navigationBar.frame);
        if (table.contentSize.height>0)
            fitted=handleHeight+MAX(0,top)+table.contentSize.height+table.contentInset.top+table.contentInset.bottom+bottomPadding;
    }
    CGRect frame=DY778QuickCardFrame(available,DY778Number(@"quickSettings.width"),DY778Number(@"quickSettings.height"),
                                     DY778Number(@"quickSettings.x"),DY778Number(@"quickSettings.y"),fitted);
    if (!self.dragging && !CGRectEqualToRect(self.card.frame,frame)) self.card.frame=frame;
    self.card.alpha=MAX(.35,MIN(1,DY778Number(@"quickSettings.opacity")));
    self.grip.frame=CGRectMake(0,0,self.card.bounds.size.width,handleHeight);
    self.gripLine.frame=CGRectMake(CGRectGetMidX(self.grip.bounds)-20,11,40,5);
    CGRect content=UIEdgeInsetsInsetRect(self.card.bounds,UIEdgeInsetsMake(handleHeight,0,bottomPadding,0));
    content.size.height=MAX(1,content.size.height);
    if (!CGRectEqualToRect(self.content.view.frame,content)) self.content.view.frame=content;
}
- (void)showSettings {
    if (self.content) return;
    UIViewController *navigation=DY778QuickNavigationController();
    if (!navigation) { [self close]; return; }
    self.shade.hidden=NO;
    self.card.hidden=NO;
    self.content=navigation;
    [self addChildViewController:navigation];
    navigation.view.frame=self.card.bounds;
    navigation.view.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    [self.card addSubview:navigation.view];
    [navigation didMoveToParentViewController:self];
    [self.view setNeedsLayout];
}
- (void)switchAccount {
    UIWindow *host=self.host;
    UIViewController *source=self.parentViewController;
    [self close];
    if (host && source.viewIfLoaded.window==host && DY778Bool(@"account.quickSwitch") && !host.hidden)
        DY778PresentAccountSwitcher(source);
}
- (UIModalPresentationStyle)adaptivePresentationStyleForPresentationController:(UIPresentationController *)controller {
    return UIModalPresentationNone;
}
- (UIModalPresentationStyle)adaptivePresentationStyleForPresentationController:(UIPresentationController *)controller traitCollection:(UITraitCollection *)traits {
    return UIModalPresentationNone;
}
- (void)presentationControllerDidDismiss:(UIPresentationController *)controller {
    if (self.menu && controller.presentedViewController==self.menu) [self close];
}
- (void)popoverPresentationControllerDidDismissPopover:(UIPopoverPresentationController *)popover {
    [self presentationControllerDidDismiss:popover];
}
- (void)finishMenu:(UIAlertController *)menu action:(dispatch_block_t)action {
    if (!self.mounted || self.menu!=menu) return;
    self.menu=nil;
    DY778AfterAlertDismissal(menu,^{
        if (self.mounted && self.viewIfLoaded.window==self.host) action();
        else [self close];
    });
}
- (void)showMenuFromView:(UIView *)anchor {
    UIAlertController *menu=[UIAlertController alertControllerWithTitle:@"我 · 快捷操作" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    menu.modalPresentationStyle=UIModalPresentationPopover;
    UIPopoverPresentationController *popover=menu.popoverPresentationController;
    popover.sourceView=anchor;
    popover.sourceRect=anchor.bounds;
    popover.permittedArrowDirections=UIPopoverArrowDirectionDown;
    popover.delegate=self;
    self.menu=menu;
    __weak typeof(self) weakSelf=self;
    __weak UIAlertController *weakMenu=menu;
    [menu addAction:[UIAlertAction actionWithTitle:@"快捷设置" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *item) {
        [weakSelf finishMenu:weakMenu action:^{
            if (DY778Bool(DY778QuickSettingsLongPressKey)) [weakSelf showSettings];
            else [weakSelf close];
        }];
    }]];
    [menu addAction:[UIAlertAction actionWithTitle:@"切换账号" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *item) {
        [weakSelf finishMenu:weakMenu action:^{ [weakSelf switchAccount]; }];
    }]];
    [menu addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(__unused UIAlertAction *item) {
        [weakSelf finishMenu:weakMenu action:^{ [weakSelf close]; }];
    }]];
    [self presentViewController:menu animated:YES completion:nil];
}
- (void)close {
    UIWindow *host=self.host;
    if (!host || objc_getAssociatedObject(host,&QuickCardKey)!=self) return;
    self.mounted=NO;
    UIAlertController *menu=self.menu;
    self.menu=nil;
    if (menu.presentingViewController) [menu dismissViewControllerAnimated:NO completion:nil];
    [self.view endEditing:YES];
    [self willMoveToParentViewController:nil];
    [self.view removeFromSuperview];
    [self removeFromParentViewController];
    [QuickCards removeObjectForKey:(id)host.windowScene ?: UIApplication.sharedApplication];
    objc_setAssociatedObject(host,&QuickCardKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end
void DY778OpenQuickCard(UIWindow *host,UIViewController *parent,UIView *menuAnchor) {
    UIView *parentView=parent.viewIfLoaded;
    if (!host || parentView.window!=host || (menuAnchor && menuAnchor.window!=host) || DY778QuickCardIsOpen(host)) return;
    DY778InstallHomeRefreshGesture();
    DY778QuickCard *card=[DY778QuickCard new];
    card.host=host;
    if (!QuickCards) QuickCards=[NSMapTable weakToWeakObjectsMapTable];
    [QuickCards setObject:card forKey:(id)host.windowScene ?: UIApplication.sharedApplication];
    objc_setAssociatedObject(host,&QuickCardKey,card,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [parent addChildViewController:card];

    card.view.frame=parentView.bounds;
    card.view.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    [parentView addSubview:card.view];
    [card didMoveToParentViewController:parent];
    card.mounted=YES;
    if (menuAnchor) [card showMenuFromView:menuAnchor]; else [card showSettings];
}
