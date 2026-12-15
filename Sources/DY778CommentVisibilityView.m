// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778CommentVisibilityView.h"
#import "DY778Core.h"
#import "DY778ToastPreferences.h"

static BOOL (^DY778LastCommentToastCurrent)(void);
void DY778DismissStaleCommentVisibilityToast(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (DY778LastCommentToastCurrent && !DY778LastCommentToastCurrent()) {
            DY778LastCommentToastCurrent = nil;
            DY778DismissToast(@"commentVisibility");
        }
    });
}
void DY778ShowCommentVisibilityToast(NSString *message, UIWindow *window, BOOL (^isCurrent)(void), dispatch_block_t didShow) {
    if (!window || !message.length || !isCurrent || !isCurrent()) return;
    DY778LastCommentToastCurrent = [isCurrent copy];
    DY778ShowToastInWindow(@"commentVisibility", message, window, isCurrent, ^{
        if (didShow && isCurrent() && DY778ToastEnabledForChannel(@"commentVisibility", message)) didShow();
    });
}
