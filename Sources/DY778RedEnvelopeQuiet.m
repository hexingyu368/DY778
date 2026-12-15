// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778RedEnvelopeQuiet.h"
#import "DY778Core.h"
#import "DY778RedEnvelopeModel.h"
#import <QuartzCore/QuartzCore.h>

@interface DY778REQuietHost : UIViewController
@end
@implementation DY778REQuietHost
- (BOOL)shouldAutomaticallyForwardAppearanceMethods { return NO; }
- (void)loadView {
    UIView *view=[UIView new]; view.backgroundColor=UIColor.clearColor;
    view.userInteractionEnabled=NO; view.accessibilityElementsHidden=YES; view.clipsToBounds=YES;
    CALayer *mask=[CALayer layer]; mask.backgroundColor=UIColor.clearColor.CGColor; view.layer.mask=mask;
    self.view=view;
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [CATransaction begin]; [CATransaction setDisableActions:YES]; self.view.layer.mask.frame=self.view.bounds; [CATransaction commit];
}
@end

@class DY778REQuietTicket, DY778REQBusinessOpen;
@interface DY778REQuietSession ()
@property(nonatomic, readwrite, strong) UIViewController *controller;
@property(nonatomic, strong) DY778REQuietHost *parent;
@property(nonatomic, weak) UIViewController *host;
@property(nonatomic, copy) BOOL(^validation)(void);
@property(nonatomic, strong) DY778REQuietTicket *ticket;
@property(nonatomic, readwrite) BOOL stopped;
@property(nonatomic, readwrite, copy) NSSet<NSString *> *seedBoxIDs;
@property(nonatomic) BOOL mounting, appeared;
- (BOOL)valid;
- (BOOL)attach:(UIViewController *)controller router:(id)router schema:(id)schema context:(id)context completion:(id)completion;
@end
@interface DY778REQuietTicket : NSObject
@property(nonatomic, weak) DY778REQuietSession *session;
@property(nonatomic, copy) NSString *room;
@property(nonatomic) BOOL retired, manual, nativeStarted;
@property(nonatomic, copy) BOOL(^manualValidation)(void);
@property(nonatomic, weak) DY778REQBusinessOpen *businessOpen;
@end
@implementation DY778REQuietTicket
@end

@interface DY778REQBusinessOpen : NSObject
@property(nonatomic, weak) id manager, router;
@property(nonatomic, strong) DY778REQuietTicket *ticket, *manual;
@property(nonatomic, copy) NSString *account;
@property(nonatomic, copy) BOOL(^validation)(void);
@property(nonatomic, copy) NSString *expectedSchema;
@property(nonatomic, strong) id nativeResult;
@property(nonatomic, weak) UIViewController *manualController;
@property(nonatomic) BOOL waiting, scheduled, failed, closed, mounted, closing;
@property(nonatomic) NSUInteger invocations;
@end
@implementation DY778REQBusinessOpen
@end
static char DY778REQuietKey;
static char DY778REQBusinessOpenKey;
static char DY778REQBusinessLastCallKey;
static DY778REQuietTicket *DY778REQuietPending, *DY778REQuietScope;
static IMP DY778REQuietOrigOpen, DY778REQuietOrigCreate, DY778REQuietOrigShow, DY778REQuietOrigShowVC;
static IMP DY778REQuietOrigTransition, DY778REQuietOrigDismiss;
static IMP DY778REQuietOrigAioDialog, DY778REQuietOrigRedirect;
static IMP DY778REQuietOrigManagerOpen;
static BOOL DY778REQuietReady, DY778REQuietAioReady;

static BOOL DY778REQOfficialBusiness(id value);

static const char *DY778REQType(const char *s) { while (s && *s && strchr("rnNoORV",*s)) s++; return s ?: ""; }
static BOOL DY778REQSignature(Class cls, SEL selector, const char *result, const char *args) {
    Method method=class_getInstanceMethod(cls,selector);
    if (!method || method_getNumberOfArguments(method)!=strlen(args)+2) return NO;
    char type[64]={0}; method_getReturnType(method,type,sizeof(type));
    if (!*DY778REQType(type) || !strchr(result,*DY778REQType(type))) return NO;
    for (unsigned i=0;i<strlen(args);i++) {
        method_getArgumentType(method,i+2,type,sizeof(type)); char actual=*DY778REQType(type);
        if (args[i]=='B' ? actual!='B' && actual!='c' : args[i]=='q' ? actual!='q' && actual!='Q' : actual!=args[i]) return NO;
    }
    return YES;
}

static BOOL DY778REQObjectBlock(id callback, NSUInteger arguments) {
    if (!callback) return YES;
    if (![NSStringFromClass([callback class]) containsString:@"Block"]) return NO;
    struct Layout { void *isa; int flags, reserved; void *invoke, *descriptor; };
    const struct Layout *block=(__bridge const void *)callback;
    if (!(block->flags&(1<<30)) || !block->descriptor) return NO;
    const uint8_t *descriptor=block->descriptor; descriptor+=sizeof(uintptr_t)*2;
    if (block->flags&(1<<25)) descriptor+=sizeof(void *)*2;
    const char *signature=*(const char * const *)descriptor; if (!signature) return NO;
    @try {
        NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:signature];
        if (sig.numberOfArguments!=arguments+1 || *DY778REQType(sig.methodReturnType)!='v') return NO;
        for (NSUInteger i=0;i<=arguments;i++) if (*DY778REQType([sig getArgumentTypeAtIndex:i])!='@') return NO;
        return YES;
    } @catch (__unused NSException *e) { return NO; }
}
static BOOL DY778REQVoidBlock(id callback) { return DY778REQObjectBlock(callback,0); }
static DY778REQuietTicket *DY778REQTicket(id controller, id config, id context, id schema) {
    DY778REQuietTicket *controllerTicket=controller ? objc_getAssociatedObject(controller,&DY778REQuietKey) : nil;
    DY778REQuietTicket *configTicket=config ? objc_getAssociatedObject(config,&DY778REQuietKey) : nil;

    switch (DY778REQuietExistingBinding((__bridge const void *)controllerTicket,(__bridge const void *)configTicket,NULL)) {
        case DY778REQuietControllerBinding: return controllerTicket;
        case DY778REQuietConfigBinding: return configTicket;
        case DY778REQuietContextBinding: break;
        case DY778REQuietConflictingBindings: {

            DY778REQuietTicket *rejected=[DY778REQuietTicket new]; rejected.retired=YES; return rejected;
        }
        case DY778REQuietUnbound: break;
    }
    if (!NSThread.isMainThread) return nil;
    DY778REQuietTicket *ticket=DY778REQuietScope;

    if (controller && ticket) objc_setAssociatedObject(controller,&DY778REQuietKey,ticket,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return ticket;
}
static void DY778REQTag(id object, DY778REQuietTicket *ticket) {
    if (object && ticket && !objc_getAssociatedObject(object,&DY778REQuietKey))
        objc_setAssociatedObject(object,&DY778REQuietKey,ticket,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static BOOL DY778REQRouteValid(DY778REQuietTicket *ticket) {
    return NSThread.isMainThread && ticket && !ticket.retired &&
        (ticket.manual ? (!ticket.manualValidation || ticket.manualValidation()) : [ticket.session valid]);
}
static void DY778REQInScope(DY778REQuietTicket *ticket, dispatch_block_t operation) {
    DY778REQuietTicket *previous=DY778REQuietScope; DY778REQuietScope=ticket;
    @try { operation(); }
    @finally { DY778REQuietScope=previous; }
}
static id DY778REQNativeObject(id object, NSString *name, DY778REQuietTicket *ticket) {
    SEL selector=NSSelectorFromString(name);
    @try {
        if (!object || ![object respondsToSelector:selector] || !DY778REQSignature(object_getClass(object),selector,"@","")) {
             return nil;
        }
        id value=((id(*)(id,SEL))[object methodForSelector:selector])(object,selector);
         return value;
    } @catch (NSException *error) {
         @throw;
    }
}
static BOOL DY778REQNativeFlag(id object, NSString *name, DY778REQuietTicket *ticket) {
    SEL selector=NSSelectorFromString(name);
    @try {
        if (!object || ![object respondsToSelector:selector] || !DY778REQSignature(object_getClass(object),selector,"Bc","")) {
             return NO;
        }
        BOOL value=((BOOL(*)(id,SEL))[object methodForSelector:selector])(object,selector);
         return value;
    } @catch (NSException *error) {
         @throw;
    }
}
static id DY778REQService(id attacher, NSString *name, DY778REQuietTicket *ticket) {
    Class di=NSClassFromString(@"IESLiveDIManager");
    Protocol *protocol=NSProtocolFromString(name);
    SEL selector=NSSelectorFromString(@"objectforProtocol:protocolName:withContextAtttacher:");
    if (!attacher || !protocol || !DY778REQSignature(object_getClass(di),selector,"@","@@@")) {
         return nil;
    }
    @try {
        id value=((id(*)(id,SEL,id,id,id))[di methodForSelector:selector])(di,selector,protocol,name,attacher);
         return value;
    } @catch (NSException *error) {
         @throw;
    }
}
static NSString *DY778REQRoomNumber(id value) {
    if ([value isKindOfClass:NSNumber.class]) {

        const char *type=DY778REQType([value objCType]);
        if (!*type || !strchr("qQilILsScC",*type) || [value isKindOfClass:[@(YES) class]]) return nil;
        value=[value stringValue];
    }
    if (![value isKindOfClass:NSString.class] || ![value length] || [value length]>20 ||
        [value characterAtIndex:0]=='0') return nil;
    for (NSUInteger i=0;i<[value length];i++) if ([value characterAtIndex:i]<'0' || [value characterAtIndex:i]>'9') return nil;
    return value;
}
static id DY778REQCurrentRoom(id service, DY778REQuietTicket *ticket) {
    id room=service;
    NSMutableSet *seen=[NSMutableSet new];
    Class serviceClass=NSClassFromString(@"IESLiveRoomService");

    for (NSUInteger depth=0;serviceClass && [room isKindOfClass:serviceClass];depth++) {
        NSValue *pointer=[NSValue valueWithPointer:(__bridge const void *)room];
        if (!(depth<4 && ![seen containsObject:pointer])) return nil;
        [seen addObject:pointer];
        room=DY778REQNativeObject(room,@"roomModel",ticket);
        if (!(room!=nil)) return nil;
    }
    NSString *identity=nil;
    for (NSString *key in @[@"roomID",@"idStr",@"id_p"]) {

        id raw=DY778REModelValue(room,key);
        if (!raw || [raw isEqual:@""] || [raw isEqual:@0] || [raw isEqual:@"0"]) continue;
        NSString *number=DY778REQRoomNumber(raw);

        if (!(number!=nil) ||
            !(!identity || [identity isEqual:number])) return nil;
        identity=number;
    }
    if (!(identity!=nil) ||
        !([identity isEqual:ticket.room])) return nil;

    return room;
}
static NSString *DY778REQPopupRejection(id schema) {
    if (![schema isKindOfClass:NSString.class]) return @"popup-not-string";
    if (![schema length]) return @"popup-empty";
    if ([schema length]>32768) return @"popup-over-limit";
    NSURLComponents *route=[NSURLComponents componentsWithString:schema];
    if (![route.scheme isEqual:@"sslocal"]) return @"popup-scheme-unsupported";
    if (![@[@"webcast_lynxview",@"lynxview_popup"] containsObject:route.host]) return @"popup-host-unsupported";
    NSString *type=nil, *page=nil;
    for (NSURLQueryItem *item in route.queryItems) {
        if ([item.name isEqual:@"type"]) { if (type) return @"popup-duplicate-type"; type=item.value ?: @""; }
        if ([item.name isEqual:@"url"]) { if (page) return @"popup-duplicate-page"; page=item.value ?: @""; }
        if ([item.name isEqual:@"__webcast_host"]) return @"popup-host-override";
    }

    if ([route.host isEqual:@"webcast_lynxview"] ? ![type isEqual:@"popup"] : (type && ![type isEqual:@"popup"])) return @"popup-type-unsupported-or-missing";
    NSURLComponents *content=page.length ? [NSURLComponents componentsWithString:page] : nil;
    return [@[@"https",@"http"] containsObject:content.scheme] && content.host.length>0 ? nil : @"popup-page-unsupported";
}
static BOOL DY778REQNativePopupSchema(id schema) { return DY778REQPopupRejection(schema)==nil; }

static BOOL DY778REQModernOpen(DY778REQuietSession *session, id manager) {
    DY778REQuietTicket *ticket=session.ticket;

    if (![session valid]) {

        if (NSThread.isMainThread) [session cancel]; return NO;
    }
    if (session.ticket.nativeStarted) return YES;
    session.ticket.nativeStarted=YES;
    @try {

        if (!(DY778REQuietModernRouteReady()) ||
            !([manager isKindOfClass:NSClassFromString(@"IESLiveLuckyBoxServiceManager")])) goto unavailable;

        id service=DY778REQNativeObject(manager,@"roomModel",ticket);
        id room=DY778REQCurrentRoom(service,ticket);
        if (!room) goto unavailable;

        id user=DY778REQNativeObject(NSClassFromString(@"AWEUserService"),@"sharedService",ticket);
        if (!(DY778REQNativeFlag(user,@"isLogin",ticket))) goto unavailable;
        BOOL authorized=DY778REQNativeFlag(service,@"isAnchor",ticket) ||
            DY778REQNativeFlag(DY778REQNativeObject(room,@"owner",ticket),@"isContentAuthorizedToOppositeClient",ticket);
        if (!(authorized)) goto unavailable;

        id handler=DY778REQService(manager,@"IESLiveAioLinkLuckyBoxRouterService",ticket);
        SEL open=NSSelectorFromString(@"openHybridFromNative:currentMethod:completion:");
        if (!([handler isKindOfClass:NSClassFromString(@"IESLiveAioLinkRouterServiceHandler")])) goto unavailable;
        BOOL signature=DY778REQSignature(object_getClass(handler),open,"v","@@@");

        if (!(signature)) goto unavailable;

        id config=DY778REQNativeObject(handler,@"config",ticket);
        if (!(config!=nil)) goto unavailable;
        if (!([DY778REQNativeObject(config,@"protocolName",ticket) isEqual:@"webcast.revenue.biz.luckyBox.LuckyBoxRouterService"])) goto unavailable;
        id methods=DY778REQNativeObject(config,@"methodList",ticket), selected=nil;
        if (!([methods isKindOfClass:NSArray.class]) ||
            !([methods count]<=128)) goto unavailable;
        for (id method in methods) {
            if (![DY778REQNativeObject(method,@"selectorName",ticket) isEqual:@"openGrabLuckyBoxView"]) continue;
            if (!(selected==nil)) goto unavailable;
            selected=method;
        }
        if (!(selected!=nil) ||
            !([DY778REQNativeObject(selected,@"methodName",ticket) isEqual:@"OpenGrabLuckyBoxView"]) ||
            !([DY778REQNativeObject(selected,@"protocolName",ticket) isEqual:@"IESLiveAioLinkLuckyBoxRouterService"])) goto unavailable;
        id names=DY778REQNativeObject(selected,@"paramsNames",ticket);
        if (!([names isKindOfClass:NSArray.class]) ||
            !([names count]==0)) goto unavailable;

        id schema=DY778REQNativeObject(selected,@"fallBackURL",ticket);

        if (!([schema isKindOfClass:NSString.class]) ||
            !([schema length]>0) ||
            !([schema length]<=32768)) goto unavailable;
        NSURLComponents *route=[NSURLComponents componentsWithString:schema];

        if (!([route.scheme isEqual:@"sslocal"]) ||
            !(route.host.length>0)) goto unavailable;
        NSMutableDictionary *params=[NSMutableDictionary new];
        DY778REQTag(params,session.ticket);
        __block BOOL submitted=NO;

        [session perform:^{
            ((void(*)(id,SEL,id,id,id))[handler methodForSelector:open])(handler,open,params,selected,nil);
            submitted=YES;
        }];
        if (submitted && [session valid]) return YES;

    } @catch (__unused NSException *error) {  }
unavailable:
    DY778RecordHook(@"红包静默 / 原生独立路由不可用",NO);
    [session cancel]; return NO;
}
static id DY778REQSettings(DY778REQuietTicket *ticket) {

    Class ab=NSClassFromString(@"NacosABManager"); SEL enabled=NSSelectorFromString(@"enableWithProtocolName:");
    id settings=nil;
    BOOL useNacos=DY778REQSignature(object_getClass(ab),enabled,"Bc","@") &&
        ((BOOL(*)(id,SEL,id))[ab methodForSelector:enabled])(ab,enabled,@"IESLiveSettings");
    if (useNacos) {
        Class nacos=NSClassFromString(@"Nacos"); SEL provider=NSSelectorFromString(@"settings");
        if (DY778REQSignature(object_getClass(nacos),provider,"@#",""))
            settings=((id(*)(id,SEL))[nacos methodForSelector:provider])(nacos,provider);
    } else {
        id di=DY778REQNativeObject(NSClassFromString(@"IESLiveDIManager"),@"shared",ticket);
        id app=DY778REQNativeObject(di,@"appDI",ticket);
        Protocol *protocol=NSProtocolFromString(@"IESLiveSettings");
        SEL lookup=NSSelectorFromString(@"objectWithProtocol:protocolName:");
        if (protocol && DY778REQSignature(object_getClass(app),lookup,"@","@@"))
            settings=((id(*)(id,SEL,id,id))[app methodForSelector:lookup])(app,lookup,protocol,@"IESLiveSettings");
    }
    return settings;
}
static BOOL DY778REQSilentAuthorization(id service, id owner, id user, id settings, DY778REQuietTicket *ticket) {
    if (DY778REQNativeFlag(service,@"isAnchor",ticket)) return YES;
    SEL flag=NSSelectorFromString(@"isContentAuthorizedToOppositeClient");
    if (!DY778REQSignature(object_getClass(owner),flag,"Bc","")) return NO;

    if (!DY778REQNativeFlag(owner,NSStringFromSelector(flag),ticket)) return YES;
    SEL dictionary=NSSelectorFromString(@"dictionaryForKey:");
    if (DY778REQSignature(object_getClass(settings),dictionary,"@","@")) {
        id config=((id(*)(id,SEL,id))[settings methodForSelector:dictionary])(settings,dictionary,@"live_open_authorize_config");
        id bypass=[config isKindOfClass:NSDictionary.class] ? [config objectForKey:@"lucky_box_open_auth"] : nil;
        if ([bypass isKindOfClass:NSNumber.class] && [bypass boolValue]) return YES;
    }
    id account=DY778REQNativeObject(user,@"currentLoginUser",ticket);
    if (DY778REQNativeFlag(account,NSStringFromSelector(flag),ticket)) return YES;
    SEL number=NSSelectorFromString(@"numberForKey:");
    if (DY778REQSignature(object_getClass(settings),number,"@","@")) {
        id skip=((id(*)(id,SEL,id))[settings methodForSelector:number])(settings,number,@"live_enable_skip_authorization_guide");
        if ([skip isKindOfClass:NSNumber.class] && [skip boolValue]) return YES;
    }
    return NO;
}
static void DY778REQEndBusinessOpen(DY778REQBusinessOpen *opening) {
    opening.waiting=NO; opening.scheduled=NO;
}
static BOOL DY778REQCurrentBusinessOpen(DY778REQBusinessOpen *opening) {
    @try {
        if (!NSThread.isMainThread || !opening.manager || !opening.router ||
            !opening.validation || !opening.validation() ||
            ![opening.account isEqual:DY778REQRoomNumber(DY778CurrentAccountID())]) return NO;
        id service=DY778REQNativeObject(opening.manager,@"roomModel",opening.ticket);
        return DY778REQCurrentRoom(service,opening.ticket)!=nil;
    } @catch (__unused NSException *exception) {
         return NO;
    }
}
static BOOL DY778REQBusinessPopup(id value) {

    return DY778REQOfficialBusiness(value);
}
static BOOL DY778REQMatchesBusinessOpen(DY778REQBusinessOpen *opening, id request) {
    id schema=DY778REModelValue(request,@"schema");
    return DY778REQBusinessPopup(schema) || (opening.expectedSchema.length && [opening.expectedSchema isEqual:schema]);
}
static void DY778REQInvokeBusiness(DY778REQBusinessOpen *opening) {
    opening.scheduled=NO;
    if (opening.closing) return;
    DY778REQuietTicket *ticket=opening.manual ?: opening.ticket;
    if (!opening.waiting || !DY778REQCurrentBusinessOpen(opening) || !DY778REQRouteValid(ticket)) {
        [opening.ticket.session cancel];
        if (!opening.invocations) DY778REQEndBusinessOpen(opening);
        return;
    }
    opening.invocations++; opening.failed=NO;
    objc_setAssociatedObject(opening.manager,&DY778REQBusinessLastCallKey,@(CACurrentMediaTime()),OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    DY778REQuietTicket *previous=DY778REQuietScope; DY778REQuietScope=nil;
    @try {
        ((void(*)(id,SEL))DY778REQuietOrigManagerOpen)(opening.manager,NSSelectorFromString(@"openGrabLuckyBoxView"));
    } @catch (__unused NSException *exception) {
        opening.failed=YES;

        [opening.ticket.session cancel];
    } @finally { DY778REQuietScope=previous; }
}
static void DY778REQScheduleBusiness(DY778REQBusinessOpen *opening) {
    if (opening.scheduled || opening.closing) return;
    double previous=[objc_getAssociatedObject(opening.manager,&DY778REQBusinessLastCallKey) doubleValue];
    double delay=MAX(0,.8-(CACurrentMediaTime()-previous));
    if (!previous || delay<=0) { DY778REQInvokeBusiness(opening); return; }
    opening.scheduled=YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if (!opening.scheduled || !opening.waiting ||
            objc_getAssociatedObject(opening.manager,&DY778REQBusinessOpenKey)!=opening) return;
        DY778REQInvokeBusiness(opening);
    });
}
static BOOL DY778REQAdoptBusinessOpen(id manager) {
    DY778REQBusinessOpen *opening=objc_getAssociatedObject(manager,&DY778REQBusinessOpenKey);
    if (!opening || opening.manager!=manager) return NO;
    if (!DY778REQCurrentBusinessOpen(opening)) return NO;

    [opening.ticket.session cancel];
    if (!opening.manual || !opening.waiting) {
        if (!opening.waiting) opening.invocations=0;
        opening.manual=[DY778REQuietTicket new]; opening.manual.manual=YES; opening.manual.room=opening.ticket.room;
        opening.manual.manualValidation=opening.validation; opening.manual.businessOpen=opening;
        opening.nativeResult=nil; opening.manualController=nil; opening.closed=NO; opening.mounted=NO;

    }
    opening.waiting=YES;
    objc_setAssociatedObject(opening.router,&DY778REQBusinessOpenKey,opening,OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    DY778REQScheduleBusiness(opening);
    return YES;
}
static BOOL DY778REQConsumeBusinessOpen(id router, id request, DY778REQuietTicket **owner) {
    DY778REQBusinessOpen *opening=objc_getAssociatedObject(router,&DY778REQBusinessOpenKey);
    if (!opening.waiting || opening.router!=router || !DY778REQMatchesBusinessOpen(opening,request)) return NO;
    BOOL current=DY778REQCurrentBusinessOpen(opening);
    DY778REQuietTicket *ticket=opening.manual ?: opening.ticket;
    DY778REQEndBusinessOpen(opening);
    DY778REQTag(request,ticket);
    if (!current || !DY778REQRouteValid(ticket)) {
        ticket.retired=YES;

        [opening.ticket.session cancel]; *owner=nil; return YES;
    }
    *owner=ticket;

    return YES;
}
static BOOL DY778REQRepeatedBusinessOpen(id router, id request, id *result) {
    DY778REQBusinessOpen *opening=objc_getAssociatedObject(router,&DY778REQBusinessOpenKey);
    if (!NSThread.isMainThread || opening.router!=router || opening.waiting ||
        !opening.manual || opening.invocations<2 || !DY778REQMatchesBusinessOpen(opening,request)) return NO;

    opening.invocations--;
    DY778REQuietTicket *duplicate=[DY778REQuietTicket new]; duplicate.retired=YES;
    DY778REQTag(request,duplicate);
    UIViewController *vc=opening.manualController;
    if (opening.mounted && (!vc || !vc.viewIfLoaded.window ||
        !(vc.parentViewController || vc.presentingViewController) || vc.isBeingDismissed || vc.isMovingFromParentViewController))
        opening.closed=YES;
    BOOL valid=DY778REQCurrentBusinessOpen(opening) && DY778REQRouteValid(opening.manual) && !opening.closed;
    *result=valid ? opening.nativeResult : nil;

    return YES;
}
static BOOL DY778REQBusinessStart(DY778REQuietSession *session, id manager, NSArray *models) {
    DY778REQuietTicket *ticket=session.ticket;
    if (![session valid]) {  [session cancel]; return NO; }
    if (ticket.nativeStarted) return YES;
    ticket.nativeStarted=YES;
    @try {

        if (!(DY778REQuietModernRouteReady()) ||
            !([manager isKindOfClass:NSClassFromString(@"IESLiveLuckyBoxServiceManager")])) goto unavailable;

        id service=DY778REQNativeObject(manager,@"roomModel",ticket);
        id room=DY778REQCurrentRoom(service,ticket); if (!room) goto unavailable;

        id user=DY778REQNativeObject(NSClassFromString(@"AWEUserService"),@"sharedService",ticket);
        if (!(DY778REQNativeFlag(user,@"isLogin",ticket))) goto unavailable;
        id owner=DY778REModelValue(room,@"owner");
        id settings=DY778REQSettings(ticket);
        if (!(DY778REQSilentAuthorization(service,owner,user,settings,ticket))) goto unavailable;
        NSString *account=DY778REQRoomNumber(DY778CurrentAccountID());
        NSMutableSet *ids=[NSMutableSet new];
        if ([models isKindOfClass:NSArray.class] && models.count<=10) for (id model in models) {
            NSString *box=DY778REModelID(model); if (!box || [ids containsObject:box]) goto unavailable;
            [ids addObject:box];
        }
        if (!(account && ids.count>0)) goto unavailable;
        id router=DY778REQService(manager,@"IESLiveAioLinkRouter",ticket);
        SEL open=NSSelectorFromString(@"openHybridDialog:");
        BOOL canOpen=[router isKindOfClass:NSClassFromString(@"IESLiveAioLinkRouterImpl")] && DY778REQSignature(object_getClass(router),open,"@","@");
        if (!(canOpen)) goto unavailable;
        DY778REQBusinessOpen *prior=objc_getAssociatedObject(router,&DY778REQBusinessOpenKey);
        if (!(!prior.waiting && !prior.closing)) goto unavailable;
        if (!([session valid] && DY778REQCurrentRoom(service,ticket)!=nil)) goto unavailable;
        session.seedBoxIDs=ids;
        DY778REQBusinessOpen *opening=[DY778REQBusinessOpen new];
        opening.ticket=ticket; ticket.businessOpen=opening;
        opening.validation=session.manualValidation ?: session.validation;
        opening.account=account; opening.manager=manager; opening.router=router; opening.waiting=YES;
        SEL setting=NSSelectorFromString(@"stringForKey:");
        if (DY778REQSignature(object_getClass(settings),setting,"@","@")) {
            id schema=((id(*)(id,SEL,id))[settings methodForSelector:setting])(settings,setting,@"revenue_lucky_box_rush_schema");
            if ([schema isKindOfClass:NSString.class] && [schema length]<=32768) opening.expectedSchema=schema;
        }
        objc_setAssociatedObject(manager,&DY778REQBusinessOpenKey,opening,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(router,&DY778REQBusinessOpenKey,opening,OBJC_ASSOCIATION_RETAIN_NONATOMIC);

        DY778REQScheduleBusiness(opening);
        return !session.stopped;
    } @catch (__unused NSException *exception) {

    }
unavailable:
    [session cancel]; return NO;
}

static char DY778REQOfficialKey, DY778REQOfficialNotifiedKey;
static __thread void *DY778REQOfficialScope;
static BOOL DY778REQOfficialBusiness(id value) {
    NSString *schema=[value isKindOfClass:NSURL.class] ? [value absoluteString] : value;
    if (![schema isKindOfClass:NSString.class] || !schema.length || schema.length>32768) return NO;
    NSURLComponents *route=[NSURLComponents componentsWithString:schema];
    if (![route.scheme.lowercaseString isEqual:@"sslocal"] ||
        ![@[@"webcast_lynxview",@"lynxview_popup",@"webcast_redirect",@"luckybox",@"red_envelope"] containsObject:route.host.lowercaseString]) return NO;
    NSArray *businesses=@[@"luckybox",@"lucky_box",@"red_envelope",@"redenvelope",@"luckymoney"];
    if ([businesses containsObject:route.host.lowercaseString]) return YES;
    for (NSURLQueryItem *item in route.queryItems) {
        NSString *key=item.name.lowercaseString, *text=item.value.lowercaseString;
        if ([@[@"entry",@"business",@"business_type"] containsObject:key] && [businesses containsObject:text]) return YES;
        if (![key isEqual:@"url"]) continue;
        NSURLComponents *page=[NSURLComponents componentsWithString:text];
        if (![@[@"https",@"http"] containsObject:page.scheme]) continue;
        if ([page.path hasSuffix:@"/revenue_short_touch_lynx_douyin/pages/red_packet_v3/template.js"]) return YES;

        for (NSString *part in page.path.pathComponents) {
            for (NSString *business in businesses) {
                NSString *bounded=[NSString stringWithFormat:@"_%@_",part];
                if ([bounded containsString:[NSString stringWithFormat:@"_%@_",business]]) return YES;
            }
        }
    }
    return NO;
}
static void DY778REQOfficialBind(id object, id route) {
    if ([object isKindOfClass:NSString.class] || [object isKindOfClass:NSURL.class] ||
        [object isKindOfClass:NSNumber.class] || object==NSNull.null ||
        ([object isKindOfClass:NSDictionary.class] && ![object count])) return;
    if (object && route && !objc_getAssociatedObject(object,&DY778REQOfficialKey))
        objc_setAssociatedObject(object,&DY778REQOfficialKey,route,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static id DY778REQOfficialRoute(id controller, id config, id schema) {
    DY778REQuietTicket *owner=(controller ? objc_getAssociatedObject(controller,&DY778REQuietKey) : nil) ?:
        (config ? objc_getAssociatedObject(config,&DY778REQuietKey) : nil) ?:
        (NSThread.isMainThread ? DY778REQuietScope : nil);
    if (owner && (!owner.manual || owner.retired)) return nil;
    id route=(controller ? objc_getAssociatedObject(controller,&DY778REQOfficialKey) : nil) ?:
        (config ? objc_getAssociatedObject(config,&DY778REQOfficialKey) : nil) ?: (__bridge id)DY778REQOfficialScope;
    if (!route && (owner.manual || DY778REQOfficialBusiness(schema))) route=[NSObject new];
    DY778REQOfficialBind(controller,route); DY778REQOfficialBind(config,route); return route;
}
static void DY778REQOfficialMounted(id controller, id route) {
    if (!NSThread.isMainThread || !route || ![controller isKindOfClass:UIViewController.class] ||
        objc_getAssociatedObject(controller,&DY778REQOfficialKey)!=route) return;
    DY778REQuietTicket *owner=objc_getAssociatedObject(controller,&DY778REQuietKey);
    if (owner && (!owner.manual || owner.retired)) return;
    UIViewController *vc=controller;
    if (!vc.viewIfLoaded.window || !(vc.parentViewController || vc.presentingViewController) ||
        vc.isBeingDismissed || vc.isMovingFromParentViewController ||
        objc_getAssociatedObject(vc,&DY778REQOfficialNotifiedKey)==route) return;
    objc_setAssociatedObject(vc,&DY778REQOfficialNotifiedKey,route,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DY778REQBusinessOpen *opening=owner.businessOpen;
    if (owner.manual && opening.manual==owner) { opening.manualController=vc; opening.mounted=YES; }
    DY778REQuietTicket *previous=DY778REQuietScope; DY778REQuietScope=nil;
    void *officialPrevious=DY778REQOfficialScope; DY778REQOfficialScope=NULL;
    @try { DY778REObserveOfficialContainer(vc); }
    @catch (__unused NSException *error) { DY778RecordHook(@"红包路由 / 官方容器观察",NO); }
    @finally { DY778REQuietScope=previous; DY778REQOfficialScope=officialPrevious; }
}
static id DY778REQOfficialCompletion(id controller, id completion) {
    id route=controller ? objc_getAssociatedObject(controller,&DY778REQOfficialKey) : nil;
    if (!route || !DY778REQVoidBlock(completion)) return completion;
    void (^nativeFinish)(void)=[completion copy];
    return [^{
        if (nativeFinish) nativeFinish();
        DY778REQOfficialMounted(controller,route);
    } copy];
}

static id DY778REQRouteSchema(id schema, id config, id controller) {

    for (id object in @[schema ?: NSNull.null,config ?: NSNull.null,controller ?: NSNull.null]) {
        if ([object isKindOfClass:NSString.class] || [object isKindOfClass:NSURL.class]) return object;
        for (NSString *key in @[@"schema",@"__origin_annie_schema",@"originURL",@"resolvedURL",@"url"]) {
            id value=DY778REModelValue(object,key);
            if ([value isKindOfClass:NSString.class] || [value isKindOfClass:NSURL.class]) return value;
        }
    }
    return nil;
}

@implementation DY778REQuietSession
+ (instancetype)beginWithHost:(UIViewController *)host room:(NSString *)room valid:(BOOL(^)(void))valid {
    NSString *rejection=!NSThread.isMainThread ? @"begin-off-main-thread" : !DY778REQuietReady ? @"begin-hooks-unavailable" :
        !host.viewIfLoaded.window ? @"begin-host-not-visible" : !room.length ? @"begin-room-missing" : !valid ? @"begin-validation-missing" :
        !valid() ? @"begin-validation-false" : nil;
    if (rejection) return nil;
    [DY778REQuietPending.session cancel];
    DY778REQuietSession *session=[self new]; session.host=host; session.validation=valid;
    DY778REQuietTicket *ticket=[DY778REQuietTicket new]; ticket.session=session; ticket.room=room;
    session.ticket=ticket; DY778REQuietPending=ticket; return session;
}
- (BOOL)valid {
    return NSThread.isMainThread && !_stopped && !_ticket.retired && _validation && _validation() &&
        _host.viewIfLoaded.window && !_host.isBeingDismissed && !_host.isMovingFromParentViewController;
}
- (UIView *)rootView { return _parent.viewIfLoaded; }

- (void)perform:(dispatch_block_t)open {
    if (![self valid] || !open) return;
    DY778REQuietTicket *previous=DY778REQuietScope; DY778REQuietScope=_ticket;
    @try { open(); } @catch (__unused NSException *e) {
         [self cancel];
    }
    @finally { DY778REQuietScope=previous; }
}
- (BOOL)openModernWithManager:(id)manager { return DY778REQModernOpen(self,manager); }
- (BOOL)openModernWithManager:(id)manager models:(NSArray *)models remaining:(NSDictionary<NSString *,NSNumber *> *)remaining {
    return DY778REQBusinessStart(self,manager,models);
}
- (BOOL)ownsView:(UIView *)view {
    return [self valid] && !_mounting && _appeared && _controller.parentViewController==_parent &&
        view.window==_host.viewIfLoaded.window && [view isDescendantOfView:self.rootView];
}
- (BOOL)attach:(UIViewController *)controller router:(id)router schema:(id)schema context:(id)context completion:(id)completion {
    if (!([self valid]) ||
        !([controller isKindOfClass:UIViewController.class])) return NO;
    if (_controller) {
        if (!(_controller==controller)) return NO;

        return _mounting || _appeared;
    }
    if (!(controller!=_host) ||
        !(controller.parentViewController==nil) ||
        !(controller.presentingViewController==nil) ||
        !(!CGRectIsEmpty(_host.view.bounds))) return NO;
    SEL add=NSSelectorFromString(@"_addChildViewController:fromVC:targetView:animated:context:completion:");
    SEL query=NSSelectorFromString(@"getQueryItemsWithSchema:");
    if (router) {
        BOOL addOK=DY778REQSignature(object_getClass(router),add,"v","@@@B@@");

        if (!(addOK)) return NO;
        BOOL queryOK=DY778REQSignature(object_getClass(router),query,"@","@");

        if (!(queryOK)) return NO;
    } else {

        if (!(DY778REQVoidBlock(completion))) return NO;
        for (NSString *name in @[@"show",@"popupShowAnimationFinished"]) {
            SEL sel=NSSelectorFromString(name); BOOL ok=DY778REQSignature(object_getClass(controller),sel,"v","");

            if (!(ok)) return NO;
        }
    }
    _mounting=YES; _controller=controller; _parent=[DY778REQuietHost new]; DY778REQTag(controller,_ticket);
    UIViewController *host=_host; UIView *container=_parent.view; container.frame=host.view.bounds;
    container.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    [host addChildViewController:_parent]; [_parent beginAppearanceTransition:YES animated:NO];
    [host.view insertSubview:container atIndex:0]; [_parent didMoveToParentViewController:host]; [_parent endAppearanceTransition];
    if (router) {
        id params=((id(*)(id,SEL,id))objc_msgSend)(router,query,schema); if (params) DY778Write(router,@"routerParams",params);
        ((void(*)(id,SEL,id,id,id,BOOL,id,id))objc_msgSend)(router,add,controller,_parent,container,NO,context,completion);
    } else {

        [_parent addChildViewController:controller]; controller.view.frame=container.bounds;
        [controller beginAppearanceTransition:YES animated:NO]; [container addSubview:controller.view];
        [controller didMoveToParentViewController:_parent];

        ((void(*)(id,SEL))objc_msgSend)(controller,NSSelectorFromString(@"show"));
        ((void(*)(id,SEL))objc_msgSend)(controller,NSSelectorFromString(@"popupShowAnimationFinished"));
        [controller endAppearanceTransition];
    }
    controller.view.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    [container setNeedsLayout]; [container layoutIfNeeded];
    _mounting=NO; _appeared=controller.parentViewController==_parent && controller.view.window==host.view.window;
    if (!([self valid] && _appeared)) { [self cancel]; return NO; }
    if (!router && completion) ((void(^)(void))completion)();

    DY778RecordHook(@"红包运行 / 静默页面已挂载",YES); return YES;
}
- (void)cancel {
    if (_stopped) return;
    _stopped=YES; _ticket.retired=YES; _validation=nil;

    if (DY778REQuietPending==_ticket) DY778REQuietPending=nil;
    UIViewController *controller=_controller; DY778REQuietHost *parent=_parent;
    DY778REQuietTicket *ticket=_ticket;
    DY778REQBusinessOpen *opening=ticket.businessOpen;
    _controller=nil; _parent=nil;
    BOOL nativeClose=parent && controller.parentViewController==parent && DY778REQuietOrigDismiss &&
        [controller isKindOfClass:NSClassFromString(@"BDXPopupViewController")] &&
        DY778REQSignature(object_getClass(controller),NSSelectorFromString(@"dismissWithAnimated:completion:"),"v","B@");
    if (opening.ticket==ticket) {
        opening.closing=nativeClose;

        if (!opening.invocations && !opening.manual) DY778REQEndBusinessOpen(opening);
    }
    __block BOOL cleaned=NO;
    dispatch_block_t cleanup=^{
        if (cleaned) return; cleaned=YES;
        if (parent && controller.parentViewController==parent) {
            [controller beginAppearanceTransition:NO animated:NO]; [controller willMoveToParentViewController:nil];
            [controller.viewIfLoaded removeFromSuperview];
            [controller endAppearanceTransition]; [controller removeFromParentViewController];
        }
        if (parent.parentViewController) {
            [parent beginAppearanceTransition:NO animated:NO]; [parent willMoveToParentViewController:nil];
            [parent.viewIfLoaded removeFromSuperview]; [parent removeFromParentViewController]; [parent endAppearanceTransition];
        }
        if (opening.ticket==ticket && opening.closing) {
            opening.closing=NO;
            if (opening.manager)
                objc_setAssociatedObject(opening.manager,&DY778REQBusinessLastCallKey,@(CACurrentMediaTime()),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (opening.manual && opening.waiting) DY778REQScheduleBusiness(opening);
        }
    };
    if (nativeClose) {

        void (^finished)(void)=^{
            if (NSThread.isMainThread) cleanup(); else dispatch_async(dispatch_get_main_queue(),cleanup);
        };
        @try {

            ((void(*)(id,SEL,BOOL,id))DY778REQuietOrigDismiss)(controller,NSSelectorFromString(@"dismissWithAnimated:completion:"),NO,finished);
        } @catch (__unused NSException *exception) {
             cleanup();
        }
        if (!cleaned) {

            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,4*NSEC_PER_SEC),dispatch_get_main_queue(),^{
                if (cleaned) return;

                cleanup();
            });
        }
    } else cleanup();

}
@end
void DY778REQuietManualTakeover(void) {
    if (!NSThread.isMainThread) return;
    DY778REQuietTicket *ticket=DY778REQuietPending;
    [ticket.session cancel];
    if (DY778REQuietPending==ticket) DY778REQuietPending=nil;
}
BOOL DY778REQuietBusinessOpening(id manager) {
    if (!NSThread.isMainThread || !manager) return NO;
    DY778REQBusinessOpen *opening=objc_getAssociatedObject(manager,&DY778REQBusinessOpenKey);
    return (opening.waiting || opening.closing) && opening.manager==manager;
}
void DY778REQuietPerformManual(dispatch_block_t open) {
    if (!NSThread.isMainThread || !open) return;
    DY778REQuietManualTakeover();
    DY778REQuietTicket *ticket=[DY778REQuietTicket new]; ticket.manual=YES;
    DY778REQuietTicket *previous=DY778REQuietScope; DY778REQuietScope=ticket;
    @try { open(); }
    @finally { DY778REQuietScope=previous; }
}
static void DY778REQManagerOpen(id manager, SEL cmd) {
    DY778REQuietTicket *ticket=NSThread.isMainThread ? DY778REQuietScope : nil;
    if (NSThread.isMainThread && (!ticket || ticket.manual) && DY778REQAdoptBusinessOpen(manager)) return;
    if (ticket && !ticket.manual) {
        if (DY778REQRouteValid(ticket)) [ticket.session openModernWithManager:manager];
        return;
    }
    if (NSThread.isMainThread)
        objc_setAssociatedObject(manager,&DY778REQBusinessLastCallKey,@(CACurrentMediaTime()),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    ((void(*)(id,SEL))DY778REQuietOrigManagerOpen)(manager,cmd);
}

static id DY778REQAioDialogRoute(id router, SEL cmd, id request) {
    DY778REQuietTicket *ticket=DY778REQTicket(nil,request,nil,DY778REModelValue(request,@"schema"));
    if (!ticket) {
        if (NSThread.isMainThread && DY778REQuietPending) DY778RecordHook(@"红包静默 / AioLink请求归属",NO);
        return ((id(*)(id,SEL,id))DY778REQuietOrigAioDialog)(router,cmd,request);
    }
    DY778REQTag(request,ticket);
    if (!DY778REQRouteValid(ticket)) {

        DY778RecordHook(@"红包静默 / 过期AioLink请求已拦截",YES); return nil;
    }
    if (!ticket.manual && !DY778REQuietAioReady) {

        DY778RecordHook(@"红包静默 / AioLink路由能力",NO); [ticket.session cancel]; return nil;
    }
    if (!ticket.manual && ticket.nativeStarted && !DY778REQNativePopupSchema(DY778REModelValue(request,@"schema"))) {

        [ticket.session cancel]; return nil;
    }

    DY778RecordHook(@"红包静默 / AioLink请求归属",YES);
    DY778REQuietTicket *previous=DY778REQuietScope; DY778REQuietScope=ticket;
    @try { return ((id(*)(id,SEL,id))DY778REQuietOrigAioDialog)(router,cmd,request); }
    @finally { DY778REQuietScope=previous; }
}

typedef void (^DY778REQRedirectCompletion)(NSString *, NSDictionary *, NSError *);
static void DY778REQRedirectRoute(id router, SEL cmd, id params, id completion) {
    DY778REQuietTicket *ticket=DY778REQTicket(nil,params,nil,nil);
    id official=(__bridge id)DY778REQOfficialScope;
    if (!ticket) {

        BOOL canObserve=NO;
        @try { canObserve=official && completion && DY778REQObjectBlock(completion,3); }
        @catch (__unused NSException *error) {}
        if (!canObserve) { ((void(*)(id,SEL,id,id))DY778REQuietOrigRedirect)(router,cmd,params,completion); return; }
        DY778REQRedirectCompletion nativeFinish=[completion copy];
        DY778REQRedirectCompletion observed=[^(NSString *schema, NSDictionary *queryItems, NSError *error) {
            void *officialPrevious=DY778REQOfficialScope; DY778REQOfficialScope=(__bridge void *)official;
            @try { nativeFinish(schema,queryItems,error); }
            @finally { DY778REQOfficialScope=officialPrevious; }
        } copy];
        ((void(*)(id,SEL,id,id))DY778REQuietOrigRedirect)(router,cmd,params,observed); return;
    }
    DY778REQTag(params,ticket);
    if (!DY778REQRouteValid(ticket)) { DY778RecordHook(@"红包静默 / 过期重定向已拦截",YES); return; }
    if (!completion || !DY778REQObjectBlock(completion,3)) {
        if (ticket.manual) {

            ((void(*)(id,SEL,id,id))DY778REQuietOrigRedirect)(router,cmd,params,completion); return;
        }
        if (ticket.nativeStarted) {

        }
        DY778RecordHook(@"红包静默 / 重定向回调ABI",NO); [ticket.session cancel]; return;
    }
    DY778RecordHook(@"红包静默 / 重定向票据捕获",YES);
    DY778REQRedirectCompletion nativeFinish=[completion copy];
    __block BOOL nativeDelivered=NO;
    DY778REQRedirectCompletion scoped=[^(NSString *schema, NSDictionary *queryItems, NSError *error) {
        dispatch_block_t deliver=^{
            if (!DY778REQRouteValid(ticket)) {

                DY778RecordHook(@"红包静默 / 过期重定向回调已拦截",YES); return;
            }
            if (!ticket.manual && ticket.nativeStarted) {
                if (nativeDelivered) {  return; }
                nativeDelivered=YES;

                if (error || !DY778REQNativePopupSchema(schema)) {

                    [ticket.session cancel]; return;
                }
            }
            DY778RecordHook(@"红包静默 / 重定向回调恢复",YES);
            DY778REQuietTicket *previous=DY778REQuietScope; DY778REQuietScope=ticket;
            void *officialPrevious=DY778REQOfficialScope; DY778REQOfficialScope=(__bridge void *)official;
            @try { nativeFinish(schema,queryItems,error); }
            @catch (__unused NSException *exception) {

                DY778RecordHook(@"红包静默 / 重定向回调执行",NO); [ticket.session cancel];
            }
            @finally { DY778REQuietScope=previous; DY778REQOfficialScope=officialPrevious; }
        };
        if (NSThread.isMainThread) deliver(); else dispatch_async(dispatch_get_main_queue(),deliver);
    } copy];
    ((void(*)(id,SEL,id,id))DY778REQuietOrigRedirect)(router,cmd,params,scoped);
}
static id DY778REQOpenRoute(id cls, SEL cmd, id config, id context, id completion) {
    DY778REQuietTicket *ticket=DY778REQTicket(nil,config,context,nil);
    if (!ticket) return ((id(*)(id,SEL,id,id,id))DY778REQuietOrigOpen)(cls,cmd,config,context,completion);
    DY778REQTag(config,ticket);
    if (!DY778REQRouteValid(ticket)) return nil;
    DY778REQuietTicket *previous=DY778REQuietScope; if (ticket) DY778REQuietScope=ticket;
    @try {
        id result=((id(*)(id,SEL,id,id,id))DY778REQuietOrigOpen)(cls,cmd,config,context,completion);
        DY778REQTag(result,ticket); return result;
    } @finally { DY778REQuietScope=previous; }
}
static id DY778REQCreateRoute(id cls, SEL cmd, id config, id context, id url, id completion) {
    DY778REQuietTicket *ticket=DY778REQTicket(nil,config,context,url);
    if (!ticket) return ((id(*)(id,SEL,id,id,id,id))DY778REQuietOrigCreate)(cls,cmd,config,context,url,completion);
    DY778REQTag(config,ticket);
    if (!DY778REQRouteValid(ticket)) return nil;
    DY778REQuietTicket *previous=DY778REQuietScope; if (ticket) DY778REQuietScope=ticket;
    @try {
        id result=((id(*)(id,SEL,id,id,id,id))DY778REQuietOrigCreate)(cls,cmd,config,context,url,completion);
        DY778REQTag(result,ticket); return result;
    } @finally { DY778REQuietScope=previous; }
}
static void DY778REQShowRoute(id cls, SEL cmd, id context, id config, id vc, id completion) {
    DY778REQuietTicket *ticket=DY778REQTicket(vc,config,context,nil);
    if (!ticket) {
        if (NSThread.isMainThread && DY778REQuietPending) DY778RecordHook(@"红包静默 / BDX展示归属",NO);
        ((void(*)(id,SEL,id,id,id,id))DY778REQuietOrigShow)(cls,cmd,context,config,vc,DY778REQOfficialCompletion(vc,completion));
        DY778REQOfficialMounted(vc,objc_getAssociatedObject(vc,&DY778REQOfficialKey)); return;
    }
    DY778RecordHook(@"红包静默 / BDX展示归属",YES);
    DY778REQTag(vc,ticket);
    if (ticket.manual && DY778REQRouteValid(ticket)) {
        DY778REQInScope(ticket,^{ ((void(*)(id,SEL,id,id,id,id))DY778REQuietOrigShow)(cls,cmd,context,config,vc,DY778REQOfficialCompletion(vc,completion)); });
        DY778REQOfficialMounted(vc,objc_getAssociatedObject(vc,&DY778REQOfficialKey)); return;
    }
    DY778REQuietSession *session=ticket.session;
    @try { if (!ticket.retired && [session attach:vc router:nil schema:nil context:context completion:completion]) { DY778RecordHook(@"红包静默 / BDX静默挂载",YES); return; } }
    @catch (__unused NSException *e) {}
    DY778RecordHook(@"红包静默 / BDX静默挂载",NO);

    [session cancel];
}
static void DY778REQShowVCRoute(id vc, SEL cmd) {
    DY778REQuietTicket *ticket=DY778REQTicket(vc,DY778REModelValue(vc,@"config"),DY778REModelValue(vc,@"context"),nil);
    if (!ticket) { ((void(*)(id,SEL))DY778REQuietOrigShowVC)(vc,cmd); return; }
    if (!DY778REQRouteValid(ticket)) return;
    DY778REQuietTicket *previous=DY778REQuietScope; if (ticket) DY778REQuietScope=ticket;
    @try { ((void(*)(id,SEL))DY778REQuietOrigShowVC)(vc,cmd); }
    @finally { DY778REQuietScope=previous; }
}
static void DY778REQTransitionRoute(id router, SEL cmd, id schema, id vc, id from, id context, id completion, id *error) {
    DY778REQuietTicket *ticket=DY778REQTicket(vc,nil,context,schema);
    if (!ticket) {
        if (NSThread.isMainThread && DY778REQuietPending) DY778RecordHook(@"红包静默 / Annie展示归属",NO);
        ((void(*)(id,SEL,id,id,id,id,id,id*))DY778REQuietOrigTransition)(router,cmd,schema,vc,from,context,DY778REQOfficialCompletion(vc,completion),error);
        DY778REQOfficialMounted(vc,objc_getAssociatedObject(vc,&DY778REQOfficialKey)); return;
    }
    DY778RecordHook(@"红包静默 / Annie展示归属",YES);
    DY778REQTag(vc,ticket);
    if (ticket.manual && DY778REQRouteValid(ticket)) {
        DY778REQuietTicket *previous=DY778REQuietScope; DY778REQuietScope=ticket;
        @try { ((void(*)(id,SEL,id,id,id,id,id,id*))DY778REQuietOrigTransition)(router,cmd,schema,vc,from,context,DY778REQOfficialCompletion(vc,completion),error); }
        @finally { DY778REQuietScope=previous; }
        DY778REQOfficialMounted(vc,objc_getAssociatedObject(vc,&DY778REQOfficialKey));
        return;
    }
    DY778REQuietSession *session=ticket.session;
    @try { if (!ticket.retired && [session attach:vc router:router schema:schema context:context completion:completion]) { DY778RecordHook(@"红包静默 / Annie静默挂载",YES); return; } }
    @catch (__unused NSException *e) {}
    DY778RecordHook(@"红包静默 / Annie静默挂载",NO);

    [session cancel];
}
static void DY778REQDismissRoute(id vc, SEL cmd, BOOL animated, id completion) {
    DY778REQuietTicket *ticket=objc_getAssociatedObject(vc,&DY778REQuietKey);
    if (!ticket) {
        ((void(*)(id,SEL,BOOL,id))DY778REQuietOrigDismiss)(vc,cmd,animated,completion);
        objc_setAssociatedObject(vc,&DY778REQOfficialNotifiedKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); return;
    }
    if (ticket.manual) {
        DY778REQBusinessOpen *opening=ticket.businessOpen;
        if (opening.manual==ticket) { opening.closed=YES; opening.nativeResult=nil; opening.manualController=nil; }
        DY778REQInScope(ticket,^{ ((void(*)(id,SEL,BOOL,id))DY778REQuietOrigDismiss)(vc,cmd,animated,completion); });
        objc_setAssociatedObject(vc,&DY778REQOfficialNotifiedKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); return;
    }
    [ticket.session cancel];
    if (completion && DY778REQVoidBlock(completion)) ((void(^)(void))completion)();
}

static id DY778REQAioDialog(id router, SEL cmd, id request) {
    DY778REQuietTicket *openingOwner=DY778REQTicket(nil,request,nil,DY778REModelValue(request,@"schema"));
    id repeatedResult=nil;
    if (!openingOwner && DY778REQRepeatedBusinessOpen(router,request,&repeatedResult)) return repeatedResult;
    if (!openingOwner && DY778REQConsumeBusinessOpen(router,request,&openingOwner) && !openingOwner) return nil;
    id official=DY778REQOfficialRoute(nil,request,DY778REQRouteSchema(nil,request,nil));
    void *previous=DY778REQOfficialScope; DY778REQOfficialScope=(__bridge void *)official;
    @try {
        id result=DY778REQAioDialogRoute(router,cmd,request);
        DY778REQBusinessOpen *opening=openingOwner.businessOpen;
        if (openingOwner.manual && opening.manual==openingOwner && !opening.waiting && !opening.closed) opening.nativeResult=result;
        return result;
    } @finally { DY778REQOfficialScope=previous; }
}
static void DY778REQRedirect(id router, SEL cmd, id params, id completion) {
    id official=DY778REQOfficialRoute(nil,params,DY778REQRouteSchema(nil,params,nil));
    void *previous=DY778REQOfficialScope; DY778REQOfficialScope=(__bridge void *)official;
    @try { DY778REQRedirectRoute(router,cmd,params,completion); }
    @finally { DY778REQOfficialScope=previous; }
}
static id DY778REQOpen(id cls, SEL cmd, id config, id context, id completion) {
    id official=DY778REQOfficialRoute(nil,config,DY778REQRouteSchema(nil,config,nil));
    void *previous=DY778REQOfficialScope; DY778REQOfficialScope=(__bridge void *)official;
    @try { id result=DY778REQOpenRoute(cls,cmd,config,context,completion); DY778REQOfficialBind(result,official); return result; }
    @finally { DY778REQOfficialScope=previous; }
}
static id DY778REQCreate(id cls, SEL cmd, id config, id context, id url, id completion) {
    id official=DY778REQOfficialRoute(nil,config,DY778REQRouteSchema(url,config,nil));
    void *previous=DY778REQOfficialScope; DY778REQOfficialScope=(__bridge void *)official;
    @try { id result=DY778REQCreateRoute(cls,cmd,config,context,url,completion); DY778REQOfficialBind(result,official); return result; }
    @finally { DY778REQOfficialScope=previous; }
}
static void DY778REQShow(id cls, SEL cmd, id context, id config, id vc, id completion) {
    id official=DY778REQOfficialRoute(vc,config,DY778REQRouteSchema(nil,config,vc));
    void *previous=DY778REQOfficialScope; DY778REQOfficialScope=(__bridge void *)official;
    @try { DY778REQShowRoute(cls,cmd,context,config,vc,completion); }
    @finally { DY778REQOfficialScope=previous; }
}
static void DY778REQShowVC(id vc, SEL cmd) { DY778REQShowVCRoute(vc,cmd); }
static void DY778REQTransition(id router, SEL cmd, id schema, id vc, id from, id context, id completion, id *error) {
    id official=DY778REQOfficialRoute(vc,nil,DY778REQRouteSchema(schema,nil,vc));
    void *previous=DY778REQOfficialScope; DY778REQOfficialScope=(__bridge void *)official;
    @try { DY778REQTransitionRoute(router,cmd,schema,vc,from,context,completion,error); }
    @finally { DY778REQOfficialScope=previous; }
}
static void DY778REQDismiss(id vc, SEL cmd, BOOL animated, id completion) { DY778REQDismissRoute(vc,cmd,animated,completion); }
static void DY778REQInstall(Class cls, NSString *method, const char *result, const char *args, IMP replacement, IMP *original) {
    if (*original) return;
    SEL sel=NSSelectorFromString(method);
    BOOL ok=DY778REQSignature(cls,sel,result,args) && DY778Hook(cls,sel,replacement,original);
    DY778RecordHook([@"红包静默 / " stringByAppendingString:method],ok);
}
void DY778REInstallQuietHooks(void) {
    if (!NSThread.isMainThread) return;
    Class popup=NSClassFromString(@"BDXPopupViewController"), meta=object_getClass(popup);
    DY778REQInstall(meta,@"openWithConfiguration:context:completion:","@","@@@",(IMP)DY778REQOpen,&DY778REQuietOrigOpen);
    DY778REQInstall(meta,@"createWithConfiguration:context:url:completion:","@","@@@@",(IMP)DY778REQCreate,&DY778REQuietOrigCreate);
    DY778REQInstall(meta,@"showContainerWithContext:config:vc:completion:","v","@@@@",(IMP)DY778REQShow,&DY778REQuietOrigShow);
    DY778REQInstall(popup,@"showContainerVc","v","",(IMP)DY778REQShowVC,&DY778REQuietOrigShowVC);
    DY778REQInstall(popup,@"dismissWithAnimated:completion:","v","B@",(IMP)DY778REQDismiss,&DY778REQuietOrigDismiss);
    DY778REQInstall(NSClassFromString(@"AnnieLiveBizRouter"),@"makeTransitionForSchema:controller:fromVC:context:completion:error:",
                    "v","@@@@@^",(IMP)DY778REQTransition,&DY778REQuietOrigTransition);
    DY778REQInstall(NSClassFromString(@"IESLiveAioLinkRouterImpl"),@"openHybridDialog:","@","@",(IMP)DY778REQAioDialog,&DY778REQuietOrigAioDialog);
    DY778REQInstall(NSClassFromString(@"IESLiveSchemeRedirectManager"),@"resolveRedirectSchemeWith:completion:","v","@@",(IMP)DY778REQRedirect,&DY778REQuietOrigRedirect);
    DY778REQInstall(NSClassFromString(@"IESLiveLuckyBoxServiceManager"),@"openGrabLuckyBoxView","v","",(IMP)DY778REQManagerOpen,&DY778REQuietOrigManagerOpen);
    DY778REQuietReady=DY778REQuietOrigOpen && DY778REQuietOrigCreate && DY778REQuietOrigShow &&
        DY778REQuietOrigShowVC && DY778REQuietOrigDismiss && DY778REQuietOrigTransition;
    DY778REQuietAioReady=DY778REQuietOrigAioDialog && DY778REQuietOrigRedirect;
}
BOOL DY778REQuietModernRouteReady(void) {
    return NSThread.isMainThread && DY778REQuietReady && DY778REQuietAioReady && DY778REQuietOrigManagerOpen;
}
