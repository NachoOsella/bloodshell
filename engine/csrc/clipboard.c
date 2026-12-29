// The clipboard, with wlr-data-control: it is read and written without having focus. Only descriptors
// pass through here; reading and writing them without blocking is Blood's job.
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <fcntl.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "gen/wlr-data-control-unstable-v1.h"
#include "wl.h"

typedef struct zwlr_data_control_offer_v1 Offer;
// From most to least preferred.
static const char *const types[] = {"text/plain;charset=utf-8", "UTF8_STRING", "text/plain", "TEXT", "STRING"};
#define TYPES (int)(sizeof types / sizeof *types)
static const char *const images[] = {"image/png", "image/webp", "image/jpeg", "image/gif"};
#define IMAGES (int)(sizeof images / sizeof *images)
// What a password manager adds, so that nobody keeps it.
#define SECRET "x-kde-passwordManagerHint"

// Who offers it. It connects only when needed: so nobody gets notifications it did not ask for.
static struct wl_registry *registry;
static uint32_t global;
void bs_clipboard_global(struct wl_registry *r, uint32_t name, const char *iface, uint32_t v) {
    if (strcmp(iface, zwlr_data_control_manager_v1_interface.name)) return;
    registry = r;
    global = name;
}

static struct zwlr_data_control_manager_v1 *mgr;
static struct zwlr_data_control_device_v1 *device;
static struct zwlr_data_control_source_v1 *source;  // what was copied here, until someone copies something else
static Offer *offer;                                // what is copied now

// The types to ask for each offer travel as its data: the text in the first byte and the image in the second, shifted
// by 1, with 0 for none; and a bit for what is secret.
#define TEXT_OF(v) ((int)((v) & 255))
#define IMAGE_OF(v) ((int)((v) >> 8 & 255))
#define SECRET_BIT (1 << 16)
static intptr_t offered(Offer *o) { return o ? (intptr_t)zwlr_data_control_offer_v1_get_user_data(o) : 0; }
static int better(const char *type, const char *const *list, int n, int best) {
    for (int i = 0; i < n; i++) if (!strcmp(type, list[i]) && (best == 0 || i + 1 < best)) return i + 1;
    return best;
}
static void offer_type(void *d, Offer *o, const char *type) {
    intptr_t v = offered(o);
    intptr_t now = better(type, types, TYPES, TEXT_OF(v)) | better(type, images, IMAGES, IMAGE_OF(v)) << 8;
    now |= !strcmp(type, SECRET) ? SECRET_BIT : v & SECRET_BIT;
    if (now != v) zwlr_data_control_offer_v1_set_user_data(o, (void *)now);
}
static const struct zwlr_data_control_offer_v1_listener offer_listener = {offer_type};

static void drop_offer(void) {
    if (offer) zwlr_data_control_offer_v1_destroy(offer);
    offer = NULL;
}
// Bits: 1 there is text, 2 there is an image, 4 it is secret.
int32_t bs_clipboard_has(void) {
    intptr_t v = offered(offer);
    return (TEXT_OF(v) ? 1 : 0) | (IMAGE_OF(v) ? 2 : 0) | (v & SECRET_BIT ? 4 : 0);
}
static void on_offer(void *d, struct zwlr_data_control_device_v1 *dev, Offer *o) { zwlr_data_control_offer_v1_add_listener(o, &offer_listener, NULL); }
static void on_selection(void *d, struct zwlr_data_control_device_v1 *dev, Offer *o) {
    drop_offer();
    offer = o;
    bs_shared_event(EV_CLIPBOARD, 0, bs_clipboard_has());
}
static void on_finished(void *d, struct zwlr_data_control_device_v1 *dev) {
    drop_offer();
    zwlr_data_control_device_v1_destroy(dev);
    device = NULL;
}
static void on_primary(void *d, struct zwlr_data_control_device_v1 *dev, Offer *o) { if (o) zwlr_data_control_offer_v1_destroy(o); }
static const struct zwlr_data_control_device_v1_listener device_listener = {on_offer, on_selection, on_finished, on_primary};

// Starts watching: 0, and the current contents arrive as an event; 1 if it was already watching; -1 if the
// compositor does not allow it.
int32_t bs_clipboard_open(void) {
    if (device) return 1;
    if (!mgr && registry) mgr = wl_registry_bind(registry, global, &zwlr_data_control_manager_v1_interface, 1);
    if (!mgr || !bs_shared_seat()) return -1;
    device = zwlr_data_control_manager_v1_get_data_device(mgr, bs_shared_seat());
    zwlr_data_control_device_v1_add_listener(device, &device_listener, NULL);
    return 0;
}
// Stops watching. If what was copied is from here, it cannot be done yet and does nothing.
int32_t bs_clipboard_close(void) {
    if (source) return -1;
    drop_offer();
    if (device) zwlr_data_control_device_v1_destroy(device);
    device = NULL;
    return 0;
}

// Which of the images it is, from 1, or 0.
int32_t bs_clipboard_image(void) { return IMAGE_OF(offered(offer)); }

// A descriptor the copied text, or the image, will arrive through, or -1.
int32_t bs_clipboard_read(int32_t image) {
    int p[2];
    int type = image ? IMAGE_OF(offered(offer)) : TEXT_OF(offered(offer));
    if (!type || pipe2(p, O_CLOEXEC) < 0) return -1;
    zwlr_data_control_offer_v1_receive(offer, (image ? images : types)[type - 1], p[1]);
    wl_display_flush(bs_shared_display());
    close(p[1]);
    fcntl(p[0], F_SETFL, O_NONBLOCK);
    return p[0];
}

static void source_send(void *d, struct zwlr_data_control_source_v1 *s, const char *type, int32_t fd) {
    if (s != source) { close(fd); return; }
    fcntl(fd, F_SETFL, O_NONBLOCK);
    fcntl(fd, F_SETFD, FD_CLOEXEC);
    bs_shared_event(EV_CLIPBOARD_SEND, 0, fd);
}
static void source_cancelled(void *d, struct zwlr_data_control_source_v1 *s) {
    zwlr_data_control_source_v1_destroy(s);
    if (s != source) return;
    source = NULL;
    bs_shared_event(EV_CLIPBOARD_LOST, 0, 0);
}
static const struct zwlr_data_control_source_v1_listener source_listener = {source_send, source_cancelled};

// Starts offering a text, or with `image` one of those types. Each program that pastes it arrives as an event with
// where to write it.
int32_t bs_clipboard_own(int32_t image) {
    if (image < 0 || image > IMAGES) return -1;
    if (bs_clipboard_open() < 0) return -1;
    // The previous one gets its "cancelled" and is destroyed there.
    source = zwlr_data_control_manager_v1_create_data_source(mgr);
    zwlr_data_control_source_v1_add_listener(source, &source_listener, NULL);
    if (image) zwlr_data_control_source_v1_offer(source, images[image - 1]);
    else for (int i = 0; i < TYPES; i++) zwlr_data_control_source_v1_offer(source, types[i]);
    zwlr_data_control_device_v1_set_selection(device, source);
    return 0;
}
