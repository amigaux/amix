/*
 * printf.c -- printf, fprintf, vprintf and vfprintf that print 64-bit values.
 *
 * Defines: fprintf printf vfprintf vprintf
 * Origin: this repository
 * License: MIT
 * Overrides: fprintf printf vfprintf vprintf
 *
 * Amix's own read a long long (%lld, %jd) as a long and take every argument
 * after it from the wrong place, and know no %zu. These print through the
 * toolchain's vsnprintf, which has all of them, and write the result with
 * fwrite. sprintf and vsprintf cannot be had this way: that vsnprintf calls
 * Amix's sprintf for the other conversions, so one defined in the program
 * would call itself. Use snprintf instead.
 */
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>

int
vfprintf(FILE *fp, const char *fmt, va_list ap)
{
	char small[512], *p = small;
	va_list aq;
	int n, ok;

	va_copy(aq, ap);
	n = vsnprintf(small, sizeof small, fmt, aq);
	va_end(aq);
	if (n >= (int)sizeof small) {
		if ((p = malloc((size_t)n + 1)) == NULL)
			return -1;
		n = vsnprintf(p, (size_t)n + 1, fmt, ap);
	}
	ok = n == 0 || (n > 0 && fwrite(p, 1, (size_t)n, fp) == (size_t)n);
	if (p != small)
		free(p);
	return ok ? n : -1;
}

int
fprintf(FILE *fp, const char *fmt, ...)
{
	va_list ap;
	int n;

	va_start(ap, fmt);
	n = vfprintf(fp, fmt, ap);
	va_end(ap);
	return n;
}

int
vprintf(const char *fmt, va_list ap)
{
	return vfprintf(stdout, fmt, ap);
}

int
printf(const char *fmt, ...)
{
	va_list ap;
	int n;

	va_start(ap, fmt);
	n = vfprintf(stdout, fmt, ap);
	va_end(ap);
	return n;
}
