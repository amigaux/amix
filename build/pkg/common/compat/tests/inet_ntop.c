/* inet_ntop: the text, a buffer that is too small. MIT, this repository. */
#include "check.h"
#include <sys/types.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>

int
main(void)
{
	static const unsigned char a[4] = { 192, 0, 2, 20 }, b[4] = { 255, 255, 255, 255 }, z[4];
	char t[INET_ADDRSTRLEN];

	CHECK(inet_ntop(AF_INET, a, t, sizeof t) == t && strcmp(t, "192.0.2.20") == 0);
	CHECK(inet_ntop(AF_INET, b, t, sizeof t) == t && strcmp(t, "255.255.255.255") == 0);
	CHECK(inet_ntop(AF_INET, z, t, 8) == t && strcmp(t, "0.0.0.0") == 0);
	errno = 0;
	CHECK(inet_ntop(AF_INET, z, t, 7) == NULL && errno == ENOSPC);
	errno = 0;
	CHECK(inet_ntop(99, z, t, sizeof t) == NULL && errno == EAFNOSUPPORT);
	return check_done("inet_ntop");
}
