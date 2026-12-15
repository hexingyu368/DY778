// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveAnalysisNative.h"
#import "DY778LiveAnalysisModel.h"
#import "DY778Core.h"
#import <stdatomic.h>

NSNotificationName const DY778LANativeMessageNotification=@"DY778LANativeMessageNotification";
static BOOL LAHas(id target, SEL selector, const char *result, const char *args) {
    NSMethodSignature *sig=[target methodSignatureForSelector:selector];
    if (!sig || sig.numberOfArguments!=strlen(args)+2 || !strchr(result,sig.methodReturnType[0])) return NO;
    for (NSUInteger i=0;i<strlen(args);i++) {
        const char *type=[sig getArgumentTypeAtIndex:i+2]; while (*type && strchr("rnNoORV",*type)) type++;
        if (*type!=args[i]) return NO;
    } return YES;
}
static id LAGet(id object,NSString *name) {
    SEL sel=NSSelectorFromString(name); if (!object || !LAHas(object,sel,"@","")) return nil;
    @try { return ((id (*)(id,SEL))objc_msgSend)(object,sel); } @catch (__unused NSException *e) { return nil; }
}
NSString *DY778LANativeAPIOrigin(void) {
    id raw=LAGet(NSClassFromString(@"IESLiveHTTPClientWrapper"),@"getCurrentHostURL");
    NSString *text=[raw isKindOfClass:NSURL.class] ? [raw absoluteString] : DY778LAText(raw);
    NSURLComponents *url=[NSURLComponents componentsWithString:text]; NSString *host=url.host.lowercaseString;
    BOOL known=[host isEqual:@"webcast.amemv.com"] || ([host hasPrefix:@"webcast"] && [host hasSuffix:@".douyin.com"]);
    if (!known || ![url.scheme.lowercaseString isEqual:@"https"] || url.user || url.password || (url.port && url.port.integerValue!=443))
        return @"https://webcast.amemv.com";
    url.path=@""; url.query=nil; url.fragment=nil; return url.string;
}
NSString *DY778LANativeSecUserID(void) {
    NSString *owner=DY778LAIdentifier(DY778CurrentAccountID()); if (!owner) return @"";
    id service=LAGet(NSClassFromString(@"AWEUserService"),@"sharedService");
    for (NSString *selector in @[@"currentLoginUser",@"currentUser"]) {
        id user=LAGet(service,selector);
        NSString *uid=DY778LAIdentifier(LAGet(user,@"userID")); id raw=LAGet(user,@"secUserID");
        NSString *sec=[raw isKindOfClass:NSString.class] ? raw : nil;
        if (![uid isEqual:owner] || !sec.length || ![owner isEqual:DY778LAIdentifier(DY778CurrentAccountID())]) continue;
        return sec;
    }
    return @"";
}
BOOL DY778LANativeGet(NSString *path,NSDictionary *params,NSTimeInterval timeout,void (^reply)(id,NSError *),id *task) {
    if ([path isEqual:@"/webcast/ranklist/hour_detail/"]) {
        NSMutableDictionary *scoped=[params mutableCopy] ?: [NSMutableDictionary new];
        scoped[@"sec_user_id"]=DY778LANativeSecUserID(); params=scoped;
    }
    Class cls=NSClassFromString(@"AWENetworkService"); SEL sel=NSSelectorFromString(@"getWithURLString:params:timeout:completion:");
    if (!LAHas(cls,sel,"@","@@d@")) return NO;
    @try {
        NSString *origin=[path isEqual:@"/webcast/ranklist/hot"] ? @"https://webcast.amemv.com" : DY778LANativeAPIOrigin();
        id request=((id (*)(id,SEL,id,id,double,id))objc_msgSend)(cls,sel,[origin stringByAppendingString:path],params,timeout,reply);
        if (task) *task=request; return YES;
    } @catch (__unused NSException *e) { return NO; }
}
void DY778LANativeCancel(id task) {
    SEL sel=NSSelectorFromString(@"cancel"); if (!LAHas(task,sel,"v","")) return;
    @try { ((void (*)(id,SEL))objc_msgSend)(task,sel); } @catch (__unused NSException *e) {}
}

static atomic_uint LAObservers, LAObservationEpoch;
static BOOL LASupportedMessage(NSString *method) {
    static NSSet *names; static dispatch_once_t once; dispatch_once(&once,^{
        names=[NSSet setWithArray:@[@"LinkMicMethod",@"WebcastLinkMicMethod",@"WebcastLinkMicBattleFinishMethod",@"WebcastGiftMessage",@"WebcastRoomRankMessage",@"WebcastBattleStatusMessage",@"WebcastLinkMicBattleMethod",@"WebcastLinkmicBattleMessage",
            @"WebcastLinkMicArmiesMethod",@"WebcastLinkMicArmiesMessage",@"WebcastLinkmicTeamfightMessage",@"WebcastLinkmicTeamfightScoreMessage",@"WebcastLinkerContributeMessage"]];
    }); return [names containsObject:method];
}
static void LAPublishNative(id message,unsigned epoch) {

    NSString *method=DY778LAText(LAGet(message,@"method")); NSData *payload=nil; BOOL appSchema=YES;
    if (LASupportedMessage(method)) payload=LAGet(message,@"payload");
    else {
        id common=LAGet(message,@"common"); method=DY778LAText(LAGet(common,@"method"));
        if (LASupportedMessage(method)) { payload=LAGet(message,@"data"); appSchema=YES; }
    }
    if (!LASupportedMessage(method) || ![payload isKindOfClass:NSData.class] || !payload.length || payload.length>4*1024*1024) return;
    NSData *copy=[payload copy];
    dispatch_async(dispatch_get_main_queue(),^{
        if (atomic_load(&LAObservers) && epoch==atomic_load(&LAObservationEpoch) && DY778Bool(@"liveAnalysis.enabled"))
            [NSNotificationCenter.defaultCenter postNotificationName:DY778LANativeMessageNotification object:nil userInfo:@{@"method":method,@"payload":copy,@"appSchema":@(appSchema)}];
    });
}
static void LAObservePacket(id packet) {
    if (!atomic_load(&LAObservers)) return;
    unsigned epoch=atomic_load(&LAObservationEpoch);
    id list=[packet isKindOfClass:NSArray.class] ? packet : LAGet(LAGet(packet,@"object"),@"messagesArray");
    if (![list isKindOfClass:NSArray.class]) list=LAGet(packet,@"messages");
    if (![list isKindOfClass:NSArray.class]) return;
    NSUInteger budget=500; for (id message in list) { if (!budget--) break; LAPublishNative(message,epoch); }
}
void DY778LANativeObserve(BOOL start) {

    if (start) atomic_fetch_add(&LAObservers,1);
    else if (atomic_load(&LAObservers)) { atomic_fetch_sub(&LAObservers,1); atomic_fetch_add(&LAObservationEpoch,1); }
    static dispatch_once_t once; dispatch_once(&once,^{
        for (NSArray *entry in @[@[@"IESLiveIMMessageNormalDispatcher",@"didRecievePacket:"],
                                 @[@"IESLiveIMMessageDispatcher",@"didRecieveMessages:"],
                                 @[@"IESLiveIMBaseDispatcher",@"didRecieveMessages:"]]) {
            Class cls=NSClassFromString(entry[0]); SEL sel=NSSelectorFromString(entry[1]); Method m=class_getInstanceMethod(cls,sel);
            char ret[12]={0}, arg[12]={0}; if (!m || method_getNumberOfArguments(m)!=3) continue;
            method_getReturnType(m,ret,sizeof(ret)); method_getArgumentType(m,2,arg,sizeof(arg)); if (ret[0]!='v' || arg[0]!='@') continue;
            __block IMP old=NULL; IMP replacement=imp_implementationWithBlock(^(id receiver,id packet) {
                LAObservePacket(packet); ((void (*)(id,SEL,id))old)(receiver,sel,packet);
            });
            BOOL ok=DY778Hook(cls,sel,replacement,&old); if (!ok) imp_removeBlock(replacement);
            DY778RecordHook([NSString stringWithFormat:@"LiveAnalysis.%@.%@",entry[0],entry[1]],ok);
        }
    });
}
