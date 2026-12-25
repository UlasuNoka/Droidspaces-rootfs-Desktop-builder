#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <string.h>

/* Clutter: enum ClutterEventType */
#define CLUTTER_TOUCH_BEGIN 9

typedef void (*stage_event_fn)(void *stage, void *event);
typedef int (*event_type_fn)(const void *event);
typedef void (*process_queued_events_fn)(void *stage);

static stage_event_fn resolve_next_stage_event(void) {
    void *sym = dlsym(RTLD_NEXT, "clutter_stage_handle_event");
    stage_event_fn fn = NULL;

    if (sym != NULL) {
        memcpy(&fn, &sym, sizeof(fn));
    }
    return fn;
}

static event_type_fn resolve_event_type(void) {
    void *sym = dlsym(RTLD_DEFAULT, "clutter_event_type");
    event_type_fn fn = NULL;

    if (sym != NULL) {
        memcpy(&fn, &sym, sizeof(fn));
    }
    return fn;
}

static process_queued_events_fn resolve_process_queued_events(void) {
    void *sym = dlsym(RTLD_DEFAULT, "_clutter_stage_process_queued_events");
    process_queued_events_fn fn = NULL;

    if (sym != NULL) {
        memcpy(&fn, &sym, sizeof(fn));
    }
    return fn;
}

/*
 * Work around upstream mutter race where CLUTTER_TOUCH_BEGIN is queued while a
 * grab is active, so a subsequent CLUTTER_TOUCH_UPDATE/END filtered before the
 * next frame tick removes touch_info before handle_touch_begin() runs.
 */
void clutter_stage_handle_event(void *stage, void *event) {
    static stage_event_fn real_handle_event = NULL;
    static event_type_fn get_event_type = NULL;
    static process_queued_events_fn process_queued = NULL;
    static __thread int flushing = 0;

    if (real_handle_event == NULL) {
        real_handle_event = resolve_next_stage_event();
    }
    if (real_handle_event == NULL) {
        return;
    }

    real_handle_event(stage, event);

    if (flushing || stage == NULL || event == NULL) {
        return;
    }
    if (program_invocation_short_name == NULL ||
        strcmp(program_invocation_short_name, "gnome-shell") != 0) {
        return;
    }

    if (get_event_type == NULL) {
        get_event_type = resolve_event_type();
    }
    if (process_queued == NULL) {
        process_queued = resolve_process_queued_events();
    }
    if (get_event_type == NULL || process_queued == NULL) {
        return;
    }

    if (get_event_type(event) == CLUTTER_TOUCH_BEGIN) {
        flushing = 1;
        process_queued(stage);
        flushing = 0;
    }
}
