/*
 * ptyrun.c -- run a full-screen program on a pseudo-terminal and type a
 * script at it, for nano's smoke test (tests/smoke.sh).  build.sh's
 * post_build compiles it in the source tree; tests/fixtures copies it in
 * beside the test.  It is not part of the package.
 *
 *     ptyrun <log> <script> <program> [<arg>...]
 *
 * The program runs as the leader of a new session on an SVR4 STREAMS pty
 * (/dev/ptmx), 24 rows by 80 columns, with the environment it is given
 * (TERM included).  The child pushes ptem, ldterm and ttcompat after its
 * setsid(), as the stock telnetd does, so the pty is its controlling
 * terminal and the master reads end of file when it exits.  Everything the
 * program writes goes to <log>.  The script's lines, in order:
 *
 *     wait <text>     until the output after the last match holds <text>
 *     send <keys>     type <keys>: ^X is a control key, \r RETURN, \e ESC,
 *                     \\ a backslash, \^ a caret
 *     sleep <n>       n seconds
 *
 * Empty lines and lines that start with # are skipped.  A wait gives up
 * after 30 seconds.  After the script, the program has 30 seconds to end.
 * Exit status: the program's own, or 2 when a wait timed out, 3 when the
 * program did not end (it is killed), 1 when the set-up failed.
 */
#include <sys/types.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <sys/termios.h>
#include <sys/stropts.h>
#include <poll.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

/* in libc.so.1, declared by no sysroot header */
extern int grantpt(int);
extern int unlockpt(int);
extern char *ptsname(int);

#define LIMIT 30		/* seconds for a wait, and for the end */
#define SEEN 65536		/* output kept for matching */

static int master = -1;
static int logfd = -1;
static int ended;		/* the master read end of file */
static char seen[SEEN + 1];
static size_t nseen;

/* the screen model: what a VT100 would show */
#define ROWS 24
#define COLS 80
static char scr[ROWS][COLS];
static int row, col, srow, scol;
static int top, bot = ROWS - 1;	/* the scrolling region */
static int st;			/* 0 text, 1 after ESC, 2 in CSI, 3 a charset byte */
static int par[16], npar;

static void
clearrow(int r, int from, int to)
{
	for (; from <= to && from < COLS; from++)
		scr[r][from] = ' ';
}

static void
scroll_up(void)
{
	int r;

	for (r = top; r < bot; r++)
		memcpy(scr[r], scr[r + 1], COLS);
	clearrow(bot, 0, COLS - 1);
}

static void
scroll_down(void)
{
	int r;

	for (r = bot; r > top; r--)
		memcpy(scr[r], scr[r - 1], COLS);
	clearrow(top, 0, COLS - 1);
}

static void
linefeed(void)
{
	if (row == bot)
		scroll_up();
	else if (row < ROWS - 1)
		row++;
}

static int
arg(int i, int dflt)
{
	return (i < npar && par[i] > 0) ? par[i] : dflt;
}

static void
csi(int c)
{
	int r, n = arg(0, 1);

	switch (c) {
	case 'H': case 'f': row = arg(0, 1) - 1; col = arg(1, 1) - 1; break;
	case 'A': row -= n; break;
	case 'B': row += n; break;
	case 'C': col += n; break;
	case 'D': col -= n; break;
	case 'K':
		if (npar == 0 || par[0] == 0) clearrow(row, col, COLS - 1);
		else if (par[0] == 1) clearrow(row, 0, col);
		else clearrow(row, 0, COLS - 1);
		break;
	case 'J':
		if (npar == 0 || par[0] == 0) {
			clearrow(row, col, COLS - 1);
			for (r = row + 1; r < ROWS; r++) clearrow(r, 0, COLS - 1);
		} else if (par[0] == 1) {
			for (r = 0; r < row; r++) clearrow(r, 0, COLS - 1);
			clearrow(row, 0, col);
		} else
			for (r = 0; r < ROWS; r++) clearrow(r, 0, COLS - 1);
		break;
	case 'r': top = arg(0, 1) - 1; bot = arg(1, ROWS) - 1; row = col = 0; break;
	default: break;		/* m, h, l and the rest change no cell */
	}
	if (top < 0 || top >= ROWS) top = 0;
	if (bot <= top || bot >= ROWS) bot = ROWS - 1;
	if (row < 0) row = 0;
	if (row >= ROWS) row = ROWS - 1;
	if (col < 0) col = 0;
	if (col >= COLS) col = COLS - 1;
}

static void
term(int c)
{
	c &= 0377;
	if (st == 3) {
		st = 0;
		return;
	}
	if (st == 2) {
		if (c >= '0' && c <= '9') {
			if (npar == 0) npar = 1;
			par[npar - 1] = par[npar - 1] * 10 + (c - '0');
		} else if (c == ';') {
			if (npar == 0) npar = 1;
			if (npar < 16) par[npar++] = 0;
		} else if (c == '?' || c == '>') {
			;
		} else if (c >= 0100 && c <= 0176) {
			csi(c);
			st = 0;
		}
		return;
	}
	if (st == 1) {
		st = 0;
		switch (c) {
		case '[': st = 2; npar = 0; memset(par, 0, sizeof par); break;
		case '(': case ')': st = 3; break;
		case 'D': linefeed(); break;
		case 'E': col = 0; linefeed(); break;
		case 'M': if (row == top) scroll_down(); else if (row > 0) row--; break;
		case '7': srow = row; scol = col; break;
		case '8': row = srow; col = scol; break;
		default: break;
		}
		return;
	}
	switch (c) {
	case 033: st = 1; break;
	case '\r': col = 0; break;
	case '\n': case 013: case 014: linefeed(); break;
	case '\b': if (col > 0) col--; break;
	case '\t': col = (col / 8 + 1) * 8; if (col >= COLS) col = COLS - 1; break;
	default:
		if (c < 040 || c == 0177)
			break;
		if (col >= COLS) {
			col = 0;
			linefeed();
		}
		scr[row][col++] = (char)c;
		break;
	}
}

static void
dump(const char *file)
{
	FILE *f = fopen(file, "w");
	int r, k;

	if (f == NULL) {
		perror(file);
		return;
	}
	for (r = 0; r < ROWS; r++) {
		for (k = COLS; k > 0 && scr[r][k - 1] == ' '; k--)
			;
		fprintf(f, "%.*s\n", k, scr[r]);
	}
	fclose(f);
}

/* Read what the program wrote within ms milliseconds; 0 when nothing came. */
static int
pump(int ms)
{
	struct pollfd p;
	char buf[4096];
	int n, i;

	if (ended)
		return 0;
	p.fd = master;
	p.events = POLLIN;
	p.revents = 0;
	if (poll(&p, 1, ms) <= 0)
		return 0;
	n = read(master, buf, sizeof buf);
	if (n <= 0) {
		ended = 1;
		return 0;
	}
	(void)write(logfd, buf, (size_t)n);
	for (i = 0; i < n; i++)
		term(buf[i]);
	if (nseen + (size_t)n > SEEN) {
		/* keep the newer half (a read is far smaller) */
		memmove(seen, seen + nseen - SEEN / 2, SEEN / 2);
		nseen = SEEN / 2;
	}
	memcpy(seen + nseen, buf, (size_t)n);
	nseen += (size_t)n;
	seen[nseen] = '\0';
	return n;
}

/* Where text ends in the output not yet matched, or -1 when it is not
 * there yet (NULs and all). */
static long
holds(const char *text)
{
	size_t k = strlen(text), i;

	for (i = 0; i + k <= nseen; i++)
		if (memcmp(seen + i, text, k) == 0)
			return (long)(i + k);
	return -1;
}

static void
keys(const char *s)
{
	char out[512];
	size_t n = 0;

	while (*s && n < sizeof out) {
		if (*s == '^' && s[1]) {
			out[n++] = (char)(s[1] == '?' ? 0177 : (s[1] & 037));
			s += 2;
		} else if (*s == '\\' && s[1]) {
			switch (s[1]) {
			case 'r': out[n++] = '\r'; break;
			case 'n': out[n++] = '\n'; break;
			case 'e': out[n++] = 033; break;
			case 't': out[n++] = '\t'; break;
			default: out[n++] = s[1]; break;
			}
			s += 2;
		} else
			out[n++] = *s++;
	}
	(void)write(master, out, n);
}

static void
child(const char *slavename, char **argv)
{
	struct winsize ws;
	struct termios t;
	int s;

	(void)setsid();
	if ((s = open(slavename, O_RDWR)) < 0) {
		perror(slavename);
		_exit(1);
	}
	(void)ioctl(s, I_PUSH, "ptem");
	(void)ioctl(s, I_PUSH, "ldterm");
	(void)ioctl(s, I_PUSH, "ttcompat");
	memset(&ws, 0, sizeof ws);
	ws.ws_row = 24;
	ws.ws_col = 80;
	(void)ioctl(s, TIOCSWINSZ, &ws);
	if (tcgetattr(s, &t) == 0) {
		/* ldterm's defaults take DEL as interrupt and run at 300 baud */
		t.c_cc[VINTR] = 03;
		t.c_cc[VERASE] = 0177;
		(void)cfsetospeed(&t, B9600);
		(void)cfsetispeed(&t, B9600);
		(void)tcsetattr(s, TCSANOW, &t);
	}
	(void)dup2(s, 0);
	(void)dup2(s, 1);
	(void)dup2(s, 2);
	if (s > 2)
		(void)close(s);
	(void)close(master);
	execv(argv[0], argv);
	perror(argv[0]);
	_exit(127);
}

int
main(int argc, char **argv)
{
	FILE *sc;
	char line[1024], *name;
	pid_t pid;
	time_t t0;
	int status, rc = 0;

	memset(scr, ' ', sizeof scr);

	if (argc < 4) {
		fprintf(stderr, "usage: ptyrun <log> <script> <program> [<arg>...]\n");
		return 1;
	}
	if ((logfd = open(argv[1], O_WRONLY | O_CREAT | O_TRUNC, 0644)) < 0) {
		perror(argv[1]);
		return 1;
	}
	if ((sc = fopen(argv[2], "r")) == NULL) {
		perror(argv[2]);
		return 1;
	}
	if ((master = open("/dev/ptmx", O_RDWR | O_NOCTTY)) < 0) {
		perror("/dev/ptmx");
		return 1;
	}
	if (grantpt(master) < 0 || unlockpt(master) < 0 ||
	    (name = ptsname(master)) == NULL) {
		perror("grantpt/unlockpt/ptsname");
		return 1;
	}
	if ((pid = fork()) < 0) {
		perror("fork");
		return 1;
	}
	if (pid == 0)
		child(name, argv + 3);

	while (rc == 0 && fgets(line, sizeof line, sc) != NULL) {
		char *word;
		size_t k = strlen(line);

		while (k > 0 && (line[k - 1] == '\n' || line[k - 1] == '\r'))
			line[--k] = '\0';
		if (k == 0 || line[0] == '#')
			continue;
		word = strchr(line, ' ');
		word = word ? word + 1 : line + k;
		if (strncmp(line, "wait ", 5) == 0) {
			long end;

			t0 = time(NULL);
			while ((end = holds(word)) < 0) {
				if (ended || time(NULL) - t0 > LIMIT) {
					fprintf(stderr, "ptyrun: no '%s' in %d s%s\n", word,
					    (int)(time(NULL) - t0), ended ? " (the program ended)" : "");
					rc = 2;
					break;
				}
				(void)pump(500);
			}
			if (rc == 0) {
				/* the next wait reads on from the end of this match */
				memmove(seen, seen + end, nseen - (size_t)end);
				nseen -= (size_t)end;
				seen[nseen] = '\0';
			}
		} else if (strncmp(line, "send ", 5) == 0) {
			keys(word);
		} else if (strncmp(line, "screen ", 7) == 0) {
			(void)pump(200);
			dump(word);
		} else if (strncmp(line, "sleep ", 6) == 0) {
			t0 = time(NULL);
			while (time(NULL) - t0 < atoi(word))
				(void)pump(250);
		} else {
			fprintf(stderr, "ptyrun: script line not understood: %s\n", line);
			rc = 1;
		}
	}
	fclose(sc);

	t0 = time(NULL);
	for (;;) {
		pid_t w = waitpid(pid, &status, WNOHANG);
		if (w == pid)
			break;
		if (time(NULL) - t0 > LIMIT || rc != 0) {
			(void)kill(pid, SIGKILL);
			(void)waitpid(pid, &status, 0);
			if (rc == 0) {
				fprintf(stderr, "ptyrun: the program did not end in %d s\n", LIMIT);
				rc = 3;
			}
			break;
		}
		(void)pump(250);
	}
	while (pump(500) > 0)
		;
	close(logfd);
	if (rc != 0)
		return rc;
	return WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
}
