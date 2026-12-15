// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

FOUNDATION_EXPORT NSDictionary *DY778LAAudienceProfileFields(NSDictionary *rank, NSDictionary *user);
FOUNDATION_EXPORT NSString *DY778LAAudienceProfileRoute(NSDictionary *row);
FOUNDATION_EXPORT void DY778LAAudienceOpenProfile(NSDictionary *row, UIView *sheet,
    BOOL (^isCurrent)(void), void (^completed)(BOOL));
