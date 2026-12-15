// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
NSArray *DY778ShareFilterMenuRows(NSArray *rows, NSArray<NSString *> *hiddenTitles, BOOL parserEnabled);

NSArray *DY778ShareArrangeMenuRows(NSArray *rows, NSArray<NSString *> *order, id parserItem);

BOOL DY778ShareSameItems(NSArray *left,NSArray *right);
BOOL DY778ShareSameRows(NSArray *left,NSArray *right);

NSArray *DY778ShareBaseMenuRows(NSArray *incoming, NSArray *previous, NSArray *original, id parserItem);

NSArray *DY778ShareLegacyMenuRows(NSArray *rows, NSArray<NSString *> *hidden, NSArray<NSString *> *order, id parserItem);
