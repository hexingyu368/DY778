// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

NSArray<NSDictionary *> *DY778FansLibraryEntries(NSString *account);
BOOL DY778FansLibrarySave(NSArray<NSDictionary *> *entries, NSString *account, NSError **error);
NSDictionary *DY778FansLibraryEnrichedEntry(NSDictionary *entry, NSString *account);
NSArray<NSDictionary *> *DY778FansLibraryNormalize(NSArray<NSDictionary *> *entries, NSError **error);

NSDictionary *DY778FansLibraryCachedProfile(NSDictionary *entry, NSString *account, NSError **error);
void DY778FansLibraryCacheProfile(NSDictionary *entry, NSString *account, NSDictionary *person, NSError *error);
