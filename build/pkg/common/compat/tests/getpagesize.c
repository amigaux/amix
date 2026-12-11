/* getpagesize: the size the system says. MIT, this repository. */
#include "check.h"
#include <unistd.h>

int
main(void)
{
	int n = getpagesize();

	CHECK((long)n == sysconf(_SC_PAGESIZE));
	CHECK(n >= 2048 && n <= 8192 && (n & (n - 1)) == 0);
	return check_done("getpagesize");
}
