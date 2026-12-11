/*
 * strtoll.c -- a 64-bit signed number from a string, as C99 has it.
 *
 * Defines: strtoll
 * Origin: this repository
 * License: MIT
 * Uses: strtoull
 *
 * As strtoull reads it; past the ends LLONG_MAX or LLONG_MIN, and ERANGE.
 */
#include <ctype.h>
#include <errno.h>
#include <stdlib.h>

#define MOST	9223372036854775807LL

long long
strtoll(const char *s, char **end, int base)
{
	const char *p = s;
	unsigned long long v;
	char *e;
	int neg = 0, was = errno, over;

	while (isspace((unsigned char)*p))
		p++;
	if (*p == '-' || *p == '+')
		neg = *p++ == '-';
	if (isspace((unsigned char)*p) || *p == '-' || *p == '+') {
		/* strtoull would take what may not follow a sign */
		if (end)
			*end = (char *)s;
		return 0;
	}
	errno = 0;
	v = strtoull(p, &e, base);
	over = errno == ERANGE;
	if (errno == 0)
		errno = was;
	if (end)
		*end = e == p ? (char *)s : e;
	if (neg) {
		if (over || v > (unsigned long long)MOST + 1) {
			errno = ERANGE;
			return -MOST - 1;
		}
		return v == (unsigned long long)MOST + 1 ? -MOST - 1 : -(long long)v;
	}
	if (over || v > (unsigned long long)MOST) {
		errno = ERANGE;
		return MOST;
	}
	return (long long)v;
}
