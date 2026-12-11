/*
 * stdio.h -- Amix's, with the calls of COMPAT.
 * MIT, this repository.
 */
#ifndef AMIX_COMPAT_STDIO_H
#define AMIX_COMPAT_STDIO_H
#include_next <stdio.h>
#include <stdarg.h>
#ifdef __cplusplus
extern "C" {
#endif
#ifdef COMPAT_asprintf
extern int asprintf(char **, const char *, ...);
#endif /* COMPAT_asprintf */
#ifdef COMPAT_vasprintf
extern int vasprintf(char **, const char *, va_list);
#endif /* COMPAT_vasprintf */
#ifdef __cplusplus
}
#endif
#endif
