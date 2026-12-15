#import <Foundation/Foundation.h>
FOUNDATION_EXPORT NSDictionary *DY778DrawReminderRecord(NSDictionary *record, NSTimeInterval now);
FOUNDATION_EXPORT NSString *DY778DrawReminderKey(NSDictionary *record);
FOUNDATION_EXPORT BOOL DY778DrawReminderDue(NSDictionary *record, NSString *account, NSTimeInterval now);
FOUNDATION_EXPORT BOOL DY778DrawReminderParseSeconds(NSString *text, NSInteger *seconds);
FOUNDATION_EXPORT NSInteger DY778DrawReminderSeconds(id value);
FOUNDATION_EXPORT BOOL DY778DrawReminderDueWithLead(NSDictionary *record, NSString *account, NSTimeInterval now, id seconds);
FOUNDATION_EXPORT NSString *DY778DrawReminderRoute(NSDictionary *record);
