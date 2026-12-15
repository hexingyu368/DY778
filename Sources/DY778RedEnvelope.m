// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveTaskTiming.h"
#import "DY778RedEnvelope.h"
#import "DY778RedEnvelopePolicy.h"
#import "DY778Core.h"
#import "DY778LiveFloatingButton.h"
#import "DY778RedEnvelopeModel.h"
#import "DY778RedEnvelopeUIModel.h"
#import "DY778RedEnvelopeQuiet.h"
#import "DY778RedEnvelopeWeb.h"
#import "DY778LiveOverlays.h"
#import <UIKit/UIGestureRecognizerSubclass.h>
#import "DY778LiveTools.h"
#import "DY778LiveIdentity.h"
#import "DY778LiveRoomContext.h"
#import <QuartzCore/QuartzCore.h>
#import <stdatomic.h>

static atomic_bool DY778REStopped;
static __weak id DY778REOpeningFragment;
static char DY778REListKey, DY778REFetchKey, DY778REStoreSessionKey;
static __thread void *DY778REFetchStore, *DY778REBackendManager;
static char DY778REManagerSessionKey, DY778REManagerListKey;
typedef void (^DY778REBackendFinish)(BOOL success, id response, id bizResponse, long long now, double nativeTimeInterval);
static void DY778REDispose(id disposable) {
    SEL sel=NSSelectorFromString(@"dispose");
    if (disposable && [disposable respondsToSelector:sel]) ((void (*)(id,SEL))objc_msgSend)(disposable,sel);
}
static char DY778REAccountKey, DY778RERetiredKey, DY778RETicketKey, DY778REMountKey, DY778RERoomKey, DY778REHostInactiveKey;
static void DY778REMain(dispatch_block_t block) {
    if (NSThread.isMainThread) block(); else dispatch_async(dispatch_get_main_queue(), block);
}
static const char *DY778REType(const char *s) {
    while (s && *s && strchr("rnNoORV",*s)) s++;
    return s ?: "";
}
static BOOL DY778RESignature(Class cls, SEL sel, const char *result, const char *args) {
    Method m = cls ? class_getInstanceMethod(cls,sel) : NULL;
    if (!m || method_getNumberOfArguments(m) != strlen(args)+2) return NO;
    char b[64] = {0}; method_getReturnType(m,b,sizeof(b));
    char actual = *DY778REType(b);
    if (!actual || !strchr(result,actual)) return NO;
    for (unsigned i=0; i<strlen(args); i++) {
        method_getArgumentType(m,i+2,b,sizeof(b)); actual=*DY778REType(b);
        if (args[i]=='B' ? !(actual=='B'||actual=='c') :
            args[i]=='q' ? !(actual=='q'||actual=='Q') : actual!=args[i]) return NO;
    }
    return YES;
}
static BOOL DY778RECan(id obj, NSString *name, const char *result, const char *args) {
    if (!obj) return NO;
    @try {
        NSMethodSignature *sig=[obj methodSignatureForSelector:NSSelectorFromString(name)];
        if (!sig || sig.numberOfArguments!=strlen(args)+2 || !strchr(result,*DY778REType(sig.methodReturnType))) return NO;
        for (NSUInteger i=0;i<strlen(args);i++) {
            char actual=*DY778REType([sig getArgumentTypeAtIndex:i+2]);
            if (args[i]=='B' ? actual!='B' && actual!='c' : args[i]=='q' ? actual!='q' && actual!='Q' : actual!=args[i]) return NO;
        }
        return YES;
    } @catch (__unused NSException *e) { return NO; }
}
static NSString *DY778REString(id obj) {
    if ([obj isKindOfClass:NSString.class]) return obj;
    if ([obj isKindOfClass:NSNumber.class]) return [obj stringValue];
    return @"";
}
static NSString *DY778REID(id obj) {
    NSString *s=DY778REString(obj);
    return DY778REValidID(s.UTF8String) ? s : nil;
}
static NSString *DY778REText(id obj) {
    if ([obj isKindOfClass:NSAttributedString.class]) obj=[obj string];
    return [[DY778REString(obj) componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
}
static BOOL DY778REBoolValue(id obj, NSString *key, BOOL *known) {
    NSNumber *value=DY778REModelFlag(obj,key);
    if (known) *known=value!=nil;
    return value.boolValue;
}
static BOOL DY778REAutomatic(void) { return DY778Bool(@"redEnvelope.enabled"); }
static void DY778REHaptic(void) {
    if (DY778Bool(@"redEnvelope.haptics")) [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
}
static BOOL DY778REAnonymous(void) {

    if (DY778LiveToolsStealthActive()) return YES;
    Class cls=NSClassFromString(@"AWEUserService");
    if (!DY778RECan(cls,@"sharedService","@","")) return YES;
    @try {
        id svc=((id(*)(id,SEL))objc_msgSend)(cls,NSSelectorFromString(@"sharedService"));
        BOOL known=NO, loggedIn=DY778REBoolValue(svc,@"isLogin",&known);
        return !known || !loggedIn || !DY778REID(DY778CurrentAccountID());
    } @catch (__unused NSException *e) { return YES; }
}
static NSString *DY778RERoomID(id obj) {
    return DY778LiveContextRoomID(obj);
}
static NSString *DY778REFragmentRoom(id fragment) {
    id room=DY778REModelValue(fragment,@"room");
    return DY778RERoomID(room) ?: DY778RERoomID(DY778REModelValue(room,@"roomModel")) ?:
        DY778RERoomID(DY778REModelValue(DY778REModelValue(fragment,@"store"),@"roomModel"));
}
static NSString *DY778REHostRoom(id host) {
    return DY778LiveContextRoomID(host);
}
static NSString *DY778REBoxID(id model) { return DY778REModelID(model); }
static double DY778RESeconds(id model) {
    id value=DY778REModelValue(DY778REModelValue(model,@"info"),@"remainTime");
    double seconds=[value isKindOfClass:NSNumber.class] ? [value doubleValue] : NAN;
    return isfinite(seconds) && seconds>=0 && seconds<=86400 ? seconds : NAN;
}
static NSString *DY778REReasonText(DY778REReason reason) {
    switch (reason) {
        case DY778REReasonNone: return @"免费且无需条件";
        case DY778REReasonProof: return @"等待确认红包领取条件";
        case DY778REReasonFans: return @"粉丝团红包，已跳过";
        case DY778REReasonFollow: return @"需要关注，已跳过";
        case DY778REReasonPaid: return DY778Bool(@"redEnvelope.allowOneDiamond") ? @"未核实单次 1 钻或另有条件，已跳过" : @"未开启 1 钻参与，已跳过";
        case DY778REReasonTask: return @"需要完成任务，已跳过";
        case DY778REReasonUnknown: return @"条件无法确认，已跳过";
        case DY778REReasonNonOrdinary: return @"非普通红包，已跳过";
        case DY778REReasonExpired: return @"红包已结束";
        case DY778REReasonAnonymous: return @"游客身份，自动参与已暂停";
        case DY778REReasonIdentity: return @"身份切换或验证未完成，已暂停";
        case DY778REReasonDisabled: return @"自动参与已关闭";
        case DY778REReasonBackground: return @"进入后台，已取消";
        case DY778REReasonContext: return @"正在连接当前房间的红包信息";
        case DY778REReasonLimit: return @"记录容量已满，停止新尝试";
        case DY778REReasonPanel: return @"红包页面暂未就绪，本次未能自动参与";
        case DY778REReasonButton: return @"未能确认当前红包的领取按钮，已跳过";
        case DY778REReasonPageError: return @"官方红包暂时加载失败，本次已停止";
        case DY778REReasonStopped: return @"本房自动抢已暂停，可在助手内恢复";
        case DY778REReasonManual: return @"正在查看官方红包，当前页面继续自动处理";
    }
    return @"已暂停";
}
static BOOL DY778REVisible(UIView *view, UIView *root) {
    if (![view isKindOfClass:UIView.class] || !view.window || ![view isDescendantOfView:root] || CGRectIsEmpty(view.bounds)) return NO;
    for (UIView *v=view; v; v=v.superview) if (v.hidden || v.alpha<0.05) return NO;
    CGRect r=[view convertRect:view.bounds toView:root];
    CGRect visible=CGRectIntersection(r,root.bounds);
    if (CGRectIsNull(visible) || visible.size.width<4 || visible.size.height<4) return NO;
    for (UIView *v=view.superview; v && v!=root; v=v.superview) {
        if (v.clipsToBounds) {
            CGRect frame=[view convertRect:view.bounds toView:v]; CGRect intersection=CGRectIntersection(frame,v.bounds);
            if (CGRectIsNull(intersection) || intersection.size.width<frame.size.width*.85 || intersection.size.height<frame.size.height*.85) return NO;
        }
    }
    return YES;
}
static NSString *DY778REViewText(UIView *view) {
    if ([view isKindOfClass:UIButton.class]) return [(UIButton *)view currentTitle] ?: [(UIButton *)view currentAttributedTitle].string ?: view.accessibilityLabel;
    if ([view isKindOfClass:UILabel.class]) return [(UILabel *)view text];
    return view.accessibilityLabel;
}
static NSArray<UIViewController *> *DY778REControllers(UIWindow *window) {
    if (!window.rootViewController) return @[];
    NSMutableArray *pending=[NSMutableArray arrayWithObject:window.rootViewController], *result=[NSMutableArray new];
    NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    while (pending.count && result.count<128) {
        UIViewController *vc=pending.lastObject; [pending removeLastObject];
        if ([seen containsObject:vc]) continue; [seen addObject:vc]; [result addObject:vc];
        [pending addObjectsFromArray:vc.childViewControllers];
        if (vc.presentedViewController) [pending addObject:vc.presentedViewController];
    }
    return pending.count ? @[] : result;
}

static NSArray<UIViewController *> *DY778RESceneControllers(UIViewController *host) {
    UIWindow *hostWindow=host.viewIfLoaded.window;
    if (!hostWindow) return @[];
    NSArray *windows=hostWindow.windowScene.windows ?: @[hostWindow];
    if (windows.count>24) return @[];
    NSMutableArray *result=[NSMutableArray new];
    for (UIWindow *window in windows) {
        if (window.hidden || window.alpha<.05) continue;
        for (UIViewController *vc in DY778REControllers(window))
            if (vc.viewIfLoaded.window==window && DY778REVisible(vc.view,window) && ![result containsObject:vc]) [result addObject:vc];
    }
    return result;
}
static BOOL DY778REModernPopupVisible(UIViewController *host, UIViewController *owned) {
    Class popup=NSClassFromString(@"BDXPopupViewController"); if (!popup) return NO;
    for (UIViewController *vc in DY778RESceneControllers(host)) if (vc!=owned && [vc isKindOfClass:popup]) return YES;
    return NO;
}

static UIViewController *DY778REContainerController(id container) {
    if ([container isKindOfClass:UIViewController.class]) return container;
    for (NSString *key in @[@"viewControllerOfContainer",@"bdxBase"]) {
        id controller=DY778REModelValue(container,key);
        if ([controller isKindOfClass:UIViewController.class]) return controller;
    }
    return nil;
}
static UIView *DY778REContainerView(id container) {
    id kit=DY778REModelValue(container,@"kitView");
    if ([kit isKindOfClass:UIView.class]) return kit;
    for (NSString *key in @[@"rawView",@"view"]) {
        id view=DY778REModelValue(kit,key);
        if ([view isKindOfClass:UIView.class]) return view;
    }
    if ([container isKindOfClass:UIView.class]) return container;
    UIViewController *controller=DY778REContainerController(container);
    if (controller) return controller.viewIfLoaded;
    id view=DY778REModelValue(container,@"view");
    return [view isKindOfClass:UIView.class] ? view : nil;
}
static BOOL DY778REHostHasPanel(UIViewController *host) {

    for (UIViewController *vc=host;vc;vc=vc.parentViewController) if (vc.presentedViewController) return YES;
    return NO;
}
static BOOL DY778REHostVisible(UIViewController *host) {
    UIView *view=host.viewIfLoaded;
    if (!view.window || CGRectIsEmpty(view.bounds) || host.isBeingDismissed || host.isMovingFromParentViewController) return NO;
    for (UIView *v=view;v;v=v.superview) if (v.hidden || v.alpha<.05) return NO;
    CGRect frame=[view convertRect:view.bounds toView:view.window];
    CGRect visible=CGRectIntersection(frame,view.window.bounds);
    return !CGRectIsNull(visible) && visible.size.width>=MIN(view.bounds.size.width,view.window.bounds.size.width)*.85 &&
        visible.size.height>=MIN(view.bounds.size.height,view.window.bounds.size.height)*.65;
}

@protocol DY778RETouchInitializing <NSObject>
- (instancetype)initWithName:(NSString *)name targetTag:(long long)tag;
- (instancetype)initWithName:(NSString *)name targetTag:(long long)tag clientPoint:(CGPoint)client pagePoint:(CGPoint)page viewPoint:(CGPoint)view;
@end
@interface DY778RETarget : NSObject
@property(nonatomic,strong) UIControl *control;
@property(nonatomic,strong) id lynxUI, eventTarget;
@property(nonatomic) CGPoint pointInView;
@property(nonatomic,copy) NSArray *cardNodes;
@property(nonatomic,strong) UIView *view;
@property(nonatomic,copy) NSString *eventName;
@property(nonatomic) UIControlEvents event;
@end
@implementation DY778RETarget
@end
static NSString *DY778RELynxEvent(id ui) {
    id set=DY778REModelValue(ui,@"eventSet");
    if (![set isKindOfClass:NSDictionary.class]) return nil;
    for (NSString *name in @[@"tap",@"click"]) if (set[name]) return name;
    return nil;
}
static BOOL DY778RELynxEnabled(id ui) {
    id props=DY778REModelValue(ui,@"lynxProps");
    if (props && ![props isKindOfClass:NSDictionary.class]) return NO;
    for (NSString *key in @[@"disabled",@"aria-disabled",@"ariaDisabled"]) {
        id value=props[key];
        if (value && value!=NSNull.null && ![value isEqual:@NO] &&
            ![value isEqual:@"false"] && ![value isEqual:@"0"]) return NO;
    }
    return ![DY778REString(DY778REModelValue(ui,@"lynxAccessibilityStatus")) isEqual:@"disabled"];
}
@interface DY778REScan : NSObject
@property(nonatomic) DY778REProof proof;
@property(nonatomic) BOOL complete, failed;
@property(nonatomic) BOOL visiblePrice, rushLabel, incompatibleLabel, ticketSatisfied, explicitlyFree;
@property(nonatomic) NSUInteger labelCount, rawTargets, hitMisses;
@property(nonatomic,strong) NSMutableArray<DY778RETarget *> *targets;
@property(nonatomic,copy) NSString *conditionText;
@end
@implementation DY778REScan
@end
static void DY778REScanText(DY778REScan *scan, NSString *text) {
    if (!scan || !text.length) return;
    if (DY778REReadPageState(text)==DY778REPageError) scan.failed=YES;
    if (DY778REOnePrice(text.UTF8String)) text=@"需1钻";

    if ([text containsString:@"；"]) {
        BOOL pricesOnly=YES;
        for (NSString *part in [text componentsSeparatedByString:@"；"]) if (!DY778REOnePrice(part.UTF8String)) { pricesOnly=NO; break; }
        if (pricesOnly) text=@"需1钻";
    }
    const char *utf8=text.UTF8String;
    BOOL condition=DY778RELooksLikeCondition(utf8);
    scan.proof=DY778REMergeProof(scan.proof,DY778REReadText(utf8,condition));
    if (condition && ![scan.conditionText containsString:text] && scan.conditionText.length+text.length<512)
        scan.conditionText=scan.conditionText.length ? [scan.conditionText stringByAppendingFormat:@"；%@",text] : text;
}
static void DY778REVisibleLabel(DY778REScan *scan, NSString *text) {
    if ([@[@"人气票已送出",@"已送出人气票",@"已送出1个人气票",@"已送出1张人气票",@"已送出一张人气票",@"已送1张人气票",@"人气票已达成",@"人气票任务已完成"] containsObject:text]) {
        scan.ticketSatisfied=YES; return;
    }
    if ([@[@"免费领取",@"免费无条件领取"] containsObject:text]) scan.explicitlyFree=YES;
    DY778REScanText(scan,text);
    BOOL combined=DY778RERushPrice(text.UTF8String);
    if (DY778REOnePrice(text.UTF8String)) scan.visiblePrice=YES;
    if (combined || [text isEqual:@"抢"] || [text isEqual:@"抢红包"] || [text isEqual:@"立即抢"]) scan.rushLabel=YES;
    else if (DY778REClaimLabel(text.UTF8String) || [text containsString:@"免费"]) scan.incompatibleLabel=YES;
}
static BOOL DY778RETicketFree(DY778REScan *scan) {
    return scan.complete && !scan.failed && scan.ticketSatisfied && scan.explicitlyFree &&
        scan.targets.count==1 && !scan.rushLabel && !scan.visiblePrice && !scan.proof.veto && !scan.proof.oneDiamond;
}
static DY778REProof DY778RELiveProof(DY778REScan *scan) {
    if (DY778RETicketFree(scan)) return (DY778REProof){.freeExplicit=true,.unconditionalExplicit=true,.ticketFree=true};
    BOOL unique=scan.complete && !scan.failed && scan.targets.count==1 && !scan.incompatibleLabel;
    return DY778REAuthorizePrice(scan.proof,DY778Bool(@"redEnvelope.allowOneDiamond"),scan.visiblePrice,unique && scan.rushLabel);
}
static DY778REProof DY778RECurrentProof(DY778REProof model, DY778REScan *scan) {
    BOOL allow=DY778Bool(@"redEnvelope.allowOneDiamond");
    DY778REProof visible=DY778RELiveProof(scan);

    if (allow && visible.oneDiamond && !visible.priceConfirmed && !scan.incompatibleLabel)
        visible=DY778REInspectPrice(visible,YES);
    return DY778REResolvePanelProof(DY778REInspectPrice(model,allow),visible);
}
static void DY778REFinalizeScan(DY778REScan *scan) {
    if (scan.complete && !scan.failed && scan.targets.count==1 && !scan.conditionText.length && !scan.proof.veto && !scan.proof.requiresPrice) {
        DY778REProof proof=scan.proof; proof.freeExplicit=true; proof.unconditionalExplicit=true; scan.proof=proof;
    }
}
static NSArray *DY778RELynxNodes(id root);
static void DY778REResolveLynxTargets(DY778REScan *scan, UIView *panel, NSArray *nodes);
static DY778REScan *DY778REScanPanel(UIView *panel) {
    DY778REScan *scan=[DY778REScan new]; scan.targets=[NSMutableArray new];
    if (![panel isKindOfClass:UIView.class] || !panel.window) return scan;
    scan.complete=YES;
    NSMutableArray *views=[NSMutableArray arrayWithObject:panel], *lynxes=[NSMutableArray new];
    NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    Class lynxClass=NSClassFromString(@"LynxView"); NSUInteger count=0;
    while (views.count && count++<650) {
        UIView *view=views.lastObject; [views removeLastObject];
        if (!DY778REVisible(view,panel)) continue;
        if (lynxClass && [view isKindOfClass:lynxClass]) { [lynxes addObject:view]; continue; }
        [views addObjectsFromArray:view.subviews];
        NSString *text=DY778REText(DY778REViewText(view));
        DY778REVisibleLabel(scan,text);
        if (!DY778REClaimLabel(text.UTF8String)) continue;
        DY778REProof actionProof=scan.proof; actionProof.freeExplicit=true; scan.proof=actionProof;
        for (UIView *p=view; p; p=p.superview) {
            if ([p isKindOfClass:UIControl.class]) {
                UIControl *c=(UIControl *)p; UIControlEvents events=c.allControlEvents;
                UIControlEvents event=(events&UIControlEventTouchUpInside) ? UIControlEventTouchUpInside :
                    (events&UIControlEventPrimaryActionTriggered) ? UIControlEventPrimaryActionTriggered : 0;
                if (event && ![seen containsObject:c]) {
                    [seen addObject:c]; DY778RETarget *t=[DY778RETarget new]; t.control=c; t.view=c; t.event=event; [scan.targets addObject:t];
                }
                break;
            }
            if (p==panel) break;
        }
    }
    if (views.count) scan.complete=NO;
    NSMutableArray *allNodes=[NSMutableArray new];
    for (UIView *lynx in lynxes) {
        id owner=DY778REModelValue(DY778REModelValue(lynx,@"templateRender"),@"uiOwner");
        id root=DY778REModelValue(owner,@"rootUI") ?: DY778REModelValue(DY778REModelValue(DY778REModelValue(lynx,@"rendererContext"),@"uiContext"),@"rootUI");
        NSArray *nodes=DY778RELynxNodes(root);
        if (!nodes || allNodes.count+nodes.count>1200) { scan.complete=NO; continue; }
        [allNodes addObjectsFromArray:nodes];
        NSMutableArray *pending=[NSMutableArray arrayWithObject:root];
        NSHashTable *visited=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality]; count=0;
        while (pending.count && count++<1000) {
            id ui=pending.lastObject; [pending removeLastObject];
            if ([visited containsObject:ui]) { scan.complete=NO; continue; } [visited addObject:ui];
            id children=DY778REModelValue(ui,@"children");
            if ([children isKindOfClass:NSArray.class]) [pending addObjectsFromArray:children];
            UIView *view=DY778REModelValue(ui,@"view"); if (!DY778REVisible(view,panel)) continue;
            NSString *text=DY778RELynxText(ui);
            DY778REVisibleLabel(scan,text);
            if (!DY778REClaimLabel(text.UTF8String)) continue;
            DY778REProof actionProof=scan.proof; actionProof.freeExplicit=true; scan.proof=actionProof;
            id candidate=ui;
            for (NSUInteger depth=0; candidate && depth<6; depth++,candidate=DY778REModelValue(candidate,@"parent")) {
                NSString *event=DY778RELynxEvent(candidate);
                if (event.length) {
                    UIView *v=DY778REModelValue(candidate,@"view");
                    if (DY778REVisible(v,panel) && ![seen containsObject:candidate] && ![seen containsObject:v]) {
                        [seen addObject:candidate]; [seen addObject:v]; DY778RETarget *t=[DY778RETarget new];
                        t.lynxUI=candidate; t.view=v; t.eventName=event; [scan.targets addObject:t];
                    }
                    break;
                }
                if (candidate==root) break;
            }
        }
        if (pending.count) scan.complete=NO;
    }
    if (lynxes.count) DY778REResolveLynxTargets(scan,panel,allNodes);
    DY778REFinalizeScan(scan); return scan;
}

static id DY778RELynxHit(id listener, UIView *view, CGPoint local, UIView *panel) {
    if (!DY778REVisible(view,panel) || !isfinite(local.x) || !isfinite(local.y)) return nil;
    id context=DY778REModelValue(listener,@"context"), handler=DY778REModelValue(context,@"eventHandler");
    UIView *root=DY778REModelValue(handler,@"rootView");
    if (![root isKindOfClass:UIView.class] || !DY778REVisible(root,panel) || ![view isDescendantOfView:root] ||
        !DY778RECan(handler,@"hitTestInner:withEvent:","@","{@")) return nil;
    CGPoint point=[view convertPoint:local toView:root];
    if (!CGRectContainsPoint(root.bounds,point)) return nil;
    @try { return ((id(*)(id,SEL,CGPoint,id))objc_msgSend)(handler,NSSelectorFromString(@"hitTestInner:withEvent:"),point,nil); }
    @catch (__unused NSException *e) { return nil; }
}
static BOOL DY778RELynxStillTargets(DY778RETarget *target, UIView *panel) {
    id hit=DY778RELynxHit(target.lynxUI,target.view,target.pointInView,panel);
    return hit && hit==target.eventTarget && DY778RELynxClaimReceiver(hit,target.eventName,@[target.lynxUI],target.cardNodes)==target.lynxUI;
}
static void DY778REResolveLynxTargets(DY778REScan *scan, UIView *panel, NSArray *nodes) {
    NSArray<DY778RETarget *> *raw=[scan.targets copy]; scan.rawTargets=raw.count;
    if (raw.count>64) { [scan.targets removeAllObjects]; scan.complete=NO; return; }
    NSMutableArray *listeners=[NSMutableArray new];
    for (DY778RETarget *candidate in raw) if (candidate.lynxUI) [listeners addObject:candidate.lynxUI];
    NSMutableArray<DY778RETarget *> *resolved=[NSMutableArray new];
    NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (DY778RETarget *candidate in raw) {
        if (candidate.control) { [resolved addObject:candidate]; continue; }
        CGPoint local=CGPointMake(CGRectGetMidX(candidate.view.bounds),CGRectGetMidY(candidate.view.bounds));
        id hit=DY778RELynxHit(candidate.lynxUI,candidate.view,local,panel);
        id receiver=DY778RELynxClaimReceiver(hit,candidate.eventName,listeners,nodes);
        if (!receiver || !DY778RELynxEnabled(hit) || !DY778RELynxEnabled(receiver)) { scan.hitMisses++; continue; }
        if ([seen containsObject:receiver]) continue;
        UIView *view=DY778REModelValue(receiver,@"view");
        if (!DY778REVisible(view,panel)) { scan.hitMisses++; continue; }
        DY778RETarget *target=[DY778RETarget new]; target.lynxUI=receiver; target.eventTarget=hit;
        target.eventName=candidate.eventName; target.view=view; target.cardNodes=nodes;
        target.pointInView=[candidate.view convertPoint:local toView:view];
        if (!CGRectContainsPoint(view.bounds,target.pointInView) || !DY778RELynxStillTargets(target,panel)) { scan.hitMisses++; continue; }
        [seen addObject:receiver]; [resolved addObject:target];
    }
    scan.targets=resolved;
}
static BOOL DY778REActivate(DY778RETarget *target, UIView *panel, DY778REQuietSession *quiet, BOOL(^commit)(void)) {
    if (!DY778REVisible(target.view,panel)) return NO;
    CGPoint local=target.control ? CGPointMake(CGRectGetMidX(target.view.bounds),CGRectGetMidY(target.view.bounds)) : target.pointInView;
    CGPoint point=[target.view convertPoint:local toView:target.view.window];
    if (quiet) {

        if (![quiet ownsView:panel] || ![quiet ownsView:target.view]) return NO;
    } else {
        UIView *hit=[target.view.window hitTest:point withEvent:nil];
        if (hit!=target.view && ![hit isDescendantOfView:target.view]) return NO;
    }
    if (target.control) {
        if (!target.control.enabled || !target.control.userInteractionEnabled || !(target.control.allControlEvents&target.event)) return NO;
        if (!commit()) return NO;
        [target.control sendActionsForControlEvents:target.event]; return YES;
    }
    id ui=target.lynxUI, eventTarget=target.eventTarget, context=DY778REModelValue(ui,@"context");
    id emitter=DY778REModelValue(context,@"eventEmitter") ?: DY778REModelValue(DY778REModelValue(context,@"eventHandler"),@"eventEmitter");
    Class cls=NSClassFromString(@"LynxTouchEvent");
    if (!eventTarget || !DY778RELynxStillTargets(target,panel) || !DY778RELynxEnabled(ui) ||
        !DY778RELynxEnabled(eventTarget) || ![DY778RELynxEvent(ui) isEqual:target.eventName] ||
        !DY778RESignature(cls,NSSelectorFromString(@"initWithName:targetTag:"),"@","@q") ||
        !DY778RECan(eventTarget,@"signature","qQ","") || !DY778RECan(emitter,@"dispatchTouchEvent:","Bc","@")) return NO;
    long long tag=((long long(*)(id,SEL))objc_msgSend)(eventTarget,NSSelectorFromString(@"signature"));
    id event=nil;
    SEL withPoints=NSSelectorFromString(@"initWithName:targetTag:clientPoint:pagePoint:viewPoint:");
    if (DY778RESignature(cls,withPoints,"@","@q{{{")) {
        UIView *root=DY778REModelValue(DY778REModelValue(context,@"eventHandler"),@"rootView");
        if (![root isKindOfClass:UIView.class]) root=panel;
        CGPoint page=[target.view convertPoint:local toView:root];
        UIView *hitView=DY778REModelValue(eventTarget,@"view");
        if (![hitView isKindOfClass:UIView.class] || !DY778REVisible(hitView,panel)) return NO;
        CGPoint touch=[target.view convertPoint:local toView:hitView];
        event=[(id<DY778RETouchInitializing>)[cls alloc] initWithName:target.eventName targetTag:tag clientPoint:point pagePoint:page viewPoint:touch];
    } else event=[(id<DY778RETouchInitializing>)[cls alloc] initWithName:target.eventName targetTag:tag];

    if (!event || !DY778Write(event,@"eventTarget",eventTarget) || !DY778Write(event,@"timestamp",@(NSDate.date.timeIntervalSince1970))) return NO;
    if (!DY778RELynxStillTargets(target,panel) || !commit()) return NO;
    ((BOOL(*)(id,SEL,id))objc_msgSend)(emitter,NSSelectorFromString(@"dispatchTouchEvent:"),event);
    return YES;
}

static NSArray *DY778RELynxNodes(id root) {
    if (!root) return nil;
    NSMutableArray *pending=[NSMutableArray arrayWithObject:root], *nodes=[NSMutableArray new];
    NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    while (pending.count && nodes.count<1200) {
        id ui=pending.lastObject; [pending removeLastObject];
        if ([seen containsObject:ui]) return nil;
        [seen addObject:ui]; [nodes addObject:ui];
        id children=DY778REModelValue(ui,@"children");
        if ([children isKindOfClass:NSArray.class]) {
            if ([children count]>1200) return nil;
            [pending addObjectsFromArray:children];
        }
    }
    return pending.count ? nil : nodes;
}
static NSArray<UIView *> *DY778RELynxViews(UIView *panel) {
    if (!panel.window) return nil;
    Class cls=NSClassFromString(@"LynxView");
    NSMutableArray *pending=[NSMutableArray arrayWithObject:panel], *found=[NSMutableArray new]; NSUInteger count=0;
    while (pending.count && count++<650) {
        UIView *view=pending.lastObject; [pending removeLastObject];
        if (view.hidden || view.alpha<.05) continue;
        if (cls && [view isKindOfClass:cls]) { if (DY778REVisible(view,panel)) [found addObject:view]; continue; }
        [pending addObjectsFromArray:view.subviews];
    }
    return pending.count ? nil : found;
}
static id DY778RELynxRoot(UIView *view) {
    id owner=DY778REModelValue(DY778REModelValue(view,@"templateRender"),@"uiOwner");
    return DY778REModelValue(owner,@"rootUI") ?: DY778REModelValue(DY778REModelValue(DY778REModelValue(view,@"rendererContext"),@"uiContext"),@"rootUI");
}
static NSSet *DY778RELynxNodeIDs(NSArray *nodes, NSString *room) {
    if (!nodes) return nil;
    NSMutableSet *all=[NSMutableSet new];
    for (id ui in nodes) {
        NSArray *payload=@[DY778REModelValue(ui,@"dataset") ?: @{},DY778REModelValue(ui,@"lynxProps") ?: @{}];
        NSSet *ids=DY778RENodeBoxIDs(payload,room); if (!ids) return nil;
        [all unionSet:ids];
    }
    return all;
}
static NSString *DY778RELynxNodeText(id ui) { return DY778RELynxText(ui); }
static UIView *DY778RELynxVisibleView(id ui, UIView *panel) {

    for (NSUInteger depth=0; ui && depth<12; depth++,ui=DY778REModelValue(ui,@"parent")) {
        id view=DY778REModelValue(ui,@"view");
        if ([view isKindOfClass:UIView.class]) return DY778REVisible(view,panel) ? view : nil;
    }
    return nil;
}
static id DY778RELynxPageData(UIView *lynx) {
    id data=DY778REModelValue(lynx,@"getCurrentData");
    if ([data isKindOfClass:NSDictionary.class] && [data count]) return data;
    return DY778REModelValue(DY778REModelValue(lynx,@"getTemplateData"),@"dictionary");
}
@interface DY778REModernPage : NSObject
@property(nonatomic,strong) DY778REScan *scan;
@property(nonatomic,strong) id card, swiper;
@property(nonatomic,strong) DY778REWebPage *webPage;
@property(nonatomic) NSInteger index;
@property(nonatomic,copy) NSString *issue;
@property(nonatomic) NSUInteger nodeCount, cardCount, invalidCards, unmatchedCards;
@property(nonatomic) DY778REPageState state;
@property(nonatomic) BOOL identified, visible, waitsForClaim;
@property(nonatomic) double countdown;
@end
@implementation DY778REModernPage
@end
static DY778REScan *DY778REScanCard(NSArray *nodes, UIView *panel, DY778REModernPage *page, BOOL resolveHits) {
    DY778REScan *scan=[DY778REScan new]; scan.targets=[NSMutableArray new]; scan.complete=nodes!=nil;
    NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    NSHashTable *scope=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (id ui in nodes) [scope addObject:ui];
    NSMutableArray *texts=[NSMutableArray new];

    NSMutableArray *rendered=[NSMutableArray new];
    for (id ui in nodes) {
        if (!DY778RELynxVisibleView(ui,panel)) continue;
        NSString *label=DY778RELynxNodeText(ui);
        if (label.length) [rendered addObject:label];
    }
    NSString *joined=[rendered componentsJoinedByString:@""];
    BOOL splitTicket=[joined containsString:@"送人气票可抢红包"] || [joined containsString:@"可抢红包送人气票"];
    for (id ui in nodes) {
        UIView *view=DY778RELynxVisibleView(ui,panel); if (!view) continue;
        NSString *text=DY778RELynxNodeText(ui);
        if (text.length) [texts addObject:text];
        if (splitTicket && ([text isEqual:@"送人气票"] || [text isEqual:@"可抢红包"])) text=@"送人气票可抢红包";
        DY778REVisibleLabel(scan,text);
        DY778REScanText(scan,DY778REModelConditionText(DY778REModelValue(ui,@"lynxProps")));
        DY778REScanText(scan,DY778REModelConditionText(DY778REModelValue(ui,@"dataset")));
        if (!DY778REClaimLabel(text.UTF8String)) continue;
        scan.labelCount++;
        id candidate=ui;
        for (NSUInteger depth=0; candidate && depth<8 && [scope containsObject:candidate]; depth++,candidate=DY778REModelValue(candidate,@"parent")) {
            NSString *event=DY778RELynxEvent(candidate);
            if (!event.length) continue;
            UIView *targetView=DY778REModelValue(candidate,@"view");
            if (DY778REVisible(targetView,panel) && DY778RELynxEnabled(candidate) && ![seen containsObject:candidate]) {
                [seen addObject:candidate]; DY778RETarget *target=[DY778RETarget new];
                target.view=targetView; target.lynxUI=candidate; target.eventName=event; [scan.targets addObject:target];
                DY778REProof proof=scan.proof; proof.freeExplicit=true; scan.proof=proof;
            }
            break;
        }
    }
    if (resolveHits) DY778REResolveLynxTargets(scan,panel,nodes);
    else scan.rawTargets=scan.targets.count;
    NSString *combined=[texts componentsJoinedByString:@""];
    if (page) {
        page.state=DY778REReadPageState(combined);
        BOOL untilClaim=NO; page.countdown=DY778REPageCountdown(combined,&untilClaim); page.waitsForClaim=untilClaim;
    }
    DY778REFinalizeScan(scan);
    return scan;
}
static BOOL DY778REBusinessPanel(id container, NSString *room, NSSet *knownIDs) {
    UIView *view=DY778REContainerView(container);
    NSArray *lynxes=DY778RELynxViews(view); WKWebView *web=DY778REFindWebView(view);
    if (!lynxes.count && !web) return NO;
    NSMutableArray *urls=[NSMutableArray new];
    if (web.URL.absoluteString.length) [urls addObject:web.URL.absoluteString];
    id origin=DY778REModelValue(container,@"originURL");
    if ([origin isKindOfClass:NSURL.class]) origin=[origin absoluteString];
    if ([origin isKindOfClass:NSString.class]) [urls addObject:origin];
    BOOL modelEvidence=NO;
    for (UIView *lynx in lynxes) {
        for (NSString *key in @[@"url",@"bdx_URL"]) {
            id url=DY778REModelValue(lynx,key); if ([url isKindOfClass:NSURL.class]) url=[url absoluteString];
            if ([url isKindOfClass:NSString.class]) [urls addObject:url];
        }
        id data=DY778RELynxPageData(lynx);
        NSSet *ids=DY778REPageBoxIDs(data,room);
        if (!ids) return NO;
        if ([ids intersectsSet:knownIDs ?: [NSSet set]]) modelEvidence=YES;
        ids=DY778RELynxNodeIDs(DY778RELynxNodes(DY778RELynxRoot(lynx)),room);

        if ([ids intersectsSet:knownIDs ?: [NSSet set]]) modelEvidence=YES;
    }

    for (NSString *url in urls) {
        NSString *normalized=(url.stringByRemovingPercentEncoding ?: url).lowercaseString;
        for (NSString *tag in @[@"luckybox",@"lucky_box",@"redenvelope",@"red_envelope",@"luckymoney"])
            if ([normalized containsString:tag]) return YES;
    }
    return modelEvidence;
}
static NSSet<NSString *> *DY778RECardIDs(id card, NSSet *knownIDs) {
    NSMutableSet *ids=[NSMutableSet new];
    id props=DY778REModelValue(card,@"lynxProps");
    if (![props isKindOfClass:NSDictionary.class]) props=@{};
    for (id value in @[DY778REModelValue(card,@"idSelector") ?: @"",DY778REModelValue(card,@"name") ?: @"",
                        [props objectForKey:@"item-key"] ?: @"",[props objectForKey:@"itemKey"] ?: @""]) {
        NSString *key=DY778REUIIdentifier(value); if (key && [knownIDs containsObject:key]) [ids addObject:key];
    }
    return ids;
}
static NSString *DY778REVisibleCardBox(UIView *panel, NSSet *knownIDs) {
    NSMutableSet *visible=[NSMutableSet new]; Class item=NSClassFromString(@"BDXLynxSwiperItem");
    for (UIView *lynx in DY778RELynxViews(panel)) for (id ui in DY778RELynxNodes(DY778RELynxRoot(lynx))) {
        if (![ui isKindOfClass:item] || !DY778RELynxVisibleView(ui,panel)) continue;
        NSSet *ids=DY778RECardIDs(ui,knownIDs); if (ids.count!=1) return nil;
        [visible unionSet:ids];
    }
    return visible.count==1 ? visible.anyObject : nil;
}
static BOOL DY778REPagerBusy(DY778REModernPage *page) {
    id pager=DY778REModelValue(page.swiper,@"pagerView");
    return [DY778REModelFlag(pager,@"tracking") boolValue] || [DY778REModelFlag(pager,@"dragging") boolValue] ||
        [DY778REModelFlag(pager,@"decelerating") boolValue];
}
static DY778REModernPage *DY778REReadModernPage(UIView *panel, NSString *box, NSString *room, NSSet *knownIDs, BOOL resolveHits) {
    DY778REModernPage *result=[DY778REModernPage new]; result.countdown=NAN;
    result.issue=@"红包内容尚未加载，本次未自动参与";
    NSArray *lynxes=DY778RELynxViews(panel); if (!lynxes.count) return result;
    for (UIView *lynx in lynxes) {
        id root=DY778RELynxRoot(lynx); NSArray *nodes=DY778RELynxNodes(root);
        if (!nodes) { result.issue=@"红包页面结构未就绪，本次未自动参与"; return result; }
        result.nodeCount+=nodes.count;
        NSMutableArray *cards=[NSMutableArray new];
        Class itemClass=NSClassFromString(@"BDXLynxSwiperItem");
        for (id ui in nodes) if (itemClass && [ui isKindOfClass:itemClass]) [cards addObject:ui];
        BOOL hasSwiper=cards.count>0;
        if (!hasSwiper) {
            DY778REModernPage *errorPage=[DY778REModernPage new];
            errorPage.scan=DY778REScanCard(nodes,panel,errorPage,NO);
            if (errorPage.state==DY778REPageError || errorPage.scan.failed) { errorPage.state=DY778REPageError; return errorPage; }
            [cards addObject:root];
        }
        result.cardCount+=cards.count;
        for (id card in cards) {
            NSSet *direct=DY778RECardIDs(card,knownIDs);
            if (direct.count>1) { result.invalidCards++; continue; }
            if (direct.count==1 && ![direct containsObject:box]) { result.unmatchedCards++; continue; }
            NSArray *children=DY778RELynxNodes(card); NSSet *ids=DY778RELynxNodeIDs(children,room);
            if (!ids) { result.invalidCards++; continue; }
            NSMutableSet *cardIDs=[ids mutableCopy];
            NSDictionary *props=DY778REModelValue(card,@"lynxProps");
            if (![props isKindOfClass:NSDictionary.class]) props=@{};
            for (id value in @[DY778REModelValue(card,@"idSelector") ?: @"",DY778REModelValue(card,@"name") ?: @"",
                                props[@"item-key"] ?: @"",props[@"itemKey"] ?: @""]) {
                NSString *key=DY778REUIIdentifier(value);
                if ([knownIDs containsObject:key ?: @""]) [cardIDs addObject:key];
            }
            ids=cardIDs;
            if (!ids.count && (!hasSwiper || cards.count==1)) {
                NSSet *dataIDs=DY778REPageBoxIDs(DY778RELynxPageData(lynx),room);
                if (!dataIDs) continue;
                NSMutableSet *combined=[ids mutableCopy]; [combined unionSet:dataIDs]; ids=combined;
            }
            if (ids.count!=1 || ![ids containsObject:box]) { result.unmatchedCards++; continue; }
            if (result.identified) { result.identified=NO; result.scan=nil; result.issue=@"红包卡片标识重复，本次未自动参与"; return result; }
            result.identified=YES; result.card=card;
            UIView *cardView=DY778REModelValue(card,@"view"); result.visible=DY778REVisible(cardView,panel);
            if (hasSwiper) {
                NSUInteger ancestryDepth=0;
                for (id parent=DY778REModelValue(card,@"parent"), previous=card; parent && ancestryDepth++<32; previous=parent,parent=DY778REModelValue(parent,@"parent")) {
                    id view=DY778REModelValue(parent,@"view");
                    if (![view isKindOfClass:NSClassFromString(@"BDXLynxSwiperView")]) { if (parent==root) break; continue; }
                    NSArray *datas=DY778REModelValue(view,@"datas");
                    if ([datas isKindOfClass:NSArray.class] && datas.count<=DY778RE_CAPACITY) {
                        NSUInteger index=[datas indexOfObjectIdenticalTo:previous];
                        if (index==NSNotFound) index=[datas indexOfObjectIdenticalTo:DY778REModelValue(previous,@"view")];
                        if (index!=NSNotFound) { result.swiper=view; result.index=(NSInteger)index; }
                    }
                    break;
                }
            }
            if (result.visible) {
                result.scan=DY778REScanCard(children,panel,result,resolveHits);

                DY778REScanText(result.scan,DY778REPageConditionText(DY778RELynxPageData(lynx),box,room));
                result.issue=!result.scan.complete ? @"红包条件未完整加载，本次未自动参与" :
                    result.scan.targets.count>1 ? @"当前红包的操作按钮不唯一，本次未自动参与" :
                    result.scan.labelCount && !result.scan.targets.count ? @"已找到抢字样，但未匹配到可用点击事件" :
                    !result.scan.targets.count ? @"未读取到可用的抢按钮，本次未自动参与" : nil;
            } else result.issue=@"未能切换到对应红包卡片，本次未自动参与";
        }
    }
    if (!result.identified) result.issue=result.invalidCards ? @"红包卡片标识不完整或冲突，本次未自动参与" :
        @"未能将页面卡片与当前红包关联，本次未自动参与";
    return result;
}

@interface DY778RECard : DY778LiveFloatingButton
@end
@implementation DY778RECard
@end

@interface DY778REPanel : UIViewController
@property(nonatomic,strong) UILabel *titleLabel, *amountLabel, *rewardLabel, *clockLabel, *stateLabel, *pageLabel, *progressLabel;
@property(nonatomic,strong) UIButton *previous, *next;
@property(nonatomic,strong) UISwitch *automatic;
@property(nonatomic,copy) void (^step)(int);
@property(nonatomic,copy) dispatch_block_t changed, closed;
- (void)close;
@end
@implementation DY778REPanel
- (UILabel *)label:(UIFontTextStyle)style color:(UIColor *)color {
    UILabel *v=[UILabel new]; v.font=[UIFont preferredFontForTextStyle:style];
    v.adjustsFontForContentSizeCategory=YES; v.textColor=color; v.numberOfLines=0; v.textAlignment=NSTextAlignmentCenter; return v;
}
- (void)viewDidLoad {
    [super viewDidLoad]; self.overrideUserInterfaceStyle=DY778InterfaceStyle();
    self.view.backgroundColor=[UIColor colorWithWhite:0 alpha:.42]; self.view.accessibilityViewIsModal=YES; self.view.tintColor=DY778Accent();
    UIView *card=[UIView new]; card.backgroundColor=DY778CardBackground(); card.layer.cornerRadius=24;
    card.layer.cornerCurve=kCACornerCurveContinuous; card.translatesAutoresizingMaskIntoConstraints=NO; [self.view addSubview:card];
    UIScrollView *scroll=[UIScrollView new]; scroll.translatesAutoresizingMaskIntoConstraints=NO; [card addSubview:scroll];
    UIStackView *body=[UIStackView new]; body.axis=UILayoutConstraintAxisVertical; body.spacing=14;
    body.translatesAutoresizingMaskIntoConstraints=NO; [scroll addSubview:body];
    UIImageView *icon=[[UIImageView alloc] initWithImage:DY778MenuIcon(@"dy778.redEnvelope")];
    icon.tintColor=DY778Accent(); icon.contentMode=UIViewContentModeScaleAspectFit; [icon.heightAnchor constraintEqualToConstant:36].active=YES;
    [body addArrangedSubview:icon];
    _titleLabel=[self label:UIFontTextStyleHeadline color:UIColor.labelColor];
    _amountLabel=[self label:UIFontTextStyleSubheadline color:UIColor.secondaryLabelColor];
    _rewardLabel=[self label:UIFontTextStyleSubheadline color:UIColor.systemGreenColor];
    _clockLabel=[self label:UIFontTextStyleTitle2 color:DY778Accent()];
    _clockLabel.font=[[UIFontMetrics metricsForTextStyle:UIFontTextStyleTitle2] scaledFontForFont:[UIFont monospacedDigitSystemFontOfSize:24 weight:UIFontWeightSemibold]];
    _stateLabel=[self label:UIFontTextStyleFootnote color:UIColor.secondaryLabelColor];
    _progressLabel=[self label:UIFontTextStyleSubheadline color:DY778Accent()];
    _progressLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    for (UIView *v in @[_titleLabel,_amountLabel,_rewardLabel,_clockLabel,_stateLabel,_progressLabel]) [body addArrangedSubview:v];
    _previous=[UIButton buttonWithType:UIButtonTypeSystem]; _next=[UIButton buttonWithType:UIButtonTypeSystem];
    [_previous setImage:[UIImage systemImageNamed:@"chevron.left"] forState:UIControlStateNormal];
    [_next setImage:[UIImage systemImageNamed:@"chevron.right"] forState:UIControlStateNormal];
    _previous.accessibilityLabel=@"上一个红包"; _next.accessibilityLabel=@"下一个红包";
    [_previous addTarget:self action:@selector(previousPage) forControlEvents:UIControlEventTouchUpInside];
    [_next addTarget:self action:@selector(nextPage) forControlEvents:UIControlEventTouchUpInside];
    _pageLabel=[self label:UIFontTextStyleFootnote color:UIColor.secondaryLabelColor];
    UIStackView *pages=[[UIStackView alloc] initWithArrangedSubviews:@[_previous,_pageLabel,_next]];
    pages.axis=UILayoutConstraintAxisHorizontal; pages.distribution=UIStackViewDistributionFill;
    for (UIButton *b in @[_previous,_next]) { [b.widthAnchor constraintEqualToConstant:44].active=YES; [b.heightAnchor constraintEqualToConstant:44].active=YES; }
    [body addArrangedSubview:pages];
    for (NSNumber *d in @[@(UISwipeGestureRecognizerDirectionLeft),@(UISwipeGestureRecognizerDirectionRight)]) {
        UISwipeGestureRecognizer *g=[[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(swipe:)];
        g.direction=d.unsignedIntegerValue; [pages addGestureRecognizer:g];
    }
    UILabel *autoLabel=[self label:UIFontTextStyleSubheadline color:UIColor.labelColor]; autoLabel.text=@"本房自动抢红包";
    autoLabel.textAlignment=NSTextAlignmentLeft; _automatic=[UISwitch new]; _automatic.onTintColor=DY778Accent();
    [_automatic addTarget:self action:@selector(autoChanged) forControlEvents:UIControlEventValueChanged];
    UIStackView *toggle=[[UIStackView alloc] initWithArrangedSubviews:@[autoLabel,_automatic]];
    toggle.axis=UILayoutConstraintAxisHorizontal; toggle.alignment=UIStackViewAlignmentCenter; toggle.spacing=12; [body addArrangedSubview:toggle];
    UILabel *hint=[self label:UIFontTextStyleCaption1 color:UIColor.secondaryLabelColor];
    hint.text=DY778Bool(@"redEnvelope.allowOneDiamond") ? @"已允许需 1 钻的红包，每次参与扣 1 钻，中奖以开奖结果为准。" : @"仅自动抢免费且无额外条件的红包，中奖以开奖结果为准。"; [body addArrangedSubview:hint];
    UIButton *close=[UIButton buttonWithType:UIButtonTypeSystem]; close.translatesAutoresizingMaskIntoConstraints=NO;
    [close setImage:[UIImage systemImageNamed:@"xmark"] forState:UIControlStateNormal]; close.tintColor=UIColor.secondaryLabelColor;
    close.accessibilityLabel=@"关闭红包助手"; [close addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside]; [card addSubview:close];
    NSLayoutConstraint *width=[card.widthAnchor constraintEqualToConstant:304]; width.priority=999;
    NSLayoutConstraint *height=[scroll.heightAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.heightAnchor]; height.priority=749;
    [NSLayoutConstraint activateConstraints:@[width,height,
        [card.widthAnchor constraintLessThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.widthAnchor constant:-40],
        [card.centerXAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerXAnchor],
        [card.centerYAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerYAnchor],
        [card.topAnchor constraintGreaterThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:12],
        [card.bottomAnchor constraintLessThanOrEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-12],
        [scroll.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:20],
        [scroll.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-20],
        [scroll.topAnchor constraintEqualToAnchor:card.topAnchor constant:28],
        [scroll.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-20],
        [body.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor],
        [body.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor],
        [body.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor],
        [body.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor],
        [body.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor],
        [close.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:2],
        [close.topAnchor constraintEqualToAnchor:card.topAnchor constant:2],
        [close.widthAnchor constraintEqualToConstant:44],[close.heightAnchor constraintEqualToConstant:44]]];
}
- (BOOL)accessibilityPerformEscape { [self close]; return YES; }
- (void)previousPage { if (self.step) self.step(-1); }
- (void)nextPage { if (self.step) self.step(1); }
- (void)swipe:(UISwipeGestureRecognizer *)g { if (self.step) self.step(g.direction==UISwipeGestureRecognizerDirectionLeft ? 1 : -1); }
- (void)autoChanged { if (self.changed) self.changed(); }
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)viewDidDisappear:(BOOL)animated { [super viewDidDisappear:animated]; if (self.closed) self.closed(); }
@end

@interface DY778REPanelTouchObserver : UIGestureRecognizer
@property(nonatomic,copy) dispatch_block_t touched;
@end
@implementation DY778REPanelTouchObserver
- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (self.touched) self.touched(); self.state=UIGestureRecognizerStateFailed;
}
@end

static DY778RETarget *DY778RETicketTarget(UIView *panel) {
    NSMutableArray *pending=[NSMutableArray arrayWithObject:panel];
    NSMutableArray *labels=[NSMutableArray new]; NSUInteger budget=700;
    while (pending.count && budget--) {
        UIView *v=pending.lastObject; [pending removeLastObject];
        if (v.hidden || v.alpha<.05) continue;
        if (DY778REVisible(v,panel)) {
            NSString *text=DY778REText(DY778REViewText(v));
            if (text.length) [labels addObject:@[v,text,NSNull.null]];
        }
        if (![v isKindOfClass:UIButton.class]) [pending addObjectsFromArray:v.subviews];
    }
    if (pending.count) return nil;
    NSArray *lynxes=DY778RELynxViews(panel);
    for (UIView *lynx in lynxes) {
        NSArray *nodes=DY778RELynxNodes(DY778RELynxRoot(lynx));
        for (id ui in nodes) {
            NSString *text=DY778RELynxNodeText(ui); UIView *v=DY778RELynxVisibleView(ui,panel);
            if (text.length && v) [labels addObject:@[v,text,ui,nodes]];
        }
    }
    UIView *body=nil;
    for (NSArray *pair in labels) if (DY778RETicketMessage([pair[1] UTF8String])) {
        if (body && body!=pair[0]) return nil;
        body=pair[0];
    }
    for (UIView *dialog=body.superview; dialog && dialog!=panel; dialog=dialog.superview) {
        BOOL title=NO,cancel=NO; UIView *confirm=nil; NSArray *action=nil;
        for (NSArray *pair in labels) {
            UIView *v=pair[0]; if (![v isDescendantOfView:dialog]) continue;
            NSString *text=pair[1];
            if ([text isEqual:@"送出礼物"]) title=YES;
            if ([text isEqual:@"取消"]) cancel=YES;
            if (![text isEqual:@"确认"]) continue;
            if (confirm && confirm!=v) return nil;
            confirm=v; action=pair;
        }
        if (!title || !cancel || !confirm) continue;
        DY778RETarget *t=[DY778RETarget new];
        for (UIView *v=confirm; v && v!=dialog; v=v.superview) if ([v isKindOfClass:UIControl.class]) {
            UIControl *c=(UIControl *)v;
            t.control=c; t.view=c; t.event=(c.allControlEvents&UIControlEventTouchUpInside) ? UIControlEventTouchUpInside : UIControlEventPrimaryActionTriggered;
            return t;
        }
        if (action.count!=4) return nil;
        NSArray *nodes=action[3];
        for (id ui=action[2]; ui && [nodes containsObject:ui]; ui=DY778REModelValue(ui,@"parent")) {
            NSString *event=DY778RELynxEvent(ui); if (!event.length) continue;
            UIView *view=DY778REModelValue(ui,@"view");
            if (!DY778REVisible(view,panel) || ![view isDescendantOfView:dialog] || !DY778RELynxEnabled(ui)) return nil;
            t.view=view; t.lynxUI=ui; t.eventName=event;
            DY778REScan *scan=[DY778REScan new]; scan.targets=[NSMutableArray arrayWithObject:t];
            DY778REResolveLynxTargets(scan,panel,nodes);
            return scan.targets.count==1 ? scan.targets.firstObject : nil;
        }
        return nil;
    }
    return nil;
}

@interface DY778RELease : NSObject
@property(nonatomic,weak) id paidCard;
@property(nonatomic,strong) DY778REWebPage *paidWeb;
@property(nonatomic) BOOL confirmedTicket, checkingTicket;
@property(nonatomic) DY778REToken token;
@property(nonatomic,copy) NSString *account, *room, *box;
@property(nonatomic,weak) id fragment, manager, container;
@property(nonatomic,strong) id managerSession;
@property(nonatomic,strong) DY778REQuietSession *quiet;
@property(nonatomic,strong) NSHashTable *beforeControllers;
@property(nonatomic) BOOL modern, switchedPage, resultOnly, webReadPending;
@property(nonatomic,strong) DY778REWebPage *webPage;
@property(nonatomic) CFTimeInterval webReadAt, webPageAt;
@property(nonatomic) CFTimeInterval submittedAt, candidateAt;
@property(nonatomic,copy) NSString *candidateFingerprint, *failureDetail;
@property(nonatomic,strong) DY778REPanelTouchObserver *touchObserver;
@property(nonatomic) BOOL cancelled, delivered;
@property(nonatomic) DY778REReason exitReason;
@end
@implementation DY778RELease
@end
static IMP DY778REOrigAppear, DY778REOrigEnter, DY778REOrigLeave, DY778REOrigResign, DY778REOrigActive;
static IMP DY778REOrigMount, DY778REOrigBind, DY778REOrigUnmount, DY778REOrigSetStore, DY778REOrigShow, DY778REOrigShowDefault, DY778REOrigLynx;

@interface DY778RECoordinator : NSObject {
    DY778RELedger _ledger;
}
@property(nonatomic,weak) UIViewController *host;
@property(nonatomic,weak) id fragment;
@property(nonatomic,strong) NSHashTable *fragments;
@property(nonatomic,strong) NSHashTable *stores, *managers;
@property(nonatomic,weak) id manager;
@property(nonatomic,strong) id discoverySession, listToken, listDisposable, listAPI;
@property(nonatomic,strong) NSDictionary *discoverySnapshot;
@property(nonatomic,strong) NSMutableDictionary *clockSamples;
@property(nonatomic,strong) NSSet *discoveredIDs;
@property(nonatomic) CFTimeInterval nextListFetch, listRequestedAt;
@property(nonatomic) NSUInteger listFailures;
@property(nonatomic) BOOL listLoaded, discoveryDirty;
@property(nonatomic,copy) NSString *listIssue;
@property(nonatomic,weak) id store;
@property(nonatomic,strong) NSMutableDictionary *history, *results, *pageStates;
@property(nonatomic,strong) NSMutableDictionary<NSString *,NSString *> *conditionTexts, *failureDetails;
@property(nonatomic,strong) NSMutableArray<NSDictionary *> *records;
@property(nonatomic,strong) NSMutableDictionary *recordObservations;
@property(nonatomic,copy) NSString *historyContext;
@property(nonatomic,strong) NSSet *liveIDs;
@property(nonatomic) BOOL refreshQueued;
@property(nonatomic) CFTimeInterval boundAt;
@property(nonatomic,strong) NSDictionary<NSString *,id> *models;
@property(nonatomic,copy) NSArray<NSString *> *order;
@property(nonatomic,copy) NSString *selectedID, *room, *account;
@property(nonatomic,copy) NSString *status, *snapshotIssue;
@property(nonatomic,strong) NSMutableSet<NSString *> *visitIDs;
@property(nonatomic) BOOL visitEnded;
@property(nonatomic) NSUInteger visitGeneration;
@property(nonatomic,strong) NSTimer *timer;
@property(nonatomic,strong) NSMutableSet<NSString *> *notifiedSkips;
@property(nonatomic,copy) NSString *lastProgressNotice;
@property(nonatomic,strong) DY778REPanelTouchObserver *entranceTouchObserver;
@property(nonatomic,strong) DY778RECard *card;
@property(nonatomic,strong) DY778REPanel *panel;
@property(nonatomic,strong) DY778RELease *lease;
@property(nonatomic,strong) DY778REQuietSession *roomQuiet;
@property(nonatomic,weak) UIViewController *officialController;
@property(nonatomic,copy) NSString *officialRoom, *officialAccount, *officialCandidate;
@property(nonatomic) double officialCandidateAt, officialTouchAt, quietIdleAt, manualOpenUntil;
@property(nonatomic) BOOL dispatchingClaim;

@property(nonatomic,strong) id ownedPanel;
@property(nonatomic) BOOL hostActive, appActive, ticking, callingOpen, retiringPanel, manualOpening;
+ (instancetype)shared;
- (void)presentDetails;
- (void)officialContainer:(id)container;
- (void)officialTouch:(id)event;
- (BOOL)driveOfficial;
- (BOOL)officialVisible;
- (BOOL)roomQuietReady;
- (void)closeRoomQuiet;
- (void)observePage:(DY778REModernPage *)page box:(NSString *)box;
- (void)observeQuietResult;

- (void)step:(int)direction;
- (void)tick;
- (void)refresh;
- (void)enter:(id)host;
- (void)leave:(id)host;
- (void)registerFragment:(id)fragment;
- (void)registerStore:(id)store;
- (void)registerManager:(id)manager reset:(BOOL)reset;
- (void)receiveBackend:(id)response manager:(id)manager room:(NSString *)room account:(NSString *)account session:(id)session now:(long long)now;
- (void)clearDiscovery;
- (void)refreshDiscovery;
- (void)acceptDiscovery:(NSArray *)models now:(NSNumber *)now sampledAt:(double)sampledAt;
- (BOOL)boxAvailable:(NSString *)box;
- (BOOL)currentBox:(NSString *)box;
- (BOOL)leaseBoxAvailable:(DY778RELease *)lease;
- (BOOL)nativeEntranceAttached;
- (BOOL)nativeEntranceAvailable;
- (void)entranceRemoved:(id)manager;
- (void)nativeBoxChanged:(id)manager;
- (void)updateEntranceTouchObserver;
- (void)queueRefresh;
- (void)receiveList:(id)values store:(id)store room:(NSString *)room account:(NSString *)account session:(id)session;
- (void)unregisterFragment:(id)fragment;
- (void)cancel:(DY778REReason)reason;
- (void)manualOpen:(id)fragment;
- (BOOL)allowLynx:(id)fragment;
- (BOOL)modernSource;
- (BOOL)freshDiscovery;
- (NSArray *)quietSeedModelsForBox:(NSString *)box remaining:(NSDictionary **)remaining;
- (id)modernPanelFor:(DY778RELease *)lease;
- (void)driveModern;
- (void)modernOpenedManually:(id)manager;

- (void)rememberRecord:(NSString *)box status:(NSString *)status result:(NSDictionary *)result;
- (DY778REEntry *)entryForBox:(NSString *)box;
- (void)notifyPaidParticipationForBox:(NSString *)box;

@end

@implementation DY778RECoordinator

- (BOOL)commitToken:(DY778REToken)token proof:(DY778REProof)proof {
    if (!NSThread.isMainThread || !DY778RETokenValid(&_ledger,token)) return NO;
    if (!proof.priceConfirmed) return DY778RECommitClaim(&_ledger,token,proof,YES,1,CACurrentMediaTime());
    if (!proof.oneDiamond || !DY778Bool(@"redEnvelope.allowOneDiamond") || !_room.length || !_account.length ||
        ![_account isEqual:DY778CurrentAccountID()]) return NO;
    NSUserDefaults *prefs=DY778Preferences();
    NSString *scope=[NSString stringWithFormat:@"%@/%@",_account,_room];
    NSString *key=@"redEnvelope.oneDiamondReservations.v1";
    NSDictionary *stored=[prefs dictionaryForKey:key];
    if (stored[scope]) {
        _lease.failureDetail=@"本场已尝试 1 钻参与，不重复送票";
        return NO;
    }
    if (!DY778RECommitClaim(&_ledger,token,proof,YES,1,CACurrentMediaTime())) return NO;
    NSMutableDictionary *reservations=[stored mutableCopy] ?: [NSMutableDictionary new];
    NSTimeInterval now=NSDate.date.timeIntervalSince1970;
    for (NSString *k in reservations.allKeys) if ([reservations[k] isKindOfClass:NSNumber.class] &&
        now-[reservations[k] doubleValue]>30*86400) [reservations removeObjectForKey:k];
    reservations[scope]=@(now);
    [prefs setObject:reservations forKey:key];
    return YES;
}
+ (instancetype)shared { static DY778RECoordinator *c; static dispatch_once_t once; dispatch_once(&once,^{ c=[self new]; }); return c; }
- (instancetype)init {
    if (!(self=[super init])) return nil;
    _notifiedSkips=[NSMutableSet set]; _visitIDs=[NSMutableSet new]; _failureDetails=[NSMutableDictionary new];
    DY778REInit(&_ledger); _fragments=[NSHashTable weakObjectsHashTable]; _models=@{}; _order=@[];
    _stores=[NSHashTable weakObjectsHashTable]; _managers=[NSHashTable weakObjectsHashTable];
    _clockSamples=[NSMutableDictionary new]; _history=[NSMutableDictionary new]; _results=[NSMutableDictionary new]; _pageStates=[NSMutableDictionary new]; _conditionTexts=[NSMutableDictionary new]; _records=[NSMutableArray new];
    _recordObservations=[NSMutableDictionary new];
    _records=[DY778RERecentRecords([DY778Preferences() objectForKey:@"redEnvelope.records"],NSDate.date.timeIntervalSince1970) mutableCopy];
    _appActive=UIApplication.sharedApplication.applicationState==UIApplicationStateActive; _status=@"等待进入直播间";
    NSNotificationCenter *nc=NSNotificationCenter.defaultCenter;
    [nc addObserver:self selector:@selector(overlaysChanged:) name:DY778LiveOverlaysVisibilityDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(preferences:) name:DY778PreferencesChangedNotification object:nil];
    [nc addObserver:self selector:@selector(background:) name:UIApplicationWillResignActiveNotification object:nil];
    [nc addObserver:self selector:@selector(background:) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [nc addObserver:self selector:@selector(foreground:) name:UIApplicationDidBecomeActiveNotification object:nil];
    return self;
}

- (void)overlaysChanged:(NSNotification *)n {
    if (n.object==_host.viewIfLoaded) [self render];
}
- (void)preferences:(NSNotification *)n {
    DY778REMain(^{
        if (!DY778REAutomatic()) [self closeRoomQuiet];
        if (self.lease && !self.lease.submittedAt && !self.lease.resultOnly && ![self authorizedBox:self.lease.box]) {

            [self closeOwnedPanel]; self.lease.cancelled=YES; DY778REReleaseActiveForRefresh(&self->_ledger,CACurrentMediaTime());
        }
        [self refresh];
    });
}
- (void)background:(NSNotification *)n {
    DY778REMain(^{ self.appActive=NO; [self clearDiscovery]; [self cancel:DY778REAnonymous() ? DY778REReasonAnonymous : DY778REReasonBackground];
        [self.timer invalidate]; self.timer=nil; [self.card removeFromSuperview]; });
}
- (void)foreground:(NSNotification *)n { DY778REMain(^{ self.appActive=YES; [self refresh]; }); }
- (void)queueRefresh {
    if (!NSThread.isMainThread) { __weak typeof(self) weakSelf=self; DY778REMain(^{ [weakSelf queueRefresh]; }); return; }
    if (_refreshQueued) return; _refreshQueued=YES;
    __weak typeof(self) weakSelf=self;
    dispatch_async(dispatch_get_main_queue(),^{ weakSelf.refreshQueued=NO; [weakSelf refresh]; });
}
- (void)registerStore:(id)store {
    if (!NSThread.isMainThread) { __weak id weakStore=store; DY778REMain(^{ [self registerStore:weakStore]; }); return; }
    if (!store) return;
    [_stores addObject:store];
    if (!objc_getAssociatedObject(store,&DY778REStoreSessionKey)) objc_setAssociatedObject(store,&DY778REStoreSessionKey,[NSObject new],OBJC_ASSOCIATION_RETAIN);
    NSString *room=DY778RERoomID(DY778REModelValue(store,@"roomModel"));
    NSString *bound=objc_getAssociatedObject(store,&DY778RERoomKey);
    NSString *account=objc_getAssociatedObject(store,&DY778REAccountKey);
    if (![bound isEqual:room] || !account.length) {
        objc_setAssociatedObject(store,&DY778REAccountKey,DY778CurrentAccountID() ?: @"",OBJC_ASSOCIATION_COPY_NONATOMIC);
        objc_setAssociatedObject(store,&DY778RERoomKey,room,OBJC_ASSOCIATION_COPY_NONATOMIC);
        objc_setAssociatedObject(store,&DY778REStoreSessionKey,[NSObject new],OBJC_ASSOCIATION_RETAIN);
        objc_setAssociatedObject(store,&DY778REListKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(store,&DY778REFetchKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    id fragment=DY778REModelValue(store,@"reaction");
    Class cls=NSClassFromString(@"IESLiveRedEnvelopeFragment");
    if (cls && [fragment isKindOfClass:cls] && ![objc_getAssociatedObject(fragment,&DY778RERetiredKey) boolValue])
        [self registerFragment:fragment];
    [self queueRefresh];
}
- (void)receiveList:(id)values store:(id)store room:(NSString *)room account:(NSString *)account session:(id)session {
    if (![values isKindOfClass:NSArray.class] || [values count]>DY778RE_CAPACITY || !store || !room.length || !account.length) return;
    NSArray *snapshot=[values copy]; __weak id weakStore=store;
    DY778REMain(^{
        id current=weakStore;
        if (!current || !session || session!=objc_getAssociatedObject(current,&DY778REStoreSessionKey) || ![room isEqual:DY778RERoomID(DY778REModelValue(current,@"roomModel"))] ||
            ![account isEqual:DY778CurrentAccountID()] || ![account isEqual:objc_getAssociatedObject(current,&DY778REAccountKey)]) return;
        objc_setAssociatedObject(current,&DY778REListKey,@{@"room":room,@"account":account,@"models":snapshot,@"time":@(CACurrentMediaTime())},OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [self queueRefresh];
    });
}
- (void)clearDiscovery {
    _listToken=nil; _discoverySession=nil;
    DY778REDispose(_listDisposable); _listDisposable=nil; _listAPI=nil;
    _discoverySnapshot=nil; _discoveredIDs=nil; [_clockSamples removeAllObjects];
    _listLoaded=NO; _listIssue=nil; _listFailures=0; _nextListFetch=0; _discoveryDirty=NO;
}
- (void)registerManager:(id)manager reset:(BOOL)reset {
    if (!NSThread.isMainThread) { __weak id weakManager=manager; DY778REMain(^{ [self registerManager:weakManager reset:reset]; }); return; }
    if (!manager) return;
    [_managers addObject:manager];
    NSString *room=DY778RERoomID(DY778REModelValue(manager,@"roomModel"));
    NSString *bound=objc_getAssociatedObject(manager,&DY778RERoomKey);
    if (reset || ![bound isEqual:room] || ![objc_getAssociatedObject(manager,&DY778REAccountKey) length] ||
        !objc_getAssociatedObject(manager,&DY778REManagerSessionKey)) {
        objc_setAssociatedObject(manager,&DY778RERoomKey,room,OBJC_ASSOCIATION_COPY_NONATOMIC);
        objc_setAssociatedObject(manager,&DY778REAccountKey,DY778CurrentAccountID() ?: @"",OBJC_ASSOCIATION_COPY_NONATOMIC);
        objc_setAssociatedObject(manager,&DY778REManagerSessionKey,[NSObject new],OBJC_ASSOCIATION_RETAIN);
        objc_setAssociatedObject(manager,&DY778REManagerListKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(manager,&DY778REMountKey,@(CACurrentMediaTime()),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    DY778RecordHook(@"红包运行 / 新版房间服务",YES);
    [self queueRefresh];
}
- (void)receiveBackend:(id)response manager:(id)manager room:(NSString *)room account:(NSString *)account session:(id)session now:(long long)now {
    NSArray *models=DY778REListModels(response); if (!models || !room.length || !account.length || !session) return;
    __weak id weakManager=manager;
    DY778REMain(^{
        id current=weakManager;
        if (!current || session!=objc_getAssociatedObject(current,&DY778REManagerSessionKey) ||
            ![room isEqual:DY778RERoomID(DY778REModelValue(current,@"roomModel"))] ||
            ![account isEqual:DY778CurrentAccountID()] || ![account isEqual:objc_getAssociatedObject(current,&DY778REAccountKey)]) return;
        objc_setAssociatedObject(current,&DY778REManagerListKey,@{@"models":models,@"room":room,@"account":account,
            @"now":@(now),@"at":@(CACurrentMediaTime())},OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DY778RecordHook(@"红包运行 / 新版预加载列表",YES);
        [self queueRefresh];
    });
}
- (void)acceptDiscovery:(NSArray *)models now:(NSNumber *)now sampledAt:(double)sampledAt {
    if (!models) return;
    double at=CACurrentMediaTime();
    if (!isfinite(sampledAt) || sampledAt<0 || sampledAt>at || at-sampledAt>30) return;
    _discoverySnapshot=@{@"models":models,@"room":_room ?: @"",@"account":_account ?: @"",@"at":@(sampledAt)};
    _listLoaded=YES; _listIssue=nil; _listFailures=0;
    for (id model in models) {
        NSString *box=DY778REBoxID(model); double seconds=DY778REListRemaining(model,now);
        if (box && (_clockSamples[box] || _clockSamples.count<DY778RE_CAPACITY)) {
            if ([_clockSamples[box][@"drawClock"] boolValue]) continue;
            if (isfinite(seconds)) {
                NSDictionary *previous=_clockSamples[box];
                if (previous) seconds=MIN(seconds,MAX(0,[previous[@"seconds"] doubleValue]-(at-[previous[@"at"] doubleValue])));
                double deadline=at+seconds;
                if (previous) deadline=MIN(deadline,previous[@"deadline"] ? [previous[@"deadline"] doubleValue] : [previous[@"at"] doubleValue]+[previous[@"seconds"] doubleValue]);
                _clockSamples[box]=@{@"seconds":@(seconds),@"at":@(at),@"deadline":@(deadline)};
            }

        }
    }
    DY778RecordHook(@"红包运行 / 本房列表已接收",YES);
}
- (BOOL)canDiscover {
    return _hostActive && _appActive && DY778REHostVisible(_host) && [_room isEqual:DY778REHostRoom(_host)] &&
        _account.length && [_account isEqual:DY778CurrentAccountID()] && !DY778REAnonymous() &&
        !DY778LiveIdentityBlocksAutomation() && DY778Bool(@"redEnvelope.enabled") && !atomic_load(&DY778REStopped);
}
- (BOOL)acceptsListToken:(id)token session:(id)session room:(NSString *)room account:(NSString *)account {
    return token && token==_listToken && session==_discoverySession && [_room isEqual:room] &&
        [_account isEqual:account] && [self canDiscover];
}
- (void)finishList:(id)token failed:(BOOL)failed {
    if (_listToken!=token) return;
    _listToken=nil; DY778REDispose(_listDisposable); _listDisposable=nil; _listAPI=nil;
    if (failed) { _listFailures=MIN(_listFailures+1,12u); _listIssue=@"红包列表暂未更新，正在等待重试"; }
    _nextListFetch=DY778REDiscoveryNextFetch(CACurrentMediaTime(),_listRequestedAt,(unsigned)_listFailures,_discoveryDirty);
    [self queueRefresh];
}
- (void)refreshDiscovery {
    if (![self canDiscover]) {
        if (_discoverySession || _listToken) [self clearDiscovery];
        return;
    }
    if (!_discoverySession) _discoverySession=[NSObject new];
    id manager=nil; double newest=-1;
    for (id candidate in _managers.allObjects) {
        if (_account.length && ![objc_getAssociatedObject(candidate,&DY778REAccountKey) length]) [self registerManager:candidate reset:NO];
        if (![_room isEqual:DY778RERoomID(DY778REModelValue(candidate,@"roomModel"))] ||
            ![_account isEqual:objc_getAssociatedObject(candidate,&DY778REAccountKey)]) continue;
        double mounted=[objc_getAssociatedObject(candidate,&DY778REMountKey) doubleValue];
        if (mounted>newest) { newest=mounted; manager=candidate; }
    }
    _manager=manager;
    NSDictionary *cached=manager ? objc_getAssociatedObject(manager,&DY778REManagerListKey) : nil;
    double at=CACurrentMediaTime();
    if (cached && [_room isEqual:cached[@"room"]] && [_account isEqual:cached[@"account"]] &&
        at-[cached[@"at"] doubleValue]<15 && [cached[@"at"] doubleValue]>[_discoverySnapshot[@"at"] doubleValue]) {
        NSNumber *clock=[cached[@"now"] doubleValue]>0 ? @([cached[@"now"] doubleValue]+floor(MAX(0,at-[cached[@"at"] doubleValue])*1000)) : nil;
        [self acceptDiscovery:cached[@"models"] now:clock sampledAt:[cached[@"at"] doubleValue]];
        if (!_discoveryDirty) _nextListFetch=MAX(_nextListFetch,at+15);
    }
    if (_listToken) {
        if (at-_listRequestedAt>=10) [self finishList:_listToken failed:YES];
        return;
    }

    if ((_store && ![self modernSource]) || at<_nextListFetch || at-_boundAt<1.5) return;
    id api=nil; Class di=NSClassFromString(@"IESLiveDIManager");
    Protocol *protocol=NSProtocolFromString(@"IESLiveRevenuePlayRedEnvelopeAPI");
    if (manager && protocol && DY778RECan(di,@"objectforProtocol:protocolName:withContextAtttacher:","@","@@@")) {
        @try { api=((id(*)(id,SEL,id,id,id))objc_msgSend)(di,
            NSSelectorFromString(@"objectforProtocol:protocolName:withContextAtttacher:"),protocol,@"IESLiveRevenuePlayRedEnvelopeAPI",manager); }
        @catch (__unused NSException *e) {}
    }

    if (!api) api=[NSClassFromString(@"IESLiveRevenuePlayRedEnvelopeAPIImpl") new];
    if (!DY778RECan(api,@"fetchAllRedEnvelopesWithRoomId:","@","@")) { _listIssue=@"当前版本暂时无法读取红包列表"; _listFailures=MIN(_listFailures+1,12u); _nextListFetch=at+60; return; }
    id token=[NSObject new], session=_discoverySession;
    NSString *room=[_room copy], *account=[_account copy];
    _listToken=token; _listRequestedAt=at; _listAPI=api; _nextListFetch=at+15; _discoveryDirty=NO;
    __weak typeof(self) weakSelf=self;
    @try {
        id signal=((id(*)(id,SEL,id))objc_msgSend)(api,NSSelectorFromString(@"fetchAllRedEnvelopesWithRoomId:"),room);
        if (!DY778RECan(signal,@"subscribeNext:error:completed:","@","@@@")) { [self finishList:token failed:YES]; return; }
        void (^next)(id)=[^(id value) {
            NSArray *models=DY778REListModels(value);
            DY778REMain(^{ DY778RECoordinator *c=weakSelf;
                if (![c acceptsListToken:token session:session room:room account:account]) return;
                if (!models) { [c finishList:token failed:YES]; return; }
                [c acceptDiscovery:models now:nil sampledAt:CACurrentMediaTime()]; [c finishList:token failed:NO];
            });
        } copy];
        void (^error)(id)=[^(__unused id value) { DY778REMain(^{
            DY778RECoordinator *c=weakSelf;
            if ([c acceptsListToken:token session:session room:room account:account]) [c finishList:token failed:YES];
        }); } copy];
        dispatch_block_t completed=[^{ DY778REMain(^{
            DY778RECoordinator *c=weakSelf;
            if ([c acceptsListToken:token session:session room:room account:account]) [c finishList:token failed:YES];
        }); } copy];
        id disposable=((id(*)(id,SEL,id,id,id))objc_msgSend)(signal,NSSelectorFromString(@"subscribeNext:error:completed:"),next,error,completed);
        if (_listToken==token) _listDisposable=disposable; else DY778REDispose(disposable);
    } @catch (__unused NSException *e) { [self finishList:token failed:YES]; }
}
- (double)remainingForModel:(id)model {
    NSString *box=DY778REBoxID(model); NSDictionary *sample=_clockSamples[box ?: @""];
    if (sample && ![_liveIDs containsObject:box]) return MAX(0,[sample[@"seconds"] doubleValue]-(CACurrentMediaTime()-[sample[@"at"] doubleValue]));
    return DY778RESeconds(model);
}
- (NSArray *)quietSeedModelsForBox:(NSString *)box remaining:(NSDictionary **)remaining {

    if (remaining) *remaining=@{};
    if (![self freshDiscovery] || ![_discoveredIDs containsObject:box]) return @[];
    NSArray *snapshot=_discoverySnapshot[@"models"];
    if (![snapshot isKindOfClass:NSArray.class] || snapshot.count>DY778RE_CAPACITY) return @[];
    NSMutableDictionary *fresh=[NSMutableDictionary new];
    for (id model in snapshot) {
        NSString *identifier=DY778REUIIdentifier(DY778REBoxID(model));
        if (identifier && [_discoveredIDs containsObject:identifier]) fresh[identifier]=model;
    }
    if (!fresh[box]) return @[];
    NSMutableArray *ordered=[NSMutableArray arrayWithObject:box], *models=[NSMutableArray new];
    for (NSString *identifier in _order) {
        if (ordered.count>=10) break;
        if (fresh[identifier] && ![ordered containsObject:identifier]) [ordered addObject:identifier];
    }
    for (NSString *identifier in ordered) [models addObject:fresh[identifier]];
    return [models copy];
}
- (void)discoverHost {
    if (_hostActive) return;
    Class cls=NSClassFromString(@"IESLiveAudienceViewController"); if (!cls) return;
    UIViewController *found=nil;
    for (UIViewController *vc in DY778REControllers(DY778ActiveWindow())) {
        if ([vc isKindOfClass:cls] && ![objc_getAssociatedObject(vc,&DY778REHostInactiveKey) boolValue] && DY778REHostVisible(vc) && DY778REHostRoom(vc)) {
            if (found) return; found=vc;
        }
    }
    if (found) [self enter:found];
}
- (void)enter:(id)host {
    if (![host isKindOfClass:UIViewController.class] || !DY778REHostVisible(host)) return;
    NSString *room=DY778REHostRoom(host);
    if (!room.length || !DY778LiveToolsOwnerIsCurrent(host,room)) return;
    if (_host!=host || ![_room isEqual:room] || _visitEnded) {
        _officialController=nil; _manualOpenUntil=0; [self closeRoomQuiet];
        ++_visitGeneration; _ledger.visitPause=DY778REReasonNone; [_failureDetails removeAllObjects];
        [_visitIDs removeAllObjects]; _lastProgressNotice=nil;
        [self cancel:DY778REReasonContext]; [self clearDiscovery]; _manager=nil; _fragment=nil; _store=nil; _models=@{}; _order=@[]; _selectedID=nil; [_conditionTexts removeAllObjects]; _boundAt=CACurrentMediaTime();
    }
    objc_setAssociatedObject(host,&DY778REHostInactiveKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    _host=host; _room=room; _hostActive=YES; _visitEnded=NO; [self refresh];
}
- (void)leave:(id)host {
    if (_host!=host) return;
    _officialController=nil; [self closeRoomQuiet];
    _visitEnded=YES;
    if (_manager) {
        objc_setAssociatedObject(_manager,&DY778REManagerSessionKey,[NSObject new],OBJC_ASSOCIATION_RETAIN);
        objc_setAssociatedObject(_manager,&DY778REManagerListKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (_store) {
        objc_setAssociatedObject(_store,&DY778REStoreSessionKey,[NSObject new],OBJC_ASSOCIATION_RETAIN);
        objc_setAssociatedObject(_store,&DY778REListKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    objc_setAssociatedObject(host,&DY778REHostInactiveKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    _hostActive=NO; [self clearDiscovery]; [self updateEntranceTouchObserver];
    [self.panel dismissViewControllerAnimated:NO completion:nil]; self.panel=nil;
    [self cancel:DY778REAnonymous() ? DY778REReasonAnonymous : DY778REReasonContext];
    [self.timer invalidate]; _timer=nil; [_card removeFromSuperview]; _fragment=nil;
    _models=@{}; _order=@[]; _selectedID=nil; [_conditionTexts removeAllObjects];
}
- (void)suspend:(id)host {
    if (_host!=host) return;
    BOOL ended=_visitEnded; [self leave:host]; _visitEnded=ended;

}
- (void)registerFragment:(id)fragment {
    if (!NSThread.isMainThread) { __weak id weakFragment=fragment; DY778REMain(^{ if (weakFragment) [self registerFragment:weakFragment]; }); return; }
    if (!fragment) return;
    [_fragments addObject:fragment]; objc_setAssociatedObject(fragment,&DY778RERetiredKey,@NO,OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    if (![objc_getAssociatedObject(fragment,&DY778REAccountKey) length] ||
        ![objc_getAssociatedObject(fragment,&DY778RERoomKey) isEqual:DY778REFragmentRoom(fragment)])
        objc_setAssociatedObject(fragment,&DY778REAccountKey,DY778REID(DY778CurrentAccountID()) ?: @"",OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(fragment,&DY778RERoomKey,DY778REFragmentRoom(fragment),OBJC_ASSOCIATION_COPY_NONATOMIC);
    if (!objc_getAssociatedObject(fragment,&DY778REMountKey))
        objc_setAssociatedObject(fragment,&DY778REMountKey,@(CACurrentMediaTime()),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    id store=DY778REModelValue(fragment,@"store");
    if (store) {
        [_stores addObject:store];
        NSString *room=DY778REFragmentRoom(fragment);
        if (![objc_getAssociatedObject(store,&DY778REAccountKey) length] || ![objc_getAssociatedObject(store,&DY778RERoomKey) isEqual:room]) {
            objc_setAssociatedObject(store,&DY778REAccountKey,objc_getAssociatedObject(fragment,&DY778REAccountKey),OBJC_ASSOCIATION_COPY_NONATOMIC);
            objc_setAssociatedObject(store,&DY778RERoomKey,room,OBJC_ASSOCIATION_COPY_NONATOMIC);
            objc_setAssociatedObject(store,&DY778REStoreSessionKey,[NSObject new],OBJC_ASSOCIATION_RETAIN);
            objc_setAssociatedObject(store,&DY778REListKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(store,&DY778REFetchKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    if (!_hostActive) [self discoverHost]; [self queueRefresh];
}
- (void)unregisterFragment:(id)fragment {
    if (!NSThread.isMainThread) { DY778REMain(^{ [self unregisterFragment:fragment]; }); return; }
    objc_setAssociatedObject(fragment,&DY778RERetiredKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC); [_fragments removeObject:fragment];
    id store=DY778REModelValue(fragment,@"store"); objc_setAssociatedObject(store,&DY778REStoreSessionKey,nil,OBJC_ASSOCIATION_RETAIN);
    DY778RELease *ticket=objc_getAssociatedObject(fragment,&DY778RETicketKey); ticket.cancelled=YES;
    if (_fragment==fragment) {
        if (![self modernSource]) { [self cancel:DY778REReasonContext]; _models=@{}; _order=@[]; [_conditionTexts removeAllObjects]; }
        _fragment=nil; [self render];
    }
}
- (void)selectFragment {
    id found=nil; double newest=-1;
    for (id fragment in _fragments.allObjects) {
        if (![objc_getAssociatedObject(fragment,&DY778REAccountKey) length] && _account.length &&
            [DY778REFragmentRoom(fragment) isEqual:_room])
            objc_setAssociatedObject(fragment,&DY778REAccountKey,_account,OBJC_ASSOCIATION_COPY_NONATOMIC);
        if ([objc_getAssociatedObject(fragment,&DY778RERetiredKey) boolValue] || ![DY778REFragmentRoom(fragment) isEqual:_room] ||
            ![objc_getAssociatedObject(fragment,&DY778REAccountKey) isEqual:_account]) continue;
        double mounted=[objc_getAssociatedObject(fragment,&DY778REMountKey) doubleValue];
        if (mounted>newest || (mounted==newest && fragment==_fragment)) { found=fragment; newest=mounted; }
    }
    if (_fragment!=found) {
        if (![self modernSource]) { [self cancel:DY778REReasonContext]; _models=@{}; _order=@[]; _selectedID=nil; [_conditionTexts removeAllObjects]; }
        _fragment=found;
    }
    _store=DY778REModelValue(found,@"store");
    if (!_store) for (id store in _stores.allObjects) {
        if (![objc_getAssociatedObject(DY778REModelValue(store,@"reaction"),&DY778RERetiredKey) boolValue] &&
            [DY778RERoomID(DY778REModelValue(store,@"roomModel")) isEqual:_room] &&
            [objc_getAssociatedObject(store,&DY778REAccountKey) isEqual:_account]) { _store=store; break; }
    }
}
- (BOOL)freshDiscovery {
    double age=CACurrentMediaTime()-[_discoverySnapshot[@"at"] doubleValue];
    return _discoverySnapshot && [_discoverySnapshot[@"room"] isEqual:_room] &&
        [_discoverySnapshot[@"account"] isEqual:_account] && age>=0 && age<=30;
}
- (BOOL)modernSource {
    return _manager && [_room isEqual:DY778RERoomID(DY778REModelValue(_manager,@"roomModel"))] &&
        [_account isEqual:objc_getAssociatedObject(_manager,&DY778REAccountKey)] &&
        objc_getAssociatedObject(_manager,&DY778REManagerSessionKey)!=nil;
}
- (BOOL)nativeEntranceAttached {
    if (![self canDiscover]) return NO;
    id owner=[self modernSource] ? _manager : _fragment;
    UIView *view=DY778REModelValue(owner,@"smallRedEnvelopeView");
    if (![view isKindOfClass:UIView.class] || view.window!=_host.viewIfLoaded.window ||
        ![view isDescendantOfView:_host.viewIfLoaded]) return NO;
    if ([self modernSource]) {

        id item=DY778REModelValue(owner,@"shortTouchItem");
        if (DY778REModelValue(item,@"view")!=view) return NO;

        Class cellClass=NSClassFromString(@"IESLiveShortTouchActionCell");
        for (UIView *v=view.superview; v && v!=_host.viewIfLoaded; v=v.superview) {
            if (cellClass && [v isKindOfClass:cellClass]) {
                if (![v isKindOfClass:UITableViewCell.class] || DY778REModelValue(v,@"item")!=item ||
                    ![view isDescendantOfView:((UITableViewCell *)v).contentView]) return NO;
                break;
            }
        }
    }
    return YES;
}
- (BOOL)nativeEntranceAvailable {
    if (![self nativeEntranceAttached]) return NO;
    id owner=[self modernSource] ? _manager : _fragment;
    UIView *view=DY778REModelValue(owner,@"smallRedEnvelopeView");
    if (!DY778REVisible(view,_host.viewIfLoaded)) return NO;
    Class cellClass=NSClassFromString(@"IESLiveShortTouchActionCell");
    for (UIView *v=view.superview; v && v!=_host.viewIfLoaded; v=v.superview) {
        if (cellClass && [v isKindOfClass:cellClass]) {
            UITableView *table=nil;
            for (UIView *parent=v.superview; parent && parent!=_host.viewIfLoaded; parent=parent.superview)
                if ([parent isKindOfClass:UITableView.class]) { table=(UITableView *)parent; break; }
            if (!table || ![table.visibleCells containsObject:(UITableViewCell *)v]) return NO;
            break;
        }
    }
    Class lynx=NSClassFromString(@"IESLiveRedEnvelopeLynxBaseView");
    if (lynx && [view isKindOfClass:lynx]) {
        UIView *content=DY778REModelValue(view,@"hybridContainer");

        if (![content isKindOfClass:UIView.class] || !DY778REVisible(content,view)) return NO;
    }
    return YES;
}
- (void)updateEntranceTouchObserver {
    id owner=[self modernSource] ? _manager : _fragment;
    UIView *view=[self nativeEntranceAttached] ? DY778REModelValue(owner,@"smallRedEnvelopeView") : nil;
    if (_entranceTouchObserver.view==view) return;
    [_entranceTouchObserver.view removeGestureRecognizer:_entranceTouchObserver]; _entranceTouchObserver=nil;
    if (!view) return;
    DY778REPanelTouchObserver *observer=[DY778REPanelTouchObserver new];
    observer.cancelsTouchesInView=NO; observer.delaysTouchesBegan=NO; observer.delaysTouchesEnded=NO;
    __weak typeof(self) weakSelf=self; __weak UIView *weakView=view;
    observer.touched=^{
        DY778RECoordinator *c=weakSelf;
        if (!c || c.callingOpen || c.entranceTouchObserver.view!=weakView || ![c nativeEntranceAttached]) return;
        id current=[c modernSource] ? c.manager : c.fragment;
        if (DY778REModelValue(current,@"smallRedEnvelopeView")!=weakView) return;
        if ([c modernSource]) [c modernOpenedManually:current]; else [c manualOpen:current];
    };
    _entranceTouchObserver=observer; [view addGestureRecognizer:observer];
}
- (BOOL)currentBox:(NSString *)box {
    if (!box.length || !_models[box]) return NO;
    BOOL modern=[self modernSource];
    DY778REPageState page=[_pageStates[box] integerValue];
    id info=DY778REModelValue(_models[box],@"info");
    double now=CACurrentMediaTime(); NSDictionary *clock=_clockSamples[box];
    BOOL deadlineKnown=clock[@"deadline"]!=nil; double deadline=[clock[@"deadline"] doubleValue];
    BOOL terminal=_results[box]!=nil || page==DY778REPageWon || page==DY778REPageMissed || page==DY778REPageEmpty ||
        [DY778REModelFlag(info,@"isTimeOut") boolValue] || [DY778REModelFlag(info,@"isConsumed") boolValue];
    for (size_t i=0;i<_ledger.count;i++) {
        DY778REEntry *e=&_ledger.entries[i];
        if (DY778REInContext(&_ledger,e) && !strcmp(e->box,box.UTF8String)) {
            if (e->reason==DY778REReasonExpired) terminal=YES;
            if (e->deadlineSet && (e->drawClockKnown || !deadlineKnown)) { deadlineKnown=YES; deadline=e->deadline; }
        }
    }
    DY778REAvailability a={.currentSource=![self baseGate],
        .currentMember=modern ? [_discoveredIDs containsObject:box] : [_liveIDs containsObject:box], .terminal=terminal,
        .now=now, .sampledAt=modern ? [_discoverySnapshot[@"at"] doubleValue] : now,
        .deadlineKnown=deadlineKnown, .deadline=deadline};
    return (!modern || [self freshDiscovery]) && DY778RECurrentBox(a);
}
- (BOOL)boxAvailable:(NSString *)box {
    return [self currentBox:box] && [self nativeEntranceAvailable];
}
- (BOOL)leaseBoxAvailable:(DY778RELease *)lease {
    if (![self matches:lease] || ![self currentBox:lease.box] || ![self nativeEntranceAttached]) return NO;
    if ([self nativeEntranceAvailable]) return YES;

    UIView *view=lease.quiet.controller.viewIfLoaded;
    return lease.delivered && [lease.quiet ownsView:view];
}
- (void)entranceRemoved:(id)manager {
    if (!NSThread.isMainThread) { __weak id weakManager=manager; DY778REMain(^{ [self entranceRemoved:weakManager]; }); return; }
    objc_setAssociatedObject(manager,&DY778REManagerListKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (manager==_manager) {

        [self clearDiscovery]; _discoveredIDs=[NSSet set];
        if (_lease && !_lease.submittedAt) { [self closeOwnedPanel]; _lease.cancelled=YES; DY778REReleaseActiveForRefresh(&_ledger,CACurrentMediaTime()); }
        [self render];
    }
    [self queueRefresh];
}
- (void)nativeBoxChanged:(id)manager {
    if (!NSThread.isMainThread) {
        __weak id weakManager=manager;
        id session=manager ? objc_getAssociatedObject(manager,&DY778REManagerSessionKey) : nil;
        DY778REMain(^{
            id current=weakManager;
            if (current && session && session==objc_getAssociatedObject(current,&DY778REManagerSessionKey)) [self nativeBoxChanged:current];
        }); return;
    }
    if (!manager || manager!=_manager || ![_room isEqual:DY778RERoomID(DY778REModelValue(manager,@"roomModel"))] ||
        ![_account isEqual:objc_getAssociatedObject(manager,&DY778REAccountKey)] || ![self canDiscover]) return;
    _discoveryDirty=YES; _listFailures=0;
    _nextListFetch=DY778REDiscoveryNextFetch(CACurrentMediaTime(),_listRequestedAt,0,YES);
    [self queueRefresh];
}
- (BOOL)authorizedBox:(NSString *)box {
    if (!box.length || !DY778REAutomatic()) return NO;
    DY778TaskTiming timing=DY778TimingFor(@"redEnvelope");
    if (timing.mode==DY778TaskImmediate) return YES;
    DY778REEntry *entry=[self entryForBox:box];
    if (!entry) return NO;
    double now=CACurrentMediaTime();
    return DY778TaskWait(timing,DY778RERemaining(entry,now),_boundAt>0 ? now-_boundAt : -1)==0;
}
- (int)nextActionIndex:(double)now {
    int chosen=-1;
    for (size_t i=0;i<_ledger.count;i++) {
        DY778REEntry *e=&_ledger.entries[i]; NSString *box=[NSString stringWithUTF8String:e->box];
        if (!DY778REInContext(&_ledger,e) || !e->present || DY778RETerminal(e->state) ||
            !DY778RETimeReady(e,now) || e->opens>=DY778RE_MAX_OPENS || now<e->nextOpenAt ||
            DY778REHardVeto(e->proof.veto) || ![self authorizedBox:box] || !([self boxAvailable:box] || ([self roomQuietReady] && [self nativeEntranceAttached] && [self currentBox:box]))) continue;
        if (chosen<0 || e->deadline<_ledger.entries[chosen].deadline) chosen=(int)i;
    }
    return chosen;
}
- (id)modernPanelFor:(DY778RELease *)lease {
    if (!lease.modern || ![self matches:lease] || !lease.delivered || !lease.quiet) return nil;
    UIViewController *controller=lease.quiet.controller;
    if (![lease.quiet ownsView:controller.viewIfLoaded] ||
        !DY778REBusinessPanel(controller,lease.room,lease.resultOnly ? [NSSet setWithArray:_models.allKeys] : _discoveredIDs)) return nil;
    lease.container=controller; _ownedPanel=controller; return controller;
}
- (void)modernOpenedManually:(id)manager {
    if (_callingOpen || !manager || manager!=_manager || ![self modernSource]) return;
    [self closeRoomQuiet]; _officialCandidate=nil; _officialTouchAt=CACurrentMediaTime(); _manualOpenUntil=_officialTouchAt+8;

    [self closeOwnedPanel]; DY778REYieldForDetails(&_ledger,CACurrentMediaTime()); DY778REQuietManualTakeover(); _lease.cancelled=YES;

    if (_fragment) objc_setAssociatedObject(_fragment,&DY778RETicketKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (void)notifyResultForBox:(NSString *)box status:(NSString *)status {
    NSString *message=[status isEqual:@"won"] ? @"本次红包已中奖，可在参与记录中查看" :
        [status isEqual:@"missed"] ? @"本次红包未中奖" : [status isEqual:@"ended"] ? @"红包已抢光或已结束" : nil;
    if (!message || ![self canDiscover] || !DY778Bool(@"redEnvelope.notifyResult")) return;
    NSString *key=[NSString stringWithFormat:@"result/%@/%@/%@",_account,_room,box];
    if ([_notifiedSkips containsObject:key] || _notifiedSkips.count>=DY778RE_CAPACITY*4) return;
    [_notifiedSkips addObject:key];
    NSUInteger visit=_visitGeneration; NSString *room=[_room copy], *account=[_account copy]; __weak typeof(self) weakSelf=self;
    DY778EnqueueLiveToast([NSString stringWithFormat:@"%lu/%@",(unsigned long)visit,key],@"redEnvelopeResult",message,[status isEqual:@"won"],_host.viewIfLoaded.window,^BOOL {
        return weakSelf.visitGeneration==visit && DY778Bool(@"redEnvelope.notifyResult") && [weakSelf canDiscover] && [weakSelf.room isEqual:room] && [weakSelf.account isEqual:account];
    },nil);
}
- (void)notifyPaidParticipationForBox:(NSString *)box {
    if (!box.length || ![self canDiscover] || !DY778Bool(@"redEnvelope.notifyResult")) return;
    DY778REEntry *entry=[self entryForBox:box]; NSDictionary *receipt=_results[box];
    BOOL verified=NO;
    NSString *message=DY778RECostNotice(entry,receipt,&verified);
    if (!message) return;
    NSString *paid=[NSString stringWithFormat:@"paid/%@/%@/%@",_account,_room,box];
    NSString *key=verified ? paid : [@"price/" stringByAppendingString:paid];
    if ([_notifiedSkips containsObject:paid] || [_notifiedSkips containsObject:key] || _notifiedSkips.count>=DY778RE_CAPACITY*5) return;
    [_notifiedSkips addObject:key];

    if (entry->participationConfirmed) {
        NSDictionary *counts=[self progressCounts];
        _lastProgressNotice=[NSString stringWithFormat:@"%@/%@",counts[@"grabbed"],counts[@"conditional"]];
    }
    NSUInteger visit=_visitGeneration; NSString *room=[_room copy], *account=[_account copy];
    __weak typeof(self) weakSelf=self;
    DY778EnqueueLiveToast([NSString stringWithFormat:@"%lu/%@",(unsigned long)visit,key],@"redEnvelopePaid",message,YES,_host.viewIfLoaded.window,^BOOL {
        return (verified || ![weakSelf.notifiedSkips containsObject:paid]) && DY778Bool(@"redEnvelope.notifyResult") && weakSelf.visitGeneration==visit && [weakSelf canDiscover] &&
            [weakSelf.room isEqual:room] && [weakSelf.account isEqual:account];
    },nil);
}
- (void)rememberRecord:(NSString *)box status:(NSString *)status result:(NSDictionary *)result {
    if (!box.length || !status.length || !_account.length || !_room.length) return;
    NSTimeInterval now=NSDate.date.timeIntervalSince1970;
    NSString *recordKey=[NSString stringWithFormat:@"%@/%@/%@",_account,_room,box];
    NSUInteger found=NSNotFound;
    for (NSUInteger i=0;i<_records.count;i++) {
        NSDictionary *record=_records[i];
        if ([record[@"account"] isEqual:_account] && [record[@"room"] isEqual:_room] && [record[@"box"] isEqual:box]) { found=i; break; }
    }
    NSDictionary *previous=found==NSNotFound ? _recordObservations[recordKey] : _records[found];
    id model=_models[box];
    NSString *title=DY778REString(DY778REModelValue(model,@"title"));
    if (!title.length) title=DY778REString(DY778REModelValue(DY778REModelValue(model,@"meta"),@"titleDesc"));
    id roomModel=DY778LiveRoomValue(_host,@"room");
    roomModel=DY778LiveRoomValue(roomModel,@"roomModel") ?: roomModel;
    if (![DY778RERoomID(roomModel) isEqual:_room]) roomModel=DY778LiveRoomValue(_manager ?: _store,@"roomModel");
    NSString *roomTitle=DY778REString(DY778REModelValue(roomModel,@"title"));
    NSMutableDictionary *candidate=[NSMutableDictionary dictionaryWithDictionary:result ?: @{}];
    candidate[@"account"]=_account; candidate[@"room"]=_room; candidate[@"box"]=box; candidate[@"status"]=status;
    candidate[@"title"]=title.length ? title : previous[@"title"] ?: @"红包";
    candidate[@"roomTitle"]=roomTitle.length ? roomTitle : previous[@"roomTitle"] ?: @"直播间";
    if (_conditionTexts[box]) candidate[@"condition"]=_conditionTexts[box];
    NSDictionary *updated=DY778REMergeRecord(previous,candidate,now);
    if (!updated || [updated isEqualToDictionary:previous]) return;

    if (_recordObservations.count>=DY778RE_CAPACITY && !_recordObservations[recordKey]) [_recordObservations removeAllObjects];
    _recordObservations[recordKey]=updated;
    if (found!=NSNotFound) [_records removeObjectAtIndex:found];
    [_records insertObject:updated atIndex:0];
    _records=[DY778RERecentRecords(_records,now) mutableCopy];
    [DY778Preferences() setObject:[_records copy] forKey:@"redEnvelope.records"];
    [self notifyResultForBox:box status:updated[@"status"]];
}
- (DY778REEntry *)entryForBox:(NSString *)box {
    if (!box.length) return NULL;
    for (size_t i=0;i<_ledger.count;i++) if (DY778REInContext(&_ledger,&_ledger.entries[i]) &&
        !strcmp(_ledger.entries[i].box,box.UTF8String)) return &_ledger.entries[i];
    return NULL;
}
- (void)observePage:(DY778REModernPage *)page box:(NSString *)box {
    if (!box.length || !page.identified || !page.visible || !page.scan.complete || [self baseGate]) return;
    if (page.scan.conditionText.length && ![_conditionTexts[box] containsString:page.scan.conditionText])
        _conditionTexts[box]=page.scan.conditionText;
    DY778REEntry *entry=[self entryForBox:box];
    BOOL sent=entry && entry->eventSent;
    double now=CACurrentMediaTime();
    NSUInteger claimMarkers=MAX(page.scan.targets.count,page.scan.labelCount);
    BOOL newlyConfirmed=DY778REConfirmParticipation(entry,page.state,claimMarkers,now);
    if (!DY778REPageStateIsDecisive(page.state,claimMarkers,sent) ||
        (page.state==DY778REPageWaiting && (!entry || !entry->participationConfirmed))) return;
    _pageStates[box]=@(page.state);
    NSString *status=page.state==DY778REPageWon ? @"won" : page.state==DY778REPageMissed ? @"missed" : page.state==DY778REPageEmpty ? @"ended" : @"pageWaiting";
    NSString *text=DY778REPageStatusText(page.state);
    [self rememberRecord:box status:status result:@{@"statusText":text}];
    if (entry) {
        if (page.state==DY778REPageWaiting) {
            if (!page.waitsForClaim && isfinite(page.countdown) && page.countdown>=0 && page.countdown<=86400) {
                double deadline=now+page.countdown;
                if (!entry->drawClockKnown || deadline<entry->deadline) entry->deadline=deadline;
                entry->drawClockKnown=entry->clockKnown=entry->deadlineSet=true;
                _clockSamples[box]=@{@"seconds":@(MAX(0,entry->deadline-now)),@"at":@(now),@"deadline":@(entry->deadline),@"drawClock":@YES};
            }
            entry->pageWaiting=true; entry->state=DY778RESubmitted;
        } else {
            entry->pageWaiting=false;
            if (!entry->claims) { entry->state=DY778RESkipped; entry->reason=DY778REReasonExpired; }
        }
    }
    if (newlyConfirmed) { DY778REHaptic(); [self notifyPaidParticipationForBox:box]; [self notifyProgress]; }
}
- (void)recordPage:(DY778REModernPage *)page lease:(DY778RELease *)lease {
    if ([self matches:lease]) [self observePage:page box:lease.box];
}
- (void)navigateResultPage:(DY778REModernPage *)page lease:(DY778RELease *)lease {
    id pager=DY778REModelValue(page.swiper,@"pagerView");
    if (!lease.switchedPage && page.swiper && ![DY778REModelFlag(pager,@"tracking") boolValue] &&
        ![DY778REModelFlag(pager,@"dragging") boolValue] && ![DY778REModelFlag(pager,@"decelerating") boolValue] &&
        DY778RECan(page.swiper,@"setCurrentIndexWithoutAnimation:","v","q")) {
        lease.switchedPage=YES;
        ((void(*)(id,SEL,long long))objc_msgSend)(page.swiper,NSSelectorFromString(@"setCurrentIndexWithoutAnimation:"),(long long)page.index);
    }
}
- (DY778REModernPage *)readPageForLease:(DY778RELease *)lease view:(UIView *)view knownIDs:(NSSet *)ids {
    WKWebView *web=DY778REFindWebView(view);
    if (!web) return DY778REReadModernPage(view,lease.box,lease.room,ids,YES);
    double now=CACurrentMediaTime();
    DY778REWebPage *cached=lease.webPage;
    BOOL needsRead=!cached || cached.webView!=web || !cached.identified || !cached.complete ||
        now-lease.webPageAt>1.5 || lease.submittedAt>0;

    if (needsRead && !lease.webReadPending && now-lease.webReadAt>=.4 && [lease.quiet ownsView:web]) {
        lease.webReadPending=YES; lease.webReadAt=now;
        __weak typeof(self) weakSelf=self; __weak DY778RELease *weakLease=lease;
        DY778REReadWebPage(web,lease.box,lease.room,^(DY778REWebPage *snapshot) {
            DY778RELease *current=weakLease; current.webReadPending=NO;
            DY778RECoordinator *c=weakSelf;
            if (!c || !current || c.lease!=current || ![c matches:current] ||
                ![current.quiet ownsView:snapshot.webView]) { DY778RECancelWebPage(snapshot); return; }
            current.webPage=snapshot; current.webPageAt=CACurrentMediaTime();
        });
    }
    DY778REModernPage *page=[DY778REModernPage new]; page.countdown=NAN;
    DY778REWebPage *snapshot=lease.webPage;
    if (!snapshot || snapshot.webView!=web || now-lease.webPageAt>1.5 || ![snapshot.box isEqual:lease.box] ||
        ![snapshot.room isEqual:lease.room] || ![lease.quiet ownsView:web]) return page;
    page.webPage=snapshot; page.card=web; page.identified=snapshot.identified;
    page.visible=YES; page.state=DY778REReadPageState(snapshot.text);
    if (snapshot.errorText.length) page.state=DY778REPageError;
    BOOL untilClaim=NO; page.countdown=DY778REPageCountdown(snapshot.text,&untilClaim); page.waitsForClaim=untilClaim;
    DY778REScan *scan=[DY778REScan new]; scan.targets=[NSMutableArray new]; scan.complete=snapshot.complete;
    for (NSString *text in snapshot.texts) DY778REVisibleLabel(scan,DY778REText(text));
    DY778REScanText(scan,snapshot.conditionText);
    if (snapshot.blocked && !scan.proof.veto) { DY778REProof p=scan.proof; p.veto=DY778REReasonUnknown; scan.proof=p; }
    if (snapshot.targets==1 && !snapshot.blocked) {
        DY778RETarget *target=[DY778RETarget new]; target.view=web; [scan.targets addObject:target];
    }
    DY778REFinalizeScan(scan); page.scan=scan; return page;
}
- (void)notifySubmitted:(DY778RELease *)lease {
    if (![self matches:lease] || ![self canDiscover]) return;
    if (_visitIDs.count<DY778RE_CAPACITY) [_visitIDs addObject:lease.box];
    [self rememberRecord:lease.box status:@"submitted" result:@{@"statusText":@"正在确认红包参与状态"}];
}
- (void)claimWebPage:(DY778REModernPage *)page lease:(DY778RELease *)lease {
    if ([self actionGate] || ![self matches:lease] || ![self leaseBoxAvailable:lease] || ![self authorizedBox:lease.box] ||
        page.webPage!=lease.webPage || !page.identified || !page.visible || !page.scan.complete || page.scan.failed ||
        page.webPage.blocked || page.webPage.targets!=1 || CACurrentMediaTime()-lease.webPageAt>1.5 ||
        ![lease.quiet ownsView:page.webPage.webView]) return;
    NSNumber *requirement=DY778REModelFlag(_models[lease.box],@"rushCondition");
    if (requirement && requirement.doubleValue!=0 && !DY778RETicketFree(page.scan) && !DY778RELiveProof(page.scan).priceConfirmed) return;
    if (!lease.modern && ![self nativeReady:_models[lease.box]]) return;
    DY778REProof modelProof=lease.modern ? DY778REModernModelProof(_models[lease.box]) : DY778REModelProof(_models[lease.box]);
    DY778REProof proof=DY778RECurrentProof(modelProof,page.scan);
    if (![self commitToken:lease.token proof:proof]) return;
    if (proof.priceConfirmed) { lease.paidCard=page.card; lease.paidWeb=page.webPage; }
    lease.submittedAt=CACurrentMediaTime();
    __weak typeof(self) weakSelf=self; __weak DY778RELease *weakLease=lease;
    DY778REClaimWebPage(page.webPage,^(BOOL delivered) {
        DY778RECoordinator *c=weakSelf; DY778RELease *current=weakLease;
        if (!c || !current || c.lease!=current || ![c matches:current]) return;
        if (delivered) { c->_ledger.entries[current.token.index].eventSent=true; DY778RecordHook(@"红包运行 / 网页参与事件已投递",YES); [c notifySubmitted:current]; }
        else {
            [c rememberRecord:current.box status:@"submitted" result:@{@"statusText":@"本次抢红包未确认，可查看官方红包"}];
            [c finish:DY778REReasonButton retry:NO];
        }
    });
}
- (BOOL)roomQuietReady {
    return _roomQuiet && !_roomQuiet.stopped && [_roomQuiet ownsView:_roomQuiet.controller.viewIfLoaded];
}
- (void)closeRoomQuiet {
    DY778REQuietSession *quiet=_roomQuiet; _roomQuiet=nil; [quiet cancel];
}
- (BOOL)officialVisible {
    UIView *view=_officialController.viewIfLoaded;
    return _officialController && [_officialRoom isEqual:_room] && [_officialAccount isEqual:_account] &&
        view.window && view.window.windowScene==_host.viewIfLoaded.window.windowScene &&
        !_officialController.isBeingDismissed && !_officialController.isMovingFromParentViewController && DY778REVisible(view,view.window);
}
- (void)officialContainer:(id)container {
    if (!NSThread.isMainThread || ![self canDiscover]) return;
    UIViewController *controller=DY778REContainerController(container);
    if (!controller || (controller==_roomQuiet.controller || controller==_lease.quiet.controller) || !controller.viewIfLoaded.window ||
        controller.viewIfLoaded.window.windowScene!=_host.viewIfLoaded.window.windowScene) return;
    if (_officialController!=controller) {
        [self closeOwnedPanel]; [self closeRoomQuiet]; DY778REYieldForDetails(&_ledger,CACurrentMediaTime()); _lease.cancelled=YES;
        _officialController=controller; _officialRoom=[_room copy]; _officialAccount=[_account copy]; _manualOpenUntil=0;
        _officialCandidate=nil; _officialTouchAt=CACurrentMediaTime();
        if (_ledger.visitPause==DY778REReasonPanel) DY778REResumeVisit(&_ledger);
        [self queueRefresh];
    }
}
- (void)officialTouch:(id)event {
    if (_dispatchingClaim || !NSThread.isMainThread || ![self canDiscover]) return;
    NSString *name=DY778REString(DY778REModelValue(event,@"eventName"));
    if (![@[@"tap",@"click"] containsObject:name]) return;
    id target=DY778REModelValue(event,@"eventTarget"); UIView *view=DY778REModelValue(target,@"view");
    if (![view isKindOfClass:UIView.class] || !view.window) return;

    if (![self officialVisible]) {
        UIResponder *cursor=view;
        for (NSUInteger i=0; cursor && i<48; i++,cursor=cursor.nextResponder)
            if ([cursor isKindOfClass:NSClassFromString(@"BDXPopupViewController")] && DY778REBusinessPanel(cursor,_room,_discoveredIDs)) {
                [self officialContainer:cursor]; break;
            }
    }
    if (![self officialVisible] || ![view isDescendantOfView:_officialController.viewIfLoaded]) return;
    _officialTouchAt=CACurrentMediaTime(); _officialCandidate=nil;
    NSString *box=DY778REManualClaimBox(target,name,[NSSet setWithArray:_models.allKeys]);
    if (!box) return;
    DY778REEntry *entry=[self entryForBox:box];
    if (!entry || [self actionGate] || strcmp(_ledger.account,_account.UTF8String) || strcmp(_ledger.room,_room.UTF8String)) return;

    if (!_ledger.running && !DY778REBind(&_ledger,_account.UTF8String,_room.UTF8String,NO,NO,YES,YES)) return;

    if (!DY778REObserveUserClaim(&_ledger,(int)(entry-_ledger.entries),CACurrentMediaTime())) return;
    [_visitIDs addObject:box]; entry->waitingEvidenceSet=false;
    [self rememberRecord:box status:@"submitted" result:@{@"statusText":@"正在确认红包参与状态"}];
}
- (BOOL)driveOfficial {
    if (![self officialVisible]) { _officialController=nil; _officialCandidate=nil; return NO; }
    if ([self actionGate] || ![self modernSource]) return YES;
    NSSet *ids=[NSSet setWithArray:_models.allKeys]; UIView *view=_officialController.viewIfLoaded;
    NSString *box=DY778REVisibleCardBox(view,ids); if (!box) return YES;
    DY778REModernPage *page=DY778REReadModernPage(view,box,_room,ids,YES);
    if (!page.identified || !page.visible || !page.scan.complete || page.scan.failed || DY778REPagerBusy(page)) { _officialCandidate=nil; return YES; }
    [self observePage:page box:box];
    DY778REEntry *entry=[self entryForBox:box];
    if (!entry || entry->claims || DY778RETerminal(entry->state) || ![_discoveredIDs containsObject:box] || ![self freshDiscovery]) return YES;
    DY778REProof proof=DY778RECurrentProof(DY778REModernModelProof(_models[box]),page.scan);
    if (DY778REHardVeto(proof.veto)) {
        entry->state=DY778RESkipped; entry->reason=proof.veto;
        [self rememberRecord:box status:@"condition" result:@{@"statusText":DY778REReasonText(proof.veto),@"reason":@(proof.veto)}];
        [self notifyProgress]; return YES;
    }
    NSNumber *requirement=DY778REModelFlag(_models[box],@"rushCondition");
    if ((requirement && requirement.doubleValue!=0 && !proof.ticketFree && !proof.priceConfirmed) || DY778REEligibility(proof)!=DY778REReasonNone || page.scan.targets.count!=1 || page.waitsForClaim) return YES;
    DY778RETarget *target=page.scan.targets.firstObject; double now=CACurrentMediaTime();
    NSString *fingerprint=[NSString stringWithFormat:@"%@/%@/%@/%@",box,DY778REModelFlag(target.lynxUI,@"signature"),DY778REModelFlag(target.eventTarget,@"signature"),page.scan.conditionText ?: @""];
    if (![_officialCandidate isEqual:fingerprint]) { _officialCandidate=fingerprint; _officialCandidateAt=now; return YES; }
    if (now-_officialCandidateAt<.4 || now-_officialTouchAt<.7) return YES;
    int index=(int)(entry-_ledger.entries); DY778REToken token;
    if (!DY778REAcquire(&_ledger,index,now,&token)) return YES;
    DY778REMarkInspecting(&_ledger,token);
    __weak typeof(self) weakSelf=self; __weak UIViewController *controller=_officialController;
    _dispatchingClaim=YES; BOOL delivered=NO;
    @try {
        delivered=DY778REActivate(target,view,nil,^BOOL {
            DY778RECoordinator *c=weakSelf;
            if (!c || c.officialController!=controller || ![c officialVisible] || [c actionGate]) return NO;
            DY778REModernPage *latest=DY778REReadModernPage(view,box,c.room,ids,YES);
            if (!latest.identified || !latest.visible || !latest.scan.complete || latest.scan.failed || DY778REPagerBusy(latest) ||
                latest.scan.visiblePrice!=page.scan.visiblePrice || latest.scan.targets.count!=1 || latest.scan.targets.firstObject.lynxUI!=target.lynxUI ||
                latest.scan.targets.firstObject.eventTarget!=target.eventTarget) return NO;
            NSNumber *requirement=DY778REModelFlag(c.models[box],@"rushCondition");
            if (requirement && requirement.doubleValue!=0 && !DY778RETicketFree(latest.scan) && !DY778RELiveProof(latest.scan).priceConfirmed) return NO;
            DY778REProof current=DY778RECurrentProof(DY778REModernModelProof(c.models[box]),latest.scan);
            return [c commitToken:token proof:current];
        });
    } @finally { _dispatchingClaim=NO; }
    if (delivered) {
        entry->eventSent=true; [_visitIDs addObject:box]; entry->waitingEvidenceSet=false;
        [self rememberRecord:box status:@"submitted" result:@{@"statusText":@"正在确认红包参与状态"}];
    }
    DY778REFinish(&_ledger,token,delivered ? DY778REReasonNone : DY778REReasonButton,CACurrentMediaTime(),NO);
    _officialCandidate=nil; return YES;
}
- (void)observeQuietResult {
    if (![self roomQuietReady]) return;
    NSSet *ids=[NSSet setWithArray:_models.allKeys]; UIView *view=_roomQuiet.controller.viewIfLoaded;
    NSString *visible=DY778REVisibleCardBox(view,ids);
    if (visible) [self observePage:DY778REReadModernPage(view,visible,_room,ids,NO) box:visible];
    BOOL pending=NO; double now=CACurrentMediaTime();
    for (size_t i=0;i<_ledger.count;i++) {
        DY778REEntry *e=&_ledger.entries[i]; if (!DY778REInContext(&_ledger,e) || !e->claims) continue;
        NSString *box=[NSString stringWithUTF8String:e->box]; DY778REPageState state=[_pageStates[box] integerValue];
        if (_results[box] || state==DY778REPageWon || state==DY778REPageMissed || state==DY778REPageEmpty) continue;
        if (e->deadlineSet && now<=e->deadline+60) pending=YES;
    }
    if (!pending && now-_quietIdleAt>30) [self closeRoomQuiet];
}
- (BOOL)checkTicketForLease:(DY778RELease *)lease view:(UIView *)view page:(DY778REModernPage *)page {
    if (!lease.paidCard || lease.confirmedTicket || !view || [self actionGate] || ![self matches:lease] ||
        !DY778Bool(@"redEnvelope.allowOneDiamond") || ![lease.quiet ownsView:view] || ![self authorizedBox:lease.box] ||
        CACurrentMediaTime()-lease.submittedAt>5 || !page.identified || !page.visible || page.card!=lease.paidCard) return NO;
    DY778REEntry *entry=[self entryForBox:lease.box];
    if (!entry || !entry->eventSent || entry->participationConfirmed || entry->claims!=1) return NO;
    if (lease.checkingTicket) return YES;
    DY778RETarget *target=DY778RETicketTarget(view);
    if (target) {
        _dispatchingClaim=YES;
        @try {
            DY778REActivate(target,view,lease.quiet,^BOOL {
                if (![self matches:lease] || [self actionGate] || lease.confirmedTicket || !DY778Bool(@"redEnvelope.allowOneDiamond")) return NO;
                lease.confirmedTicket=YES; return YES;
            });
        } @finally { _dispatchingClaim=NO; }
        return YES;
    }
    if (lease.paidWeb && [lease.quiet ownsView:lease.paidWeb.webView] && [page.webPage.documentToken isEqual:lease.paidWeb.documentToken]) {
        lease.checkingTicket=YES;
        __weak DY778RELease *weakLease=lease;
        DY778REConfirmTicket(lease.paidWeb,^(BOOL sent) {
            DY778RELease *active=weakLease; active.checkingTicket=NO;
            if (sent) active.confirmedTicket=YES;
        });
    }
    return NO;
}
- (void)driveModern {
    double now=CACurrentMediaTime();
    if ([self driveOfficial]) return;
    if (_ledger.active<0) [self observeQuietResult];
    if (_lease && (![self matches:_lease] || (!_lease.submittedAt && !_lease.resultOnly && ![self leaseBoxAvailable:_lease]))) {

        [self closeOwnedPanel]; _lease.cancelled=YES;
        DY778REReleaseActiveForRefresh(&_ledger,now);
    }
    if (![self freshDiscovery] && ![self roomQuietReady] && !((_lease.submittedAt>0 || _lease.resultOnly) && [self matches:_lease])) {
        if (_ledger.active>=0) {

            [self closeOwnedPanel]; _lease.cancelled=YES;
            DY778REReleaseActiveForRefresh(&_ledger,now);
        }
        return;
    }
    if (_ledger.active>=0 && [self matches:_lease]) {
        DY778RELease *lease=_lease; DY778REEntry *entry=&_ledger.entries[lease.token.index];
        if (lease.quiet.stopped) {
            if (!lease.submittedAt) lease.failureDetail=@"静默容器已停止，未投递参与事件";
            [self finish:lease.submittedAt>0 ? DY778REReasonNone : DY778REReasonPanel retry:NO]; return;
        }
        id panel=[self panelFor:lease]; UIView *view=DY778REContainerView(panel);
        if ([DY778REModelFlag(lease.quiet.controller,@"isContainerLoadFailed") boolValue]) {
            [self finish:DY778REReasonPageError retry:NO]; return;
        }
        if (lease.resultOnly) {
            if (now-_ledger.openedAt>DY778RE_OPEN_TIMEOUT) { [self finish:DY778REReasonNone retry:NO]; return; }
            DY778REModernPage *page=[self readPageForLease:lease view:view knownIDs:[NSSet setWithArray:_models.allKeys]];
            if (page.state==DY778REPageError) { [self finish:DY778REReasonPageError retry:NO]; return; }
        if (!page.identified) return;
            if (!page.visible) { [self navigateResultPage:page lease:lease]; return; }
            if (!page.scan.complete) return;
            [self recordPage:page lease:lease];

            if (page.scan.targets.count || DY778REPageStateIsDecisive(page.state,0,YES)) [self finish:DY778REReasonNone retry:NO];
            return;
        }
        if (lease.submittedAt>0) {
            DY778REModernPage *page=[self readPageForLease:lease view:view knownIDs:_discoveredIDs];
            if (![self checkTicketForLease:lease view:view page:page]) [self recordPage:page lease:lease];
            if ((DY778REPageStateIsDecisive(page.state,page.scan.targets.count,YES) && entry->participationConfirmed) || !view.window || now-lease.submittedAt>=5.0) [self finish:DY778REReasonNone retry:NO];
            return;
        }
        if (DY778RETerminal(entry->state)) { [self finish:entry->reason retry:NO]; return; }
        if (now<_ledger.openedAt || now-_ledger.openedAt>DY778RE_OPEN_TIMEOUT) {

            DY778RecordHook(panel ? @"红包运行 / 页面或按钮未能匹配" : @"红包运行 / 静默页面未就绪",NO);
            [self finish:panel ? DY778REReasonButton : DY778REReasonPanel retry:(panel && !lease.submittedAt && [self currentBox:lease.box] && entry->opens<DY778RE_MAX_OPENS)]; return;
        }
        if (!panel) {  return; }
        DY778REModernPage *page=[self readPageForLease:lease view:view knownIDs:_discoveredIDs];
        lease.failureDetail=page.issue;

        if (page.state==DY778REPageError) { [self finish:DY778REReasonPageError retry:NO]; return; }
        if (!page.identified) return;
        if (!page.visible) {
            id pager=DY778REModelValue(page.swiper,@"pagerView");
            if (!lease.switchedPage && page.swiper && ![DY778REModelFlag(pager,@"tracking") boolValue] &&
                ![DY778REModelFlag(pager,@"dragging") boolValue] && ![DY778REModelFlag(pager,@"decelerating") boolValue] &&
                DY778RECan(page.swiper,@"setCurrentIndexWithoutAnimation:","v","q")) {
                lease.switchedPage=YES;
                ((void(*)(id,SEL,long long))objc_msgSend)(page.swiper,NSSelectorFromString(@"setCurrentIndexWithoutAnimation:"),(long long)page.index);
            }
            return;
        }
        if (page.state==DY778REPageError) { [self finish:DY778REReasonPageError retry:NO]; return; }
        [self recordPage:page lease:lease];
        if (DY778REPageStateIsDecisive(page.state,page.scan.targets.count,NO)) { [self finish:DY778REReasonNone retry:NO]; return; }
        if (!page.scan.complete) return;
        DY778REReason denied=DY778RECurrentProof(entry->proof,page.scan).veto;
        if (DY778REHardVeto(denied)) { [self finish:denied retry:NO]; return; }
        if (page.waitsForClaim && !page.scan.targets.count && isfinite(page.countdown)) {
            if (DY778REDeferUntilClaim(&_ledger,lease.token,page.countdown,now)) {
                _clockSamples[lease.box]=@{@"seconds":@(page.countdown),@"at":@(now),@"deadline":@(now+page.countdown)};

                [self closeOwnedPanel]; lease.cancelled=YES;
            }
            return;
        }
        NSNumber *requirement=DY778REModelFlag(_models[lease.box],@"rushCondition");
        if (requirement && requirement.doubleValue!=0 && !DY778RETicketFree(page.scan) && !page.scan.conditionText.length) {
            lease.failureDetail=@"红包参与条件尚未完整显示"; return;
        }
        if (denied && !lease.failureDetail.length) lease.failureDetail=DY778REReasonText(denied);
        if (DY778Bool(@"redEnvelope.allowOneDiamond") &&
            (entry->proof.oneDiamond || page.scan.proof.oneDiamond || page.scan.proof.requiresPrice) && !DY778RETicketFree(page.scan) && !DY778RELiveProof(page.scan).priceConfirmed) {
            lease.failureDetail=page.scan.visiblePrice ? @"已识别 1 钻，未匹配唯一可用的抢按钮" : @"当前红包尚未显示可核实的 1 钻标价";
            return;
        }
        if (denied || page.scan.targets.count!=1) return;
        NSString *fingerprint=page.webPage ? page.webPage.fingerprint : [NSString stringWithFormat:@"%p/%p/%p/%@/%u",page.card,page.scan.targets.firstObject.lynxUI,page.scan.targets.firstObject.eventTarget,page.scan.conditionText ?: @"",(unsigned)page.scan.proof.veto];
        if (![lease.candidateFingerprint isEqual:fingerprint]) { lease.candidateFingerprint=fingerprint; lease.candidateAt=now; return; }
        if (now-lease.candidateAt<0.4) return;
        DY778REMarkInspecting(&_ledger,lease.token);
        if (page.webPage) { [self claimWebPage:page lease:lease]; return; }
        DY778RETarget *target=page.scan.targets.firstObject;
        __weak typeof(self) weakSelf=self;
        BOOL activated=NO; _dispatchingClaim=YES;
        @try { activated=DY778REActivate(target,view,lease.quiet,^BOOL {
            DY778RECoordinator *c=weakSelf;
            if (!c || [c actionGate] || ![c matches:lease] || [c panelFor:lease]!=panel ||
                ![c leaseBoxAvailable:lease] || ![c authorizedBox:lease.box]) return NO;
            DY778REModernPage *latest=DY778REReadModernPage(view,lease.box,lease.room,c.discoveredIDs,YES);
            if (!latest.identified || !latest.visible || !latest.scan.complete || latest.scan.failed || DY778REPageStateIsDecisive(latest.state,latest.scan.targets.count,NO) ||
                latest.card!=page.card || latest.scan.visiblePrice!=page.scan.visiblePrice || latest.scan.targets.count!=1 || latest.scan.targets.firstObject.lynxUI!=target.lynxUI || latest.scan.targets.firstObject.eventTarget!=target.eventTarget ||
                latest.scan.targets.firstObject.view!=target.view) return NO;
            NSNumber *currentRequirement=DY778REModelFlag(c.models[lease.box],@"rushCondition");
            if (currentRequirement && currentRequirement.doubleValue!=0 && !DY778RETicketFree(latest.scan) && !DY778RELiveProof(latest.scan).priceConfirmed) return NO;
            DY778REProof proof=DY778RECurrentProof(DY778REModernModelProof(c.models[lease.box]),latest.scan);
            if (![c commitToken:lease.token proof:proof]) return NO;
            if (proof.priceConfirmed) lease.paidCard=latest.card;
            lease.submittedAt=CACurrentMediaTime(); return YES;
        }); } @finally { _dispatchingClaim=NO; }
        if (!activated && !lease.submittedAt) lease.failureDetail=@"抢按钮的点击事件未通过校验，本次未自动参与";
        if (activated) {

            entry->eventSent=true;
            DY778RecordHook(@"红包运行 / 官方参与事件已投递",YES);
            [self notifySubmitted:lease];
        }
        return;
    }
    if (![self modernSource] || ![self noOtherPanel] || DY778REQuietBusinessOpening(_manager)) return;
    int index=[self nextActionIndex:now]; BOOL resultOnly=NO;
    if (index<0 && ([self roomQuietReady] || [self nativeEntranceAvailable])) for (size_t i=0;i<_ledger.count;i++) {
        DY778REEntry *candidate=&_ledger.entries[i]; NSString *box=[NSString stringWithUTF8String:candidate->box];
        DY778REPageState state=[_pageStates[box] integerValue];
        if ((!([self roomQuietReady] || [self boxAvailable:box])) || !DY778REInContext(&_ledger,candidate) || !candidate->claims || !candidate->deadlineSet ||
            candidate->resultChecks>=2 || now<candidate->deadline+2 || now<candidate->nextResultAt || _results[box] ||
            state==DY778REPageWon || state==DY778REPageMissed || state==DY778REPageEmpty) continue;
        index=(int)i; resultOnly=YES; break;
    }
    if (index<0) return;
    DY778REEntry *entry=&_ledger.entries[index];
    if (!entry->inspectAnyTime || (!([self roomQuietReady] || [self nativeEntranceAvailable])) || !DY778RECan(_manager,@"openGrabLuckyBoxView","v","")) return;
    NSString *box=[NSString stringWithUTF8String:entry->box];
    NSDictionary *remaining=nil; NSArray *models=nil;
    if (!([self roomQuietReady] && [_roomQuiet.seedBoxIDs containsObject:box])) {
        models=[self quietSeedModelsForBox:box remaining:&remaining];
        if (!models.count) return;
    }
    if ([self roomQuietReady] && ![_roomQuiet.seedBoxIDs containsObject:box]) {
        [self closeRoomQuiet];

        if (DY778REQuietBusinessOpening(_manager)) return;
    }
    DY778REToken token;
    if (resultOnly ? !DY778REAcquireResultCheck(&_ledger,index,now,&token) : !DY778REAcquire(&_ledger,index,now,&token)) return;
    DY778RELease *lease=[DY778RELease new]; lease.modern=YES; lease.token=token; lease.resultOnly=resultOnly;
    lease.account=_account; lease.room=_room; lease.box=[NSString stringWithUTF8String:entry->box]; lease.manager=_manager;
    lease.managerSession=objc_getAssociatedObject(_manager,&DY778REManagerSessionKey);
    _lease=lease; lease.delivered=YES;

    __weak typeof(self) weakSelf=self;
    if ([self roomQuietReady]) lease.quiet=_roomQuiet;
    else {
        [self closeRoomQuiet];
        NSString *room=[_room copy], *account=[_account copy]; NSUInteger visit=_visitGeneration;
        __weak id manager=_manager; id sourceSession=lease.managerSession;
        _roomQuiet=[DY778REQuietSession beginWithHost:_host room:_room valid:^BOOL {
            DY778RECoordinator *c=weakSelf;
            return c && DY778REAutomatic() && ![c baseGate] && c.visitGeneration==visit &&
                [c.room isEqual:room] && [c.account isEqual:account] && c.manager==manager &&
                sourceSession==objc_getAssociatedObject(manager,&DY778REManagerSessionKey);
        }];
        _roomQuiet.manualValidation=^BOOL {
            DY778RECoordinator *c=weakSelf;
            return c && c.hostActive && c.appActive && c.visitGeneration==visit && DY778REHostVisible(c.host) &&
                DY778LiveToolsOwnerIsCurrent(c.host,room) && [c.room isEqual:room] && [c.account isEqual:account] &&
                [account isEqual:DY778REID(DY778CurrentAccountID())] && c.manager==manager &&
                sourceSession==objc_getAssociatedObject(manager,&DY778REManagerSessionKey);
        };
        lease.quiet=_roomQuiet;
    }
    if (!lease.quiet || !DY778REQuietModernRouteReady()) {
        lease.failureDetail=@"当前版本静默路由未就绪";
        [self finish:DY778REReasonPanel retry:NO]; return;
    }
    if (lease.quiet.controller) return;
    _callingOpen=YES;
    @try {
        if (![self actionGate] && [self matches:lease]) {
            if (!models.count || ![lease.quiet openModernWithManager:lease.manager models:models remaining:remaining]) {
                lease.failureDetail=models.count ? @"当前红包静默页面暂不可用，可手动查看官方红包" : @"当前红包不在本房新鲜列表中";
                [self finish:DY778REReasonPanel retry:NO];
            }
        }
    } @finally { _callingOpen=NO; }
}

- (DY778REReason)baseGate {
    if (DY778REAnonymous()) return DY778REReasonAnonymous;
    if (DY778LiveIdentityBlocksAutomation()) return DY778REReasonIdentity;
    if (atomic_load(&DY778REStopped)) return DY778REReasonStopped;
    if (!DY778Bool(@"redEnvelope.enabled")) return DY778REReasonDisabled;
    if (!_appActive || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return DY778REReasonBackground;
    BOOL legacy=_fragment && [_room isEqual:DY778REFragmentRoom(_fragment)] &&
        [_account isEqual:objc_getAssociatedObject(_fragment,&DY778REAccountKey)] &&
        ![objc_getAssociatedObject(_fragment,&DY778RERetiredKey) boolValue];
    if (!_hostActive || !DY778REHostVisible(_host) || ![_room isEqual:DY778REHostRoom(_host)] ||
        ![_account isEqual:DY778REID(DY778CurrentAccountID())] || (!legacy && ![self modernSource])) return DY778REReasonContext;
    return DY778REReasonNone;
}
- (DY778REReason)actionGate {
    DY778REReason reason=[self baseGate];
    return reason ?: _ledger.visitPause ?: ((DY778REAutomatic()) ? DY778REReasonNone : DY778REReasonDisabled);
}
- (BOOL)matches:(DY778RELease *)lease {
    BOOL source=lease.modern ? lease.manager==_manager && [self modernSource] &&
        lease.managerSession==objc_getAssociatedObject(_manager,&DY778REManagerSessionKey) : lease.fragment==_fragment;
    return lease && !lease.cancelled && source && [lease.account isEqual:_account] && [lease.room isEqual:_room] &&
        DY778RETokenValid(&_ledger,lease.token);
}
- (id)panelFor:(DY778RELease *)lease {
    if (lease.modern) return [self modernPanelFor:lease];
    if (!lease.quiet || lease.quiet.stopped) return nil;
    id fragment=lease.fragment;
    if (!lease.delivered || !fragment || ![lease.room isEqual:DY778REFragmentRoom(fragment)] ||
        ![lease.account isEqual:objc_getAssociatedObject(fragment,&DY778REAccountKey)] ||
        ![lease.box isEqual:DY778REBoxID(DY778REModelValue(fragment,@"currentLynxShowingBoxData"))] ||
        ![lease.box isEqual:DY778REBoxID(DY778REModelValue(DY778REModelValue(fragment,@"store"),@"currentShowingRedEnvelope"))]) return nil;
    UIWindow *window=_host.isViewLoaded ? _host.view.window : nil; if (!window) return nil;
    id captured=lease.container ?: lease.quiet.controller; UIView *view=DY778REContainerView(captured);
    if (![lease.quiet ownsView:view]) return nil;
    if (DY778REModelValue(captured,@"delegate")==fragment && view.window==window && DY778REVisible(view,window)) return captured;
    UIViewController *found=nil;
    for (UIViewController *vc in DY778REControllers(window)) {
        if (![lease.quiet ownsView:vc.viewIfLoaded] || DY778REModelValue(vc,@"delegate")!=fragment || !vc.isViewLoaded || vc.view.window!=window || !DY778REVisible(vc.view,window)) continue;
        if (found) return nil; found=vc;
    }
    return found;
}
- (void)closeOwnedPanel {
    if (_lease.paidWeb && _lease.paidWeb!=_lease.webPage) DY778RECancelWebPage(_lease.paidWeb);

    DY778RECancelWebPage(_lease.webPage); _lease.webPage=nil;
    if (_lease.quiet) {
        if (_lease.quiet==_roomQuiet) _roomQuiet=nil;
        [_lease.quiet cancel]; _lease.container=nil; _ownedPanel=nil;
        return;
    }
    [_lease.touchObserver.view removeGestureRecognizer:_lease.touchObserver]; _lease.touchObserver=nil;
    id panel=_ownedPanel ?: [self panelFor:_lease];
    if (!panel) return;
    UIView *view=DY778REContainerView(panel);
    if (!view.window) { _ownedPanel=nil; return; }
    _ownedPanel=panel;
    UIViewController *controller=DY778REContainerController(panel);
    if (controller.presentedViewController && _lease.modern) {
        _ownedPanel=nil; _lease.container=nil; return;
    }

    BOOL own=_lease.modern ? _lease.container==panel && _ownedPanel==panel : [self panelFor:_lease]==panel;
    if (_lease.modern && own && controller && !_retiringPanel &&
        DY778RECan(controller,@"dismissWithAnimated:completion:","v","B@")) {
        _retiringPanel=YES;
        @try { ((void(*)(id,SEL,BOOL,id))objc_msgSend)(controller,NSSelectorFromString(@"dismissWithAnimated:completion:"),NO,nil); }
        @finally { _retiringPanel=NO; if (_ownedPanel==panel) _ownedPanel=nil; }
        return;
    }
    if (_retiringPanel || !own || !controller || controller.presentedViewController ||
        !controller.presentingViewController || controller.presentingViewController.presentedViewController!=controller) return;
    _retiringPanel=YES;
    [controller dismissViewControllerAnimated:NO completion:^{ self.retiringPanel=NO;
        if (self.ownedPanel==panel) self.ownedPanel=nil; }];
}
- (void)cancel:(DY778REReason)reason {
    [self closeRoomQuiet];
    _lease.exitReason=reason;
    if (_ledger.running || _ledger.active>=0 || _ledger.stopReason!=reason) DY778RECancel(&_ledger,reason);
    [self closeOwnedPanel]; _lease.cancelled=YES;
    _status=DY778REReasonText(reason);
}
- (void)refresh {
    if (!NSThread.isMainThread) { DY778REMain(^{ [self refresh]; }); return; }
    if (_appActive && !_hostActive && DY778Bool(@"redEnvelope.enabled") && !DY778REAnonymous()) [self discoverHost];
    if (_appActive && _hostActive && DY778Bool(@"redEnvelope.enabled") && !DY778REAnonymous() && !atomic_load(&DY778REStopped)) {
        if (!_timer) { _timer=[NSTimer timerWithTimeInterval:0.5 target:self selector:@selector(timerFired:) userInfo:nil repeats:YES];
            [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes]; }
    } else { [_timer invalidate]; _timer=nil; }
    [self tick];
}
- (void)timerFired:(NSTimer *)timer { [self tick]; }
- (NSDictionary *)progressCounts {
    NSUInteger grabbed=0, conditional=0;
    for (NSString *box in _visitIDs) {
        DY778REEntry *entry=NULL;
        for (size_t i=0;i<_ledger.count;i++) if (DY778REInContext(&_ledger,&_ledger.entries[i]) &&
            !strcmp(_ledger.entries[i].box,box.UTF8String)) { entry=&_ledger.entries[i]; break; }
        if (entry && entry->eventSent && entry->participationConfirmed) { grabbed++; continue; }
        DY778REProof proof=[self modernSource] ? DY778REModernModelProof(_models[box]) : DY778REModelProof(_models[box]);
        proof=DY778REMergeProof(proof,DY778REReadText([_conditionTexts[box] UTF8String],true));
        proof=DY778REInspectPrice(proof,DY778Bool(@"redEnvelope.allowOneDiamond"));
        DY778REReason reason=entry && DY778REHardVeto(entry->reason) ? entry->reason : proof.veto;
        if (DY778REHardVeto(reason)) conditional++;
    }
    return @{@"grabbed":@(grabbed),@"total":@(_visitIDs.count),@"conditional":@(conditional)};
}
- (NSString *)progressText {
    NSDictionary *counts=[self progressCounts];
    return DY778REProgressText([counts[@"grabbed"] unsignedIntegerValue],[counts[@"total"] unsignedIntegerValue],[counts[@"conditional"] unsignedIntegerValue]);
}
- (void)notifyProgress {
    if (![self canDiscover] || !DY778Bool(@"redEnvelope.notifyResult")) return;
    NSDictionary *counts=[self progressCounts];
    if (![counts[@"grabbed"] unsignedIntegerValue] && ![counts[@"conditional"] unsignedIntegerValue]) return;
    NSString *fingerprint=[NSString stringWithFormat:@"%@/%@",counts[@"grabbed"],counts[@"conditional"]];
    if ([fingerprint isEqual:_lastProgressNotice]) return;
    NSString *room=[_room copy], *account=[_account copy], *message=[self progressText]; NSUInteger visit=_visitGeneration;
    _lastProgressNotice=fingerprint;
    __weak typeof(self) weakSelf=self;
    DY778EnqueueLiveToast([NSString stringWithFormat:@"%lu/%@/%@/%@",(unsigned long)visit,account,room,fingerprint],@"redEnvelopeProgress",message,[counts[@"grabbed"] unsignedIntegerValue]>0,_host.viewIfLoaded.window,^BOOL {
        return DY778Bool(@"redEnvelope.notifyResult") && weakSelf.visitGeneration==visit && [weakSelf canDiscover] && [weakSelf.room isEqual:room] && [weakSelf.account isEqual:account];
    },nil);
}
- (void)readSnapshot:(BOOL)record {
    BOOL useModern=[self modernSource];
    _snapshotIssue=nil; id store=useModern ? nil : _store;
    id values=DY778REModelValue(DY778REModelValue(store,@"redEnvelopeQueue"),@"allValues");
    NSMutableArray *list=[NSMutableArray array];
    NSMutableSet *discovered=[NSMutableSet new];
    if ([self freshDiscovery]) {
        NSArray *discovery=_discoverySnapshot[@"models"];
        [list addObjectsFromArray:discovery];
        for (id model in discovery) { NSString *box=DY778REBoxID(model); if (box) [discovered addObject:box]; }
    }
    _discoveredIDs=discovered;
    NSDictionary *snapshot=store ? objc_getAssociatedObject(store,&DY778REListKey) : nil;
    BOOL fresh=[snapshot[@"room"] isEqual:_room] && [snapshot[@"account"] isEqual:_account] &&
        CACurrentMediaTime()-[snapshot[@"time"] doubleValue]<15;
    if (fresh) { [list removeAllObjects]; [list addObjectsFromArray:snapshot[@"models"]]; }
    NSMutableSet *nativeIDs=[NSMutableSet new];
    if ([values isKindOfClass:NSArray.class] && [values count]<=DY778RE_CAPACITY) for (id model in values) {
        NSString *box=DY778REBoxID(model); if (box) [nativeIDs addObject:box];
    }
    if ([values isKindOfClass:NSArray.class] && [values count]<=DY778RE_CAPACITY) [list addObjectsFromArray:values];
    else if (!useModern) _snapshotIssue=@"正在读取红包列表";
    for (NSString *key in @[@"currentShowingSmallRedEnvelope",@"currentShowingRedEnvelope"]) {
        id model=DY778REModelValue(store,key); if (model) { [list addObject:model]; NSString *box=DY778REBoxID(model); if (box) [nativeIDs addObject:box]; }
    }
    id current=useModern ? nil : DY778REModelValue(_fragment,@"currentLynxShowingBoxData"); if (current) { [list addObject:current]; NSString *box=DY778REBoxID(current); if (box) [nativeIDs addObject:box]; }
    _liveIDs=nativeIDs;
    NSDictionary *models=DY778REMergeModels(list);
    for (NSString *box in models) {
        NSString *condition=DY778REModelConditionText(models[box]);
        if (condition.length && ![_conditionTexts[box] containsString:condition])
            _conditionTexts[box]=_conditionTexts[box].length ? [_conditionTexts[box] stringByAppendingFormat:@"；%@",condition] : condition;
    }
    for (NSString *box in models) if (_history[box] || _history.count<DY778RE_CAPACITY) _history[box]=models[box];

    id nativeResults=DY778REModelValue(store,@"resultArray");
    if ([nativeResults isKindOfClass:NSArray.class] && [nativeResults count]<=DY778RE_CAPACITY) for (id result in nativeResults) {
        NSDictionary *receipt=DY778REReadResult(result) ?: DY778REReadResult(DY778REModelValue(DY778REModelValue(result,@"info"),@"resultData")); NSString *box=receipt[@"box"];
        if (box && (_results[box] || _results.count<DY778RE_CAPACITY) &&
            (receipt[@"consumedDiamondCount"] || !_results[box][@"consumedDiamondCount"])) _results[box]=receipt;
    }
    for (NSString *box in models) {
        NSDictionary *receipt=DY778REReadResult(DY778REModelValue(DY778REModelValue(models[box],@"info"),@"resultData"));
        if ([receipt[@"box"] isEqual:box] && (receipt[@"consumedDiamondCount"] || !_results[box][@"consumedDiamondCount"])) _results[box]=receipt;
    }
    models=[_history copy];

    if (models.count) _snapshotIssue=nil;
    if (useModern && ![self freshDiscovery]) _snapshotIssue=_listIssue ?: @"正在更新当前直播间的红包列表";
    NSMutableArray *order=[NSMutableArray new]; for (NSString *box in _order) if (models[box]) [order addObject:box];
    for (NSString *box in [[models allKeys] sortedArrayUsingSelector:@selector(compare:)]) if (![order containsObject:box]) [order addObject:box];
    _models=models; _order=order; if (!_selectedID || !models[_selectedID]) _selectedID=order.firstObject;
    if ([self nativeEntranceAvailable]) for (NSString *box in order) {
        if (_visitIDs.count<DY778RE_CAPACITY && [self currentBox:box]) [_visitIDs addObject:box];
    }
    if (!record || (useModern && ![self freshDiscovery])) return;
    double now=CACurrentMediaTime(); DY778REBeginSnapshot(&_ledger);
    for (NSString *box in order) {
        BOOL modern=useModern && [discovered containsObject:box];
        if (useModern ? !modern : ![nativeIDs containsObject:box]) continue;
        if (![self currentBox:box]) continue;
        id model=models[box], info=DY778REModelValue(model,@"info");
        if (!modern && DY778RECan(store,@"calculateRemainTime:","v","@"))
            ((void(*)(id,SEL,id))objc_msgSend)(store,NSSelectorFromString(@"calculateRemainTime:"),model);
        BOOL knownReceived=NO, knownTimeout=NO, knownConsumed=NO;
        BOOL received=DY778REBoolValue(info,@"isGrabed",&knownReceived);
        BOOL expired=DY778REBoolValue(info,@"isTimeOut",&knownTimeout);
        BOOL consumed=DY778REBoolValue(info,@"isConsumed",&knownConsumed);
        DY778REProof proof=modern ? DY778REModernModelProof(model) : DY778REModelProof(model);
        if (_conditionTexts[box].length) proof=DY778REMergeProof(proof,DY778REReadText([_conditionTexts[box] UTF8String],true));
        proof=DY778REInspectPrice(proof,DY778Bool(@"redEnvelope.allowOneDiamond"));
        if (!modern && (!knownReceived || !knownTimeout || !knownConsumed) && !DY778REHardVeto(proof.veto)) proof.veto=DY778REReasonUnknown;
        int index=DY778REObserve(&_ledger,box.UTF8String,modern ? [self remainingForModel:model] : DY778RESeconds(model),now,proof,
            (!modern && received) || _results[box]!=nil,expired||consumed);
        if (index<0) _snapshotIssue=DY778REReasonText(DY778REReasonLimit);
        else { BOOL known=NO;
            if (!_ledger.entries[index].opens && _ledger.entries[index].nextOpenAt==0) {
                double delay=DY778Number(@"redEnvelope.delay");
                _ledger.entries[index].nextOpenAt=now+(isfinite(delay) ? MAX(0,MIN(5,delay)) : 1.2);
            }
            _ledger.entries[index].inspectAnyTime=modern;
            _ledger.entries[index].joinBeforeDraw=modern || (DY778REBoolValue(info,@"isLucky",&known) && known); }
    }
    if (_lease.modern && _ledger.active>=0 && (_lease.submittedAt>0 || _lease.resultOnly)) _ledger.entries[_ledger.active].present=true;

    DY778REEndSnapshot(&_ledger);
    if (DY778REAutomatic() || _results.count) {
        for (NSString *box in order) {
            NSDictionary *receipt=_results[box];
            if (receipt) {
                NSString *status=[receipt[@"succeed"] boolValue] ? @"won" : @"result";
                NSString *text=receipt[@"text"];
                NSMutableDictionary *result=[receipt mutableCopy];
                result[@"statusText"]=[receipt[@"succeed"] boolValue] ? @"官方结果显示已中奖" :
                    (text.length ? text : @"官方结果显示本次未领取到");
                [self rememberRecord:box status:status result:result];
                continue;
            }
            DY778REPageState page=[_pageStates[box] integerValue];
            if (page==DY778REPageWon) { [self rememberRecord:box status:@"won" result:@{@"statusText":DY778REPageStatusText(page)}]; continue; }
            if (page==DY778REPageMissed) { [self rememberRecord:box status:@"missed" result:@{@"statusText":DY778REPageStatusText(page)}]; continue; }
            if (page==DY778REPageEmpty) { [self rememberRecord:box status:@"ended" result:@{@"statusText":DY778REPageStatusText(page)}]; continue; }
            DY778REEntry *entry=NULL;
            for (size_t i=0;i<_ledger.count;i++) if (!strcmp(_ledger.entries[i].box,box.UTF8String) &&
                !strcmp(_ledger.entries[i].account,_account.UTF8String) && !strcmp(_ledger.entries[i].room,_room.UTF8String)) { entry=&_ledger.entries[i]; break; }
            DY778REProof proof=useModern ? DY778REModernModelProof(models[box]) : DY778REModelProof(models[box]);
            if (_conditionTexts[box].length) proof=DY778REMergeProof(proof,DY778REReadText([_conditionTexts[box] UTF8String],true));
            proof=DY778REInspectPrice(proof,DY778Bool(@"redEnvelope.allowOneDiamond"));
            if (proof.veto==DY778REReasonFans || proof.veto==DY778REReasonPaid || proof.veto==DY778REReasonFollow || proof.veto==DY778REReasonTask) {
                [self rememberRecord:box status:@"condition" result:@{@"statusText":DY778REReasonText(proof.veto),@"reason":@(proof.veto)}]; continue;
            }
            if (entry && (entry->claims || entry->state==DY778RESubmitted || entry->state==DY778REReceived)) {
                [self rememberRecord:box status:@"submitted" result:@{@"statusText":entry->participationConfirmed ? @"已抢 · 等待开奖" : @"参与状态未确认，可查看官方红包"}];
            } else if (entry && DY778RETerminal(entry->state) && entry->reason!=DY778REReasonNone) {
                [self rememberRecord:box status:@"skipped" result:@{@"statusText":_failureDetails[box] ?: DY778REReasonText(entry->reason),@"reason":@(entry->reason)}];
            } else if (entry) {
                [self rememberRecord:box status:@"waiting" result:@{@"statusText":entry->joinBeforeDraw ? @"等待参与开奖" : @"等待官方领取时间"}];
            }
        }
    }
}
- (BOOL)nativeReady:(id)model {
    BOOL available=[self boxAvailable:_lease.box] || [self leaseBoxAvailable:_lease];
    if ([self actionGate] || ![self authorizedBox:_lease.box] || !model || !available || ![DY778REBoxID(model) isEqual:_lease.box] ||
        DY778REHardVeto(DY778REInspectPrice(DY778REModelProof(model),DY778Bool(@"redEnvelope.allowOneDiamond")).veto)) return NO;
    id store=DY778REModelValue(_fragment,@"store");
    if (!DY778RECan(store,@"calculateRemainTime:","v","@")) return NO;
    ((void(*)(id,SEL,id))objc_msgSend)(store,NSSelectorFromString(@"calculateRemainTime:"),model);
    double remaining=DY778RESeconds(model);
    BOOL k1=NO,k2=NO,k3=NO; id info=DY778REModelValue(model,@"info");
    BOOL received=DY778REBoolValue(info,@"isGrabed",&k1), expired=DY778REBoolValue(info,@"isTimeOut",&k2), consumed=DY778REBoolValue(info,@"isConsumed",&k3);
    BOOL luckyKnown=NO, joinBeforeDraw=DY778REBoolValue(info,@"isLucky",&luckyKnown);
    return k1 && k2 && k3 && luckyKnown && !received && !expired && !consumed && isfinite(remaining) &&
        (joinBeforeDraw ? remaining>0 : remaining==0);
}
- (BOOL)noOtherPanel {
    if (_manualOpening || CACurrentMediaTime()<_manualOpenUntil || _retiringPanel || [self officialVisible] || DY778REContainerView(_ownedPanel).window) return NO;
    if ([self modernSource]) return !DY778LiveAssistantPresentationBlocksAutomation(_host) && !DY778REModernPopupVisible(_host,_roomQuiet.controller);
    BOOL known=NO; if (DY778REBoolValue(_fragment,@"envelopeShowing",&known) || !known) return NO;
    return !DY778LiveAssistantPresentationBlocksAutomation(_host);
}
- (void)finish:(DY778REReason)reason retry:(BOOL)retry {

    if (reason==DY778REReasonPanel && _lease && _ledger.active>=0 && (size_t)_ledger.active<_ledger.count) {
        DY778REEntry *entry=&_ledger.entries[_ledger.active];
        retry=!entry->claims && entry->opens<DY778RE_MAX_OPENS && ![self baseGate] &&
            [self currentBox:_lease.box] && [self nativeEntranceAvailable];
    }
    _lease.exitReason=reason;
    NSString *box=_lease.box;
    BOOL claimed=NO, sent=NO;
    if (_lease && _ledger.active>=0 && (size_t)_ledger.active<_ledger.count) {
        claimed=_ledger.entries[_ledger.active].claims>0; sent=_ledger.entries[_ledger.active].eventSent;
    }
    if (box.length && reason!=DY778REReasonNone && !claimed) {
        NSString *status=reason==DY778REReasonFans || reason==DY778REReasonFollow || reason==DY778REReasonPaid || reason==DY778REReasonTask ? @"condition" :
            reason==DY778REReasonExpired ? @"ended" : retry ? @"waiting" : @"skipped";
        [self rememberRecord:box status:status result:@{@"statusText":_lease.failureDetail ?: DY778REReasonText(reason),@"reason":@(reason)}];
        if (_lease.failureDetail.length) _failureDetails[box]=_lease.failureDetail;
    }
    if (reason==DY778REReasonPageError || reason==DY778REReasonPanel) {
        if (claimed) [self rememberRecord:box status:@"submitted" result:@{@"statusText":sent ? @"开奖状态暂未更新，可查看官方红包" : @"参与状态未确认，可查看官方红包"}];
        NSString *key=[NSString stringWithFormat:@"pageError/%@/%@",_account,_room];
        if (DY778Bool(@"redEnvelope.notifyResult") && ![_notifiedSkips containsObject:key] && _notifiedSkips.count<DY778RE_CAPACITY*4) {
            [_notifiedSkips addObject:key];
            NSUInteger visit=_visitGeneration; NSString *room=[_room copy], *account=[_account copy]; __weak typeof(self) weakSelf=self;
            NSString *notice=reason==DY778REReasonPanel ? (retry ? @"红包暂未就绪，稍后自动重试" : @"当前红包未能自动参与，后续红包仍会继续检查") : @"红包页面暂时不可用，本次处理已停止";
            DY778EnqueueLiveToast([NSString stringWithFormat:@"%lu/%@",(unsigned long)visit,key],@"redEnvelope",notice,NO,_host.viewIfLoaded.window,^BOOL {
                return weakSelf.visitGeneration==visit && DY778Bool(@"redEnvelope.notifyResult") && [weakSelf canDiscover] && [weakSelf.room isEqual:room] && [weakSelf.account isEqual:account];
            },nil);
        }
    }
    DY778REFinish(&_ledger,_lease.token,reason,CACurrentMediaTime(),retry);
    BOOL retainPage=_lease.modern && _lease.quiet==_roomQuiet && [self roomQuietReady] &&
        reason!=DY778REReasonPanel && reason!=DY778REReasonPageError && !retry;
    if (retainPage) {

        DY778RECancelWebPage(_lease.webPage); _lease.webPage=nil;
        _lease.quiet=nil; _lease.container=nil; _ownedPanel=nil; _quietIdleAt=CACurrentMediaTime();
    } else [self closeOwnedPanel];
    _lease.cancelled=YES;
    [self notifyProgress];
}
- (void)drive {
    DY778REReason gate=[self actionGate]; if (gate) { [self cancel:gate]; return; }
    if ([self modernSource] || (_lease.modern && !_lease.cancelled && _ledger.active>=0)) { [self driveModern]; return; }
    if (_snapshotIssue) { [self cancel:DY778REReasonUnknown]; _status=_snapshotIssue; return; }
    if (_lease && ![self matches:_lease]) { [self closeOwnedPanel]; _lease.cancelled=YES; DY778REReleaseActiveForRefresh(&_ledger,CACurrentMediaTime()); }
    if (_ledger.active>=0 && [self matches:_lease]) {
        DY778REEntry *entry=&_ledger.entries[_lease.token.index];
        if (DY778RETerminal(entry->state) && !_lease.submittedAt) { [self finish:entry->reason retry:NO]; return; }
        double elapsed=CACurrentMediaTime()-_ledger.openedAt;
        id panel=[self panelFor:_lease]; if (panel) _ownedPanel=panel;
        UIView *panelView=DY778REContainerView(panel);
        if (elapsed>DY778RE_OPEN_TIMEOUT || elapsed<0) { [self finish:panel ? DY778REReasonButton : DY778REReasonPanel retry:NO]; return; }
        if (!panel) return;
        if ([DY778REModelFlag(_lease.quiet.controller,@"isContainerLoadFailed") boolValue]) {
            [self finish:DY778REReasonPageError retry:NO]; return;
        }
        if (DY778REFindWebView(panelView)) {
            DY778RELease *lease=_lease;
            DY778REModernPage *page=[self readPageForLease:lease view:panelView knownIDs:_liveIDs];
            if (page.state==DY778REPageError) { [self finish:DY778REReasonPageError retry:NO]; return; }
            if (lease.submittedAt) {
                [self recordPage:page lease:lease];
                if (CACurrentMediaTime()-lease.submittedAt>=2.5 || DY778REPageStateIsDecisive(page.state,page.scan.targets.count,YES))
                    [self finish:DY778REReasonNone retry:NO];
                return;
            }
            if (!page.identified || !page.visible || !page.scan.complete) return;
            [self recordPage:page lease:lease];
            DY778REReason denied=DY778RECurrentProof(entry->proof,page.scan).veto;
            if (DY778REHardVeto(denied)) { [self finish:denied retry:NO]; return; }
            if (denied || page.scan.targets.count!=1 || !page.webPage) return;
            if (![lease.candidateFingerprint isEqual:page.webPage.fingerprint]) {
                lease.candidateFingerprint=page.webPage.fingerprint; lease.candidateAt=CACurrentMediaTime(); return;
            }
            if (CACurrentMediaTime()-lease.candidateAt<.4) return;
            DY778REMarkInspecting(&_ledger,lease.token); [self claimWebPage:page lease:lease]; return;
        }
        DY778REMarkInspecting(&_ledger,_lease.token);
        DY778REScan *scan=DY778REScanPanel(panelView);
        if (scan.conditionText.length) _conditionTexts[_lease.box]=scan.conditionText;
        if (scan.failed) { [self finish:DY778REReasonPageError retry:NO]; return; }
        if (!scan.complete) return;
        DY778REReason denied=DY778RECurrentProof(entry->proof,scan).veto;
        if (denied) { [self finish:denied retry:NO]; return; }
        if (scan.targets.count!=1) return;
        __weak typeof(self) weakSelf=self; DY778RELease *lease=_lease;
        BOOL activated=NO; _dispatchingClaim=YES;
        @try { activated=DY778REActivate(scan.targets.firstObject,panelView,lease.quiet,^BOOL {
            DY778RECoordinator *c=weakSelf; if (!c) return NO;
            DY778REReason reason=[c actionGate]; if (reason) { [c cancel:reason]; return NO; }
            if (![c matches:lease] || [c panelFor:lease]!=panel || ![c nativeReady:c.models[lease.box]]) return NO;

            DY778REScan *latest=DY778REScanPanel(panelView);
            if (!latest.complete || latest.failed || latest.visiblePrice!=scan.visiblePrice || latest.targets.count!=1 || latest.targets.firstObject.view!=scan.targets.firstObject.view ||
                latest.targets.firstObject.lynxUI!=scan.targets.firstObject.lynxUI || latest.targets.firstObject.eventTarget!=scan.targets.firstObject.eventTarget ||
                latest.targets.firstObject.control!=scan.targets.firstObject.control) return NO;
            DY778REProof finalProof=DY778RECurrentProof(DY778REModelProof(c.models[lease.box]),latest);
            return [c commitToken:lease.token proof:finalProof];
        }); } @finally { _dispatchingClaim=NO; }
        if (activated) {
            entry->eventSent=true;
            _status=@"已抢 · 等待开奖";
            [self notifySubmitted:lease];
        }
        return;
    }
    if (![self noOtherPanel]) { _status=@"请先关闭当前弹窗"; return; }
    int index=[self nextActionIndex:CACurrentMediaTime()]; if (index<0) return;
    if (!DY778REOrigShow || !DY778REOrigLynx || !DY778RECan(_fragment,@"showRedEnvelopeViewWith:","v","@")) {
        _status=@"当前红包暂不支持自动参与"; return;
    }
    DY778REEntry *entry=&_ledger.entries[index]; NSString *box=[NSString stringWithUTF8String:entry->box];
    DY778RELease *lease=[DY778RELease new]; lease.account=_account; lease.room=_room; lease.box=box; lease.fragment=_fragment;
    _lease=lease;
    if (![self nativeReady:_models[box]]) {

        entry->nextOpenAt=MAX(entry->nextOpenAt,CACurrentMediaTime()+1.0);
        _status=@"等待领取时间和状态更新"; return;
    }
    DY778REToken token;
    if ([self actionGate] || ![self noOtherPanel] || !DY778REAcquire(&_ledger,index,CACurrentMediaTime(),&token)) return;
    lease.token=token;
     objc_setAssociatedObject(_fragment,&DY778RETicketKey,lease,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak typeof(self) weakSelf=self; __weak DY778RELease *weakLease=lease;
    lease.quiet=[DY778REQuietSession beginWithHost:_host room:_room valid:^BOOL {
        return weakSelf && weakLease && ![weakSelf actionGate] && [weakSelf matches:weakLease] &&
            (weakLease.resultOnly || [weakSelf authorizedBox:weakLease.box]);
    }];
    if (!lease.quiet) { [self finish:DY778REReasonPanel retry:NO]; return; }
    _callingOpen=YES;
    @try {
        if (![self actionGate] && [self matches:lease])
            [lease.quiet perform:^{
                ((void(*)(id,SEL,id))objc_msgSend)(lease.fragment,NSSelectorFromString(@"showRedEnvelopeViewWith:"),self.models[box]);
            }];
        else [self cancel:[self actionGate] ?: DY778REReasonContext];
    } @finally { _callingOpen=NO; }
}
- (void)manualOpen:(id)fragment {
    if (_callingOpen || fragment!=_fragment) return;
    [self closeRoomQuiet]; _officialCandidate=nil; _officialTouchAt=CACurrentMediaTime(); _manualOpenUntil=_officialTouchAt+8;

    [self closeOwnedPanel]; DY778REYieldForDetails(&_ledger,CACurrentMediaTime()); DY778REQuietManualTakeover();
    if (_lease.modern && !_lease.cancelled) [self modernOpenedManually:_lease.manager];
    DY778RELease *ticket=objc_getAssociatedObject(fragment,&DY778RETicketKey);
    objc_setAssociatedObject(fragment,&DY778RETicketKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (ticket && ticket==_lease) {

        _ownedPanel=nil; DY778RECancel(&_ledger,DY778REReasonPanel); ticket.cancelled=YES; _lease=nil;
    }
}
- (BOOL)allowLynx:(id)fragment {
    DY778RELease *ticket=objc_getAssociatedObject(fragment,&DY778RETicketKey);
    if (!ticket || ![ticket.box isEqual:DY778REBoxID(DY778REModelValue(DY778REModelValue(fragment,@"store"),@"currentShowingRedEnvelope"))]) return YES;

    if (!NSThread.isMainThread || [self actionGate] || ![self matches:ticket] || ticket.delivered ||
        CACurrentMediaTime()-_ledger.openedAt>DY778RE_OPEN_TIMEOUT || _retiringPanel || DY778LiveAssistantPresentationBlocksAutomation(_host)) { ticket.cancelled=YES; return NO; }
    ticket.delivered=YES; return YES;
}
- (void)tick {
    if (_ticking) return; _ticking=YES;
    @try {
        NSString *account=DY778REID(DY778CurrentAccountID());
        if (![_account isEqual:account] && _historyContext.length) _boundAt=CACurrentMediaTime();
        _account=account;
        NSString *context=[NSString stringWithFormat:@"%@/%@",_account ?: @"",_room ?: @""];
        if (![_historyContext isEqual:context]) { _officialController=nil; _manualOpenUntil=0; [self closeRoomQuiet]; _ledger.visitPause=DY778REReasonNone; [_failureDetails removeAllObjects]; [_visitIDs removeAllObjects]; _lastProgressNotice=nil; [self clearDiscovery]; [_history removeAllObjects]; [_results removeAllObjects]; [_pageStates removeAllObjects]; [_conditionTexts removeAllObjects]; _historyContext=context; }
        [self selectFragment];

        [self refreshDiscovery];

        if (_store && ![self modernSource] && _hostActive && DY778REHostVisible(_host) && _appActive && !DY778REAnonymous() &&
            !DY778LiveIdentityBlocksAutomation() && DY778Bool(@"redEnvelope.enabled") &&
            CACurrentMediaTime()-_boundAt>1.5 && !objc_getAssociatedObject(_store,&DY778REFetchKey) &&
            DY778RECan(_store,@"fetchAllRedEnvelopesInRoom","v","")) {
            objc_setAssociatedObject(_store,&DY778REFetchKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            ((void(*)(id,SEL))objc_msgSend)(_store,NSSelectorFromString(@"fetchAllRedEnvelopesInRoom"));
        }

        if ((_store || _discoverySnapshot) && _appActive && !DY778REAnonymous() && DY778Bool(@"redEnvelope.enabled")) [self readSnapshot:NO];
        DY778REReason gate=[self baseGate];
        if (gate) { [self cancel:gate]; } else {
            BOOL bound=DY778REBind(&_ledger,_account.UTF8String,_room.UTF8String,NO,NO,YES,YES);
            if (bound) {
                [self readSnapshot:YES];
                for (NSString *box in _order) [self notifyPaidParticipationForBox:box];
                _status=_order.count ? @"仅展示；自动参与已关闭" : @"当前暂无红包";
                if (DY778REAutomatic()) { _status=DY778Bool(@"redEnvelope.allowOneDiamond") ? @"参与免费和明确需 1 钻的红包" : @"仅自动参与明确免费且无条件的红包"; [self drive]; }
                else if (_ledger.active>=0 || _roomQuiet) [self cancel:DY778REReasonDisabled];
            } else _status=DY778REReasonText(_ledger.visitPause ?: _ledger.stopReason);
        }
        [self notifyProgress]; [self render];
    } @catch (__unused NSException *e) {

        [self cancel:DY778REReasonUnknown]; [self render];
    }
    @finally { _ticking=NO; }
}
- (DY778REEntry *)selectedEntry {
    if (!_selectedID || !_account || !_room) return NULL;
    for (size_t i=0;i<_ledger.count;i++) { DY778REEntry *entry=&_ledger.entries[i];
        if (!strcmp(entry->box,_selectedID.UTF8String) && !strcmp(entry->account,_account.UTF8String) && !strcmp(entry->room,_room.UTF8String)) return entry; }
    return NULL;
}
- (NSString *)entryStatus:(DY778REEntry *)entry {
    NSDictionary *receipt=_results[_selectedID ?: @""];
    if (receipt) {
        BOOL paid=NO;
        DY778RECostNotice(entry,receipt,&paid);
        NSString *fee=paid ? @" · 已花费 1 钻石" : @"";
        if ([receipt[@"succeed"] boolValue]) return [@"已中奖，请在官方页面查看所得" stringByAppendingString:fee];
        NSString *text=receipt[@"text"];
        if ([text containsString:@"已抢光"]) return [@"红包已抢光" stringByAppendingString:fee];
        if ([text containsString:@"擦肩而过"] || [text containsString:@"未中奖"]) return [@"本次未中奖" stringByAppendingString:fee];
        return [@"未领取到红包，请查看官方结果" stringByAppendingString:fee];
    }
    DY778REPageState page=[_pageStates[_selectedID ?: @""] integerValue];
    if (page==DY778REPageWon) return @"官方页面显示已中奖，请查看所得奖励";
    if (page==DY778REPageMissed) return @"页面显示本次未中奖";
    if (page==DY778REPageEmpty) return @"页面显示红包已抢光";
    if (page==DY778REPageWaiting || (entry && entry->pageWaiting)) return entry && entry->participationConfirmed ? @"已抢 · 等待开奖" : @"等待开奖 · 可查看官方红包确认参与状态";
    if (_ledger.visitPause && (!entry || !entry->claims)) return DY778REReasonText(_ledger.visitPause);
    if (entry && entry->claims) return entry->participationConfirmed ? @"已抢 · 等待开奖" : @"本次抢红包未确认，可查看官方红包";
    if (entry && DY778RETerminal(entry->state) && !entry->claims)
        return _failureDetails[_selectedID ?: @""] ?: DY778REReasonText(entry->reason);
    NSString *conditionText=_conditionTexts[_selectedID ?: @""];
    if (conditionText.length) {
        DY778REProof conditionProof=([self modernSource] ? DY778REModernModelProof(_models[_selectedID ?: @""]) : DY778REModelProof(_models[_selectedID ?: @""]));
        DY778REProof selected=DY778REMergeProof(conditionProof,DY778REReadText(conditionText.UTF8String,true));
        if (selected.oneDiamond && DY778Bool(@"redEnvelope.allowOneDiamond") && (!entry || !entry->claims)) return @"需 1 钻 · 等待核对抢按钮";
        DY778REReason condition=selected.veto;
        NSString *reason=(condition==DY778REReasonFans || condition==DY778REReasonPaid ||
                           condition==DY778REReasonFollow || condition==DY778REReasonTask) ? DY778REReasonText(condition) : @"不会自动参与";
        return [NSString stringWithFormat:@"参与条件：%@ · %@", conditionText, reason];
    }
    id info=DY778REModelValue(_models[_selectedID ?: @""],@"info");
    if ([DY778REModelFlag(info,@"isTimeOut") boolValue]) return @"红包已结束";
    DY778REProof modelProof=[self modernSource] ? DY778REModernModelProof(_models[_selectedID ?: @""]) : DY778REModelProof(_models[_selectedID ?: @""]);
    if (modelProof.oneDiamond && DY778Bool(@"redEnvelope.allowOneDiamond")) return @"需 1 钻 · 等待核对抢按钮";
    DY778REReason knownCondition=modelProof.veto;
    if (knownCondition==DY778REReasonPaid || knownCondition==DY778REReasonFans || knownCondition==DY778REReasonFollow || knownCondition==DY778REReasonTask)
        return DY778REReasonText(knownCondition);
    if ((!entry || (!entry->present && !entry->claims)) && ![_liveIDs containsObject:_selectedID ?: @""]) return [_discoveredIDs containsObject:_selectedID ?: @""] ?
        @"等待确认红包条件，可点按直播间原有红包入口查看" : @"红包已结束，可在最近参与记录中查看";
    if (!entry) return DY778REReasonText(DY778REEligibility(DY778REModelProof(_models[_selectedID ?: @""])));
    if (DY778RETerminal(entry->state) && _failureDetails[_selectedID ?: @""]) return _failureDetails[_selectedID ?: @""];
    switch (entry->state) {
        case DY778REWaiting: return entry->joinBeforeDraw ? @"等待参与开奖" : entry->clockKnown ? @"等待领取时间" : @"倒计时待更新";
        case DY778REOpening: return @"正在检查红包";
        case DY778REInspecting: return @"正在确认领取条件";
        case DY778RESubmitted: return entry->participationConfirmed ? @"已抢 · 等待开奖" : @"本次抢红包未确认，可查看官方红包";
        case DY778REReceived: return @"原生状态已更新，请查看官方开奖结果";
        case DY778REExhausted: return @"本次未能完成参与，已停止自动尝试";
        case DY778RESkipped: case DY778RECancelled: return DY778REReasonText(entry->reason);
    }
    return @"状态无法确认";
}
- (void)step:(int)direction {
    NSArray *ids=[self visibleEnvelopeIDs];
    if (!ids.count) return; NSUInteger i=[ids indexOfObject:_selectedID ?: @""]; if (i==NSNotFound) i=0;
    _selectedID=ids[DY778REDisplayStep(i,ids.count,direction)]; [self render];
}
- (void)presentDetails {
    if (!_hostActive || !_host.viewIfLoaded.window || DY778REAnonymous() || !DY778Bool(@"redEnvelope.enabled") || self.panel.presentingViewController) return;
    if (DY778REHostHasPanel(_host)) { DY778Toast(@"请先关闭当前弹窗"); return; }
    NSArray *available=[self visibleEnvelopeIDs];
    if (!available.count) { DY778Toast(@"当前暂无有效红包，等待新的红包发放"); return; }
    if (![available containsObject:_selectedID ?: @""]) _selectedID=available.firstObject;
    DY778REPanel *panel=[DY778REPanel new]; self.panel=panel;
    __weak typeof(self) weakSelf=self; __weak DY778REPanel *weakPanel=panel;
    panel.step=^(int direction) { [weakSelf step:direction]; };
    panel.changed=^{
        DY778RECoordinator *c=weakSelf; DY778REPanel *p=weakPanel;
        if (!c || !p) return;
        if (p.automatic.on && (DY778REAnonymous() || DY778LiveIdentityAutomaticActionsPaused())) {
            DY778Toast(@"当前隐身或游客身份下自动参与暂时暂停，原设置会在恢复账号身份后继续");
            [c render]; return;
        }
        if (p.automatic.on) DY778REResumeVisit(&c->_ledger);
        else { [c closeRoomQuiet]; [c closeOwnedPanel]; c.lease.cancelled=YES; DY778REPauseVisit(&c->_ledger,DY778REReasonStopped); }
        [c refresh];
    };
    panel.closed=^{ DY778RECoordinator *c=weakSelf; if (c.panel==weakPanel) c.panel=nil; [c render]; };
    panel.modalPresentationStyle=UIModalPresentationOverFullScreen; panel.modalTransitionStyle=UIModalTransitionStyleCrossDissolve;
    DY778LiveAssistantPanelRegister(panel,_host);
    [panel loadViewIfNeeded]; [self render];
    [_host presentViewController:panel animated:!UIAccessibilityIsReduceMotionEnabled() completion:nil];
}
- (NSArray<NSString *> *)visibleEnvelopeIDs {
    NSMutableArray *ids=[NSMutableArray new];
    for (NSString *box in _order) if ([self boxAvailable:box]) [ids addObject:box];
    return ids;
}

- (void)render {
    [self updateEntranceTouchObserver];
    UIView *parent=_host.viewIfLoaded;
    if (!_hostActive || !_appActive || !DY778REHostVisible(_host) || DY778LiveIdentityGuestForRoom(_room) || !DY778Bool(@"redEnvelope.enabled") || atomic_load(&DY778REStopped)) {
        [_card removeFromSuperview];
        [self.panel dismissViewControllerAnimated:NO completion:nil]; self.panel=nil; return;
    }
    NSArray<NSString *> *visibleIDs=[self visibleEnvelopeIDs];
    if (visibleIDs.count && ![visibleIDs containsObject:_selectedID ?: @""]) _selectedID=visibleIDs.firstObject;
    if (!visibleIDs.count) [_card removeFromSuperview];
    if (!_card && visibleIDs.count) {
        _card=[[DY778RECard alloc] initWithFrame:CGRectZero]; _card.positionKey=@"redEnvelope.entryPosition";
        _card.overlayRole=DY778LiveOverlayRoleRedEnvelope; _card.symbol.image=DY778MenuIcon(@"dy778.redEnvelope");
        _card.symbol.tintColor=[DY778Accent() resolvedColorWithTraitCollection:[UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark]];
        _card.accessibilityHint=@"点按打开红包助手，可拖动位置";
        [_card addTarget:self action:@selector(presentDetails) forControlEvents:UIControlEventTouchUpInside];
    }
    _card.symbol.tintColor=[DY778Accent() resolvedColorWithTraitCollection:[UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark]];
    if (visibleIDs.count && _card.superview!=parent) [parent addSubview:_card];
    _card.hidden=!visibleIDs.count || DY778LiveOverlaysHidden(_host) || !DY778Bool(@"redEnvelope.showEntry") || self.panel!=nil || DY778REHostHasPanel(_host);
    if (_card.superview==parent) { [_card fitInParent]; [parent bringSubviewToFront:_card]; }
    NSUInteger index=[visibleIDs indexOfObject:_selectedID ?: @""]; if (index==NSNotFound) index=0;
    DY778REEntry *entry=[self selectedEntry]; id model=_models[_selectedID ?: @""];
    double remaining=entry ? DY778RERemaining(entry,CACurrentMediaTime()) : [self remainingForModel:model];
    NSString *clock=!_order.count ? @"暂无红包" : !isfinite(remaining) || remaining<0 ? @"时间待更新" : remaining>0 ?
        [NSString stringWithFormat:@"%02ld:%02ld",(long)ceil(remaining)/60,(long)ceil(remaining)%60] : @"等待领取结果";
    if (_results[_selectedID ?: @""]) clock=[_results[_selectedID][@"succeed"] boolValue] ? @"已中奖" : @"已结束";
    else if (_order.count && ![_liveIDs containsObject:_selectedID ?: @""] && ![_discoveredIDs containsObject:_selectedID ?: @""]) clock=@"历史红包";
    if (!_order.count && !_listLoaded && (!_store || [self modernSource])) clock=_listIssue.length ? @"暂未获取" : @"正在读取";
    DY778REPageState pageState=[_pageStates[_selectedID ?: @""] integerValue];
    if (!_results[_selectedID ?: @""]) {
        if (pageState==DY778REPageWon) clock=@"已中奖";
        else if (pageState==DY778REPageMissed) clock=@"未中奖";
        else if (pageState==DY778REPageEmpty) clock=@"已抢光";
        else if (pageState==DY778REPageWaiting && (!isfinite(remaining) || remaining<=0)) clock=@"等待开奖";
    }
    _card.detail.text=DY778Bool(@"redEnvelope.compact") ? @"" : _order.count ? (remaining>=0 && isfinite(remaining) ? clock : [NSString stringWithFormat:@"%lu个",(unsigned long)visibleIDs.count]) : @"红包";
    _card.accessibilityLabel=[NSString stringWithFormat:@"红包助手，共%lu个，%@",(unsigned long)visibleIDs.count,clock]; [_card setNeedsLayout];
    DY778REReason gate=[self baseGate];
    NSString *detail=gate ? DY778REReasonText(gate) : _snapshotIssue ?: (_order.count ? [self entryStatus:entry] : @"等待当前直播间发放红包");
    if (!_fragment) detail=_order.count ? [self entryStatus:entry] : _listIssue ?: (_listLoaded ? @"当前直播间暂无可识别的红包" : @"正在读取当前直播间的红包列表");
    if (_results[_selectedID ?: @""]) detail=[self entryStatus:entry];
    _status=detail;
    if (self.panel) {
        NSString *title=DY778REString(DY778REModelValue(model,@"title"));
        if (!title.length) title=DY778REString(DY778REModelValue(DY778REModelValue(model,@"meta"),@"titleDesc"));
        self.panel.titleLabel.text=title.length ? title : @"红包助手";
        NSNumber *amount=DY778REModelFlag(model,@"diamondCount");
        self.panel.amountLabel.text=amount.longLongValue>0 ? [NSString stringWithFormat:@"红包总价值 %@ 抖钻",amount] : @"";
        DY778REProof conditionProof=[self modernSource] ? DY778REModernModelProof(model) : DY778REModelProof(model);
        DY778REReason condition=DY778REMergeProof(conditionProof,DY778REReadText([_conditionTexts[_selectedID ?: @""] UTF8String],true)).veto;
        self.panel.stateLabel.textColor=[detail containsString:@"需 1 钻"] ? UIColor.systemRedColor : DY778REHardVeto(condition) ? UIColor.systemOrangeColor :
            (_results[_selectedID ?: @""] && [_results[_selectedID][@"succeed"] boolValue]) ? UIColor.systemGreenColor : UIColor.secondaryLabelColor;
        NSDictionary *receipt=_results[_selectedID ?: @""];
        NSString *reward=@"";
        if ([receipt[@"succeed"] boolValue]) {
            if ([receipt[@"giftName"] length]) reward=[@"本次获得：" stringByAppendingString:receipt[@"giftName"]];
            else if ([receipt[@"giftId"] longLongValue]>0) reward=@"已获得礼物，请查看背包";
            else if ([receipt[@"cashCount"] longLongValue]>0) reward=@"已获得现金奖励，金额请查看官方页面";
            else if ([receipt[@"diamondCount"] longLongValue]>0) reward=[NSString stringWithFormat:@"本次获得 %@ 抖钻",receipt[@"diamondCount"]];
        }
        self.panel.rewardLabel.text=reward; self.panel.rewardLabel.hidden=!reward.length;
        self.panel.clockLabel.text=clock;
        self.panel.progressLabel.text=[self progressText];
        self.panel.stateLabel.text=detail;
        self.panel.pageLabel.text=visibleIDs.count ? [NSString stringWithFormat:@"%lu / %lu · 左右切换",(unsigned long)index+1,(unsigned long)visibleIDs.count] : @"当前红包已结束";
        self.panel.previous.enabled=self.panel.next.enabled=visibleIDs.count>1;
        self.panel.automatic.on=DY778REAutomatic() && !_ledger.visitPause;
        self.panel.automatic.enabled=YES;
    }
}

@end

void DY778REObserveOfficialContainer(id container) {
    if (NSThread.isMainThread) {
        @try { [[DY778RECoordinator shared] officialContainer:container]; }
        @catch (__unused NSException *e) {}
    }
}

@interface DY778RedEnvelopeHistoryController : UITableViewController
@property(nonatomic,copy) NSArray<NSDictionary *> *items;
@end
@implementation DY778RedEnvelopeHistoryController
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title=@"最近参与记录"; DY778StyleController(self);
    self.tableView.rowHeight=UITableViewAutomaticDimension; self.tableView.estimatedRowHeight=88;
    self.tableView.backgroundColor=DY778Background(); self.tableView.showsVerticalScrollIndicator=NO;
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"清空" style:UIBarButtonItemStylePlain target:self action:@selector(clear)];
    self.navigationItem.rightBarButtonItem.tintColor=DY778Accent(); [self reload];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; DY778StyleController(self); [self reload]; }
- (void)reload {
    NSString *account=DY778CurrentAccountID() ?: @""; NSMutableArray *items=[NSMutableArray new];
    for (NSDictionary *record in DY778RERecentRecords([DY778RECoordinator shared].records,NSDate.date.timeIntervalSince1970)) if ([record[@"account"] isEqual:account]) [items addObject:record];
    [items sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [b[@"updated"] compare:a[@"updated"]];
    }];
    self.items=items;
    UILabel *empty=[[UILabel alloc] initWithFrame:CGRectZero]; empty.numberOfLines=0; empty.textAlignment=NSTextAlignmentCenter;
    empty.textColor=UIColor.secondaryLabelColor; empty.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody]; empty.adjustsFontForContentSizeCategory=YES;
    empty.text=@"还没有红包记录\n\n开启红包助手并进入直播间后，\n自动参与和官方结果会保存在这里。";
    self.tableView.backgroundView=self.items.count ? nil : empty; self.navigationItem.rightBarButtonItem.enabled=self.items.count>0; [self.tableView reloadData];
}
- (NSString *)dateText:(NSNumber *)value {
    NSDateFormatter *formatter=[NSDateFormatter new]; formatter.dateFormat=@"MM-dd HH:mm:ss";
    return [formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:value.doubleValue]];
}
- (NSString *)statusText:(NSDictionary *)record {
    NSString *text=record[@"statusText"];
    if ([record[@"status"] isEqual:@"submitted"]) {
        if (![text isKindOfClass:NSString.class] || !text.length || [text containsString:@"未确认"])
            return @"本次抢红包未确认，可查看官方红包";
        if ([text containsString:@"已发送参与"] || [text containsString:@"已触发红包"])
            return @"已抢 · 等待开奖";
        if ([text containsString:@"提交"]) return @"抢红包结果待确认，可查看官方红包";
    }
    if ([text isKindOfClass:NSString.class] && text.length) return text;
    NSDictionary *names=@{@"won":@"已中奖",@"result":@"已收到官方结果",@"submitted":@"已抢 · 等待开奖",@"pageWaiting":@"页面显示等待开奖",@"waiting":@"等待倒计时或官方领取时间",@"condition":@"存在参与条件，未自动操作",@"missed":@"本次未中奖",@"ended":@"红包已结束",@"skipped":@"本次未自动操作"};
    return names[record[@"status"]] ?: @"状态待确认";
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.items.count; }
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"只显示当前账号最近 30 天的记录，最多 200 条。同一账号每场直播至多自动尝试一次 1 钻参与，费用与结果以官方记录为准。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSDictionary *record=self.items[indexPath.row]; UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.backgroundColor=DY778CardBackground(); cell.textLabel.text=record[@"title"] ?: @"红包"; cell.textLabel.numberOfLines=0;
    cell.textLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline]; cell.textLabel.adjustsFontForContentSizeCategory=YES;
    NSString *room=record[@"roomTitle"] ?: @"直播间"; cell.detailTextLabel.text=[NSString stringWithFormat:@"%@ · %@\n%@",[self dateText:record[@"updated"]],room,[self statusText:record]];
    cell.detailTextLabel.numberOfLines=0; cell.detailTextLabel.textColor=UIColor.secondaryLabelColor; cell.detailTextLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]; cell.detailTextLabel.adjustsFontForContentSizeCategory=YES;
    BOOL won=[record[@"succeed"] boolValue] || [record[@"status"] isEqual:@"won"];
    cell.imageView.image=DY778MenuIcon(won ? @"checkmark.seal.fill" : @"dy778.redEnvelope"); cell.imageView.tintColor=won ? UIColor.systemGreenColor : DY778Accent();
    cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator; return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES]; NSDictionary *record=self.items[indexPath.row];
    UIViewController *detail=[UIViewController new]; detail.title=@"红包记录"; DY778StyleController(detail);
    UITextView *text=[UITextView new]; text.translatesAutoresizingMaskIntoConstraints=NO; text.editable=NO; text.selectable=YES;
    text.backgroundColor=DY778Background(); text.textColor=UIColor.labelColor; text.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody]; text.adjustsFontForContentSizeCategory=YES; text.textContainerInset=UIEdgeInsetsMake(22,18,28,18); [detail.view addSubview:text];
    NSMutableString *body=[NSMutableString stringWithFormat:@"%@\n%@\n\n状态\n%@\n\n参与条件\n%@\n\n时间\n%@\n\n房间：%@\n红包 ID：%@",record[@"title"] ?: @"红包",record[@"roomTitle"] ?: @"直播间",[self statusText:record],record[@"condition"] ?: @"未记录",[self dateText:record[@"updated"]],record[@"room"] ?: @"",record[@"box"] ?: @""];
    if ([record[@"text"] length]) [body appendFormat:@"\n\n官方说明：%@",record[@"text"]];
    if ([record[@"succeed"] boolValue]) {
        if ([record[@"giftName"] length]) [body appendFormat:@"\n本次获得：%@",record[@"giftName"]];
        else if ([record[@"giftId"] longLongValue]>0) [body appendString:@"\n本次获得礼物，请查看背包"];
        else if ([record[@"cashCount"] longLongValue]>0) [body appendString:@"\n本次获得现金奖励，金额请查看官方页面"];
        else if ([record[@"diamondCount"] longLongValue]>0) [body appendFormat:@"\n本次获得：%@ 抖钻",record[@"diamondCount"]];
    }
    [NSLayoutConstraint activateConstraints:@[[text.topAnchor constraintEqualToAnchor:detail.view.safeAreaLayoutGuide.topAnchor],[text.bottomAnchor constraintEqualToAnchor:detail.view.bottomAnchor],[text.leadingAnchor constraintEqualToAnchor:detail.view.leadingAnchor],[text.trailingAnchor constraintEqualToAnchor:detail.view.trailingAnchor]]];
    text.text=body; [self.navigationController pushViewController:detail animated:YES];
}
- (void)clear {
    NSString *account=DY778CurrentAccountID() ?: @"";
    __weak typeof(self) weakSelf=self; DY778Confirm(self,@"清空最近参与记录",@"清空当前账号的红包记录。不会影响正在进行的直播间处理。",@"清空记录",YES,^{
        if (![account isEqual:DY778CurrentAccountID() ?: @""]) { [weakSelf reload]; return; }
        DY778RECoordinator *coordinator=[DY778RECoordinator shared];
        NSIndexSet *indexes=[coordinator.records indexesOfObjectsPassingTest:^BOOL(NSDictionary *record,NSUInteger idx,BOOL *stop){ return [record[@"account"] isEqual:account]; }];
        [indexes enumerateIndexesUsingBlock:^(NSUInteger idx,BOOL *stop) {
            NSDictionary *record=coordinator.records[idx];
            coordinator.recordObservations[[NSString stringWithFormat:@"%@/%@/%@",record[@"account"],record[@"room"],record[@"box"]]]=record;
        }];
        [coordinator.records removeObjectsAtIndexes:indexes]; [DY778Preferences() setObject:coordinator.records forKey:@"redEnvelope.records"]; [weakSelf reload];
    });
}
@end

static void DY778REAppear(id object, SEL selector, BOOL animated) {
    ((void(*)(id,SEL,BOOL))DY778REOrigAppear)(object,selector,animated);
    DY778REMain(^{ [[DY778RECoordinator shared] enter:object]; });
}
static void DY778REEnter(id object, SEL selector, id room) {
    ((void(*)(id,SEL,id))DY778REOrigEnter)(object,selector,room);
    DY778REMain(^{ [[DY778RECoordinator shared] enter:object]; });
}
static IMP DY778REOrigClosed;
static void DY778REClosed(id object,SEL selector,id room,unsigned long long type) {
    [[DY778RECoordinator shared] leave:object];
    ((void(*)(id,SEL,id,unsigned long long))DY778REOrigClosed)(object,selector,room,type);
}
static void DY778RELeave(id object, SEL selector) {
    DY778REMain(^{ [[DY778RECoordinator shared] leave:object]; });
    ((void(*)(id,SEL))DY778REOrigLeave)(object,selector);
}
static void DY778REResign(id object, SEL selector, id room) {
    DY778REMain(^{ [[DY778RECoordinator shared] suspend:object]; });
    ((void(*)(id,SEL,id))DY778REOrigResign)(object,selector,room);
}
static void DY778REActive(id object, SEL selector, id room) {
    ((void(*)(id,SEL,id))DY778REOrigActive)(object,selector,room);
    DY778REMain(^{ [[DY778RECoordinator shared] enter:object]; });
}
static void DY778REMount(id object, SEL selector) {
    objc_setAssociatedObject(object,&DY778REAccountKey,DY778CurrentAccountID() ?: @"",OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(object,&DY778REMountKey,@(CACurrentMediaTime()),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    ((void(*)(id,SEL))DY778REOrigMount)(object,selector); [[DY778RECoordinator shared] registerFragment:object];
}
static void DY778REBindFragment(id object, SEL selector) {
    ((void(*)(id,SEL))DY778REOrigBind)(object,selector); [[DY778RECoordinator shared] registerFragment:object];
}
static void DY778REUnmount(id object, SEL selector) {
    [[DY778RECoordinator shared] unregisterFragment:object]; ((void(*)(id,SEL))DY778REOrigUnmount)(object,selector);
}
static void DY778RESetStore(id object, SEL selector, id store) {
    ((void(*)(id,SEL,id))DY778REOrigSetStore)(object,selector,store); [[DY778RECoordinator shared] registerFragment:object];
}
static void DY778REShow(id object, SEL selector, id box) {
    DY778RECoordinator *c=[DY778RECoordinator shared]; [c registerFragment:object];
    if (c.callingOpen || !NSThread.isMainThread) { ((void(*)(id,SEL,id))DY778REOrigShow)(object,selector,box); return; }
    [c manualOpen:object];
    DY778REQuietPerformManual(^{ ((void(*)(id,SEL,id))DY778REOrigShow)(object,selector,box); });
}
static void DY778REShowDefault(id object, SEL selector) {
    DY778RECoordinator *c=[DY778RECoordinator shared];
    if (c.callingOpen || !NSThread.isMainThread) { ((void(*)(id,SEL))DY778REOrigShowDefault)(object,selector); return; }
    [c manualOpen:object];
    DY778REQuietPerformManual(^{ ((void(*)(id,SEL))DY778REOrigShowDefault)(object,selector); });
}
static void DY778RELynx(id object, SEL selector, id url) {
    [[DY778RECoordinator shared] registerFragment:object];
    if (![[DY778RECoordinator shared] allowLynx:object]) return;
    id previous=DY778REOpeningFragment;
    if (NSThread.isMainThread) DY778REOpeningFragment=object;
    @try { ((void(*)(id,SEL,id))DY778REOrigLynx)(object,selector,url); }
    @finally { if (NSThread.isMainThread) DY778REOpeningFragment=previous; }
}
static IMP DY778REOrigHybrid;
static id DY778REOpenHybrid(id object,SEL selector,id schema,id params,id props,id completion) {
    id container=((id(*)(id,SEL,id,id,id,id))DY778REOrigHybrid)(object,selector,schema,params,props,completion);
    if (NSThread.isMainThread && DY778REOpeningFragment && container) {
        DY778RELease *ticket=objc_getAssociatedObject(DY778REOpeningFragment,&DY778RETicketKey);
        if (ticket.delivered && !ticket.cancelled && ticket.fragment==DY778REOpeningFragment &&
            [[DY778RECoordinator shared] matches:ticket]) ticket.container=container;
    }
    return container;
}
static IMP DY778REOrigRoomBind, DY778REOrigRemoteReady;
static void DY778RERoomBind(id object,SEL selector,id room,id context,id track) {
    ((void(*)(id,SEL,id,id,id))DY778REOrigRoomBind)(object,selector,room,context,track);
    [[DY778RECoordinator shared] registerFragment:object];
}
static void DY778RERemoteReady(id object,SEL selector,id room) {
    ((void(*)(id,SEL,id))DY778REOrigRemoteReady)(object,selector,room);
    [[DY778RECoordinator shared] registerFragment:object];
}
static IMP DY778REOrigLynxParams, DY778REOrigResultArray;
static IMP DY778REOrigStoreMount, DY778REOrigStoreRoom, DY778REOrigStoreQueue, DY778REOrigFetch, DY778REOrigFetchAPI, DY778REOrigLayout;
static id DY778RELynxParams(id object,SEL selector,id models,BOOL result) {
    id params=((id(*)(id,SEL,id,BOOL))DY778REOrigLynxParams)(object,selector,models,result);
    [[DY778RECoordinator shared] registerFragment:object];
    id store=DY778REModelValue(object,@"store");
    [[DY778RECoordinator shared] receiveList:models store:store room:DY778REFragmentRoom(object) account:objc_getAssociatedObject(object,&DY778REAccountKey) session:objc_getAssociatedObject(store,&DY778REStoreSessionKey)];
    return params;
}
static void DY778REResultArray(id object,SEL selector,id result) {
    ((void(*)(id,SEL,id))DY778REOrigResultArray)(object,selector,result);
    [[DY778RECoordinator shared] registerStore:object];
}
static void DY778REStoreMount(id object,SEL selector) {
    objc_setAssociatedObject(object,&DY778REStoreSessionKey,[NSObject new],OBJC_ASSOCIATION_RETAIN);
    objc_setAssociatedObject(object,&DY778REListKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(object,&DY778REFetchKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    ((void(*)(id,SEL))DY778REOrigStoreMount)(object,selector);
    [[DY778RECoordinator shared] registerStore:object];
}
static void DY778REStoreRoom(id object,SEL selector,id room) {
    ((void(*)(id,SEL,id))DY778REOrigStoreRoom)(object,selector,room);
    [[DY778RECoordinator shared] registerStore:object];
}
static void DY778REStoreQueue(id object,SEL selector,id queue) {
    ((void(*)(id,SEL,id))DY778REOrigStoreQueue)(object,selector,queue);
    [[DY778RECoordinator shared] registerStore:object];
}
static void DY778REFetch(id object,SEL selector) {
    [[DY778RECoordinator shared] registerStore:object];
    objc_setAssociatedObject(object,&DY778REFetchKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    void *previous=DY778REFetchStore; DY778REFetchStore=(__bridge void *)object;
    @try { ((void(*)(id,SEL))DY778REOrigFetch)(object,selector); }
    @finally { DY778REFetchStore=previous; }
}
static id DY778REFetchAPI(id object,SEL selector,id room) {
    id signal=((id(*)(id,SEL,id))DY778REOrigFetchAPI)(object,selector,room);
    id store=(__bridge id)DY778REFetchStore;
    Class signalClass=NSClassFromString(@"RACSignal");
    if (!store || !signalClass || ![signal isKindOfClass:signalClass] || !DY778RECan(signal,@"doNext:","@","@")) return signal;
    NSString *roomID=DY778LiveContextRoomID(room), *account=[DY778CurrentAccountID() copy];
    if (!roomID.length || !account.length) return signal;
    __weak id weakStore=store; id session=objc_getAssociatedObject(store,&DY778REStoreSessionKey);

    @try {
        id observed=((id(*)(id,SEL,id))objc_msgSend)(signal,NSSelectorFromString(@"doNext:"),^(id models) {
            [[DY778RECoordinator shared] receiveList:models store:weakStore room:roomID account:account session:session];
        });
        return observed ?: signal;
    } @catch (__unused NSException *e) { return signal; }
}
static void DY778RELayout(id object,SEL selector) {
    ((void(*)(id,SEL))DY778REOrigLayout)(object,selector);
    if (![objc_getAssociatedObject(object,&DY778REHostInactiveKey) boolValue] && DY778REHostVisible(object))
        DY778REMain(^{ [[DY778RECoordinator shared] enter:object]; });
}
static IMP DY778REOrigTouchEvent;
static BOOL DY778REObserveTouchEvent(id emitter, SEL cmd, id event) {
    DY778RECoordinator *c=NSThread.isMainThread ? [DY778RECoordinator shared] : nil;
    if (c && DY778Bool(@"redEnvelope.enabled")) {
        @try { [c officialTouch:event]; } @catch (__unused NSException *error) {}
    }
    return ((BOOL(*)(id,SEL,id))DY778REOrigTouchEvent)(emitter,cmd,event);
}
static IMP DY778REOrigEntranceTap;
static void DY778REEntranceTap(id object,SEL selector) {
    DY778RECoordinator *c=[DY778RECoordinator shared];
    id owner=[c modernSource] ? c.manager : c.fragment;
    if (!NSThread.isMainThread || c.callingOpen || DY778REModelValue(owner,@"smallRedEnvelopeView")!=object ||
        ![c nativeEntranceAttached]) { ((void(*)(id,SEL))DY778REOrigEntranceTap)(object,selector); return; }
    if ([c modernSource]) [c modernOpenedManually:owner]; else [c manualOpen:owner];
    DY778REQuietPerformManual(^{ ((void(*)(id,SEL))DY778REOrigEntranceTap)(object,selector); });
}
static IMP DY778REOrigManagerCreate, DY778REOrigManagerReady, DY778REOrigManagerMessage;
static void DY778REManagerMessage(id object,SEL selector,id message) {
    ((void(*)(id,SEL,id))DY778REOrigManagerMessage)(object,selector,message);
    Class cls=NSClassFromString(@"HTSLiveLuckyBoxMessage");
    if (cls && [message isKindOfClass:cls]) [[DY778RECoordinator shared] nativeBoxChanged:object];
}
static void DY778REManagerCreate(id object,SEL selector,id data,id animation,BOOL show) {
    ((void(*)(id,SEL,id,id,BOOL))DY778REOrigManagerCreate)(object,selector,data,animation,show);
    [[DY778RECoordinator shared] nativeBoxChanged:object];
}
static void DY778REManagerReady(id object,SEL selector) {
    ((void(*)(id,SEL))DY778REOrigManagerReady)(object,selector);
    [[DY778RECoordinator shared] nativeBoxChanged:object];
}
static IMP DY778REOrigManagerOpen, DY778REOrigManagerRemove;
static void DY778REManagerRemove(id object,SEL selector) {
    BOOL existed=DY778REModelValue(object,@"smallRedEnvelopeView")!=nil;
    ((void(*)(id,SEL))DY778REOrigManagerRemove)(object,selector);
    if (existed && !DY778REModelValue(object,@"smallRedEnvelopeView")) [[DY778RECoordinator shared] entranceRemoved:object];
}
static void DY778REManagerOpen(id object,SEL selector) {
    DY778RECoordinator *c=[DY778RECoordinator shared];
    if (c.callingOpen || !NSThread.isMainThread) { ((void(*)(id,SEL))DY778REOrigManagerOpen)(object,selector); return; }
    [c modernOpenedManually:object];
    DY778REQuietPerformManual(^{ ((void(*)(id,SEL))DY778REOrigManagerOpen)(object,selector); });
}
static IMP DY778REOrigManagerBind, DY778REOrigManagerRoom, DY778REOrigManagerSubscribe, DY778REOrigBackend;
static void DY778REManagerBind(id object, SEL selector) {
    ((void(*)(id,SEL))DY778REOrigManagerBind)(object,selector);
    [[DY778RECoordinator shared] registerManager:object reset:YES];
}
static void DY778REManagerRoom(id object, SEL selector, id room) {
    ((void(*)(id,SEL,id))DY778REOrigManagerRoom)(object,selector,room);
    [[DY778RECoordinator shared] registerManager:object reset:NO];
}
static void DY778REManagerSubscribe(id object, SEL selector) {
    [[DY778RECoordinator shared] registerManager:object reset:NO];
    void *previous=DY778REBackendManager; DY778REBackendManager=(__bridge void *)object;
    @try { ((void(*)(id,SEL))DY778REOrigManagerSubscribe)(object,selector); }
    @finally { DY778REBackendManager=previous; }
}
static void DY778REBackend(id object, SEL selector, DY778REBackendFinish completion) {

    DY778REBackendFinish nativeFinish=[completion copy];
    id manager=(__bridge id)DY778REBackendManager;
    if (!manager) { ((void(*)(id,SEL,DY778REBackendFinish))DY778REOrigBackend)(object,selector,nativeFinish); return; }
    __weak id weakManager=manager;
    NSString *room=[DY778RERoomID(DY778REModelValue(manager,@"roomModel")) copy];
    NSString *account=[objc_getAssociatedObject(manager,&DY778REAccountKey) copy];
    id session=objc_getAssociatedObject(manager,&DY778REManagerSessionKey);
    BOOL wasGuest=DY778LiveIdentityGuestForRoom(room);
    DY778REBackendFinish observed=[^(BOOL success,id response,id bizResponse,long long now,double nativeTimeInterval) {
        if (nativeFinish) nativeFinish(success,response,bizResponse,now,nativeTimeInterval);
        if (success && !wasGuest) [[DY778RECoordinator shared] receiveBackend:response manager:weakManager room:room account:account session:session now:now];
    } copy];
    ((void(*)(id,SEL,DY778REBackendFinish))DY778REOrigBackend)(object,selector,observed);
}
static void DY778REInstall(NSString *name, NSString *method, const char *args, IMP replacement, IMP *original) {
    if (*original) return;
    Class cls=NSClassFromString(name); SEL selector=NSSelectorFromString(method);
    BOOL installed=DY778RESignature(cls,selector,"v",args) && DY778Hook(cls,selector,replacement,original);
    DY778RecordHook([NSString stringWithFormat:@"红包 / %@.%@",name,method],installed);
}
void DY778InstallRedEnvelopeHooks(void) {
    DY778REMain(^{
        DY778REInstallQuietHooks();
        if (!DY778REOrigTouchEvent) {
            Class emitter=NSClassFromString(@"LynxEventEmitter"); SEL event=NSSelectorFromString(@"dispatchTouchEvent:");
            BOOL ok=DY778RESignature(emitter,event,"Bc","@") && DY778Hook(emitter,event,(IMP)DY778REObserveTouchEvent,&DY778REOrigTouchEvent);
            DY778RecordHook(@"红包 / 手动点击观察",ok);
        }
        static dispatch_once_t once; dispatch_once(&once,^{
            [DY778Preferences() registerDefaults:@{@"redEnvelope.enabled":@NO,@"redEnvelope.autoClaim":@NO,
                @"redEnvelope.showEntry":@YES,@"redEnvelope.cardX":@1.0,@"redEnvelope.cardY":@0.45}];
        });
        DY778REInstall(@"IESLiveRedEnvelopeLynxBaseView",@"onTapped","",(IMP)DY778REEntranceTap,&DY778REOrigEntranceTap);
        DY778REInstall(@"IESLiveLuckyBoxServiceManager",@"createLuckyBoxShortTouchItem:aniViewData:isShowEntranceAnimation:","@@B",(IMP)DY778REManagerCreate,&DY778REOrigManagerCreate);
        DY778REInstall(@"IESLiveLuckyBoxServiceManager",@"shortTouchIsReady","",(IMP)DY778REManagerReady,&DY778REOrigManagerReady);
        DY778REInstall(@"IESLiveLuckyBoxServiceManager",@"messageReceived:","@",(IMP)DY778REManagerMessage,&DY778REOrigManagerMessage);
        DY778REInstall(@"IESLiveLuckyBoxServiceManager",@"openGrabLuckyBoxView","",(IMP)DY778REManagerOpen,&DY778REOrigManagerOpen);
        DY778REInstall(@"IESLiveLuckyBoxServiceManager",@"removeLuckyBoxShortTouchItem","",(IMP)DY778REManagerRemove,&DY778REOrigManagerRemove);
        DY778REInstall(@"IESLiveLuckyBoxServiceManager",@"bindService","",(IMP)DY778REManagerBind,&DY778REOrigManagerBind);
        DY778REInstall(@"IESLiveLuckyBoxServiceManager",@"setRoomModel:","@",(IMP)DY778REManagerRoom,&DY778REOrigManagerRoom);
        DY778REInstall(@"IESLiveLuckyBoxServiceManager",@"subscribeBackend","",(IMP)DY778REManagerSubscribe,&DY778REOrigManagerSubscribe);
        DY778REInstall(@"IESLiveRedEnvelopeBackendServiceImpl",@"requestRedEnvelopeBackEndData:","@",(IMP)DY778REBackend,&DY778REOrigBackend);
        DY778REInstall(@"IESLiveAudienceViewController",@"viewDidLayoutSubviews","",(IMP)DY778RELayout,&DY778REOrigLayout);
        DY778REInstall(@"HTSRedEnvelopeStore",@"componentMount","",(IMP)DY778REStoreMount,&DY778REOrigStoreMount);
        DY778REInstall(@"HTSRedEnvelopeStore",@"didUpdateRoom:","@",(IMP)DY778REStoreRoom,&DY778REOrigStoreRoom);
        DY778REInstall(@"HTSRedEnvelopeStore",@"setRedEnvelopeQueue:","@",(IMP)DY778REStoreQueue,&DY778REOrigStoreQueue);
        DY778REInstall(@"HTSRedEnvelopeStore",@"fetchAllRedEnvelopesInRoom","",(IMP)DY778REFetch,&DY778REOrigFetch);
        DY778REInstall(@"HTSRedEnvelopeStore",@"setResultArray:","@",(IMP)DY778REResultArray,&DY778REOrigResultArray);
        if (!DY778REOrigLynxParams) {
            Class cls=NSClassFromString(@"IESLiveRedEnvelopeFragment"); SEL sel=NSSelectorFromString(@"getLynxRedenvelopViwParms:isShowResult:");
            BOOL ok=DY778RESignature(cls,sel,"@","@B") && DY778Hook(cls,sel,(IMP)DY778RELynxParams,&DY778REOrigLynxParams);
            DY778RecordHook(@"红包 / Lynx分页列表",ok);
        }
        if (!DY778REOrigFetchAPI) {
            Class cls=NSClassFromString(@"IESLiveRevenuePlayRedEnvelopeAPIImpl"); SEL sel=NSSelectorFromString(@"fetchAllRedEnvelopesWithRoomId:");
            BOOL ok=DY778RESignature(cls,sel,"@","@") && DY778Hook(cls,sel,(IMP)DY778REFetchAPI,&DY778REOrigFetchAPI);
            DY778RecordHook(@"红包 / 全量列表信号",ok);
        }
        DY778REInstall(@"IESLiveAudienceViewController",@"viewDidAppear:","B",(IMP)DY778REAppear,&DY778REOrigAppear);
        DY778REInstall(@"IESLiveAudienceViewController",@"didEnterRoom:","@",(IMP)DY778REEnter,&DY778REOrigEnter);
        DY778REInstall(@"IESLiveAudienceViewController",@"didCloseRoom:closeType:","@q",(IMP)DY778REClosed,&DY778REOrigClosed);
        DY778REInstall(@"IESLiveAudienceViewController",@"onStartLeaveRoomAnimation","",(IMP)DY778RELeave,&DY778REOrigLeave);
        DY778REInstall(@"IESLiveAudienceViewController",@"roomWillResignActive:","@",(IMP)DY778REResign,&DY778REOrigResign);
        DY778REInstall(@"IESLiveAudienceViewController",@"roomDidBecomeActive:","@",(IMP)DY778REActive,&DY778REOrigActive);
        DY778REInstall(@"IESLiveRedEnvelopeFragment",@"setRoom:componentContext:trackContext:","@@@",(IMP)DY778RERoomBind,&DY778REOrigRoomBind);
        DY778REInstall(@"IESLiveRedEnvelopeFragment",@"remoteRoomDataReady:","@",(IMP)DY778RERemoteReady,&DY778REOrigRemoteReady);
        DY778REInstall(@"IESLiveRedEnvelopeFragment",@"componentMount","",(IMP)DY778REMount,&DY778REOrigMount);
        DY778REInstall(@"IESLiveRedEnvelopeFragment",@"componentBindService","",(IMP)DY778REBindFragment,&DY778REOrigBind);
        DY778REInstall(@"IESLiveRedEnvelopeFragment",@"componentUnmount","",(IMP)DY778REUnmount,&DY778REOrigUnmount);
        DY778REInstall(@"IESLiveRedEnvelopeFragment",@"setStore:","@",(IMP)DY778RESetStore,&DY778REOrigSetStore);
        DY778REInstall(@"IESLiveRedEnvelopeFragment",@"showRedEnvelopeViewWith:","@",(IMP)DY778REShow,&DY778REOrigShow);
        DY778REInstall(@"IESLiveRedEnvelopeFragment",@"showRedEnvelopeView","",(IMP)DY778REShowDefault,&DY778REOrigShowDefault);
        DY778REInstall(@"IESLiveRedEnvelopeFragment",@"showLynxRedEnvelopeView:","@",(IMP)DY778RELynx,&DY778REOrigLynx);
        if (!DY778REOrigHybrid) {
            Class router=NSClassFromString(@"IESLiveInternalRouterImpl");
            SEL selector=NSSelectorFromString(@"openHybridWithScheme:eventParams:customGlobalProps:playCompleteWithStats:");
            BOOL ok=DY778RESignature(router,selector,"@","@@@@") && DY778Hook(router,selector,(IMP)DY778REOpenHybrid,&DY778REOrigHybrid);
            DY778RecordHook(@"红包 / 官方面板容器",ok);
        }
        DY778RECoordinator *c=[DY778RECoordinator shared]; if (!c.host) [c discoverHost]; [c refresh];
    });
}
void DY778RefreshRedEnvelopes(void) {
    atomic_store(&DY778REStopped,false);
    DY778REMain(^{ DY778RECoordinator *c=[DY778RECoordinator shared]; if (!c.host) [c discoverHost]; [c refresh]; });
}
void DY778StopRedEnvelopes(void) {
    atomic_store(&DY778REStopped,true);
    DY778REMain(^{ DY778RECoordinator *c=[DY778RECoordinator shared];
        [c cancel:DY778REAnonymous() ? DY778REReasonAnonymous : DY778REReasonStopped]; [c refresh]; });
}
NSString *DY778RedEnvelopeStatusSummary(void) {
    __block NSString *status;
    void (^read)(void)=^{
        if (!DY778Bool(@"redEnvelope.enabled")) status=@"未开启";
        else if (DY778REAnonymous()) status=DY778REReasonText(DY778REReasonAnonymous);
        else if (DY778LiveIdentityBlocksAutomation()) status=DY778REReasonText(DY778REReasonIdentity);
        else if (atomic_load(&DY778REStopped)) status=DY778REReasonText(DY778REReasonStopped);
        else if (!DY778Bool(@"redEnvelope.enabled")) status=@"未开启";
        else status=[DY778RECoordinator shared].status;
    };
    if (NSThread.isMainThread) read(); else dispatch_sync(dispatch_get_main_queue(),read);
    return status ?: @"等待进入直播间";
}
void DY778PresentRedEnvelopeHistory(UIViewController *source) {
    DY778REMain(^{ DY778PresentController(source,[DY778RedEnvelopeHistoryController new]); });
}
