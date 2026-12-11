/*
 * getaddrinfo: numbers, services, localhost from the hosts file, the flags,
 * a lookup under an alarm. MIT, this repository.
 */
#include "check.h"
#include <sys/types.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <netdb.h>
#include <time.h>
#include <unistd.h>

static struct addrinfo hints;

static unsigned long
addr(const struct addrinfo *ai)
{
	struct sockaddr_in sin;

	memcpy(&sin, ai->ai_addr, sizeof sin);
	return ntohl(sin.sin_addr.s_addr) & 0xffffffffUL;
}

static int
port(const struct addrinfo *ai)
{
	struct sockaddr_in sin;

	memcpy(&sin, ai->ai_addr, sizeof sin);
	return ntohs(sin.sin_port);
}

static int
fails(const char *host, const char *serv)
{
	struct addrinfo *ai = &hints;
	int e = getaddrinfo(host, serv, &hints, &ai);

	if (e == 0)
		freeaddrinfo(ai);
	return e;
}

int
main(void)
{
	struct addrinfo *ai;
	time_t from;

	/* no hints: a stream and a datagram entry */
	ai = NULL;
	CHECK(getaddrinfo("192.0.2.15", "8080", NULL, &ai) == 0 && ai != NULL);
	if (ai != NULL) {
		CHECK(addr(ai) == 0xc000020fUL && port(ai) == 8080 && ai->ai_family == AF_INET);
		CHECK(ai->ai_socktype == SOCK_STREAM && ai->ai_protocol == IPPROTO_TCP);
		CHECK(ai->ai_addrlen == sizeof(struct sockaddr_in) && ai->ai_addr->sa_family == AF_INET);
		CHECK(ai->ai_next != NULL && ai->ai_next->ai_socktype == SOCK_DGRAM &&
		    port(ai->ai_next) == 8080);
		freeaddrinfo(ai);
	}
	hints.ai_family = AF_INET;
	hints.ai_socktype = SOCK_STREAM;
	ai = NULL;
	CHECK(getaddrinfo("255.255.255.255", "telnet", &hints, &ai) == 0 && ai != NULL);
	if (ai != NULL) {
		CHECK(addr(ai) == 0xffffffffUL && port(ai) == 23 && ai->ai_next == NULL);
		freeaddrinfo(ai);
	}
	/* no host: ourselves, or any address to listen on */
	ai = NULL;
	CHECK(getaddrinfo(NULL, "80", &hints, &ai) == 0 && ai != NULL);
	if (ai != NULL) {
		CHECK(addr(ai) == 0x7f000001UL);
		freeaddrinfo(ai);
	}
	hints.ai_flags = AI_PASSIVE;
	ai = NULL;
	CHECK(getaddrinfo(NULL, "80", &hints, &ai) == 0 && ai != NULL);
	if (ai != NULL) {
		CHECK(addr(ai) == 0);
		freeaddrinfo(ai);
	}
	/* a name, without a service */
	hints.ai_flags = AI_CANONNAME;
	ai = NULL;
	CHECK(getaddrinfo("localhost", NULL, &hints, &ai) == 0 && ai != NULL);
	if (ai != NULL) {
		CHECK(addr(ai) >> 24 == 127 && port(ai) == 0);
		CHECK(ai->ai_canonname != NULL && ai->ai_canonname[0] != '\0');
		freeaddrinfo(ai);
	}
	/* the same under an alarm, which still runs afterwards */
	hints.ai_flags = 0;
	(void)alarm(60);
	ai = NULL;
	CHECK(getaddrinfo("localhost", "80", &hints, &ai) == 0 && ai != NULL);
	if (ai != NULL) {
		CHECK(addr(ai) >> 24 == 127 && port(ai) == 80);
		freeaddrinfo(ai);
	}
	CHECK(alarm(0) > 30);
	/* a name nobody can have, as some name servers answer for every other:
	 * an error, and within the alarm's time */
	(void)alarm(5);
	from = time(NULL);
	CHECK(fails("no..such..host", "80") != 0);
	CHECK(time(NULL) - from <= 7);
	(void)alarm(0);

	/* what is refused */
	CHECK(fails(NULL, NULL) == EAI_NONAME);
	CHECK(fails("", "80") == EAI_NONAME);
	CHECK(fails("192.0.2.15", "no-such-service") == EAI_SERVICE);
	CHECK(fails("192.0.2.15", "65536") == EAI_SERVICE);
	hints.ai_flags = AI_NUMERICHOST;
	CHECK(fails("localhost", "80") == EAI_NONAME);
	hints.ai_flags = AI_NUMERICSERV;
	CHECK(fails("192.0.2.15", "telnet") == EAI_NONAME);
	hints.ai_flags = 0x40000000;
	CHECK(fails("192.0.2.15", "80") == EAI_BADFLAGS);
	hints.ai_flags = 0;
	hints.ai_socktype = 77;
	CHECK(fails("192.0.2.15", "80") == EAI_SOCKTYPE);
	hints.ai_socktype = 0;
	hints.ai_family = 99;
	CHECK(fails("192.0.2.15", "80") == EAI_FAMILY);
	CHECK(gai_strerror(EAI_AGAIN) != NULL && gai_strerror(12345)[0] != '\0');
	return check_done("getaddrinfo");
}
