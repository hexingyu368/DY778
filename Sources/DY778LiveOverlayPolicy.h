// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DY778_LIVE_OVERLAY_POLICY_H
#define DY778_LIVE_OVERLAY_POLICY_H
#include <stdbool.h>
#include <math.h>

typedef struct { double x, y, width, height; } DY778OverlayRect;

static inline DY778OverlayRect DY778OverlayFrame(int role, DY778OverlayRect safe, double width, double height) {
    const double slot = 48, gap = 16, stack = safe.height >= 260 ? 4 * slot + 3 * gap : 3 * slot + 2 * gap;
    DY778OverlayRect empty = {0, 0, 0, 0};
    if (role < 0 || role > 4 || !isfinite(safe.x) || !isfinite(safe.y) ||
        !isfinite(safe.width) || !isfinite(safe.height) || !isfinite(width) || !isfinite(height) ||
        width <= 0 || height <= 0 || width > 106 || height > slot ||
        safe.width < width + 20 || safe.height < stack + 20) return empty;
    double available = safe.height - 20;
    double top = safe.y + 10 + fmax(0, fmin(available - stack, available * .28 - slot / 2));
    bool secondColumn=(role==3 && safe.height<260) ||
        (role==4 && top+4*(slot+gap)+slot>safe.y+safe.height-10);
    double x=safe.x+safe.width-10-width-(secondColumn ? 122 : 0);
    if (x<safe.x+10) return empty;
    return (DY778OverlayRect){x,top+(secondColumn ? (role==4 ? 1 : 2) : role)*(slot+gap)+(slot-height)/2,width,height};
}

static inline bool DY778OverlayRectValid(DY778OverlayRect r) {
    return isfinite(r.x) && isfinite(r.y) && isfinite(r.width) && isfinite(r.height) && r.width>0 && r.height>0;
}
static inline bool DY778OverlayCollides(DY778OverlayRect a,DY778OverlayRect b,double gap) {
    return a.x < b.x+b.width+gap && a.x+a.width+gap > b.x &&
        a.y < b.y+b.height+gap && a.y+a.height+gap > b.y;
}
static inline DY778OverlayRect DY778OverlayAvoid(DY778OverlayRect preferred,DY778OverlayRect available,
                                                 const DY778OverlayRect *occupied,unsigned count) {
    DY778OverlayRect empty={0,0,0,0};
    if (!DY778OverlayRectValid(preferred) || !DY778OverlayRectValid(available) || count>16 || (count && !occupied) ||
        preferred.width>available.width || preferred.height>available.height) return empty;
    double minX=available.x,maxX=available.x+available.width-preferred.width;
    double minY=available.y,maxY=available.y+available.height-preferred.height;
    preferred.x=fmax(minX,fmin(maxX,preferred.x)); preferred.y=fmax(minY,fmin(maxY,preferred.y));
    double xs[35]={preferred.x,minX,maxX},ys[35]={preferred.y,minY,maxY}; unsigned n=3;
    for (unsigned i=0;i<count;i++) {
        if (!DY778OverlayRectValid(occupied[i])) return empty;
        xs[n]=occupied[i].x-preferred.width-8; ys[n++]=occupied[i].y-preferred.height-8;
        xs[n]=occupied[i].x+occupied[i].width+8; ys[n++]=occupied[i].y+occupied[i].height+8;
    }
    double score=INFINITY; DY778OverlayRect best=empty;
    for (unsigned x=0;x<n;x++) for (unsigned y=0;y<n;y++) {
        if (xs[x]<minX || xs[x]>maxX || ys[y]<minY || ys[y]>maxY) continue;
        DY778OverlayRect candidate={xs[x],ys[y],preferred.width,preferred.height}; bool clear=true;
        for (unsigned i=0;i<count;i++) if (DY778OverlayCollides(candidate,occupied[i],8)) { clear=false; break; }
        double dx=xs[x]-preferred.x,dy=ys[y]-preferred.y,d=dx*dx+dy*dy;
        if (clear && d<score) { best=candidate; score=d; }
    }
    return best;
}

static inline DY778OverlayRect DY778OverlayAvoidAtEdges(DY778OverlayRect preferred,DY778OverlayRect available,
                                                        const DY778OverlayRect *occupied,unsigned count) {
    if (!DY778OverlayRectValid(preferred) || !DY778OverlayRectValid(available) || preferred.width>available.width)
        return (DY778OverlayRect){0,0,0,0};
    DY778OverlayRect left=available,right=available;
    left.width=right.width=preferred.width;
    right.x=available.x+available.width-preferred.width;
    DY778OverlayRect a=DY778OverlayAvoid(preferred,left,occupied,count),b=DY778OverlayAvoid(preferred,right,occupied,count);
    if (!DY778OverlayRectValid(a)) return b;
    if (!DY778OverlayRectValid(b)) return a;
    double ax=a.x-preferred.x,ay=a.y-preferred.y,bx=b.x-preferred.x,by=b.y-preferred.y;
    return ax*ax+ay*ay<=bx*bx+by*by ? a : b;
}

static inline bool DY778OverlayHidden(bool roomHidden, bool eligible, bool modal) {
    return roomHidden || !eligible || modal;
}
static inline bool DY778OverlayLuckyEligible(bool enabled, bool status, bool identityBlocked, bool guest) {
    return enabled && status && !identityBlocked && !guest;
}
static inline bool DY778OverlayTouchAllowed(bool current, bool active, bool modal, bool editing, bool control) {
    return current && active && !modal && !editing && !control;
}

typedef enum { DY778OverlayTouchDown, DY778OverlayTouchMove, DY778OverlayTouchUp,
    DY778OverlayTouchCancel, DY778OverlayTouchTimeout } DY778OverlayTouchEvent;
typedef struct {
    unsigned active, taps;
    bool paired, releasing, failed, recognized;
    double began, ended;
} DY778OverlayTouchState;

static inline void DY778OverlayTouchStep(DY778OverlayTouchState *s, DY778OverlayTouchEvent event,
                                         unsigned active, double now, double travel) {
    if (s->failed || s->recognized) return;
    if (event == DY778OverlayTouchTimeout) { s->failed = true; return; }
    if (event == DY778OverlayTouchCancel || !isfinite(now) || !isfinite(travel) || travel > 14 ||
        active > 2 || (s->active && (now < s->began || now - s->began > .30)) ||
        (!s->active && s->taps && (now < s->ended || now - s->ended > .35))) {
        s->failed = true; return;
    }
    if (event == DY778OverlayTouchDown) {
        if (active <= s->active || s->releasing) { s->failed = true; return; }
        if (!s->active) { s->began = now; s->paired = false; }
        if (active == 2) {
            if (now - s->began > .12) { s->failed = true; return; }
            s->paired = true;
        }
    } else if (event == DY778OverlayTouchUp) {
        if (!s->paired || active >= s->active) { s->failed = true; return; }
        s->releasing = true;
        if (!active) {
            s->taps++; s->ended = now; s->releasing = false;
            s->recognized = s->taps == 2;
        }
    }
    s->active = active;
}
#endif
