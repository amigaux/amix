/*
 * sys/socket.h -- Amix's, with socklen_t: an int, as Amix's socket calls take
 * their lengths.
 * MIT, this repository.
 */
#ifndef AMIX_COMPAT_SYS_SOCKET_H
#define AMIX_COMPAT_SYS_SOCKET_H
#include_next <sys/socket.h>
#ifndef AMIX_HAVE_SOCKLEN_T
#define AMIX_HAVE_SOCKLEN_T
typedef int socklen_t;
#endif
#endif
