// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778PlaybackScale.h"
#import "DY778Core.h"
#import <math.h>

@interface DY778ScaleState : NSObject
@property(nonatomic) CGAffineTransform base,applied;
@end
@implementation DY778ScaleState @end
static char PSStateKey,PSLayoutKey;
static NSHashTable<UIView *> *PSViews;
static NSMutableSet *PSHooks;
static double PSValue(NSString *key) {
    if (!DY778Bool(@"playbackScale.enabled")) return 1;
    double n=DY778Number(key);return isfinite(n) && n>=.5 && n<=1.5 ? n : 1;
}
static void PSRestore(UIView *view) {
    DY778ScaleState *state=objc_getAssociatedObject(view,&PSStateKey);
    if (state && CGAffineTransformEqualToTransform(view.transform,state.applied)) view.transform=state.base;
    objc_setAssociatedObject(view,&PSStateKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static BOOL PSInside(UIView *view) {
    UIResponder *responder=view;
    Class cls=NSClassFromString(@"AWEPlayInteractionViewController");
    Protocol *protocol=NSProtocolFromString(@"AWEPlayInteractionViewControllerProtocol");
    for (NSUInteger depth=0;responder && depth<48;depth++,responder=responder.nextResponder)
        if ((cls && [responder isKindOfClass:cls]) || (protocol && [responder conformsToProtocol:protocol])) return YES;
    return NO;
}
static NSString *PSKind(UIView *view) {
    id name=DY778Read(view,@"elementClassName");
    if ([@[@"AWEPlayInteractionAuthorElement",@"AWEPlayInteractionStandardAuthorElement"] containsObject:name ?: @""]) return @"playbackScale.nickname";
    if ([name isEqual:@"AWEPlayInteractionDescriptionElement"]) return @"playbackScale.caption";
    return nil;
}
static BOOL PSRight(UIView *view) {
    if ([view.accessibilityLabel isEqual:@"right"]) return YES;
    for (UIView *child in view.subviews) {
        if ([DY778Read(child,@"elementClassName") isEqual:@"AWEPlayInteractionUserAvatarOptElementElement"]) return YES;
        if ([NSStringFromClass(child.class) isEqual:@"AWEPlayInteractionUserAvatarView"]) return YES;
    }
    return NO;
}
static void PSApply(UIView *view,NSString *key,BOOL right) {
    if (!view || !key.length) return;
    [PSViews addObject:view];PSRestore(view);
    double scale=PSValue(key);
    if (fabs(scale-1)<.0001 || !view.window || !PSInside(view)) return;
    CGFloat width=view.bounds.size.width,height=view.bounds.size.height;
    if (!isfinite(width) || !isfinite(height) || width<=0 || height<=0) return;
    DY778ScaleState *state=[DY778ScaleState new];state.base=view.transform;
    CGAffineTransform added=CGAffineTransformMake(scale,0,0,scale,(right ? 1 : -1)*width*(1-scale)/2,right ? height*(1-scale)/2 : 0);
    state.applied=CGAffineTransformConcat(added,state.base);
    objc_setAssociatedObject(view,&PSStateKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    view.transform=state.applied;
}
static void PSRefresh(UIView *view,BOOL stack) {
    if (!view.window || !PSInside(view)) {PSRestore(view);return;}
    if (stack && PSRight(view)) {PSApply(view,@"playbackScale.right",YES);return;}
    if (stack) for (UIView *child in [(UIStackView *)view arrangedSubviews]) {
        NSString *kind=PSKind(child);if (kind) PSApply(child,kind,NO);else PSRestore(child);
    }
    else PSApply(view,PSKind(view),NO);
}
static void PSInstall(NSString *className,BOOL stack) {
    Class cls=NSClassFromString(className);SEL sel=@selector(layoutSubviews);
    if (!cls || [PSHooks containsObject:className]) return;
    Method method=class_getInstanceMethod(cls,sel);char result[16]={0};
    if (!method || method_getNumberOfArguments(method)!=2) return;
    method_getReturnType(method,result,sizeof(result));if (strcmp(result,"v")) return;
    __block IMP old=NULL;
    IMP imp=imp_implementationWithBlock(^(UIView *view){
        if (!NSThread.isMainThread || [objc_getAssociatedObject(view,&PSLayoutKey) boolValue]) {((void (*)(id,SEL))old)(view,sel);return;}
        objc_setAssociatedObject(view,&PSLayoutKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        @try {
            PSRestore(view);
            if (stack) for (UIView *child in [(UIStackView *)view arrangedSubviews]) PSRestore(child);
            ((void (*)(id,SEL))old)(view,sel);
            [PSViews addObject:view];PSRefresh(view,stack);
        } @finally {objc_setAssociatedObject(view,&PSLayoutKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
    });
    BOOL ok=DY778Hook(cls,sel,imp,&old);
    if (ok) [PSHooks addObject:className];else imp_removeBlock(imp);
    DY778RecordHook([@"PlaybackScale." stringByAppendingString:className],ok);
}
static void PSInvalidate(void) {
    for (UIView *view in PSViews.allObjects) {PSRestore(view);[view setNeedsLayout];}

    NSMutableArray *queue=[NSMutableArray new];UIWindow *window=DY778ActiveWindow();if(window)[queue addObject:window];
    NSUInteger count=0;Class stack=NSClassFromString(@"AWEElementStackView"),base=NSClassFromString(@"AWEBaseElementView");
    while(queue.count && count++<4096) {
        UIView *view=queue.lastObject;[queue removeLastObject];
        if ((stack && [view isKindOfClass:stack]) || (base && [view isKindOfClass:base])) {PSRestore(view);[view setNeedsLayout];}
        [queue addObjectsFromArray:view.subviews];
    }
}
void DY778InstallPlaybackScale(void) {
    if (!PSViews) PSViews=[NSHashTable weakObjectsHashTable];if(!PSHooks)PSHooks=[NSMutableSet new];
    PSInstall(@"AWEElementStackView",YES);PSInstall(@"AWEBaseElementView",NO);
    static dispatch_once_t once;dispatch_once(&once,^{
        [NSNotificationCenter.defaultCenter addObserverForName:DY778PreferencesChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){
            NSString *key=note.userInfo[@"key"];if (!key.length || [key hasPrefix:@"playbackScale."]) PSInvalidate();
        }];
    });
    PSInvalidate();
}
