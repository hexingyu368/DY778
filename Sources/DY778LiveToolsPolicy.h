// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DY778_LIVE_TOOLS_POLICY_H
#define DY778_LIVE_TOOLS_POLICY_H

#include <math.h>
#include <stdbool.h>
#include <string.h>

#define DY778_LIVE_TOOLS_MIN_INTERVAL 3.0
#define DY778_LIVE_TOOLS_MAX_INTERVAL 600.0
#define DY778_LIVE_TOOLS_DEFAULT_INTERVAL 10.0

static inline double DY778LiveToolsInterval(double value) {
    if (!isfinite(value)) return DY778_LIVE_TOOLS_DEFAULT_INTERVAL;
    return fmin(DY778_LIVE_TOOLS_MAX_INTERVAL,
                fmax(DY778_LIVE_TOOLS_MIN_INTERVAL, round(value)));
}

static inline bool DY778LiveToolsParseSeconds(const char *text, double *seconds) {
    if (!text || !*text) return false;
    unsigned value = 0;
    for (const unsigned char *p = (const unsigned char *)text; *p; p++) {
        if (*p < '0' || *p > '9') return false;
        value = value * 10 + (*p - '0');
        if (value > DY778_LIVE_TOOLS_MAX_INTERVAL) return false;
    }
    if (value < DY778_LIVE_TOOLS_MIN_INTERVAL) return false;
    if (seconds) *seconds = value;
    return true;
}

static inline bool DY778LiveToolsRoomMatches(const char *expected, const char *actual) {
    return expected && actual && *expected && *actual && !strcmp(expected, actual);
}

static inline bool DY778LiveToolsKeepEditor(bool presenting, bool editorVisible, bool leaving) {
    return !leaving && (presenting || editorVisible);
}

static inline bool DY778LiveToolsGuestLogin(bool stealth, bool originalValue) {
    return stealth ? false : originalValue;
}

static inline bool DY778LiveToolsBlocksAuthenticatedAction(bool stealth) {
    return stealth;
}

#endif
