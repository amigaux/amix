/*
 * amix.c of test-compat: the names of Amix's libraries that COMPAT members
 * call and the build host's lack. MIT, this repository.
 */
#include <sys/types.h>
#include <unistd.h>

int _ftruncate(int, off_t);

int
_ftruncate(int fd, off_t len)
{
	return ftruncate(fd, len);
}
