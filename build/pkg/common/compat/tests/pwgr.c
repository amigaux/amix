/*
 * pwgr: getpwnam, getpwuid, getgrnam and getgrgid against the machine's own
 * /etc/passwd and /etc/group, read here by hand. MIT, this repository.
 */
#include "check.h"
#include <sys/types.h>
#include <stdlib.h>
#include <pwd.h>
#include <grp.h>

static char line[1024];

/* the first line of FILE whose field N is WANT, its fields in F; 0 if none */
static int
find(const char *file, int n, const char *want, char **f, int max)
{
	FILE *fp = fopen(file, "r");
	char *p;
	int i;

	if (fp == NULL)
		return 0;
	while (fgets(line, sizeof line, fp) != NULL) {
		p = strchr(line, '\n');
		if (p == NULL || line[0] == '#')
			continue;
		*p = '\0';
		for (i = 0, p = line; i < max; i++) {
			f[i] = p != NULL ? p : "";
			if (p != NULL && (p = strchr(p, ':')) != NULL)
				*p++ = '\0';
		}
		if (strcmp(f[n], want) == 0) {
			(void)fclose(fp);
			return 1;
		}
	}
	(void)fclose(fp);
	return 0;
}

int
main(void)
{
	struct passwd *pw;
	struct group *gr;
	char *f[7], *g[4], name[64];
	int n;

	CHECK(find("/etc/passwd", 0, "root", f, 7));
	pw = getpwnam("root");
	CHECK(pw != NULL);
	if (pw != NULL) {
		CHECK(strcmp(pw->pw_name, "root") == 0);
		CHECK((long)pw->pw_uid == atol(f[2]));
		CHECK((long)pw->pw_gid == atol(f[3]));
		CHECK(strcmp(pw->pw_gecos, f[4]) == 0);
		CHECK(strcmp(pw->pw_dir, f[5]) == 0);
		CHECK(strcmp(pw->pw_shell, f[6]) == 0);
	}
	CHECK(find("/etc/passwd", 2, "0", f, 7));
	pw = getpwuid((uid_t)0);
	CHECK(pw != NULL && pw->pw_uid == 0 && strcmp(pw->pw_name, f[0]) == 0);
	CHECK(getpwnam("no-such-user") == NULL);
	CHECK(getpwnam("") == NULL || find("/etc/passwd", 0, "", f, 7));
	CHECK(getpwuid((uid_t)54321) == NULL || find("/etc/passwd", 2, "54321", f, 7));

	CHECK(find("/etc/group", 2, "0", g, 4));
	strncpy(name, g[0], sizeof name - 1);
	name[sizeof name - 1] = '\0';
	gr = getgrgid((gid_t)0);
	CHECK(gr != NULL && gr->gr_gid == 0 && strcmp(gr->gr_name, name) == 0);
	gr = getgrnam(name);
	CHECK(gr != NULL && gr->gr_gid == 0 && gr->gr_mem != NULL);
	if (gr != NULL && gr->gr_mem != NULL) {
		/* as many members as the line has commas plus one, or none */
		char *p = g[3];
		int want = *p != '\0';

		for (; *p != '\0'; p++)
			want += *p == ',';
		for (n = 0; gr->gr_mem[n] != NULL; n++)
			;
		CHECK(n == want);
	}
	CHECK(getgrnam("no-such-group") == NULL);
	/* many calls: each opens its file and closes it again */
	for (n = 0; n < 200; n++)
		if (getpwnam("root") == NULL || getgrgid((gid_t)0) == NULL)
			break;
	CHECK(n == 200);
	return check_done("pwgr");
}
