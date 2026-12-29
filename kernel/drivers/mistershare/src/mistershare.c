/*
 * mistershare.c -- mistershare, an AMIX k46 filesystem that mounts the MiSTer
 * Share: the folder the BigMig Main exports to the guest through the Share
 * window at $DD4000, the same folder AmigaOS sees as SHARE: through
 * the MiSTerFileSystem handler.  Version 0.1.3: read-only, window path only;
 * its filesystem type is mshare (0.1.1: mistershare, too long for mount(1M)).
 *
 * Copyright (c) 2026 Ruben Aparicio (@raparici), the BigMig project.
 *
 * SPDX-License-Identifier: MPL-2.0 OR MIT
 *
 * Dual-licensed: you may use this file under the terms of the Mozilla Public
 * License, v. 2.0 (https://mozilla.org/MPL/2.0/) or of the MIT License, at
 * your option.  Both texts are in the LICENSE file beside the sources.
 *
 * The protocol, the sequences and the arithmetic are in ms_core.c (host-tested
 * against the Main's own definitions); this file is the AMIX glue: the vfsops
 * and vnodeops of an SVR4.0 filesystem, written after the model of amigaux's
 * cdfs module (amigaux/amix-cdfs platform/amix-kernel, BSD-2-Clause): pinned,
 * registered with vfs_register (contract C4-6), every vnodeops slot filled,
 * a hash of nodes with the vnode inside, VNOMAP, inactive frees.
 *
 * The Share is one namespace served by one window, so there is one mount at a
 * time and one request in flight: every exchange with the Main holds ms_busy
 * (a sleep lock).  A request is posted, polled MS_SPIN times, then polled once
 * a clock tick (timeout + sleep) for up to MS_DEAD_TICKS; past that the call
 * fails with EIO.  In _load (which, for a root-class build, runs in the core's
 * root pass: level 7, the clock stopped, contract C4-2 section 2) nothing
 * sleeps and nothing waits for the clock: the probe runs ms_core.c's
 * ms_probe on ms_xact_load, bounded by window accesses (MS_LOAD_POLLS a
 * request, MS_LOAD_BUDGET in all), and only when the parameter probe=1 asks
 * for it.
 *
 * The class is the Master's: root (match always) where a boot store alone
 * must carry the module, demand (loaded at the first mount, C4-6) on an
 * installed box.  The code is the same for both.
 */
#include	"sys/types.h"
#include	"sys/param.h"
#include	"sys/errno.h"
#include	"sys/time.h"
#include	"sys/systm.h"
#include	"sys/cred.h"
#include	"sys/vfs.h"
#include	"sys/vnode.h"
#include	"sys/uio.h"
#include	"sys/dirent.h"
#include	"sys/statvfs.h"
#include	"sys/mount.h"
#include	"sys/kmem.h"
#include	"sys/file.h"
#include	"sys/sysmacros.h"
#include	"fs/fs_subr.h"
#include	"sys/moddefs.h"
#include	"sys/amixddi.h"
#include	"ms_proto.h"

#define	MS_FSNAME	MS_FSTYPE	/* "mshare" (ms_proto.h) = .moddata fs= (module/mistershare/Master) */
#define	MS_SPIN		4000		/* fast polls before the first nap          */
#define	MS_DEAD_TICKS	1500		/* 30 s at 50 Hz (25 s at 60, 15 s at 100)  */
#define	MS_ATTR_TICKS	50		/* cached attributes are refreshed after ~1 s */
#define	MS_NHASH	32

extern char	*dev_kvmap();		/* (phys, nbytes, cm, flags) k46 */
extern int	bprobe();		/* (addr, v) 1 = a bus error, caught       */
extern int	getudev();
extern int	printf();

/* every node of the mount: the vnode first (VTOMS is a cast) */
struct msnode {
	struct vnode	n_vnode;
	struct msnode	*n_next;	/* hash chain                               */
	ms_u32		n_ino;
	int		n_isdir;
	ms_u32		n_size;
	ms_u32		n_mtime;
	clock_t		n_stamp;	/* lbolt when the attributes were read      */
	int		n_hopen;	/* n_handle is a Main file handle (FINDINPUT) */
	ms_u32		n_handle;
	ms_u32		n_pos;		/* where the Main's handle stands           */
	char		n_path[MS_PATH_MAX + 1];	/* share-relative, "" = root */
};
#define	VTOMS(vp)	((struct msnode *)(vp))
#define	MSTOV(np)	(&(np)->n_vnode)

/* struct dirent's header must be what ms_reclen() counts */
typedef char	ms_dirent_check[((int)&((struct dirent *)0)->d_name == MS_DIRENT_HDR) ? 1 : -1];

/* state; the names stay readable with /dev/kmem on a running box */
struct ms_chan	ms_ch;			/* the window and the request in flight     */
clock_t		ms_posted;		/* lbolt at the last post                   */
int		ms_inload;		/* in _load: poll only, never sleep         */
int		ms_busy, ms_want;	/* the exchange lock                        */
int		ms_napping;
int		ms_dead;		/* the Main stopped answering               */
int		ms_doorbell;		/* HELLO: 1 doorbell, 0 window only, -1 no answer */
int		ms_fstype;		/* our vfssw index (init)                   */
int		ms_major = -1;		/* getudev() at the first mount (proc context) */
int		ms_nowin;		/* _load: a bus error at the window: no mounts */
int		ms_probed = -1;		/* ms_probe's MS_P_* result; -1 not run      */
struct vfs	*ms_vfsp;		/* the one mount                            */
struct msnode	*ms_rootnp;
struct msnode	*ms_hash[MS_NHASH];
int		ms_uid, ms_gid;		/* owner of every node (params)             */
ulong		ms_nreq;		/* requests the Main answered               */
ulong		ms_timeouts;		/* requests it did not answer in time       */
ulong		ms_abandoned;		/* unanswered requests given up             */
ulong		ms_maxpolls;		/* the longest wait, in fast polls          */
ulong		ms_naps;		/* clock-tick naps                          */
ulong		ms_reopens;		/* handles the Main had forgotten           */

static ms_w32	ms_pktw[MS_PKT_BUF / 4];	/* the packet, under ms_busy */
#define	MS_PKT	((ms_u8 *)ms_pktw)
static ms_w32	ms_rbufw[MS_DATA_MAX / 4];	/* a data page's copy        */
static ms_w32	ms_dbufw[(MS_DIRENT_HDR + MS_NAME_MAX + 1 + 3) / 4 + 1];
static struct ms_attr	ms_attr;		/* off the stack, under ms_busy */
static char	ms_tpath[MS_PATH_MAX + 1];

extern struct vnodeops	ms_vnodeops;
extern struct vfsops	ms_vfsops;

/* --- the exchange ------------------------------------------------------------ */

static void
ms_lock()
{
	while (ms_busy) {
		ms_want = 1;
		(void)sleep( (caddr_t)&ms_busy, PRIBIO);
	}
	ms_busy = 1;
}

static void
ms_unlock()
{
	ms_busy = 0;
	if (ms_want) {
		ms_want = 0;
		wakeup( (caddr_t)&ms_busy);
	}
}

static void
ms_napdone( arg)
caddr_t	arg;
{
	ms_napping = 0;
	wakeup( (caddr_t)&ms_napping);
	(void)arg;
}

/* one clock tick, asleep (the flag closes the race with an early callout) */
static void
ms_nap()
{
	int	s = spl6();

	ms_napping = 1;
	(void)timeout( ms_napdone, (caddr_t)0, 1);
	while (ms_napping)
		(void)sleep( (caddr_t)&ms_napping, PRIBIO);
	splx( s);
	ms_naps++;
}

/* process context only: MS_SPIN polls (the first also checks the window), then
 * a nap a tick for at most MS_DEAD_TICKS.  0, -1 no answer, -2 no window. */
static int
ms_wait( ch)
struct ms_chan	*ch;
{
	clock_t	t0;
	int	r;

	if ((r = ms_poll( ch, (ms_u32)MS_SPIN)) != -1)
		return r;
	t0 = lbolt;
	while (!ms_answered( ch)) {
		if (lbolt - t0 > MS_DEAD_TICKS)
			return -1;
		ms_nap();
	}
	ch->c_polls = MS_SPIN;
	return 0;
}

/* c_xact: post, wait, fetch.  A request the Main never answered stays in
 * flight (posting over it could land while the Main reads it) until it is
 * answered late or MS_DEAD_TICKS have passed since it was posted (a Main that
 * restarted takes the flag as it finds it and never serves what was pending). */
static int
ms_kxact( ch, pkt, fetch)
struct ms_chan	*ch;
ms_u8		*pkt;
int		fetch;
{
	int	r;

	if (ch->c_out && !ms_answered( ch)) {
		if (ms_inload || lbolt - ms_posted <= MS_DEAD_TICKS)
			return -1;
		ch->c_out = 0;
		ms_abandoned++;
	}
	if (ms_inload) {
		r = ms_xact_load( ch, pkt, fetch);	/* polled and bounded: no sleep, no clock */
		if (ch->c_out)
			ms_posted = lbolt;
	} else {
		if (ms_post( ch, pkt) != 0)
			return -1;
		ms_posted = lbolt;
		if ((r = ms_wait( ch)) == 0)
			ms_fetch( ch, pkt, fetch);
	}
	if (ch->c_polls > ms_maxpolls)
		ms_maxpolls = ch->c_polls;
	if (r == -2) {
		if (!ms_dead)
			printf( "mistershare: the window at 0x%x does not keep what is written (no Share)\n",
			    MS_WIN_PHYS);
		ms_dead = 1;
		return -1;
	}
	if (r != 0) {
		if (ch->c_out) {
			ms_timeouts++;
			if (!ms_dead)
				printf( "mistershare: the Main does not answer (request %d)\n", (int)ch->c_id);
			ms_dead = 1;
		}
		return -1;
	}
	if (ms_dead)
		printf( "mistershare: the Main answers again\n");
	ms_dead = 0;
	ms_nreq++;
	return 0;
}

static int
ms_errno( x, wrongtype)
int	x, wrongtype;
{
	switch (x) {
	case MS_X_OK:
		return 0;
	case MS_X_NOENT:
	case MS_X_END:
		return ENOENT;
	case MS_X_WRONGTYPE:
		return wrongtype;
	case MS_X_BUSY:
		return EBUSY;
	case MS_X_NAME:
		return ENAMETOOLONG;
	}
	return EIO;
}

/* --- nodes ------------------------------------------------------------------- */

static int
ms_strsame( a, b)
char	*a, *b;
{
	while (*a != 0 && *a == *b) {
		a++;
		b++;
	}
	return *a == *b;
}

static void
ms_setattr( np, a)
struct msnode	*np;
struct ms_attr	*a;
{
	np->n_size = a->a_size;
	np->n_mtime = a->a_mtime;
	np->n_stamp = lbolt;
}

/* The node of path with the attributes in a: the one in the hash, held, or a
 * new one.  Never sleeps between the search and the insert. */
static int
ms_getnode( vfsp, path, a, vpp)
struct vfs	*vfsp;
char		*path;
struct ms_attr	*a;
struct vnode	**vpp;
{
	ms_u32		ino = ms_ino( path);
	struct msnode	*np;
	struct vnode	*vp;

	for (np = ms_hash[ino % MS_NHASH]; np != 0; np = np->n_next)
		if (np->n_ino == ino && ms_strsame( np->n_path, path)
		    && np->n_isdir == a->a_isdir) {
			VN_HOLD( MSTOV( np));
			ms_setattr( np, a);
			*vpp = MSTOV( np);
			return 0;
		}
	np = (struct msnode *)kmem_zalloc( sizeof (struct msnode), KM_NOSLEEP);
	if (np == 0)
		return ENOMEM;
	(void)ms_strlcpy( np->n_path, path, MS_PATH_MAX + 1);
	np->n_ino = ino;
	np->n_isdir = a->a_isdir;
	ms_setattr( np, a);
	vp = MSTOV( np);
	VN_INIT( vp, vfsp, a->a_isdir ? VDIR : VREG, (dev_t)0);
	vp->v_op = &ms_vnodeops;
	vp->v_data = (caddr_t)np;
	vp->v_flag |= VNOMAP;
	np->n_next = ms_hash[ino % MS_NHASH];
	ms_hash[ino % MS_NHASH] = np;
	*vpp = vp;
	return 0;
}

static void
ms_unhash( np)
struct msnode	*np;
{
	struct msnode	**pp;

	for (pp = &ms_hash[np->n_ino % MS_NHASH]; *pp != 0; pp = &(*pp)->n_next)
		if (*pp == np) {
			*pp = np->n_next;
			return;
		}
}

/* --- vnodeops ---------------------------------------------------------------- */

static int
ms_open( vpp, flag, cr)
struct vnode	**vpp;
int		flag;
struct cred	*cr;
{
	if (flag & FWRITE)
		return EROFS;
	return 0;
}

static int
ms_close( vp, flag, count, offset, cr)
struct vnode	*vp;
int		flag, count;
off_t		offset;
struct cred	*cr;
{
	return 0;
}

static int
ms_rdonly()
{
	return EROFS;
}

static int
ms_read( vp, uiop, ioflag, cr)
struct vnode	*vp;
struct uio	*uiop;
int		ioflag;
struct cred	*cr;
{
	struct msnode	*np = VTOMS( vp);
	int		e = 0, n, len, x, retried = 0;

	if (vp->v_type == VDIR)
		return EISDIR;
	if (uiop->uio_offset < 0)
		return EINVAL;
	ms_lock();
	while (uiop->uio_resid > 0 && (ulong)uiop->uio_offset < 0x7FFFFFFF) {
		if (!np->n_hopen) {
			x = ms_op_open( &ms_ch, MS_PKT, np->n_path, &np->n_handle);
			if (x != MS_X_OK) {
				e = ms_errno( x, EISDIR);
				break;
			}
			np->n_hopen = 1;
			np->n_pos = 0;
		}
		len = uiop->uio_resid > MS_DATA_MAX ? MS_DATA_MAX : uiop->uio_resid;
		n = ms_op_read( &ms_ch, MS_PKT, np->n_handle, &np->n_pos,
		    (ms_u32)uiop->uio_offset, len, (ms_u8 *)ms_rbufw);
		if (n == -MS_X_NOENT && !retried) {
			/* the Main forgot the handle (it restarted, or a guest reset
			 * was seen): open the file again, once */
			np->n_hopen = 0;
			retried = 1;
			ms_reopens++;
			continue;
		}
		if (n < 0) {
			e = ms_errno( -n, EIO);
			break;
		}
		if (n == 0)
			break;
		e = uiomove( (caddr_t)ms_rbufw, n, UIO_READ, uiop);
		if (e != 0 || n < len)
			break;
	}
	ms_unlock();
	return e;
}

/* refresh the cached attributes when they are older than MS_ATTR_TICKS; on
 * any failure the cached ones stand */
static void
ms_refresh( np)
struct msnode	*np;
{
	if (lbolt - np->n_stamp <= MS_ATTR_TICKS)
		return;
	ms_lock();
	if (ms_op_stat( &ms_ch, MS_PKT, np->n_path, &ms_attr) == MS_X_OK
	    && ms_attr.a_isdir == np->n_isdir)
		ms_setattr( np, &ms_attr);
	ms_unlock();
}

static int
ms_getattr( vp, vap, flags, cr)
struct vnode	*vp;
struct vattr	*vap;
int		flags;
struct cred	*cr;
{
	struct msnode	*np = VTOMS( vp);

	ms_refresh( np);
	vap->va_type = vp->v_type;
	vap->va_mode = np->n_isdir ? 0755 : 0644;
	vap->va_uid = ms_uid;
	vap->va_gid = ms_gid;
	vap->va_fsid = vp->v_vfsp->vfs_dev;
	vap->va_nodeid = (ino_t)np->n_ino;
	vap->va_nlink = np->n_isdir ? 2 : 1;
	vap->va_size0 = 0;
	vap->va_size = (u_long)np->n_size;
	vap->va_mtime.tv_sec = (time_t)np->n_mtime;
	vap->va_mtime.tv_nsec = 0;
	vap->va_atime = vap->va_mtime;
	vap->va_ctime = vap->va_mtime;
	vap->va_rdev = 0;
	vap->va_blksize = MS_DATA_MAX;
	vap->va_nblocks = (u_long)((np->n_size + 511) / 512);
	vap->va_vcode = 0;
	return 0;
}

static int
ms_access( vp, mode, flags, cr)
struct vnode	*vp;
int		mode, flags;
struct cred	*cr;
{
	int	m = VTOMS( vp)->n_isdir ? 0755 : 0644;

	if (mode & VWRITE)
		return EROFS;
	if (cr->cr_uid == 0)
		return 0;
	if (cr->cr_uid != ms_uid) {
		mode >>= 3;
		if (cr->cr_gid != ms_gid)
			mode >>= 3;
	}
	return (m & mode) == mode ? 0 : EACCES;
}

static int
ms_lookup( dvp, nm, vpp, pnp, flags, rdir, cr)
struct vnode	*dvp;
char		*nm;
struct vnode	**vpp;
struct pathname	*pnp;
int		flags;
struct vnode	*rdir;
struct cred	*cr;
{
	struct msnode	*dnp = VTOMS( dvp);
	int		x, e, n;

	if (dvp->v_type != VDIR)
		return ENOTDIR;
	if (nm[0] == 0 || (nm[0] == '.' && nm[1] == 0)) {
		VN_HOLD( dvp);
		*vpp = dvp;
		return 0;
	}
	ms_lock();
	if (nm[0] == '.' && nm[1] == '.' && nm[2] == 0) {
		if (dvp->v_flag & VROOT) {
			ms_unlock();
			VN_HOLD( dvp);
			*vpp = dvp;
			return 0;
		}
		(void)ms_path_parent( ms_tpath, dnp->n_path);
	} else {
		n = (int)strlen( nm);
		if (ms_path_child( ms_tpath, dnp->n_path, nm, n) < 0) {
			ms_unlock();
			return ENAMETOOLONG;	/* "." and ".." are above; namei sends no '/' */
		}
	}
	x = ms_op_stat( &ms_ch, MS_PKT, ms_tpath, &ms_attr);
	if (x != MS_X_OK) {
		ms_unlock();
		return ms_errno( x, ENOTDIR);
	}
	if (ms_tpath[0] == 0 && ms_rootnp != 0) {	/* ".." back to the root */
		ms_unlock();
		VN_HOLD( MSTOV( ms_rootnp));
		*vpp = MSTOV( ms_rootnp);
		return 0;
	}
	e = ms_getnode( dvp->v_vfsp, ms_tpath, &ms_attr, vpp);
	ms_unlock();
	return e;
}

/* one entry into the uio; -1 when it does not fit */
static int
ms_emit( uiop, ino, off, name, namelen)
struct uio	*uiop;
ms_u32		ino;
off_t		off;
char		*name;
int		namelen;
{
	struct dirent	*dp = (struct dirent *)ms_dbufw;
	int		reclen = ms_reclen( namelen), i;

	if (reclen > uiop->uio_resid)
		return -1;
	bzero( (caddr_t)ms_dbufw, reclen);
	dp->d_ino = (ino_t)ino;
	dp->d_off = off;
	dp->d_reclen = (unsigned short)reclen;
	for (i = 0; i < namelen; i++)
		dp->d_name[i] = name[i];
	return uiomove( (caddr_t)dp, reclen, UIO_READ, uiop);
}

/* The cookie (uio_offset) is the entry index: 0 ".", 1 "..", 2 + i the Main's
 * entry i of a fresh snapshot of the directory (LOCATE + EXAMINE_OBJECT, then
 * EXAMINE_NEXT by index, FREE_LOCK). */
static int
ms_readdir( vp, uiop, cr, eofp)
struct vnode	*vp;
struct uio	*uiop;
struct cred	*cr;
int		*eofp;
{
	struct msnode	*np = VTOMS( vp);
	off_t		off = uiop->uio_offset;
	ms_u32		key, i, ino;
	int		x, r, e = 0, eof = 0, listed = 0;

	if (vp->v_type != VDIR)
		return ENOTDIR;
	if (off < 0)
		return EINVAL;
	ms_lock();
	while (off < 2) {
		if (off == 0)
			r = ms_emit( uiop, np->n_ino, (off_t)1, ".", 1);
		else
			r = ms_emit( uiop, ms_ino( (ms_path_parent( ms_tpath, np->n_path), ms_tpath)),
			    (off_t)2, "..", 2);
		if (r != 0)
			goto out;	/* full (-1) or a fault */
		off++;
	}
	x = ms_op_dir_open( &ms_ch, MS_PKT, np->n_path, &key);
	if (x != MS_X_OK) {
		r = ms_errno( x, ENOTDIR);
		goto out;
	}
	listed = 1;
	for (i = (ms_u32)off - 2;; i++) {
		x = ms_op_dir_entry( &ms_ch, MS_PKT, key, i, &ms_attr);
		if (x == MS_X_END) {
			eof = 1;
			break;
		}
		if (x == MS_X_NOENT) {		/* vanished, or neither file nor dir */
			off = (off_t)(i + 3);
			continue;
		}
		if (x != MS_X_OK) {
			e = EIO;
			break;
		}
		if (ms_path_child( ms_tpath, np->n_path, ms_attr.a_name, ms_attr.a_namelen) >= 0)
			ino = ms_ino( ms_tpath);
		else
			ino = (ms_ino( ms_attr.a_name) ^ np->n_ino) | 3;
		r = ms_emit( uiop, ino, (off_t)(i + 3), ms_attr.a_name, ms_attr.a_namelen);
		if (r == -1)
			break;
		if (r != 0) {
			e = r;
			break;
		}
		off = (off_t)(i + 3);
	}
	(void)ms_op_free( &ms_ch, MS_PKT, key);
	r = 0;
out:
	if (r > 0)
		e = r;
	if (e == 0) {
		uiop->uio_offset = off;
		if (eofp != 0)
			*eofp = eof;
	}
	ms_unlock();
	(void)listed;
	return e;
}

static int
ms_fsync( vp, cr)
struct vnode	*vp;
struct cred	*cr;
{
	return 0;
}

/* the last reference is gone: out of the hash first (a lookup that comes
 * while we wait for the Main makes a new node), give the handle back, free */
static void
ms_inactive( vp, cr)
struct vnode	*vp;
struct cred	*cr;
{
	struct msnode	*np = VTOMS( vp);

	ms_unhash( np);
	if (np == ms_rootnp)
		ms_rootnp = 0;
	if (np->n_hopen) {
		ms_lock();
		(void)ms_op_close( &ms_ch, MS_PKT, np->n_handle);
		ms_unlock();
	}
	kmem_free( (caddr_t)np, sizeof (struct msnode));
}

static int
ms_seek( vp, ooff, noffp)
struct vnode	*vp;
off_t		ooff;
off_t		*noffp;
{
	return *noffp < 0 ? EINVAL : 0;
}

static int
ms_realvp( vp, vpp)
struct vnode	*vp;
struct vnode	**vpp;
{
	*vpp = vp;
	return 0;
}

/* positional, the exact <sys/vnode.h> struct vnodeops order (as cdfs) */
struct vnodeops ms_vnodeops = {
	ms_open,	/*  1 vop_open      */
	ms_close,	/*  2 vop_close     */
	ms_read,	/*  3 vop_read      */
	ms_rdonly,	/*  4 vop_write     */
	fs_nosys,	/*  5 vop_ioctl     */
	fs_setfl,	/*  6 vop_setfl     */
	ms_getattr,	/*  7 vop_getattr   */
	ms_rdonly,	/*  8 vop_setattr   */
	ms_access,	/*  9 vop_access    */
	ms_lookup,	/* 10 vop_lookup    */
	ms_rdonly,	/* 11 vop_create    */
	ms_rdonly,	/* 12 vop_remove    */
	ms_rdonly,	/* 13 vop_link      */
	ms_rdonly,	/* 14 vop_rename    */
	ms_rdonly,	/* 15 vop_mkdir     */
	ms_rdonly,	/* 16 vop_rmdir     */
	ms_readdir,	/* 17 vop_readdir   */
	ms_rdonly,	/* 18 vop_symlink   */
	fs_nosys,	/* 19 vop_readlink  */
	ms_fsync,	/* 20 vop_fsync     */
	ms_inactive,	/* 21 vop_inactive (void) */
	fs_nosys,	/* 22 vop_fid       */
	fs_rwlock,	/* 23 vop_rwlock (void) */
	fs_rwunlock,	/* 24 vop_rwunlock (void) */
	ms_seek,	/* 25 vop_seek      */
	fs_cmp,		/* 26 vop_cmp       */
	fs_frlock,	/* 27 vop_frlock    */
	ms_rdonly,	/* 28 vop_space     */
	ms_realvp,	/* 29 vop_realvp    */
	fs_nosys,	/* 30 vop_getpage   */
	fs_nosys,	/* 31 vop_putpage   */
	fs_nosys,	/* 32 vop_map       */
	fs_nosys,	/* 33 vop_addmap    */
	fs_nosys,	/* 34 vop_delmap    */
	fs_poll,	/* 35 vop_poll      */
	fs_nosys,	/* 36 vop_dump      */
	fs_pathconf	/* 37 vop_pathconf  */
};

/* --- vfsops ------------------------------------------------------------------ */

/* mount -F mshare [-r] SPEC DIR: SPEC is free text (the Share has no
 * device); read-only is required in 0.1; one mount at a time. */
static int
ms_mount( vfsp, mvp, uap, cr)
struct vfs	*vfsp;
struct vnode	*mvp;
struct mounta	*uap;
struct cred	*cr;
{
	struct vnode	*rvp;
	int		x, e;

	if (!suser( cr))
		return EPERM;
	if (mvp->v_type != VDIR)
		return ENOTDIR;
	if (mvp->v_count > 1 || (mvp->v_flag & VROOT))
		return EBUSY;
	if ((uap->flags & MS_RDONLY) == 0)
		return EROFS;
	if (ms_nowin)
		return ENXIO;
	if (ms_vfsp != 0 || ms_ch.c_win == 0)
		return EBUSY;
	if (ms_major == -1) {		/* getudev is process context: not in _load */
		ms_major = getudev();
		if (ms_major == -1)
			ms_major = (int)L_MAXMAJ;
	}
	ms_lock();
	x = ms_op_stat( &ms_ch, MS_PKT, "", &ms_attr);
	if (x != MS_X_OK || !ms_attr.a_isdir) {
		ms_unlock();
		printf( "mistershare: mount: the Share does not answer (%d)\n", x);
		return EIO;
	}
	vfsp->vfs_op = &ms_vfsops;
	vfsp->vfs_data = (caddr_t)0;
	vfsp->vfs_fstype = ms_fstype;
	vfsp->vfs_bsize = MS_DATA_MAX;
	vfsp->vfs_dev = makedevice( ms_major, 0);
	vfsp->vfs_fsid.val[0] = (long)vfsp->vfs_dev;
	vfsp->vfs_fsid.val[1] = (long)ms_fstype;
	vfsp->vfs_bcount = 0;
	vfsp->vfs_flag |= VFS_RDONLY | VFS_NOTRUNC;
	e = ms_getnode( vfsp, "", &ms_attr, &rvp);
	ms_unlock();
	if (e != 0)
		return e;
	rvp->v_flag |= VROOT;
	ms_rootnp = VTOMS( rvp);
	ms_vfsp = vfsp;
	return 0;
}

static int
ms_unmount( vfsp, cr)
struct vfs	*vfsp;
struct cred	*cr;
{
	struct msnode	*np;
	int		h;

	if (!suser( cr))
		return EPERM;
	for (h = 0; h < MS_NHASH; h++)
		for (np = ms_hash[h]; np != 0; np = np->n_next)
			if (np != ms_rootnp || MSTOV( np)->v_count > 1)
				return EBUSY;
	if (ms_rootnp != 0)
		VN_RELE( MSTOV( ms_rootnp));
	ms_vfsp = 0;
	return 0;
}

static int
ms_root( vfsp, vpp)
struct vfs	*vfsp;
struct vnode	**vpp;
{
	if (ms_rootnp == 0)
		return EIO;
	VN_HOLD( MSTOV( ms_rootnp));
	*vpp = MSTOV( ms_rootnp);
	return 0;
}

static int
ms_statvfs( vfsp, sp)
struct vfs	*vfsp;
struct statvfs	*sp;
{
	ms_u32	total = 0, used = 0;
	int	x;

	ms_lock();
	x = ms_op_info( &ms_ch, MS_PKT, &total, &used);
	ms_unlock();
	if (x != MS_X_OK)
		return ms_errno( x, EIO);
	bzero( (caddr_t)sp, sizeof (struct statvfs));
	sp->f_bsize = MS_DATA_MAX;
	sp->f_frsize = 512;
	sp->f_blocks = total;
	sp->f_bfree = used < total ? total - used : 0;
	sp->f_bavail = sp->f_bfree;
	sp->f_fsid = vfsp->vfs_dev;
	(void)ms_strlcpy( sp->f_basetype, MS_FSNAME, FSTYPSZ);
	sp->f_flag = ST_RDONLY | ST_NOTRUNC;
	sp->f_namemax = MS_NAME_MAX;
	(void)ms_strlcpy( sp->f_fstr, "MiSTer Share", 32);
	return 0;
}

static int
ms_sync( vfsp, flag, cr)
struct vfs	*vfsp;
int		flag;
struct cred	*cr;
{
	return 0;
}

static int
ms_vget( vfsp, vpp, fidp)
struct vfs	*vfsp;
struct vnode	**vpp;
struct fid	*fidp;
{
	return EINVAL;
}

static int
ms_mountroot( vfsp, why)
struct vfs	*vfsp;
int		why;
{
	return EINVAL;
}

static int
ms_swapvp( vfsp, vpp, nm)
struct vfs	*vfsp;
struct vnode	**vpp;
char		*nm;
{
	return EINVAL;
}

struct vfsops ms_vfsops = {
	ms_mount,	/* 1 vfs_mount     */
	ms_unmount,	/* 2 vfs_unmount   */
	ms_root,	/* 3 vfs_root      */
	ms_statvfs,	/* 4 vfs_statvfs   */
	ms_sync,	/* 5 vfs_sync      */
	ms_vget,	/* 6 vfs_vget      */
	ms_mountroot,	/* 7 vfs_mountroot */
	ms_swapvp	/* 8 vfs_swapvp    */
};

/* vfs_register's init(row, index): once, in _load (the root pass: so no
 * getudev here, which is process context; the first mount asks for it) */
static int
msinit( vswp, idx)
caddr_t	vswp;
int	idx;
{
	ms_fstype = idx;
	return 0;
}

/* --- _load ------------------------------------------------------------------- */

/* the value of `name=` in the parameter string, or def */
static int
ms_param( params, name, def)
char	*params, *name;
int	def;
{
	char	*p, *q;
	int	v;

	if (params == 0)
		return def;
	for (p = params; *p != 0; p++) {
		if (p != params && p[-1] != ' ')
			continue;
		for (q = name; *q != 0 && *p == *q; p++, q++)
			;
		if (*q == 0 && *p == '=') {
			for (v = 0, p++; *p >= '0' && *p <= '9'; p++)
				v = v * 10 + (*p - '0');
			return v;
		}
		if (*p == 0)
			break;
	}
	return def;
}

/*
 * _load (in the core's root pass for a root-class build, at the first mount
 * for a demand-class one): map the window, register the type, and with
 * probe=1 (the module's default is 0) probe.  0, or ENOMEM (no mapping) /
 * vfs_register's errno.  A Share that does not answer is not an error: the
 * type is registered, a mount says.
 *
 * Before anything touches the window, one byte of it is read with bus errors
 * caught (bprobe, allowed in the root pass: C4-2 sections 2 and 2.1).  The
 * BigMig firmware answers every access there itself, as the Share's DDR page
 * or as open bus (fw vectors.c), so on BigMig this never faults; on other
 * hardware with nothing at $DD4000 it may, and then nothing here or in a
 * mount ever touches the window again.
 */
int
mistershare_load( params)
char	*params;
{
	int	e;

	ms_uid = ms_param( params, "uid", 0);
	ms_gid = ms_param( params, "gid", 0);
	if (bprobe( (caddr_t)MS_WIN_PHYS, -1) != 0) {
		ms_nowin = 1;
		printf( "mistershare: a bus error at 0x%x: no Share window here; mounts are refused\n",
		    MS_WIN_PHYS);
	}
	ms_ch.c_win = (volatile ms_u8 *)dev_kvmap( (ulong)MS_WIN_PHYS, MS_WIN_SIZE, 0x40, 1);
	if (ms_ch.c_win == 0) {
		printf( "mistershare: cannot map the Share window at 0x%x\n", MS_WIN_PHYS);
		return ENOMEM;
	}
	ms_ch.c_xact = ms_kxact;
	ms_ch.c_out = 0;
	ms_ch.c_poll = 0;
	e = vfs_register( MS_FSNAME, msinit, &ms_vfsops, 0L);
	if (e != 0) {
		printf( "mistershare: vfs_register failed (errno %d)\n", e);
		return e;
	}
	printf( "mistershare %s: the MiSTer Share at 0x%x, type %s (read-only)\n", MS_VERSION_STR,
	    MS_WIN_PHYS, MS_FSNAME);
	if (ms_nowin)
		printf( "mistershare: probe: skipped (no window)\n");
	else if (ms_param( params, "probe", 0)) {
		ms_inload = 1;
		ms_ch.c_cost = 0;
		ms_ch.c_budget = MS_LOAD_BUDGET;
		ms_probed = ms_probe( &ms_ch, MS_PKT, (ms_u8 *)ms_rbufw, printf);
		ms_ch.c_budget = 0;		/* process context: bounded by the clock */
		ms_inload = 0;
	}
	return 0;
}

/* no _unload: a filesystem module is pinned (C4-6) */
MOD_MISC_WRAPPER(mistershare, mistershare_load, 0,
		"mistershare 0.1.3: the MiSTer Share (read-only)");
