// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveInfo.h"
#import "DY778LiveEntries.h"
#import "DY778LiveTools.h"
#import "DY778LiveClockStyle.h"
#import <QuartzCore/QuartzCore.h>

static char DY778LiveClockStateKey;
static NSHashTable *DY778LiveClockOwners;
static NSMutableSet *DY778LiveClockHooks;
static id DY778ClockRoom(id owner, NSUInteger depth) {
    if (!owner || depth > 4) return nil;
    for (NSString *key in @[@"roomModel",@"room",@"currentRoom",@"rawRoom",@"rawHTSLiveRoomModel"]) {
        id child=DY778Read(owner,key); if (child && child != owner) { id room=DY778ClockRoom(child,depth+1); if (room) return room; }
    }
    return DY778LiveRoomIdentifier(owner).length ? owner : nil;
}
@interface DY778LiveClockState : NSObject <UIGestureRecognizerDelegate>
@property(nonatomic, weak) UIViewController *owner;
@property(nonatomic, strong) DY778LiveClockBadge *capsule;
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic, strong) id request;
@property(nonatomic, copy) NSString *roomID;
@property(nonatomic) double start, lastRequest, lastLayoutRefresh;
@property(nonatomic) CGSize layoutSize;
@property(nonatomic) NSUInteger generation, attempts;
@property(nonatomic) BOOL active, dragging;
@property(nonatomic) CGPoint dragOrigin;
@property(nonatomic) CGSize dragBounds;
@property(nonatomic,strong) UIPanGestureRecognizer *pan;
@property(nonatomic,strong) UILongPressGestureRecognizer *hold;
- (void)refresh;
- (void)stop;
@end
@implementation DY778LiveClockState
- (void)dealloc { [_timer invalidate]; [_hold.view removeGestureRecognizer:_hold]; [_capsule removeFromSuperview]; }
- (void)removeCapsule {
    self.dragging=NO; [self.hold.view removeGestureRecognizer:self.hold]; self.hold=nil; self.pan=nil;
    [self.capsule removeFromSuperview]; self.capsule=nil;
}
- (void)stop {
    self.generation++; [self.timer invalidate]; self.timer=nil; self.request=nil;
    [self removeCapsule];
    if (self.roomID.length) DY778LiveEntriesUpdateClock(self.owner,self.roomID,nil);
}
- (NSString *)positionPrefix { return CGRectGetWidth(self.owner.view.bounds)>CGRectGetHeight(self.owner.view.bounds) ? @"liveInfo.landscape" : @"liveInfo.portrait"; }
- (BOOL)pinned { return [DY778Preferences() boolForKey:[self.positionPrefix stringByAppendingString:@".pinned"]]; }
- (void)updateInteraction {
    BOOL pinned=self.pinned;
    if (pinned) self.dragging=NO;
    self.pan.enabled=!pinned; self.capsule.userInteractionEnabled=!pinned;
    self.capsule.accessibilityHint=pinned ? @"位置已固定，长按取消固定" : @"拖动调整位置，长按固定";
}
- (void)savePosition {
    CGRect available=self.available; CGSize size=self.capsule.bounds.size; NSString *prefix=self.positionPrefix;
    [DY778Preferences() setDouble:DY778LivePosition((self.capsule.frame.origin.x-available.origin.x)/MAX(1,available.size.width-size.width)) forKey:[prefix stringByAppendingString:@".x"]];
    [DY778Preferences() setDouble:DY778LivePosition((self.capsule.frame.origin.y-available.origin.y)/MAX(1,available.size.height-size.height)) forKey:[prefix stringByAppendingString:@".y"]];
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    if (!self.active || !self.capsule || self.capsule.hidden || !self.owner.viewIfLoaded.window || DY778LiveEntriesMenuVisible(self.owner)) return NO;
    if (gesture==self.pan) return !self.pinned;
    if (gesture!=self.hold) return NO;
    CGRect bounds=self.capsule.bounds;
    return CGRectContainsPoint(CGRectInset(bounds,-MAX(3,(44-bounds.size.width)/2),-MAX(3,(44-bounds.size.height)/2)),[touch locationInView:self.capsule]);
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    return self.active && self.capsule && !self.capsule.hidden && self.owner.viewIfLoaded.window &&
        (gesture==self.pan ? !self.pinned : gesture==self.hold && !self.dragging);
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    if (gesture!=self.hold || ![other isKindOfClass:UILongPressGestureRecognizer.class]) return NO;
    UILongPressGestureRecognizer *hold=(UILongPressGestureRecognizer *)other;
    return other!=gesture && hold.numberOfTouchesRequired==1 && !hold.numberOfTapsRequired && hold.delegate!=self;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return gesture==self.hold && other!=self.pan && [other isKindOfClass:UIPanGestureRecognizer.class];
}
- (void)togglePin:(UILongPressGestureRecognizer *)gesture {
    if (gesture!=self.hold || gesture.state!=UIGestureRecognizerStateBegan || ![self gestureRecognizerShouldBegin:gesture]) return;
    BOOL pinned=!self.pinned;
    if (pinned) [self savePosition];
    [DY778Preferences() setBool:pinned forKey:[self.positionPrefix stringByAppendingString:@".pinned"]];
    [self updateInteraction];
    [NSNotificationCenter.defaultCenter postNotificationName:DY778PreferencesChangedNotification object:nil userInfo:@{@"key":@"liveInfo.position"}];
    DY778ShowToast(@"liveClockPosition",pinned ? @"位置已固定，再次长按可取消" : @"已取消固定，可拖动调整位置",NO,YES);
}
- (CGRect)available {
    UIView *root=self.owner.viewIfLoaded;
    CGRect bounds=root.bounds;
    if (root.window) bounds=CGRectIntersection(bounds,[root convertRect:root.window.bounds fromView:root.window]);
    return CGRectIsNull(bounds) ? CGRectZero : CGRectInset(bounds,6,6);
}
- (void)place {
    [self updateInteraction];
    UIView *root=self.owner.viewIfLoaded; if (!root || !self.capsule || self.dragging) return;
    CGRect available=self.available; CGSize size=self.capsule.intrinsicContentSize;
    size.width=MIN(size.width,available.size.width); if (size.width<32 || available.size.height<size.height) { self.capsule.hidden=YES; return; }
    self.capsule.hidden=NO;
    NSString *prefix=self.positionPrefix;
    NSNumber *x=[DY778Preferences() objectForKey:[prefix stringByAppendingString:@".x"]], *y=[DY778Preferences() objectForKey:[prefix stringByAppendingString:@".y"]];
    CGFloat defaultVerticalPosition=[prefix hasSuffix:@"portrait"] ? .24 : .18;
    CGFloat px=CGRectGetMidX(available)-size.width/2;
    CGFloat py=available.origin.y+(available.size.height-size.height)*defaultVerticalPosition;
    if ([x isKindOfClass:NSNumber.class] && [y isKindOfClass:NSNumber.class]) {
        px=available.origin.x+DY778LivePosition(x.doubleValue)*MAX(0,available.size.width-size.width);
        py=available.origin.y+DY778LivePosition(y.doubleValue)*MAX(0,available.size.height-size.height);
    }
    py=MAX(CGRectGetMinY(available),MIN(py,CGRectGetMaxY(available)-size.height));
    CGRect frame=CGRectMake(round(px),round(py),ceil(size.width),ceil(size.height));
    if (!CGRectEqualToRect(self.capsule.frame,frame)) self.capsule.frame=frame;
    if (root.subviews.lastObject!=self.capsule && !DY778LiveEntriesMenuVisible(self.owner)) [root bringSubviewToFront:self.capsule];
}
- (void)drag:(UIPanGestureRecognizer *)pan {
    if (self.pinned || !self.active || !self.capsule || self.capsule.hidden || !self.owner.viewIfLoaded.window) { self.dragging=NO; return; }
    UIView *root=self.owner.viewIfLoaded; CGRect available=self.available;
    if (pan.state==UIGestureRecognizerStateBegan) { self.dragging=YES; self.dragOrigin=self.capsule.frame.origin; self.dragBounds=root.bounds.size; }
    if (!CGSizeEqualToSize(self.dragBounds,root.bounds.size)) { self.dragging=NO; [self place]; return; }
    CGPoint translation=[pan translationInView:root]; CGSize size=self.capsule.bounds.size;
    self.capsule.frame=CGRectMake(MAX(available.origin.x,MIN(self.dragOrigin.x+translation.x,CGRectGetMaxX(available)-size.width)),MAX(available.origin.y,MIN(self.dragOrigin.y+translation.y,CGRectGetMaxY(available)-size.height)),size.width,size.height);
    if (pan.state==UIGestureRecognizerStateEnded) {
        [self savePosition];
        self.dragging=NO; [self place];
    } else if (pan.state==UIGestureRecognizerStateCancelled || pan.state==UIGestureRecognizerStateFailed) { self.dragging=NO; [self place]; }
}
- (void)fetchStart {
    if (self.request || self.attempts>=3 || !self.roomID.length || (self.lastRequest>0 && CACurrentMediaTime()-self.lastRequest<10)) return;
    Class cls=NSClassFromString(@"HTSLiveRoomAPI");
    if (!DY778LiveRoomAPIAvailable(cls)) return;
    NSNumber *room=@(self.roomID.longLongValue); if (room.longLongValue<=0) return;
    id<DY778NativeRoomAPI> api=[(id<DY778NativeRoomAPI>)[cls alloc] initWithRoomID:room]; if (!api) return;
    self.request=api; self.attempts++; self.lastRequest=CACurrentMediaTime();
    NSUInteger generation=self.generation; NSString *identifier=self.roomID; __weak typeof(self) weakSelf=self; __weak id weakAPI=api;
    [api fetchRoomInfoWithRoomID:room completion:^(id result, __unused id serverTime, id error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            DY778LiveClockState *self=weakSelf;
            if (!self || !weakAPI || self.request!=weakAPI || self.generation!=generation || ![self.roomID isEqual:identifier] ||
                ![DY778LiveRoomIdentifier(DY778ClockRoom(self.owner,0)) isEqual:identifier] || !self.active) return;
            self.request=nil; double start=error ? 0 : DY778LiveRoomStart(result,identifier,0);
            if (start) self.start=start; [self refresh];
        });
    }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,8*NSEC_PER_SEC),dispatch_get_main_queue(), ^{
        DY778LiveClockState *self=weakSelf; if (self.generation==generation && weakAPI && self.request==weakAPI) { self.request=nil; [self refresh]; }
    });
}
- (void)refresh {
    if (!self.active || !DY778Bool(@"liveInfo.duration")) {
        if (self.timer || self.capsule || self.request) [self stop];
        return;
    }
    UIView *root=self.owner.viewIfLoaded;
    BOOL visible=root.window && !root.hidden && root.alpha>.01;
    if (visible) {
        CGRect frame=[root convertRect:root.bounds toView:root.window]; CGRect intersection=CGRectIntersection(frame,root.window.bounds);
        visible=!CGRectIsNull(intersection) && intersection.size.width*intersection.size.height >= frame.size.width*frame.size.height*.6;
        for (UIView *parent=root.superview; visible && parent; parent=parent.superview) visible=!parent.hidden && parent.alpha>.01;
    }
    if (!visible || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) { [self stop]; return; }
    id room=DY778ClockRoom(self.owner,0); NSString *identifier=DY778LiveRoomIdentifier(room);
    if (![identifier isEqual:self.roomID]) { [self stop]; self.roomID=identifier; self.start=0; self.attempts=0; self.lastRequest=0; }
    if (!identifier.length) return;
    double start=DY778LiveRoomStart(room,identifier,0); if (start) self.start=start;
    NSString *text=DY778LiveElapsedDigits(self.start);
    if (!self.timer && (text.length || self.attempts<3 || self.request)) {
        __weak typeof(self) weakSelf=self;
        self.timer=[NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) { if (weakSelf) [weakSelf refresh]; else [timer invalidate]; }]; self.timer.tolerance=.1;
        [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes];
    }
    BOOL collected=DY778LiveClockIsCollected();
    if (collected) {
        if (self.capsule) [self removeCapsule];
        DY778LiveEntriesUpdateClock(self.owner,identifier,text);
    }
    if (!text.length) {
        self.capsule.hidden=YES; [self fetchStart];
        if (self.attempts>=3 && !self.request) { [self.timer invalidate]; self.timer=nil; }
        return;
    }
    if (collected) return;
    if (!self.capsule) {
        self.capsule=[[DY778LiveClockBadge alloc] initWithFrame:CGRectZero]; self.capsule.userInteractionEnabled=YES;
        UIPanGestureRecognizer *pan=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)]; self.pan=pan;
        pan.maximumNumberOfTouches=1; pan.delegate=self; [self.capsule addGestureRecognizer:pan]; [root addSubview:self.capsule];
        self.hold=[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(togglePin:)];
        self.hold.minimumPressDuration=.38; self.hold.allowableMovement=10; self.hold.delegate=self;
        self.hold.cancelsTouchesInView=YES; self.hold.delaysTouchesBegan=NO; self.hold.delaysTouchesEnded=NO;
        [root addGestureRecognizer:self.hold];
        for (UIView *parent=root; parent; parent=parent.superview)
            for (UIGestureRecognizer *gesture in parent.gestureRecognizers)
                if ([gesture isKindOfClass:UIPanGestureRecognizer.class] && ((UIPanGestureRecognizer *)gesture).minimumNumberOfTouches==1)
                    [gesture requireGestureRecognizerToFail:pan];
        [self updateInteraction];
    }
    [self.capsule applyStyle:DY778CurrentLiveClockStyle() digits:text]; [self place];
}
@end
static DY778LiveClockState *DY778ClockState(UIViewController *owner, BOOL create) {
    DY778LiveClockState *state=objc_getAssociatedObject(owner,&DY778LiveClockStateKey);
    if (!state && create) { state=[DY778LiveClockState new]; state.owner=owner; objc_setAssociatedObject(owner,&DY778LiveClockStateKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC); [DY778LiveClockOwners addObject:owner]; }
    return state;
}
void DY778LiveClockActivateIfNeeded(UIViewController *host, NSString *roomID) {

    if (DY778LiveClockOwners && !DY778ClockState(host,NO) &&
        DY778LiveToolsOwnerIsCurrent(host,roomID) && [DY778LiveRoomIdentifier(DY778ClockRoom(host,0)) isEqual:roomID]) {
        DY778LiveClockState *state=DY778ClockState(host,YES); state.active=YES; [state refresh];
    }
}
NSString *DY778LiveClockDigits(UIViewController *host, NSString *roomID) {
    DY778LiveClockState *state=DY778ClockState(host,NO);
    if (!state.active || !state.timer || !roomID.length || ![state.roomID isEqual:roomID]) return nil;
    return DY778LiveElapsedDigits(state.start);
}
static void DY778ClockHook(NSString *method, const char *arguments, NSInteger transition) {
    Class cls=NSClassFromString(@"IESLiveAudienceViewController"); SEL selector=NSSelectorFromString(method); Method m=class_getInstanceMethod(cls,selector);
    if (!m || [DY778LiveClockHooks containsObject:method]) return;
    NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(m)];
    if (sig.methodReturnType[0]!='v' || sig.numberOfArguments!=strlen(arguments)+2) return;
    for (NSUInteger i=0;arguments[i];i++) if ([sig getArgumentTypeAtIndex:i+2][0]!=arguments[i]) return;
    __block IMP original=NULL;
    void (^perform)(UIViewController *,id,BOOL,unsigned long long)=^(UIViewController *owner,id object,BOOL flag,unsigned long long type) {
        DY778LiveClockState *state=DY778ClockState(owner,transition>0);
        if (transition<0) { state.active=NO; [state stop]; }
        if (!strcmp(arguments,"B")) ((void (*)(id,SEL,BOOL))original)(owner,selector,flag);
        else if (!strcmp(arguments,"@Q")) ((void (*)(id,SEL,id,unsigned long long))original)(owner,selector,object,type);
        else if (!strcmp(arguments,"@")) ((void (*)(id,SEL,id))original)(owner,selector,object);
        else ((void (*)(id,SEL))original)(owner,selector);
        if (transition>=0 && state && NSThread.isMainThread) {
            if (transition>0) state.active=YES;
            CFTimeInterval now=CACurrentMediaTime();
            CGSize size=owner.viewIfLoaded.bounds.size;
            if (!transition && CGSizeEqualToSize(state.layoutSize,size) && now-state.lastLayoutRefresh<.25) return;
            state.layoutSize=size; state.lastLayoutRefresh=now;
            [state refresh];
        }
    };
    IMP replacement;
    if (!strcmp(arguments,"B")) replacement=imp_implementationWithBlock(^(UIViewController *owner,BOOL flag){perform(owner,nil,flag,0);});
    else if (!strcmp(arguments,"@Q")) replacement=imp_implementationWithBlock(^(UIViewController *owner,id object,unsigned long long type){perform(owner,object,NO,type);});
    else if (!strcmp(arguments,"@")) replacement=imp_implementationWithBlock(^(UIViewController *owner,id object){perform(owner,object,NO,0);});
    else replacement=imp_implementationWithBlock(^(UIViewController *owner){perform(owner,nil,NO,0);});
    if (DY778Hook(cls,selector,replacement,&original)) [DY778LiveClockHooks addObject:method]; else imp_removeBlock(replacement);
}
void DY778ResetLiveClockPosition(void) {
    for (NSString *orientation in @[@"portrait",@"landscape"]) for (NSString *axis in @[@"x",@"y",@"pinned"]) [DY778Preferences() removeObjectForKey:[NSString stringWithFormat:@"liveInfo.%@.%@",orientation,axis]];
    for (id owner in DY778LiveClockOwners.allObjects) [DY778ClockState(owner,NO) refresh];
}
void DY778InstallLiveInfoHooks(void) {
    DY778InstallPreviewHooks();
    static dispatch_once_t once; dispatch_once(&once,^{
        DY778LiveClockOwners=[NSHashTable weakObjectsHashTable]; DY778LiveClockHooks=[NSMutableSet set];
        for (NSString *name in @[DY778PreferencesChangedNotification,UIApplicationDidBecomeActiveNotification,UIApplicationWillResignActiveNotification])
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                for (id owner in DY778LiveClockOwners.allObjects) { DY778LiveClockState *state=DY778ClockState(owner,NO); if ([note.name isEqual:UIApplicationWillResignActiveNotification]) [state stop]; else [state refresh]; }
            }];
        DY778LiveEntriesClockReady();
    });
    DY778ClockHook(@"viewDidAppear:","B",1); DY778ClockHook(@"viewDidLayoutSubviews","",0);
    DY778ClockHook(@"roomDidBecomeActive:","@",1); DY778ClockHook(@"roomWillEnterForeground:","@",1);
    DY778ClockHook(@"roomDidEnterBackground:","@",-1);
    DY778ClockHook(@"didEnterRoom:","@",1); DY778ClockHook(@"viewWillDisappear:","B",-1);
    DY778ClockHook(@"roomWillResignActive:","@",-1); DY778ClockHook(@"onStartLeaveRoomAnimation","",-1); DY778ClockHook(@"didCloseRoom:closeType:","@Q",-1);
}
