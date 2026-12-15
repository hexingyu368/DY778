#import <UIKit/UIKit.h>

NSArray<NSString *> *DY778CommentToolbarOrder(void);
NSArray<NSString *> *DY778CommentToolbarHidden(void);
NSString *DY778CommentToolbarTitle(NSString *identifier);
void DY778LayoutAICommentToolbar(UIView *middle, UIButton *aiButton);
void DY778RestoreAICommentToolbar(UIView *middle);
BOOL DY778CommentToolbarHidesAvailableSend(UIControl *send);
