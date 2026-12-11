/*
 * getopt_long: each argument vector's options as one string, then the words
 * left. MIT, this repository.
 */
#include "check.h"
#include <getopt.h>
#include <stdlib.h>

static int flag;
static const struct option lo[] = {
	{ "help", no_argument, NULL, 'h' },
	{ "output", required_argument, NULL, 'o' },
	{ "color", optional_argument, NULL, 'c' },
	{ "verbose", no_argument, &flag, 7 },
	{ "version", no_argument, NULL, 'V' },
	{ NULL, 0, NULL, 0 }
};
static char got[256];

/* the options of the words, "<value>[=<argument>] ", then "| " and the words left */
static const char *
run(const char *opts, char **argv)
{
	int argc = 0, c, n = 0;
	char *p = got;

	while (argv[argc] != NULL)
		argc++;
	optind = 1;
	opterr = 0;
	while ((c = getopt_long(argc, argv, opts, lo, NULL)) != -1 && n++ < 20) {
		if (c > 1)
			*p++ = (char)c;
		else
			*p++ = (char)('0' + c);
		if (optarg != NULL) {
			*p++ = '=';
			strcpy(p, optarg);
			p += strlen(p);
		}
		*p++ = ' ';
	}
	*p++ = '|';
	for (; optind < argc; optind++) {
		*p++ = ' ';
		strcpy(p, argv[optind]);
		p += strlen(p);
	}
	*p = '\0';
	return got;
}

#define V(...)	((char *[]){ "prog", __VA_ARGS__, NULL })
#define IS(opts, want, ...) CHECK(strcmp(run(opts, V(__VA_ARGS__)), want) == 0)

int
main(void)
{
	char *args[] = { "prog", "--version", NULL };
	int at = -1;

	IS("ab:c::", "a b=x |", "-a", "-b", "x");
	IS("ab:c::", "a b=x |", "-abx");
	IS("ab:c::", "a b=x | file", "file", "-ab", "x");
	IS("ab:c::", "a a b=1 | f g h", "f", "-a", "g", "-ab", "1", "h");
	IS("ab:c::", "c=3 c | 4", "-c3", "-c", "4");
	IS("ab:c::", "a | -b -", "-a", "--", "-b", "-");
	IS("ab:c::", "a | f -b", "f", "-a", "--", "-b");
	IS("ab:c::", "| -", "-");
	IS("ab:c::", "|", "--");
	IS("ab", "? a |", "-xa");
	IS("ab:", "? |", "-b");
	IS(":ab:", ": |", "-b");
	IS("ab", "? b |", "-:b");
	/* long ones */
	IS("h", "h o=f o=g | w", "--help", "w", "--output", "f", "--output=g");
	IS("h", "o= |", "--output=");
	IS("h", "c c=red | blue", "--color", "blue", "--color=red");
	IS("h", "h o=x |", "--he", "--out=x");
	IS("h", "? |", "--ver");
	IS("h", "V |", "--vers");
	IS("h", "? | w", "--nosuch", "w");
	IS("h", "? |", "--help=no");
	IS("h", "? |", "--output");
	IS(":h", ": |", "--output");
	flag = 0;
	IS("h", "0 |", "--verb");
	CHECK(flag == 7);
	/* the two other orders */
	IS("+ab", "a | f -b", "-a", "f", "-b");
	IS("-ab", "a 1=f b 1=g |", "-a", "f", "-b", "g");
	CHECK(putenv("POSIXLY_CORRECT=1") == 0);
	IS("ab", "a | f -b", "-a", "f", "-b");

	optind = 0;
	CHECK(getopt_long(2, args, "x", lo, &at) == 'V' && at == 4 && optind == 2);
	CHECK(getopt_long(2, args, "x", lo, &at) == -1);
	/* what went wrong */
	args[1] = "-q";
	optind = 1;
	CHECK(getopt_long(2, args, "x", lo, &at) == '?' && optopt == 'q');
	args[1] = "--output";
	optind = 1;
	CHECK(getopt_long(2, args, "x", lo, &at) == '?' && optopt == 'o');
	/* a vector given up in the middle of a word */
	args[1] = "-xxx";
	optind = 1;
	CHECK(getopt_long(2, args, "xy", lo, &at) == 'x');
	args[1] = "-y";
	optind = 1;
	CHECK(getopt_long(2, args, "xy", lo, &at) == 'y');
	CHECK(getopt_long(2, args, "xy", lo, &at) == -1 && optind == 2);
	return check_done("getopt_long");
}
