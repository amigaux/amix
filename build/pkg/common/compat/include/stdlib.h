/*
 * stdlib.h -- Amix's, with the calls of COMPAT; and the pseudo-terminal calls,
 * which libc has and no Amix header declares.
 * MIT, this repository.
 */
#ifndef AMIX_COMPAT_STDLIB_H
#define AMIX_COMPAT_STDLIB_H
#include_next <stdlib.h>
#ifdef __cplusplus
extern "C" {
#endif
extern int grantpt(int);
extern int unlockpt(int);
extern char *ptsname(int);
#ifdef COMPAT_atoll
extern long long atoll(const char *);
#endif /* COMPAT_atoll */
#ifdef COMPAT_mkstemp
extern int mkstemp(char *);
#endif /* COMPAT_mkstemp */
#ifdef COMPAT_setenv
extern int setenv(const char *, const char *, int);
extern int unsetenv(const char *);
#endif /* COMPAT_setenv */
#ifdef COMPAT_strtof
extern float strtof(const char *, char **);
#endif /* COMPAT_strtof */
#ifdef COMPAT_strtoll
extern long long strtoll(const char *, char **, int);
#endif /* COMPAT_strtoll */
#ifdef COMPAT_strtoull
extern unsigned long long strtoull(const char *, char **, int);
#endif /* COMPAT_strtoull */
#ifdef __cplusplus
}
#endif
#endif
