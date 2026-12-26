// El portapapeles, con wlr-data-control: se lee y se escribe sin tener el foco. Acá solo pasan
// descriptores; leerlos y escribirlos sin bloquear es de Blood.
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
// De más a menos preferido.
static const char *const types[] = {"text/plain;charset=utf-8", "UTF8_STRING", "text/plain", "TEXT", "STRING"};
#define TYPES (int)(sizeof types / sizeof *types)

// Quién lo ofrece. Se conecta recién cuando hace falta: así nadie recibe avisos que no pidió.
static struct wl_registry *registry;
static uint32_t global;
void bs_clipboard_global(struct wl_registry *r, uint32_t name, const char *iface, uint32_t v) {
    if (strcmp(iface, zwlr_data_control_manager_v1_interface.name)) return;
    registry = r;
    global = name;
}

static struct zwlr_data_control_manager_v1 *mgr;
static struct zwlr_data_control_device_v1 *device;
static struct zwlr_data_control_source_v1 *source;  // lo copiado acá, mientras nadie copie otra cosa
static Offer *offer;                                // lo que hay copiado

// El tipo que se va a pedir de cada oferta viaja como su dato, corrido en 1; 0 es que no hay texto.
static void offer_type(void *d, Offer *o, const char *type) {
    intptr_t best = (intptr_t)zwlr_data_control_offer_v1_get_user_data(o);
    for (int i = 0; i < TYPES; i++)
        if (!strcmp(type, types[i]) && (best == 0 || i + 1 < best)) zwlr_data_control_offer_v1_set_user_data(o, (void *)(intptr_t)(i + 1));
}
static const struct zwlr_data_control_offer_v1_listener offer_listener = {offer_type};

static void drop_offer(void) {
    if (offer) zwlr_data_control_offer_v1_destroy(offer);
    offer = NULL;
}
static void on_offer(void *d, struct zwlr_data_control_device_v1 *dev, Offer *o) { zwlr_data_control_offer_v1_add_listener(o, &offer_listener, NULL); }
static void on_selection(void *d, struct zwlr_data_control_device_v1 *dev, Offer *o) {
    drop_offer();
    offer = o;
    bs_shared_event(EV_CLIPBOARD, 0, o && zwlr_data_control_offer_v1_get_user_data(o) ? 1 : 0);
}
static void on_finished(void *d, struct zwlr_data_control_device_v1 *dev) {
    drop_offer();
    zwlr_data_control_device_v1_destroy(dev);
    device = NULL;
}
static void on_primary(void *d, struct zwlr_data_control_device_v1 *dev, Offer *o) { if (o) zwlr_data_control_offer_v1_destroy(o); }
static const struct zwlr_data_control_device_v1_listener device_listener = {on_offer, on_selection, on_finished, on_primary};

// Empieza a mirar: 0, y el contenido actual llega como un aviso; 1 si ya se estaba mirando; -1 si el
// compositor no lo permite.
int32_t bs_clipboard_open(void) {
    if (device) return 1;
    if (!mgr && registry) mgr = wl_registry_bind(registry, global, &zwlr_data_control_manager_v1_interface, 1);
    if (!mgr || !bs_shared_seat()) return -1;
    device = zwlr_data_control_manager_v1_get_data_device(mgr, bs_shared_seat());
    zwlr_data_control_device_v1_add_listener(device, &device_listener, NULL);
    return 0;
}
// Deja de mirar. Si lo copiado es de acá, no se puede todavía y no hace nada.
int32_t bs_clipboard_close(void) {
    if (source) return -1;
    drop_offer();
    if (device) zwlr_data_control_device_v1_destroy(device);
    device = NULL;
    return 0;
}

// Un descriptor por donde va a llegar el texto copiado, o -1.
int32_t bs_clipboard_read(void) {
    int p[2];
    intptr_t type = offer ? (intptr_t)zwlr_data_control_offer_v1_get_user_data(offer) : 0;
    if (!type || pipe2(p, O_CLOEXEC) < 0) return -1;
    zwlr_data_control_offer_v1_receive(offer, types[type - 1], p[1]);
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

// Pasa a ofrecer un texto. Cada programa que lo pegue llega como un aviso con dónde escribirlo.
int32_t bs_clipboard_own(void) {
    if (bs_clipboard_open() < 0) return -1;
    // El anterior recibe su "cancelled" y se destruye ahí.
    source = zwlr_data_control_manager_v1_create_data_source(mgr);
    zwlr_data_control_source_v1_add_listener(source, &source_listener, NULL);
    for (int i = 0; i < TYPES; i++) zwlr_data_control_source_v1_offer(source, types[i]);
    zwlr_data_control_device_v1_set_selection(device, source);
    return 0;
}
