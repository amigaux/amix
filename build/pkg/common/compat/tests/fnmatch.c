/* fnmatch: the patterns and each flag. MIT, this repository. */
#include "check.h"
#include <fnmatch.h>

#define YES(p, s, f)	CHECK(fnmatch(p, s, f) == 0)
#define NO(p, s, f)	CHECK(fnmatch(p, s, f) == FNM_NOMATCH)

int
main(void)
{
	YES("*.c", "main.c", 0);
	NO("*.c", "main.h", 0);
	YES("a?c", "abc", 0);
	NO("a?c", "ac", 0);
	YES("[a-c]x", "bx", 0);
	NO("[!a-c]x", "bx", 0);
	YES("[]]", "]", 0);
	YES("[a-]", "-", 0);
	YES("", "", 0);
	NO("", "x", 0);
	YES("*", "", 0);
	YES("a*b*c", "a-b-b-c", 0);
	NO("a*b*c", "a-b-b", 0);
	/* classes */
	YES("[[:digit:]][[:alpha:]]", "4z", 0);
	NO("[[:digit:]]", "z", 0);
	YES("[[:blank:]]", "\t", 0);
	YES("[![:space:]]", "z", 0);
	YES("[[:upper:]]", "q", FNM_CASEFOLD);
	/* a backslash */
	YES("\\*", "*", 0);
	NO("\\*", "x", 0);
	YES("\\*", "\\x", FNM_NOESCAPE);
	/* a slash */
	YES("a*c", "a/c", 0);
	NO("a*c", "a/c", FNM_PATHNAME);
	YES("a/*", "a/c", FNM_PATHNAME);
	NO("a[/]c", "a/c", FNM_PATHNAME);
	/* a leading period */
	YES("*", ".x", 0);
	NO("*", ".x", FNM_PERIOD);
	YES(".*", ".x", FNM_PERIOD);
	NO("a/*", "a/.x", FNM_PERIOD | FNM_PATHNAME);
	YES("a/*", "a/.x", FNM_PERIOD);
	/* the BSD flags */
	YES("a*", "ab/c", FNM_LEADING_DIR | FNM_PATHNAME);
	YES("MAIN.*", "main.c", FNM_CASEFOLD);
	return check_done("fnmatch");
}
