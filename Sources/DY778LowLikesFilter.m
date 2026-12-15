// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LowLikesFilter.h"
#import "DY778Core.h"
#import <math.h>

static NSNumber *DY778LowLikesCount(id raw) {
    if ([raw isKindOfClass:NSNumber.class]) {
        double n=[raw doubleValue];
        return isfinite(n) && n>=0 && n<=1e15 ? @(floor(n)) : nil;
    }
    if (![raw isKindOfClass:NSString.class] || [raw length]>32) return nil;
    NSString *text=[raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    text=[[text stringByReplacingOccurrencesOfString:@"," withString:@""] lowercaseString];

    if ([text containsString:@"+"]) return nil;
    if ([text hasSuffix:@"赞"]) text=[text substringToIndex:text.length-1];
    double scale=1;
    NSString *suffix=text.length ? [text substringFromIndex:text.length-1] : @"";
    if ([@[@"亿",@"万",@"w",@"千",@"k"] containsObject:suffix]) {
        scale=[suffix isEqual:@"亿"] ? 1e8 : ([@[@"万",@"w"] containsObject:suffix] ? 1e4 : 1e3);
        text=[text substringToIndex:text.length-1];
    }
    if (!text.length || [text rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789."] invertedSet]].location!=NSNotFound) return nil;
    NSScanner *scanner=[NSScanner scannerWithString:text]; double n=0;
    return [scanner scanDouble:&n] && scanner.isAtEnd && isfinite(n) && n>=0 && n*scale<=1e15 ? @(floor(n*scale)) : nil;
}
static NSNumber *DY778LowLikesForModel(id model) {
    Class cls=NSClassFromString(@"AWEAwemeModel");
    if (!cls || ![model isKindOfClass:cls]) return nil;
    id scene=DY778Read(model,@"referString");
    if ([scene isKindOfClass:NSString.class] && [scene length] && ![scene isEqual:@"homepage_hot"]) return nil;
    id identifier=DY778Read(model,@"itemID");
    if (![identifier isKindOfClass:NSString.class] || ![identifier length]) return nil;
    if ([DY778Read(model,@"awemeType") integerValue]==101 || DY778Read(model,@"liveRoomModel") ||
        [DY778Read(model,@"isAds") boolValue]) return nil;
    id statistics=DY778Read(model,@"statistics");
    NSNumber *count=DY778LowLikesCount(DY778Read(statistics,@"diggCount"));
    if (!count) count=DY778LowLikesCount(DY778Read(statistics,@"digg_count"));
    return count;
}
static id DY778LowLikesFilter(id value) {
    if (!DY778Bool(@"feed.lowLikes.enabled") || ![value isKindOfClass:NSArray.class] || ![value count] || [value count]>512) return value;
    double threshold=DY778Number(@"feed.lowLikes.minimum");
    if (!isfinite(threshold) || threshold<1 || threshold>1000000000 || floor(threshold)!=threshold) return value;
    NSMutableArray *kept=[NSMutableArray arrayWithCapacity:[value count]];
    id best=nil; double highest=-1;
    for (id model in value) {
        NSNumber *count=DY778LowLikesForModel(model);
        if (!count || count.doubleValue>=threshold) [kept addObject:model];
        else if (count.doubleValue>highest) { highest=count.doubleValue; best=model; }
    }

    if (!kept.count && best) [kept addObject:best];
    return kept.count==[value count] ? value : [kept copy];
}
static NSMutableSet *DLLHooks;
static void DLLInstall(NSString *name,BOOL refresh) {
    if ([DLLHooks containsObject:name]) return;
    Class cls=NSClassFromString(@"AWEHotListDataController"); SEL selector=NSSelectorFromString(name);
    Method method=class_getInstanceMethod(cls,selector);
    if (!method || method_getNumberOfArguments(method)!=(refresh ? 5 : 4)) return;
    NSMethodSignature *signature=[NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.methodReturnType[0]!='@' || [signature getArgumentTypeAtIndex:2][0]!='@' ||
        (refresh && !strchr("BcC",[signature getArgumentTypeAtIndex:3][0])) ||
        [signature getArgumentTypeAtIndex:refresh ? 4 : 3][0]!='@') return;
    __block IMP original=NULL;

    IMP replacement=refresh ? imp_implementationWithBlock(^id(id owner,id array,BOOL clean,id requestID) {
        id filtered=array;
        @try { filtered=DY778LowLikesFilter(array); } @catch (__unused NSException *e) { }
        return ((id (*)(id,SEL,id,BOOL,id))original)(owner,selector,filtered,clean,requestID);
    }) : imp_implementationWithBlock(^id(id owner,id array,id requestID) {
        id filtered=array;
        @try { filtered=DY778LowLikesFilter(array); } @catch (__unused NSException *e) { }
        return ((id (*)(id,SEL,id,id))original)(owner,selector,filtered,requestID);
    });
    BOOL installed=DY778Hook(cls,selector,replacement,&original);
    if (installed) [DLLHooks addObject:name]; else imp_removeBlock(replacement);
    DY778RecordHook([@"LowLikes." stringByAppendingString:name],installed);
}
void DY778InstallLowLikesFilter(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DY778InstallLowLikesFilter(); }); return; }
    static dispatch_once_t once;
    dispatch_once(&once,^{
        DLLHooks=[NSMutableSet new];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            if (DY778Bool(@"feed.lowLikes.enabled") && [note.userInfo[NSLoadedClasses] containsObject:@"AWEHotListDataController"]) DY778InstallLowLikesFilter();
        }];
    });
    DLLInstall(@"_refreshDataSourceWithArray:cleanRefresh:requestId:",YES);
    DLLInstall(@"_loadmoreDataSourceWithArray:requestId:",NO);
}
