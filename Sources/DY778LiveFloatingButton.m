// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveFloatingButton.h"
#import "DY778LiveEntries.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

@interface DY778LiveFloatingButton ()
@property(nonatomic,strong) UIImageView *symbol;
@property(nonatomic,strong) UILabel *detail;
@property(nonatomic,strong) UIActivityIndicatorView *spinner;
@property(nonatomic) BOOL dragging;
@property(nonatomic,strong) UIPanGestureRecognizer *dragGesture;
@end
@implementation DY778LiveFloatingButton
- (void)setHidden:(BOOL)hidden {
    BOOL resolved=DY778LiveEntryHidden(self,hidden,self.positionKey,self.symbol.image,self.busy ? @"处理中" : self.detail.text);
    if (self.hidden==resolved) return;
    [super setHidden:resolved]; DY778LiveEntryRefreshPlayback(self.symbol); DY778LiveEntryDockRefresh(self);
}
- (void)didMoveToSuperview {
    [super didMoveToSuperview]; DY778LiveEntryRefresh(self);
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        self.backgroundColor=[UIColor colorWithWhite:.07 alpha:.94];
        self.layer.cornerRadius=22; self.layer.cornerCurve=kCACornerCurveContinuous;
        self.layer.borderWidth=1; self.layer.borderColor=[UIColor colorWithWhite:1 alpha:.15].CGColor;
        self.layer.shadowColor=UIColor.blackColor.CGColor; self.layer.shadowOpacity=.18;
        self.layer.shadowRadius=6; self.layer.shadowOffset=CGSizeMake(0,2);
        _defaultPosition=CGPointMake(1,.35); _overlayRole=DY778LiveOverlayRoleNone;
        _symbol=[UIImageView new]; _symbol.contentMode=UIViewContentModeScaleAspectFit;
        _symbol.tintColor=UIColor.whiteColor;
        _detail=[UILabel new]; _detail.font=[UIFont monospacedDigitSystemFontOfSize:9 weight:UIFontWeightSemibold];
        _detail.textColor=UIColor.whiteColor; _detail.textAlignment=NSTextAlignmentCenter;
        _detail.adjustsFontSizeToFitWidth=YES; _detail.minimumScaleFactor=.8;
        _spinner=[[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        _spinner.color=UIColor.whiteColor;
        for (UIView *v in @[_symbol,_detail,_spinner]) { v.userInteractionEnabled=NO; [self addSubview:v]; }
        UIPanGestureRecognizer *pan=[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pan:)];
        self.dragGesture=pan; pan.maximumNumberOfTouches=1; pan.cancelsTouchesInView=YES; [self addGestureRecognizer:pan];
        self.isAccessibilityElement=YES; self.accessibilityTraits=UIAccessibilityTraitButton;
    }
    return self;
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    DY778LiveEntryDockRefresh(self);

    for (UIView *v=self.superview;v;v=v.superview)
        for (UIGestureRecognizer *gesture in v.gestureRecognizers)
            if ([gesture isKindOfClass:UIPanGestureRecognizer.class] && ((UIPanGestureRecognizer *)gesture).minimumNumberOfTouches==1)
                [gesture requireGestureRecognizerToFail:self.dragGesture];
}
- (NSString *)orientationKey {
    return [NSString stringWithFormat:@"%@.%@",self.positionKey ?: @"liveTools.entryPosition",
        self.superview.bounds.size.width>self.superview.bounds.size.height ? @"landscape" : @"portrait"];
}
- (CGRect)availableRect {
    return CGRectInset(UIEdgeInsetsInsetRect(self.superview.bounds,self.superview.safeAreaInsets),10,10);
}
- (void)fitInParent {
    DY778LiveEntryRefresh(self);
    [self setNeedsLayout];
    if (DY778LiveOverlaysHidden(self.superview)) self.hidden=YES;
    if (!self.superview || self.dragging) return;
    if (DY778Bool(@"liveEntries.collect") && ![self.positionKey isEqualToString:@"liveEntries.collectionPosition"]) {

        self.frame=CGRectMake(10,10,44,44); return;
    }
    CGFloat side=ceil(44*MAX(1,DY778LiveEntryIconScale(self.positionKey)));
    CGRect r=[self availableRect]; if (r.size.width<side || r.size.height<side) { self.hidden=YES; return; }
    id saved=[DY778Preferences() objectForKey:[self orientationKey]];
    BOOL hasSaved=[saved isKindOfClass:NSArray.class] && [saved count]==2 &&
        [saved[0] isKindOfClass:NSNumber.class] && [saved[1] isKindOfClass:NSNumber.class];
    double x=self.defaultPosition.x,y=self.defaultPosition.y;
    if (hasSaved) {
        x=[saved[0] doubleValue]; y=[saved[1] doubleValue];
    }
    if (!isfinite(x) || !isfinite(y)) { hasSaved=NO; x=self.defaultPosition.x; y=self.defaultPosition.y; }
    if (!isfinite(x)) x=1; if (!isfinite(y)) y=.35;
    DY778LiveOverlayRole role=self.overlayRole;
    if (role==DY778LiveOverlayRoleNone) {
        if ([self.positionKey isEqualToString:@"liveTools.identityPosition"]) role=DY778LiveOverlayRoleIdentity;
        else if ([self.positionKey isEqualToString:@"redEnvelope.entryPosition"]) role=DY778LiveOverlayRoleRedEnvelope;
    }
    CGRect defaultFrame=role==DY778LiveOverlayRoleNone ? CGRectZero :
        DY778LiveOverlayDefaultFrame(role,self.superview,CGSizeMake(side,side));
    if (!hasSaved && role!=DY778LiveOverlayRoleNone && CGRectIsEmpty(defaultFrame)) { self.hidden=YES; return; }
    CGRect frame=defaultFrame;
    if (hasSaved || role==DY778LiveOverlayRoleNone) frame=CGRectMake(r.origin.x+MAX(0,MIN(1,x))*(r.size.width-side),
        r.origin.y+MAX(0,MIN(1,y))*(r.size.height-side),side,side);
    frame=DY778LiveOverlayAvoidOverlap(self,DY778LiveEntrySnap(frame,r));
    if (CGRectIsEmpty(frame)) { self.hidden=YES; return; }
    DY778LiveEntryPlace(self,frame,NO);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    DY778LiveEntryApplyAppearance(self,self.positionKey);
    UIImage *custom=DY778LiveEntryCustomizedIcon(self.positionKey,nil);
    BOOL iconOnly=DY778LiveEntryTextHidden(self.positionKey);
    BOOL hasText=self.detail.text.length>0 && !iconOnly;
    CGFloat scale=DY778LiveEntryIconScale(self.positionKey);
    CGFloat side=(iconOnly ? 38 : hasText ? 20 : 22)*scale;
    CGFloat width=self.bounds.size.width,height=self.bounds.size.height;
    CGFloat centerY=hasText ? (height-12)/2 : height/2;
    CGRect iconFrame=CGRectMake((width-side)/2,centerY-side/2,side,side);
    DY778LiveEntryLayoutIcon(self.symbol,custom,iconFrame,self.busy);
    self.detail.frame=CGRectMake(2,height-16,width-4,12); self.detail.hidden=!hasText || self.busy;
    self.spinner.center=CGPointMake(width/2,height/2);
    self.layer.cornerRadius=MIN(width,height)/2;
    self.layer.shadowPath=[UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:self.layer.cornerRadius].CGPath;
}
- (void)setBusy:(BOOL)busy {
    _busy=busy; busy ? [self.spinner startAnimating] : [self.spinner stopAnimating]; [self setNeedsLayout];
}
- (void)pan:(UIPanGestureRecognizer *)g {
    UIView *parent=self.superview; if (!parent) return;
    if (g.state==UIGestureRecognizerStateBegan) { self.dragging=YES; DY778LiveEntryInteract(self,YES); }
    CGPoint delta=[g translationInView:parent]; CGRect r=[self availableRect];
    CGRect f=CGRectOffset(self.frame,delta.x,delta.y);
    f.origin.x=MAX(CGRectGetMinX(r),MIN(f.origin.x,CGRectGetMaxX(r)-f.size.width));
    f.origin.y=MAX(CGRectGetMinY(r),MIN(f.origin.y,CGRectGetMaxY(r)-f.size.height));
    self.frame=f; [g setTranslation:CGPointZero inView:parent];
    if (g.state==UIGestureRecognizerStateEnded || g.state==UIGestureRecognizerStateCancelled || g.state==UIGestureRecognizerStateFailed) {
        self.dragging=NO;
        DY778LiveEntryInteract(self,NO);
        CGRect resolved=DY778LiveOverlayAvoidOverlap(self,DY778LiveEntrySnap(f,r));
        if (CGRectIsEmpty(resolved)) { self.hidden=YES; return; }
        f=resolved; DY778LiveEntryPlace(self,f,YES);
        double x=(f.origin.x-r.origin.x)/MAX(1,r.size.width-f.size.width);
        double y=(f.origin.y-r.origin.y)/MAX(1,r.size.height-f.size.height);
        [DY778Preferences() setObject:@[@(MAX(0,MIN(1,x))),@(MAX(0,MIN(1,y)))] forKey:[self orientationKey]];
    }
}
@end
