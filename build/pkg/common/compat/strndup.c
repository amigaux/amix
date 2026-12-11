/*
 * strndup.c -- a copy of at most n bytes of a string, from malloc.
 *
 * Defines: strndup
 * Origin: this repository
 * License: MIT
 */
#include <stdlib.h>
#include <string.h>

char *
strndup(const char *s, size_t n)
{
	size_t len = 0;
	char *p;

	while (len < n && s[len] != '\0')
		len++;
	if ((p = malloc(len + 1)) == NULL)
		return NULL;
	memcpy(p, s, len);
	p[len] = '\0';
	return p;
}
