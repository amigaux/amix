/*
 * arpa/inet.h -- Amix's, with the calls of COMPAT.
 * MIT, this repository.
 */
#ifndef AMIX_COMPAT_ARPA_INET_H
#define AMIX_COMPAT_ARPA_INET_H
#include <sys/types.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include_next <arpa/inet.h>
#ifndef INET_ADDRSTRLEN
#define INET_ADDRSTRLEN	16
#endif
#ifdef __cplusplus
extern "C" {
#endif
#ifdef COMPAT_inet_aton
extern int inet_aton(const char *, struct in_addr *);
#endif /* COMPAT_inet_aton */
#ifdef COMPAT_inet_ntop
extern const char *inet_ntop(int, const void *, char *, socklen_t);
#endif /* COMPAT_inet_ntop */
#ifdef COMPAT_inet_pton
extern int inet_pton(int, const char *, void *);
#endif /* COMPAT_inet_pton */
#ifdef __cplusplus
}
#endif
#endif
