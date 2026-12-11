/*
 * unistd.h -- Amix's, with the calls of COMPAT.
 * MIT, this repository.
 */
#ifndef AMIX_COMPAT_UNISTD_H
#define AMIX_COMPAT_UNISTD_H
#include_next <unistd.h>
#ifdef __cplusplus
extern "C" {
#endif
#ifdef COMPAT_getpagesize
extern int getpagesize(void);
#endif /* COMPAT_getpagesize */
#ifdef __cplusplus
}
#endif
#endif
