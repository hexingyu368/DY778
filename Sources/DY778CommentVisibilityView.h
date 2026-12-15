// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>
@class UIWindow;
FOUNDATION_EXPORT void DY778ShowCommentVisibilityToast(NSString *message, UIWindow *window,
    BOOL (^isCurrent)(void), dispatch_block_t didShow);
FOUNDATION_EXPORT void DY778DismissStaleCommentVisibilityToast(void);
