/*
 * round: halfway cases, the neighbours a sloppy one gets wrong, the ends.
 * The values go through volatile, so that the machine rounds and not the
 * compiler, and no register keeps more bits than a double has.
 * MIT, this repository.
 */
#include "check.h"
#include <math.h>

static double
r(double x)
{
	volatile double in = x, out = round(in);

	return out;
}

int
main(void)
{
	double z;

	CHECK(r(0.5) == 1.0);
	CHECK(r(-0.5) == -1.0);
	CHECK(r(1.5) == 2.0);
	CHECK(r(2.5) == 3.0);
	CHECK(r(-2.5) == -3.0);
	CHECK(r(2.4) == 2.0);
	CHECK(r(-2.6) == -3.0);
	CHECK(r(7.0) == 7.0);
	CHECK(r(0x1.fffffffffffffp-2) == 0.0);		/* just under a half */
	CHECK(r(4294967296.5) == 4294967297.0);
	CHECK(r(4503599627370495.5) == 4503599627370496.0);
	CHECK(r(4503599627370497.0) == 4503599627370497.0);
	CHECK(r(-9007199254740991.0) == -9007199254740991.0);
	CHECK(r(1e300) == 1e300);
	CHECK(r(__builtin_inf()) == __builtin_inf());
	z = r(-0.0);
	CHECK(z == 0.0 && __builtin_signbit(z));
	z = r(-0.3);
	CHECK(z == 0.0 && __builtin_signbit(z));
	z = r(__builtin_nan(""));
	CHECK(z != z);
	return check_done("round");
}
