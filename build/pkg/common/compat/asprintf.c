/*
 * asprintf.c -- sprintf into a buffer from malloc, made to fit.
 *
 * Defines: asprintf
 * Origin: this repository
 * License: MIT
 * Uses: vasprintf
 */
#include <stdarg.h>
#include <stdio.h>

int
asprintf(char **out, const char *fmt, ...)
{
	va_list ap;
	int n;

	va_start(ap, fmt);
	n = vasprintf(out, fmt, ap);
	va_end(ap);
	return n;
}
