// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveIdentityPresentation.h"
#import "DY778AccountScope.h"
#import "DY778LiveIdentity.h"
#import "DY778LiveGuestPolicy.h"
#import "DY778LiveGuestTransport.h"
#import "DY778LiveRoomContext.h"
#import "DY778Core.h"
#import <objc/message.h>
#import <objc/runtime.h>
#include <string.h>

@interface DY778IdentityPresentationEpoch : NSObject
@property(nonatomic,copy) NSString *roomID, *accountID;
@property(nonatomic) NSUInteger accountGeneration;
@property(nonatomic,weak) id owner, service, roomDI;
@property(nonatomic,strong) id session;
@property(nonatomic) BOOL guest, bound, retired, needsRefresh;
@property(nonatomic) BOOL profileReloaded, fansRequested, vipRequested, ownerRequested, ownerLoaded;
@property(nonatomic,strong) id ownerAPI;
@property(nonatomic) NSUInteger refreshAttempts;
@property(nonatomic) NSTimeInterval refreshDeadline, nextRefreshAttempt;
@end
@implementation DY778IdentityPresentationEpoch @end

static NSMutableDictionary<NSString *,DY778IdentityPresentationEpoch *> *DY778PresentationRooms;
static char DY778PresentationOwnerKey, DY778PresentationCallbackKey, DY778PresentationPendingKey;
static NSMutableSet *DY778PresentationInstalled;
static NSObject *DY778PresentationLock(void) {
    static NSObject *lock; static dispatch_once_t once;
    dispatch_once(&once, ^{ lock=[NSObject new]; DY778PresentationRooms=[NSMutableDictionary new]; });
    return lock;
}
static const char *DY778PresentationType(const char *type) {
    while (*type && strchr("rnNoORV",*type)) type++;
    return type;
}
static BOOL DY778PresentationCan(id object, NSString *name, const char *result, NSArray<NSString *> *arguments) {
    if (!object) return NO;
    @try {
        SEL selector=NSSelectorFromString(name);
        if (![object respondsToSelector:selector]) return NO;
        NSMethodSignature *sig=[object methodSignatureForSelector:selector];
        if (!sig || strcmp(DY778PresentationType(sig.methodReturnType),result) || sig.numberOfArguments!=arguments.count+2) return NO;
        for (NSUInteger i=0;i<arguments.count;i++)
            if (strcmp(DY778PresentationType([sig getArgumentTypeAtIndex:i+2]),arguments[i].UTF8String)) return NO;
        return YES;
    } @catch (__unused NSException *error) { return NO; }
}
static id DY778PresentationGet(id object, NSString *name) {
    if (!DY778PresentationCan(object,name,"@",@[])) return nil;
    @try { return ((id (*)(id,SEL))objc_msgSend)(object,NSSelectorFromString(name)); }
    @catch (__unused NSException *error) { return nil; }
}
static id DY778PresentationBlockGet(id object, NSString *name) {
    if (!DY778PresentationCan(object,name,"@?",@[])) return nil;
    @try { return ((id (*)(id,SEL))objc_msgSend)(object,NSSelectorFromString(name)); }
    @catch (__unused NSException *error) { return nil; }
}
static id DY778PresentationService(id di, NSString *name) {
    Protocol *protocol=NSProtocolFromString(name);
    NSMutableArray *seen=[NSMutableArray new];
    @try {
        while (di && seen.count<8 && ![seen containsObject:di]) {
            [seen addObject:di];
            id factory=DY778PresentationGet(di,@"realDI");
            if (DY778PresentationCan(factory,@"singletonObjectWithProtocol:protocolName:","@",@[@"@",@"@"])) {
                id service=((id (*)(id,SEL,id,id))objc_msgSend)(factory,
                    NSSelectorFromString(@"singletonObjectWithProtocol:protocolName:"),protocol,name);
                if (service) return service;
            }
            if (protocol && DY778PresentationCan(di,@"cacheObjectWithProtocol:","@",@[@"@"])) {
                id service=((id (*)(id,SEL,id))objc_msgSend)(di,NSSelectorFromString(@"cacheObjectWithProtocol:"),protocol);
                if (service) return service;
            }
            di=DY778PresentationGet(di,@"parentDI");
        }
    } @catch (__unused NSException *error) { }
    return nil;
}
static BOOL DY778PresentationOwnerMatches(DY778IdentityPresentationEpoch *epoch) {
    if (!epoch.bound) return YES;
    id owner=epoch.owner, service=epoch.service, di=epoch.roomDI;
    return owner && service && di &&
        objc_getAssociatedObject(owner,&DY778PresentationOwnerKey)==epoch &&
        DY778PresentationGet(owner,@"roomModel")==service && DY778PresentationGet(owner,@"roomDI")==di &&
        DY778PresentationService(di,@"IESLiveRoomService")==service &&
        [DY778LiveContextRoomID(service) isEqual:epoch.roomID];
}
static BOOL DY778PresentationValid(DY778IdentityPresentationEpoch *epoch) {
    if (!epoch) return NO;
    @synchronized (DY778PresentationLock()) {
        if (epoch.retired || DY778PresentationRooms[epoch.roomID]!=epoch) return NO;
    }
    (void)DY778AccountScopeCurrentID();
    NSUInteger generation=0;
    NSString *account=DY778AccountScopeCaptureKnownID(&generation);
    return generation==epoch.accountGeneration && [account isEqual:epoch.accountID] &&
        DY778LiveIdentityHasRoom(epoch.roomID) &&
        DY778LiveIdentityGuestForRoom(epoch.roomID)==epoch.guest && DY778PresentationOwnerMatches(epoch);
}
static DY778IdentityPresentationEpoch *DY778PresentationRoomEpoch(NSString *roomID, BOOL create) {
    if (!roomID.length || !DY778LiveIdentityHasRoom(roomID)) return nil;
    @synchronized (DY778PresentationLock()) {
        DY778IdentityPresentationEpoch *epoch=DY778PresentationRooms[roomID];
        if (!epoch && create) {
            epoch=[DY778IdentityPresentationEpoch new]; epoch.roomID=roomID;
            NSUInteger generation=0;
            epoch.accountID=DY778AccountScopeCaptureKnownID(&generation); epoch.accountGeneration=generation;
            epoch.guest=DY778LiveIdentityGuestForRoom(roomID);
            DY778PresentationRooms[roomID]=epoch;

            if (DY778PresentationRooms.count>24)
                for (NSString *key in DY778PresentationRooms.allKeys)
                    if (![key isEqual:roomID] && (!DY778PresentationRooms[key].owner || DY778PresentationRooms[key].retired)) {
                        [DY778PresentationRooms removeObjectForKey:key];
                        if (DY778PresentationRooms.count<=24) break;
                    }
        }
        return epoch;
    }
}
static NSArray *DY778PresentationProfileContainers(DY778IdentityPresentationEpoch *epoch) {
    NSMutableArray *containers=[NSMutableArray new];
    id entrance=DY778PresentationService(epoch.roomDI,@"IESLivePrivilegeModulePrivilegeEntranceInterface");
    id container=DY778PresentationGet(DY778PresentationGet(entrance,@"profileInterface"),@"profileContainer");
    if (container) [containers addObject:container];

    id root=DY778PresentationGet(epoch.owner,@"viewIfLoaded");
    NSMutableArray *pending=root ? [NSMutableArray arrayWithObject:root] : [NSMutableArray new];
    for (NSUInteger i=0;i<pending.count && i<400;i++) {
        id view=pending[i]; NSString *name=NSStringFromClass([view class]);
        if ([name containsString:@"RoomProfileButtonContainer"] &&
            DY778PresentationGet(DY778PresentationGet(view,@"viewModel"),@"room")==epoch.service && ![containers containsObject:view]) [containers addObject:view];
        id children=DY778PresentationGet(view,@"subviews");
        if ([children isKindOfClass:NSArray.class] && pending.count+[children count]<=400) [pending addObjectsFromArray:children];
    }
    return containers;
}
static BOOL DY778PresentationReloadProfile(DY778IdentityPresentationEpoch *epoch) {
    if (!DY778PresentationValid(epoch) || !epoch.bound) return NO;
    BOOL reloaded=NO;
    @try {
        for (id container in DY778PresentationProfileContainers(epoch)) if (DY778PresentationCan(container,@"reloadContainer","v",@[])) {
            ((void (*)(id,SEL))objc_msgSend)(container,NSSelectorFromString(@"reloadContainer")); reloaded=YES;
            for (NSString *name in @[@"invalidateIntrinsicContentSize",@"setNeedsLayout"])
                if (DY778PresentationCan(container,name,"v",@[])) ((void (*)(id,SEL))objc_msgSend)(container,NSSelectorFromString(name));
        }
        id entrance=DY778PresentationService(epoch.roomDI,@"IESLivePrivilegeModulePrivilegeEntranceInterface");
        id profile=DY778PresentationGet(entrance,@"profileInterface");
        if (DY778PresentationCan(profile,@"reloadProfileViewIfNeeded","v",@[]))
            ((void (*)(id,SEL))objc_msgSend)(profile,NSSelectorFromString(@"reloadProfileViewIfNeeded"));
    } @catch (__unused NSException *error) { }
    return reloaded;
}
static void DY778PresentationRefreshPending(DY778IdentityPresentationEpoch *epoch);
static void DY778PresentationRequestOwner(DY778IdentityPresentationEpoch *epoch) {
    if (epoch.ownerRequested) return;

    if (epoch.guest) { epoch.ownerRequested=YES; return; }
    id owner=DY778PresentationGet(epoch.service,@"owner");
    NSString *uid=DY778PresentationGet(owner,@"idStr"),*secUID=DY778PresentationGet(owner,@"secUid");
    if (![uid isKindOfClass:NSString.class] || !uid.length) return;
    id api=[NSClassFromString(@"HTSLiveUserAPI") new];
    if (!DY778PresentationCan(api,@"fetchUserInfoWithParams:tintTags:finished:","v",@[@"@",@"@",@"@?"])) return;
    epoch.ownerRequested=YES; epoch.ownerAPI=api;
    NSDictionary *params=@{@"target_uid":uid,@"sec_target_uid":secUID ?: @"",@"anchor_id":uid,@"sec_anchor_id":secUID ?: @"",@"room_id":epoch.roomID,@"current_room_id":epoch.roomID,@"packed_level":@2,@"with_host_info":@1,@"source":@0,@"request_from":@"",@"target_display_role":@0};
    __weak DY778IdentityPresentationEpoch *weakEpoch=epoch;
    NSObject *deliveryLock=[NSObject new]; __block BOOL delivered=NO;
    void (^callback)(id,id)=^(id response,id error) {
        @synchronized (deliveryLock) { if (delivered) return; delivered=YES; }
        dispatch_block_t apply=^{
            DY778IdentityPresentationEpoch *current=weakEpoch;
            if (!DY778PresentationValid(current)) return;
            current.ownerAPI=nil;
            id user=DY778PresentationGet(response,@"user") ?: response;
            NSString *actual=DY778PresentationGet(user,@"idStr");
            id info=DY778PresentationGet(user,@"followInfo"),liveOwner=DY778PresentationGet(current.service,@"owner");
            BOOL present=YES;
            if (DY778PresentationCan(user,@"hasFollowInfo","B",@[])) present=((BOOL (*)(id,SEL))objc_msgSend)(user,NSSelectorFromString(@"hasFollowInfo"));
            if (error || ![actual isEqual:uid] || ![DY778PresentationGet(liveOwner,@"idStr") isEqual:uid] || !present ||
                !DY778PresentationCan(info,@"followStatus","q",@[]) || !DY778PresentationCan(liveOwner,@"setFollowInfo:","v",@[@"@"])) return;

            DY778LiveIdentityPerformForRoom(current.roomID,current.guest,^{
                ((void (*)(id,SEL,id))objc_msgSend)(liveOwner,NSSelectorFromString(@"setFollowInfo:"),info);
                current.ownerLoaded=YES;
                current.profileReloaded=DY778PresentationReloadProfile(current);
            });
        };
        if (NSThread.isMainThread) apply(); else dispatch_async(dispatch_get_main_queue(),apply);
    };
    @try { ((void (*)(id,SEL,id,id,id))objc_msgSend)(api,NSSelectorFromString(@"fetchUserInfoWithParams:tintTags:finished:"),params,@{},callback); }
    @catch (__unused NSException *error) { epoch.ownerAPI=nil; }
}
static void DY778PresentationRefreshPending(DY778IdentityPresentationEpoch *epoch) {
    if (!epoch.needsRefresh || !DY778PresentationValid(epoch) || !epoch.bound) return;
    if (epoch.profileReloaded && epoch.fansRequested && epoch.vipRequested && epoch.ownerRequested) return;
    NSTimeInterval now=NSDate.date.timeIntervalSince1970;
    if (now>epoch.refreshDeadline || epoch.refreshAttempts>=20 || now<epoch.nextRefreshAttempt) return;
    epoch.refreshAttempts++; epoch.nextRefreshAttempt=now+.5;
    DY778LiveIdentityPerformForRoom(epoch.roomID,epoch.guest,^{
        DY778PresentationRequestOwner(epoch);
        if (!epoch.profileReloaded) epoch.profileReloaded=DY778PresentationReloadProfile(epoch);
        id fans=DY778PresentationService(epoch.roomDI,@"IESLiveUserRightsModuleFansGroupInterface");
        if (!fans) fans=DY778PresentationService(epoch.roomDI,@"IESLiveMixFansGroupSwiftRouter");
        if (!epoch.fansRequested && DY778PresentationCan(fans,@"requestFansClubEntryInfoWithSource:","v",@[@"Q"])) {
            epoch.fansRequested=YES;
            @try { ((void (*)(id,SEL,unsigned long long))objc_msgSend)(fans,NSSelectorFromString(@"requestFansClubEntryInfoWithSource:"),1); }
            @catch (__unused NSException *error) {   }
        }
        id vip=DY778PresentationService(epoch.roomDI,@"IESLivePrivilegeModuleSubscribeVIPInterface");
        if (!epoch.vipRequested && DY778PresentationCan(vip,@"updateSubscribeVIPInfoWithType:completion:","v",@[@"q",@"@?"])) {
            epoch.vipRequested=YES;

            @try { ((void (*)(id,SEL,long long,id))objc_msgSend)(vip,NSSelectorFromString(@"updateSubscribeVIPInfoWithType:completion:"),1,nil); }
            @catch (__unused NSException *error) { }
        }
    });
}
void DY778LiveIdentityPresentationSuspend(id owner) {
    if (!owner) return;
    objc_setAssociatedObject(owner,&DY778PresentationPendingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DY778IdentityPresentationEpoch *epoch=objc_getAssociatedObject(owner,&DY778PresentationOwnerKey);
    if (!epoch) return;
    @synchronized (DY778PresentationLock()) { epoch.retired=YES; }
}
void DY778LiveIdentityPresentationBind(id owner, NSString *roomID, id session, BOOL guest) {
    if (!NSThread.isMainThread || !owner || !session || !roomID.length) return;
    id service=DY778PresentationGet(owner,@"roomModel"), di=DY778PresentationGet(owner,@"roomDI");
    if (!service || !di || ![DY778LiveContextRoomID(service) isEqual:roomID] ||
        DY778PresentationService(di,@"IESLiveRoomService")!=service) return;
    DY778IdentityPresentationEpoch *old=objc_getAssociatedObject(owner,&DY778PresentationOwnerKey);
    if (old && old.session==session && [old.roomID isEqual:roomID] && old.guest==guest &&
        old.service==service && old.roomDI==di) {

        DY778PresentationRefreshPending(old); return;
    }
    (void)DY778AccountScopeCurrentID();
    DY778IdentityPresentationEpoch *epoch=DY778PresentationRoomEpoch(roomID,YES);
    @synchronized (DY778PresentationLock()) {
        if (!epoch || epoch.bound || epoch.retired || epoch.guest!=guest) {
            if (epoch) epoch.retired=YES;
            [DY778PresentationRooms removeObjectForKey:roomID];
            epoch=DY778PresentationRoomEpoch(roomID,YES);
        }
        if (!epoch) return;
        if (old && old!=epoch) old.retired=YES;
        epoch.owner=owner; epoch.service=service; epoch.roomDI=di; epoch.session=session; epoch.bound=YES;
        objc_setAssociatedObject(owner,&DY778PresentationOwnerKey,epoch,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSDictionary *pending=objc_getAssociatedObject(owner,&DY778PresentationPendingKey);
    if (pending && pending[@"session"]==session && [pending[@"room"] isEqual:roomID] &&
        [pending[@"guest"] boolValue]==guest) {
        epoch.needsRefresh=YES; epoch.refreshDeadline=[pending[@"deadline"] doubleValue];
        objc_setAssociatedObject(owner,&DY778PresentationPendingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    DY778PresentationRefreshPending(epoch);
}
void DY778LiveIdentityPresentationRefresh(id owner, NSString *roomID, id session, BOOL guest) {
    if (!NSThread.isMainThread || !owner || !roomID.length || !session) return;

    DY778LiveIdentityPresentationSuspend(owner);
    objc_setAssociatedObject(owner,&DY778PresentationOwnerKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    objc_setAssociatedObject(owner,&DY778PresentationPendingKey,@{@"room":roomID,@"session":session,
        @"guest":@(guest),@"deadline":@(NSDate.date.timeIntervalSince1970+10)},OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DY778LiveIdentityPresentationBind(owner,roomID,session,guest);
}
struct DY778PresentationBlockLayout {
    void *isa; int flags, reserved; void (*invoke)(void *,...); void *descriptor;
};
static BOOL DY778PresentationCallbackSignature(id callback,const char *arguments) {
    Class blockClass=NSClassFromString(@"NSBlock");
    if (!blockClass || ![callback isKindOfClass:blockClass]) return NO;
    struct DY778PresentationBlockLayout *block=(__bridge void *)callback;
    if (!(block->flags & (1<<30)) || !block->descriptor) return NO;
    uint8_t *descriptor=(uint8_t *)block->descriptor+2*sizeof(unsigned long);
    if (block->flags & (1<<25)) descriptor+=2*sizeof(void *);
    const char *encoding=*(const char **)descriptor;
    if (!encoding) return NO;
    @try {
        NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:encoding];
        if (strcmp(sig.methodReturnType,"v") || sig.numberOfArguments!=strlen(arguments)+1) return NO;
        for (NSUInteger i=0;arguments[i];i++) {
            const char *type=DY778PresentationType([sig getArgumentTypeAtIndex:i+1]);
            if (arguments[i]=='@') {
                if (type[0]!='@' || (type[1] && type[1]!='"')) return NO;
            } else if (type[0]!=arguments[i] || type[1]) return NO;
        }
        return YES;
    } @catch (__unused NSException *error) { return NO; }
}
static BOOL DY778PresentationCallbackMatches(id callback) {
    return DY778PresentationCallbackSignature(callback,"@@");
}
static NSString *DY778PresentationFollowBlockReason(NSString *room) {

    if (![room isKindOfClass:NSString.class] || !room.length || !DY778LiveIdentityHasRoom(room)) return nil;
    if (DY778LiveIdentityGuestForRoom(room)) return @"游客身份不能关注或取消关注，请切换为账号身份";
    if (DY778LiveIdentityBlocksAutomationForRoom(room)) return @"身份切换中，请稍后再试";
    return nil;
}
static NSError *DY778PresentationFollowError(NSString *reason) {
    return [NSError errorWithDomain:@"DY778.LiveIdentity" code:1 userInfo:@{NSLocalizedDescriptionKey:reason}];
}
static BOOL DY778PresentationBlockFollowRequest(id request) {
    id path=DY778PresentationGet(request,@"path");
    if (![path isKindOfClass:NSString.class]) return NO;
    NSString *route=[[NSURLComponents componentsWithString:path] path];
    if ([route hasSuffix:@"/"]) route=[route substringToIndex:route.length-1];
    if (![@[@"/user/relation/update",@"/webcast/user/relation/update",@"/aweme/v1/commit/follow/user"] containsObject:route]) return NO;
    id parameters=DY778PresentationGet(request,@"parameters");
    NSString *room=DY778GuestRequestRoomID(nil,parameters);
    if (!room.length && [parameters isKindOfClass:NSDictionary.class]) {
        id current=parameters[@"current_room_id"];
        if ([current isKindOfClass:NSString.class]) room=current;
        else if ([current isKindOfClass:NSNumber.class]) room=[current stringValue];
    }
    NSString *reason=DY778PresentationFollowBlockReason(room);
    if (!reason) return NO;
    DY778Toast(reason);
    id callback=DY778PresentationBlockGet(request,@"callback");
    if (DY778PresentationCallbackMatches(callback)) ((void (^)(id,id))callback)(nil,DY778PresentationFollowError(reason));
    return YES;
}
static void DY778PresentationGuardRequest(id request) {
    id path=DY778PresentationGet(request,@"path");
    if (![path isKindOfClass:NSString.class] || !DY778GuestRelationEndpoint([path UTF8String])) return;
    NSString *room=DY778GuestRequestRoomID(nil,DY778PresentationGet(request,@"parameters"));
    (void)DY778AccountScopeCurrentID();
    DY778IdentityPresentationEpoch *epoch=DY778PresentationRoomEpoch(room,YES);
    if (!epoch) return;
    id callback=DY778PresentationBlockGet(request,@"callback");
    if (callback==objc_getAssociatedObject(request,&DY778PresentationCallbackKey) ||
        !DY778PresentationCallbackMatches(callback) || DY778PresentationBlockGet(request,@"responseCallback") ||
        !DY778PresentationCan(request,@"setCallback:","v",@[@"@?"])) return;
    void (^native)(id,id)=[callback copy];
    __block BOOL delivered=NO;
    NSObject *deliveryLock=[NSObject new];
    void (^guarded)(id,id)=[^(id response,id error) {
        @synchronized (deliveryLock) { if (delivered) return; delivered=YES; }
        dispatch_block_t apply=^{
            if (!DY778PresentationValid(epoch)) return;

            DY778LiveIdentityPerformForRoom(epoch.roomID,epoch.guest,^{
                native(response,error);
                if (!error) (void)DY778PresentationReloadProfile(epoch);
            });
        };
        if (NSThread.isMainThread) apply(); else dispatch_async(dispatch_get_main_queue(),apply);
    } copy];
    ((void (*)(id,SEL,id))objc_msgSend)(request,NSSelectorFromString(@"setCallback:"),guarded);
    objc_setAssociatedObject(request,&DY778PresentationCallbackKey,guarded,OBJC_ASSOCIATION_COPY_NONATOMIC);
}
static BOOL DY778PresentationGuestFollowStatus(id viewModel, long long *status) {
    id service=DY778PresentationGet(viewModel,@"room");
    NSString *room=DY778LiveContextRoomID(service);
    DY778IdentityPresentationEpoch *epoch=DY778PresentationRoomEpoch(room,NO);
    if (!epoch.bound || (!epoch.guest && !epoch.ownerLoaded) || epoch.service!=service || !DY778PresentationValid(epoch)) return NO;
    if (epoch.guest) { *status=0; return YES; }
    id info=DY778PresentationGet(DY778PresentationGet(service,@"owner"),@"followInfo");
    if (!DY778PresentationCan(info,@"followStatus","q",@[])) return NO;
    *status=((long long (*)(id,SEL))objc_msgSend)(info,NSSelectorFromString(@"followStatus"));
    return YES;
}
void DY778InstallLiveIdentityPresentationHooks(void) {
    if (!DY778PresentationInstalled) DY778PresentationInstalled=[NSMutableSet new];
    Class cls=NSClassFromString(@"HTSLiveApi");
    for (NSString *name in @[@"get:",@"post:"]) {
        if ([DY778PresentationInstalled containsObject:name]) continue;
        SEL sel=NSSelectorFromString(name); Method method=class_getInstanceMethod(cls,sel);
        if (!method) continue;
        NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
        if (sig.numberOfArguments!=3 || strcmp(sig.methodReturnType,"@") || strcmp([sig getArgumentTypeAtIndex:2],"@")) continue;
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^id(id api,id request) {
            if ([name isEqual:@"post:"] && DY778PresentationBlockFollowRequest(request)) return nil;
            DY778PresentationGuardRequest(request);
            return ((id (*)(id,SEL,id))original)(api,sel,request);
        });
        BOOL installed=DY778Hook(cls,sel,replacement,&original);
        if (installed) [DY778PresentationInstalled addObject:name]; else imp_removeBlock(replacement);
        DY778RecordHook([@"LiveIdentity.Relations." stringByAppendingString:name],installed);
    }
    NSString *followKey=@"IESLiveRoomProfileOperationViewModel.currentFollowStatus";
    cls=NSClassFromString(@"IESLiveRoomProfileOperationViewModel");
    SEL selector=NSSelectorFromString(@"currentFollowStatus");
    Method method=class_getInstanceMethod(cls,selector);
    if (![DY778PresentationInstalled containsObject:followKey] && method) {
        NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
        if (sig.numberOfArguments==2 && !strcmp(sig.methodReturnType,"q")) {
            __block IMP original=NULL;
            IMP replacement=imp_implementationWithBlock(^long long(id model) {
                long long status=0;

                if (DY778PresentationGuestFollowStatus(model,&status)) return status;
                return ((long long (*)(id,SEL))original)(model,selector);
            });
            BOOL installed=DY778Hook(cls,selector,replacement,&original);
            if (installed) [DY778PresentationInstalled addObject:followKey]; else imp_removeBlock(replacement);
            DY778RecordHook([@"LiveIdentity.Relations." stringByAppendingString:followKey],installed);
        }
    }

    NSString *clickKey=@"IESLiveRoomProfileOperationViewModel.didClickFollowButtonWithBeforeAction:complete:";
    cls=NSClassFromString(@"IESLiveRoomProfileOperationViewModel");
    SEL click=NSSelectorFromString(@"didClickFollowButtonWithBeforeAction:complete:");
    method=class_getInstanceMethod(cls,click);
    if (![DY778PresentationInstalled containsObject:clickKey] && method) {
        NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
        if (sig.numberOfArguments==4 && !strcmp(sig.methodReturnType,"v") &&
            !strcmp([sig getArgumentTypeAtIndex:2],"@?") && !strcmp([sig getArgumentTypeAtIndex:3],"@?")) {
            __block IMP original=NULL;
            IMP replacement=imp_implementationWithBlock(^(id model,id before,id complete) {
                NSString *reason=DY778PresentationFollowBlockReason(DY778LiveContextRoomID(DY778PresentationGet(model,@"room")));
                if (reason) { DY778Toast(reason); return; }
                ((void (*)(id,SEL,id,id))original)(model,click,before,complete);
            });
            BOOL installed=DY778Hook(cls,click,replacement,&original);
            if (installed) [DY778PresentationInstalled addObject:clickKey]; else imp_removeBlock(replacement);
            DY778RecordHook([@"LiveIdentity.Relations." stringByAppendingString:clickKey],installed);
        }
    }

    NSString *writeKey=@"HTSLiveUserAPI.changeFollowStatusToUser";
    cls=NSClassFromString(@"HTSLiveUserAPI");
    SEL write=NSSelectorFromString(@"changeFollowStatusToUser:secToUser:roomID:isFollow:secAnchorID:anchorID:extraParams:completion:");
    method=class_getInstanceMethod(cls,write);
    if (![DY778PresentationInstalled containsObject:writeKey] && method) {
        NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
        BOOL compatible=sig.numberOfArguments==10 && !strcmp(sig.methodReturnType,"v");
        for (NSUInteger i=2;compatible && i<10;i++) {
            const char *type=[sig getArgumentTypeAtIndex:i];
            compatible=i==5 ? (!strcmp(type,"B") || !strcmp(type,"c")) : !strcmp(type,i==9 ? "@?" : "@");
        }
        if (compatible) {
            __block IMP original=NULL;
            IMP replacement=imp_implementationWithBlock(^(id api,id user,id secUser,id room,BOOL follow,id secAnchor,id anchor,id extra,id callback) {
                NSString *reason=DY778PresentationFollowBlockReason(room);
                if (reason) {
                    DY778Toast(reason);
                    if (DY778PresentationCallbackSignature(callback,"q@@"))
                        ((void (^)(long long,NSError *,NSString *))callback)(-1,DY778PresentationFollowError(reason),nil);
                    return;
                }
                ((void (*)(id,SEL,id,id,id,BOOL,id,id,id,id))original)(api,write,user,secUser,room,follow,secAnchor,anchor,extra,callback);
            });
            BOOL installed=DY778Hook(cls,write,replacement,&original);
            if (installed) [DY778PresentationInstalled addObject:writeKey]; else imp_removeBlock(replacement);
            DY778RecordHook([@"LiveIdentity.Relations." stringByAppendingString:writeKey],installed);
        }
    }

}
