// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DY778ShareCardLayout_h
#define DY778ShareCardLayout_h
#include <math.h>
#include <stdbool.h>

static inline double DY778ShareCardClamp(double value,double low,double high,double fallback) {
    return fmin(high,fmax(low,isfinite(value) ? value : fallback));
}

static inline double DY778ShareCardScale(double width,double height) {
    width=DY778ShareCardClamp(width,.72,.94,.90);
    height=DY778ShareCardClamp(height,.65,.95,.84);
    return DY778ShareCardClamp(sqrt((width/.90)*(height/.84)),.84,1.18,1);
}
static inline double DY778ShareCardHeight(double content,double chrome,double available,double fraction) {
    available=isfinite(available) && available>0 ? available : 1;
    content=isfinite(content) ? fmax(0,content) : 0;
    chrome=isfinite(chrome) ? fmax(0,chrome) : 0;
    double limit=available*DY778ShareCardClamp(fraction,.65,.95,.84);
    return fmin(limit,fmax(180,ceil(content)+chrome));
}

static inline bool DY778ShareCardPairsChips(bool statistic, bool nextStatistic) {
    return statistic && nextStatistic;
}
static inline bool DY778ShareCardStacksDownload(double width,double buttonWidth,double scale,bool accessibility) {
    return accessibility || width < buttonWidth+110*scale;
}
#endif
