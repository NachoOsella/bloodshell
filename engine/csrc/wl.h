// Lo que comparten las capas de C que hablan por la misma conexión de Wayland.
#ifndef BS_WL_H
#define BS_WL_H
#include <stdint.h>
#include <wayland-client.h>
struct wl_display *bs_shared_display(void);
struct wl_seat *bs_shared_seat(void);
struct wl_shm *bs_shared_shm(void);
// Monitor por su número en la cola de eventos, con su giro actual.
struct wl_output *bs_shared_output(int32_t id, int32_t *transform);
const char *bs_shared_output_name(struct wl_output *out);
// Texto de la última tecla entregada.
char *bs_shared_text(void);
void bs_shared_event(uint32_t kind, uint32_t id, int32_t a);
// Cada capa mira los protocolos que anuncia el compositor y se queda con los suyos.
void bs_capture_global(struct wl_registry *r, uint32_t name, const char *iface, uint32_t version);
void bs_clipboard_global(struct wl_registry *r, uint32_t name, const char *iface, uint32_t version);
void bs_windows_global(struct wl_registry *r, uint32_t name, const char *iface, uint32_t version);
enum {
    EV_CLIPBOARD = 17,  // a=1 si lo copiado tiene texto
    EV_CLIPBOARD_SEND,  // a=descriptor donde escribir lo copiado acá
    EV_CLIPBOARD_LOST,  // otro programa copió algo
    EV_CAPTURE,         // id=pedido, a=1 si se guardó
    EV_WINDOWS,         // cambió alguna ventana ajena
    EV_LOCK,            // a=1 la sesión quedó bloqueada, 0 el compositor no quiso o terminó el bloqueo
};
#endif
