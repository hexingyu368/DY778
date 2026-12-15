// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

FOUNDATION_EXPORT NSAttributedString *DY778CommentStylePreview(NSString *sample, NSArray *rules, BOOL enabled);
FOUNDATION_EXPORT void DY778PresentCommentSymbolEditor(UIViewController *source, NSUInteger index);
FOUNDATION_EXPORT NSAttributedString *DY778CommentPresetStylePreview(NSString *sample, NSInteger type, NSString *pattern);
FOUNDATION_EXPORT void DY778PresentCommentPresetTypePicker(UIViewController *source);

FOUNDATION_EXPORT void DY778PresentCommentSortAppearanceEditor(UIViewController *source);
