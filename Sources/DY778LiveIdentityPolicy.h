// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DY778LiveIdentityPolicy_h
#define DY778LiveIdentityPolicy_h
#include <stdbool.h>
#include <stdint.h>
#include <math.h>
typedef enum { DY778IdentityIdle, DY778IdentityLeaving, DY778IdentityEntering,
    DY778IdentityComplete, DY778IdentityBlocked, DY778IdentityCancelled } DY778IdentityPhase;
typedef struct { uint64_t generation; DY778IdentityPhase phase; double deadline; } DY778IdentityTransaction;
static inline bool DY778IdentityBusy(DY778IdentityTransaction s) {
    return s.phase == DY778IdentityLeaving || s.phase == DY778IdentityEntering;
}
static inline uint64_t DY778IdentityBegin(DY778IdentityTransaction *s, double now) {
    if (!s || !isfinite(now) || DY778IdentityBusy(*s) || s->phase == DY778IdentityBlocked) return 0;
    ++s->generation; s->phase=DY778IdentityLeaving; s->deadline=now+12; return s->generation;
}
static inline bool DY778IdentityAccept(DY778IdentityTransaction *s, uint64_t ticket, DY778IdentityPhase phase, double now) {
    if (!s || s->generation != ticket || s->phase != phase || !isfinite(now)) return false;
    if (now >= s->deadline) { s->phase=DY778IdentityBlocked; return false; }
    return true;
}
static inline bool DY778IdentityLeft(DY778IdentityTransaction *s, uint64_t ticket, bool success, double now) {
    if (!DY778IdentityAccept(s,ticket,DY778IdentityLeaving,now)) return false;
    s->phase=success ? DY778IdentityEntering : DY778IdentityBlocked; s->deadline=now+15; return success;
}
static inline bool DY778IdentityEntered(DY778IdentityTransaction *s, uint64_t ticket, bool success, double now) {
    if (!DY778IdentityAccept(s,ticket,DY778IdentityEntering,now)) return false;
    s->phase=success ? DY778IdentityComplete : DY778IdentityBlocked; return success;
}
static inline bool DY778IdentityExpire(DY778IdentityTransaction *s, double now) {
    if (!s || !DY778IdentityBusy(*s) || !isfinite(now) || now < s->deadline) return false;
    s->phase=DY778IdentityBlocked; ++s->generation; return true;
}
static inline void DY778IdentityCancel(DY778IdentityTransaction *s) {
    if (!s) return;
    ++s->generation; s->phase=DY778IdentityCancelled; s->deadline=0;
}
#endif
