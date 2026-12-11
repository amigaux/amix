/* inet_pton: addresses, and what is none. MIT, this repository. */
#include "check.h"
#include <sys/types.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>

static int
is(const char *s, int a, int b, int c, int d)
{
	unsigned char x[4];

	memset(x, 0xee, sizeof x);
	return inet_pton(AF_INET, s, x) == 1 && x[0] == a && x[1] == b && x[2] == c && x[3] == d;
}

static int
none(const char *s)
{
	unsigned char x[4];

	memset(x, 0xee, sizeof x);
	return inet_pton(AF_INET, s, x) == 0 && x[0] == 0xee && x[3] == 0xee;
}

int
main(void)
{
	unsigned char x[16];

	CHECK(is("192.0.2.20", 192, 0, 2, 20));
	CHECK(is("0.0.0.0", 0, 0, 0, 0));
	CHECK(is("255.255.255.255", 255, 255, 255, 255));
	CHECK(none("256.1.1.1"));
	CHECK(none("1.2.3"));
	CHECK(none("1.2.3.4.5"));
	CHECK(none("1.2.3.4 "));
	CHECK(none("1..3.4"));
	CHECK(none("0x1.2.3.4"));
	CHECK(none(""));
	CHECK(none("::1"));
	errno = 0;
	CHECK(inet_pton(99, "1.2.3.4", x) == -1 && errno == EAFNOSUPPORT);
	return check_done("inet_pton");
}
