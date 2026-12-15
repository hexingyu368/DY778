// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778ShareLegacyMenu.h"
#import "DY778ShareMenuPolicy.h"
#import "DY778Core.h"
#import <objc/runtime.h>
#import <objc/message.h>

@interface NSObject (DY778LegacyShareItemInit)
- (instancetype)initWithType:(id)type;
@end

static char SLLBaseKey,SLLFilteredKey,SLLParserKey,SLLMarkerKey,SLLPreparingKey;
static NSHashTable *SLLPanels;
static NSMutableSet *SLLHooks;
static void (^SLLOpen)(UIViewController *,id);
static id SLLRead(id object,NSString *key) {
    @try { return [object valueForKey:key]; } @catch (__unused NSException *exception) { return nil; }
}
static BOOL SLLMethod(Class cls,SEL selector,const char *result,NSArray<NSString *> *arguments) {
    Method method=cls ? class_getInstanceMethod(cls,selector) : NULL;
    if (!method || method_getNumberOfArguments(method)!=arguments.count+2) return NO;
    char type[96]={0}; method_getReturnType(method,type,sizeof(type)); if (strcmp(type,result)) return NO;
    for (NSUInteger i=0;i<arguments.count;i++) {
        method_getArgumentType(method,(unsigned)i+2,type,sizeof(type));
        if (type[0]=='@' && [arguments[i] isEqual:@"@"]) continue;
        if (strcmp(type,arguments[i].UTF8String)) return NO;
    }
    return YES;
}
static id SLLParser(id panel,NSArray *rows,BOOL *styleChanged) {
    id item=objc_getAssociatedObject(panel,&SLLParserKey);
    if (!item) {
        Class cls=NSClassFromString(@"AWEShareItem");
        if (!SLLMethod(cls,@selector(initWithType:),"@",@[@"@"])) return nil;
        @try {
            item=[(id)[cls alloc] initWithType:@"dy778_parse_work"];
            [item setValue:@"解析作品" forKey:@"title"];
            UIImage *icon=[UIImage systemImageNamed:@"sparkles"];
            [item setValue:icon forKey:@"image"]; [item setValue:icon forKey:@"smallImage"];
            [item setValue:@YES forKey:@"enabled"];
        } @catch (__unused NSException *exception) { return nil; }
        if (!item) return nil;
        objc_setAssociatedObject(item,&SLLMarkerKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(panel,&SLLParserKey,item,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    id neighbor=nil;
    for (NSArray *row in [rows reverseObjectEnumerator]) {
        for (id candidate in row) if (candidate!=item) { neighbor=candidate; break; }
        if (neighbor) break;
    }

    for (NSString *key in @[@"style",@"titleFontSize",@"titleHeight",@"itemTitleFont",@"itemTitleColor",@"itemImageHeight",@"imageBgColor"]) {
        id value=SLLRead(neighbor,key); if (!value || [value isEqual:SLLRead(item,key)]) continue;
        @try { [item setValue:value forKey:key]; if (styleChanged) *styleChanged=YES; } @catch (__unused NSException *exception) {}
    }
    return item;
}
static NSArray *SLLHidden(NSDictionary *rules) {
    if ([rules[@"hiddenTitles"] isKindOfClass:NSArray.class]) return rules[@"hiddenTitles"];
    if (!DY778Bool(@"shareParser.hideEnabled")) return @[];
    NSMutableArray *result=[NSMutableArray new];
    for (NSString *line in [DY778String(@"shareParser.hiddenTitles") componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *title=[line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (title.length) [result addObject:title];
    }
    return result;
}
static void SLLPrepareBody(id panel,BOOL syncViews) {
    id model=SLLRead(panel,@"viewModel"); if (!model) return;
    NSArray *first=SLLRead(model,@"firstRowItems"),*second=SLLRead(model,@"secondRowItems");
    NSArray *current=@[[first isKindOfClass:NSArray.class] ? first : @[],[second isKindOfClass:NSArray.class] ? second : @[]];
    id parser=objc_getAssociatedObject(panel,&SLLParserKey);
    NSArray *base=DY778ShareBaseMenuRows(current,objc_getAssociatedObject(panel,&SLLFilteredKey),
        objc_getAssociatedObject(panel,&SLLBaseKey),parser);
    NSDictionary *rules=[DY778Preferences() dictionaryForKey:@"shareParser.rulesV2"];
    NSArray *order=[rules[@"order"] isKindOfClass:NSArray.class] ? rules[@"order"] : @[];
    BOOL styleChanged=NO;
    parser=DY778Bool(@"shareParser.showParserButton") && [SLLHooks containsObject:@"select"] ? SLLParser(panel,base,&styleChanged) : nil;
    NSArray *filtered=DY778ShareLegacyMenuRows(base,SLLHidden(rules),order,parser);
    @try {
        if (!DY778ShareSameItems(current[0],filtered[0])) [model setValue:filtered[0] forKey:@"firstRowItems"];
        if (!DY778ShareSameItems(current[1],filtered[1])) [model setValue:filtered[1] forKey:@"secondRowItems"];
    } @catch (__unused NSException *exception) { return; }
    objc_setAssociatedObject(panel,&SLLBaseKey,base,OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(panel,&SLLFilteredKey,filtered,OBJC_ASSOCIATION_COPY_NONATOMIC);
    [SLLPanels addObject:panel];
    if (!syncViews) return;
    BOOL changed=NO;
    for (NSUInteger i=0;i<2;i++) {

        Ivar ivar=class_getInstanceVariable(object_getClass(panel),i ? "_secondRowView" : "_firstRowView");
        id row=ivar && ivar_getTypeEncoding(ivar)[0]=='@' ? object_getIvar(panel,ivar) : nil;
        if (![row isKindOfClass:UICollectionView.class]) continue;
        BOOL different=!DY778ShareSameItems(SLLRead(row,@"items"),filtered[i]);
        BOOL hide=[filtered[i] count]==0;
        BOOL repaint=styleChanged && parser && [filtered[i] indexOfObjectIdenticalTo:parser]!=NSNotFound;
        if (!different && !repaint && ((UIView *)row).hidden==hide) continue;
        [UIView performWithoutAnimation:^{
            if (different) {
                @try { [row setValue:filtered[i] forKey:@"items"]; } @catch (__unused NSException *exception) { return; }
            }
            if (different || repaint) [(UICollectionView *)row reloadData];
            if (((UIView *)row).hidden!=hide) ((UIView *)row).hidden=hide;
        }];
        changed=YES;
    }
    if (!changed) return;
    UIView *view=[panel isKindOfClass:UIViewController.class] ? ((UIViewController *)panel).viewIfLoaded : nil;
    [view setNeedsLayout];
}
static void SLLPrepare(id panel,BOOL syncViews) {
    if (objc_getAssociatedObject(panel,&SLLPreparingKey)) return;
    objc_setAssociatedObject(panel,&SLLPreparingKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try { SLLPrepareBody(panel,syncViews); }
    @finally { objc_setAssociatedObject(panel,&SLLPreparingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
}
static BOOL SLLSelect(id row,NSIndexPath *path) {
    NSArray *items=SLLRead(row,@"items");
    if (![path isKindOfClass:NSIndexPath.class] || path.section!=0 || path.item<0 ||
        ![items isKindOfClass:NSArray.class] || (NSUInteger)path.item>=items.count || !objc_getAssociatedObject(items[path.item],&SLLMarkerKey)) return NO;

    id panel=SLLRead(row,@"hostView");
    if (!DY778Bool(@"shareParser.showParserButton") || ![panel isKindOfClass:NSClassFromString(@"AWESharePanelController")] || !SLLOpen) return YES;
    id model=SLLRead(panel,@"viewModel"),context=SLLRead(model,@"context");
    if (!SLLRead(context,@"aweme") && !SLLRead(context,@"awemeInfo")) context=model;
    SLLOpen(panel,context); return YES;
}
void DY778ShareLegacyRefresh(void) {
    for (UIViewController *panel in SLLPanels.allObjects)
        if (panel.viewIfLoaded.window && !panel.isBeingDismissed) SLLPrepare(panel,YES);
}
void DY778ShareLegacyInstall(void (^openParser)(UIViewController *,id)) {
    SLLOpen=[openParser copy];
    if (!SLLPanels) SLLPanels=[NSHashTable weakObjectsHashTable];
    if (!SLLHooks) SLLHooks=[NSMutableSet new];
    Class rowClass=NSClassFromString(@"AWEShareRowView");
    SEL select=NSSelectorFromString(@"collectionView:didSelectItemAtIndexPath:");
    if (![SLLHooks containsObject:@"select"] && SLLMethod(rowClass,select,"v",@[@"@",@"@"])) {
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id row,id collection,NSIndexPath *path){
            if (collection==row && SLLSelect(row,path)) return;
            ((void(*)(id,SEL,id,id))original)(row,select,collection,path);
        });
        if (DY778Hook(rowClass,select,replacement,&original)) [SLLHooks addObject:@"select"];
        else imp_removeBlock(replacement);
    }
    Class panelClass=NSClassFromString(@"AWESharePanelController");
    SEL setup=NSSelectorFromString(@"p_setupUI");
    if (![SLLHooks containsObject:@"setup"] && SLLMethod(panelClass,setup,"v",@[])) {
        __block IMP original=NULL;
        IMP replacement=imp_implementationWithBlock(^(id panel){
            SLLPrepare(panel,NO);
            ((void(*)(id,SEL))original)(panel,setup);
            SLLPrepare(panel,YES);
        });
        if (DY778Hook(panelClass,setup,replacement,&original)) [SLLHooks addObject:@"setup"];
        else imp_removeBlock(replacement);
    }
}
