// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DY778_FEED_GESTURE_POLICY_H
#define DY778_FEED_GESTURE_POLICY_H
#include <math.h>
typedef enum { DY778FeedGestureNative, DY778FeedGestureTopTabs, DY778FeedGestureAuthor } DY778FeedGestureRegion;
static inline DY778FeedGestureRegion DY778FeedGestureClassify(double width,double height,double top,double bottom,
    double x,double y,double dx,double dy) {
    if (!isfinite(width) || !isfinite(height) || !isfinite(top) || !isfinite(bottom) || !isfinite(x) ||
        !isfinite(y) || !isfinite(dx) || !isfinite(dy) || width<200 || height<=width || top<0 || bottom<0 ||
        top+bottom>=height || x<0 || x>width || y<top || y>=height-bottom || fabs(dx)<2 || fabs(dx)<fabs(dy)*1.5)
        return DY778FeedGestureNative;
    if (y<top+(height-top-bottom)*.5) return DY778FeedGestureTopTabs;
    return dx<0 ? DY778FeedGestureAuthor : DY778FeedGestureNative;
}
#endif
