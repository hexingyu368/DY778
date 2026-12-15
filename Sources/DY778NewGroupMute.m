// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778NewGroupMute.h"
#import "DY778Core.h"
#import "DY778AccountScope.h"
#import <math.h>
#import <stdatomic.h>
#import <float.h>

static NSMutableDictionary *DGPending,*DGFailedEvents;
static NSMutableSet *DGHooks,*DGManualChoices;
static BOOL DGManualPending(NSString *key) { @synchronized (DGManualChoices) { return [DGManualChoices containsObject:key]; } }
static _Thread_local BOOL DGOwnedMute;
static BOOL DGSignature(Class cls,SEL selector,const char *result,NSArray *arguments) {
    Method method=cls ? class_getInstanceMethod(cls,selector) : NULL;
    if (!method || method_getNumberOfArguments(method)!=arguments.count+2) return NO;
    NSMethodSignature *s=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (!strcmp(result,"B") ? !strchr("BcC",s.methodReturnType[0]) : strcmp(s.methodReturnType,result)) return NO;
    for (NSUInteger i=0;i<arguments.count;i++) {
        const char *actual=[s getArgumentTypeAtIndex:i+2],*expected=[arguments[i] UTF8String];
        if (!strcmp(expected,"B") ? !strchr("BcC",actual[0]) : strcmp(actual,expected)) return NO;
    }
    return YES;
}
static NSString *DGID(id value) {
    NSString *s=[value isKindOfClass:NSString.class] ? value : [value isKindOfClass:NSNumber.class] ? [value stringValue] : nil;
    return s.length && s.length<=128 && ![s isEqual:@"0"] ? s : nil;
}
static BOOL DGRootMatches(id root,NSString *account,NSUInteger generation) {
    return root && account.length && DY778AccountScopeMatches(account,generation) &&
        [DGID(DY778Read(DY778Read(root,@"config"),@"uid")) isEqual:account] &&
        ![DY778Read(DY778Read(root,@"context"),@"isDestructing") boolValue];
}
static NSString *DGLedgerKey(NSString *account) { return [@"messages.newGroupMute.verifiedV2." stringByAppendingString:account]; }
static NSDictionary *DGRecord(NSString *account,NSString *identifier) {
    id saved=[DY778Preferences() objectForKey:DGLedgerKey(account)];
    id row=[saved isKindOfClass:NSDictionary.class] ? saved[identifier] : nil;
    return [row isKindOfClass:NSDictionary.class] ? row : nil;
}
static BOOL DGHandledEvent(NSString *account,NSString *identifier,double event) {
    return [DGRecord(account,identifier)[@"event"] doubleValue]>=event;
}
static void DGRememberEvent(NSString *account,NSString *identifier,double event) {
    id raw=[DY778Preferences() objectForKey:DGLedgerKey(account)];
    NSMutableDictionary *saved=[raw isKindOfClass:NSDictionary.class] && [raw count]<=5000 ? [raw mutableCopy] : [NSMutableDictionary new];
    if (saved.count>=5000 && !saved[identifier]) {
        NSString *oldest=nil; double earliest=DBL_MAX;
        for (NSString *key in saved) { id row=saved[key];double t=[row isKindOfClass:NSDictionary.class] ? [row[@"event"] doubleValue] : 0;if(t<earliest){oldest=key;earliest=t;} }
        if(oldest)[saved removeObjectForKey:oldest];
    }
    saved[identifier]=@{@"event":@(event)}; [DY778Preferences() setObject:saved forKey:DGLedgerKey(account)];
}
@interface DY778GroupMuteTask : NSObject
@property(nonatomic,weak) id root;
@property(nonatomic,strong) id service;
@property(nonatomic,copy) NSString *account,*identifier,*key;
@property(nonatomic) NSUInteger generation,attempt,sends,serial;
@property(nonatomic) double armedAt,event;
@property(nonatomic) BOOL awaitingRead;
@end
@implementation DY778GroupMuteTask @end
static BOOL DGTaskCurrent(DY778GroupMuteTask *task) {
    return DY778Bool(@"messages.autoMuteNewGroups") && task.armedAt==DY778Number(@"messages.newGroupMute.since") && DGPending[task.key]==task &&
        DGRootMatches(task.root,task.account,task.generation) && !DGManualPending(task.key) && !DGHandledEvent(task.account,task.identifier,task.event);
}
static void DGAttempt(DY778GroupMuteTask *task);
static void DGFinish(DY778GroupMuteTask *task,BOOL applied) {
    if (!task || DGPending[task.key]!=task) return;
    if (applied && DGTaskCurrent(task)) DGRememberEvent(task.account,task.identifier,task.event);
    if (!applied && task.sends && DY778AccountScopeMatches(task.account,task.generation)) {
        if (DGFailedEvents.count>=128) [DGFailedEvents removeAllObjects];
        DGFailedEvents[task.key]=@(task.event);
    }
    task.serial++; task.service=nil; [DGPending removeObjectForKey:task.key];
}
static void DGRetry(DY778GroupMuteTask *task) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{ DGAttempt(task); });
}
id DY778GroupMuteNativeService(void) {
    Class wrapper=NSClassFromString(@"IESIMGroupMuteUtilWrapper"); SEL shared=NSSelectorFromString(@"sharedInstance");
    id service=nil;
    if (DGSignature(object_getClass(wrapper),shared,"@",@[])) {
        id proxy=((id (*)(id,SEL))objc_msgSend)(wrapper,shared); service=DY778Read(proxy,@"target");
    }

    if (!service) service=[(NSClassFromString(@"_TtC14IESIMGroupImpl13GroupMuteUtil") ?: NSClassFromString(@"IESIMGroupImpl.GroupMuteUtil")) new];
    return DGSignature(object_getClass(service),NSSelectorFromString(@"updateMuteStatus:toConversation:completion:"),"v",@[@"B",@"@",@"@?"]) ? service : nil;
}
static void DGAttempt(DY778GroupMuteTask *task) {
    if (!DGTaskCurrent(task)) { DGFinish(task,NO); return; }
    if (++task.attempt>12) { DGFinish(task,NO); return; }
    id root=task.root; Class cls=NSClassFromString(@"TIMXOConversation");
    SEL work=NSSelectorFromString(@"p_requestWorkWrapperWithRootObject:workerBlock:");
    SEL lookup=NSSelectorFromString(@"instanceWithRootObject:identifier:");
    if (!DGSignature(object_getClass(cls),work,"v",@[@"@",@"@?"]) || !DGSignature(object_getClass(cls),lookup,"@",@[@"@",@"@"])) { DGFinish(task,NO); return; }
    void (^resolve)(void)=[^{
        if (!DGRootMatches(root,task.account,task.generation)) return;
        id conversation=nil;
        @try { conversation=((id (*)(id,SEL,id,id))objc_msgSend)(cls,lookup,root,task.identifier); } @catch (__unused NSException *e) { }
        BOOL ready=[DGID(DY778Read(conversation,@"identifier")) isEqual:task.identifier] &&
            [DY778Read(conversation,@"type") unsignedIntegerValue]==2 && [DY778Read(conversation,@"isCurrentUserAParticipant") boolValue] &&
            ![DY778Read(conversation,@"isInvalided") boolValue] && [DY778Read(conversation,@"isDouYinTargetInstance") boolValue];
        BOOL muted=[DY778Read(conversation,@"mute") boolValue];
        dispatch_async(dispatch_get_main_queue(),^{
            if (!DGTaskCurrent(task)) { DGFinish(task,NO); return; }
            if (!ready) { DGRetry(task); return; }
            if (muted && (!task.sends || task.awaitingRead)) { DGFinish(task,YES); return; }

            if (task.awaitingRead) { DGRetry(task); return; }
            if (task.sends>=3) { DGFinish(task,NO); return; }
            id service=DY778GroupMuteNativeService(); if (!service) { DGRetry(task); return; }
            task.service=service; task.sends++; NSUInteger serial=++task.serial;

            void (^completion)(id,NSError *)=[^(id response,NSError *error) {
                id status=DY778Read(response,@"statusCode");
                BOOL accepted=!error && [status isKindOfClass:NSNumber.class] && [status doubleValue]==0;
                dispatch_async(dispatch_get_main_queue(),^{
                    if (!DGTaskCurrent(task) || serial!=task.serial) return;
                    task.serial++; task.service=nil;
                    if (accepted) task.awaitingRead=YES;
                    DGRetry(task);
                });
            } copy];
            BOOL previous=DGOwnedMute; DGOwnedMute=YES;
            @try { ((void (*)(id,SEL,BOOL,id,id))objc_msgSend)(service,NSSelectorFromString(@"updateMuteStatus:toConversation:completion:"),YES,conversation,completion); }
            @catch (__unused NSException *e) { DGFinish(task,NO); }
            @finally { DGOwnedMute=previous; }
        });
    } copy];
    @try { ((void (*)(id,SEL,id,id))objc_msgSend)(cls,work,root,resolve); } @catch (__unused NSException *e) { DGFinish(task,NO); }
}
static void DGQueueEvent(id root,NSString *identifier,NSString *account,NSUInteger generation,double event) {
    double armedAt=DY778Number(@"messages.newGroupMute.since");
    dispatch_async(dispatch_get_main_queue(),^{

        if (armedAt!=DY778Number(@"messages.newGroupMute.since") || !identifier.length || !isfinite(event) || event<=0 ||
            !DY778Bool(@"messages.autoMuteNewGroups") || !DGRootMatches(root,account,generation) || DGHandledEvent(account,identifier,event)) return;
        NSString *key=[account stringByAppendingFormat:@"/%@",identifier];
        if (DGManualPending(key) || DGPending[key] || DGPending.count>=16 || [DGFailedEvents[key] doubleValue]>=event) return;
        DY778GroupMuteTask *task=[DY778GroupMuteTask new]; task.root=root;task.identifier=identifier;task.event=event;
        task.account=account;task.generation=generation;task.armedAt=armedAt;task.key=key;DGPending[key]=task;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/2),dispatch_get_main_queue(),^{ DGAttempt(task); });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,20*NSEC_PER_SEC),dispatch_get_main_queue(),^{ DGFinish(task,NO); });
    });
}
static void DGManualChoice(id conversation) {
    if (DGOwnedMute || !DY778Bool(@"messages.autoMuteNewGroups") || [DY778Read(conversation,@"type") unsignedIntegerValue]!=2) return;
    NSUInteger generation=0;NSString *account=DY778AccountScopeCaptureKnownID(&generation),*identifier=DGID(DY778Read(conversation,@"identifier"));
    id root=DY778Read(conversation,@"r");
    if (!identifier || !DGRootMatches(root,account,generation)) return;
    NSString *key=[account stringByAppendingFormat:@"/%@",identifier];
    @synchronized(DGManualChoices){[DGManualChoices addObject:key];}
    dispatch_block_t cancel=^{
        if (DY778AccountScopeMatches(account,generation)) {
            DY778GroupMuteTask *task=DGPending[key]; double event=MAX(NSDate.date.timeIntervalSince1970,task.event);
            DGRememberEvent(account,identifier,event);DGFinish(task,NO);
        }
        @synchronized(DGManualChoices){[DGManualChoices removeObject:key];}
    };
    if (NSThread.isMainThread) cancel(); else dispatch_async(dispatch_get_main_queue(),cancel);
}
static BOOL DGContainsAccount(id values,NSString *account) {
    if (![values isKindOfClass:NSArray.class] && ![values isKindOfClass:NSSet.class]) return NO;
    if ([values count]>2000) return NO;
    for (id value in values) if ([DGID(value) isEqual:account]) return YES;
    return NO;
}
static void DGObserveMembers(id context) {

    if (!DY778Bool(@"messages.autoMuteNewGroups")) return;
    NSUInteger generation=0; NSString *account=DY778AccountScopeCaptureKnownID(&generation);
    id root=DY778Read(context,@"r"),message=DY778Read(context,@"message");

    if (!DGRootMatches(root,account,generation) ||
        [DY778Read(message,@"conversationType") integerValue]!=2) return;
    double time=[DY778Read(message,@"createTime") doubleValue]; if (time>1e12) time/=1000;
    double since=DY778Number(@"messages.newGroupMute.since"),now=NSDate.date.timeIntervalSince1970;
    if (!isfinite(time) || since<=0 || time<since || time>now+300) return;
    NSString *content=DY778Read(message,@"content");
    if (![content isKindOfClass:NSString.class] || content.length>65536) return;
    id data=[NSJSONSerialization JSONObjectWithData:[content dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    if (![data isKindOfClass:NSDictionary.class] || !DGContainsAccount(data[@"added_participant"],account) || DGContainsAccount(data[@"removed_participant"],account)) return;
    NSString *identifier=DGID(data[@"conversation_id"]),*native=DGID(DY778Read(message,@"conversationId"));
    if (!identifier || ![identifier isEqual:native]) return;
    DGQueueEvent(root,identifier,account,generation,time);
}
struct DGBlockLayout { void *isa; int flags,reserved; void (*invoke)(void *,...); void *descriptor; };
static BOOL DGJoinBlock(id block) {
    if (!block) return YES;
    Class cls=object_getClass(block); BOOL concrete=NO;
    for (NSString *name in @[@"__NSGlobalBlock__",@"__NSStackBlock__",@"__NSMallocBlock__",@"_NSConcreteGlobalBlock",@"_NSConcreteStackBlock",@"_NSConcreteMallocBlock"])
        if (cls==NSClassFromString(name)) { concrete=YES; break; }
    if (!concrete) return NO;
    struct DGBlockLayout *layout=(__bridge void *)block;
    if (!(layout->flags&(1U<<30)) || !layout->descriptor) return NO;
    const uint8_t *p=(const uint8_t *)layout->descriptor+2*sizeof(uintptr_t);
    if (layout->flags&(1U<<25)) p+=2*sizeof(void *);
    const char *encoding=*(const char *const *)p;
    if (!encoding || strnlen(encoding,512)>=512) return NO;
    NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:encoding];
    return sig.methodReturnType[0]=='v' && sig.numberOfArguments==4 &&
        [sig getArgumentTypeAtIndex:1][0]=='@' && [sig getArgumentTypeAtIndex:2][0]=='@' && [sig getArgumentTypeAtIndex:3][0]=='@';
}
@interface DY778GroupJoinSnapshot : NSObject
@property(atomic) BOOL queued;
@property(atomic) NSInteger membership;
@end
@implementation DY778GroupJoinSnapshot @end
static DY778GroupJoinSnapshot *DGSnapshotJoin(id root,NSString *identifier) {
    DY778GroupJoinSnapshot *snapshot=[DY778GroupJoinSnapshot new];
    Class cls=NSClassFromString(@"TIMXOConversation");
    SEL work=NSSelectorFromString(@"p_requestWorkWrapperWithRootObject:workerBlock:");
    SEL lookup=NSSelectorFromString(@"instanceWithRootObject:identifier:");
    if (!DGSignature(object_getClass(cls),work,"v",@[@"@",@"@?"]) ||
        !DGSignature(object_getClass(cls),lookup,"@",@[@"@",@"@"])) return snapshot;
    void (^capture)(void)=[^{
        @try {
            id current=((id (*)(id,SEL,id,id))objc_msgSend)(cls,lookup,root,identifier);
            if (current && ![DGID(DY778Read(current,@"identifier")) isEqual:identifier]) return;
            snapshot.membership=[DY778Read(current,@"isCurrentUserAParticipant") boolValue] ? 2 : 1;
        } @catch (__unused NSException *e) { }
    } copy];

    @try { ((void (*)(id,SEL,id,id))objc_msgSend)(cls,work,root,capture); } @catch (__unused NSException *e) { }
    return snapshot;
}
static id DGWrapJoin(id root,NSString *identifier,NSUInteger type,id callback) {

    if (type!=2 || !DY778Bool(@"messages.autoMuteNewGroups") || !DGJoinBlock(callback)) return callback;
    NSUInteger generation=0; NSString *account=DY778AccountScopeCaptureKnownID(&generation);
    if (!DGID(identifier) || !DGRootMatches(root,account,generation)) return callback;

    void (^original)(id,id,id)=[(void (^)(id,id,id))callback copy];
    double armedAt=DY778Number(@"messages.newGroupMute.since");
    DY778GroupJoinSnapshot *snapshot=DGSnapshotJoin(root,identifier);
    double event=NSDate.date.timeIntervalSince1970;
    return [^(id failed,id response,id error) {
        if (original) original(failed,response,error);
        @try {
            id status=DY778Read(response,@"status");
            BOOL accepted=!error && !DY778Read(response,@"errorInBody") && [status isKindOfClass:NSNumber.class] && [status doubleValue]==0;
            if (accepted && snapshot.membership==1 && armedAt==DY778Number(@"messages.newGroupMute.since") && DGRootMatches(root,account,generation)) {
                @synchronized(snapshot) { if (snapshot.queued) return; snapshot.queued=YES; }
                DGQueueEvent(root,identifier,account,generation,event);
            }
        } @catch (__unused NSException *e) { }
    } copy];
}
static void DGHook(Class cls,NSString *name,const char *result,NSArray *args,id block,IMP *original) {
    if (!cls) { return; }
    NSString *key=[NSStringFromClass(cls) stringByAppendingFormat:@".%@",name];

    if ([DGHooks containsObject:key] || !DGSignature(cls,NSSelectorFromString(name),result,args)) return;
    IMP replacement=imp_implementationWithBlock(block);
    BOOL ok=DY778Hook(cls,NSSelectorFromString(name),replacement,original);
    if (ok) [DGHooks addObject:key]; else imp_removeBlock(replacement);
    DY778RecordHook([@"NewGroupMute." stringByAppendingString:key],ok);
}
static char DGMembershipKey;
static void DGObserveConversation(id conversation,BOOL before) {

    if (!DY778Bool(@"messages.autoMuteNewGroups")) return;
    NSUInteger generation=0; NSString *account=DY778AccountScopeCaptureKnownID(&generation);
    id root=DY778Read(conversation,@"r"); NSString *identifier=DGID(DY778Read(conversation,@"identifier"));
    id member=DY778Read(conversation,@"isCurrentUserAParticipant");
    NSUInteger type=[DY778Read(conversation,@"type") unsignedIntegerValue];
    if (!DGRootMatches(root,account,generation) || !identifier || ![member isKindOfClass:NSNumber.class] ||
        type!=2 || ![DY778Read(conversation,@"isDouYinTargetInstance") boolValue]) return;
    id created=DY778Read(conversation,@"createTime");
    double createdAt=[created isKindOfClass:NSDate.class] ? [created timeIntervalSince1970] : 0;
    double since=DY778Number(@"messages.newGroupMute.since"),now=NSDate.date.timeIntervalSince1970;
    NSDictionary *prior=objc_getAssociatedObject(conversation,&DGMembershipKey);
    BOOL transitioned=prior && [prior[@"account"] isEqual:account] && [prior[@"generation"] unsignedIntegerValue]==generation &&
        [prior[@"since"] doubleValue]==since && ![prior[@"member"] boolValue] && [member boolValue];
    objc_setAssociatedObject(conversation,&DGMembershipKey,@{@"account":account,@"generation":@(generation),@"member":member,@"since":@(since)},OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (before) return;

    BOOL fresh=[member boolValue] && isfinite(createdAt) && since>0 && createdAt>=since && createdAt>=now-300 && createdAt<=now+300;
    if (transitioned || fresh) DGQueueEvent(root,identifier,account,generation,transitioned ? now : createdAt);
}
static NSDictionary *DGFoldConfig(id encoded) {
    if (![encoded isKindOfClass:NSString.class] || ![encoded length] || [encoded length]>65536) return nil;
    id config=[NSJSONSerialization JSONObjectWithData:[encoded dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    return [config isKindOfClass:NSDictionary.class] ? config : nil;
}
static NSDictionary *DGWithFoldAlerts(NSDictionary *params,NSString *configKey,NSDictionary *config,BOOL preserveMembers) {
    NSMutableDictionary *updated=[config mutableCopy];
    updated[@"mentioned_by_user"]=@"1";
    updated[@"send_by_group_owner"]=@"1";
    if (preserveMembers) [updated removeObjectForKey:@"special_attention_on"];
    NSData *data=[NSJSONSerialization dataWithJSONObject:updated options:0 error:NULL];
    NSString *encoded=data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
    if (!encoded) return params;
    NSMutableDictionary *result=[params mutableCopy];
    result[configKey]=encoded;
    return [result copy];
}
static NSDictionary *DGFoldEntries(NSDictionary *entries,id conversation) {
    if (!DY778Bool(@"messages.foldKeepNotifications") || ![entries isKindOfClass:NSDictionary.class] ||
        ![entries[@"a:s_is_folded"] isEqual:@"1"] || ![conversation isKindOfClass:NSClassFromString(@"TIMXOConversation")]) return entries;

    NSDictionary *synced=DY778Read(conversation,@"syncedExt");
    if (![synced isKindOfClass:NSDictionary.class] || (synced[@"a:s_is_folded"] && ![synced[@"a:s_is_folded"] isEqual:@"0"])) return entries;
    NSUInteger generation=0;
    NSString *account=DY778AccountScopeCaptureKnownID(&generation);
    if (!DGRootMatches(DY778Read(conversation,@"r"),account,generation) || !DGID(DY778Read(conversation,@"identifier")) ||
        [DY778Read(conversation,@"type") unsignedIntegerValue]!=2 || ![DY778Read(conversation,@"isCurrentUserAParticipant") boolValue] ||
        [DY778Read(conversation,@"isInvalided") boolValue] || ![DY778Read(conversation,@"isDouYinTargetInstance") boolValue]) return entries;
    id service=DY778GroupMuteNativeService();
    SEL fold=NSSelectorFromString(@"isFoldWithConversation:");
    if (!DGSignature(object_getClass(service),fold,"B",@[@"@"]) || ((BOOL (*)(id,SEL,id))objc_msgSend)(service,fold,conversation)) return entries;
    NSString *key=@"a:push_part_disable_config";
    NSDictionary *config=DGFoldConfig(entries[key]);
    NSArray *flags=@[@"0",@"1"];
    if (![flags containsObject:config[@"mentioned_by_user"] ?: @""] || ![flags containsObject:config[@"send_by_group_owner"] ?: @""] ||
        ([config[@"mentioned_by_user"] isEqual:@"1"] && [config[@"send_by_group_owner"] isEqual:@"1"])) return entries;
    NSDictionary *updated=DGWithFoldAlerts(entries,key,config,NO);
    return DY778AccountScopeMatches(account,generation) ? updated : entries;
}
static void DGInstallKnown(void) {

    static IMP groupInit,groupParams;
    static char foldAccountKey;
    Class provider=NSClassFromString(@"_TtC30IESIMModelLayerNetworkProvider47CodeGenGroupMemberSettingsUpdateNetworkProvider") ?:
        NSClassFromString(@"IESIMModelLayerNetworkProvider.CodeGenGroupMemberSettingsUpdateNetworkProvider");

    typedef id (*DGProviderInit)(id __attribute__((ns_consumed)),SEL) __attribute__((ns_returns_retained));
    DGHook(provider,@"init","@",@[],^id(id __attribute__((ns_consumed)) owner) __attribute__((ns_returns_retained)) {
        NSUInteger generation=0;
        NSString *account=nil;
        if (DY778Bool(@"messages.foldKeepNotifications")) account=DY778AccountScopeCaptureKnownID(&generation);
        id result=((DGProviderInit)groupInit)(owner,@selector(init));
        if (result && account.length) objc_setAssociatedObject(result,&foldAccountKey,@(generation),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return result;
    },&groupInit);
    DGHook(provider,@"networkParams","@",@[],^(id owner) {
        id original=((id (*)(id,SEL))groupParams)(owner,NSSelectorFromString(@"networkParams"));
        if (!DY778Bool(@"messages.foldKeepNotifications") || ![original isKindOfClass:NSDictionary.class]) return original;
        @try {
            NSNumber *bound=objc_getAssociatedObject(owner,&foldAccountKey);
            if (!bound) return original;
            if (![original[@"group_feature_id"] isEqual:@51] || ![original[@"group_id"] isKindOfClass:NSNumber.class] ||
                [original[@"group_id"] longLongValue]<=0) return original;
            NSDictionary *config=DGFoldConfig(original[@"group_feature_value"]);
            if (![config[@"set_mute"] isEqual:@YES] ||
                ![config[@"is_folded"] isEqual:@"1"] || ![config[@"mentioned_by_user"] isEqual:@"0"] ||
                ![config[@"send_by_group_owner"] isEqual:@"0"] || ![config[@"special_attention_on"] isEqual:@[]]) return original;
            NSUInteger generation=0;
            NSString *account=DY778AccountScopeCaptureKnownID(&generation);
            if (bound.unsignedIntegerValue!=generation || !DY778AccountScopeMatches(account,generation)) return original;
            NSDictionary *params=DGWithFoldAlerts(original,@"group_feature_value",config,YES);
            return DY778AccountScopeMatches(account,generation) ? (id)params : original;
        } @catch (__unused NSException *e) { return original; }
    },&groupParams);
    static IMP foldSetting;
    NSString *foldName=@"setFoldSetting:conversation:completion:";
    DGHook(NSClassFromString(@"IESIMConversationDataManager"),foldName,"v",@[@"@",@"@",@"@?"],^(id owner,id entries,id conversation,id callback) {
        @try {
            entries=DGFoldEntries(entries,conversation);

        } @catch (__unused NSException *e) {}
        ((void (*)(id,SEL,id,id,id))foldSetting)(owner,NSSelectorFromString(foldName),entries,conversation,callback);
    },&foldSetting);
    static IMP join;
    NSString *name=@"enterConversationWithRootObject:conversationID:conversationType:shortID:inbox:options:completion:";
    DGHook(object_getClass(NSClassFromString(@"TIMXOConversation")),name,"v",@[@"@",@"@",@"Q",@"q",@"i",@"@",@"@?"],
        ^(id owner,id root,id identifier,NSUInteger type,long long shortID,int inbox,id options,id callback) {
            id wrapped=callback;
            @try { wrapped=DGWrapJoin(root,identifier,type,callback); } @catch (__unused NSException *e) { }
            ((void (*)(id,SEL,id,id,NSUInteger,long long,int,id,id))join)(owner,NSSelectorFromString(name),root,identifier,type,shortID,inbox,options,wrapped);
        },&join);
    static IMP managerJoin;
    NSString *managerName=@"enterConversation:conversationType:shortID:inbox:bizExtension:completion:";
    DGHook(NSClassFromString(@"TIMXConversationManagerV2"),managerName,"v",@[@"@",@"i",@"q",@"i",@"@",@"@?"],^(id owner,id identifier,int type,long long shortID,int inbox,id options,id callback) {
        id wrapped=callback;
        @try { wrapped=DGWrapJoin(DY778Read(owner,@"r"),identifier,(NSUInteger)type,callback); } @catch (__unused NSException *e) { }
        ((void (*)(id,SEL,id,int,long long,int,id,id))managerJoin)(owner,NSSelectorFromString(managerName),identifier,type,shortID,inbox,options,wrapped);
    },&managerJoin);
    for (NSString *method in @[@"applyAttributesFromModel:coreInfo:settings:participants:",@"applyAttributesFromModelV2:coreInfo:settings:participants:"]) {
        __block IMP original=NULL;
        DGHook(NSClassFromString(@"TIMXOConversation"),method,"v",@[@"@",@"@",@"@",@"@"],^(id owner,id model,id core,id settings,id participants) {
            @try { DGObserveConversation(owner,YES); } @catch (__unused NSException *e) { }
            ((void (*)(id,SEL,id,id,id,id))original)(owner,NSSelectorFromString(method),model,core,settings,participants);
            @try { DGObserveConversation(owner,NO); } @catch (__unused NSException *e) { }
        },&original);
    }
    Class util=NSClassFromString(@"_TtC14IESIMGroupImpl13GroupMuteUtil") ?: NSClassFromString(@"IESIMGroupImpl.GroupMuteUtil");
    for (NSString *method in @[@"setFold:forConversation:completion:",@"updateFoldStatus:toConversation:completion:"]) {
        __block IMP original=NULL;
        DGHook(util,method,"v",@[@"B",@"@",@"@?"],^(id owner,BOOL value,id conversation,id callback) {
            @try {  } @catch (__unused NSException *e) {}
            ((void (*)(id,SEL,BOOL,id,id))original)(owner,NSSelectorFromString(method),value,conversation,callback);
        },&original);
    }
    static IMP businessMute;
    DGHook(util,@"updateMuteStatus:toConversation:completion:","v",@[@"B",@"@",@"@?"],^(id owner,BOOL value,id conversation,id callback) {
        @try {} @catch(__unused NSException *e){}
        DGManualChoice(conversation);
        ((void (*)(id,SEL,BOOL,id,id))businessMute)(owner,NSSelectorFromString(@"updateMuteStatus:toConversation:completion:"),value,conversation,callback);
    },&businessMute);
    static IMP businessMasks;
    DGHook(util,@"setMuteMasks:forConversation:completion:","v",@[@"q",@"@",@"@?"],^(id owner,long long masks,id conversation,id callback) {
        @try {} @catch(__unused NSException *e){}
        DGManualChoice(conversation);
        ((void (*)(id,SEL,long long,id,id))businessMasks)(owner,NSSelectorFromString(@"setMuteMasks:forConversation:completion:"),masks,conversation,callback);
    },&businessMasks);
    static IMP members;
    DGHook(NSClassFromString(@"TIMXCommandMessageHandler"),@"handleParticipantsUpdatedWithContext:","v",@[@"@"],^(id owner,id context) {
        ((void (*)(id,SEL,id))members)(owner,NSSelectorFromString(@"handleParticipantsUpdatedWithContext:"),context);
        @try { DGObserveMembers(context); } @catch (__unused NSException *e) { }
    },&members);
    static IMP mute;
    DGHook(NSClassFromString(@"TIMXOConversation"),@"setMute:completion:","v",@[@"B",@"@?"],^(id owner,BOOL value,id callback) {
        @try {} @catch(__unused NSException *e){}
        DGManualChoice(owner);
        ((void (*)(id,SEL,BOOL,id))mute)(owner,NSSelectorFromString(@"setMute:completion:"),value,callback);
    },&mute);
}
void DY778InstallNewGroupMute(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DY778InstallNewGroupMute(); }); return; }
    static dispatch_once_t once;
    dispatch_once(&once,^{
        DGPending=[NSMutableDictionary new]; DGFailedEvents=[NSMutableDictionary new]; DGHooks=[NSMutableSet new]; DGManualChoices=[NSMutableSet new];
        if (!DY778Bool(@"messages.newGroupMute.schemaV2")) {
            [DY778Preferences() setDouble:1 forKey:@"messages.newGroupMute.schemaV2"];
            [DY778Preferences() setDouble:NSDate.date.timeIntervalSince1970 forKey:@"messages.newGroupMute.since"];
        }
        if (DY778Number(@"messages.newGroupMute.since")<=0) [DY778Preferences() setDouble:NSDate.date.timeIntervalSince1970 forKey:@"messages.newGroupMute.since"];
        [NSNotificationCenter.defaultCenter addObserverForName:DY778AccountScopeChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { [DGPending removeAllObjects]; [DGFailedEvents removeAllObjects]; }];
        [NSNotificationCenter.defaultCenter addObserverForName:DY778PreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            NSString *key=note.userInfo[@"key"];
            if ((!key.length || [key isEqual:@"messages.autoMuteNewGroups"]) && !DY778Bool(@"messages.autoMuteNewGroups")) [DGPending removeAllObjects];
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            if (!DY778Bool(@"messages.autoMuteNewGroups") && !DY778Bool(@"messages.foldKeepNotifications")) return;
            for (NSString *name in note.userInfo[NSLoadedClasses]) if ([@[@"TIMXOConversation",@"TIMXCommandMessageHandler",@"TIMXConversationManagerV2",@"IESIMConversationDataManager",@"_TtC14IESIMGroupImpl13GroupMuteUtil",@"IESIMGroupImpl.GroupMuteUtil",@"_TtC30IESIMModelLayerNetworkProvider47CodeGenGroupMemberSettingsUpdateNetworkProvider",@"IESIMModelLayerNetworkProvider.CodeGenGroupMemberSettingsUpdateNetworkProvider"] containsObject:name]) { DGInstallKnown(); break; }
        }];
    });
    DGInstallKnown();
}
