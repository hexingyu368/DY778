// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
NSArray<NSDictionary *> *DY778FansVisibleRelations(NSArray *rows);
NSArray<NSDictionary *> *DY778FansFilterLibrary(NSArray *entries, NSString *query);
NSString *DY778FansRelationBadgeText(NSDictionary *row);
NSString *DY778FansRelationMemberText(NSDictionary *row);
NSString *DY778FansRelationIdentity(NSDictionary *row);
NSArray<NSDictionary *> *DY778FansBatchInputs(NSString *text, NSError **error);
BOOL DY778FansEntryDuplicate(NSArray *entries, NSDictionary *candidate);

FOUNDATION_EXPORT NSArray<NSDictionary *> *DY778FansLibrarySelection(NSArray *entries);

NSArray<NSDictionary *> *DY778FansBatchInputsWithMode(NSString *text, NSInteger mode, NSError **error);
