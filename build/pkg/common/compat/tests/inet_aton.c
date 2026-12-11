/* inet_aton: the forms, the limits of each part, what is none. MIT, this repository. */
#include "check.h"
#include <sys/types.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>

int
main(void)
{
	struct in_addr a;

	a.s_addr = 0;
	CHECK(inet_aton("192.0.2.15", &a) == 1 && ntohl(a.s_addr) == 0xc000020fUL);
	CHECK(inet_aton("255.255.255.255", &a) == 1 && ntohl(a.s_addr) == 0xffffffffUL);
	CHECK(inet_aton("0.0.0.0", &a) == 1 && a.s_addr == 0);
	CHECK(inet_aton("192.0.2.15", NULL) == 1);
	CHECK(inet_aton("127.1", &a) == 1 && ntohl(a.s_addr) == 0x7f000001UL);
	CHECK(inet_aton("10.1.65535", &a) == 1 && ntohl(a.s_addr) == 0x0a01ffffUL);
	CHECK(inet_aton("0x7f000001", &a) == 1 && ntohl(a.s_addr) == 0x7f000001UL);
	CHECK(inet_aton("4294967295", &a) == 1 && ntohl(a.s_addr) == 0xffffffffUL);
	CHECK(inet_aton("0177.0.0.010", &a) == 1 && ntohl(a.s_addr) == 0x7f000008UL);
	CHECK(inet_aton("192.0.2.15 ", &a) == 1 && ntohl(a.s_addr) == 0xc000020fUL);
	a.s_addr = 7;
	CHECK(inet_aton("192.0.2.999", &a) == 0);
	CHECK(inet_aton("256.0.0.1", &a) == 0);
	CHECK(inet_aton("10.1.65536", &a) == 0);
	CHECK(inet_aton("10.16777216", &a) == 0);
	CHECK(inet_aton("4294967296", &a) == 0);
	CHECK(inet_aton("1.2.3.4.5", &a) == 0);
	CHECK(inet_aton("1.2.3.", &a) == 0);
	CHECK(inet_aton("1..2", &a) == 0);
	CHECK(inet_aton("08", &a) == 0);
	CHECK(inet_aton("0x", &a) == 0);
	CHECK(a.s_addr == 7);
	CHECK(inet_aton("host", &a) == 0);
	CHECK(inet_aton("", &a) == 0);
	CHECK(inet_aton("192.0.2.15x", &a) == 0);
	return check_done("inet_aton");
}
