#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <string.h>

typedef void *(*vm_mode_new_fn)(int width, int height, float refresh_rate);

/*
 * Work around upstream mutter divide-by-zero in meta-wayland-presentation-time.c:
 * passive virtual monitors created with refresh_rate == 0.0f produce
 * (uint32_t)(0.5 + 1e9 / 0.0f) == UINT32_MAX (~4.295s) on AArch64, throttling
 * GTK 4.24+ apps to ~0.23 FPS.
 */
void *meta_virtual_mode_info_new(int width, int height, float refresh_rate) {
    static vm_mode_new_fn real_fn = NULL;

    if (real_fn == NULL) {
        void *sym = dlsym(RTLD_NEXT, "meta_virtual_mode_info_new");
        if (sym != NULL) {
            memcpy(&real_fn, &sym, sizeof(real_fn));
        }
    }
    if (real_fn == NULL) {
        return NULL;
    }

    if (program_invocation_short_name != NULL &&
        strcmp(program_invocation_short_name, "gnome-shell") == 0 &&
        !(refresh_rate > 0.0f)) {
        refresh_rate = 60.0f;
    }

    return real_fn(width, height, refresh_rate);
}
