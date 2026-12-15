// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DY778_LA_PANEL_POLICY_H
#define DY778_LA_PANEL_POLICY_H
#include <math.h>
#include <stdbool.h>
typedef struct { double width, height, opacity, radius, dim; bool draggable; } DY778LAPanelStyle;
typedef struct { double x, y, width, height, scale; bool valid; } DY778LAPanelGeometry;
static inline double DY778LAPanelClamp(double v,double lo,double hi,double fallback) {
    return isfinite(v) ? fmin(hi,fmax(lo,v)) : fallback;
}
static inline DY778LAPanelStyle DY778LAPanelDefault(void) {
    return (DY778LAPanelStyle){1,1,1,24,.28,true};
}
static inline DY778LAPanelStyle DY778LAPanelNormalize(DY778LAPanelStyle s) {
    s.width=DY778LAPanelClamp(s.width,.78,1.25,1);
    s.height=DY778LAPanelClamp(s.height,.65,1.25,1);
    s.opacity=DY778LAPanelClamp(s.opacity,.65,1,1);
    s.radius=DY778LAPanelClamp(s.radius,0,36,24);
    s.dim=DY778LAPanelClamp(s.dim,0,.6,.28); return s;
}

static inline DY778LAPanelGeometry DY778LAPanelLayout(double w,double h,DY778LAPanelStyle s,double x,double y,bool accessible) {
    DY778LAPanelGeometry g={0};
    if (!isfinite(w)||!isfinite(h)||w<80||h<80) return g;
    s=DY778LAPanelNormalize(s);
    double baseW=fmin(400,fmax(1,w-64)),baseH=fmin(600,h*.74);
    double maxW=w-16,maxH=h-16;
    g.width=fmin(maxW,fmax(fmin(260,baseW),baseW*s.width));
    g.height=fmin(maxH,fmax(fmin(280,baseH),baseH*s.height));
    g.scale=accessible ? 1 : fmin(1,g.width/baseW);
    g.x=8+fmax(0,maxW-g.width)*DY778LAPanelClamp(x,0,1,.5);
    g.y=8+fmax(0,maxH-g.height)*DY778LAPanelClamp(y,0,1,.5);
    g.valid=true; return g;
}
static inline double DY778LAPanelPosition(double origin,double available,double length) {
    double travel=available-16-length;
    return travel>0 ? DY778LAPanelClamp((origin-8)/travel,0,1,.5) : .5;
}
#endif
