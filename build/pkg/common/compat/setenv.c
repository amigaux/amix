/*
 * setenv.c -- setenv and unsetenv, which SVR4.0 has only putenv for.
 *
 * Defines: setenv unsetenv
 * Origin: acompat 0.1, src/env.c
 * License: BSD-2-Clause
 * Programs-only: it remembers which strings of the environment are its own
 *
 * putenv keeps the caller's pointer, so setenv gives it a copy from malloc, and
 * frees that copy when the same name is set again: a program that sets a name
 * in a loop does not grow. A string that was there before is never freed, nor
 * is one for TZ, which libc's time calls parse in place. Changed from acompat's
 * on both points POSIX makes: a NULL value is EINVAL, and the list of strings
 * has no fixed size.
 *
 * environ is _environ here: libc.so.1 exports that name alone.
 */

/*
 * Copyright (c) 2026 Jussi Alanärä
 *
 * Redistribution and use in source and binary forms, with or without
 * modification, are permitted provided that the following conditions are met:
 *
 * 1. Redistributions of source code must retain the above copyright notice, this
 *    list of conditions and the following disclaimer.
 *
 * 2. Redistributions in binary form must reproduce the above copyright notice,
 *    this list of conditions and the following disclaimer in the documentation
 *    and/or other materials provided with the distribution.
 *
 * THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
 * ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
 * WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
 * DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE
 * FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
 * DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
 * SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER
 * CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY,
 * OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
 * OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
 */

#include <errno.h>
#include <stdlib.h>
#include <string.h>

extern char **_environ;

static char **own;		/* the strings malloc gave us, in no order */
static int own_n, own_max;

static int
bad_name(const char *name)
{
	if (name != NULL && *name != '\0' && strchr(name, '=') == NULL)
		return 0;
	errno = EINVAL;
	return 1;
}

/* the environment's entry for NAME, or -1 */
static int
find(const char *name, size_t len)
{
	int i;

	for (i = 0; _environ != NULL && _environ[i] != NULL; i++)
		if (strncmp(_environ[i], name, len) == 0 && _environ[i][len] == '=')
			return i;
	return -1;
}

/* P has left the environment: free it if it is ours */
static void
drop(char *p)
{
	int i;

	for (i = 0; i < own_n; i++)
		if (own[i] == p) {
			own[i] = own[--own_n];
			if (strncmp(p, "TZ=", 3) != 0)
				free(p);
			return;
		}
}

int
setenv(const char *name, const char *value, int overwrite)
{
	size_t len, vlen;
	char *new, *old, **p;
	int i;

	if (bad_name(name))
		return -1;
	if (value == NULL) {
		errno = EINVAL;
		return -1;
	}
	len = strlen(name);
	vlen = strlen(value);
	i = find(name, len);
	if (i >= 0 && !overwrite)
		return 0;
	old = i >= 0 ? _environ[i] : NULL;
	if (own_n == own_max) {
		p = realloc(own, (size_t)(own_max + 16) * sizeof *own);
		if (p == NULL)
			return -1;
		own = p;
		own_max += 16;
	}
	if ((new = malloc(len + vlen + 2)) == NULL)
		return -1;
	memcpy(new, name, len);
	new[len] = '=';
	memcpy(new + len + 1, value, vlen + 1);
	if (putenv(new) != 0) {
		free(new);
		errno = ENOMEM;
		return -1;
	}
	if (old != NULL)
		drop(old);	/* only now: the environment no longer holds it */
	own[own_n++] = new;
	return 0;
}

int
unsetenv(const char *name)
{
	size_t len;
	char *old;
	int i;

	if (bad_name(name))
		return -1;
	len = strlen(name);
	/* again, as an environment may hold a name twice */
	while ((i = find(name, len)) >= 0) {
		old = _environ[i];
		for (; _environ[i] != NULL; i++)
			_environ[i] = _environ[i + 1];
		drop(old);
	}
	return 0;
}
