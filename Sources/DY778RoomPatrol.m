// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778RoomPatrol.h"
#import "DY778Core.h"
#import "DY778LuckyBag.h"
#import "DY778LuckyFilter.h"
#import "DY778SuperLucky.h"
#import <dlfcn.h>
#import <mach/mach_time.h>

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
@property(nonatomic, strong) UIButton *dumpButton;
@property(nonatomic) BOOL uiDumpRunning;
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
@property(nonatomic, weak) UIView *currentCardView;
@property(nonatomic) BOOL currentIsLynxCard;
// Lynx 卡逐種方法重試：第幾次（1 accessibility 本身、2 accessibility
// 祖先、3 手勢、4 sendActions、5 Lynx觸摸派發、6 系統觸摸）；identity 用嚟喺卡被
// 回收時重新搵返。
@property(nonatomic) NSInteger cardTapAttempt;
// 入房巡邏模式（1.1-38）：已喺直播間開巡房，唔返列表，
// 冇福袋等 10 秒再查、仲冇就上拉刷下一間，循環。
@property(nonatomic) BOOL inRoomMode;
@property(nonatomic) BOOL roomNoLuckyLogged;
@property(nonatomic) NSInteger roomExitMissTicks;
// 直播預覽（1.1-49）：上拉後停喺預覽畫面（無功能鍵/無退出直播），
// 唔當離開停止；自動點入房，等功能框出現先繼續巡房。
@property(nonatomic) NSTimeInterval previewSince;
@property(nonatomic) NSTimeInterval lastPreviewTapAt;
@property(nonatomic) NSInteger previewTapCount;
// 入房停留 log 去重：原因變咗或隔 15 秒先再 log，講明停留原因同剩餘時間。
@property(nonatomic, copy) NSString *roomFilterLogKey;
@property(nonatomic, copy) NSString *roomStayReason;
@property(nonatomic) NSTimeInterval roomStayLoggedAt;
// 本房首次偵測到已參與時間（1.1-45）：參與後等換房間隔就上拉，唔等開獎。
@property(nonatomic) NSTimeInterval participatedSince;
// 一鍵參與按鈕首次出現時間（1.1-50）：面板打開等幾秒先點，
// 模仿手動；太快點/切房連續參與多間會打唔開。
@property(nonatomic) NSTimeInterval joinButtonSeenAt;
// 手動開福袋面板參與（1.1-51）：巡房入房見左上福袋入口等 4 秒
// 模仿手動點開面板，再等一鍵參與/立即參與出現點參與，之後關面板。
// 接口自動參與巡房期間停用（DY778ManualJoinModeActive），唔搶先
// 觸發「活动太火爆了」。manualDone=本房手動流程完成/放棄，可換房。
@property(nonatomic) NSTimeInterval manualEntrySeenAt;
@property(nonatomic) NSInteger manualEntryTapCount;
@property(nonatomic) NSTimeInterval lastManualEntryTapAt;
@property(nonatomic) BOOL manualPanelLogged;
@property(nonatomic) BOOL manualJoined;
@property(nonatomic) BOOL manualDone;
@property(nonatomic) NSInteger manualCloseTapCount;
@property(nonatomic) NSTimeInterval lastManualCloseTapAt;
// 本房福袋開獎中（1.1-46）：倒計時到 0/開獎彈窗啱啱彈出但未開完，
// 暫停換房等開獎結束（結果彈窗/狀態結束）先上拉，唔好開獎中途跳走。
@property(nonatomic) NSTimeInterval drawingWaitSince;
@property(nonatomic) NSTimeInterval drawingSuppressUntil;
@property(nonatomic, copy) NSString *currentCardIdentity;
// 循環巡房（1.1-41）：記低巡過嘅主播名（pref luckyFilter.patrolRooms），
// 上拉到盡頭（失敗/主播名唔變）就捲返頂/重新搜尋，循環返之前嘅房。
@property(nonatomic, strong) NSMutableArray<NSString *> *cycleRooms;
@property(nonatomic, copy) NSString *currentRoomAnchor;
@property(nonatomic, copy) NSString *anchorBeforeSwipe;
@property(nonatomic) NSInteger cycleCount;
@property(nonatomic) NSInteger sameAnchorTicks;
@property(nonatomic) NSTimeInterval lastCycleAt;
// 開獎彈窗傳送（1.1-42）：掃房期間抖音彈福袋倒計時開獎彈窗，
// 自動撳確認傳送過去，暫停掃房，等開獎結束自動恢復巡邏。
@property(nonatomic) BOOL drawWait;
@property(nonatomic) NSTimeInterval drawWaitSince;
@property(nonatomic) NSInteger drawPopupTapCount;
@property(nonatomic) NSTimeInterval lastDrawPopupTapAt;
@property(nonatomic) BOOL drawSawActive;
@property(nonatomic) NSTimeInterval drawWaitLoggedAt;
// 未抽中結果彈窗（1.1-43）：開獎後彈「未抽中」界面要撳×關閉先恢復掃房。
@property(nonatomic) NSInteger drawResultCloseTapCount;
@property(nonatomic) NSTimeInterval lastDrawResultCloseTapAt;
@property(nonatomic) NSTimeInterval drawResultSeenSince;
@property(nonatomic) NSTimeInterval drawResultSuppressUntil;
+ (instancetype)shared;
@end


// 由福袋狀態文字抽剩餘秒數（「MM:SS 后开奖」「剩余 MM:SS」「N秒后开奖」），
// 抽唔到回 -1。只用嚟 log 同判斷等開獎，唔當官方倒計時。
static NSInteger DY778PatrolRemainingSeconds(NSString *text) {
    if (!text.length) return -1;
    @try {
        NSRegularExpression *clock = [NSRegularExpression
            regularExpressionWithPattern:@"(\\d{1,3}):(\\d{2})" options:0 error:nil];
        NSTextCheckingResult *match = [clock firstMatchInString:text options:0
            range:NSMakeRange(0, text.length)];
        if (match && match.numberOfRanges >= 3) {
            NSInteger minutes = [[text substringWithRange:[match rangeAtIndex:1]] integerValue];
            NSInteger seconds = [[text substringWithRange:[match rangeAtIndex:2]] integerValue];
            if (seconds < 60) return minutes * 60 + seconds;
        }
        NSRegularExpression *plain = [NSRegularExpression
            regularExpressionWithPattern:@"(\\d{1,4})\\s*秒" options:0 error:nil];
        match = [plain firstMatchInString:text options:0
            range:NSMakeRange(0, text.length)];
        if (match && match.numberOfRanges >= 2)
            return [[text substringWithRange:[match rangeAtIndex:1]] integerValue];
    } @catch (__unused NSException *exception) {}
    return -1;
}

static void DY778PatrolLog(NSString *message) {
    DY778LuckyFilterLog([@"[巡房] " stringByAppendingString:message ?: @""]);
}

// 手動點擊監聽診斷（1.1-34）：界面偵查開時 hook LynxTouchHandler 四個方法，
// 只 log 入參唔改行為，用嚟對比真人撳卡同合成觸摸嘅分別。hook 只裝一次，
// log 受開關控制；每節上限 60 條，免沖走巡房日誌（上限 100 條）。
static BOOL DY778LynxListenEnabled;
static NSInteger DY778LynxListenCount;
static void (*DY778OrigTouchesBeganInner)(id, SEL, NSSet *, id);
static void (*DY778OrigTouchesEndedInner)(id, SEL, NSSet *, id);
static void (*DY778OrigSendClickEvent)(id, SEL, id);
static id (*DY778OrigDispatchEvent)(id, SEL, id, id, id);

static NSString *DY778LynxListenDescribe(id object) {
    if (!object) return @"nil";
    @try {
        NSString *text = [object description] ?: @"";
        if (text.length > 200) text = [text substringToIndex:200];
        return [NSString stringWithFormat:@"%@(%@)",
            NSStringFromClass([object class]), text];
    } @catch (__unused NSException *exception) {
        return NSStringFromClass([object class]);
    }
}
static NSString *DY778LynxListenTouch(id object) {
    if (![object isKindOfClass:UITouch.class])
        return DY778LynxListenDescribe(object);
    UITouch *touch = (UITouch *)object;
    @try {
        CGPoint point = [touch locationInView:nil];
        return [NSString stringWithFormat:
            @"UITouch xy=%.0f,%.0f phase=%ld tap=%lu view=%@ window=%@ ts=%.3f",
            point.x, point.y, (long)touch.phase,
            (unsigned long)touch.tapCount,
            NSStringFromClass(touch.view.class),
            NSStringFromClass(touch.window.class), touch.timestamp];
    } @catch (NSException *exception) {
        return [NSString stringWithFormat:@"UITouch(error %@)", exception.name];
    }
}
static NSString *DY778LynxListenTouches(NSSet *touches) {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    @try {
        for (id touch in touches ?: @[])
            [parts addObject:DY778LynxListenTouch(touch)];
    } @catch (__unused NSException *exception) {}
    return parts.count ? [parts componentsJoinedByString:@"; "] : @"(空)";
}
static void DY778LynxListenLog(NSString *message) {
    if (!DY778LynxListenEnabled) return;
    if (++DY778LynxListenCount > 60) {
        if (DY778LynxListenCount == 61)
            DY778PatrolLog(@"[監聽] 已達 60 條上限，停止記錄（關再開界面偵查重置）");
        return;
    }
    DY778PatrolLog([@"[監聽] " stringByAppendingString:message]);
}
static void DY778HookTouchesBeganInner(id self, SEL cmd, NSSet *touches,
                                       id event) {
    @try {
        DY778LynxListenLog([NSString stringWithFormat:
            @"touchesBeganInner touches=%@ event=%@",
            DY778LynxListenTouches(touches),
            DY778LynxListenDescribe(event)]);
    } @catch (__unused NSException *exception) {}
    if (DY778OrigTouchesBeganInner)
        DY778OrigTouchesBeganInner(self, cmd, touches, event);
}
static void DY778HookTouchesEndedInner(id self, SEL cmd, NSSet *touches,
                                       id event) {
    @try {
        DY778LynxListenLog([NSString stringWithFormat:
            @"touchesEndedInner touches=%@ event=%@",
            DY778LynxListenTouches(touches),
            DY778LynxListenDescribe(event)]);
    } @catch (__unused NSException *exception) {}
    if (DY778OrigTouchesEndedInner)
        DY778OrigTouchesEndedInner(self, cmd, touches, event);
}
static void DY778HookSendClickEvent(id self, SEL cmd, id touch) {
    @try {
        DY778LynxListenLog([NSString stringWithFormat:@"sendClickEvent %@",
            DY778LynxListenTouch(touch)]);
    } @catch (__unused NSException *exception) {}
    if (DY778OrigSendClickEvent) DY778OrigSendClickEvent(self, cmd, touch);
}
static id DY778HookDispatchEvent(id self, SEL cmd, id event, id target,
                                 id touch) {
    @try {
        DY778LynxListenLog([NSString stringWithFormat:
            @"dispatchEvent event=%@ target=%@ touch=%@",
            DY778LynxListenDescribe(event),
            DY778LynxListenDescribe(target),
            DY778LynxListenTouch(touch)]);
    } @catch (__unused NSException *exception) {}
    return DY778OrigDispatchEvent
        ? DY778OrigDispatchEvent(self, cmd, event, target, touch) : nil;
}
static void DY778LynxListenSetEnabled(BOOL enabled) {
    DY778LynxListenEnabled = enabled;
    if (!enabled) return;
    DY778LynxListenCount = 0;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        @try {
            Class cls = NSClassFromString(@"LynxTouchHandler");
            if (!cls) {
                DY778PatrolLog(@"[監聽] 搵唔到 LynxTouchHandler，hook 失敗");
                return;
            }
            struct { NSString *name; IMP replacement; IMP *original; } hooks[] = {
                {@"touchesBeganInner:withEvent:",
                 (IMP)DY778HookTouchesBeganInner,
                 (IMP *)&DY778OrigTouchesBeganInner},
                {@"touchesEndedInner:withEvent:",
                 (IMP)DY778HookTouchesEndedInner,
                 (IMP *)&DY778OrigTouchesEndedInner},
                {@"sendClickEvent:", (IMP)DY778HookSendClickEvent,
                 (IMP *)&DY778OrigSendClickEvent},
                {@"dispatchEvent:toTarget:touch:",
                 (IMP)DY778HookDispatchEvent,
                 (IMP *)&DY778OrigDispatchEvent},
            };
            for (NSUInteger i = 0; i < 4; i++) {
                SEL selector = NSSelectorFromString(hooks[i].name);
                Method method = class_getInstanceMethod(cls, selector);
                NSString *encoding = method
                    ? [NSString stringWithUTF8String:
                        method_getTypeEncoding(method) ?: ""] : @"";
                BOOL ok = DY778Hook(cls, selector, hooks[i].replacement,
                                    hooks[i].original);
                DY778PatrolLog([NSString stringWithFormat:
                    @"[監聽] hook %@ %@ encoding=%@", hooks[i].name,
                    ok ? @"成功" : @"失敗", encoding]);
            }
        } @catch (NSException *exception) {
            DY778PatrolLog([NSString stringWithFormat:
                @"[監聽] hook 異常 %@", exception.name]);
        }
    });
    DY778PatrolLog(@"[監聽] 手動點擊監聽已開，去直播列表手動撳一張卡入房");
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
        if (YES) {
            @try {
                for (id target in ([gesture valueForKey:@"targets"] ?: [gesture valueForKey:@"_targets"]) ?: @[]) {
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
            if (!tappable && ancestor.gestureRecognizers.count)
                tappable = YES;
            if (tappable) { target = ancestor; break; }
        }
        if (DY778ViewVisibleOnScreen(target, window) &&
            ![out containsObject:target])
            [out addObject:target];
        return; // 命中子树不再深入，避免重复候选
    }
    for (UIView *sub in view.subviews)
        DY778FindJoinCandidates(sub, window, out, budget);
}

static NSString *DY778LastTapFailReason = nil;

// ---- 統一兜底點擊鏈 ----
// 真機 log：手勢存在（gestureClasses 有值）但「冇可用手勢/targets 空」。
// 可能原因：gesture.enabled=NO 被舊檢查擋住，或 KVC @"targets" 攞唔到
// 私有 _targets、pair 嘅 target/action 係 _target/_action ivar。
// 新鏈逐種方式試，log 講明邊種成功/失敗：
// 1) 所有手勢（唔查 enabled，targets 多種方式攞）
// 2) accessibilityActivate  3) UIControl sendActions
// （合成 touches 派發 1.1-24 真機閃退，1.1-25 已移除）
static id DY778KVCGet(id object, NSArray<NSString *> *keys) {
    for (NSString *key in keys) {
        @try {
            id value = [object valueForKey:key];
            if (value) return value;
        } @catch (__unused NSException *exception) {}
        @try {
            Ivar ivar = class_getInstanceVariable([object class],
                [key UTF8String]);
            // 只讀 object 類型 ivar（編碼 '@'）；SEL/數值 ivar 用
            // object_getIvar 會攞到垃圾指針，係閃退源頭。
            const char *type = ivar ? ivar_getTypeEncoding(ivar) : NULL;
            if (ivar && type && type[0] == '@') {
                id value = object_getIvar(object, ivar);
                if (value) return value;
            }
        } @catch (__unused NSException *exception) {}
    }
    return nil;
}
static SEL DY778SELFromPair(id pair) {
    @try {
        id raw = nil;
        @try { raw = [pair valueForKey:@"action"]; }
        @catch (__unused NSException *exception) {}
        if ([raw isKindOfClass:NSString.class])
            return NSSelectorFromString((NSString *)raw);
        if ([raw isKindOfClass:NSValue.class])
            return (SEL)[(NSValue *)raw pointerValue];
    } @catch (__unused NSException *exception) {}
    for (NSString *key in @[@"_action", @"action"]) {
        @try {
            Ivar ivar = class_getInstanceVariable([pair class],
                [key UTF8String]);
            const char *type = ivar ? ivar_getTypeEncoding(ivar) : NULL;
            if (ivar && type && type[0] == ':') {
                SEL action = NULL;
                memcpy(&action,
                    (char *)(__bridge void *)pair + ivar_getOffset(ivar),
                    sizeof(SEL));
                if (action) return action;
            }
        } @catch (__unused NSException *exception) {}
    }
    return NULL;
}
static NSArray *DY778GestureTargetPairs(UIGestureRecognizer *gesture) {
    id targets = DY778KVCGet(gesture, @[@"targets", @"_targets"]);
    if ([targets isKindOfClass:NSArray.class]) return (NSArray *)targets;
    if ([targets isKindOfClass:NSSet.class])
        return [(NSSet *)targets allObjects];
    return @[];
}
static BOOL DY778FireGesturesOnView(UIView *view, NSString *what) {
    BOOL fired = NO;
    for (UIGestureRecognizer *gesture in view.gestureRecognizers ?: @[]) {
        NSArray *pairs = DY778GestureTargetPairs(gesture);
        DY778PatrolLog([NSString stringWithFormat:
            @"手勢檢查 %@（%@ 手勢 %@ enabled=%d targets=%lu）", what,
            NSStringFromClass(view.class), NSStringFromClass(gesture.class),
            gesture.enabled, (unsigned long)pairs.count]);
        for (id pair in pairs) {
            @try {
                SEL action = DY778SELFromPair(pair);
                id object = DY778KVCGet(pair, @[@"target", @"_target"]);
                if (!action || !object ||
                    ![object respondsToSelector:action]) continue;
                @try {
                    [gesture setValue:@(UIGestureRecognizerStateEnded)
                               forKey:@"state"];
                } @catch (__unused NSException *exception) {}
                ((void (*)(id, SEL, id))objc_msgSend)(object, action, gesture);
                @try {
                    [gesture setValue:@(UIGestureRecognizerStatePossible)
                               forKey:@"state"];
                } @catch (__unused NSException *exception) {}
                fired = YES;
            } @catch (__unused NSException *exception) {}
        }
    }
    if (fired)
        DY778PatrolLog([NSString stringWithFormat:
            @"點擊成功[手勢] %@（%@）", what, NSStringFromClass(view.class)]);
    return fired;
}
static BOOL DY778AccessibilityTap(UIView *view, NSString *what) {
    @try {
        if ([view respondsToSelector:@selector(accessibilityActivate)] &&
            [view accessibilityActivate]) {
            DY778PatrolLog([NSString stringWithFormat:
                @"點擊成功[accessibilityActivate] %@（%@）", what,
                NSStringFromClass(view.class)]);
            return YES;
        }
    } @catch (__unused NSException *exception) {}
    return NO;
}
// method: -1 全部（手勢→accessibility→control）；0 手勢；1 accessibility；
// 2 sendActions；3 accessibility 只試祖先（跳過元素本身，畀卡片重試
// 分開「本身」同「祖先」兩種方法）。指定方法時唔會被前一種「假成功」
// 截住，畀重試逐種試。
static BOOL DY778ClickChainMethod(UIView *view, UIWindow *window,
                                  NSString *what, NSInteger maxLevels,
                                  NSInteger method) {
    if (!view || ![NSThread isMainThread]) return NO;
    NSMutableArray<UIView *> *levels = [NSMutableArray array];
    for (UIView *ancestor = view; ancestor && ancestor != window &&
         (NSInteger)levels.count < maxLevels; ancestor = ancestor.superview)
        [levels addObject:ancestor];
    if (method < 0 || method == 0)
        for (UIView *level in levels)
            if (DY778FireGesturesOnView(level, what)) return YES;
    if (method < 0 || method == 1)
        for (UIView *level in levels)
            if (DY778AccessibilityTap(level, what)) return YES;
    if (method == 3)
        for (UIView *level in [levels subarrayWithRange:
                 NSMakeRange(MIN((NSUInteger)1, levels.count),
                             levels.count - MIN((NSUInteger)1, levels.count))])
            if (DY778AccessibilityTap(level, what)) return YES;
    if (method < 0 || method == 2)
        for (UIView *level in levels) {
            if ([level isKindOfClass:UIControl.class] &&
                [(UIControl *)level isEnabled]) {
                [(UIControl *)level
                    sendActionsForControlEvents:UIControlEventTouchUpInside];
                DY778PatrolLog([NSString stringWithFormat:
                    @"點擊成功[sendActions] %@（%@）", what,
                    NSStringFromClass(level.class)]);
                return YES;
            }
        }
    if (method < 0) {
        DY778LastTapFailReason = @"手勢/accessibility/control 全部失敗";
        DY778PatrolLog([NSString stringWithFormat:
            @"點擊失敗[全部] %@（%@ 向上 %ld 層）", what,
            NSStringFromClass(view.class), (long)maxLevels]);
    }
    return NO;
}
static BOOL DY778ClickChain(UIView *view, UIWindow *window,
                            NSString *what, NSInteger maxLevels) {
    return DY778ClickChainMethod(view, window, what, maxLevels, -1);
}
// 第 5 種入房方法「Lynx觸摸派發」：真機 1.1-27 四種方法都入唔到房，
// LynxView 上嘅 LynxTouchHandler targets=0，靠真觸摸座標做 Lynx 內部
// hit-test。合成 UITouch 設 window 座標後，直接派發 touchesBegan/Ended
// 畀 handler 同 LynxView 本身。每步 @try + log，閃退都知死喺邊步；
// 唔用 object_getIvar 讀非 object（1.1-24 閃退源頭）。
static BOOL DY778LynxTouchDispatch(UIView *card, UIWindow *window) {
    if (!card || !window || ![NSThread isMainThread]) {
        DY778PatrolLog(@"Lynx触摸派发失败：卡片/窗口为空或不在主线程");
        return NO;
    }
    // 向上搵 LynxView 祖先同佢上面嘅 LynxTouchHandler 手勢。
    UIView *lynxView = nil;
    UIGestureRecognizer *handler = nil;
    NSInteger level = 0;
    for (UIView *ancestor = card; ancestor && ancestor != window &&
         level < 12; ancestor = ancestor.superview, level++) {
        NSString *className = NSStringFromClass(ancestor.class);
        if (!lynxView && [className containsString:@"LynxView"] &&
            ![className containsString:@"UILynxView"])
            lynxView = ancestor;
        for (UIGestureRecognizer *gesture in
             ancestor.gestureRecognizers ?: @[]) {
            if ([NSStringFromClass(gesture.class)
                    containsString:@"LynxTouchHandler"]) {
                handler = gesture;
                if (!lynxView) lynxView = ancestor;
                break;
            }
        }
        if (handler && lynxView) break;
    }
    if (!lynxView) lynxView = card.superview ?: card;
    DY778PatrolLog([NSString stringWithFormat:
        @"Lynx触摸派发：LynxView=%@ handler=%@",
        NSStringFromClass(lynxView.class),
        handler ? NSStringFromClass(handler.class) : @"未找到"]);
    // 觸摸座標（window 座標）：卡片元素中心。頭像元素中心撳落去可能
    // 跳主播主頁，所以頭像卡改用封面區位置（頭像下方、畫面中央），
    // 並夾喺畫面內；非頭像元素用返元素中心。
    CGRect frame = [card convertRect:card.bounds toView:window];
    CGPoint point = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
    if ([(card.accessibilityLabel ?: @"") containsString:@"头像"]) {
        point = CGPointMake(window.bounds.size.width / 2,
                            CGRectGetMidY(frame) + 220);
        point.y = MIN(point.y, window.bounds.size.height - 60);
        point.y = MAX(point.y, 140);
    }
    DY778PatrolLog([NSString stringWithFormat:
        @"Lynx触摸派发坐标：%.0f,%.0f（卡片 frame=%.0f,%.0f,%.0f,%.0f）",
        point.x, point.y, frame.origin.x, frame.origin.y,
        frame.size.width, frame.size.height]);
    UITouch *touch = nil;
    @try { touch = [[UITouch alloc] init]; }
    @catch (NSException *exception) {
        DY778PatrolLog([NSString stringWithFormat:
            @"Lynx触摸派发失败：创建 UITouch exception=%@", exception.name]);
        return NO;
    }
    if (!touch) {
        DY778PatrolLog(@"Lynx触摸派发失败：UITouch 为空");
        return NO;
    }
    SEL locationSelector =
        NSSelectorFromString(@"_setLocationInWindow:resetPrevious:");
    if ([touch respondsToSelector:locationSelector]) {
        @try {
            ((void (*)(id, SEL, CGPoint, BOOL))objc_msgSend)(
                touch, locationSelector, point, YES);
            DY778PatrolLog(@"Lynx触摸派发：已设触摸坐标");
        } @catch (NSException *exception) {
            DY778PatrolLog([NSString stringWithFormat:
                @"Lynx触摸派发：设坐标 exception=%@", exception.name]);
        }
    } else {
        DY778PatrolLog(@"Lynx触摸派发：_setLocationInWindow 不存在，坐标可能为零");
    }
    // 1.1-35：手動監聽證實真 touch.view 係 hitTest 座標嗰個 UIView
    // （唔係 LynxView），timestamp 係 systemUptime 秒。照抄：view 用
    // window hitTest 結果（撳中巡房浮動掣就退返 LynxView），
    // timestamp 用 NSProcessInfo.systemUptime。
    UIView *hitView = nil;
    @try { hitView = [window hitTest:point withEvent:nil]; }
    @catch (__unused NSException *exception) {}
    if (!hitView ||
        [(hitView.accessibilityLabel ?: @"") containsString:@"巡房"])
        hitView = lynxView;
    NSTimeInterval beganUptime = NSProcessInfo.processInfo.systemUptime;
    DY778PatrolLog([NSString stringWithFormat:
        @"Lynx触摸派发：hitTest view=%@ frame=%.0f,%.0f,%.0f,%.0f "
        @"beganUptime=%.3f（真 touch view=UIView ts=systemUptime秒）",
        NSStringFromClass(hitView.class), hitView.frame.origin.x,
        hitView.frame.origin.y, hitView.frame.size.width,
        hitView.frame.size.height, beganUptime]);
    // KVC 設 view/window/phase/timestamp/tapCount，逐個 @try，失敗只記 log。
    NSArray<NSArray *> *touchValues = @[
        @[@"view", hitView],
        @[@"window", window],
        @[@"phase", @(UITouchPhaseBegan)],
        @[@"timestamp", @(beganUptime)],
        @[@"tapCount", @(1)],
    ];
    for (NSArray *pair in touchValues) {
        @try { [touch setValue:pair[1] forKey:pair[0]]; }
        @catch (NSException *exception) {
            DY778PatrolLog([NSString stringWithFormat:
                @"Lynx触摸派发：KVC %@ exception=%@", pair[0],
                exception.name]);
        }
    }
    // 1.1-33：KVC 設完驗證 view/window 真係入咗未（readonly 屬性
    // KVC 可能靜默失敗）。空就試私有 setter _setView:/_setWindow:/
    // setView:/setWindow:，再 log locationInView 驗證座標。
    if (!touch.view || !touch.window) {
        NSArray<NSArray *> *setters = @[
            @[@"_setView:", hitView], @[@"setView:", hitView],
            @[@"_setWindow:", window], @[@"setWindow:", window],
        ];
        for (NSArray *pair in setters) {
            SEL sel = NSSelectorFromString(pair[0]);
            if (![touch respondsToSelector:sel]) continue;
            @try {
                ((void (*)(id, SEL, id))objc_msgSend)(touch, sel, pair[1]);
                DY778PatrolLog([NSString stringWithFormat:
                    @"Lynx触摸派发：私有 setter %@ 已叫", pair[0]]);
            } @catch (NSException *exception) {
                DY778PatrolLog([NSString stringWithFormat:
                    @"Lynx触摸派发：私有 setter %@ exception=%@",
                    pair[0], exception.name]);
            }
        }
    }
    CGPoint inLynx = [touch locationInView:lynxView];
    CGPoint inWindow = [touch locationInView:window];
    CGPoint inNil = [touch locationInView:nil];
    DY778PatrolLog([NSString stringWithFormat:
        @"Lynx触摸派发：touch.view=%@ touch.window=%@ "
        @"locationInLynx=%.0f,%.0f locationInWindow=%.0f,%.0f "
        @"locationInNil=%.0f,%.0f phase=%ld tapCount=%lu ts=%.3f",
        touch.view ? NSStringFromClass(touch.view.class) : @"nil",
        touch.window ? NSStringFromClass(touch.window.class) : @"nil",
        inLynx.x, inLynx.y, inWindow.x, inWindow.y, inNil.x, inNil.y,
        (long)touch.phase, (unsigned long)touch.tapCount,
        touch.timestamp]);
    id event = nil;
    @try {
        event = [[UIApplication sharedApplication] valueForKey:@"_touchesEvent"];
    } @catch (NSException *exception) {
        DY778PatrolLog([NSString stringWithFormat:
            @"Lynx触摸派发：取 _touchesEvent exception=%@", exception.name]);
    }
    DY778PatrolLog([NSString stringWithFormat:
        @"Lynx触摸派发：event=%@",
        event ? NSStringFromClass([event class]) : @"nil"]);
    // 1.1-36：監聽證實合成 event 嘅 touches 集係空 {}，真 event
    // 包含個 touch，Lynx click 處理可能查 event 入面有冇 touch
    // 先入房。逐個試私有方法將合成 touch 加入 event，log 數量驗證。
    if (event) {
        SEL addTouchApp = NSSelectorFromString(@"_addTouch:forEvent:");
        if ([[UIApplication sharedApplication]
                respondsToSelector:addTouchApp]) {
            @try {
                ((void (*)(id, SEL, id, id))objc_msgSend)(
                    [UIApplication sharedApplication], addTouchApp,
                    touch, event);
                DY778PatrolLog(@"Lynx触摸派发：UIApplication _addTouch:forEvent: 已叫");
            } @catch (NSException *exception) {
                DY778PatrolLog([NSString stringWithFormat:
                    @"Lynx触摸派发：_addTouch:forEvent: exception=%@",
                    exception.name]);
            }
        }
        SEL addTouchEvent = NSSelectorFromString(@"_addTouch:");
        if ([event respondsToSelector:addTouchEvent]) {
            @try {
                ((void (*)(id, SEL, id))objc_msgSend)(
                    event, addTouchEvent, touch);
                DY778PatrolLog(@"Lynx触摸派发：event _addTouch: 已叫");
            } @catch (NSException *exception) {
                DY778PatrolLog([NSString stringWithFormat:
                    @"Lynx触摸派发：event _addTouch: exception=%@",
                    exception.name]);
            }
        }
        @try {
            id touches = [event valueForKey:@"_touches"];
            if ([touches isKindOfClass:NSMutableSet.class]) {
                [(NSMutableSet *)touches addObject:touch];
                DY778PatrolLog(@"Lynx触摸派发：event _touches 已加入 touch");
            } else if ([touches isKindOfClass:NSSet.class]) {
                NSMutableSet *merged =
                    [NSMutableSet setWithSet:(NSSet *)touches];
                [merged addObject:touch];
                [event setValue:merged forKey:@"_touches"];
                DY778PatrolLog(@"Lynx触摸派发：event _touches 已換入 touch");
            } else {
                DY778PatrolLog([NSString stringWithFormat:
                    @"Lynx触摸派发：event _touches 類型=%@",
                    touches ? NSStringFromClass([touches class])
                            : @"nil"]);
            }
        } @catch (NSException *exception) {
            DY778PatrolLog([NSString stringWithFormat:
                @"Lynx触摸派发：event _touches exception=%@",
                exception.name]);
        }
        // 1.1-37：_touches=nil，dump event ivar 搵真正欄位；
        // 試 _touchesByWindow（key=window，value=NSMutableSet）。
        static dispatch_once_t ivarOnce;
        dispatch_once(&ivarOnce, ^{
            @try {
                for (Class cur = [event class]; cur;
                     cur = class_getSuperclass(cur)) {
                    unsigned int count = 0;
                    Ivar *ivars = class_copyIvarList(cur, &count);
                    NSMutableArray<NSString *> *names =
                        [NSMutableArray array];
                    for (unsigned int i = 0; i < count; i++) {
                        [names addObject:[NSString stringWithFormat:
                            @"%s:%s", ivar_getName(ivars[i]),
                            ivar_getTypeEncoding(ivars[i]) ?: "?"]];
                    }
                    if (ivars) free(ivars);
                    DY778PatrolLog([NSString stringWithFormat:
                        @"Lynx触摸派发：event ivar %@ [%@]",
                        NSStringFromClass(cur),
                        [names componentsJoinedByString:@","]]);
                    if (cur == NSObject.class) break;
                }
            } @catch (NSException *exception) {
                DY778PatrolLog([NSString stringWithFormat:
                    @"Lynx触摸派发：event ivar dump exception=%@",
                    exception.name]);
            }
        });
        @try {
            id byWindow = [event valueForKey:@"_touchesByWindow"];
            DY778PatrolLog([NSString stringWithFormat:
                @"Lynx触摸派发：event _touchesByWindow 類型=%@",
                byWindow ? NSStringFromClass([byWindow class]) : @"nil"]);
            UIWindow *win = touch.window;
            if (win) {
                NSMutableDictionary *dict = nil;
                if ([byWindow isKindOfClass:NSMutableDictionary.class]) {
                    dict = (NSMutableDictionary *)byWindow;
                } else if ([byWindow isKindOfClass:NSDictionary.class]) {
                    dict = [NSMutableDictionary
                        dictionaryWithDictionary:(NSDictionary *)byWindow];
                } else {
                    dict = [NSMutableDictionary dictionary];
                }
                // UIWindow 唔符合 NSCopying，唔可以直接做 dict key
                // （1.1-37 編譯失敗）；真 event 用 NSValue 包住 window。
                NSValue *winKey =
                    [NSValue valueWithNonretainedObject:win];
                id existing = dict[winKey];
                NSMutableSet *set = nil;
                if ([existing isKindOfClass:NSMutableSet.class]) {
                    set = (NSMutableSet *)existing;
                } else if ([existing isKindOfClass:NSSet.class]) {
                    set = [NSMutableSet setWithSet:(NSSet *)existing];
                } else {
                    set = [NSMutableSet set];
                }
                [set addObject:touch];
                dict[winKey] = set;
                if (dict != byWindow) {
                    [event setValue:dict forKey:@"_touchesByWindow"];
                }
                DY778PatrolLog(@"Lynx触摸派发：event _touchesByWindow 已加入 touch");
            }
        } @catch (NSException *exception) {
            DY778PatrolLog([NSString stringWithFormat:
                @"Lynx触摸派发：event _touchesByWindow exception=%@",
                exception.name]);
        }
        NSUInteger allCount = 0;
        @try { allCount = [(UIEvent *)event allTouches].count; }
        @catch (__unused NSException *exception) {}
        DY778PatrolLog([NSString stringWithFormat:
            @"Lynx触摸派发：event allTouches 數量=%lu（真 event 應>=1）",
            (unsigned long)allCount]);
    }
    NSSet<UITouch *> *touchSet = [NSSet setWithObject:touch];
    __block BOOL dispatched = NO;
    if (handler) {
        // 1.1-32：方法 dump 證實 LynxTouchHandler 有
        // touchesBeganInner/touchesEndedInner 同 sendClickEvent:。
        // 原 touchesBegan/Ended 派發成功但入唔到房，改優先叫 Inner
        // 版（繞過手勢識別器外層檢查），之後再 sendClickEvent:
        // 直接觸發 Lynx click。全部 respondsToSelector + @try + log。
        SEL beganInner = NSSelectorFromString(@"touchesBeganInner:withEvent:");
        SEL endedInner = NSSelectorFromString(@"touchesEndedInner:withEvent:");
        SEL sendClick = NSSelectorFromString(@"sendClickEvent:");
        BOOL hasBeganInner = [handler respondsToSelector:beganInner];
        BOOL hasEndedInner = [handler respondsToSelector:endedInner];
        BOOL hasSendClick = [handler respondsToSelector:sendClick];
        DY778PatrolLog([NSString stringWithFormat:
            @"Lynx触摸派发：handler 方法 beganInner=%d endedInner=%d sendClick=%d",
            hasBeganInner, hasEndedInner, hasSendClick]);
        DY778PatrolLog([NSString stringWithFormat:
            @"Lynx触摸派发：派发 handler %@",
            hasBeganInner ? @"touchesBeganInner" : @"touchesBegan"]);
        @try {
            if (hasBeganInner)
                ((void (*)(id, SEL, NSSet *, id))objc_msgSend)(
                    handler, beganInner, touchSet, event);
            else
                [(id)handler touchesBegan:touchSet withEvent:event];
            dispatched = YES;
            DY778PatrolLog([NSString stringWithFormat:
                @"Lynx触摸派发：handler %@ 成功",
                hasBeganInner ? @"touchesBeganInner" : @"touchesBegan"]);
        } @catch (NSException *exception) {
            DY778PatrolLog([NSString stringWithFormat:
                @"Lynx触摸派发：handler %@ exception=%@",
                hasBeganInner ? @"touchesBeganInner" : @"touchesBegan",
                exception.name]);
        }
        // 1.1-35：真 touch began/ended 相隔約0.054秒，同步即刻
        // ended 可能被 Lynx 當無效點擊。延遲 0.06 秒先派發
        // ended+sendClick，照抄手動時序。
        DY778PatrolLog(@"Lynx触摸派发：began 已派发，0.06秒后派发 ended+sendClick");
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                     (int64_t)(0.06 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            // 真 touch ended ts = began + 約0.054秒，更新 timestamp。
            @try {
                [touch setValue:@(NSProcessInfo.processInfo.systemUptime)
                         forKey:@"timestamp"];
                [touch setValue:@(UITouchPhaseEnded) forKey:@"phase"];
            }
            @catch (__unused NSException *exception) {}
            DY778PatrolLog([NSString stringWithFormat:
                @"Lynx触摸派发：派发 handler %@",
                hasEndedInner ? @"touchesEndedInner" : @"touchesEnded"]);
            @try {
                if (hasEndedInner)
                    ((void (*)(id, SEL, NSSet *, id))objc_msgSend)(
                        handler, endedInner, touchSet, event);
                else
                    [(id)handler touchesEnded:touchSet withEvent:event];
                dispatched = YES;
                DY778PatrolLog([NSString stringWithFormat:
                    @"Lynx触摸派发：handler %@ 成功",
                    hasEndedInner ? @"touchesEndedInner" : @"touchesEnded"]);
            } @catch (NSException *exception) {
                DY778PatrolLog([NSString stringWithFormat:
                    @"Lynx触摸派发：handler %@ exception=%@",
                    hasEndedInner ? @"touchesEndedInner" : @"touchesEnded",
                    exception.name]);
            }
            // 1.1-36：監聽證實 touchesEndedInner 本身已觸發
            // sendClickEvent 一次，我哋再叫一次變兩次，同手動
            // 唔同。移除額外嗰次，靠 endedInner 觸發。
            DY778PatrolLog([NSString stringWithFormat:
                @"Lynx触摸派发：唔額外叫 sendClickEvent（hasSendClick=%d，"
                @"靠 endedInner 觸發）", hasSendClick]);
        });
    } else {
        DY778PatrolLog(@"Lynx触摸派发：未找到 LynxTouchHandler，只派发 LynxView");
    }
    // LynxView 本身派發延遲到 handler 時序完成之後（0.12秒），
    // 免得打亂 began/ended 間隔。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                 (int64_t)(0.12 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        // 同時派發畀 LynxView 本身（phase 重設返 Began 先）。
        @try { [touch setValue:@(UITouchPhaseBegan) forKey:@"phase"]; }
        @catch (__unused NSException *exception) {}
        DY778PatrolLog([NSString stringWithFormat:
            @"Lynx触摸派发：派发 %@ touchesBegan",
            NSStringFromClass(lynxView.class)]);
        @try {
            [(id)lynxView touchesBegan:touchSet withEvent:event];
            dispatched = YES;
            DY778PatrolLog(@"Lynx触摸派发：LynxView touchesBegan 成功");
        } @catch (NSException *exception) {
            DY778PatrolLog([NSString stringWithFormat:
                @"Lynx触摸派发：LynxView touchesBegan exception=%@",
                exception.name]);
        }
        @try { [touch setValue:@(UITouchPhaseEnded) forKey:@"phase"]; }
        @catch (__unused NSException *exception) {}
        DY778PatrolLog([NSString stringWithFormat:
            @"Lynx触摸派发：派发 %@ touchesEnded",
            NSStringFromClass(lynxView.class)]);
        @try {
            [(id)lynxView touchesEnded:touchSet withEvent:event];
            dispatched = YES;
            DY778PatrolLog(@"Lynx触摸派发：LynxView touchesEnded 成功");
        } @catch (NSException *exception) {
            DY778PatrolLog([NSString stringWithFormat:
                @"Lynx触摸派发：LynxView touchesEnded exception=%@",
                exception.name]);
        }
    });
    return dispatched;
}

// 第 6 種入房方法「系統觸摸」：真機 1.1-28 合成 UITouch 派發全部
// 成功但入唔到房；1.1-29 單獨 enqueue finger 事件 began/ended
// 已发送但畫面冇反應。1.1-30 改完整 PTFakeTouch/KIF 寫法：
// IOHIDEventCreateDigitizerEvent 建 hand 父事件（transducer=3），
// finger 事件 IOHIDEventAppendEvent 入父事件，再 enqueue 父事件。
// 全部 dlsym + respondsToSelector + @try，符號唔存在只記 log 唔閃退。
typedef struct __IOHIDEvent *DY778IOHIDEventRef;
typedef DY778IOHIDEventRef (*DY778CreateFingerFn)(CFAllocatorRef, uint64_t,
    uint32_t, uint32_t, uint32_t, double, double, double, double, double,
    BOOL, BOOL, uint32_t);
typedef DY778IOHIDEventRef (*DY778CreateHandFn)(CFAllocatorRef, uint64_t,
    uint32_t, uint32_t, uint32_t, uint32_t, uint32_t, double, double,
    double, double, double, BOOL, BOOL, uint32_t);
typedef void (*DY778SetIntegerFn)(DY778IOHIDEventRef, uint32_t, NSInteger);
typedef void (*DY778SetSenderFn)(DY778IOHIDEventRef, uint64_t);
typedef void (*DY778AppendEventFn)(DY778IOHIDEventRef, DY778IOHIDEventRef);
static BOOL DY778SystemTouchDispatch(UIView *card, UIWindow *window) {
    if (!card || !window || ![NSThread isMainThread]) {
        DY778PatrolLog(@"系统触摸失败：卡片/窗口为空或不在主线程");
        return NO;
    }
    CGRect frame = [card convertRect:card.bounds toView:window];
    CGPoint point = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
    if ([(card.accessibilityLabel ?: @"") containsString:@"头像"]) {
        point = CGPointMake(window.bounds.size.width / 2,
                            CGRectGetMidY(frame) + 220);
        point.y = MIN(point.y, window.bounds.size.height - 60);
        point.y = MAX(point.y, 140);
    }
    double nx = point.x / MAX(window.bounds.size.width, 1);
    double ny = point.y / MAX(window.bounds.size.height, 1);
    DY778PatrolLog([NSString stringWithFormat:
        @"系统触摸坐标：%.0f,%.0f 归一化 %.3f,%.3f", point.x, point.y, nx, ny]);
    void *handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit",
                          RTLD_LAZY);
    DY778CreateHandFn createHand = handle ? (DY778CreateHandFn)dlsym(
        handle, "IOHIDEventCreateDigitizerEvent") : NULL;
    DY778CreateFingerFn createFinger = handle ? (DY778CreateFingerFn)dlsym(
        handle, "IOHIDEventCreateDigitizerFingerEvent") : NULL;
    DY778AppendEventFn appendEvent = handle ? (DY778AppendEventFn)dlsym(
        handle, "IOHIDEventAppendEvent") : NULL;
    DY778SetIntegerFn setInteger = handle ? (DY778SetIntegerFn)dlsym(
        handle, "IOHIDEventSetIntegerValue") : NULL;
    DY778SetSenderFn setSender = handle ? (DY778SetSenderFn)dlsym(
        handle, "IOHIDEventSetSenderID") : NULL;
    DY778PatrolLog([NSString stringWithFormat:
        @"系统触摸 dlsym：IOKit=%d createHand=%d createFinger=%d append=%d setInteger=%d setSender=%d",
        handle != NULL, createHand != NULL, createFinger != NULL,
        appendEvent != NULL, setInteger != NULL, setSender != NULL]);
    SEL enqueueSelector = NSSelectorFromString(@"_enqueueHIDEvent:");
    UIApplication *app = [UIApplication sharedApplication];
    if (!createHand || !createFinger || !appendEvent ||
        ![app respondsToSelector:enqueueSelector]) {
        DY778PatrolLog(@"系统触摸失败：IOHIDEvent 或 _enqueueHIDEvent 不可用");
        return NO;
    }
    __block BOOL ok = NO;
    for (NSInteger phase = 0; phase < 2; phase++) {
        BOOL down = phase == 0;
        dispatch_block_t send = ^{
            @try {
                // timestamp 必須係 mach_absolute_time（傳 0 會被系統
                // 當過期事件丟棄）；hand/finger 用同一個時間戳。
                uint64_t timestamp = mach_absolute_time();
                // hand 父事件：transducerType=3（Hand）、index=99、
                // identity=1、eventMask=3（Range|Touch）、buttonMask=0。
                DY778IOHIDEventRef handEvent = createHand(
                    kCFAllocatorDefault, timestamp, 3, 99, 1,
                    3, 0, nx, ny, 0, 0, 0, down, down, 0);
                if (!handEvent) {
                    DY778PatrolLog(@"系统触摸：创建 hand 父事件失败");
                    return;
                }
                DY778IOHIDEventRef fingerEvent = createFinger(
                    kCFAllocatorDefault, timestamp, 0, 2, 3,
                    nx, ny, 0, 0, 0, down, down, 0);
                if (!fingerEvent) {
                    DY778PatrolLog(@"系统触摸：创建 finger 事件失败");
                    CFRelease((CFTypeRef)handEvent);
                    return;
                }
                if (setInteger) setInteger(fingerEvent, 0xB0019, 1);
                if (setSender) {
                    setSender(handEvent, 0x8000000817319372ULL);
                    setSender(fingerEvent, 0x8000000817319372ULL);
                }
                appendEvent(handEvent, fingerEvent);
                CFRelease((CFTypeRef)fingerEvent);
                ((void (*)(id, SEL, DY778IOHIDEventRef))objc_msgSend)(
                    app, enqueueSelector, handEvent);
                CFRelease((CFTypeRef)handEvent);
                ok = YES;
                DY778PatrolLog([NSString stringWithFormat:
                    down ? @"系统触摸：began 父事件已发送 timestamp=%llu"
                         : @"系统触摸：ended 父事件已发送 timestamp=%llu",
                    (unsigned long long)timestamp]);
            } @catch (NSException *exception) {
                DY778PatrolLog([NSString stringWithFormat:
                    @"系统触摸 exception=%@", exception.name]);
            }
        };
        if (down) send();
        else dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
            (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), send);
    }
    return ok;
}
static BOOL DY778TapJoinTarget(UIView *target) {
    DY778LastTapFailReason = nil;
    UIWindow *window = target.window;
    BOOL ok = DY778ClickChain(target, window, @"一键参与/点击", 6);
    if (!ok && !DY778LastTapFailReason)
        DY778LastTapFailReason = @"點擊鏈失敗";
    return ok;
}
static BOOL DY778FireTapGesturesUpwards(UIView *view, UIWindow *window,
                                        NSString *what, NSInteger maxLevels) {
    return DY778ClickChain(view, window, what, maxLevels);
}


// ---- 界面偵查（診斷）：dump 頂部區/卡片區可點擊元素真身 ----
// 放大鏡/直播卡撳唔郁時用：用戶喺首頁同直播列表各撳一次浮動
// 「界面偵查」掣，結果寫入 searchCapture.log（查看抓包記錄可複製）。
// 主線程只快速收集輕量描述（逐 view @try、節點預算），
// 格式化同寫 log 喺背景隊列做，防卡頓/閃退。
static NSString *DY778UIDumpShort(NSString *text) {
    if (![text isKindOfClass:NSString.class] || !text.length) return @"";
    NSString *flat = [[text componentsSeparatedByCharactersInSet:
        NSCharacterSet.newlineCharacterSet] componentsJoinedByString:@" "];
    if (flat.length > 40) flat = [[flat substringToIndex:40] stringByAppendingString:@"…"];
    return flat;
}
static NSInteger DY778UIDumpTargetCount(UIView *view) {
    NSInteger count = 0;
    @try {
        if ([view isKindOfClass:UIControl.class])
            count += (NSInteger)[(UIControl *)view allTargets].count;
        for (UIGestureRecognizer *gesture in view.gestureRecognizers ?: @[]) {
            @try {
                id targets = [gesture valueForKey:@"targets"];
                if ([targets isKindOfClass:NSArray.class])
                    count += (NSInteger)[(NSArray *)targets count];
            } @catch (__unused NSException *exception) {}
        }
    } @catch (__unused NSException *exception) {}
    return count;
}
static BOOL DY778UIDumpIsTappable(UIView *view) {
    if ([view isKindOfClass:UIControl.class]) return YES;
    if ([view isKindOfClass:UICollectionViewCell.class] ||
        [view isKindOfClass:UITableViewCell.class]) return YES;
    if ((view.accessibilityTraits & UIAccessibilityTraitButton) != 0) return YES;
    if (view.gestureRecognizers.count) return YES;
    return NO;
}
// Lynx 卡片診斷：accessibilityValue/hint/identifier + KVC 可讀嘅
// props/data/model 入面同 room/live/id 有關嘅 scalar，睇有冇
// room_id 之類可以直接跳房嘅資料。全部 @try、截斷，唔閃退唔刷屏。
static NSString *DY778UIDumpScalar(id value) {
    @try {
        if ([value isKindOfClass:NSString.class] ||
            [value isKindOfClass:NSNumber.class])
            return DY778UIDumpShort([value description]);
    } @catch (__unused NSException *exception) {}
    return nil;
}
static void DY778UIDumpScanDict(NSDictionary *dict, NSString *prefix,
                                NSMutableArray<NSString *> *found,
                                NSInteger depth) {
    if (![dict isKindOfClass:NSDictionary.class] || depth > 2 ||
        found.count >= 12) return;
    @try {
        for (id key in dict) {
            if (found.count >= 12) break;
            if (![key isKindOfClass:NSString.class]) continue;
            NSString *name = (NSString *)key;
            NSString *lower = name.lowercaseString;
            id value = dict[name];
            BOOL wanted = [lower containsString:@"room"] ||
                [lower containsString:@"live"] ||
                [lower containsString:@"anchor"] ||
                [lower hasSuffix:@"id"] || [lower containsString:@"_id"] ||
                [lower containsString:@"url"] ||
                [lower containsString:@"schema"];
            NSString *scalar = DY778UIDumpScalar(value);
            if (wanted && scalar.length)
                [found addObject:[NSString stringWithFormat:@"%@%@=%@",
                    prefix, name, scalar]];
            else if ([value isKindOfClass:NSDictionary.class])
                DY778UIDumpScanDict((NSDictionary *)value,
                    [NSString stringWithFormat:@"%@%@.", prefix, name],
                    found, depth + 1);
        }
    } @catch (__unused NSException *exception) {}
}
static NSString *DY778UIDumpLynxExtra(UIView *view) {
    @try {
        NSString *className = NSStringFromClass(view.class);
        NSString *label = view.accessibilityLabel ?: @"";
        BOOL lynx = [className containsString:@"Lynx"] ||
            [label containsString:@"头像"] ||
            [label containsString:@"直播中"];
        NSString *value = DY778UIDumpShort(view.accessibilityValue);
        NSString *hint = DY778UIDumpShort(view.accessibilityHint);
        NSString *identifier = DY778UIDumpShort(view.accessibilityIdentifier);
        if (!lynx && !value.length && !hint.length && !identifier.length)
            return @"";
        NSMutableArray<NSString *> *found = [NSMutableArray array];
        if (lynx) {
            for (NSString *key in @[@"props", @"properties", @"lynxProps",
                     @"data", @"model", @"roomId", @"room_id", @"liveId",
                     @"anchorId", @"userId", @"element", @"node"]) {
                if (found.count >= 12) break;
                @try {
                    id raw = [view valueForKey:key];
                    if (!raw) continue;
                    NSString *scalar = DY778UIDumpScalar(raw);
                    if (scalar.length) {
                        [found addObject:[NSString stringWithFormat:@"%@=%@",
                            key, scalar]];
                    } else if ([raw isKindOfClass:NSDictionary.class]) {
                        NSString *keys = [[(NSDictionary *)raw allKeys]
                            componentsJoinedByString:@","];
                        if (keys.length > 160)
                            keys = [[keys substringToIndex:160]
                                stringByAppendingString:@"…"];
                        [found addObject:[NSString stringWithFormat:
                            @"%@Keys=%@", key, keys]];
                        DY778UIDumpScanDict((NSDictionary *)raw,
                            [key stringByAppendingString:@"."], found, 0);
                    } else {
                        [found addObject:[NSString stringWithFormat:@"%@:%@",
                            key, NSStringFromClass([raw class])]];
                    }
                } @catch (__unused NSException *exception) {}
            }
        }
        return [NSString stringWithFormat:
            @" value=\"%@\" hint=\"%@\" aid=\"%@\" lynxProps=%@",
            value, hint, identifier,
            found.count ? [found componentsJoinedByString:@";"] : @"-"];
    } @catch (__unused NSException *exception) { return @""; }
}
static NSString *DY778UIDumpDescribe(UIView *view, UIWindow *window, NSString *tag) {
    @try {
        CGRect frame = [view convertRect:view.bounds toView:window];
        NSString *text = @"";
        if ([view isKindOfClass:UIButton.class])
            text = [(UIButton *)view titleForState:UIControlStateNormal] ?: @"";
        else if ([view isKindOfClass:UILabel.class])
            text = [(UILabel *)view text] ?: @"";
        NSMutableArray<NSString *> *gclasses = [NSMutableArray array];
        for (UIGestureRecognizer *gesture in view.gestureRecognizers ?: @[])
            [gclasses addObject:NSStringFromClass(gesture.class)];
        return [NSString stringWithFormat:
            @"[ui-%@] %@ label=\"%@\" text=\"%@\" frame=%.0f,%.0f,%.0f,%.0f gestures=%lu gestureClasses=%@ targets=%ld traits=%llu%@",
            tag, NSStringFromClass(view.class),
            DY778UIDumpShort(view.accessibilityLabel), DY778UIDumpShort(text),
            frame.origin.x, frame.origin.y, frame.size.width, frame.size.height,
            (unsigned long)(view.gestureRecognizers.count),
            gclasses.count ? [gclasses componentsJoinedByString:@","] : @"-",
            (long)DY778UIDumpTargetCount(view),
            (unsigned long long)view.accessibilityTraits,
            DY778UIDumpLynxExtra(view)];
    } @catch (__unused NSException *exception) { return nil; }
}
// 遞歸收集：regionTop=只收 frame 頂部 y<200；否則收全部（卡片子樹）。
static void DY778UIDumpCollect(UIView *view, UIWindow *window, NSString *tag,
                               BOOL regionTop, NSMutableArray<NSString *> *out,
                               NSInteger cap, NSInteger *budget, UIView *excludeA,
                               UIView *excludeB) {
    if (*budget <= 0 || (NSInteger)out.count >= cap) return;
    (*budget)--;
    @try {
        if (view == excludeA || view == excludeB) return;
        if (view.hidden || view.alpha <= 0.05) return;
        if ([NSStringFromClass(view.class) hasPrefix:@"DY778"]) return;
        CGRect frame = [view convertRect:view.bounds toView:window];
        BOOL inRegion = !regionTop ||
            (frame.origin.y < 200 && CGRectGetMaxY(frame) > 0);
        BOOL onScreen = CGRectIntersectsRect(frame, window.bounds) &&
            frame.size.width >= 8 && frame.size.height >= 8;
        // 頂部區：可點擊，或有 label（放大鏡可能係無手勢嘅圖標+父層手勢）。
        BOOL interesting = DY778UIDumpIsTappable(view) ||
            (regionTop && view.accessibilityLabel.length > 0);
        if (inRegion && onScreen && interesting && view != window) {
            NSString *line = DY778UIDumpDescribe(view, window, tag);
            if (line.length && ![out containsObject:line]) [out addObject:line];
        }
    } @catch (__unused NSException *exception) {}
    for (UIView *sub in view.subviews ?: @[])
        DY778UIDumpCollect(sub, window, tag, regionTop, out, cap, budget,
            excludeA, excludeB);
}

// LynxTouchHandler/LynxView 方法列表：卡片手勢 targets=0、
// 合成觸摸唔入房時，睇有冇可直接調用嘅 touch/tap/click 方法。
// 沿繼承鏈收集（到 NSObject 為止），關鍵字方法排先，限 100 個。
static NSArray<NSString *> *DY778UIDumpMethodLines(NSString *className) {
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    @try {
        Class cls = NSClassFromString(className);
        if (!cls) {
            [lines addObject:[NSString stringWithFormat:
                @"[ui-methods] %@ class not found", className]];
            return lines;
        }
        NSMutableArray<NSString *> *keyword = [NSMutableArray array];
        NSMutableArray<NSString *> *other = [NSMutableArray array];
        NSMutableSet<NSString *> *seen = [NSMutableSet set];
        for (Class cur = cls; cur && cur != NSObject.class;
             cur = class_getSuperclass(cur)) {
            unsigned int count = 0;
            Method *methods = class_copyMethodList(cur, &count);
            for (unsigned int i = 0; i < count; i++) {
                NSString *name = NSStringFromSelector(
                    method_getName(methods[i]));
                if (!name.length || [seen containsObject:name]) continue;
                [seen addObject:name];
                NSString *lower = name.lowercaseString;
                BOOL hit = [lower containsString:@"touch"] ||
                    [lower containsString:@"tap"] ||
                    [lower containsString:@"click"] ||
                    [lower containsString:@"event"];
                [(hit ? keyword : other) addObject:name];
            }
            if (methods) free(methods);
        }
        NSMutableArray<NSString *> *all = [NSMutableArray array];
        [all addObjectsFromArray:keyword];
        [all addObjectsFromArray:other];
        NSUInteger total = all.count;
        if (all.count > 100)
            [all removeObjectsInRange:NSMakeRange(100, all.count - 100)];
        [lines addObject:[NSString stringWithFormat:
            @"[ui-methods] %@ total=%lu keyword=%lu shown=%lu",
            className, (unsigned long)total,
            (unsigned long)keyword.count, (unsigned long)all.count]];
        for (NSUInteger i = 0; i < all.count; i += 25) {
            NSUInteger len = MIN((NSUInteger)25, all.count - i);
            [lines addObject:[NSString stringWithFormat:
                @"[ui-methods] %@ %lu-%lu: %@", className,
                (unsigned long)(i + 1), (unsigned long)(i + len),
                [[all subarrayWithRange:NSMakeRange(i, len)]
                    componentsJoinedByString:@","]]];
        }
    } @catch (NSException *exception) {
        [lines addObject:[NSString stringWithFormat:
            @"[ui-methods] %@ error=%@", className, exception.name]];
    }
    return lines;
}
static void DY778UIDumpWrite(NSArray<NSString *> *lines) {
    // 背景寫入 searchCapture.log（上限 200 條，同抓包記錄共用複製頁）。
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSUserDefaults *prefs = DY778Preferences();
        @synchronized (prefs) {
            id stored = [prefs objectForKey:@"searchCapture.log"];
            NSMutableArray *log = [stored isKindOfClass:NSArray.class]
                ? [stored mutableCopy] : [NSMutableArray new];
            for (NSString *line in lines) [log addObject:[line copy]];
            while (log.count > 200) [log removeObjectAtIndex:0];
            [prefs setObject:[log copy] forKey:@"searchCapture.log"];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            DY778SuccessToast(@"界面侦查已写入抓包记录，可复制");
        });
    });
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
            if (!tappable && ancestor.gestureRecognizers.count)
                tappable = YES;
            if (tappable) { target = ancestor; break; }
        }
        if (DY778ViewVisibleOnScreen(target, window) &&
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

// ---- 開獎彈窗偵測（1.1-42）----
// 掃房快速參與後離開，抖音喺福袋就開獎時彈窗叫返去嗰間房。
// 防誤觸：畫面要同時有福袋+開獎/倒計時文案，掣文案要係前往類；
// 「確認/開獎」呢類泛用文案要配即將/馬上/倒計時先撳；付費/參與掣唔撳。
static void DY778CollectVisibleTexts(UIView *view, UIWindow *window,
                                     NSMutableArray<NSString *> *out,
                                     NSInteger *budget) {
    if (*budget <= 0 || out.count >= 200) return;
    (*budget)--;
    if (view.hidden || view.alpha <= 0.05) return;
    for (NSString *text in DY778PatrolTextsOf(view))
        if (text.length) [out addObject:text];
    for (UIView *sub in view.subviews)
        DY778CollectVisibleTexts(sub, window, out, budget);
}
static BOOL DY778DrawPopupButtonText(NSString *text, BOOL strongContext) {
    NSString *normalized = DY778JoinNormalizedText(text);
    if (!normalized.length || DY778PatrolTextIsPaid(normalized)) return NO;
    for (NSString *bad in @[@"参与", @"參加", @"购买", @"下单", @"支付",
                            @"充值", @"钻石", @"取消", @"关闭", @"關閉",
                            @"稍后", @"稍後", @"忽略", @"知道了"])
        if ([normalized containsString:bad]) return NO;
    for (NSString *good in @[@"一键跳转直播间", @"一鍵跳轉直播間",
                             @"一键跳转", @"一鍵跳轉", @"跳转直播间",
                             @"跳轉直播間", @"立即前往", @"前往直播间", @"前往直播間",
                             @"去直播间", @"去直播間", @"返回直播间",
                             @"返回直播間", @"回到直播间", @"回到直播間",
                             @"去看看", @"立即查看", @"马上前往", @"馬上前往"])
        if ([normalized containsString:good]) return YES;
    if (!strongContext) return NO;
    for (NSString *good in @[@"确认", @"確認", @"开奖", @"開獎",
                             @"前往", @"去抽奖", @"去抽獎"])
        if ([normalized containsString:good]) return YES;
    return NO;
}
// 搵開獎彈窗確認掣；contextOut 回彈窗文案摘錄（log 用）。冇就回 nil。
static UIView *DY778FindDrawPopupButton(UIWindow *window, UIView *exclude,
                                        NSString **contextOut) {
    if (contextOut) *contextOut = nil;
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    NSInteger budget = 6000;
    DY778CollectVisibleTexts(window, window, texts, &budget);
    BOOL hasFudai = NO, hasDraw = NO, strongContext = NO;
    NSString *context = nil;
    for (NSString *text in texts) {
        if ([text containsString:@"福袋"]) hasFudai = YES;
        if ([text containsString:@"开奖"] || [text containsString:@"開獎"] ||
            [text containsString:@"即将开奖"] || [text containsString:@"即將開獎"] ||
            [text containsString:@"还剩"] || [text containsString:@"還剩"] ||
            [text containsString:@"倒计时"] || [text containsString:@"倒計時"])
            hasDraw = YES;
        if ([text containsString:@"即将"] || [text containsString:@"即將"] ||
            [text containsString:@"即将开奖"] || [text containsString:@"即將開獎"] ||
            [text containsString:@"还剩"] || [text containsString:@"還剩"] ||
            [text containsString:@"马上"] || [text containsString:@"馬上"] ||
            [text containsString:@"倒计时"] || [text containsString:@"倒計時"])
            strongContext = YES;
        if (!context && [text containsString:@"福袋"] &&
            ([text containsString:@"开奖"] || [text containsString:@"開獎"] ||
             [text containsString:@"即将开奖"] || [text containsString:@"即將開獎"] ||
             [text containsString:@"还剩"] || [text containsString:@"還剩"] ||
             [text containsString:@"倒计时"] || [text containsString:@"倒計時"]))
            context = text;
    }
    if (!hasFudai || !hasDraw) return nil;
    NSArray<UIView *> *candidates = DY778PatrolFind(window,
        ^BOOL(NSString *text) {
            return DY778DrawPopupButtonText(text, strongContext);
        });
    for (UIView *candidate in candidates) {
        if (candidate == exclude) continue;
        if (contextOut) *contextOut = context;
        return candidate;
    }
    return nil;
}

// ---- 未抽中結果彈窗（1.1-43）----
// 開獎傳送抽完未中，抖音彈結果界面（未抽中/很遗憾…）要撳×先走得甩；
// 唔關閉巡房會俾彈窗擋住停喺度。只認未中/結束文案，中獎彈窗唔自動關
// （驚要領獎）。關閉掣認 ×/关闭/知道了/确定/好的，付費字樣唔撳。
static BOOL DY778DrawResultCloseText(NSString *text) {
    NSString *normalized = DY778JoinNormalizedText(text);
    if (!normalized.length || DY778PatrolTextIsPaid(normalized)) return NO;
    for (NSString *exact in @[@"×", @"✕", @"✖", @"╳", @"关闭", @"關閉",
                              @"知道了", @"确定", @"確定", @"好的", @"close"])
        if ([normalized isEqual:exact] ||
            [normalized.lowercaseString isEqual:exact]) return YES;
    for (NSString *good in @[@"关闭弹窗", @"關閉彈窗", @"关闭页面",
                             @"關閉頁面", @"我知道了"])
        if ([normalized containsString:good]) return YES;
    return NO;
}
// 搵未抽中結果彈窗關閉掣；hasResultOut 表示見到結果文案（就算搵唔到掣），
// contextOut 回結果文案摘錄（log 用）。
static UIView *DY778FindDrawResultCloseButton(UIWindow *window, UIView *exclude,
                                              NSString **contextOut,
                                              BOOL *hasResultOut) {
    if (contextOut) *contextOut = nil;
    if (hasResultOut) *hasResultOut = NO;
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    NSInteger budget = 6000;
    DY778CollectVisibleTexts(window, window, texts, &budget);
    NSString *context = nil;
    for (NSString *text in texts) {
        for (NSString *phrase in @[@"未抽中", @"没抽中", @"沒抽中",
                                   @"未中奖", @"未中獎", @"很遗憾",
                                   @"很遺憾", @"谢谢参与", @"謝謝參與",
                                   @"开奖结果", @"開獎結果",
                                   @"本场已开奖", @"本場已開獎",
                                   @"福袋已结束", @"福袋已結束"]) {
            if ([text containsString:phrase]) { context = text; break; }
        }
        if (context) break;
    }
    if (!context) return nil;
    if (hasResultOut) *hasResultOut = YES;
    if (contextOut) *contextOut = context;
    NSArray<UIView *> *candidates = DY778PatrolFind(window,
        ^BOOL(NSString *text) { return DY778DrawResultCloseText(text); });
    for (UIView *candidate in candidates) {
        if (candidate == exclude) continue;
        return candidate;
    }
    return nil;
}
// ---- 本房開獎中偵測（1.1-46）----
// 真機：福袋倒計時 0 秒剛彈「開獎中」未開完，巡房就上拉跳去下一間。
// 認畫面/狀態文案（開獎中/即將開獎/倒計時 0）同剩餘秒數 0；
// 回文案摘錄做 log，冇就回 nil。結果彈窗同狀態結束由呼叫方放行。
static BOOL DY778DrawingText(NSString *text) {
    if (!text.length) return NO;
    NSString *compact = [text stringByReplacingOccurrencesOfString:@" "
                                                        withString:@""];
    for (NSString *phrase in @[@"开奖中", @"開獎中", @"正在开奖",
                               @"正在開獎", @"即将开奖", @"即將開獎",
                               @"马上开奖", @"馬上開獎", @"倒计时0秒",
                               @"倒計時0秒", @"倒计时00:00",
                               @"倒計時00:00", @"还剩0秒", @"還剩0秒",
                               @"剩余0秒", @"剩餘0秒", @"0秒开奖",
                               @"0秒開獎"])
        if ([compact containsString:phrase]) return YES;
    return NO;
}
static NSString *DY778DrawingContext(UIWindow *window, NSString *lucky,
                                     NSString *superLucky,
                                     double normalRemaining,
                                     double superRemaining) {
    if (DY778DrawingText(lucky)) return lucky;
    if (DY778DrawingText(superLucky)) return superLucky;
    if ((normalRemaining >= 0 && normalRemaining <= 0.5) ||
        (superRemaining >= 0 && superRemaining <= 0.5))
        return @"福袋倒計時 0 秒";
    if (!window) return nil;
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    NSInteger budget = 6000;
    DY778CollectVisibleTexts(window, window, texts, &budget);
    for (NSString *text in texts)
        if (DY778DrawingText(text))
            return text.length > 60 ? [text substringToIndex:60] : text;
    return nil;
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

// ---- 真機偵查後嘅精準元素查找（1.1-21）----
// 遍歷收集符合條件嘅可見元素（唔做祖先摺疊，保留元素真身）。
static void DY778CollectMatching(UIView *view, UIWindow *window,
                                 BOOL (^match)(UIView *view, CGRect frame),
                                 NSMutableArray<UIView *> *out,
                                 NSInteger *budget, UIView *exclude) {
    if (*budget <= 0 || out.count >= 40) return;
    (*budget)--;
    @try {
        if (view == exclude || view.hidden || view.alpha <= 0.05) return;
        if ([NSStringFromClass(view.class) hasPrefix:@"DY778"]) return;
        if (view != window && DY778ViewVisibleOnScreen(view, window)) {
            CGRect frame = [view convertRect:view.bounds toView:window];
            if (match(view, frame) && ![out containsObject:view])
                [out addObject:view];
        }
    } @catch (__unused NSException *exception) {}
    for (UIView *sub in view.subviews ?: @[])
        DY778CollectMatching(sub, window, match, out, budget, exclude);
}
static BOOL DY778ViewHasTapGesture(UIView *view) {
    if (view.gestureRecognizers.count) return YES;
    return NO;
}
// 放大鏡：label=搜索、frame x>300 y<120；優先 AWEHPDiscoverFeedEntranceView
// 或有 tap 手勢嗰個（真機：396,68,32,32 gestures=1）。
static UIView *DY778FindSearchMagnifier(UIWindow *window, UIView *exclude) {
    NSMutableArray<UIView *> *out = [NSMutableArray array];
    NSInteger budget = 8000;
    DY778CollectMatching(window, window, ^BOOL(UIView *view, CGRect frame) {
        return frame.origin.x > 300 && frame.origin.y < 120 &&
            [DY778JoinNormalizedText(view.accessibilityLabel) isEqual:@"搜索"];
    }, out, &budget, exclude);
    UIView *best = nil; CGFloat bestScore = -1e9;
    for (UIView *candidate in out) {
        CGRect frame = [candidate convertRect:candidate.bounds toView:window];
        CGFloat score = frame.origin.x - frame.origin.y;
        if ([NSStringFromClass(candidate.class)
                containsString:@"DiscoverFeedEntrance"]) score += 1000;
        if (DY778ViewHasTapGesture(candidate)) score += 500;
        if (score > bestScore) { bestScore = score; best = candidate; }
    }
    return best;
}
// 直播分頁：AWESlidingTabButton text=直播（真機 frame 68,110,62,40）。
static UIView *DY778FindLiveTabButton(UIWindow *window, UIView *exclude) {
    NSMutableArray<UIView *> *out = [NSMutableArray array];
    NSInteger budget = 8000;
    DY778CollectMatching(window, window, ^BOOL(UIView *view, CGRect frame) {
        if (frame.origin.y > window.bounds.size.height * 0.5) return NO;
        BOOL isTab = [NSStringFromClass(view.class)
            containsString:@"SlidingTabButton"];
        for (NSString *text in DY778PatrolTextsOf(view)) {
            NSString *normalized = DY778JoinNormalizedText(text);
            if (isTab && ([normalized isEqual:@"直播"] ||
                          [normalized containsString:@"直播"]))
                return YES;
        }
        return NO;
    }, out, &budget, exclude);
    for (UIView *candidate in out) {
        // 優先 text 啱啱等於「直播」嗰個，避免 label 含直播嘅其他分頁。
        for (NSString *text in DY778PatrolTextsOf(candidate))
            if ([DY778JoinNormalizedText(text) isEqual:@"直播"])
                return candidate;
    }
    return out.firstObject;
}
// 直播分頁係咪已選中：label 含「已选中」（真機「已选中, 直播, 按钮」）
// 或 accessibilityTraits 有 Selected。綜合頁都有直播卡，唔可以靠列表判斷。
static BOOL DY778LiveTabSelected(UIWindow *window, UIView *exclude) {
    UIView *tab = DY778FindLiveTabButton(window, exclude);
    if (!tab) return NO;
    if ((tab.accessibilityTraits & UIAccessibilityTraitSelected) != 0)
        return YES;
    for (NSString *text in DY778PatrolTextsOf(tab))
        if ([text containsString:@"已选中"] ||
            [text containsString:@"已選中"]) return YES;
    return NO;
}
// 退出直播：IESLiveLayoutPlaceholderView label=退出直播（398,52,42,36）。
static UIView *DY778FindExitLiveButton(UIWindow *window, UIView *exclude) {
    NSMutableArray<UIView *> *out = [NSMutableArray array];
    NSInteger budget = 8000;
    DY778CollectMatching(window, window, ^BOOL(UIView *view, CGRect frame) {
        return frame.origin.x > 300 && frame.origin.y < 120 &&
            [DY778JoinNormalizedText(view.accessibilityLabel) isEqual:@"退出直播"];
    }, out, &budget, exclude);
    for (UIView *candidate in out)
        if (DY778ViewHasTapGesture(candidate)) return candidate;
    return out.firstObject;
}
// Lynx 直播卡片：UILynxView label 含「头像」優先，其次含「直播中」。
// 搜索建議 chip 都有「直播中」label，所以有头像卡時唔用直播中卡。
// 按 frame y、x 排序，由第一間開始；identity 用 label 去重。
static NSArray<UIView *> *DY778FindLynxLiveCards(UIWindow *window,
                                                  UIView *exclude) {
    NSMutableArray<UIView *> *avatars = [NSMutableArray array];
    NSMutableArray<UIView *> *live = [NSMutableArray array];
    NSInteger budget = 8000;
    DY778CollectMatching(window, window, ^BOOL(UIView *view, CGRect frame) {
        if (frame.origin.y < 120 ||
            frame.origin.y > window.bounds.size.height - 80) return NO;
        NSString *label = view.accessibilityLabel ?: @"";
        // 搜索建議 chip（如「…正在直播中搜索，按钮」）唔係直播卡，跳過。
        if ([label containsString:@"搜索，按钮"] ||
            [label containsString:@"搜索,按钮"]) return NO;
        if (![label containsString:@"头像"] &&
            ![label containsString:@"直播中"]) return NO;
        if (DY778PatrolTextIsPaid(label)) return NO;
        return YES;
    }, avatars, &budget, exclude);
    // 上面收集咗兩類入同一陣列，喺度分返開。
    for (UIView *view in [avatars copy]) {
        NSString *label = view.accessibilityLabel ?: @"";
        if (![label containsString:@"头像"]) {
            [avatars removeObject:view];
            [live addObject:view];
        }
    }
    NSMutableArray<UIView *> *cards = avatars.count ? avatars : live;
    [cards sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        CGRect fa = [a convertRect:a.bounds toView:window];
        CGRect fb = [b convertRect:b.bounds toView:window];
        if (fabs(fa.origin.y - fb.origin.y) > 4)
            return fa.origin.y < fb.origin.y ? NSOrderedAscending
                                             : NSOrderedDescending;
        if (fabs(fa.origin.x - fb.origin.x) > 4)
            return fa.origin.x < fb.origin.x ? NSOrderedAscending
                                             : NSOrderedDescending;
        return NSOrderedSame;
    }];
    return [cards copy];
}
// 最大可滾動 scroll view（Lynx 列表可能唔係 collection/table，
// 上拉加載時用佢兜底）。
static UIScrollView *DY778LargestScrollView(UIWindow *window) {
    UIScrollView *best = nil;
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:window];
    NSInteger budget = 8000;
    while (stack.count && budget-- > 0) {
        UIView *view = stack.lastObject; [stack removeLastObject];
        @try {
            if (view.hidden || view.alpha <= 0.05) continue;
            if ([NSStringFromClass(view.class) hasPrefix:@"DY778"]) continue;
            if ([view isKindOfClass:UIScrollView.class] &&
                view.bounds.size.width > 200 && view.bounds.size.height > 200 &&
                DY778ViewVisibleOnScreen(view, window)) {
                UIScrollView *scroll = (UIScrollView *)view;
                if (scroll.contentSize.height > scroll.bounds.size.height + 10 &&
                    (!best || scroll.bounds.size.height > best.bounds.size.height))
                    best = scroll;
            }
        } @catch (__unused NSException *exception) {}
        [stack addObjectsFromArray:view.subviews ?: @[]];
    }
    return best;
}

// 當前直播間主播名：左上主播掣（IESLiveButton label=主播名，
// 12,52,247,36）；搵唔到用福袋資料嘅 anchor（roomTitle）兜底。
static NSString *DY778CurrentAnchorName(UIWindow *window, UIView *exclude) {
    if (window) {
        NSMutableArray<UIView *> *out = [NSMutableArray array];
        NSInteger budget = 8000;
        DY778CollectMatching(window, window, ^BOOL(UIView *view, CGRect frame) {
            NSString *label = [view.accessibilityLabel
                stringByTrimmingCharactersInSet:
                    NSCharacterSet.whitespaceAndNewlineCharacterSet];
            return frame.origin.x < 80 && frame.origin.y > 30 &&
                frame.origin.y < 120 && frame.size.width > 80 &&
                frame.size.height >= 24 && frame.size.height <= 60 &&
                label.length > 0 && label.length <= 40 &&
                ![label isEqual:@"退出直播"] &&
                ![label containsString:@"关注"] &&
                ![label containsString:@"口碑分"];
        }, out, &budget, exclude);
        // 優先 IESLiveButton，其次最闊嗰個。
        UIView *best = nil;
        for (UIView *candidate in out) {
            if ([NSStringFromClass(candidate.class)
                    containsString:@"IESLiveButton"]) { best = candidate; break; }
            if (!best || candidate.bounds.size.width > best.bounds.size.width)
                best = candidate;
        }
        if (best) return [best.accessibilityLabel
            stringByTrimmingCharactersInSet:
                NSCharacterSet.whitespaceAndNewlineCharacterSet];
    }
    NSDictionary *info = DY778LuckyFilterInfo() ?: DY778SuperLuckyFilterInfo();
    NSString *anchor = [info[@"anchor"] isKindOfClass:NSString.class]
        ? info[@"anchor"] : nil;
    anchor = [anchor stringByTrimmingCharactersInSet:
        NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return anchor.length ? anchor : nil;
}
// 捲返頂（下拉返第一間）：直播間 table contentOffset 歸零。
static BOOL DY778ScrollRoomToTop(UIWindow *window) {
    if (!window) return NO;
    UIScrollView *scroll = DY778LargestScrollView(window);
    if (!scroll) scroll = DY778LargestList(window);
    if (!scroll || scroll.contentOffset.y <= 1) return NO;
    DY778PatrolLog([NSString stringWithFormat:
        @"循環：下拉捲返頂（%@ offset %.0f→0）",
        NSStringFromClass(scroll.class), scroll.contentOffset.y]);
    [scroll setContentOffset:CGPointMake(scroll.contentOffset.x, 0)
                    animated:YES];
    return YES;
}

// 入房巡邏上拉刷下一間：優先搵直播間最大 scroll/table 改
// contentOffset 一頁（直播間係 AWEAwemeDetailTableViewController
// 嘅全屏 table）；改唔郁先派發 pan 手勢兜底。
static BOOL DY778SwipeUpInRoom(UIWindow *window, UIView *exclude) {
    if (!window) return NO;
    UIScrollView *scroll = DY778LargestScrollView(window);
    if (!scroll) scroll = DY778LargestList(window);
    if (scroll) {
        CGFloat page = scroll.bounds.size.height;
        CGFloat maxOffset = MAX(0,
            scroll.contentSize.height - page);
        CGFloat target = MIN(maxOffset,
            scroll.contentOffset.y + page);
        if (target > scroll.contentOffset.y + 1) {
            [scroll setContentOffset:
                CGPointMake(scroll.contentOffset.x, target)
                            animated:YES];
            DY778PatrolLog([NSString stringWithFormat:
                @"上拉刷下一間（%@ contentOffset %.0f→%.0f）",
                NSStringFromClass(scroll.class),
                scroll.contentOffset.y, target]);
            return YES;
        }
        DY778PatrolLog([NSString stringWithFormat:
            @"上拉：%@ 已到底（offset=%.0f content=%.0f），試 pan 手勢",
            NSStringFromClass(scroll.class),
            scroll.contentOffset.y, scroll.contentSize.height]);
    }
    // pan 手勢兜底：搵全屏 view 上嘅 pan，逐個觸發 target/action。
    NSMutableArray<UIView *> *stack =
        [NSMutableArray arrayWithObject:window];
    NSInteger budget = 4000;
    while (stack.count && budget-- > 0) {
        UIView *view = stack.lastObject;
        [stack removeLastObject];
        @try {
            if (view.hidden || view.alpha <= 0.05) continue;
            if (view == exclude) continue;
            if ([NSStringFromClass(view.class)
                    hasPrefix:@"DY778"]) continue;
            if (view.bounds.size.width > 300 &&
                view.bounds.size.height > 500) {
                for (UIGestureRecognizer *gesture in
                     view.gestureRecognizers ?: @[]) {
                    if (![gesture isKindOfClass:
                            UIPanGestureRecognizer.class] ||
                        !gesture.enabled) continue;
                    // 只觸發 pan 本身，唔好誤觸 tap/longPress。
                    BOOL fired = NO;
                    for (id pair in DY778GestureTargetPairs(gesture)) {
                        @try {
                            SEL action = DY778SELFromPair(pair);
                            id object = DY778KVCGet(pair,
                                @[@"target", @"_target"]);
                            if (!action || !object ||
                                ![object respondsToSelector:action])
                                continue;
                            @try {
                                [gesture setValue:
                                    @(UIGestureRecognizerStateEnded)
                                           forKey:@"state"];
                            } @catch (__unused NSException *e) {}
                            ((void (*)(id, SEL, id))objc_msgSend)(
                                object, action, gesture);
                            @try {
                                [gesture setValue:
                                    @(UIGestureRecognizerStatePossible)
                                           forKey:@"state"];
                            } @catch (__unused NSException *e) {}
                            fired = YES;
                        } @catch (__unused NSException *e) {}
                    }
                    if (fired) {
                        DY778PatrolLog([NSString stringWithFormat:
                            @"上拉刷下一間（pan 手勢 %@）",
                            NSStringFromClass(view.class)]);
                        return YES;
                    }
                }
            }
        } @catch (__unused NSException *exception) {}
        [stack addObjectsFromArray:view.subviews ?: @[]];
    }
    DY778PatrolLog(@"上拉失敗：搵唔到可滾動直播間列表/pan 手勢");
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
- (void)toggleDumpButton {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.dumpButton.superview) {
            [self.dumpButton removeFromSuperview];
            DY778LynxListenSetEnabled(NO);
            DY778Toast(@"界面侦查按钮已隐藏，點擊監聽已關");
            return;
        }
        UIWindow *window = DY778ActiveWindow();
        if (!window) { DY778Toast(@"找不到当前窗口"); return; }
        if (!self.dumpButton) {
            UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
            button.frame = CGRectMake(12, window.bounds.size.height - 190, 104, 44);
            button.layer.cornerRadius = 22;
            button.backgroundColor = UIColor.systemPurpleColor;
            button.titleLabel.font = [UIFont boldSystemFontOfSize:15];
            [button setTitle:@"界面侦查" forState:UIControlStateNormal];
            [button setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
            [button addTarget:self action:@selector(dumpButtonTapped)
                forControlEvents:UIControlEventTouchUpInside];
            UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc]
                initWithTarget:self action:@selector(dumpButtonPanned:)];
            [button addGestureRecognizer:pan];
            self.dumpButton = button;
        }
        [window addSubview:self.dumpButton];
        [window bringSubviewToFront:self.dumpButton];
        DY778LynxListenSetEnabled(YES);
        DY778Toast(@"監聽已開：去直播列表手動撳卡入房，再複製巡房日志");
    });
}
- (void)dumpButtonPanned:(UIPanGestureRecognizer *)pan {
    CGPoint move = [pan translationInView:self.dumpButton.superview];
    self.dumpButton.center = CGPointMake(self.dumpButton.center.x + move.x,
        self.dumpButton.center.y + move.y);
    [pan setTranslation:CGPointZero inView:self.dumpButton.superview];
}
- (void)dumpButtonTapped {
    if (self.uiDumpRunning) return;
    UIWindow *window = DY778ActiveWindow();
    if (!window) { DY778Toast(@"找不到当前窗口"); return; }
    self.uiDumpRunning = YES;
    DY778Toast(@"界面侦查进行中…");
    // 主線程快速收集（逐 view @try + 預算），格式化/寫入交背景。
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    @try {
        UIViewController *top = DY778TopController();
        [lines addObject:[NSString stringWithFormat:
            @"[ui dump start] window=%.0fx%.0f top=%@ patrolState=%ld",
            window.bounds.size.width, window.bounds.size.height,
            NSStringFromClass(top.class), (long)self.state]];
        // 合成觸摸私有接口可用性 + 歷史失敗記錄。
        BOOL hasWindow = [UITouch instancesRespondToSelector:
            NSSelectorFromString(@"_setWindow:")];
        BOOL hasPhase = [UITouch instancesRespondToSelector:
            NSSelectorFromString(@"_setPhase:")];
        BOOL hasLocation = [UITouch instancesRespondToSelector:
            NSSelectorFromString(@"_setLocationInWindow:resetPrevious:")];
        BOOL hasEvent = [UIApplication.sharedApplication respondsToSelector:
            NSSelectorFromString(@"_touchesEvent")];
        BOOL hasAddTouch = [UIEvent instancesRespondToSelector:
            NSSelectorFromString(@"_addTouch:forDelayedDelivery:")];
        NSInteger privateFails = 0;
        id patrolLog = [DY778Preferences() objectForKey:@"luckyFilter.log"];
        if ([patrolLog isKindOfClass:NSArray.class])
            for (id entry in (NSArray *)patrolLog)
                if ([entry isKindOfClass:NSString.class] &&
                    [(NSString *)entry containsString:@"私有觸摸接口不可用"])
                    privateFails++;
        [lines addObject:[NSString stringWithFormat:
            @"[ui] syntheticTouch privateAPI setWindow=%d setPhase=%d setLocation=%d touchesEvent=%d addTouch=%d pastPrivateFailLogs=%ld",
            hasWindow, hasPhase, hasLocation, hasEvent, hasAddTouch,
            (long)privateFails]];
        [lines addObjectsFromArray:
            DY778UIDumpMethodLines(@"LynxTouchHandler")];
        [lines addObjectsFromArray:DY778UIDumpMethodLines(@"LynxView")];
        NSInteger budget = 8000;
        NSMutableArray<NSString *> *topLines = [NSMutableArray array];
        DY778UIDumpCollect(window, window, @"top", YES, topLines, 80, &budget,
            self.button, self.dumpButton);
        [lines addObjectsFromArray:topLines];
        // 卡片區：最大列表嘅可見 cell 及其可點擊子元素。
        UIScrollView *list = DY778LargestList(window);
        NSArray<UIView *> *cells = @[];
        @try {
            if ([list isKindOfClass:UICollectionView.class])
                cells = [(UICollectionView *)list visibleCells] ?: @[];
            else if ([list isKindOfClass:UITableView.class])
                cells = [(UITableView *)list visibleCells] ?: @[];
        } @catch (__unused NSException *exception) { cells = @[]; }
        [lines addObject:[NSString stringWithFormat:
            @"[ui] list=%@ visibleCells=%lu", NSStringFromClass(list.class),
            (unsigned long)cells.count]];
        NSMutableArray<NSString *> *cardLines = [NSMutableArray array];
        for (UIView *cell in cells) {
            if ((NSInteger)cardLines.count >= 90) break;
            DY778UIDumpCollect(cell, window, @"card", NO, cardLines, 90,
                &budget, self.button, self.dumpButton);
        }
        [lines addObjectsFromArray:cardLines];
        [lines addObject:[NSString stringWithFormat:
            @"[ui dump end] top=%lu card=%lu budgetLeft=%ld",
            (unsigned long)topLines.count, (unsigned long)cardLines.count,
            (long)budget]];
    } @catch (NSException *exception) {
        [lines addObject:[NSString stringWithFormat:
            @"[ui dump error] %@", exception.name]];
    }
    while (lines.count > 180) [lines removeObjectAtIndex:2];
    DY778PatrolLog([NSString stringWithFormat:
        @"界面侦查完成 %lu 行，已写入抓包记录", (unsigned long)lines.count]);
    DY778UIDumpWrite([lines copy]);
    self.uiDumpRunning = NO;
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
    DY778SetManualJoinModeActive(YES);
    [self resetManualJoin];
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
    self.cycleRooms = [NSMutableArray array];
    self.currentRoomAnchor = nil;
    self.anchorBeforeSwipe = nil;
    self.cycleCount = 0;
    self.sameAnchorTicks = 0;
    self.lastCycleAt = 0;
    self.drawWait = NO;
    self.drawingWaitSince = 0;
    self.drawingSuppressUntil = 0;
    self.drawPopupTapCount = 0;
    self.drawSawActive = NO;
    self.drawResultCloseTapCount = 0;
    self.lastDrawResultCloseTapAt = 0;
    self.drawResultSeenSince = 0;
    self.drawResultSuppressUntil = 0;
    self.roomsVisited = 0;
    self.scrollRounds = 0;
    self.searchAttempts = 0;
    self.currentCardView = nil;
    self.currentCardIdentity = nil;
    self.currentIsLynxCard = NO;
    self.cardTapAttempt = 0;
    self.liveTabTapped = NO;
    NSString *keyword = [self patrolKeyword];
    UIScrollView *list = DY778LargestList(window);
    // 已喺直播列表頁：搜索框已有巡房搜索詞且有列表，跳過搜索直接巡房。
    UIView *field = DY778FindSearchField(window);
    // 綜合頁都有搜索詞+列表，必須直播分頁已選中先算已喺直播列表。
    BOOL alreadyList = list && field && keyword.length &&
        [DY778SearchFieldText(field) containsString:keyword] &&
        DY778LiveTabSelected(window, self.button);
    [self.timer invalidate];
    self.timer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self
        selector:@selector(tick) userInfo:nil repeats:YES];
    // 已喺直播間（有「退出直播」）：入房巡邏，唔使搜尋/撳卡，
    // 直接偵測福袋，冇就等 10 秒再查、仲冇上拉刷下一間。
    if (DY778FindExitLiveButton(window, self.button)) {
        DY778SetManualJoinModeActive(YES);
        [self resetManualJoin];
        self.inRoomMode = YES;
        self.luckySeen = NO;
        self.superSeen = NO;
        self.joinTapCount = 0;
        self.joinButtonSeenAt = 0;
        self.lastJoinTapAt = 0;
        self.roomNoLuckyLogged = NO;
        self.roomExitMissTicks = 0;
        self.roomFilterLogKey = nil;
        self.roomStayReason = nil;
        self.roomStayLoggedAt = 0;
        self.participatedSince = 0;
        self.roomsVisited = 1;
        self.state = DY778PatrolInRoom;
        self.roomSince = CACurrentMediaTime();
        self.stateSince = self.roomSince;
        [self setStatus:@"入房巡邏中"];
        DY778PatrolLog(@"入房巡邏開始（已喺直播間）：記低主播名循環巡房，偵測福袋/超級福袋並按黑白名單/時間篩選，唔符合即上拉換房，停留按自訂秒數，巡到盡頭循環返之前嘅房");
        DY778Toast(@"入房巡邏：冇福袋會上拉刷下一間，點紅色掣停止");
        return;
    }
    self.inRoomMode = NO;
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
    DY778SetManualJoinModeActive(YES);
    [self resetManualJoin];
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
            // 觸發完等 2 秒畀搜索頁出嚟先再試，避免重複開關。
            if (self.searchAttempts > 0 &&
                now - self.lastSearchTapAt < 2) return;
            if (self.searchAttempts < 3) {
                self.searchAttempts++;
                self.lastSearchTapAt = now;
                // 精準放大鏡：label=搜索 x>300 y<120，手勢觸發。
                UIView *magnifier = DY778FindSearchMagnifier(window, self.button);
                if (magnifier &&
                    DY778FireTapGesturesUpwards(magnifier, window,
                        [NSString stringWithFormat:@"放大镜（第 %ld 次）",
                            (long)self.searchAttempts], 4))
                    return;
                // 兜底：舊 label/右上按鈕查找 + 點擊。
                UIView *entry = DY778FindSearchEntry(window, self.button);
                if (entry && entry != magnifier && DY778TapJoinTarget(entry)) {
                    DY778PatrolLog([NSString stringWithFormat:
                        @"已点搜索入口（%@，第 %ld 次）",
                        NSStringFromClass(entry.class),
                        (long)self.searchAttempts]);
                    return;
                }
                DY778PatrolLog([NSString stringWithFormat:
                    @"放大镜手势触发失败（第 %ld 次，magnifier=%@）",
                    (long)self.searchAttempts,
                    magnifier ? NSStringFromClass(magnifier.class) : @"未找到"]);
                return;
            }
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
            // 已填詞：補撳「搜索」掣一次確保提交（return 可能未觸發；
            // 分頁/列表喺提交前都可能已存在，唔可以見到就當提交咗）。
            if (self.searchAttempts == 1) {
                self.searchAttempts++;
                NSArray<UIView *> *buttons = DY778PatrolFind(window, ^BOOL(NSString *text) {
                    return [DY778JoinNormalizedText(text) isEqual:@"搜索"];
                });
                for (UIView *button in buttons) {
                    if (button == self.button || button == field) continue;
                    CGRect frame = [button convertRect:button.bounds toView:window];
                    if (frame.origin.x < 300 || frame.origin.y > 120) continue;
                    if (DY778TapJoinTarget(button)) {
                        DY778PatrolLog(@"已点搜索按钮提交");
                        break;
                    }
                }
                return;
            }
            if (DY778FindLiveTabButton(window, self.button) ||
                DY778FindLiveTab(window, self.button) ||
                DY778LargestList(window)) {
                self.state = DY778PatrolSearchLiveTab;
                self.stateSince = now; self.searchAttempts = 0;
                return;
            }
            if (now - self.stateSince >= 9)
                [self failSearchStep:@"填词后提交搜索"];
            return;
        }
        case DY778PatrolSearchLiveTab: {
            // 先驗證直播分頁真係選中，先等列表；綜合頁列表唔算數。
            if (DY778LiveTabSelected(window, self.button)) {
                if (!self.liveTabTapped) {
                    self.liveTabTapped = YES;
                    self.stateSince = now;
                    DY778PatrolLog(@"直播分页已选中，等直播列表加载");
                }
                UIScrollView *list = DY778LargestList(window);
                if (list) {
                    self.listView = list;
                    if (DY778FindLynxLiveCards(window, self.button).count ||
                        self.visibleCells.count) {
                        [self beginPatrolWithList:list];
                        return;
                    }
                }
                if (now - self.stateSince >= 9)
                    [self failSearchStep:@"等直播列表加载"];
                return;
            }
            // 未選中：隔 2 秒重試，最多 5 次，逐種方法試避免假成功截住。
            if (self.searchAttempts > 0 &&
                now - self.lastSearchTapAt < 2) return;
            if (self.searchAttempts >= 5) {
                [self failSearchStep:@"点击直播分页（5 次未选中）"];
                return;
            }
            UIView *tab = DY778FindLiveTabButton(window, self.button) ?:
                DY778FindLiveTab(window, self.button);
            if (!tab) {
                DY778PatrolLog(@"找不到直播分页标签，等加载");
                if (timedOut) [self failSearchStep:@"找直播分页标签"];
                return;
            }
            self.searchAttempts++;
            self.lastSearchTapAt = now;
            // 第1次手勢、第2次 accessibility、第3次 sendActions、
            // 第4次手勢（闊啲層數）、第5次 accessibility（闊啲）。
            NSInteger methods[5] = {0, 1, 2, 0, 1};
            NSInteger method = methods[self.searchAttempts - 1];
            NSInteger levels = self.searchAttempts >= 4 ? 8 : 4;
            NSArray<NSString *> *methodNames =
                @[@"手势", @"accessibility", @"sendActions"];
            CGRect tabFrame = [tab convertRect:tab.bounds toView:window];
            DY778PatrolLog([NSString stringWithFormat:
                @"点直播分页第 %ld/5 次（方法 %@，%@ label=%@ frame=%.0f,%.0f,%.0f,%.0f）",
                (long)self.searchAttempts, methodNames[method],
                NSStringFromClass(tab.class), tab.accessibilityLabel ?: @"",
                tabFrame.origin.x, tabFrame.origin.y,
                tabFrame.size.width, tabFrame.size.height]);
            BOOL tapped = DY778ClickChainMethod(tab, window, @"直播分页",
                                                levels, method);
            DY778PatrolLog([NSString stringWithFormat:
                @"直播分页第 %ld 次点击%@，等 2 秒验证是否选中",
                (long)self.searchAttempts, tapped ? @"已派发" : @"派发失败"]);
            return;
        }
        default: return;
    }
}
// 記錄當前直播間主播名到本輪清單 + pref（去重，上限 100）。
- (void)recordCurrentRoomAnchor:(NSTimeInterval)now {
    if (!self.inRoomMode || now < self.roomSince) return;
    NSString *anchor = DY778CurrentAnchorName(
        DY778ActiveWindow(), self.button);
    if (!anchor.length) return;
    if ([anchor isEqual:self.currentRoomAnchor]) return;
    self.currentRoomAnchor = anchor;
    if (!self.cycleRooms) self.cycleRooms = [NSMutableArray array];
    BOOL known = [self.cycleRooms containsObject:anchor];
    if (!known) [self.cycleRooms addObject:anchor];
    id stored = [DY778Preferences()
        objectForKey:@"luckyFilter.patrolRooms"];
    NSMutableArray<NSString *> *rooms = [NSMutableArray array];
    if ([stored isKindOfClass:NSArray.class])
        for (id item in (NSArray *)stored)
            if ([item isKindOfClass:NSString.class] &&
                ![rooms containsObject:item])
                [rooms addObject:item];
    if (![rooms containsObject:anchor]) [rooms addObject:anchor];
    while (rooms.count > 100) [rooms removeObjectAtIndex:0];
    DY778Set(@"luckyFilter.patrolRooms", [rooms copy]);
    DY778PatrolLog([NSString stringWithFormat:
        @"記錄直播間：%@（本輪第 %lu 間，已記 %lu 間）",
        anchor, (unsigned long)self.cycleRooms.count,
        (unsigned long)rooms.count]);
}
// 巡到盡頭循環：先下拉捲返頂返第一間；唔得就退出重新搜尋。
- (void)cycleToStart:(NSTimeInterval)now reason:(NSString *)reason {
    if (now - self.lastCycleAt < 30 && self.lastCycleAt > 0) {
        [self stopWithReason:@"循環太密，疑似上拉無效，已停止"];
        return;
    }
    self.lastCycleAt = now;
    self.cycleCount++;
    DY778PatrolLog([NSString stringWithFormat:
        @"巡到盡頭（%@），第 %ld 輪循環；本輪記低 %lu 間：%@",
        reason, (long)self.cycleCount,
        (unsigned long)self.cycleRooms.count,
        self.cycleRooms.count
            ? [self.cycleRooms componentsJoinedByString:@"、"] : @"（未記到主播名）"]);
    UIWindow *window = DY778ActiveWindow();
    self.anchorBeforeSwipe = nil;
    self.sameAnchorTicks = 0;
    if (DY778ScrollRoomToTop(window)) {
        [self.cycleRooms removeAllObjects];
        self.currentRoomAnchor = nil;
        self.luckySeen = NO; self.superSeen = NO;
        self.joinTapCount = 0;
        self.joinButtonSeenAt = 0; self.lastJoinTapAt = 0;
        [self resetManualJoin];
        self.roomNoLuckyLogged = NO; self.roomExitMissTicks = 0;
        self.roomFilterLogKey = nil; self.roomStayReason = nil;
        self.roomStayLoggedAt = 0;
        self.participatedSince = 0;
        self.drawingWaitSince = 0;
        self.drawingSuppressUntil = 0;
        self.roomsVisited++;
        self.roomSince = now + 3;
        self.stateSince = now;
        DY778Toast(@"巡到盡頭，循環返第一間");
        return;
    }
    // 捲唔到頂：退出直播間重新搜尋巡房詞（列表撳卡入房受 Lynx
    // 點擊限制，可能要手動入第一間再開入房巡邏）。
    DY778PatrolLog(@"下拉捲返頂失敗，退出直播間重新搜尋循環");
    self.inRoomMode = NO;
    [self.cycleRooms removeAllObjects];
    self.currentRoomAnchor = nil;
    self.searchAttempts = 0;
    self.liveTabTapped = NO;
    self.state = DY778PatrolSearchOpen;
    self.stateSince = now;
    [self tryGoBackOnce];
}
- (void)stopWithReason:(NSString *)reason {
    if (self.state == DY778PatrolIdle) return;
    DY778SetManualJoinModeActive(NO);
    [self resetManualJoin];
    self.state = DY778PatrolIdle;
    self.inRoomMode = NO;
    self.drawWait = NO;
    self.drawingWaitSince = 0;
    self.drawingSuppressUntil = 0;
    self.drawPopupTapCount = 0;
    self.drawSawActive = NO;
    self.drawResultCloseTapCount = 0;
    self.lastDrawResultCloseTapAt = 0;
    self.drawResultSeenSince = 0;
    self.drawResultSuppressUntil = 0;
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

// 上拉加載更多：優先用列表本身，唔可滾就搵最大 scroll view（Lynx 內層）。
- (void)scrollForMore:(NSTimeInterval)now {
    if (self.scrollRounds >= 60) { [self stopWithReason:@"已巡完列表"]; return; }
    UIWindow *window = DY778ActiveWindow();
    UIScrollView *scroll = self.listView;
    if (!scroll || scroll.contentSize.height <= scroll.bounds.size.height + 10)
        scroll = window ? DY778LargestScrollView(window) : scroll;
    if (!scroll) { [self stopWithReason:@"找不到可滚动列表"]; return; }
    CGFloat maxOffset = MAX(0, scroll.contentSize.height - scroll.bounds.size.height);
    CGFloat target = MIN(maxOffset,
        scroll.contentOffset.y + scroll.bounds.size.height * 0.8);
    if (target <= scroll.contentOffset.y + 1) {
        [self stopWithReason:@"已巡完列表"];
        return;
    }
    self.scrollRounds++;
    [scroll setContentOffset:CGPointMake(scroll.contentOffset.x, target)
                    animated:YES];
    self.state = DY778PatrolScrolling;
    self.stateSince = now;
    DY778PatrolLog([NSString stringWithFormat:
        @"上拉加载更多（%@，第 %ld 轮）",
        NSStringFromClass(scroll.class), (long)self.scrollRounds]);
}

// 左上福袋入口（1.1-51）：文案含「福袋免费抽/福袋免費抽/待参与」
// 或福袋+倒計時，位置限左上（x<半屏、y<320），免撳到其他福袋文案。
static UIView *DY778FindLuckyEntry(UIWindow *window, UIView *exclude,
                                   NSString **labelOut) {
    if (labelOut) *labelOut = nil;
    NSArray<UIView *> *candidates = DY778PatrolFind(window,
        ^BOOL(NSString *text) {
            NSString *normalized = DY778JoinNormalizedText(text);
            if ([normalized containsString:@"一键参与"] ||
                [normalized containsString:@"一鍵參與"] ||
                [normalized containsString:@"立即参与"] ||
                [normalized containsString:@"立即參與"] ||
                [normalized containsString:@"已参与"] ||
                [normalized containsString:@"已參與"])
                return NO;
            if ([normalized containsString:@"福袋免费抽"] ||
                [normalized containsString:@"福袋免費抽"] ||
                [normalized containsString:@"待参与"] ||
                [normalized containsString:@"待參與"])
                return YES;
            return [normalized containsString:@"福袋"] &&
                DY778PatrolRemainingSeconds(normalized) >= 0;
        });
    for (UIView *candidate in candidates) {
        if (candidate == exclude) continue;
        if ([NSStringFromClass(candidate.class) hasPrefix:@"DY778"])
            continue;
        CGRect frame = [candidate convertRect:candidate.bounds
                                       toView:window];
        if (frame.origin.x > window.bounds.size.width * 0.5 ||
            frame.origin.y > 320 || frame.size.width > 260 ||
            frame.size.height > 120)
            continue;
        if (labelOut)
            *labelOut = candidate.accessibilityLabel ?:
                DY778PatrolTextsOf(candidate).firstObject ?: @"";
        return candidate;
    }
    return nil;
}
// 面板關閉掣（×/关闭）：細掣、喺畫面上半，唔撳付費/參與掣。
static UIView *DY778FindPanelCloseButton(UIWindow *window,
                                         UIView *exclude) {
    NSArray<UIView *> *candidates = DY778PatrolFind(window,
        ^BOOL(NSString *text) {
            NSString *normalized = DY778JoinNormalizedText(text);
            return [normalized isEqual:@"×"] ||
                [normalized isEqual:@"✕"] ||
                [normalized containsString:@"关闭"] ||
                [normalized containsString:@"關閉"] ||
                [normalized.lowercaseString isEqual:@"close"];
        });
    for (UIView *candidate in candidates) {
        if (candidate == exclude) continue;
        CGRect frame = [candidate convertRect:candidate.bounds
                                       toView:window];
        if (frame.origin.y < 60 ||
            frame.origin.y > window.bounds.size.height * 0.6 ||
            frame.size.width > 90 || frame.size.height > 90)
            continue;
        return candidate;
    }
    return nil;
}
// 畫面有冇插件自己嘅福袋面板（截圖「关闭弹窗不影响自动参与」），
// 佢會擋住官方入口，手動流程前先關咗佢。
static BOOL DY778PluginLuckyPanelVisible(UIWindow *window) {
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    NSInteger budget = 6000;
    DY778CollectVisibleTexts(window, window, texts, &budget);
    for (NSString *text in texts)
        if ([text containsString:@"关闭弹窗不影响自动参与"] ||
            [text containsString:@"關閉彈窗不影響自動參與"])
            return YES;
    return NO;
}

- (void)resetManualJoin {
    self.manualEntrySeenAt = 0;
    self.manualEntryTapCount = 0;
    self.lastManualEntryTapAt = 0;
    self.manualPanelLogged = NO;
    self.manualJoined = NO;
    self.manualDone = NO;
    self.manualCloseTapCount = 0;
    self.lastManualCloseTapAt = 0;
}
// 手動參與每 tick（1.1-51，入房巡邏）：見入口等 4 秒點開面板；
// 面板一鍵參與由 scanJoinButton 等 4 秒點；點完等 2 秒關面板。
// joinPresent=面板參與掣在屏；blocked=篩選唔符合/已跳過，唔開面板。
// 每步 log 派發同效果（面板開咗/參與掣消失/狀態已參與）。
- (void)manualJoinTick:(NSTimeInterval)now joinPresent:(BOOL)joinPresent
               blocked:(BOOL)blocked participated:(BOOL)participated
                 lucky:(NSString *)lucky superLucky:(NSString *)superLucky {
    UIWindow *window = DY778ActiveWindow();
    if (!window || self.manualDone) return;
    // 插件自己面板擋住：先關，唔好同官方入口混淆。
    if (!joinPresent && self.joinTapCount == 0 &&
        DY778PluginLuckyPanelVisible(window)) {
        if (now - self.lastManualCloseTapAt >= 3 &&
            self.manualCloseTapCount < 3) {
            UIView *close = DY778FindPanelCloseButton(window, self.button);
            self.manualCloseTapCount++;
            self.lastManualCloseTapAt = now;
            BOOL tapped = close &&
                DY778ClickChain(close, window, @"關插件福袋面板", 6);
            DY778PatrolLog([NSString stringWithFormat:
                @"手動參與：插件福袋面板擋住入口，撳×關閉第 %ld 次（%@，派發%@）",
                (long)self.manualCloseTapCount,
                close ? NSStringFromClass(close.class) : @"搵唔到×",
                tapped ? @"成功" : @"失敗"]);
            if (tapped) self.manualCloseTapCount = 0;
        }
        return;
    }
    if (joinPresent) {
        if (!self.manualPanelLogged) {
            self.manualPanelLogged = YES;
            DY778PatrolLog([NSString stringWithFormat:
                @"手動參與：福袋面板已打開（一鍵參與/立即參與在屏，入口點咗 %ld 次），等 %.0f 秒點參與",
                (long)self.manualEntryTapCount, DY778JoinSettleSeconds]);
        }
        // 點完參與等 2 秒確認先關面板；參與掣仲在屏先要關。
        if (self.joinTapCount > 0 &&
            now - self.lastJoinTapAt >= 2 &&
            now - self.lastManualCloseTapAt >= 3 &&
            self.manualCloseTapCount < 3) {
            UIView *close = DY778FindPanelCloseButton(window, self.button);
            self.manualCloseTapCount++;
            self.lastManualCloseTapAt = now;
            BOOL tapped = close &&
                DY778ClickChain(close, window, @"關福袋面板", 6);
            DY778PatrolLog([NSString stringWithFormat:
                @"手動參與：已點參與，等咗確認，撳×關面板第 %ld 次（%@，派發%@；普通：%@；超級：%@）",
                (long)self.manualCloseTapCount,
                close ? NSStringFromClass(close.class) : @"搵唔到×",
                tapped ? @"成功" : @"失敗",
                lucky ?: @"未知", superLucky ?: @"未知"]);
        }
        return;
    }
    // 面板參與掣消失：點過參與就當手動流程完成（效果以狀態為準）。
    if (self.joinTapCount > 0) {
        self.manualJoined = YES;
        self.manualDone = YES;
        DY778PatrolLog([NSString stringWithFormat:
            @"手動參與：參與掣已消失，面板已關/任務達成（點參與 %ld 次；普通：%@；超級：%@），等確認後換房",
            (long)self.joinTapCount, lucky ?: @"未知",
            superLucky ?: @"未知"]);
        return;
    }
    if (blocked || participated) return;
    NSString *label = nil;
    UIView *entry = DY778FindLuckyEntry(window, self.button, &label);
    if (!entry) {
        // 見過入口又消失（可能面板開咗但參與掣未出/已參與）：
        // 等 10 秒都冇面板就放棄本房，唔停死喺度；順手關面板
        // 免擋住上拉。
        if (self.manualEntryTapCount > 0 &&
            now - self.lastManualEntryTapAt >= 10) {
            self.manualDone = YES;
            UIView *close = DY778FindPanelCloseButton(window, self.button);
            BOOL closed = close &&
                DY778ClickChain(close, window, @"關福袋面板（放棄）", 6);
            DY778PatrolLog([NSString stringWithFormat:
                @"手動參與：點入口 %ld 次後 10 秒未見參與面板，放棄本房換下一間（關面板%@；普通：%@；超級：%@）",
                (long)self.manualEntryTapCount,
                closed ? @"已派發" : @"搵唔到×/失敗",
                lucky ?: @"未知", superLucky ?: @"未知"]);
            return;
        }
        // 狀態話有福袋但一直搵唔到左上入口：等滿停留+15 秒放棄，
        // 唔好等到 180 秒上限先換房。
        double staySeconds = DY778Number(@"luckyFilter.staySeconds");
        if (staySeconds < 1) staySeconds = 10;
        if (self.manualEntrySeenAt <= 0 && self.joinTapCount == 0 &&
            now - self.roomSince >= staySeconds + 15 &&
            ([lucky containsString:@"福袋"] ||
             [superLucky containsString:@"福袋"])) {
            self.manualDone = YES;
            DY778PatrolLog([NSString stringWithFormat:
                @"手動參與：狀態有福袋但搵唔到左上福袋入口（等咗 %.0f 秒），放棄本房換下一間（普通：%@；超級：%@）",
                now - self.roomSince, lucky ?: @"未知",
                superLucky ?: @"未知"]);
        }
        return;
    }
    if (self.manualEntrySeenAt <= 0) {
        self.manualEntrySeenAt = now;
        CGRect frame = [entry convertRect:entry.bounds toView:window];
        DY778PatrolLog([NSString stringWithFormat:
            @"手動參與：見到左上福袋入口「%@」（%@ frame=%.0f,%.0f,%.0f,%.0f），等 %.0f 秒模仿手動點開面板",
            label ?: @"", NSStringFromClass(entry.class),
            frame.origin.x, frame.origin.y,
            frame.size.width, frame.size.height,
            DY778JoinSettleSeconds]);
        return;
    }
    if (now - self.manualEntrySeenAt < DY778JoinSettleSeconds) return;
    if (self.manualEntryTapCount >= 3) {
        if (now - self.lastManualEntryTapAt >= 10) {
            self.manualDone = YES;
            UIView *close = DY778FindPanelCloseButton(window, self.button);
            BOOL closed = close &&
                DY778ClickChain(close, window, @"關福袋面板（放棄）", 6);
            DY778PatrolLog([NSString stringWithFormat:
                @"手動參與：入口點咗 3 次面板都未開，放棄本房換下一間（關面板%@）",
                closed ? @"已派發" : @"搵唔到×/失敗"]);
        }
        return;
    }
    if (now - self.lastManualEntryTapAt < 4) return;
    self.manualEntryTapCount++;
    self.lastManualEntryTapAt = now;
    BOOL tapped = DY778ClickChain(entry, window, @"福袋入口", 8);
    DY778PatrolLog([NSString stringWithFormat:
        @"手動參與：已等夠 %.0f 秒，點福袋入口第 %ld/3 次「%@」（%@，派發%@），等面板打開",
        DY778JoinSettleSeconds, (long)self.manualEntryTapCount,
        label ?: @"", NSStringFromClass(entry.class),
        tapped ? @"成功" : @"失敗"]);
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
    if (!candidates.count) {
        if (*count == 0) self.joinButtonSeenAt = 0;
        return NO;
    }
    if (present) *present = YES;
    NSTimeInterval now = CACurrentMediaTime();
    // 面板打開等幾秒先點參與（1.1-50），未點過先等；
    // 巡房據 present 停留，唔會切走。
    if (*count == 0) {
        if (self.joinButtonSeenAt <= 0) {
            self.joinButtonSeenAt = now;
            DY778PatrolLog([NSString stringWithFormat:
                @"一鍵參與面板已打開，等 %.0f 秒先點（模仿手動，避免太快打唔開）",
                DY778JoinSettleSeconds]);
        }
        if (now - self.joinButtonSeenAt < DY778JoinSettleSeconds)
            return NO;
        DY778PatrolLog([NSString stringWithFormat:
            @"一鍵參與已等夠 %.0f 秒，開始點擊",
            DY778JoinSettleSeconds]);
        self.joinButtonSeenAt = now - DY778JoinSettleSeconds - 1;
    }
    if (*count >= 3 || now - *lastTap < 3) return NO;
    // 限額計「嘗試次數」：失敗都計數+更新間隔，否則每秒重複刷 log
    // （真機：點擊失敗重複十幾次，限額形同虛設）。
    (*count)++;
    *lastTap = now;
    for (UIView *target in candidates) {
        if (DY778TapJoinTarget(target)) {
            DY778LuckyFilterLog([NSString stringWithFormat:
                @"[一键参与] 已点击一键参与按钮（第 %ld/3 次，%@）",
                (long)*count, NSStringFromClass(target.class)]);
            return YES;
        }
        CGRect frame = [target convertRect:target.bounds toView:window];
        NSMutableArray<NSString *> *gclasses = [NSMutableArray array];
        for (UIGestureRecognizer *gesture in target.gestureRecognizers ?: @[])
            [gclasses addObject:NSStringFromClass(gesture.class)];
        DY778LuckyFilterLog([NSString stringWithFormat:
            @"[一键参与] 点击失败（第 %ld/3 次）%@ label=\"%@\" frame=%.0f,%.0f,%.0f,%.0f gestureClasses=%@ 原因=%@",
            (long)*count, NSStringFromClass(target.class),
            target.accessibilityLabel ?: @"",
            frame.origin.x, frame.origin.y,
            frame.size.width, frame.size.height,
            gclasses.count ? [gclasses componentsJoinedByString:@","] : @"-",
            DY778LastTapFailReason ?: @"未知"]);
    }
    return NO;
}

// 開獎彈窗綠色掣直掃（1.1-47）：真機未巡房時彈窗喺評論頁上面，
// 舊掃描要先集齊福袋+開獎文案先搵掣，budget 俾大畫面食晒就漏。
// 改直接掃所有 window 搵文案含「一键跳转直播间」嘅可見 UIControl，
// 唔受巡房/超級福袋開關限制。回傳掣，windowOut 回所在 window。
static void DY778FindJumpButtonInView(UIView *view, UIView **found,
                                      NSInteger *budget) {
    if (*found || *budget <= 0) return;
    (*budget)--;
    if (view.hidden || view.alpha <= 0.05) return;
    if ([view isKindOfClass:UIControl.class] &&
        [(UIControl *)view isEnabled]) {
        for (NSString *text in DY778PatrolTextsOf(view)) {
            NSString *normalized = DY778JoinNormalizedText(text);
            if ([normalized containsString:@"一键跳转直播间"] ||
                [normalized containsString:@"一鍵跳轉直播間"]) {
                *found = view;
                return;
            }
        }
    }
    // 倒序掃子 view：presented 彈窗通常喺最後加入，優先命中。
    for (UIView *sub in view.subviews.reverseObjectEnumerator) {
        DY778FindJumpButtonInView(sub, found, budget);
        if (*found) return;
    }
}
static UIView *DY778FindJumpButtonAnyWindow(UIWindow **windowOut) {
    if (windowOut) *windowOut = nil;
    NSMutableArray<UIWindow *> *windows = [NSMutableArray array];
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows)
            if (!window.hidden && window.alpha > 0.01)
                [windows addObject:window];
    }
    if (!windows.count)
        [windows addObjectsFromArray:UIApplication.sharedApplication.windows];
    // key window 同高 level（彈窗）優先。
    [windows sortUsingComparator:^NSComparisonResult(UIWindow *a, UIWindow *b) {
        if (a.isKeyWindow != b.isKeyWindow)
            return a.isKeyWindow ? NSOrderedAscending : NSOrderedDescending;
        if (a.windowLevel != b.windowLevel)
            return a.windowLevel > b.windowLevel ? NSOrderedAscending
                                                 : NSOrderedDescending;
        return NSOrderedSame;
    }];
    for (UIWindow *window in windows) {
        UIView *found = nil;
        NSInteger budget = 20000;
        DY778FindJumpButtonInView(window, &found, &budget);
        if (found && DY778ViewVisibleOnScreen(found, window)) {
            if (windowOut) *windowOut = window;
            return found;
        }
    }
    return nil;
}
// 非巡房时：超级福袋助手开启就每秒兜底扫描。按钮消失满 5 秒重置限额，
// 近似「每间房最多 3 次」。
- (void)standaloneJoinTick {
    @try {
        if (self.state != DY778PatrolIdle) return; // 巡房 tick 已处理
        // 未巡房都自動一鍵轉跳開獎彈窗（1.1-45，真機彈窗喺設定頁
        // 上面、巡房掣係「開始巡房」時都唔撳）。只撳轉跳，唔開巡房；
        // 隔 3 秒重撳防重複派發，彈窗消失即重置。
        {
            // 1.1-47：任何畫面每秒掃綠色一键跳转直播间，唔受巡房/
            // 超級福袋開關限制；直掃所有 window，舊文案掃描做兜底。
            UIWindow *window = nil;
            UIView *popup = DY778FindJumpButtonAnyWindow(&window);
            NSString *context = popup ? @"一键跳转直播间" : nil;
            if (!popup) {
                window = DY778ActiveWindow();
                popup = window ? DY778FindDrawPopupButton(window,
                    self.button, &context) : nil;
            }
            if (popup && popup != self.button) {
                NSTimeInterval now = CACurrentMediaTime();
                if (now - self.lastDrawPopupTapAt >= 3) {
                    self.lastDrawPopupTapAt = now;
                    CGRect frame = [popup convertRect:popup.bounds
                                                toView:window];
                    DY778PatrolLog([NSString stringWithFormat:
                        @"未巡房偵測到開獎彈窗綠色掣（%@ %@ frame=%.0f,%.0f,%.0f,%.0f window=%@），自動撳一鍵轉跳",
                        context ?: @"文案未知",
                        NSStringFromClass(popup.class),
                        frame.origin.x, frame.origin.y,
                        frame.size.width, frame.size.height,
                        NSStringFromClass(window.class)]);
                    BOOL tapped = NO;
                    if ([popup isKindOfClass:UIControl.class]) {
                        [(UIControl *)popup sendActionsForControlEvents:
                            UIControlEventTouchUpInside];
                        tapped = YES;
                    }
                    if (!tapped)
                        tapped = DY778ClickChain(popup, window,
                            @"開獎彈窗一鍵轉跳", 6);
                    DY778PatrolLog([NSString stringWithFormat:
                        @"開獎彈窗一鍵轉跳點擊%@（%@）",
                        tapped ? @"已派發" : @"失敗，3 秒後重試",
                        NSStringFromClass(popup.class)]);
                }
                return;
            }
            self.lastDrawPopupTapAt = 0;
        }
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
// Lynx 卡逐種方法入房（仿直播分頁重試）：真機 1.1-27 四種方法都入唔
// 到房，LynxTouchHandler targets=0 靠真觸摸座標。依次試 accessibility
// 本身 → accessibility 祖先 → 手勢 → sendActions → Lynx觸摸派發，
// 每次等 4 秒驗證入房先試下一種，log 講明邊種方法。回傳點擊有冇
// 派發成功。
- (BOOL)tapCurrentCardAttempt:(NSInteger)attempt window:(UIWindow *)window {
    UIView *card = self.currentCardView;
    if (!card.window && self.currentCardIdentity.length) {
        // Lynx 卡可能已被回收重建，用 label 重新搵返同一張。
        for (UIView *candidate in DY778FindLynxLiveCards(window, self.button))
            if ([(candidate.accessibilityLabel ?: @"")
                    isEqual:self.currentCardIdentity]) {
                card = candidate;
                self.currentCardView = candidate;
                break;
            }
    }
    NSArray<NSString *> *methodNames = @[@"accessibility本身",
        @"accessibility祖先", @"手势", @"sendActions", @"Lynx触摸派发",
        @"系统触摸"];
    NSString *methodName = (attempt >= 1 && attempt <= 6)
        ? methodNames[attempt - 1] : @"未知";
    if (!card.window) {
        DY778PatrolLog([NSString stringWithFormat:
            @"点直播卡片第 %ld/6 次（方法 %@）卡片已不在画面，跳过此方法",
            (long)attempt, methodName]);
        return NO;
    }
    CGRect frame = [card convertRect:card.bounds toView:window];
    DY778PatrolLog([NSString stringWithFormat:
        @"点直播卡片第 %ld/6 次（方法 %@，%@ label=%@ frame=%.0f,%.0f,%.0f,%.0f）",
        (long)attempt, methodName, NSStringFromClass(card.class),
        card.accessibilityLabel ?: @"",
        frame.origin.x, frame.origin.y, frame.size.width, frame.size.height]);
    BOOL tapped = NO;
    switch (attempt) {
        case 1: // accessibilityActivate 卡片元素本身（UILynxView）
            tapped = DY778ClickChainMethod(card, window, @"直播卡片", 1, 1);
            break;
        case 2: // accessibilityActivate 祖先
            tapped = DY778ClickChainMethod(card, window, @"直播卡片", 10, 3);
            break;
        case 3: // 手勢觸發
            tapped = DY778ClickChainMethod(card, window, @"直播卡片", 10, 0);
            break;
        case 4: // sendActions
            tapped = DY778ClickChainMethod(card, window, @"直播卡片", 10, 2);
            break;
        case 5: // Lynx觸摸派發（合成 UITouch 座標派發畀 handler/LynxView）
            tapped = DY778LynxTouchDispatch(card, window);
            break;
        default: // 系統觸摸（IOHIDEvent）
            tapped = DY778SystemTouchDispatch(card, window);
            break;
    }
    DY778PatrolLog([NSString stringWithFormat:
        @"直播卡片第 %ld 次点击%@（方法 %@），等 4 秒验证是否入房",
        (long)attempt, tapped ? @"已派发" : @"派发失败", methodName]);
    return tapped;
}
// 開獎彈窗處理（1.1-42）：回 YES 表示本 tick 已處理/暫停中，
// 唔行正常巡邏狀態機。偵測到彈窗即撳確認傳送並暫停掃房；
// 等福袋/超級福袋結束狀態先自動恢復巡邏（當前房重新偵測）。
- (BOOL)handleDrawPopup:(NSTimeInterval)now {
    UIWindow *window = DY778ActiveWindow();
    if (!window) return self.drawWait;
    NSString *context = nil;
    UIView *popup = DY778FindDrawPopupButton(window, self.button, &context);
    // 未抽中結果彈窗優先關閉（1.1-43）：唔關巡房俾彈窗擋住停喺度。
    NSString *resultContext = nil;
    BOOL hasResult = NO;
    UIView *resultClose = DY778FindDrawResultCloseButton(window, self.button,
        &resultContext, &hasResult);
    if (hasResult && now < self.drawResultSuppressUntil) {
        // 兜底強制恢復後冷卻 60 秒，唔好即刻又暫停；巡房照行，
        // 冷卻完彈窗仲喺度先再試關閉。
        hasResult = NO;
    }
    if (hasResult) {
        if (self.drawResultSeenSince <= 0) {
            self.drawResultSeenSince = now;
            self.drawResultCloseTapCount = 0;
            self.lastDrawResultCloseTapAt = 0;
            if (!self.drawWait) {
                // 掃房途中直接彈結果（未經傳送暫停）都入暫停，關完恢復。
                self.drawWait = YES;
                self.drawWaitSince = now;
                self.drawSawActive = YES;
                self.drawWaitLoggedAt = now;
            }
            DY778PatrolLog([NSString stringWithFormat:
                @"偵測到抽獎結果彈窗（%@），自動撳×關閉後恢復掃房",
                resultContext ?: @"文案未知"]);
            [self setStatus:@"抽獎結果彈窗，關閉中"];
        }
        if (resultClose && self.drawResultCloseTapCount < 5 &&
            now - self.lastDrawResultCloseTapAt >= 2) {
            self.drawResultCloseTapCount++;
            self.lastDrawResultCloseTapAt = now;
            BOOL tapped = DY778ClickChain(resultClose, window,
                @"未抽中彈窗關閉", 6);
            DY778PatrolLog([NSString stringWithFormat:
                @"第 %ld/5 次撳未抽中彈窗關閉掣（%@）",
                (long)self.drawResultCloseTapCount,
                tapped ? @"已派發" : @"派發失敗"]);
            return YES;
        }
        // 撳極唔走/搵唔到關閉掣：等 15 秒兜底強制恢復，唔好停死。
        if (now - self.drawResultSeenSince < 15) return YES;
        DY778PatrolLog(@"未抽中彈窗關唔甩，15 秒兜底強制恢復掃房");
        self.drawResultSuppressUntil = now + 60;
        // 跌落下面恢復邏輯（drawWait 已開，ended/timedOut 強制成立）。
    } else if (self.drawResultSeenSince > 0) {
        // 結果彈窗已消失（關閉成功）：-1 做已關閉標記，即刻恢復。
        DY778PatrolLog(@"未抽中彈窗已關閉，自動恢復掃房");
        self.drawResultSeenSince = -1;
        self.drawResultCloseTapCount = 0;
        self.lastDrawResultCloseTapAt = 0;
        if (self.drawWait) {
            // 扮成已結束，跌落下面恢復邏輯即刻恢復。
            self.drawWaitSince = now - 10;
            self.drawSawActive = YES;
        }
    }
    if (!self.drawWait) {
        if (!popup) return NO;
        self.drawWait = YES;
        self.drawWaitSince = now;
        self.drawSawActive = NO;
        self.drawWaitLoggedAt = now;
        self.drawPopupTapCount = 1;
        self.lastDrawPopupTapAt = now;
        BOOL tapped = DY778ClickChain(popup, window, @"開獎彈窗確認", 6);
        DY778PatrolLog([NSString stringWithFormat:
            @"偵測到福袋開獎彈窗（%@），%@確認傳送，暫停掃房等開獎",
            context ?: @"文案未知", tapped ? @"已撳" : @"撳唔郁，會重試"]);
        [self setStatus:@"開獎彈窗傳送中，暫停掃房"];
        DY778Toast(@"福袋就開獎，傳送過去等開獎");
        return YES;
    }
    // 暫停中：彈窗仲喺度就隔 3 秒重撳，最多 3 次。
    if (popup && self.drawPopupTapCount < 3 &&
        now - self.lastDrawPopupTapAt >= 3) {
        self.drawPopupTapCount++;
        self.lastDrawPopupTapAt = now;
        BOOL tapped = DY778ClickChain(popup, window, @"開獎彈窗確認", 6);
        DY778PatrolLog([NSString stringWithFormat:
            @"開獎彈窗仲喺度，第 %ld/3 次撳確認（%@）",
            (long)self.drawPopupTapCount, tapped ? @"已派發" : @"派發失敗"]);
    }
    NSString *lucky = DY778LuckyStatusSummary() ?: @"";
    NSString *superLucky = DY778SuperLuckyStatusSummary() ?: @"";
    BOOL active = [lucky containsString:@"等待开奖"] ||
        [lucky containsString:@"已参与"] ||
        [superLucky containsString:@"超级福袋已参与"] ||
        [superLucky containsString:@"发现超级福袋"];
    if (active) self.drawSawActive = YES;
    BOOL ended = [lucky containsString:@"本场已结束"] ||
        [lucky containsString:@"本场已处理"] ||
        [superLucky containsString:@"超级福袋已结束"];
    NSTimeInterval waited = now - self.drawWaitSince;
    // 恢復條件：見到結束狀態；或見過進行中之後狀態消失（開獎完成
    // 助手重置）；或等太耐兜底（未見進行中 90 秒、進行中 20 分鐘）。
    BOOL statusCleared = self.drawSawActive && !popup && waited >= 10 &&
        (!active || self.drawResultSeenSince < 0);
    BOOL timedOut = self.drawSawActive ? waited >= 1200 : waited >= 90;
    // 結果彈窗兜底（1.1-43）：見到未抽中超過 15 秒關唔甩，強制恢復；
    // 彈窗啱啱關閉（drawResultSeenSince 已清、waited 人為拉到 10 秒）
    // 且狀態唔再進行中都即刻恢復。
    if (self.drawResultSeenSince > 0 &&
        now - self.drawResultSeenSince >= 15) timedOut = YES;
    if (!(ended && waited >= 3) && !statusCleared && !timedOut) {
        if (now - self.drawWaitLoggedAt >= 15) {
            self.drawWaitLoggedAt = now;
            DY778PatrolLog([NSString stringWithFormat:
                @"暫停掃房等開獎：已等 %.0f 秒（普通：%@；超級：%@）",
                waited, lucky.length ? lucky : @"未知",
                superLucky.length ? superLucky : @"未知"]);
        }
        return YES;
    }
    DY778PatrolLog([NSString stringWithFormat:
        @"開獎%@，自動恢復掃房（等咗 %.0f 秒，普通：%@；超級：%@）",
        ended ? @"已結束" : timedOut ? @"等太耐兜底恢復" : @"已完成",
        waited, lucky.length ? lucky : @"未知",
        superLucky.length ? superLucky : @"未知"]);
    self.drawWait = NO;
    self.drawingWaitSince = 0;
    self.drawingSuppressUntil = 0;
    self.drawPopupTapCount = 0;
    self.drawSawActive = NO;
    self.drawResultCloseTapCount = 0;
    self.lastDrawResultCloseTapAt = 0;
    self.drawResultSeenSince = 0;
    self.luckySeen = NO;
    self.superSeen = NO;
    self.joinTapCount = 0;
    self.joinButtonSeenAt = 0;
    self.lastJoinTapAt = 0;
    [self resetManualJoin];
    self.roomNoLuckyLogged = NO;
    self.roomExitMissTicks = 0;
    self.roomFilterLogKey = nil;
    self.roomStayReason = nil;
    self.roomStayLoggedAt = 0;
    self.participatedSince = 0;
    self.anchorBeforeSwipe = nil;
    self.sameAnchorTicks = 0;
    self.currentRoomAnchor = nil;
    if (DY778FindExitLiveButton(window, self.button)) {
        // 傳送到直播間：以入房巡邏繼續（當前房重新偵測，之後上拉）。
        self.inRoomMode = YES;
        self.state = DY778PatrolInRoom;
        self.roomSince = now;
        self.stateSince = now;
        [self setStatus:@"入房巡邏中"];
    } else {
        self.state = DY778PatrolPick;
        self.stateSince = now;
        [self setStatus:@"巡房中"];
    }
    DY778Toast(@"開獎完成，自動恢復掃房");
    return YES;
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
    // 開獎彈窗優先：彈窗出現即傳送暫停，開獎結束自動恢復（1.1-42）。
    if (self.state != DY778PatrolIdle && [self handleDrawPopup:now]) return;
    switch (self.state) {
        case DY778PatrolIdle: return;
        case DY778PatrolSearchOpen:
        case DY778PatrolSearchFill:
        case DY778PatrolSearchLiveTab:
            [self searchTick:now];
            return;
        case DY778PatrolPick: {
            UIWindow *window = DY778ActiveWindow();
            if (!window) { [self stopWithReason:@"找不到当前窗口"]; return; }
            if (!self.listView.window) {
                // 列表 view 可能已重建，重新搵；搵唔到先停。
                self.listView = DY778LargestList(window);
                if (!self.listView) {
                    [self stopWithReason:@"列表页已离开"];
                    return;
                }
            }
            // 優先 Lynx 直播卡片（真機：列表係 LynxView，冇標準 cell
            // delegate）：label 含头像/直播中嘅 UILynxView，向上搵
            // tap 手勢祖先觸發入房，label 去重。
            NSArray<UIView *> *cards =
                DY778FindLynxLiveCards(window, self.button);
            for (UIView *card in cards) {
                NSString *identity = card.accessibilityLabel ?: @"";
                if (!identity.length ||
                    [self.visited containsObject:identity]) continue;
                [self.visited addObject:identity];
                self.luckySeen = NO;
                self.superSeen = NO;
                self.joinTapCount = 0;
                self.joinButtonSeenAt = 0;
                self.lastJoinTapAt = 0;
                [self resetManualJoin];
                self.currentCardView = card;
                self.currentCardIdentity = identity;
                self.currentIsLynxCard = YES;
                self.cardTapAttempt = 1;
                DY778PatrolLog([NSString stringWithFormat:
                    @"进入第 %ld 间（Lynx 卡片）：%@",
                    (long)(self.roomsVisited + 1),
                    [identity substringToIndex:MIN(identity.length, 40)]]);
                // 第 1 種方法 accessibility 本身；派發失敗都入 Entering
                // 試埋其餘方法，唔好即刻跳過成間房。
                BOOL tapped = [self tapCurrentCardAttempt:1 window:window];
                self.roomsVisited++;
                self.state = DY778PatrolEntering;
                // 派發失敗唔使等足 4 秒，下個 tick 試下一種方法。
                self.stateSince = tapped ? now : now - 4;
                return;
            }
            if (cards.count) {
                // 可見 Lynx 卡都入過：上拉加載更多。
                [self scrollForMore:now];
                return;
            }
            // 冇 Lynx 卡：標準 cell 兜底（跳過 Lynx 容器 cell 同全屏 cell）。
            for (UIView *cell in self.visibleCells) {
                NSString *cellClass = NSStringFromClass(cell.class);
                if ([cellClass containsString:@"Lynx"] ||
                    [cellClass containsString:@"Cachalot"] ||
                    cell.bounds.size.height > window.bounds.size.height * 0.8)
                    continue;
                NSString *identity = DY778CellIdentity(cell);
                if ([self.visited containsObject:identity]) continue;
                [self.visited addObject:identity];
                self.luckySeen = NO;
                self.superSeen = NO;
                self.joinTapCount = 0;
                self.joinButtonSeenAt = 0;
                self.lastJoinTapAt = 0;
                [self resetManualJoin];
                self.currentCardView = cell;
                self.currentCardIdentity = identity;
                self.currentIsLynxCard = NO;
                self.cardTapAttempt = 1;
                DY778PatrolLog([NSString stringWithFormat:@"进入第 %ld 间：%@",
                    (long)(self.roomsVisited + 1),
                    [identity substringToIndex:MIN(identity.length, 40)]]);
                if (!DY778TapCell(self.listView, cell)) {
                    DY778PatrolLog(@"点击卡片失败，跳过");
                    continue;
                }
                self.roomsVisited++;
                self.state = DY778PatrolEntering;
                self.stateSince = now;
                return;
            }
            // 可見卡片都進過（或卡片未載入）：上拉加載更多。
            [self scrollForMore:now];
            return;
        }
        case DY778PatrolScrolling:
            if (now - self.stateSince >= 2.5) { self.state = DY778PatrolPick; self.stateSince = now; }
            return;
        case DY778PatrolEntering: {
            UIViewController *top = DY778TopController();
            [self recordCurrentRoomAnchor:now];
            // 上拉後主播名連續 3 秒唔變 = 到盡頭/上拉無效，循環返去。
            if (self.inRoomMode && self.anchorBeforeSwipe.length &&
                now >= self.roomSince && self.currentRoomAnchor.length) {
                if ([self.currentRoomAnchor isEqual:self.anchorBeforeSwipe]) {
                    if (++self.sameAnchorTicks >= 3) {
                        [self cycleToStart:now
                            reason:[NSString stringWithFormat:
                                @"上拉後仍係 %@", self.currentRoomAnchor]];
                        return;
                    }
                } else {
                    self.anchorBeforeSwipe = nil;
                    self.sameAnchorTicks = 0;
                }
            }
            NSString *lucky = DY778LuckyStatusSummary();
            NSString *superLucky = DY778SuperLuckyStatusSummary();
            BOOL joinPresent = NO;
            if (![superLucky containsString:@"超级福袋已跳过"]) {
                NSInteger joinCount = self.joinTapCount;
                NSTimeInterval joinLast = self.lastJoinTapAt;
                [self scanJoinButtonWithCount:&joinCount lastTap:&joinLast present:&joinPresent];
                self.joinTapCount = joinCount;
                self.lastJoinTapAt = joinLast;
                if (joinPresent) self.superSeen = YES;
            }
            BOOL inRoom = joinPresent || (top && top != self.listController) ||
                (lucky.length && ![lucky isEqual:@"等待进入直播间"] && ![lucky isEqual:@"未开启"]) ||
                (superLucky.length && ![superLucky isEqual:@"等待超级福袋活动"] && ![superLucky isEqual:@"未开启"]);
            if (inRoom) {
                self.state = DY778PatrolInRoom;
                self.roomSince = now;
                self.stateSince = now;
                return;
            }
            // 點擊無反應：每種方法等 4 秒驗證入房。Lynx 卡依次試
            // accessibility 本身 → 祖先 → 手勢 → sendActions →
            // Lynx觸摸派發（共 5 種）；標準 cell 再點一次。
            // 五種都入唔到先換下一張。
            NSInteger maxAttempts = self.currentIsLynxCard ? 6 : 2;
            if (self.cardTapAttempt < maxAttempts &&
                now - self.stateSince >= 4 && self.listView.window) {
                UIWindow *window = DY778ActiveWindow();
                self.cardTapAttempt++;
                BOOL tapped = NO;
                if (self.currentIsLynxCard && window) {
                    tapped = [self tapCurrentCardAttempt:self.cardTapAttempt
                                                  window:window];
                } else if (!self.currentIsLynxCard && self.currentCardView) {
                    DY778PatrolLog(@"点击卡片无反应，再点一次卡片");
                    tapped = DY778TapCell(self.listView, self.currentCardView);
                }
                // 派發成功等 4 秒驗證；派發失敗下個 tick 試下一種。
                self.stateSince = tapped ? now : now - 4;
                return;
            }
            if (self.cardTapAttempt >= maxAttempts &&
                now - self.stateSince >= 4) {
                DY778PatrolLog(self.currentIsLynxCard
                    ? @"入房超时（6 种方法都试过），继续下一间"
                    : @"入房超时，继续下一间");
                self.currentCardView = nil;
                self.currentCardIdentity = nil;
                self.cardTapAttempt = 0;
                self.state = DY778PatrolPick;
                self.stateSince = now;
            }
            return;
        }
        case DY778PatrolInRoom: {
            if (self.inRoomMode) {
                UIWindow *window = DY778ActiveWindow();
                if (!window ||
                    !DY778FindExitLiveButton(window, self.button)) {
                    // 上拉後可能停喺直播預覽（無功能鍵/無退出直播，
                    // 用戶截圖 2026-12-27）：唔當離開停止，自動點
                    // 畫面中央入房，等功能框出現先繼續；30 秒入唔到
                    // 先停止，避免真離開時無限等。
                    self.roomExitMissTicks++;
                    if (self.previewSince <= 0) {
                        self.previewSince = now;
                        self.previewTapCount = 0;
                        self.lastPreviewTapAt = 0;
                        DY778PatrolLog(@"偵測到直播預覽（無退出直播/功能框），唔當離開，自動點入房");
                        [self setStatus:@"直播預覽，自動點入房中"];
                    }
                    if (now - self.previewSince >= 30) {
                        DY778PatrolLog(@"直播預覽 30 秒未入到房，停止巡房");
                        [self stopWithReason:@"直播預覽未入到房"];
                        return;
                    }
                    if (window && now - self.lastPreviewTapAt >= 3) {
                        self.lastPreviewTapAt = now;
                        self.previewTapCount++;
                        CGPoint point = CGPointMake(
                            window.bounds.size.width * 0.5,
                            window.bounds.size.height * 0.45);
                        UIView *hit = [window hitTest:point withEvent:nil];
                        BOOL tapped = NO;
                        if (hit && hit != self.button &&
                            ![NSStringFromClass(hit.class) hasPrefix:@"DY778"])
                            tapped = DY778ClickChain(hit, window,
                                @"直播預覽點入房", 10);
                        DY778PatrolLog([NSString stringWithFormat:
                            @"直播預覽自動點入房第 %ld 次（hit=%@，派發%@），等功能框出現",
                            (long)self.previewTapCount,
                            hit ? NSStringFromClass(hit.class) : @"無",
                            tapped ? @"成功" : @"失敗"]);
                    }
                    return;
                } else {
                    if (self.previewSince > 0) {
                        DY778PatrolLog([NSString stringWithFormat:
                            @"已由直播預覽入房（功能框出現，等咗 %.0f 秒、點咗 %ld 次），繼續巡房",
                            now - self.previewSince,
                            (long)self.previewTapCount]);
                        self.previewSince = 0;
                        self.previewTapCount = 0;
                        self.lastPreviewTapAt = 0;
                        // 入房後重新計停留，免預覽時間食咗偵測窗。
                        self.roomSince = now + 1;
                        self.roomNoLuckyLogged = NO;
                    }
                    self.roomExitMissTicks = 0;
                }
            }
            NSString *lucky = DY778LuckyStatusSummary();
            NSString *superLucky = DY778SuperLuckyStatusSummary();
            BOOL superSkippedEarly = [superLucky containsString:@"超级福袋已跳过"];
            // 入房巡邏關聯黑白名單/價值/剩餘時間上下限/卡時間（1.1-40）：
            // 偵測到福袋即用 DY778LuckyFilterEvaluate 評估，唔符合即上拉
            // 換房唔等 10 秒；卡時間等待（waitSeconds>0）就留低等時機；
            // 已參與等開獎唔受篩選影響。一邊唔符合但另一邊符合/等緊，
            // 留低等符合嗰邊，唔好白白走咗。
            BOOL filterLeave = NO;
            BOOL superFilterBlocked = NO;
            BOOL normalImmediatePass = NO;
            BOOL superImmediatePass = NO;
            double normalRemaining = -999;
            double superRemaining = -999;
            NSString *filterWaitReason = nil;
            // 上拉後 2 秒轉場（roomSince 未到）唔評估，免上一間資料未清就誤跳。
            if (self.inRoomMode && now >= self.roomSince) {
                BOOL normalPartEarly = [lucky containsString:@"已参与"] ||
                    [lucky containsString:@"等待开奖"] ||
                    [lucky containsString:@"参与成功"] ||
                    [lucky containsString:@"报名成功"];
                BOOL superPartEarly = [superLucky containsString:@"超级福袋已参与"];
                BOOL normalEndedEarly = [lucky containsString:@"本场已结束"] ||
                    [lucky containsString:@"本场已处理"];
                BOOL superEndedEarly = [superLucky containsString:@"超级福袋已结束"];
                NSMutableArray<NSString *> *rejected = [NSMutableArray array];
                BOOL passSide = NO;
                NSDictionary *normalInfo = DY778LuckyFilterInfo();
                if (normalInfo) {
                    normalRemaining = [normalInfo[@"remaining"] doubleValue];
                    self.luckySeen = YES;
                    if (!normalPartEarly && !normalEndedEarly) {
                        NSDictionary *filter = DY778LuckyFilterEvaluate(
                            normalInfo[@"title"], normalInfo[@"anchor"],
                            [normalInfo[@"remaining"] doubleValue],
                            [normalInfo[@"total"] doubleValue]);
                        if ([filter[@"pass"] boolValue]) {
                            passSide = YES;
                            normalImmediatePass = YES;
                        } else if ([filter[@"waitSeconds"] doubleValue] > 0) {
                            passSide = YES;
                            filterWaitReason = [NSString stringWithFormat:
                                @"普通福袋%@", filter[@"reasonText"] ?: @"卡時間等待"];
                        } else {
                            [rejected addObject:[NSString stringWithFormat:
                                @"普通福袋%@（%@）", filter[@"reasonText"] ?: @"篩選唔符合",
                                normalInfo[@"title"] ?: @""]];
                        }
                    }
                } else if ([lucky containsString:@"筛选跳过"] && !normalPartEarly) {
                    self.luckySeen = YES;
                    [rejected addObject:[NSString stringWithFormat:@"普通福袋%@", lucky]];
                }
                NSDictionary *superInfo = DY778SuperLuckyFilterInfo();
                if (superInfo) {
                    superRemaining = [superInfo[@"remaining"] doubleValue];
                    self.superSeen = YES;
                    if (!superPartEarly && !superEndedEarly) {
                        NSDictionary *filter = DY778LuckyFilterEvaluate(
                            superInfo[@"title"], superInfo[@"anchor"],
                            [superInfo[@"remaining"] doubleValue],
                            [superInfo[@"total"] doubleValue]);
                        if ([filter[@"pass"] boolValue]) {
                            passSide = YES;
                            superImmediatePass = YES;
                        } else if ([filter[@"waitSeconds"] doubleValue] > 0) {
                            passSide = YES;
                            superFilterBlocked = YES;
                            filterWaitReason = [NSString stringWithFormat:
                                @"超級福袋%@", filter[@"reasonText"] ?: @"卡時間等待"];
                        } else {
                            superFilterBlocked = YES;
                            [rejected addObject:[NSString stringWithFormat:
                                @"超級福袋%@（%@）", filter[@"reasonText"] ?: @"篩選唔符合",
                                superInfo[@"title"] ?: @""]];
                        }
                    }
                } else if (superSkippedEarly && !superPartEarly &&
                    ([superLucky containsString:@"筛选"] ||
                     [superLucky containsString:@"黑名单"] ||
                     [superLucky containsString:@"白名单"] ||
                     [superLucky containsString:@"价值"] ||
                     [superLucky containsString:@"剩余"] ||
                     [superLucky containsString:@"上限"] ||
                     [superLucky containsString:@"下限"])) {
                    self.superSeen = YES;
                    superFilterBlocked = YES;
                    [rejected addObject:superLucky];
                }
                BOOL participatedEarly = normalPartEarly || superPartEarly;
                filterLeave = rejected.count > 0 && !participatedEarly && !passSide;
                NSString *logKey = rejected.count
                    ? [rejected componentsJoinedByString:@"；"] : filterWaitReason;
                if (logKey.length && ![logKey isEqual:self.roomFilterLogKey]) {
                    self.roomFilterLogKey = logKey;
                    DY778PatrolLog(filterLeave
                        ? [NSString stringWithFormat:@"篩選唔符合，即刻上拉換房：%@", logKey]
                        : rejected.count
                        ? [NSString stringWithFormat:@"一邊篩選唔符合但另一邊符合/等緊，留低：%@", logKey]
                        : [NSString stringWithFormat:@"%@，留低等參與時機", logKey]);
                }
            }
            BOOL joinPresent = NO;
            if ((!superSkippedEarly && !superFilterBlocked) ||
                normalImmediatePass || superImmediatePass) {
                NSInteger joinCount = self.joinTapCount;
                NSTimeInterval joinLast = self.lastJoinTapAt;
                [self scanJoinButtonWithCount:&joinCount lastTap:&joinLast present:&joinPresent];
                self.joinTapCount = joinCount;
                self.lastJoinTapAt = joinLast;
                if (joinPresent && !self.superSeen) {
                    self.superSeen = YES;
                    DY778PatrolLog(@"本房有一键参与按钮（超级福袋面板），停留等待参与");
                }
            }
            // 手動開面板參與（1.1-51）：接口停用，巡房自己點入口。
            // 篩選唔符合/兩邊都跳過就唔開面板；已參與唔再開。
            {
                BOOL manualBlocked = filterLeave ||
                    (filterWaitReason.length && !normalImmediatePass &&
                     !superImmediatePass) ||
                    (([lucky containsString:@"筛选跳过"] ||
                      [lucky containsString:@"本场已跳过"]) &&
                     (superSkippedEarly || !DY778SuperLuckyFilterInfo())) ||
                    (superSkippedEarly && !DY778LuckyFilterInfo());
                BOOL manualParticipated =
                    [lucky containsString:@"已参与"] ||
                    [lucky containsString:@"等待开奖"] ||
                    [superLucky containsString:@"超级福袋已参与"];
                if (now >= self.roomSince)
                    [self manualJoinTick:now joinPresent:joinPresent
                                 blocked:manualBlocked
                            participated:manualParticipated
                                   lucky:lucky superLucky:superLucky];
            }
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
                (self.joinTapCount > 0 && !joinPresent && !superSkippedEarly);
            BOOL normalSkipped = [lucky containsString:@"筛选跳过"] ||
                [lucky containsString:@"本场已跳过"];
            BOOL superSkipped = superSkippedEarly;
            // 已參與即算本房完成（1.1-45）：參與後等換房間隔就上拉，
            // 唔等開獎，靠開獎彈窗一鍵轉跳返去。停留秒數只管冇福袋/
            // 未參與時等幾耐，唔再因為設 10 秒就留低等開獎。
            BOOL normalEnded = [lucky containsString:@"本场已结束"] ||
                [lucky containsString:@"本场已处理"];
            BOOL superEnded = [superLucky containsString:@"超级福袋已结束"];
            BOOL normalParticipated = !normalEnded &&
                ([lucky containsString:@"已参与"] ||
                 [lucky containsString:@"等待开奖"] ||
                 [lucky containsString:@"参与成功"] ||
                 [lucky containsString:@"报名成功"]);
            // 一鍵參與撳咗且按鈕消失又未結束：當已參與等開獎，唔當完成。
            BOOL superParticipated = !superEnded &&
                ([superLucky containsString:@"超级福袋已参与"] ||
                 (self.joinTapCount > 0 && !joinPresent && !superSkippedEarly));
            if (self.inRoomMode && normalParticipated && !self.luckySeen) {
                self.luckySeen = YES;
                DY778PatrolLog([NSString stringWithFormat:
                    @"本房普通福袋已參與（%@），等換房間隔後上拉", lucky]);
            }
            if (self.inRoomMode && superParticipated && !self.superSeen) {
                self.superSeen = YES;
                DY778PatrolLog([NSString stringWithFormat:
                    @"本房超級福袋已參與（%@），等換房間隔後上拉", superLucky]);
            }
            // 筛选跳过即视为本房已见该福袋，避免首次观察已是跳过时
            // seenAny 为假、要等足停留秒数先走。
            if (normalSkipped) self.luckySeen = YES;
            if (superSkipped) self.superSeen = YES;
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
            if (stay < 1) stay = 10;
            if (stay > 300) stay = 300;
            // 入房巡邏保留自訂停留秒數（預設 10；設 2 秒即快速掃房，
            // 參與完唔等開獎，靠抖音開獎彈窗返去）。

            NSTimeInterval elapsed = now - self.roomSince;
            BOOL seenAny = self.luckySeen || self.superSeen ||
                self.manualEntrySeenAt > 0 || joinPresent;
            if (self.inRoomMode && !seenAny &&
                !self.roomNoLuckyLogged) {
                self.roomNoLuckyLogged = YES;
                DY778PatrolLog([NSString stringWithFormat:
                    @"本房暫未偵測到福袋/超級福袋，等%.0f秒再查，仲冇就上拉下一間",
                    DY778Number(@"luckyFilter.staySeconds") >= 1
                        ? MIN(DY778Number(@"luckyFilter.staySeconds"), 300) : 10]);
            }
            BOOL allDone = (!self.luckySeen || normalDone) && (!self.superSeen || superDone);
            // 入房模式完成定義（1.1-45）：已參與即完成，唔等開獎；
            // 一邊已參與、另一邊已見但未完成就等另一邊。
            BOOL normalDoneInRoom = normalEnded || normalSkipped ||
                normalParticipated;
            BOOL superDoneInRoom = superEnded || superSkipped ||
                superParticipated;
            // 首次偵測到已參與起計，夠換房間隔（switchInterval，
            // 用戶設 2 秒）先上拉；間隔未到唔走，log 講明。
            double switchInterval = DY778Number(@"luckyFilter.switchInterval");
            if (switchInterval < 0) switchInterval = 0;
            if (switchInterval > 30) switchInterval = 30;
            // 參與後等確認先切房（1.1-50）：最少等
            // DY778ParticipatedConfirmSeconds 秒，唔即刻上拉，
            // 免參與未確認就切走、連續太快打唔開下一間。
            if (self.inRoomMode &&
                switchInterval < DY778ParticipatedConfirmSeconds)
                switchInterval = DY778ParticipatedConfirmSeconds;
            BOOL anyParticipated = normalParticipated || superParticipated ||
                self.manualJoined;
            // 上拉轉場（roomSince 未到）狀態可能仲係上一間，唔起計、
            // 唔豁免停留，免即刻再上拉跳過新房。
            BOOL roomReady = !self.inRoomMode || now >= self.roomSince;
            if (self.inRoomMode && roomReady && anyParticipated &&
                self.participatedSince <= 0) {
                self.participatedSince = now;
                DY778PatrolLog([NSString stringWithFormat:
                    @"本房已參與，等確認 %.0f 秒後先上拉下一間（唔等開獎、唔即刻切房）",
                    switchInterval]);
            }
            BOOL participatedIntervalDone = !anyParticipated ||
                self.participatedSince <= 0 ||
                now - self.participatedSince >= switchInterval;
            // 手動流程完成/放棄（1.1-51）都當本房完成，唔等接口狀態。
            BOOL allDoneInRoom = ((self.manualDone &&
                    !joinPresent) ||
                ((!self.luckySeen || normalDoneInRoom) &&
                 (!self.superSeen || superDoneInRoom))) &&
                participatedIntervalDone;
            if (self.inRoomMode) allDone = allDoneInRoom;
            // 面板开着（一键参与按钮在屏）不返回，等任务达成/已参与；
            // 180 秒上限兜底，避免面板不关时无限停留。已參與唔等開獎，
            // 夠換房間隔就走，唔需要 20 分鐘等開獎上限。
            BOOL joinExhausted = self.joinTapCount >= 3 &&
                (now - self.lastJoinTapAt) >= 15;
            double hardCap = MAX(stay, 180);
            // 任一边筛选跳过且已见的福袋都完成：面板开着也离开换下一间，
            // 不等一键参与按钮消失（跳过时也不会再点它）。
            BOOL skippedLeave = seenAny && allDone && (normalSkipped || superSkipped);
            BOOL shouldLeave = filterLeave || skippedLeave ||
                (((seenAny && allDone) || (!seenAny && elapsed >= stay)) &&
                !joinPresent) || joinExhausted || elapsed >= hardCap;
            // 入房模式每間最少停自訂秒數先再查/上拉（冇福袋/未參與時）；
            // 篩選唔符合即刻換房（filterLeave 豁免）；已參與而且夠換房
            // 間隔都豁免最少停留——停留設 10 秒、間隔設 2 秒就參與後
            // 2 秒上拉，唔使等滿 10 秒更加唔等開獎（1.1-45）。
            BOOL participatedLeave = self.inRoomMode && roomReady &&
                anyParticipated && allDoneInRoom && participatedIntervalDone;
            if (self.inRoomMode && elapsed < stay && !filterLeave &&
                !participatedLeave) shouldLeave = NO;
            // 本房開獎中暫停換房（1.1-46）：倒計時 0/開獎中/即將開獎
            // 未開完唔上拉，等結果彈窗（handleDrawPopup 關閉恢復）或
            // 狀態結束先走；文案殘留唔消失就 90 秒兜底放行，唔停死。
            NSString *drawingContext = nil;
            BOOL drawingEnded = (normalEnded || superEnded) &&
                !normalParticipated && !superParticipated;
            if (!drawingEnded && now >= self.drawingSuppressUntil) {
                if (!self.inRoomMode) {
                    NSDictionary *normalInfo = DY778LuckyFilterInfo();
                    NSDictionary *superInfo = DY778SuperLuckyFilterInfo();
                    if (normalInfo)
                        normalRemaining = [normalInfo[@"remaining"] doubleValue];
                    if (superInfo)
                        superRemaining = [superInfo[@"remaining"] doubleValue];
                }
                drawingContext = DY778DrawingContext(
                    DY778ActiveWindow(), lucky, superLucky,
                    normalRemaining, superRemaining);
            }
            if (drawingContext.length) {
                if (self.drawingWaitSince <= 0) {
                    self.drawingWaitSince = now;
                    DY778PatrolLog([NSString stringWithFormat:
                        @"偵測到福袋開獎中（%@），暫停換房等開獎結束（普通：%@；超級：%@）",
                        drawingContext, lucky ?: @"未知",
                        superLucky ?: @"未知"]);
                    [self setStatus:@"福袋開獎中，暫停換房"];
                }
                if (now - self.drawingWaitSince >= 90) {
                    DY778PatrolLog(@"開獎中文案等咗 90 秒未消失，兜底放行換房");
                    self.drawingWaitSince = 0;
                    self.drawingSuppressUntil = now + 60;
                    drawingContext = nil;
                } else {
                    shouldLeave = NO;
                }
            } else if (self.drawingWaitSince > 0) {
                DY778PatrolLog([NSString stringWithFormat:
                    @"開獎已結束/開獎中文案消失，恢復換房（等咗 %.0f 秒，普通：%@；超級：%@）",
                    now - self.drawingWaitSince, lucky ?: @"未知",
                    superLucky ?: @"未知"]);
                self.drawingWaitSince = 0;
            }
            if (self.inRoomMode && !shouldLeave) {
                NSInteger remainNormal = DY778PatrolRemainingSeconds(lucky);
                NSInteger remainSuper = DY778PatrolRemainingSeconds(superLucky);
                NSInteger remain = MAX(remainNormal, remainSuper);
                NSString *reason = drawingContext.length ?
                    @"福袋開獎中，等開獎結束/結果彈窗先上拉" :
                    anyParticipated && !participatedIntervalDone ?
                    [NSString stringWithFormat:@"已參與，等換房間隔%.0f秒後上拉", switchInterval] :
                    filterWaitReason.length ? filterWaitReason :
                    elapsed < stay ? [NSString stringWithFormat:@"未滿最少停留%.0f秒", stay] :
                    joinPresent ? @"一鍵參與面板開著，等參與" :
                    self.manualEntrySeenAt > 0 && !self.manualDone ?
                    @"手動參與：等開福袋面板/點參與" :
                    !seenAny ? [NSString stringWithFormat:@"未偵測到福袋，等滿%.0f秒再查", stay] :
                    @"有福袋未完成，等參與/結束";
                if (![reason isEqual:self.roomStayReason] ||
                    now - self.roomStayLoggedAt >= 15) {
                    self.roomStayReason = reason;
                    self.roomStayLoggedAt = now;
                    DY778PatrolLog([NSString stringWithFormat:
                        @"本房停留：%@；已停 %.0f 秒；福袋剩餘%@（普通：%@；超級：%@）",
                        reason, MAX(elapsed, 0),
                        remain >= 0 ? [NSString stringWithFormat:@"約 %ld 秒", (long)remain]
                                    : @"未知",
                        lucky ?: @"未知", superLucky ?: @"未知"]);
                }
            }
            if (shouldLeave) {
                if (self.inRoomMode) {
                    // 入房巡邏：唔返列表，上拉刷下一間繼續偵測。
                    DY778PatrolLog([NSString stringWithFormat:
                        @"本房完成/冇福袋（普通：%@；超级：%@），上拉刷下一間",
                        lucky ?: @"未知", superLucky ?: @"未知"]);
                    UIWindow *window = DY778ActiveWindow();
                    self.anchorBeforeSwipe = self.currentRoomAnchor;
                    self.sameAnchorTicks = 0;
                    if (!DY778SwipeUpInRoom(window, self.button)) {
                        [self cycleToStart:now reason:@"上拉唔到新房"];
                        return;
                    }
                    self.roomsVisited++;
                    self.luckySeen = NO;
                    self.superSeen = NO;
                    self.joinTapCount = 0;
                    self.joinButtonSeenAt = 0;
                    self.lastJoinTapAt = 0;
                    [self resetManualJoin];
                    self.roomNoLuckyLogged = NO;
                    self.roomExitMissTicks = 0;
                    self.previewSince = 0;
                    self.previewTapCount = 0;
                    self.lastPreviewTapAt = 0;
                    self.roomFilterLogKey = nil;
                    self.roomStayReason = nil;
                    self.roomStayLoggedAt = 0;
                    self.participatedSince = 0;
                    self.drawingWaitSince = 0;
                    self.drawingSuppressUntil = 0;
                    // 畀 2 秒轉場，之後先開始計 10 秒偵測窗。
                    self.roomSince = now + 2;
                    self.stateSince = now;
                    DY778PatrolLog([NSString stringWithFormat:
                        @"已上拉，巡邏第 %ld 間",
                        (long)self.roomsVisited]);
                } else {
                    DY778PatrolLog([NSString stringWithFormat:@"离开本房（普通：%@；超级：%@）",
                        lucky ?: @"未知", superLucky ?: @"未知"]);
                    [self goBack];
                }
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
    if (top && top == self.listController) return YES; // 已返列表，唔好再撳
    UIWindow *window = DY778ActiveWindow();
    // 優先手勢觸發「退出直播」（真機 IESLiveLayoutPlaceholderView）。
    if (window) {
        UIView *exitButton = DY778FindExitLiveButton(window, self.button);
        if (exitButton &&
            DY778FireTapGesturesUpwards(exitButton, window, @"退出直播", 4))
            return YES;
    }
    UINavigationController *nav = top.navigationController;
    if (nav && nav.viewControllers.count > 1 && top != self.listController) {
        [nav popViewControllerAnimated:YES];
        return YES;
    }
    if (top.presentingViewController && top != self.listController) {
        [top dismissViewControllerAnimated:YES completion:nil];
        return YES;
    }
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

void DY778RoomPatrolToggleUIDumpButton(void) {
    [[DY778RoomPatrol shared] toggleDumpButton];
}

// 巡房日志查看页：luckyFilter.log 最近 100 条（巡房/筛选共用），可复制/清空。
static NSString *DY778RoomPatrolLogText(void) {
    id stored = [DY778Preferences() objectForKey:@"luckyFilter.log"];
    NSArray *log = [stored isKindOfClass:NSArray.class] ? stored : @[];
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    for (id entry in log) if ([entry isKindOfClass:NSString.class]) [lines addObject:entry];
    if (!lines.count)
        return @"暂无巡房日志。点浮动「开始巡房」运行一次后，再回来查看卡在哪一步。";
    if (lines.count > 100)
        lines = [[lines subarrayWithRange:NSMakeRange(lines.count - 100, 100)] mutableCopy];
    return [lines componentsJoinedByString:@"\n"];
}

@interface DY778RoomPatrolLogController : UIViewController
@property(nonatomic, strong) UITextView *textView;
@end

@implementation DY778RoomPatrolLogController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"巡房日志";
    DY778StyleController(self);
    self.textView = [UITextView new];
    self.textView.editable = NO;
    self.textView.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    self.textView.text = DY778RoomPatrolLogText();
    self.textView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.textView];
    [NSLayoutConstraint activateConstraints:@[
        [self.textView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.textView.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],
        [self.textView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:12],
        [self.textView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-12]]];
    self.navigationItem.rightBarButtonItems = @[
        [[UIBarButtonItem alloc] initWithTitle:@"复制" style:UIBarButtonItemStylePlain
            target:self action:@selector(copyLog)],
        [[UIBarButtonItem alloc] initWithTitle:@"清空" style:UIBarButtonItemStylePlain
            target:self action:@selector(clearLog)]];
    // 打开即滚到最新一条。
    dispatch_async(dispatch_get_main_queue(), ^{
        NSRange end = NSMakeRange(self.textView.text.length, 0);
        [self.textView scrollRangeToVisible:end];
    });
}
- (void)copyLog {
    UIPasteboard.generalPasteboard.string = DY778RoomPatrolLogText();
    DY778SuccessToast(@"巡房日志已复制");
}
- (void)clearLog {
    [DY778Preferences() removeObjectForKey:@"luckyFilter.log"];
    self.textView.text = DY778RoomPatrolLogText();
    DY778SuccessToast(@"巡房日志已清空");
}
@end

void DY778PresentRoomPatrolLog(UIViewController *source) {
    DY778PresentController(source, [DY778RoomPatrolLogController new]);
}
