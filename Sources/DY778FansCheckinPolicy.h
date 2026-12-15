// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
NSString *DY778FCDay(NSDate *date);
BOOL DY778FCObserveURL(id url);
BOOL DY778FCSubmission(id url,NSString *method);
NSDictionary *DY778FCParameters(id url,id raw);
NSDictionary *DY778FCBody(id raw);
NSArray<NSDictionary *> *DY778FCRoster(id body);
NSDictionary *DY778FCState(id body);
BOOL DY778FCSucceeded(id body);
NSDictionary *DY778FCTemplate(id url,NSString *method,NSDictionary *parameters,id body,NSDate *date);
NSDictionary *DY778FCRequest(NSDictionary *protocol,NSString *anchor,NSDate *date);
NSArray<NSString *> *DY778FCDue(NSDictionary *plan,NSDate *date,BOOL active);

NSDictionary *DY778FCBusinessBody(id body);
NSDictionary *DY778FCOfficialProtocol(NSString *anchor);
NSDictionary *DY778FCCalendarRequest(NSString *anchor,NSDate *date);
NSDictionary *DY778FCCalendarState(id body,NSString *anchor,NSDate *date);
NSDictionary *DY778FCFreeContext(id schema);

NSDictionary *DY778FCManagementPage(id body);
NSArray *DY778FCVisibleMembers(NSArray *entries,NSArray *selected,NSString *query);
NSString *DY778FCMemberDisplayDetail(NSDictionary *entry);
BOOL DY778FCRosterURL(id url);
