// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778FansUI.h"
#import "DY778FansLevelBadge.h"
#import "DY778Enhancements.h"
static char DY778FansProfileButtonKeyStorage;
static const void *DY778FansProfileButtonKey = &DY778FansProfileButtonKeyStorage;
static NSHashTable *DY778FansProfileOwners;
static char DY778FansConfiguredPersonKey;
static char DY778FansProfileBindQueuedKey;
static char DY778FansProfileBindTimeKey;
static NSDictionary *DY778FansProfilePerson(id owner) {
    if (!owner) return nil;
    NSDictionary *configured=objc_getAssociatedObject(owner,&DY778FansConfiguredPersonKey);
    NSDictionary *person=nil;
        id context=DY778FansFirst(owner,@[@"context",@"profileContext"]);
        id header=DY778FansRead(owner,@"headerView");
        id headerContext=DY778FansFirst(header,@[@"context",@"profileContext"]);
        id model=DY778FansRead(owner,@"profileUser") ?: DY778FansFirst(context,@[@"userModel",@"user"]) ?: DY778FansRead(owner,@"userModel") ?: DY778FansFirst(headerContext,@[@"userModel",@"user"]);
        person=DY778FansPerson(model);
        if (!person) {
            NSString *uid=DY778FansString(DY778FansFirst(context,@[@"userId",@"userID"]) ?: DY778FansFirst(headerContext,@[@"userId",@"userID"]) ?: DY778FansRead(owner,@"userId"));
            if (DY778FansUID(uid)) person=DY778FansPerson(@{@"uid":uid});
        }
    if (person && configured && DY778FansSamePerson(person,configured)) {
        NSMutableDictionary *merged=[configured mutableCopy];
        for (NSString *key in person) if ([person[key] isKindOfClass:NSString.class] && [person[key] length]) merged[key]=person[key];
        return merged;
    }
    if ([owner respondsToSelector:NSSelectorFromString(@"profileUser")]) return person;
    return person ?: configured;
}
static BOOL DY778FansMatch(Method method, const char *returns, const char *arguments) {
    if (!method) return NO;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.methodReturnType[0] != returns[0] || signature.numberOfArguments != strlen(arguments)+2) return NO;
    for (NSUInteger i=0; arguments[i]; i++) if ([signature getArgumentTypeAtIndex:i+2][0] != arguments[i]) return NO;
    return YES;
}
@interface DY778FansProfileButton : UIButton
@property(nonatomic, weak) id owner;
@end
@implementation DY778FansProfileButton
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        [self setImage:[UIImage systemImageNamed:@"star.circle"] forState:UIControlStateNormal];
        [self setTitle:@" 星牌" forState:UIControlStateNormal]; self.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
        [self setTitleColor:UIColor.whiteColor forState:UIControlStateNormal]; self.tintColor = UIColor.whiteColor;
        self.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:0.28]; self.layer.cornerRadius = 18;
        self.accessibilityLabel = @"查询此用户的消费等级与粉丝灯牌";
        [self addTarget:self action:@selector(open) forControlEvents:UIControlEventTouchUpInside];
    } return self;
}
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event { return CGRectContainsPoint(CGRectInset(self.bounds, 0, -4), point); }
- (void)open {
    if (!DY778FansEnabled(@"DY778FansC.Profile")) return;
    NSDictionary *person=DY778FansProfilePerson(self.owner);
    if (person) DY778FansOpenQuery(person);
}
@end

static void DY778FansBindProfileController(id owner) {
    NSDictionary *person=DY778FansProfilePerson(owner);
    if (person) {
        objc_setAssociatedObject(owner,&DY778FansConfiguredPersonKey,person,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DY778FansBindProfileLevel(owner,person);
    }
}
static void DY778FansScheduleProfileBinding(id owner) {
    if (!DY778Bool(@"fans.enabled") || !DY778Bool(@"fans.profileLevel") ||
        [objc_getAssociatedObject(owner,&DY778FansProfileBindQueuedKey) boolValue]) return;
    NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
    NSTimeInterval previous=[objc_getAssociatedObject(owner,&DY778FansProfileBindTimeKey) doubleValue];
    objc_setAssociatedObject(owner,&DY778FansProfileBindQueuedKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak id weakOwner=owner;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(MAX(0,.25-(now-previous))*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        id target=weakOwner; if (!target) return;
        @try { DY778FansBindProfileController(target); }
        @finally {
            objc_setAssociatedObject(target,&DY778FansProfileBindTimeKey,@(NSProcessInfo.processInfo.systemUptime),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(target,&DY778FansProfileBindQueuedKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    });
}

static UIViewController *DY778FansProfileControllerForView(UIView *view) {
    NSUInteger visited=0;
    for (UIResponder *responder=view; responder && visited++<32; responder=responder.nextResponder) {
        if ([responder isKindOfClass:UIViewController.class] && DY778FansProfilePerson(responder)) return (UIViewController *)responder;
    }
    return nil;
}

static void DY778FansInstallProfileLevelHooks(void) {
    static BOOL installed[4];
    Class profile=NSClassFromString(@"AWEProfileHeaderMyProfileViewController");
    SEL appearSelector=@selector(viewDidAppear:);
    Method appear=class_getInstanceMethod(profile,appearSelector);
    if (!installed[0] && DY778FansMatch(appear,"v","B")) {
        IMP original=method_getImplementation(appear);
        IMP replacement=imp_implementationWithBlock(^(id owner,BOOL animated) {
            ((void (*)(id,SEL,BOOL))original)(owner,appearSelector,animated);
            DY778FansScheduleProfileBinding(owner);
        });
        class_replaceMethod(profile,appearSelector,replacement,method_getTypeEncoding(appear));
        installed[0]=YES;
    }

    SEL layoutSelector=@selector(viewDidLayoutSubviews);
    Method layout=class_getInstanceMethod(profile,layoutSelector);
    if (!installed[1] && DY778FansMatch(layout,"v","")) {
        IMP original=method_getImplementation(layout);
        IMP replacement=imp_implementationWithBlock(^(id owner) {
            ((void (*)(id,SEL))original)(owner,layoutSelector);
            DY778FansScheduleProfileBinding(owner);
        });
        class_replaceMethod(profile,layoutSelector,replacement,method_getTypeEncoding(layout));
        installed[1]=YES;
    }

    SEL contextSelector=NSSelectorFromString(@"setContext:");
    Method context=class_getInstanceMethod(profile,contextSelector);
    if (!installed[2] && DY778FansMatch(context,"v","@")) {
        IMP original=method_getImplementation(context);
        IMP replacement=imp_implementationWithBlock(^(id owner,id value) {
            objc_setAssociatedObject(owner,&DY778FansConfiguredPersonKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            ((void (*)(id,SEL,id))original)(owner,contextSelector,value);
            DY778FansScheduleProfileBinding(owner);
        });
        class_replaceMethod(profile,contextSelector,replacement,method_getTypeEncoding(context));
        installed[2]=YES;
    }

    SEL configSelector=NSSelectorFromString(@"configWithContext:user:useCache:");
    Method config=class_getInstanceMethod(profile,configSelector);
    if (!installed[3] && DY778FansMatch(config,"v","@@B")) {
        IMP original=method_getImplementation(config);
        IMP replacement=imp_implementationWithBlock(^(id owner,id context,id user,BOOL useCache) {
            ((void (*)(id,SEL,id,id,BOOL))original)(owner,configSelector,context,user,useCache);
            NSDictionary *person=nil;
            person=DY778FansPerson(user);
            objc_setAssociatedObject(owner,&DY778FansConfiguredPersonKey,person,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            DY778FansScheduleProfileBinding(owner);
        });
        class_replaceMethod(profile,configSelector,replacement,method_getTypeEncoding(config));
        installed[3]=YES;
    }

    Class cellClass=NSClassFromString(@"AWEProfileHeaderSocialStatisticCollectionViewCellV2");
    SEL cellLayoutSelector=@selector(layoutSubviews);
    Method cellLayout=class_getInstanceMethod(cellClass,cellLayoutSelector);
    if (!cellClass || !DY778FansMatch(cellLayout,"v","")) return;
    static BOOL cellHookInstalled;
    if (cellHookInstalled) return;
    IMP cellOriginal=method_getImplementation(cellLayout);
    IMP cellReplacement=imp_implementationWithBlock(^(UICollectionViewCell *cell) {
        ((void (*)(id,SEL))cellOriginal)(cell,cellLayoutSelector);
        UIViewController *owner=DY778FansProfileControllerForView(cell);
        NSDictionary *person=DY778FansProfilePerson(owner);
        if (person) DY778FansBindProfileLevel(cell,person);
    });
    class_replaceMethod(cellClass,cellLayoutSelector,cellReplacement,method_getTypeEncoding(cellLayout));
    for (NSString *name in @[@"prepareForReuse",@"didMoveToWindow"]) {
        SEL selector=NSSelectorFromString(name); Method method=class_getInstanceMethod(cellClass,selector);
        if (!DY778FansMatch(method,"v","")) continue;
        __block IMP original=NULL;
        BOOL reuse=[name isEqual:@"prepareForReuse"];
        IMP replacement=imp_implementationWithBlock(^(UICollectionViewCell *cell) {
            if (reuse || !cell.window) DY778FansResetProfileLevel(cell);
            ((void (*)(id,SEL))original)(cell,selector);
            if (!reuse && cell.window) {
                NSDictionary *person=DY778FansProfilePerson(DY778FansProfileControllerForView(cell));
                if (person) DY778FansBindProfileLevel(cell,person);
            }
        });
        if (!DY778Hook(cellClass,selector,replacement,&original)) imp_removeBlock(replacement);
    }
    cellHookInstalled=YES;
}

static UIView *DY778FansNavigationView(id owner) {
    id coordinator=DY778FansRead(owner,@"containerCoordinator");
    UIView *view=DY778FansRead(coordinator,@"view") ?: DY778FansRead(owner,@"navigationContainerView");
    return [view isKindOfClass:UIView.class] ? view : nil;
}
static void DY778FansUpdateProfile(id owner) {
    UIView *container=DY778FansNavigationView(owner);
    DY778FansProfileButton *previous=objc_getAssociatedObject(owner,DY778FansProfileButtonKey);
    if (previous && previous.superview!=container) {
        UIView *old=previous.superview;
        if (old && objc_getAssociatedObject(old,DY778FansProfileButtonKey)==previous)
            objc_setAssociatedObject(old,DY778FansProfileButtonKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [previous removeFromSuperview];
        objc_setAssociatedObject(owner,DY778FansProfileButtonKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!container) return;
    id coordinator=DY778FansRead(owner,@"containerCoordinator");
    if (!DY778FansProfileOwners) DY778FansProfileOwners = [NSHashTable weakObjectsHashTable]; [DY778FansProfileOwners addObject:owner];
    DY778FansProfileButton *button = objc_getAssociatedObject(container, DY778FansProfileButtonKey);
    NSDictionary *person=DY778FansEnabled(@"DY778FansC.Profile") ? DY778FansProfilePerson(owner) : nil;
    BOOL star = person!=nil;
    if (star) DY778FansScheduleProfileBinding(owner);
    if (!star && button) {
        [button removeFromSuperview];
        objc_setAssociatedObject(container,DY778FansProfileButtonKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        button=nil;
    }
    if (star && !button) {
        button=[DY778FansProfileButton new];
        objc_setAssociatedObject(container,DY778FansProfileButtonKey,button,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (button && button.superview!=container) [container addSubview:button];
    objc_setAssociatedObject(owner,DY778FansProfileButtonKey,button,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    button.owner = owner; button.hidden = !star;
    NSMutableArray<UIButton *> *buttons = [NSMutableArray new]; if (button) [buttons addObject:button];
    if (!buttons.count) return;
    CGFloat left=12,right=container.bounds.size.width-12,centerY=container.bounds.size.height/2;
    id leftViews = DY778FansCall(owner,@"currentLeftShowViews",@[]),rightViews = DY778FansCall(owner,@"currentRightShowViews",@[]);
    if (coordinator) {
        if (!leftViews) leftViews=DY778FansCall(coordinator,@"currentLeftShowViews",@[]);
        if (!rightViews) rightViews=DY778FansCall(coordinator,@"currentRightShowViews",@[]);
    }
    if (![leftViews isKindOfClass:NSArray.class] || ![rightViews isKindOfClass:NSArray.class]) { for (UIButton *item in buttons) item.hidden = YES; return; }
    for (NSArray *views in @[leftViews,rightViews]) for (UIView *view in views) {
        if (![view isKindOfClass:UIView.class] || view.hidden || view.alpha < .05 || ![view isDescendantOfView:container] || [buttons containsObject:(id)view]) continue;
        CGRect frame = [view convertRect:view.bounds toView:container];
        if (views == leftViews) { left=MAX(left,CGRectGetMaxX(frame)+8); centerY=CGRectGetMidY(frame); } else right=MIN(right,CGRectGetMinX(frame)-8);
    }
    if (coordinator && centerY==container.bounds.size.height/2) {
        for (UIView *view in rightViews) if ([view isKindOfClass:UIView.class] && !view.hidden && view.alpha>.05 && [view isDescendantOfView:container]) {
            centerY=CGRectGetMidY([view convertRect:view.bounds toView:container]); break;
        }
    }
    CGFloat gap=6,available=right-left, per=(available-gap*(buttons.count-1))/buttons.count;
    for (UIButton *item in buttons) {
        CGFloat width = per >= 76 ? 76 : per >= 36 ? 36 : 0;
        item.hidden = width == 0 || container.bounds.size.height < 36;
        [item setTitle:width>44 ? @" 星牌" : @"" forState:UIControlStateNormal];
        item.frame=CGRectMake(left,MAX(0,MIN(container.bounds.size.height-36,centerY-18)),width,36); left+=width+gap; if (container.subviews.lastObject!=item) [container bringSubviewToFront:item];
    }
}
void DY778RefreshProfileButtons(void) {
    for (id owner in DY778FansProfileOwners.allObjects) DY778FansUpdateProfile(owner);
}
static void DY778FansInstallNavigationHooks(Class cls, BOOL modern, BOOL installed[5]) {
    if (!cls) return;
    NSArray *selectors = @[@"viewDidLayoutSubviews", @"viewDidAppear", modern ? @"p_updateScrollPresentation" : @"reloadData", @"viewDidDisappear"];
    for (NSUInteger i=0;i<selectors.count;i++) {
        if (installed[i]) continue;
        SEL sel=NSSelectorFromString(selectors[i]); Method method=class_getInstanceMethod(cls,sel);
        if (!DY778FansMatch(method,"v","")) continue;
        IMP original=method_getImplementation(method);
        IMP replacement=imp_implementationWithBlock(^(id owner) {
            ((void (*)(id,SEL))original)(owner,sel);
            if (i==3) {
                [DY778FansProfileOwners removeObject:owner];
                DY778FansProfileButton *button=objc_getAssociatedObject(owner,DY778FansProfileButtonKey);
                button.hidden=YES;
            } else DY778FansUpdateProfile(owner);
        });
        class_replaceMethod(cls,sel,replacement,method_getTypeEncoding(method)); installed[i]=YES;
    }
    if (!modern || installed[4]) return;
    SEL update=NSSelectorFromString(@"updateWithProfileUser:"); Method method=class_getInstanceMethod(cls,update);
    if (!DY778FansMatch(method,"v","@")) return;
    IMP original=method_getImplementation(method);
    IMP replacement=imp_implementationWithBlock(^(id owner,id user) {
        ((void (*)(id,SEL,id))original)(owner,update,user);
        objc_setAssociatedObject(owner,&DY778FansConfiguredPersonKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DY778FansUpdateProfile(owner);
    });
    class_replaceMethod(cls,update,replacement,method_getTypeEncoding(method)); installed[4]=YES;
}
static void DY778FansInstallNavigationHit(Class container, BOOL *installed) {
    if (!container || *installed) return;
    SEL sel = @selector(hitTest:withEvent:); Method method = class_getInstanceMethod(container, sel);
    if (!method) return;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.numberOfArguments != 4 || signature.methodReturnType[0] != '@' || strcmp([signature getArgumentTypeAtIndex:2], @encode(CGPoint)) != 0 || [signature getArgumentTypeAtIndex:3][0] != '@') return;
    IMP original = method_getImplementation(method);
    IMP replacement = imp_implementationWithBlock(^UIView *(UIView *owner, CGPoint point, UIEvent *event) {
        DY778FansProfileButton *button = objc_getAssociatedObject(owner, DY778FansProfileButtonKey);
        if (DY778FansEnabled(@"DY778FansC.Profile") && owner.userInteractionEnabled && !owner.hidden && owner.alpha > 0.05 && button && !button.hidden && button.alpha > 0.05) {
            CGPoint local = [button convertPoint:point fromView:owner];
            if ([button pointInside:local withEvent:event]) return button;
        }
        return ((UIView *(*)(id, SEL, CGPoint, id))original)(owner, sel, point, event);
    });
    class_replaceMethod(container,sel,replacement,method_getTypeEncoding(method)); *installed=YES;
}
void DY778InstallProfileNavigation(void) {
    static BOOL legacy[5], modern[5], hit[3];
    DY778FansInstallNavigationHooks(NSClassFromString(@"AWEProfileNavigationBaseComponent"),NO,legacy);
    DY778FansInstallNavigationHooks(NSClassFromString(@"AWEProfileNavigationPlatformV2BaseComponent"),YES,modern);
    DY778FansInstallNavigationHit(NSClassFromString(@"AWEProfileNavigationContainerView"),&hit[0]);
    DY778FansInstallNavigationHit(NSClassFromString(@"AWEProfileNavigationPlatformV2DualContainerView"),&hit[1]);
    DY778FansInstallNavigationHit(NSClassFromString(@"AWEProfileNavigationPlatformV2ContainerView"),&hit[2]);
}
void DY778InstallFansHooks(void) {
    DY778InstallProfileNavigation();
    DY778FansInstallProfileLevelHooks();
    DY778InstallFansLevelBadge();
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dispatch_source_t changes=dispatch_source_create(DISPATCH_SOURCE_TYPE_DATA_OR,0,0,dispatch_get_main_queue());
        dispatch_source_set_event_handler(changes,^{ DY778InstallFansHooks(); DY778RefreshProfileButtons(); });
        dispatch_resume(changes);
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            for (NSString *name in note.userInfo[NSLoadedClasses]) if ([name hasPrefix:@"AWEProfile"]) {
                dispatch_source_merge_data(changes,1); break;
            }
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { DY778RefreshProfileButtons(); }];
        [NSNotificationCenter.defaultCenter addObserverForName:DY778PreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            for (id owner in DY778FansProfileOwners.allObjects) DY778FansUpdateProfile(owner);
        }];
    });
}
