/*
 * sys/stat.h -- Amix's, with S_ISLNK.
 * MIT, this repository.
 */
#ifndef AMIX_COMPAT_SYS_STAT_H
#define AMIX_COMPAT_SYS_STAT_H
#include_next <sys/stat.h>
#ifndef S_ISLNK
#define S_ISLNK(mode)	(((mode) & 0xF000) == 0xA000)
#endif
#endif
