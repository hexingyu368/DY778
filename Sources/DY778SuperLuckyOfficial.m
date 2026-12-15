// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778SuperLuckyOfficial.h"
#import "DY778Core.h"
#import "DY778LiveRoomContext.h"
#include <math.h>

static const char *SLOType(const char *type) {
    while (type && *type && strchr("rnNoORV",*type)) type++;
    return type ?: "";
}
static BOOL SLOTypeMatches(const char *actual,NSString *expected) {
    actual=SLOType(actual);
    if ([expected isEqual:@"@"]) return actual[0]=='@' && actual[1]!='?';
    if ([expected isEqual:@"B"]) return !strcmp(actual,"B") || !strcmp(actual,"c") || !strcmp(actual,"C");
    if ([expected isEqual:@"q"]) return !strcmp(actual,"q") || !strcmp(actual,"Q");
    if ([expected isEqual:@"CGPoint"]) return !strcmp(actual,@encode(CGPoint));
    return !strcmp(actual,expected.UTF8String);
}
static BOOL SLOSignature(NSMethodSignature *signature,NSString *result,NSArray *arguments) {
    if (!signature || signature.numberOfArguments!=arguments.count+2 || !SLOTypeMatches(signature.methodReturnType,result)) return NO;
    for (NSUInteger i=0;i<arguments.count;i++)
        if (!SLOTypeMatches([signature getArgumentTypeAtIndex:i+2],[arguments objectAtIndex:i])) return NO;
    return YES;
}
static BOOL SLOCan(id object,NSString *selector,NSString *result,NSArray *arguments) {
    if (!object) return NO;
    @try {
        SEL action=NSSelectorFromString(selector);
        return [object respondsToSelector:action] && SLOSignature([object methodSignatureForSelector:action],result,arguments);
    } @catch (__unused NSException *exception) { return NO; }
}
static BOOL SLOClassCan(Class cls,NSString *selector,NSString *result,NSArray *arguments) {
    Method method=cls ? class_getInstanceMethod(cls,NSSelectorFromString(selector)) : NULL;
    if (!method) return NO;
    @try { return SLOSignature([NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)],result,arguments); }
    @catch (__unused NSException *exception) { return NO; }
}
static id SLOGet(id object,NSString *key) {
    if ([object isKindOfClass:NSDictionary.class]) return [object objectForKey:key];
    if (!SLOCan(object,key,@"@",@[])) return nil;
    @try { return ((id(*)(id,SEL))objc_msgSend)(object,NSSelectorFromString(key)); }
    @catch (__unused NSException *exception) { return nil; }
}
static NSString *SLOText(id value) {
    if ([value isKindOfClass:NSAttributedString.class]) value=[value string];
    if (![value isKindOfClass:NSString.class] || [value length]>2048) return @"";
    return [[value componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
}
static NSString *SLOViewText(UIView *view) {
    if ([view isKindOfClass:UIButton.class]) return SLOText([(UIButton *)view currentTitle] ?: [(UIButton *)view currentAttributedTitle]);
    if ([view isKindOfClass:UILabel.class]) return SLOText([(UILabel *)view text]);
    NSString *label=SLOText(view.accessibilityLabel); if (label.length) return label;
    NSString *text=SLOText(SLOGet(view,@"text")); if (text.length) return text;
    text=SLOText(SLOGet(view,@"label")); if (text.length) return text;
    id renderer=SLOGet(view,@"textRenderer");
    return SLOText(SLOGet(renderer,@"attrStr") ?: SLOGet(renderer,@"textStorage"));
}
static NSString *SLONodeText(id node) {
    id view=SLOGet(node,@"view");
    for (id renderer in @[SLOGet(node,@"renderer") ?: NSNull.null,SLOGet(view,@"textRenderer") ?: NSNull.null]) {
        NSString *text=SLOText(SLOGet(renderer,@"attrStr") ?: SLOGet(renderer,@"textStorage")); if (text.length) return text;
    }
    for (id object in @[node ?: NSNull.null,view ?: NSNull.null])
        for (NSString *key in @[@"text",@"label",@"accessibilityText",@"lynxAccessibilityLabel",@"accessibilityLabel"]) {
            NSString *text=SLOText(SLOGet(object,key)); if (text.length) return text;
        }
    return @"";
}
static BOOL SLOForeign(NSString *text) { return [text containsString:@"红包"] || [text containsString:@"优惠券"]; }
static BOOL SLOExplicit(NSString *text) { return [text containsString:@"超级福袋"] && !SLOForeign(text); }
static BOOL SLOMatch(NSString *text,NSString *label) { return label ? [SLOText(text) isEqual:SLOText(label)] : SLOExplicit(text); }
static BOOL SLOVisible(UIView *view,UIView *entry) {
    if (![view isKindOfClass:UIView.class] || !view.window || ![view isDescendantOfView:entry] || CGRectIsEmpty(view.bounds)) return NO;
    for (UIView *cursor=view;cursor;cursor=cursor.superview)
        if (cursor.hidden || cursor.alpha<.05 || !cursor.userInteractionEnabled) return NO;
    CGRect visible=CGRectIntersection([view convertRect:view.bounds toView:entry],entry.bounds);
    if (CGRectIsNull(visible) || visible.size.width<2 || visible.size.height<2) return NO;
    CGPoint center=CGPointMake(CGRectGetMidX(view.bounds),CGRectGetMidY(view.bounds));
    for (UIView *cursor=view.superview;cursor;cursor=cursor.superview)
        if (cursor.clipsToBounds && !CGRectContainsPoint(cursor.bounds,[view convertPoint:center toView:cursor])) return NO;
    return YES;
}
static BOOL SLOContext(UIView *entry,UIViewController *host,NSString *room) {
    if (!NSThread.isMainThread || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive ||
        ![entry isKindOfClass:NSClassFromString(@"IESLiveConfigurableShortTouchView")] ||
        ![host isKindOfClass:NSClassFromString(@"IESLiveAudienceViewController")] || !room.length ||
        host.isBeingDismissed || host.isMovingFromParentViewController || host.presentedViewController ||
        !host.viewIfLoaded.window || entry.window!=host.viewIfLoaded.window || !SLOVisible(entry,host.viewIfLoaded)) return NO;
    return [room isEqual:DY778LiveContextRoomID(host)] && [room isEqual:DY778LiveContextRoomID(SLOGet(entry,@"room"))];
}
static NSArray *SLONodes(id root) {
    if (!root) return nil;
    NSMutableArray *pending=[NSMutableArray arrayWithObject:root], *nodes=[NSMutableArray new];
    NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    while (pending.count && nodes.count<512) {
        id node=pending.lastObject; [pending removeLastObject]; if ([seen containsObject:node]) return nil;
        [seen addObject:node]; [nodes addObject:node]; id children=SLOGet(node,@"children");
        if (children && ![children isKindOfClass:NSArray.class]) return nil;
        if ([children count]>512) return nil;
        for (id child in [children reverseObjectEnumerator]) [pending addObject:child];
    }
    return pending.count ? nil : nodes;
}
static BOOL SLOEnabled(id node) {
    id props=SLOGet(node,@"lynxProps"); if (props && ![props isKindOfClass:NSDictionary.class]) return NO;
    for (NSString *key in @[@"disabled",@"aria-disabled",@"ariaDisabled"]) {
        id value=[props objectForKey:key];
        if (value && value!=NSNull.null && ![value isEqual:@(NO)] && ![value isEqual:@"false"] && ![value isEqual:@"0"]) return NO;
    }
    return ![SLOText(SLOGet(node,@"lynxAccessibilityStatus")) isEqual:@"disabled"];
}
static NSString *SLOEvent(id node) {
    id events=SLOGet(node,@"eventSet"); if (![events isKindOfClass:NSDictionary.class]) return nil;
    for (NSString *name in @[@"tap",@"click"]) {
        id handler=[events objectForKey:name]; if (handler && handler!=NSNull.null) return name;
    }
    return nil;
}

static BOOL SLONodeMatches(id node,NSString *label) {
    if (SLOMatch(SLONodeText(node),label)) return YES;
    if (!label || !SLOEvent(node)) return NO;
    NSArray *children=SLONodes(node); if (!children || children.count>32) return NO;
    UIView *root=SLOGet(node,@"view"); NSMutableOrderedSet *texts=[NSMutableOrderedSet new];
    for (id child in children) {
        UIView *view=SLOGet(child,@"view"); if (!SLOVisible(view,root)) continue;
        NSString *text=SLONodeText(child); if (text.length) [texts addObject:text];
    }
    return SLOMatch([texts.array componentsJoinedByString:@""],label);
}
static id SLOReceiver(id hit,NSString *event,NSArray *nodes) {
    NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (NSUInteger i=0;hit && i<32;i++,hit=SLOGet(hit,@"parent")) {
        if ([nodes indexOfObjectIdenticalTo:hit]==NSNotFound || [seen containsObject:hit] || !SLOEnabled(hit) || SLOForeign(SLONodeText(hit))) return nil;
        [seen addObject:hit]; id events=SLOGet(hit,@"eventSet");
        if (events && ![events isKindOfClass:NSDictionary.class]) return nil;
        id handler=[events objectForKey:event]; if (handler && handler!=NSNull.null) return hit;
    }
    return nil;
}
static id SLOHit(id listener,UIView *view,CGPoint point,UIView *entry) {
    id handler=SLOGet(SLOGet(listener,@"context"),@"eventHandler"); UIView *root=SLOGet(handler,@"rootView");
    if (!SLOVisible(view,entry) || !SLOVisible(root,entry) || ![view isDescendantOfView:root] ||
        !isfinite(point.x) || !isfinite(point.y) || !CGRectContainsPoint(view.bounds,point) ||
        !SLOCan(handler,@"hitTestInner:withEvent:",@"@",@[@"CGPoint",@"@"])) return nil;
    CGPoint local=[view convertPoint:point toView:root]; if (!CGRectContainsPoint(root.bounds,local)) return nil;
    return ((id(*)(id,SEL,CGPoint,id))objc_msgSend)(handler,NSSelectorFromString(@"hitTestInner:withEvent:"),local,nil);
}
@interface DY778SLOTarget : NSObject
@property(nonatomic,strong) UIControl *control;
@property(nonatomic,strong) id listener, leaf, marker;
@property(nonatomic,strong) UIView *view;
@property(nonatomic,copy) NSArray *nodes;
@property(nonatomic,copy) NSString *event;
@property(nonatomic) CGPoint point;
@property(nonatomic) UIControlEvents controlEvent;
@end
@implementation DY778SLOTarget
@end
static BOOL SLOControlActions(UIControl *control,UIControlEvents event) {
    if (!control.enabled || !(control.allControlEvents&event)) return NO;
    for (id target in control.allTargets) {
        for (NSString *name in [control actionsForTarget:target forControlEvent:event])
            if (SLOCan(target,name,@"v",@[]) || SLOCan(target,name,@"v",@[@"@"]) || SLOCan(target,name,@"v",@[@"@",@"@"])) return YES;
    }
    return NO;
}
static NSArray *SLOTargets(UIView *entry,NSString *label) {
    NSMutableArray *pending=[NSMutableArray arrayWithObject:entry], *lynxes=[NSMutableArray new], *targets=[NSMutableArray new];
    NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality]; NSUInteger count=0;
    while (pending.count && count++<320) {
        UIView *view=pending.lastObject; [pending removeLastObject]; if (!SLOVisible(view,entry)) continue;
        [pending addObjectsFromArray:view.subviews]; NSString *text=SLOViewText(view); if (!label && SLOForeign(text)) return nil;
        if ([view isKindOfClass:NSClassFromString(@"LynxView")]) [lynxes addObject:view];
        if (!SLOMatch(text,label)) continue;
        for (UIView *parent=view;parent && [parent isDescendantOfView:entry];parent=parent.superview) {
            if (![parent isKindOfClass:UIControl.class]) continue;
            UIControl *control=(UIControl *)parent;
            UIControlEvents event=SLOControlActions(control,UIControlEventTouchUpInside) ? UIControlEventTouchUpInside :
                SLOControlActions(control,UIControlEventPrimaryActionTriggered) ? UIControlEventPrimaryActionTriggered : 0;
            if (event && ![seen containsObject:control]) {
                [seen addObject:control]; DY778SLOTarget *target=[DY778SLOTarget new]; target.control=control; target.controlEvent=event;
                target.view=control; target.marker=view; target.point=CGPointMake(CGRectGetMidX(control.bounds),CGRectGetMidY(control.bounds)); [targets addObject:target];
            }
            break;
        }
    }
    if (pending.count || lynxes.count>4) return nil;
    for (UIView *lynx in lynxes) {
        id root=SLOGet(SLOGet(SLOGet(lynx,@"templateRender"),@"uiOwner"),@"rootUI") ?:
            SLOGet(SLOGet(SLOGet(lynx,@"rendererContext"),@"uiContext"),@"rootUI");
        NSArray *nodes=SLONodes(root); if (!nodes) return nil;
        for (id node in nodes) {
            NSString *text=SLONodeText(node); UIView *markerView=SLOGet(node,@"view");
            if (!label && SLOVisible(markerView,entry) && SLOForeign(text)) return nil;
            if (!SLONodeMatches(node,label)) continue;
            id listener=node;
            for (NSUInteger i=0;listener && i<12;i++,listener=SLOGet(listener,@"parent")) {
                if ([nodes indexOfObjectIdenticalTo:listener]==NSNotFound || !SLOEnabled(listener)) break;
                UIView *view=SLOGet(listener,@"view"); if (!markerView && SLOVisible(view,entry)) markerView=view;
                NSString *event=SLOEvent(listener); if (!event) continue;
                if (!SLOVisible(markerView,entry) || !SLOVisible(view,entry) || [seen containsObject:listener]) break;
                CGPoint center=CGPointMake(CGRectGetMidX(markerView.bounds),CGRectGetMidY(markerView.bounds));
                CGPoint point=[markerView convertPoint:center toView:view]; id leaf=SLOHit(listener,view,point,entry);
                if (SLOReceiver(leaf,event,nodes)!=listener) break;
                [seen addObject:listener]; DY778SLOTarget *target=[DY778SLOTarget new]; target.listener=listener; target.leaf=leaf;
                target.marker=node; target.view=view; target.point=point; target.event=event; target.nodes=nodes; [targets addObject:target]; break;
            }
        }
    }
    return targets;
}
@protocol DY778SLOTouchInitializing <NSObject>
- (instancetype)initWithName:(NSString *)name targetTag:(long long)tag;
- (instancetype)initWithName:(NSString *)name targetTag:(long long)tag clientPoint:(CGPoint)client pagePoint:(CGPoint)page viewPoint:(CGPoint)view;
@end
static BOOL SLOStillTarget(DY778SLOTarget *target,UIView *entry,NSString *label) {
    id hit=SLOHit(target.listener,target.view,target.point,entry);
    return hit && hit==target.leaf && SLOReceiver(hit,target.event,target.nodes)==target.listener &&
        [SLOEvent(target.listener) isEqual:target.event] && SLONodeMatches(target.marker,label);
}
static BOOL SLODeliveryContext(UIView *entry,UIViewController *host,NSString *room,NSString *label) {
    if (!label) return SLOContext(entry,host,room);
    return NSThread.isMainThread && UIApplication.sharedApplication.applicationState==UIApplicationStateActive &&
        [host isKindOfClass:NSClassFromString(@"IESLiveAudienceViewController")] && !host.isBeingDismissed && !host.isMovingFromParentViewController &&
        host.viewIfLoaded.window && entry.window.windowScene==host.viewIfLoaded.window.windowScene &&
        [room isEqual:DY778LiveContextRoomID(host)] && SLOVisible(entry,entry);
}
static BOOL SLODeliver(DY778SLOTarget *target,UIView *entry,UIViewController *host,NSString *room,NSString *label) {
    if (!SLODeliveryContext(entry,host,room,label) || !SLOVisible(target.view,entry)) return NO;
    CGPoint client=[target.view convertPoint:target.point toView:entry.window];
    UIView *physical=[entry.window hitTest:client withEvent:nil];
    if (physical!=target.view && ![physical isDescendantOfView:target.view]) return NO;
    if (target.control) {
        if (!SLOMatch(SLOViewText(target.marker),label) || !SLOControlActions(target.control,target.controlEvent)) return NO;
        [target.control sendActionsForControlEvents:target.controlEvent]; return YES;
    }
    if (!SLOStillTarget(target,entry,label)) return NO;
    id context=SLOGet(target.listener,@"context"), handler=SLOGet(context,@"eventHandler");
    id emitter=SLOGet(context,@"eventEmitter") ?: SLOGet(handler,@"eventEmitter");
    UIView *root=SLOGet(handler,@"rootView"), *leafView=SLOGet(target.leaf,@"view");
    Class eventClass=NSClassFromString(@"LynxTouchEvent");
    if (!SLOVisible(root,entry) || !SLOVisible(leafView,entry) || !SLOCan(target.leaf,@"signature",@"q",@[]) ||
        !SLOCan(emitter,@"dispatchTouchEvent:",@"B",@[@"@"])) return NO;
    BOOL points=SLOClassCan(eventClass,@"initWithName:targetTag:clientPoint:pagePoint:viewPoint:",@"@",@[@"@",@"q",@"CGPoint",@"CGPoint",@"CGPoint"]);
    if (!points && !SLOClassCan(eventClass,@"initWithName:targetTag:",@"@",@[@"@",@"q"])) return NO;
    long long tag=((long long(*)(id,SEL))objc_msgSend)(target.leaf,NSSelectorFromString(@"signature"));
    id event=points ? [(id<DY778SLOTouchInitializing>)[eventClass alloc] initWithName:target.event targetTag:tag clientPoint:client
        pagePoint:[target.view convertPoint:target.point toView:root] viewPoint:[target.view convertPoint:target.point toView:leafView]] :
        [(id<DY778SLOTouchInitializing>)[eventClass alloc] initWithName:target.event targetTag:tag];
    if (!SLOCan(event,@"setEventTarget:",@"v",@[@"@"]) || !SLOCan(event,@"setTimestamp:",@"v",@[@"d"])) return NO;
    ((void(*)(id,SEL,id))objc_msgSend)(event,NSSelectorFromString(@"setEventTarget:"),target.leaf);
    ((void(*)(id,SEL,double))objc_msgSend)(event,NSSelectorFromString(@"setTimestamp:"),NSDate.date.timeIntervalSince1970);
    if (!SLODeliveryContext(entry,host,room,label) || !SLOStillTarget(target,entry,label)) return NO;
    ((BOOL(*)(id,SEL,id))objc_msgSend)(emitter,NSSelectorFromString(@"dispatchTouchEvent:"),event);
    return YES;
}
BOOL DY778SLOpenOfficialEntry(UIView *entry,UIViewController *host,NSString *room) {
    @try {
        if (!SLOContext(entry,host,room)) return NO;
        NSArray *targets=SLOTargets(entry,nil); if (targets.count!=1) return NO;
        return SLODeliver(targets.firstObject,entry,host,room,nil);
    } @catch (__unused NSException *exception) { return NO; }
}

BOOL DY778SLOPerformBoundTask(UIView *page,UIViewController *host,NSString *room,NSString *label) {
    if (!label.length) return NO;
    @try {
        if (!SLODeliveryContext(page,host,room,label)) return NO;
        NSArray *targets=SLOTargets(page,label);
        return targets.count==1 && SLODeliver(targets.firstObject,page,host,room,label);
    } @catch (__unused NSException *exception) { return NO; }
}

static NSString *SLOIdentifier(id value) {
    if ([value isKindOfClass:NSString.class]) return [value length]<=64 ? value : @"";
    if ([value isKindOfClass:NSNumber.class]) return [[value stringValue] length]<=64 ? [value stringValue] : @"";
    return @"";
}

static BOOL SLOProfileFollowButton(UIView *view) {
    NSString *name=NSStringFromClass(object_getClass(view));
    return [name containsString:@"IESLiveRoomProfileFollowButton"] ||
        [name containsString:@"IESLiveECRoomProfileFollowButton"] ||
        [name containsString:@"IESLiveLifeRoomProfileFollowButton"];
}

DY778SLRoomFollowResult DY778SLFollowCurrentRoomOwner(UIView *roomView,NSString *ownerID) {
    if (!NSThread.isMainThread || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive ||
        !roomView.window || !ownerID.length || ownerID.length>64) return DY778SLRoomFollowUnavailable;
    @try {
        NSMutableArray<UIView *> *pending=[NSMutableArray arrayWithObject:roomView];
        NSMutableArray<UIButton *> *matches=[NSMutableArray new];
        BOOL alreadyFollowed=NO;
        for (NSUInteger index=0;index<pending.count && index<1800;index++) {
            UIView *view=[pending objectAtIndex:index];
            if (!SLOVisible(view,roomView)) continue;
            [pending addObjectsFromArray:view.subviews ?: @[]];
            if (!SLOProfileFollowButton(view)) continue;

            id model=SLOGet(view,@"viewModel"), owner=SLOGet(model,@"currentOwner");
            NSString *actualOwner=@"";
            for (NSString *key in @[@"idStr",@"id_p",@"userID",@"id_str",@"id"]) {
                actualOwner=SLOIdentifier(SLOGet(owner,key));
                if (actualOwner.length) break;
            }
            if (![actualOwner isEqual:ownerID]) continue;

            if (SLOCan(model,@"isFollowed",@"B",@[])) {
                BOOL followed=((BOOL(*)(id,SEL))objc_msgSend)(model,NSSelectorFromString(@"isFollowed"));
                if (followed) { alreadyFollowed=YES; continue; }
            }

            id button=SLOGet(view,@"actionButton");
            if (![button isKindOfClass:UIButton.class] || !SLOVisible(button,roomView) ||
                ![(UIControl *)button isEnabled] || !SLOControlActions(button,UIControlEventTouchUpInside)) continue;
            NSString *title=SLOViewText(button);
            if (![title isEqual:@"关注"] && ![title isEqual:@"关注主播"]) continue;
            [matches addObject:button];
        }
        if (pending.count>=1800 || matches.count>1) return DY778SLRoomFollowUnavailable;
        if (!matches.count) return alreadyFollowed ? DY778SLRoomFollowAlreadySatisfied : DY778SLRoomFollowUnavailable;
        [(UIControl *)matches.firstObject sendActionsForControlEvents:UIControlEventTouchUpInside];
        return DY778SLRoomFollowDispatched;
    } @catch (__unused NSException *exception) { return DY778SLRoomFollowUnavailable; }
}
