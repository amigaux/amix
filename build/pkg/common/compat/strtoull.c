/*
 * strtoull.c -- a 64-bit unsigned number from a string, as C99 has it.
 *
 * Defines: strtoull
 * Origin: this repository
 * License: MIT
 *
 * Leading space, a sign, base 0 (0x hex, 0 octal, else decimal) or 2..36. Too
 * large a number is ULLONG_MAX and ERANGE; a minus sign negates the result in
 * unsigned arithmetic, which is no error. Without digits *end is s and the
 * value 0; a base that is none is EINVAL.
 */
#include <ctype.h>
#include <errno.h>
#include <stdlib.h>

unsigned long long
strtoull(const char *s, char **end, int base)
{
	const char *p = s;
	unsigned long long v = 0, most;
	int neg = 0, any = 0, over = 0, last, c;

	while (isspace((unsigned char)*p))
		p++;
	if (*p == '-' || *p == '+')
		neg = *p++ == '-';
	if ((base == 0 || base == 16) && p[0] == '0' &&
	    (p[1] == 'x' || p[1] == 'X') && isxdigit((unsigned char)p[2])) {
		p += 2;
		base = 16;
	} else if (base == 0)
		base = *p == '0' ? 8 : 10;
	if (base < 2 || base > 36) {
		errno = EINVAL;
		if (end)
			*end = (char *)s;
		return 0;
	}
	/* one 64-bit division a number, not one a digit: it is a slow call */
	most = ~0ULL / (unsigned)base;
	last = (int)(~0ULL % (unsigned)base);
	for (;; p++) {
		c = (unsigned char)*p;
		if (c >= '0' && c <= '9')
			c -= '0';
		else if (c >= 'a' && c <= 'z')
			c -= 'a' - 10;
		else if (c >= 'A' && c <= 'Z')
			c -= 'A' - 10;
		else
			break;
		if (c >= base)
			break;
		any = 1;
		if (over || v > most || (v == most && c > last))
			over = 1;
		else
			v = v * (unsigned)base + (unsigned)c;
	}
	if (end)
		*end = (char *)(any ? p : s);
	if (over) {
		errno = ERANGE;
		return ~0ULL;
	}
	return neg ? -v : v;
}
