/* strtoimax: strtoll under its other name. MIT, this repository. */
#include "check.h"
#include <inttypes.h>

int
main(void)
{
	char *e;

	CHECK(sizeof(intmax_t) == 8);
	CHECK(strtoimax("-9223372036854775808 ", &e, 10) == INTMAX_MIN && *e == ' ');
	CHECK(strtoimax("0x7fffffffffffffff", &e, 0) == INTMAX_MAX && *e == '\0');
	errno = 0;
	CHECK(strtoimax("9223372036854775808", &e, 10) == INTMAX_MAX && errno == ERANGE);
	return check_done("strtoimax");
}
