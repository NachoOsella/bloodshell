// Lo que comparten las capas de C que hablan por la misma conexión de Wayland.
#ifndef BS_WL_H
#define BS_WL_H
#include <stdint.h>
#include <wayland-client.h>
struct wl_shm *bs_shared_shm(void);
// Monitor por su número en la cola de eventos, con su giro actual.
struct wl_output *bs_shared_output(int32_t id, int32_t *transform);
void bs_shared_event(uint32_t kind, uint32_t id, int32_t a);
void bs_capture_global(struct wl_registry *r, uint32_t name, const char *iface, uint32_t version);
enum { EV_CAPTURE = 20 };  // id=pedido, a=1 si se guardó
#endif
