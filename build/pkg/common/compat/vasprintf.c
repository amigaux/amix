/*
 * vasprintf.c -- vsprintf into a buffer from malloc, made to fit.
 *
 * Defines: vasprintf
 * Origin: this repository
 * License: MIT
 *
 * The toolchain's vsnprintf measures and prints, so 64-bit values print right.
 * -1 and *out NULL on failure.
 */
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>

int
vasprintf(char **out, const char *fmt, va_list ap)
{
	va_list aq;
	int n;

	*out = NULL;
	va_copy(aq, ap);
	n = vsnprintf(NULL, 0, fmt, aq);
	va_end(aq);
	if (n < 0 || (*out = malloc((size_t)n + 1)) == NULL)
		return -1;
	return vsnprintf(*out, (size_t)n + 1, fmt, ap);
}
