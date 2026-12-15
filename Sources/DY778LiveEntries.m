// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveEntries.h"
#import "DY778LiveFloatingButton.h"
#import "DY778LiveEntryAsset.h"
#import "DY778LiveEntryAppearance.h"
#import "DY778LiveTools.h"
#import "DY778LiveInfo.h"
#import <QuartzCore/QuartzCore.h>
#import <ImageIO/ImageIO.h>
#import <math.h>

static char DY778EntryRecordKey, DY778EntryCollectionKey, DY778EntryAppearanceStateKey, DY778EntryCustomIconKey;
static NSHashTable *DY778EntryCollections;
static NSMutableDictionary *DY778EntryIcons,*DY778EntryIconSources;
static NSHashTable<UIView *> *DY778EntryViews;

@interface DY778LiveEntryRecord : NSObject
@property(nonatomic, weak) UIControl *control;
@property(nonatomic, copy) NSString *identifier;
@property(nonatomic, copy) NSString *title;
@property(nonatomic, copy) NSString *detail;
@property(nonatomic, strong) UIImage *icon;
@property(nonatomic) BOOL requestedHidden;
@property(nonatomic) BOOL synthetic;
@end
@implementation DY778LiveEntryRecord @end

@interface DY778LiveEntryTile : UIControl
@property(nonatomic, strong) DY778LiveEntryRecord *record;
@property(nonatomic, strong) UIImageView *symbol;
@property(nonatomic, strong) UILabel *nameLabel;
@property(nonatomic, strong) UILabel *statusLabel;
- (void)refresh;
@end
@implementation DY778LiveEntryTile
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        self.backgroundColor=DY778CardBackground(); self.layer.cornerRadius=14;
        _symbol=[UIImageView new]; _symbol.contentMode=UIViewContentModeScaleAspectFit;
        _nameLabel=[UILabel new]; _nameLabel.font=[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold]; _nameLabel.textColor=UIColor.labelColor;
        _statusLabel=[UILabel new]; _statusLabel.font=[UIFont monospacedDigitSystemFontOfSize:10 weight:UIFontWeightRegular];
        _statusLabel.textColor=UIColor.secondaryLabelColor;
        for (UILabel *label in @[_nameLabel,_statusLabel]) { label.textAlignment=NSTextAlignmentCenter; label.adjustsFontSizeToFitWidth=YES; label.minimumScaleFactor=.8; }
        for (UIView *view in @[_symbol,_nameLabel,_statusLabel]) { view.userInteractionEnabled=NO; [self addSubview:view]; }
        self.isAccessibilityElement=YES; self.accessibilityTraits=UIAccessibilityTraitButton;
    }
    return self;
}
- (void)refresh {
    self.overrideUserInterfaceStyle=DY778InterfaceStyle(); self.symbol.tintColor=DY778Accent();
    DY778LiveEntryApplyAppearance(self,self.record.identifier);
    self.symbol.image=self.record.icon;
    self.nameLabel.text=self.record.title; self.statusLabel.text=self.record.detail;
    self.accessibilityLabel=[NSString stringWithFormat:@"%@ %@",self.record.title,self.record.detail ?: @""];
    self.enabled=self.record.synthetic || self.record.control.enabled;
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews]; CGFloat width=self.bounds.size.width;
    DY778LiveEntryApplyAppearance(self,self.record.identifier);
    UIImage *custom=DY778LiveEntryCustomizedIcon(self.record.identifier,nil);
    BOOL iconOnly=DY778LiveEntryTextHidden(self.record.identifier);
    CGFloat scale=DY778LiveEntryIconScale(self.record.identifier);
    CGFloat height=self.bounds.size.height;
    CGFloat side=MIN(MAX(0,width-8),(iconOnly ? 60 : 22)*scale);
    CGFloat centerY=iconOnly ? height/2 : (height-34)/2;
    CGRect iconFrame=CGRectMake((width-side)/2,centerY-side/2,side,side);
    DY778LiveEntryLayoutIcon(self.symbol,custom,iconFrame,NO);
    self.nameLabel.hidden=iconOnly;
    self.statusLabel.hidden=iconOnly;
    self.nameLabel.frame=CGRectMake(4,height-38,width-8,18); self.statusLabel.frame=CGRectMake(4,height-18,width-8,14);
}
@end

@interface DY778LiveEntryCollection : NSObject
@property(nonatomic, weak) UIViewController *host;
@property(nonatomic, weak) UIView *root;
@property(nonatomic, copy) NSString *roomID;
@property(nonatomic, strong) DY778LiveFloatingButton *button;
@property(nonatomic, strong) UIView *menu;
@property(nonatomic, strong) UIView *panel;
@property(nonatomic, strong) UIScrollView *scroll;
@property(nonatomic, strong) NSArray<DY778LiveEntryTile *> *tiles;
@property(nonatomic, strong) NSArray<DY778LiveEntryRecord *> *visibleEntries;
@property(nonatomic, strong) DY778LiveEntryRecord *cardIdentityRecord;
@property(nonatomic, strong) DY778LiveEntryRecord *clockRecord;
@property(nonatomic) BOOL queued;
@property(nonatomic) CGRect menuBounds;
- (void)refresh;
- (void)queueRefresh;
- (void)layoutTiles;
- (void)close;
@end

static NSDictionary *DY778EntryTitles(void) {
    return @{@"liveInfo.duration": @"开播时长", @"liveTools.identityPosition": @"直播身份", @"liveAnalysis.entryPosition": @"直播数据",
        @"redEnvelope.entryPosition": @"红包助手", @"superLucky.entryPosition": @"超级福袋",
        @"lucky.entry": @"福袋助手", @"liveTools.cardIdentity": @"卡片身份", @"liveTools.schedulerPosition": @"定时弹幕"};
}

BOOL DY778LiveClockIsCollected(void) {
    return DY778Bool(@"liveEntries.collectDuration") && DY778Bool(@"liveEntries.collect") && DY778Bool(@"liveInfo.duration");
}
CGFloat DY778LiveEntryOpacity(void) {
    double value=DY778Number(@"liveEntries.opacity");
    return isfinite(value) ? MAX(.25,MIN(1,value)) : .55;
}
CGFloat DY778LiveEntryIconScale(NSString *identifier) {
    if (!identifier.length) return 1;
    id stored=[DY778Preferences() objectForKey:DY778LiveEntryScaleKey(identifier)];
    if (![stored isKindOfClass:NSNumber.class] || !isfinite([stored doubleValue])) return 1;
    return MAX(.5,MIN(1.5,[stored doubleValue]));
}
NSString *DY778LiveEntryIconKey(NSString *identifier) {
    return [@"liveEntries.icon." stringByAppendingString:identifier];
}
NSString *DY778LiveEntryTransparentKey(NSString *identifier) {
    return [@"liveEntries.transparent." stringByAppendingString:identifier];
}
NSString *DY778LiveEntryHideTextKey(NSString *identifier) {
    return [@"liveEntries.hideText." stringByAppendingString:identifier];
}
BOOL DY778LiveEntryTextHidden(NSString *identifier) {
    if (!identifier.length) return NO;
    if ([DY778String(DY778LiveEntryIconKey(identifier)) hasPrefix:@"asset:"] && !DY778LiveEntryCustomizedIcon(identifier,nil)) return NO;
    id stored=[DY778Preferences() objectForKey:DY778LiveEntryHideTextKey(identifier)];
    if ([stored isKindOfClass:NSNumber.class]) return [stored boolValue];

    return DY778LiveEntryTransparent(identifier) && DY778LiveEntryCustomizedIcon(identifier,nil)!=nil;
}
UIImage *DY778LiveEntryCustomizedIcon(NSString *identifier, UIImage *fallback) {
    if (!identifier.length) return fallback;
    NSString *encoded=DY778String(DY778LiveEntryIconKey(identifier));
    static dispatch_once_t once;
    dispatch_once(&once,^{ DY778EntryIcons=[NSMutableDictionary new]; DY778EntryIconSources=[NSMutableDictionary new]; });
    if (!encoded.length || encoded.length>512*1024) {
        [DY778EntryIcons removeObjectForKey:identifier]; [DY778EntryIconSources removeObjectForKey:identifier];
        return fallback;
    }
    if ([DY778EntryIconSources[identifier] isEqual:encoded]) return DY778EntryIcons[identifier] ?: fallback;
    if (DY778IsLiveEntryAsset(encoded)) {
        DY778EntryIconSources[identifier]=encoded;
        [DY778EntryIcons removeObjectForKey:identifier];
        DY778LoadLiveEntryAsset(encoded,^(UIImage *poster) {
            if (![DY778String(DY778LiveEntryIconKey(identifier)) isEqual:encoded] ||
                ![DY778EntryIconSources[identifier] isEqual:encoded]) return;
            if (poster) DY778EntryIcons[identifier]=poster;
            for (UIView *view in DY778EntryViews.allObjects) [view setNeedsLayout];
            [NSNotificationCenter.defaultCenter postNotificationName:DY778PreferencesChangedNotification object:nil
                userInfo:@{@"key":DY778LiveEntryIconKey(identifier)}];
        });
        return fallback;
    }
    NSData *data=[[NSData alloc] initWithBase64EncodedString:encoded options:0];
    CGImageSourceRef source=data.length<=384*1024 ? CGImageSourceCreateWithData((__bridge CFDataRef)data,NULL) : NULL;
    CGImageRef cg=source ? CGImageSourceCreateThumbnailAtIndex(source,0,(__bridge CFDictionaryRef)@{
        (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize:@256,
        (__bridge NSString *)kCGImageSourceShouldCacheImmediately:@YES}) : NULL;
    if (source) CFRelease(source);
    UIImage *custom=cg ? [UIImage imageWithCGImage:cg scale:1 orientation:UIImageOrientationUp] : nil;
    if (cg) CGImageRelease(cg);
    DY778EntryIconSources[identifier]=encoded;
    if (custom) DY778EntryIcons[identifier]=custom; else [DY778EntryIcons removeObjectForKey:identifier];
    return custom ?: fallback;
}
BOOL DY778LiveEntryTransparent(NSString *identifier) {
    return identifier.length && DY778Bool(DY778LiveEntryTransparentKey(identifier));
}
BOOL DY778LiveEntryApplyAppearance(UIView *entry, NSString *identifier) {
    if (!DY778EntryViews) DY778EntryViews=[NSHashTable weakObjectsHashTable];
    [DY778EntryViews addObject:entry];
    BOOL transparent=DY778LiveEntryTransparent(identifier);
    NSString *token=identifier.length ? DY778String(DY778LiveEntryIconKey(identifier)) : nil;
    if (DY778IsLiveEntryAsset(token) && !DY778LiveEntryCustomizedIcon(identifier,nil)) transparent=NO;
    NSMutableDictionary *appearance=objc_getAssociatedObject(entry,&DY778EntryAppearanceStateKey);
    if (transparent) {
        if (!appearance) {
            appearance=[@{@"background":entry.backgroundColor ?: NSNull.null,
                @"borderWidth":@(entry.layer.borderWidth),@"shadowOpacity":@(entry.layer.shadowOpacity),@"clips":@(entry.clipsToBounds)} mutableCopy];
            objc_setAssociatedObject(entry,&DY778EntryAppearanceStateKey,appearance,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        } else {

            if (![entry.backgroundColor isEqual:UIColor.clearColor]) appearance[@"background"]=entry.backgroundColor ?: NSNull.null;
            if (entry.layer.borderWidth>0) appearance[@"borderWidth"]=@(entry.layer.borderWidth);
            if (entry.layer.shadowOpacity>0) appearance[@"shadowOpacity"]=@(entry.layer.shadowOpacity);
        }
        entry.backgroundColor=UIColor.clearColor; entry.layer.borderWidth=0; entry.layer.shadowOpacity=0;
        entry.clipsToBounds=NO;
    } else if (appearance) {
        if ([entry.backgroundColor isEqual:UIColor.clearColor])
            entry.backgroundColor=appearance[@"background"]==NSNull.null ? nil : appearance[@"background"];
        if (entry.layer.borderWidth==0) entry.layer.borderWidth=[appearance[@"borderWidth"] doubleValue];
        if (entry.layer.shadowOpacity==0) entry.layer.shadowOpacity=[appearance[@"shadowOpacity"] floatValue];
        entry.clipsToBounds=[appearance[@"clips"] boolValue];
        objc_setAssociatedObject(entry,&DY778EntryAppearanceStateKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return transparent;
}
void DY778LiveEntryRefreshPlayback(UIImageView *symbol) {
    [(DY778LiveEntryImageView *)objc_getAssociatedObject(symbol,&DY778EntryCustomIconKey) refreshPlayback];
}
void DY778LiveEntryLayoutIcon(UIImageView *symbol, UIImage *customIcon, CGRect frame, BOOL hidden) {
    UIImageView *customView=objc_getAssociatedObject(symbol,&DY778EntryCustomIconKey);
    symbol.frame=frame;
    symbol.hidden=hidden || customIcon!=nil;
    if (!customIcon) {
        if (customView) {
            [customView removeFromSuperview];
            objc_setAssociatedObject(symbol,&DY778EntryCustomIconKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (!customView) {
        customView=[[DY778LiveEntryImageView alloc] initWithFrame:CGRectZero];
        customView.userInteractionEnabled=NO; customView.isAccessibilityElement=NO;
        [symbol.superview insertSubview:customView aboveSubview:symbol];
        objc_setAssociatedObject(symbol,&DY778EntryCustomIconKey,customView,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (customView.image!=customIcon) customView.image=customIcon;
    customView.frame=frame; customView.hidden=hidden;
}
CGRect DY778LiveEntrySnap(CGRect frame, CGRect available) {
    if (DY778Bool(@"liveEntries.snapToEdge"))
        frame.origin.x=CGRectGetMidX(frame)<CGRectGetMidX(available) ? CGRectGetMinX(available) : CGRectGetMaxX(available)-frame.size.width;
    return frame;
}
BOOL DY778LiveEntryHidden(UIControl *entry, BOOL requestedHidden, NSString *identifier, UIImage *icon, NSString *detail) {
    DY778LiveEntryDockConfigure(entry,identifier);
    NSString *title=identifier ? DY778EntryTitles()[identifier] : nil;
    if (!title) return requestedHidden;
    if ([identifier isEqualToString:@"liveTools.identityPosition"]) {
        NSString *cardStatus=DY778Bool(@"liveTools.cardIdentity") ? @"卡片入口开" : @"卡片入口关";
        detail=[NSString stringWithFormat:@"%@ · %@",detail.length ? detail : @"账号",cardStatus];
    }
    DY778LiveEntryRecord *record=objc_getAssociatedObject(entry,&DY778EntryRecordKey);
    if (!record) {
        record=[DY778LiveEntryRecord new]; record.control=entry; record.identifier=identifier; record.title=title;
        objc_setAssociatedObject(entry,&DY778EntryRecordKey,record,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    BOOL changed=record.requestedHidden!=requestedHidden || record.icon!=icon || ![record.detail isEqualToString:detail ?: @""];
    record.requestedHidden=requestedHidden; record.icon=icon; record.detail=detail ?: @"";
    DY778LiveEntryCollection *collection=objc_getAssociatedObject(entry.superview,&DY778EntryCollectionKey);
    if (changed) [collection queueRefresh];
    return requestedHidden || DY778Bool(@"liveEntries.collect");
}
void DY778LiveEntryRefresh(UIControl *entry) {
    DY778LiveEntryRecord *record=objc_getAssociatedObject(entry,&DY778EntryRecordKey);
    if (record) entry.hidden=record.requestedHidden;
    DY778LiveEntryDockRefresh(entry);
}

@implementation DY778LiveEntryCollection
- (void)dealloc { [self.button removeFromSuperview]; [self.menu removeFromSuperview]; }
- (void)queueRefresh {
    if (self.queued) return;
    self.queued=YES; __weak typeof(self) weakSelf=self;
    dispatch_async(dispatch_get_main_queue(), ^{
        DY778LiveEntryCollection *collection=weakSelf;
        @try { [collection refresh]; } @finally { collection.queued=NO; }
    });
}
- (NSArray *)availableEntries {
    NSMutableArray *records=[NSMutableArray new];
    for (UIView *view in self.root.subviews) {
        DY778LiveEntryRecord *record=objc_getAssociatedObject(view,&DY778EntryRecordKey);
        if (record && !record.requestedHidden && (record.synthetic || record.control.window)) {
            [records addObject:record];
        }
    }
    if (DY778Bool(@"liveEntries.collect")) {
        if (!self.cardIdentityRecord) {
            self.cardIdentityRecord=[DY778LiveEntryRecord new];
            self.cardIdentityRecord.identifier=@"liveTools.cardIdentity";
            self.cardIdentityRecord.title=DY778EntryTitles()[@"liveTools.cardIdentity"];
            self.cardIdentityRecord.icon=[UIImage systemImageNamed:@"person.crop.circle.badge.checkmark"];
            self.cardIdentityRecord.synthetic=YES;
        }
        self.cardIdentityRecord.detail=DY778Bool(@"liveTools.cardIdentity") ? @"已开启 · 点卡片选身份" : @"已关闭 · 点此开启";
        [records addObject:self.cardIdentityRecord];
    }
    if (self.roomID.length && DY778LiveClockIsCollected()) {
        if (!self.clockRecord) {
            self.clockRecord=[DY778LiveEntryRecord new];
            self.clockRecord.identifier=@"liveInfo.duration";
            self.clockRecord.title=DY778EntryTitles()[@"liveInfo.duration"];
            self.clockRecord.icon=[UIImage systemImageNamed:@"clock.fill"];
            self.clockRecord.synthetic=YES;
        }
        self.clockRecord.detail=DY778LiveClockDigits(self.host,self.roomID) ?: @"暂无开播时间";
        [records addObject:self.clockRecord];
    } else self.clockRecord=nil;
    NSArray *order=@[@"liveTools.identityPosition",@"liveTools.cardIdentity",@"liveInfo.duration",@"liveAnalysis.entryPosition",@"redEnvelope.entryPosition",@"lucky.entry",@"superLucky.entryPosition",@"liveTools.schedulerPosition"];
    [records sortUsingComparator:^NSComparisonResult(DY778LiveEntryRecord *a,DY778LiveEntryRecord *b) {
        NSUInteger first=[order indexOfObject:a.identifier], second=[order indexOfObject:b.identifier];
        return first<second ? NSOrderedAscending : first>second ? NSOrderedDescending : NSOrderedSame;
    }];
    return records;
}
- (BOOL)active {
    return DY778Bool(@"liveEntries.collect") && self.root==self.host.viewIfLoaded &&
        !DY778LiveOverlaysHidden(self.root) && DY778LiveToolsOwnerIsCurrent(self.host,self.roomID) &&
        DY778LiveOverlayTouchAllowed(self.host,nil);
}
- (void)refresh {
    for (UIView *view in self.root.subviews) {
        if (!objc_getAssociatedObject(view,&DY778EntryRecordKey)) continue;
        DY778LiveEntryRefresh((UIControl *)view);
        [view setNeedsLayout];
        if (!DY778Bool(@"liveEntries.collect") && [view isKindOfClass:DY778LiveFloatingButton.class])
            [(DY778LiveFloatingButton *)view fitInParent];
    }

    if (self.roomID.length && DY778Bool(@"liveInfo.duration")) DY778LiveClockActivateIfNeeded(self.host,self.roomID);
    NSArray *entries=[self availableEntries];
    BOOL changed=![entries isEqualToArray:self.visibleEntries];
    self.visibleEntries=entries;
    if (![self active] || !entries.count) { [self close]; [self.button removeFromSuperview]; return; }
    if (!self.button) {
        self.button=[[DY778LiveFloatingButton alloc] initWithFrame:CGRectMake(0,0,44,44)];
        self.button.positionKey=@"liveEntries.collectionPosition"; self.button.defaultPosition=CGPointMake(1,.4);
        self.button.symbol.image=[UIImage systemImageNamed:@"square.grid.2x2.fill"];
        self.button.detail.text=@"工具"; self.button.accessibilityLabel=@"直播悬浮入口";
        self.button.accessibilityHint=@"点按展开，拖动调整位置";
        [self.button addTarget:self action:@selector(toggle) forControlEvents:UIControlEventTouchUpInside];
    }
    if (self.button.superview!=self.root) [self.root addSubview:self.button];
    self.button.overrideUserInterfaceStyle=DY778InterfaceStyle();
    self.button.backgroundColor=DY778CardBackground(); self.button.symbol.tintColor=DY778Accent();
    self.button.detail.textColor=UIColor.labelColor;
    self.button.layer.borderColor=[[DY778Accent() colorWithAlphaComponent:.3] resolvedColorWithTraitCollection:self.button.traitCollection].CGColor;
    self.button.hidden=NO; [self.button fitInParent];
    if (self.menu) {
        self.menu.overrideUserInterfaceStyle=DY778InterfaceStyle();
        self.panel.layer.borderColor=[UIColor.separatorColor resolvedColorWithTraitCollection:self.menu.traitCollection].CGColor;
        self.menu.tintColor=DY778Accent();
    }
    if (self.menu && (changed || !CGRectEqualToRect(self.menuBounds,self.root.bounds))) [self close];
    if (self.menu) [self layoutTiles];
    for (DY778LiveEntryTile *tile in self.tiles) [tile refresh];
    [self.root bringSubviewToFront:self.button];
    if (self.menu) [self.root bringSubviewToFront:self.menu];
}
- (CGFloat)tileHeight {
    CGFloat scale=1;
    for (DY778LiveEntryRecord *record in self.visibleEntries)
        scale=MAX(scale,DY778LiveEntryIconScale(record.identifier));
    return ceil(72+60*(scale-1));
}
- (void)layoutTiles {
    CGFloat width=(self.scroll.bounds.size.width-8)/2, height=self.tileHeight;
    for (NSUInteger i=0;i<self.tiles.count;i++)
        self.tiles[i].frame=CGRectMake((i%2)*(width+8),(i/2)*(height+8),width,height);
    self.scroll.contentSize=CGSizeMake(self.scroll.bounds.size.width,ceil(self.tiles.count/2.0)*(height+8));
}
- (void)close {
    if (self.menu) DY778LiveEntryKeepAwake(self.button,NO);
    [self.menu removeFromSuperview]; self.menu=nil; self.panel=nil; self.scroll=nil; self.tiles=nil;
    self.button.accessibilityValue=@"已收起";
}
- (void)toggle {
    if (self.menu) { [self close]; return; }
    [self refresh]; if (![self active] || !self.visibleEntries.count) return;
    UIView *root=self.root; CGRect safe=CGRectInset(UIEdgeInsetsInsetRect(root.bounds,root.safeAreaInsets),10,10);
    CGFloat width=MIN(252,safe.size.width), height=MIN(52+ceil(self.visibleEntries.count/2.0)*(self.tileHeight+8),safe.size.height);
    if (width<160 || height<120) return;
    DY778LiveEntryKeepAwake(self.button,YES);
    UIView *menu=[[UIView alloc] initWithFrame:root.bounds]; self.menu=menu; self.menuBounds=root.bounds;
    menu.overrideUserInterfaceStyle=DY778InterfaceStyle(); menu.tintColor=DY778Accent();
    UIButton *outside=[UIButton buttonWithType:UIButtonTypeCustom]; outside.frame=menu.bounds;
    outside.accessibilityLabel=@"收起直播工具"; [outside addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside]; [menu addSubview:outside];
    CGFloat x=CGRectGetMidX(self.button.frame)<CGRectGetMidX(safe) ? CGRectGetMinX(safe) : CGRectGetMaxX(safe)-width;
    CGFloat y=CGRectGetMaxY(self.button.frame)+8;
    if (y+height>CGRectGetMaxY(safe)) y=MAX(CGRectGetMinY(safe),CGRectGetMinY(self.button.frame)-height-8);
    UIView *panel=[[UIView alloc] initWithFrame:CGRectMake(x,y,width,height)]; self.panel=panel;
    panel.backgroundColor=DY778Background(); panel.layer.cornerRadius=20; panel.layer.cornerCurve=kCACornerCurveContinuous;
    panel.layer.borderWidth=.5; panel.clipsToBounds=YES; [menu addSubview:panel];
    panel.layer.borderColor=[UIColor.separatorColor resolvedColorWithTraitCollection:panel.traitCollection].CGColor;
    UILabel *title=[[UILabel alloc] initWithFrame:CGRectMake(16,12,width-64,24)]; title.text=@"直播工具";
    title.font=[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]; title.textColor=UIColor.labelColor; [panel addSubview:title];
    UIButton *close=[UIButton buttonWithType:UIButtonTypeSystem]; close.frame=CGRectMake(width-46,2,44,44);
    [close setImage:[UIImage systemImageNamed:@"xmark"] forState:UIControlStateNormal];
    close.accessibilityLabel=@"收起"; [close addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside]; [panel addSubview:close];
    UIScrollView *scroll=[[UIScrollView alloc] initWithFrame:CGRectMake(8,44,width-16,height-52)]; self.scroll=scroll;
    for (UIView *ancestor=root;ancestor;ancestor=ancestor.superview)
        for (UIGestureRecognizer *gesture in ancestor.gestureRecognizers)
            if ([gesture isKindOfClass:UIPanGestureRecognizer.class]) [gesture requireGestureRecognizerToFail:scroll.panGestureRecognizer];
    [panel addSubview:scroll]; NSMutableArray *tiles=[NSMutableArray new];
    for (NSUInteger index=0;index<self.visibleEntries.count;index++) {
        DY778LiveEntryTile *tile=[[DY778LiveEntryTile alloc] initWithFrame:CGRectZero];
        tile.record=self.visibleEntries[index]; [tile refresh];
        [tile addTarget:self action:@selector(selectEntry:) forControlEvents:UIControlEventTouchUpInside]; [scroll addSubview:tile]; [tiles addObject:tile];
    }
    self.tiles=tiles; [self layoutTiles];
    menu.accessibilityViewIsModal=YES; [root addSubview:menu]; self.button.accessibilityValue=@"已展开";
    if (!UIAccessibilityIsReduceMotionEnabled()) {
        panel.alpha=0; panel.transform=CGAffineTransformMakeScale(.96,.96);
        [UIView animateWithDuration:.2 animations:^{ panel.alpha=1; panel.transform=CGAffineTransformIdentity; }];
    }
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification,title);
}
- (void)selectEntry:(DY778LiveEntryTile *)tile {
    DY778LiveEntryRecord *record=tile.record;
    if (record.synthetic && [record.identifier isEqualToString:@"liveInfo.duration"]) {
        if (record!=self.clockRecord || !DY778LiveClockIsCollected() || ![self active]) { [self close]; return; }
        NSString *digits=DY778LiveClockDigits(self.host,self.roomID);
        DY778Toast(digits.length ? [@"开播时长 " stringByAppendingString:digits] : @"暂未取得本场开播时间");
        return;
    }
    if ([record.identifier isEqualToString:@"liveTools.cardIdentity"] && record.synthetic) {
        if (![self active]) { [self close]; return; }
        BOOL enabled=!DY778Bool(@"liveTools.cardIdentity");
        DY778Set(@"liveTools.cardIdentity",@(enabled));
        DY778Toast(enabled ? @"直播卡片身份入口已开启" : @"直播卡片身份入口已关闭");
        [self queueRefresh];
        return;
    }
    if (![self active] || record.requestedHidden || record.control.superview!=self.root || !record.control.enabled) { [self close]; return; }
    [self close];
    [record.control sendActionsForControlEvents:UIControlEventTouchUpInside];
}
@end

void DY778LiveEntriesRefresh(UIViewController *host, NSString *roomID) {
    UIView *root=host.viewIfLoaded; if (!root || !roomID.length) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        DY778EntryCollections=[NSHashTable weakObjectsHashTable];
        for (NSString *name in @[DY778PreferencesChangedNotification,DY778LiveOverlaysVisibilityDidChangeNotification,
            UIApplicationWillResignActiveNotification,UIApplicationDidBecomeActiveNotification])
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                for (DY778LiveEntryCollection *collection in DY778EntryCollections.allObjects) {
                    if ([note.name isEqualToString:UIApplicationWillResignActiveNotification]) { [collection close]; collection.button.hidden=YES; }
                    else [collection queueRefresh];
                }
            }];
    });
    DY778LiveEntryCollection *collection=objc_getAssociatedObject(root,&DY778EntryCollectionKey);
    if (!collection) {
        collection=[DY778LiveEntryCollection new]; collection.root=root;
        objc_setAssociatedObject(root,&DY778EntryCollectionKey,collection,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [DY778EntryCollections addObject:collection];
    }
    if (collection.roomID.length && ![collection.roomID isEqualToString:roomID]) {
        [collection close]; collection.clockRecord=nil;
        for (UIView *entry in root.subviews)
            if (objc_getAssociatedObject(entry,&DY778EntryRecordKey)) entry.hidden=YES;
    }
    collection.host=host; collection.roomID=roomID; [collection queueRefresh];
}

void DY778LiveEntriesClockReady(void) {
    if (!DY778Bool(@"liveInfo.duration")) return;
    for (DY778LiveEntryCollection *collection in DY778EntryCollections.allObjects)
        if (collection.roomID.length) [collection queueRefresh];
}

void DY778LiveEntriesUpdateClock(UIViewController *host, NSString *roomID, NSString *digits) {
    DY778LiveEntryCollection *collection=objc_getAssociatedObject(host.viewIfLoaded,&DY778EntryCollectionKey);
    if (!collection.menu || !collection.clockRecord || collection.host!=host || ![collection.roomID isEqual:roomID] || !DY778LiveClockIsCollected()) return;
    NSString *detail=digits.length ? digits : @"暂无开播时间";
    if ([collection.clockRecord.detail isEqual:detail]) return;
    collection.clockRecord.detail=detail;
    for (DY778LiveEntryTile *tile in collection.tiles) if (tile.record==collection.clockRecord) {
        tile.statusLabel.text=detail;
        tile.accessibilityLabel=[NSString stringWithFormat:@"%@ %@",tile.record.title,detail];
        break;
    }
}
BOOL DY778LiveEntriesMenuVisible(UIViewController *host) {
    UIView *root = host.viewIfLoaded;
    DY778LiveEntryCollection *collection = objc_getAssociatedObject(root,&DY778EntryCollectionKey);
    return collection.menu.window && collection.menu.superview == root && !collection.menu.hidden;
}
void DY778LiveEntriesDeactivate(UIViewController *host) {
    DY778LiveEntryCollection *collection=objc_getAssociatedObject(host.viewIfLoaded,&DY778EntryCollectionKey);
    collection.roomID=nil; collection.clockRecord=nil; [collection close]; [collection.button removeFromSuperview];
    for (UIView *entry in host.viewIfLoaded.subviews)
        if (objc_getAssociatedObject(entry,&DY778EntryRecordKey)) entry.hidden=YES;
}
void DY778ResetLiveEntryPositions(void) {
    for (NSString *prefix in @[@"liveTools.identityPosition",@"liveAnalysis.entryPosition",@"redEnvelope.entryPosition",
        @"superLucky.entryPosition",@"liveTools.schedulerPosition",@"liveEntries.collectionPosition"])
        for (NSString *orientation in @[@"portrait",@"landscape"])
            [DY778Preferences() removeObjectForKey:[NSString stringWithFormat:@"%@.%@",prefix,orientation]];
    [DY778Preferences() removeObjectForKey:@"lucky.cardX"]; [DY778Preferences() removeObjectForKey:@"lucky.cardY"];
    [NSNotificationCenter.defaultCenter postNotificationName:DY778PreferencesChangedNotification object:nil userInfo:@{@"key":@"liveEntries.position"}];
}
