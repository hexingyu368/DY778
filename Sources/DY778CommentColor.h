// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

FOUNDATION_EXPORT void DY778InstallCommentColor(void);

FOUNDATION_EXPORT NSArray<NSDictionary *> *DY778CommentDefaultSymbols(void);
FOUNDATION_EXPORT NSArray<NSDictionary *> *DY778CommentStyles(void);
FOUNDATION_EXPORT NSDictionary *DY778CommentStyleForType(NSInteger type);
FOUNDATION_EXPORT NSDictionary *DY778CommentSuggestedSymbolRule(NSArray *rules);
FOUNDATION_EXPORT NSString *DY778CommentSymbolValidation(id rules);
FOUNDATION_EXPORT NSArray<NSDictionary *> *DY778CommentSymbolRules(id configured);
FOUNDATION_EXPORT NSDictionary *DY778CommentSymbolPreview(NSString *text, NSArray *rules);
FOUNDATION_EXPORT id DY778CommentSymbolParameters(id parameters, NSArray *rules, BOOL hasMedia);
FOUNDATION_EXPORT NSArray<NSDictionary *> *DY778CommentPresetPatterns(void);
FOUNDATION_EXPORT NSDictionary *DY778CommentPresetPreview(NSString *text, NSInteger type, NSString *pattern);
FOUNDATION_EXPORT id DY778CommentPresetParameters(id parameters, NSInteger type, NSString *pattern, BOOL hasMedia);
