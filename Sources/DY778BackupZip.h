// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

BOOL DY778BackupZipWrite(NSDictionary<NSString *,NSURL *> *files,NSURL *output,NSError **error);
NSDictionary<NSString *,NSData *> *DY778BackupZipRead(NSURL *file,NSError **error);
NSString *DY778BackupDigest(NSData *data);
BOOL DY778BackupRelativePath(NSString *path);
