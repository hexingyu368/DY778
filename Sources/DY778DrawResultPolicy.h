// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

static inline NSString *DY778DrawText(NSString *value) {
    return [[value componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
}
static inline unsigned DY778DrawCategory(NSString *value,BOOL superPanel) {
    NSString *text=DY778DrawText(value);
    if (!text.length || text.length>1800) return 0;
    unsigned type=superPanel || [text containsString:@"超级福袋"] ? 4 : [text containsString:@"福袋"] ? 2 : 0;
    if ([text containsString:@"红包"]) type=type ? 0 : 1;
    if (!type) return 0;
    for (NSString *skip in @[@"恭喜",@"已中奖",@"中奖了",@"中奖啦",@"抽中了",@"已抽中",@"领取奖励",@"领取奖品",@"确认领奖",@"去领奖",@"立即领奖",@"已获得",@"已抢到",@"去领取",@"立即领取",@"确认领取",@"收货地址",@"填写地址",@"支付",@"确认送出",@"等待开奖",@"待开奖",@"开奖中",@"立即参与",@"去参与",@"参与条件"])
        if ([text containsString:skip]) return 0;
    for (NSString *miss in @[@"没抽中",@"未抽中",@"没有抽中",@"未能抽中",@"没能抽中",@"未中奖",@"没中奖",@"没有中奖",@"未能中奖",@"未抢到",@"没抢到",@"没有抢到",@"未能抢到",@"擦肩而过",@"手慢了"])
        if ([text containsString:miss]) return type;
    return 0;
}
static inline int DY778DrawButtonRank(NSString *text) {
    if ([text isEqual:@"知道了"] || [text isEqual:@"我知道了"]) return 2;
    return [@[@"关闭",@"关闭弹窗",@"关闭福袋弹窗",@"×",@"✕",@"✖"] containsObject:text ?: @""] ? 1 : 0;
}
static inline BOOL DY778DrawHit(UIView *button) {
    if (!button.window || CGRectIsEmpty(button.bounds)) return NO;
    CGPoint point=CGPointMake(CGRectGetMidX(button.bounds),CGRectGetMidY(button.bounds));
    UIView *hit=[button.window hitTest:[button convertPoint:point toView:button.window] withEvent:nil];
    return hit==button || [hit isDescendantOfView:button];
}
