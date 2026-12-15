// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DY778CommentExpandPolicy_h
#define DY778CommentExpandPolicy_h
#include <stdbool.h>
#include <stdint.h>

typedef struct {
    uint64_t ticket;
    unsigned attempts;
    bool pending;
    bool dispatched;
    bool resolved;
    bool userSelected;
} DY778CommentExpandState;

static inline void DY778CommentExpandCancel(DY778CommentExpandState *state) {
    state->ticket++;
    state->pending = false;
    state->dispatched = false;
}
static inline uint64_t DY778CommentExpandBegin(DY778CommentExpandState *state, bool enabled, bool visible) {
    if (!enabled || !visible || state->pending || state->resolved || state->userSelected || state->attempts >= 3) return 0;
    state->pending = true;
    state->dispatched = false;
    return ++state->ticket;
}
static inline bool DY778CommentExpandCurrent(const DY778CommentExpandState *state, uint64_t ticket) {
    return ticket && state->pending && state->ticket == ticket && !state->userSelected;
}
static inline bool DY778CommentExpandDispatch(DY778CommentExpandState *state, uint64_t ticket) {
    if (!DY778CommentExpandCurrent(state, ticket) || state->dispatched || state->attempts >= 3) return false;
    state->attempts++;
    state->dispatched = true;
    return true;
}
static inline void DY778CommentExpandUser(DY778CommentExpandState *state) {
    DY778CommentExpandCancel(state);
    state->userSelected = true;
}
static inline void DY778CommentExpandFinish(DY778CommentExpandState *state, uint64_t ticket, bool expanded) {
    if (!DY778CommentExpandCurrent(state, ticket)) return;
    state->pending = false;
    state->dispatched = false;
    state->resolved = expanded;
}
#endif
