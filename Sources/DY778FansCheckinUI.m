// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DY778FansCheckin.h"
#import "DY778Core.h"

void DY778PresentFansCheckin(UIViewController *source) {
    UIViewController *page = DY778SettingsPageController(@"fansCheckin");
    if (source.navigationController) [source.navigationController pushViewController:page animated:YES];
    else DY778PresentController(source, page);
}
