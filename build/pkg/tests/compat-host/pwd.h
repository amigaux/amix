/*
 * pwd.h of test-compat: the SVR4 struct passwd, whose pw_age and pw_comment
 * the build host's lacks. MIT, this repository.
 */
#ifndef COMPAT_HOST_PWD_H
#define COMPAT_HOST_PWD_H

#include <sys/types.h>

struct passwd {
	char *pw_name;
	char *pw_passwd;
	uid_t pw_uid;
	gid_t pw_gid;
	char *pw_age;
	char *pw_comment;
	char *pw_gecos;
	char *pw_dir;
	char *pw_shell;
};

struct passwd *getpwnam(const char *);
struct passwd *getpwuid(uid_t);

#endif
