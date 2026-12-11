/*
 * check.h -- what every COMPAT member's test uses. MIT, this repository.
 *
 * A test is tests/<call>.c, one program: CHECK each thing the call promises,
 * then `return check_done("<call>");' at the end of main. It runs on the build
 * host (build/pkg/tests/test-compat, the member's symbols renamed so that the
 * host's own library is not tested instead) and, built by the recipe
 * compat-test, on Amix. So it uses nothing that either side lacks.
 */
#ifndef COMPAT_TESTS_CHECK_H
#define COMPAT_TESTS_CHECK_H

#include <stdio.h>
#include <string.h>
#include <errno.h>

static int check_n, check_bad;

#define CHECK(x) do { \
	check_n++; \
	if (!(x)) { \
		check_bad++; \
		printf("FAIL %s:%d: %s\n", strrchr(__FILE__, '/') ? strrchr(__FILE__, '/') + 1 : __FILE__, \
		    __LINE__, #x); \
	} \
} while (0)

static int
check_done(const char *call)
{
	printf("%s %s: %d of %d\n", check_bad || !check_n ? "FAIL" : "ok", call,
	    check_n - check_bad, check_n);
	return check_bad || !check_n ? 1 : 0;
}

#endif
