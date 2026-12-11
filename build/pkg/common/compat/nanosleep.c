/*
 * nanosleep.c -- a sleep shorter than a second, through poll(2).
 *
 * Defines: nanosleep
 * Origin: this repository
 * License: MIT
 *
 * Amix's clock ticks 60 times a second, so a sleep ends on a tick: it is never
 * shorter than asked and up to two ticks (33 ms) longer. When a signal ends it
 * early the result is -1 and EINTR, and *left gets the rest, counted in ticks
 * too, so setting the date does not disturb it.
 */
#include <sys/types.h>
#include <sys/times.h>
#include <errno.h>
#include <poll.h>
#include <time.h>
#include <unistd.h>

int
nanosleep(const struct timespec *want, struct timespec *left)
{
	struct tms unused;
	unsigned long start, gone;
	long hz, sec, ms;
	int r;

	if (want->tv_sec < 0 || want->tv_nsec < 0 || want->tv_nsec >= 1000000000L) {
		errno = EINVAL;
		return -1;
	}
	if ((hz = sysconf(_SC_CLK_TCK)) <= 0)
		hz = 60;
	if (want->tv_sec == 0 && want->tv_nsec == 0)
		return 0;
	sec = want->tv_sec;
	/* and a tick, as the one that is running may be about to end */
	ms = (want->tv_nsec + 999999L) / 1000000L + (999 + hz) / hz;
	start = (unsigned long)times(&unused);
	/* in steps of an hour: the kernel counts the milliseconds in ticks, in a long */
	while (sec > 3600) {
		if ((r = poll(NULL, 0, 3600 * 1000)) < 0)
			goto woken;
		sec -= 3600;
	}
	if ((r = poll(NULL, 0, (int)(sec * 1000 + ms))) >= 0)
		return 0;
woken:
	if (errno == EINTR && left != NULL) {
		gone = ((unsigned long)times(&unused) - start) & 0xffffffffUL;
		left->tv_sec = want->tv_sec - (long)(gone / (unsigned long)hz);
		left->tv_nsec = want->tv_nsec - (long)(gone % (unsigned long)hz) * (1000000000L / hz);
		if (left->tv_nsec < 0) {
			left->tv_nsec += 1000000000L;
			left->tv_sec--;
		}
		if (left->tv_sec < 0)
			left->tv_sec = left->tv_nsec = 0;
	}
	return -1;
}
