/* asprintf: vasprintf with its arguments in the call. MIT, this repository. */
#include "check.h"
#include <stdlib.h>

int
main(void)
{
	char *p = NULL;
	int n;

	n = asprintf(&p, "%s %lld %c", "x", 4294967296LL, 'y');
	CHECK(n == 14 && p != NULL && strcmp(p, "x 4294967296 y") == 0);
	free(p);
	n = asprintf(&p, "%300s", "r");
	CHECK(n == 300 && p != NULL && strlen(p) == 300);
	free(p);
	return check_done("asprintf");
}
