// 项目许可见 LICENSE，第三方声明见 NOTICE。
#pragma once
#include <stdbool.h>
#include <math.h>
#include <string.h>

static inline bool DY778UsagePreviouslyAccepted(bool accepted, const char *revision) {
    return accepted || (revision && (!strcmp(revision, "1.0-6.usage.v1") || !strcmp(revision, "1.0-7.usage.v1")));
}

typedef struct {
    double elapsed;
    double last;
    bool reading;
} DY778UsageReadingClock;

static inline void DY778UsageReadingUpdate(DY778UsageReadingClock *clock, double now, bool reading) {
    if (!isfinite(now)) return;
    if (clock->reading && now > clock->last)
        clock->elapsed = fmin(5.0, clock->elapsed + now - clock->last);
    clock->last = now;
    clock->reading = reading;
}
static inline unsigned DY778UsageReadingRemaining(const DY778UsageReadingClock *clock) {
    return (unsigned)ceil(fmax(0.0, 5.0 - clock->elapsed));
}
static inline bool DY778UsageReadingCanConfirm(const DY778UsageReadingClock *clock) {
    return clock->reading && DY778UsageReadingRemaining(clock) == 0;
}
