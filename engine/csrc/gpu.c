// GPU dispatch (Vulkan 1.1 primary in `gpu_vk.c`, OpenGL ES 3 fallback here). Blood decides what is drawn,
// where and in which order; this turns a list of boxes into one instanced call per texture.
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl3.h>
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <wayland-client.h>
#include <wayland-egl.h>

#include "plain.h"

#include "wl.h"

int32_t vk_gpu_open(uint8_t *out, size_t n);
void vk_gpu_close(void);
const char *vk_gpu_node(void);
void vk_gpu_drop(uint32_t id);
int32_t vk_gpu_begin(uint32_t id, int32_t w, int32_t h);
void vk_gpu_clear(int32_t x, int32_t y, int32_t w, int32_t h);
void vk_gpu_mold(int32_t x, int32_t y, int32_t w, int32_t h, float radius);
void vk_gpu_draw(const float *boxes, size_t n, uint32_t image);
int32_t vk_gpu_end(uint32_t id, const int32_t *rects, size_t n);
uint32_t vk_gpu_image(const uint32_t *px, size_t n, int32_t w, int32_t h);
void vk_gpu_image_free(uint32_t image);
void vk_gpu_letter(const uint8_t *bits, size_t n, int32_t x, int32_t y, int32_t w, int32_t h);
void vk_gpu_ramp(int32_t row, const uint32_t *px, size_t n);
void vk_gpu_rest(void);

static int use_vk;

#define EGL_FUNCTIONS(X) \
    X(eglGetProcAddress) X(eglInitialize) X(eglTerminate) X(eglBindAPI) X(eglChooseConfig) X(eglCreateContext) \
    X(eglDestroyContext) X(eglMakeCurrent) X(eglDestroySurface) X(eglSwapInterval) X(eglSwapBuffers) X(eglQuerySurface) \
    X(eglQueryString) X(eglReleaseThread)
#define GL_FUNCTIONS(X) \
    X(glGetString) X(glGetError) X(glCreateShader) X(glShaderSource) X(glCompileShader) X(glGetShaderiv) X(glGetShaderInfoLog) \
    X(glCreateProgram) X(glAttachShader) X(glLinkProgram) X(glGetProgramiv) X(glUseProgram) X(glDeleteShader) X(glReleaseShaderCompiler) \
    X(glGetUniformLocation) X(glUniform1i) X(glUniform1f) X(glUniform2f) X(glUniform4f) X(glGenBuffers) X(glBindBuffer) X(glBufferData) \
    X(glVertexAttribPointer) X(glEnableVertexAttribArray) X(glVertexAttribDivisor) X(glDrawArraysInstanced) \
    X(glGenTextures) X(glBindTexture) X(glActiveTexture) X(glTexParameteri) X(glTexImage2D) X(glTexSubImage2D) \
    X(glDeleteTextures) X(glPixelStorei) X(glEnable) X(glDisable) X(glBlendFunc) X(glClear) X(glClearColor) X(glScissor) \
    X(glViewport)
#define SHARED_FUNCTIONS(X) X(wl_egl_window_create) X(wl_egl_window_destroy)

#define DECLARE(f) static __typeof__(f) *p_##f;
EGL_FUNCTIONS(DECLARE)
GL_FUNCTIONS(DECLARE)
SHARED_FUNCTIONS(DECLARE)
static PFNEGLGETPLATFORMDISPLAYEXTPROC p_platform;
static PFNEGLCREATEPLATFORMWINDOWSURFACEEXTPROC p_window;
static PFNEGLSWAPBUFFERSWITHDAMAGEKHRPROC p_swap_damage;

typedef struct { struct wl_egl_window *win; EGLSurface surf; int32_t w, h; } Target;
#define MAX_TARGETS 64  // as many as surfaces in wl.c
static Target targets[MAX_TARGETS];
static Target *current;
static EGLDisplay display;
static EGLContext context;
static EGLConfig config;
static int has_age, current_h;
static GLuint program, vertices, atlas, ramps, bound;
static GLint u_size, u_mold, u_mold_radius;

// How many numbers describe a box. The same order as `Batch.push` in `ui/gpu.blood`.
#define FIELDS 28
#define ATLAS 1024
#define RAMPS 64

static const char *const VERTEX =
    "#version 300 es\n"
    "layout(location=0) in vec4 a_quad;\n"   // what is painted, already clipped
    "layout(location=1) in vec4 a_shape;\n"  // the whole shape
    "layout(location=2) in vec4 a_color;\n"
    "layout(location=3) in vec4 a_what;\n"   // kind, radius, border, opacity
    "layout(location=4) in vec4 a_more;\n"   // depends on the kind
    "layout(location=5) in vec4 a_span;\n"   // what a gradient spans, or the box a shadow leaves out
    "layout(location=6) in vec4 a_turn;\n"   // sine, cosine, length and row of a gradient; row -1 is none
    "uniform vec2 u_size;\n"
    "flat out vec4 shape, color, what, more, span, turn;\n"
    "void main() {\n"
    "  vec2 at = a_quad.xy + a_quad.zw * vec2(gl_VertexID & 1, gl_VertexID >> 1);\n"
    "  gl_Position = vec4(at.x / u_size.x * 2.0 - 1.0, 1.0 - at.y / u_size.y * 2.0, 0.0, 1.0);\n"
    "  shape = a_shape; color = a_color; what = a_what; more = a_more; span = a_span; turn = a_turn;\n"
    "}\n";

// The same formulas as `ui/paint.blood` and `ui/effects.blood`, on the same pixel centers.
static const char *const FRAGMENT =
    "#version 300 es\n"
    "precision highp float;\n"
    "precision highp int;\n"
    "uniform sampler2D u_atlas, u_image, u_ramps;\n"
    "uniform vec2 u_size;\n"
    "uniform vec4 u_mold;\n"  // the box whose round corners cut everything in this call
    "uniform float u_mold_radius;\n"  // 0 if there is none
    "flat in vec4 shape, color, what, more, span, turn;\n"
    "out vec4 result;\n"
    "float corner(vec2 p, float r) {\n"
    "  if (p.x > -r && p.y > -r && r > 0.0) return clamp(r + 0.5 - length(p + r), 0.0, 1.0);\n"
    "  return clamp(0.5 - max(p.x, p.y), 0.0, 1.0);\n"
    "}\n"
    "float box(vec2 at, vec4 r, float radius, float border) {\n"
    "  vec2 half_size = r.zw * 0.5;\n"
    "  vec2 p = abs(at - r.xy - half_size) - half_size;\n"
    "  float rad = min(radius, min(half_size.x, half_size.y));\n"
    "  float c = corner(p, rad);\n"
    "  return border > 0.0 ? c - corner(p + border, max(rad - border, 0.0)) : c;\n"
    "}\n"
    "float pick(float i, float len, float n) {\n"
    "  float half_n = floor(n * 0.5);\n"
    "  return i <= half_n ? i : i >= len - half_n ? i - len + n : half_n;\n"
    "}\n"
    "vec4 texel(ivec2 p) {\n"  // a pixel of the image, or nothing outside of it
    "  return any(lessThan(p, ivec2(0))) || any(greaterThanEqual(p, textureSize(u_image, 0))) ? vec4(0.0) : texelFetch(u_image, p, 0).bgra;\n"
    "}\n"
    "void main() {\n"
    "  vec2 at = vec2(gl_FragCoord.x, u_size.y - gl_FragCoord.y);\n"
    "  int kind = int(what.x);\n"
    "  vec4 src = color;\n"
    "  float cover = 1.0;\n"
    "  if (kind == 0) {\n"  // box, full or only its frame
    "    if (what.y >= 0.5 || what.z > 0.0) cover = box(at, shape, what.y, what.z);\n"
    "  } else if (kind == 1) {\n"  // letter
    "    cover = texelFetch(u_atlas, ivec2(at - shape.xy + more.xy), 0).r;\n"
    "  } else if (kind == 2) {\n"  // image
    "    src = texelFetch(u_image, ivec2(at - shape.xy), 0).bgra;\n"
    "  } else if (kind == 3) {\n"  // shadow of a box
    "    vec2 i = floor(at - shape.xy);\n"
    "    ivec2 t = ivec2(vec2(pick(i.x, shape.z, more.y), pick(i.y, shape.w, more.z)) + more.x);\n"
    "    float hole = span.z > 0.0 && all(greaterThan(at, span.xy)) && all(lessThan(at, span.xy + span.zw)) ? box(at, span, what.y, 0.0) : 0.0;\n"
    "    cover = texelFetch(u_image, t, 0).a * (1.0 - hole);\n"
    "  } else if (kind == 4) {\n"  // straight line
    "    vec2 p = at - more.xy, d = more.zw - more.xy;\n"
    "    cover = clamp(what.z * 0.5 - length(p - d * clamp(dot(p, d) / max(dot(d, d), 0.0001), 0.0, 1.0)) + 0.5, 0.0, 1.0);\n"
    "  } else if (kind == 5) {\n"  // arc
    "    vec2 d = at - more.xy;\n"
    "    cover = clamp(what.z * 0.5 - abs(length(d) - more.z) + 0.5, 0.0, 1.0);\n"
    "    float from = more.w, to = what.y;\n"
    "    float a = atan(d.x, -d.y) / 6.2831853;\n"
    "    a = (a < 0.0 ? a + 1.0 : a) * 100.0;\n"
    "    if (!(a >= from && a <= to || a - 100.0 >= from && a - 100.0 <= to || a + 100.0 <= to)) cover = 0.0;\n"
    "  } else if (kind == 7) {\n"  // an image at another size, as in effects.zoom
    "    vec2 p = at * more.x + more.yz;\n"
    "    ivec2 i = ivec2(floor(p));\n"
    "    vec2 f = floor((p - floor(p)) * 256.0 + 0.5) / 256.0;\n"
    "    src = mix(mix(texel(i), texel(i + ivec2(1, 0)), f.x), mix(texel(i + ivec2(0, 1)), texel(i + ivec2(1, 1)), f.x), f.y);\n"
    "  } else {\n"  // graph: vertical coverage of the line or the fill below it, as in paint.curve
    "    float t = min((floor(at.x) - shape.x) / more.z - more.w, 1.0);\n"
    "    float mid = shape.y + what.z * 0.5 + max(shape.w - what.z, 0.0) * (1.0 - (more.x + more.y * t));\n"
    "    float low = what.z > 0.0 ? mid + what.y : shape.y + shape.w;\n"
    "    cover = clamp(min(at.y + 0.5, low) - max(at.y - 0.5, mid - what.y), 0.0, 1.0);\n"
    "  }\n"
    "  if (turn.w >= 0.0) {\n"
    "    vec2 size = max(span.zw, vec2(1.0));\n"
    "    vec2 d = at - span.xy - size * 0.5;\n"
    "    float t = turn.z > 0.0 ? (d.x * turn.x - d.y * turn.y) / turn.z + 0.5 : length(d / size * 2.0);\n"
    "    src = texelFetch(u_ramps, ivec2(int(clamp(t, 0.0, 1.0) * 255.0 + 0.5), int(turn.w)), 0).bgra;\n"
    "  }\n"
    "  if (u_mold_radius > 0.0) cover *= box(at, u_mold, u_mold_radius, 0.0);\n"
    "  result = src * cover * what.w;\n"
    "}\n";

static int say(uint8_t *out, size_t n, const char *text) {
    size_t len = strlen(text);
    if (len > n) len = n;
    memcpy(out, text, len);
    return (int)len;
}

static GLuint shader(GLenum kind, const char *text) {
    GLuint s = p_glCreateShader(kind);
    GLint ok = 0;
    p_glShaderSource(s, 1, &text, NULL);
    p_glCompileShader(s);
    p_glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
    if (ok) return s;
    char why[512] = "";
    p_glGetShaderInfoLog(s, sizeof why, NULL, why);
    fprintf(stderr, "bloodshell: the graphics driver rejected a shader: %s\n", why);
    return 0;
}

static GLuint texture(GLint format, GLenum layout, int32_t w, int32_t h, const void *px) {
    GLuint t = 0;
    p_glGenTextures(1, &t);
    p_glBindTexture(GL_TEXTURE_2D, t);
    p_glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    p_glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    p_glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    p_glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    p_glTexImage2D(GL_TEXTURE_2D, 0, format, w, h, 0, layout, GL_UNSIGNED_BYTE, px);
    return t;
}

// What needs a window to be current the first time: the shaders and the fixed textures.
static int prepare(void) {
    if (program) return 0;
    GLuint v = shader(GL_VERTEX_SHADER, VERTEX), f = shader(GL_FRAGMENT_SHADER, FRAGMENT);
    if (!v || !f) return -1;
    GLuint made = p_glCreateProgram();
    GLint ok = 0;
    p_glAttachShader(made, v);
    p_glAttachShader(made, f);
    p_glLinkProgram(made);
    p_glDeleteShader(v);
    p_glDeleteShader(f);
    p_glReleaseShaderCompiler();
    p_glGetProgramiv(made, GL_LINK_STATUS, &ok);
    if (!ok) return -1;
    program = made;
    p_glUseProgram(program);
    u_size = p_glGetUniformLocation(program, "u_size");
    u_mold = p_glGetUniformLocation(program, "u_mold");
    u_mold_radius = p_glGetUniformLocation(program, "u_mold_radius");
    p_glUniform1i(p_glGetUniformLocation(program, "u_atlas"), 0);
    p_glUniform1i(p_glGetUniformLocation(program, "u_image"), 1);
    p_glUniform1i(p_glGetUniformLocation(program, "u_ramps"), 2);
    p_glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
    p_glActiveTexture(GL_TEXTURE2);
    ramps = texture(GL_RGBA8, GL_RGBA, 256, RAMPS, NULL);
    p_glActiveTexture(GL_TEXTURE0);
    atlas = texture(GL_R8, GL_RED, ATLAS, ATLAS, NULL);
    p_glGenBuffers(1, &vertices);
    p_glBindBuffer(GL_ARRAY_BUFFER, vertices);
    for (GLuint i = 0; i < FIELDS / 4; i++) {
        p_glVertexAttribPointer(i, 4, GL_FLOAT, GL_FALSE, FIELDS * 4, (void *)(uintptr_t)(i * 16));
        p_glEnableVertexAttribArray(i);
        p_glVertexAttribDivisor(i, 1);
    }
    p_glEnable(GL_BLEND);
    p_glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
    p_glClearColor(0, 0, 0, 0);
    return 0;
}

// A driver does not always survive dlclose, so its libraries stay. What was only read from them goes back to the
// kernel, which brings it again if it is ever used. A mapping with a page of its own (relocations) is left alone.
static void forget(void) {
    FILE *f = fopen("/proc/self/smaps", "re");
    if (!f) return;
    char line[512], mode[5] = "";
    unsigned long from = 0, to = 0, inode = 0, kb, own = 0;
    while (fgets(line, sizeof line, f)) {
        unsigned long a, b, i;
        char m[5];
        if (bs_sscanf(line, "%lx-%lx %4s %*s %*s %lu", &a, &b, m, &i) == 4) {
            from = a; to = b; inode = i; own = 0;
            memcpy(mode, m, sizeof mode);
        } else if (bs_sscanf(line, "Private_Dirty: %lu", &kb) == 1 || bs_sscanf(line, "Anonymous: %lu", &kb) == 1 || bs_sscanf(line, "Swap: %lu", &kb) == 1) {
            own += kb;
        } else if (!strncmp(line, "VmFlags:", 8) && inode && !own && mode[0] == 'r' && mode[1] == '-' && mode[3] == 'p') {
#ifdef MADV_NOHUGEPAGE
            madvise((void *)from, to - from, MADV_NOHUGEPAGE);
#endif
            madvise((void *)from, to - from, MADV_DONTNEED);
        }
    }
    fclose(f);
}

static void gl_gpu_close(void) {
    if (!display) return;
    bs_direct_close();
    for (int i = 0; i < MAX_TARGETS; i++) if (targets[i].win) {
        p_eglDestroySurface(display, targets[i].surf);
        p_wl_egl_window_destroy(targets[i].win);
        targets[i] = (Target){0};
    }
    p_eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    if (context) p_eglDestroyContext(display, context);
    p_eglTerminate(display);
    p_eglReleaseThread();
    current = NULL;
    context = NULL;
    display = NULL;
    program = 0;
    bound = 0;
    forget();
}

static int fail(uint8_t *out, size_t n, const char *why) {
    gl_gpu_close();
    return -say(out, n, why);
}

// Opens the driver on the connection of the bar. Returns the length of its name, or minus the length of the reason.
static int32_t gl_gpu_open(uint8_t *out, size_t n) {
    void *shared = dlopen("libwayland-egl.so.1", RTLD_NOW | RTLD_LOCAL);
    void *egl = dlopen("libEGL.so.1", RTLD_NOW | RTLD_LOCAL);
    void *gles = dlopen("libGLESv2.so.2", RTLD_NOW | RTLD_LOCAL);
    if (!shared || !egl || !gles) return -say(out, n, "libEGL, libGLESv2 or libwayland-egl is missing");
#define FROM(lib, f) if (!(p_##f = (__typeof__(p_##f))dlsym(lib, #f))) return -say(out, n, #f " is missing");
#define FROM_SHARED(f) FROM(shared, f)
#define FROM_EGL(f) FROM(egl, f)
#define FROM_GL(f) FROM(gles, f)
    SHARED_FUNCTIONS(FROM_SHARED)
    EGL_FUNCTIONS(FROM_EGL)
    GL_FUNCTIONS(FROM_GL)
    p_platform = (PFNEGLGETPLATFORMDISPLAYEXTPROC)p_eglGetProcAddress("eglGetPlatformDisplayEXT");
    p_window = (PFNEGLCREATEPLATFORMWINDOWSURFACEEXTPROC)p_eglGetProcAddress("eglCreatePlatformWindowSurfaceEXT");
    const char *client = p_eglQueryString(EGL_NO_DISPLAY, EGL_EXTENSIONS);
    if (!p_platform || !p_window || !client || !strstr(client, "wayland")) return -say(out, n, "EGL does not know Wayland");
    display = p_platform(EGL_PLATFORM_WAYLAND_EXT, bs_shared_display(), NULL);
    if (!display) return -say(out, n, "EGL did not accept the Wayland connection");
    if (!p_eglInitialize(display, NULL, NULL)) { display = NULL; return -say(out, n, "EGL did not start"); }
    static const EGLint want[] = {EGL_SURFACE_TYPE, EGL_WINDOW_BIT, EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT, EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_ALPHA_SIZE, 8, EGL_NONE};
    static const EGLint version[] = {EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE};
    EGLConfig found[64];
    EGLint count = 0;
    if (!p_eglBindAPI(EGL_OPENGL_ES_API) || !p_eglChooseConfig(display, want, found, 64, &count)) count = 0;
    // The first ones can have more than 8 bits per color.
    config = NULL;
    PFNEGLGETCONFIGATTRIBPROC attrib = (PFNEGLGETCONFIGATTRIBPROC)dlsym(egl, "eglGetConfigAttrib");
    for (EGLint i = count - 1; attrib && i >= 0; i--) {
        EGLint r = 0, a = 0;
        attrib(display, found[i], EGL_RED_SIZE, &r);
        attrib(display, found[i], EGL_ALPHA_SIZE, &a);
        if (r == 8 && a == 8) config = found[i];
    }
    if (!config) return fail(out, n, "there is no OpenGL ES 3 with transparency");
    context = p_eglCreateContext(display, config, EGL_NO_CONTEXT, version);
    if (!context) return fail(out, n, "there is no OpenGL ES 3");
    const char *has = p_eglQueryString(display, EGL_EXTENSIONS);
    has_age = has && strstr(has, "EGL_EXT_buffer_age");
    if (has && strstr(has, "EGL_KHR_swap_buffers_with_damage")) p_swap_damage = (PFNEGLSWAPBUFFERSWITHDAMAGEKHRPROC)p_eglGetProcAddress("eglSwapBuffersWithDamageKHR");
    else if (has && strstr(has, "EGL_EXT_swap_buffers_with_damage")) p_swap_damage = (PFNEGLSWAPBUFFERSWITHDAMAGEKHRPROC)p_eglGetProcAddress("eglSwapBuffersWithDamageEXT");
    // Its name is known without a window only where a context can be current by itself, which is everywhere today.
    const char *name = NULL;
    if (p_eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, context)) name = (const char *)p_glGetString(GL_RENDERER);
    if (name && prepare() < 0) return fail(out, n, "the driver did not accept the shaders");
    return say(out, n, name ? name : "unknown");
}

// Allocate buffers on the same render node the GPU backend selected, including on multi-GPU systems.
const char *bs_gpu_node(void) {
    if (use_vk) return vk_gpu_node();
    if (!display) return NULL;
    PFNEGLQUERYDISPLAYATTRIBEXTPROC query = (PFNEGLQUERYDISPLAYATTRIBEXTPROC)p_eglGetProcAddress("eglQueryDisplayAttribEXT");
    PFNEGLQUERYDEVICESTRINGEXTPROC string = (PFNEGLQUERYDEVICESTRINGEXTPROC)p_eglGetProcAddress("eglQueryDeviceStringEXT");
    EGLAttrib dev;
    if (!query || !string || !query(display, EGL_DEVICE_EXT, &dev)) return NULL;
    const char *ext = string((EGLDeviceEXT)dev, EGL_EXTENSIONS);
    return ext && strstr(ext, "EGL_EXT_device_drm_render_node") ? string((EGLDeviceEXT)dev, EGL_DRM_RENDER_NODE_FILE_EXT) : NULL;
}

void bs_gpu_close(void) {
    if (use_vk) {
        bs_direct_close();
        vk_gpu_close();
        use_vk = 0;
        forget();
        return;
    }
    gl_gpu_close();
}

void bs_gpu_rest(void) {
    if (use_vk) vk_gpu_rest();
    forget();
}

int32_t bs_gpu_open(uint8_t *out, size_t n) {
    int32_t r = vk_gpu_open(out, n);
    if (r >= 0) {
        use_vk = 1;
        return r;
    }
    use_vk = 0;
    return gl_gpu_open(out, n);
}

void bs_gpu_drop(uint32_t id) {
    if (use_vk) { vk_gpu_drop(id); return; }
    if (!display || id >= MAX_TARGETS || !targets[id].win) return;
    if (current == &targets[id]) {
        p_eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, context);
        current = NULL;
    }
    p_eglDestroySurface(display, targets[id].surf);
    p_wl_egl_window_destroy(targets[id].win);
    targets[id] = (Target){0};
}

// Gets ready to draw on a surface. Returns how many frames ago what its next buffer has was drawn, 0 if it has
// nothing worth keeping, or -1 if it cannot draw.
int32_t bs_gpu_begin(uint32_t id, int32_t w, int32_t h) {
    if (use_vk) return vk_gpu_begin(id, w, h);
    if (!display || id >= MAX_TARGETS) return -1;
    Target *t = &targets[id];
    if (t->win && (t->w != w || t->h != h)) bs_gpu_drop(id);
    if (!t->win) {
        struct wl_surface *s = bs_shared_surface(id);
        if (!s || !(t->win = p_wl_egl_window_create(s, w, h))) return -1;
        t->surf = p_window(display, config, t->win, NULL);
        if (!t->surf) { p_wl_egl_window_destroy(t->win); t->win = NULL; return -1; }
        t->w = w;
        t->h = h;
    }
    // The bar often draws hundreds of frames without switching surfaces. Its context,
    // viewport and size stay valid until a switch or a resize (which drops the target).
    if (current != t) {
        if (!p_eglMakeCurrent(display, t->surf, t->surf, context)) return -1;
        // The compositor's own notice sets the pace.
        p_eglSwapInterval(display, 0);
        if (prepare() < 0) return -1;
        current_h = h;
        p_glViewport(0, 0, w, h);
        p_glUniform2f(u_size, (float)w, (float)h);
        current = t;
    }
    EGLint age = 0;
    if (has_age && !p_eglQuerySurface(display, t->surf, EGL_BUFFER_AGE_EXT, &age)) age = 0;
    return age;
}

void bs_gpu_clear(int32_t x, int32_t y, int32_t w, int32_t h) {
    if (use_vk) { vk_gpu_clear(x, y, w, h); return; }
    p_glEnable(GL_SCISSOR_TEST);
    p_glScissor(x, current_h - y - h, w, h);
    p_glClear(GL_COLOR_BUFFER_BIT);
    p_glDisable(GL_SCISSOR_TEST);
}

// From here on everything is cut with the round corners of this box. Radius 0 cuts nothing.
void bs_gpu_mold(int32_t x, int32_t y, int32_t w, int32_t h, float radius) {
    if (use_vk) { vk_gpu_mold(x, y, w, h, radius); return; }
    p_glUniform4f(u_mold, (float)x, (float)y, (float)w, (float)h);
    p_glUniform1f(u_mold_radius, radius);
}

void bs_gpu_draw(const float *boxes, size_t n, uint32_t image) {
    if (use_vk) { vk_gpu_draw(boxes, n, image); return; }
    if (n < FIELDS) return;
    if (image && image != bound) {
        p_glActiveTexture(GL_TEXTURE1);
        p_glBindTexture(GL_TEXTURE_2D, image);
        bound = image;
    }
    p_glBufferData(GL_ARRAY_BUFFER, (GLsizeiptr)(n * sizeof *boxes), boxes, GL_STREAM_DRAW);
    p_glDrawArraysInstanced(GL_TRIANGLE_STRIP, 0, 4, (GLsizei)(n / FIELDS));
}

// Hands the frame over; `rects` is what changed, as x, y, width and height from the top. Returns -1 if the driver
// stopped working, as after the card resets.
int32_t bs_gpu_end(uint32_t id, const int32_t *rects, size_t n) {
    if (use_vk) return vk_gpu_end(id, rects, n);
    Target *t = &targets[id];
    EGLint flipped[64];
    EGLint count = 0;
    for (size_t i = 0; i + 3 < n && count < 16; i += 4, count++) {
        flipped[count * 4] = rects[i];
        flipped[count * 4 + 1] = t->h - rects[i + 1] - rects[i + 3];
        flipped[count * 4 + 2] = rects[i + 2];
        flipped[count * 4 + 3] = rects[i + 3];
    }
    EGLBoolean ok = p_swap_damage && count > 0 ? p_swap_damage(display, t->surf, flipped, count) : p_eglSwapBuffers(display, t->surf);
    return ok && p_glGetError() == GL_NO_ERROR ? 0 : -1;
}

// Premultiplied ARGB, as Blood keeps it: the shader puts the colors in order.
uint32_t bs_gpu_image(const uint32_t *px, size_t n, int32_t w, int32_t h) {
    if (use_vk) return vk_gpu_image(px, n, w, h);
    if (w <= 0 || h <= 0 || n < (size_t)w * (size_t)h) return 0;
    p_glActiveTexture(GL_TEXTURE1);
    return bound = texture(GL_RGBA8, GL_RGBA, w, h, px);
}
void bs_gpu_image_free(uint32_t image) {
    if (use_vk) { vk_gpu_image_free(image); return; }
    if (!display) return;
    p_glDeleteTextures(1, &image);
    if (bound == image) bound = 0;
}

void bs_gpu_letter(const uint8_t *bits, size_t n, int32_t x, int32_t y, int32_t w, int32_t h) {
    if (use_vk) { vk_gpu_letter(bits, n, x, y, w, h); return; }
    if (x < 0 || y < 0 || w <= 0 || h <= 0 || x + w > ATLAS || y + h > ATLAS || n < (size_t)w * (size_t)h) return;
    p_glActiveTexture(GL_TEXTURE0);
    p_glTexSubImage2D(GL_TEXTURE_2D, 0, x, y, w, h, GL_RED, GL_UNSIGNED_BYTE, bits);
}

void bs_gpu_ramp(int32_t row, const uint32_t *px, size_t n) {
    if (use_vk) { vk_gpu_ramp(row, px, n); return; }
    if (row < 0 || row >= RAMPS || n < 256) return;
    p_glActiveTexture(GL_TEXTURE2);
    p_glTexSubImage2D(GL_TEXTURE_2D, 0, 0, row, 256, 1, GL_RGBA, GL_UNSIGNED_BYTE, px);
}
