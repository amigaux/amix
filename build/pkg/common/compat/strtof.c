/*
 * strtof.c -- a float from a string, over the library's strtod.
 *
 * Defines: strtof
 * Origin: this repository
 * License: MIT
 *
 * It reads what Amix's strtod reads: decimal numbers, not C99's hexadecimal
 * ones, "inf" or "nan". The result is the double rounded once more, so in rare
 * cases it is the float next to the nearest. Out of range is HUGE_VALF with
 * the sign, below the smallest normal float the value rounded; both set
 * ERANGE. Past a double's own range Amix's strtod sets ERANGE and returns
 * FLT_MAX, not HUGE_VAL, so errno is what tells. An overflowing value is never
 * converted: that would trap in a program that enables the overflow trap.
 */
#include <errno.h>
#include <stdlib.h>

float
strtof(const char *s, char **end)
{
	double d, a;
	volatile float f;	/* a register would keep the double's precision */
	int was = errno, over;

	errno = 0;
	d = strtod(s, end);
	a = d < 0 ? -d : d;
	over = errno == ERANGE && a > 1;
	if (errno == 0)
		errno = was;

	/* FLT_MAX and half a unit in its last place: from there it is infinite */
	if (over || a >= 0x1.ffffffp127) {
		errno = ERANGE;
		return d < 0 ? -__builtin_inff() : __builtin_inff();
	}
	f = (float)d;
	if (a != 0 && a < 0x1p-126)
		errno = ERANGE;
	return f;
}
