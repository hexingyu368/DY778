// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

#define DY778_LIVE_TOOLS_MAX_TEXT 120
#define DY778_LIVE_TOOLS_MAX_PRESETS 50

typedef NS_ENUM(NSUInteger, DY778LiveSendMode) {
    DY778LiveSendSingle, DY778LiveSendOrdered, DY778LiveSendRandom
};
FOUNDATION_EXPORT NSUInteger DY778LiveToolsNextIndex(DY778LiveSendMode mode, NSUInteger count, NSUInteger previous, NSUInteger draw);

FOUNDATION_EXPORT NSUInteger DY778LiveToolsTextLength(NSString *text);
FOUNDATION_EXPORT NSString *DY778LiveToolsLimitText(NSString *text);
FOUNDATION_EXPORT NSString *DY778LiveToolsNormalizeText(id value);
FOUNDATION_EXPORT NSArray<NSString *> *DY778LiveToolsRestorePresets(id stored, id legacyText, BOOL migrated);
