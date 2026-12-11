/* nanosleep: not shorter than asked; a signal, and what is left. MIT, this repository. */
#include "check.h"
#include <sys/types.h>
#include <sys/times.h>
#include <signal.h>
#include <time.h>
#include <unistd.h>

static void
wake(int sig)
{
	(void)sig;
}

/* milliseconds a sleep of NSEC took, by the clock ticks */
static long
took(time_t sec, long nsec)
{
	struct timespec t;
	struct tms unused;
	long hz = sysconf(_SC_CLK_TCK);
	clock_t from;

	t.tv_sec = sec;
	t.tv_nsec = nsec;
	from = times(&unused);
	if (nanosleep(&t, NULL) != 0)
		return -1;
	return (long)(times(&unused) - from) * 1000 / hz;
}

int
main(void)
{
	struct timespec t, left;
	long ms;

	ms = took(0, 200000000L);
	CHECK(ms >= 199 && ms < 2000);
	ms = took(1, 100000000L);
	CHECK(ms >= 1099 && ms < 4000);
	ms = took(0, 1);
	CHECK(ms >= 0 && ms < 1000);
	CHECK(took(0, 0) == 0);

	(void)signal(SIGALRM, wake);
	t.tv_sec = 30;
	t.tv_nsec = 500000000L;
	(void)alarm(2);
	errno = 0;
	CHECK(nanosleep(&t, &left) == -1 && errno == EINTR);
	CHECK(left.tv_sec >= 26 && left.tv_sec <= 29);
	CHECK(left.tv_nsec >= 0 && left.tv_nsec < 1000000000L);

	t.tv_sec = 0;
	t.tv_nsec = 1000000000L;
	errno = 0;
	CHECK(nanosleep(&t, NULL) == -1 && errno == EINVAL);
	t.tv_nsec = -1;
	CHECK(nanosleep(&t, NULL) == -1);
	return check_done("nanosleep");
}
