// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778CommentCharacter.h"
#import "DY778CommentVisibility.h"
#import "DY778CommentVisibilityView.h"
#import "DY778Core.h"
#import "DY778AccountScope.h"
#import <objc/runtime.h>
#import <objc/message.h>
#include <math.h>
#include <limits.h>
#include <string.h>

static NSUInteger DY778VisibilityEpoch=1;
static NSMutableDictionary *DY778VisibilityPending;
static NSMutableOrderedSet *DY778VisibilitySeen;
static BOOL DY778VisibilityHooked,DY778VisibilityParameterHooked,DY778VisibilityRequestHooked;
static char DY778VisibilityParameterScopeKey,DY778VisibilitySubmissionKey;
NSNotificationName const DY778CommentVisibilityStatusChangedNotification=@"DY778.CommentVisibilityStatusChanged";
static NSString *DY778VisibilityLastStatus;
static NSDictionary *DY778VisibilityLastStatusScope;
static NSObject *DY778VisibilityLock(void) {
    static NSObject *lock;static dispatch_once_t once;
    dispatch_once(&once,^{ lock=[NSObject new]; });return lock;
}
static NSUInteger DY778VisibilityCurrentEpoch(void) {
    @synchronized(DY778VisibilityLock()) { return DY778VisibilityEpoch; }
}
static void DY778VisibilitySetScopedStatus(NSString *status,NSDictionary *scope) {
    @synchronized(DY778VisibilityLock()) {
        if ([DY778VisibilityLastStatus isEqual:status] &&
            (DY778VisibilityLastStatusScope==scope || [DY778VisibilityLastStatusScope isEqual:scope])) return;
        DY778VisibilityLastStatus=[status copy];
        DY778VisibilityLastStatusScope=[scope copy];
    }
    dispatch_async(dispatch_get_main_queue(),^{
        [NSNotificationCenter.defaultCenter postNotificationName:DY778CommentVisibilityStatusChangedNotification object:nil];
    });
}
static void DY778VisibilitySetStatus(NSString *status) { DY778VisibilitySetScopedStatus(status,nil); }
static BOOL DY778VisibilityStatusScopeCurrent(NSDictionary *scope) {
    return !scope || DY778AccountScopeMatches(scope[@"account"],[scope[@"generation"] unsignedIntegerValue]);
}
NSString *DY778CommentVisibilityStatus(void) {
    if (!DY778Bool(@"comments.visibilityEnabled")) return @"未开启";
    NSString *status;NSDictionary *scope;
    @synchronized(DY778VisibilityLock()) {
        status=DY778VisibilityLastStatus;scope=DY778VisibilityLastStatusScope;
    }
    if (!DY778VisibilityStatusScopeCurrent(scope)) return @"账号状态已变化，等待下一条评论发送成功";
    return status ?: @"正在接入评论发送，请稍候";
}
static NSString *DY778VisibilityID(id value) {
    if (![value isKindOfClass:NSString.class]) return nil;
    if (![(NSString *)value length] || [value length]>80 || [value isEqual:@"0"] ||
        [value rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet]].location!=NSNotFound) return nil;
    return [value copy];
}
static BOOL DY778VisibilityInteger(id value,long long *out) {
    if (![value isKindOfClass:NSNumber.class]) return NO;
    double number=[value doubleValue];
    if (!isfinite(number) || number<0 || number>=0x1p63 || floor(number)!=number) return NO;
    *out=[value longLongValue];return YES;
}
static BOOL DY778VisibilityActive(void) {
    return DY778Bool(@"comments.visibilityEnabled") && UIApplication.sharedApplication.applicationState==UIApplicationStateActive;
}
static BOOL DY778VisibilityScope(NSDictionary *scope) {
    return DY778VisibilityActive() && [scope[@"epoch"] unsignedIntegerValue]==DY778VisibilityCurrentEpoch() &&
        DY778AccountScopeMatches(scope[@"account"],[scope[@"generation"] unsignedIntegerValue]);
}
static NSDictionary *DY778VisibilityCaptureScope(void) {
    if (!DY778Bool(@"comments.visibilityEnabled")) return nil;
    (void)DY778AccountScopeCurrentID();NSUInteger generation=0;
    NSString *account=DY778AccountScopeCaptureKnownID(&generation);
    if (!account.length) return nil;
    return @{@"account":account,@"generation":@(generation),@"epoch":@(DY778VisibilityCurrentEpoch()),@"ticket":NSUUID.UUID.UUIDString};
}
static void DY778VisibilityPresentResult(NSDictionary *scope,NSString *status,NSString *excerpt,BOOL haptic) {
    NSString *message=excerpt.length ? [NSString stringWithFormat:@"「%@」%@",excerpt,status] : status;
    NSUInteger epoch=DY778VisibilityCurrentEpoch();
    dispatch_async(dispatch_get_main_queue(),^{
        BOOL (^current)(void)=^BOOL {
            return scope ? DY778VisibilityScope(scope) : DY778VisibilityActive() && epoch==DY778VisibilityCurrentEpoch();
        };
        if (!current()) return;
        DY778VisibilitySetScopedStatus(message,scope ? @{@"account":scope[@"account"],@"generation":scope[@"generation"]} : nil);
        DY778ShowCommentVisibilityToast(message,DY778ActiveWindow(),current,^{
            if (!haptic || !current()) return;
            UIImpactFeedbackGenerator *feedback=[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
            [feedback prepare];[feedback impactOccurred];
        });
    });
}
static void DY778VisibilityPresent(NSDictionary *scope,NSString *message,BOOL haptic) {
    DY778VisibilityPresentResult(scope,message,nil,haptic);
}
static const char *DY778VisibilityType(const char *type) {
    while (*type && strchr("rnNoORV",*type)) type++;return type;
}
static BOOL DY778VisibilityObjectType(const char *type) {
    type=DY778VisibilityType(type);return type[0]=='@' && (!type[1] || type[1]=='"');
}
struct DY778VisibilityBlockLayout { void *isa;int flags,reserved;void (*invoke)(void *,...);void *descriptor; };
static NSUInteger DY778VisibilityCallbackKind(id callback) {
    Class blockClass=NSClassFromString(@"NSBlock");
    if (!blockClass || ![callback isKindOfClass:blockClass]) return 0;
    struct DY778VisibilityBlockLayout *block=(__bridge void *)callback;
    if (!block->invoke || !(block->flags&(1<<30)) || !block->descriptor) return 0;
    uint8_t *descriptor=(uint8_t *)block->descriptor+2*sizeof(unsigned long);
    if (block->flags&(1<<25)) descriptor+=2*sizeof(void *);
    const char *encoding=*(const char **)descriptor;if (!encoding) return 0;
    @try {
        NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:encoding];
        if (strcmp(DY778VisibilityType(sig.methodReturnType),"v") || sig.numberOfArguments!=4 ||
            !DY778VisibilityObjectType([sig getArgumentTypeAtIndex:2]) ||
            !DY778VisibilityObjectType([sig getArgumentTypeAtIndex:3])) return 0;
        const char *first=DY778VisibilityType([sig getArgumentTypeAtIndex:1]);
        if (DY778VisibilityObjectType(first)) return 1;
        if (!strcmp(first,"B")) return 2;
        if (!strcmp(first,"c")) return 3;
    } @catch (__unused NSException *exception) {}
    return 0;
}
static BOOL DY778VisibilityMethod(Class cls,SEL selector) {
    Method method=class_getClassMethod(cls,selector);if (!method) return NO;
    @try {
        NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
        return !strcmp(DY778VisibilityType(sig.methodReturnType),"v") && sig.numberOfArguments==4 &&
            DY778VisibilityObjectType([sig getArgumentTypeAtIndex:2]) && !strcmp([sig getArgumentTypeAtIndex:3],"@?");
    } @catch (__unused NSException *exception) { return NO; }
}
static NSDictionary *DY778VisibilitySnapshot(id model) {
    if (!DY778Bool(@"comments.visibilityEnabled")) return nil;
    NSDictionary *scope=objc_getAssociatedObject(model,&DY778VisibilityParameterScopeKey) ?: DY778VisibilityCaptureScope();
    if (scope && !DY778VisibilityScope(scope)) return nil;
    NSString *aweme=DY778VisibilityID(DY778Read(model,@"awemeID"));
    if (!aweme) { DY778VisibilityPresent(scope,@"评论检测未启动：未取得作品编号",NO);return nil; }

    for (NSString *key in @[@"generalItemID",@"serviceID"]) {
        id value=DY778Read(model,key);
        if (value && value!=NSNull.null && ![value isEqual:@""] && ![value isEqual:@"0"]) {
            DY778VisibilityPresent(scope,@"评论检测未启动：暂不支持此类评论区",NO);return nil;
        }
    }
    id root=DY778Read(model,@"replyCommentID");
    NSString *reply=DY778VisibilityID(root);
    if ((root && ![root isEqual:@""] && ![root isEqual:@"0"] && !reply) ||
        (!reply && DY778VisibilityID(DY778Read(model,@"replySubCommentID")))) {
        DY778VisibilityPresent(scope,@"评论检测未启动：未取得所属回复列表",NO);return nil;
    }
    if (!scope) { DY778VisibilityPresent(nil,@"评论检测未启动：账号未登录或正在切换",NO);return nil; }
    NSMutableDictionary *snapshot=[scope mutableCopy];snapshot[@"aweme"]=aweme;snapshot[@"reply"]=reply ?: @"";
    for (NSArray *pair in @[@[@"referString",@"refer"],@[@"itemToken",@"auth"]]) {
        id value=DY778Read(model,pair[0]);if ([value isKindOfClass:NSString.class] && [value length]<=4096) snapshot[pair[1]]=[value copy];
    }
    id text=DY778Read(DY778Read(model,@"contentModel"),@"content");
    if ([text isKindOfClass:NSString.class]) snapshot[@"text"]=[text copy];
    return snapshot;
}
static id DY778VisibilityPublishedComment(id value) {
    Class modelClass=NSClassFromString(@"AWECommentModel");
    if (modelClass && [value isKindOfClass:modelClass]) return value;
    Class responseClass=NSClassFromString(@"AWEPostCommentResponse");
    if (!responseClass || ![value isKindOfClass:responseClass]) return nil;
    long long status=0;if (!DY778VisibilityInteger(DY778Read(value,@"statusCode"),&status) || status) return nil;
    id comment=DY778Read(value,@"comment");return modelClass && [comment isKindOfClass:modelClass] ? comment : nil;
}
static NSDictionary *DY778VisibilityReceipt(NSDictionary *snapshot,id first,id second,id error,BOOL explicitSuccess) {
    if (!snapshot || error || [first isKindOfClass:NSError.class] || [second isKindOfClass:NSError.class]) return nil;
    @try {

        Class responseClass=NSClassFromString(@"AWEPostCommentResponse");
        for (id value in @[first ?: NSNull.null,second ?: NSNull.null]) if (responseClass && [value isKindOfClass:responseClass]) {
            long long status=0;if (!DY778VisibilityInteger(DY778Read(value,@"statusCode"),&status) || status) return nil;
            explicitSuccess=YES;
        }
        id comment=DY778VisibilityPublishedComment(first) ?: DY778VisibilityPublishedComment(second);
        NSString *cid=DY778VisibilityID(DY778Read(comment,@"commentID"));if (!cid && !explicitSuccess) return nil;
        NSString *aweme=DY778VisibilityID(DY778Read(comment,@"awemeID"));
        if (aweme && ![aweme isEqual:snapshot[@"aweme"]]) return nil;
        NSString *author=DY778VisibilityID(DY778Read(DY778Read(comment,@"author") ?: DY778Read(comment,@"commentAuthor"),@"userID"));
        if (author && ![author isEqual:snapshot[@"account"]]) return nil;
        NSMutableDictionary *receipt=[snapshot mutableCopy];receipt[@"cid"]=cid ?: @"";
        id text=DY778Read(comment,@"content");if ([text isKindOfClass:NSString.class] && [text length]) receipt[@"text"]=[text copy];
        return receipt;
    } @catch (__unused NSException *exception) { return nil; }
}

@interface DY778CommentVisibilityJob : NSObject
@property(nonatomic,copy) NSDictionary *receipt;
@property(nonatomic,copy) NSString *key;
@property(nonatomic) NSUInteger requestSerial;
@property(nonatomic,copy) NSString *incompleteReason;
@end
@implementation DY778CommentVisibilityJob @end
static BOOL DY778VisibilityCurrent(DY778CommentVisibilityJob *job) {
    return DY778VisibilityPending[job.key]==job && DY778VisibilityScope(job.receipt);
}
static NSString *DY778VisibilityExcerpt(NSString *text) {
    if (![text isKindOfClass:NSString.class] || !text.length) return @"附件评论";
    static const NSUInteger limit=5;
    NSMutableString *preview=[NSMutableString new];
    NSCharacterSet *spaces=NSCharacterSet.whitespaceAndNewlineCharacterSet;
    NSUInteger shown=0; BOOL gap=NO;
    for (NSUInteger i=0;i<text.length;) {
        if ([spaces characterIsMember:[text characterAtIndex:i]]) { gap=shown>0; i++; continue; }
        if (shown+(gap ? 1 : 0)>=limit) return [preview stringByAppendingString:@"…"];
        if (gap) { [preview appendString:@" "]; shown++; gap=NO; }
        NSRange character=DY778CommentCharacterRange(text,i);
        [preview appendString:[text substringWithRange:character]]; shown++; i=NSMaxRange(character);
    }
    return shown ? preview : @"附件评论";
}
static void DY778VisibilityFinish(DY778CommentVisibilityJob *job,NSString *outcome) {
    if (DY778VisibilityPending[job.key]!=job) return;
    BOOL current=DY778VisibilityCurrent(job);
    [DY778VisibilityPending removeObjectForKey:job.key];job.requestSerial++;
    if (!current || !outcome.length) return;
    DY778VisibilityPresentResult(job.receipt,outcome,DY778VisibilityExcerpt(job.receipt[@"text"]),YES);
}
static void DY778VisibilityMarkIncomplete(DY778CommentVisibilityJob *job,NSString *reason) {
    if (!job.incompleteReason.length) job.incompleteReason=reason;
}
static void DY778VisibilityResponse(DY778CommentVisibilityJob *job,id response,id error) {
    if (!DY778VisibilityCurrent(job)) { DY778VisibilityFinish(job,nil);return; }
    Class responseClass=NSClassFromString(@"AWECommentResponseModel");
    long long status=0;
    if (error || !responseClass || ![response isKindOfClass:responseClass] ||
        !DY778VisibilityInteger(DY778Read(response,@"statusCode"),&status) || status) {
        DY778VisibilityFinish(job,@"暂无法判断（读取失败）");return;
    }
    id comments=DY778Read(response,@"commentArray"),more=DY778Read(response,@"hasMore");
    if (![comments isKindOfClass:NSArray.class] || [(NSArray *)comments count]>500 || ![more isKindOfClass:NSNumber.class]) {
        DY778VisibilityFinish(job,@"暂无法判断（列表数据不完整）");return;
    }
    Class commentClass=NSClassFromString(@"AWECommentModel");
    for (id comment in comments) {
        NSString *cid=commentClass && [comment isKindOfClass:commentClass] ? DY778VisibilityID(DY778Read(comment,@"commentID")) : nil;
        if (!cid) { DY778VisibilityMarkIncomplete(job,@"列表包含无法识别的评论");continue; }
        NSString *aweme=DY778VisibilityID(DY778Read(comment,@"awemeID"));
        if (aweme && ![aweme isEqual:job.receipt[@"aweme"]]) { DY778VisibilityMarkIncomplete(job,@"列表包含其他作品的评论");continue; }
        if ([cid isEqual:job.receipt[@"cid"]]) {
            id authorModel=DY778Read(comment,@"author") ?: DY778Read(comment,@"commentAuthor");
            id authorValue=DY778Read(authorModel,@"userID");
            NSString *author=DY778VisibilityID(authorValue);
            if (authorValue && !author) { DY778VisibilityFinish(job,@"暂无法判断（评论作者信息异常）");return; }
            if (author && ![author isEqual:job.receipt[@"account"]]) {
                DY778VisibilityFinish(job,@"暂无法判断（评论编号匹配，但作者不一致）");return;
            }

            if ([DY778Read(comment,@"commentContentHidden") boolValue]) {
                DY778VisibilityFinish(job,@"本次列表可见（正文被隐藏）");return;
            }
            NSString *publishedText=job.receipt[@"text"];id returnedText=DY778Read(comment,@"content");
            BOOL changed=[publishedText isKindOfClass:NSString.class] && publishedText.length &&
                [returnedText isKindOfClass:NSString.class] && ![publishedText isEqual:returnedText];
            NSString *status=changed ? @"\u672c\u6b21\u5217\u8868\u53ef\u89c1\uff08\u6b63\u6587\u4e0e\u53d1\u5e03\u56de\u6267\u4e0d\u540c\uff09" : @"\u672c\u6b21\u5217\u8868\u53ef\u89c1";
            DY778VisibilityFinish(job,status);return;
        }
    }
    if ([DY778Read(response,@"hasSliceData") boolValue]) DY778VisibilityMarkIncomplete(job,@"接口返回分片列表");
    if ([DY778Read(response,@"isMergeLotComment") boolValue]) DY778VisibilityMarkIncomplete(job,@"合并评论列表尚未单独检索");
    if ([DY778Read(response,@"hotsoonHasMore") boolValue]) DY778VisibilityMarkIncomplete(job,@"还有其他来源评论未检索");
    if ([DY778Read(response,@"foldedCommentsCount") longLongValue]>0) DY778VisibilityMarkIncomplete(job,@"还有折叠评论未检索");
    id review=DY778Read(response,@"reviewStatus");
    if (review && review!=NSNull.null) {
        Class reviewClass=NSClassFromString(@"AWECommentReviewStatusModel");
        long long reviewCode=0;id code=DY778Read(review,@"statusCode");
        if (!reviewClass || ![review isKindOfClass:reviewClass] || [DY778Read(review,@"reviewText") length] ||
            (code && (!DY778VisibilityInteger(code,&reviewCode) || reviewCode))) DY778VisibilityMarkIncomplete(job,@"接口返回评论审核提示");
    }
    NSString *outcome=job.incompleteReason.length ? [NSString stringWithFormat:@"暂无法判断（%@）",job.incompleteReason] : @"本次列表不可见";
    DY778VisibilityFinish(job,outcome);
}
static void DY778VisibilityRequest(DY778CommentVisibilityJob *job) {
    if (!DY778VisibilityCurrent(job)) { DY778VisibilityFinish(job,nil);return; }
    if (![job.receipt[@"cid"] length]) { DY778VisibilityFinish(job,@"暂无法判断（未取得评论编号）");return; }
    BOOL reply=[job.receipt[@"reply"] length]>0;
    Class helper=NSClassFromString(@"AWECommentBaseDataHelper");
    Class requestClass=NSClassFromString(reply ? @"AWECommentReplyListRequestModel" : @"AWECommentListRequestModel");
    SEL selector=NSSelectorFromString(reply ? @"requestCommentReplyListWithModel:completion:" : @"requestCommentListWithModel:completion:");
    if (!requestClass || !DY778VisibilityMethod(helper,selector)) { DY778VisibilityFinish(job,@"暂无法判断（当前接口未适配）");return; }
    id request=[[requestClass alloc] init];
    BOOL configured=DY778Write(request,@"awemeID",job.receipt[@"aweme"]) &&
        DY778Write(request,@"offset",@0) && DY778Write(request,@"count",@50);
    if (reply) configured=configured && DY778Write(request,@"commentID",job.receipt[@"reply"]);
    if (job.receipt[@"refer"]) configured=configured && DY778Write(request,@"referString",job.receipt[@"refer"]);
    if (!reply && job.receipt[@"auth"]) configured=configured && DY778Write(request,@"authToken",job.receipt[@"auth"]);

    if (!configured) { DY778VisibilityFinish(job,@"暂无法判断（请求模型未适配）");return; }
    NSUInteger serial=++job.requestSerial;
    DY778VisibilitySetStatus(@"正在查询本次评论列表");
    void (^completion)(id,id)=^(id response,id error) {
        dispatch_async(dispatch_get_main_queue(),^{
            if (serial!=job.requestSerial) return;job.requestSerial++;
            @try { DY778VisibilityResponse(job,response,error); }
            @catch (__unused NSException *exception) { DY778VisibilityFinish(job,@"暂无法判断（列表格式异常）"); }
        });
    };
    @try { ((void (*)(id,SEL,id,id))objc_msgSend)(helper,selector,request,completion); }
    @catch (__unused NSException *exception) { DY778VisibilityFinish(job,@"暂无法判断（请求异常）");return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,10*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        if (serial==job.requestSerial) DY778VisibilityFinish(job,@"暂无法判断（读取超时）");
    });
}
static void DY778VisibilityAccepted(NSDictionary *receipt) {
    if (!receipt) return;
    dispatch_async(dispatch_get_main_queue(),^{
        if (!DY778VisibilityScope(receipt)) return;
        if (!DY778VisibilityPending) DY778VisibilityPending=[NSMutableDictionary new];
        if (!DY778VisibilitySeen) DY778VisibilitySeen=[NSMutableOrderedSet new];
        NSString *prefix=[NSString stringWithFormat:@"%@/%@/%@/%@/",receipt[@"account"],receipt[@"generation"],receipt[@"epoch"],receipt[@"aweme"]];
        NSString *ticket=[prefix stringByAppendingFormat:@"ticket:%@",receipt[@"ticket"]];
        NSString *key=[prefix stringByAppendingString:[receipt[@"cid"] length] ? receipt[@"cid"] : receipt[@"ticket"]];
        for (DY778CommentVisibilityJob *pending in DY778VisibilityPending.allValues) {
            if ([pending.receipt[@"ticket"] isEqual:receipt[@"ticket"]] && [pending.key hasPrefix:prefix]) {

                if (![pending.receipt[@"cid"] length] && [receipt[@"cid"] length]) pending.receipt=receipt;
                [DY778VisibilitySeen addObject:key];return;
            }
        }
        if ([DY778VisibilitySeen containsObject:key] || [DY778VisibilitySeen containsObject:ticket]) return;
        [DY778VisibilitySeen addObject:key];[DY778VisibilitySeen addObject:ticket];
        while (DY778VisibilitySeen.count>256) [DY778VisibilitySeen removeObjectAtIndex:0];
        if (DY778VisibilityPending.count>=8) {
            DY778VisibilityPresent(receipt,@"评论检测任务较多，本条暂未加入",NO);return;
        }
        DY778CommentVisibilityJob *job=[DY778CommentVisibilityJob new];job.receipt=receipt;job.key=key;
        DY778VisibilityPending[key]=job;
        DY778VisibilitySetStatus(@"已收到发布成功回执，等待8秒后检测");
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,8*NSEC_PER_SEC),dispatch_get_main_queue(),^{ DY778VisibilityRequest(job); });
    });
}
static void DY778VisibilityCancelAll(void) {
    NSUInteger cancelledEpoch;
    @synchronized(DY778VisibilityLock()) { cancelledEpoch=DY778VisibilityEpoch++; }
    DY778DismissStaleCommentVisibilityToast();
    dispatch_async(dispatch_get_main_queue(),^{
        for (DY778CommentVisibilityJob *job in DY778VisibilityPending.allValues)
            if ([job.receipt[@"epoch"] unsignedIntegerValue]<=cancelledEpoch) DY778VisibilityFinish(job,nil);
    });
}

static IMP DY778VisibilityRequestInitOriginal;

typedef id (*DY778VisibilityRequestInitIMP)(id __attribute__((ns_consumed)),SEL,id) __attribute__((ns_returns_retained));
static id DY778VisibilityRequestInit(id __attribute__((ns_consumed)) object,SEL selector,id model) __attribute__((ns_returns_retained));
static id DY778VisibilityRequestInit(id __attribute__((ns_consumed)) object,SEL selector,id model) {
    NSDictionary *scope=objc_getAssociatedObject(model,&DY778VisibilityParameterScopeKey);
    NSDictionary *snapshot=scope && DY778VisibilityScope(scope) ? DY778VisibilitySnapshot(model) : nil;
    id request=((DY778VisibilityRequestInitIMP)DY778VisibilityRequestInitOriginal)(object,selector,model);
    if (snapshot && request) {
        objc_setAssociatedObject(request,&DY778VisibilitySubmissionKey,snapshot,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DY778VisibilitySetStatus(@"已识别评论发送，等待发布结果");
    }
    return request;
}
static BOOL DY778VisibilityInstanceMethod(Class cls,SEL selector,const char *result) {
    Method method=class_getInstanceMethod(cls,selector);if (!method) return NO;
    @try {
        NSMethodSignature *sig=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
        return sig.numberOfArguments==3 && !strcmp(DY778VisibilityType(sig.methodReturnType),result) &&
            DY778VisibilityObjectType([sig getArgumentTypeAtIndex:2]);
    } @catch (__unused NSException *exception) { return NO; }
}
static void DY778VisibilityInstallModelHooks(void) {
    if (!DY778VisibilityParameterHooked) {
        Class cls=NSClassFromString(@"AWECommentPublishParameterModel");SEL selector=NSSelectorFromString(@"setAwemeID:");
        if (DY778VisibilityInstanceMethod(cls,selector,"v")) {
            __block IMP original=NULL;
            IMP replacement=imp_implementationWithBlock(^(id model,id value) {
                ((void (*)(id,SEL,id))original)(model,selector,value);
                NSDictionary *scope=DY778VisibilityID(value) ? DY778VisibilityCaptureScope() : nil;
                objc_setAssociatedObject(model,&DY778VisibilityParameterScopeKey,scope,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            });
            DY778VisibilityParameterHooked=DY778Hook(cls,selector,replacement,&original);
            if (!DY778VisibilityParameterHooked) imp_removeBlock(replacement);
        }
        DY778RecordHook(@"CommentVisibility.publishScope",DY778VisibilityParameterHooked);
    }
    if (!DY778VisibilityRequestHooked) {
        Class cls=NSClassFromString(@"AWESendCommentRequestModel");SEL selector=NSSelectorFromString(@"initWithPublishParameterModel:");
        if (DY778VisibilityInstanceMethod(cls,selector,"@"))
            DY778VisibilityRequestHooked=DY778Hook(cls,selector,(IMP)DY778VisibilityRequestInit,&DY778VisibilityRequestInitOriginal);
        DY778RecordHook(@"CommentVisibility.nativeSuccessScope",DY778VisibilityRequestHooked);
    }
}
static void DY778VisibilityNativeSuccess(NSNotification *note) {
    if (!DY778VisibilityActive()) return;
    Class requestClass=NSClassFromString(@"AWESendCommentRequestModel"),commentClass=NSClassFromString(@"AWECommentModel");
    id request=note.userInfo[@"sendCommentRequestModel"],comment=note.userInfo[@"responseCommentModel"];
    if (!requestClass || ![request isKindOfClass:requestClass]) return;
    NSDictionary *snapshot=objc_getAssociatedObject(request,&DY778VisibilitySubmissionKey);
    if (!snapshot || !DY778VisibilityScope(snapshot)) return;
    if (!commentClass || ![comment isKindOfClass:commentClass]) comment=nil;
    NSDictionary *receipt=DY778VisibilityReceipt(snapshot,comment,nil,nil,YES);
    if (receipt) DY778VisibilityAccepted(receipt);
    else DY778VisibilityPresent(snapshot,@"评论已发送，暂无法检测（成功回执与发送信息不一致）",YES);
}
static void DY778VisibilityInstallHook(void) {
    DY778VisibilityInstallModelHooks();
    if (DY778VisibilityHooked) return;
    Class cls=NSClassFromString(@"AWECommentBaseDataHelper");SEL selector=NSSelectorFromString(@"publishCommentWithModel:completion:");
    if (!DY778VisibilityMethod(cls,selector)) { DY778VisibilitySetStatus(@"尚未接入评论发送：当前接口未就绪");return; }
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(id helper,id model,id callback) {
        NSDictionary *snapshot=DY778VisibilitySnapshot(model);NSUInteger kind=snapshot ? DY778VisibilityCallbackKind(callback) : 0;
        if (snapshot) DY778RecordHook(@"CommentVisibility.publishCallbackABI",kind!=0);
        if (snapshot) {
            if (kind) DY778VisibilitySetStatus(@"已识别评论发送，等待发布结果");
            else DY778VisibilityPresent(snapshot,@"评论检测未启动：当前发布回调未适配",NO);
        }

        id completion=kind ? [callback copy] : nil;
        id wrapped=callback;
        if (kind==1) wrapped=[^(id first,id second,id error) {
            NSDictionary *receipt=DY778VisibilityReceipt(snapshot,first,second,error,NO);
            if (!receipt) DY778VisibilityPresent(snapshot,@"未收到有效的评论发布成功回执，本次未检测",NO);
            ((void (^)(id,id,id))completion)(first,second,error);DY778VisibilityAccepted(receipt);
        } copy];
        else if (kind==2) wrapped=[^(_Bool success,id result,id error) {
            NSDictionary *receipt=success ? DY778VisibilityReceipt(snapshot,result,nil,error,YES) : nil;
            if (!receipt) DY778VisibilityPresent(snapshot,@"未收到有效的评论发布成功回执，本次未检测",NO);
            ((void (^)(_Bool,id,id))completion)(success,result,error);DY778VisibilityAccepted(receipt);
        } copy];
        else if (kind==3) wrapped=[^(signed char success,id result,id error) {
            NSDictionary *receipt=success ? DY778VisibilityReceipt(snapshot,result,nil,error,YES) : nil;
            if (!receipt) DY778VisibilityPresent(snapshot,@"未收到有效的评论发布成功回执，本次未检测",NO);
            ((void (^)(signed char,id,id))completion)(success,result,error);DY778VisibilityAccepted(receipt);
        } copy];
        ((void (*)(id,SEL,id,id))original)(helper,selector,model,wrapped);
    });
    DY778VisibilityHooked=DY778Hook(object_getClass(cls),selector,replacement,&original);
    DY778RecordHook(@"CommentVisibility.publish",DY778VisibilityHooked);
    DY778VisibilitySetStatus(DY778VisibilityHooked ? @"已就绪，等待下一条评论发送成功" : @"尚未接入评论发送：安装失败");
    if (!DY778VisibilityHooked) imp_removeBlock(replacement);
}
void DY778InstallCommentVisibility(void) {
    static dispatch_once_t once;
    dispatch_once(&once,^{
        [NSNotificationCenter.defaultCenter addObserverForName:@"AWECommentDidPublishSuccessNotification" object:nil queue:nil usingBlock:^(NSNotification *note) { DY778VisibilityNativeSuccess(note); }];
        [NSNotificationCenter.defaultCenter addObserverForName:DY778PreferencesChangedNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            NSString *key=note.userInfo[@"key"];
            if (key.length && ![key isEqual:@"comments.visibilityEnabled"]) return;
            if (!DY778Bool(@"comments.visibilityEnabled")) {
                DY778VisibilityCancelAll();DY778VisibilitySetStatus(@"未开启");
            } else dispatch_async(dispatch_get_main_queue(),^{
                if (DY778VisibilityHooked) DY778VisibilitySetStatus(@"已就绪，等待下一条评论发送成功");
                DY778VisibilityInstallHook();
            });
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
            NSUInteger pending=DY778VisibilityPending.count;
            DY778VisibilityCancelAll();
            if (pending && DY778Bool(@"comments.visibilityEnabled")) {
                DY778VisibilitySetStatus(@"本次检测已取消，等待下一条评论发送成功");
            }
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
            if (DY778Bool(@"comments.visibilityEnabled")) DY778VisibilityInstallHook();
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:DY778AccountScopeChangedNotification object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
            DY778DismissStaleCommentVisibilityToast();
            dispatch_async(dispatch_get_main_queue(),^{
                BOOL cancelled=NO;
                for (DY778CommentVisibilityJob *job in DY778VisibilityPending.allValues) if (!DY778VisibilityCurrent(job)) { DY778VisibilityFinish(job,nil);cancelled=YES; }
                NSDictionary *scope;
                @synchronized(DY778VisibilityLock()) { scope=DY778VisibilityLastStatusScope; }
                BOOL stale=!DY778VisibilityStatusScopeCurrent(scope);

                if (stale || (cancelled && !scope && !DY778VisibilityPending.count)) {
                    @synchronized(DY778VisibilityLock()) {
                        if (scope!=DY778VisibilityLastStatusScope) return;
                        DY778VisibilitySetStatus(@"账号状态已变化，等待下一条评论发送成功");
                    }
                }
            });
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            if ([note.userInfo[NSLoadedClasses] containsObject:@"AWECommentBaseDataHelper"] ||
                [note.userInfo[NSLoadedClasses] containsObject:@"AWECommentPublishParameterModel"] ||
                [note.userInfo[NSLoadedClasses] containsObject:@"AWESendCommentRequestModel"])
                dispatch_async(dispatch_get_main_queue(),^{ DY778VisibilityInstallHook(); });
        }];
    });
    DY778VisibilityInstallHook();
}
