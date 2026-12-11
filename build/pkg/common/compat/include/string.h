/*
 * string.h -- Amix's, with the calls of COMPAT; and strdup and ffs, which
 * libc has and <string.h> declares only outside strict ANSI.
 * MIT, this repository.
 */
#ifndef AMIX_COMPAT_STRING_H
#define AMIX_COMPAT_STRING_H
#include_next <string.h>
#ifdef __cplusplus
extern "C" {
#endif
extern char *strdup(const char *);
extern int ffs(int);
#ifdef COMPAT_strndup
extern char *strndup(const char *, size_t);
#endif /* COMPAT_strndup */
#ifdef COMPAT_strnlen
extern size_t strnlen(const char *, size_t);
#endif /* COMPAT_strnlen */
#ifdef COMPAT_strtok_r
extern char *strtok_r(char *, const char *, char **);
#endif /* COMPAT_strtok_r */
#ifdef __cplusplus
}
#endif
#endif
