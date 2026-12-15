// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

static inline void DY778ShareApplyMediaHeaders(NSMutableURLRequest *request) {
    NSOperatingSystemVersion version=NSProcessInfo.processInfo.operatingSystemVersion;
    NSString *os=[NSString stringWithFormat:@"%ld_%ld",(long)version.majorVersion,(long)version.minorVersion];
    NSString *agent=[NSString stringWithFormat:@"Mozilla/5.0 (iPhone; CPU iPhone OS %@ like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/%ld.0 Mobile/15E148 Safari/604.1",os,(long)version.majorVersion];
    [request setValue:agent forHTTPHeaderField:@"User-Agent"];
    [request setValue:@"https://www.douyin.com/" forHTTPHeaderField:@"Referer"];
    [request setValue:@"*/*" forHTTPHeaderField:@"Accept"];
    [request setValue:@"identity" forHTTPHeaderField:@"Accept-Encoding"];
    request.HTTPShouldHandleCookies=NO;
    request.networkServiceType=NSURLNetworkServiceTypeResponsiveData;
}
