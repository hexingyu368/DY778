// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveEntryDock.h"
#import "DY778LiveEntries.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

static char DY778EntryDockKey;
static NSHashTable *DY778EntryDocks;
static NSMutableDictionary *DY778EntryDockMemories;

@interface DY778LiveEntryDockMemory : NSObject
@property(nonatomic) BOOL idle;
@property(nonatomic) NSUInteger activity;
@end
@implementation DY778LiveEntryDockMemory @end

static NSString *DY778EntryOpacityKey(NSString *identifier) {
    return @{@"liveEntries.collectionPosition":@"liveEntries.opacity",
        @"liveTools.identityPosition":@"liveTools.identityOpacity",@"liveTools.schedulerPosition":@"liveTools.schedulerOpacity",
        @"liveAnalysis.entryPosition":@"liveAnalysis.entryOpacity",@"redEnvelope.entryPosition":@"redEnvelope.entryOpacity",
        @"lucky.entry":@"lucky.entryOpacity",@"superLucky.entryPosition":@"superLucky.entryOpacity"}[identifier ?: @""];
}

@interface DY778LiveEntryDock : NSObject
@property(nonatomic, weak) UIControl *entry;
@property(nonatomic, weak) UIView *parent;
@property(nonatomic) CGRect parentBounds;
@property(nonatomic) CGRect restingFrame;
@property(nonatomic) BOOL placed;
@property(nonatomic,strong) DY778LiveEntryDockMemory *memory;
@property(nonatomic,copy) NSString *identifier;
@property(nonatomic) BOOL pending;
@property(nonatomic) BOOL touching;
@property(nonatomic) BOOL interacting;
@property(nonatomic) NSUInteger generation;
- (void)refresh;
- (void)applyAnimated:(BOOL)animated;
- (void)cancel;
- (void)schedule;
@end

@implementation DY778LiveEntryDock
- (BOOL)visible {
    if (!self.placed || !self.entry.window || self.entry.hidden ||
        UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return NO;
    for (UIView *parent=self.entry.superview;parent;parent=parent.superview)
        if (parent.hidden || parent.alpha<=.01) return NO;
    return YES;
}
- (void)cancel {
    self.generation++;
    self.pending=NO;
}
- (CGRect)displayFrame {
    CGRect frame=self.restingFrame;
    if (!self.memory.idle || !DY778Bool(@"liveEntries.snapToEdge")) return frame;
    UIView *parent=self.entry.superview;
    CGRect screen=[parent convertRect:self.entry.window.bounds fromView:self.entry.window];
    CGRect visible=CGRectIntersection(parent.bounds,screen);
    if (CGRectIsEmpty(visible) || CGRectIsNull(visible)) return frame;

    frame.origin.x=CGRectGetMidX(frame)<CGRectGetMidX(visible) ?
        CGRectGetMinX(visible)-frame.size.width*.5 : CGRectGetMaxX(visible)-frame.size.width*.5;
    return frame;
}
- (void)applyAnimated:(BOOL)animated {
    if (!self.placed || !self.entry.superview) return;
    CGRect frame=[self displayFrame];
    NSString *key=DY778EntryOpacityKey(self.identifier);
    double configured=key ? DY778Number(key) : DY778LiveEntryOpacity();
    CGFloat opacity=self.memory.idle ? (isfinite(configured) && configured>0 ? MAX(.25,MIN(1,configured)) : .55) : 1;
    if (CGRectEqualToRect(self.entry.frame,frame) && fabs(self.entry.alpha-opacity)<.001) return;
    void (^changes)(void)=^{ self.entry.frame=frame; self.entry.alpha=opacity; };
    if (animated && !UIAccessibilityIsReduceMotionEnabled())
        [UIView animateWithDuration:.32 delay:0 options:UIViewAnimationOptionBeginFromCurrentState |
            UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseInOut animations:changes completion:nil];
    else [UIView performWithoutAnimation:changes];
}
- (void)schedule {
    if (self.pending || self.memory.idle || self.touching || self.interacting || ![self visible]) return;
    self.pending=YES;
    NSUInteger generation=++self.generation;
    NSUInteger activity=self.memory.activity;
    __weak typeof(self) weakSelf=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.8*NSEC_PER_SEC)),dispatch_get_main_queue(), ^{
        DY778LiveEntryDock *dock=weakSelf;
        if (!dock || dock.generation!=generation) return;
        dock.pending=NO;
        if (![dock visible] || dock.touching || dock.interacting || dock.memory.activity!=activity) return;
        dock.memory.idle=YES;
        [dock applyAnimated:YES];
    });
}
- (void)refresh {
    if (![self visible]) {
        [self cancel]; self.touching=NO; self.interacting=NO;
        return;
    }
    if (self.touching || self.interacting) return;
    [self applyAnimated:NO];
    [self schedule];
}
- (void)touchDown {
    [self cancel]; self.touching=YES;
    self.memory.activity++;

    [UIView animateWithDuration:.16 delay:0 options:UIViewAnimationOptionBeginFromCurrentState |
        UIViewAnimationOptionAllowUserInteraction animations:^{ self.entry.alpha=1; } completion:nil];
}
- (void)touchEnded {
    self.touching=NO;
    if (![self visible] || self.interacting) return;
    self.memory.idle=NO; self.memory.activity++;
    [self applyAnimated:YES]; [self schedule];
}
- (void)touchCancelled {
    self.touching=NO;
    if (![self visible] || self.interacting) return;
    [self applyAnimated:NO]; [self schedule];
}
@end

static DY778LiveEntryDock *DY778EntryDock(UIControl *entry) {
    DY778LiveEntryDock *dock=objc_getAssociatedObject(entry,&DY778EntryDockKey);
    if (dock) return dock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        DY778EntryDocks=[NSHashTable weakObjectsHashTable];
        DY778EntryDockMemories=[NSMutableDictionary new];
        for (NSString *name in @[DY778PreferencesChangedNotification,UIApplicationWillResignActiveNotification,
            UIApplicationDidBecomeActiveNotification])
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                for (DY778LiveEntryDock *item in DY778EntryDocks.allObjects) {
                    if ([note.name isEqualToString:UIApplicationWillResignActiveNotification]) {
                        [item cancel]; item.touching=NO; item.interacting=NO;
                    } else [item refresh];
                }
            }];
    });
    dock=[DY778LiveEntryDock new]; dock.entry=entry; dock.memory=[DY778LiveEntryDockMemory new];
    objc_setAssociatedObject(entry,&DY778EntryDockKey,dock,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [DY778EntryDocks addObject:dock];
    [entry addTarget:dock action:@selector(touchDown) forControlEvents:UIControlEventTouchDown];
    [entry addTarget:dock action:@selector(touchEnded) forControlEvents:UIControlEventTouchUpInside];
    [entry addTarget:dock action:@selector(touchCancelled) forControlEvents:UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    return dock;
}
void DY778LiveEntryDockConfigure(UIControl *entry, NSString *identifier) {
    if (!entry || !DY778EntryOpacityKey(identifier)) return;
    DY778LiveEntryDock *dock=DY778EntryDock(entry);
    if ([dock.identifier isEqualToString:identifier]) return;
    [dock cancel]; dock.touching=NO; dock.interacting=NO;
    DY778LiveEntryDockMemory *memory=DY778EntryDockMemories[identifier];
    if (!memory) { memory=[DY778LiveEntryDockMemory new]; DY778EntryDockMemories[identifier]=memory; }
    dock.identifier=identifier; dock.memory=memory;
}
void DY778LiveEntryDockRefresh(UIControl *entry) {
    [objc_getAssociatedObject(entry,&DY778EntryDockKey) refresh];
}
CGRect DY778LiveEntryRestingFrame(UIView *entry) {
    DY778LiveEntryDock *dock=objc_getAssociatedObject(entry,&DY778EntryDockKey);
    return dock.placed && !dock.interacting ? dock.restingFrame : entry.frame;
}
void DY778LiveEntryPlace(UIControl *entry, CGRect frame, BOOL animated) {
    if (!entry.superview || CGRectIsEmpty(frame) || CGRectIsNull(frame)) return;
    DY778LiveEntryDock *dock=DY778EntryDock(entry);
    if (dock.interacting) return;
    BOOL moved=dock.parent!=entry.superview || !CGRectEqualToRect(dock.parentBounds,entry.superview.bounds);
    if (moved) {
        [dock cancel]; dock.touching=NO;
        [entry.layer removeAllAnimations];
    }
    dock.parent=entry.superview; dock.parentBounds=entry.superview.bounds;
    dock.restingFrame=frame; dock.placed=YES;
    if (!dock.touching) [dock applyAnimated:animated];
    [dock schedule];
}
void DY778LiveEntryInteract(UIControl *entry, BOOL interacting) {
    DY778LiveEntryDock *dock=DY778EntryDock(entry);
    [dock cancel]; dock.interacting=interacting;
    if (interacting) {
        dock.memory.activity++; dock.memory.idle=NO;
        dock.touching=NO;
        [entry.layer removeAllAnimations];
        [dock applyAnimated:NO];
    } else {

        dock.restingFrame=entry.frame;
        [dock schedule];
    }
}
void DY778LiveEntryKeepAwake(UIControl *entry, BOOL awake) {
    DY778LiveEntryDock *dock=DY778EntryDock(entry);
    [dock cancel]; dock.interacting=awake; dock.touching=NO;
    if (awake) { dock.memory.activity++; dock.memory.idle=NO; }
    [dock applyAnimated:YES];
    if (!awake) [dock schedule];
}
