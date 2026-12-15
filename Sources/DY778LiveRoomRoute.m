// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveRoomRoute.h"
#import "DY778LiveRoomPlayerProbe.h"
#import "DY778LiveRoomContext.h"
#import "DY778LiveRoomHistoryView.h"
#import "DY778LiveAnalysisSession.h"
#import "DY778Core.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <limits.h>
#import <string.h>

static char DY778RoomReturnKey;
static char DY778RoomRetireIncompleteKey;

static BOOL DY778RouteSignature(Class cls, SEL selector, const char *result, const char *arguments) {
    Method method=cls ? class_getInstanceMethod(cls,selector) : NULL;
    if (!method || method_getNumberOfArguments(method)!=strlen(arguments)+2) return NO;
    char type[32]={0}; method_getReturnType(method,type,sizeof(type));
    if (!strchr(result,type[0])) return NO;
    for (NSUInteger i=0;i<strlen(arguments);i++) {
        method_getArgumentType(method,(unsigned int)i+2,type,sizeof(type));
        if (arguments[i]=='B' ? !strchr("Bc",type[0]) : arguments[i]=='Q' ? !strchr("Qq",type[0]) : type[0]!=arguments[i]) return NO;
    }
    return YES;
}
static BOOL DY778RouteCanCall(id object,NSString *selector,const char *result,const char *arguments) {
    return object && DY778RouteSignature(object_getClass(object),NSSelectorFromString(selector),result,arguments);
}
static UIViewController *DY778RouteStackMember(UIViewController *controller,UINavigationController *navigation) {
    for (UIViewController *candidate=controller;candidate && candidate!=navigation;candidate=candidate.parentViewController)
        if ([navigation.viewControllers containsObject:candidate]) return candidate;
    return nil;
}
static id DY778RouteObject(id object,NSString *key) {
    if (![object isKindOfClass:NSDictionary.class] && !DY778RouteCanCall(object,key,"@","")) return nil;
    return DY778LiveRoomValue(object,key);
}

static UIViewController *DY778RouteCurrentAudience(UIViewController *controller) {
    for (NSString *key in @[@"currentShowAudienceViewController",@"currentAudienceViewController",@"currentCenterChildViewController"]) {
        id value=DY778RouteObject(controller,key);
        if ([value isKindOfClass:UIViewController.class]) return value;
    }
    return nil;
}
static BOOL DY778RouteOwnsController(UIViewController *controller,id aisle) {
    return aisle && (DY778RouteObject(controller,@"roomAisle")==aisle ||
        DY778RouteObject(DY778RouteObject(controller,@"roomGuarder"),@"roomAisle")==aisle ||
        DY778RouteObject(DY778RouteObject(controller,@"context"),@"originRoomAisle")==aisle);
}
static NSString *DY778RouteVisibleRoom(UIViewController *controller) {
    NSString *room=DY778LiveContextRoomID(DY778RouteObject(DY778RouteObject(controller,@"roomGuarder"),@"roomModel"));
    if (!room) room=DY778LiveContextRoomID(DY778RouteObject(controller,@"roomModel"));
    if (!room) room=DY778LiveContextRoomID(DY778RouteObject(controller,@"roomID"));
    return room;
}
static NSNumber *DY778RouteRoomNumber(id value) {
    if (![value isKindOfClass:NSString.class] || ![value length] || [value length]>19) return nil;
    unsigned long long number=0;
    for (NSUInteger i=0;i<[value length];i++) {
        unichar c=[value characterAtIndex:i]; if (c<'0' || c>'9') return nil;
        if (number>((unsigned long long)LLONG_MAX-(c-'0'))/10) return nil;
        number=number*10+(c-'0');
    }
    return number ? @(number) : nil;
}
static NSString *DY778RouteText(id object,NSArray *keys,BOOL numeric) {
    for (NSString *key in keys) {
        id value=DY778LiveRoomValue(object,key);
        NSString *text=[value isKindOfClass:NSString.class] ? value : [value isKindOfClass:NSNumber.class] ? [value stringValue] : nil;
        if (text.length && (!numeric || DY778RouteRoomNumber(text))) return text;
    }
    return @"";
}
static id DY778RouteUnwrapModel(id model,NSString *room) {

    for (NSUInteger depth=0;model && depth<5;depth++) {
        if (![room isEqual:DY778LiveContextRoomID(model)]) return nil;
        id nested=DY778LiveRoomValue(model,@"roomModel") ?: DY778LiveRoomValue(model,@"rawRoom") ?: DY778LiveRoomValue(model,@"rawHTSLiveRoomModel");
        if (!nested || nested==model) return model;
        model=nested;
    }
    return nil;
}
static NSDictionary *DY778RouteMetadata(UIViewController *source) {
    NSString *room=DY778RouteVisibleRoom(source); if (!DY778RouteRoomNumber(room)) return nil;
    id model=DY778RouteUnwrapModel(DY778RouteObject(DY778RouteObject(source,@"roomGuarder"),@"roomModel"),room) ?:
        DY778RouteUnwrapModel(DY778RouteObject(source,@"roomModel"),room);
    id owner=DY778LiveRoomValue(model,@"owner") ?: DY778LiveRoomValue(model,@"ownerUser");
    id aisle=DY778RouteObject(source,@"roomAisle");
    if (![room isEqual:DY778LiveContextRoomID(aisle)]) aisle=nil;
    NSString *uid=DY778RouteText(owner,@[@"userID",@"userId",@"idStr",@"id_str",@"id_p",@"uid",@"id",@"identifier"],YES);
    if (!uid.length) uid=DY778RouteText(model,@[@"ownerUserID",@"ownerUserId",@"owner_user_id"],YES);
    if (!uid.length) uid=DY778RouteText(aisle,@[@"anchorID"],YES);
    NSString *sec=DY778RouteText(owner,@[@"secUserID",@"sec_uid",@"secUid",@"secUID"],NO);
    if (!sec.length) sec=DY778RouteText(aisle,@[@"secAnchorID"],NO);
    return uid.length ? @{@"room":room,@"ownerID":uid,@"secOwnerID":sec} : nil;
}
static NSDictionary *DY778RouteTarget(NSDictionary *target) {
    NSNumber *room=DY778RouteRoomNumber(target[@"room"]),*owner=DY778RouteRoomNumber(target[@"ownerID"]);
    if (!room || !owner) return nil;
    return @{@"room":room.stringValue,@"ownerID":owner.stringValue,
        @"secOwnerID":[target[@"secOwnerID"] isKindOfClass:NSString.class] ? [target[@"secOwnerID"] copy] : @""};
}
static id DY778RouteTransactor(void) {
    Class cls=NSClassFromString(@"IESLiveEnterAudienceRoomTransactor");
    if (!DY778RouteCanCall(cls,@"sharedTransactor","@","")) return nil;
    id router=((id (*)(id,SEL))objc_msgSend)(cls,NSSelectorFromString(@"sharedTransactor"));
    return DY778RouteCanCall(router,@"enterAudienceRoomWithRoomAisle:","@","@") ? router : nil;
}
static BOOL DY778RouteCanRetire(UIViewController *owner) {
    id process=DY778RouteObject(owner,@"exitProcess");
    return ![objc_getAssociatedObject(process,&DY778RoomRetireIncompleteKey) boolValue] &&
        DY778RouteCanCall(process,@"closeAllRoomWithAllowSmoothLeave:allowPostLiveDidCloseService:preferOptions:callTrace:","v","BB@@") &&
        DY778RouteCanCall(process,@"prepareForClose:reuseFlag:","v","QB") && DY778RouteCanCall(process,@"closed","Bc","");
}
static NSError *DY778RouteError(NSInteger code) {
    return [NSError errorWithDomain:@"DY778LiveRoomRoute" code:code userInfo:nil];
}

@interface DY778RoomRetirement : NSObject
@property(nonatomic,weak) id process;
@property(nonatomic,strong) DY778LiveRoomPlayerProbe *player;
@property(nonatomic) BOOL requested;
@property(nonatomic,readonly) BOOL complete;
@end
@implementation DY778RoomRetirement
- (BOOL)complete {
    id process=self.process; DY778LiveRoomPlayerProbe *player=self.player;
    return self.requested && (!process || [DY778LiveRoomValue(process,@"closed") boolValue]) &&
        (!player || player.stopped);
}
@end
static NSArray *DY778RouteAudiences(UIViewController *owner,UIViewController *member) {
    NSMutableArray *audiences=[NSMutableArray arrayWithObject:owner],*pending=[NSMutableArray array];
    if (member && member!=owner) [pending addObject:member];

    for (NSUInteger i=0;i<pending.count && i<64;i++) {
        UIViewController *candidate=pending[i];
        if (candidate!=owner && DY778RouteObject(candidate,@"exitProcess")) [audiences addObject:candidate];
        for (UIViewController *child in candidate.childViewControllers)
            if (![pending containsObject:child] && child!=candidate) [pending addObject:child];
    }
    return audiences;
}
static NSDictionary *DY778RouteCloseOptions(id process) {
    @try {
        if (DY778RouteCanCall(process,@"generateCloseAllRoomPreferenceOptionsWithParams:","@","@")) {
            id options=((id (*)(id,SEL,id))objc_msgSend)(process,NSSelectorFromString(@"generateCloseAllRoomPreferenceOptionsWithParams:"),nil);
            if ([options isKindOfClass:NSDictionary.class]) return options;
        }
    } @catch (__unused NSException *exception) {}
    return @{};
}
static NSArray *DY778RouteRetire(UIViewController *owner,UIViewController *member) {
    NSArray *audiences=DY778RouteAudiences(owner,member);
    id process=nil,aisle=nil,entryContext=nil;
    DY778RoomRetirement *probe=nil;
    NSMutableArray *retired=[NSMutableArray array];
    for (UIViewController *audience in audiences) {
        if (!DY778RouteCanRetire(audience)) {
             return nil;
        }
        process=DY778RouteObject(audience,@"exitProcess");
        probe=[DY778RoomRetirement new]; probe.process=process;

        NSString *sourceRoom=DY778RouteVisibleRoom(audience) ?: DY778LiveContextRoomID(audience);
        probe.player=[DY778LiveRoomPlayerProbe captureForRetirementFromOwner:audience room:sourceRoom];
        if (!probe.player) return nil;
        [retired addObject:probe];
    }

    for (NSUInteger index=0;index<audiences.count;index++) {
        UIViewController *audience=audiences[index]; probe=retired[index];
        @try {
            process=DY778RouteObject(audience,@"exitProcess");
            if (process!=probe.process) return nil;
            if (![DY778LiveRoomValue(process,@"closed") boolValue]) {
                if (![probe.player matchesOwner:audience room:probe.player.roomID]) return nil;

                ((void (*)(id,SEL,BOOL,BOOL,id,id))objc_msgSend)(process,NSSelectorFromString(@"closeAllRoomWithAllowSmoothLeave:allowPostLiveDidCloseService:preferOptions:callTrace:"),NO,YES,DY778RouteCloseOptions(process),@"dy778_room_switch");

                objc_setAssociatedObject(process,&DY778RoomRetireIncompleteKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                ((void (*)(id,SEL,unsigned long long,BOOL))objc_msgSend)(process,NSSelectorFromString(@"prepareForClose:reuseFlag:"),0,NO);
                objc_setAssociatedObject(process,&DY778RoomRetireIncompleteKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            probe.requested=YES;

            aisle=DY778RouteObject(audience,@"roomAisle");
            entryContext=DY778RouteObject(aisle,@"roomContext");
            if (DY778RouteCanCall(entryContext,@"setForbidEnter:","v","B")) [entryContext setValue:@YES forKey:@"forbidEnter"];
            if (DY778RouteCanCall(aisle,@"cancelRoomAisle","v","")) ((void (*)(id,SEL))objc_msgSend)(aisle,NSSelectorFromString(@"cancelRoomAisle"));

        } @catch (NSException *exception) {

            return nil;
        }
    }
    @try {
        if (DY778RouteCanCall(member,@"unmountInnerFeed","v",""))
            ((void (*)(id,SEL))objc_msgSend)(member,NSSelectorFromString(@"unmountInnerFeed"));
    } @catch (NSException *exception) {
         return nil;
    }
    return retired;
}

@class DY778RoomHistory;
@interface DY778LiveRoomRoute ()
@property(nonatomic,strong) id aisle,result;
@property(nonatomic,weak) DY778RoomHistory *history;
@property(nonatomic,copy) NSDictionary *target;
@property(nonatomic,strong) NSError *failure;
@property(nonatomic) BOOL stopped,didArrive,userClosed,sourceExited,started;
@property(nonatomic) NSTimeInterval deadline;
@property(nonatomic) NSTimeInterval visibleSince;
- (void)check;
- (void)fail:(NSError *)error;
@end
@interface DY778RoomHistory : DY778LiveRoomHistoryView
@property(nonatomic,weak) UINavigationController *navigation;
@property(nonatomic,weak) UIWindow *window;
@property(nonatomic,weak) UIViewController *currentOwner,*currentMember;
@property(nonatomic,copy) NSString *account;
@property(nonatomic) NSUInteger credentialRevision;
@property(nonatomic,strong) NSMutableArray<NSDictionary *> *rooms;
@property(nonatomic,strong) NSArray<DY778RoomRetirement *> *retired;
@property(nonatomic,copy) NSDictionary *currentTarget,*retryTarget;
@property(nonatomic,strong) DY778LiveRoomRoute *pending;
@property(nonatomic) BOOL changing,invalidated;
@property(nonatomic,readonly) BOOL valid;
- (DY778LiveRoomRoute *)prepareTarget:(NSDictionary *)target;
- (BOOL)closeOwner:(UIViewController *)owner;
- (void)returnPrevious;
- (void)removeLiveMember;
@end
static DY778RoomHistory *DY778RouteHistory(UIViewController *owner) {
    if (!owner) return nil;
    id aisle=DY778RouteObject(owner,@"roomAisle");
    id link=aisle ? objc_getAssociatedObject(aisle,&DY778RoomReturnKey) : nil;
    if ([link isKindOfClass:DY778RoomHistory.class]) return link;
    DY778RoomHistory *attached=objc_getAssociatedObject(owner,&DY778RoomReturnKey);
    if ([attached isKindOfClass:DY778RoomHistory.class] && (attached.changing || attached.currentOwner==owner ||
        [owner.navigationController.viewControllers containsObject:attached])) return attached;
    for (UIViewController *controller in owner.navigationController.viewControllers)
        if ([controller isKindOfClass:DY778RoomHistory.class]) return (id)controller;
    return nil;
}
@implementation DY778RoomHistory
- (instancetype)init {
    if ((self=[super init])) {
        self.hidesBottomBarWhenPushed=YES;
        _rooms=[NSMutableArray array]; _account=DY778CurrentAccountID() ?: @""; _credentialRevision=DY778LACredentialRevision();
        __weak typeof(self) weak=self;
        self.retryAction=^{ DY778RoomHistory *history=weak; if (history.valid && !history.pending && history.retryTarget) {

            DY778LiveRoomRoute *route=[history prepareTarget:history.retryTarget];
            if (route) [route check]; else [history showStatus:@"暂时无法准备直播间，请重试或返回上一房间" loading:NO canRetry:YES];
        } };
        self.backAction=^{ [weak returnPrevious]; };
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(interrupt) name:UIApplicationWillResignActiveNotification object:nil];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(invalidate) name:DY778LAWillInvalidateCredentialsNotification object:nil];
    }
    return self;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (BOOL)valid {
    return !self.invalidated && self.window && [self.navigation.viewControllers containsObject:self] &&
        [self.account isEqual:DY778CurrentAccountID() ?: @""] && self.credentialRevision==DY778LACredentialRevision() && DY778Bool(@"liveAnalysis.enabled");
}
- (void)interrupt { [self.pending cancel]; [self finishTransitionAnimated:NO]; }
- (void)invalidate { self.invalidated=YES; [self.rooms removeAllObjects]; self.retryTarget=nil; [self.pending cancel]; [self finishTransitionAnimated:NO]; }
- (void)removeLiveMember {
    UINavigationController *nav=self.navigation;
    NSUInteger index=[nav.viewControllers indexOfObjectIdenticalTo:self];
    if (index!=NSNotFound) [nav setViewControllers:[nav.viewControllers subarrayWithRange:NSMakeRange(0,index+1)] animated:NO];
    self.currentOwner=nil; self.currentMember=nil;
}
- (DY778LiveRoomRoute *)prepareTarget:(NSDictionary *)target {
    if (self.pending || !DY778RouteTarget(target)) return nil;
    DY778LiveRoomRoute *route=[DY778LiveRoomRoute new]; route.history=self; route.target=DY778RouteTarget(target);
    route.sourceExited=YES; route.deadline=NSProcessInfo.processInfo.systemUptime+12; route.visibleSince=-1;
    @try {
        route.aisle=[NSClassFromString(@"IESLiveEnterRoomAisle") new];
        id aisle=route.aisle,context=DY778RouteObject(aisle,@"roomContext"); if (!context) return nil;
        [aisle setValue:self forKey:@"sourceController"]; [aisle setValue:DY778RouteRoomNumber(route.target[@"room"]) forKey:@"roomID"];
        [aisle setValue:route.target[@"ownerID"] forKey:@"anchorID"]; [aisle setValue:route.target[@"secOwnerID"] forKey:@"secAnchorID"];
        [aisle setValue:@"live_merge" forKey:@"enterFrom"]; [aisle setValue:@"live_cover" forKey:@"enterMethod"];
        [context setValue:@YES forKey:@"singleRoom"]; [context setValue:@YES forKey:@"forceSingleRoom"];
        [context setValue:@2 forKey:@"showVCStyle"]; [context setValue:@YES forKey:@"disableReplace"];
        objc_setAssociatedObject(aisle,&DY778RoomReturnKey,self,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } @catch (NSException *exception) {
         return nil;
    }
    self.pending=route; self.retryTarget=route.target;

    [self showStatus:@"正在进入直播间…" loading:YES canRetry:NO]; return route;
}
- (BOOL)closeOwner:(UIViewController *)owner {
    if (self.changing) return YES;
    UINavigationController *nav=self.navigation; UIViewController *member=DY778RouteStackMember(owner,nav);
    if (!member || member==self || nav.topViewController!=member || ![nav.viewControllers containsObject:self]) return NO;
    self.changing=YES;
    DY778LiveRoomRoute *route=self.pending;
    route.userClosed=YES; [route cancel];
    [self captureTransitionFromView:owner.viewIfLoaded];
    self.retired=DY778RouteRetire(owner,member);
    if (!self.retired) { [self finishTransitionAnimated:NO]; self.changing=NO; DY778Toast(@"直播间尚未完成退出，请再试一次"); return YES; }
    [self removeLiveMember]; self.currentTarget=nil; self.retryTarget=nil;
    self.changing=NO; [self returnPrevious]; return YES;
}
- (void)returnPrevious {
    if (self.changing) return;
    if (self.currentOwner && self.navigation.topViewController!=self) { [self closeOwner:self.currentOwner]; return; }
    DY778LiveRoomRoute *route=self.pending; route.userClosed=YES; [route cancel];
    if (!self.valid || !self.rooms.count) {
        [self finishTransitionAnimated:NO];
        [self.rooms removeAllObjects]; self.retryTarget=nil;
        UINavigationController *nav=self.navigation; NSUInteger index=[nav.viewControllers indexOfObjectIdenticalTo:self];
        if (index!=NSNotFound && index>0) [nav setViewControllers:[nav.viewControllers subarrayWithRange:NSMakeRange(0,index)] animated:!UIAccessibilityIsReduceMotionEnabled()];
        else if (index==0) [nav dismissViewControllerAnimated:!UIAccessibilityIsReduceMotionEnabled() completion:nil];
        return;
    }
    NSDictionary *target=self.rooms.lastObject; [self.rooms removeLastObject];
    DY778LiveRoomRoute *next=[self prepareTarget:target];
    if (next) [next check]; else {
        self.retryTarget=target;
        [self showStatus:@"暂时无法重新进入直播间，可重试或返回上一房间" loading:NO canRetry:YES];
    }
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.changing || self.pending || self.retryTarget || self.navigation.topViewController!=self) return;

    UIViewController *old=self.currentOwner,*member=self.currentMember;
    [self showPreparedReturnTransition];
    if (old) self.retired=DY778RouteRetire(old,member);
    self.currentOwner=nil; self.currentMember=nil; self.currentTarget=nil;
    if (old && !self.retired) { [self showStatus:@"上一直播间尚未退出，请返回后重试" loading:NO canRetry:NO]; return; }
    [self returnPrevious];
}
@end

@implementation DY778LiveRoomRoute
+ (NSString *)startIssueFrom:(UIViewController *)source {
    UINavigationController *navigation=source.navigationController;
    UIViewController *member=DY778RouteStackMember(source,navigation);
    DY778RoomHistory *history=DY778RouteHistory(source);
    if (!NSThread.isMainThread || !member || navigation.topViewController!=member || !source.viewIfLoaded.window ||
        source.isBeingDismissed || source.isMovingFromParentViewController) return @"当前直播界面正在切换，请稍后重试";
    if (history && (!history.valid || history.pending || history.changing)) return @"上一次直播间切换尚未结束，请稍后重试";
    if (!DY778RouteMetadata(source)) return @"当前直播间信息尚未就绪，请刷新后重试";
    for (UIViewController *audience in DY778RouteAudiences(source,member))
        if (!DY778RouteCanRetire(audience)) return @"当前直播间尚未准备好退出，请稍后重试";
    NSString *unsupported=@"当前版本暂无法完成直播间切换";
    if (!DY778RouteTransactor()) return unsupported;
    Class aisle=NSClassFromString(@"IESLiveEnterRoomAisle"),context=NSClassFromString(@"IESLiveEnterRoomContext");
    for (NSString *setter in @[@"setSourceController:",@"setRoomID:",@"setAnchorID:",@"setSecAnchorID:",@"setEnterFrom:",@"setEnterMethod:"])
        if (!DY778RouteSignature(aisle,NSSelectorFromString(setter),"v","@")) return unsupported;
    for (NSString *setter in @[@"setSingleRoom:",@"setForceSingleRoom:",@"setDisableReplace:",@"setForbidEnter:"])
        if (!DY778RouteSignature(context,NSSelectorFromString(setter),"v","B")) return unsupported;
    if (!DY778RouteSignature(aisle,NSSelectorFromString(@"cancelRoomAisle"),"v","") ||
        !DY778RouteSignature(aisle,NSSelectorFromString(@"roomContext"),"@","") ||
        !DY778RouteSignature(context,NSSelectorFromString(@"setShowVCStyle:"),"v","Q")) return unsupported;
    return nil;
}
+ (BOOL)canStartFrom:(UIViewController *)source { return [self startIssueFrom:source]==nil; }
+ (instancetype)startFrom:(UIViewController *)source target:(NSDictionary *)target {
    NSDictionary *destination=DY778RouteTarget(target),*origin=DY778RouteTarget(DY778RouteMetadata(source));
    if (!destination || !origin || [origin[@"room"] isEqual:destination[@"room"]] || ![self canStartFrom:source]) return nil;
    UINavigationController *nav=source.navigationController; UIViewController *member=DY778RouteStackMember(source,nav);
    DY778RoomHistory *history=DY778RouteHistory(source);
    BOOL initial=!history;
    if (!history) { history=[DY778RoomHistory new]; history.navigation=nav; history.window=source.viewIfLoaded.window; }
    NSDictionary *previousRetry=history.retryTarget;
    DY778LiveRoomRoute *route=[history prepareTarget:destination]; if (!route) return nil;
    route.sourceExited=NO; history.changing=YES;
    [history captureTransitionFromView:source.viewIfLoaded];
    id previousLink=objc_getAssociatedObject(source,&DY778RoomReturnKey);
    objc_setAssociatedObject(source,&DY778RoomReturnKey,history,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSArray *retired=DY778RouteRetire(source,member);
    if (!retired) {
        [route fail:DY778RouteError(3)];
        history.retryTarget=previousRetry;
        objc_setAssociatedObject(source,&DY778RoomReturnKey,previousLink,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        history.changing=NO;

        return nil;
    }
    route.sourceExited=YES; history.retired=retired;
    [history.rooms addObject:origin];
    if (initial) {
        NSUInteger index=[nav.viewControllers indexOfObjectIdenticalTo:member];
        NSMutableArray *stack=[[nav.viewControllers subarrayWithRange:NSMakeRange(0,index)] mutableCopy];
        [stack addObject:history]; [nav setViewControllers:stack animated:NO];
    } else [history removeLiveMember];
    history.currentTarget=nil; history.changing=NO;

    [route check];
    return route;
}
- (BOOL)sourceAvailable { return self.history.valid; }
- (BOOL)finished { return self.didArrive || self.userClosed; }
- (BOOL)arrived {
    if (self.didArrive) return YES;
    if (!NSThread.isMainThread || !self.aisle || !self.started) return NO;
    DY778RoomHistory *history=self.history; UINavigationController *nav=history.navigation;
    UIViewController *member=nav.topViewController;
    NSUInteger index=[nav.viewControllers indexOfObjectIdenticalTo:history];
    if (!member || member==history || index==NSNotFound || index+1>=nav.viewControllers.count || !member.viewIfLoaded.window) return NO;
    id transientTarget=DY778RouteObject(self.aisle,@"targetController");
    BOOL owns=NO; UIViewController *destination=member;
    for (NSUInteger depth=0;destination && depth<8;depth++) {
        if (destination.isBeingDismissed || destination.isMovingFromParentViewController || DY778RouteStackMember(destination,nav)!=member ||
            destination.viewIfLoaded.window!=member.viewIfLoaded.window) return NO;
        owns=owns || destination==transientTarget || DY778RouteOwnsController(destination,self.aisle);
        UIViewController *selected=DY778RouteCurrentAudience(destination);
        if (selected) { if (selected==destination) return NO; destination=selected; continue; }
        if (!owns || (DY778RouteCanCall(destination,@"hasReleaseAudience","Bc","") && [DY778LiveRoomValue(destination,@"hasReleaseAudience") boolValue]) ||
            ![self.target[@"room"] isEqual:DY778RouteVisibleRoom(destination)]) return NO;

        NSNumber *rendered=[DY778LiveRoomPlayerProbe captureFromOwner:destination room:self.target[@"room"]].rendered;
        id model=DY778RouteUnwrapModel(DY778RouteObject(DY778RouteObject(destination,@"roomGuarder"),@"roomModel"),self.target[@"room"]) ?:
            DY778RouteUnwrapModel(DY778RouteObject(destination,@"roomModel"),self.target[@"room"]);
        BOOL audioRoom=[DY778LiveRoomValue(model,@"liveTypeAudio") boolValue];
        if (!audioRoom && rendered && !rendered.boolValue) {
            if (self.visibleSince<0) self.visibleSince=NSProcessInfo.processInfo.systemUptime;
            if (NSProcessInfo.processInfo.systemUptime-self.visibleSince<1.5) return NO;
        }
        self.didArrive=YES; history.currentOwner=destination; history.currentMember=member; history.currentTarget=self.target;
        history.retryTarget=nil; history.pending=nil; history.retired=nil;
        objc_setAssociatedObject(destination,&DY778RoomReturnKey,history,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [history finishTransitionAnimated:YES];

        self.result=nil; return YES;
    }
    return NO;
}
- (NSError *)error {
    if (self.failure) return self.failure;
    id error=DY778RouteObject(self.result ?: DY778RouteObject(self.aisle,@"result"),@"error");
    return [error isKindOfClass:NSError.class] ? error : nil;
}
- (void)check {
    if (self.stopped || self.finished) return;
    DY778RoomHistory *history=self.history;
    if (!history.valid || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) { [self cancel]; return; }
    if (self.arrived) return;
    if (self.error) { [self fail:self.error]; return; }
    if (NSProcessInfo.processInfo.systemUptime>=self.deadline) { [self fail:DY778RouteError(2)]; return; }
    if (!self.started && !history.retired) { [self fail:DY778RouteError(3)]; return; }
    BOOL stopped=YES; for (DY778RoomRetirement *probe in history.retired) if (!probe.complete) stopped=NO;
    if (!self.started && stopped && history.navigation.topViewController==history && history.viewIfLoaded.window && !history.navigation.transitionCoordinator) {
        self.started=YES;
        @try {
            id router=DY778RouteTransactor();
            if (!router) { [self fail:DY778RouteError(1)]; return; }

            self.result=((id (*)(id,SEL,id))objc_msgSend)(router,NSSelectorFromString(@"enterAudienceRoomWithRoomAisle:"),self.aisle);
        } @catch (NSException *exception) {

            [self fail:DY778RouteError(1)]; return;
        }
    }
    __weak typeof(self) weak=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,50*NSEC_PER_MSEC),dispatch_get_main_queue(),^{ [weak check]; });
}
- (void)fail:(NSError *)error {
    if (self.stopped || self.didArrive) return;

    self.failure=error; [self cancel];
}
- (void)cancel {
    if (self.stopped) return;
    if ([self arrived]) { self.stopped=YES; self.aisle=nil; self.result=nil; return; }
    self.stopped=YES; DY778RoomHistory *history=self.history;

    @try {
        id context=DY778RouteObject(self.aisle,@"roomContext");
        if (DY778RouteCanCall(context,@"setForbidEnter:","v","B")) [context setValue:@YES forKey:@"forbidEnter"];
        if (DY778RouteCanCall(self.aisle,@"cancelRoomAisle","v","")) ((void (*)(id,SEL))objc_msgSend)(self.aisle,NSSelectorFromString(@"cancelRoomAisle"));
    } @catch (__unused NSException *exception) {}
    UIViewController *member=history.navigation.topViewController,*owner=member;
    for (NSUInteger depth=0;owner && depth<8;depth++) { UIViewController *selected=DY778RouteCurrentAudience(owner); if (!selected || selected==owner) break; owner=selected; }
    if (!history.changing && member!=history && (DY778RouteOwnsController(member,self.aisle) || DY778RouteOwnsController(owner,self.aisle))) {
        history.changing=YES; NSArray *retired=DY778RouteRetire(owner,member);
        if (retired) { history.retired=retired; [history removeLiveMember]; }
        history.changing=NO;
    }
    if (history.pending==self) history.pending=nil;
    [history finishTransitionAnimated:NO];
    if (!self.userClosed) [history showStatus:self.failure ? @"暂时无法进入直播间，可重试或返回上一房间" : @"切换已取消，可重新进入或返回上一房间" loading:NO canRetry:history.valid && history.retired!=nil];
    self.result=nil; self.aisle=nil;
}
@end

static UIViewController *DY778RouteDismissableMember(UIViewController *owner) {
    UINavigationController *nav=owner.navigationController;
    UIViewController *member=DY778RouteStackMember(owner,nav);
    if (member && nav.topViewController==member) {
        NSUInteger index=[nav.viewControllers indexOfObjectIdenticalTo:member];
        if (index>0 && index!=NSNotFound) return member;
        if (index==0 && nav.presentingViewController) return nav;
    }
    for (UIViewController *candidate=owner;candidate;candidate=candidate.parentViewController)
        if (candidate.presentingViewController) return candidate;
    return nil;
}
static BOOL DY778RouteMemberSelectsOwner(UIViewController *member,UIViewController *owner) {
    if (member==owner) return YES;
    UIViewController *selected=member;
    if ([selected isKindOfClass:UINavigationController.class]) selected=((UINavigationController *)selected).topViewController;
    for (NSUInteger depth=0;selected && depth<12;depth++) {
        if (selected==owner) return YES;
        UIViewController *next=DY778RouteCurrentAudience(selected);
        if (!next) {
            NSArray *children=selected.childViewControllers;
            if (children.count==1 && [children.firstObject isKindOfClass:UIViewController.class]) next=children.firstObject;
        }
        if (next==selected) return NO;
        selected=next;
    }
    return NO;
}
BOOL DY778LiveRoomRouteCanLeaveCurrentRoom(UIViewController *owner) {
    if (!NSThread.isMainThread || !owner.viewIfLoaded.window || owner.isBeingDismissed ||
        owner.isMovingFromParentViewController || owner.presentedViewController || owner.transitionCoordinator) return NO;
    DY778RoomHistory *history=DY778RouteHistory(owner);
    if (history && (history.changing || history.pending || history.currentOwner!=owner)) return NO;
    UIViewController *member=DY778RouteDismissableMember(owner);
    if (!member || !DY778RouteMemberSelectsOwner(member,owner)) return NO;
    for (UIViewController *audience in DY778RouteAudiences(owner,member))
        if (!DY778RouteCanRetire(audience)) return NO;
    return YES;
}
static BOOL DY778RouteDismissRetired(UIViewController *owner,UIViewController *member) {
    UINavigationController *nav=owner.navigationController;
    NSUInteger index=[nav.viewControllers indexOfObjectIdenticalTo:member];
    if (nav && index!=NSNotFound && index>0 && nav.topViewController==member) {
        [nav setViewControllers:[nav.viewControllers subarrayWithRange:NSMakeRange(0,index)] animated:NO];
        return YES;
    }
    if (member.presentingViewController.presentedViewController==member) {
        [member dismissViewControllerAnimated:NO completion:nil]; return YES;
    }
    return NO;
}
BOOL DY778LiveRoomRouteCloseCurrentRoom(UIViewController *owner) {
    if (!DY778LiveRoomRouteCanLeaveCurrentRoom(owner)) return NO;
    DY778RoomHistory *history=DY778RouteHistory(owner);
    if (history) {
        NSArray *previous=[history.rooms copy];
        [history.rooms removeAllObjects];
        BOOL handled=[history closeOwner:owner];

        if (!handled || history.currentOwner==owner) { [history.rooms addObjectsFromArray:previous]; return NO; }
        return YES;
    }
    UIViewController *member=DY778RouteDismissableMember(owner);
    if (!DY778RouteRetire(owner,member)) return NO;
    return DY778RouteDismissRetired(owner,member);
}
BOOL DY778LiveRoomRouteDismissCancelledEntry(UIViewController *owner,id aisle) {
    if (!NSThread.isMainThread || !owner || !DY778RouteOwnsController(owner,aisle) ||
        ![DY778LiveRoomValue(DY778RouteObject(aisle,@"roomContext"),@"forbidEnter") boolValue]) return NO;
    UIViewController *member=DY778RouteDismissableMember(owner);
    if (!member || !DY778RouteMemberSelectsOwner(member,owner) || owner.transitionCoordinator || owner.isBeingDismissed || owner.isMovingFromParentViewController) return NO;
    id current=DY778RouteObject(owner,@"roomAisle") ?:
        DY778RouteObject(DY778RouteObject(owner,@"roomGuarder"),@"roomAisle") ?:
        DY778RouteObject(DY778RouteObject(owner,@"context"),@"originRoomAisle");
    if (current!=aisle || !DY778RouteRetire(owner,member)) return NO;
    return DY778RouteDismissRetired(owner,member);
}

BOOL DY778LiveRoomRouteHandleClose(UIViewController *owner) {
    if (!NSThread.isMainThread) return NO;
    DY778RoomHistory *history=DY778RouteHistory(owner);
    if (!history) return NO;
    if ([history closeOwner:owner]) return YES;

    if (!DY778RouteStackMember(owner,history.navigation)) {
        DY778LiveRoomRouteOwnerDidDisappear(owner);
        return [DY778LiveRoomValue(DY778RouteObject(owner,@"exitProcess"),@"closed") boolValue];
    }
    return NO;
}
void DY778LiveRoomRouteOwnerWillDisappear(UIViewController *owner) {
    if (!NSThread.isMainThread) return;
    DY778RoomHistory *history=DY778RouteHistory(owner);
    if (!history || history.changing || history.pending || history.currentOwner!=owner) return;
    UIViewController *member=history.currentMember;
    if (owner.isMovingFromParentViewController || member.isMovingFromParentViewController)
        [history prepareReturnTransitionFromView:owner.viewIfLoaded];
}
void DY778LiveRoomRouteOwnerDidDisappear(UIViewController *owner) {
    if (!NSThread.isMainThread) return;
    DY778RoomHistory *history=DY778RouteHistory(owner);
    if (!history || history.changing || !history.currentOwner || history.currentOwner!=owner) return;
    if (![history.navigation.viewControllers containsObject:history.currentMember]) {
        [history showPreparedReturnTransition];
        history.retired=DY778RouteRetire(owner,history.currentMember);
        history.currentOwner=nil; history.currentMember=nil;
        if (history.navigation.topViewController==history && history.retired) [history returnPrevious];
    }
}

void DY778LiveRoomRouteOwnerDidAppear(UIViewController *owner) {
    if (!NSThread.isMainThread || !owner) return;
    id aisle=DY778RouteObject(owner,@"roomAisle");
    DY778RoomHistory *history=aisle ? objc_getAssociatedObject(aisle,&DY778RoomReturnKey) : nil;
    if (![history isKindOfClass:DY778RoomHistory.class] || history.changing) return;
    BOOL forbidden=[DY778LiveRoomValue(DY778RouteObject(aisle,@"roomContext"),@"forbidEnter") boolValue];
    if (!forbidden) {
        if (!history.pending && history.currentOwner==owner) [history finishTransitionAnimated:NO];
        [history.pending check]; return;
    }

    UINavigationController *nav=owner.navigationController;
    UIViewController *member=DY778RouteStackMember(owner,nav);
    if (!member || nav.topViewController!=member) return;
    history.changing=YES;
    NSArray *retired=DY778RouteRetire(owner,member);
    NSUInteger index=[nav.viewControllers indexOfObjectIdenticalTo:member];
    if (retired && index!=NSNotFound && index>0)
        [nav setViewControllers:[nav.viewControllers subarrayWithRange:NSMakeRange(0,index)] animated:NO];
    history.changing=NO;
}
