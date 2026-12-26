#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <stdlib.h>
#include <string.h>

typedef void *(*vm_mode_new_fn)(int width, int height, float refresh_rate);

/*
 * Parse a decimal refresh rate in pure ASCII (locale-independent, no libm)
 * and accept values in [30, 240] Hz.
 */
static int parse_refresh_rate(const char *s, float *out) {
    const char *p = s;
    double val = 0.0;
    double scale = 0.1;
    int has_int_digit = 0;

    if (p == NULL) {
        return 0;
    }
    while (*p == ' ' || *p == '\t') {
        p++;
    }
    while (*p >= '0' && *p <= '9') {
        has_int_digit = 1;
        val = val * 10.0 + (double)(*p - '0');
        if (val > 1000.0) {
            return 0;
        }
        p++;
    }
    if (!has_int_digit) {
        return 0;
    }
    if (*p == '.') {
        int has_frac_digit = 0;
        p++;
        while (*p >= '0' && *p <= '9') {
            has_frac_digit = 1;
            val += (double)(*p - '0') * scale;
            scale *= 0.1;
            p++;
        }
        if (!has_frac_digit) {
            return 0;
        }
    }
    while (*p == ' ' || *p == '\t') {
        p++;
    }
    if (*p != '\0' || val < 30.0 || val > 240.0) {
        return 0;
    }
    *out = (float)val;
    return 1;
}

static float resolve_refresh_rate(void) {
    const char *env = getenv("MUTTER_VIRTUAL_REFRESH_RATE");
    float rate = 60.0f;

    if (parse_refresh_rate(env, &rate)) {
        return rate;
    }
    return 60.0f;
}

/*
 * Work around upstream mutter divide-by-zero in meta-wayland-presentation-time.c:
 * passive virtual monitors created with refresh_rate == 0.0f produce
 * (uint32_t)(0.5 + 1e9 / 0.0f) == UINT32_MAX (~4.295s) on AArch64, throttling
 * GTK 4.24+ apps to ~0.23 FPS. Uses MUTTER_VIRTUAL_REFRESH_RATE (30..240,
 * default 60.0f).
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
        refresh_rate = resolve_refresh_rate();
    }

    return real_fn(width, height, refresh_rate);
}
