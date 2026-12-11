/* isblank: a space and a tab, of every character and EOF. MIT, this repository. */
#include "check.h"
#include <ctype.h>

int
main(void)
{
	int c, n = 0;

	for (c = -1; c < 256; c++)
		if (isblank(c)) {
			n++;
			CHECK(c == ' ' || c == '\t');
		}
	CHECK(n == 2);
	return check_done("isblank");
}
