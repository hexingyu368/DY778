// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveAnalysisViews.h"

@interface DY778LAPKPage : DY778LAPage
@property(nonatomic,copy) NSDictionary *anchor;
@property(nonatomic,copy) BOOL (^contextValid)(void);
@property(nonatomic,copy) NSDictionary *knownProfiles;

@property(nonatomic,copy) BOOL (^joinRoom)(NSString *sec,void (^reply)(NSDictionary *row));
- (void)stop;
@end
