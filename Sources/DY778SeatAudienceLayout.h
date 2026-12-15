// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DY778_SEAT_AUDIENCE_LAYOUT_H
#define DY778_SEAT_AUDIENCE_LAYOUT_H

#import <UIKit/UIKit.h>

typedef NS_ENUM(NSUInteger, DY778SeatBadgePosition) {
    DY778SeatBadgeTopLeft, DY778SeatBadgeBottomLeft,
    DY778SeatBadgeTopRight, DY778SeatBadgeBottomRight
};

static inline CGRect DY778SeatBadgeFrame(CGRect available, CGSize size, DY778SeatBadgePosition position) {
    if (CGRectIsEmpty(available) || size.width <= 0 || size.height <= 0 ||
        size.width > available.size.width || size.height > available.size.height) return CGRectNull;
    BOOL right=position==DY778SeatBadgeTopRight || position==DY778SeatBadgeBottomRight;
    BOOL bottom=position==DY778SeatBadgeBottomLeft || position==DY778SeatBadgeBottomRight;
    return CGRectMake(right ? CGRectGetMaxX(available)-size.width : CGRectGetMinX(available),
                      bottom ? CGRectGetMaxY(available)-size.height : CGRectGetMinY(available),
                      size.width,size.height);
}

static inline CGRect DY778SeatClearFrame(CGRect area, CGSize size, DY778SeatBadgePosition position,
                                         const CGRect *occupied, NSUInteger count) {
    CGRect origin=DY778SeatBadgeFrame(area,size,position);
    if (CGRectIsEmpty(origin) || !count) return origin;
    BOOL right=position==DY778SeatBadgeTopRight || position==DY778SeatBadgeBottomRight;
    BOOL bottom=position==DY778SeatBadgeBottomLeft || position==DY778SeatBadgeBottomRight;
    CGRect best=CGRectNull;
    CGFloat distance=2*(area.size.width+area.size.height)+1;
    for (NSUInteger row=0;row<=count;row++) {
        CGRect candidate=origin;
        if (row) candidate.origin.y=bottom ? CGRectGetMinY(occupied[row-1])-size.height : CGRectGetMaxY(occupied[row-1]);
        for (NSUInteger col=0;col<=count;col++) {
            candidate.origin.x=col ? (right ? CGRectGetMinX(occupied[col-1])-size.width : CGRectGetMaxX(occupied[col-1])) : origin.origin.x;
            if (!CGRectContainsRect(area,candidate)) continue;
            CGFloat dx=candidate.origin.x-origin.origin.x, dy=candidate.origin.y-origin.origin.y;
            CGFloat cost=(right ? -dx : dx)+(bottom ? -dy : dy);

            if (col) cost+=area.size.width+area.size.height;
            if (cost>=distance) continue;
            NSUInteger i=0;
            while (i<count && !CGRectIntersectsRect(candidate,occupied[i])) ++i;
            if (i<count) continue;
            if (!cost) return candidate;
            best=candidate; distance=cost;
        }
    }
    return best;
}

#endif
