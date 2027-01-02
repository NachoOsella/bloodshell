// Built with the headers of glibc 2.38 or later, `strtol` and `sscanf` become new ones, and the binary does not start on
// a system with an earlier glibc. These are the ones that every system has.
#ifndef BS_PLAIN_H
#define BS_PLAIN_H
#ifdef __GLIBC__
long bs_strtol(const char *text, char **end, int base) __asm__("strtol");
int bs_sscanf(const char *text, const char *format, ...) __asm__("sscanf") __attribute__((format(scanf, 2, 3)));
#else
#define bs_strtol strtol
#define bs_sscanf sscanf
#endif
void bs_forget_clean(void);
#endif
