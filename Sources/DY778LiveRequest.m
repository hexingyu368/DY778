// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveRequest.h"
#import "DY778LivePointsPolicy.h"
#import <objc/message.h>
static BOOL LRAllowed(NSString *url,NSString *method) {
    NSURLComponents *u=[NSURLComponents componentsWithString:url];
    if(![u.scheme isEqual:@"https"]||u.user.length||u.password.length||u.query.length||u.fragment.length||u.port)return NO;
    if([u.host isEqual:@"webcast.amemv.com"] && [method isEqual:@"GET"])
        return [@[@"/webcast/quiz/box/enter",@"/webcast/quiz/box/refresh",@"/webcast/quiz/box/status",@"/webcast/quiz/box/click",@"/webcast/fansclub/user_auto_light_up_list/"] containsObject:u.path];
    if(![u.host isEqual:@"fandom.starplaylet.com"])return NO;
    return ([method isEqual:@"GET"] && [@[@"/ent/fandom/user/calendar/",@"/ent/fandom/user/fandoms/"] containsObject:u.path]) || ([method isEqual:@"POST"] && [u.path isEqual:@"/ent/fandom/join/"]);
}

static BOOL LRIsPointsRequest(NSString *url) {
    return [[NSURL URLWithString:url].path hasPrefix:@"/webcast/quiz/box/"];
}

static id LRPointsService(NSString *url) {
    if (!LRIsPointsRequest(url)) return nil;
    Class cls=NSClassFromString(@"TTNetworkManagerChromium");
    if (!DY778RadarHasMethod(cls,@"shareInstance","@","")) return nil;
    id service=((id (*)(id,SEL))objc_msgSend)(cls,NSSelectorFromString(@"shareInstance"));
    NSString *name=@"requestForJSONWithResponse:params:method:needCommonParams:callback:";
    NSMethodSignature *sig=[service methodSignatureForSelector:NSSelectorFromString(name)];
    if (!DY778RadarHasMethod(service,name,"@","@@@B@") && !DY778RadarHasMethod(service,name,"@","@@@C@")) return nil;
    return strcmp([sig getArgumentTypeAtIndex:6],"@?")==0 ? service : nil;
}
static dispatch_block_t LRPointsStart(id service, NSString *url, NSDictionary *parameters, DY778RadarIsCurrent current, DY778RadarIsCurrent guard, DY778RadarIsCurrent beginSubmission, DY778RadarReply reply) {
    __block BOOL finished=NO;
    void (^callback)(id,id,id)=^(id error,id second,id third){
        dispatch_async(dispatch_get_main_queue(),^{
            if (finished || !current() || (guard && !guard())) return;
            finished=YES;
            NSDictionary *body=nil; NSNumber *status=nil;
            for (id obj in @[second ?: NSNull.null, third ?: NSNull.null]) {
                if ([obj isKindOfClass:NSDictionary.class]) body=obj;
                else if ([obj isKindOfClass:NSHTTPURLResponse.class] || [obj isKindOfClass:NSClassFromString(@"TTHttpResponse")]) status=DY778RadarRead(obj,@"statusCode");
                else if (!body) body=DY778LivePointsNormalizeResponse(obj);
            }

            if (error || !body || ![status isKindOfClass:NSNumber.class] || status.integerValue<200 || status.integerValue>=300) {
                reply(nil,DY778RadarError(502,@"未取得有效的积分 HTTP 回执，已暂停本次领取。")); return;
            }
            reply(body,nil);
        });
    };
    SEL selector=NSSelectorFromString(@"requestForJSONWithResponse:params:method:needCommonParams:callback:");
    @try {
        if (beginSubmission && !beginSubmission()) { reply(nil,DY778RadarError(-999,@"领取任务状态已变更。")); return nil; }
        ((id (*)(id,SEL,id,id,id,BOOL,void (^)(id,id,id)))objc_msgSend)(service,selector,url,parameters,@"GET",YES,callback);
    } @catch (__unused NSException *exception) {
        finished=YES;reply(nil,DY778RadarError(503,@"积分请求入口异常，已暂停本次领取。"));
    }
    return [^{finished=YES;} copy];
}

static BOOL LRAWEPointsAvailable(void) {
    Class service = NSClassFromString(@"AWENetworkService");
    NSString *name = @"getWithURLString:params:needCommonParams:completion:";
    if (!DY778RadarHasMethod(service, name, "@", "@@B@") &&
        !DY778RadarHasMethod(service, name, "@", "@@C@")) return NO;
    NSMethodSignature *sig = [service methodSignatureForSelector:NSSelectorFromString(name)];
    return strcmp([sig getArgumentTypeAtIndex:5], "@?") == 0;
}

static dispatch_block_t LRAWEPointsStart(NSString *url, NSDictionary *parameters, DY778RadarIsCurrent current,
                                         DY778RadarIsCurrent guard, DY778RadarIsCurrent beginSubmission, DY778RadarReply reply) {
    __block BOOL finished = NO;
    void (^callback)(id,id) = ^(id first, id second) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (finished || !current() || (guard && !guard())) return;
            finished = YES;
            NSError *error = [first isKindOfClass:NSError.class] ? first : [second isKindOfClass:NSError.class] ? second : nil;
            NSDictionary *body = DY778LivePointsNormalizeResponse(first) ?: DY778LivePointsNormalizeResponse(second);

            if (error || !body[@"status_code"]) {
                reply(nil, error ?: DY778RadarError(502, @"积分请求缺少业务回执。"));
                return;
            }
            reply(body, nil);
        });
    };
    NSMutableDictionary *params = [parameters mutableCopy] ?: [NSMutableDictionary new];
    params[@"request_tag_from"] = @"lynx";
    @try {
        if (beginSubmission && !beginSubmission()) { reply(nil,DY778RadarError(-999,@"领取任务状态已变更。")); return nil; }
        SEL sel = NSSelectorFromString(@"getWithURLString:params:needCommonParams:completion:");
        ((id (*)(id,SEL,id,id,BOOL,void (^)(id,id)))objc_msgSend)(NSClassFromString(@"AWENetworkService"),sel,url,params,YES,callback);
    } @catch (__unused NSException *exception) {
        finished = YES;
        reply(nil,DY778RadarError(503,@"积分请求入口异常，等待回读领取状态。"));
    }
    return [^{ finished = YES; } copy];
}

typedef dispatch_block_t (^LRTransportStart)(DY778RadarReply reply);

static LRTransportStart LRBridgeTransport(NSString *url, NSString *method, NSDictionary *parameters,
                                         DY778RadarIsCurrent current, DY778RadarIsCurrent guard,
                                         DY778RadarIsCurrent beginSubmission) {
    id bridge=[NSClassFromString(@"IESLiveRequestBridgeMethodImpl") new];
    id model=[NSClassFromString(@"IESLiveRequestParamModel") new];
    NSMethodSignature *signature=[bridge methodSignatureForSelector:NSSelectorFromString(@"callWithParamModel:completionHandler:")];
    const char *completionType=signature.numberOfArguments>3?[signature getArgumentTypeAtIndex:3]:"";
    BOOL compatible=DY778RadarHasMethod(bridge,@"callWithParamModel:completionHandler:","v","@@") &&
        signature.numberOfArguments==4 && completionType[0]=='@' && completionType[1]=='?';
    if (!compatible || !model) return nil;
    return ^dispatch_block_t(DY778RadarReply reply) {

        BOOL configured=DY778RadarSet(model,@"url",url)&&DY778RadarSet(model,@"method",method)&&DY778RadarSet(model,@"params",parameters)&&DY778RadarSet(model,@"responseType",@"json")&&DY778RadarSet(model,@"needCommonParams",@YES);

        if ([method isEqual:@"POST"]) configured = configured && DY778RadarSet(model,@"body",@{});
        if(!configured){reply(nil,DY778RadarError(503,@"直播请求模型不兼容。"));return nil;}
        __block BOOL stopped=NO;

        void (^callback)(id)=^(id result){dispatch_async(dispatch_get_main_queue(),^{
            if(stopped||!current()||(guard&&!guard()))return;
            id client=DY778RadarRead(result,@"clientCode"),http=DY778RadarRead(result,@"httpCode"),body=DY778RadarRead(result,@"response");

            if(![client isKindOfClass:NSNumber.class]||[client integerValue]!=0||![http isKindOfClass:NSNumber.class]||[http integerValue]<200||[http integerValue]>=300){reply(nil,DY778RadarError(502,@"直播业务请求未成功，已停止本次提交。"));return;}
            if(LRIsPointsRequest(url)) body=DY778LivePointsNormalizeResponse(body);
            else if([body isKindOfClass:NSString.class])body=[NSJSONSerialization JSONObjectWithData:[body dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
            if(![body isKindOfClass:NSDictionary.class]){reply(nil,DY778RadarError(502,@"直播业务回执格式不可用。"));return;}
            reply(body,nil);
        });};
        @try{
            SEL selector=NSSelectorFromString(@"callWithParamModel:completionHandler:");
            if (beginSubmission && !beginSubmission()) { reply(nil,DY778RadarError(-999,@"领取任务状态已变更。")); return nil; }

            ((void(*)(id,SEL,id,void(^)(id)))objc_msgSend)(bridge,selector,model,callback);
        }
        @catch(__unused NSException *exception){reply(nil,DY778RadarError(503,@"直播请求适配异常，已暂停。"));}

        return [^{stopped=YES;(void)bridge;(void)model;} copy];
    };
}

static dispatch_block_t LRStartAttempts(NSArray<LRTransportStart> *attempts, NSUInteger index, NSString *url,
                                        DY778RadarIsCurrent current, DY778RadarIsCurrent guard, DY778RadarReply reply) {
    LRTransportStart start = attempts[index];
    if (index + 1 == attempts.count) return start(reply);
    __block BOOL retired = NO;
    dispatch_block_t cancel = start(^(id value, NSError *error) {
        if (retired) return;
        retired = YES;
        reply(value,error);
    });
    __block dispatch_block_t cancelNext = nil;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (retired || !current() || (guard && !guard())) return;
        retired = YES;
        if (cancel) cancel();

        cancelNext = LRStartAttempts(attempts,index+1,url,current,guard,reply);
    });
    return [^{
        retired = YES;
        if (cancel) cancel();
        if (cancelNext) cancelNext();
    } copy];
}

void DY778LiveRequestWithSubmission(NSString *url,NSString *method,NSDictionary *parameters,NSString *owner,DY778RadarIsCurrent guard,DY778RadarIsCurrent beginSubmission,DY778RadarReply completion) {
    if(!LRAllowed(url,method)){completion(nil,DY778RadarError(400,@"直播请求不在已核对的业务范围内。"));return;}
    [DY778RadarNetwork.shared perform:[NSURL URLWithString:url].path owner:owner start:^dispatch_block_t(DY778RadarReply reply,DY778RadarIsCurrent current){
        if(!current() || (guard&&!guard())){reply(nil,DY778RadarError(-999,@"任务上下文已变更。"));return nil;}
        NSMutableArray<LRTransportStart> *attempts = [NSMutableArray new];
        BOOL points = LRIsPointsRequest(url);
        BOOL readOnly = points && [@[@"enter",@"refresh",@"status"] containsObject:[NSURL URLWithString:url].lastPathComponent];
        id service = LRPointsService(url);
        if (service) [attempts addObject:^dispatch_block_t(DY778RadarReply result) {

            return LRPointsStart(service,url,parameters,current,guard,beginSubmission,result);
        }];
        if (points && (readOnly || !attempts.count) && LRAWEPointsAvailable()) {
            [attempts addObject:^dispatch_block_t(DY778RadarReply result) {

                return LRAWEPointsStart(url,parameters,current,guard,beginSubmission,result);
            }];
        }
        if (readOnly || !attempts.count) {
            LRTransportStart bridge = LRBridgeTransport(url,method,parameters,current,guard,beginSubmission);
            if (bridge) [attempts addObject:bridge];
        }
        if (!attempts.count) { reply(nil,DY778RadarError(503,@"39.9直播请求入口不可用。")); return nil; }
        return LRStartAttempts(attempts,0,url,current,guard,reply);
    } completion:completion];
}
void DY778LiveRequestChecked(NSString *url,NSString *method,NSDictionary *parameters,NSString *owner,DY778RadarIsCurrent guard,DY778RadarReply completion) {
    DY778LiveRequestWithSubmission(url,method,parameters,owner,guard,nil,completion);
}
void DY778LiveRequest(NSString *url,NSString *method,NSDictionary *parameters,NSString *owner,DY778RadarReply completion){DY778LiveRequestChecked(url,method,parameters,owner,nil,completion);}
