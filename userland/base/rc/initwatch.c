/*
 * initwatch -- see that init goes on with a run level change, and wake it
 * once when it does not.
 *
 *   /usr/sbin/initwatch          (from /etc/inittab, entries iw and iw1)
 *
 * The system's /sbin/init can fall asleep in the middle of a run level
 * change and stay asleep: before the new level is written (a wait() in its
 * child-death handler with no child left), or after it, with "INIT: New
 * run level: 0" on the console and /sbin/rc0 never started (a signal that
 * landed between a test and pause()). One SIGALRM to init ends both: it
 * only sets init's timer flag or interrupts the wait, and does nothing to
 * an init that is not asleep there.
 *
 * initwatch is an inittab entry of the levels the system runs at (2, 3
 * and 4; and 1). It sleeps until init stops it at a change to a level
 * without it (0, 5, 6, s, or 1 from 2), the first thing init does in a
 * change. Then it starts one checker and ends at once, as init waits for
 * it to. Before it ends, while init cannot yet have gone on, it notes
 * init's children. The checker waits INITWATCH_SECS (20) seconds and
 * looks for a child of init that was not among them: the new level's rc
 * script, su, a login or a watcher at the new level. If there is one,
 * init went on, and it ends without a word. If not, it sends init one
 * SIGALRM, says so on the console and in /var/adm/rc.log, and ends at
 * once: init has had it as a child since the watcher ended, and the end
 * of a child (SIGCLD) wakes an init asleep in wait(), as the signal may
 * not. A process it leaves looks again after as long; when init has
 * still started nothing, a second line says that the system cannot stop
 * by itself and what to type. Only what init itself starts counts: in a
 * session of its own (the entries other than wait ones, which init puts
 * in one) or in init's session (the wait entries, as rc0). A process a
 * shell leaves behind passes to init as well, but stays in that shell's
 * session; the checker itself and zombies do not count either. Start
 * times are not used: processes from before a step back of the clock at
 * boot have later ones. Nothing runs while the system runs: the watcher
 * sleeps in sigsuspend().
 *
 * For tests: INITWATCH_SECS (1..3600), INITWATCH_PID (the process taken
 * as init), INITWATCH_LOG and INITWATCH_CONSOLE (the two files written).
 * Exit 0; 2 on wrong use. Page initwatch(1M).
 *
 * MIT licence: /opt/amix/doc/amix-base/LICENSE (LICENSE at the top of the
 * repository).
 */
#include <sys/types.h>
#include <sys/signal.h>
#include <sys/fault.h>
#include <sys/syscall.h>
#include <sys/procfs.h>
#include <sys/time.h>
#include <dirent.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define DEFSECS		20
#define LOG		"/var/adm/rc.log"
#define CONSOLE		"/dev/console"

static volatile sig_atomic_t termed;
static int secs = DEFSECS;
static pid_t initpid = 1;
static const char *logf = LOG, *cons = CONSOLE;

/* init's children when the watcher was stopped, by pid and start time (a reused pid has a new one) */
#define NSNAP		512
static struct {
	pid_t pid;
	time_t start;
} snap[NSNAP];
static int nsnap;

static void onterm(int s)
{
	(void)s;
	termed = 1;
}

/* the variable's value as a number 1..max, else def */
static long num(const char *name, long def, long max)
{
	const char *v = getenv(name);
	char *e;
	long n;

	if (v == NULL || *v == '\0')
		return def;
	n = strtol(v, &e, 10);
	return (*e == '\0' && n >= 1 && n <= max) ? n : def;
}

/*
 * one line to the log, as rc.subr's rc_log writes them, and if con to the
 * console; msg is one of this file's own, under 200 characters (the stock
 * libc has no snprintf)
 */
static void say(const char *msg, int con)
{
	char line[256], stamp[32];
	time_t t = time((time_t *)0);
	int fd;

	if (strlen(msg) >= 200)
		return;
	if (strftime(stamp, sizeof stamp, "%Y-%m-%d %H:%M:%S", localtime(&t)) == 0)
		strcpy(stamp, "-");
	sprintf(line, "%s initwatch: %s\n", stamp, msg);
	if ((fd = open(logf, O_WRONLY | O_APPEND | O_CREAT, 0644)) >= 0) {
		write(fd, line, strlen(line));
		close(fd);
	}
	sprintf(line, "initwatch: %s\n", msg);
	if (con && (fd = open(cons, O_WRONLY | O_NOCTTY)) >= 0) {
		write(fd, line, strlen(line));
		close(fd);
	}
}

static int psinfo(const char *name, prpsinfo_t *p)
{
	char path[32];
	int fd, r;

	if (strlen(name) > 16)
		return -1;
	sprintf(path, "/proc/%s", name);
	if ((fd = open(path, O_RDONLY)) < 0)
		return -1;
	r = ioctl(fd, PIOCPSINFO, p);
	close(fd);
	return r;
}

/*
 * record: note init's live children in snap (0; -1 when /proc cannot be
 * read or they are too many). Else: 1 when init has a live child, other
 * than me, that is not in snap and that init itself started (a session
 * leader, or in init's session); 0 when not; -1 when /proc cannot be read.
 */
static int scan(int record, pid_t me)
{
	DIR *d;
	struct dirent *e;
	prpsinfo_t p;
	char name[16];
	pid_t isid;
	int found = 0, i;

	sprintf(name, "%05ld", (long)initpid);
	if (psinfo(name, &p) < 0)
		return -1;
	isid = p.pr_sid;
	if ((d = opendir("/proc")) == NULL)
		return -1;
	if (record)
		nsnap = 0;
	while (!found && (e = readdir(d)) != NULL) {
		if (e->d_name[0] < '0' || e->d_name[0] > '9' || psinfo(e->d_name, &p) < 0)
			continue;
		if (p.pr_ppid != initpid || p.pr_zomb)
			continue;
		if (record) {
			if (nsnap == NSNAP) {
				found = -1;
				break;
			}
			snap[nsnap].pid = p.pr_pid;
			snap[nsnap++].start = p.pr_start.tv_sec;
			continue;
		}
		if (p.pr_pid == me || (p.pr_sid != p.pr_pid && p.pr_sid != isid))
			continue;
		for (i = 0; i < nsnap; i++)
			if (snap[i].pid == p.pr_pid && snap[i].start == p.pr_start.tv_sec)
				break;
		if (i == nsnap)
			found = 1;
	}
	closedir(d);
	return found;
}

static void check(void)
{
	char msg[200];
	pid_t me = getpid();
	int r;

	setsid();
	signal(SIGTERM, SIG_DFL);
	sleep(secs);
	if ((r = scan(0, me)) != 0) {
		if (r < 0)
			say("cannot read /proc: the run level change is not watched", 0);
		return;
	}
	if (kill(initpid, SIGALRM) < 0) {
		say("init has not gone on with the run level change, and cannot be signalled", 1);
		return;
	}
	sprintf(msg, "init had not gone on with the run level change in %d seconds: woke it (SIGALRM)", secs);
	say(msg, 1);
	/* this process ends now (a SIGCLD to init, its parent since the watcher ended); a child looks again */
	if (fork() != 0)
		return;
	me = getpid();
	sleep(secs);
	if (scan(0, me) > 0) {
		say("init went on after it was woken", 0);
		return;
	}
	say("init has still not gone on, and the system cannot stop by itself: "
	    "type sync; sync; /sbin/haltsys and switch off when it has halted", 1);
}

int main(int argc, char **argv)
{
	struct sigaction sa;
	sigset_t term, none;
	pid_t c;

	if (argc != 1) {
		fprintf(stderr, "usage: initwatch   (an /etc/inittab entry; page initwatch(1M))\n");
		return 2;
	}
	(void)argv;
	secs = (int)num("INITWATCH_SECS", DEFSECS, 3600);
	initpid = (pid_t)num("INITWATCH_PID", 1, 30000);
	if (getenv("INITWATCH_LOG") != NULL)
		logf = getenv("INITWATCH_LOG");
	if (getenv("INITWATCH_CONSOLE") != NULL)
		cons = getenv("INITWATCH_CONSOLE");
	chdir("/");
	signal(SIGHUP, SIG_IGN);
	signal(SIGINT, SIG_IGN);
	signal(SIGQUIT, SIG_IGN);
	/* SIGTERM is held but while sigsuspend() waits, so it cannot come between the test and the wait */
	sigemptyset(&term);
	sigaddset(&term, SIGTERM);
	sigemptyset(&none);
	sigprocmask(SIG_BLOCK, &term, (sigset_t *)0);
	memset(&sa, 0, sizeof sa);
	sa.sa_handler = onterm;
	sigemptyset(&sa.sa_mask);
	sigaction(SIGTERM, &sa, (struct sigaction *)0);
	while (!termed)
		sigsuspend(&none);
	/* init waits for this process to end before it goes on: what it has now is the old level's */
	if (scan(1, (pid_t)0) < 0) {
		say("cannot note init's processes: the run level change is not watched", 0);
		return 0;
	}
	if ((c = fork()) == 0) {
		sigprocmask(SIG_UNBLOCK, &term, (sigset_t *)0);
		check();
		_exit(0);
	}
	if (c < 0)
		say("cannot start its check: the run level change is not watched", 0);
	return 0;
}
