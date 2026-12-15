// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
FOUNDATION_EXPORT NSString *DY778LiveGuestNormalizeTTWID(NSString *input);

FOUNDATION_EXPORT NSString *DY778GuestCookieCandidate(NSArray<NSHTTPCookie *> *cookies, NSDate *now, BOOL *rejected);
FOUNDATION_EXPORT NSURL *DY778GuestURL(id value);
FOUNDATION_EXPORT BOOL DY778GuestEndpoint(id value);
NSString *DY778GuestRequestRoomID(id value, id params);
FOUNDATION_EXPORT NSDictionary *DY778GuestHeaders(id headers, NSString *cookie);
FOUNDATION_EXPORT id DY778GuestParams(id params);
FOUNDATION_EXPORT id DY778GuestCleanURL(id value);
FOUNDATION_EXPORT id DY778GuestCleanBody(id body, id headers);

FOUNDATION_EXPORT id DY778GuestRequestParams(id params, id url);
FOUNDATION_EXPORT id DY778GuestRequestBody(id body, id headers, id url);
