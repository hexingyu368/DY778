// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778TabBarStyle.h"
#import "DY778Core.h"
#import <math.h>

static char DY778TabBarFrostKey;
NSUInteger DY778TabBarStyleMode(void) {
    double value=DY778Number(@"playback.tabBarStyle");
    return isfinite(value) && (value==1 || value==2) ? (NSUInteger)value : 0;
}
void DY778ApplyTabBarStyle(UIView *bar,NSUInteger mode) {
    if (!NSThread.isMainThread || ![bar isKindOfClass:NSClassFromString(@"AWENormalModeTabBar")]) return;
    UIVisualEffectView *frost=objc_getAssociatedObject(bar,&DY778TabBarFrostKey);
    if (mode!=2) {
        [frost removeFromSuperview];
        objc_setAssociatedObject(bar,&DY778TabBarFrostKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!frost) {
        frost=[[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
        frost.userInteractionEnabled=NO; frost.isAccessibilityElement=NO;
        frost.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        frost.clipsToBounds=YES;
        objc_setAssociatedObject(bar,&DY778TabBarFrostKey,frost,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    frost.frame=bar.bounds;
    if (frost.superview!=bar) [bar insertSubview:frost atIndex:0];
    else [bar sendSubviewToBack:frost];
}
