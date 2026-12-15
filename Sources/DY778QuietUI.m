// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778QuietUI.h"
#import "DY778Core.h"

static BOOL DQHideGroup, DQHideBadges;
static NSMutableSet *DQHooks;
static NSHashTable *DQShareOwners,*DQShareViews,*DQBadgeViews;
static char DQBadgeHiddenKey,DQShareHiddenKey,DQShareUpdatingKey,DQBottomDeliveryKey;
static BOOL DQApplyingBadge;
static BOOL DQSignature(Class cls,SEL sel,const char *result,NSArray *arguments) {
    Method m=class_getInstanceMethod(cls,sel);
    if (!m || method_getNumberOfArguments(m)!=arguments.count+2) return NO;
    NSMethodSignature *s=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(m)];
    const char *r=s.methodReturnType;
    if (!strcmp(result,"B") ? !strchr("BcC",r[0]) : strcmp(r,result)!=0) return NO;
    for (NSUInteger i=0;i<arguments.count;i++) {
        const char *actual=[s getArgumentTypeAtIndex:i+2],*expected=[arguments[i] UTF8String];
        if (!strcmp(expected,"B") ? !strchr("BcC",actual[0]) : strcmp(actual,expected)!=0) return NO;
    }
    return YES;
}
static BOOL DQInstall(NSString *className,NSString *name,const char *result,NSArray *args,id block,IMP *original) {
    if (!className.length) return NO;
    Class cls=NSClassFromString(className); SEL sel=NSSelectorFromString(name);
    if (!cls) return NO;
    NSString *key=[NSStringFromClass(cls) stringByAppendingFormat:@".%@",name];
    if ([DQHooks containsObject:key]) return YES;
    if (!DQSignature(cls,sel,result,args)) return NO;
    IMP replacement=imp_implementationWithBlock(block);
    BOOL ok=DY778Hook(cls,sel,replacement,original);
    if (ok) [DQHooks addObject:key]; else imp_removeBlock(replacement);
    DY778RecordHook([@"QuietUI." stringByAppendingString:key],ok);
    return ok;
}
static void DQSharePrepare(id owner) {
    if (!NSThread.isMainThread) return;
    [DQShareOwners addObject:owner];
    if (!DQHideGroup) return;

    if ([DY778Read(owner,@"isGroupShare") boolValue]) DY778Write(owner,@"groupShare",@NO);
    if ([DY778Read(owner,@"isSelectedCreateGroupButton") boolValue]) DY778Write(owner,@"isSelectedCreateGroupButton",@NO);
    id button=DY778Read(owner,@"createGroupButton");
    if ([button isKindOfClass:UIButton.class] && [button isSelected]) [button setSelected:NO];
}
static Class DQAdditionClass(void) {
    return NSClassFromString(@"_TtC14AWEIMShareImpl21ShareAdditionTextView") ?: NSClassFromString(@"AWEIMShareImpl.ShareAdditionTextView");
}
static void DQAdditionRestore(UIView *owner) {

    for (UIButton *button in objc_getAssociatedObject(owner,&DQShareHiddenKey)) button.hidden=NO;
    objc_setAssociatedObject(owner,&DQShareHiddenKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static NSInteger DQShareButtonKind(UIButton *button) {
    NSMutableArray *pending=[NSMutableArray arrayWithObject:button]; NSUInteger count=0;
    while (pending.count && count++<24) {
        UIView *view=pending.lastObject; [pending removeLastObject];
        NSString *text=view==button ? button.currentTitle : [view isKindOfClass:UILabel.class] ? [(UILabel *)view text] : nil;
        if ([text isKindOfClass:NSString.class] && text.length<=80) {
            text=[[text componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
            text=text.lowercaseString;
            if ([@[@"建群并发送",@"建群並發送",@"creategroupandsend"] containsObject:text]) return 1;
            if ([@[@"分别发送",@"分別發送",@"sendseparately"] containsObject:text]) return 2;
        }
        for (UIView *child in view.subviews) if (pending.count<24) [pending addObject:child];
    }
    return 0;
}
static void DQAdditionApply(UIView *owner) {
    if (!NSThread.isMainThread || ![owner isKindOfClass:DQAdditionClass()]) return;
    [DQShareViews addObject:owner];
    if (!DQHideGroup || !owner.window) { DQAdditionRestore(owner); return; }
    NSArray *previous=objc_getAssociatedObject(owner,&DQShareHiddenKey);
    NSMutableArray *pending=[NSMutableArray arrayWithObject:owner],*hidden=[NSMutableArray new]; NSUInteger count=0;
    while (pending.count && count++<128) {
        UIView *view=pending.lastObject; [pending removeLastObject];
        if ([view isKindOfClass:UIStackView.class]) {
            NSArray *buttons=[(UIStackView *)view arrangedSubviews];
            if (buttons.count==2 && [buttons[0] isKindOfClass:UIButton.class] && [buttons[1] isKindOfClass:UIButton.class]) {
                UIButton *create=nil,*send=nil;
                for (UIButton *button in buttons) { NSInteger kind=DQShareButtonKind(button); if (kind==1) create=button; if (kind==2) send=button; }
                if (create && send && !send.hidden && (!create.hidden || [previous containsObject:create])) {

                    [hidden addObject:create]; if (!create.hidden) create.hidden=YES;
                }
            }
        }
        for (UIView *child in view.subviews) if (pending.count<128) [pending addObject:child];
    }
    for (UIButton *old in previous) if (![hidden containsObject:old] && old.hidden) old.hidden=NO;
    if (![previous isEqual:hidden] && (previous || hidden.count))
        objc_setAssociatedObject(owner,&DQShareHiddenKey,hidden.count ? hidden : nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static BOOL DQAdditionBegin(UIView *owner,BOOL nativeReconfiguring) {
    if (!NSThread.isMainThread || [objc_getAssociatedObject(owner,&DQShareUpdatingKey) boolValue]) return NO;
    objc_setAssociatedObject(owner,&DQShareUpdatingKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    if (nativeReconfiguring) DQAdditionRestore(owner);
    return YES;
}
static void DQAdditionEnd(UIView *owner,BOOL entered) {
    if (!entered) return;
    @try { DQAdditionApply(owner); }
    @finally { objc_setAssociatedObject(owner,&DQShareUpdatingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
}
static void DQDiscoverShare(void) {
    Class cls=DQAdditionClass(); UIWindow *window=DY778ActiveWindow(); if (!cls || !window) return;
    NSMutableArray *pending=[NSMutableArray arrayWithObject:window]; NSUInteger count=0;
    while (pending.count && count++<2400) {
        UIView *view=pending.lastObject; [pending removeLastObject];
        if ([view isKindOfClass:cls]) { DQAdditionApply(view); continue; }
        for (UIView *child in view.subviews) if (pending.count<2400) [pending addObject:child];
    }
}
static void DQBadgeApply(UIView *view) {
    if (!NSThread.isMainThread || ![view isKindOfClass:UIView.class]) return;
    [DQBadgeViews addObject:view];
    NSNumber *native=objc_getAssociatedObject(view,&DQBadgeHiddenKey);
    if (!native) { native=@(view.hidden); objc_setAssociatedObject(view,&DQBadgeHiddenKey,native,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    BOOL hidden=DQHideBadges || native.boolValue;
    if (view.hidden==hidden) return;
    BOOL previous=DQApplyingBadge; DQApplyingBadge=YES;
    @try { view.hidden=hidden; } @finally { DQApplyingBadge=previous; }
}
static void DQDiscoverBadges(void) {
    Class cls=NSClassFromString(@"AWENormalModeTabBarBadgeContainerView");
    UIWindow *window=DY778ActiveWindow(); if (!cls || !window) return;
    NSMutableArray *pending=[NSMutableArray arrayWithObject:window]; NSUInteger count=0;
    while (pending.count && count++<2400) {
        UIView *view=pending.lastObject; [pending removeLastObject];
        if ([view isKindOfClass:cls]) { DQBadgeApply(view); continue; }
        for (UIView *child in view.subviews) if (pending.count<2400) [pending addObject:child];
    }
}
static void DQInstallKnown(void) {
    if (DQHideGroup) {
        NSString *addition=NSStringFromClass(DQAdditionClass());
        for (NSString *name in @[@"updateButtons:",@"updateWithConfig:"]) {
            __block IMP original=NULL;
            DQInstall(addition,name,"v",@[@"@"],^(UIView *owner,id value) {
                BOOL entered=DQAdditionBegin(owner,YES);
                @try { ((void (*)(id,SEL,id))original)(owner,NSSelectorFromString(name),value); }
                @finally { DQAdditionEnd(owner,entered); }
            },&original);
        }
        for (NSString *name in @[@"updateButtonLayout",@"didMoveToSuperview",@"didMoveToWindow"]) {
            __block IMP original=NULL;
            DQInstall(addition,name,"v",@[],^(UIView *owner) {
                BOOL entered=DQAdditionBegin(owner,NO);
                @try { ((void (*)(id,SEL))original)(owner,NSSelectorFromString(name)); }
                @finally { DQAdditionEnd(owner,entered); }
            },&original);
        }
        static IMP originalShow;
        DQInstall(@"AWEIMShareInputViewController",@"shouldShowCreatGroupButton","B",@[],^BOOL(id owner) {
            BOOL allowed=((BOOL (*)(id,SEL))originalShow)(owner,NSSelectorFromString(@"shouldShowCreatGroupButton"));
            if (NSThread.isMainThread) [DQShareOwners addObject:owner];
            return DQHideGroup ? NO : allowed;
        },&originalShow);
        static IMP originalBottom;
        DQInstall(@"AWEIMShareInputViewController",@"showBottomCreatGroupButton:","v",@[@"B"],^(id owner,BOOL show) {
            DQSharePrepare(owner);
            if (DQHideGroup && NSThread.isMainThread && objc_getAssociatedObject(owner,&DQBottomDeliveryKey))
                objc_setAssociatedObject(owner,&DQBottomDeliveryKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);

            ((void (*)(id,SEL,BOOL))originalBottom)(owner,NSSelectorFromString(@"showBottomCreatGroupButton:"),DQHideGroup ? NO : show);
        },&originalBottom);
        static IMP originalUpdate;
        DQInstall(@"AWEIMShareInputViewController",@"updateUIWithSelectedShareList:","v",@[@"@"],^(id owner,id recipients) {
            DQSharePrepare(owner);
            BOOL track=DQHideGroup && NSThread.isMainThread && !objc_getAssociatedObject(owner,&DQBottomDeliveryKey);
            if (track) objc_setAssociatedObject(owner,&DQBottomDeliveryKey,@NO,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            BOOL delivered=NO;
            @try { ((void (*)(id,SEL,id))originalUpdate)(owner,NSSelectorFromString(@"updateUIWithSelectedShareList:"),recipients); }
            @finally { if (track) {
                delivered=[objc_getAssociatedObject(owner,&DQBottomDeliveryKey) boolValue];
                objc_setAssociatedObject(owner,&DQBottomDeliveryKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            } }
            if (track) {
                id legacy=DY778Read(owner,@"createGroupButton");
                if ([legacy isKindOfClass:UIButton.class] && !((UIButton *)legacy).hidden) [legacy setHidden:YES];
                SEL bottom=NSSelectorFromString(@"showBottomCreatGroupButton:");
                if (!delivered && DQSignature(object_getClass(owner),bottom,"v",@[@"B"]))
                    ((void (*)(id,SEL,BOOL))objc_msgSend)(owner,bottom,NO);
            }
        },&originalUpdate);
    }
    if (DQHideBadges) {
        NSString *name=@"AWENormalModeTabBarBadgeContainerView";
        static IMP originalHidden;
        DQInstall(name,@"setHidden:","v",@[@"B"],^(UIView *view,BOOL hidden) {
            if (NSThread.isMainThread && !DQApplyingBadge) {
                objc_setAssociatedObject(view,&DQBadgeHiddenKey,@(hidden),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [DQBadgeViews addObject:view];
                hidden=DQHideBadges || hidden;
            }
            ((void (*)(id,SEL,BOOL))originalHidden)(view,@selector(setHidden:),hidden);
        },&originalHidden);
        static IMP originalLayout;
        DQInstall(name,@"layoutSubviews","v",@[],^(UIView *view) {
            ((void (*)(id,SEL))originalLayout)(view,@selector(layoutSubviews)); DQBadgeApply(view);
        },&originalLayout);
        static IMP originalMove;
        DQInstall(name,@"didMoveToWindow","v",@[],^(UIView *view) {
            ((void (*)(id,SEL))originalMove)(view,@selector(didMoveToWindow)); DQBadgeApply(view);
        },&originalMove);
    }
}
static void DQRefresh(BOOL discover) {
    DQHideGroup=DY778Bool(@"share.hideCreateGroup"); DQHideBadges=DY778Bool(@"tabLabels.hideBadges");
    DQInstallKnown();
    for (UIView *view in DQShareViews.allObjects) DQAdditionApply(view);
    for (id owner in DQShareOwners.allObjects) {
        if (![(UIViewController *)owner isViewLoaded] || ![(UIViewController *)owner view].window) continue;
        SEL update=NSSelectorFromString(@"updateUIWithSelectedShareList:");
        if (DQSignature(object_getClass(owner),update,"v",@[@"@"]))
            ((void (*)(id,SEL,id))objc_msgSend)(owner,update,DY778Read(owner,@"currentShareList"));
    }
    for (UIView *view in DQBadgeViews.allObjects) DQBadgeApply(view);
    if (discover && DQHideBadges) DQDiscoverBadges();
    if (discover && DQHideGroup) DQDiscoverShare();
}
void DY778InstallQuietUI(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DY778InstallQuietUI(); }); return; }
    static dispatch_once_t once;
    dispatch_once(&once,^{
        DQHooks=[NSMutableSet new]; DQShareOwners=[NSHashTable weakObjectsHashTable]; DQShareViews=[NSHashTable weakObjectsHashTable]; DQBadgeViews=[NSHashTable weakObjectsHashTable];
        [NSNotificationCenter.defaultCenter addObserverForName:DY778PreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            NSString *key=note.userInfo[@"key"];
            if (!key.length || [@[@"share.hideCreateGroup",@"tabLabels.hideBadges"] containsObject:key]) DQRefresh(YES);
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            for (NSString *name in note.userInfo[NSLoadedClasses]) if ([@[@"AWEIMShareInputViewController",@"AWENormalModeTabBarBadgeContainerView",@"_TtC14AWEIMShareImpl21ShareAdditionTextView",@"AWEIMShareImpl.ShareAdditionTextView"] containsObject:name]) { DQRefresh(YES); break; }
        }];
    });
    DQRefresh(YES);
}
