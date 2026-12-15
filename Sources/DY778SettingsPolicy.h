// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DY778_SETTINGS_POLICY_H
#define DY778_SETTINGS_POLICY_H

static inline int DY778SettingsIsMainPage(int hasAccountSection, int isMainController, int isSearching) {
    return hasAccountSection || (isMainController && !isSearching);
}

#endif
