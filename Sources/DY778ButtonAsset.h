// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

NSString *DY778SortButtonAssetKey(UIUserInterfaceStyle style);
void DY778SetButtonAsset(NSString *key, NSString *token);
void DY778ApplyButtonAsset(UIButton *button, NSString *key);
void DY778ChooseButtonAsset(UIViewController *source, NSString *key, BOOL fromFiles, dispatch_block_t changed);
