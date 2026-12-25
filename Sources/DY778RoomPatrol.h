// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

// 自动巡房（UI 自动化）：点浮动「巡房」按钮后自动打开搜索、
// 填巡房搜索词（luckyFilter.patrolKeyword，默认渔具直播间，与福袋
// 关键词分开）、点直播分页进入列表（已在直播列表页则跳过搜索），
// 再逐个点击可见直播间卡片入房，停留
// luckyFilter.staySeconds 秒（默认 10）；期间普通福袋状态显示有福袋
// 则延长停留等待自动参与完成，之后返回列表进入下一间；列表点完
// 自动上拉加载更多。再次点按钮停止。
// 配置键：luckyFilter.searchEnabled（显示浮动按钮）、patrolKeyword、
// staySeconds、switchInterval（返回后间隔，至少 5 秒按 5 计上限 30）。

FOUNDATION_EXPORT void DY778InstallRoomPatrol(void);
// 设置页状态文案。
FOUNDATION_EXPORT NSString *DY778RoomPatrolStatus(void);
// 设置页动作：显示/隐藏浮动按钮并提示用法。
FOUNDATION_EXPORT void DY778RoomPatrolToggleButton(void);
// 设置页动作：显示/隐藏浮动「界面侦查」按钮。在首页/直播列表点它，
// dump 顶部区与卡片区可点击元素到抓包记录（searchCapture.log，可复制）。
FOUNDATION_EXPORT void DY778RoomPatrolToggleUIDumpButton(void);
// 设置页动作：打开巡房日志查看页（luckyFilter.log 最近 100 条，可复制/清空）。
FOUNDATION_EXPORT void DY778PresentRoomPatrolLog(UIViewController *source);
