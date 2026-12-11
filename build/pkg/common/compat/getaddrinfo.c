/*
 * getaddrinfo.c -- host and service names to socket addresses, IPv4 only.
 *
 * Defines: freeaddrinfo gai_strerror getaddrinfo
 * Origin: this repository
 * License: MIT
 * Uses: inet_aton
 * Needs: -lsocket -lnsl
 *
 * Over gethostbyname and getservbyname. A numeric address is used as it is:
 * Amix's gethostbyname does not know one. Without a socket type in the hints
 * the list has a stream and a datagram entry for each address, as elsewhere.
 * AI_ADDRCONFIG and AI_V4MAPPED are taken and change nothing.
 *
 * Amix's resolver tries a name server that does not answer for minutes (185 s
 * measured) and does not give way to an alarm. So when the caller has an alarm
 * running, a child process does the lookup and is killed when the alarm's time
 * is up: EAI_AGAIN. The caller's alarm is set again for what is left, at least
 * a second. Without an alarm the lookup takes what it takes.
 */
#include <sys/types.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <errno.h>
#include <netdb.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define MOST	16		/* addresses of one name */

struct answer {			/* what the child writes to the pipe */
	int why;		/* h_errno, when there is no address */
	int n;
	struct in_addr a[MOST];
	char name[256];
};

static const struct kind {
	int type, proto;
	const char *name;
} kinds[] = {
	{ SOCK_STREAM, IPPROTO_TCP, "tcp" },
	{ SOCK_DGRAM, IPPROTO_UDP, "udp" },
	{ SOCK_RAW, 0, NULL }		/* only when asked for, and by number */
};

static void
look(const char *host, struct answer *ans)
{
	struct hostent *he = gethostbyname((char *)host);

	memset(ans, 0, sizeof *ans);
	if (he == NULL || he->h_addrtype != AF_INET) {
		ans->why = he == NULL ? h_errno : NO_ADDRESS;
		return;
	}
	for (; ans->n < MOST && he->h_addr_list[ans->n] != NULL; ans->n++)
		memcpy(&ans->a[ans->n], he->h_addr_list[ans->n], sizeof ans->a[0]);
	strncpy(ans->name, he->h_name != NULL ? he->h_name : host, sizeof ans->name - 1);
}

/* look, for no longer than the caller's alarm: -1 when that ran out */
static int
look_bounded(const char *host, struct answer *ans)
{
	unsigned rest = alarm(0);
	time_t from = time(NULL), left = 0;
	struct timeval tv;
	fd_set in;
	int p[2], r, got = 0, forked = 0;
	pid_t pid;

	if (rest == 0) {
		look(host, ans);
		return 0;
	}
	if (pipe(p) == 0) {
		alarm(rest + 2);	/* ours ends first, the caller's is behind it */
		if ((pid = fork()) == 0) {
			alarm(0);
			close(p[0]);
			look(host, ans);
			_exit(write(p[1], ans, sizeof *ans) != (int)sizeof *ans);
		}
		close(p[1]);
		if (pid > 0) {
			forked = 1;
			while ((left = (time_t)rest - (time(NULL) - from)) > 0) {
				FD_ZERO(&in);
				FD_SET(p[0], &in);
				tv.tv_sec = left;
				tv.tv_usec = 0;
				r = select(p[0] + 1, &in, NULL, NULL, &tv);
				if (r < 0 && errno == EINTR)
					continue;
				if (r == 1)
					got = read(p[0], ans, sizeof *ans) == (int)sizeof *ans;
				break;
			}
			if (!got)
				kill(pid, SIGKILL);
			while (waitpid(pid, NULL, 0) < 0 && errno == EINTR)
				;
		}
		close(p[0]);
	}
	if (!forked) {			/* no pipe or no process to be had */
		look(host, ans);
		got = 1;
	}
	left = (time_t)rest - (time(NULL) - from);
	alarm(left > 0 ? (unsigned)left : 1);
	return got ? 0 : -1;
}

/* the port of SERV for KIND in network order, or -1 */
static long
port_of(const char *serv, const struct kind *k, int number_only)
{
	struct servent *se;
	char *end;
	long n;

	if (serv == NULL)
		return 0;
	if (*serv >= '0' && *serv <= '9') {
		n = strtol(serv, &end, 10);
		if (*end == '\0')
			return n <= 65535 ? (long)htons((unsigned short)n) : -1;
	}
	if (number_only || k->name == NULL)
		return -1;
	se = getservbyname((char *)serv, (char *)k->name);
	return se != NULL ? (long)(unsigned short)se->s_port : -1;
}

int
getaddrinfo(const char *host, const char *serv, const struct addrinfo *hints,
    struct addrinfo **res)
{
	static const struct addrinfo none;
	struct addrinfo *head = NULL, **tail = &head, *ai;
	struct sockaddr_in *sin;
	struct answer ans;
	long port[3];
	int i, k, any = 0, kindred = 0;

	*res = NULL;
	if (hints == NULL)
		hints = &none;
	if (host == NULL && serv == NULL)
		return EAI_NONAME;
	if (hints->ai_flags & ~(AI_PASSIVE | AI_CANONNAME | AI_NUMERICHOST |
	    AI_NUMERICSERV | AI_ADDRCONFIG | AI_V4MAPPED))
		return EAI_BADFLAGS;
	if ((hints->ai_flags & AI_CANONNAME) && host == NULL)
		return EAI_BADFLAGS;
	if (hints->ai_family != PF_UNSPEC && hints->ai_family != PF_INET)
		return EAI_FAMILY;

	for (k = 0; k < 3; k++) {
		port[k] = -1;
		if (hints->ai_socktype != 0 ? hints->ai_socktype != kinds[k].type :
		    kinds[k].type == SOCK_RAW)
			continue;
		if (hints->ai_protocol != 0 && kinds[k].proto != 0 &&
		    hints->ai_protocol != kinds[k].proto)
			continue;
		kindred = 1;
		port[k] = port_of(serv, &kinds[k], hints->ai_flags & AI_NUMERICSERV);
		if (port[k] >= 0)
			any = 1;
	}
	if (!kindred)
		return EAI_SOCKTYPE;
	if (!any)
		return hints->ai_flags & AI_NUMERICSERV ? EAI_NONAME : EAI_SERVICE;

	memset(&ans, 0, sizeof ans);
	if (host == NULL) {
		ans.n = 1;
		ans.a[0].s_addr = htonl(hints->ai_flags & AI_PASSIVE ? INADDR_ANY : INADDR_LOOPBACK);
	} else if (inet_aton(host, &ans.a[0])) {
		ans.n = 1;
		strncpy(ans.name, host, sizeof ans.name - 1);
	} else if (*host == '\0' || (hints->ai_flags & AI_NUMERICHOST)) {
		return EAI_NONAME;
	} else {
		if (look_bounded(host, &ans) != 0)
			return EAI_AGAIN;
		if (ans.n == 0)
			return ans.why == TRY_AGAIN ? EAI_AGAIN :
			    ans.why == NO_RECOVERY ? EAI_FAIL : EAI_NONAME;
	}

	for (i = 0; i < ans.n; i++)
		for (k = 0; k < 3; k++) {
			if (port[k] < 0)
				continue;
			if ((ai = calloc(1, sizeof *ai + sizeof *sin)) == NULL)
				goto nomem;
			*tail = ai;
			tail = &ai->ai_next;
			sin = (struct sockaddr_in *)(ai + 1);
			sin->sin_family = AF_INET;
			sin->sin_port = (unsigned short)port[k];
			sin->sin_addr = ans.a[i];
			ai->ai_family = PF_INET;
			ai->ai_socktype = kinds[k].type;
			ai->ai_protocol = kinds[k].proto != 0 ? kinds[k].proto : hints->ai_protocol;
			ai->ai_addrlen = sizeof *sin;
			ai->ai_addr = (struct sockaddr *)sin;
		}
	if (hints->ai_flags & AI_CANONNAME) {
		if ((head->ai_canonname = malloc(strlen(ans.name) + 1)) == NULL)
			goto nomem;
		strcpy(head->ai_canonname, ans.name);
	}
	*res = head;
	return 0;
nomem:
	freeaddrinfo(head);
	return EAI_MEMORY;
}

void
freeaddrinfo(struct addrinfo *ai)
{
	struct addrinfo *next;

	for (; ai != NULL; ai = next) {
		next = ai->ai_next;
		free(ai->ai_canonname);
		free(ai);
	}
}

const char *
gai_strerror(int e)
{
	switch (e) {
	case EAI_AGAIN:		return "the name server does not answer, try again later";
	case EAI_BADFLAGS:	return "bad flags";
	case EAI_FAIL:		return "the name server failed";
	case EAI_FAMILY:	return "only IPv4 on this system";
	case EAI_MEMORY:	return "out of memory";
	case EAI_NONAME:	return "host or service not known";
	case EAI_SERVICE:	return "unknown service";
	case EAI_SOCKTYPE:	return "unknown socket type";
	default:		return "name lookup failed";
	}
}
