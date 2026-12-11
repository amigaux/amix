/*
 * strtok_r.c -- strtok with its position kept in *save, not in a static.
 *
 * Defines: strtok_r
 * Origin: this repository
 * License: MIT
 */
#include <string.h>

char *
strtok_r(char *s, const char *delim, char **save)
{
	char *tok;

	if (s == NULL)
		s = *save;
	if (s == NULL)
		return NULL;
	s += strspn(s, delim);
	if (*s == '\0') {
		*save = NULL;
		return NULL;
	}
	tok = s;
	s += strcspn(s, delim);
	if (*s != '\0')
		*s++ = '\0';
	else
		s = NULL;
	*save = s;
	return tok;
}
