/*
 * 7-Zip AMIX wide-character compatibility implementation.
 * Wide-character functions are reused from the AMIX CDE port's
 * compat/lib/amix-compat.c. See userland/packages/LICENSE (MIT).
 */
/*
 * Wide-character strings and I/O (compat <wchar.h>).  Amix's locales are
 * single-byte; a character is converted with Amix's mbtowc and wctomb.
 */
#include <stdio.h>
#include <stdlib.h>
#include <ctype.h>
#include <wchar.h>

/*
 * wcslen -- return the number of wide characters before the terminator.
 * AMIX package-local implementation for the 7-Zip wchar compatibility layer.
 */
size_t
wcslen(const wchar_t *s)
{
	size_t n = 0;

	while (s[n] != 0)
		n++;
	return n;
}

wchar_t *
wcscpy(wchar_t *d, const wchar_t *s)
{
	wchar_t *r = d;

	while ((*d++ = *s++) != 0)
		;
	return r;
}

wchar_t *
wcsncpy(wchar_t *d, const wchar_t *s, size_t n)
{
	wchar_t *r = d;

	for (; n > 0 && *s; n--)
		*d++ = *s++;
	for (; n > 0; n--)
		*d++ = 0;
	return r;
}

wchar_t *
wcscat(wchar_t *d, const wchar_t *s)
{
	wcscpy(d + wcslen(d), s);
	return d;
}

wchar_t *
wcschr(const wchar_t *s, wchar_t c)
{
	for (;; s++) {
		if (*s == c)
			return (wchar_t *)s;
		if (*s == 0)
			return NULL;
	}
}

wchar_t *
wcswcs(const wchar_t *s, const wchar_t *f)
{
	size_t n = wcslen(f), i;

	if (n == 0)
		return (wchar_t *)s;
	for (; *s; s++) {
		for (i = 0; i < n && s[i] == f[i]; i++)
			;
		if (i == n)
			return (wchar_t *)s;
	}
	return NULL;
}

/* columns a character takes: 0 for NUL, -1 for a non-printing one, else 1 */
int
wcwidth(wchar_t c)
{
	if (c == 0)
		return 0;
	if ((unsigned long)c < 256)
		return isprint((int)c) ? 1 : -1;
	return 1;
}

int
wcswidth(const wchar_t *s, size_t n)
{
	int w = 0, cw;

	for (; n > 0 && *s; n--, s++) {
		if ((cw = wcwidth(*s)) < 0)
			return -1;
		w += cw;
	}
	return w;
}

wint_t
fgetwc(FILE *f)
{
	char buf[8];
	wchar_t wc;
	int c, n = 0;

	while (n < (int)sizeof buf) {
		if ((c = getc(f)) == EOF)
			return WEOF;
		buf[n++] = (char)c;
		if (mbtowc(&wc, buf, (size_t)n) >= 0)
			return (wint_t)wc;
	}
	return WEOF;
}

wint_t
fputwc(wchar_t wc, FILE *f)
{
	char buf[8];
	int n, i;

	if ((n = wctomb(buf, wc)) < 0)
		return WEOF;
	for (i = 0; i < n; i++)
		if (putc(buf[i], f) == EOF)
			return WEOF;
	return (wint_t)wc;
}

/*
 * fwprintf: the format narrowed with wctomb and handed to vfprintf, with
 * %lc as %c (a wint_t is an int's size here, and a character one byte).
 * %ls is not supported; nothing in CDE passes one.
 */
#include <stdarg.h>

int
fwprintf(FILE *f, const wchar_t *fmt, ...)
{
	char nf[1024];
	size_t n = 0;
	int k, r;
	va_list ap;

	for (; *fmt && n + 8 < sizeof nf; fmt++) {
		if (fmt[0] == L'%' && fmt[1] == L'l' && fmt[2] == L'c') {
			nf[n++] = '%';
			nf[n++] = 'c';
			fmt += 2;
			continue;
		}
		if ((k = wctomb(nf + n, *fmt)) < 0)
			nf[n++] = '?';
		else
			n += (size_t)k;
	}
	nf[n] = '\0';
	va_start(ap, fmt);
	r = vfprintf(f, nf, ap);
	va_end(ap);
	return r;
}

wint_t
getwc(FILE *f)
{
	return fgetwc(f);
}

wint_t
putwc(wchar_t wc, FILE *f)
{
	return fputwc(wc, f);
}


/*
 * wcscmp: lexicographic comparison of wide-character strings.
 *
 * AMIX package-local compatibility implementation for 7-Zip.
 * Returns a negative value, zero, or a positive value.
 */
int
wcscmp(const wchar_t *s1, const wchar_t *s2)
{
    while (*s1 != 0 && *s1 == *s2) {
        s1++;
        s2++;
    }

    if (*s1 < *s2)
        return -1;
    if (*s1 > *s2)
        return 1;
    return 0;
}


/*
 * wmemcpy -- copy a counted sequence of wide characters.
 * Package-local AMIX compatibility implementation for 7-Zip.
 */
wchar_t *
wmemcpy(wchar_t *dest, const wchar_t *src, size_t n)
{
    wchar_t *result = dest;

    while (n > 0) {
        *dest++ = *src++;
        n--;
    }

    return result;
}


/*
 * wcsstr -- locate a wide-character substring.
 * Reuses the CDE compatibility implementation of wcswcs.
 */
wchar_t *
wcsstr(const wchar_t *haystack, const wchar_t *needle)
{
    return wcswcs(haystack, needle);
}
