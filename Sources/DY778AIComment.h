// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

void DY778InstallAIComment(void);
void DY778EditAICommentSetting(UIViewController *source,NSString *key,dispatch_block_t updated);
NSString *DY778AISettingSummary(NSString *key);
NSURL *DY778AIEndpoint(NSString *base);
void DY778AIFetchModels(NSURL *endpoint, NSString *key, void (^completion)(NSArray<NSString *> *models, NSString *error));
void DY778AIFetchBalance(NSURL *endpoint, NSString *key, void (^completion)(NSString *balance, NSString *error));
NSDictionary *DY778AIRequestBody(NSString *model,NSString *persona,NSString *caption,NSArray *media,NSString *previous);
NSDictionary *DY778AIRequestBodyWithEffort(NSString *model,NSString *persona,NSString *caption,NSArray *media,NSString *previous,NSString *effort);
NSString *DY778AIReply(id response);
NSString *DY778AIKey(NSURL *endpoint);
BOOL DY778AIStoreKey(NSURL *endpoint,NSString *key);

void DY778AIReadService(NSURL *url, NSString *key, NSUInteger limit, void (^completion)(id json, NSInteger status, NSError *error));

@interface DY778AIAnalysis : NSObject
- (void)prepareVideo:(NSURL *)video remote:(NSURL *)remote photos:(NSArray<NSURL *> *)photos mode:(NSString *)mode
          completion:(void (^)(NSArray *parts))completion;
- (void)request:(NSURL *)endpoint key:(NSString *)key body:(NSDictionary *)body
     completion:(void (^)(NSString *comment,NSString *error))completion;
- (void)cancel;
@end
