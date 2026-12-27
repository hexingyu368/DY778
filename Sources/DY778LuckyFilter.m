// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LuckyFilter.h"
#import "DY778Core.h"
#include <math.h>

// 说明（功能2 自动搜索关键词直播间 + 自动换房）：
// 已研究 DY778LiveEntries / DY778LiveRequest / DY778RadarApi，代码内没有任何
// 关键词搜索或直播列表接口的线索（LiveRequest 仅允许积分/粉丝团固定路径，
// RadarApi 仅 profile/好友/点赞查询）。DY778LiveRoomRoute 已有入房路由
// （startFrom:target:，target 含 room/ownerID/secOwnerID），缺的是
// 「关键词 -> 直播间列表」的数据来源。按任务要求不猜接口：
// 设置 UI 已提供开关/关键词/停留/间隔并明确标示未接通，
// 待取得抖音 41.6.0 搜索接口的真实字段后再接通换房循环。

static NSArray<NSString *> *DY778FilterKeywords(NSString *raw) {
    if (!raw.length) return @[];
    NSMutableArray *result = [NSMutableArray new];
    for (NSString *part in [raw componentsSeparatedByCharactersInSet:
            [NSCharacterSet characterSetWithCharactersInString:@",，、;；\n"]]) {
        NSString *word = [part stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (word.length && result.count < 64) [result addObject:word];
    }
    return result;
}

// 从奖品名识别价值数字（如「100钻石」「50抖币」「价值299元」）。识别不到返回 -1。
static double DY778FilterPrizeValue(NSString *title) {
    if (!title.length) return -1;
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"([0-9]+(?:\\.[0-9]+)?)\\s*(钻石|抖币|元|钻)"
        options:0 error:nil];
    NSTextCheckingResult *match = [regex firstMatchInString:title options:0 range:NSMakeRange(0, title.length)];
    if (!match || match.numberOfRanges < 2) return -1;
    return [[title substringWithRange:[match rangeAtIndex:1]] doubleValue];
}

// 卡时间档位：返回应参与时剩余秒数上限。total 未知时用 remaining 估算所在档。
static NSTimeInterval DY778FilterTimingThreshold(NSTimeInterval remaining, NSTimeInterval total) {
    double basis = total > 0 ? total : remaining;
    if (basis > 720) return 240;   // 约15分钟福袋：剩约4分钟参与
    if (basis > 420) return 180;   // 约10分钟福袋：剩约3分钟参与
    if (basis > 120) return 60;    // 约5分钟福袋：剩1分钟参与
    return 12;                     // 约1分钟福袋：最后约12秒参与
}

NSDictionary *DY778LuckyFilterEvaluate(NSString *title, NSString *anchor,
    NSTimeInterval remaining, NSTimeInterval total) {
    if (!DY778Bool(@"luckyFilter.enabled"))
        return @{@"pass": @YES, @"waitSeconds": @0, @"reasonText": @""};
    NSString *name = title ?: @"", *host = anchor ?: @"";
    if (DY778Bool(@"luckyFilter.blacklistEnabled")) {
        for (NSString *word in DY778FilterKeywords(DY778String(@"luckyFilter.blacklist"))) {
            if ([name rangeOfString:word options:NSCaseInsensitiveSearch].location != NSNotFound ||
                [host rangeOfString:word options:NSCaseInsensitiveSearch].location != NSNotFound)
                return @{@"pass": @NO, @"waitSeconds": @0,
                    @"reasonText": [NSString stringWithFormat:@"筛选跳过：命中黑名单关键词「%@」", word]};
        }
    }
    NSArray<NSString *> *whitelist = DY778FilterKeywords(DY778String(@"luckyFilter.whitelist"));
    if (DY778Bool(@"luckyFilter.whitelistEnabled") && whitelist.count) {
        BOOL hit = NO;
        for (NSString *word in whitelist) {
            if ([name rangeOfString:word options:NSCaseInsensitiveSearch].location != NSNotFound ||
                [host rangeOfString:word options:NSCaseInsensitiveSearch].location != NSNotFound) {
                hit = YES;
                break;
            }
        }
        if (!hit)
            return @{@"pass": @NO, @"waitSeconds": @0,
                @"reasonText": @"筛选跳过：奖品名和主播名都未命中白名单关键词"};
    }
    double minValue = DY778Number(@"luckyFilter.minValue");
    if (minValue > 0) {
        double value = DY778FilterPrizeValue(name);
        if (value < 0)
            return @{@"pass": @NO, @"waitSeconds": @0,
                @"reasonText": @"筛选跳过：奖品价值无法识别，低于最低价值设置"};
        if (value < minValue)
            return @{@"pass": @NO, @"waitSeconds": @0,
                @"reasonText": [NSString stringWithFormat:@"筛选跳过：价值 %.0f 低于最低 %.0f", value, minValue]};
    }
    if (remaining >= 0 && isfinite(remaining)) {
        double minRemaining = DY778Number(@"luckyFilter.minRemaining");
        double maxRemaining = DY778Number(@"luckyFilter.maxRemaining");
        if (minRemaining > 0 && remaining < minRemaining)
            return @{@"pass": @NO, @"waitSeconds": @0,
                @"reasonText": [NSString stringWithFormat:@"筛选跳过：剩余 %.0f 秒，少于下限 %.0f 秒", remaining, minRemaining]};
        if (maxRemaining > 0 && remaining > maxRemaining)
            return @{@"pass": @NO, @"waitSeconds": @0,
                @"reasonText": [NSString stringWithFormat:@"筛选跳过：剩余时间超过上限（剩余 %.0f 秒，上限 %.0f 秒），跳过", remaining, maxRemaining]};
        if (DY778Bool(@"luckyFilter.timing")) {
            NSTimeInterval threshold = DY778FilterTimingThreshold(remaining, total);
            if (remaining > threshold)
                return @{@"pass": @NO, @"waitSeconds": @(remaining - threshold),
                    @"reasonText": [NSString stringWithFormat:@"卡时间等待：剩约 %.0f 秒时参与", threshold]};
        }
    }
    return @{@"pass": @YES, @"waitSeconds": @0, @"reasonText": @""};
}

void DY778LuckyFilterLog(NSString *message) {
    if (!message.length) return;
    NSLog(@"[DY778][LuckyFilter] %@", message);
    NSUserDefaults *prefs = DY778Preferences();
    id stored = [prefs objectForKey:@"luckyFilter.log"];
    NSMutableArray *log = [stored isKindOfClass:NSArray.class] ? [stored mutableCopy] : [NSMutableArray new];
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.dateFormat = @"MM-dd HH:mm:ss";
    [log addObject:[NSString stringWithFormat:@"%@ %@", [formatter stringFromDate:NSDate.date], message]];
    while (log.count > 100) [log removeObjectAtIndex:0];
    [prefs setObject:[log copy] forKey:@"luckyFilter.log"];
}

static BOOL DY778ManualJoinMode;
BOOL DY778ManualJoinModeActive(void) { return DY778ManualJoinMode; }
void DY778SetManualJoinModeActive(BOOL active) {
    if (DY778ManualJoinMode == active) return;
    DY778ManualJoinMode = active;
    DY778LuckyFilterLog(active
        ? @"手動參與模式開啟（巡房）：接口自動參與停用，改模仿手動開福袋面板點參與"
        : @"手動參與模式關閉（巡房停止）：接口自動參與恢復");
}

