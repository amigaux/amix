/* gmtime_r: gmtime's answer in the caller's struct, kept past the next call. MIT, this repository. */
#include "check.h"
#include <time.h>

int
main(void)
{
	time_t a = 86400L * 365, b = 1000000000L;
	struct tm one, two, *p;

	memset(&one, 0, sizeof one);
	p = gmtime_r(&a, &one);
	CHECK(p == &one);
	p = gmtime_r(&b, &two);
	CHECK(p == &two);
	p = gmtime(&a);
	CHECK(p != &one && p->tm_year == one.tm_year && p->tm_yday == one.tm_yday &&
	    p->tm_hour == one.tm_hour && p->tm_min == one.tm_min && p->tm_sec == one.tm_sec);
	p = gmtime(&b);
	CHECK(p->tm_year == two.tm_year && p->tm_yday == two.tm_yday && p->tm_hour == two.tm_hour &&
	    p->tm_min == two.tm_min && p->tm_isdst == two.tm_isdst);
	CHECK(two.tm_year == 101 && two.tm_mon == 8 && two.tm_sec == 40);
	return check_done("gmtime_r");
}
