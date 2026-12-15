// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778CommentSortLayout.h"

static BOOL DYCSVisible(UIView *view,UIView *root,BOOL requireInput) {
    if (!view || ![view isDescendantOfView:root]) return NO;
    for (UIView *node=view;node;node=node.superview) {
        if (node.hidden || node.alpha<=.01 || (requireInput && !node.userInteractionEnabled)) return NO;
        if (node==root) return YES;
    }
    return NO;
}
static NSArray<UIView *> *DYCSLayoutViews(UIView *root) {
    NSMutableArray *queue=[NSMutableArray arrayWithObject:root];
    for (NSUInteger i=0;i<queue.count;i++) for (UIView *child in [queue[i] subviews]) {
        if (queue.count>=240) return queue;

        if ([child isKindOfClass:UICollectionViewCell.class] || [child isKindOfClass:UITableViewCell.class]) continue;
        if (!child.hidden && child.alpha>.01) [queue addObject:child];
    }
    return queue;
}
static BOOL DYCSReject(NSString **reason,NSString *value) { if (reason) *reason=value; return NO; }
static BOOL DYCSButtonHit(UIView *root,UIButton *button) {
    CGPoint center=CGPointMake(CGRectGetMidX(button.bounds),CGRectGetMidY(button.bounds));
    UIView *hit=[root hitTest:[button convertPoint:center toView:root] withEvent:nil];
    return hit==button || [hit isDescendantOfView:button];
}
static BOOL DYCSAnchors(NSArray<UIView *> *views,UIView *root,BOOL requireInput,
                        UIView **expand,UIView **dismiss,NSString **reason) {
    for (UIView *node in views) {
        if (![node isKindOfClass:UIButton.class] || !DYCSVisible(node,root,requireInput)) continue;
        NSString *name=node.accessibilityIdentifier;
        if ([name isEqual:@"CommentPanelMagnifyButton"] || [name isEqual:@"CommentPanelShrinkButton"]) {
            if (*expand) return DYCSReject(reason,@"ambiguous_magnify");
            *expand=node;
        } else if ([name isEqual:@"CommentPanelCloseButton"]) {
            if (*dismiss) return DYCSReject(reason,@"ambiguous_close");
            *dismiss=node;
        }
    }
    return (*expand && *dismiss && (*expand).superview==(*dismiss).superview) || DYCSReject(reason,@"native_anchors_not_ready");
}
static BOOL DYCSTarget(UIView *anchor,UIView *close,CGRect *target,NSString **reason) {
    UIView *host=anchor.superview;
    CGRect frame=[anchor convertRect:anchor.bounds toView:host];
    CGRect closeFrame=[close convertRect:close.bounds toView:host];
    CGFloat diameter=MIN(CGRectGetWidth(frame),CGRectGetHeight(frame));
    if (diameter<16 || diameter>44 || CGRectIsEmpty(closeFrame)) return DYCSReject(reason,@"native_anchor_geometry");
    CGFloat step=CGRectGetMidX(closeFrame)-CGRectGetMidX(frame);
    if (step<diameter+4 || step>diameter+40) step=diameter+12;
    *target=CGRectMake(CGRectGetMidX(frame)-step-diameter/2,CGRectGetMidY(frame)-diameter/2,diameter,diameter);
    if (!CGRectContainsRect(host.bounds,*target)) return DYCSReject(reason,@"header_space_unavailable");
    if (CGRectIntersectsRect(*target,frame) || CGRectIntersectsRect(*target,closeFrame)) return DYCSReject(reason,@"native_control_overlap");
    return YES;
}
static void DYCSMount(UIView *host,UIButton *button,CGRect target) {
    if (button.superview==host && CGRectEqualToRect(button.frame,target)) return;
    [UIView performWithoutAnimation:^{
        if (button.superview!=host) [host addSubview:button];
        if (!CGRectEqualToRect(button.frame,target)) button.frame=target;
    }];
}
void DY778PrepareCommentSortForTransition(UIView *root,UIButton *button) {
    if (!button) return;
    if (button.userInteractionEnabled) button.userInteractionEnabled=NO;
    if (button.isAccessibilityElement) button.isAccessibilityElement=NO;
    if (!root) return;
    UIView *anchor=nil,*close=nil; CGRect target;
    if (DYCSAnchors(DYCSLayoutViews(root),root,NO,&anchor,&close,NULL) && DYCSTarget(anchor,close,&target,NULL))
        DYCSMount(anchor.superview,button,target);
}
static UIView *DYCSPlaceSortButton(UIView *root,UIButton *button,NSString **reason) {
    if (!root.window || !button || !DYCSVisible(root,root,NO)) { DYCSReject(reason,@"panel_not_visible"); return nil; }
    if (!root.userInteractionEnabled) { DYCSReject(reason,@"panel_input_suspended"); return nil; }
    UIView *anchor=nil,*close=nil; CGRect target;
    if (!DYCSAnchors(DYCSLayoutViews(root),root,YES,&anchor,&close,reason) || !DYCSTarget(anchor,close,&target,reason)) return nil;
    UIView *host=anchor.superview;

    DYCSMount(host,button,target);
    if (!button.userInteractionEnabled) button.userInteractionEnabled=YES;
    if (!button.isAccessibilityElement) button.isAccessibilityElement=YES;
    if (!DYCSButtonHit(root,button)) {
        if (host.subviews.lastObject!=button) [UIView performWithoutAnimation:^{ [host bringSubviewToFront:button]; }];
        if (!DYCSButtonHit(root,button)) { DYCSReject(reason,@"native_hit_test_redirected"); return nil; }
    }
    if (reason) *reason=@"ready";
    return anchor;
}

BOOL DY778CommentSortTrackingHeader(UIView *root,UIButton *button) {
    UIView *host=button.superview;
    if (!root.window || !DYCSVisible(host,root,NO)) return NO;
    NSArray *views=DYCSLayoutViews(root); UIView *anchor=nil,*close=nil; CGRect target;
    if (!DYCSAnchors(views,root,NO,&anchor,&close,NULL) || anchor.superview!=host ||
        !DYCSTarget(anchor,close,&target,NULL) || !CGRectEqualToRect(target,button.frame)) return NO;
    return YES;
}
UIView *DY778LayoutCommentSortButton(UIView *root,UIButton *button,BOOL allowHold,BOOL *held,NSString **reason) {
    UIView *previousHost=button.superview;
    CGRect previousFrame=button.frame;
    NSString *failure=nil;
    UIView *anchor=DYCSPlaceSortButton(root,button,&failure);

    BOOL transient=[failure isEqual:@"panel_input_suspended"] || [failure isEqual:@"native_anchors_not_ready"] || [failure hasPrefix:@"ambiguous_"] ||
        [failure isEqual:@"native_anchor_geometry"] || [failure isEqual:@"native_hit_test_redirected"];
    BOOL retain=!anchor && allowHold && transient && previousHost && button.superview==previousHost &&
        CGRectEqualToRect(previousFrame,button.frame) && root.window && DYCSVisible(previousHost,root,NO) && !CGRectIsEmpty(button.frame) && CGRectContainsRect(previousHost.bounds,button.frame);

    if (retain && button.userInteractionEnabled) button.userInteractionEnabled=NO;
    if (retain && button.isAccessibilityElement) button.isAccessibilityElement=NO;
    if (!anchor && !retain && button.superview) [button removeFromSuperview];
    if (held) *held=retain;
    if (reason) *reason=failure;
    return anchor;
}
