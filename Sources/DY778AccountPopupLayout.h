// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DY778_ACCOUNT_POPUP_LAYOUT_H
#define DY778_ACCOUNT_POPUP_LAYOUT_H
#include <math.h>
typedef struct { double x,y,width,height,tableHeight; } DY778AccountPopupFrame;
static inline DY778AccountPopupFrame DY778AccountPopupLayout(double width,double height,double top,double bottom,double left,double right,unsigned long rows,double rowHeight,double contentWidth) {
    double availableWidth=fmax(1,width-left-right-28), availableHeight=fmax(1,height-top-bottom-86);
    double cardWidth=fmin(fmin(320,fmax(248,contentWidth)),availableWidth);
    double headerHeight=fmax(48,rowHeight-8);
    double cardHeight=fmin(availableHeight,fmin(fmax(1,rows)*fmax(56,rowHeight)+headerHeight,fmax(128,height*.62)));
    return (DY778AccountPopupFrame){fmax(left+14,width-right-cardWidth-14),fmax(top+12,height-bottom-61-cardHeight),cardWidth,cardHeight,fmax(0,cardHeight-headerHeight)};
}
#endif
