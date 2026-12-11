/* clock_gettime: the date, and a clock that never goes back. MIT, this repository. */
#include "check.h"
#include <time.h>
#include <unistd.h>

int
main(void)
{
	struct timespec a, b;
	time_t now;
	long n;

	now = time(NULL);
	CHECK(clock_gettime(CLOCK_REALTIME, &a) == 0);
	CHECK(a.tv_sec >= now - 1 && a.tv_sec <= now + 2);
	CHECK(a.tv_nsec >= 0 && a.tv_nsec < 1000000000L);
	CHECK(clock_gettime(CLOCK_MONOTONIC, &a) == 0);
	for (n = 0; n < 2000; n++) {
		if (clock_gettime(CLOCK_MONOTONIC, &b) != 0 || b.tv_nsec < 0 || b.tv_nsec >= 1000000000L)
			break;
		if (b.tv_sec < a.tv_sec || (b.tv_sec == a.tv_sec && b.tv_nsec < a.tv_nsec))
			break;
		a = b;
	}
	CHECK(n == 2000);
	(void)sleep(2);
	CHECK(clock_gettime(CLOCK_MONOTONIC, &b) == 0);
	n = (long)(b.tv_sec - a.tv_sec) * 1000 + (b.tv_nsec - a.tv_nsec) / 1000000;
	CHECK(n >= 900 && n < 10000);	/* SVR4's sleep may be a second short */
	errno = 0;
	CHECK(clock_gettime((clockid_t)99, &a) == -1 && errno == EINVAL);
	return check_done("clock_gettime");
}
