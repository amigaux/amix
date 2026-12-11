/*
 * inet_ntop.c -- the text of an IPv4 address. Amix has no IPv6.
 *
 * Defines: inet_ntop
 * Origin: this repository
 * License: MIT
 *
 * NULL with ENOSPC when dst is too small (INET_ADDRSTRLEN always fits), with
 * EAFNOSUPPORT for another family than AF_INET.
 */
#include <sys/types.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <errno.h>
#include <stdio.h>
#include <string.h>

const char *
inet_ntop(int af, const void *src, char *dst, socklen_t size)
{
	const unsigned char *b = src;
	char t[16];

	if (af != AF_INET) {
		errno = EAFNOSUPPORT;
		return NULL;
	}
	sprintf(t, "%d.%d.%d.%d", b[0], b[1], b[2], b[3]);
	if (strlen(t) >= (size_t)size) {
		errno = ENOSPC;
		return NULL;
	}
	return strcpy(dst, t);
}
