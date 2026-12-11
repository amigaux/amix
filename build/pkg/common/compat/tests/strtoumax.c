/* strtoumax: strtoull under its other name. MIT, this repository. */
#include "check.h"
#include <inttypes.h>

int
main(void)
{
	char *e;

	CHECK(sizeof(uintmax_t) == 8);
	CHECK(strtoumax("18446744073709551615 ", &e, 10) == UINTMAX_MAX && *e == ' ');
	CHECK(strtoumax("0x100000000", &e, 0) == 4294967296ULL && *e == '\0');
	errno = 0;
	CHECK(strtoumax("18446744073709551616", &e, 10) == UINTMAX_MAX && errno == ERANGE);
	return check_done("strtoumax");
}
