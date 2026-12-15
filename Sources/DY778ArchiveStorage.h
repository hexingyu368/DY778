// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT NSURL *DY778ArchiveDirectory(NSString *component);
FOUNDATION_EXPORT NSURL *DY778PrepareArchiveDirectory(NSURL *support, NSString *component, NSError **error);
FOUNDATION_EXPORT NSString *DY778ArchiveMediaPath(NSString *path);
FOUNDATION_EXPORT NSUserDefaults *DY778CreatePreferences(void);
