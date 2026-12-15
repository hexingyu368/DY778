// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LivePKBar.h"
#import "DY778LivePKGeometry.h"
#import "DY778Core.h"
#import "DY778LiveAnalysisTransport.h"
#import "DY778LiveAnalysisModel.h"
#import "DY778LiveAnalysisScores.h"
#import "DY778LiveRoomContext.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

@interface DY778PKNodes : NSObject
@property(nonatomic,weak) UIView *bar, *mine, *other, *left, *right;
@end
@implementation DY778PKNodes
@end

static BOOL PKVisible(UIView *view, UIView *host) {
    if (!host.window || !view || ![view isDescendantOfView:host]) return NO;
    for (UIView *v=view;v && v!=host;v=v.superview) if (v.hidden || v.alpha<.02) return NO;
    CGRect rect=[view convertRect:view.bounds toView:host];
    return CGRectIntersectsRect(host.bounds,rect) && CGRectIntersectsRect(host.window.bounds,[view convertRect:view.bounds toView:host.window]);
}
static BOOL PKSideLabel(NSString *text,BOOL right) {
    if (!text.length) return NO;
    if ([text hasPrefix:right ? @"对方PK值" : @"己方PK值"]) return YES;
    if (text.length>96) return NO;
    NSString *compact=[[[text componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""] uppercaseString];
    for (NSString *prefix in right ? @[@"对方PK值",@"对方队伍PK值",@"对方战队PK值",@"对方PK总值"] :
                                     @[@"己方PK值",@"己方队伍PK值",@"己方战队PK值",@"己方PK总值",@"我方PK值"]) {
        if ([compact hasPrefix:prefix]) return YES;
    }
    return NO;
}
static BOOL PKMatches(UIView *label,BOOL right,UIView *bar) {
    return label && !label.hidden && [label isDescendantOfView:bar] && PKSideLabel(label.accessibilityLabel,right);
}

static NSMapTable<UIViewController *,DY778LivePKBar *> *PKSessions;
static id PKRoomModelWalk(id object,NSString *room,NSUInteger depth,NSHashTable *seen,NSUInteger *budget) {
    if (!object || depth>5 || !*budget || [seen containsObject:object]) return nil;
    (*budget)--; [seen addObject:object];

    BOOL hasFlags=[object respondsToSelector:@selector(isPKOnGoing)] || [object respondsToSelector:@selector(isMultiPKOnGoing)] ||
        ([object isKindOfClass:NSDictionary.class] && (object[@"isPKOnGoing"] || object[@"isMultiPKOnGoing"]));
    BOOL candidate=hasFlags || [NSStringFromClass(object_getClass(object)) containsString:@"HTSLiveRoom"];
    if (candidate && [DY778LiveContextRoomID(object) isEqual:room]) return object;
    for (NSString *key in @[@"roomModel",@"roomGuarder",@"room",@"currentRoom",@"roomConfig",@"rawRoom",@"rawHTSLiveRoomModel",@"liveRoom",@"liveRoomModel",@"roomInfo",@"roomInfoModel",@"roomData",@"liveData",@"viewModel",@"pageModel",@"roomAisle",@"originRoom"]) {
        id child=DY778LiveRoomValue(object,key);
        id found=child && child!=object ? PKRoomModelWalk(child,room,depth+1,seen,budget) : nil;
        if (found) return found;
    }
    return nil;
}
static id PKRoomModel(UIViewController *host,NSString *room) {
    NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    NSUInteger budget=96;
    for (UIViewController *controller=host;controller && budget && ![seen containsObject:controller];controller=controller.parentViewController) {
        id found=PKRoomModelWalk(controller,room,0,seen,&budget);
        if (found) return found;
    }
    return nil;
}
static NSNumber *PKBoolSignal(id value) {
    if ([value isKindOfClass:NSNumber.class] && ([value isEqual:@0] || [value isEqual:@1])) return @([value boolValue]);
    if ([value isKindOfClass:NSString.class] && ([@[@"0",@"1",@"true",@"false"] containsObject:[value lowercaseString]]))
        return @([@[@"1",@"true"] containsObject:[value lowercaseString]]);
    return nil;
}
static NSDictionary *PKNativeSignals(UIViewController *host,NSString *room) {
    id model=PKRoomModel(host,room);
    NSNumber *pk=PKBoolSignal(DY778LiveRoomValue(model,@"isPKOnGoing"));
    NSNumber *multi=PKBoolSignal(DY778LiveRoomValue(model,@"isMultiPKOnGoing"));
    NSNumber *link=PKBoolSignal(DY778LiveRoomValue(model,@"withLinkmic"));
    NSNumber *linkType=PKBoolSignal(DY778LiveRoomValue(model,@"liveTypeLinkmic"));
    id rawCount=DY778LiveRoomValue(model,@"linkerMap_Count");
    NSUInteger count=[rawCount respondsToSelector:@selector(unsignedIntegerValue)] ? [rawCount unsignedIntegerValue] : 0;
    NSString *state=multi.boolValue ? @"multi_pk" : pk.boolValue ? @"pk" :
        (pk && multi && !pk.boolValue && !multi.boolValue) ? @"inactive" : @"unknown";
    return @{@"roomModelFound":@(model!=nil),@"nativePKState":state,@"nativePK":pk ?: NSNull.null,
        @"nativeMultiPK":multi ?: NSNull.null,@"nativeLinkmic":@(link.boolValue || linkType.boolValue || count>0),@"linkerCount":@(MIN(count,64))};
}
static double PKBoundary(CGRect bounds, CGRect l, CGRect r) {
    CGFloat y=CGRectGetMidY(bounds), h=CGRectGetHeight(bounds), x=CGRectGetMinX(bounds);
    if (fabs(CGRectGetMidY(l)-y)>2 || fabs(CGRectGetMidY(r)-y)>2 ||
        fabs(CGRectGetHeight(l)-h)>2 || fabs(CGRectGetHeight(r)-h)>2) return NAN;
    return DY778PKSeam(CGRectGetWidth(bounds),CGRectGetMinX(l)-x,CGRectGetMaxX(l)-x,CGRectGetMinX(r)-x,CGRectGetMaxX(r)-x)+x;
}

static BOOL PKTrack(DY778PKNodes *nodes, UIView *track, Class lynx, unsigned depth) {
    if (depth>5 || track.subviews.count>32) return NO;
    UIView *bar=nodes.bar, *left=nil, *right=nil;
    CGRect bounds=bar.bounds, frame=[track convertRect:track.bounds toView:bar];
    if (fabs(frame.size.width-bounds.size.width)>2 || fabs(frame.size.height-bounds.size.height)>2) return NO;
    for (UIView *v in track.subviews) {
        if (![v isKindOfClass:lynx] || v.hidden || v.alpha<.02 || CGRectIsEmpty(v.bounds) ||
            [nodes.mine isDescendantOfView:v] || [nodes.other isDescendantOfView:v]) continue;
        CGRect part=[v convertRect:v.bounds toView:bar];
        if (fabs(part.size.height-bounds.size.height)>2 || fabs(CGRectGetMidY(part)-CGRectGetMidY(bounds))>2) continue;
        BOOL start=fabs(CGRectGetMinX(part)-CGRectGetMinX(bounds))<=2;
        BOOL end=fabs(CGRectGetMaxX(part)-CGRectGetMaxX(bounds))<=2;
        if (start==end) continue;
        if ((start && left) || (end && right)) return NO;
        if (start) left=v; else right=v;
    }
    if (left && right && isfinite(PKBoundary(bounds,[left convertRect:left.bounds toView:bar],[right convertRect:right.bounds toView:bar]))) {
        nodes.left=left; nodes.right=right; return YES;
    }
    for (UIView *v in track.subviews) {
        if ([v isKindOfClass:lynx] && v!=nodes.mine && v!=nodes.other && !v.hidden && v.alpha>=.02 && PKTrack(nodes,v,lynx,depth+1)) return YES;
    }
    return NO;
}
static DY778PKNodes *PKPair(UIView *mine,UIView *other,UIView *card,Class lynx) {
    UIView *bar=mine.superview;
    while (bar && bar!=card && ![other isDescendantOfView:bar]) bar=bar.superview;
    if (!bar || bar==card || bar==other || ![bar isKindOfClass:lynx] || bar.bounds.size.height<10 ||
        bar.bounds.size.height>44 || bar.bounds.size.width<bar.bounds.size.height*5) return nil;
    CGRect l=[mine convertRect:mine.bounds toView:bar], r=[other convertRect:other.bounds toView:bar];
    if (CGRectGetMinX(l)>=CGRectGetMidX(bar.bounds) || CGRectGetMaxX(r)<=CGRectGetMidX(bar.bounds)) return nil;
    DY778PKNodes *nodes=[DY778PKNodes new]; nodes.mine=mine; nodes.other=other; nodes.bar=bar;
    return PKTrack(nodes,bar,lynx,0) ? nodes : nil;
}
static DY778PKNodes *PKFindInCard(UIView *v,UIView *host,Class lynx,NSUInteger *budget,NSMutableDictionary *trace) {
    NSMutableArray<UIView *> *parts=[NSMutableArray arrayWithObject:v], *a=[NSMutableArray new], *b=[NSMutableArray new];
    NSUInteger limit=400;
    while (parts.count && *budget && limit) {
        UIView *part=parts.lastObject; [parts removeLastObject]; (*budget)--; limit--;
        if (part.hidden || part.alpha<.02) continue;
        if ([part isKindOfClass:lynx]) {
            NSString *label=part.accessibilityLabel;
            if (PKSideLabel(label,NO) && a.count<4) { [a addObject:part]; trace[@"mineLabelFound"]=@YES; }
            else if (PKSideLabel(label,YES) && b.count<4) { [b addObject:part]; trace[@"otherLabelFound"]=@YES; }
        }
        [parts addObjectsFromArray:part.subviews];
    }
    if (a.count && b.count) trace[@"labelPairFound"]=@YES;
    for (UIView *mine in a) for (UIView *other in b) {
        DY778PKNodes *nodes=PKPair(mine,other,v.superview,lynx);
        if (nodes && PKVisible(nodes.bar,host)) { trace[@"colourTrackFound"]=@YES; return nodes; }
    }

    if (a.count+b.count==1 && ([(a.firstObject ?: b.firstObject).accessibilityLabel containsString:@"落后"] ||
                               [(a.firstObject ?: b.firstObject).accessibilityLabel containsString:@"领先"])) {
        UIView *label=a.firstObject ?: b.firstObject;
        DY778PKNodes *best=nil;
        for (UIView *bar=label.superview; bar && bar!=v.superview; bar=bar.superview) {
            if (best && (fabs(bar.bounds.size.width-best.bar.bounds.size.width)>2 || fabs(bar.bounds.size.height-best.bar.bounds.size.height)>2)) break;
            if (![bar isKindOfClass:lynx] || bar.bounds.size.height<10 || bar.bounds.size.height>44 ||
                bar.bounds.size.width<MAX(160,bar.bounds.size.height*5)) continue;
            CGRect f=[label convertRect:label.bounds toView:bar];
            CGFloat inset=a.count ? CGRectGetMinX(f)-CGRectGetMinX(bar.bounds) : CGRectGetMaxX(bar.bounds)-CGRectGetMaxX(f);
            if (inset < -2 || inset>bar.bounds.size.width*.15 || !PKVisible(bar,host)) continue;
            DY778PKNodes *nodes=[DY778PKNodes new]; nodes.mine=a.firstObject; nodes.other=b.firstObject; nodes.bar=bar;
            if (PKTrack(nodes,bar,lynx,0)) { best=nodes; trace[@"colourTrackFound"]=@YES; }
        }
        return best;
    }
    return nil;
}
static DY778PKNodes *PKFind(UIView *host,NSMutableDictionary *trace) {
    if (!host.window) return nil;
    Class card=NSClassFromString(@"AnnieLiveBizAnnieXCardView"), root=NSClassFromString(@"LynxView"), lynx=NSClassFromString(@"UILynxView");
    if (!lynx) return nil;
    NSMutableArray<UIView *> *stack=[NSMutableArray arrayWithObject:host];
    NSUInteger budget=2600;
    while (stack.count && budget) {
        UIView *v=stack.lastObject; [stack removeLastObject]; budget--;
        if (v.hidden || v.alpha<.02) continue;
        if (![v isKindOfClass:root] && ![v isKindOfClass:card] && ![v isKindOfClass:lynx]) {
            [stack addObjectsFromArray:v.subviews]; continue;
        }
        if (!PKVisible(v,host)) continue;
        trace[@"lynxRootsVisited"]=@([trace[@"lynxRootsVisited"] unsignedIntegerValue]+1);
        DY778PKNodes *nodes=PKFindInCard(v,host,lynx,&budget,trace);
        if (nodes) return nodes;
    }
    return nil;
}

static BOOL PKLayerInBar(CALayer *layer,CALayer *bar) {
    for (CALayer *p=layer;p;p=p.superlayer) if (p==bar) return YES;
    return NO;
}
static double PKSeamNow(DY778PKNodes *nodes) {
    UIView *bar=nodes.bar, *l=nodes.left, *r=nodes.right;
    if (!l || !r || l.hidden || r.hidden || l.alpha<.02 || r.alpha<.02 || l.superview!=r.superview ||
        ![l isDescendantOfView:bar]) return NAN;
    CALayer *bp=bar.layer.presentationLayer, *lp=l.layer.presentationLayer, *rp=r.layer.presentationLayer;
    if (bp && PKLayerInBar(lp,bp) && PKLayerInBar(rp,bp))
        return PKBoundary(bp.bounds,[lp convertRect:lp.bounds toLayer:bp],[rp convertRect:rp.bounds toLayer:bp]);
    return PKBoundary(bar.bounds,[l convertRect:l.bounds toView:bar],[r convertRect:r.bounds toView:bar]);
}

static UIView *PKLeaf(UIView *label,UIView *bar,BOOL right,UIView *replaced) {
    if (!label) return nil;
    Class text=NSClassFromString(@"LynxTextView");
    NSMutableArray *stack=[NSMutableArray arrayWithObject:label];
    UIView *best=nil; CGFloat distance=CGFLOAT_MAX;
    for (NSUInteger i=0;stack.count && i<24;i++) {
        UIView *v=stack.lastObject; [stack removeLastObject];
        if ((v.hidden && v!=replaced) || v.alpha<.02) continue;
        if (![v isKindOfClass:text]) { [stack addObjectsFromArray:v.subviews]; continue; }
        CGRect f=[v convertRect:v.bounds toView:bar];
        CGFloat d=right ? CGRectGetMaxX(bar.bounds)-CGRectGetMaxX(f) : CGRectGetMinX(f)-CGRectGetMinX(bar.bounds);
        if (d>=-2 && d<=bar.bounds.size.width*.15 && fabs(CGRectGetMidY(f)-CGRectGetMidY(bar.bounds))<=4 &&
            (d<distance || (d==distance && v==replaced))) { best=v; distance=d; }
    }
    return best;
}
@interface DY778PKNumber : UILabel
@property(nonatomic,weak) UIView *replaced;
@property(nonatomic) CGFloat measured;
- (void)restore;
- (void)display:(NSString *)digits;
- (CGFloat)place:(UIView *)label bar:(UIView *)bar right:(BOOL)right;
@end
@implementation DY778PKNumber
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        self.userInteractionEnabled=NO; self.isAccessibilityElement=NO; self.adjustsFontSizeToFitWidth=YES;
        self.minimumScaleFactor=.74; self.textAlignment=NSTextAlignmentCenter;
    }
    return self;
}
- (void)restore {
    self.replaced.hidden=NO; self.replaced=nil;
}
- (void)display:(NSString *)digits {
    if (self.measured>0 && [self.text isEqual:digits]) return;
    self.text=digits; self.measured=ceil([self sizeThatFits:CGSizeMake(CGFLOAT_MAX,CGFLOAT_MAX)].width);
}
- (CGFloat)place:(UIView *)label bar:(UIView *)bar right:(BOOL)right {
    UIView *leaf=PKLeaf(label,bar,right,self.replaced);
    CGRect b=bar.bounds, f=leaf ? [leaf convertRect:leaf.bounds toView:bar] : [label convertRect:label.bounds toView:bar];

    if (self.replaced && leaf!=self.replaced) [self restore];
    self.hidden=NO;
    CGFloat w=MIN(self.measured+1,b.size.width*.44), h=MAX(b.size.height,ceil(self.font.lineHeight));
    CGFloat edge=right ? CGRectGetMaxX(f) : CGRectGetMinX(f);
    CGFloat inset=right ? CGRectGetMaxX(b)-edge : edge-CGRectGetMinX(b);
    if (!leaf || inset<0 || inset>b.size.width*.15) edge=right ? CGRectGetMaxX(b)-4 : CGRectGetMinX(b)+4;
    CGFloat y=leaf ? CGRectGetMidY(f) : CGRectGetMidY(b)-1;
    self.textAlignment=right ? NSTextAlignmentRight : NSTextAlignmentLeft;
    self.frame=CGRectMake(right ? edge-w : edge,y-h*.5,w,h);
    if (leaf && !leaf.hidden) { self.replaced=leaf; leaf.hidden=YES; }
    return right ? edge-w : edge+w;
}
@end

@interface DY778PKOverlay : UIView
@property(nonatomic,strong) DY778PKNodes *nodes;
@property(nonatomic,strong) DY778PKNumber *mine, *other, *gap;
@property(nonatomic) CGFloat leading, trailing, scale;
- (void)style;
- (void)update:(NSDictionary *)scores;
- (void)tick:(CADisplayLink *)link;
- (void)detach;
@end
@implementation DY778PKOverlay
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        self.userInteractionEnabled=NO; self.accessibilityElementsHidden=YES;
        self.mine=[DY778PKNumber new]; self.other=[DY778PKNumber new]; self.gap=[DY778PKNumber new];
        self.gap.clipsToBounds=YES;
        [self addSubview:self.mine]; [self addSubview:self.other]; [self addSubview:self.gap];
        [self style];
    }
    return self;
}
- (void)style {
    CGFloat size=DY778Number(@"livePK.scoreSize"); NSString *hex=DY778String(@"livePK.scoreColor");
    self.scale=DY778Number(@"livePK.scale");
    self.mine.font=self.other.font=[UIFont monospacedDigitSystemFontOfSize:size weight:UIFontWeightSemibold];
    self.mine.textColor=self.other.textColor=DY778ColorFromHex(hex,UIColor.whiteColor);
    self.gap.font=[UIFont monospacedDigitSystemFontOfSize:DY778Number(@"livePK.fontSize") weight:UIFontWeightSemibold];
    self.gap.textColor=DY778ColorFromHex(DY778String(@"livePK.textColor"),UIColor.whiteColor);
    self.gap.backgroundColor=[DY778ColorFromHex(DY778String(@"livePK.backgroundColor"),UIColor.blackColor) colorWithAlphaComponent:DY778Number(@"livePK.opacity")];
    self.mine.measured=self.other.measured=self.gap.measured=0;
}
- (void)tick:(CADisplayLink *)link {
    UIView *bar=self.nodes.bar;
    if (!bar.window || self.superview!=bar || bar.hidden || !CGRectEqualToRect(self.bounds,bar.bounds)) {
        self.gap.hidden=YES; return;
    }
    CGFloat x=PKSeamNow(self.nodes);
    CGFloat w=DY778PKPillWidth(x,self.leading,self.trailing,self.gap.measured,self.scale);
    if (!w) { if (!self.gap.hidden) self.gap.hidden=YES; return; }
    CGFloat h=MIN(self.bounds.size.height,MAX(ceil(self.gap.font.lineHeight),14*self.scale));
    CGRect frame=CGRectMake(x-w*.5,CGRectGetMidY(self.bounds)-h*.5,w,h);
    if (!self.gap.hidden && CGRectEqualToRect(frame,self.gap.frame)) return;
    [UIView performWithoutAnimation:^{
        self.gap.hidden=NO; self.gap.frame=frame;
        if (self.gap.layer.cornerRadius!=h*.5) self.gap.layer.cornerRadius=h*.5;
    }];
}
- (void)update:(NSDictionary *)scores {
    UIView *bar=self.nodes.bar;
    [UIView performWithoutAnimation:^{
        self.frame=bar.bounds; self.bounds=bar.bounds;
        [self.mine display:scores[@"left"]]; [self.other display:scores[@"right"]]; [self.gap display:scores[@"gap"]];
        self.leading=[self.mine place:self.nodes.mine bar:bar right:NO];
        self.trailing=[self.other place:self.nodes.other bar:bar right:YES];
        [self tick:nil];
    }];
}
- (void)detach {
    [self.mine restore]; [self.other restore]; [self removeFromSuperview];
}
@end

@interface DY778LivePKBar ()
@property(nonatomic,weak) UIViewController *host;
@property(nonatomic,copy) NSString *room, *anchor;
@property(nonatomic,strong) DY778LAPush *push;
@property(nonatomic,strong) DY778PKNodes *nodes;
@property(nonatomic,strong) DY778PKOverlay *overlay;
@property(nonatomic,strong) CADisplayLink *link;
@property(nonatomic,copy) NSDictionary *scores;
@property(nonatomic,copy) NSDictionary *search;
@property(nonatomic,copy) NSDictionary *nativeSignals;
@property(nonatomic,copy) NSString *phase;
- (NSDictionary *)diagnosticSnapshot;
@property(nonatomic,strong) NSArray *lastSeats, *lastTeams;
@property(nonatomic) CFTimeInterval nextSearch, nextConnect, nextNativeScan;
@end

BOOL DY778SeatIsSplitTrack(UIView *view, UIView *root) {
    CGRect rect=view.bounds;
    if (rect.size.height<10 || rect.size.height>44 || rect.size.width<root.bounds.size.width*.86 ||
        rect.size.width<rect.size.height*5 || !PKVisible(view,root)) return NO;
    Class lynx=NSClassFromString(@"UILynxView");
    if (![view isKindOfClass:lynx]) return NO;
    DY778PKNodes *nodes=[DY778PKNodes new]; nodes.bar=view;
    return PKTrack(nodes,view,lynx,0);
}
UIView *DY778SeatPKTrack(UIViewController *host, NSString *room) {
    DY778LivePKBar *session=[PKSessions objectForKey:host];
    UIView *root=host.viewIfLoaded;
    if ([session.room isEqual:room] && PKVisible(session.nodes.bar,root)) return session.nodes.bar;
    return PKFind(root,nil).bar;
}
NSDictionary *DY778LivePKBarDiagnosticSnapshot(NSString *room) {
    if (!NSThread.isMainThread || !room.length) return nil;
    for (DY778LivePKBar *session in PKSessions.objectEnumerator) if ([session.room isEqual:room]) return [session diagnosticSnapshot];
    return nil;
}
NSDictionary *DY778LivePKRoomHint(UIViewController *host, NSString *room, NSDictionary *row) {
    if (!NSThread.isMainThread || !host || !room.length || ![row[@"room"] isEqual:room] ||
        (row[@"live"] && ![row[@"live"] boolValue])) return nil;
    NSTimeInterval now=NSDate.date.timeIntervalSince1970;
    DY778LivePKBar *session=[PKSessions objectForKey:host];
    if (![session.room isEqual:room]) session=nil;
    DY778LAPush *push=session.push;

    if (push.pkActive && push.pkUpdated && push.pkUpdated.timeIntervalSinceNow>=-15)
        return @{@"pkActive":push.pkActive,@"pkChecked":@(push.pkUpdated.timeIntervalSince1970)};

    NSDictionary *signals=PKNativeSignals(host,room);
    NSString *state=signals[@"nativePKState"];
    if ([state isEqual:@"multi_pk"] || [state isEqual:@"pk"])
        return @{@"pkActive":@YES,@"pkChecked":@(now)};
    if ([state isEqual:@"inactive"]) {
        if ([row[@"pkActive"] boolValue] && now-[row[@"pkChecked"] doubleValue]<15) return nil;
        return @{@"pkActive":@NO,@"pkChecked":@(now)};
    }
    return nil;
}
@implementation DY778LivePKBar
- (instancetype)initWithHost:(UIViewController *)host room:(NSString *)room anchor:(NSString *)anchor {
    if ((self=[super init])) {
        self.host=host; self.room=room; self.anchor=anchor;
        NSNotificationCenter *center=NSNotificationCenter.defaultCenter;
        [center addObserver:self selector:@selector(inactive:) name:UIApplicationWillResignActiveNotification object:nil];
        [center addObserver:self selector:@selector(preferences:) name:DY778PreferencesChangedNotification object:nil];
    }
    return self;
}
- (void)inactive:(NSNotification *)note { [self stop]; }
- (void)updateAnchor:(NSString *)anchor {
    NSString *next=DY778LAIdentifier(anchor) ?: @"";
    if ([self.anchor isEqual:next]) return;
    self.anchor=next; [self clearDisplay]; [self render];
}
- (void)preferences:(NSNotification *)note {
    NSString *key=note.userInfo[@"key"];
    if (key.length && ![key hasPrefix:@"livePK."]) return;
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ [self preferences:note]; }); return; }
    [self.overlay style];
    if (self.overlay) [self refresh];
}
- (void)clearDisplay {
    [self.link invalidate]; self.link=nil;
    [self.overlay detach]; self.overlay=nil; self.scores=nil; self.lastSeats=nil; self.lastTeams=nil;
}
- (NSDictionary *)diagnosticSnapshot {
    DY778LAPush *push=self.push;
    NSMutableDictionary *state=[NSMutableDictionary dictionaryWithDictionary:self.nativeSignals ?: @{@"roomModelFound":@NO,@"nativePKState":@"unknown"}];
    [state addEntriesFromDictionary:self.search ?: @{}];
    NSNumber *active=push.pkActive;
    NSString *pkState=active ? (active.boolValue ? @"active" : @"inactive") :
        (push.battle.length && push.updated && !push.battleFinished && !push.battleSettled ? @"active_by_battle_data" :
         (state[@"nativePKState"] ?: @"unknown"));
    NSArray *seats=push.seats ?: @[], *teams=push.teamScores ?: @[];

    NSDictionary *scores=self.scores ?: DY778LAPKBarScores(push.battle,self.anchor,seats,teams);
    NSString *scoreState=!push ? @"transport_not_started" : !push.receiving ? (push.connecting ? @"connecting" : @"not_receiving") :
        push.battleFinished || push.battleSettled ? @"battle_finished" : !push.updated ? @"waiting_for_exact_scores" :
        push.updated.timeIntervalSinceNow < -30 ? @"expired_scores" :
        !self.anchor.length ? @"anchor_identity_missing" : scores ? @"exact_scores_ready" : @"side_or_score_unresolved";
    state[@"phase"]=self.phase ?: @"refresh"; state[@"pkState"]=pkState;
    state[@"transportConnected"]=@(push.receiving); state[@"transportConnecting"]=@(push.connecting);
    state[@"battleKnown"]=@(push.battle.length>0); state[@"battleFinished"]=@(push.battleFinished || push.battleSettled);
    state[@"seatCount"]=@(seats.count); state[@"teamScoreCount"]=@(teams.count);
    state[@"scoreState"]=scoreState; state[@"exactScoresReady"]=@([scoreState isEqual:@"exact_scores_ready"]);
    state[@"scoreAgeSeconds"]=push.updated ? @(MAX(0,(NSInteger)-push.updated.timeIntervalSinceNow)) : @(-1);
    state[@"officialBarFound"]=@(self.nodes!=nil); state[@"overlayMounted"]=@(self.overlay.superview!=nil);
    state[@"overlayVisible"]=@(PKVisible(self.overlay,self.host.viewIfLoaded));
    state[@"gapVisible"]=@(PKVisible(self.overlay.gap,self.host.viewIfLoaded));
    if ([state[@"exactScoresReady"] boolValue]) {
        state[@"leftScore"]=scores[@"left"]; state[@"rightScore"]=scores[@"right"]; state[@"gap"]=scores[@"gap"];
    }
    state[@"diagnosticTime"]=@(NSDate.date.timeIntervalSince1970);
    return state;
}
- (void)stop {
    [self clearDisplay]; self.nodes=nil;
    self.push.changed=nil; [self.push close]; self.push=nil;
    self.nextSearch=0; self.nextConnect=0;
    self.nextNativeScan=0;
    self.nativeSignals=nil; self.search=nil; self.phase=nil;
    UIViewController *host=self.host;
    if (host && [PKSessions objectForKey:host]==self) [PKSessions removeObjectForKey:host];
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_link invalidate]; [_overlay detach]; [_push close];
}
- (BOOL)bound {
    UIView *bar=self.nodes.bar;
    if (!PKVisible(bar,self.host.viewIfLoaded)) return NO;
    if (PKMatches(self.nodes.mine,NO,bar) && PKMatches(self.nodes.other,YES,bar)) return YES;

    NSUInteger budget=96;
    DY778PKNodes *next=PKFindInCard(bar,self.host.viewIfLoaded,NSClassFromString(@"UILynxView"),&budget,nil);
    if (next.bar!=bar) return NO;
    self.nodes=next; self.overlay.nodes=next; return YES;
}
- (void)render {
    DY778LAPush *push=self.push;
    if (!push) { self.phase=@"transport_not_started"; return; }
    BOOL live=push.receiving && !push.battleFinished && !push.battleSettled && push.updated && push.updated.timeIntervalSinceNow>=-30;
    if (live && push.pkActive && !push.pkActive.boolValue && push.pkUpdated && [push.pkUpdated compare:push.updated]!=NSOrderedAscending) live=NO;
    if (!live) { if (self.overlay) [self clearDisplay]; self.phase=@"waiting_for_live_score"; return; }
    if (!self.nodes) { self.phase=@"official_bar_not_found"; return; }
    NSArray *seats=push.seats, *teams=push.teamScores;

    BOOL same=self.scores && self.lastSeats==seats && self.lastTeams==teams && [push.battle isEqual:[self.scores[@"binding"] firstObject]];
    NSDictionary *scores=same ? self.scores : DY778LAPKBarScores(push.battle,self.anchor,seats,teams);
    if (!scores) { if (self.overlay) [self clearDisplay]; self.phase=@"score_side_unresolved"; return; }
    if (self.overlay && (![scores[@"binding"] isEqual:self.scores[@"binding"]] || self.overlay.superview!=self.nodes.bar)) {
        [self clearDisplay];

        self.nodes.left=nil; self.nodes.right=nil;
        if (!PKTrack(self.nodes,self.nodes.bar,NSClassFromString(@"UILynxView"),0)) { [self clearDisplay]; self.phase=@"colour_track_lost"; return; }
    }
    self.scores=scores; self.lastSeats=seats; self.lastTeams=teams;
    if (!self.overlay) {
        DY778PKOverlay *overlay=[[DY778PKOverlay alloc] initWithFrame:self.nodes.bar.bounds]; overlay.nodes=self.nodes;
        [self.nodes.bar addSubview:overlay]; self.overlay=overlay;
        self.link=[CADisplayLink displayLinkWithTarget:overlay selector:@selector(tick:)];
        [self.link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
    [self.overlay update:scores];
    self.phase=@"overlay_updated";
}
- (void)refresh {
    UIViewController *host=self.host;
    if (!self.room.length || !host) { [self stop]; return; }
    if (!PKSessions) PKSessions=[NSMapTable weakToWeakObjectsMapTable];
    if ([PKSessions objectForKey:host]!=self) [PKSessions setObject:self forKey:host];
    CFTimeInterval now=CACurrentMediaTime();

    if (now>=self.nextNativeScan) { self.nextNativeScan=now+5; self.nativeSignals=PKNativeSignals(self.host,self.room); }
    if (self.nodes && ![self bound]) { [self clearDisplay]; self.nodes=nil; }
    if (!self.nodes) {
        if (now>=self.nextSearch) {
            self.nextSearch=now+1;
            NSMutableDictionary *search=[@{@"mineLabelFound":@NO,@"otherLabelFound":@NO,@"labelPairFound":@NO,
                @"colourTrackFound":@NO,@"lynxRootsVisited":@0} mutableCopy];
            self.nodes=PKFind(self.host.viewIfLoaded,search); self.search=search;
        }
    } else if (!isfinite(PKSeamNow(self.nodes))) {
        self.nodes.left=nil; self.nodes.right=nil;
        PKTrack(self.nodes,self.nodes.bar,NSClassFromString(@"UILynxView"),0);
    }
    NSString *nativeState=self.nativeSignals[@"nativePKState"];
    BOOL nativeActive=[nativeState isEqual:@"pk"] || [nativeState isEqual:@"multi_pk"];
    if (!self.nodes && [nativeState isEqual:@"inactive"] && self.push) {
        self.push.changed=nil; [self.push close]; self.push=nil; self.nextConnect=0;
        [self clearDisplay]; self.phase=@"native_room_reports_not_pk"; return;
    }

    if (!self.nodes && !nativeActive && !self.push) { self.phase=@"no_native_pk_or_score_bar"; return; }
    if (!self.push) {
        self.push=[DY778LAPush new]; __weak typeof(self) weak=self;
        self.push.changed=^{
            DY778LivePKBar *bar=weak;
            if (bar.nodes && ![bar bound]) { [bar clearDisplay]; bar.nodes=nil; }
            [bar render];
        };
    }
    if (!self.push.receiving && !self.push.connecting && now>=self.nextConnect) {
        self.nextConnect=now+12; [self.push connectRoom:self.room];
    }
    [self render];
}
@end
