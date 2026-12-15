// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveAnalysisCookies.h"

static BOOL LAMatchesDestination(NSHTTPCookie *cookie, NSURL *url) {
    NSString *domain=cookie.domain.lowercaseString, *host=url.host.lowercaseString;
    BOOL subdomains=[domain hasPrefix:@"."];
    if (subdomains) domain=[domain substringFromIndex:1];
    if (!domain.length || !([domain isEqual:@"douyin.com"] || [domain hasSuffix:@".douyin.com"] || [domain isEqual:@"amemv.com"] || [domain hasSuffix:@".amemv.com"])) return NO;
    if (![domain isEqual:host] && !(subdomains && [host hasSuffix:[@"." stringByAppendingString:domain]])) return NO;
    NSString *path=cookie.path.length ? cookie.path : @"/", *target=[NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO].percentEncodedPath;
    if (!target.length) target=@"/";
    if (![target hasPrefix:path]) return NO;
    return target.length==path.length || [path hasSuffix:@"/"] || [target characterAtIndex:path.length]=='/';
}

NSDictionary<NSString *, NSHTTPCookie *> *DY778LAMatchingCookies(NSArray *cookies, NSURL *destination) {
    if (![destination.scheme.lowercaseString isEqual:@"https"] || destination.user || destination.password ||
        (destination.port && destination.port.integerValue!=443) ||
        ![@[@"webcast.amemv.com",@"live.douyin.com",@"www.douyin.com",@"webcast100-ws-web-hl.douyin.com",@"webcast100-ws-web-lf.douyin.com",@"webcast100-ws-web-lq.douyin.com"] containsObject:destination.host.lowercaseString]) return @{};
    NSArray *names=@[@"ttwid"];
    NSMutableCharacterSet *invalid=[NSCharacterSet.controlCharacterSet mutableCopy];
    [invalid formUnionWithCharacterSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]; [invalid addCharactersInString:@";"];
    NSMutableDictionary *selected=[NSMutableDictionary new]; NSMutableSet *ambiguous=[NSMutableSet new];
    for (NSHTTPCookie *cookie in cookies) {
        if (![cookie isKindOfClass:NSHTTPCookie.class] || ![names containsObject:cookie.name] || !cookie.value.length || cookie.value.length>8192 ||
            (cookie.expiresDate && cookie.expiresDate.timeIntervalSinceNow<=0) || [cookie.value rangeOfCharacterFromSet:invalid].location!=NSNotFound ||
            !LAMatchesDestination(cookie,destination)) continue;
        NSHTTPCookie *old=selected[cookie.name];

        if (old && old.path.length>cookie.path.length) continue;
        if (old && old.path.length==cookie.path.length && ![old.value isEqual:cookie.value]) [ambiguous addObject:cookie.name];
        if (!old || cookie.path.length>old.path.length) [ambiguous removeObject:cookie.name];
        selected[cookie.name]=cookie;
    }
    [selected removeObjectsForKeys:ambiguous.allObjects]; return selected;
}

NSDictionary *DY778LACookieProperties(NSHTTPCookie *cookie) {
    NSMutableDictionary *properties=[@{NSHTTPCookieName:cookie.name,NSHTTPCookieValue:cookie.value,
        NSHTTPCookieDomain:cookie.domain,NSHTTPCookiePath:cookie.path ?: @"/"} mutableCopy];
    if (cookie.expiresDate) properties[NSHTTPCookieExpires]=cookie.expiresDate;
    if (cookie.secure) properties[NSHTTPCookieSecure]=@"TRUE";
    if (cookie.HTTPOnly) properties[@"HttpOnly"]=@"TRUE";
    return properties;
}
