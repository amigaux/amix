/*
 * ftruncate: every length gives the size asked for, keeps the bytes before
 * it, and leaves the file offset alone. MIT, this repository.
 */
#include "check.h"
#include <sys/types.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <stdlib.h>
#include <unistd.h>

#define SIZE	200000L		/* past the direct blocks of UFS (96 KiB) */

static char buf[4096];

static int
byte_at(long pos)
{
	return (int)((pos * 7 + pos / 251) & 0xff);
}

static int
fill(int fd, long size)
{
	long pos;
	int i, n;

	if (lseek(fd, 0, SEEK_SET) != 0)
		return -1;
	for (pos = 0; pos < size; pos += n) {
		n = size - pos < (long)sizeof buf ? (int)(size - pos) : (int)sizeof buf;
		for (i = 0; i < n; i++)
			buf[i] = (char)byte_at(pos + i);
		if (write(fd, buf, n) != n)
			return -1;
	}
	return 0;
}

static long
size_of(int fd)
{
	struct stat st;

	return fstat(fd, &st) < 0 ? -1L : (long)st.st_size;
}

/* the first LEN bytes are what fill wrote, the rest zero up to the end */
static int
intact(int fd, long len)
{
	long pos = 0;
	int i, n;

	if (lseek(fd, 0, SEEK_SET) != 0)
		return 0;
	while ((n = read(fd, buf, sizeof buf)) > 0)
		for (i = 0; i < n; i++, pos++)
			if ((buf[i] & 0xff) != (pos < len ? byte_at(pos) : 0))
				return 0;
	return n == 0;
}

int
main(void)
{
	static const long cuts[] = { SIZE - 1, SIZE - 4097, 163841, 163840, 100001,
	    98304, 8193, 8192, 8191, 1, 0 };
	char name[32];
	unsigned i;
	int fd, wr;

	sprintf(name, "/tmp/cft%ld", (long)getpid());
	fd = open(name, O_RDWR | O_CREAT | O_TRUNC, 0600);
	CHECK(fd >= 0);
	if (fd < 0)
		return check_done("ftruncate");
	for (i = 0; i < sizeof cuts / sizeof cuts[0]; i++) {
		CHECK(fill(fd, SIZE) == 0 && size_of(fd) == SIZE);
		CHECK(lseek(fd, 5, SEEK_SET) == 5);
		CHECK(ftruncate(fd, cuts[i]) == 0);
		CHECK(lseek(fd, 0, SEEK_CUR) == 5);
		CHECK(size_of(fd) == cuts[i]);
		CHECK(intact(fd, cuts[i]));
	}
	/* longer than the file: zeros */
	CHECK(fill(fd, 100) == 0 && ftruncate(fd, 100) == 0);
	CHECK(ftruncate(fd, 9000) == 0 && size_of(fd) == 9000);
	CHECK(intact(fd, 100));
	/* a write-only descriptor cannot give the tail back: refused, unharmed */
	CHECK(fill(fd, SIZE) == 0);
	wr = open(name, O_WRONLY);
	CHECK(wr >= 0);
	errno = 0;
	CHECK(ftruncate(wr, SIZE - 1) == -1 && errno == EBADF);
	CHECK(size_of(fd) == SIZE && intact(fd, SIZE));
	(void)close(wr);
	(void)close(fd);
	(void)unlink(name);
	errno = 0;
	CHECK(ftruncate(-1, 0) == -1 && errno == EBADF);
	return check_done("ftruncate");
}
