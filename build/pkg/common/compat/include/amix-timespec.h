/*
 * amix-timespec.h -- struct timespec, for <time.h> and <sys/time.h>. Amix has
 * the same two fields as timestruc_t.
 * MIT, this repository.
 */
#ifndef AMIX_COMPAT_TIMESPEC_H
#define AMIX_COMPAT_TIMESPEC_H
#include <sys/types.h>
struct timespec {
	time_t tv_sec;
	long tv_nsec;
};
#endif
