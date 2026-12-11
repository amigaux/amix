/*
 * getopt_long.c -- getopt with long options, as GNU has it.
 *
 * Defines: getopt_long
 * Origin: this repository
 * License: MIT
 * Programs-only: it keeps its place in a word of short options
 *
 * optarg, optind, opterr and optopt are libc's own, so a program may look at
 * them as after getopt. Options and other words may be mixed: the other words
 * move behind the options, unless POSIXLY_CORRECT is in the environment or the
 * option string starts with `+' (stop at the first) or `-' (return each as the
 * argument of option 1). A long option may be cut short where that is
 * unambiguous. `x::' takes an argument only in the same word. Set optind to 0
 * or 1 to start on another argument vector. Not here: getopt_long_only and
 * GNU's `W;'.
 */
#include <getopt.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int place;		/* in the word of short options, 0 between words */
static char *cluster;		/* that word */

/* move the N words at argv[AT] before the words from argv[TO] on */
static void
forward(char **argv, int to, int at, int n)
{
	char *w;
	int i;

	for (; n > 0; n--, at++, to++) {
		w = argv[at];
		for (i = at; i > to; i--)
			argv[i] = argv[i - 1];
		argv[to] = w;
	}
}

static int
shorts(int argc, char **argv, int at, const char *opts, int colon, int *used)
{
	char *word = argv[at];
	int c = (unsigned char)word[place++];
	const char *o = c == ':' ? NULL : strchr(opts, c);

	if (word[place] == '\0') {
		place = 0;
		*used = 1;
	}
	if (o == NULL) {
		optopt = c;
		if (opterr && !colon)
			fprintf(stderr, "%s: invalid option -- '%c'\n", argv[0], c);
		return '?';
	}
	if (o[1] != ':')
		return c;
	if (place != 0) {
		optarg = word + place;
		place = 0;
		*used = 1;
	} else if (o[2] != ':') {
		if (at + 1 >= argc) {
			optopt = c;
			if (opterr && !colon)
				fprintf(stderr, "%s: option requires an argument -- '%c'\n", argv[0], c);
			return colon ? ':' : '?';
		}
		optarg = argv[at + 1];
		*used = 2;
	}
	return c;
}

static int
longs(int argc, char **argv, int at, const struct option *lo, int *index, int colon, int *used)
{
	char *name = argv[at] + 2, *eq = strchr(name, '=');
	size_t len = eq != NULL ? (size_t)(eq - name) : strlen(name);
	int i, hit = -1, many = 0;

	*used = 1;
	for (i = 0; lo[i].name != NULL; i++) {
		if (strncmp(lo[i].name, name, len) != 0)
			continue;
		if (lo[i].name[len] == '\0') {
			hit = i;
			many = 0;
			break;
		}
		if (hit < 0)
			hit = i;
		else if (lo[i].has_arg != lo[hit].has_arg || lo[i].flag != lo[hit].flag ||
		    lo[i].val != lo[hit].val)
			many = 1;
	}
	if (hit < 0 || many) {
		optopt = 0;
		if (opterr && !colon)
			fprintf(stderr, "%s: option '--%.*s' is %s\n", argv[0], (int)len, name,
			    many ? "ambiguous" : "unknown");
		return '?';
	}
	lo += hit;
	if (eq != NULL) {
		if (lo->has_arg == no_argument) {
			optopt = lo->val;
			if (opterr && !colon)
				fprintf(stderr, "%s: option '--%s' takes no argument\n", argv[0], lo->name);
			return '?';
		}
		optarg = eq + 1;
	} else if (lo->has_arg == required_argument) {
		if (at + 1 >= argc) {
			optopt = lo->val;
			if (opterr && !colon)
				fprintf(stderr, "%s: option '--%s' requires an argument\n", argv[0], lo->name);
			return colon ? ':' : '?';
		}
		optarg = argv[at + 1];
		*used = 2;
	}
	if (index != NULL)
		*index = hit;
	if (lo->flag != NULL) {
		*lo->flag = lo->val;
		return 0;
	}
	return lo->val;
}

int
getopt_long(int argc, char *const *args, const char *opts, const struct option *lo, int *index)
{
	char **argv = (char **)args;	/* GNU's prototype; the words do move */
	int how = 0, colon, first, at, used = 0, r;

	if (optind == 0) {
		optind = 1;
		place = 0;
	}
	if (*opts == '+' || *opts == '-')
		how = *opts++;
	else if (getenv("POSIXLY_CORRECT") != NULL)
		how = '+';
	colon = *opts == ':';
	optarg = NULL;
	first = at = optind;
	while (at < argc && argv[at] != NULL && (argv[at][0] != '-' || argv[at][1] == '\0')) {
		if (how == '+')
			return -1;
		if (how == '-') {
			optarg = argv[at];
			optind = at + 1;
			return 1;
		}
		at++;
	}
	if (at >= argc || argv[at] == NULL)
		return -1;
	if (argv[at] != cluster)
		place = 0;	/* another vector, or the program moved optind */
	if (place == 0 && argv[at][1] == '-') {
		if (argv[at][2] == '\0') {
			forward(argv, first, at, 1);
			optind = first + 1;
			return -1;
		}
		r = longs(argc, argv, at, lo, index, colon, &used);
	} else {
		if (place == 0) {
			place = 1;
			cluster = argv[at];
		}
		r = shorts(argc, argv, at, opts, colon, &used);
	}
	forward(argv, first, at, used);
	optind = first + used;
	return r;
}
