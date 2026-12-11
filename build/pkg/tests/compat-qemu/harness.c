/*
 * harness.c -- runs a COMPAT member's test as Amix code under qemu-m68k, for
 * the members whose test makes no system call (compat-selftest.sh has the
 * list). MIT, this repository.
 *
 * qemu emulates Linux, whose system calls are not Amix's: the same trap with
 * the arguments in registers. So what libc.a would ask the kernel for while
 * these tests run comes from here: output, memory and the exit. The rest,
 * strtod and sprintf for instance, is Amix's own libc.a.
 */
#include <errno.h>
#include <stdio.h>
#include <string.h>

extern char **_environ;
int main(int, char **);
int write(int, const void *, unsigned);
int _write(int, const void *, unsigned);
int ioctl(int, int, ...);
int _ioctl(int, int, ...);
void *malloc(size_t);
void *realloc(void *, size_t);
void *calloc(size_t, size_t);
void free(void *);
void start(void);

/* libc.so.1 has 0 here, c_issue_4: an overflowing strtod gives FLT_MAX */
extern const int _lib_version;
const int _lib_version = 0;

static long
linux_call(long number, long a, long b, long c)
{
	register long d0 __asm__("d0") = number;
	register long d1 __asm__("d1") = a;
	register long d2 __asm__("d2") = b;
	register long d3 __asm__("d3") = c;

	__asm__ volatile ("trap #0" : "+d" (d0) : "d" (d1), "d" (d2), "d" (d3) : "memory");
	return d0;
}

int
_write(int fd, const void *p, unsigned n)
{
	return (int)linux_call(4, fd, (long)p, (long)n);
}

int
write(int fd, const void *p, unsigned n)
{
	return _write(fd, p, n);
}

/* libc asks whether stdout is a terminal: it is not */
int
_ioctl(int fd, int what, ...)
{
	(void)fd;
	(void)what;
	errno = ENOTTY;
	return -1;
}

int
ioctl(int fd, int what, ...)
{
	return _ioctl(fd, what);
}

/* memory that is never given back; each piece has its size before it */
static long arena[262144 / sizeof(long)];
static size_t used;

void *
malloc(size_t n)
{
	long *p = arena + used;
	size_t words = (n + sizeof(long) - 1) / sizeof(long) + 2;

	if (words > sizeof arena / sizeof arena[0] - used)
		return NULL;
	used += words;
	p[0] = (long)n;
	return p + 2;
}

void *
realloc(void *old, size_t n)
{
	void *p = malloc(n);
	size_t had = old != NULL ? (size_t)((long *)old)[-2] : 0;

	if (p != NULL && old != NULL)
		memcpy(p, old, had < n ? had : n);
	return p;
}

void *
calloc(size_t n, size_t size)
{
	void *p = malloc(n * size);

	return p != NULL ? memset(p, 0, n * size) : NULL;
}

void
free(void *p)
{
	(void)p;
}

void
start(void)
{
	static char *argv[] = { "test", NULL };
	static char *env[] = { "PATH=/usr/bin", NULL };
	int r;

	_environ = env;		/* as crt1.o does */
	r = main(1, argv);

	(void)fflush(stdout);
	(void)linux_call(1, r, 0, 0);
	for (;;)
		;
}
