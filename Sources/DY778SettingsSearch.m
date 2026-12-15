// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778SettingsSearch.h"
static NSString *DSNormalize(NSString *s) {
    if (![s isKindOfClass:NSString.class]) return @"";
    NSMutableString *result=[NSMutableString new];
    s=s.decomposedStringWithCanonicalMapping;
    for (NSUInteger i=0;i<s.length;i++) {
        unichar c=[s characterAtIndex:i]; if (c>=0xFF01 && c<=0xFF5E) c-=0xFEE0;
        if ([NSCharacterSet.alphanumericCharacterSet characterIsMember:c]) [result appendFormat:@"%C",c];
    }
    return result.lowercaseString;
}
NSInteger DY778SettingsSearchScore(NSString *query,NSDictionary *row) {
    NSString *q=DSNormalize(query),*title=DSNormalize([row objectForKey:@"name"] ?: [row objectForKey:@"title"]); if (!q.length || q.length>128) return 0;
    if ([title isEqual:q]) return 1000;
    if ([title containsString:q]) return 800;
    if ([DSNormalize([row objectForKey:@"path"]) containsString:q]) return 500;
    if ([DSNormalize([row objectForKey:@"subtitle"]) containsString:q]) return 200;
    if (q.length<2) return 0;
    NSUInteger cursor=0;
    for (NSUInteger i=0;i<title.length && cursor<q.length;i++) if ([title characterAtIndex:i]==[q characterAtIndex:cursor]) cursor++;
    return cursor==q.length ? 100 : 0;
}
