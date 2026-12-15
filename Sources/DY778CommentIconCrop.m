// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778CommentIconGeometry.h"
#import "DY778CommentIconCrop.h"
#import "DY778Core.h"
#import <QuartzCore/QuartzCore.h>
#include <math.h>

@interface DY778CommentIconCrop : UIViewController <UIScrollViewDelegate>
@property(nonatomic,strong) UIImage *image;
@property(nonatomic,strong) UIScrollView *viewport;
@property(nonatomic,strong) UIImageView *imageView;
@property(nonatomic,strong) UILabel *guide;
@property(nonatomic,strong) UISegmentedControl *shape;
@property(nonatomic,copy) void (^completion)(NSData *);
@property(nonatomic) CGFloat lastSide;
@property(nonatomic) BOOL finished;
@end
@implementation DY778CommentIconCrop
- (void)viewDidLoad {
    [super viewDidLoad]; self.title=@"裁剪排序图标"; DY778StyleController(self);
    self.navigationItem.leftBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"取消" style:UIBarButtonItemStylePlain target:self action:@selector(cancel)];
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"使用" style:UIBarButtonItemStyleDone target:self action:@selector(save)];
    self.guide=[UILabel new]; self.guide.text=@"拖动图片调整位置，双指缩放\n圆框内为最终图标，框外会裁掉";
    self.guide.numberOfLines=0; self.guide.textAlignment=NSTextAlignmentCenter; self.guide.textColor=UIColor.secondaryLabelColor;
    self.guide.font=[UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline]; [self.view addSubview:self.guide];
    self.shape=[[UISegmentedControl alloc] initWithItems:@[@"圆形",@"方形"]]; self.shape.selectedSegmentIndex=0;
    [self.shape addTarget:self action:@selector(shapeChanged) forControlEvents:UIControlEventValueChanged]; [self.view addSubview:self.shape];
    self.viewport=[UIScrollView new]; self.viewport.delegate=self; self.viewport.clipsToBounds=YES;
    self.viewport.backgroundColor=UIColor.tertiarySystemFillColor; self.viewport.showsHorizontalScrollIndicator=NO; self.viewport.showsVerticalScrollIndicator=NO;
    self.viewport.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
    self.viewport.bounces=NO; self.viewport.bouncesZoom=NO; self.viewport.decelerationRate=UIScrollViewDecelerationRateFast;
    self.viewport.layer.borderWidth=1.5; self.viewport.layer.borderColor=DY778Accent().CGColor;
    self.viewport.accessibilityLabel=@"图标裁剪区域"; self.viewport.accessibilityHint=@"拖动图片，双指缩放；点使用保存";
    self.imageView=[[UIImageView alloc] initWithImage:self.image]; self.imageView.frame=(CGRect){CGPointZero,self.image.size};
    [self.viewport addSubview:self.imageView]; [self.view addSubview:self.viewport];
    UITapGestureRecognizer *doubleTap=[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(resetCrop)];
    doubleTap.numberOfTapsRequired=2; [self.viewport addGestureRecognizer:doubleTap];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews]; CGRect safe=UIEdgeInsetsInsetRect(self.view.bounds,self.view.safeAreaInsets);
    self.guide.frame=CGRectMake(CGRectGetMinX(safe)+20,CGRectGetMinY(safe)+12,MAX(1,safe.size.width-40),58);
    self.shape.frame=CGRectMake(CGRectGetMidX(safe)-100,CGRectGetMinY(safe)+82,200,32);
    CGFloat side=MAX(1,MIN(360,MIN(safe.size.width-40,safe.size.height-160)));
    if (fabs(side-self.lastSide)>.5) {
        CGPoint center=CGPointMake(.5,.5); CGFloat ratio=1;
        if (self.lastSide>0 && self.viewport.zoomScale>0) {
            center=CGPointMake((self.viewport.contentOffset.x+self.lastSide/2)/(self.image.size.width*self.viewport.zoomScale),
                (self.viewport.contentOffset.y+self.lastSide/2)/(self.image.size.height*self.viewport.zoomScale));
            ratio=self.viewport.zoomScale/self.viewport.minimumZoomScale;
        }
        self.lastSide=side;
        self.viewport.frame=CGRectMake(CGRectGetMidX(safe)-side/2,CGRectGetMinY(safe)+136,side,side);
        CGFloat minimum=MAX(side/self.image.size.width,side/self.image.size.height);
        self.viewport.minimumZoomScale=minimum; self.viewport.maximumZoomScale=minimum*16;

        self.viewport.contentInset=UIEdgeInsetsMake(side/2,side/2,side/2,side/2);
        self.viewport.zoomScale=MAX(minimum,MIN(minimum*16,minimum*ratio));
        self.viewport.contentOffset=CGPointMake(center.x*self.image.size.width*self.viewport.zoomScale-side/2,
            center.y*self.image.size.height*self.viewport.zoomScale-side/2);
    }
    self.viewport.frame=CGRectMake(CGRectGetMidX(safe)-side/2,CGRectGetMinY(safe)+136,side,side);
    [self shapeChanged];
}
- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scrollView { return self.imageView; }
- (void)shapeChanged { self.viewport.layer.cornerRadius=self.shape.selectedSegmentIndex==0 ? self.lastSide/2 : 0; }
- (void)resetCrop {
    self.viewport.zoomScale=self.viewport.minimumZoomScale;
    self.viewport.contentOffset=CGPointMake((self.image.size.width*self.viewport.zoomScale-self.lastSide)/2,
        (self.image.size.height*self.viewport.zoomScale-self.lastSide)/2);
}
- (void)cancel { if (!self.finished) { self.finished=YES; self.completion=nil; [self.navigationController popViewControllerAnimated:YES]; } }
- (void)save {
    if (self.finished || self.lastSide<=0 || !self.image.CGImage) return;
    [self.viewport setContentOffset:self.viewport.contentOffset animated:NO];
    CGRect drawn=[self.imageView convertRect:self.imageView.bounds toView:self.viewport];

    DY778CropRect mapped=DY778CropExportRect(drawn.origin.x,drawn.origin.y,drawn.size.width,drawn.size.height,self.viewport.bounds.origin.x,self.viewport.bounds.origin.y,self.lastSide);
    CGRect target=CGRectMake(mapped.x,mapped.y,mapped.width,mapped.height);
    if (!isfinite(target.size.width) || target.size.width<=0 || CGRectIsEmpty(CGRectIntersection(target,CGRectMake(0,0,256,256)))) {
        DY778Toast(@"请将图片拖入裁剪框"); return;
    }
    UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat defaultFormat]; format.opaque=NO; format.scale=1;
    BOOL circle=self.shape.selectedSegmentIndex==0;
    UIImage *cropped=[[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(256,256) format:format] imageWithActions:^(__unused UIGraphicsImageRendererContext *context){
        if (circle) [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(0,0,256,256)] addClip];
        [self.image drawInRect:target];
    }];
    NSData *png=UIImagePNGRepresentation(cropped); if (!png.length) { DY778Toast(@"裁剪失败，请重新选择图片"); return; }
    self.finished=YES; void (^done)(NSData *)=self.completion; self.completion=nil;
    if (done) done(png); [self.navigationController popViewControllerAnimated:YES];
}
@end
void DY778PresentCommentIconCrop(UIViewController *source,UIImage *image,void (^completion)(NSData *png)) {
    if (!NSThread.isMainThread || !source.navigationController || !image.CGImage || image.size.width<=0 || image.size.height<=0) return;
    DY778CommentIconCrop *crop=[DY778CommentIconCrop new]; crop.image=image; crop.completion=completion;
    [source.navigationController pushViewController:crop animated:YES];
}
