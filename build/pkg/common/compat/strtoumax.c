/*
 * strtoumax.c -- strtoull by the name <inttypes.h> has.
 *
 * Defines: strtoumax
 * Origin: this repository
 * License: MIT
 * Uses: strtoull
 */
#include <inttypes.h>
#include <stdlib.h>

uintmax_t
strtoumax(const char *s, char **end, int base)
{
	return strtoull(s, end, base);
}
