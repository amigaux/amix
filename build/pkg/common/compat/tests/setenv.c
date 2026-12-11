/* setenv and unsetenv, as getenv and a child see them. MIT, this repository. */
#include "check.h"
#include <stdlib.h>

static int
is(const char *name, const char *want)
{
	const char *v = getenv(name);

	return v == NULL ? want == NULL : want != NULL && strcmp(v, want) == 0;
}

int
main(void)
{
	static char mine[] = "CPT_PUT=put";
	char value[32], name[32];
	int i, bad = 0;

	CHECK(is("CPT_A", NULL));
	CHECK(setenv("CPT_A", "one", 0) == 0 && is("CPT_A", "one"));
	CHECK(setenv("CPT_A", "two", 0) == 0 && is("CPT_A", "one"));
	CHECK(setenv("CPT_A", "two", 1) == 0 && is("CPT_A", "two"));
	CHECK(setenv("CPT_AB", "longer name", 1) == 0 && is("CPT_A", "two"));
	CHECK(setenv("CPT_E", "", 1) == 0 && is("CPT_E", ""));
	CHECK(setenv("CPT_Q", "a=b", 1) == 0 && is("CPT_Q", "a=b"));
	/* the caller's buffer is its own again */
	strcpy(value, "before");
	CHECK(setenv("CPT_B", value, 1) == 0);
	strcpy(value, "after");
	CHECK(is("CPT_B", "before"));
	/* a string that is not setenv's is replaced, not freed */
	CHECK(putenv(mine) == 0 && is("CPT_PUT", "put"));
	CHECK(setenv("CPT_PUT", "set", 1) == 0 && is("CPT_PUT", "set"));
	CHECK(strcmp(mine, "CPT_PUT=put") == 0);
	CHECK(system("test \"$CPT_A\" = two && test \"$CPT_B\" = before") == 0);

	CHECK(unsetenv("CPT_A") == 0 && is("CPT_A", NULL));
	CHECK(is("CPT_AB", "longer name"));
	CHECK(unsetenv("CPT_A") == 0);
	CHECK(system("test -z \"${CPT_A+set}\"") == 0);

	/* many names, each set many times */
	for (i = 0; i < 2000; i++) {
		sprintf(name, "CPT_N%d", i % 100);
		sprintf(value, "%d", i);
		if (setenv(name, value, 1) != 0 || !is(name, value))
			bad++;
	}
	CHECK(bad == 0 && is("CPT_N0", "1900") && is("CPT_N99", "1999"));
	for (i = 0; i < 100; i++) {
		sprintf(name, "CPT_N%d", i);
		if (unsetenv(name) != 0 || getenv(name) != NULL)
			bad++;
	}
	CHECK(bad == 0 && getenv("PATH") != NULL);

	errno = 0;
	CHECK(setenv("", "x", 1) == -1 && errno == EINVAL);
	errno = 0;
	CHECK(setenv("A=B", "x", 1) == -1 && errno == EINVAL);
	errno = 0;
	CHECK(unsetenv("A=B") == -1 && errno == EINVAL);
	return check_done("setenv");
}
