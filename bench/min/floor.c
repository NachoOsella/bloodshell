// Piso de referencia: la barra mínima en C, sin Lua, sin árbol y sin diseño. Usa la misma capa de
// Wayland y texto que el motor, así la diferencia con bloodshell es lo que cuesta el motor en sí.
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "../../engine/csrc/text.c"
#undef MAX_FONTS
#include "../../engine/csrc/wl.c"

static uint32_t *px;
static int cw, ch, font, size;
static double k = 1;
static uint8_t glyph[4096];
static void box(int x, int y, int w, int h, uint32_t c) {
    for (int j = y; j < y + h; j++) for (int i = x; i < x + w; i++) px[j * cw + i] = c;
}
static void label(int x, int w, const char *s, uint32_t bg, uint32_t fg) {
    int32_t g[256];
    box(x, (int)(4 * k), w, (int)(22 * k), bg);
    int n = bs_shape(font, size, (const uint8_t *)s, strlen(s), 1, g, 256), total = 0;
    for (int i = 0; i < n; i++) total += g[i * 5 + 2];
    int pen = (x + w / 2) * 64 - total / 2;
    for (int i = 0; i < n; pen += g[i * 5 + 2], i++) {
        GlyphBox b;
        if (bs_glyph(font, size, (uint32_t)g[i * 5], 0, &b) || b.w * b.h > 4096 || bs_glyph_copy(font, glyph, sizeof glyph)) continue;
        for (int r = 0; r < b.h; r++) for (int c = 0; c < b.w; c++) {
            int a = glyph[r * b.w + c], y = (int)(20 * k) - b.top + r, xx = (pen >> 6) + b.left + c;
            uint32_t *p = &px[y * cw + xx], o = 0xff;
            for (int s2 = 16; s2 >= 0; s2 -= 8) o = o << 8 | (((*p >> s2 & 255) * (uint32_t)(255 - a) + (fg >> s2 & 255) * (uint32_t)a) / 255);
            *p = o;
        }
    }
}
static int64_t now_ms(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1000 + t.tv_nsec / 1000000; }

int main(void) {
    int hz = getenv("BENCH_HZ") ? atoi(getenv("BENCH_HZ")) : 0, n = 0, w = 0, h = 0, scale = 120, waiting = 0, dirty = 1, drawn = -1;
    int fd = bs_wl_connect();
    if (fd < 0) return 1;
    LayerSpec spec = {.layer = 2, .anchor = 13, .exclusive = 30, .h = 30};
    uint32_t s = bs_surf_layer(&spec, (const uint8_t *)"bench:bar", 9), buf[2] = {0, 0};
    int64_t due = now_ms() + (hz ? 1000 / hz : 0);
    font = bs_font_open((const uint8_t *)"JetBrainsMono Nerd Font", 23, 400, 0, 0);
    for (;;) {
        Event e;
        while (bs_wl_next(&e)) {
            if (e.kind == EV_CONFIGURE) { w = e.a; h = e.b; }
            if (e.kind == EV_SCALE) { scale = e.a; if (buf[0]) { bs_buf_free(buf[0]); bs_buf_free(buf[1]); buf[0] = buf[1] = 0; drawn = -1; } }
            if (e.kind == EV_FRAME) waiting = 0;
        }
        if (hz && now_ms() >= due) { n++; due += 1000 / hz; dirty = 1; }
        if (dirty && !waiting && w) {
            dirty = 0;
            if (!buf[0]) {
                k = scale / 120.0; size = (int)(14 * k * 64);
                cw = (int)(w * k + 0.5); ch = (int)(h * k + 0.5);
                free(px); px = malloc((size_t)cw * (size_t)ch * 4);
                buf[0] = bs_buf_new(cw, ch); buf[1] = bs_buf_new(cw, ch);
                bs_surf_dest(s, w, h);
            }
            uint32_t b = bs_buf_busy(buf[0]) ? buf[1] : buf[0];
            char t[16];
            if (drawn < 0) {
                box(0, 0, cw, ch, 0xff1d2021);
                for (int i = 0; i < 14; i++) { snprintf(t, 16, "M%d", i + 10); label((int)((847.2 + i * 43.2) * k), (int)(41.2 * k), t, 0xff282828, 0xd4be98); }
                label((int)(713 * k), (int)(110 * k), "Artist - Song", 0xff1d2021, 0xd4be98);
            }
            for (int i = 0; i < 9; i++) { snprintf(t, 16, "%d", i + 1); label((int)((4 + i * 26) * k), (int)(24 * k), t, i == n % 9 ? 0xff333e34 : 0xff1d2021, i == n % 9 ? 0xa9b665 : 0x928374); }
            snprintf(t, 16, "%05d", n % 100000);
            label((int)(1452 * k), (int)(80 * k), t, 0xff282828, 0xd4be98);
            bs_buf_upload(b, px, (size_t)cw * (size_t)ch, 0, 0, cw, ch);
            if (drawn < 0) bs_surf_damage(s, 0, 0, cw, ch);
            else { bs_surf_damage(s, 0, 0, (int)(240 * k), ch); bs_surf_damage(s, (int)(1452 * k), 0, (int)(80 * k), ch); }
            drawn = n; waiting = 1;
            bs_surf_frame(s); bs_surf_commit(s, b);
        }
        bs_wl_flush();
        struct pollfd p = {fd, POLLIN, 0};
        int64_t left = due - now_ms();
        if (poll(&p, 1, hz ? (int)(left > 0 ? left : 0) : -1) > 0 && bs_wl_pump() < 0) return 1;
    }
}
