#import <UIKit/UIKit.h>

@interface DY778LAGiftDetailView : UIView
@property(nonatomic,copy) dispatch_block_t close;
- (void)updateDetails:(NSDictionary *)details;
@end
