/*
 * time.h -- Amix's, with struct timespec and the calls of COMPAT.
 * MIT, this repository.
 */
#ifndef AMIX_COMPAT_TIME_H
#define AMIX_COMPAT_TIME_H
#include_next <time.h>
#include <amix-timespec.h>
#ifdef __cplusplus
extern "C" {
#endif
#ifdef COMPAT_clock_gettime
typedef int clockid_t;
#define CLOCK_REALTIME	0
#define CLOCK_MONOTONIC	1
extern int clock_gettime(clockid_t, struct timespec *);
#endif /* COMPAT_clock_gettime */
#ifdef COMPAT_gmtime_r
extern struct tm *gmtime_r(const time_t *, struct tm *);
#endif /* COMPAT_gmtime_r */
#ifdef COMPAT_localtime_r
extern struct tm *localtime_r(const time_t *, struct tm *);
#endif /* COMPAT_localtime_r */
#ifdef COMPAT_nanosleep
extern int nanosleep(const struct timespec *, struct timespec *);
#endif /* COMPAT_nanosleep */
#ifdef __cplusplus
}
#endif
#endif
