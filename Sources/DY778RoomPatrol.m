// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778RoomPatrol.h"
#import "DY778Core.h"
#import "DY778LuckyBag.h"
#import "DY778LuckyFilter.h"
#import "DY778SuperLucky.h"

typedef NS_ENUM(NSInteger, DY778PatrolState) {
    DY778PatrolIdle, DY778PatrolPick, DY778PatrolEntering,
    DY778PatrolInRoom, DY778PatrolReturning, DY778PatrolScrolling,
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
- (void)fillKeywordIfNeeded:(UIWindow *)window {
    NSString *keywords = DY778String(@"luckyFilter.searchKeywords");
    NSString *first = [[keywords componentsSeparatedByCharactersInSet:
        [NSCharacterSet characterSetWithCharactersInString:@",，、;；"]] firstObject];
    first = [first stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!first.length) return;
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:window];
    while (stack.count) {
        UIView *view = stack.lastObject; [stack removeLastObject];
        if ([view isKindOfClass:UISearchBar.class]) {
            UISearchBar *bar = (UISearchBar *)view;
            if (!bar.text.length) {
                bar.text = first;
                if ([bar.delegate respondsToSelector:@selector(searchBarSearchButtonClicked:)])
                    [bar.delegate searchBarSearchButtonClicked:bar];
                DY778PatrolLog([NSString stringWithFormat:@"已填入搜索关键词：%@", first]);
            }
            return;
        }
        if ([view isKindOfClass:UITextField.class]) {
            UITextField *field = (UITextField *)view;
            NSString *hint = field.placeholder ?: @"";
            if (!field.text.length && ([hint containsString:@"搜索"] || [hint containsString:@"搜"])) {
                field.text = first;
                [field sendActionsForControlEvents:UIControlEventEditingChanged];
                if ([field.delegate respondsToSelector:@selector(textFieldShouldReturn:)])
                    [field.delegate textFieldShouldReturn:field];
                DY778PatrolLog([NSString stringWithFormat:@"已填入搜索关键词：%@", first]);
                return;
            }
        }
        [stack addObjectsFromArray:view.subviews];
    }
}
- (void)start {
    UIWindow *window = DY778ActiveWindow();
    if (!window) { DY778Toast(@"找不到当前窗口"); return; }
    [self fillKeywordIfNeeded:window];
    UIScrollView *list = DY778LargestList(window);
    if (!list) {
        DY778Toast(@"请先手动搜索关键词并进入直播列表页，再点开始巡房");
        DY778PatrolLog(@"开始失败：当前页找不到直播列表");
        return;
    }
    self.listView = list;
    self.listController = DY778TopController();
    [self.visited removeAllObjects];
    self.roomsVisited = 0;
    self.scrollRounds = 0;
    self.state = DY778PatrolPick;
    self.stateSince = CACurrentMediaTime();
    [self setStatus:@"巡房中"];
    DY778PatrolLog(@"开始巡房");
    DY778Toast(@"开始巡房：逐间进入，点红色按钮停止");
    [self.timer invalidate];
    self.timer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self
        selector:@selector(tick) userInfo:nil repeats:YES];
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
                DY778PatrolLog([NSString stringWithFormat:@"进入第 %ld 间：%@",
                    (long)self.roomsVisited, [identity substringToIndex:MIN(identity.length, 40)]]);
                if (!DY778TapCell(self.listView, cell)) {
                    DY778PatrolLog(@"点击卡片失败，跳过");
                    continue;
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
            if (now - self.stateSince >= 8) {
                DY778PatrolLog(@"入房超时，继续下一间");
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
    DY778Toast(enabled ? @"巡房按钮已显示：去直播列表页点「开始巡房」" : @"巡房按钮已隐藏");
}
