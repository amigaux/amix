/*
 * inet_pton.c -- an IPv4 address from its text. Amix has no IPv6.
 *
 * Defines: inet_pton
 * Origin: this repository
 * License: MIT
 *
 * Four decimal numbers of at most 255 and nothing else: 1, or 0 for text that
 * is no address. Another family than AF_INET is -1 and EAFNOSUPPORT.
 */
#include <sys/types.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <errno.h>
#include <string.h>

int
inet_pton(int af, const char *src, void *dst)
{
	unsigned char b[4];
	int i, n, digits;

	if (af != AF_INET) {
		errno = EAFNOSUPPORT;
		return -1;
	}
	for (i = 0; i < 4; i++) {
		for (n = digits = 0; *src >= '0' && *src <= '9'; src++) {
			n = n * 10 + (*src - '0');
			if (n > 255 || ++digits > 3)
				return 0;
		}
		if (digits == 0 || *src != (i < 3 ? '.' : '\0'))
			return 0;
		b[i] = (unsigned char)n;
		src++;
	}
	memcpy(dst, b, 4);
	return 1;
}
