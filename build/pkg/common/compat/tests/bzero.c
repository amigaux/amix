/* bzero: n bytes zeroed and no more, called through its address so that the
 * compiler cannot put a memset in its place. MIT, this repository. */
#include <strings.h>
#include "check.h"

int
main(void)
{
	void (*volatile zero)(void *, size_t) = bzero;
	char t[8];

	memcpy(t, "abcdefg", 8);
	zero(t + 1, 3);
	CHECK(t[0] == 'a' && t[1] == 0 && t[2] == 0 && t[3] == 0 && t[4] == 'e');
	zero(t, 0);
	CHECK(t[0] == 'a');
	return check_done("bzero");
}
