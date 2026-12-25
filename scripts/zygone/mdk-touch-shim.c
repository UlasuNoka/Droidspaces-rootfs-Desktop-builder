#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <stdarg.h>
#include <stddef.h>
#include <string.h>

/* libei: enum ei_device_capability */
#define EI_DEVICE_CAP_TOUCH 8
#define MAX_CAPS 15

typedef void (*ei_seat_caps_fn)(void *seat, ...);

static ei_seat_caps_fn resolve_next_symbol(const char *name) {
    void *sym = dlsym(RTLD_NEXT, name);
    ei_seat_caps_fn fn = NULL;

    if (sym != NULL) {
        memcpy(&fn, &sym, sizeof(fn));
    }
    return fn;
}

void ei_seat_unbind_capabilities(void *seat, ...) {
    int caps[MAX_CAPS];
    size_t n = 0;
    va_list ap;

    va_start(ap, seat);
    while (n < MAX_CAPS) {
        int cap = va_arg(ap, int);
        if (cap == 0) {
            break;
        }
        caps[n++] = cap;
    }
    va_end(ap);

    /*
     * Keep touch, pointer, and keyboard simultaneously bound in mutter-devkit
     * under Zygone instead of letting it unbind EI_DEVICE_CAP_TOUCH.
     */
    if (program_invocation_short_name != NULL &&
        strcmp(program_invocation_short_name, "mutter-devkit") == 0) {
        int filtered[MAX_CAPS];
        size_t out_n = 0;
        int saw_touch = 0;

        for (size_t i = 0; i < n; i++) {
            if (caps[i] == EI_DEVICE_CAP_TOUCH) {
                saw_touch = 1;
            } else {
                filtered[out_n++] = caps[i];
            }
        }
        if (saw_touch) {
            ei_seat_caps_fn real_bind = resolve_next_symbol("ei_seat_bind_capabilities");
            if (real_bind != NULL) {
                real_bind(seat, EI_DEVICE_CAP_TOUCH, (void *)0);
            }
            if (out_n == 0) {
                return;
            }
            for (size_t i = 0; i < out_n; i++) {
                caps[i] = filtered[i];
            }
            n = out_n;
        }
    }

    ei_seat_caps_fn real_unbind = resolve_next_symbol("ei_seat_unbind_capabilities");
    if (real_unbind == NULL) {
        return;
    }

    switch (n) {
    case 0:
        real_unbind(seat, (void *)0);
        break;
    case 1:
        real_unbind(seat, caps[0], (void *)0);
        break;
    case 2:
        real_unbind(seat, caps[0], caps[1], (void *)0);
        break;
    case 3:
        real_unbind(seat, caps[0], caps[1], caps[2], (void *)0);
        break;
    case 4:
        real_unbind(seat, caps[0], caps[1], caps[2], caps[3], (void *)0);
        break;
    case 5:
        real_unbind(seat, caps[0], caps[1], caps[2], caps[3], caps[4], (void *)0);
        break;
    case 6:
        real_unbind(seat, caps[0], caps[1], caps[2], caps[3], caps[4], caps[5],
                    (void *)0);
        break;
    case 7:
        real_unbind(seat, caps[0], caps[1], caps[2], caps[3], caps[4], caps[5],
                    caps[6], (void *)0);
        break;
    case 8:
        real_unbind(seat, caps[0], caps[1], caps[2], caps[3], caps[4], caps[5],
                    caps[6], caps[7], (void *)0);
        break;
    default:
        for (size_t i = 0; i < n; i++) {
            real_unbind(seat, caps[i], (void *)0);
        }
        break;
    }
}
