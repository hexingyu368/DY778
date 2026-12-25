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
            UIViewController *top = DY778TopController();
            NSString *lucky = DY778LuckyStatusSummary();
            NSString *superLucky = DY778SuperLuckyStatusSummary();
            BOOL inRoom = (top && top != self.listController) ||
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
                [superLucky containsString:@"超级福袋已跳过"];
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
            BOOL shouldLeave = (seenAny && allDone) || (!seenAny && elapsed >= stay) ||
                (seenAny && elapsed >= MAX(stay, 180));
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
