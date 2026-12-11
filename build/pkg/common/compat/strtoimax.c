/*
 * strtoimax.c -- strtoll by the name <inttypes.h> has.
 *
 * Defines: strtoimax
 * Origin: this repository
 * License: MIT
 * Uses: strtoll
 */
#include <inttypes.h>
#include <stdlib.h>

intmax_t
strtoimax(const char *s, char **end, int base)
{
	return strtoll(s, end, base);
}
