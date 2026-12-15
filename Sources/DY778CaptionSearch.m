// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778CaptionSearch.h"
#import "DY778Core.h"
#import <string.h>

static NSMutableSet<NSString *> *DY778CaptionSearchHooks;

static BOOL DY778CaptionIsSearchRoute(id value) {
    NSString *string=nil;
    @try {
        if ([value isKindOfClass:NSURL.class]) string=[value absoluteString];
        else if ([value isKindOfClass:NSString.class]) string=value;
        if (!string.length) return NO;

        NSRange tail=[string rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"?#"]];
        NSString *route=tail.location==NSNotFound ? string : [string substringToIndex:tail.location];
        NSURLComponents *parts=[NSURLComponents componentsWithString:route];
        if (![[parts.scheme lowercaseString] isEqualToString:@"aweme"] || parts.user || parts.password || parts.port) return NO;
        NSString *host=[parts.host lowercaseString],*path=parts.path ?: @"";
        if ([host isEqualToString:@"search"]) return !path.length || [path isEqualToString:@"/"];
        if ([host isEqualToString:@"challenge"] || [host isEqualToString:@"hotspot"])
            return [path isEqualToString:@"/detail"] || [path hasPrefix:@"/detail/"];
    } @catch (__unused NSException *exception) {}
    return NO;
}
static BOOL DY778CaptionBlocksRoute(id value) {
    return DY778Bool(@"caption.disableSearchJump") && DY778CaptionIsSearchRoute(value);
}
static BOOL DY778CaptionMethodMatches(Method method,NSUInteger arguments,BOOL range) {
    if (!method || method_getNumberOfArguments(method)!=arguments+2) return NO;
    char type[128]={0}; method_getReturnType(method,type,sizeof(type));
    if (strcmp(type+strspn(type,"rnNoORV"),"v")) return NO;
    for (NSUInteger i=0;i<arguments;i++) {
        method_getArgumentType(method,(unsigned)i+2,type,sizeof(type));
        const char *actual=type+strspn(type,"rnNoORV");
        if (range && i==arguments-1) {
            if (strcmp(actual,@encode(NSRange))) return NO;
        } else if (strcmp(actual,"@")) return NO;
    }
    return YES;
}
static void DY778CaptionInstall(NSString *className,NSString *name,NSUInteger arguments,NSUInteger urlIndex,BOOL range) {
    NSString *key=[NSString stringWithFormat:@"%@.%@",className,name];
    if ([DY778CaptionSearchHooks containsObject:key]) return;
    Class cls=NSClassFromString(className); SEL selector=NSSelectorFromString(name);
    if (!DY778CaptionMethodMatches(class_getInstanceMethod(cls,selector),arguments,range)) return;
    __block IMP original=NULL; IMP replacement=NULL;
    if (arguments==1) {
        replacement=imp_implementationWithBlock(^(id owner,id url) {
            if (!DY778CaptionBlocksRoute(url)) ((void (*)(id,SEL,id))original)(owner,selector,url);
        });
    } else if (arguments==3 && range) {
        replacement=imp_implementationWithBlock(^(id owner,id text,id url,NSRange textRange) {
            if (!DY778CaptionBlocksRoute(url)) ((void (*)(id,SEL,id,id,NSRange))original)(owner,selector,text,url,textRange);
        });
    } else if (arguments==3) {
        replacement=imp_implementationWithBlock(^(id owner,id first,id second,id third) {
            if (!DY778CaptionBlocksRoute(urlIndex==0 ? first : second))
                ((void (*)(id,SEL,id,id,id))original)(owner,selector,first,second,third);
        });
    }
    if (!replacement) return;
    BOOL installed=DY778Hook(cls,selector,replacement,&original);
    if (installed) [DY778CaptionSearchHooks addObject:key]; else imp_removeBlock(replacement);
    DY778RecordHook([@"CaptionSearch." stringByAppendingString:key],installed);
}
static void DY778CaptionInstallKnownHooks(void) {
    if (!DY778Bool(@"caption.disableSearchJump")) return;
    NSString *vm=@"AWEPlayInteractionDescriptionElementViewModel";

    for (NSString *name in @[@"onDescriptionLabelClicked:url:extraInfo:",
        @"interactor_onDescriptionLabelClicked:url:extraInfo:",@"router_onDescriptionLabelClicked:url:extraInfo:"])
        DY778CaptionInstall(vm,name,3,1,NO);
    DY778CaptionInstall(vm,@"touchBeganForSearchViewControllerURL:",1,0,NO);
    DY778CaptionInstall(vm,@"onAdDescriptionClicked:url:range:",3,1,YES);
    DY778CaptionInstall(vm,@"onAdDescriptionClickedWithAttributeString:url:range:",3,1,YES);
    DY778CaptionInstall(@"AWEPlayInteractionDescriptionEntityWordController",
        @"preInitRequestForDescriptionLabelWithURL:parserContext:descriptionExtraModel:",3,0,NO);
}
void DY778InstallCaptionSearch(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DY778InstallCaptionSearch(); }); return; }
    static dispatch_once_t once;
    dispatch_once(&once,^{
        DY778CaptionSearchHooks=[NSMutableSet new];
        [NSNotificationCenter.defaultCenter addObserverForName:DY778PreferencesChangedNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                NSString *key=note.userInfo[@"key"];
                if (!key.length || [key isEqualToString:@"caption.disableSearchJump"]) DY778CaptionInstallKnownHooks();
            }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            for (NSString *name in note.userInfo[NSLoadedClasses]) {
                if ([name isEqualToString:@"AWEPlayInteractionDescriptionElementViewModel"] ||
                    [name isEqualToString:@"AWEPlayInteractionDescriptionEntityWordController"]) {
                    dispatch_async(dispatch_get_main_queue(),^{ DY778CaptionInstallKnownHooks(); }); break;
                }
            }
        }];
    });
    DY778CaptionInstallKnownHooks();
}
