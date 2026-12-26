// Lo que wl.c comparte con las otras capas de Wayland.
#ifndef BS_WL_H
#define BS_WL_H
#include <stdint.h>
#include <wayland-client.h>

extern struct wl_display *bs_dpy;
extern struct wl_seat *bs_seat;

// Pone un aviso en la cola que lee Blood. Dos seguidos sin leer del mismo tipo se juntan, salvo que
// `a` cambie.
void bs_notify(uint32_t kind, int32_t a);
// Se conecta a un protocolo opcional recién cuando hace falta, o NULL si el compositor no lo tiene:
// así nadie recibe avisos que no pidió.
void *bs_bind(const struct wl_interface *iface, uint32_t max);
const char *bs_output_name(struct wl_output *out);

enum { EV_CLIPBOARD = 17, EV_CLIPBOARD_SEND, EV_CLIPBOARD_LOST, EV_WINDOWS };
#endif
