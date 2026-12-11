/*
 * mkstemp.c -- a new file of a name nobody else has, mode 0600.
 *
 * Defines: mkstemp
 * Origin: this repository
 * License: MIT
 *
 * The six X that end the template become letters and digits; a name that is
 * taken gives way to the next. Amix's mktemp puts the process id and one letter
 * there, 26 names a process.
 *
 * An s5 file system cuts a name at 14 characters without a word, on create and
 * on open alike, and the X are what it cuts. Names that long are refused there
 * with ENAMETOOLONG: they could all be one file. A ufs takes 255.
 */
#include <sys/types.h>
#include <errno.h>
#include <fcntl.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

/* the longest name the directory of TMPL takes, or -1 */
static long
longest(char *tmpl, char *base)
{
	char was;
	long n;

	if (base == tmpl)
		return pathconf(".", _PC_NAME_MAX);
	if (base == tmpl + 1)
		return pathconf("/", _PC_NAME_MAX);
	was = base[-1];
	base[-1] = '\0';
	n = pathconf(tmpl, _PC_NAME_MAX);
	base[-1] = was;
	return n;
}

int
mkstemp(char *tmpl)
{
	static const char set[] =
	    "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";
	static unsigned long seq;
	size_t len = strlen(tmpl);
	char *x, *base;
	unsigned long v;
	long most;
	int tries, i, fd, was = errno;

	if (len < 6 || strcmp(tmpl + len - 6, "XXXXXX") != 0) {
		errno = EINVAL;
		return -1;
	}
	x = tmpl + len - 6;
	base = strrchr(tmpl, '/');
	base = base != NULL ? base + 1 : tmpl;
	most = longest(tmpl, base);
	if (most > 0 && strlen(base) > (size_t)most) {
		errno = ENAMETOOLONG;
		return -1;
	}
	for (tries = 0; tries < 10000; tries++) {
		v = ((unsigned long)getpid() << 16) ^ (unsigned long)time(NULL)
		    ^ (++seq * 2654435761UL);
		for (i = 0; i < 6; i++) {
			x[i] = set[v % 62];
			v /= 62;
		}
		fd = open(tmpl, O_RDWR | O_CREAT | O_EXCL, 0600);
		if (fd >= 0) {
			errno = was;
			return fd;
		}
		if (errno != EEXIST)
			return -1;
	}
	return -1;
}
