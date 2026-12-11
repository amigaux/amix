/* strndup: the copy, and no byte read past n. MIT, this repository. */
#include "check.h"
#include <stdlib.h>

int
main(void)
{
	static const char raw[3] = { 'a', 'b', 'c' };	/* no NUL */
	volatile size_t more = 50;	/* or the compiler warns of the length */
	char *p;

	p = strndup("hello", 3);
	CHECK(p != NULL && strcmp(p, "hel") == 0);
	free(p);
	p = strndup("hello", more);
	CHECK(p != NULL && strcmp(p, "hello") == 0);
	free(p);
	p = strndup("hello", 0);
	CHECK(p != NULL && *p == '\0');
	free(p);
	p = strndup(raw, sizeof raw);
	CHECK(p != NULL && strcmp(p, "abc") == 0);
	free(p);
	return check_done("strndup");
}
