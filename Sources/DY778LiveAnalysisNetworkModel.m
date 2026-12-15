// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveAnalysisNetworkModel.h"
#import "DY778AudienceRankResponse.h"
#import "DY778LiveAnalysisModel.h"

BOOL DY778LAWebSocketHost(NSString *host) {
    return [@[@"webcast100-ws-web-hl.douyin.com",@"webcast100-ws-web-lf.douyin.com",@"webcast100-ws-web-lq.douyin.com"] containsObject:host.lowercaseString];
}
NSURL *DY778LAWebSocketEndpoint(NSString *server) {
    if (![server isKindOfClass:NSString.class] || server.length>2048) return nil;
    NSURLComponents *url=[NSURLComponents componentsWithString:server];
    if (![url.scheme.lowercaseString isEqual:@"wss"] || !DY778LAWebSocketHost(url.host) || url.user || url.password ||
        (url.port && url.port.integerValue!=443) || ![@[@"/webcast/im/push/v2/",@"/webcast/im/push/v2"] containsObject:url.path]) return nil;
    url.path=@"/webcast/im/push/v2/"; url.query=nil; url.fragment=nil; return url.URL;
}
NSError *DY778LAResponseError(id response) {
    NSDictionary *outer=DY778LAObject(response),*data=DY778LAObject(outer[@"data"]);
    NSString *code=DY778LAInteger(outer[@"status_code"]); NSInteger kind=0;
    if ([@[@"8",@"20003",@"20011"] containsObject:code]) kind=401;
    else if ([code isEqual:@"403"]) kind=403;
    else if ([code isEqual:@"429"]) kind=429;
    if (![code isEqual:@"0"]) for (NSDictionary *part in @[outer,data]) for (NSString *key in @[@"message",@"status_msg",@"prompts"]) {
        NSString *message=DY778LAText(part[key]); if (message.length>512) continue;
        NSString *lower=message.lowercaseString;
        if ([lower containsString:@"no permission"] || [lower containsString:@"permission denied"] || [message containsString:@"无权限"] || [message containsString:@"没有权限"]) kind=403;
        else if (!kind && ([lower containsString:@"doesn't login"] || [lower containsString:@"not login"] || [message containsString:@"未登录"])) kind=401;
    }
    if (!kind) return nil;
    return [NSError errorWithDomain:@"DY778.LiveAnalysis" code:kind userInfo:@{NSLocalizedDescriptionKey:
        kind==401 ? @"当前账号未登录或会话失效" : kind==403 ? @"当前账号无权读取主播数据" : @"请求受限，请稍后刷新"}];
}
NSDictionary *DY778LANormalizeResponse(id response, NSString *route, NSString *expectedRoom, BOOL authenticated) {
    if ([route isEqual:@"audience"] && [response isKindOfClass:NSData.class]) {
        NSData *bytes=response;
        if (!bytes.length || bytes.length>2*1024*1024) return nil;
        response=[NSJSONSerialization JSONObjectWithData:bytes options:0 error:NULL] ?: DY778DecodeAudienceRankResponse(bytes);
    }
    if (![response isKindOfClass:NSDictionary.class] || ![DY778LAInteger(response[@"status_code"]) isEqual:@"0"]) return nil;
    NSDictionary *body=DY778LAObject(response[@"data"]);
    if ([route isEqual:@"room"] || [route isEqual:@"room-detail"]) {
        if (!body[@"status"] && [body[@"room"] isKindOfClass:NSDictionary.class]) body=body[@"room"];
        else if (!body[@"status"] && [body[@"data"] isKindOfClass:NSArray.class]) {
            NSDictionary *found=nil;
            for (id candidate in body[@"data"]) {
                NSDictionary *room=DY778LAObject(candidate);
                NSString *rid=DY778LAIdentifier(room[@"id_str"]) ?: DY778LAIdentifier(room[@"id"]) ?: DY778LAIdentifier(room[@"room_id"]);
                if (expectedRoom.length ? [expectedRoom isEqual:rid] : [body[@"data"] count]==1) {
                    if (found) return nil;
                    found=room;
                }
            }
            if (!found) return nil; body=found;
        }
        if (body.count && !DY778LAInteger(body[@"status"]).length) return nil;
        NSString *rid=DY778LAIdentifier(body[@"id_str"]) ?: DY778LAIdentifier(body[@"id"]) ?: DY778LAIdentifier(body[@"room_id"]);
        if (expectedRoom.length && ![rid isEqual:expectedRoom]) return nil;
        if (rid && !body[@"id_str"]) { NSMutableDictionary *room=[body mutableCopy]; room[@"id_str"]=rid; body=room; }
    } else if ([route isEqual:@"club"]) {
        NSDictionary *club=DY778LAObject(body[@"club_info"]);
        if (!club.count) return nil;
        NSString *rid=DY778LAIdentifier(body[@"room_id_str"] ?: body[@"room_id"]);
        if (expectedRoom.length && rid.length && ![rid isEqual:expectedRoom]) return nil;
    } else if ([route isEqual:@"hot"]) {
        if (![body[@"ranks"] isKindOfClass:NSArray.class] || !DY778LAIdentifier(body[@"updated_at"])) return nil;
    } else if ([route isEqual:@"rank"] || [route isEqual:@"audience"]) {
        if (![body[@"ranks"] isKindOfClass:NSArray.class]) return nil;
        NSString *rid=DY778LAIdentifier(body[@"room_id_str"]) ?: DY778LAIdentifier(body[@"room_id"]);
        if (expectedRoom.length && rid.length && ![expectedRoom isEqual:rid]) return nil;
    } else return nil;
    NSMutableDictionary *result=[response mutableCopy]; result[@"data"]=body;
    result[@"dy778_authenticated"]=@(authenticated);
    result[@"dy778_source"]=[route isEqual:@"audience"] ? @"audience_rank" : ([route isEqual:@"rank"] ? @"popularity_rank" : route);
    if ([route isEqual:@"audience"]) result[@"dy778_rank_type"]=DY778LAInteger(body[@"rank_type"]) ?: @"";
    else if ([route isEqual:@"rank"] || [route isEqual:@"hot"]) result[@"dy778_rank_type"]=@"3";
    return result;
}

static NSString *LAEnvelopeText(id value, NSUInteger maximum) {
    return [value isKindOfClass:NSString.class] && [value length]<=maximum ? value : @"";
}
static NSDictionary *LAEnvelopeMessage(NSString *method, NSData *payload) {
    if (!method.length || method.length>160 || (![method hasPrefix:@"Webcast"] && ![method isEqual:@"LinkMicMethod"]) || !payload.length) return nil;
    NSData *decoded=DY778LAInflate(payload);
    if (!decoded.length || !DY778LAProto(decoded)) return nil;
    return @{@"method":method,@"payload":decoded};
}
NSDictionary *DY778LADecodeIMResponse(NSData *input, BOOL webSocket) {
    if (![input isKindOfClass:NSData.class] || !input.length || input.length>4*1024*1024) return nil;
    NSData *bytes=DY778LAInflate(input); if (!bytes.length) return nil;
    NSMutableDictionary *result=[NSMutableDictionary new]; NSMutableArray *messages=[NSMutableArray new];
    const uint8_t *raw=bytes.bytes; NSUInteger first=0;
    while (first<bytes.length && (raw[first]==' ' || raw[first]=='\n' || raw[first]=='\r' || raw[first]=='\t')) first++;
    if (first<bytes.length && raw[first]=='{') {
        if (webSocket) return nil;
        id json=[NSJSONSerialization JSONObjectWithData:bytes options:0 error:nil]; NSDictionary *outer=DY778LAObject(json);
        if (outer[@"status_code"] && ![DY778LAInteger(outer[@"status_code"]) isEqual:@"0"]) return nil;
        NSDictionary *body=[outer[@"data"] isKindOfClass:NSDictionary.class] ? outer[@"data"] : outer;
        if (![body[@"messages"] isKindOfClass:NSArray.class] || [body[@"messages"] count]>1000) return nil;
        NSUInteger budget=0;
        for (id item in body[@"messages"]) {
            NSDictionary *m=DY778LAObject(item); NSString *encoded=LAEnvelopeText(m[@"payload"],4*1024*1024);
            NSData *payload=[[NSData alloc] initWithBase64EncodedString:encoded options:0];
            NSDictionary *message=LAEnvelopeMessage(LAEnvelopeText(m[@"method"],160),payload);
            budget+=[message[@"payload"] length]; if (budget>4*1024*1024) return nil;
            if (message) [messages addObject:message];
        }
        result[@"cursor"]=LAEnvelopeText(body[@"cursor"],2048); result[@"internal_ext"]=LAEnvelopeText(body[@"internal_ext"],8192);
        NSURL *server=DY778LAWebSocketEndpoint(body[@"push_server_v2"]) ?: DY778LAWebSocketEndpoint(body[@"push_server"]);
        if (server) result[@"server"]=server;
        NSString *heartbeat=DY778LAInteger(body[@"heartbeat_duration"]); if (heartbeat.length) result[@"heartbeat"]=heartbeat;
        NSString *interval=DY778LAInteger(body[@"fetch_interval"]); if (interval.length) result[@"fetch_interval"]=interval;
    } else {
        NSDictionary *frame=DY778LAProto(bytes), *response=frame;
        NSString *type=DY778LAProtoText(frame,7); NSData *payload=DY778LAProtoBytes(frame,8);
        BOOL wrapped=payload.length && (!type.length || [type isEqual:@"msg"]);
        if (webSocket && !wrapped) return nil;
        if (wrapped) response=DY778LAProto(DY778LAInflate(payload));
        if (!response) return nil;
        NSArray *entries=DY778LAArray(response[@1]);
        if (entries.count>1000) return nil;
        NSString *cursor=DY778LAProtoText(response,2), *ext=DY778LAProtoText(response,5);
        NSString *serverText=DY778LAProtoText(response,14); if (!serverText.length) serverText=DY778LAProtoText(response,10);
        if (!entries.count && !cursor.length && !ext.length && !serverText.length &&
            !(wrapped && ([DY778LAProtoInteger(response,9) isEqual:@"1"] || DY778LAProtoInteger(response,8).length))) return nil;
        NSUInteger budget=0;
        for (id entry in entries) {
            NSDictionary *m=DY778LAProto(entry);
            NSDictionary *message=LAEnvelopeMessage(DY778LAProtoText(m,1),DY778LAProtoBytes(m,2));
            budget+=[message[@"payload"] length]; if (budget>4*1024*1024) return nil;
            if (message) [messages addObject:message];
        }
        result[@"cursor"]=LAEnvelopeText(cursor,2048); result[@"internal_ext"]=LAEnvelopeText(ext,8192);
        NSURL *server=DY778LAWebSocketEndpoint(serverText); if (server) result[@"server"]=server;
        NSString *heartbeat=DY778LAProtoInteger(response,8); if (heartbeat.length) result[@"heartbeat"]=heartbeat;
        NSString *interval=DY778LAProtoInteger(response,3); if (interval.length) result[@"fetch_interval"]=interval;
        if (wrapped && [DY778LAProtoInteger(response,9) isEqual:@"1"]) {
            NSString *log=DY778LAProtoInteger(frame,2);
            if (log.length) { result[@"ack_log"]=log; result[@"ack_payload"]=DY778LAProtoBytes(response,5) ?: NSData.data; }
        }
    }
    result[@"messages"]=messages; return result;
}
