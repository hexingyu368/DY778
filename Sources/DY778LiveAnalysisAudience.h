// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
@class DY778LAGiftLedger;
DY778LAGiftLedger *DY778LARoomGifts(UIView *sheet, NSString *room);
void DY778LAInstallAudienceHooks(void);

NSDictionary *DY778LAAudienceContext(UIView *sheet, NSString *expectedRoom);

NSDictionary *DY778LAAudienceContextForWindow(UIWindow *window, NSString *expectedRoom);
