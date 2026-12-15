// 项目许可见 LICENSE，第三方声明见 NOTICE。
#pragma once
#import <Foundation/Foundation.h>
#include <math.h>

typedef enum {
    DY778TaskImmediate, DY778TaskRemaining, DY778TaskAfterEntry
} DY778TaskTimingMode;
typedef struct {
    DY778TaskTimingMode mode;
    double seconds;
} DY778TaskTiming;

static inline BOOL DY778TaskSecondsValid(double seconds) {
    return isfinite(seconds) && seconds>=1 && seconds<=86400 && floor(seconds)==seconds;
}
static inline BOOL DY778TaskSecondsTextValid(NSString *text) {
    return text.length && text.length<=5 &&
        [text rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789"] invertedSet]].location==NSNotFound &&
        DY778TaskSecondsValid(text.doubleValue);
}
static inline DY778TaskTiming DY778MakeTiming(NSString *name,double remaining,double afterEntry) {
    if ([name isEqual:@"remaining"]) return (DY778TaskTiming){DY778TaskRemaining,DY778TaskSecondsValid(remaining) ? remaining : 30};
    if ([name isEqual:@"entry"]) return (DY778TaskTiming){DY778TaskAfterEntry,DY778TaskSecondsValid(afterEntry) ? afterEntry : 10};
    return (DY778TaskTiming){DY778TaskImmediate,0};
}

#define DY778TimingFor(prefix) DY778MakeTiming(DY778String(prefix @".timing"), DY778Number(prefix @".remainingSeconds"), DY778Number(prefix @".entrySeconds"))

static inline double DY778TaskWait(DY778TaskTiming timing,double remaining,double elapsed) {
    if (timing.mode==DY778TaskImmediate) return 0;
    double clock=timing.mode==DY778TaskAfterEntry ? elapsed : remaining;
    if (!isfinite(clock) || clock<0) return INFINITY;
    return fmax(0,timing.mode==DY778TaskAfterEntry ? timing.seconds-clock : clock-timing.seconds);
}
