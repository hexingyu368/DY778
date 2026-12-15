// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778FansLevelBadge.h"
#import "DY778FansService.h"

@interface DY778FansLevelBinding : NSObject
@property(nonatomic, weak) UIView *host;
@property(nonatomic, weak) UILabel *titleLabel;
@property(nonatomic, strong) DY778FansLevelLabel *badge;
@property(nonatomic, copy) NSDictionary *person;
@property(nonatomic, copy) NSString *account;
@property(nonatomic, strong) NSNumber *level;
@property(nonatomic, strong) DY778FansService *service;
@property(nonatomic) BOOL queryScheduled;
@property(nonatomic) BOOL loading;
@property(nonatomic) BOOL unavailable;
@property(nonatomic, copy) NSDictionary *displayedStyle;
@property(nonatomic, strong) NSNumber *displayedLevel;
@property(nonatomic) BOOL placing;
@end
@implementation DY778FansLevelBinding
- (void)dealloc { [_service cancel]; [_badge removeFromSuperview]; }
@end

@interface DY778FansProfileLevelTarget : NSObject
@property(nonatomic, weak) UIView *host;
@property(nonatomic, weak) UILabel *titleLabel;
@property(nonatomic, copy) NSString *identity;
@property(nonatomic) NSTimeInterval lastScan;
@end
@implementation DY778FansProfileLevelTarget @end

static char DY778LevelBindingKey;
static char DY778ProfileLevelTargetKey;
static NSHashTable<UIView *> *DY778ProfileStatisticViews;
static NSCache<NSArray *, NSDictionary *> *DY778LevelCache;
static BOOL DY778LevelEnabled;
static NSMutableDictionary<NSArray *,DY778FansService *> *DY778LevelRequests;
static NSMapTable<UILabel *,DY778FansLevelBinding *> *DY778LevelTitleBindings;
void DY778FansReuseDisplayedLevel(NSDictionary *person) {
    NSString *account=DY778FansAccount();
    for (UIView *host in DY778ProfileStatisticViews.allObjects) {
        DY778FansLevelBinding *binding=objc_getAssociatedObject(host,&DY778LevelBindingKey);
        if (host.window && binding.level && [binding.account isEqual:account] && DY778FansSamePerson(binding.person,person)) {
            DY778FansCacheLevel(binding.person,binding.level); return;
        }
    }
}

static void DY778ClearLevel(UIView *host);

static NSArray *DY778LevelCacheKey(NSString *account, NSDictionary *person) {
    return @[account ?: @"", [person[@"uid"] length] ? person[@"uid"] : person[@"secUID"] ?: @""];
}

static BOOL DY778FansIsCountTitle(UILabel *label) {
    NSString *text=[(label.text ?: label.attributedText.string) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([text isEqualToString:@"粉丝"]) return YES;
    if (text.length>=32 || ![text hasSuffix:@"粉丝"]) return NO;
    NSString *count=[text substringToIndex:text.length-2];
    NSCharacterSet *digits=[NSCharacterSet characterSetWithCharactersInString:@"0123456789.,万亿千wW+ \u00a0"];
    return count.length && [count rangeOfCharacterFromSet:digits.invertedSet].location==NSNotFound;
}
static UILabel *DY778FansTitleLabel(UIView *host) {
    NSMutableArray<UIView *> *pending=[NSMutableArray arrayWithObject:host];
    for (NSUInteger index=0;index<pending.count && index<512;index++) {
        UIView *view=pending[index];
        if (view.hidden || view.alpha<.01 || [view isKindOfClass:DY778FansLevelLabel.class]) continue;
        if ([view isKindOfClass:UILabel.class] && DY778FansIsCountTitle((UILabel *)view)) return (UILabel *)view;
        NSUInteger room=512-pending.count;
        if (room) [pending addObjectsFromArray:view.subviews.count>room ? [view.subviews subarrayWithRange:NSMakeRange(0,room)] : view.subviews];
    }
    return nil;
}
static CGRect DY778FansTextFrame(UILabel *label,UIView *host) {
    CGRect text=[label textRectForBounds:label.bounds limitedToNumberOfLines:1];
    return [label convertRect:CGRectIsEmpty(text) ? label.bounds : text toView:host];
}
static BOOL DY778FansNumericLabel(UILabel *label) {
    NSString *s=[(label.text ?: label.attributedText.string) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return s.length && s.length<24 && [s rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet].location!=NSNotFound &&
        [s rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789.,万亿千wW+ \u00a0"].invertedSet].location==NSNotFound;
}
static CGRect DY778FansStatisticAnchor(UILabel *title,UIView *host) {
    CGRect anchor=DY778FansTextFrame(title,host);
    UIView *parent=title.superview;
    for (NSUInteger depth=0;parent && depth<3;depth++,parent=parent.superview) {
        NSMutableArray *pending=[NSMutableArray arrayWithObject:parent];
        UILabel *best=nil; CGFloat bestDistance=CGFLOAT_MAX;
        for (NSUInteger i=0;i<pending.count && i<64;i++) {
            UIView *view=pending[i];
            if (view.hidden || view.alpha<.01 || [view isKindOfClass:DY778FansLevelLabel.class]) continue;
            if ([view isKindOfClass:UILabel.class] && view!=title && DY778FansNumericLabel((UILabel *)view)) {
                CGRect count=DY778FansTextFrame((UILabel *)view,host);
                CGFloat dx=fabs(CGRectGetMidX(count)-CGRectGetMidX(anchor));
                CGFloat dy=fabs(CGRectGetMidY(count)-CGRectGetMidY(anchor));
                BOOL vertical=dx<=MAX(8,MIN(count.size.width,anchor.size.width)*.5) &&
                    CGRectGetMaxY(count)<=CGRectGetMinY(anchor)+3 && CGRectGetMinY(anchor)-CGRectGetMaxY(count)<=24;
                BOOL horizontal=dy<=MAX(count.size.height,anchor.size.height)*.4 &&
                    CGRectGetMaxX(count)<=CGRectGetMinX(anchor)+2 && CGRectGetMinX(anchor)-CGRectGetMaxX(count)<=18;
                CGFloat distance=dx+dy;
                if ((vertical || horizontal) && distance<bestDistance) { best=(UILabel *)view; bestDistance=distance; }
            }
            if (pending.count<64) {
                NSUInteger room=64-pending.count;
                [pending addObjectsFromArray:view.subviews.count>room ? [view.subviews subarrayWithRange:NSMakeRange(0,room)] : view.subviews];
            }
        }
        if (best) return CGRectUnion(anchor,DY778FansTextFrame(best,host));
        if (parent==host) break;
    }
    return anchor;
}
static UIView *DY778FansLevelHostForTitle(UILabel *title) {

    UIView *view=title.superview;
    for (NSUInteger depth=0;view && depth<12;depth++,view=view.superview) {
        if ([view isKindOfClass:UIWindow.class]) break;
        CGRect anchor=DY778FansStatisticAnchor(title,view);
        DY778FansLevelBinding *known=[DY778LevelTitleBindings objectForKey:title];
        CGSize size=known.badge ? known.badge.intrinsicContentSize : CGSizeMake(66,24);
        CGRect required=CGRectMake(CGRectGetMaxX(anchor)+6,CGRectGetMidY(anchor)-size.height/2,size.width,size.height);
        if (view.bounds.size.width>=240 && CGRectContainsRect(view.bounds,required)) return view;
    }
    return nil;
}
static void DY778FansClaimLevelTitle(DY778FansLevelBinding *binding,UILabel *title) {
    if (!DY778LevelTitleBindings) DY778LevelTitleBindings=[NSMapTable weakToWeakObjectsMapTable];
    DY778FansLevelBinding *previous=[DY778LevelTitleBindings objectForKey:title];
    if (previous && previous!=binding) {
        UIView *host=previous.host;
        if (objc_getAssociatedObject(host,&DY778LevelBindingKey)==previous) DY778ClearLevel(host);
        else { [previous.service cancel]; [previous.badge removeFromSuperview]; }
    }
    if (binding.titleLabel && binding.titleLabel!=title && [DY778LevelTitleBindings objectForKey:binding.titleLabel]==binding)
        [DY778LevelTitleBindings removeObjectForKey:binding.titleLabel];
    binding.titleLabel=title;
    [DY778LevelTitleBindings setObject:binding forKey:title];
}
static BOOL DY778FansLevelUsableRect(CGRect rect) {
    return isfinite(rect.origin.x) && isfinite(rect.origin.y) && isfinite(rect.size.width) && isfinite(rect.size.height) &&
        rect.size.width>0 && rect.size.height>0;
}
static void DY778PlaceLevel(DY778FansLevelBinding *binding) {
    if (binding.placing) return;
    binding.placing=YES;
    @try {
        [UIView performWithoutAnimation:^{
        UIView *host=binding.host;

        if (binding.loading || !binding.level || !host.window || host.hidden || host.alpha<.01) {
            if (!binding.badge.hidden) binding.badge.hidden=YES;
            return;
        }
        UILabel *title=binding.titleLabel;
        if (!title || title.hidden || ![title isDescendantOfView:host] || !DY778FansIsCountTitle(title)) {
            title=DY778FansTitleLabel(host);
        }
        if (!title || !title.window) { binding.badge.hidden=YES; return; }
        for (UIView *view=title;view && view!=host;view=view.superview)
            if (view.hidden || view.alpha<.01) { binding.badge.hidden=YES; return; }
        DY778FansClaimLevelTitle(binding,title);
        if (!binding.badge) {
            binding.badge=[DY778FansLevelLabel new]; binding.badge.hidden=YES;
            binding.displayedStyle=nil; binding.displayedLevel=nil;
        }
        NSDictionary *style=DY778FansLevelStyle();
        BOOL sameLevel=binding.displayedLevel==binding.level || [binding.displayedLevel isEqual:binding.level];
        if (![binding.displayedStyle isEqual:style] || !sameLevel) {
            if (!binding.badge.hidden) binding.badge.hidden=YES;
            [binding.badge configureLevel:binding.level style:style];
            binding.displayedStyle=style; binding.displayedLevel=binding.level;
        }
        CGRect anchor=DY778FansStatisticAnchor(title,host);
        CGSize size=binding.badge.intrinsicContentSize;
        CGRect frame=CGRectMake(ceil(CGRectGetMaxX(anchor)+6),floor(CGRectGetMidY(anchor)-size.height/2),size.width,size.height);
        if (!DY778FansLevelUsableRect(anchor) || !DY778FansLevelUsableRect(frame)) { binding.badge.hidden=YES; return; }
        if (!CGRectContainsRect(host.bounds,frame)) {
            UIView *next=DY778FansLevelHostForTitle(title);
            if (!next || next==host) { binding.badge.hidden=YES; return; }
            DY778ClearLevel(next);
            objc_setAssociatedObject(host,&DY778LevelBindingKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [DY778ProfileStatisticViews removeObject:host];
            binding.host=next; host=next;
            objc_setAssociatedObject(host,&DY778LevelBindingKey,binding,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [DY778ProfileStatisticViews addObject:host];
            anchor=DY778FansStatisticAnchor(title,host);
            frame=CGRectMake(ceil(CGRectGetMaxX(anchor)+6),floor(CGRectGetMidY(anchor)-size.height/2),size.width,size.height);
        }
        if (!DY778FansLevelUsableRect(anchor) || !DY778FansLevelUsableRect(frame) || !CGRectContainsRect(host.bounds,frame)) {
            binding.badge.hidden=YES; return;
        }

        if (binding.badge.superview!=host && !binding.badge.hidden) binding.badge.hidden=YES;
        if (!CGRectEqualToRect(binding.badge.frame,frame)) binding.badge.frame=frame;
        [binding.badge layoutIfNeeded];
        if (binding.badge.superview!=host) [host addSubview:binding.badge];
        if (binding.badge.hidden) binding.badge.hidden=NO;
        }];
    } @finally { binding.placing=NO; }
}

void DY778FansRememberLevel(NSDictionary *person, NSNumber *level) {
    DY778FansCacheLevel(person,level);
    if (!level || !person || !DY778LevelEnabled) return;
    NSString *account = DY778FansAccount();
    if (!account.length) return;
    [DY778LevelCache setObject:@{@"value": level, @"expires": @(NSDate.date.timeIntervalSince1970 + 120)}
                        forKey:DY778LevelCacheKey(account, person)];
    for (UIView *host in DY778ProfileStatisticViews.allObjects) {
        DY778FansLevelBinding *binding = objc_getAssociatedObject(host, &DY778LevelBindingKey);
        if ([binding.account isEqual:account] && DY778FansSamePerson(binding.person, person)) {
            binding.level = level;
            binding.loading = NO; binding.unavailable=NO;
            DY778PlaceLevel(binding);
        }
    }
}

static void DY778ClearLevel(UIView *host) {
    DY778FansLevelBinding *binding = objc_getAssociatedObject(host, &DY778LevelBindingKey);
    if (binding.titleLabel && [DY778LevelTitleBindings objectForKey:binding.titleLabel]==binding)
        [DY778LevelTitleBindings removeObjectForKey:binding.titleLabel];
    [binding.service cancel];
    [binding.badge removeFromSuperview];
    objc_setAssociatedObject(host, &DY778LevelBindingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void DY778BindLevelToPerson(UIView *host, NSDictionary *person) {
    if (!host.window) { DY778ClearLevel(host); [DY778ProfileStatisticViews removeObject:host]; return; }
    [DY778ProfileStatisticViews addObject:host];
    if (!DY778LevelEnabled || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) { DY778ClearLevel(host); return; }
    NSString *account = DY778FansAccount();
    if (!person || !DY778FansUID(account)) { DY778ClearLevel(host); return; }
    DY778FansLevelBinding *binding = objc_getAssociatedObject(host, &DY778LevelBindingKey);
    BOOL sameBinding = [binding.account isEqual:account] && DY778FansSamePerson(binding.person, person);
    if (!sameBinding) {
        DY778ClearLevel(host);
        binding = [DY778FansLevelBinding new];
        binding.host = host;
        binding.person = person;
        binding.account = account;
        objc_setAssociatedObject(host, &DY778LevelBindingKey, binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (binding.level) {
        DY778PlaceLevel(binding);
        return;
    } else if (binding.service || binding.queryScheduled) {
        DY778PlaceLevel(binding); return;
    }
    NSArray *key = DY778LevelCacheKey(account, person);
    NSDictionary *record = [DY778LevelCache objectForKey:key];
    if ([record[@"expires"] doubleValue] > NSDate.date.timeIntervalSince1970) {
        binding.level = record[@"value"]; binding.loading=NO; binding.unavailable=!binding.level;
        DY778PlaceLevel(binding);
        return;
    }
    if (!DY778LevelRequests) DY778LevelRequests=[NSMutableDictionary new];
    binding.loading=YES; binding.unavailable=NO;
    DY778PlaceLevel(binding);
    if (DY778LevelRequests[key]) return;
    DY778FansService *service=[DY778FansService new]; DY778LevelRequests[key]=service;
    __weak DY778FansService *weakService=service;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,350*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        if (DY778LevelRequests[key]!=service) return;
        if (!DY778LevelEnabled || ![account isEqual:DY778FansAccount()] || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) {
            [DY778LevelRequests removeObjectForKey:key]; return;
        }
        [service queryProfileLevel:person completion:^(NSNumber *level) {
            DY778FansService *completed=weakService;
            if (!completed || DY778LevelRequests[key]!=completed) return;
            [DY778LevelRequests removeObjectForKey:key];
            if (![account isEqual:DY778FansAccount()] || !DY778LevelEnabled ||
                UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return;
            if (level) DY778FansRememberLevel(person,level);
            else {
                [DY778LevelCache setObject:@{@"expires":@(NSDate.date.timeIntervalSince1970+30)} forKey:key];
                for (UIView *view in DY778ProfileStatisticViews.allObjects) {
                    DY778FansLevelBinding *active=objc_getAssociatedObject(view,&DY778LevelBindingKey);
                    if (![active.account isEqual:account] || !DY778FansSamePerson(active.person,person) || active.level) continue;
                    active.loading=NO; active.unavailable=YES; active.displayedStyle=nil;
                    DY778PlaceLevel(active);
                }
            }
        }];
    });
}

void DY778FansResetProfileLevel(id owner) {
    DY778FansProfileLevelTarget *target=objc_getAssociatedObject(owner,&DY778ProfileLevelTargetKey);
    DY778FansLevelBinding *binding=objc_getAssociatedObject(target.host,&DY778LevelBindingKey);
    if (binding && binding.titleLabel==target.titleLabel && !target.titleLabel.window) DY778ClearLevel(target.host);
    objc_setAssociatedObject(owner,&DY778ProfileLevelTargetKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
void DY778FansBindProfileLevel(id owner, NSDictionary *person) {
    if (!owner || !person || !DY778LevelEnabled || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    NSString *identity=[NSString stringWithFormat:@"%@|%@",person[@"uid"] ?: @"",person[@"secUID"] ?: @""];
    DY778FansProfileLevelTarget *target=objc_getAssociatedObject(owner,&DY778ProfileLevelTargetKey);
    UILabel *title=target.titleLabel;
    if (target && [target.identity isEqual:identity] && title.window &&
        [title isDescendantOfView:target.host] && DY778FansIsCountTitle(title)) {
        UIView *host=DY778FansLevelHostForTitle(title);
        if (host==target.host) { DY778BindLevelToPerson(host,person); return; }
    }
    NSTimeInterval now=NSDate.date.timeIntervalSince1970;
    if (target && !target.titleLabel && [target.identity isEqual:identity] && now-target.lastScan<.75) return;
    id candidate=[owner isKindOfClass:UIView.class] ? owner :
        (DY778FansRead(owner,@"userRootContainerView") ?: DY778FansRead(owner,@"headerView") ?: DY778FansRead(owner,@"viewIfLoaded"));
    UIView *root=[candidate isKindOfClass:UIView.class] ? candidate : DY778FansRead(owner,@"navigationContainerView");
    if (![root isKindOfClass:UIView.class]) root=DY778FansRead(DY778FansRead(owner,@"containerCoordinator"),@"view");
    if (![root isKindOfClass:UIView.class] || !root.window) { DY778FansResetProfileLevel(owner); return; }
    title=nil;
    for (NSUInteger depth=0;root && depth<8;depth++,root=root.superview) {
        if ([root isKindOfClass:UIWindow.class]) break;
        title=DY778FansTitleLabel(root);
        if (title) break;
    }
    UIView *host=title ? DY778FansLevelHostForTitle(title) : nil;
    if (target.host && (target.host!=host || target.titleLabel!=title || ![target.identity isEqual:identity])) {
        DY778FansLevelBinding *old=objc_getAssociatedObject(target.host,&DY778LevelBindingKey);
        if (old.titleLabel==target.titleLabel) DY778ClearLevel(target.host);
    }
    if (!target) {
        target=[DY778FansProfileLevelTarget new];
        objc_setAssociatedObject(owner,&DY778ProfileLevelTargetKey,target,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    target.identity=identity; target.lastScan=now; target.host=host; target.titleLabel=title;
    if (!host) return;
    DY778BindLevelToPerson(host,person);
    DY778FansLevelBinding *binding=objc_getAssociatedObject(host,&DY778LevelBindingKey);
    if (binding) { DY778FansClaimLevelTitle(binding,title); DY778PlaceLevel(binding); }
}

static IMP DY778StatisticLayoutOriginal;
static void DY778StatisticLayout(UIView *host, SEL cmd) {
    ((void (*)(id, SEL))DY778StatisticLayoutOriginal)(host, cmd);
    if (DY778LevelEnabled) {
        DY778FansLevelBinding *binding = objc_getAssociatedObject(host, &DY778LevelBindingKey);
        if (binding.level || binding.loading || binding.unavailable) DY778PlaceLevel(binding);
        if (!binding) {
            for (UIView *ancestor=host.superview;ancestor && ![ancestor isKindOfClass:UIWindow.class];ancestor=ancestor.superview) {
                DY778FansLevelBinding *outer=objc_getAssociatedObject(ancestor,&DY778LevelBindingKey);
                if (outer.person) { DY778FansBindProfileLevel(host,outer.person); break; }
            }
        }
    }
}
static void DY778ReloadLevelSettings(void) {
    DY778LevelEnabled = DY778Bool(@"fans.enabled") && DY778Bool(@"fans.profileLevel");
    if (!DY778LevelEnabled) { for (DY778FansService *service in DY778LevelRequests.allValues) [service cancel]; [DY778LevelRequests removeAllObjects]; }
    for (UIView *host in DY778ProfileStatisticViews.allObjects) {
        DY778FansLevelBinding *binding = objc_getAssociatedObject(host, &DY778LevelBindingKey);
        if (!DY778LevelEnabled) DY778ClearLevel(host);
        else if (binding && ![binding.account isEqual:DY778FansAccount()]) DY778ClearLevel(host);
        else if (binding && (binding.level || binding.loading || binding.unavailable)) DY778PlaceLevel(binding);
    }
}
void DY778InstallFansLevelBadge(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        DY778ProfileStatisticViews = [NSHashTable weakObjectsHashTable];
        DY778LevelCache = [NSCache new]; DY778LevelCache.countLimit = 96;
        DY778ReloadLevelSettings();
        for (NSString *name in @[DY778PreferencesChangedNotification, UIApplicationDidBecomeActiveNotification])
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { DY778ReloadLevelSettings(); }];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            for (DY778FansService *service in DY778LevelRequests.allValues) [service cancel]; [DY778LevelRequests removeAllObjects];
            for (UIView *host in DY778ProfileStatisticViews.allObjects) DY778ClearLevel(host);
        }];
    });
    Class cls = NSClassFromString(@"AWEProfileSocialStatisticViewV2");
    if (!cls) return;
    if (!DY778StatisticLayoutOriginal) DY778Hook(cls, @selector(layoutSubviews), (IMP)DY778StatisticLayout, &DY778StatisticLayoutOriginal);
}
