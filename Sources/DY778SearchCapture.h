// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <UIKit/UIKit.h>

// 搜索接口抓包模式（默认关闭）：开启后记录所有网络请求的（1.1-11 去掉路径过滤）
// 接口路径与参数（脱敏），供开发自动搜索换房时照真实字段实现。
// 配置键（DY778Preferences）：
//   searchCapture.enabled  BOOL  总开关，默认 NO，开启才记录
//   searchCapture.log      array 最近 200 条脱敏记录（NSString）

FOUNDATION_EXPORT void DY778InstallSearchCaptureHooks(void);
// 全部记录拼成可复制文本（无记录时返回提示语）。
FOUNDATION_EXPORT NSString *DY778SearchCaptureExportText(void);
// 清空记录。
FOUNDATION_EXPORT void DY778SearchCaptureClear(void);
// 打开记录查看页（可复制/清空）。
FOUNDATION_EXPORT void DY778PresentSearchCapture(UIViewController *source);
