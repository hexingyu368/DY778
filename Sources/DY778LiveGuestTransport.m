// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveGuestTransport.h"
#import "DY778LiveGuestPolicy.h"

NSString *DY778LiveGuestNormalizeTTWID(NSString *input) {
    if (![input isKindOfClass:NSString.class]) return nil;
    NSString *value=[input stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([value hasPrefix:@"ttwid="]) value=[value substringFromIndex:6];

    if ([value hasSuffix:@";"]) value=[value substringToIndex:value.length-1];
    if ([value containsString:@"ttwid="] || [value containsString:@"sessionid="] ||
        !DY778GuestTTWIDValid(value.UTF8String)) return nil;
    return value;
}

NSString *DY778GuestCookieCandidate(NSArray<NSHTTPCookie *> *cookies, NSDate *now, BOOL *rejected) {
    if (rejected) *rejected=NO;
    NSString *candidate=nil;
    NSArray *accountNames=@[@"sessionid",@"sessionid_ss",@"sid_tt",@"sid_guard",@"uid_tt",@"uid_tt_ss",@"sid_ucp_v1",@"ssid_ucp_v1"];
    for (NSHTTPCookie *cookie in cookies) {
        if (![cookie isKindOfClass:NSHTTPCookie.class]) continue;
        NSString *domain=[cookie.domain hasPrefix:@"."] ? [cookie.domain substringFromIndex:1] : cookie.domain;
        if (!DY778GuestHostMatches(domain.lowercaseString.UTF8String,"douyin.com")) continue;
        if (cookie.expiresDate && [cookie.expiresDate compare:now ?: NSDate.date]!=NSOrderedDescending) continue;
        BOOL invalid=[accountNames containsObject:cookie.name.lowercaseString] && cookie.value.length;
        if ([cookie.name isEqualToString:@"ttwid"]) {
            NSString *value=DY778LiveGuestNormalizeTTWID(cookie.value);
            invalid=invalid || !value.length || (candidate && ![candidate isEqualToString:value]);
            if (value.length) candidate=value;
        }
        if (invalid) { if (rejected) *rejected=YES; return nil; }
    }
    return candidate;
}

NSURL *DY778GuestURL(id value) {
    if ([value isKindOfClass:NSURL.class]) return value;
    if ([value isKindOfClass:NSString.class]) return [NSURL URLWithString:value];
    return nil;
}
NSString *DY778GuestRequestRoomID(id value, id params) {
    if ([params isKindOfClass:NSDictionary.class]) {
        for (NSString *key in @[@"room_id",@"roomID",@"room_id_str"]) {
            id room=[params objectForKey:key];
            NSString *text=[room isKindOfClass:NSString.class] ? room :
                ([room isKindOfClass:NSNumber.class] ? [room stringValue] : nil);
            if (text.length && ![text isEqualToString:@"0"]) return text;
        }
    }
    NSURL *url=DY778GuestURL(value);
    NSURLComponents *components=url ? [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO] : nil;
    for (NSURLQueryItem *item in components.queryItems)
        if ([item.name isEqualToString:@"room_id"] && item.value.length && ![item.value isEqualToString:@"0"]) return item.value;
    return nil;
}
BOOL DY778GuestEndpoint(id value) {
    NSURL *url=DY778GuestURL(value);
    return ([url.scheme.lowercaseString isEqual:@"https"] || [url.scheme.lowercaseString isEqual:@"http"]) &&
        DY778GuestLiveEndpoint(url.host.lowercaseString.UTF8String,url.path.lowercaseString.UTF8String);
}
NSDictionary *DY778GuestHeaders(id headers, NSString *cookie) {
    NSMutableDictionary *result=[NSMutableDictionary dictionary];
    if ([headers isKindOfClass:NSDictionary.class]) {
        for (id key in headers) {
            if (![key isKindOfClass:NSString.class] || DY778GuestSecretField([key lowercaseString].UTF8String) ||
                [key caseInsensitiveCompare:@"Content-Length"]==NSOrderedSame) continue;
            [result setObject:[headers objectForKey:key] forKey:key];
        }
    }
    [result setObject:cookie ?: @"" forKey:@"Cookie"];
    return result;
}
id DY778GuestParams(id params) {
    if (![params isKindOfClass:NSDictionary.class]) return params;
    NSMutableDictionary *result=[params mutableCopy];
    for (id key in params) {
        if (![key isKindOfClass:NSString.class]) continue;
        NSString *lower=[key lowercaseString];
        if (DY778GuestSecretField(lower.UTF8String)) [result removeObjectForKey:key];
        else if ([lower isEqualToString:@"is_login"] || [lower isEqualToString:@"islogin"])
            [result setObject:@0 forKey:key];
        else if ([lower isEqualToString:@"current_user_id"] || [lower isEqualToString:@"current_uid"])
            [result setObject:@"0" forKey:key];
    }
    return result;
}
static BOOL DY778GuestViewerURL(id value) {
    NSString *path=DY778GuestURL(value).path.lowercaseString;
    return [path hasPrefix:@"/webcast/im/"] || DY778GuestRoomOnlyEndpoint(path.UTF8String);
}
id DY778GuestRequestParams(id params, id value) {
    id cleaned=DY778GuestParams(params);
    if (!DY778GuestViewerURL(value) || ![cleaned isKindOfClass:NSDictionary.class]) return cleaned;
    NSMutableDictionary *result=[cleaned mutableCopy];
    for (id key in cleaned) {
        if (![key isKindOfClass:NSString.class]) continue;
        NSString *lower=[key lowercaseString];
        if ([@[@"user_id",@"user_unique_id",@"uid"] containsObject:lower]) [result setObject:@"0" forKey:key];
        else if ([lower isEqualToString:@"sec_user_id"]) [result setObject:@"" forKey:key];
    }
    return result;
}
static NSString *DY778GuestEncodedParams(NSString *query, BOOL message) {
    NSMutableArray *pairs=[NSMutableArray array];
    for (NSString *pair in [query componentsSeparatedByString:@"&"]) {
        NSString *rawKey=[pair componentsSeparatedByString:@"="].firstObject;
        NSString *key=rawKey.stringByRemovingPercentEncoding.lowercaseString ?: @"";
        if (DY778GuestSecretField(key.UTF8String)) continue;
        if ([@[@"is_login",@"islogin",@"current_user_id",@"current_uid"] containsObject:key] ||
            (message && [@[@"user_id",@"user_unique_id",@"uid"] containsObject:key]))
            [pairs addObject:[rawKey stringByAppendingString:@"=0"]];
        else if (message && [key isEqualToString:@"sec_user_id"]) [pairs addObject:[rawKey stringByAppendingString:@"="]];
        else [pairs addObject:pair];
    }
    return [pairs componentsJoinedByString:@"&"];
}
id DY778GuestCleanURL(id value) {
    NSURL *url=DY778GuestURL(value);
    if (!url) return value;
    NSString *raw=[value isKindOfClass:NSURL.class] ? [value absoluteString] : value;
    NSString *clean=raw;
    BOOL message=DY778GuestViewerURL(value);

    NSRange fragment=[raw rangeOfString:@"#"];
    NSUInteger end=fragment.location==NSNotFound ? raw.length : fragment.location;
    NSRange question=[raw rangeOfString:@"?" options:0 range:NSMakeRange(0,end)];
    if (question.location!=NSNotFound) {
        NSString *query=[raw substringWithRange:NSMakeRange(question.location+1,end-question.location-1)];
        NSString *queryClean=DY778GuestEncodedParams(query,message);
        if (![query isEqualToString:queryClean]) clean=[NSString stringWithFormat:@"%@?%@%@",
            [raw substringToIndex:question.location],queryClean,[raw substringFromIndex:end]];
    }
    if (url.user.length || url.password.length) {
        NSRange scheme=[clean rangeOfString:@"://"];
        if (scheme.location!=NSNotFound) {
            NSUInteger start=NSMaxRange(scheme);
            NSRange authorityEnd=[clean rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"/?#"]
                options:0 range:NSMakeRange(start,clean.length-start)];
            NSUInteger stop=authorityEnd.location==NSNotFound ? clean.length : authorityEnd.location;
            NSRange at=[clean rangeOfString:@"@" options:NSBackwardsSearch range:NSMakeRange(start,stop-start)];
            if (at.location!=NSNotFound) clean=[clean stringByReplacingCharactersInRange:NSMakeRange(start,NSMaxRange(at)-start) withString:@""];
        }
    }
    if ([raw isEqualToString:clean]) return value;
    return [value isKindOfClass:NSURL.class] ? (id)[NSURL URLWithString:clean] : (id)clean;
}

static id DY778GuestBody(id body, id headers, id url) {
    if (![body isKindOfClass:NSData.class] || ![body length] || [body length]>1024*1024) return body;
    NSString *contentType=@"";
    for (id key in [headers isKindOfClass:NSDictionary.class] ? headers : @{}) {
        if ([key isKindOfClass:NSString.class] && [key caseInsensitiveCompare:@"Content-Type"]==NSOrderedSame) {
            id value=[headers objectForKey:key];
            contentType=[value isKindOfClass:NSString.class] ? [value lowercaseString] : @"";
        }
    }
    if ([contentType containsString:@"application/json"]) {
        id json=[NSJSONSerialization JSONObjectWithData:body options:0 error:NULL];
        if ([json isKindOfClass:NSDictionary.class]) {
            NSDictionary *clean=DY778GuestRequestParams(json,url);
            if ([clean isEqual:json]) return body;
            return [NSJSONSerialization dataWithJSONObject:clean options:0 error:NULL] ?: body;
        }
    } else if ([contentType containsString:@"application/x-www-form-urlencoded"]) {
        NSString *text=[[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding];
        if (!text) return body;

        NSString *clean=DY778GuestEncodedParams(text,DY778GuestViewerURL(url));
        return [text isEqualToString:clean] ? body : [clean dataUsingEncoding:NSUTF8StringEncoding];
    }
    return body;
}
id DY778GuestCleanBody(id body, id headers) { return DY778GuestBody(body,headers,nil); }
id DY778GuestRequestBody(id body, id headers, id url) { return DY778GuestBody(body,headers,url); }
