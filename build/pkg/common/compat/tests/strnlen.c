/* strnlen: the length, and no byte read past n. MIT, this repository. */
#include "check.h"

int
main(void)
{
	static const char raw[3] = { 'a', 'b', 'c' };	/* no NUL */

	CHECK(strnlen("hello", 50) == 5);
	CHECK(strnlen("hello", 5) == 5);
	CHECK(strnlen("hello", 2) == 2);
	CHECK(strnlen("", 4) == 0);
	CHECK(strnlen("x", 0) == 0);
	CHECK(strnlen(raw, sizeof raw) == 3);
	return check_done("strnlen");
}
