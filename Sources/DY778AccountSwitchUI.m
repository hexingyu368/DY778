// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778Core.h"
#import "DY778AccountPopupLayout.h"
#import <objc/message.h>
#import <objc/runtime.h>

static char DY778AccountCompactCellKey,DY778AccountSelectedKey,DY778AccountHeaderKey,DY778AccountStatusKey;
static char DY778AccountTransitionKey,DY778AccountLayoutActiveKey;
typedef NS_ENUM(NSUInteger,DY778AccountPhase) {
    DY778AccountPreparing, DY778AccountShowing, DY778AccountVisible, DY778AccountHiding, DY778AccountHidden
};
@interface DY778AccountTransition:NSObject
@property(nonatomic) DY778AccountPhase phase;
@property(nonatomic) NSUInteger generation,rows;
@property(nonatomic) CGFloat contentWidth;
@property(nonatomic) BOOL closingRequested;
@property(nonatomic,strong) UIViewPropertyAnimator *animator;
@property(nonatomic,strong) NSMutableArray *completions;
@end
@implementation DY778AccountTransition
- (instancetype)init { if ((self=[super init])) self.completions=[NSMutableArray new]; return self; }
@end
static DY778AccountTransition *DY778AccountTransitionFor(id owner) {
    DY778AccountTransition *state=objc_getAssociatedObject(owner,&DY778AccountTransitionKey);
    if (!state) { state=[DY778AccountTransition new]; objc_setAssociatedObject(owner,&DY778AccountTransitionKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    return state;
}
static NSMutableSet *DY778AccountUIHooks;
static BOOL DY778AccountCompact(id controller) {
    id extra=DY778Read(controller,@"extraDict");
    return [extra isKindOfClass:NSDictionary.class] && [extra[@"dy778_compact"] boolValue];
}
static CGFloat DY778AccountCompactRowHeight(void) {
    return MAX(56,ceil([UIFont preferredFontForTextStyle:UIFontTextStyleBody].lineHeight)+28);
}
static void DY778AccountCompactLayoutCell(UITableViewCell *cell) {
    if (![objc_getAssociatedObject(cell,&DY778AccountCompactCellKey) boolValue]) return;
    BOOL selected=[objc_getAssociatedObject(cell,&DY778AccountSelectedKey) boolValue];
    UILabel *name=DY778Read(cell,@"nicknameLabel");
    UIImageView *avatar=DY778Read(cell,@"avatarImageView") ?: DY778Read(cell,@"addAccountImageView");
    if (![name isKindOfClass:UILabel.class] || ![avatar isKindOfClass:UIImageView.class]) return;
    for (UIView *view in @[cell.contentView,name,avatar]) [NSLayoutConstraint deactivateConstraints:view.constraints];
    name.translatesAutoresizingMaskIntoConstraints=YES; avatar.translatesAutoresizingMaskIntoConstraints=YES;
    CGFloat width=CGRectGetWidth(cell.contentView.bounds),height=CGRectGetHeight(cell.contentView.bounds),side=36;
    avatar.frame=CGRectMake(14,(height-side)*.5,side,side); avatar.layer.cornerRadius=side*.5; avatar.clipsToBounds=YES;
    BOOL adding=!DY778Read(cell,@"avatarImageView");
    if (adding) { avatar.image=[UIImage systemImageNamed:@"plus.circle.fill"]; avatar.tintColor=UIColor.systemBlueColor; avatar.contentMode=UIViewContentModeScaleAspectFit; }
    CGFloat statusWidth=ceil([@"当前账号" sizeWithAttributes:@{NSFontAttributeName:[UIFont preferredFontForTextStyle:UIFontTextStyleCaption1]}].width);
    name.frame=CGRectMake(60,0,MAX(20,width-60-(selected ? statusWidth+26 : 14)),height);
    name.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody]; name.adjustsFontForContentSizeCategory=YES;
    name.textColor=selected ? UIColor.systemBlueColor : UIColor.labelColor;
    name.numberOfLines=1; name.adjustsFontSizeToFitWidth=YES; name.minimumScaleFactor=.8;
    for (NSString *key in @[@"fansAndFriendsLabel",@"deleteButton",@"checkBoxButton",@"dividingLine",@"placeholderImageView",@"businessAccountTag",@"hotsoonTag",@"duoshanExclusiveTag",@"avatarStatusImageView",@"noticeUnreadDotView"]) {
        UIView *view=DY778Read(cell,key); if ([view isKindOfClass:UIView.class]) view.hidden=YES;
    }
    UILabel *status=objc_getAssociatedObject(cell,&DY778AccountStatusKey);
    if (!status) { status=[UILabel new]; status.text=@"当前账号"; status.font=[UIFont preferredFontForTextStyle:UIFontTextStyleCaption1]; status.textAlignment=NSTextAlignmentRight; status.textColor=UIColor.systemBlueColor; status.userInteractionEnabled=NO; [cell.contentView addSubview:status]; objc_setAssociatedObject(cell,&DY778AccountStatusKey,status,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    status.hidden=!selected; status.frame=CGRectMake(MAX(0,width-statusWidth-14),0,statusWidth,height);
    status.font=[UIFont preferredFontForTextStyle:UIFontTextStyleCaption1]; status.adjustsFontForContentSizeCategory=YES;
    cell.backgroundColor=selected ? [UIColor.systemBlueColor colorWithAlphaComponent:.10] : UIColor.secondarySystemGroupedBackgroundColor;
    cell.contentView.backgroundColor=UIColor.clearColor;
    UIView *highlight=cell.selectedBackgroundView;
    if (!highlight) { highlight=[UIView new]; cell.selectedBackgroundView=highlight; }
    highlight.backgroundColor=[UIColor.systemBlueColor colorWithAlphaComponent:.16];
    cell.accessibilityLabel=[NSString stringWithFormat:@"%@%@",name.text ?: @"账号",selected ? @"，当前账号" : @""];
}
static DY778AccountPopupFrame DY778AccountCompactFrame(id controller) {
    UIView *root=[controller viewIfLoaded]; UITableView *table=DY778Read(controller,@"tableView");
    DY778AccountTransition *state=DY778AccountTransitionFor(controller);
    NSUInteger rows=0; CGFloat contentWidth=248;
    if ([table isKindOfClass:UITableView.class])
        for (NSInteger section=0;section<table.numberOfSections;section++) rows+=(NSUInteger)[table numberOfRowsInSection:section];
    id models=DY778Read(DY778Read(controller,@"accountManager"),@"cellViewModels");
    if ([models isKindOfClass:NSArray.class]) {
        UIFont *font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        CGFloat status=ceil([@"当前账号" sizeWithAttributes:@{NSFontAttributeName:[UIFont preferredFontForTextStyle:UIFontTextStyleCaption1]}].width);
        for (id model in models) {
            id name=DY778Read(model,@"nickname"); if (![name isKindOfClass:NSString.class]) continue;
            BOOL selected=[DY778Read(model,@"isSelected") boolValue];
            CGFloat text=ceil([name sizeWithAttributes:@{NSFontAttributeName:font}].width);
            contentWidth=MAX(contentWidth,60+text+(selected ? status+26 : 14));
        }
        if (!rows) rows=[models count]+1;
    }
    if (state.phase==DY778AccountPreparing) { state.rows=MAX(1,rows); state.contentWidth=contentWidth; }
    else { rows=state.rows; contentWidth=state.contentWidth; }
    return DY778AccountPopupLayout(CGRectGetWidth(root.bounds),CGRectGetHeight(root.bounds),root.safeAreaInsets.top,root.safeAreaInsets.bottom,
        root.safeAreaInsets.left,root.safeAreaInsets.right,rows,DY778AccountCompactRowHeight(),contentWidth);
}

static void DY778AccountCompactLayout(id controller) {
    if (!DY778AccountCompact(controller) || DY778AccountTransitionFor(controller).phase>=DY778AccountHiding) return;
    UIView *root=[controller viewIfLoaded],*container=DY778Read(controller,@"containerView");
    UITableView *table=DY778Read(controller,@"tableView");
    if (CGRectGetWidth(root.bounds)<=0 || !container.superview || ![container isKindOfClass:UIView.class] || ![table isKindOfClass:UITableView.class]) return;
    [controller setOverrideUserInterfaceStyle:DY778InterfaceStyle()];
    DY778AccountPopupFrame frame=DY778AccountCompactFrame(controller);
    CGFloat width=frame.width,height=frame.height;
    CGRect rect=[root convertRect:CGRectMake(frame.x,frame.y,width,height) toView:container.superview];
    container.translatesAutoresizingMaskIntoConstraints=YES;
    for (NSLayoutConstraint *constraint in [container.superview.constraints copy]) if (constraint.firstItem==container || constraint.secondItem==container) constraint.active=NO;
    for (NSLayoutConstraint *constraint in [container.constraints copy]) if (constraint.firstItem==container || constraint.secondItem==container) constraint.active=NO;
    CGRect bounds=(CGRect){CGPointZero,rect.size}; CGPoint center=CGPointMake(CGRectGetMidX(rect),CGRectGetMidY(rect));
    if (!CGRectEqualToRect(container.bounds,bounds)) container.bounds=bounds;
    if (!CGPointEqualToPoint(container.center,center)) container.center=center;
    container.layer.mask=nil;
    container.backgroundColor=UIColor.secondarySystemGroupedBackgroundColor;
    container.layer.cornerRadius=18; container.layer.maskedCorners=kCALayerMinXMinYCorner|kCALayerMaxXMinYCorner|kCALayerMinXMaxYCorner|kCALayerMaxXMaxYCorner;
    container.layer.masksToBounds=YES;
    UIView *mask=DY778Read(controller,@"maskView");
    if ([mask isKindOfClass:UIView.class] && mask.superview) {
        mask.frame=[root convertRect:root.bounds toView:mask.superview];
        mask.accessibilityFrame=[root convertRect:root.bounds toView:nil];
    }
    UIGestureRecognizer *panGesture=DY778Read(controller,@"panGes"); if ([panGesture isKindOfClass:UIGestureRecognizer.class]) panGesture.enabled=NO;
    UIView *pan=DY778Read(controller,@"panHolderView"); if ([pan isKindOfClass:UIView.class]) pan.hidden=YES;
    if (table.superview!=container) {
        for (NSLayoutConstraint *constraint in [table.superview.constraints copy]) if (constraint.firstItem==table || constraint.secondItem==table) constraint.active=NO;
        [table removeFromSuperview]; [container addSubview:table];
    }
    UIView *background=DY778Read(controller,@"backgroundView");
    if ([background isKindOfClass:UIView.class] && background!=container && background!=root && ![table isDescendantOfView:background]) background.hidden=YES;
    for (NSLayoutConstraint *constraint in [container.constraints copy]) if (constraint.firstItem==table || constraint.secondItem==table) constraint.active=NO;
    table.translatesAutoresizingMaskIntoConstraints=YES; table.frame=CGRectMake(0,height-frame.tableHeight-6,width,frame.tableHeight);
    table.backgroundColor=UIColor.clearColor; table.separatorStyle=UITableViewCellSeparatorStyleNone;
    table.contentInset=UIEdgeInsetsZero; table.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
    table.showsVerticalScrollIndicator=YES;
    UILabel *header=objc_getAssociatedObject(controller,&DY778AccountHeaderKey);
    if (!header) { header=[UILabel new]; header.text=@"切换账号"; header.font=[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline]; header.adjustsFontForContentSizeCategory=YES; header.textColor=UIColor.labelColor; [container addSubview:header]; objc_setAssociatedObject(controller,&DY778AccountHeaderKey,header,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    header.font=[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    header.frame=CGRectMake(14,5,width-28,MAX(0,height-frame.tableHeight-16));
    for (UITableViewCell *cell in table.visibleCells) DY778AccountCompactLayoutCell(cell);
}
static void DY778AccountCompactDidLayout(id owner,SEL selector,IMP original) {
    if (!DY778AccountCompact(owner)) { ((void(*)(id,SEL))original)(owner,selector); return; }
    if ([objc_getAssociatedObject(owner,&DY778AccountLayoutActiveKey) boolValue]) return;
    objc_setAssociatedObject(owner,&DY778AccountLayoutActiveKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try { [UIView performWithoutAnimation:^{ DY778AccountCompactLayout(owner); }]; }
    @finally { objc_setAssociatedObject(owner,&DY778AccountLayoutActiveKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
}
static void DY778AccountCompactPrepare(id owner) {
    DY778AccountTransition *state=DY778AccountTransitionFor(owner);
    if (state.phase!=DY778AccountPreparing && state.phase!=DY778AccountHidden) return;
    state.phase=DY778AccountPreparing; state.closingRequested=NO;
    UIView *root=[owner viewIfLoaded],*container=DY778Read(owner,@"containerView"),*mask=DY778Read(owner,@"maskView");
    [UIView performWithoutAnimation:^{
        root.userInteractionEnabled=YES; container.hidden=NO;
        container.alpha=0; mask.alpha=0;
        container.transform=UIAccessibilityIsReduceMotionEnabled() ? CGAffineTransformIdentity : CGAffineTransformMakeTranslation(0,12);
        DY778AccountCompactLayout(owner);
    }];
}
static void DY778AccountCompactFreeze(id owner) {
    DY778AccountTransition *state=DY778AccountTransitionFor(owner);
    state.generation++;
    if (!state.animator) return;
    UIView *container=DY778Read(owner,@"containerView"),*mask=DY778Read(owner,@"maskView");
    CALayer *cardPresentation=container.layer.presentationLayer,*maskPresentation=mask.layer.presentationLayer;
    CGAffineTransform transform=cardPresentation ? cardPresentation.affineTransform : container.transform;
    CGFloat alpha=cardPresentation ? cardPresentation.opacity : container.alpha;
    CGFloat maskAlpha=maskPresentation ? maskPresentation.opacity : mask.alpha;
    [state.animator stopAnimation:YES]; state.animator=nil;
    [UIView performWithoutAnimation:^{ container.transform=transform; container.alpha=alpha; mask.alpha=maskAlpha; }];
}
static void DY778AccountCompactComplete(id owner) {
    DY778AccountTransition *state=DY778AccountTransitionFor(owner);
    DY778AccountCompactFreeze(owner); state.phase=DY778AccountHidden;
    UIView *container=DY778Read(owner,@"containerView"),*mask=DY778Read(owner,@"maskView");
    container.hidden=YES; mask.alpha=0;
    NSArray *callbacks=[state.completions copy]; [state.completions removeAllObjects];
    for (void (^callback)(void) in callbacks) callback();
}
static void DY778AccountCompactShow(id owner) {
    DY778AccountTransition *state=DY778AccountTransitionFor(owner);
    if (state.phase!=DY778AccountPreparing || state.closingRequested) return;
    DY778AccountCompactPrepare(owner);
    [UIView performWithoutAnimation:^{ [[owner viewIfLoaded] layoutIfNeeded]; DY778AccountCompactLayout(owner); }];
    state.phase=DY778AccountShowing; NSUInteger generation=++state.generation;
    UIView *container=DY778Read(owner,@"containerView"),*mask=DY778Read(owner,@"maskView");
    UIViewPropertyAnimator *animator=[[UIViewPropertyAnimator alloc] initWithDuration:UIAccessibilityIsReduceMotionEnabled() ? .14 : .24 curve:UIViewAnimationCurveEaseOut animations:^{
        container.alpha=1; mask.alpha=1; container.transform=CGAffineTransformIdentity;
    }];
    __weak DY778AccountTransition *weakState=state;
    [animator addCompletion:^(__unused UIViewAnimatingPosition position) {
        DY778AccountTransition *current=weakState;
        if (!current || current.generation!=generation) return;
        current.animator=nil; current.phase=DY778AccountVisible;
    }];
    state.animator=animator; [animator startAnimation];
}
static BOOL DY778AccountCompactRequestDismiss(id owner,void (^completion)(void)) {
    DY778AccountTransition *state=DY778AccountTransitionFor(owner);
    if (state.phase==DY778AccountHidden) { if (completion) completion(); return NO; }
    if (state.closingRequested) { if (completion) [state.completions addObject:[completion copy]]; return NO; }
    state.closingRequested=YES; return YES;
}
static void DY778AccountCompactHide(id owner,void (^completion)(void)) {
    DY778AccountTransition *state=DY778AccountTransitionFor(owner);
    if (state.phase==DY778AccountHidden) { if (completion) completion(); return; }
    if (state.phase==DY778AccountHiding) { if (completion) [state.completions addObject:[completion copy]]; return; }
    if (completion) [state.completions insertObject:[completion copy] atIndex:0];
    DY778AccountCompactFreeze(owner); state.phase=DY778AccountHiding; state.closingRequested=YES;
    UIView *root=[owner viewIfLoaded],*container=DY778Read(owner,@"containerView"),*mask=DY778Read(owner,@"maskView");
    root.userInteractionEnabled=NO; NSUInteger generation=state.generation;
    if (!root.window || ![UIView areAnimationsEnabled]) { DY778AccountCompactComplete(owner); return; }
    UIViewPropertyAnimator *animator=[[UIViewPropertyAnimator alloc] initWithDuration:UIAccessibilityIsReduceMotionEnabled() ? .12 : .18 curve:UIViewAnimationCurveEaseIn animations:^{
        container.alpha=0; mask.alpha=0;
        container.transform=UIAccessibilityIsReduceMotionEnabled() ? CGAffineTransformIdentity : CGAffineTransformMakeTranslation(0,12);
    }];
    __weak id weakOwner=owner;
    [animator addCompletion:^(__unused UIViewAnimatingPosition position) {
        id current=weakOwner; if (!current || DY778AccountTransitionFor(current).generation!=generation) return;
        DY778AccountTransitionFor(current).animator=nil;
        DY778AccountCompactComplete(current);
    }];
    state.animator=animator; [animator startAnimation];
}

static void DY778AccountUIHook(Class cls,NSString *name,IMP replacement,IMP *original) {
    NSString *key=[NSString stringWithFormat:@"%@.%@",NSStringFromClass(cls),name];
    BOOL ok=DY778Hook(cls,NSSelectorFromString(name),replacement,original);
    if (ok) [DY778AccountUIHooks addObject:key]; else imp_removeBlock(replacement);
    DY778RecordHook([@"AccountSwitchUI." stringByAppendingString:key],ok);
}
void DY778InstallAccountSwitchUI(void) {
    if (!DY778AccountUIHooks) DY778AccountUIHooks=[NSMutableSet new];
    Class cls=NSClassFromString(@"DYAQuickSwitchMultiAccountViewController");
    if (!cls) return;
    for (NSString *name in @[@"viewDidLayoutSubviews",@"tableView:cellForRowAtIndexPath:",@"tableView:heightForRowAtIndexPath:",@"tableView:heightForHeaderInSection:",@"tableView:heightForFooterInSection:"]) {
        NSString *key=[NSString stringWithFormat:@"%@.%@",NSStringFromClass(cls),name]; if ([DY778AccountUIHooks containsObject:key]) continue;
        SEL selector=NSSelectorFromString(name); Method method=class_getInstanceMethod(cls,selector); if (!method) continue;
        NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
        __block IMP original=NULL; IMP replacement=NULL;
        if ([name isEqual:@"viewDidLayoutSubviews"] && sig.numberOfArguments==2 && !strcmp(sig.methodReturnType,"v"))
            replacement=imp_implementationWithBlock(^(id owner) { DY778AccountCompactDidLayout(owner,selector,original); });
        else if (sig.numberOfArguments==4 && !strcmp([sig getArgumentTypeAtIndex:2],"@")) {
            if (!strcmp(sig.methodReturnType,"@") && !strcmp([sig getArgumentTypeAtIndex:3],"@"))
                replacement=imp_implementationWithBlock(^id(id owner,id table,id path) {
                    UITableViewCell *cell=((id(*)(id,SEL,id,id))original)(owner,selector,table,path);
                    if ([cell isKindOfClass:UITableViewCell.class]) { objc_setAssociatedObject(cell,&DY778AccountCompactCellKey,@(DY778AccountCompact(owner)),OBJC_ASSOCIATION_RETAIN_NONATOMIC); [cell setNeedsLayout]; }
                    return cell;
                });
            else if (!strcmp(sig.methodReturnType,@encode(double)) && !strcmp([sig getArgumentTypeAtIndex:3],"@"))
                replacement=imp_implementationWithBlock(^double(id owner,id table,id path) { return DY778AccountCompact(owner) ? DY778AccountCompactRowHeight() : ((double(*)(id,SEL,id,id))original)(owner,selector,table,path); });
            else if (!strcmp(sig.methodReturnType,@encode(double)) && !strcmp([sig getArgumentTypeAtIndex:3],@encode(NSInteger)))
                replacement=imp_implementationWithBlock(^double(id owner,id table,NSInteger section) { return DY778AccountCompact(owner) ? .01 : ((double(*)(id,SEL,id,NSInteger))original)(owner,selector,table,section); });
        }
        if (replacement) DY778AccountUIHook(cls,name,replacement,&original);
    }
    for (NSString *name in @[@"containerWidth",@"containerHeight",@"viewDidLoad",@"viewWillAppear:",@"viewDidDisappear:",
        @"defaultShowAnimation",@"fadeInAnimation",@"dismissWithDuration:afterDismissBlock:",
        @"transitionDismissWithAnimationStyle:",@"defaultHideAnimationWithDuration:completion:",@"fadeOutAnimation:"]) {
        NSString *key=[NSString stringWithFormat:@"%@.%@",NSStringFromClass(cls),name];
        if ([DY778AccountUIHooks containsObject:key]) continue;
        SEL selector=NSSelectorFromString(name); Method method=class_getInstanceMethod(cls,selector);
        NSMethodSignature *sig=method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
        if (!sig) continue;
        __block IMP original=NULL; IMP replacement=NULL;
        if (sig.numberOfArguments==2 && !strcmp(sig.methodReturnType,@encode(double))) {
            BOOL width=[name isEqual:@"containerWidth"];
            replacement=imp_implementationWithBlock(^double(id owner) {
                if (!DY778AccountCompact(owner) || CGRectGetWidth([[owner viewIfLoaded] bounds])<=0) return ((double(*)(id,SEL))original)(owner,selector);
                DY778AccountPopupFrame frame=DY778AccountCompactFrame(owner); return width ? frame.width : frame.height;
            });
        } else if (!strcmp(sig.methodReturnType,"v")) {
            if (sig.numberOfArguments==2) {
                BOOL loading=[name isEqual:@"viewDidLoad"];
                replacement=imp_implementationWithBlock(^(id owner) {
                    if (!DY778AccountCompact(owner)) { ((void(*)(id,SEL))original)(owner,selector); return; }
                    if (loading) { ((void(*)(id,SEL))original)(owner,selector); DY778AccountCompactPrepare(owner); }
                    else DY778AccountCompactShow(owner);
                });
            } else if (sig.numberOfArguments==3 && !strcmp([sig getArgumentTypeAtIndex:2],@encode(BOOL))) {
                BOOL appearing=[name isEqual:@"viewWillAppear:"];
                replacement=imp_implementationWithBlock(^(id owner,BOOL animated) {
                    ((void(*)(id,SEL,BOOL))original)(owner,selector,animated);
                    if (!DY778AccountCompact(owner)) return;
                    if (appearing) DY778AccountCompactPrepare(owner);
                    else {
                        DY778AccountTransition *state=DY778AccountTransitionFor(owner);
                        if (state.closingRequested) DY778AccountCompactComplete(owner);
                        else {
                            DY778AccountCompactFreeze(owner); state.phase=DY778AccountPreparing;
                        }
                    }
                });
            } else if (sig.numberOfArguments==3 && !strcmp([sig getArgumentTypeAtIndex:2],@encode(NSUInteger))) {
                replacement=imp_implementationWithBlock(^(id owner,NSUInteger style) {
                    if (!DY778AccountCompact(owner) || DY778AccountCompactRequestDismiss(owner,nil))
                        ((void(*)(id,SEL,NSUInteger))original)(owner,selector,style);
                });
            } else if (sig.numberOfArguments==3 && !strcmp([sig getArgumentTypeAtIndex:2],"@?")) {
                replacement=imp_implementationWithBlock(^(id owner,void (^completion)(void)) {
                    if (DY778AccountCompact(owner)) DY778AccountCompactHide(owner,completion);
                    else ((void(*)(id,SEL,id))original)(owner,selector,completion);
                });
            } else if (sig.numberOfArguments==4 && !strcmp([sig getArgumentTypeAtIndex:2],@encode(double)) && !strcmp([sig getArgumentTypeAtIndex:3],"@?")) {
                BOOL visual=[name isEqual:@"defaultHideAnimationWithDuration:completion:"];
                replacement=imp_implementationWithBlock(^(id owner,double duration,void (^completion)(void)) {
                    if (!DY778AccountCompact(owner)) { ((void(*)(id,SEL,double,id))original)(owner,selector,duration,completion); return; }
                    if (visual) DY778AccountCompactHide(owner,completion);
                    else if (DY778AccountCompactRequestDismiss(owner,completion)) ((void(*)(id,SEL,double,id))original)(owner,selector,duration,completion);
                });
            }
        }
        if (replacement) DY778AccountUIHook(cls,name,replacement,&original);
    }
    for (NSString *className in @[@"DYAQuickSwitchOtherAccountTableViewCell",@"DYAQuickSwitchAddAccountTableViewCell"]) {
        Class cellClass=NSClassFromString(className); if (!cellClass) continue;
        NSString *key=[className stringByAppendingString:@".layoutSubviews"];
        if (![DY778AccountUIHooks containsObject:key]) {
            __block IMP original=NULL; IMP replacement=imp_implementationWithBlock(^(UITableViewCell *cell) { ((void(*)(id,SEL))original)(cell,@selector(layoutSubviews)); DY778AccountCompactLayoutCell(cell); });
            DY778AccountUIHook(cellClass,@"layoutSubviews",replacement,&original);
        }
        for (NSString *name in @[@"configWithModel:",@"configWithModel:canDelete:isManage:deleteAction:"]) {
            key=[NSString stringWithFormat:@"%@.%@",className,name];
            SEL selector=NSSelectorFromString(name); Method method=class_getInstanceMethod(cellClass,selector);
            NSMethodSignature *sig=method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
            if ([DY778AccountUIHooks containsObject:key] || !sig || strcmp(sig.methodReturnType,"v")) continue;
            __block IMP original=NULL; IMP replacement=NULL;
            if (sig.numberOfArguments==3 && !strcmp([sig getArgumentTypeAtIndex:2],"@"))
                replacement=imp_implementationWithBlock(^(id cell,id model) { ((void(*)(id,SEL,id))original)(cell,selector,model); objc_setAssociatedObject(cell,&DY778AccountSelectedKey,@([DY778Read(model,@"isSelected") boolValue]),OBJC_ASSOCIATION_RETAIN_NONATOMIC); });
            else if (sig.numberOfArguments==6 && !strcmp([sig getArgumentTypeAtIndex:2],"@") &&
                !strcmp([sig getArgumentTypeAtIndex:3],@encode(BOOL)) && !strcmp([sig getArgumentTypeAtIndex:4],@encode(BOOL)) && !strcmp([sig getArgumentTypeAtIndex:5],"@?"))
                replacement=imp_implementationWithBlock(^(id cell,id model,BOOL canDelete,BOOL manage,id action) { ((void(*)(id,SEL,id,BOOL,BOOL,id))original)(cell,selector,model,canDelete,manage,action); objc_setAssociatedObject(cell,&DY778AccountSelectedKey,@([DY778Read(model,@"isSelected") boolValue]),OBJC_ASSOCIATION_RETAIN_NONATOMIC); });
            if (replacement) DY778AccountUIHook(cellClass,name,replacement,&original);
        }
    }
}
