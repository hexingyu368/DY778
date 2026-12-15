// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DY778_LIVE_GUEST_POLICY_H
#define DY778_LIVE_GUEST_POLICY_H
#include <stdbool.h>
#include <stddef.h>
#include <string.h>

static inline bool DY778GuestHostMatches(const char *host, const char *domain) {
    if (!host || !domain) return false;
    size_t h=strlen(host), d=strlen(domain);
    return h>=d && !strcmp(host+h-d,domain) && (h==d || host[h-d-1]=='.');
}

static inline bool DY778GuestRelationEndpoint(const char *path) {
    if (!path) return false;
    if (!strncmp(path,"/webcast/",9)) path+=8;
    const char *routes[]={"/fansclub/me/","/fansclub/homepage/",
        "/subscribe/get_anchor_user_all_emoji/","/privilege/subscribe/info/"};
    size_t n=strlen(path);
    for (size_t i=0;i<sizeof(routes)/sizeof(routes[0]);i++)
        if (!strcmp(path,routes[i]) || (n+1==strlen(routes[i]) && !strncmp(path,routes[i],n))) return true;
    return false;
}
static inline bool DY778GuestLiveEndpoint(const char *host, const char *path) {
    if (!path || !(DY778GuestHostMatches(host,"amemv.com") || DY778GuestHostMatches(host,"douyin.com") ||
        DY778GuestHostMatches(host,"snssdk.com") || DY778GuestHostMatches(host,"iesdouyin.com"))) return false;

    if (DY778GuestRelationEndpoint(path)) return true;
    const char *routes[]={"/webcast/room/enter/","/webcast/room/pre_enter/","/webcast/room/exit/",
        "/webcast/room/leave/","/webcast/room/reenter/","/webcast/room/heartbeat/",
        "/webcast/room/enter_v2/","/webcast/room/enter_preload/",
        "/webcast/ranklist/audience/","/ranklist/audience/",
        "/webcast/room/verify/","/webcast/web/enter/","/webcast/room/alive/"};

    size_t pathLength=strlen(path);
    for (size_t i=0;i<sizeof(routes)/sizeof(routes[0]);i++) {
        size_t routeLength=strlen(routes[i]);
        if (!strcmp(path,routes[i]) || (pathLength+1==routeLength &&
            !strncmp(path,routes[i],pathLength))) return true;
    }
    return !strncmp(path,"/webcast/im/",12) || !strncmp(path,"/webcast/stream/",16) ||
        !strncmp(path,"/webcast/play/",14);
}
static inline bool DY778GuestRoomOnlyEndpoint(const char *path) {
    return path && (!strncmp(path,"/webcast/ranklist/",18) || !strncmp(path,"/ranklist/",10) ||
        DY778GuestRelationEndpoint(path));
}
static inline bool DY778GuestSecretField(const char *key) {
    if (!key) return false;
    const char *keys[]={"cookie","cookie2","authorization","proxy-authorization","x-tt-token",
        "x-tt-old-token","x-tt-passport-csrf-token","x-tt-session-dtrait","x-tt-multi-sids",
        "x-bd-client-key","x-tt-user-id","x-secsdk-csrf-token","x-tt-csrf-token","passport-csrf-token",
        "sessionid","sessionid_ss","sid_tt","sid_guard","uid_tt","uid_tt_ss","sid_ucp_v1","ssid_ucp_v1",
        "passport_csrf_token","csrf_session_id","tt_token","tttoken","session_id","session_key"};
    for (size_t i=0;i<sizeof(keys)/sizeof(keys[0]);i++) if (!strcmp(key,keys[i])) return true;
    return false;
}
static inline bool DY778GuestTTWIDValid(const char *value) {
    if (!value) return false;
    size_t n=strlen(value);
    if (n<16 || n>4096) return false;
    for (size_t i=0;i<n;i++) {
        unsigned char c=(unsigned char)value[i];
        if (c<0x21 || c>0x7e || c=='"' || c==',' || c==';' || c=='\\') return false;
    }
    return true;
}
#endif
