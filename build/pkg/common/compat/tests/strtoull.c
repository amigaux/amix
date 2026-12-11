/* strtoull: every base, both ends of the range, what is no number. MIT, this repository. */
#include "check.h"
#include <stdlib.h>

#define U(s, base, want, rest, err) do { \
	char *e; \
	const char *t = (s); \
	errno = 0; \
	CHECK(strtoull(t, &e, base) == (want)); \
	CHECK(strcmp(e, rest) == 0); \
	CHECK(errno == (err)); \
} while (0)

int
main(void)
{
	U("0", 10, 0ULL, "", 0);
	U("  \t42abc", 10, 42ULL, "abc", 0);
	U("+7", 10, 7ULL, "", 0);
	U("4294967296", 10, 4294967296ULL, "", 0);
	U("18446744073709551615", 10, 18446744073709551615ULL, "", 0);
	U("18446744073709551616", 10, 18446744073709551615ULL, "", ERANGE);
	U("18446744073709551620x", 10, 18446744073709551615ULL, "x", ERANGE);
	U("99999999999999999999999", 10, 18446744073709551615ULL, "", ERANGE);
	U("-1", 10, 18446744073709551615ULL, "", 0);
	U("0xFFFFFFFFFFFFFFFF", 0, 18446744073709551615ULL, "", 0);
	U("0x10000000000000000", 0, 18446744073709551615ULL, "", ERANGE);
	U("0xdeadBEEF01", 16, 0xdeadbeef01ULL, "", 0);
	U("deadBEEF01", 16, 0xdeadbeef01ULL, "", 0);
	U("0x", 0, 0ULL, "x", 0);
	U("0xg", 16, 0ULL, "xg", 0);
	U("01777777777777777777777", 0, 18446744073709551615ULL, "", 0);
	U("02000000000000000000000", 0, 18446744073709551615ULL, "", ERANGE);
	U("089", 0, 0ULL, "89", 0);
	U("1012", 2, 5ULL, "2", 0);
	U("zz", 36, 1295ULL, "", 0);
	U("3w5e11264sgsf", 36, 18446744073709551615ULL, "", 0);
	U("", 10, 0ULL, "", 0);
	U("  x", 10, 0ULL, "  x", 0);
	U("-", 10, 0ULL, "-", 0);
	U("+-1", 10, 0ULL, "+-1", 0);
	U("12", 1, 0ULL, "12", EINVAL);
	U("12", 37, 0ULL, "12", EINVAL);
	errno = 0;
	CHECK(strtoull("123456789012345", NULL, 10) == 123456789012345ULL && errno == 0);
	errno = 77;
	CHECK(strtoull("5", NULL, 10) == 5 && errno == 77);
	return check_done("strtoull");
}
