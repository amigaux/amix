/* strtoll: signs, both ends of the range, what is no number. MIT, this repository. */
#include "check.h"
#include <stdlib.h>

#define MOST	9223372036854775807LL
#define L(s, base, want, rest, err) do { \
	char *e; \
	const char *t = (s); \
	errno = 0; \
	CHECK(strtoll(t, &e, base) == (want)); \
	CHECK(strcmp(e, rest) == 0); \
	CHECK(errno == (err)); \
} while (0)

int
main(void)
{
	L("0", 10, 0LL, "", 0);
	L(" -42abc", 10, -42LL, "abc", 0);
	L("+7", 10, 7LL, "", 0);
	L("-4294967297", 10, -4294967297LL, "", 0);
	L("9223372036854775807", 10, MOST, "", 0);
	L("9223372036854775808", 10, MOST, "", ERANGE);
	L("-9223372036854775808", 10, -MOST - 1, "", 0);
	L("-9223372036854775809", 10, -MOST - 1, "", ERANGE);
	L("99999999999999999999999z", 10, MOST, "z", ERANGE);
	L("-99999999999999999999999", 10, -MOST - 1, "", ERANGE);
	L("0x7fffffffffffffff", 0, MOST, "", 0);
	L("-0x8000000000000000", 0, -MOST - 1, "", 0);
	L("0xffffffffffffffff", 0, MOST, "", ERANGE);
	L("-010", 0, -8LL, "", 0);
	L("-0x", 0, 0LL, "x", 0);
	L("zz", 36, 1295LL, "", 0);
	L("", 10, 0LL, "", 0);
	L("  x", 10, 0LL, "  x", 0);
	L(" -", 10, 0LL, " -", 0);
	L("--1", 10, 0LL, "--1", 0);
	L("+-1", 10, 0LL, "+-1", 0);
	L("- 1", 10, 0LL, "- 1", 0);
	L("12", 1, 0LL, "12", EINVAL);
	errno = 77;
	CHECK(strtoll("-5", NULL, 10) == -5 && errno == 77);
	return check_done("strtoll");
}
