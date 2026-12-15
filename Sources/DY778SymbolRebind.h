// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DY778Fishhook_h
#define DY778Fishhook_h

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

struct dy778_rebinding {
    const char *name;
    void *replacement;
    void **replaced;
};

struct dy778_rebinding_status {
    uint64_t symbol_matches;
    uint64_t successful_writes;
    uint64_t protection_failures;
};

int dy778_rebind_symbols(struct dy778_rebinding rebindings[], size_t count);

/// 返回当前已加载镜像及后续镜像中的实际匹配/写入计数。
int dy778_rebinding_status_for_name(const char *name, struct dy778_rebinding_status *status);

#ifdef __cplusplus
}
#endif

#endif
