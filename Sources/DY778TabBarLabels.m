// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778TabBarLabels.h"
#import "DY778Core.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>
#import <string.h>

@interface DY778TabLabelState : NSObject
@property(nonatomic,weak) UILabel *label,*strokeLabel;
@property(nonatomic,strong) UILabel *overlay;
@property(nonatomic,copy) NSString *key;
@property(nonatomic) float originalOpacity,strokeOriginalOpacity;
@end
@implementation DY778TabLabelState
@end
static char DY778TabLabelStateKey;
static NSHashTable<UIView *> *DY778TabLabelButtons;
static NSMutableSet<NSString *> *DY778TabLabelHooks;
static NSDictionary *DY778TabLabelRules;
static BOOL DY778TabLabelEnabled, DY778TabLabelHideAll;

NSString *DY778TabBarLabelNormalizeTitle(id value) {
    if (![value isKindOfClass:NSString.class]) return @"";
    NSString *clean=[[value componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@" "];
    clean=[clean stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSMutableString *result=[NSMutableString new];
    NSUInteger position=0,count=0;
    while (position<clean.length && count++<12) {
        NSRange part=[clean rangeOfComposedCharacterSequenceAtIndex:position];
        [result appendString:[clean substringWithRange:part]];
        position=NSMaxRange(part);
    }
    return result;
}
static BOOL DY778TabLabelKeyValid(id key) {
    if (![key isKindOfClass:NSString.class] || ![key hasPrefix:@"type:"] || [key length]>25) return NO;
    NSString *number=[key substringFromIndex:5];
    NSScanner *scanner=[NSScanner scannerWithString:number]; long long type=0;
    return number.length && [scanner scanLongLong:&type] && scanner.isAtEnd &&
        [[NSString stringWithFormat:@"%lld",type] isEqual:number];
}
static NSDictionary *DY778TabLabelNormalizedRules(id raw) {
    if (![raw isKindOfClass:NSDictionary.class]) return @{};
    NSMutableDictionary *rules=[NSMutableDictionary new];
    for (NSString *key in raw) {
        if (rules.count>=64) break;
        if (!DY778TabLabelKeyValid(key)) continue;
        id rule=raw[key]; if (![rule isKindOfClass:NSDictionary.class]) continue;
        NSString *mode=rule[@"mode"];
        if (![@[@"native",@"hidden",@"custom"] containsObject:mode]) continue;
        NSString *title=DY778TabBarLabelNormalizeTitle(rule[@"title"]);
        if ([mode isEqual:@"custom"] && !title.length) continue;
        rules[key]=@{@"mode":mode,@"title":title,@"original":DY778TabBarLabelNormalizeTitle(rule[@"original"])};
    }
    return rules;
}
void DY778TabBarLabelSetRule(NSString *key,NSString *mode,NSString *title,NSString *originalTitle) {
    if (!DY778TabLabelKeyValid(key)) return;
    NSMutableDictionary *rules=[DY778TabLabelNormalizedRules([DY778Preferences() objectForKey:@"tabLabels.rules"]) mutableCopy];
    if ([mode isEqual:@"inherit"]) [rules removeObjectForKey:key];
    else {
        if (![@[@"native",@"hidden",@"custom"] containsObject:mode]) return;
        NSString *clean=DY778TabBarLabelNormalizeTitle(title);
        if ([mode isEqual:@"custom"] && !clean.length) [rules removeObjectForKey:key];
        else rules[key]=@{@"mode":mode,@"title":clean,@"original":DY778TabBarLabelNormalizeTitle(originalTitle)};
    }
    DY778Set(@"tabLabels.rules",rules);
}
static void DY778TabLabelLoadPreferences(void) {
    DY778TabLabelEnabled=DY778Bool(@"tabLabels.enabled");

    id hideAll=[DY778Preferences() objectForKey:@"tabLabels.hideAll"];
    DY778TabLabelHideAll=[hideAll respondsToSelector:@selector(boolValue)] ? [hideAll boolValue] : YES;
    DY778TabLabelRules=DY778TabLabelNormalizedRules([DY778Preferences() objectForKey:@"tabLabels.rules"]);
}
static UIView *DY778TabLabelBar(UIView *view) {
    Class cls=NSClassFromString(@"AWENormalModeTabBar");
    for (NSUInteger depth=0;view && depth<12;depth++,view=view.superview)
        if ([view isKindOfClass:cls]) return view;
    return nil;
}
static UIView *DY778TabLabelButton(UIView *view) {
    Class cls=NSClassFromString(@"AWENormalModeTabBarButton");
    for (NSUInteger depth=0;view && depth<8;depth++,view=view.superview)
        if ([view isKindOfClass:cls]) return view;
    return nil;
}
static NSString *DY778TabLabelKey(UIView *button) {

    id type=DY778Read(button,@"type");
    if (![type isKindOfClass:NSNumber.class]) return nil;
    return [NSString stringWithFormat:@"type:%lld",[type longLongValue]];
}
static UILabel *DY778TabLabelOriginal(UIView *button) {
    id inner=DY778Read(button,@"innerView");
    for (NSString *key in @[@"label",@"textLabel"]) {
        id label=DY778Read(inner,key);
        if ([label isKindOfClass:UILabel.class] && [label isDescendantOfView:button]) return label;
    }
    id label=DY778Read(button,@"titleLabel");
    if ([label isKindOfClass:UILabel.class] && [label isDescendantOfView:button] &&
        ([label text].length || [label attributedText].length)) return label;
    return nil;
}
static UILabel *DY778TabLabelStroke(UIView *button,UILabel *primary) {
    id inner=DY778Read(button,@"innerView");
    if (![inner isKindOfClass:NSClassFromString(@"AWENormalModeTabBarNearbyTextView")]) return nil;
    id stroke=DY778Read(inner,@"strokeLabel");
    return stroke!=primary && [stroke isKindOfClass:UILabel.class] && [stroke isDescendantOfView:button] ? stroke : nil;
}
static void DY778TabLabelOpacity(UILabel *label,float opacity) {
    CALayer *layer=label.layer;
    if (!layer) return;

    if (opacity==0 && [layer animationForKey:@"opacity"]) [layer removeAnimationForKey:@"opacity"];
    if (layer.opacity==opacity) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    layer.opacity=opacity;
    [CATransaction commit];
}
static void DY778TabLabelRestore(DY778TabLabelState *state) {
    if (!state) return;

    if (state.label.layer.opacity==0) DY778TabLabelOpacity(state.label,state.originalOpacity);
    if (state.strokeLabel.layer.opacity==0) DY778TabLabelOpacity(state.strokeLabel,state.strokeOriginalOpacity);
    [state.overlay removeFromSuperview]; state.overlay=nil; state.label=nil; state.strokeLabel=nil; state.key=nil;
}
static void DY778TabLabelApply(UIView *button) {
    if (!NSThread.isMainThread || !button) return;
    DY778TabLabelState *state=objc_getAssociatedObject(button,&DY778TabLabelStateKey);
    if (!DY778TabLabelEnabled || !DY778TabLabelBar(button)) { DY778TabLabelRestore(state); return; }
    UILabel *label=DY778TabLabelOriginal(button);
    NSString *key=DY778TabLabelKey(button);
    if (!label || !key) { DY778TabLabelRestore(state); return; }
    [DY778TabLabelButtons addObject:button];
    NSDictionary *rule=DY778TabLabelRules[key];
    NSString *mode=rule[@"mode"] ?: (DY778TabLabelHideAll ? @"hidden" : @"native");
    if ([mode isEqual:@"native"]) { DY778TabLabelRestore(state); return; }
    if (!state) {
        state=[DY778TabLabelState new];
        objc_setAssociatedObject(button,&DY778TabLabelStateKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (state.label!=label || ![state.key isEqual:key]) {
        DY778TabLabelRestore(state); state.label=label; state.key=key; state.originalOpacity=label.layer.opacity;
    } else if (label.layer.opacity!=0) state.originalOpacity=label.layer.opacity;
    DY778TabLabelOpacity(label,0);
    UILabel *stroke=DY778TabLabelStroke(button,label);
    if (state.strokeLabel!=stroke) {
        if (state.strokeLabel.layer.opacity==0) DY778TabLabelOpacity(state.strokeLabel,state.strokeOriginalOpacity);
        state.strokeLabel=stroke; state.strokeOriginalOpacity=stroke.layer.opacity;
    } else if (stroke.layer.opacity!=0) state.strokeOriginalOpacity=stroke.layer.opacity;
    DY778TabLabelOpacity(stroke,0);
    if (![mode isEqual:@"custom"]) { [state.overlay removeFromSuperview]; state.overlay=nil; return; }
    if (!state.overlay) {
        state.overlay=[UILabel new]; state.overlay.userInteractionEnabled=NO;
        state.overlay.isAccessibilityElement=NO; state.overlay.accessibilityElementsHidden=YES;
        state.overlay.textAlignment=NSTextAlignmentCenter; state.overlay.numberOfLines=1;
        state.overlay.adjustsFontSizeToFitWidth=YES; state.overlay.minimumScaleFactor=.6;
        state.overlay.lineBreakMode=NSLineBreakByTruncatingTail;
        [button addSubview:state.overlay];
    }
    UILabel *overlay=state.overlay;
    overlay.text=rule[@"title"]; overlay.font=label.font; overlay.textColor=label.textColor;
    overlay.shadowColor=label.shadowColor; overlay.shadowOffset=label.shadowOffset;
    CGRect native=[label convertRect:label.bounds toView:button];
    CGFloat width=MAX(0,CGRectGetWidth(button.bounds)-12),height=MAX(CGRectGetHeight(native),label.font.lineHeight);
    overlay.frame=CGRectMake(CGRectGetMidX(button.bounds)-width/2,CGRectGetMidY(native)-height/2,width,height);
    BOOL hidden=label.hidden || CGRectIsEmpty(native);
    CGFloat alpha=state.originalOpacity;
    for (UIView *ancestor=label.superview;ancestor && ancestor!=button;ancestor=ancestor.superview) {
        if (ancestor.hidden) hidden=YES;
        alpha*=ancestor.alpha;
    }
    overlay.hidden=hidden; overlay.alpha=alpha;
}
static void DY778TabLabelVisit(UIView *view) {
    if (!DY778TabLabelEnabled) return;
    UIView *button=DY778TabLabelButton(view);
    if (!button) return;
    if (DY778TabLabelBar(button)) [DY778TabLabelButtons addObject:button];
    DY778TabLabelApply(button);
}
static void DY778TabLabelDiscover(UIWindow *window) {
    if (!window) return;
    NSMutableArray *pending=[NSMutableArray arrayWithObject:window]; NSUInteger visited=0;
    Class buttonClass=NSClassFromString(@"AWENormalModeTabBarButton");
    while (pending.count && visited++<2400) {
        UIView *view=pending.lastObject; [pending removeLastObject];
        if ([view isKindOfClass:buttonClass]) {
            if (DY778TabLabelBar(view)) [DY778TabLabelButtons addObject:view];
            DY778TabLabelApply(view); continue;
        }
        for (UIView *child in view.subviews) if (pending.count<2400) [pending addObject:child];
    }
}
NSArray<NSDictionary *> *DY778TabBarLabelItems(void) {
    if (!NSThread.isMainThread) return @[];
    if (!DY778TabLabelButtons) DY778TabLabelButtons=[NSHashTable weakObjectsHashTable];
    DY778TabLabelLoadPreferences(); DY778TabLabelDiscover(DY778ActiveWindow());
    NSMutableDictionary *items=[NSMutableDictionary new];
    for (UIView *button in DY778TabLabelButtons.allObjects) {
        if (!button.window || !DY778TabLabelBar(button)) continue;
        NSString *key=DY778TabLabelKey(button); UILabel *label=DY778TabLabelOriginal(button);
        if (!key || !label) continue;
        NSString *title=DY778TabBarLabelNormalizeTitle(label.text ?: label.attributedText.string);
        if (!title.length) title=DY778TabBarLabelNormalizeTitle(DY778Read(DY778Read(DY778Read(button,@"innerView"),@"config"),@"text"));
        items[key]=@{@"key":key,@"title":title.length ? title : @"未命名底栏项",
            @"index":DY778Read(button,@"index") ?: @0,@"present":@YES};
    }
    for (NSString *key in DY778TabLabelRules) if (!items[key]) {
        NSString *original=DY778TabLabelRules[key][@"original"];
        items[key]=@{@"key":key,@"title":original.length ? original : @"已保存底栏项",@"index":@(NSIntegerMax),@"present":@NO};
    }
    return [items.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
        NSComparisonResult result=[a[@"index"] compare:b[@"index"]];
        return result==NSOrderedSame ? [a[@"key"] compare:b[@"key"]] : result;
    }];
}
static void DY778TabLabelHook(NSString *className,NSString *methodName) {
    NSString *key=[NSString stringWithFormat:@"%@.%@",className,methodName];
    if ([DY778TabLabelHooks containsObject:key]) return;
    Class cls=NSClassFromString(className); SEL selector=NSSelectorFromString(methodName);
    Method method=class_getInstanceMethod(cls,selector); if (!method || method_getNumberOfArguments(method)!=2) return;
    char type[32]={0}; method_getReturnType(method,type,sizeof(type));
    if (strcmp(type+strspn(type,"rnNoORV"),"v")) return;
    __block IMP original=NULL;
    IMP replacement=imp_implementationWithBlock(^(UIView *view) {
        ((void (*)(id,SEL))original)(view,selector);
        DY778TabLabelVisit(view);
    });
    BOOL installed=DY778Hook(cls,selector,replacement,&original);
    if (installed) [DY778TabLabelHooks addObject:key]; else imp_removeBlock(replacement);
    DY778RecordHook([@"TabLabels." stringByAppendingString:key],installed);
}
static void DY778TabLabelInstallKnown(void) {
    if (!DY778TabLabelEnabled) return;
    DY778TabLabelHook(@"AWENormalModeTabBarButton",@"didMoveToSuperview");
    for (NSString *name in @[@"AWENormalModeTabBarGeneralButton",@"AWENormalModeTabBarTextView",
        @"AWENormalModeTabBarFeedView",@"AWENormalModeTabBarIconTextView",@"AWENormalModeTabBarVerticalView",@"AWENormalModeTabBarNearbyTextView"]) {
        DY778TabLabelHook(name,@"layoutSubviews");
        DY778TabLabelHook(name,@"didMoveToWindow");
    }
    DY778TabLabelHook(@"AWENormalModeTabBarGeneralButton",@"layoutContentView");
    DY778TabLabelHook(@"AWENormalModeTabBarNearbyTextView",@"updateTextStyle");
}
void DY778PrepareTabBarLabelsForLaunch(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DY778PrepareTabBarLabelsForLaunch(); }); return; }
    DY778TabLabelLoadPreferences();
    if (!DY778TabLabelEnabled) return;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        if (!DY778TabLabelButtons) DY778TabLabelButtons=[NSHashTable weakObjectsHashTable];
        DY778TabLabelHooks=[NSMutableSet new];
        [NSNotificationCenter.defaultCenter addObserverForName:DY778PreferencesChangedNotification object:nil
            queue:nil usingBlock:^(NSNotification *note) {
                NSString *key=note.userInfo[@"key"];
                if (key.length && ![key hasPrefix:@"tabLabels."]) return;
                DY778InstallTabBarLabels();
            }];
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            for (NSString *name in note.userInfo[NSLoadedClasses]) if ([name hasPrefix:@"AWENormalModeTabBar"]) {
                if (NSThread.isMainThread) DY778TabLabelInstallKnown();
                else dispatch_async(dispatch_get_main_queue(),^{ DY778TabLabelInstallKnown(); });
                break;
            }
        }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIWindowDidBecomeVisibleNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
            UIWindow *window=note.object;
            if (!NSThread.isMainThread || !DY778TabLabelEnabled || ![window isKindOfClass:UIWindow.class] || window.windowLevel!=UIWindowLevelNormal) return;
            DY778TabLabelInstallKnown();
            DY778TabLabelDiscover(window);
        }];
    });
    DY778TabLabelInstallKnown();
}
void DY778InstallTabBarLabels(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(),^{ DY778InstallTabBarLabels(); }); return; }
    DY778PrepareTabBarLabelsForLaunch();
    for (UIView *button in DY778TabLabelButtons.allObjects) DY778TabLabelApply(button);
    if (DY778TabLabelEnabled) DY778TabLabelDiscover(DY778ActiveWindow());
}
