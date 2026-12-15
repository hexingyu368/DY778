// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778AICommentToolbar.h"
#import "DY778Core.h"

static NSArray<NSString *> *DefaultOrder(void) {
    return @[@"ai",@"image",@"mention",@"emoji",@"voice",@"hashtag",@"poi",@"more",@"group",@"videoReply",@"preview",@"nativeAI",@"interact",@"send"];
}
NSString *DY778CommentToolbarTitle(NSString *identifier) {
    return @{@"ai":@"AI 评论",@"image":@"图片",@"mention":@"提及（@）",@"emoji":@"表情",@"voice":@"语音",
             @"nativeAI":@"抖音 AI 创作",@"send":@"发送",@"hashtag":@"话题",@"poi":@"位置",@"more":@"更多",
             @"group":@"群聊",@"videoReply":@"视频回复",@"preview":@"预览",@"interact":@"抖音 AI 互动"}[identifier];
}
static NSArray<NSString *> *PreferenceList(NSString *key,BOOL appendMissing) {
    id saved=[DY778Preferences() objectForKey:key];
    NSArray *all=DefaultOrder();
    NSMutableOrderedSet *ordered=[NSMutableOrderedSet orderedSet];
    if ([saved isKindOfClass:NSArray.class]) for (id item in saved)
        if ([item isKindOfClass:NSString.class] && [all containsObject:item]) [ordered addObject:item];
    if (appendMissing) [ordered addObjectsFromArray:all];
    return ordered.array;
}
NSArray<NSString *> *DY778CommentToolbarOrder(void) { return PreferenceList(@"aiComment.toolbarOrder",YES); }
NSArray<NSString *> *DY778CommentToolbarHidden(void) { return PreferenceList(@"aiComment.toolbarHidden",NO); }

static NSString *Identifier(NSString *accessibility,NSString *elementClass) {
    static NSDictionary *buttons,*elements;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        buttons=@{@"CommentInputViewImageButton":@"image",@"CommentInputViewAtButton":@"mention",
                  @"CommentInputViewEmojiButton":@"emoji",@"CommentInputViewAICreationButton":@"nativeAI",
                  @"CommentInputViewSendButton":@"send",@"CommentInputViewHashtagButton":@"hashtag",
                  @"CommentInputViewPoiButton":@"poi",@"CommentInputViewPreviewButton":@"preview"};
        elements=@{@"CommentImageIconElement":@"image",@"CommentAtIconElement":@"mention",
                   @"CommentEmojiIconElement":@"emoji",@"CommentAudioIconElement":@"voice",
                   @"CommentAICreationIconElement":@"nativeAI",@"CommentAiInteractIconElement":@"interact",
                   @"CommentSendElement":@"send",@"CommentHashtagIconElement":@"hashtag",
                   @"CommentPoiIconElement":@"poi",@"CommentPlusIconElement":@"more",
                   @"CommentGroupChatIconElement":@"group",@"CommentVideoReplyIconElement":@"videoReply",
                   @"CommentPublishPreviewElement":@"preview"};
    });
    NSString *byID=accessibility.length ? buttons[accessibility] : nil;
    if (byID || !elementClass.length) return byID;
    NSString *name=[elementClass componentsSeparatedByString:@"."].lastObject;
    if ([name hasPrefix:@"_TtC"]) {
        for (NSString *known in elements) if ([name hasSuffix:known]) return elements[known];
    }
    return elements[name];
}

@interface DY778ToolbarPlacement : NSObject
@property(nonatomic,weak) UIView *middle;
@property(nonatomic) CGAffineTransform original, applied;
@property(nonatomic) BOOL hidAccessibility, priorAccessibility;
@end
@implementation DY778ToolbarPlacement @end

@interface DY778ToolbarItem : NSObject
@property(nonatomic,weak) UIView *view;
@property(nonatomic,copy) NSString *identifier;
@property(nonatomic) CGRect native, slot;
@end
@implementation DY778ToolbarItem @end

static char PlacementKey, ToolbarKey, StackKey, ClipKey;
static BOOL Shown(UIView *view,UIView *middle) {
    for (UIView *node=view;node;node=node.superview) {
        if (node.hidden || node.alpha<.01) return NO;
        if (node==middle) return YES;
    }
    return NO;
}
static CGAffineTransform NativeTransform(UIView *view) {
    DY778ToolbarPlacement *p=objc_getAssociatedObject(view,&PlacementKey);
    CGAffineTransform actual=view.transform;
    return p && CGAffineTransformEqualToTransform(actual,p.applied) ? p.original : actual;
}
static CGRect NativeRect(UIView *view,UIView *middle) {

    CGRect rect=view.bounds;
    CGPoint anchor=view.layer.anchorPoint,position=view.layer.position;
    rect.origin=CGPointMake(-anchor.x*rect.size.width,-anchor.y*rect.size.height);
    rect=CGRectApplyAffineTransform(rect,NativeTransform(view));
    return [view.superview convertRect:CGRectOffset(rect,position.x,position.y) toView:middle];
}
BOOL DY778CommentToolbarHidesAvailableSend(UIControl *send) {
    DY778ToolbarPlacement *placement=objc_getAssociatedObject(send,&PlacementKey);
    UIView *middle=placement.middle;
    if (!placement.hidAccessibility || !middle.window || ![send.accessibilityIdentifier isEqual:@"CommentInputViewSendButton"] ||
        ![send isDescendantOfView:middle] || !Shown(send,middle) || !Shown(middle,middle.window) ||
        !CGAffineTransformEqualToTransform(send.transform,placement.applied)) return NO;
    CGRect visible=CGRectIntersection(middle.bounds,NativeRect(send,middle));
    return !CGRectIsEmpty(visible) && CGRectIntersectsRect([middle convertRect:visible toView:middle.window],middle.window.bounds);
}
static void RestorePlacement(UIView *view,UIView *middle) {
    DY778ToolbarPlacement *p=objc_getAssociatedObject(view,&PlacementKey);
    if (!p || p.middle!=middle) return;
    if (CGAffineTransformEqualToTransform(view.transform,p.applied) && !CGAffineTransformEqualToTransform(view.transform,p.original))
        view.transform=p.original;
    if (p.hidAccessibility && view.accessibilityElementsHidden) view.accessibilityElementsHidden=p.priorAccessibility;
    objc_setAssociatedObject(view,&PlacementKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void Place(DY778ToolbarItem *item,UIView *middle,CGFloat destination,CGFloat scale,BOOL hide) {
    UIView *view=item.view;
    DY778ToolbarPlacement *p=objc_getAssociatedObject(view,&PlacementKey);
    CGAffineTransform base=NativeTransform(view);
    if (!p || p.middle!=middle) {
        p=[DY778ToolbarPlacement new]; p.middle=middle;
        objc_setAssociatedObject(view,&PlacementKey,p,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGFloat y=CGRectGetMidY(item.native);
    UIView *parent=view.superview;
    CGPoint from=[middle convertPoint:CGPointMake(CGRectGetMidX(item.native),y) toView:parent];
    CGPoint to=[middle convertPoint:CGPointMake(destination,y) toView:parent];
    CGAffineTransform adjusted=base;
    adjusted.a*=scale; adjusted.b*=scale; adjusted.c*=scale; adjusted.d*=scale;
    adjusted.tx+=to.x-from.x+(1-scale)*(from.x-view.layer.position.x-base.tx);
    adjusted.ty+=to.y-from.y+(1-scale)*(from.y-view.layer.position.y-base.ty);
    p.original=base; p.applied=adjusted;
    if (!CGAffineTransformEqualToTransform(view.transform,adjusted)) view.transform=adjusted;
    if (hide && !p.hidAccessibility) {
        p.priorAccessibility=view.accessibilityElementsHidden; view.accessibilityElementsHidden=YES; p.hidAccessibility=YES;
    } else if (!hide && p.hidAccessibility) {
        if (view.accessibilityElementsHidden) view.accessibilityElementsHidden=p.priorAccessibility;
        p.hidAccessibility=NO;
    }
}

@interface DY778ToolbarHits : UIView
@property(nonatomic,copy) NSArray<DY778ToolbarItem *> *items;
@end
@implementation DY778ToolbarHits
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *middle=self.superview;
    CGPoint p=[self convertPoint:point toView:middle];
    for (DY778ToolbarItem *item in self.items) {
        UIView *view=item.view;
        if (!CGRectContainsPoint(item.slot,p) || !view || !Shown(view,middle)) continue;
        for (UIView *v=view;v!=middle;v=v.superview) if (!v.userInteractionEnabled) return nil;
        return [view hitTest:[self convertPoint:point toView:view] withEvent:event];
    }
    return nil;
}
@end

@interface DY778ToolbarState : NSObject
@property(nonatomic,weak) UIView *middle;
@property(nonatomic,weak) UIButton *ai;
@property(nonatomic,strong) DY778ToolbarHits *hits;
@property(nonatomic,strong) NSHashTable<UIView *> *placed,*unclipped,*stacks;
@property(nonatomic) BOOL queued,layingOut;
@end
@implementation DY778ToolbarState @end

static void ApplyToolbar(DY778ToolbarState *state);
static void StackDidLayout(UIView *stack) {
    DY778ToolbarState *state=objc_getAssociatedObject(stack,&StackKey);
    if (!state || state.queued || state.layingOut || ![stack isDescendantOfView:state.middle]) return;
    state.queued=YES;
    __weak DY778ToolbarState *weak=state;
    dispatch_async(dispatch_get_main_queue(),^{
        DY778ToolbarState *live=weak;
        live.queued=NO;
        if (live && live.middle.window && objc_getAssociatedObject(live.middle,&ToolbarKey)==live) ApplyToolbar(live);
    });
}
static void ObserveNativeLayout(void) {
    static IMP original=NULL;
    Class stack=NSClassFromString(@"AWEElementStackView");
    if (original || !stack) return;
    SEL action=@selector(layoutSubviews);
    IMP hook=imp_implementationWithBlock(^(UIView *view){
        ((void(*)(id,SEL))original)(view,action);
        StackDidLayout(view);
    });
    if (!DY778Hook(stack,action,hook,&original)) imp_removeBlock(hook);
}
static NSString *ElementID(UIView *element) {
    id name=DY778Read(element,@"elementClassName");
    NSString *identifier=Identifier(nil,[name isKindOfClass:NSString.class] ? name : nil);
    return identifier ?: Identifier(nil,NSStringFromClass([DY778Read(element,@"element") class]));
}
static BOOL IsElement(UIView *view) { return [view respondsToSelector:NSSelectorFromString(@"elementClassName")]; }

static void Collect(UIView *node,UIView *middle,UIView *element,NSString *elementID,NSMutableArray *items,
                    NSMutableArray *editors,NSHashTable *stacks,NSUInteger *budget) {
    if (!*budget) return;
    --*budget;
    if ([node isKindOfClass:UIStackView.class]) [stacks addObject:node];
    if (node.hidden || node.alpha<.01) return;
    if ([node isKindOfClass:UITextView.class] || [node isKindOfClass:UITextField.class]) { [editors addObject:node]; return; }
    if (IsElement(node)) { element=node; elementID=ElementID(node); }
    BOOL control=[node isKindOfClass:UIControl.class];
    BOOL gesture=NO;
    if (elementID.length && !control) for (UIGestureRecognizer *recognizer in node.gestureRecognizers)
        if (recognizer.enabled) { gesture=YES; break; }
    if (control || gesture) {
        NSString *key=Identifier(node.accessibilityIdentifier,nil) ?: elementID;
        if (!key && control) for (id target in [(UIControl *)node allTargets]) {
            key=Identifier(nil,NSStringFromClass([target class])); if (key) break;
        }
        UIView *container=element ? element.superview : node.superview;
        if (key || (control && ([(UIControl *)node allControlEvents] || [(UIControl *)node allTargets].count ||
                                node.gestureRecognizers.count) && [container isKindOfClass:UIStackView.class] &&
                    ((UIStackView *)container).axis==UILayoutConstraintAxisHorizontal)) {
            CGRect rect=NativeRect(node,middle);
            if (rect.size.width>0 && rect.size.height>0 && CGRectIntersectsRect(rect,middle.bounds)) {
                DY778ToolbarItem *item=[DY778ToolbarItem new]; item.view=node; item.native=rect; item.identifier=key;
                [items addObject:item];
            }
            return;
        }
    }
    for (UIView *child in node.subviews) {
        if ([child isKindOfClass:DY778ToolbarHits.class] || [child.accessibilityIdentifier isEqual:@"DY778AICommentButton"]) continue;
        Collect(child,middle,element,elementID,items,editors,stacks,budget);
    }
}
static void ResetUnused(DY778ToolbarState *state,NSHashTable *placed,NSHashTable *unclipped) {
    for (UIView *view in state.placed.allObjects)
        if (![placed containsObject:view]) RestorePlacement(view,state.middle);
    for (UIView *view in state.unclipped.allObjects)
        if (![unclipped containsObject:view] && objc_getAssociatedObject(view,&ClipKey)==state) {
            if (!view.clipsToBounds) view.clipsToBounds=YES;
            objc_setAssociatedObject(view,&ClipKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    state.placed=placed; state.unclipped=unclipped;
}
void DY778RestoreAICommentToolbar(UIView *middle) {
    DY778ToolbarState *state=objc_getAssociatedObject(middle,&ToolbarKey);
    if (!state) return;
    [state.hits removeFromSuperview]; [state.ai removeFromSuperview]; ResetUnused(state,nil,nil);
    for (UIView *view in state.stacks.allObjects) if (objc_getAssociatedObject(view,&StackKey)==state)
        objc_setAssociatedObject(view,&StackKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(middle,&ToolbarKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void AllowDrawing(DY778ToolbarState *state,UIView *view,NSHashTable *unclipped) {
    for (UIView *node=view.superview;node && node!=state.middle;node=node.superview) {
        if (node.clipsToBounds || objc_getAssociatedObject(node,&ClipKey)) {
            if (node.clipsToBounds) node.clipsToBounds=NO;
            if (objc_getAssociatedObject(node,&ClipKey)!=state)
                objc_setAssociatedObject(node,&ClipKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [unclipped addObject:node];
        }
    }
}
static NSComparisonResult LeftToRight(DY778ToolbarItem *a,DY778ToolbarItem *b) {
    CGFloat x=CGRectGetMidX(a.native),other=CGRectGetMidX(b.native);
    return x<other ? NSOrderedAscending : x>other ? NSOrderedDescending : NSOrderedSame;
}

static void LayoutRow(DY778ToolbarState *state) {
    UIView *middle=state.middle;
    NSMutableArray<DY778ToolbarItem *> *items=[NSMutableArray new],*row=[NSMutableArray new];
    NSMutableArray<UIView *> *editors=[NSMutableArray new];
    NSUInteger budget=512;
    NSHashTable *stacks=[NSHashTable weakObjectsHashTable];
    Collect(middle,middle,nil,nil,items,editors,stacks,&budget);
    for (UIView *stack in state.stacks.allObjects) {
        if ([stack isDescendantOfView:middle]) [stacks addObject:stack];
        else if (objc_getAssociatedObject(stack,&StackKey)==state)
            objc_setAssociatedObject(stack,&StackKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    for (UIView *stack in stacks) if (objc_getAssociatedObject(stack,&StackKey)!=state)
        objc_setAssociatedObject(stack,&StackKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    state.stacks=stacks;
    NSHashTable *placed=[NSHashTable weakObjectsHashTable],*unclipped=[NSHashTable weakObjectsHashTable];
    NSArray *order=DY778CommentToolbarOrder(),*hidden=DY778CommentToolbarHidden();
    DY778ToolbarItem *anchor=nil;
    for (NSString *key in @[@"image",@"mention",@"emoji",@"voice",@"nativeAI",@"send"]) {
        for (DY778ToolbarItem *item in items) if ([item.identifier isEqual:key]) { anchor=item; break; }
        if (anchor) break;
    }
    CGFloat y=anchor ? CGRectGetMidY(anchor.native) : 0,left=CGRectGetMinX(middle.bounds)+MAX(8,middle.safeAreaInsets.left);
    CGFloat right=CGRectGetMaxX(middle.bounds)-MAX(8,middle.safeAreaInsets.right),nativeLeft=right;
    if (anchor) for (DY778ToolbarItem *item in items) {
        if (fabs(CGRectGetMidY(item.native)-y)>MIN(18,(anchor.native.size.height+item.native.size.height)*.42)) continue;
        nativeLeft=MIN(nativeLeft,CGRectGetMinX(item.native));
        if (item.identifier && [hidden containsObject:item.identifier]) {

            Place(item,middle,CGRectGetMaxX(middle.bounds)+middle.window.bounds.size.width+item.native.size.width,1,YES);
            [placed addObject:item.view];
        } else [row addObject:item];
    }

    for (UIView *editor in editors) {
        CGRect box=[editor convertRect:editor.bounds toView:middle];
        if (y>CGRectGetMinY(box)-2 && y<CGRectGetMaxY(box)+2 && CGRectGetMinX(box)<nativeLeft)
            left=MAX(left,MIN(nativeLeft,CGRectGetMaxX(box)+4));
    }
    if (!editors.count && nativeLeft>CGRectGetMidX(middle.bounds)) left=MAX(left,nativeLeft-4);
    UIButton *ai=state.ai;
    if (ai && anchor && ![hidden containsObject:@"ai"] && right>left) {
        if (ai.superview!=middle) { [ai removeFromSuperview]; ai.translatesAutoresizingMaskIntoConstraints=YES; [middle addSubview:ai]; }
        DY778ToolbarItem *item=[DY778ToolbarItem new]; item.identifier=@"ai"; item.view=ai; item.native=CGRectMake(nativeLeft-32,y-16,32,32);
        [row addObject:item];
    } else [ai removeFromSuperview];
    [row sortUsingComparator:^NSComparisonResult(DY778ToolbarItem *a,DY778ToolbarItem *b){
        NSUInteger first=a.identifier ? [order indexOfObject:a.identifier] : NSNotFound;
        NSUInteger second=b.identifier ? [order indexOfObject:b.identifier] : NSNotFound;
        return first==second ? LeftToRight(a,b) : first<second ? NSOrderedAscending : NSOrderedDescending;
    }];
    CGFloat available=MAX(0,right-left),total=0;
    for (DY778ToolbarItem *item in row) total+=item.native.size.width;
    CGFloat scale=total>available && total>0 ? available/total : 1;
    CGFloat gap=row.count ? MAX(0,(available-total*scale)/row.count) : 0;
    CGFloat x=left+gap/2;
    if (available>0) for (DY778ToolbarItem *item in row) {
        CGFloat width=item.native.size.width*scale,mid=x+width/2;
        if (item.view==ai) {
            CGRect frame=CGRectMake(x,y-16*scale,width,32*scale);
            if (!CGRectEqualToRect(ai.frame,frame)) ai.frame=frame;
        } else {
            AllowDrawing(state,item.view,unclipped);
            Place(item,middle,mid,scale,NO); [placed addObject:item.view];
        }
        CGFloat touchHeight=MAX(44,item.native.size.height);
        item.slot=CGRectIntersection(middle.bounds,CGRectMake(x-gap/2,y-touchHeight/2,width+gap,touchHeight));
        x+=width+gap;
    }
    ResetUnused(state,placed,unclipped);
    if (row.count && available>0) {
        if (!state.hits) {
            state.hits=[DY778ToolbarHits new]; state.hits.accessibilityElementsHidden=YES;
            [middle addSubview:state.hits];
        } else if (middle.subviews.lastObject!=state.hits) [middle bringSubviewToFront:state.hits];
        CGRect bounds=row.firstObject.slot;
        for (DY778ToolbarItem *item in row) bounds=CGRectUnion(bounds,item.slot);
        if (!CGRectEqualToRect(state.hits.frame,bounds)) state.hits.frame=bounds;
        state.hits.items=row;
    } else { [state.hits removeFromSuperview]; state.hits=nil; }
}
static void ApplyToolbar(DY778ToolbarState *state) {
    if (state.layingOut) return;
    state.layingOut=YES;
    [UIView performWithoutAnimation:^{ LayoutRow(state); }];
    state.layingOut=NO;
}
void DY778LayoutAICommentToolbar(UIView *middle,UIButton *aiButton) {
    if (!middle.window || (!aiButton && !DY778CommentToolbarHidden().count && [DY778CommentToolbarOrder() isEqualToArray:DefaultOrder()])) {
        DY778RestoreAICommentToolbar(middle); return;
    }
    DY778ToolbarState *state=objc_getAssociatedObject(middle,&ToolbarKey);
    if (!state) {
        state=[DY778ToolbarState new]; state.middle=middle;
        objc_setAssociatedObject(middle,&ToolbarKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        ObserveNativeLayout();
    }
    if (state.ai!=aiButton) { [state.ai removeFromSuperview]; state.ai=aiButton; }
    ApplyToolbar(state);
}
