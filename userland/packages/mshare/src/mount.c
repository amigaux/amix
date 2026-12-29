/*
 * mount.c -- the SVR4 mount helper of the mistershare filesystem, installed
 * on the box as /usr/lib/fs/mshare/mount (mode 755).  SVR4's mount(1M)
 * mounts nothing itself: `mount -F mshare SPEC DIR` execs this file.
 *
 * Copyright (c) 2026 Ruben Aparicio (@raparici), the BigMig project.
 *
 * SPDX-License-Identifier: MPL-2.0 OR MIT
 *
 * Dual-licensed: you may use this file under the terms of the Mozilla Public
 * License, v. 2.0 (https://mozilla.org/MPL/2.0/) or of the MIT License, at
 * your option.  Both texts are in the LICENSE file beside the sources.
 *
 * It is a bare mount(2) and an /etc/mnttab line, over system headers alone,
 * so that the box's own cc builds it:
 *
 *     mkdir -p /usr/lib/fs/mshare
 *     cc -O -o /usr/lib/fs/mshare/mount mount.c
 *
 * (the same shape as amigaux's cdfs helper, platform/amix/mount.c).  SPEC is
 * free text -- the Share has no device; "share" reads well -- and the mount is
 * always read-only in mistershare 0.1.0, -r or not.  The kernel keeps no
 * /etc/mnttab: the line this helper appends is what `mount` lists and what
 * umount(1M) needs, and its special field is the MOUNT POINT, not SPEC --
 * amigaux's cdfs helper found that umount(1M) silently fails otherwise.
 * A failed append leaves the Share mounted (a warning, exit 0).
 */
#include <sys/types.h>
#include <stdio.h>
#include <sys/mount.h>
#include <fcntl.h>
#include <errno.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#ifndef MNTTAB
#define MNTTAB		"/etc/mnttab"
#endif
#define FSTYPE		"mshare"	/* = the module's vfs_register name (MS_FSTYPE, src/ms_proto.h);
				   mount(1M) takes at most 8 characters (mistershare 0.1.2) */

/*
 * No `extern int mount();` here: <sys/mount.h> declares
 * `int mount(const char *, const char *, int, ...)` whenever __STDC__ is
 * defined, and the box's cc (gcc 1.40.5, which passes -D__STDC__=0 unless
 * -traditional) refuses an old-style redeclaration of a prototype with an
 * ellipsis.  Under -traditional the header declares nothing and mount() is
 * implicitly int, which is what it returns.
 */
extern void	exit();

static void
add_mnttab( dir)
char	*dir;
{
	char	line[1024];
	int	fd, len;

	if (2 * strlen( dir) + 64 > sizeof (line)) {
		fprintf( stderr, "mistershare: %s: the entry is too long, not recorded\n", MNTTAB);
		return;
	}
	sprintf( line, "%s\t%s\t%s\tro\t%ld\n", dir, dir, FSTYPE, (long)time( (time_t *)0));
	len = strlen( line);
	fd = open( MNTTAB, O_WRONLY | O_APPEND | O_CREAT, 0644);
	if (fd < 0 || write( fd, line, len) != len)
		fprintf( stderr, "mistershare: cannot record the mount in %s (errno %d)\n", MNTTAB, errno);
	if (fd >= 0)
		close( fd);
}

int
main( argc, argv)
int	argc;
char	**argv;
{
	char	*spec, *dir;

	if (argc < 3) {
		fprintf( stderr, "usage: mount -F mshare [-r] share dir\n");
		exit( 2);
	}
	/* options (-r, -o ...) come first; the last two words are SPEC and DIR */
	spec = argv[argc - 2];
	dir = argv[argc - 1];
	if (mount( spec, dir, MS_DATA | MS_RDONLY, FSTYPE, (char *)0, 0) < 0) {
		fprintf( stderr, "mistershare: mount %s on %s failed (errno %d)\n", spec, dir, errno);
		exit( 1);
	}
	add_mnttab( dir);
	exit( 0);
	return 0;
}
