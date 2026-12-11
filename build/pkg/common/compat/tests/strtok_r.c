/* strtok_r: the words, two strings at once. MIT, this repository. */
#include "check.h"

int
main(void)
{
	char a[] = "/usr//bin/", b[] = "x y", none[] = "//", empty[] = "";
	char *sa, *sb, *w;

	w = strtok_r(a, "/", &sa);
	CHECK(w != NULL && strcmp(w, "usr") == 0);
	w = strtok_r(b, " ", &sb);
	CHECK(w != NULL && strcmp(w, "x") == 0);
	w = strtok_r(NULL, "/", &sa);
	CHECK(w != NULL && strcmp(w, "bin") == 0);
	w = strtok_r(NULL, " ", &sb);
	CHECK(w != NULL && strcmp(w, "y") == 0);
	CHECK(strtok_r(NULL, "/", &sa) == NULL);
	CHECK(strtok_r(NULL, "/", &sa) == NULL);
	CHECK(strtok_r(NULL, " ", &sb) == NULL);
	CHECK(strtok_r(none, "/", &sa) == NULL);
	CHECK(strtok_r(empty, "/", &sa) == NULL);
	return check_done("strtok_r");
}
