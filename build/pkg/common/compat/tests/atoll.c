/* atoll: decimal, with a sign, up to the first other character. MIT, this repository. */
#include "check.h"
#include <stdlib.h>

int
main(void)
{
	CHECK(atoll("0") == 0);
	CHECK(atoll("  -123456789012x") == -123456789012LL);
	CHECK(atoll("9223372036854775807") == 9223372036854775807LL);
	CHECK(atoll("010") == 10);
	CHECK(atoll("0x10") == 0);
	CHECK(atoll("x") == 0);
	return check_done("atoll");
}
