// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

NSString *DY778ImportLiveEntryAsset(NSURL *source, NSString **errorMessage);
BOOL DY778IsLiveEntryAsset(NSString *token);
void DY778LoadLiveEntryAsset(NSString *token, void (^completion)(UIImage *poster));
void DY778DiscardLiveEntryAsset(NSString *token);

@interface DY778LiveEntryImageView : UIImageView
- (void)refreshPlayback;
@end
