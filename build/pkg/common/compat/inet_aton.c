/*
 * inet_aton.c -- an IPv4 address from text, with an answer for "none".
 *
 * Defines: inet_aton
 * Origin: this repository
 * License: MIT
 *
 * 1 and the address, or 0 for text that is none. The forms are inet_addr's:
 * one to four parts, the last filling the bytes that are left (127.1), each
 * decimal, octal (0177) or hexadecimal (0x7f). White space may follow. It
 * reads the text itself: Amix's inet_addr cannot tell 255.255.255.255 from
 * an error, and cuts a part that is too large down to its low byte
 * (192.0.2.999 becomes 192.0.2.231).
 */
#include <sys/types.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <stddef.h>

int
inet_aton(const char *s, struct in_addr *addr)
{
	unsigned long part, whole = 0, most;
	int base, d, digits, n = 0;

	for (;;) {
		base = 10;
		if (*s == '0') {
			base = 8;
			if (s[1] == 'x' || s[1] == 'X') {
				base = 16;
				s += 2;
			}
		}
		part = 0;
		for (digits = 0; ; s++, digits++) {
			if (*s >= '0' && *s <= '9')
				d = *s - '0';
			else if (*s >= 'a' && *s <= 'f')
				d = *s - 'a' + 10;
			else if (*s >= 'A' && *s <= 'F')
				d = *s - 'A' + 10;
			else
				break;
			if (d >= base || part > (0xffffffffUL - d) / base)
				return 0;
			part = part * base + d;
		}
		if (digits == 0)
			return 0;
		n++;
		if (*s != '.')
			break;
		if (n == 4 || part > 255)
			return 0;
		whole = whole << 8 | part;
		s++;
	}
	if (*s != '\0' && *s != ' ' && !(*s >= '\t' && *s <= '\r'))
		return 0;
	/* the last part: 32, 24, 16 or 8 bits */
	most = 0xffffffffUL >> (8 * (n - 1));
	if (part > most)
		return 0;
	if (n > 1)
		part |= whole << (32 - 8 * (n - 1));
	if (addr != NULL)
		addr->s_addr = htonl(part & 0xffffffffUL);
	return 1;
}
