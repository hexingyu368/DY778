// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveGuestBrowser.h"
#import "DY778CredentialPage.h"
#import "DY778Core.h"
#import "DY778LiveGuestTransport.h"
#import "DY778LiveTools.h"

@interface DY778GuestBrowserController : DY778CredentialPage @end
@implementation DY778GuestBrowserController
- (void)readCandidate:(void (^)(NSDictionary *,NSString *))reply {
    if (DY778LiveToolsHasOpenRoom()) { reply(nil,@"请退出直播间后再更新游客 ttwid。"); return; }
    [self.web.configuration.websiteDataStore.httpCookieStore getAllCookies:^(NSArray *cookies) {
        BOOL rejected=NO;
        NSString *value=DY778GuestCookieCandidate(cookies,NSDate.date,&rejected);
        reply(value.length ? @{@"identity":value} : nil, rejected ? @"网页包含登录态，请返回后重新以游客身份打开。" : nil);
    }];
}
- (BOOL)storeCandidate:(NSDictionary *)candidate {
    if (DY778LiveToolsHasOpenRoom()) return NO;
    NSString *value=candidate[@"identity"];
    if (!value.length) return NO;
    DY778Set(@"liveTools.ttwid",value);
    return [value isEqual:DY778String(@"liveTools.ttwid")];
}
@end
void DY778PresentGuestBrowser(UIViewController *source) {
    if (DY778LiveToolsHasOpenRoom()) { DY778Toast(@"请退出直播间后再获取游客 ttwid"); return; }
    DY778GuestBrowserController *page=[DY778GuestBrowserController new];
    page.title=@"获取游客 ttwid"; page.startURL=[NSURL URLWithString:@"https://www.douyin.com/"];
    page.browserUserAgent=@"Mozilla/5.0 (iPhone; CPU iPhone OS 16_5 like Mac OS X) AppleWebKit/605.1.15 Version/16.5 Mobile/15E148 Safari/604.1";
    page.instructions=@"请保持游客状态。网页签发 ttwid 后会提示保存。";
    page.resultTitle=@"游客 ttwid 获取成功"; page.resultDetail=@"保存到本机，供直播隐身模式使用。";
    page.savedMessage=@"游客 ttwid 已保存"; DY778PresentController(source,page);
}
