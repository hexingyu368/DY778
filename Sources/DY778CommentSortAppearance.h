// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

FOUNDATION_EXPORT UIButton *DY778CreateCommentSortButton(void);
FOUNDATION_EXPORT void DY778ApplyCommentSortAppearance(UIButton *button, NSString *mode);
FOUNDATION_EXPORT UIImage *DY778CommentSortSymbol(NSString *name);
FOUNDATION_EXPORT UIImage *DY778CommentSortIcon(void);
FOUNDATION_EXPORT BOOL DY778CommentSortSaveIconData(NSData *data, NSError **error);
FOUNDATION_EXPORT void DY778CommentSortResetIcon(void);
FOUNDATION_EXPORT void DY778CommentSortInvalidateAppearance(void);

FOUNDATION_EXPORT UIImage *DY778CommentSortIconForStyle(UIUserInterfaceStyle style);
FOUNDATION_EXPORT BOOL DY778CommentSortHasCustomIconForStyle(UIUserInterfaceStyle style);
FOUNDATION_EXPORT UIImage *DY778CommentSortDecodeCropSource(NSData *data);
FOUNDATION_EXPORT BOOL DY778CommentSortSaveIconDataForStyle(NSData *data, UIUserInterfaceStyle style, NSError **error);
FOUNDATION_EXPORT BOOL DY778CommentSortTransparentForStyle(UIUserInterfaceStyle style);
FOUNDATION_EXPORT void DY778CommentSortSetTransparentForStyle(BOOL transparent, UIUserInterfaceStyle style);
FOUNDATION_EXPORT void DY778CommentSortResetAppearanceForStyle(UIUserInterfaceStyle style);
FOUNDATION_EXPORT void DY778CommentSortResetAllAppearance(void);
