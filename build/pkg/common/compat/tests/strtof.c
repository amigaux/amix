/* strtof: exact values, the ends of the range, the rest of the string. MIT, this repository. */
#include "check.h"
#include <stdlib.h>

static float
get(const char *s, const char *rest, int err)
{
	char *e;
	volatile float f;

	errno = 0;
	f = strtof(s, &e);
	CHECK(strcmp(e, rest) == 0);
	CHECK(errno == err);
	return f;
}

int
main(void)
{
	float big;

	CHECK(get("1.5", "", 0) == 1.5f);
	CHECK(get(" -0.25x", "x", 0) == -0.25f);
	CHECK(get("1e3 ", " ", 0) == 1000.0f);
	CHECK(get("0", "", 0) == 0.0f);
	CHECK(get("none", "none", 0) == 0.0f);
	/* a float, not a double: 0.1 in 24 bits */
	CHECK(get("0.1", "", 0) == 0.1f);
	CHECK((double)get("0.1", "", 0) != 0.1);
	CHECK(get("16777217", "", 0) == 16777216.0f);
	CHECK(get("3.4028234e38", "", 0) == 0x1.fffffep127f);
	big = get("1e39", "", ERANGE);
	CHECK(__builtin_isinf(big) && big > 0);
	big = get("-1e39", "", ERANGE);
	CHECK(__builtin_isinf(big) && big < 0);
	/* past a double's range too, where Amix's strtod returns FLT_MAX */
	big = get("1e400", "", ERANGE);
	CHECK(__builtin_isinf(big) && big > 0);
	big = get("-1e400x", "x", ERANGE);
	CHECK(__builtin_isinf(big) && big < 0);
	CHECK(get("1e-400", "", ERANGE) == 0.0f);
	errno = 77;
	CHECK(strtof("3", NULL) == 3.0f && errno == 77);
	CHECK(get("1.17549436e-38", "", 0) == 0x1p-126f);
	CHECK(get("1e-60", "", ERANGE) == 0.0f);
	CHECK(strtof("2.5", NULL) == 2.5f);
	return check_done("strtof");
}
