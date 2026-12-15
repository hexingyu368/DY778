// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
BOOL DY778BackupAccountID(id value);
BOOL DY778BackupPreferenceAllowed(NSString *key);
NSDictionary *DY778BackupFilteredPreferences(NSDictionary *values);
BOOL DY778BackupValidatePreferences(id values,NSError **error);
BOOL DY778BackupEntryAllowed(NSString *name);
BOOL DY778BackupValidateIconFiles(NSDictionary *preferences,NSDictionary *fileSizes,NSError **error);
NSDictionary *DY778BackupMergePreferences(NSDictionary *current,NSDictionary *incoming);
BOOL DY778BackupDatabaseSnapshot(NSURL *source,NSURL *destination,NSError **error);
BOOL DY778BackupDatabaseMerge(NSURL *current,NSURL *incoming,NSURL *destination,BOOL recall,NSSet *replaceAccounts,NSError **error);
NSArray *DY778BackupDatabaseAccounts(NSURL *source,BOOL recall,NSError **error);

NSDictionary *DY778BackupValidateManifest(NSDictionary *items,NSDictionary *defaults,NSError **error);
