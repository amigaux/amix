/* vasprintf: a result of any length, 64-bit values. MIT, this repository. */
#include "check.h"
#include <stdarg.h>
#include <stdlib.h>

static int
fmt(char **out, const char *f, ...)
{
	va_list ap;
	int n;

	va_start(ap, f);
	n = vasprintf(out, f, ap);
	va_end(ap);
	return n;
}

int
main(void)
{
	char *p = NULL, *q = NULL;
	int n;

	n = fmt(&p, "%s-%d", "ab", 42);
	CHECK(n == 5 && p != NULL && strcmp(p, "ab-42") == 0);
	free(p);
	n = fmt(&p, "%lld,%d", -1234567890123LL, 7);
	CHECK(n == 16 && p != NULL && strcmp(p, "-1234567890123,7") == 0);
	free(p);
	n = fmt(&p, "%1000d|", 5);
	CHECK(n == 1001 && p != NULL && strlen(p) == 1001 && p[999] == '5' && p[1000] == '|');
	n = fmt(&q, "%s%s", p, p);
	CHECK(n == 2002 && q != NULL && strlen(q) == 2002);
	free(p);
	free(q);
	n = fmt(&p, "%s", "");
	CHECK(n == 0 && p != NULL && *p == '\0');
	free(p);
	return check_done("vasprintf");
}
