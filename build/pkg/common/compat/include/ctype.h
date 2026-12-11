/*
 * ctype.h -- Amix's, with the calls of COMPAT.
 * MIT, this repository.
 */
#ifndef AMIX_COMPAT_CTYPE_H
#define AMIX_COMPAT_CTYPE_H
#include_next <ctype.h>
#ifdef __cplusplus
extern "C" {
#endif
#ifdef COMPAT_isblank
extern int isblank(int);
#endif /* COMPAT_isblank */
#ifdef __cplusplus
}
#endif
#endif
