/*
 * nbconnect.c -- does a non-blocking connect() wait for the connection, ON
 * THE BOX:
 *
 *     nbconnect whole [N [HOST PORT]]
 *         a TCP socket set O_NONBLOCK, connect(), poll() for POLLOUT, then
 *         blocking again: write N bytes (default 716800, the pattern i % 251),
 *         shutdown(fd, 1) and read the reader's answer.  The reader is a
 *         child on 127.0.0.1, or a peer at HOST PORT that checks the pattern
 *         and answers "got <n> bad <offset>" (offset -1: none bad).
 *     nbconnect refused
 *         the same connect() to a port on 127.0.0.1 that nothing listens on
 *     nbconnect timeout HOST PORT SECS
 *         a non-blocking connect() to an address that does not answer, poll()
 *         for SECS seconds, then close(): the program giving up on its own
 *
 * whole passes when connect() returned EINPROGRESS, poll() said POLLOUT, and
 * the reader got all N bytes in order.  The fixed library always answers
 * EINPROGRESS; the stock one answers EAGAIN, or 0 when the connection was made
 * before it looked (on 127.0.0.1).  refused passes when the
 * failure is reported: poll() says POLLERR or POLLHUP, SO_ERROR is set or
 * cannot be read, or a write fails.  timeout passes when poll() waited its
 * SECS and close() returned within a second.  The stock library returns EAGAIN, says
 * POLLOUT at once and lets the kernel drop the first data written; to a
 * refused port its write succeeds.
 *
 * Every result line starts "RES "; exit 0 when the check passed, 1 when not,
 * 2 on an error.
 *
 * Built with the userland compiler and its amix-decls.h, which declares the
 * socket calls the sysroot lacks; linked with -lsocket -lnsl.
 *
 * MIT licence, see LICENSE in userland/packages.
 */
#include <sys/types.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <poll.h>
#include <fcntl.h>
#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <time.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define BLK 8192

static void die(const char *what)
{
	printf("RES FAIL %s: errno %d\n", what, errno);
	exit(2);
}

/* a listener on 127.0.0.1, any port, its address into a */
static int listener(struct sockaddr_in *a)
{
	int l = socket(AF_INET, SOCK_STREAM, 0), n = sizeof *a;

	if (l < 0) die("socket");
	memset(a, 0, sizeof *a);
	a->sin_family = AF_INET;
	a->sin_addr.s_addr = htonl(0x7f000001);
	if (bind(l, (struct sockaddr *) a, sizeof *a) < 0) die("bind");
	if (getsockname(l, (struct sockaddr *) a, &n) < 0) die("getsockname");
	if (listen(l, 1) < 0) die("listen");
	return l;
}

/* the reader: accept one, check the pattern to EOF, answer, close */
static void reader(int l)
{
	char b[BLK], ans[64];
	long got = 0, bad = -1;
	int c = accept(l, NULL, NULL), n, i;

	if (c < 0) _exit(2);
	while ((n = read(c, b, sizeof b)) > 0) {
		for (i = 0; i < n && bad < 0; i++)
			if ((unsigned char) b[i] != (got + i) % 251)
				bad = got + i;
		got += n;
	}
	sprintf(ans, "got %ld bad %ld\n", got, bad);
	write(c, ans, strlen(ans));
	close(c);
	_exit(0);
}

/* connect fd to a non-blocking; print and return what it said */
static int nbconnect(int fd, struct sockaddr_in *a, int *revents, int *soerr, int *gsoerr)
{
	int fl = fcntl(fd, F_GETFL, 0), r, e, pr, sl = sizeof *soerr;
	struct pollfd p;

	fcntl(fd, F_SETFL, fl | O_NONBLOCK);
	r = connect(fd, (struct sockaddr *) a, sizeof *a);
	e = r < 0 ? errno : 0;
	p.fd = fd;
	p.events = POLLOUT;
	p.revents = 0;
	pr = poll(&p, 1, 90000);
	*revents = p.revents;
	*soerr = 0;
	*gsoerr = 0;
	if (getsockopt(fd, SOL_SOCKET, SO_ERROR, (char *) soerr, &sl) < 0)
		*gsoerr = errno;
	printf("RES connect rc %d errno %d, poll %d revents 0x%x, SO_ERROR %d (getsockopt errno %d)\n",
	    r, e, pr, p.revents, *soerr, *gsoerr);
	fcntl(fd, F_SETFL, fl);
	return r < 0 ? e : 0;
}

static int whole(long n, const char *host, int port)
{
	struct sockaddr_in a;
	char b[BLK], ans[64];
	long off;
	int l = -1, fd, e, rv, se, ge, k, i, st, ok = 1;
	pid_t kid = 0;

	if (host) {
		memset(&a, 0, sizeof a);
		a.sin_family = AF_INET;
		a.sin_addr.s_addr = inet_addr(host);
		a.sin_port = htons(port);
	} else {
		l = listener(&a);
		if ((kid = fork()) == 0) reader(l);
		close(l);
	}
	if ((fd = socket(AF_INET, SOCK_STREAM, 0)) < 0) die("socket");
	e = nbconnect(fd, &a, &rv, &se, &ge);
	if (e != EINPROGRESS) {
		printf("RES FAIL connect: %s %d, not EINPROGRESS (%d)%s\n", e ? "errno" : "rc", e, EINPROGRESS,
		    e == EAGAIN || e == 0 ? ": the stock connect path" : "");
		ok = 0;
	}
	if (!(rv & POLLOUT) || (rv & (POLLERR | POLLHUP))) {
		printf("RES FAIL poll: revents 0x%x\n", rv);
		ok = 0;
	}
	for (off = 0; off < n; off += k) {
		k = n - off < BLK ? n - off : BLK;
		for (i = 0; i < k; i++)
			b[i] = (off + i) % 251;
		if (write(fd, b, k) != k) die("write");
	}
	if (shutdown(fd, 1) < 0) die("shutdown");
	k = 0;
	while (k < (int) sizeof ans - 1 && (i = read(fd, ans + k, sizeof ans - 1 - k)) > 0)
		k += i;
	ans[k] = 0;
	close(fd);
	if (kid > 0) waitpid(kid, &st, 0);
	{
		long got = -1, bad = -2;

		sscanf(ans, "got %ld bad %ld", &got, &bad);
		printf("RES reader: %ld of %ld bytes, first bad byte %ld\n", got, n, bad);
		if (got != n || bad != -1) ok = 0;
	}
	printf("RES %s whole: non-blocking connect, %ld bytes\n", ok ? "ok  " : "FAIL", n);
	return ok ? 0 : 1;
}

static int refused(void)
{
	struct sockaddr_in a;
	int fd, e, rv, se, ge, w, we, ok;

	close(listener(&a));	/* a port nothing listens on now */
	signal(SIGPIPE, SIG_IGN);
	if ((fd = socket(AF_INET, SOCK_STREAM, 0)) < 0) die("socket");
	e = nbconnect(fd, &a, &rv, &se, &ge);
	w = write(fd, "x", 1);
	we = w < 0 ? errno : 0;
	printf("RES write after it: rc %d errno %d\n", w, we);
	close(fd);
	ok = (rv & (POLLERR | POLLHUP)) || se != 0 || ge != 0 || w < 0;
	printf("RES %s refused: the error is %s (connect errno %d)\n", ok ? "ok  " : "FAIL",
	    ok ? "reported" : "not reported, the write succeeded", e);
	return ok ? 0 : 1;
}

static int timeout(const char *host, int port, int secs)
{
	struct sockaddr_in a;
	struct pollfd p;
	int fd, r, e, pr, ok;
	time_t t0, t1, t2;

	memset(&a, 0, sizeof a);
	a.sin_family = AF_INET;
	a.sin_addr.s_addr = inet_addr(host);
	a.sin_port = htons(port);
	if ((fd = socket(AF_INET, SOCK_STREAM, 0)) < 0) die("socket");
	fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) | O_NONBLOCK);
	t0 = time(NULL);
	r = connect(fd, (struct sockaddr *) &a, sizeof a);
	e = r < 0 ? errno : 0;
	p.fd = fd;
	p.events = POLLOUT;
	p.revents = 0;
	pr = poll(&p, 1, secs * 1000);
	t1 = time(NULL);
	close(fd);
	t2 = time(NULL);
	printf("RES connect rc %d errno %d, poll %d revents 0x%x after %ld s, close %ld s\n",
	    r, e, pr, p.revents, (long) (t1 - t0), (long) (t2 - t1));
	ok = e == EINPROGRESS && pr == 0 && t2 - t1 <= 1;
	printf("RES %s timeout: the program's own %d s timeout %s\n", ok ? "ok  " : "FAIL", secs,
	    ok ? "is kept and close() returns at once" : "is not kept");
	return ok ? 0 : 1;
}

int main(int argc, char **argv)
{
	if (argc > 1 && strcmp(argv[1], "whole") == 0)
		return whole(argc > 2 ? atol(argv[2]) : 716800L, argc > 4 ? argv[3] : NULL, argc > 4 ? atoi(argv[4]) : 0);
	if (argc > 1 && strcmp(argv[1], "refused") == 0)
		return refused();
	if (argc > 4 && strcmp(argv[1], "timeout") == 0)
		return timeout(argv[2], atoi(argv[3]), atoi(argv[4]));
	fprintf(stderr, "usage: nbconnect whole [N [HOST PORT]] | nbconnect refused | nbconnect timeout HOST PORT SECS\n");
	return 2;
}
