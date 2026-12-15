// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778LiveAnalysisDisplay.h"

extern NSUserDefaults *DY778Preferences(void);
@interface DY778LADisplayCatalogStorage : NSObject @end
@implementation DY778LADisplayCatalogStorage @end
NSArray<NSDictionary<NSString *,NSString *> *> *DY778LADisplayCatalog(void) {
    static NSArray *catalog;
    @synchronized(DY778LADisplayCatalogStorage.class) {
    if (!catalog) catalog=@[
        @{ @"key":@"liveAnalysis.display.currentAnchor", @"title":@"当前主播卡片", @"detail":@"仅显示或隐藏当前房间的主播数据卡；不改变房间归属。", @"icon":@"person.crop.square", @"group":@"主播与榜单" },
        @{ @"key":@"liveAnalysis.display.top100", @"title":@"百强主播列表", @"detail":@"显示或隐藏百强列表；后台业务与进入直播间的校验保持不变。", @"icon":@"list.number", @"group":@"主播与榜单" },
        @{ @"key":@"liveAnalysis.display.anchorRank", @"title":@"主播排名", @"detail":@"当前主播及百强卡片的排名标记。", @"icon":@"number", @"group":@"主播与榜单" },
        @{ @"key":@"liveAnalysis.display.anchorAvatar", @"title":@"主播头像", @"detail":@"当前主播及百强卡片的头像。", @"icon":@"person.crop.circle", @"group":@"主播与榜单" },
        @{ @"key":@"liveAnalysis.display.anchorHandle", @"title":@"主播抖音号", @"detail":@"当前主播及百强卡片的抖音号。", @"icon":@"at", @"group":@"主播与榜单" },
        @{ @"key":@"liveAnalysis.display.anchorStatus", @"title":@"直播状态", @"detail":@"卡片内直播中、已下播状态；错误和权限提示始终保留。", @"icon":@"dot.radiowaves.left.and.right", @"group":@"主播与榜单" },
        @{ @"key":@"liveAnalysis.display.updatedAt", @"title":@"数据更新时间", @"detail":@"卡片及榜单的更新时间；不影响刷新频率。", @"icon":@"clock", @"group":@"主播与榜单" },
        @{ @"key":@"liveAnalysis.display.popularity", @"title":@"人气数值", @"detail":@"人气榜数值及区间说明。", @"icon":@"flame", @"group":@"直播指标" },
        @{ @"key":@"liveAnalysis.display.online", @"title":@"在线人数", @"detail":@"当前直播间在线人数。", @"icon":@"person.2", @"group":@"直播指标" },
        @{ @"key":@"liveAnalysis.display.newFollowers", @"title":@"新增粉丝", @"detail":@"直播间响应中的涨粉数量；没有提供时明确标记。", @"icon":@"person.badge.plus", @"group":@"直播指标" },
        @{ @"key":@"liveAnalysis.display.help", @"title":@"助力人数", @"detail":@"官方榜单返回的助力人数或说明。", @"icon":@"hands.clap", @"group":@"直播指标" },
        @{ @"key":@"liveAnalysis.display.total", @"title":@"累计观看", @"detail":@"本场累计观看人次。", @"icon":@"eye", @"group":@"直播指标" },
        @{ @"key":@"liveAnalysis.display.likes", @"title":@"点赞数量", @"detail":@"官方响应中的本场点赞数量。", @"icon":@"heart", @"group":@"直播指标" },
        @{ @"key":@"liveAnalysis.display.fanClubTotal", @"title":@"粉丝团人数", @"detail":@"主播粉丝团的总人数；未取得时保留提示。", @"icon":@"star", @"group":@"直播指标" },
        @{ @"key":@"liveAnalysis.display.pkEntry", @"title":@"PK 入口", @"detail":@"当前主播及百强卡片内的 PK 按钮；仍需实际有效 PK 状态。", @"icon":@"bolt", @"group":@"PK 与贡献" },
        @{ @"key":@"liveAnalysis.display.pkSummary", @"title":@"PK 实时排名", @"detail":@"PK 页顶部各主播排名、分数。", @"icon":@"chart.bar.xaxis", @"group":@"PK 与贡献" },
        @{ @"key":@"liveAnalysis.display.pkTeamTotals", @"title":@"PK 队伍总分", @"detail":@"PK 排名卡片中的队伍总分。", @"icon":@"person.3.fill", @"group":@"PK 与贡献" },
        @{ @"key":@"liveAnalysis.display.pkGap", @"title":@"PK 分差", @"detail":@"PK 排名卡片中的领先或落后分差。", @"icon":@"arrow.left.arrow.right", @"group":@"PK 与贡献" },
        @{ @"key":@"liveAnalysis.display.pkContributions", @"title":@"PK 贡献列表", @"detail":@"按主播折叠的贡献名单；不停止本场业务与安全检查。", @"icon":@"list.bullet", @"group":@"PK 与贡献" },
        @{ @"key":@"liveAnalysis.display.contributorCount", @"title":@"贡献名单人数", @"detail":@"主播节头中当前已取得的名单人数，不宣称是全部观众。", @"icon":@"person.2", @"group":@"PK 与贡献" },
        @{ @"key":@"liveAnalysis.display.contributorRank", @"title":@"贡献者排名", @"detail":@"插件贡献列表的排名序号。", @"icon":@"number", @"group":@"PK 与贡献" },
        @{ @"key":@"liveAnalysis.display.contributorAvatar", @"title":@"贡献者头像", @"detail":@"插件贡献列表的观众头像。", @"icon":@"person.crop.circle", @"group":@"PK 与贡献" },
        @{ @"key":@"liveAnalysis.display.contributorScore", @"title":@"贡献数值", @"detail":@"插件贡献列表与节头合计数值；不会修改官方贡献数据。", @"icon":@"chart.bar", @"group":@"PK 与贡献" },
        @{ @"key":@"liveAnalysis.display.contributorSource", @"title":@"贡献来源说明", @"detail":@"行内的房间贡献或本场 PK 标签；隐藏时仍不合并不同来源的数值。", @"icon":@"info.circle", @"group":@"PK 与贡献" },
        @{ @"key":@"liveAnalysis.display.contributorGroup", @"title":@"贡献所属主播", @"detail":@"显示观众行的所属主播或分组。", @"icon":@"person.crop.square", @"group":@"PK 与贡献" },
        @{ @"key":@"liveAnalysis.display.giftOrdinal", @"title":@"礼物明细序号", @"detail":@"贡献者礼物明细内的序号。", @"icon":@"number", @"group":@"礼物明细" },
        @{ @"key":@"liveAnalysis.display.giftImage", @"title":@"礼物明细图标", @"detail":@"贡献者礼物明细内的图标。", @"icon":@"gift", @"group":@"礼物明细" },
        @{ @"key":@"liveAnalysis.display.giftCount", @"title":@"礼物数量", @"detail":@"本次收到的礼物数量。", @"icon":@"plus.square", @"group":@"礼物明细" },
        @{ @"key":@"liveAnalysis.display.giftUnit", @"title":@"礼物单价", @"detail":@"已取得的礼物单价；未知不估算。", @"icon":@"diamond", @"group":@"礼物明细" },
        @{ @"key":@"liveAnalysis.display.giftTotal", @"title":@"礼物合计", @"detail":@"本次收到的礼物合计；覆盖范围说明始终保留。", @"icon":@"sum", @"group":@"礼物明细" }
    ];
    return catalog;
    }
}
NSDictionary<NSString *,NSNumber *> *DY778LADisplayDefaultValues(void) {
    NSMutableDictionary *result=[NSMutableDictionary new];
    for (NSDictionary *row in DY778LADisplayCatalog()) result[row[@"key"]]=@YES;
    return result.copy;
}
BOOL DY778LADisplayEnabled(NSString *key) {
    if (![key isKindOfClass:NSString.class] || !key.length) return YES;
    NSString *full=[key hasPrefix:@"liveAnalysis.display."] ? key : [@"liveAnalysis.display." stringByAppendingString:key];
    BOOL known=NO; for (NSDictionary *row in DY778LADisplayCatalog()) if ([row[@"key"] isEqual:full]) { known=YES; break; }
    if (!known) return YES;
    id value=[DY778Preferences() objectForKey:full];

    if (![value isKindOfClass:NSNumber.class]) return YES;
    return [value boolValue];
}
NSDictionary<NSString *,NSNumber *> *DY778LADisplaySnapshot(void) {
    NSMutableDictionary *result=[NSMutableDictionary new];
    for (NSDictionary *row in DY778LADisplayCatalog()) result[row[@"key"]]=@(DY778LADisplayEnabled(row[@"key"]));
    return result.copy;
}
