// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveOverlays.h"
#import "DY778LiveOverlayPolicy.h"
#import "DY778LiveTools.h"
#import "DY778LiveEntries.h"
#import <UIKit/UIGestureRecognizerSubclass.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

NSNotificationName const DY778LiveOverlaysVisibilityDidChangeNotification = @"DY778LiveOverlaysVisibilityDidChange";
CGRect DY778LiveOverlayAvoidOverlap(UIView *entry, CGRect proposed) {
    UIView *parent=entry.superview; if (!parent) return CGRectZero;
    CGRect safe=CGRectInset(UIEdgeInsetsInsetRect(parent.bounds,parent.safeAreaInsets),10,10);
    DY778OverlayRect occupied[16]; unsigned count=0;
    for (UIView *other in parent.subviews) {
        if (other==entry || other.hidden || other.alpha<.01 || CGRectIsEmpty(other.frame)) continue;
        if (![other isKindOfClass:NSClassFromString(@"DY778LiveFloatingButton")] &&
            ![other isKindOfClass:NSClassFromString(@"DY778LuckyCard")]) continue;
        if (count==16) return CGRectZero;
        CGRect f=DY778LiveEntryRestingFrame(other); occupied[count++]=(DY778OverlayRect){f.origin.x,f.origin.y,f.size.width,f.size.height};
    }
    DY778OverlayRect preferred={proposed.origin.x,proposed.origin.y,proposed.size.width,proposed.size.height};
    DY778OverlayRect available={safe.origin.x,safe.origin.y,safe.size.width,safe.size.height};
    DY778OverlayRect result=DY778Bool(@"liveEntries.snapToEdge") ? DY778OverlayAvoidAtEdges(preferred,available,occupied,count) :
        DY778OverlayAvoid(preferred,available,occupied,count);
    return CGRectMake(result.x,result.y,result.width,result.height);
}
static char DY778OverlaySessionKey;

static NSMapTable<UIViewController *,UIViewController *> *DY778AssistantPanelHosts;
void DY778LiveAssistantPanelRegister(UIViewController *panel, UIViewController *host) {
    if (!NSThread.isMainThread || !panel || !host || panel==host) return;
    if (!DY778AssistantPanelHosts) DY778AssistantPanelHosts=[NSMapTable weakToWeakObjectsMapTable];
    [DY778AssistantPanelHosts setObject:host forKey:panel];
}
BOOL DY778LiveAssistantPanelMatches(UIViewController *panel, UIViewController *host) {
    return NSThread.isMainThread && host && panel && [DY778AssistantPanelHosts objectForKey:panel]==host;
}
BOOL DY778LiveAssistantPanelIsPresented(UIViewController *host) {
    if (!NSThread.isMainThread || !host) return NO;
    for (UIViewController *panel in DY778AssistantPanelHosts.keyEnumerator) {
        UIWindow *window=panel.viewIfLoaded.window;
        if ([DY778AssistantPanelHosts objectForKey:panel]==host && window && !window.hidden) return YES;
    }
    NSUInteger ancestors=0;
    for (UIViewController *vc=host;vc && ancestors++<64;vc=vc.parentViewController) {
        NSUInteger depth=0;
        for (UIViewController *modal=vc.presentedViewController;modal && depth++<32;modal=modal.presentedViewController)
            if (DY778LiveAssistantPanelMatches(modal,host)) return YES;
    }
    return NO;
}
BOOL DY778LiveAssistantPresentationBlocksAutomation(UIViewController *host) {
    if (!NSThread.isMainThread || !host) return YES;
    NSUInteger ancestors=0;
    for (UIViewController *vc=host;vc;vc=vc.parentViewController) {
        if (++ancestors>64) return YES;
        NSUInteger depth=0;
        for (UIViewController *modal=vc.presentedViewController;modal;modal=modal.presentedViewController) {
            if (++depth>32 || !DY778LiveAssistantPanelMatches(modal,host)) return YES;
        }
    }
    return NO;
}

CGRect DY778LiveOverlayDefaultFrame(DY778LiveOverlayRole role, UIView *parent, CGSize size) {
    if (!parent) return CGRectZero;
    CGRect safe = UIEdgeInsetsInsetRect(parent.bounds, parent.safeAreaInsets);
    DY778OverlayRect f = DY778OverlayFrame((int)role,
        (DY778OverlayRect){safe.origin.x, safe.origin.y, safe.size.width, safe.size.height}, size.width, size.height);
    return CGRectMake(f.x, f.y, f.width, f.height);
}

@interface DY778OverlayDoubleTap : UIGestureRecognizer {
    DY778OverlayTouchState _touchState;
    NSUInteger _timeoutGeneration;
}
@property(nonatomic,strong) NSMapTable<UITouch *, NSValue *> *origins;
@end
@implementation DY778OverlayDoubleTap
- (instancetype)initWithTarget:(id)target action:(SEL)action {
    if ((self = [super initWithTarget:target action:action])) {
        _origins = [NSMapTable strongToStrongObjectsMapTable];
        self.cancelsTouchesInView = NO;
        self.delaysTouchesBegan = NO; self.delaysTouchesEnded = NO;
    }
    return self;
}
- (void)reset {
    [super reset]; _touchState = (DY778OverlayTouchState){0};
    [self.origins removeAllObjects]; ++_timeoutGeneration;
}
- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (void)step:(DY778OverlayTouchEvent)event travel:(double)travel {
    DY778OverlayTouchStep(&_touchState, event, (unsigned)self.origins.count, CACurrentMediaTime(), travel);
    if (_touchState.failed) { ++_timeoutGeneration; self.state = UIGestureRecognizerStateFailed; }
    else if (_touchState.recognized) { ++_timeoutGeneration; self.state = UIGestureRecognizerStateRecognized; }
}
- (void)armTimeout:(NSTimeInterval)delay {
    NSUInteger ticket = ++_timeoutGeneration; __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DY778OverlayDoubleTap *gesture = weakSelf;
        if (gesture && gesture->_timeoutGeneration == ticket) [gesture step:DY778OverlayTouchTimeout travel:0];
    });
}
- (double)travel:(NSSet<UITouch *> *)touches {
    double distance = 0;
    for (UITouch *touch in touches) {
        NSValue *origin = [self.origins objectForKey:touch]; if (!origin) continue;
        CGPoint p = [touch locationInView:self.view], q = origin.CGPointValue;
        distance = fmax(distance, hypot(p.x - q.x, p.y - q.y));
    }
    return distance;
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    BOOL first = self.origins.count == 0;
    for (UITouch *touch in touches) [self.origins setObject:[NSValue valueWithCGPoint:[touch locationInView:self.view]] forKey:touch];
    [self step:DY778OverlayTouchDown travel:0];
    if (first && !_touchState.failed) [self armTimeout:.305];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self step:DY778OverlayTouchMove travel:[self travel:touches]];
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    double travel = [self travel:touches];
    for (UITouch *touch in touches) [self.origins removeObjectForKey:touch];
    [self step:DY778OverlayTouchUp travel:travel];
    if (!_touchState.failed && !_touchState.recognized && !self.origins.count) [self armTimeout:.355];
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self step:DY778OverlayTouchCancel travel:0];
}
@end

@interface DY778OverlaySession : NSObject <UIGestureRecognizerDelegate>
@property(nonatomic,weak) UIViewController *host;
@property(nonatomic,weak) UIView *root;
@property(nonatomic,copy) NSString *roomID;
@property(nonatomic,strong) DY778OverlayDoubleTap *gesture;
@property(nonatomic) BOOL hidden;
@property(nonatomic) CGRect bounds;
@property(nonatomic) UIEdgeInsets insets;
- (void)toggle:(UIGestureRecognizer *)gesture;
@end

static BOOL DY778OverlayEditing(UIView *view) {
    if (!view || view.hidden || view.alpha < .01) return NO;
    if (view.isFirstResponder && ([view conformsToProtocol:@protocol(UITextInput)] ||
        [view isKindOfClass:UITextField.class] || [view isKindOfClass:UITextView.class])) return YES;
    for (UIView *child in view.subviews) if (DY778OverlayEditing(child)) return YES;
    return NO;
}
static BOOL DY778OverlayModal(UIViewController *host) {
    for (UIViewController *controller = host; controller; controller = controller.parentViewController)
        if (controller.presentedViewController && !controller.presentedViewController.isBeingDismissed) return YES;
    return NO;
}
BOOL DY778LiveOverlayTouchAllowed(UIViewController *host, UITouch *touch) {
    UIView *root = host.viewIfLoaded;
    BOOL control = NO;
    if (touch) {
        if (touch.type != UITouchTypeDirect || (touch.view != root && ![touch.view isDescendantOfView:root])) return NO;
        for (UIView *view = touch.view; view; view = view.superview) {
            NSString *name = NSStringFromClass(view.class).lowercaseString;
            if ([view isKindOfClass:UIControl.class] || [view conformsToProtocol:@protocol(UITextInput)] ||
                [name containsString:@"flex"] || [name containsString:@"popup"] || [name containsString:@"alert"] ||
                [name containsString:@"keyboard"] || [name containsString:@"sheet"]) { control = YES; break; }
            if (view == root) break;
        }
    }
    BOOL current = root.window && !host.isBeingDismissed && !host.isMovingFromParentViewController;
    return DY778OverlayTouchAllowed(current, UIApplication.sharedApplication.applicationState == UIApplicationStateActive,
        DY778OverlayModal(host), DY778OverlayEditing(root), control);
}
@implementation DY778OverlaySession
- (void)toggle:(UIGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateRecognized ||
        !DY778LiveToolsOwnerIsCurrent(self.host, self.roomID) || !DY778LiveOverlayTouchAllowed(self.host, nil)) return;
    self.hidden = !self.hidden;
    [NSNotificationCenter.defaultCenter postNotificationName:DY778LiveOverlaysVisibilityDidChangeNotification object:self.root];
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    return DY778LiveToolsOwnerIsCurrent(self.host, self.roomID) && DY778LiveOverlayTouchAllowed(self.host, nil);
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    BOOL allowed = DY778LiveToolsOwnerIsCurrent(self.host, self.roomID) && DY778LiveOverlayTouchAllowed(self.host, touch);
    if (!allowed) gesture.state = UIGestureRecognizerStateFailed;
    return allowed;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other { return YES; }
@end

BOOL DY778LiveOverlaysHidden(id hostOrParent) {
    UIView *view = [hostOrParent isKindOfClass:UIViewController.class] ? [hostOrParent viewIfLoaded] :
        ([hostOrParent isKindOfClass:UIView.class] ? hostOrParent : nil);
    for (; view; view = view.superview) {
        DY778OverlaySession *session = objc_getAssociatedObject(view, &DY778OverlaySessionKey);
        if (session) return session.hidden;
    }
    return NO;
}
void DY778LiveOverlaysRefresh(UIViewController *host, NSString *roomID) {
    UIView *root = host.viewIfLoaded; if (!root || !roomID.length) return;
    DY778OverlaySession *session = objc_getAssociatedObject(host, &DY778OverlaySessionKey);
    if (session && (![session.roomID isEqualToString:roomID] || session.root != root)) {
        DY778LiveOverlaysDeactivate(host); session = nil;
    }
    BOOL changed = !session;
    if (!session) {
        session = [DY778OverlaySession new]; session.host = host; session.root = root; session.roomID = roomID;
        session.gesture = [[DY778OverlayDoubleTap alloc] initWithTarget:session action:@selector(toggle:)];
        session.gesture.delegate = session;
        session.gesture.accessibilityLabel = @"双指双击显隐浮窗";
        [root addGestureRecognizer:session.gesture];
        objc_setAssociatedObject(host, &DY778OverlaySessionKey, session, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(root, &DY778OverlaySessionKey, session, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (changed || !CGRectEqualToRect(session.bounds, root.bounds) || !UIEdgeInsetsEqualToEdgeInsets(session.insets, root.safeAreaInsets)) {
        session.bounds = root.bounds; session.insets = root.safeAreaInsets;
        [NSNotificationCenter.defaultCenter postNotificationName:DY778LiveOverlaysVisibilityDidChangeNotification object:root];
    }
    DY778LiveEntriesRefresh(host,roomID);
}
void DY778LiveOverlaysDeactivate(UIViewController *host) {
    DY778LiveEntriesDeactivate(host);
    DY778OverlaySession *session = objc_getAssociatedObject(host, &DY778OverlaySessionKey);

    session.hidden = YES;
    [session.gesture.view removeGestureRecognizer:session.gesture]; session.gesture = nil;
    objc_setAssociatedObject(host, &DY778OverlaySessionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (session.root) [NSNotificationCenter.defaultCenter postNotificationName:DY778LiveOverlaysVisibilityDidChangeNotification object:session.root];
}
