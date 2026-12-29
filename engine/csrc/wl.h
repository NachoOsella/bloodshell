// What the C layers that talk over the same Wayland connection share.
#ifndef BS_WL_H
#define BS_WL_H
#include <stdint.h>
#include <wayland-client.h>
struct wl_display *bs_shared_display(void);
struct wl_seat *bs_shared_seat(void);
struct wl_shm *bs_shared_shm(void);
struct wl_surface *bs_shared_surface(uint32_t id);
// The last click or key, if it was just now, and the surface it was on (NULL if it closed). 0 if there is none.
uint32_t bs_shared_input(struct wl_surface **on);
typedef struct { int fd; void *px; size_t len; uint32_t stride; int slow; } Direct;
const char *bs_gpu_node(void);
struct wl_buffer *bs_direct_new(struct wl_registry *registry, uint32_t name, int w, int h, Direct *out);
void bs_direct_close(void);
int bs_direct_driver(void);
int bs_direct_sync(int fd, int end);
// Output by its number in the event queue, with its current transform.
struct wl_output *bs_shared_output(int32_t id, int32_t *transform);
const char *bs_shared_output_name(struct wl_output *out);
// Gives back the keymap and compose table when no surface holds the keyboard.
void bs_keyboard_rest(void);
// Text of the last key delivered.
char *bs_shared_text(void);
void bs_shared_event(uint32_t kind, uint32_t id, int32_t a);
// Each layer looks at the protocols the compositor announces and keeps its own.
void bs_capture_global(struct wl_registry *r, uint32_t name, const char *iface, uint32_t version);
void bs_clipboard_global(struct wl_registry *r, uint32_t name, const char *iface, uint32_t version);
// The handle of a foreign window, and its text number `which`; NULL if it is no longer there.
struct zwlr_foreign_toplevel_handle_v1 *bs_windows_handle(uint32_t id);
const char *bs_windows_name(uint32_t id, int which, int *twin);
void bs_session_global(struct wl_registry *r, uint32_t name, const char *iface, uint32_t version);
void bs_windows_global(struct wl_registry *r, uint32_t name, const char *iface, uint32_t version);
void bs_spaces_global(struct wl_registry *r, uint32_t name, const char *iface, uint32_t version);
enum {
    EV_CLIPBOARD = 17,  // a=what was copied: bits 1 text, 2 image, 4 secret
    EV_CLIPBOARD_SEND,  // a=descriptor to write the copied data to here
    EV_CLIPBOARD_LOST,  // another program copied something
    EV_CAPTURE,         // id=request, a=1 if it was saved
    EV_WINDOWS,         // some window that is not ours changed
    EV_LOCK,            // a=1 the session was locked, 0 the compositor refused or ended the lock
    EV_IDLE,            // id=function, a=1 nobody touches anything, 0 somebody came back
    EV_SHORTCUT,        // id=function, a=1 pressed, 0 released
    EV_LIVE,            // id=picture, a=width and b=height of the original; 0 if it cannot go on
    EV_SPACES,          // some workspace changed
    EV_MODS,            // a=1 if Caps Lock is on
    EV_TOUCH,           // id=surface, a=0 a finger went down, 1 moved, 2 up, 3 the compositor took it; x, y
};
#endif
