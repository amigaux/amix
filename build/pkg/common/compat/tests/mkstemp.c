/* mkstemp: a new file, its mode, another name each time, bad templates. MIT, this repository. */
#include "check.h"
#include <sys/types.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <stdlib.h>
#include <unistd.h>

int
main(void)
{
	char a[64], b[64], c[300];
	struct stat st;
	long most;
	int fa, fb, i, bad = 0;

	strcpy(a, "/tmp/cptXXXXXX");
	strcpy(b, a);
	errno = 77;
	fa = mkstemp(a);
	CHECK(fa >= 0 && errno == 77);
	/* six letters or digits, which may be X too; that they are new, the
	 * second name below shows */
	CHECK(strncmp(a, "/tmp/cpt", 8) == 0 && strlen(a) == 14
	    && strspn(a + 8, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789") == 6);
	CHECK(stat(a, &st) == 0 && st.st_size == 0 && (st.st_mode & 0777) == 0600);
	CHECK(write(fa, "x", 1) == 1 && lseek(fa, 0L, 0) == 0 && read(fa, c, 1) == 1 && c[0] == 'x');
	fb = mkstemp(b);
	CHECK(fb >= 0 && strcmp(a, b) != 0);
	(void)close(fa);
	(void)close(fb);
	(void)unlink(a);
	(void)unlink(b);
	/* more than mktemp's 26 names */
	for (i = 0; i < 60; i++) {
		strcpy(a, "/tmp/cptXXXXXX");
		if ((fa = mkstemp(a)) < 0) {
			bad++;
			continue;
		}
		(void)close(fa);
		(void)unlink(a);
	}
	CHECK(bad == 0);
	/* in the current directory, and in / by its own rule */
	CHECK(chdir("/tmp") == 0);
	strcpy(a, "cptXXXXXX");
	fa = mkstemp(a);
	CHECK(fa >= 0 && stat(a, &st) == 0);
	if (fa >= 0)
		(void)close(fa);
	(void)unlink(a);

	errno = 0;
	strcpy(a, "/tmp/cptXXXXX");
	CHECK(mkstemp(a) == -1 && errno == EINVAL);
	strcpy(a, "/tmp/cptXXXXXXz");
	errno = 0;
	CHECK(mkstemp(a) == -1 && errno == EINVAL);
	strcpy(a, "X");
	CHECK(mkstemp(a) == -1);
	strcpy(a, "/no-such-dir/cptXXXXXX");
	errno = 0;
	CHECK(mkstemp(a) == -1 && errno == ENOENT);
	/* a name longer than the file system keeps */
	most = pathconf("/tmp", _PC_NAME_MAX);
	CHECK(most >= 14 && most < 290);
	strcpy(c, "/tmp/");
	for (i = 5; i < 5 + most - 5; i++)
		c[i] = 'n';
	strcpy(c + i, "XXXXXX");
	errno = 0;
	CHECK(mkstemp(c) == -1 && errno == ENAMETOOLONG);
	strcpy(c + i - 1, "XXXXXX");
	fa = mkstemp(c);
	CHECK(fa >= 0 && stat(c, &st) == 0);
	if (fa >= 0)
		(void)close(fa);
	(void)unlink(c);
	return check_done("mkstemp");
}
