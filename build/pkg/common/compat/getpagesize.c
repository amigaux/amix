/*
 * getpagesize.c -- the size of a memory page, from sysconf.
 *
 * Defines: getpagesize
 * Origin: this repository
 * License: MIT
 *
 * 2048 bytes on the 68030 kernel, more on the 68040 and 68060's: a program
 * must not assume one. A value that can be no page size becomes 8192, the
 * boundary programs are linked to.
 */
#include <sys/types.h>
#include <unistd.h>

int
getpagesize(void)
{
	long v = sysconf(_SC_PAGESIZE);

	return v < 512 || v > 65536 || (v & (v - 1)) != 0 ? 8192 : (int)v;
}
