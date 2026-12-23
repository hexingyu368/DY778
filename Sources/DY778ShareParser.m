// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <CommonCrypto/CommonDigest.h>
#import <QuartzCore/QuartzCore.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "DY778Core.h"
#import "DY778ShareParserModel.h"
#import "DY778ShareDownload.h"
#import "DY778ShareAvatar.h"
#import "DY778ShareMenuPolicy.h"
#import "DY778ShareLegacyMenu.h"
#import "DY778ShareCardLayout.h"

static char DY778ShareOriginalKey, DY778ShareFilteredKey, DY778ShareFilterGuardKey, DY778ShareCellRegisteredKey, DY778ShareCreateGuardKey;
static NSHashTable *DY778ShareComponents;
static NSMutableSet *DY778ShareHooks;
static NSHashTable *DY778ShareManagers;
static IMP DY778ShareDataOriginal;
static id DY778ShareParserModel;
static NSUInteger DY778ShareParseGeneration;
static NSURLSessionDataTask *DY778ShareActiveTask;
static id DY778ShareRead(id object, NSString *key) { @try { return object ? [object valueForKey:key] : nil; } @catch (__unused NSException *e) { return nil; } }
static BOOL DY778ShareObjectType(const char *type) {
    while (type && *type && strchr("rnNoORV",*type)) type++;
    return type && type[0]=='@' && type[1]!='?';
}
static id DY778ShareComponentManager(id component) {
    id current=DY778ShareRead(component,@"currentDataManager");
    Class cls=NSClassFromString(@"AWESharePanelFunctionsDataManager");
    return cls && [current isKindOfClass:cls] ? current : DY778ShareRead(component,@"dataManager");
}
static BOOL DY778ShareCanDismiss(id object,SEL selector) { Method m=object?class_getInstanceMethod(object_getClass(object),selector):NULL;if(!m||method_getNumberOfArguments(m)!=4)return NO;char t[64]={0};method_getReturnType(m,t,sizeof(t));if(strcmp(t,"v"))return NO;method_getArgumentType(m,2,t,sizeof(t));if(strcmp(t,"B"))return NO;method_getArgumentType(m,3,t,sizeof(t));return !strcmp(t,"@?"); }
static NSArray<NSString *> *DY778ShareDefaultTitles(void) {
    static NSArray *titles; static dispatch_once_t once;
    dispatch_once(&once,^{ titles=@[@"转发到日常",@"推荐",@"私信",@"分享至群",@"帮上热门",@"分享链接",@"身边的人",@"不感兴趣",@"保存至相册",@"合拍",@"一起看视频",@"生成图片",@"更多分享",@"加桌面伙伴",@"举报"]; });
    return titles;
}
static NSArray<NSString *> *DY778ShareLines(NSString *text) {
    NSMutableArray *lines=[NSMutableArray new];
    for (NSString *line in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *value=[line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (value.length && ![lines containsObject:value]) [lines addObject:value];
    }
    return lines;
}
static void DY778ShareRebuildComponents(void);
static id DY778ShareParserMenuModel(void) {
    if (!DY778Bool(@"shareParser.showParserButton") || ![DY778ShareHooks containsObject:@"cell"] ||
        ![DY778ShareHooks containsObject:@"select"] || ![DY778ShareHooks containsObject:@"display"]) return nil;
    if (!DY778ShareParserModel) {
        Class cls=NSClassFromString(@"AWESharePanelFunctionCellViewModel");
        @try { DY778ShareParserModel=[cls new]; [DY778ShareParserModel setValue:@"解析作品" forKey:@"title"]; }
        @catch (__unused NSException *exception) { DY778ShareParserModel=nil; }
    }
    return DY778ShareParserModel;
}
static NSArray *DY778ShareOriginalRows(id manager,NSArray *incoming) {
    NSArray *saved=objc_getAssociatedObject(manager,&DY778ShareOriginalKey);
    if (saved) return saved;
    return [incoming isKindOfClass:NSArray.class] ? incoming : @[];
}

static NSArray *DY778ShareFilteredRows(id manager,NSArray *incoming) {
    NSArray *rows=DY778ShareOriginalRows(manager,incoming);
    NSDictionary *rules=[DY778Preferences() dictionaryForKey:@"shareParser.rulesV2"];
    NSArray *hidden=[rules[@"hiddenTitles"] isKindOfClass:NSArray.class] ? rules[@"hiddenTitles"] : DY778ShareLines(DY778String(@"shareParser.hiddenTitles"));
    if (![rules isKindOfClass:NSDictionary.class] && !DY778Bool(@"shareParser.hideEnabled")) hidden=@[];
    NSArray *filtered=DY778ShareFilterMenuRows(rows,hidden,NO);
    NSArray *order=[rules[@"order"] isKindOfClass:NSArray.class] ? rules[@"order"] : @[];
    return DY778ShareArrangeMenuRows(filtered,order,DY778ShareParserMenuModel());
}

static void DY778ShareInstallDataHook(void) {
    Class cls=NSClassFromString(@"AWESharePanelFunctionsDataManager");
    SEL selector=NSSelectorFromString(@"setDataSource:");
    if (!cls || [DY778ShareHooks containsObject:@"data"]) return;
    Method method=class_getInstanceMethod(cls,selector);
    if (!method || method_getNumberOfArguments(method)!=3) return;
    char result[32]={0},argument[32]={0};
    method_getReturnType(method,result,sizeof(result)); method_getArgumentType(method,2,argument,sizeof(argument));
    if (strcmp(result,"v") || argument[0]!='@') return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(id object,NSArray *incoming) {
        if (objc_getAssociatedObject(object,&DY778ShareFilterGuardKey)) {
            ((void(*)(id,SEL,id))original)(object,selector,incoming); return;
        }
        objc_setAssociatedObject(object,&DY778ShareFilterGuardKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        @try {
        NSArray *previous=objc_getAssociatedObject(object,&DY778ShareFilteredKey);
        NSArray *base=DY778ShareBaseMenuRows(incoming,previous,objc_getAssociatedObject(object,&DY778ShareOriginalKey),DY778ShareParserModel);
        objc_setAssociatedObject(object,&DY778ShareOriginalKey,base,OBJC_ASSOCIATION_COPY_NONATOMIC);
        if (DY778ShareManagers) [DY778ShareManagers addObject:object];
        NSArray *filtered=DY778ShareFilteredRows(object,base);
        objc_setAssociatedObject(object,&DY778ShareFilteredKey,filtered,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        ((void(*)(id,SEL,id))original)(object,selector,filtered);
        }
        @finally { objc_setAssociatedObject(object,&DY778ShareFilterGuardKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    });
    if (DY778Hook(cls,selector,replacement,&original)) {
        DY778ShareDataOriginal=original;
        if (!DY778ShareManagers) DY778ShareManagers=[NSHashTable weakObjectsHashTable];
        [DY778ShareHooks addObject:@"data"];
    } else imp_removeBlock(replacement);
}
static BOOL DY778ShareReconcileManager(id manager) {
    Class managerClass=NSClassFromString(@"AWESharePanelFunctionsDataManager");
    if (!managerClass || ![manager isKindOfClass:managerClass] || !DY778ShareDataOriginal || objc_getAssociatedObject(manager,&DY778ShareFilterGuardKey)) return NO;
    objc_setAssociatedObject(manager,&DY778ShareFilterGuardKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try {
    NSArray *current=DY778ShareRead(manager,@"dataSource");
    if (![current isKindOfClass:NSArray.class]) return NO;
    NSArray *base=DY778ShareBaseMenuRows(current,objc_getAssociatedObject(manager,&DY778ShareFilteredKey),
        objc_getAssociatedObject(manager,&DY778ShareOriginalKey),DY778ShareParserModel);
    objc_setAssociatedObject(manager,&DY778ShareOriginalKey,base,OBJC_ASSOCIATION_COPY_NONATOMIC);
    [DY778ShareManagers addObject:manager];
    NSArray *filtered=DY778ShareFilteredRows(manager,base);
    objc_setAssociatedObject(manager,&DY778ShareFilteredKey,filtered,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (DY778ShareSameRows(current,filtered)) return NO;
    ((void(*)(id,SEL,id))DY778ShareDataOriginal)(manager,NSSelectorFromString(@"setDataSource:"),filtered);
    return YES;
    } @finally { objc_setAssociatedObject(manager,&DY778ShareFilterGuardKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
}
static char DY778ShareMountKey;
static double DY778ShareAdapterMetric(id component,NSUInteger scene,double fallback);
@interface DY778ShareMount : NSObject
@property(nonatomic,weak) UIStackView *stack;
@property(nonatomic,weak) id window;
@property(nonatomic,weak) id manager,context;
@property(nonatomic,copy) NSArray *collections,*rows,*styles,*geometry;
@end
@implementation DY778ShareMount @end
static NSArray *DY778ShareCollections(id component,UIStackView *stack,NSUInteger count) {
    NSArray *views=DY778ShareRead(component,@"collectionViewList");
    if (![views isKindOfClass:NSArray.class] || views.count!=count || count>16 || !stack.window) return nil;
    NSArray *arranged=stack.arrangedSubviews; NSUInteger start=0;
    for (UICollectionView *view in views) {
        if (![view isKindOfClass:UICollectionView.class] || view.superview!=stack || start>=arranged.count) return nil;
        NSUInteger index=[arranged indexOfObjectIdenticalTo:view inRange:NSMakeRange(start,arranged.count-start)];
        if (index==NSNotFound) return nil;
        start=index+1;
    }
    return views;
}
static NSArray *DY778ShareRenderStyles(NSArray *rows) {
    if (![rows isKindOfClass:NSArray.class] || rows.count>16) return nil;
    NSMutableArray *result=[NSMutableArray new]; NSUInteger total=0;
    for (NSArray *row in rows) {
        if (![row isKindOfClass:NSArray.class] || row.count>512-total) return nil;
        total+=row.count; NSMutableArray *items=[NSMutableArray new];
        for (id model in row) {
            NSMutableArray *values=[NSMutableArray new];
            for (NSString *field in @[@"title",@"preferTheme",@"iconStyle",@"iconSize",@"lightImageUrls",@"darkImageUrls",@"titleColor",@"titleFont"]) {
                id value=[model respondsToSelector:NSSelectorFromString(field)] ? DY778ShareRead(model,field) : nil;
                [values addObject:[value conformsToProtocol:@protocol(NSCopying)] ? [value copy] : NSNull.null];
            }
            [items addObject:values];
        }
        [result addObject:items];
    }
    return result;
}
static NSArray *DY778ShareGeometry(id component,UIStackView *stack) {
    UITraitCollection *t=stack.traitCollection;
    return @[@(CGRectGetWidth(stack.bounds)),@(stack.effectiveUserInterfaceLayoutDirection),@(t.userInterfaceStyle),
        t.preferredContentSizeCategory ?: @"",DY778ShareRead(component,@"cellTopBottomInsetValue") ?: NSNull.null,
        @(DY778ShareAdapterMetric(component,37,0)),@(DY778ShareAdapterMetric(component,38,0)),@(DY778ShareAdapterMetric(component,39,0)),
        @(DY778ShareAdapterMetric(component,40,56)),@(DY778ShareAdapterMetric(component,42,12))];
}
static void DY778ShareCreateRows(id object,SEL selector,IMP original) {
    if (objc_getAssociatedObject(object,&DY778ShareCreateGuardKey)) return;
    objc_setAssociatedObject(object,&DY778ShareCreateGuardKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try {
        id manager=DY778ShareComponentManager(object), context=DY778ShareRead(object,@"context");
        DY778ShareReconcileManager(manager);
        UIStackView *stack=DY778ShareRead(object,@"collectionListView");
        if (![stack isKindOfClass:UIStackView.class]) stack=nil;
        NSArray *rows=DY778ShareRead(manager,@"dataSource");
        NSArray *styles=stack.window ? DY778ShareRenderStyles(rows) : nil;
        NSArray *geometry=styles ? DY778ShareGeometry(object,stack) : nil;
        DY778ShareMount *mount=objc_getAssociatedObject(object,&DY778ShareMountKey);
        NSArray *views=styles ? DY778ShareCollections(object,stack,rows.count) : nil;
        if (mount && mount.window==stack.window && mount.stack==stack && mount.manager==manager && mount.context==context &&
            DY778ShareSameItems(mount.collections,views) && [mount.geometry isEqual:geometry]) {
            if (DY778ShareSameRows(mount.rows,rows) && [mount.styles isEqual:styles]) return;
            for (NSUInteger i=0;i<rows.count;i++) {
                if (DY778ShareSameItems(mount.rows[i],rows[i]) && [mount.styles[i] isEqual:styles[i]]) continue;
                UICollectionView *collection=views[i];
                [UIView performWithoutAnimation:^{ [collection reloadData]; }];
            }
        } else {
            NSArray *oldRows=DY778ShareRead(object,@"collectionViewList");
            oldRows=[oldRows isKindOfClass:NSArray.class] ? [oldRows copy] : nil;
            ((void(*)(id,SEL))original)(object,selector);
            NSArray *newRows=DY778ShareRead(object,@"collectionViewList");
            if (stack && [oldRows isKindOfClass:NSArray.class] && oldRows.count<=16 && [newRows isKindOfClass:NSArray.class])
                [UIView performWithoutAnimation:^{ for (UIView *row in oldRows)
                    if ([row isKindOfClass:UIView.class] && row.superview==stack && [newRows indexOfObjectIdenticalTo:row]==NSNotFound) {
                        [stack removeArrangedSubview:row]; [row removeFromSuperview];
                    }
                }];
            views=styles && stack==DY778ShareRead(object,@"collectionListView") ? DY778ShareCollections(object,stack,rows.count) : nil;
        }
        if (views) {
            if (!mount) mount=[DY778ShareMount new];
            mount.manager=manager; mount.stack=stack; mount.window=stack.window; mount.context=context; mount.geometry=geometry; mount.collections=views;
            mount.rows=[[NSArray alloc] initWithArray:rows copyItems:YES]; mount.styles=styles;
            objc_setAssociatedObject(object,&DY778ShareMountKey,mount,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        } else objc_setAssociatedObject(object,&DY778ShareMountKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [DY778ShareComponents addObject:object];
    } @finally { objc_setAssociatedObject(object,&DY778ShareCreateGuardKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
}
static BOOL DY778ShareRefreshComponent(id component) {
    if (!NSThread.isMainThread) {
        __weak id weak=component;
        dispatch_async(dispatch_get_main_queue(),^{ id current=weak;if (current) DY778ShareRefreshComponent(current); });return NO;
    }
    [DY778ShareComponents addObject:component];
    if (objc_getAssociatedObject(component,&DY778ShareCreateGuardKey)) return NO;
    BOOL changed=DY778ShareReconcileManager(DY778ShareComponentManager(component));
    if (!changed && !objc_getAssociatedObject(component,&DY778ShareMountKey)) return NO;
    SEL selector=NSSelectorFromString(@"createCollectionViewList");
    Method method=class_getInstanceMethod(object_getClass(component),selector);
    char type[16]={0};if (method) method_getReturnType(method,type,sizeof(type));
    if ([DY778ShareHooks containsObject:@"create"] && method && method_getNumberOfArguments(method)==2 && !strcmp(type,"v"))
        ((void(*)(id,SEL))objc_msgSend)(component,selector);
    return changed;
}
static void DY778ShareInstallApplyHook(Class cls) {
    SEL selector=NSSelectorFromString(@"applyFunctionData:");
    if ([DY778ShareHooks containsObject:@"apply"]) return;
    Method method=class_getInstanceMethod(cls,selector);
    NSMethodSignature *signature=method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
    if (signature.numberOfArguments!=3 || strcmp(signature.methodReturnType,"v") ||
        !DY778ShareObjectType([signature getArgumentTypeAtIndex:2])) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(id component,id data) {
        ((void(*)(id,SEL,id))original)(component,selector,data);
        DY778ShareRefreshComponent(component);
    });
    if (DY778Hook(cls,selector,replacement,&original)) [DY778ShareHooks addObject:@"apply"];
    else imp_removeBlock(replacement);
}
static NSString *DY778ShareString(id value) {
    if ([value isKindOfClass:NSString.class]) return [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([value isKindOfClass:NSNumber.class]) return [value stringValue];
    return @"";
}
static NSString *DY778ShareHash(NSString *s) { unsigned char h[CC_SHA256_DIGEST_LENGTH];CC_SHA256(s.UTF8String,(CC_LONG)strlen(s.UTF8String),h);NSMutableString *o=[NSMutableString new];for(int i=0;i<CC_SHA256_DIGEST_LENGTH;i++)[o appendFormat:@"%02x",h[i]];return o; }
static NSString *DY778ShareCacheKey(NSString *endpoint,NSString *url) {
    return DY778ShareHash([NSString stringWithFormat:@"v4-paired-live\n%@\n%@",endpoint,url]);
}
static NSDictionary *DY778ShareCached(NSString *key) {
    NSDictionary *all=[DY778Preferences() dictionaryForKey:@"shareParser.cache"];
    NSDictionary *entry=all[key];
    if (![entry isKindOfClass:NSDictionary.class] || ![entry[@"data"] isKindOfClass:NSDictionary.class]) return nil;
    NSTimeInterval age=NSDate.date.timeIntervalSince1970-[entry[@"time"] doubleValue];
    return age>=0 && age<86400 ? entry[@"data"] : nil;
}
static void DY778ShareSave(NSString *key,NSDictionary *data) {
    NSMutableDictionary *all=[[DY778Preferences() dictionaryForKey:@"shareParser.cache"] mutableCopy] ?: [NSMutableDictionary new];
    NSTimeInterval now=NSDate.date.timeIntervalSince1970;
    for (NSString *old in all.allKeys) {
        NSDictionary *entry=all[old];
        if (![entry isKindOfClass:NSDictionary.class] || now-[entry[@"time"] doubleValue]>=86400) [all removeObjectForKey:old];
    }
    all[key]=@{@"time":@(now),@"data":data};
    while (all.count>80) {
        NSString *oldest=nil; NSTimeInterval oldestTime=DBL_MAX;
        for (NSString *candidate in all) {
            NSTimeInterval time=[all[candidate][@"time"] doubleValue];
            if (time<oldestTime) { oldestTime=time; oldest=candidate; }
        }
        if (!oldest) break;
        [all removeObjectForKey:oldest];
    }
    [DY778Preferences() setObject:all forKey:@"shareParser.cache"];
}
@interface DY778ShareTextEditor:UITableViewController <UITableViewDragDelegate,UITableViewDropDelegate>
@property(nonatomic,copy) NSArray<NSString *> *titles;
@property(nonatomic,strong) NSMutableArray<NSString *> *customTitles;
@property(nonatomic,strong) NSMutableSet<NSString *> *hiddenTitles;
@end
@implementation DY778ShareTextEditor
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad]; self.title=@"配置分享栏按钮"; self.view.backgroundColor=DY778Background();
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(addTitle)];
    NSDictionary *rules=[DY778Preferences() dictionaryForKey:@"shareParser.rulesV2"];
    NSArray *legacyTitles=DY778ShareLines(DY778String(@"shareParser.hiddenTitles"));
    NSArray *savedHidden=[rules[@"hiddenTitles"] isKindOfClass:NSArray.class] ? rules[@"hiddenTitles"] : legacyTitles;
    self.hiddenTitles=[NSMutableSet setWithArray:([rules isKindOfClass:NSDictionary.class] || DY778Bool(@"shareParser.hideEnabled")) ? savedHidden : @[]];
    NSArray *savedCustom=[rules[@"customTitles"] isKindOfClass:NSArray.class] ? rules[@"customTitles"] : DY778ShareLines(DY778String(@"shareParser.customTitles"));
    self.customTitles=[savedCustom mutableCopy];
    for (NSString *title in legacyTitles)
        if (![DY778ShareDefaultTitles() containsObject:title] && ![self.customTitles containsObject:title]) [self.customTitles addObject:title];
    NSMutableArray *titles=[DY778ShareDefaultTitles() mutableCopy];
    for (NSString *title in self.customTitles) if (![titles containsObject:title]) [titles addObject:title];
    if (DY778Bool(@"shareParser.showParserButton")) [titles addObject:@"解析作品"];
    NSMutableArray *ordered=[NSMutableArray new];
    for (id title in [rules[@"order"] isKindOfClass:NSArray.class] ? rules[@"order"] : @[]) if ([titles containsObject:title] && ![ordered containsObject:title]) [ordered addObject:title];
    for (NSString *title in titles) if (![ordered containsObject:title]) [ordered addObject:title];
    self.titles=ordered;
    self.tableView.dragInteractionEnabled=YES; self.tableView.dragDelegate=self; self.tableView.dropDelegate=self;
    self.tableView.backgroundColor=DY778Background(); self.tableView.separatorInset=UIEdgeInsetsMake(0,16,0,16);
}
- (void)persist {
    NSMutableArray *hidden=[NSMutableArray new];
    for (NSString *title in self.titles) if ([self.hiddenTitles containsObject:title]) [hidden addObject:title];
    DY778Set(@"shareParser.rulesV2",@{@"hiddenTitles":[hidden copy],@"customTitles":[self.customTitles copy],@"order":self.titles});
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.titles.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier=@"DY778ShareTitle";
    UITableViewCell *cell=[tableView dequeueReusableCellWithIdentifier:identifier];
    if (!cell) { cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier]; cell.selectionStyle=UITableViewCellSelectionStyleNone; cell.backgroundColor=DY778CardBackground(); }
    NSString *title=self.titles[indexPath.row]; cell.textLabel.text=title; cell.textLabel.textColor=UIColor.labelColor;
    UISwitch *toggle=[UISwitch new]; toggle.onTintColor=DY778Accent(); toggle.tag=indexPath.row; toggle.accessibilityIdentifier=title;
    toggle.on=[title isEqual:@"解析作品"] ? DY778Bool(@"shareParser.showParserButton") : ![self.hiddenTitles containsObject:title]; [toggle addTarget:self action:@selector(titleChanged:) forControlEvents:UIControlEventValueChanged];
    cell.accessoryView=toggle; return cell;
}
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath { return 54; }
- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath { return [self.customTitles containsObject:self.titles[indexPath.row]]; }
- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (style!=UITableViewCellEditingStyleDelete || ![self.customTitles containsObject:self.titles[indexPath.row]]) return;
    NSString *title=self.titles[indexPath.row]; [self.customTitles removeObject:title]; [self.hiddenTitles removeObject:title];
    NSMutableArray *titles=[self.titles mutableCopy]; [titles removeObjectAtIndex:indexPath.row]; self.titles=titles;
    [self persist]; [tableView deleteRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationAutomatic];
}
- (void)titleChanged:(UISwitch *)toggle {
    NSString *title=toggle.accessibilityIdentifier;
    if (![self.titles containsObject:title]) return;
    if ([title isEqual:@"解析作品"]) { DY778Set(@"shareParser.showParserButton",@(toggle.on)); return; }
    if (toggle.on) [self.hiddenTitles removeObject:title]; else [self.hiddenTitles addObject:title];
    [self persist];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"长按任意条目拖动排序，松手立即生效。关闭开关可移除对应按钮。";
}
- (BOOL)tableView:(UITableView *)tableView canMoveRowAtIndexPath:(NSIndexPath *)path { return YES; }
- (NSArray<UIDragItem *> *)tableView:(UITableView *)tableView itemsForBeginningDragSession:(id<UIDragSession>)session atIndexPath:(NSIndexPath *)path {
    session.localContext=self;
    NSString *title=self.titles[path.row]; UIDragItem *item=[[UIDragItem alloc] initWithItemProvider:[[NSItemProvider alloc] initWithObject:title]];
    item.localObject=title; return @[item];
}
- (BOOL)tableView:(UITableView *)tableView canHandleDropSession:(id<UIDropSession>)session { return session.localDragSession.localContext==self && session.items.count==1 && [self.titles containsObject:session.items.firstObject.localObject]; }
- (UITableViewDropProposal *)tableView:(UITableView *)tableView dropSessionDidUpdate:(id<UIDropSession>)session withDestinationIndexPath:(NSIndexPath *)path {
    return [[UITableViewDropProposal alloc] initWithDropOperation:[self tableView:tableView canHandleDropSession:session] ? UIDropOperationMove : UIDropOperationCancel intent:UITableViewDropIntentInsertAtDestinationIndexPath];
}
- (void)tableView:(UITableView *)tableView performDropWithCoordinator:(id<UITableViewDropCoordinator>)coordinator {
    if (![self tableView:tableView canHandleDropSession:coordinator.session]) return;
    id<UITableViewDropItem> item=coordinator.items.firstObject;
    NSUInteger source=[self.titles indexOfObject:item.dragItem.localObject];
    if (source==NSNotFound || !item.sourceIndexPath || !self.titles.count) return;
    NSUInteger row=coordinator.destinationIndexPath ? MIN((NSUInteger)coordinator.destinationIndexPath.row,self.titles.count-1) : self.titles.count-1;
    NSIndexPath *destination=[NSIndexPath indexPathForRow:row inSection:0];
    if (source!=row) {
        NSIndexPath *from=[NSIndexPath indexPathForRow:source inSection:0];
        [self tableView:tableView moveRowAtIndexPath:from toIndexPath:destination];
        [tableView moveRowAtIndexPath:from toIndexPath:destination];
    }
    [coordinator dropItem:item.dragItem toRowAtIndexPath:destination];
}
- (void)tableView:(UITableView *)tableView moveRowAtIndexPath:(NSIndexPath *)source toIndexPath:(NSIndexPath *)destination {
    if (source.row<0 || destination.row<0 || (NSUInteger)source.row>=self.titles.count || (NSUInteger)destination.row>=self.titles.count) return;
    NSMutableArray *titles=[self.titles mutableCopy]; NSString *title=titles[source.row];
    [titles removeObjectAtIndex:source.row]; [titles insertObject:title atIndex:destination.row]; self.titles=titles;
    [self persist];
    for (UITableViewCell *cell in tableView.visibleCells) if ([cell.accessoryView isKindOfClass:UISwitch.class])
        cell.accessoryView.tag=(NSInteger)[self.titles indexOfObject:cell.textLabel.text];
}
- (void)addTitle {
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"添加按钮名称" message:@"输入分享栏中显示的完整文字。新增后默认移除，可随时打开开关恢复。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field){ field.placeholder=@"按钮名称"; field.clearButtonMode=UITextFieldViewModeWhileEditing; field.returnKeyType=UIReturnKeyDone; }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"添加并移除" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action){
        NSString *title=[alert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!title.length || [self.titles containsObject:title]) return;
        [self.customTitles addObject:title]; [self.hiddenTitles addObject:title];
        self.titles=[self.titles arrayByAddingObject:title];
        [self persist]; [self.tableView reloadData];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
@end
UIViewController *DY778ShareTextEditorController(NSString *key) { (void)key; return [DY778ShareTextEditor new]; }

@interface DY778ShareWrappingButton : UIButton
@end
@implementation DY778ShareWrappingButton
- (CGSize)intrinsicContentSize {
    CGSize base=[super intrinsicContentSize];
    CGFloat width=CGRectGetWidth(self.bounds);
    if (width<=0) width=CGRectGetWidth(self.superview.bounds);
    if (width>self.contentEdgeInsets.left+self.contentEdgeInsets.right) {
        CGSize text=[self.titleLabel sizeThatFits:CGSizeMake(width-self.contentEdgeInsets.left-self.contentEdgeInsets.right,CGFLOAT_MAX)];
        base.height=MAX(base.height,ceil(text.height)+self.contentEdgeInsets.top+self.contentEdgeInsets.bottom);
    }
    return base;
}
- (void)layoutSubviews {
    CGFloat before=self.titleLabel.preferredMaxLayoutWidth;
    self.titleLabel.preferredMaxLayoutWidth=MAX(0,CGRectGetWidth(self.bounds)-self.contentEdgeInsets.left-self.contentEdgeInsets.right);
    [super layoutSubviews];
    if (fabs(before-self.titleLabel.preferredMaxLayoutWidth)>.5) [self invalidateIntrinsicContentSize];
}
@end

@interface DY778ShareParseCard:UIViewController <UIGestureRecognizerDelegate>
@property(nonatomic,strong) NSDictionary *data;
@property(nonatomic,strong) UIStackView *stack;
@property(nonatomic,strong) UIView *card,*surface;
@property(nonatomic,strong) UIScrollView *scroll;
@property(nonatomic,strong) NSLayoutConstraint *cardHeight;
@property(nonatomic,strong) UIStackView *dock;
@property(nonatomic,strong) NSArray<NSDictionary *> *mediaItems;
@property(nonatomic,strong) NSMutableArray<UIView *> *coloredViews;
@property(nonatomic,strong) NSMutableArray<void (^)(CGFloat)> *sizingBlocks;
@property(nonatomic,strong) NSMutableArray<UIStackView *> *mediaLayouts;
@property(nonatomic) CGFloat contentScale;
@property(nonatomic) NSInteger style;
@property(nonatomic) BOOL exactViews;
@property(nonatomic,strong) DY778ShareAvatarLoad *avatarLoad;
@end
@implementation DY778ShareParseCard
- (void)scaleFont:(UILabel *)label style:(UIFontTextStyle)style minimum:(CGFloat)minimum {
    label.font=[UIFont preferredFontForTextStyle:style];
    [self.sizingBlocks addObject:^(CGFloat scale) {
        UIFont *font=[UIFont preferredFontForTextStyle:style compatibleWithTraitCollection:label.traitCollection];
        label.font=[font fontWithSize:MAX(minimum,font.pointSize*scale)];
    }];
}
- (NSLayoutConstraint *)scaleConstraint:(NSLayoutConstraint *)constraint minimum:(CGFloat)minimum {
    CGFloat base=constraint.constant;
    [self.sizingBlocks addObject:^(CGFloat scale) {
        constraint.constant=base<0 ? -MAX(minimum,-base*scale) : MAX(minimum,base*scale);
    }];
    return constraint;
}
- (void)scaleInsets:(UIButton *)button value:(UIEdgeInsets)insets {
    button.contentEdgeInsets=insets;
    [self.sizingBlocks addObject:^(CGFloat scale) {
        button.contentEdgeInsets=UIEdgeInsetsMake(insets.top*scale,insets.left*scale,insets.bottom*scale,insets.right*scale);
        [button invalidateIntrinsicContentSize];
    }];
}
- (void)scaleSpacing:(UIStackView *)stack value:(CGFloat)spacing {
    stack.spacing=spacing;
    [self.sizingBlocks addObject:^(CGFloat scale) { stack.spacing=spacing*scale; }];
}
- (void)scaleRadius:(UIView *)view value:(CGFloat)radius {
    view.layer.cornerRadius=radius;
    [self.sizingBlocks addObject:^(CGFloat scale) { view.layer.cornerRadius=radius*scale; }];
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.mediaItems=DY778ShareParserMediaItems(self.data);
    self.coloredViews=[NSMutableArray new]; self.sizingBlocks=[NSMutableArray new]; self.mediaLayouts=[NSMutableArray new];
    self.style=MIN(2,MAX(0,(NSInteger)DY778Number(@"shareParser.style")));
    self.view.overrideUserInterfaceStyle=DY778InterfaceStyle();
    self.view.backgroundColor=[UIColor colorWithWhite:0 alpha:self.style==2 ? .28 : .22];
    UIControl *backdrop=[[UIControl alloc] initWithFrame:self.view.bounds];
    backdrop.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    backdrop.isAccessibilityElement=NO;
    [backdrop addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:backdrop];
    self.card=[UIView new]; self.card.translatesAutoresizingMaskIntoConstraints=NO;
    [self scaleRadius:self.card value:self.style==1 ? 20 : 28];
    self.card.layer.shadowColor=UIColor.blackColor.CGColor; self.card.layer.shadowRadius=18;
    self.card.layer.shadowOpacity=.16; self.card.layer.shadowOffset=CGSizeMake(0,8);
    self.card.backgroundColor=UIColor.clearColor;
    [self.view addSubview:self.card];
    self.surface=[UIView new]; self.surface.translatesAutoresizingMaskIntoConstraints=NO;
    self.surface.backgroundColor=DY778CardBackground();
    self.surface.alpha=DY778ShareCardClamp(DY778Number(@"shareParser.opacity"),.65,1,.96);
    self.surface.clipsToBounds=YES; [self scaleRadius:self.surface value:self.style==1 ? 20 : 28];
    [self.card addSubview:self.surface];
    [NSLayoutConstraint activateConstraints:@[[self.surface.leadingAnchor constraintEqualToAnchor:self.card.leadingAnchor],[self.surface.trailingAnchor constraintEqualToAnchor:self.card.trailingAnchor],[self.surface.topAnchor constraintEqualToAnchor:self.card.topAnchor],[self.surface.bottomAnchor constraintEqualToAnchor:self.card.bottomAnchor]]];
    if (self.style==2) {
        UIVisualEffectView *blur=[[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial]];
        blur.translatesAutoresizingMaskIntoConstraints=NO; blur.clipsToBounds=YES;
        [self scaleRadius:blur value:28];
        [self.card insertSubview:blur belowSubview:self.surface];
        [NSLayoutConstraint activateConstraints:@[[blur.leadingAnchor constraintEqualToAnchor:self.card.leadingAnchor],[blur.trailingAnchor constraintEqualToAnchor:self.card.trailingAnchor],[blur.topAnchor constraintEqualToAnchor:self.card.topAnchor],[blur.bottomAnchor constraintEqualToAnchor:self.card.bottomAnchor]]];
    }
    UILabel *title=[UILabel new]; title.text=@"作品解析"; title.textColor=UIColor.labelColor;
    [self scaleFont:title style:UIFontTextStyleHeadline minimum:15]; title.translatesAutoresizingMaskIntoConstraints=NO;
    title.adjustsFontSizeToFitWidth=YES; title.minimumScaleFactor=.75;
    [self.card addSubview:title];
    UIButton *close=[UIButton buttonWithType:UIButtonTypeSystem]; close.translatesAutoresizingMaskIntoConstraints=NO;
    [close setImage:[UIImage systemImageNamed:@"xmark.circle.fill"] forState:UIControlStateNormal];
    close.tintColor=UIColor.secondaryLabelColor; close.accessibilityLabel=@"关闭作品解析";
    [close addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside]; [self.card addSubview:close];
    self.scroll=[UIScrollView new]; self.scroll.translatesAutoresizingMaskIntoConstraints=NO;
    self.scroll.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
    self.scroll.showsVerticalScrollIndicator=YES; [self.card addSubview:self.scroll];
    self.stack=[UIStackView new]; self.stack.axis=UILayoutConstraintAxisVertical;
    [self scaleSpacing:self.stack value:self.style==1 ? 9 : 11]; self.stack.translatesAutoresizingMaskIntoConstraints=NO;
    [self.scroll addSubview:self.stack];
    self.cardHeight=[self.card.heightAnchor constraintEqualToConstant:420];
    NSLayoutConstraint *width=[self.card.widthAnchor constraintEqualToAnchor:self.view.widthAnchor multiplier:DY778ShareCardClamp(DY778Number(@"shareParser.width"),.72,.94,.90)];
    width.priority=999;
    [NSLayoutConstraint activateConstraints:@[
        [self.card.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [self.card.centerYAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerYAnchor],width,
        [self.card.widthAnchor constraintLessThanOrEqualToConstant:480],self.cardHeight,
        [self scaleConstraint:[title.leadingAnchor constraintEqualToAnchor:self.card.leadingAnchor constant:20] minimum:0],
        [title.centerYAnchor constraintEqualToAnchor:close.centerYAnchor],
        [self scaleConstraint:[title.trailingAnchor constraintLessThanOrEqualToAnchor:close.leadingAnchor constant:-8] minimum:0],
        [self scaleConstraint:[close.topAnchor constraintEqualToAnchor:self.card.topAnchor constant:7] minimum:0],
        [self scaleConstraint:[close.trailingAnchor constraintEqualToAnchor:self.card.trailingAnchor constant:-7] minimum:0],
        [close.widthAnchor constraintEqualToConstant:44],[close.heightAnchor constraintEqualToConstant:44],
        [self scaleConstraint:[self.scroll.leadingAnchor constraintEqualToAnchor:self.card.leadingAnchor constant:16] minimum:0],
        [self scaleConstraint:[self.scroll.trailingAnchor constraintEqualToAnchor:self.card.trailingAnchor constant:-16] minimum:0],
        [self scaleConstraint:[self.scroll.topAnchor constraintEqualToAnchor:self.card.topAnchor constant:58] minimum:54],
        [self.stack.leadingAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.leadingAnchor],
        [self.stack.trailingAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.trailingAnchor],
        [self.stack.topAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.topAnchor],
        [self.stack.bottomAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.bottomAnchor],
        [self.stack.widthAnchor constraintEqualToAnchor:self.scroll.frameLayoutGuide.widthAnchor]]];
    if (DY778Bool(@"shareParser.showVideo") && self.mediaItems.count>1) {
        self.dock=[self saveDock]; self.dock.translatesAutoresizingMaskIntoConstraints=NO; [self.card addSubview:self.dock];
        [NSLayoutConstraint activateConstraints:@[
            [self scaleConstraint:[self.dock.leadingAnchor constraintEqualToAnchor:self.card.leadingAnchor constant:16] minimum:0],
            [self scaleConstraint:[self.dock.trailingAnchor constraintEqualToAnchor:self.card.trailingAnchor constant:-16] minimum:0],
            [self scaleConstraint:[self.dock.bottomAnchor constraintEqualToAnchor:self.card.bottomAnchor constant:-16] minimum:0],
            [self scaleConstraint:[self.scroll.bottomAnchor constraintEqualToAnchor:self.dock.topAnchor constant:-12] minimum:0]]];
    } else [self scaleConstraint:[self.scroll.bottomAnchor constraintEqualToAnchor:self.card.bottomAnchor constant:-16] minimum:0].active=YES;
    [self buildRows];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat scale=DY778ShareCardScale(DY778Number(@"shareParser.width"),DY778Number(@"shareParser.height"));
    if (fabs(self.contentScale-scale)>.001) {
        self.contentScale=scale;
        for (void (^resize)(CGFloat) in self.sizingBlocks) resize(scale);
        [self.card setNeedsLayout]; [self.card layoutIfNeeded];
    }
    CGFloat width=MAX(1,CGRectGetWidth(self.card.bounds)-32*scale);
    for (UIStackView *row in self.mediaLayouts) {
        UIButton *save=(id)row.arrangedSubviews.lastObject;
        BOOL vertical=DY778ShareCardStacksDownload(width-26*scale,save.intrinsicContentSize.width,scale,UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory));
        row.axis=vertical ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
        row.alignment=vertical ? UIStackViewAlignmentFill : UIStackViewAlignmentCenter;
    }
    [self.stack layoutIfNeeded];
    CGSize fit=[self.stack systemLayoutSizeFittingSize:CGSizeMake(width,UILayoutFittingCompressedSize.height) withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    CGFloat dockHeight=self.dock ? [self.dock systemLayoutSizeFittingSize:CGSizeMake(width,0) withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel].height+12*scale : 0;
    CGFloat chrome=MAX(54,58*scale)+16*scale+dockHeight;
    CGFloat height=DY778ShareCardHeight(fit.height,chrome,CGRectGetHeight(self.view.safeAreaLayoutGuide.layoutFrame),DY778Number(@"shareParser.height"));
    if (fabs(self.cardHeight.constant-height)>.5) self.cardHeight.constant=height;
    self.scroll.alwaysBounceVertical=fit.height>height-chrome+1;
    self.card.layer.shadowPath=[UIBezierPath bezierPathWithRoundedRect:self.card.bounds cornerRadius:self.card.layer.cornerRadius].CGPath;
    for (UIView *view in self.coloredViews) {
        UIColor *tint=view.tintColor;
        view.backgroundColor=[tint colorWithAlphaComponent:self.style==1 ? .055 : (self.style==2 ? .16 : .10)];
        view.layer.borderColor=[[tint colorWithAlphaComponent:.28] resolvedColorWithTraitCollection:self.view.traitCollection].CGColor;
    }
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous]; self.contentScale=0; [self.view setNeedsLayout];
}
- (void)close {
    if (!self.presentedViewController && !self.isBeingDismissed) [self dismissViewControllerAnimated:YES completion:nil];
}
- (UIStackView *)saveDock {
    UIButton *button=[DY778ShareWrappingButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:[NSString stringWithFormat:@"一键保存 %lu 项原画到相册",(unsigned long)self.mediaItems.count] forState:UIControlStateNormal];
    [self scaleFont:button.titleLabel style:UIFontTextStyleSubheadline minimum:13]; button.titleLabel.numberOfLines=0;
    button.titleLabel.lineBreakMode=NSLineBreakByWordWrapping;
    button.tintColor=DY778AccentForeground(); button.backgroundColor=DY778Accent(); [self scaleRadius:button value:16];
    [self scaleInsets:button value:UIEdgeInsetsMake(13,14,13,14)]; [self scaleConstraint:[button.heightAnchor constraintGreaterThanOrEqualToConstant:48] minimum:44].active=YES;
    [button addTarget:self action:@selector(saveAllMedia) forControlEvents:UIControlEventTouchUpInside];
    return [[UIStackView alloc] initWithArrangedSubviews:@[button]];
}
- (void)saveAllMedia { [self saveMediaIndexes:nil]; }
- (void)saveMedia:(UIButton *)button { [self saveMediaIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)button.tag]]; }
- (void)saveMediaIndexes:(NSIndexSet *)indexes {
    if (DY778ShareDownloadMedia(self.data,indexes)) [self close];
}
- (void)saveMusic { if (DY778ShareDownloadMusic(self.data)) [self close]; }
- (void)saveAvatar { DY778ShareAvatarSave(self.data); }
- (void)viewDidDisappear:(BOOL)animated { [super viewDidDisappear:animated]; [self.avatarLoad cancel]; self.avatarLoad=nil; }
- (void)styleCapsule:(UIView *)view tint:(UIColor *)tint {
    view.tintColor=tint; [self scaleRadius:view value:self.style==1 ? 12 : 18];
    view.layer.borderWidth=self.style==1 ? .8 : 0;
    [self.coloredViews addObject:view];
}
- (UIButton *)chipButton:(NSDictionary *)item {
    NSString *value=DY778ShareString(item[@"value"]);
    UIButton *button=[DY778ShareWrappingButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:value forState:UIControlStateNormal];
    [self scaleFont:button.titleLabel style:UIFontTextStyleSubheadline minimum:13];
    button.titleLabel.numberOfLines=0; button.titleLabel.lineBreakMode=NSLineBreakByWordWrapping;
    button.titleLabel.textAlignment=NSTextAlignmentCenter;
    [button setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    CGFloat padding=item[@"stat"] ? 7 : 12;
    [self scaleInsets:button value:UIEdgeInsetsMake(9,padding,9,padding)];
    button.accessibilityValue=DY778ShareString(item[@"copy"]).length ? item[@"copy"] : value;
    button.accessibilityHint=[item[@"action"] isEqual:@"views"] ? @"切换精确与简写播放量" : @"轻点复制";
    [self styleCapsule:button tint:item[@"color"] ?: UIColor.systemBlueColor];
    [self scaleConstraint:[button.heightAnchor constraintGreaterThanOrEqualToConstant:44] minimum:44].active=YES;
    [button addTarget:self action:[item[@"action"] isEqual:@"views"] ? @selector(toggleViews:) : @selector(copyChip:) forControlEvents:UIControlEventTouchUpInside];
    return button;
}
- (void)addChips:(NSArray<NSDictionary *> *)items {
    for (NSUInteger i=0; i<items.count; i++) {
        UIButton *first=[self chipButton:items[i]];
        if (!DY778ShareCardPairsChips([items[i][@"stat"] boolValue],i+1<items.count && [items[i+1][@"stat"] boolValue])) {
            [self.stack addArrangedSubview:first];
            continue;
        }
        UIButton *second=[self chipButton:items[++i]];
        UIStackView *row=[[UIStackView alloc] initWithArrangedSubviews:@[first,second]];
        row.axis=UILayoutConstraintAxisHorizontal;
        row.distribution=UIStackViewDistributionFillEqually;
        row.alignment=UIStackViewAlignmentFill;
        [self scaleSpacing:row value:8];
        [self.stack addArrangedSubview:row];
    }
}
- (NSString *)viewsText {
    NSString *value=DY778ShareString(self.data[self.exactViews ? @"viewsExact" : @"views"]);
    if (!value.length) value=DY778ShareString(self.data[self.exactViews ? @"views" : @"viewsExact"]);
    return DY778ShareParserDisplayCount(value,self.exactViews);
}
- (void)toggleViews:(UIButton *)button {
    self.exactViews=!self.exactViews; NSString *value=[self viewsText];
    [button setTitle:[NSString stringWithFormat:@"播放量：%@",value] forState:UIControlStateNormal]; button.accessibilityValue=value;
    [self.view setNeedsLayout];
}
- (void)copyChip:(UIButton *)button {
    if (!button.accessibilityValue.length) return;
    UIPasteboard.generalPasteboard.string=button.accessibilityValue; DY778SuccessToast(@"已复制");
}
- (void)copyCapsule:(UITapGestureRecognizer *)gesture {
    NSString *url=gesture.view.accessibilityValue; if (!url.length) return;
    UIPasteboard.generalPasteboard.string=url; DY778SuccessToast(@"已复制媒体 URL");
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    for (UIView *view=touch.view;view && view!=gesture.view;view=view.superview) if ([view isKindOfClass:UIControl.class]) return NO;
    return YES;
}
- (void)captionBlock:(NSString *)caption {
    if (!caption.length) return;
    UIButton *block=[DY778ShareWrappingButton buttonWithType:UIButtonTypeSystem];
    [block setTitle:[@"作品文案\n" stringByAppendingString:caption] forState:UIControlStateNormal];
    [self scaleFont:block.titleLabel style:UIFontTextStyleSubheadline minimum:13];
    block.titleLabel.numberOfLines=0; block.titleLabel.lineBreakMode=NSLineBreakByWordWrapping;
    block.contentHorizontalAlignment=UIControlContentHorizontalAlignmentLeading;
    [self scaleInsets:block value:UIEdgeInsetsMake(12,14,12,14)]; block.accessibilityValue=caption;
    block.accessibilityHint=@"轻点复制作品文案";
    [self styleCapsule:block tint:UIColor.systemPinkColor];
    [block addTarget:self action:@selector(copyChip:) forControlEvents:UIControlEventTouchUpInside];
    [self.stack addArrangedSubview:block];
}
- (void)addMediaCapsule:(NSString *)url heading:(NSString *)heading detail:(NSString *)detail index:(NSUInteger)index music:(BOOL)music tint:(UIColor *)tint {
    if (!url.length) return;
    UIView *item=[UIView new]; item.accessibilityValue=url;
    item.accessibilityLabel=[NSString stringWithFormat:@"%@，%@",heading,detail]; item.accessibilityHint=@"轻点胶囊复制 URL，点下载按钮保存";
    [self styleCapsule:item tint:tint];
    UITapGestureRecognizer *tap=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(copyCapsule:)]; tap.delegate=self; [item addGestureRecognizer:tap];
    UIStackView *content=[UIStackView new]; content.axis=UILayoutConstraintAxisHorizontal;
    content.alignment=UIStackViewAlignmentCenter; [self scaleSpacing:content value:10]; content.translatesAutoresizingMaskIntoConstraints=NO;
    UIStackView *labels=[UIStackView new]; labels.axis=UILayoutConstraintAxisVertical; [self scaleSpacing:labels value:5];
    UILabel *title=[UILabel new]; title.text=heading; title.textColor=UIColor.labelColor; title.numberOfLines=0;
    [self scaleFont:title style:UIFontTextStyleSubheadline minimum:13];
    UILabel *subtitle=[UILabel new]; subtitle.text=detail; subtitle.textColor=tint; subtitle.numberOfLines=0;
    [self scaleFont:subtitle style:UIFontTextStyleFootnote minimum:11];
    UILabel *hint=[UILabel new]; hint.text=@"点按胶囊复制 URL"; hint.textColor=UIColor.secondaryLabelColor; hint.numberOfLines=0; [self scaleFont:hint style:UIFontTextStyleCaption2 minimum:10];
    [labels addArrangedSubview:title]; [labels addArrangedSubview:subtitle]; [labels addArrangedSubview:hint];
    [labels setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    UIButton *save=[DY778ShareWrappingButton buttonWithType:UIButtonTypeSystem]; save.tag=(NSInteger)index;
    save.titleLabel.numberOfLines=0; save.titleLabel.lineBreakMode=NSLineBreakByWordWrapping;
    [save setTitle:music ? @"下载音乐" : @"保存原画" forState:UIControlStateNormal];
    [self scaleFont:save.titleLabel style:UIFontTextStyleFootnote minimum:12];
    save.tintColor=tint; save.backgroundColor=[tint colorWithAlphaComponent:.14]; [self scaleRadius:save value:13];
    [self scaleInsets:save value:UIEdgeInsetsMake(10,11,10,11)]; save.accessibilityLabel=music ? @"下载背景音乐 MP3" : heading;
    [save.heightAnchor constraintGreaterThanOrEqualToConstant:44].active=YES;
    [save setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [save addTarget:self action:music ? @selector(saveMusic) : @selector(saveMedia:) forControlEvents:UIControlEventTouchUpInside];
    [content addArrangedSubview:labels]; [content addArrangedSubview:save]; [item addSubview:content]; [self.mediaLayouts addObject:content];
    [NSLayoutConstraint activateConstraints:@[[self scaleConstraint:[content.leadingAnchor constraintEqualToAnchor:item.leadingAnchor constant:14] minimum:0],
        [self scaleConstraint:[content.trailingAnchor constraintEqualToAnchor:item.trailingAnchor constant:-12] minimum:0],
        [self scaleConstraint:[content.topAnchor constraintEqualToAnchor:item.topAnchor constant:13] minimum:0],
        [self scaleConstraint:[content.bottomAnchor constraintEqualToAnchor:item.bottomAnchor constant:-13] minimum:0],
        [self scaleConstraint:[item.heightAnchor constraintGreaterThanOrEqualToConstant:86] minimum:0]]];
    [self.stack addArrangedSubview:item];
}
- (void)buildRows {
    NSDictionary *data=self.data;
    NSString *author=DY778ShareString(data[@"author"]),*avatar=DY778ShareString(data[@"avatar"]);
    if (DY778Bool(@"shareParser.showAuthor") && (author.length || avatar.length)) {
        UIStackView *identity=[UIStackView new]; identity.axis=UILayoutConstraintAxisVertical;
        [self scaleSpacing:identity value:8]; identity.alignment=UIStackViewAlignmentCenter;
        if (avatar.length && DY778Bool(@"shareParser.showAvatar")) {
            UIImageView *portrait=[UIImageView new]; portrait.translatesAutoresizingMaskIntoConstraints=NO;
            [self scaleRadius:portrait value:28]; portrait.clipsToBounds=YES; portrait.contentMode=UIViewContentModeScaleAspectFill;
            portrait.backgroundColor=UIColor.tertiarySystemFillColor;
            [self scaleConstraint:[portrait.widthAnchor constraintEqualToConstant:56] minimum:44].active=YES; [self scaleConstraint:[portrait.heightAnchor constraintEqualToConstant:56] minimum:44].active=YES;
            [identity addArrangedSubview:portrait];
            portrait.userInteractionEnabled=YES; portrait.isAccessibilityElement=YES;
            portrait.accessibilityLabel=@"作者头像"; portrait.accessibilityHint=@"轻点保存到相册"; portrait.accessibilityTraits=UIAccessibilityTraitButton;
            [portrait addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(saveAvatar)]];
            self.avatarLoad=[DY778ShareAvatarLoad preview:self.data imageView:portrait];
        }
        UIButton *name=[DY778ShareWrappingButton buttonWithType:UIButtonTypeSystem]; [name setTitle:author.length ? author : @"作品作者" forState:UIControlStateNormal];
        [self scaleFont:name.titleLabel style:UIFontTextStyleHeadline minimum:15]; name.tintColor=UIColor.labelColor;
        name.titleLabel.numberOfLines=0; name.titleLabel.lineBreakMode=NSLineBreakByWordWrapping; name.titleLabel.textAlignment=NSTextAlignmentCenter;
        name.accessibilityValue=author; [name addTarget:self action:@selector(copyChip:) forControlEvents:UIControlEventTouchUpInside];
        [identity addArrangedSubview:name]; [name.widthAnchor constraintLessThanOrEqualToAnchor:identity.widthAnchor].active=YES;
        [self.stack addArrangedSubview:identity];
    }
    NSMutableArray *chips=[NSMutableArray new];
    if (DY778Bool(@"shareParser.showViews") && [self viewsText].length) [chips addObject:@{@"value":[NSString stringWithFormat:@"播放量：%@",[self viewsText]],@"color":UIColor.systemOrangeColor,@"action":@"views"}];
    for (NSArray *field in @[
        @[@"likes",@"shareParser.showLikes",@"点赞数",UIColor.systemRedColor],
        @[@"comments",@"shareParser.showComments",@"评论数",UIColor.systemBlueColor],
        @[@"favorites",@"shareParser.showFavorites",@"收藏数",UIColor.systemOrangeColor],
        @[@"shares",@"shareParser.showShares",@"分享数",UIColor.systemTealColor],
        @[@"downloads",@"shareParser.showDownloads",@"下载数",UIColor.systemIndigoColor],
        @[@"recommendations",@"shareParser.showRecommendations",@"推荐数",UIColor.systemPinkColor]]) {
        NSString *value=DY778ShareString(data[field[0]]);
        if (value.length && DY778Bool(field[1])) [chips addObject:@{@"value":[NSString stringWithFormat:@"%@：%@",field[2],value],@"copy":value,@"color":field[3],@"stat":@YES}];
    }
    if (DY778Bool(@"shareParser.showDate") && DY778ShareString(data[@"date"]).length) [chips addObject:@{@"value":[@"发布时间：" stringByAppendingString:data[@"date"]],@"copy":data[@"date"],@"color":UIColor.systemPurpleColor}];
    if (DY778Bool(@"shareParser.showIP") && DY778ShareString(data[@"ip"]).length) [chips addObject:@{@"value":[@"发布 IP 属地：" stringByAppendingString:data[@"ip"]],@"copy":data[@"ip"],@"color":UIColor.systemTealColor}];
    if (DY778Bool(@"shareParser.showBio") && DY778ShareString(data[@"bio"]).length) [chips addObject:@{@"value":[@"作者简介：" stringByAppendingString:data[@"bio"]],@"copy":data[@"bio"],@"color":UIColor.systemIndigoColor}];
    [self addChips:chips];
    if (DY778Bool(@"shareParser.showCaption")) [self captionBlock:DY778ShareString(data[@"caption"])];
    if (DY778Bool(@"shareParser.showVideo")) for (NSUInteger index=0;index<self.mediaItems.count;index++) {
        NSDictionary *entry=self.mediaItems[index]; NSString *kind=DY778ShareString(entry[@"kind"]);
        BOOL live=[kind isEqual:@"live"],video=[kind isEqual:@"video"];
        NSString *url=DY778ShareString(entry[live || video ? @"videoURL" : @"imageURL"]);
        NSString *heading=video ? @"视频原画" : [NSString stringWithFormat:@"第 %lu 张 · %@原画",(unsigned long)index+1,live ? @"实况" : @"图片"];
        NSMutableArray *details=[NSMutableArray arrayWithObject:live ? @"照片 + 动态视频" : @"原画"];
        NSString *size=live ? @"" : DY778ShareString(entry[@"size"]); if (!size.length && video) size=DY778ShareString(data[@"size"]);
        NSString *fps=DY778ShareString(entry[@"fps"]); if (!fps.length && video) fps=DY778ShareString(data[@"fps"]);
        if (size.length) [details addObject:[@"大小：" stringByAppendingString:size]];
        if (fps.length) [details addObject:[NSString stringWithFormat:@"帧率：%@%@",fps,[fps.lowercaseString containsString:@"fps"] ? @"" : @" fps"]];
        [self addMediaCapsule:url heading:heading detail:[details componentsJoinedByString:@" · "] index:index music:NO tint:live ? UIColor.systemPurpleColor : UIColor.systemBlueColor];
    }
    if (DY778Bool(@"shareParser.showMusic")) {
        NSString *url=DY778ShareString(data[@"music"]),*name=DY778ShareString(data[@"musicName"]);
        if (url.length) [self addMediaCapsule:url heading:@"背景音乐" detail:name.length ? name : @"MP3 音频" index:0 music:YES tint:UIColor.systemIndigoColor];
    }
}
@end

static BOOL DY778SharePanelClass(id object) {
    for (NSString *name in @[@"AWESharePanelViewController",@"AWESharePanelContainerViewController",@"AWESharePanelController"]) {
        Class cls=NSClassFromString(name); if (cls && [object isKindOfClass:cls]) return YES;
    }
    return NO;
}
static UIViewController *DY778ShareOriginController(id component) {
    id host=DY778ShareRead(DY778ShareRead(component,@"context"),@"hostViewController");
    if (DY778SharePanelClass(host)) return host;
    UIView *view=DY778ShareRead(component,@"componentView"); NSUInteger depth=0;
    for (UIResponder *responder=view;responder && depth++<64;responder=responder.nextResponder) {
        if (![responder isKindOfClass:UIViewController.class]) continue;
        NSUInteger parents=0;
        for (UIViewController *controller=(id)responder;controller && parents++<24;controller=controller.parentViewController)
            if (DY778SharePanelClass(controller)) return controller;
    }
    return nil;
}

static BOOL DY778ShareHasData(NSDictionary *data) {
    if (DY778ShareParserMediaItems(data).count) return YES;
    for (NSString *key in @[@"author",@"avatar",@"bio",@"video",@"music",@"musicName",@"caption",@"views",@"viewsExact",@"date",@"ip",@"likes",@"comments",@"favorites",@"shares",@"downloads",@"recommendations"])
        if (DY778ShareString(data[key]).length) return YES;
    return NO;
}

static void DY778ShareShowResult(UIViewController *host,NSDictionary *result,NSUInteger generation) {
    NSCAssert(NSThread.isMainThread,@"Share presentation must use main queue");
    if (generation!=DY778ShareParseGeneration) return;
    if (!DY778ShareHasData(result)) { DY778ShowToast(@"share.parse",@"接口未返回可显示的作品资料",NO,NO); return; }
    UIViewController *top=DY778TopController();
    BOOL sameHost=NO;
    for (UIViewController *parent=host;parent;parent=parent.parentViewController) if (parent==top) { sameHost=YES; break; }
    for (UIViewController *parent=top;parent;parent=parent.parentViewController) if (parent==host) { sameHost=YES; break; }
    if (UIApplication.sharedApplication.applicationState!=UIApplicationStateActive || !host.viewIfLoaded.window ||
        !sameHost || top.presentedViewController || top.isBeingDismissed) {
        DY778ShowToast(@"share.parse",[result[@"source"] hasPrefix:@"daily:"] ? @"请从日常作品分享栏重新打开解析" : @"解析完成，结果已缓存；可从该作品分享栏再次打开",NO,YES); return;
    }
    DY778ShareParseCard *card=[DY778ShareParseCard new]; card.data=result;
    card.modalPresentationStyle=UIModalPresentationOverFullScreen; card.modalTransitionStyle=UIModalTransitionStyleCrossDissolve;
    [top presentViewController:card animated:YES completion:^{
        DY778ShowToast(@"share.parse",@"解析成功",NO,YES);
        UIImpactFeedbackGenerator *feedback=[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight]; [feedback impactOccurred];
    }];
}

static void DY778SharePresentLocal(UIViewController *panel,UIViewController *host,id aweme,NSString *url,NSUInteger generation) {
    NSDictionary *local=DY778ShareParserLocalMedia(aweme,url);
    if (!DY778ShareHasData(local)) {
        DY778ShowToast(@"share.parse",@"尚未取得作品资料，请播放后重试",NO,NO); return;
    }
    __weak UIViewController *weakHost=host;
    dispatch_block_t show=^{
        dispatch_async(dispatch_get_main_queue(),^{
            if (generation==DY778ShareParseGeneration) DY778ShareShowResult(weakHost,local,generation);
        });
    };
    SEL dismiss=NSSelectorFromString(@"dismissAnimated:completion:");
    if (DY778ShareCanDismiss(panel,dismiss)) ((void(*)(id,SEL,BOOL,id))objc_msgSend)(panel,dismiss,YES,[show copy]);
    else if (panel.presentingViewController) [panel dismissViewControllerAnimated:YES completion:show];
    else show();
}

static void DY778SharePresent(UIViewController *panel,id context) {
    NSCAssert(NSThread.isMainThread,@"Share parsing must start on main queue");
    id share=DY778ShareRead(context,@"shareContext") ?: context;
    id aweme=DY778ShareRead(share,@"aweme");
    if (!aweme) aweme=DY778ShareRead(share,@"awemeInfo");
    if (!aweme) aweme=DY778ShareRead(share,@"model");
    NSUInteger generation=++DY778ShareParseGeneration;
    [DY778ShareActiveTask cancel]; DY778ShareActiveTask=nil;
    UIViewController *host=panel.presentingViewController;
    if (!host) { id from=DY778ShareRead(share,@"fromVC"); if ([from isKindOfClass:UIViewController.class]) host=from; }
    if (!host) { id root=DY778ShareRead(panel,@"rootViewController"); if ([root isKindOfClass:UIViewController.class]) host=root; }
    if (!host) host=panel.parentViewController;
    if (!host) { DY778ShowToast(@"share.parse",@"暂未取得作品界面，请重新打开分享栏",NO,NO); return; }
    if (DY778ShareParserIsDailyWork(aweme)) {
        NSDictionary *media=DY778ShareParserDailyMedia(aweme);
        if (!DY778ShareHasData(media)) {
            DY778ShowToast(@"share.parse",@"尚未取得日常作品资料，请播放后重试",NO,NO); return;
        }
        __weak UIViewController *dailyHost=host;
        dispatch_block_t show=^{
            dispatch_async(dispatch_get_main_queue(),^{
                if (generation==DY778ShareParseGeneration) DY778ShareShowResult(dailyHost,media,generation);
            });
        };
        SEL dismiss=NSSelectorFromString(@"dismissAnimated:completion:");
        if (DY778ShareCanDismiss(panel,dismiss)) ((void(*)(id,SEL,BOOL,id))objc_msgSend)(panel,dismiss,YES,[show copy]);
        else if (panel.presentingViewController) [panel dismissViewControllerAnimated:YES completion:show];
        else show();
        return;
    }
    if (!DY778ShareParserAllowsExternalParsing(aweme)) {
        DY778ShowToast(@"share.parse",@"当前作品明确非公开或受限，未发送至外部解析器",NO,NO); return;
    }
    NSString *url=DY778ShareString(DY778ShareRead(aweme,@"shareURL"));
    if (!url.length) url=DY778ShareString(DY778ShareRead(DY778ShareRead(aweme,@"shareInfo"),@"shareUrl"));
    NSURL *shareURL=[NSURL URLWithString:url];
    if (![@[@"http",@"https"] containsObject:shareURL.scheme.lowercaseString] || !shareURL.host.length) {
        DY778SharePresentLocal(panel,host,aweme,url ?: @"",generation); return;
    }
    NSString *endpoint=DY778String(@"shareParser.endpoint");
    if (!endpoint.length || ![endpoint hasSuffix:@"url="]) { DY778SharePresentLocal(panel,host,aweme,url,generation); return; }
    NSCharacterSet *unreserved=[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~"];
    NSString *encoded=[url stringByAddingPercentEncodingWithAllowedCharacters:unreserved];
    NSURL *requestURL=[NSURL URLWithString:[endpoint stringByAppendingString:encoded ?: @""]];
    if (!requestURL || ![@[@"http",@"https"] containsObject:requestURL.scheme.lowercaseString] || !requestURL.host.length) {
        DY778SharePresentLocal(panel,host,aweme,url,generation); return;
    }
    NSString *cacheKey=DY778ShareCacheKey(endpoint,url);
    __weak UIViewController *weakHost=host;
    DY778ShowToast(@"share.parse",@"正在解析作品…",YES,NO);
    dispatch_block_t begin=^{
        dispatch_async(dispatch_get_main_queue(),^{
            if (generation!=DY778ShareParseGeneration) return;
            if (!DY778ShareParserAllowsExternalParsing(aweme)) {
                DY778ShowToast(@"share.parse",@"作品可见性已变化，已停止外部解析；请重新打开分享栏",NO,NO); return;
            }
            NSDictionary *cached=DY778ShareCached(cacheKey);
            if (cached) {
                cached=DY778ShareParserApplyingPostMetadata(cached,aweme);
                DY778ShareSave(cacheKey,cached);
                DY778ShareShowResult(weakHost,cached,generation);
                return;
            }
            NSMutableURLRequest *request=[NSMutableURLRequest requestWithURL:requestURL cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:20];
            DY778ShareActiveTask=[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *bytes,NSURLResponse *response,NSError *error) {
                NSHTTPURLResponse *http=[response isKindOfClass:NSHTTPURLResponse.class] ? (id)response : nil;
                id json=bytes.length<=4*1024*1024 ? [NSJSONSerialization JSONObjectWithData:bytes ?: [NSData data] options:NSJSONReadingFragmentsAllowed error:nil] : nil;
                NSDictionary *mapped=DY778ShareParserMappedResult(json,url);
                dispatch_async(dispatch_get_main_queue(),^{
                    NSDictionary *enriched=DY778ShareParserApplyingPostMetadata(mapped,aweme);
                    if (generation!=DY778ShareParseGeneration) return;
                    DY778ShareActiveTask=nil;
                    if (!DY778ShareParserAllowsExternalParsing(aweme)) {
                        DY778ShowToast(@"share.parse",@"作品可见性已变化，未缓存外部解析结果",NO,NO); return;
                    }
                    if (error || !http || http.statusCode<200 || http.statusCode>=300 || !DY778ShareHasData(enriched)) {
                        NSDictionary *local=DY778ShareParserLocalMedia(aweme,url);
                        if (DY778ShareHasData(local)) { DY778ShareShowResult(weakHost,local,generation); return; }
                        NSString *message=error.localizedDescription ?: (http && (http.statusCode<200 || http.statusCode>=300) ?
                            [NSString stringWithFormat:@"解析服务返回 HTTP %ld",(long)http.statusCode] : @"解析未返回有效作品数据");
                        DY778ShowToast(@"share.parse",message,NO,NO); return;
                    }
                    DY778ShareSave(cacheKey,enriched);
                    DY778ShareShowResult(weakHost,enriched,generation);
                });
            }];
            [DY778ShareActiveTask resume];
        });
    };
    SEL dismiss=NSSelectorFromString(@"dismissAnimated:completion:");
    if (DY778ShareCanDismiss(panel,dismiss)) ((void(*)(id,SEL,BOOL,id))objc_msgSend)(panel,dismiss,YES,[begin copy]);
    else if (panel.presentingViewController) [panel dismissViewControllerAnimated:YES completion:begin];
    else begin();
}

static BOOL DY778ShareIsParserIndex(id component,id collection,NSIndexPath *indexPath) {
    if (![indexPath isKindOfClass:NSIndexPath.class] || indexPath.section!=0 || indexPath.item<0 || !DY778ShareParserModel) return NO;
    NSArray *collections=DY778ShareRead(component,@"collectionViewList");
    if (![collections isKindOfClass:NSArray.class]) return NO;
    NSUInteger row=[collections indexOfObjectIdenticalTo:collection];
    NSArray *rows=DY778ShareRead(DY778ShareComponentManager(component),@"dataSource");
    if (![rows isKindOfClass:NSArray.class] || row>=rows.count || ![rows[row] isKindOfClass:NSArray.class]) return NO;
    NSArray *items=rows[row];
    return (NSUInteger)indexPath.item<items.count && items[indexPath.item]==DY778ShareParserModel;
}
static double DY778ShareAdapterMetric(id component,NSUInteger scene,double fallback) {
    id adapter=DY778ShareRead(DY778ShareRead(component,@"context"),@"bigFontAdapter");
    SEL selector=NSSelectorFromString(@"valueInScene:");
    NSMethodSignature *signature=[adapter methodSignatureForSelector:selector];
    if (!signature || signature.numberOfArguments!=3 || strcmp(signature.methodReturnType,@encode(double)) || strcmp([signature getArgumentTypeAtIndex:2],@encode(NSUInteger))) return fallback;
    double value=((double(*)(id,SEL,NSUInteger))objc_msgSend)(adapter,selector,scene);
    return isfinite(value) && value>=8 && value<=96 ? value : fallback;
}
static UIUserInterfaceStyle DY778ShareHostStyle(id component,UICollectionView *collection) {
    id manager=DY778ShareComponentManager(component);
    for (id row in DY778ShareOriginalRows(manager,nil)) if ([row isKindOfClass:NSArray.class])
        for (id model in row) {
            id value=DY778ShareRead(model,@"preferTheme"); NSString *theme=[value isKindOfClass:NSString.class] ? [value lowercaseString] : @"";
            if ([theme isEqual:@"dark"]) return UIUserInterfaceStyleDark;
            if ([theme isEqual:@"light"]) return UIUserInterfaceStyleLight;
        }
    for (UIView *view=collection; view; view=view.superview) {
        UIColor *color=[view.backgroundColor resolvedColorWithTraitCollection:view.traitCollection];
        CGFloat r=0,g=0,b=0,a=0;
        if ([color getRed:&r green:&g blue:&b alpha:&a] && a>.85)
            return .2126*r+.7152*g+.0722*b<.5 ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    }
    return collection.traitCollection.userInterfaceStyle==UIUserInterfaceStyleDark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
}
static void DY778ShareOpenParser(id component) {
    UIViewController *panel=DY778ShareOriginController(component);
    id context=DY778ShareRead(component,@"context");
    if (!DY778ShareRead(context,@"shareContext")) context=DY778ShareRead(panel,@"currentShareContext") ?: context;
    DY778SharePresent(panel,context);
}
@interface DY778ShareParseEntryCell : UICollectionViewCell
@property(nonatomic,strong) UIView *circle;
@property(nonatomic,strong) UIImageView *icon;
@property(nonatomic,strong) UILabel *titleLabel;
@property(nonatomic,weak) id component;
@property(nonatomic,weak) UICollectionView *collection;
@property(nonatomic,copy) NSArray *renderKey;
@property(nonatomic,strong) UIFont *neighborFont;
@property(nonatomic) CGFloat neighborFontSize;
- (void)configure:(id)component collection:(UICollectionView *)collection;
@end
@implementation DY778ShareParseEntryCell
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self=[super initWithFrame:frame])) return nil;
    self.backgroundColor=UIColor.clearColor; self.contentView.backgroundColor=UIColor.clearColor;
    self.circle=[UIView new]; self.circle.clipsToBounds=YES;
    self.icon=[[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"sparkles" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:24 weight:UIImageSymbolWeightSemibold]]];
    self.icon.contentMode=UIViewContentModeScaleAspectFit;
    self.titleLabel=[UILabel new]; self.titleLabel.text=@"解析作品"; self.titleLabel.textAlignment=NSTextAlignmentCenter;
    self.titleLabel.numberOfLines=1; self.titleLabel.adjustsFontSizeToFitWidth=YES; self.titleLabel.minimumScaleFactor=.8;
    [self.contentView addSubview:self.circle]; [self.circle addSubview:self.icon]; [self.contentView addSubview:self.titleLabel];
    self.isAccessibilityElement=YES; self.accessibilityLabel=@"解析作品"; self.accessibilityHint=@"解析当前作品";
    return self;
}
- (void)configure:(id)component collection:(UICollectionView *)collection {
    if (self.component==component && self.collection==collection) return;
    self.component=component; self.collection=collection; [self setNeedsLayout];
}
- (void)prepareForReuse { [super prepareForReuse]; self.component=nil; self.collection=nil; self.neighborFont=nil; self.renderKey=nil; }
- (void)traitCollectionDidChange:(UITraitCollection *)previous { [super traitCollectionDidChange:previous]; [self setNeedsLayout]; }
- (void)awe_themeDidChange:(long long)theme { [self setNeedsLayout]; }
- (void)layoutSubviews {
    [super layoutSubviews];
    if (!self.component || !self.collection) return;
    UIUserInterfaceStyle style=DY778ShareHostStyle(self.component,self.collection);
    if (self.overrideUserInterfaceStyle!=style) self.overrideUserInterfaceStyle=style;
    CGFloat side=DY778ShareAdapterMetric(self.component,40,56);
    CGFloat inner=side*.5;
    CGFloat fontSize=DY778ShareAdapterMetric(self.component,42,12);
    if (self.neighborFontSize!=fontSize) self.neighborFont=nil;
    self.neighborFontSize=fontSize;
    UIFont *font=self.neighborFont ?: [UIFont systemFontOfSize:fontSize weight:UIFontWeightRegular];
    for (UICollectionViewCell *neighbor in self.collection.visibleCells) {
        if (![NSStringFromClass(neighbor.class) isEqual:@"AWESharePanelFunctionCell"]) continue;
        UILabel *label=DY778ShareRead(neighbor,@"titleLabel");
        if ([label isKindOfClass:UILabel.class] && label.font) { font=label.font; self.neighborFont=font; }
        break;
    }
    CGFloat width=CGRectGetWidth(self.contentView.bounds),height=CGRectGetHeight(self.contentView.bounds);
    CGFloat scale=self.window.screen.scale ?: UIScreen.mainScreen.scale;
    UIColor *accent=[DY778Accent() resolvedColorWithTraitCollection:self.traitCollection];
    NSArray *key=@[@(style),@(side),font,accent,@(width),@(height),@(scale)];
    if ([self.renderKey isEqual:key]) return;
    self.renderKey=key;
    [UIView performWithoutAnimation:^{
        self.titleLabel.font=font;
        self.titleLabel.textColor=[UIColor colorWithWhite:style==UIUserInterfaceStyleDark ? .96 : .12 alpha:1];
        self.circle.backgroundColor=[UIColor colorWithWhite:style==UIUserInterfaceStyleDark ? .20 : .94 alpha:1];
        self.icon.tintColor=accent;
        self.circle.frame=CGRectMake((width-side)/2,0,side,side); self.circle.layer.cornerRadius=side*.5;
        self.icon.frame=CGRectMake((side-inner)/2,(side-inner)/2,inner,inner);
        CGFloat titleHeight=ceil(font.lineHeight*scale)/scale;
        self.titleLabel.frame=CGRectMake(-4,MAX(side+6,height-titleHeight),width+8,titleHeight);
    }];
}
@end
static UICollectionViewCell *DY778ShareParserCell(id component,UICollectionView *collection,NSIndexPath *indexPath) {
    static NSString *identifier=@"DY778.ShareParser.Entry";
    if (!objc_getAssociatedObject(collection,&DY778ShareCellRegisteredKey)) {
        [collection registerClass:DY778ShareParseEntryCell.class forCellWithReuseIdentifier:identifier];
        objc_setAssociatedObject(collection,&DY778ShareCellRegisteredKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    DY778ShareParseEntryCell *cell=[collection dequeueReusableCellWithReuseIdentifier:identifier forIndexPath:indexPath];
    [cell configure:component collection:collection]; return cell;
}

static void DY778ShareInstallFunctionHooks(Class cls) {
    SEL heightSelector=NSSelectorFromString(@"componentHeight");
    if (![DY778ShareHooks containsObject:@"height"]) {
        Method method=class_getInstanceMethod(cls,heightSelector);
        NSMethodSignature *signature=method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
        if (signature.numberOfArguments==2 && !strcmp(signature.methodReturnType,@encode(double))) {
            __block IMP original=NULL;
            IMP replacement=imp_implementationWithBlock(^double(id component) {
                id manager=DY778ShareComponentManager(component);
                NSArray *rows=DY778ShareRead(manager,@"dataSource");
                if ([rows isKindOfClass:NSArray.class] && rows.count==0 && !DY778Bool(@"shareParser.showParserButton")) return 0;
                return ((double(*)(id,SEL))original)(component,heightSelector);
            });
            if (DY778Hook(cls,heightSelector,replacement,&original)) [DY778ShareHooks addObject:@"height"];
            else imp_removeBlock(replacement);
        }
    }
    SEL cellSelector=NSSelectorFromString(@"collectionView:cellForItemAtIndexPath:");
    if (![DY778ShareHooks containsObject:@"cell"]) {
        Method method=class_getInstanceMethod(cls,cellSelector);
        NSMethodSignature *signature=method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
        if (signature.numberOfArguments==4 && DY778ShareObjectType(signature.methodReturnType) &&
            DY778ShareObjectType([signature getArgumentTypeAtIndex:2]) && DY778ShareObjectType([signature getArgumentTypeAtIndex:3])) {
            __block IMP original=NULL;
            IMP replacement=imp_implementationWithBlock(^id(id component,id collection,NSIndexPath *indexPath) {
                if (DY778ShareIsParserIndex(component,collection,indexPath)) return DY778ShareParserCell(component,collection,indexPath);
                return ((id(*)(id,SEL,id,id))original)(component,cellSelector,collection,indexPath);
            });
            if (DY778Hook(cls,cellSelector,replacement,&original)) [DY778ShareHooks addObject:@"cell"];
            else imp_removeBlock(replacement);
        }
    }
    SEL selectSelector=NSSelectorFromString(@"collectionView:didSelectItemAtIndexPath:");
    if (![DY778ShareHooks containsObject:@"select"]) {
        Method method=class_getInstanceMethod(cls,selectSelector);
        NSMethodSignature *signature=method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
        if (signature.numberOfArguments==4 && !strcmp(signature.methodReturnType,"v") &&
            DY778ShareObjectType([signature getArgumentTypeAtIndex:2]) && DY778ShareObjectType([signature getArgumentTypeAtIndex:3])) {
            __block IMP original=NULL;
            IMP replacement=imp_implementationWithBlock(^(id component,id collection,NSIndexPath *indexPath) {
                if (DY778ShareIsParserIndex(component,collection,indexPath)) { DY778ShareOpenParser(component); return; }
                ((void(*)(id,SEL,id,id))original)(component,selectSelector,collection,indexPath);
            });
            if (DY778Hook(cls,selectSelector,replacement,&original)) [DY778ShareHooks addObject:@"select"];
            else imp_removeBlock(replacement);
        }
    }
    SEL displaySelector=NSSelectorFromString(@"collectionView:willDisplayCell:forItemAtIndexPath:");
    if (![DY778ShareHooks containsObject:@"display"]) {
        Method method=class_getInstanceMethod(cls,displaySelector);
        NSMethodSignature *signature=method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
        if (signature.numberOfArguments==5 && !strcmp(signature.methodReturnType,"v") &&
            DY778ShareObjectType([signature getArgumentTypeAtIndex:2]) &&
            DY778ShareObjectType([signature getArgumentTypeAtIndex:3]) &&
            DY778ShareObjectType([signature getArgumentTypeAtIndex:4])) {
            __block IMP original=NULL;
            IMP replacement=imp_implementationWithBlock(^(id component,id collection,id cell,NSIndexPath *indexPath) {
                if (DY778ShareIsParserIndex(component,collection,indexPath)) {
                    if ([cell isKindOfClass:DY778ShareParseEntryCell.class]) [(DY778ShareParseEntryCell *)cell configure:component collection:collection];
                    return;
                }
                ((void(*)(id,SEL,id,id,id))original)(component,displaySelector,collection,cell,indexPath);
            });
            if (DY778Hook(cls,displaySelector,replacement,&original)) [DY778ShareHooks addObject:@"display"];
            else imp_removeBlock(replacement);
        }
    }
}

static void DY778ShareRebuildComponents(void) {
    DY778ShareLegacyRefresh();
    for (id component in DY778ShareComponents.allObjects) {
        UIViewController *panel=DY778ShareOriginController(component);
        UIView *view=DY778ShareRead(component,@"componentView");
        if (![view isKindOfClass:UIView.class] || !view.window || !panel.viewIfLoaded.window || panel.isBeingDismissed ||
            ![view isDescendantOfView:panel.viewIfLoaded]) continue;
        id manager=DY778ShareComponentManager(component);
        BOOL changed=DY778ShareRefreshComponent(component);
        NSArray *visibleRows=DY778ShareRead(manager,@"dataSource");
        if (![visibleRows isKindOfClass:NSArray.class]) continue;
        BOOL hidden=visibleRows.count==0 && !DY778Bool(@"shareParser.showParserButton");
        static char hiddenByMenu;
        NSNumber *previousAccessibility=objc_getAssociatedObject(view,&hiddenByMenu);
        if (hidden && !view.hidden) {
            if (!previousAccessibility) objc_setAssociatedObject(view,&hiddenByMenu,@(view.accessibilityElementsHidden),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            view.hidden=YES; view.accessibilityElementsHidden=YES;
        } else if (!hidden && previousAccessibility) {
            view.hidden=NO; view.accessibilityElementsHidden=previousAccessibility.boolValue;
            objc_setAssociatedObject(view,&hiddenByMenu,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        } else if (!changed) continue;
        [view setNeedsLayout];
        id sheet=DY778ShareRead(panel,@"sheet");
        SEL update=NSSelectorFromString(@"updateUI");
        Method updater=sheet ? class_getInstanceMethod(object_getClass(sheet),update) : NULL;
        NSMethodSignature *signature=updater ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(updater)] : nil;
        if (signature.numberOfArguments==2 && !strcmp(signature.methodReturnType,"v"))
            ((void(*)(id,SEL))objc_msgSend)(sheet,update);
        [panel.viewIfLoaded setNeedsLayout];
    }
}

void DY778InstallShareParser(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DY778InstallShareParser(); }); return; }
    if (!DY778ShareHooks) DY778ShareHooks=[NSMutableSet new];
    if (!DY778ShareManagers) DY778ShareManagers=[NSHashTable weakObjectsHashTable];
    if (!DY778ShareComponents) DY778ShareComponents=[NSHashTable weakObjectsHashTable];
    DY778ShareLegacyInstall(^(UIViewController *panel,id context){ DY778SharePresent(panel,context); });
    DY778ShareInstallDataHook();
    Class cls=NSClassFromString(@"AWESharePanelFunctionsComponent");
    if (cls) DY778ShareInstallFunctionHooks(cls);
    if (cls && ![DY778ShareHooks containsObject:@"mount"]) {
        SEL selector=NSSelectorFromString(@"componentDidMounted:"); Method method=class_getInstanceMethod(cls,selector);
        NSMethodSignature *signature=method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
        if (signature.numberOfArguments==3 && !strcmp(signature.methodReturnType,"v") && [signature getArgumentTypeAtIndex:2][0]=='@') {
            __block IMP original=NULL;
            IMP replacement=imp_implementationWithBlock(^(id object,id host) {
                ((void(*)(id,SEL,id))original)(object,selector,host); [DY778ShareComponents addObject:object];
                DY778ShareRefreshComponent(object);
            });
            if (DY778Hook(cls,selector,replacement,&original)) [DY778ShareHooks addObject:@"mount"];
            else imp_removeBlock(replacement);
        }
    }
    if (cls && ![DY778ShareHooks containsObject:@"create"]) {
        SEL selector=NSSelectorFromString(@"createCollectionViewList"); Method method=class_getInstanceMethod(cls,selector);
        NSMethodSignature *signature=method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
        if (signature.numberOfArguments==2 && !strcmp(signature.methodReturnType,"v")) {
            __block IMP original=NULL;
            IMP replacement=imp_implementationWithBlock(^(id object) {
                DY778ShareCreateRows(object,selector,original);
            });
            if (DY778Hook(cls,selector,replacement,&original)) [DY778ShareHooks addObject:@"create"];
            else imp_removeBlock(replacement);
        }
    }
    if (cls) DY778ShareInstallApplyHook(cls);
    static dispatch_once_t observerOnce;
    dispatch_once(&observerOnce,^{
        [NSNotificationCenter.defaultCenter addObserverForName:DY778PreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue
            usingBlock:^(NSNotification *note) {
                NSString *key=note.userInfo[@"key"];
                if ([@[@"shareParser.rulesV2",@"shareParser.hiddenTitles",@"shareParser.hideEnabled",@"shareParser.showParserButton"] containsObject:key])
                    DY778ShareRebuildComponents();
            }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil
            usingBlock:^(NSNotification *note) {
                BOOL relevant=NO;
                for (NSString *name in note.userInfo[NSLoadedClasses])
                    if ([@[@"AWESharePanelFunctionsComponent",@"AWESharePanelFunctionsDataManager",@"AWESharePanelFunctionCellViewModel",@"AWESharePanelController",@"AWEShareRowView",@"AWEShareItem"] containsObject:name]) { relevant=YES; break; }
                if (relevant) dispatch_async(dispatch_get_main_queue(),^{ DY778InstallShareParser(); });
            }];
    });
}
