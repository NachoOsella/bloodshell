// La contraseña del bloqueo de pantalla, y quien la comprueba con PAM. Vive acá y no en Blood porque
// ahí cada texto se copia y se suelta sin borrar: esta página no se copia, no va al disco ni a un
// volcado, y queda en ceros apenas se usa.
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <unistd.h>

#include "wl.h"

enum { PAGE = 4096, MAX = 511 };  // PAM no acepta respuestas de 512 o más
static _Alignas(PAGE) char secret[PAGE];
static size_t used;

static int32_t letters(void) {
    int32_t n = 0;
    for (size_t i = 0; i < used; i++) n += (secret[i] & 0xc0) != 0x80;
    return n;
}
// Suma lo que escribe la última tecla. Blood no ve el texto.
int32_t bs_secret_type(void) {
    static int guarded;
    if (!guarded) {
        guarded = 1;
        mlock(secret, PAGE);
        madvise(secret, PAGE, MADV_DONTDUMP);
    }
    char *text = bs_shared_text();
    size_t n = strnlen(text, 64);
    if (n > 0 && (unsigned char)text[0] >= 32 && text[0] != 127 && used + n <= MAX) {
        memcpy(secret + used, text, n);
        used += n;
    }
    explicit_bzero(text, 64);
    return letters();
}
// Borra la última letra, o todo.
int32_t bs_secret_erase(int32_t all) {
    if (all) used = 0;
    else while (used > 0 && (secret[--used] & 0xc0) == 0x80) {}
    explicit_bzero(secret + used, PAGE - used);
    return letters();
}
// Manda la línea y la borra, haya entrado o no.
int32_t bs_secret_send(int32_t fd) {
    secret[used] = '\n';
    int ok = write(fd, secret, used + 1) == (ssize_t)(used + 1);
    bs_secret_erase(1);
    return ok ? 0 : -1;
}

// --- PAM ---
// Se abre con dlopen: sin bloqueo de pantalla nadie la carga. Estas definiciones son parte de su ABI,
// que no cambia, y así compilar no pide sus cabeceras.
enum { PAM_SUCCESS = 0, PAM_AUTH_ERR = 7, PAM_CONV_ERR = 19 };
enum { PAM_PROMPT_ECHO_OFF = 1, PAM_PROMPT_ECHO_ON, PAM_ERROR_MSG, PAM_TEXT_INFO };
struct pam_message { int style; const char *text; };
struct pam_response { char *text; int unused; };
struct pam_conv { int (*talk)(int, const struct pam_message **, struct pam_response **, void *); void *data; };
static struct {
    int (*start)(const char *service, const char *user, const struct pam_conv *, void **);
    int (*authenticate)(void *, int);
    int (*account)(void *, int);
    const char *(*explain)(void *, int);
    int (*end)(void *, int);
} pam;

static void *pam_load(void) {
    void *lib = dlopen("libpam.so.0", RTLD_NOW | RTLD_GLOBAL);
    if (!lib) return NULL;
    *(void **)&pam.start = dlsym(lib, "pam_start");
    *(void **)&pam.authenticate = dlsym(lib, "pam_authenticate");
    *(void **)&pam.account = dlsym(lib, "pam_acct_mgmt");
    *(void **)&pam.explain = dlsym(lib, "pam_strerror");
    *(void **)&pam.end = dlsym(lib, "pam_end");
    if (pam.start && pam.authenticate && pam.account && pam.explain && pam.end) return lib;
    dlclose(lib);
    return NULL;
}
// Si se va a poder comprobar una contraseña. Hay que saberlo antes de bloquear.
int32_t bs_auth_ready(void) {
    void *lib = pam_load();
    if (lib) dlclose(lib);
    return lib != NULL;
}

static int from_shell = -1, to_shell = -1, explained;

// Una línea con el mismo formato que polkit-agent-helper-1. Lo que no es ASCII visible va en octal.
static void say(const char *head, const char *text) {
    char line[4096];
    size_t n = strlen(head);
    memcpy(line, head, n);
    line[n++] = ' ';
    for (const unsigned char *c = (const unsigned char *)text; *c && n < sizeof line - 5; c++) {
        if (*c >= 32 && *c < 127 && *c != '\\') { line[n++] = (char)*c; continue; }
        line[n++] = '\\';
        line[n++] = (char)('0' + (*c >> 6));
        line[n++] = (char)('0' + (*c >> 3 & 7));
        line[n++] = (char)('0' + (*c & 7));
    }
    line[n++] = '\n';
    if (write(to_shell, line, n) != (ssize_t)n) _exit(1);
}

// La próxima línea, en memoria que libera PAM. NULL si bloodshell ya no está.
static char *answer(void) {
    char *line = calloc(1, MAX + 1);
    for (size_t n = 0; line;) {
        char c;
        ssize_t got = read(from_shell, &c, 1);
        if (got < 0 && errno == EINTR) continue;
        if (got == 1 && c == '\n') break;
        if (got == 1 && n < MAX) { line[n++] = c; continue; }
        explicit_bzero(line, MAX + 1);
        free(line);
        line = NULL;
    }
    return line;
}

static int converse(int count, const struct pam_message **ask, struct pam_response **out, void *data) {
    if (count <= 0 || count > 32) return PAM_CONV_ERR;
    struct pam_response *all = calloc((size_t)count, sizeof *all);
    int ok = all != NULL;
    for (int i = 0; ok && i < count; i++) {
        const char *text = ask[i]->text ? ask[i]->text : "";
        switch (ask[i]->style) {
            case PAM_PROMPT_ECHO_OFF: say("PAM_PROMPT_ECHO_OFF", text); break;
            case PAM_PROMPT_ECHO_ON: say("PAM_PROMPT_ECHO_ON", text); break;
            case PAM_ERROR_MSG: say("PAM_ERROR_MSG", text); explained = 1; continue;
            case PAM_TEXT_INFO: say("PAM_TEXT_INFO", text); continue;
            default: ok = 0; continue;
        }
        ok = (all[i].text = answer()) != NULL;
    }
    if (ok) { *out = all; return PAM_SUCCESS; }
    for (int i = 0; all && i < count; i++) if (all[i].text) { explicit_bzero(all[i].text, MAX + 1); free(all[i].text); }
    free(all);
    return PAM_CONV_ERR;
}

// El proceso aparte que comprueba: pregunta por la salida, lee por la entrada y termina. Devuelve su
// código de salida: 0 si y solo si PAM aceptó la contraseña.
int32_t bs_auth_run(const uint8_t *user, size_t len) {
    char name[256];
    if (len == 0 || len >= sizeof name) return 1;
    memcpy(name, user, len);
    name[len] = 0;
    prctl(PR_SET_DUMPABLE, 0);  // ni volcados ni ptrace: acá pasa la contraseña
    // Los módulos y lo que ellos lancen no tienen que poder escribir en la charla, ni en el registro.
    from_shell = fcntl(0, F_DUPFD_CLOEXEC, 3);
    to_shell = fcntl(1, F_DUPFD_CLOEXEC, 3);
    int null = open("/dev/null", O_RDWR | O_CLOEXEC);
    if (from_shell < 0 || to_shell < 0 || null < 0) return 1;
    for (int fd = 0; fd < 3; fd++) if (dup2(null, fd) < 0) return 1;

    struct pam_conv conv = {converse, NULL};
    void *h = NULL;
    if (!pam_load()) { say("PAM_ERROR_MSG", "libpam.so.0"); return 1; }
    int rc = pam.start("login", name, &conv, &h);
    if (rc == PAM_SUCCESS) rc = pam.authenticate(h, 0);
    // Esto solo pone en cero la cuenta de intentos fallidos. No decide: la sesión ya estaba abierta, y una
    // contraseña buena pero vencida no puede dejar a la persona afuera.
    if (rc == PAM_SUCCESS) pam.account(h, 0);
    else if (rc != PAM_AUTH_ERR && !explained) say("PAM_ERROR_MSG", pam.explain(h, rc));
    if (h) pam.end(h, rc);
    return rc != PAM_SUCCESS;
}
