/*
 * netdb.h -- Amix's, with the calls of COMPAT.
 * MIT, this repository.
 */
#ifndef AMIX_COMPAT_NETDB_H
#define AMIX_COMPAT_NETDB_H
#include_next <netdb.h>
#ifdef COMPAT_getaddrinfo
#include <sys/types.h>
#include <sys/socket.h>
struct addrinfo {
	int ai_flags;
	int ai_family;
	int ai_socktype;
	int ai_protocol;
	socklen_t ai_addrlen;
	char *ai_canonname;
	struct sockaddr *ai_addr;
	struct addrinfo *ai_next;
};
#define AI_PASSIVE	0x001
#define AI_CANONNAME	0x002
#define AI_NUMERICHOST	0x004
#define AI_NUMERICSERV	0x008
#define AI_ADDRCONFIG	0x400	/* taken, changes nothing */
#define AI_V4MAPPED	0x800	/* the same */
#define EAI_AGAIN	2
#define EAI_BADFLAGS	3
#define EAI_FAIL	4
#define EAI_FAMILY	5
#define EAI_MEMORY	6
#define EAI_NONAME	8
#define EAI_SERVICE	9
#define EAI_SOCKTYPE	10
#define EAI_SYSTEM	11
#ifdef __cplusplus
extern "C" {
#endif
extern int getaddrinfo(const char *, const char *, const struct addrinfo *, struct addrinfo **);
extern void freeaddrinfo(struct addrinfo *);
extern const char *gai_strerror(int);
#ifdef __cplusplus
}
#endif
#endif /* COMPAT_getaddrinfo */
#endif
