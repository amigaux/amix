/*
 * pkgsync.c - put a written file's data on the disk before it is committed.
 *
 * The engine commits what it writes by renaming a temporary over the
 * target (cppath, the contents file) or by leaving the file in place
 * (copyf, the installed pkginfo).  On the Amix ufs the rename, the create
 * and the inode with its size reach the disk at once, while the data
 * blocks are delayed writes that fsflush pushes out up to v_autoup (60) s
 * later.  A power cut in between leaves the new name, the new size and
 * blocks that were never written.  pkg_fsync() is called on the open
 * descriptor after the last write and before the close and the commit:
 * SVR4 fsync(2) returns once the data is on the disk.
 *
 * A file system that does not do fsync answers EINVAL (or ENOSYS); that is
 * not an error here -- the file is as safe as that file system makes it.
 * Any other failure (EIO, ENOSPC) is, and errno is kept for the caller.
 *
 * fsync is not the whole of it on the Amix ufs: it writes the data pages
 * and the inode, but a file over its 12 direct blocks (98304 bytes on an
 * 8 KB-block ufs) keeps its block addresses in the indirect block, a
 * delayed write fsync never pushes.  A cut then reads the file as its
 * first 98304 bytes and zeros.  pkg_settle() therefore also frees the
 * file's last block (F_FREESP: itrunc writes the indirect block at once,
 * every earlier entry with it) and writes it again with O_SYNC (bmap
 * allocates it afresh and writes the indirect block again, the inode
 * after it).  That covers the single indirect block: files up to 12 +
 * NINDIR blocks (16 MB + 96 KB at 8 KB).  A writer that knows its file
 * will be larger calls pkg_osync_big() before the first write, which
 * makes every write synchronous.
 *
 * SPDX-License-Identifier: MIT
 * Copyright (c) 2026 Jussi Alanärä.  A new Amix-port file, not derived from
 * the CDDL heirloom sources -- see heirloom/AMIX-PORT.md, "Licensing".
 */

#include <stdio.h>
#include <stdlib.h>
#include <errno.h>
#include <unistd.h>
#include <fcntl.h>
#include <string.h>
#include <utime.h>
#include <sys/types.h>
#include <sys/stat.h>
#ifdef F_FREESP
#include <sys/statvfs.h>
#endif
#include "pkglib.h"

#define	SETTLE_NDADDR	12	/* direct blocks in a ufs inode */

/*
 * the largest file whose block addresses fit the direct blocks and the
 * single indirect block, or 0 when the file system is not one this
 * applies to (only ufs where F_FREESP exists; any file system on a host
 * without it, where the steps are harmless and get tested)
 */
static long
settle_limit(int a_fd, long *r_bsize)
{
	struct stat	st;
#ifdef F_FREESP
	struct statvfs	vf;

	if (fstatvfs(a_fd, &vf) != 0 || strcmp(vf.f_basetype, "ufs") != 0)
		return (0);
#endif
	if (fstat(a_fd, &st) != 0 || !S_ISREG(st.st_mode) ||
	    st.st_blksize < 512)
		return (0);
	*r_bsize = (long)st.st_blksize;
	return ((SETTLE_NDADDR + (long)st.st_blksize / 4) *
		(long)st.st_blksize);
}

/* free the file from a_off to its end */
static int
settle_free(int a_fd, long a_off)
{
#ifdef F_FREESP
	struct flock	fl;

	(void) memset(&fl, 0, sizeof (fl));
	fl.l_whence = 0;
	fl.l_start = (off_t)a_off;
	fl.l_len = 0;
	return (fcntl(a_fd, F_FREESP, &fl));
#else
	return (ftruncate(a_fd, (off_t)a_off));
#endif
}

int
pkg_fsync(int a_fd)
{
	if (fsync(a_fd) == 0)
		return (0);
	if (errno == EINVAL
#ifdef ENOSYS
	    || errno == ENOSYS
#endif
	    )
		return (0);
	return (-1);
}

/*
 * before the first write of a file that will be a_size bytes: O_SYNC when
 * pkg_settle() could not cover it (past the single indirect block)
 */
int
pkg_osync_big(int a_fd, long a_size)
{
	long	lim;
	long	bsize;
	int	fl;

	lim = settle_limit(a_fd, &bsize);
	if (lim == 0 || a_size <= lim)
		return (0);
	if ((fl = fcntl(a_fd, F_GETFL, 0)) < 0 ||
	    fcntl(a_fd, F_SETFL, fl | O_SYNC) < 0)
		return (-1);
	return (0);
}

/*
 * after the last write and before the commit: fsync, and for a file past
 * its direct blocks the last block freed and written again with O_SYNC
 * (see above).  a_path names the same file, to read the last block when
 * a_fd is open for writing only.  The bytes and the size stay the same;
 * the modification time moves (callers set it afterwards, or put it
 * back).  0 / -1 (errno kept); a file system without F_FREESP or fsync
 * leaves the file as that file system keeps it.
 */
int
pkg_settle(int a_fd, char *a_path)
{
	char		buf[65536];
	struct stat	st;
	long		lim;
	long		bsize;
	long		off;
	long		len;
	int		rfd;
	int		fl;
	int		n;

	if (pkg_fsync(a_fd) != 0)
		return (-1);
	if ((fl = fcntl(a_fd, F_GETFL, 0)) < 0 || (fl & O_SYNC) != 0)
		return (0);
	lim = settle_limit(a_fd, &bsize);
	if (lim == 0 || fstat(a_fd, &st) != 0)
		return (0);
	if ((long)st.st_size <= SETTLE_NDADDR * bsize ||
	    (long)st.st_size > lim || bsize > (long)sizeof (buf))
		return (0);

	/* the last block: from its start to the end of the file */
	off = (((long)st.st_size - 1) / bsize) * bsize;
	len = (long)st.st_size - off;
	if ((rfd = open(a_path, O_RDONLY)) < 0)
		return (-1);
	n = (lseek(rfd, (off_t)off, 0) == (off_t)off) ?
		read(rfd, buf, (unsigned)len) : -1;
	(void) close(rfd);
	if (n != len) {
		if (n >= 0)
			errno = EIO;
		return (-1);
	}

	if (settle_free(a_fd, off) != 0)
		return (errno == EINVAL ? 0 : -1);
	if (fcntl(a_fd, F_SETFL, fl | O_SYNC) < 0 ||
	    lseek(a_fd, (off_t)off, 0) != (off_t)off ||
	    write(a_fd, buf, (unsigned)len) != len)
		return (-1);
	(void) fcntl(a_fd, F_SETFL, fl);
	return (pkg_fsync(a_fd));
}

/*
 * the same for a file by name, for files another program wrote (a class
 * action script's cp): opened for writing without truncation, settled,
 * its access and modification times put back, fsynced again so the inode
 * goes out with them, closed.  A file that cannot be opened (not there, a
 * running program's text) is left as it is: 0 / -1 as pkg_settle, 1 when
 * not opened.
 */
int
pkg_fsync_path(char *a_path)
{
	struct stat	st;
	struct utimbuf	ut;
	int		fd;
	int		r;
	int		lerrno;

	if (stat(a_path, &st) != 0 || (fd = open(a_path, O_WRONLY)) < 0)
		return (1);
	r = pkg_settle(fd, a_path);
	lerrno = errno;
	ut.actime = st.st_atime;
	ut.modtime = st.st_mtime;
	if (utime(a_path, &ut) == 0 && r == 0) {
		r = pkg_fsync(fd);
		lerrno = errno;
	}
	(void) close(fd);
	errno = lerrno;
	return (r);
}

/*
 * a directory just made: on the Amix ufs the new directory's inode reaches
 * the disk without its block and size for up to v_autoup (60) s, and a cut
 * then makes fsck delete the directory and put what was laid in it in
 * lost+found.  fsync of a read-only descriptor writes the inode.  Called
 * after every mkdir whose directory stays (not for temporaries).  0 / -1
 * as pkg_fsync, 1 when it cannot be opened.
 */
int
pkg_fsync_dir(char *a_path)
{
	int	fd;
	int	r;
	int	lerrno;

	if ((fd = open(a_path, O_RDONLY)) < 0)
		return (1);
	r = pkg_fsync(fd);
	lerrno = errno;
	(void) close(fd);
	errno = lerrno;
	return (r);
}

/*
 * Directories that gained entries.  A create, link or rename that needs a
 * new directory block sets the directory's new size and block address in
 * its inode, which waits for the delayed update (~60 s): a cut then loses
 * the entries in the new block (lost+found).  Every directory the engine
 * puts an entry in is noted, and pkg_dir_flush() fsyncs each once before
 * the contents file is committed.  Two things fsync cannot cover on 1.1:
 * a new symlink's target and size (open follows the link) and a directory
 * past its direct blocks (its indirect block, as for files); for those
 * pkg_dir_flush() schedules every delayed write with sync() and waits.
 */
#define	DIR_SYNC_WAIT	2	/* s after sync() when fsync cannot cover */

static char	**dir_list;
static int	dir_n;
static int	dir_max;
static int	dir_needsync;

/* a_path got an entry: note its directory (absolute paths only) */
void
pkg_dir_note(char *a_path)
{
	char	*d;
	char	*s;
	int	i;

	if (a_path == NULL || *a_path != '/' || (s = strrchr(a_path, '/')) == NULL)
		return;
	if (s == a_path)
		s++;
	for (i = dir_n - 1; i >= 0; i--) {
		if (strlen(dir_list[i]) == (size_t)(s - a_path) &&
		    strncmp(dir_list[i], a_path, s - a_path) == 0)
			return;
	}
	if (dir_n == dir_max) {
		char	**n;

		n = (char **)realloc(dir_list, (dir_max + 64) * sizeof (char *));
		if (n == NULL)
			return;
		dir_list = n;
		dir_max += 64;
	}
	if ((d = (char *)malloc((s - a_path) + 1)) == NULL)
		return;
	(void) strncpy(d, a_path, s - a_path);
	d[s - a_path] = '\0';
	dir_list[dir_n++] = d;
}

/* a symlink was made: only sync() and a wait reach it on 1.1 */
void
pkg_symlink_note(char *a_path)
{
	dir_needsync = 1;
	pkg_dir_note(a_path);
}

/* fsync every noted directory once; sync() and a wait when needed */
void
pkg_dir_flush(void)
{
	struct stat	st;
	int		i;
	int		fd;

	for (i = 0; i < dir_n; i++) {
		if ((fd = open(dir_list[i], O_RDONLY)) >= 0) {
			(void) pkg_fsync(fd);
			if (fstat(fd, &st) == 0 && st.st_blksize >= 512 &&
			    (long)st.st_size > SETTLE_NDADDR * (long)st.st_blksize)
				dir_needsync = 1;
			(void) close(fd);
		}
		free(dir_list[i]);
	}
	dir_n = 0;
	if (dir_needsync) {
		sync();
		(void) sleep(DIR_SYNC_WAIT);
		dir_needsync = 0;
	}
}

/* the same for a stdio stream: its buffer first, then the descriptor */
int
pkg_fsync_fp(FILE *a_fp)
{
	if (fflush(a_fp) != 0)
		return (-1);
	return (pkg_fsync(fileno(a_fp)));
}
