#ifndef AMIX_7ZIP_POSIX_COMPAT_H
#define AMIX_7ZIP_POSIX_COMPAT_H

#include <sys/types.h>
#include <sys/time.h>
#include <sys/stat.h>
#include <time.h>
#include <utime.h>
#include <fcntl.h>
#include <errno.h>

/*
 * AMIX provides struct timestruc through sys/time.h.
 * Map upstream's struct timespec name to that native type.
 */
#define timespec timestruc

#ifndef UTIME_NOW
#define UTIME_NOW ((1L << 30) - 1L)
#endif

#ifndef UTIME_OMIT
#define UTIME_OMIT ((1L << 30) - 2L)
#endif

#ifndef AT_FDCWD
#define AT_FDCWD (-100)
#endif

#ifndef AT_SYMLINK_NOFOLLOW
#define AT_SYMLINK_NOFOLLOW 0x100
#endif

#ifndef S_ISLNK
#if defined(S_IFMT) && defined(S_IFLNK)
#define S_ISLNK(mode) (((mode) & S_IFMT) == S_IFLNK)
#else
#error "AMIX requires S_IFMT and S_IFLNK"
#endif
#endif

#ifdef __cplusplus
extern "C" {
#endif

int utimensat(int dirfd, const char *path,
              const struct timespec times[2], int flags);

#ifdef __cplusplus
}
#endif

#endif
