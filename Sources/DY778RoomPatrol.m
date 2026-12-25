// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778RoomPatrol.h"
#import "DY778Core.h"
#import "DY778LuckyBag.h"
#import "DY778LuckyFilter.h"
#import "DY778SuperLucky.h"

typedef NS_ENUM(NSInteger, DY778PatrolState) {
    DY778PatrolIdle, DY778PatrolPick, DY778PatrolEntering,
    DY778PatrolInRoom, DY778PatrolReturning, DY778PatrolScrolling,
    // 自动搜索三步：开放大镜 → 填巡房搜索词提交 → 点直播分页。
    DY778PatrolSearchOpen, DY778PatrolSearchFill, DY778PatrolSearchLiveTab,
};

@interface DY778RoomPatrol : NSObject
@property(nonatomic) DY778PatrolState state;
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic, strong) UIButton *button;
@property(nonatomic, weak) UIViewController *listController;
@property(nonatomic, weak) UIScrollView *listView;
@property(nonatomic, strong) NSMutableSet<NSString *> *visited;
@property(nonatomic) NSTimeInterval stateSince;
@property(nonatomic) NSTimeInterval roomSince;
@property(nonatomic) BOOL luckySeen;
@property(nonatomic) BOOL superSeen;
@property(nonatomic) NSInteger roomsVisited;
@property(nonatomic) NSInteger scrollRounds;
@property(nonatomic) NSInteger joinTapCount;
@property(nonatomic) NSTimeInterval lastJoinTapAt;
@property(nonatomic) NSInteger standaloneJoinTapCount;
@property(nonatomic) NSTimeInterval lastStandaloneJoinTapAt;
@property(nonatomic) NSInteger standaloneJoinAbsentTicks;
@property(nonatomic, strong) NSTimer *joinTimer;
@property(nonatomic, copy) NSString *statusText;
@property(nonatomic) NSInteger searchAttempts;
@property(nonatomic) BOOL liveTabTapped;
@property(nonatomic) NSTimeInterval lastSearchTapAt;
@property(nonatomic) NSInteger searchCoordAttempts;
@property(nonatomic, weak) UIView *currentCell;
@property(nonatomic) BOOL coordTapTried;
+ (instancetype)shared;
@end

static void DY778PatrolLog(NSString *message) {
    DY778LuckyFilterLog([@"[巡房] " stringByAppendingString:message ?: @""]);
}

static void DY778CollectLabels(UIView *view, NSMutableArray<NSString *> *out) {
    if (out.count >= 6) return;
    if ([view isKindOfClass:UILabel.class]) {
        NSString *text = [(UILabel *)view text];
        if (text.length) [out addObject:text];
    }
    for (UIView *sub in view.subviews) DY778CollectLabels(sub, out);
}

static NSString *DY778CellIdentity(UIView *cell) {
    NSMutableArray<NSString *> *labels = [NSMutableArray array];
    DY778CollectLabels(cell, labels);
    if (labels.count) return [labels componentsJoinedByString:@"|"];
    return [NSString stringWithFormat:@"%@-%@", NSStringFromClass(cell.class),
        NSStringFromCGRect(cell.frame)];
}

static void DY778FindLists(UIView *view, NSMutableArray<UIScrollView *> *out) {
    if (([view isKindOfClass:UICollectionView.class] ||
         [view isKindOfClass:UITableView.class]) && !view.hidden && view.alpha > 0.05 &&
        view.bounds.size.width > 200 && view.bounds.size.height > 200)
        [out addObject:(UIScrollView *)view];
    for (UIView *sub in view.subviews) DY778FindLists(sub, out);
}

static UIScrollView *DY778LargestList(UIWindow *window) {
    NSMutableArray<UIScrollView *> *lists = [NSMutableArray array];
    DY778FindLists(window, lists);
    UIScrollView *best = nil;
    for (UIScrollView *list in lists) {
        // 跳过 DY778 自己的设置页列表（类名带 DY778 的 cell 居多时靠尺寸也难分，
        // 这里按所在控制器类名过滤）。
        UIResponder *responder = list;
        BOOL ours = NO;
        while ((responder = responder.nextResponder)) {
            if ([NSStringFromClass(responder.class) hasPrefix:@"DY778"]) { ours = YES; break; }
            if ([responder isKindOfClass:UIViewController.class]) break;
        }
        if (ours) continue;
        if (!best || list.bounds.size.height > best.bounds.size.height) best = list;
    }
    return best;
}

static BOOL DY778TapCell(UIScrollView *list, UIView *cell) {
    @try {
        if ([list isKindOfClass:UICollectionView.class]) {
            UICollectionView *collection = (UICollectionView *)list;
            NSIndexPath *path = [collection indexPathForCell:(UICollectionViewCell *)cell];
            id delegate = collection.delegate;
            if (path && [delegate respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)]) {
                [delegate collectionView:collection didSelectItemAtIndexPath:path];
                return YES;
            }
        } else if ([list isKindOfClass:UITableView.class]) {
            UITableView *table = (UITableView *)list;
            NSIndexPath *path = [table indexPathForCell:(UITableViewCell *)cell];
            id delegate = table.delegate;
            if (path && [delegate respondsToSelector:@selector(tableView:didSelectRowAtIndexPath:)]) {
                [delegate tableView:table didSelectRowAtIndexPath:path];
                return YES;
            }
        }
    } @catch (__unused NSException *exception) { return NO; }
    // 兜底：触发 cell 上的点按手势目标。
    for (UIGestureRecognizer *gesture in cell.gestureRecognizers) {
        if ([gesture isKindOfClass:UITapGestureRecognizer.class] && gesture.enabled) {
            @try {
                for (id target in [gesture valueForKey:@"targets"] ?: @[]) {
                    SEL action = NSSelectorFromString([target valueForKey:@"action"] ?: @"");
                    id object = [target valueForKey:@"target"];
                    if (action && [object respondsToSelector:action])
                        ((void (*)(id, SEL, id))objc_msgSend)(object, action, gesture);
                }
                return YES;
            } @catch (__unused NSException *exception) {}
        }
    }
    return NO;
}

static BOOL DY778FindBackButton(UIView *view, UIButton **out, CGFloat maxY) {
    if ([view isKindOfClass:UIButton.class] && !view.hidden && view.alpha > 0.05) {
        UIButton *button = (UIButton *)view;
        CGRect frame = [button convertRect:button.bounds toView:nil];
        NSString *label = button.accessibilityLabel ?: @"";
        BOOL named = [label containsString:@"返回"] || [label containsString:@"关闭"] ||
            [label.lowercaseString containsString:@"back"] || [label.lowercaseString containsString:@"close"];
        if (named && frame.origin.y < maxY && frame.size.width > 20) { *out = button; return YES; }
    }
    for (UIView *sub in view.subviews)
        if (DY778FindBackButton(sub, out, maxY)) return YES;
    return NO;
}


// 一键参与 UI 兜底：超级福袋面板底部「一键发表评论」等按钮，
// 原生自动发送失败时直接模拟点击。只认白名单文案，含付费字样一律不点。
static NSString *DY778JoinNormalizedText(NSString *text) {
    if (![text isKindOfClass:NSString.class]) return @"";
    return [[text componentsSeparatedByCharactersInSet:
        NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
}

static BOOL DY778JoinTextMatches(NSString *text) {
    NSString *normalized = DY778JoinNormalizedText(text);
    if (!normalized.length) return NO;
    for (NSString *bad in @[@"购买", @"下单", @"支付", @"充值", @"钻石"])
        if ([normalized containsString:bad]) return NO;
    for (NSString *good in @[@"一键发表评论", @"一键参与", @"立即参与"])
        if ([normalized containsString:good]) return YES;
    return NO;
}

static BOOL DY778ViewVisibleOnScreen(UIView *view, UIWindow *window) {
    if (!view.window || view.hidden || view.alpha <= 0.05) return NO;
    for (UIView *ancestor = view.superview; ancestor; ancestor = ancestor.superview)
        if (ancestor.hidden || ancestor.alpha <= 0.05) return NO;
    CGRect frame = [view convertRect:view.bounds toView:window];
    return frame.size.width > 20 && frame.size.height > 10 &&
        CGRectIntersectsRect(frame, window.bounds);
}

// 在子树里找文案命中且可点击的元素：UIButton/UIControl 本身，
// 或带点按手势的容器（文案可能在子 UILabel/accessibilityLabel 上）。
static void DY778FindJoinCandidates(UIView *view, UIWindow *window,
                                    NSMutableArray<UIView *> *out, NSInteger *budget) {
    if (*budget <= 0 || out.count >= 4) return;
    (*budget)--;
    if (view.hidden || view.alpha <= 0.05) return;
    BOOL matched = DY778JoinTextMatches(view.accessibilityLabel);
    if (!matched && [view isKindOfClass:UIButton.class]) {
        UIButton *button = (UIButton *)view;
        matched = DY778JoinTextMatches([button titleForState:UIControlStateNormal]) ||
            DY778JoinTextMatches(button.titleLabel.text);
    }
    if (!matched && [view isKindOfClass:UILabel.class])
        matched = DY778JoinTextMatches([(UILabel *)view text]);
    if (matched) {
        // 向上找最近的可点击祖先（control 或带 tap 手势），找不到就用自己。
        UIView *target = view;
        for (UIView *ancestor = view; ancestor && ancestor != window;
             ancestor = ancestor.superview) {
            BOOL tappable = [ancestor isKindOfClass:UIControl.class];
            if (!tappable)
                for (UIGestureRecognizer *gesture in ancestor.gestureRecognizers)
                    if ([gesture isKindOfClass:UITapGestureRecognizer.class] && gesture.enabled)
                        tappable = YES;
            if (tappable) { target = ancestor; break; }
        }
        BOOL enabled = ![target isKindOfClass:UIControl.class] ||
            [(UIControl *)target isEnabled];
        if (enabled && DY778ViewVisibleOnScreen(target, window) &&
            ![out containsObject:target])
            [out addObject:target];
        return; // 命中子树不再深入，避免重复候选
    }
    for (UIView *sub in view.subviews)
        DY778FindJoinCandidates(sub, window, out, budget);
}

static BOOL DY778TapJoinTarget(UIView *target) {
    @try {
        if ([target isKindOfClass:UIControl.class]) {
            [(UIControl *)target sendActionsForControlEvents:UIControlEventTouchUpInside];
            return YES;
        }
        for (UIGestureRecognizer *gesture in target.gestureRecognizers) {
            if (![gesture isKindOfClass:UITapGestureRecognizer.class] || !gesture.enabled)
                continue;
            for (id pair in [gesture valueForKey:@"targets"] ?: @[]) {
                SEL action = NSSelectorFromString([pair valueForKey:@"action"] ?: @"");
                id object = [pair valueForKey:@"target"];
                if (action && [object respondsToSelector:action]) {
                    ((void (*)(id, SEL, id))objc_msgSend)(object, action, gesture);
                    return YES;
                }
            }
        }
    } @catch (__unused NSException *exception) { return NO; }
    return NO;
}


// ---- 座標合成觸摸兜底 ----
// 放大鏡/直播卡片搵唔到可點擊元素或 delegate 點擊無反應時，
// 合成 UITouch 派發到 window，模仿真手指撳嗰個座標。
// 只喺巡房運行時由狀態機調用，主線程、座標喺屏內先派發。
static BOOL DY778SyntheticTap(UIWindow *window, CGPoint point, NSString *what) {
    if (!window || ![NSThread isMainThread]) return NO;
    if (!CGRectContainsPoint(window.bounds, point)) {
        DY778PatrolLog([NSString stringWithFormat:
            @"座標點擊跳過（%@ 座標 %.0f,%.0f 出屏）", what, point.x, point.y]);
        return NO;
    }
    @try {
        UIView *hit = [window hitTest:point withEvent:nil];
        if (!hit) return NO;
        UITouch *touch = [[UITouch alloc] init];
        SEL setWindow = NSSelectorFromString(@"_setWindow:");
        SEL setView = NSSelectorFromString(@"_setView:");
        SEL setPhase = NSSelectorFromString(@"_setPhase:");
        SEL setTapCount = NSSelectorFromString(@"_setTapCount:");
        SEL setTimestamp = NSSelectorFromString(@"_setTimestamp:");
        SEL setLocation = NSSelectorFromString(@"_setLocationInWindow:resetPrevious:");
        SEL touchesEvent = NSSelectorFromString(@"_touchesEvent");
        if (![touch respondsToSelector:setWindow] ||
            ![touch respondsToSelector:setPhase] ||
            ![touch respondsToSelector:setLocation] ||
            ![UIApplication.sharedApplication respondsToSelector:touchesEvent]) {
            DY778PatrolLog([NSString stringWithFormat:
                @"座標點擊失敗（%@ 私有觸摸接口不可用）", what]);
            return NO;
        }
        ((void (*)(id, SEL, id))objc_msgSend)(touch, setWindow, window);
        if ([touch respondsToSelector:setView])
            ((void (*)(id, SEL, id))objc_msgSend)(touch, setView, hit);
        if ([touch respondsToSelector:setTapCount])
            ((void (*)(id, SEL, NSUInteger))objc_msgSend)(touch, setTapCount, 1);
        if ([touch respondsToSelector:setTimestamp])
            ((void (*)(id, SEL, NSTimeInterval))objc_msgSend)(
                touch, setTimestamp, CACurrentMediaTime());
        ((void (*)(id, SEL, CGPoint, BOOL))objc_msgSend)(
            touch, setLocation, point, YES);
        UIEvent *event = ((id (*)(id, SEL))objc_msgSend)(
            UIApplication.sharedApplication, touchesEvent);
        if (!event) return NO;
        SEL clearTouches = NSSelectorFromString(@"_clearTouches");
        SEL addTouch = NSSelectorFromString(@"_addTouch:forDelayedDelivery:");
        if ([event respondsToSelector:clearTouches])
            ((void (*)(id, SEL))objc_msgSend)(event, clearTouches);
        if ([event respondsToSelector:addTouch])
            ((void (*)(id, SEL, id, BOOL))objc_msgSend)(event, addTouch, touch, NO);
        // Began → Ended，兩次派發模仿一次完整點按。
        ((void (*)(id, SEL, UITouchPhase))objc_msgSend)(
            touch, setPhase, UITouchPhaseBegan);
        [window sendEvent:event];
        ((void (*)(id, SEL, UITouchPhase))objc_msgSend)(
            touch, setPhase, UITouchPhaseEnded);
        [window sendEvent:event];
        if ([event respondsToSelector:clearTouches])
            ((void (*)(id, SEL))objc_msgSend)(event, clearTouches);
        DY778PatrolLog([NSString stringWithFormat:
            @"座標點擊 %@（%.0f,%.0f，命中 %@）",
            what, point.x, point.y, NSStringFromClass(hit.class)]);
        return YES;
    } @catch (NSException *exception) {
        DY778PatrolLog([NSString stringWithFormat:
            @"座標點擊異常（%@ %@）", what, exception.name]);
        return NO;
    }
}

// ---- 自动搜索巡房：UI 模仿手动，唔用接口 ----
// 付费防護：文案含購買類字樣嘅元素一律唔撳（同自動撳福袋掣一致）。
static BOOL DY778PatrolTextIsPaid(NSString *text) {
    NSString *normalized = DY778JoinNormalizedText(text);
    for (NSString *bad in @[@"购买", @"下单", @"支付", @"充值", @"钻石"])
        if ([normalized containsString:bad]) return YES;
    return NO;
}
static NSArray<NSString *> *DY778PatrolTextsOf(UIView *view) {
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    if (view.accessibilityLabel.length) [texts addObject:view.accessibilityLabel];
    if ([view isKindOfClass:UIButton.class]) {
        NSString *title = [(UIButton *)view titleForState:UIControlStateNormal];
        if (title.length) [texts addObject:title];
        if (((UIButton *)view).titleLabel.text.length)
            [texts addObject:((UIButton *)view).titleLabel.text];
    }
    if ([view isKindOfClass:UILabel.class] && [(UILabel *)view text].length)
        [texts addObject:[(UILabel *)view text]];
    return texts;
}
// 搵文案命中 predicate 嘅可點擊元素（向上搵最近 UIControl/tap 手勢祖先）。
static void DY778FindTappable(UIView *view, UIWindow *window,
                              BOOL (^match)(NSString *text),
                              NSMutableArray<UIView *> *out, NSInteger *budget) {
    if (*budget <= 0 || out.count >= 8) return;
    (*budget)--;
    if (view.hidden || view.alpha <= 0.05) return;
    BOOL matched = NO;
    for (NSString *text in DY778PatrolTextsOf(view)) {
        if (DY778PatrolTextIsPaid(text)) { matched = NO; break; }
        if (match(text)) matched = YES;
    }
    if (matched) {
        UIView *target = view;
        for (UIView *ancestor = view; ancestor && ancestor != window;
             ancestor = ancestor.superview) {
            BOOL tappable = [ancestor isKindOfClass:UIControl.class];
            if (!tappable)
                for (UIGestureRecognizer *gesture in ancestor.gestureRecognizers)
                    if ([gesture isKindOfClass:UITapGestureRecognizer.class] && gesture.enabled)
                        tappable = YES;
            if (tappable) { target = ancestor; break; }
        }
        BOOL enabled = ![target isKindOfClass:UIControl.class] ||
            [(UIControl *)target isEnabled];
        if (enabled && DY778ViewVisibleOnScreen(target, window) &&
            ![out containsObject:target])
            [out addObject:target];
        return;
    }
    for (UIView *sub in view.subviews)
        DY778FindTappable(sub, window, match, out, budget);
}
static NSArray<UIView *> *DY778PatrolFind(UIWindow *window, BOOL (^match)(NSString *)) {
    NSMutableArray<UIView *> *out = [NSMutableArray array];
    NSInteger budget = 6000;
    DY778FindTappable(window, window, match, out, &budget);
    return out;
}
// 放大鏡/搜索入口：label 含搜索/search，優先頂部最右；冇 label 就用右上按鈕兜底。
static UIView *DY778FindSearchEntry(UIWindow *window, UIView *exclude) {
    NSArray<UIView *> *candidates = DY778PatrolFind(window, ^BOOL(NSString *text) {
        return [text containsString:@"搜索"] ||
            [text.lowercaseString containsString:@"search"];
    });
    UIView *best = nil; CGFloat bestScore = -1e9;
    for (UIView *candidate in candidates) {
        if (candidate == exclude) continue;
        CGRect frame = [candidate convertRect:candidate.bounds toView:window];
        if (frame.origin.y > 200) continue; // 入口喺頂部
        CGFloat score = frame.origin.x - frame.origin.y;
        if (score > bestScore) { bestScore = score; best = candidate; }
    }
    if (best) return best;
    // 兜底：右上區域最右嘅按鈕（放大鏡通常喺度）。
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:window];
    NSInteger budget = 6000;
    while (stack.count && budget-- > 0) {
        UIView *view = stack.lastObject; [stack removeLastObject];
        if ([view isKindOfClass:UIButton.class] && view != exclude &&
            DY778ViewVisibleOnScreen(view, window)) {
            CGRect frame = [view convertRect:view.bounds toView:window];
            BOOL paid = NO;
            for (NSString *text in DY778PatrolTextsOf(view))
                if (DY778PatrolTextIsPaid(text)) paid = YES;
            if (!paid && frame.origin.y < 160 &&
                frame.origin.x > window.bounds.size.width - 90 &&
                frame.size.width >= 24 && frame.size.width <= 80 &&
                frame.size.height >= 24 && frame.size.height <= 80) {
                CGFloat score = frame.origin.x - frame.origin.y;
                if (score > bestScore) { bestScore = score; best = view; }
            }
        }
        [stack addObjectsFromArray:view.subviews];
    }
    return best;
}
// 搜索框：UISearchBar 優先，其次 placeholder 含搜索/搜嘅 UITextField，再其次頂部第一個輸入框。
static UIView *DY778FindSearchField(UIWindow *window) {
    UIView *field = nil; UIView *topField = nil;
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:window];
    NSInteger budget = 6000;
    while (stack.count && budget-- > 0) {
        UIView *view = stack.lastObject; [stack removeLastObject];
        if (view.hidden || view.alpha <= 0.05) continue;
        if ([view isKindOfClass:UISearchBar.class] &&
            DY778ViewVisibleOnScreen(view, window)) return view;
        if ([view isKindOfClass:UITextField.class] &&
            DY778ViewVisibleOnScreen(view, window)) {
            UITextField *textField = (UITextField *)view;
            NSString *hint = textField.placeholder ?: @"";
            CGRect frame = [view convertRect:view.bounds toView:window];
            if ([hint containsString:@"搜索"] || [hint containsString:@"搜"])
                field = view;
            else if (!topField && frame.origin.y < 220)
                topField = view;
        }
        [stack addObjectsFromArray:view.subviews];
    }
    return field ?: topField;
}
static NSString *DY778SearchFieldText(UIView *field) {
    if ([field isKindOfClass:UISearchBar.class]) return [(UISearchBar *)field text] ?: @"";
    if ([field isKindOfClass:UITextField.class]) return [(UITextField *)field text] ?: @"";
    return @"";
}
// 「直播」分頁標籤：文案去空白後等於直播，喺畫面上半部。
static UIView *DY778FindLiveTab(UIWindow *window, UIView *exclude) {
    NSArray<UIView *> *candidates = DY778PatrolFind(window, ^BOOL(NSString *text) {
        return [DY778JoinNormalizedText(text) isEqual:@"直播"];
    });
    for (UIView *candidate in candidates) {
        if (candidate == exclude) continue;
        CGRect frame = [candidate convertRect:candidate.bounds toView:window];
        if (frame.origin.y < window.bounds.size.height * 0.5) return candidate;
    }
    return nil;
}

@implementation DY778RoomPatrol
+ (instancetype)shared {
    static DY778RoomPatrol *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [DY778RoomPatrol new]; });
    return instance;
}
- (instancetype)init {
    if ((self = [super init])) {
        _visited = [NSMutableSet set];
        _statusText = @"未开始";
    }
    return self;
}
- (void)setStatus:(NSString *)text {
    self.statusText = text;
    [self refreshButton];
}
- (void)refreshButton {
    if (!self.button) return;
    BOOL running = self.state != DY778PatrolIdle;
    [self.button setTitle:running ? @"停止巡房" : @"开始巡房" forState:UIControlStateNormal];
    self.button.backgroundColor = running ? UIColor.systemRedColor : UIColor.systemBlueColor;
}
- (void)showButton {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIWindow *window = DY778ActiveWindow();
        if (!window) return;
        if (!self.button) {
            UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
            button.frame = CGRectMake(window.bounds.size.width - 116, window.bounds.size.height - 190, 104, 44);
            button.layer.cornerRadius = 22;
            button.titleLabel.font = [UIFont boldSystemFontOfSize:15];
            [button setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
            [button addTarget:self action:@selector(buttonTapped) forControlEvents:UIControlEventTouchUpInside];
            UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(buttonPanned:)];
            [button addGestureRecognizer:pan];
            self.button = button;
        }
        if (self.button.superview != window) [window addSubview:self.button];
        [window bringSubviewToFront:self.button];
        [self refreshButton];
    });
}
- (void)hideButton {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self stopWithReason:@"按钮已隐藏"];
        [self.button removeFromSuperview];
    });
}
- (void)buttonPanned:(UIPanGestureRecognizer *)pan {
    CGPoint move = [pan translationInView:self.button.superview];
    self.button.center = CGPointMake(self.button.center.x + move.x, self.button.center.y + move.y);
    [pan setTranslation:CGPointZero inView:self.button.superview];
}
- (void)buttonTapped {
    if (self.state != DY778PatrolIdle) { [self stopWithReason:@"用户停止"]; return; }
    [self start];
}
- (NSString *)patrolKeyword {
    NSString *keyword = DY778String(@"luckyFilter.patrolKeyword") ?: @"";
    return [keyword stringByTrimmingCharactersInSet:
        NSCharacterSet.whitespaceAndNewlineCharacterSet];
}
- (void)beginPatrolWithList:(UIScrollView *)list {
    self.listView = list;
    self.listController = DY778TopController();
    self.state = DY778PatrolPick;
    self.stateSince = CACurrentMediaTime();
    [self setStatus:@"巡房中"];
    DY778PatrolLog(@"开始巡房（由第一间开始）");
    DY778Toast(@"开始巡房：逐间进入，点红色按钮停止");
}
- (void)failSearchStep:(NSString *)step {
    // 每步失敗講明卡邊步，停低唔亂撳。
    [self stopWithReason:[NSString stringWithFormat:@"自动搜索卡在%@，已停止", step]];
}
- (void)start {
    UIWindow *window = DY778ActiveWindow();
    if (!window) { DY778Toast(@"找不到当前窗口"); return; }
    [self.visited removeAllObjects];
    self.roomsVisited = 0;
    self.scrollRounds = 0;
    self.searchAttempts = 0;
    self.searchCoordAttempts = 0;
    self.currentCell = nil;
    self.coordTapTried = NO;
    self.liveTabTapped = NO;
    NSString *keyword = [self patrolKeyword];
    UIScrollView *list = DY778LargestList(window);
    // 已喺直播列表頁：搜索框已有巡房搜索詞且有列表，跳過搜索直接巡房。
    UIView *field = DY778FindSearchField(window);
    BOOL alreadyList = list && field &&
        [DY778SearchFieldText(field) containsString:keyword] && keyword.length;
    [self.timer invalidate];
    self.timer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self
        selector:@selector(tick) userInfo:nil repeats:YES];
    if (alreadyList || !keyword.length) {
        if (!list) {
            [self.timer invalidate]; self.timer = nil;
            DY778Toast(@"请先进入直播列表页，或在设置填写巡房搜索词");
            DY778PatrolLog(@"开始失败：无巡房搜索词且当前页找不到直播列表");
            return;
        }
        [self beginPatrolWithList:list];
        return;
    }
    // 自動搜索流程由 tick 狀態機行，每步等最多 5 秒重試。
    self.state = DY778PatrolSearchOpen;
    self.stateSince = CACurrentMediaTime();
    [self setStatus:[NSString stringWithFormat:@"自动搜索「%@」中", keyword]];
    DY778PatrolLog([NSString stringWithFormat:@"自动搜索开始：%@", keyword]);
    DY778Toast([NSString stringWithFormat:@"自动搜索「%@」并进入直播列表", keyword]);
    [self tick];
}
// 自動搜索三步，每 tick（1 秒）試一次，每步 5 秒未成功就停低講明。
- (void)searchTick:(NSTimeInterval)now {
    UIWindow *window = DY778ActiveWindow();
    if (!window) { [self failSearchStep:@"找当前窗口"]; return; }
    NSString *keyword = [self patrolKeyword];
    BOOL timedOut = now - self.stateSince >= 5;
    switch (self.state) {
        case DY778PatrolSearchOpen: {
            // 已有搜索框（可能已喺搜索頁）就直接下一步。
            if (DY778FindSearchField(window)) {
                self.state = DY778PatrolSearchFill;
                self.stateSince = now; self.searchAttempts = 0;
                return;
            }
            // 撳完等 2 秒畀搜索頁出嚟先再撳，避免重複開關。
            if ((self.searchAttempts > 0 || self.searchCoordAttempts > 0) &&
                now - self.lastSearchTapAt < 2) return;
            // 第一次先試 label/右上按鈕元素點擊。
            if (self.searchAttempts == 0) {
                UIView *entry = DY778FindSearchEntry(window, self.button);
                if (entry && DY778TapJoinTarget(entry)) {
                    self.searchAttempts++;
                    self.lastSearchTapAt = now;
                    DY778PatrolLog([NSString stringWithFormat:
                        @"已点搜索入口（%@，第 %ld 次）",
                        NSStringFromClass(entry.class), (long)self.searchAttempts]);
                    return;
                }
                self.searchAttempts++; // 元素路徑失敗，轉座標兜底
            }
            // 座標兜底：首頁放大鏡喺頂欄最右（推薦右邊）。
            // 第一次 (寬-28, 安全區+50)，冇搜索框出現就微調 (寬-36, 安全區+42) 再試。
            if (self.searchCoordAttempts < 2) {
                CGFloat safeTop = window.safeAreaInsets.top;
                CGPoint point = self.searchCoordAttempts == 0
                    ? CGPointMake(window.bounds.size.width - 28, safeTop + 50)
                    : CGPointMake(window.bounds.size.width - 36, safeTop + 42);
                self.searchCoordAttempts++;
                self.lastSearchTapAt = now;
                if (DY778SyntheticTap(window, point,
                        [NSString stringWithFormat:@"放大镜（第 %ld 次）",
                            (long)self.searchCoordAttempts]))
                    return;
            }
            // 元素+兩次座標都試過，等多陣搜索框；9 秒未出現先停。
            if (now - self.stateSince >= 9)
                [self failSearchStep:@"打开放大镜/搜索入口"];
            return;
        }
        case DY778PatrolSearchFill: {
            UIView *field = DY778FindSearchField(window);
            if (!field) {
                if (timedOut) [self failSearchStep:@"找搜索框"];
                return;
            }
            if (self.searchAttempts == 0) {
                self.searchAttempts++;
                @try {
                    if ([field isKindOfClass:UISearchBar.class]) {
                        UISearchBar *bar = (UISearchBar *)field;
                        [bar becomeFirstResponder];
                        bar.text = keyword;
                        if ([bar.delegate respondsToSelector:@selector(searchBar:textDidChange:)])
                            [bar.delegate searchBar:bar textDidChange:keyword];
                        if ([bar.delegate respondsToSelector:@selector(searchBarSearchButtonClicked:)])
                            [bar.delegate searchBarSearchButtonClicked:bar];
                    } else {
                        UITextField *textField = (UITextField *)field;
                        [textField becomeFirstResponder];
                        textField.text = keyword;
                        [textField sendActionsForControlEvents:UIControlEventEditingChanged];
                        if ([textField.delegate respondsToSelector:@selector(textFieldShouldReturn:)])
                            [textField.delegate textFieldShouldReturn:textField];
                    }
                } @catch (__unused NSException *exception) {}
                DY778PatrolLog([NSString stringWithFormat:@"已填入巡房搜索词：%@", keyword]);
                return;
            }
            // 已填詞：搵「搜索」掣補撳一次（return 可能未觸發），
            // 見到直播分頁或列表就轉下一步。
            if (DY778FindLiveTab(window, self.button) || DY778LargestList(window)) {
                self.state = DY778PatrolSearchLiveTab;
                self.stateSince = now; self.searchAttempts = 0;
                return;
            }
            if (self.searchAttempts == 1 && now - self.stateSince >= 2) {
                self.searchAttempts++;
                NSArray<UIView *> *buttons = DY778PatrolFind(window, ^BOOL(NSString *text) {
                    return [DY778JoinNormalizedText(text) isEqual:@"搜索"];
                });
                for (UIView *button in buttons) {
                    if (button == self.button || button == field) continue;
                    if (DY778TapJoinTarget(button)) {
                        DY778PatrolLog(@"已点搜索按钮提交");
                        break;
                    }
                }
                return;
            }
            if (timedOut) [self failSearchStep:@"填词后提交搜索"];
            return;
        }
        case DY778PatrolSearchLiveTab: {
            if (!self.liveTabTapped) {
                UIView *tab = DY778FindLiveTab(window, self.button);
                if (tab) {
                    if (DY778TapJoinTarget(tab)) {
                        self.liveTabTapped = YES;
                        self.stateSince = now;
                        DY778PatrolLog(@"已点直播分页");
                        return;
                    }
                    if (timedOut) [self failSearchStep:@"点击直播分页"];
                    return;
                }
                if (timedOut) [self failSearchStep:@"找直播分页标签"];
                return;
            }
            UIScrollView *list = DY778LargestList(window);
            if (list) {
                // 等列表有卡片先開始，唔好空列表即刻上拉。
                self.listView = list;
                if (self.visibleCells.count) { [self beginPatrolWithList:list]; return; }
            }
            if (timedOut) [self failSearchStep:@"等直播列表加载"];
            return;
        }
        default: return;
    }
}
- (void)stopWithReason:(NSString *)reason {
    if (self.state == DY778PatrolIdle) return;
    self.state = DY778PatrolIdle;
    [self.timer invalidate]; self.timer = nil;
    [self setStatus:[NSString stringWithFormat:@"已停止（%@），共进 %ld 间", reason, (long)self.roomsVisited]];
    DY778PatrolLog(self.statusText);
    DY778Toast(self.statusText);
}
- (NSArray<UIView *> *)visibleCells {
    if ([self.listView isKindOfClass:UICollectionView.class])
        return [(UICollectionView *)self.listView visibleCells];
    if ([self.listView isKindOfClass:UITableView.class])
        return [(UITableView *)self.listView visibleCells];
    return @[];
}

// 座標撳當前卡片上半部中心（避開底部商品小圖區）。
// 卡片唔喺屏內/太貼頂欄就唔撳，回 NO 由調用方換下一張。
- (BOOL)coordTapCurrentCell {
    UIWindow *window = DY778ActiveWindow();
    UIView *cell = self.currentCell;
    if (!window || !cell || !cell.window) return NO;
    CGRect frame = [cell convertRect:cell.bounds toView:window];
    CGPoint point = CGPointMake(CGRectGetMidX(frame),
        frame.origin.y + frame.size.height * 0.35);
    if (point.y < 150 || point.y > window.bounds.size.height - 80) {
        DY778PatrolLog([NSString stringWithFormat:
            @"座標點擊跳過（卡片中心 y=%.0f 唔喺可撳區）", point.y]);
        return NO;
    }
    self.coordTapTried = YES;
    return DY778SyntheticTap(window, point, @"直播卡片");
}

// 扫描并按限额点击一键参与按钮。present 回报面板按钮是否在屏
// （巡房据此不返回）；count/lastTap 由调用方持有（每房/每段独立限额）。
- (BOOL)scanJoinButtonWithCount:(NSInteger *)count lastTap:(NSTimeInterval *)lastTap
                        present:(BOOL *)present {
    if (present) *present = NO;
    UIWindow *window = DY778ActiveWindow();
    if (!window) return NO;
    NSMutableArray<UIView *> *candidates = [NSMutableArray array];
    NSInteger budget = 6000;
    DY778FindJoinCandidates(window, window, candidates, &budget);
    // 排除巡房浮动按钮自身（文案本就不命中，双保险）。
    if (self.button) [candidates removeObject:self.button];
    if (!candidates.count) return NO;
    if (present) *present = YES;
    NSTimeInterval now = CACurrentMediaTime();
    if (*count >= 3 || now - *lastTap < 3) return NO;
    for (UIView *target in candidates) {
        if (DY778TapJoinTarget(target)) {
            (*count)++;
            *lastTap = now;
            DY778LuckyFilterLog([NSString stringWithFormat:
                @"[一键参与] 已点击一键参与按钮（第 %ld/3 次，%@）",
                (long)*count, NSStringFromClass(target.class)]);
            return YES;
        }
    }
    DY778LuckyFilterLog(@"[一键参与] 找到一键参与按钮但点击失败");
    return NO;
}
// 非巡房时：超级福袋助手开启就每秒兜底扫描。按钮消失满 5 秒重置限额，
// 近似「每间房最多 3 次」。
- (void)standaloneJoinTick {
    @try {
        if (self.state != DY778PatrolIdle) return; // 巡房 tick 已处理
        if (!DY778Bool(@"superLucky.enabled")) return;
        UIViewController *top = DY778TopController();
        if (top && [NSStringFromClass(top.class) hasPrefix:@"DY778"]) return;
        BOOL present = NO;
        NSInteger count = self.standaloneJoinTapCount;
        NSTimeInterval lastTap = self.lastStandaloneJoinTapAt;
        [self scanJoinButtonWithCount:&count lastTap:&lastTap present:&present];
        self.standaloneJoinTapCount = count;
        self.lastStandaloneJoinTapAt = lastTap;
        if (present) {
            self.standaloneJoinAbsentTicks = 0;
        } else if (++self.standaloneJoinAbsentTicks >= 5) {
            self.standaloneJoinTapCount = 0;
            self.standaloneJoinAbsentTicks = 0;
        }
    } @catch (__unused NSException *exception) {}
}
- (void)tick {
    @try { [self tickInner]; }
    @catch (NSException *exception) {
        [self stopWithReason:[NSString stringWithFormat:@"异常 %@", exception.name]];
    }
}
- (void)tickInner {
    NSTimeInterval now = CACurrentMediaTime();
    if (self.button.superview) [self.button.superview bringSubviewToFront:self.button];
    switch (self.state) {
        case DY778PatrolIdle: return;
        case DY778PatrolSearchOpen:
        case DY778PatrolSearchFill:
        case DY778PatrolSearchLiveTab:
            [self searchTick:now];
            return;
        case DY778PatrolPick: {
            if (!self.listView.window) { [self stopWithReason:@"列表页已离开"]; return; }
            for (UIView *cell in self.visibleCells) {
                NSString *identity = DY778CellIdentity(cell);
                if ([self.visited containsObject:identity]) continue;
                [self.visited addObject:identity];
                self.roomsVisited++;
                self.luckySeen = NO;
                self.superSeen = NO;
                self.joinTapCount = 0;
                self.lastJoinTapAt = 0;
                self.currentCell = cell;
                self.coordTapTried = NO;
                DY778PatrolLog([NSString stringWithFormat:@"进入第 %ld 间：%@",
                    (long)self.roomsVisited, [identity substringToIndex:MIN(identity.length, 40)]]);
                if (!DY778TapCell(self.listView, cell)) {
                    // delegate/手勢都撳唔到：座標撳卡片上半部中心兜底。
                    if (![self coordTapCurrentCell]) {
                        DY778PatrolLog(@"点击卡片失败，跳过");
                        continue;
                    }
                }
                self.state = DY778PatrolEntering;
                self.stateSince = now;
                return;
            }
            // 可见卡片都进过：上拉加载更多。
            if (self.scrollRounds >= 60) { [self stopWithReason:@"已巡完列表"]; return; }
            self.scrollRounds++;
            CGFloat maxOffset = MAX(0, self.listView.contentSize.height - self.listView.bounds.size.height);
            CGFloat target = MIN(maxOffset, self.listView.contentOffset.y + self.listView.bounds.size.height * 0.8);
            [self.listView setContentOffset:CGPointMake(self.listView.contentOffset.x, target) animated:YES];
            self.state = DY778PatrolScrolling;
            self.stateSince = now;
            DY778PatrolLog(@"上拉加载更多");
            return;
        }
        case DY778PatrolScrolling:
            if (now - self.stateSince >= 2.5) { self.state = DY778PatrolPick; self.stateSince = now; }
            return;
        case DY778PatrolEntering: {
            BOOL joinPresent = NO;
            NSInteger joinCount = self.joinTapCount;
            NSTimeInterval joinLast = self.lastJoinTapAt;
            [self scanJoinButtonWithCount:&joinCount lastTap:&joinLast present:&joinPresent];
            self.joinTapCount = joinCount;
            self.lastJoinTapAt = joinLast;
            if (joinPresent) self.superSeen = YES;
            UIViewController *top = DY778TopController();
            NSString *lucky = DY778LuckyStatusSummary();
            NSString *superLucky = DY778SuperLuckyStatusSummary();
            BOOL inRoom = joinPresent || (top && top != self.listController) ||
                (lucky.length && ![lucky isEqual:@"等待进入直播间"] && ![lucky isEqual:@"未开启"]) ||
                (superLucky.length && ![superLucky isEqual:@"等待超级福袋活动"] && ![superLucky isEqual:@"未开启"]);
            if (inRoom) {
                self.state = DY778PatrolInRoom;
                self.roomSince = now;
                self.stateSince = now;
                return;
            }
            // delegate 點擊無反應：4 秒未入房就座標撳卡片中心再試，
            // 唔好停死；座標都入唔到先換下一張。
            if (!self.coordTapTried && now - self.stateSince >= 4 &&
                self.listView.window) {
                DY778PatrolLog(@"点击卡片无反应，改坐标点击卡片中心");
                if ([self coordTapCurrentCell]) {
                    self.stateSince = now;
                    return;
                }
                self.coordTapTried = YES;
            }
            if (now - self.stateSince >= 8) {
                DY778PatrolLog(@"入房超时，继续下一间");
                self.currentCell = nil;
                self.state = DY778PatrolPick;
                self.stateSince = now;
            }
            return;
        }
        case DY778PatrolInRoom: {
            BOOL joinPresent = NO;
            NSInteger joinCount = self.joinTapCount;
            NSTimeInterval joinLast = self.lastJoinTapAt;
            [self scanJoinButtonWithCount:&joinCount lastTap:&joinLast present:&joinPresent];
            self.joinTapCount = joinCount;
            self.lastJoinTapAt = joinLast;
            if (joinPresent && !self.superSeen) {
                self.superSeen = YES;
                DY778PatrolLog(@"本房有一键参与按钮（超级福袋面板），停留等待参与");
            }
            NSString *lucky = DY778LuckyStatusSummary();
            NSString *superLucky = DY778SuperLuckyStatusSummary();
            BOOL hasLucky = [lucky containsString:@"发现福袋"] || [lucky containsString:@"准备参与"] ||
                [lucky containsString:@"等待参与时机"] || [lucky containsString:@"口令"] ||
                [lucky containsString:@"继续本场"] || [lucky containsString:@"正在核对"];
            BOOL normalDone = [lucky containsString:@"已参与"] || [lucky containsString:@"本场已结束"] ||
                [lucky containsString:@"本场已处理"] || [lucky containsString:@"筛选跳过"] ||
                [lucky containsString:@"本场已跳过"];
            BOOL hasSuper = [superLucky containsString:@"发现超级福袋"];
            BOOL superDone = [superLucky containsString:@"超级福袋已参与"] ||
                [superLucky containsString:@"超级福袋已结束"] ||
                [superLucky containsString:@"超级福袋已跳过"] ||
                // 已点一键参与且按钮消失：任务达成/面板关闭，视为完成。
                (self.joinTapCount > 0 && !joinPresent);
            if (hasLucky && !self.luckySeen) {
                self.luckySeen = YES;
                DY778PatrolLog([NSString stringWithFormat:@"本房有普通福袋（%@），延长停留", lucky]);
                DY778Toast(@"本房有普通福袋，停留等待参与");
            }
            if (hasSuper && !self.superSeen) {
                self.superSeen = YES;
                DY778PatrolLog([NSString stringWithFormat:@"本房有超级福袋（%@），延长停留", superLucky]);
                DY778Toast(@"本房有超级福袋，停留等待参与");
            }
            double stay = DY778Number(@"luckyFilter.staySeconds");
            if (stay < 3) stay = 10;
            NSTimeInterval elapsed = now - self.roomSince;
            BOOL seenAny = self.luckySeen || self.superSeen;
            BOOL allDone = (!self.luckySeen || normalDone) && (!self.superSeen || superDone);
            // 面板开着（一键参与按钮在屏）不返回，等任务达成/已参与；
            // 180 秒上限兜底，避免面板不关时无限停留。
            BOOL joinExhausted = self.joinTapCount >= 3 &&
                (now - self.lastJoinTapAt) >= 15;
            BOOL shouldLeave = (((seenAny && allDone) || (!seenAny && elapsed >= stay)) &&
                !joinPresent) || joinExhausted || elapsed >= MAX(stay, 180);
            if (shouldLeave) {
                DY778PatrolLog([NSString stringWithFormat:@"离开本房（普通：%@；超级：%@）",
                    lucky ?: @"未知", superLucky ?: @"未知"]);
                [self goBack];
            }
            return;
        }
        case DY778PatrolReturning: {
            UIViewController *top = DY778TopController();
            if (top == self.listController || self.listView.window) {
                double interval = DY778Number(@"luckyFilter.switchInterval");
                if (interval < 1) interval = 2;
                if (interval > 30) interval = 30;
                if (now - self.stateSince >= interval) {
                    self.state = DY778PatrolPick;
                    self.stateSince = now;
                }
                return;
            }
            if (now - self.stateSince >= 6) {
                // 再试一次返回，仍失败就停，避免乱点。
                if (![self tryGoBackOnce]) [self stopWithReason:@"返回列表失败"];
                else self.stateSince = now;
            }
            return;
        }
    }
}
- (BOOL)tryGoBackOnce {
    UIViewController *top = DY778TopController();
    UINavigationController *nav = top.navigationController;
    if (nav && nav.viewControllers.count > 1 && top != self.listController) {
        [nav popViewControllerAnimated:YES];
        return YES;
    }
    if (top.presentingViewController && top != self.listController) {
        [top dismissViewControllerAnimated:YES completion:nil];
        return YES;
    }
    UIWindow *window = DY778ActiveWindow();
    UIButton *back = nil;
    if (window && DY778FindBackButton(window, &back, 160)) {
        [back sendActionsForControlEvents:UIControlEventTouchUpInside];
        return YES;
    }
    return NO;
}
- (void)goBack {
    self.state = DY778PatrolReturning;
    self.stateSince = CACurrentMediaTime();
    if (![self tryGoBackOnce]) [self stopWithReason:@"找不到返回方式"];
}
@end

void DY778InstallRoomPatrol(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSNotificationCenter.defaultCenter addObserverForName:DY778PreferencesChangedNotification
            object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            if (DY778Bool(@"luckyFilter.searchEnabled")) [[DY778RoomPatrol shared] showButton];
            else [[DY778RoomPatrol shared] hideButton];
        }];
        if (DY778Bool(@"luckyFilter.searchEnabled")) [[DY778RoomPatrol shared] showButton];
        DY778RoomPatrol *patrol = [DY778RoomPatrol shared];
        patrol.joinTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:patrol
            selector:@selector(standaloneJoinTick) userInfo:nil repeats:YES];
    });
}

NSString *DY778RoomPatrolStatus(void) {
    return [DY778RoomPatrol shared].statusText ?: @"未开始";
}

void DY778RoomPatrolToggleButton(void) {
    BOOL enabled = !DY778Bool(@"luckyFilter.searchEnabled");
    DY778Set(@"luckyFilter.searchEnabled", @(enabled));
    DY778Toast(enabled ? @"巡房按钮已显示：点「开始巡房」自动搜索巡房" : @"巡房按钮已隐藏");
}
