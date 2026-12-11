/*
 * clock_gettime.c -- the time of day, and a clock that only goes forward.
 *
 * Defines: clock_gettime
 * Origin: this repository
 * License: MIT
 *
 * CLOCK_REALTIME is gettimeofday. CLOCK_MONOTONIC counts the clock ticks since
 * the system started (times(2), 60 a second), which setting the date does not
 * touch; its 32-bit count is carried on when it wraps, after 828 days. Other
 * clocks are EINVAL. A shared library may hold its own copy: two copies that
 * were both called before the count wrapped agree.
 */
#include <sys/types.h>
#include <sys/time.h>
#include <sys/times.h>
#include <errno.h>
#include <time.h>
#include <unistd.h>

int
clock_gettime(clockid_t clock, struct timespec *ts)
{
	static unsigned long last, wraps;
	static long hz;
	struct timeval tv;
	struct tms unused;
	unsigned long long all;
	unsigned long now;

	if (clock == CLOCK_REALTIME) {
		if (gettimeofday(&tv, NULL) != 0)
			return -1;
		ts->tv_sec = tv.tv_sec;
		ts->tv_nsec = tv.tv_usec * 1000L;
		return 0;
	}
	if (clock != CLOCK_MONOTONIC) {
		errno = EINVAL;
		return -1;
	}
	if (hz == 0 && (hz = sysconf(_SC_CLK_TCK)) <= 0)
		hz = 60;
	now = (unsigned long)times(&unused) & 0xffffffffUL;
	if (now < last)
		wraps++;
	last = now;
	all = ((unsigned long long)wraps << 32) + now;
	ts->tv_sec = (time_t)(all / (unsigned long)hz);
	ts->tv_nsec = (long)((unsigned long)(all % (unsigned long)hz) * (1000000000UL / (unsigned long)hz));
	return 0;
}
