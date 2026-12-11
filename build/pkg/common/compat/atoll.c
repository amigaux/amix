/*
 * atoll.c -- a 64-bit decimal number from a string.
 *
 * Defines: atoll
 * Origin: this repository
 * License: MIT
 * Uses: strtoll
 */
#include <stdlib.h>

long long
atoll(const char *s)
{
	return strtoll(s, (char **)0, 10);
}
