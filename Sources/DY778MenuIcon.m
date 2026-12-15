// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778Core.h"
#import <math.h>

UIImage *DY778MenuIcon(NSString *symbol) {
    if (![symbol isKindOfClass:NSString.class] || !symbol.length) return nil;
    static NSCache<NSString *, UIImage *> *images;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ images = [NSCache new]; images.countLimit = 128; });
    CGFloat scale = UIScreen.mainScreen.scale;
    if (!isfinite(scale) || scale <= 0) scale = 2;
    NSString *key = [NSString stringWithFormat:@"%@|%g", symbol, (double)scale];
    UIImage *cached = [images objectForKey:key];
    if (cached) return cached;
    if ([symbol isEqualToString:@"dy778.redEnvelope"]) {
        UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat preferredFormat];
        format.opaque=NO; format.scale=scale;
        UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(28,28) format:format];
        UIImage *result=[[renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [UIColor.blackColor setFill];
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(5,2,18,24) cornerRadius:4] fill];
            CGContextRef cg=context.CGContext; CGContextSetBlendMode(cg,kCGBlendModeClear);
            UIBezierPath *flap=[UIBezierPath bezierPath]; [flap moveToPoint:CGPointMake(6,8)];
            [flap addQuadCurveToPoint:CGPointMake(22,8) controlPoint:CGPointMake(14,16)];
            flap.lineWidth=1.4; [flap stroke];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(10,13,8,8)] fill];
            CGContextSetBlendMode(cg,kCGBlendModeNormal);
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(13.25,15,1.5,4) cornerRadius:.6] fill];
        }] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        [images setObject:result forKey:key]; return result;
    }
    if ([symbol isEqualToString:@"dy778.comment.ai"] || [symbol isEqualToString:@"dy778.comment.dialogue"]) {
        BOOL ai=[symbol isEqualToString:@"dy778.comment.ai"];
        UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat preferredFormat];
        format.opaque=NO; format.scale=scale;
        UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(28,28) format:format];
        UIImage *result=[[renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [UIColor.blackColor setStroke]; [UIColor.blackColor setFill];
            if (ai) {
                UIBezierPath *bubble=[UIBezierPath bezierPath];
                [bubble moveToPoint:CGPointMake(7,4)]; [bubble addLineToPoint:CGPointMake(21,4)];
                [bubble addQuadCurveToPoint:CGPointMake(25,8) controlPoint:CGPointMake(25,4)];
                [bubble addLineToPoint:CGPointMake(25,18)];
                [bubble addQuadCurveToPoint:CGPointMake(21,22) controlPoint:CGPointMake(25,22)];
                [bubble addLineToPoint:CGPointMake(10,22)]; [bubble addLineToPoint:CGPointMake(5,25)];
                [bubble addLineToPoint:CGPointMake(5,21)];
                [bubble addQuadCurveToPoint:CGPointMake(3,18) controlPoint:CGPointMake(3,21)];
                [bubble addLineToPoint:CGPointMake(3,8)];
                [bubble addQuadCurveToPoint:CGPointMake(7,4) controlPoint:CGPointMake(3,4)];
                [bubble closePath]; bubble.lineWidth=1.7; bubble.lineJoinStyle=kCGLineJoinRound; [bubble stroke];
                NSDictionary *attributes=@{NSFontAttributeName:[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold],
                    NSForegroundColorAttributeName:UIColor.blackColor};
                CGSize size=[@"AI" sizeWithAttributes:attributes];
                [@"AI" drawAtPoint:CGPointMake((28-size.width)/2,(26-size.height)/2) withAttributes:attributes];
            } else {
                UIBezierPath *rear=[UIBezierPath bezierPath];
                [rear moveToPoint:CGPointMake(17,3)]; [rear addLineToPoint:CGPointMake(21,3)];
                [rear addQuadCurveToPoint:CGPointMake(25,7) controlPoint:CGPointMake(25,3)];
                [rear addLineToPoint:CGPointMake(25,14)];
                [rear addQuadCurveToPoint:CGPointMake(22,18) controlPoint:CGPointMake(25,18)];
                rear.lineWidth=1.7; rear.lineCapStyle=kCGLineCapRound; [rear stroke];
                UIBezierPath *front=[UIBezierPath bezierPath];
                [front moveToPoint:CGPointMake(6,7)]; [front addLineToPoint:CGPointMake(17,7)];
                [front addQuadCurveToPoint:CGPointMake(21,11) controlPoint:CGPointMake(21,7)];
                [front addLineToPoint:CGPointMake(21,18)];
                [front addQuadCurveToPoint:CGPointMake(17,22) controlPoint:CGPointMake(21,22)];
                [front addLineToPoint:CGPointMake(9,22)]; [front addLineToPoint:CGPointMake(4,25)];
                [front addLineToPoint:CGPointMake(4,21)];
                [front addQuadCurveToPoint:CGPointMake(2,18) controlPoint:CGPointMake(2,21)];
                [front addLineToPoint:CGPointMake(2,11)];
                [front addQuadCurveToPoint:CGPointMake(6,7) controlPoint:CGPointMake(2,7)];
                [front closePath]; front.lineWidth=1.7; front.lineJoinStyle=kCGLineJoinRound; [front stroke];
                for (NSUInteger i=0;i<3;i++)
                    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(6+i*4,13.5,2,2)] fill];
            }
        }] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        [images setObject:result forKey:key]; return result;
    }
    UIImageSymbolConfiguration *configuration = [UIImageSymbolConfiguration configurationWithPointSize:21 weight:UIImageSymbolWeightMedium];
    UIImage *image = [UIImage systemImageNamed:symbol withConfiguration:configuration] ?:
        [UIImage systemImageNamed:@"circle" withConfiguration:configuration];
    if (!image || image.size.width <= 0 || image.size.height <= 0) return nil;
    image = [image imageWithTintColor:UIColor.blackColor renderingMode:UIImageRenderingModeAlwaysOriginal];
    CGFloat fit = MIN(1, 24 / MAX(image.size.width, image.size.height));
    CGSize size = CGSizeMake(image.size.width * fit, image.size.height * fit);
    CGRect bounds = CGRectMake(round((28 - size.width) * .5 * scale) / scale,
                               round((28 - size.height) * .5 * scale) / scale,
                               size.width, size.height);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.opaque = NO; format.scale = scale;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(28, 28) format:format];
    UIImage *result = [[renderer imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {
        [image drawInRect:bounds];
    }] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    [images setObject:result forKey:key];
    return result;
}
