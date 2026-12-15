// 项目许可见 LICENSE，第三方声明见 NOTICE。
#pragma once
#include <math.h>

static inline double DY778PKSeam(double width, double left, double leftEnd, double right, double rightEnd) {
    if (!(width>0 && fabs(left)<=2 && fabs(width-rightEnd)<=2 && leftEnd>left && rightEnd>right &&
          leftEnd<width && right>0 && right-leftEnd<=2 && leftEnd-right<=fmin(40,width*.18))) return NAN;
    return (leftEnd+right)*.5;
}

static inline double DY778PKPillWidth(double x, double leadingEnd, double trailingStart, double digits, double scale) {
    if (!isfinite(x) || !(digits>0 && scale>0)) return 0;
    double space=floor(2*(fmin(x-leadingEnd,trailingStart-x)-3));
    return space<ceil(digits*.74)+4 ? 0 : fmin(space,ceil(digits+10*scale));
}
