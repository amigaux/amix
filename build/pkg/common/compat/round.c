/*
 * round.c -- to the nearest integer, halfway cases away from zero (C99).
 *
 * Defines: round
 * Origin: this repository
 * License: MIT
 *
 * Without libm. From 2^52 up a double is an integer already, and a NaN fails
 * the test; a zero is returned as it is, so it keeps its sign, and a value that
 * rounds to zero keeps its own.
 */
#include <math.h>

double
round(double x)
{
	double a = x < 0.0 ? -x : x, t;

	if (!(a < 4503599627370496.0) || a == 0.0)
		return x;
	t = (double)(long long)a;
	if (a - t >= 0.5)
		t += 1.0;
	return x < 0.0 ? -t : t;
}
