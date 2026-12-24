#include "amix-posix.h"

/*
 * AMIX fallback for POSIX utimensat().
 *
 * Uses utime(), with one-second timestamp precision.
 * Symlink no-follow updates are rejected rather than following the link.
 */

static int
amix_valid_nsec(long nsec)
{
    return nsec == UTIME_NOW ||
           nsec == UTIME_OMIT ||
           (nsec >= 0 && nsec < 1000000000L);
}

int
utimensat(int dirfd, const char *path,
          const struct timespec times[2], int flags)
{
    struct stat st;
    struct utimbuf value;
    time_t now;

    if (path == 0) {
        errno = EINVAL;
        return -1;
    }

    if (dirfd != AT_FDCWD) {
        errno = ENOSYS;
        return -1;
    }

    if (flags & AT_SYMLINK_NOFOLLOW) {
        errno = ENOSYS;
        return -1;
    }

    if (flags != 0) {
        errno = EINVAL;
        return -1;
    }

    if (times == 0)
        return utime(path, (struct utimbuf *)0);

    if (!amix_valid_nsec(times[0].tv_nsec) ||
        !amix_valid_nsec(times[1].tv_nsec)) {
        errno = EINVAL;
        return -1;
    }

    if (times[0].tv_nsec == UTIME_OMIT &&
        times[1].tv_nsec == UTIME_OMIT)
        return 0;

    if (times[0].tv_nsec == UTIME_OMIT ||
        times[1].tv_nsec == UTIME_OMIT) {
        if (stat(path, &st) != 0)
            return -1;

        value.actime = st.st_atime;
        value.modtime = st.st_mtime;
    }

    if (times[0].tv_nsec == UTIME_NOW ||
        times[1].tv_nsec == UTIME_NOW) {
        now = time((time_t *)0);
        if (now == (time_t)-1)
            return -1;
    } else {
        now = (time_t)0;
    }

    if (times[0].tv_nsec == UTIME_NOW)
        value.actime = now;
    else if (times[0].tv_nsec != UTIME_OMIT)
        value.actime = times[0].tv_sec;

    if (times[1].tv_nsec == UTIME_NOW)
        value.modtime = now;
    else if (times[1].tv_nsec != UTIME_OMIT)
        value.modtime = times[1].tv_sec;

    return utime(path, &value);
}
