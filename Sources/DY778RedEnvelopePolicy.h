// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DY778_RED_ENVELOPE_POLICY_H
#define DY778_RED_ENVELOPE_POLICY_H

#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <math.h>
#define DY778RE_CAPACITY 256
#define DY778RE_ID_BYTES 96
#define DY778RE_MAX_OPENS 2
#define DY778RE_OPEN_TIMEOUT 8.0
#define DY778RE_RETRY_DELAY 4.0

static inline double DY778REDiscoveryDelay(unsigned failures, bool dirty) {
    return dirty ? 0.25 : failures ? fmin(60.0,5.0*failures) : 15.0;
}
static inline double DY778REDiscoveryNextFetch(double now, double requestedAt, unsigned failures, bool dirty) {
    return fmax(requestedAt+1.0,now+DY778REDiscoveryDelay(failures,dirty));
}

typedef enum {
    DY778REQuietUnbound, DY778REQuietControllerBinding, DY778REQuietConfigBinding,
    DY778REQuietContextBinding, DY778REQuietConflictingBindings
} DY778REQuietBinding;

static inline DY778REQuietBinding DY778REQuietExistingBinding(const void *controller,
                                                              const void *config, const void *context) {
    const void *bound=controller ? controller : config ? config : context;
    if ((controller && controller!=bound) || (config && config!=bound) || (context && context!=bound))
        return DY778REQuietConflictingBindings;
    return controller ? DY778REQuietControllerBinding : config ? DY778REQuietConfigBinding :
        context ? DY778REQuietContextBinding : DY778REQuietUnbound;
}

typedef struct {
    bool currentSource, entranceAttached, currentMember, terminal;
    double now, sampledAt, deadline;
    bool deadlineKnown;
} DY778REAvailability;

static inline bool DY778RECurrentBox(DY778REAvailability a) {
    if (!a.currentSource || !a.currentMember || a.terminal ||
        !isfinite(a.now) || !isfinite(a.sampledAt) || a.sampledAt<0 ||
        a.now<a.sampledAt || a.now-a.sampledAt>30) return false;
    return !a.deadlineKnown || (isfinite(a.deadline) && a.now<=a.deadline+30);
}
static inline bool DY778REAvailable(DY778REAvailability a) {
    return a.entranceAttached && DY778RECurrentBox(a);
}

typedef enum {
    DY778REReasonNone, DY778REReasonProof, DY778REReasonFans,
    DY778REReasonFollow, DY778REReasonPaid, DY778REReasonTask,
    DY778REReasonUnknown, DY778REReasonNonOrdinary, DY778REReasonExpired,
    DY778REReasonAnonymous, DY778REReasonDisabled, DY778REReasonBackground,
    DY778REReasonContext, DY778REReasonLimit, DY778REReasonPanel,
    DY778REReasonButton, DY778REReasonStopped, DY778REReasonIdentity, DY778REReasonPageError, DY778REReasonManual
} DY778REReason;
typedef enum {
    DY778REWaiting, DY778REOpening, DY778REInspecting, DY778RESubmitted,
    DY778REReceived, DY778RESkipped, DY778REExhausted, DY778RECancelled
} DY778REState;
typedef struct {
    bool freeExplicit, unconditionalExplicit;
    DY778REReason veto;
    bool oneDiamond, priceConfirmed, opaqueRequirement, requiresPrice, ticketFree;
} DY778REProof;
typedef struct {
    char account[DY778RE_ID_BYTES], room[DY778RE_ID_BYTES], box[DY778RE_ID_BYTES];
    DY778REState state;
    DY778REReason reason;
    DY778REProof proof;
    unsigned opens, claims, resultChecks, deferrals;
    bool present, clockKnown, deadlineSet, joinBeforeDraw, inspectAnyTime, pageWaiting, drawClockKnown, eventSent, submittedOneDiamond, participationConfirmed, waitingEvidenceSet;
    double deadline, nextOpenAt, nextResultAt, waitingEvidenceAt;
} DY778REEntry;
typedef struct {
    DY778REEntry entries[DY778RE_CAPACITY];
    size_t count;
    char account[DY778RE_ID_BYTES], room[DY778RE_ID_BYTES];
    uint64_t generation, serial;
    int active;
    bool running;
    double openedAt, observedAt;
    bool observedClockSet;
    DY778REReason stopReason, visitPause;
} DY778RELedger;
typedef struct { uint64_t generation, serial; int index; } DY778REToken;

static inline bool DY778REValidID(const char *s) {
    if (!s || !*s) return false;
    size_t n = 0;
    for (; n < DY778RE_ID_BYTES && s[n]; n++)
        if ((unsigned char)s[n] <= 32 || (unsigned char)s[n] == 127) return false;
    return n < DY778RE_ID_BYTES && !(n==1 && s[0]=='0');
}
static inline bool DY778REExact(const char *s, const char *v) { return s && !strcmp(s,v); }

static inline bool DY778REOnePrice(const char *s) {
    if (!s) return false;
    if (!strncmp(s,"抢",sizeof("抢")-1)) s+=sizeof("抢")-1;
    return DY778REExact(s,"需1钻") || DY778REExact(s,"需支付1钻") ||
           DY778REExact(s,"(需1钻)") || DY778REExact(s,"(需支付1钻)") ||
           DY778REExact(s,"（需1钻）") || DY778REExact(s,"（需支付1钻）") ||
           DY778REExact(s,"需1钻石") || DY778REExact(s,"需支付1钻石") ||
           DY778REExact(s,"需1抖钻") || DY778REExact(s,"需支付1抖钻");
}
static inline bool DY778RETicketMessage(const char *s) {
    return DY778REExact(s,"送出1个人气票礼物需要支付1钻，确定支付吗？") ||
           DY778REExact(s,"送出1个人气票礼物需要支付1钻,确定支付吗?") ||
           DY778REExact(s,"送出1个人气票礼物需要支付1钻，确定支付吗?");
}
static inline bool DY778RERushPrice(const char *s) {
    return DY778REOnePrice(s) && !strncmp(s,"抢",sizeof("抢")-1);
}

static inline DY778REProof DY778REReadText(const char *s, bool conditionField) {
    DY778REProof p = {0};
    if (!s || !*s) return p;
    if (!conditionField && (DY778REExact(s,"规则") || DY778REExact(s,"红包规则"))) return p;
    if (DY778REExact(s,"免费且无需条件") || DY778REExact(s,"免费无条件领取") ||
        DY778REExact(s,"免费领取，无需任何条件")) {
        p.freeExplicit = p.unconditionalExplicit = true; return p;
    }
    if (DY778REExact(s,"免费") || DY778REExact(s,"免费红包") ||
        DY778REExact(s,"免费普通红包") || DY778REExact(s,"免费领取")) {
        p.freeExplicit = true; return p;
    }
    if (DY778REExact(s,"无需条件") || DY778REExact(s,"无需任何条件") ||
        DY778REExact(s,"无需额外条件") || DY778REExact(s,"无参与条件") ||
        DY778REExact(s,"无条件领取")) { p.unconditionalExplicit = true; return p; }
    if (DY778REExact(s,"开奖时需在直播间") || DY778REExact(s,"开奖时需在直播间内") ||
        DY778REExact(s,"随机开奖，开奖时需在直播间") || DY778REExact(s,"随机开奖,开奖时需在直播间")) return p;
    if (DY778REExact(s,"送小心心💞抢红包") || DY778REExact(s,"送小心心抢红包") ||
        DY778REExact(s,"送人气票抢红包") || DY778REExact(s,"送人气票可抢红包") ||
        DY778REExact(s,"送1个人气票可抢红包") || DY778REExact(s,"送人气票礼物可抢红包")) {
        p.requiresPrice=true; return p;
    }
    if (DY778REOnePrice(s)) {
        p.veto=DY778REReasonPaid; p.oneDiamond=true; return p;
    }

    if (strstr(s,"付费") || strstr(s,"支付") || strstr(s,"充值") ||
        strstr(s,"送礼") || strstr(s,"消耗") || strstr(s,"扣除") ||
        strstr(s,"购买") || strstr(s,"花费") || strstr(s,"开通") ||
        strstr(s,"送小心心") || strstr(s,"送人气票") || strstr(s,"赠送人气票") ||
        (strstr(s,"需") && (strstr(s,"钻") || strstr(s,"抖币") || strstr(s,"人气票")))) p.veto = DY778REReasonPaid;
    else if (strstr(s,"粉丝") || strstr(s,"灯牌")) p.veto = DY778REReasonFans;
    else if (strstr(s,"关注") && (conditionField ||
             !(DY778REExact(s,"关注") || DY778REExact(s,"已关注") || DY778REExact(s,"+关注")))) p.veto = DY778REReasonFollow;
    else if (strstr(s,"任务") || strstr(s,"分享") || strstr(s,"评论") ||
             strstr(s,"口令") || strstr(s,"观看满") || strstr(s,"邀请")) p.veto = DY778REReasonTask;
    else if (conditionField || strstr(s,"条件") || strstr(s,"规则") ||
             strstr(s,"要求") || strstr(s,"需要") || strstr(s,"非免费") ||
             strstr(s,"不免费") || strstr(s,"登录") || strstr(s,"验证") ||
             strstr(s,"认证") || strstr(s,"绑定") || strstr(s,"门槛") || strstr(s,"等级")) p.veto = DY778REReasonUnknown;
    return p;
}
static inline bool DY778REClaimLabel(const char *s);

static inline bool DY778RELooksLikeCondition(const char *s) {
    if (!s || !*s || DY778REClaimLabel(s)) return false;
    if (DY778REReadText(s,false).unconditionalExplicit) return false;
    if ((strstr(s,"需在直播间") || strstr(s,"需要在直播间")) &&
        !strstr(s,"灯牌") && !strstr(s,"粉丝") && !strstr(s,"钻") &&
        !strstr(s,"关注") && !strstr(s,"条件") && !strstr(s,"等级")) return false;
    return strstr(s,"条件") || strstr(s,"要求") || strstr(s,"需") || strstr(s,"需要") ||
        strstr(s,"粉丝团") || strstr(s,"灯牌") || strstr(s,"关注后") || strstr(s,"等级") ||
        strstr(s,"门槛") || strstr(s,"口令") || strstr(s,"任务") || strstr(s,"付费") ||
        strstr(s,"送礼") || (strstr(s,"钻") && strstr(s,"需"));
}
static inline DY778REProof DY778REMergeProof(DY778REProof a, DY778REProof b) {

    a.requiresPrice |= b.requiresPrice;
    bool price=a.oneDiamond || b.oneDiamond;
    if (price && a.opaqueRequirement && a.veto==DY778REReasonUnknown) a.veto=DY778REReasonNone;
    bool conflict=price && ((a.veto && !a.oneDiamond) || (b.veto && !b.oneDiamond));
    if (b.veto) a.opaqueRequirement=false;
    a.oneDiamond=price && !conflict;
    a.priceConfirmed=a.oneDiamond && (a.priceConfirmed || b.priceConfirmed);
    a.freeExplicit |= b.freeExplicit; a.unconditionalExplicit |= b.unconditionalExplicit;
    if (b.veto != DY778REReasonNone && (a.veto == DY778REReasonNone || a.veto == DY778REReasonUnknown || b.veto == DY778REReasonPaid)) a.veto = b.veto;
    if (conflict) a.veto=DY778REReasonPaid;
    return a;
}

static inline DY778REProof DY778REInspectPrice(DY778REProof proof, bool allow) {
    if (proof.requiresPrice && !allow) proof.veto=DY778REReasonPaid;
    if (proof.oneDiamond) {
        if (!allow) proof.veto=DY778REReasonPaid;
        else if (proof.veto==DY778REReasonPaid) proof.veto=DY778REReasonNone;
    }
    return proof;
}
static inline DY778REProof DY778REAuthorizePrice(DY778REProof proof, bool allow, bool visiblePrice, bool rush) {
    if (!proof.oneDiamond) return proof;
    proof.priceConfirmed=allow && visiblePrice && rush && proof.veto==DY778REReasonPaid;
    if (proof.priceConfirmed) {
        proof.veto=DY778REReasonNone;
        proof.freeExplicit=false;
        proof.unconditionalExplicit=true;
    }
    return proof;
}
static inline DY778REReason DY778REEligibility(DY778REProof p) {
    if (p.requiresPrice && !p.priceConfirmed) return DY778REReasonPaid;
    if (p.oneDiamond) return p.priceConfirmed && !p.veto ? DY778REReasonNone : DY778REReasonPaid;
    return p.veto != DY778REReasonNone ? p.veto :
        p.freeExplicit && p.unconditionalExplicit ? DY778REReasonNone : DY778REReasonProof;
}
static inline bool DY778REHardVeto(DY778REReason reason) {
    return reason == DY778REReasonFans || reason == DY778REReasonFollow ||
        reason == DY778REReasonPaid || reason == DY778REReasonTask ||
        reason == DY778REReasonNonOrdinary;
}

static inline DY778REProof DY778REResolvePanelProof(DY778REProof model, DY778REProof panel) {

    if (panel.ticketFree && !panel.veto && panel.freeExplicit && panel.unconditionalExplicit &&
        !panel.oneDiamond && !panel.priceConfirmed && !panel.requiresPrice &&
        (model.requiresPrice || model.oneDiamond) && (!model.veto ||
            (model.veto==DY778REReasonPaid && model.oneDiamond) ||
            (model.veto==DY778REReasonUnknown && model.opaqueRequirement))) return panel;
    if (model.opaqueRequirement && !panel.priceConfirmed && !panel.veto) return model;
    if (panel.priceConfirmed && model.veto==DY778REReasonUnknown && !model.opaqueRequirement)
        return (DY778REProof){.veto=DY778REReasonPaid};
    DY778REProof merged = DY778REMergeProof(model,panel);
    if (model.veto == DY778REReasonUnknown && panel.veto == DY778REReasonNone &&
        panel.unconditionalExplicit) merged.veto = DY778REReasonNone;
    return merged;
}
static inline bool DY778REClaimLabel(const char *s) {
    return DY778REExact(s,"抢") || DY778RERushPrice(s) || DY778REExact(s,"抢红包") || DY778REExact(s,"立即抢") || DY778REExact(s,"领取") || DY778REExact(s,"立即领取") ||
        DY778REExact(s,"领取红包") || DY778REExact(s,"免费领取") ||
        DY778REExact(s,"免费无条件领取");
}
static inline bool DY778RETerminal(DY778REState s) {
    return s == DY778RESubmitted || s == DY778REReceived || s == DY778RESkipped ||
        s == DY778REExhausted || s == DY778RECancelled;
}
static inline void DY778REInit(DY778RELedger *l) {
    memset(l,0,sizeof(*l)); l->active = -1; l->generation = 1;
}
static inline void DY778RECancel(DY778RELedger *l, DY778REReason reason) {
    ++l->generation; l->running = false; l->stopReason = reason;
    if (l->active >= 0) {
        DY778REEntry *e = &l->entries[l->active];
        if (!DY778RETerminal(e->state)) { e->state = DY778RECancelled; e->reason = reason; }
    }
    l->active = -1;
}
static inline bool DY778REBind(DY778RELedger *l, const char *account, const char *room,
                               bool anonymous, bool identityBlocked, bool enabled, bool foreground) {

    DY778REReason stop = anonymous ? DY778REReasonAnonymous : identityBlocked ? DY778REReasonIdentity : !enabled ? DY778REReasonDisabled :
        !foreground ? DY778REReasonBackground :
        !DY778REValidID(account) || !DY778REValidID(room) ? DY778REReasonContext : DY778REReasonNone;
    if (stop) { DY778RECancel(l,stop); return false; }
    bool changed = strcmp(l->account,account) || strcmp(l->room,room);
    if (changed) {
        DY778RECancel(l,DY778REReasonContext);
        strcpy(l->account,account); strcpy(l->room,room); l->visitPause=DY778REReasonNone;
        for (size_t i=0;i<l->count;i++) l->entries[i].present = false;
    }
    if (l->visitPause) { l->running=false; l->stopReason=l->visitPause; return false; }
    l->running = true; l->stopReason = DY778REReasonNone; return true;
}
static inline bool DY778REInContext(const DY778RELedger *l, const DY778REEntry *e) {
    return !strcmp(l->account,e->account) && !strcmp(l->room,e->room);
}

static inline void DY778REPauseVisit(DY778RELedger *l, DY778REReason reason) {
    if (!reason) return;
    DY778RECancel(l,reason); l->visitPause=reason;
}
static inline void DY778REResumeVisit(DY778RELedger *l) {
    DY778REReason reason=l->visitPause; l->visitPause=DY778REReasonNone;
    if (!reason) return;
    for (size_t i=0;i<l->count;i++) {
        DY778REEntry *e=&l->entries[i];
        if (DY778REInContext(l,e) && !e->claims && e->reason==reason &&
            e->opens<DY778RE_MAX_OPENS && (e->state==DY778RECancelled || e->state==DY778RESkipped)) {
            e->state=DY778REWaiting; e->reason=DY778REReasonNone;
        }
    }
}
static inline bool DY778REWillContinue(const DY778REEntry *e, bool authorized, bool paused) {
    return e && authorized && !paused && e->present && !DY778RETerminal(e->state) &&
        !DY778REHardVeto(e->proof.veto) && e->opens<DY778RE_MAX_OPENS;
}
static inline void DY778REBeginSnapshot(DY778RELedger *l) {
    for (size_t i=0;i<l->count;i++) if (DY778REInContext(l,&l->entries[i])) l->entries[i].present = false;
}
static inline bool DY778REClockValid(const DY778RELedger *l, double now) {
    return isfinite(now) && now>=0 && (!l->observedClockSet || now>=l->observedAt);
}
static inline int DY778REObserve(DY778RELedger *l, const char *box, double remaining,
                                 double now, DY778REProof proof, bool received, bool expired) {
    if (!l->running || !DY778REValidID(box)) return -1;
    if (!DY778REClockValid(l,now)) { DY778RECancel(l,DY778REReasonUnknown); return -1; }
    l->observedAt=now; l->observedClockSet=true;
    int index = -1;
    for (size_t i=0;i<l->count;i++) if (DY778REInContext(l,&l->entries[i]) && !strcmp(l->entries[i].box,box)) { index=(int)i; break; }
    if (index < 0) {
        if (l->count == DY778RE_CAPACITY) return -1;
        index = (int)l->count++; DY778REEntry *e = &l->entries[index];
        memset(e,0,sizeof(*e)); strcpy(e->account,l->account); strcpy(e->room,l->room); strcpy(e->box,box);
    }
    DY778REEntry *e = &l->entries[index]; e->present = true; e->proof = proof;
    if (e->drawClockKnown) {

    } else if (isfinite(remaining) && remaining >= 0 && remaining <= 86400 && isfinite(now+remaining)) {
        double deadline = now + remaining;

        if (!e->deadlineSet || deadline < e->deadline) e->deadline = deadline;
        e->clockKnown = e->deadlineSet = true;
    } else {
        e->clockKnown = false;
    }

    bool retryPrice=e->reason==DY778REReasonPaid &&
        ((proof.veto==DY778REReasonNone && (proof.oneDiamond || proof.requiresPrice)) ||
         (proof.requiresPrice && proof.opaqueRequirement && proof.veto==DY778REReasonUnknown));
    if (e->state==DY778RESkipped && !e->opens && !e->claims &&
        (retryPrice || ((e->reason==DY778REReasonUnknown || e->reason==DY778REReasonProof) && proof.veto==DY778REReasonNone))) {
        e->state=DY778REWaiting; e->reason=DY778REReasonNone;
    }
    if (received) { e->state = DY778REReceived; e->reason = DY778REReasonNone; }
    else if (!DY778RETerminal(e->state)) {
        if (expired) { e->state = DY778RESkipped; e->reason = DY778REReasonExpired; }
        else if (proof.veto && proof.veto != DY778REReasonUnknown) { e->state = DY778RESkipped; e->reason = proof.veto; }
        else if (proof.veto == DY778REReasonUnknown && e->state != DY778REOpening && e->state != DY778REInspecting) {
            e->state = DY778REWaiting; e->reason = DY778REReasonUnknown;
        }
    }
    return index;
}
static inline double DY778RERemaining(const DY778REEntry *e, double now) {
    return e->clockKnown && isfinite(now) ? fmax(0,e->deadline-now) : -1;
}
static inline bool DY778RETimeReady(const DY778REEntry *e, double now) {
    double remaining=DY778RERemaining(e,now);
    return e->inspectAnyTime || (e->clockKnown && (e->joinBeforeDraw ? remaining>0 : remaining==0));
}
static inline bool DY778RETokenValid(const DY778RELedger *l, DY778REToken t) {
    return l->running && t.generation == l->generation && t.serial == l->serial &&
        t.index >= 0 && t.index == l->active && (size_t)t.index < l->count &&
        l->entries[t.index].present && DY778REInContext(l,&l->entries[t.index]);
}

static inline bool DY778REObserveDrawCountdown(DY778RELedger *l, DY778REToken t, double seconds, double now) {
    if (!DY778RETokenValid(l,t) || !DY778REClockValid(l,now) || !isfinite(seconds) ||
        seconds<0 || seconds>86400 || !isfinite(now+seconds)) return false;
    DY778REEntry *e=&l->entries[t.index];
    if (!e->claims) return false;
    double deadline=now+seconds;
    if (!e->drawClockKnown || deadline<e->deadline) e->deadline=deadline;
    e->drawClockKnown=e->clockKnown=e->deadlineSet=true;
    return true;
}
static inline int DY778RENext(const DY778RELedger *l, double now) {
    if (!l->running || l->active >= 0 || !DY778REClockValid(l,now)) return -1;
    int chosen = -1;
    for (size_t i=0;i<l->count;i++) {
        const DY778REEntry *e = &l->entries[i];
        if (!DY778REInContext(l,e) || !e->present || DY778RETerminal(e->state) ||
            !DY778RETimeReady(e,now) || e->opens>=DY778RE_MAX_OPENS ||
            now<e->nextOpenAt || DY778REHardVeto(e->proof.veto)) continue;
        if (chosen<0 || e->deadline<l->entries[chosen].deadline) chosen=(int)i;
    }
    return chosen;
}
static inline bool DY778REAcquire(DY778RELedger *l, int index, double now, DY778REToken *token) {
    if (!token || !l->running || l->active>=0 || index<0 || (size_t)index>=l->count || !DY778REClockValid(l,now)) return false;
    DY778REEntry *e = &l->entries[index];
    if (!e->present || !DY778REInContext(l,e) || DY778RETerminal(e->state) ||
        DY778REHardVeto(e->proof.veto) || !DY778RETimeReady(e,now) ||
        e->opens>=DY778RE_MAX_OPENS || now<e->nextOpenAt) return false;
    e->opens++; e->state=DY778REOpening; e->reason=DY778REReasonNone;
    l->active=index; l->openedAt=l->observedAt=now; l->observedClockSet=true; ++l->serial;
    *token=(DY778REToken){l->generation,l->serial,index}; return true;
}

static inline bool DY778REAcquireResultCheck(DY778RELedger *l, int index, double now, DY778REToken *token) {
    if (!token || !l->running || l->active>=0 || index<0 || (size_t)index>=l->count || !DY778REClockValid(l,now)) return false;
    DY778REEntry *e=&l->entries[index];
    if (!DY778REInContext(l,e) || !e->claims || !e->deadlineSet || e->resultChecks>=2 ||
        now<e->deadline+2 || now<e->nextResultAt) return false;
    e->resultChecks++; e->nextResultAt=now+20; e->present=true;
    l->active=index; l->openedAt=l->observedAt=now; l->observedClockSet=true; ++l->serial;
    *token=(DY778REToken){l->generation,l->serial,index}; return true;
}

static inline bool DY778REDeferUntilClaim(DY778RELedger *l, DY778REToken t, double seconds, double now) {
    if (!DY778RETokenValid(l,t) || !DY778REClockValid(l,now) || !isfinite(seconds) || seconds<0 || seconds>86400) return false;
    DY778REEntry *e=&l->entries[t.index];
    if (e->claims || DY778RETerminal(e->state) || e->deferrals>=4) return false;
    e->deferrals++; if (e->opens) e->opens--;
    e->state=DY778REWaiting; e->reason=DY778REReasonNone;
    e->nextOpenAt=now+fmax(1.0,seconds); e->deadline=now+seconds;
    e->clockKnown=e->deadlineSet=true;
    l->observedAt=now; l->observedClockSet=true; l->active=-1; ++l->serial;
    return true;
}
static inline bool DY778REMarkInspecting(DY778RELedger *l, DY778REToken t) {
    if (!DY778RETokenValid(l,t) || l->entries[t.index].state!=DY778REOpening) return false;
    l->entries[t.index].state=DY778REInspecting; return true;
}
static inline bool DY778RECommitClaim(DY778RELedger *l, DY778REToken t, DY778REProof panel,
                                     bool sameBox, unsigned enabledTargets, double now) {
    if (!DY778RETokenValid(l,t) || !sameBox || enabledTargets!=1 || !DY778REClockValid(l,now) ||
        now<l->openedAt || now-l->openedAt>DY778RE_OPEN_TIMEOUT) return false;
    DY778REEntry *e=&l->entries[t.index];
    if (e->state!=DY778REInspecting || e->claims || !DY778RETimeReady(e,now) ||
        DY778REEligibility(DY778REResolvePanelProof(e->proof,panel))!=DY778REReasonNone) return false;

    l->observedAt=now; l->observedClockSet=true;
    e->submittedOneDiamond=panel.oneDiamond && panel.priceConfirmed;
    e->claims=1; e->state=DY778RESubmitted; e->reason=DY778REReasonNone; return true;
}
static inline bool DY778REFinish(DY778RELedger *l, DY778REToken t, DY778REReason reason, double now, bool retry) {
    if (!DY778RETokenValid(l,t) || !DY778REClockValid(l,now) || now < l->openedAt) return false;
    DY778REEntry *e=&l->entries[t.index];
    if (!DY778RETerminal(e->state)) {
        e->reason=reason;
        if (retry && e->opens<DY778RE_MAX_OPENS) { e->state=DY778REWaiting; e->nextOpenAt=now+DY778RE_RETRY_DELAY; }
        else e->state=retry ? DY778REExhausted : DY778RESkipped;
    }
    l->observedAt=now; l->observedClockSet=true; l->active=-1; return true;
}

static inline void DY778REReleaseActiveForRefresh(DY778RELedger *l, double now) {
    if (l->active<0 || !DY778REClockValid(l,now)) return;
    DY778REEntry *e=&l->entries[l->active];
    if (!DY778RETerminal(e->state)) {
        e->state=e->opens<DY778RE_MAX_OPENS ? DY778REWaiting : DY778REExhausted;
        e->reason=DY778REReasonContext; e->nextOpenAt=now+DY778RE_RETRY_DELAY;
    }
    l->active=-1; l->observedAt=now; l->observedClockSet=true; ++l->serial;
}

static inline void DY778REYieldForDetails(DY778RELedger *l, double now) {
    if (l->active<0 || !DY778REClockValid(l,now)) return;
    DY778REEntry *e=&l->entries[l->active];
    if (!e->claims && !DY778RETerminal(e->state) && e->opens) --e->opens;
    DY778REReleaseActiveForRefresh(l,now);
}

static inline bool DY778REObserveUserClaim(DY778RELedger *l, int index, double now) {
    if (!l->running || l->visitPause || index<0 || (size_t)index>=l->count || !DY778REClockValid(l,now)) return false;
    DY778REEntry *e=&l->entries[index];
    if (!DY778REInContext(l,e) || e->eventSent) return false;
    DY778REYieldForDetails(l,now);
    e->claims=1; e->eventSent=true; e->state=DY778RESubmitted; e->reason=DY778REReasonNone;
    e->waitingEvidenceSet=false;
    l->observedAt=now; l->observedClockSet=true;
    return true;
}

static inline void DY778REEndSnapshot(DY778RELedger *l) {
    if (l->active < 0) return;
    DY778REEntry *e = &l->entries[l->active];
    if (e->present && DY778REInContext(l,e)) return;
    if (!DY778RETerminal(e->state)) { e->state=DY778RECancelled; e->reason=DY778REReasonContext; }
    l->active=-1; ++l->serial;
}

static inline size_t DY778REDisplayStep(size_t selected, size_t count, int direction) {
    if (!count) return 0;
    selected %= count;
    return direction<0 ? (selected ? selected-1 : count-1) : (selected+1)%count;
}
#endif
