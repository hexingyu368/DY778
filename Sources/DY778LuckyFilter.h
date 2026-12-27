// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

// 福袋筛选与卡时间参与（普通福袋与超级福袋共用，默认关闭）。
// 配置键（DY778Preferences）：
//   luckyFilter.enabled          BOOL   总开关，默认 NO
//   luckyFilter.minValue         number 最低价值（钻/抖币/元，按奖品名数字识别），0=不限
//   luckyFilter.minRemaining     number 开奖剩余秒数下限，0=不限
//   luckyFilter.maxRemaining     number 开奖剩余秒数上限，0=不限；超过直接跳过本场
//   luckyFilter.blacklistEnabled BOOL   黑名单开关，默认 YES；关闭只停用黑名单，关键词保留
//   luckyFilter.blacklist        string 关键词黑名单，逗号分隔，命中奖品名/主播名跳过（优先于白名单）
//   luckyFilter.whitelistEnabled BOOL   白名单开关，默认 YES；关闭只停用白名单，关键词保留
//   luckyFilter.whitelist        string 关键词白名单，逗号分隔；非空时只参加奖品名/主播名命中任一词的福袋
//   luckyFilter.timing           BOOL   卡时间模式，默认 NO
//   luckyFilter.searchEnabled    BOOL   自动搜索换房开关（搜索接口未接通，见 DY778LuckyFilter.m 说明）
//   luckyFilter.searchKeywords   string 搜索关键词，逗号分隔
//   luckyFilter.staySeconds      number 每房停留秒数
//   luckyFilter.switchInterval   number 换房间隔秒数（至少 5）

// 入房/見福袋後等幾秒先自動參與（1.1-50）：模仿手動打開面板再點，
// 太快連續參與多間會打唔開/被限流。剩餘 <6 秒唔等，免錯過開獎。
#define DY778JoinSettleSeconds 4.0
// 參與後最少等幾秒確認先切房（覆蓋較細嘅換房間隔）。
#define DY778ParticipatedConfirmSeconds 5.0

// 评估一场福袋是否参与。title=奖品名，anchor=主播名，remaining=开奖剩余秒数（<0 表示未知），
// total=本场总时长秒数（<=0 表示未知，此时按 remaining 所在区间估算卡时间档位）。
// 返回 @{@"pass":BOOL, @"waitSeconds":NSNumber, @"reasonText":NSString}
// pass=NO 且 waitSeconds>0 表示延时等待后再评估；pass=NO 且 waitSeconds=0 表示本场跳过。
FOUNDATION_EXPORT NSDictionary *DY778LuckyFilterEvaluate(NSString *title, NSString *anchor,
    NSTimeInterval remaining, NSTimeInterval total);

// 记录一条筛选日志（NSLog + 偏好设置内最近 100 条，键 luckyFilter.log）。
FOUNDATION_EXPORT void DY778LuckyFilterLog(NSString *message);

// 手動參與模式（1.1-51）：巡房期間接口自動參與停用，改由巡房模仿
// 手動點左上福袋入口開面板、點一鍵參與/立即參與。接口搶先參與會
// 觸發「活动太火爆了/详情接口尚未返回有效条件」。巡房開始 set YES、
// 停止 set NO；非巡房時接口自動參與照舊。詳情查詢（只讀）不受影響。
FOUNDATION_EXPORT BOOL DY778ManualJoinModeActive(void);
FOUNDATION_EXPORT void DY778SetManualJoinModeActive(BOOL active);
