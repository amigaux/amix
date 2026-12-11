/*
 * isblank.c -- C99's isblank: a space or a tab, in every Amix locale.
 *
 * Defines: isblank
 * Origin: this repository
 * License: MIT
 */
#include <ctype.h>

int
isblank(int c)
{
	return c == ' ' || c == '\t';
}
