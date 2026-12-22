/*
 * ms_core.c -- the portable half of the AMIX mistershare filesystem: the Share
 * window's flag handshake, the request encoders and answer decoders, the path,
 * date, inode and dirent arithmetic, the load-time probe with its bounds, and
 * the two sums the probe prints (MD5, the System V `sum`).  No kernel call in
 * this file (the probe prints through the function it is given) and no access
 * outside the window pointer it is given, so the host test compiles it
 * unchanged against a simulated Main.
 *
 * Copyright (c) 2026 Ruben Aparicio (@raparici), the BigMig project.
 *
 * SPDX-License-Identifier: MPL-2.0 OR MIT
 *
 * Dual-licensed: you may use this file under the terms of the Mozilla Public
 * License, v. 2.0 (https://mozilla.org/MPL/2.0/) or of the MIT License, at
 * your option.  Both texts are in the LICENSE file beside the sources.
 *
 * The protocol's reference implementations are the BigMig Main
 * (support/bigmig/bigmig_share.cpp) and the BigMig project's AmigaOS handler
 * (MiSTerFileSystem).  This file is written from a description of the
 * protocol, not from their text.  The MD5 is RFC
 * 1321's algorithm, written from the RFC.
 */
#include "ms_proto.h"

#define	M32	0xFFFFFFFF

void
ms_put32( p, v)
ms_u8	*p;
ms_u32	v;
{
	p[0] = (ms_u8)(v >> 24);
	p[1] = (ms_u8)(v >> 16);
	p[2] = (ms_u8)(v >> 8);
	p[3] = (ms_u8)v;
}

ms_u32
ms_get32( p)
ms_u8	*p;
{
	return ((ms_u32)p[0] << 24) | ((ms_u32)p[1] << 16)
	    | ((ms_u32)p[2] << 8) | (ms_u32)p[3];
}

int
ms_sget32( p)
ms_u8	*p;
{
	return (int)(ms_w32)ms_get32( p);	/* two's complement on both sides */
}

/* One 16-bit store whose two bytes land big-endian in memory, on the m68k
 * (where it is a plain move.w) and on the little-endian host alike. */
void
ms_st16( p, v)
volatile ms_u8	*p;
unsigned	v;
{
	union { ms_w16 w; ms_u8 b[2]; } u;

	u.b[0] = (ms_u8)(v >> 8);
	u.b[1] = (ms_u8)v;
	*(volatile ms_w16 *)p = u.w;
}

unsigned
ms_ld16( p)
volatile ms_u8	*p;
{
	union { ms_w16 w; ms_u8 b[2]; } u;

	u.w = *(volatile ms_w16 *)p;
	return ((unsigned)u.b[0] << 8) | u.b[1];
}

/* Copy n bytes (rounded up to whole words) between the window and a packet
 * buffer, one 32-bit access per word: each access to the flag/request page is
 * one trap into the firmware, so words, never bytes.  Both ends 4-aligned. */
void
ms_wcopy( dst, src, n)
volatile ms_u8	*dst;
volatile ms_u8	*src;
int		n;
{
	volatile ms_w32	*d = (volatile ms_w32 *)dst;
	volatile ms_w32	*s = (volatile ms_w32 *)src;
	int		i;

	for (i = 0; i < n; i += 4)
		*d++ = *s++;
}

/* The next request id after `prev`: m = prev + 1, id = ((m + 77) << 8) | (m & 0xFF),
 * 16 bits.  Its low byte always moves by one, so it never equals prev. */
unsigned
ms_next_id( prev)
unsigned	prev;
{
	unsigned	m = (prev + 1) & 0xFFFF;

	return (((m + MS_ID_SALT) << 8) | (m & 0xFF)) & 0xFFFF;
}

/* 1 when a Main would serve the four flag bytes b0..b3 (window +0..+3, in
 * address order): the arm word in bytes 2 and 3, and the id's high byte equal
 * to its low byte plus the salt (SHARE-PROTOCOL.md section 2).  The host test
 * holds this against the Main's own test, for every id. */
int
ms_main_accepts( b0, b1, b2, b3)
unsigned	b0, b1, b2, b3;
{
	if ((b2 & 0xFF) != (MS_FLAG_ARM >> 8) || (b3 & 0xFF) != (MS_FLAG_ARM & 0xFF))
		return 0;
	return (b0 & 0xFF) == ((b1 + MS_ID_SALT) & 0xFF);
}

/* Post the request in pkt (its size in its first word).  -1: one is still in
 * flight, or the packet would reach the doorbell word.  Counts its window
 * accesses in c_cost. */
int
ms_post( ch, pkt)
struct ms_chan	*ch;
ms_u8		*pkt;
{
	ms_u32	sz = ms_get32( pkt + MS_O_SZ);
	unsigned id;

	if (ch->c_out || sz < MS_GEN_SIZE || ((sz + 3) & ~3) > MS_PKT_MAX || sz + 1 > MS_PKT_BUF)
		return -1;
	ms_wcopy( ch->c_win + MS_O_REQ, pkt, (int)sz);
	ms_st16( ch->c_win + MS_O_FLAG + 2, MS_FLAG_ARM);
	id = ms_next_id( ms_ld16( ch->c_win + MS_O_FLAG));
	ms_st16( ch->c_win + MS_O_FLAG, id);
	ch->c_id = (ms_w16)id;
	ch->c_out = 1;
	ch->c_cost += ((sz + 3) >> 2) + 3;
	return 0;
}

/* 1 when the Main has answered the request in flight (it writes the id back
 * into the second word, last of all). */
int
ms_answered( ch)
struct ms_chan	*ch;
{
	if (!ch->c_out)
		return 1;
	ch->c_cost++;
	if (ms_ld16( ch->c_win + MS_O_FLAG + 2) != ch->c_id)
		return 0;
	ch->c_out = 0;
	return 1;
}

void
ms_fetch( ch, pkt, len)
struct ms_chan	*ch;
ms_u8		*pkt;
int		len;
{
	if (len > MS_PKT_BUF)
		len = MS_PKT_BUF;
	ms_wcopy( pkt, ch->c_win + MS_O_REQ, len);
	ch->c_cost += (len + 3) >> 2;
}

/* 1 when the channel has a budget and has used it up */
int
ms_spent( ch)
struct ms_chan	*ch;
{
	return ch->c_budget != 0 && ch->c_cost >= ch->c_budget;
}

/* Wait for the answer by polling, at most `limit` times and never past the
 * budget.  The first poll also reads the id back from +0, which only the guest
 * writes: a window that did not keep it (open bus, no Share there) ends the
 * wait at once.  0 answered, -1 not answered (the request stays in flight),
 * -2 no window (nothing in flight). */
int
ms_poll( ch, limit)
struct ms_chan	*ch;
ms_u32		limit;
{
	ms_u32	n;

	for (n = 0; n < limit && !ms_spent( ch); n++) {
		if (ch->c_poll != 0)
			(*ch->c_poll)( ch);
		if (n == 0 && ch->c_out && ms_ld16( ch->c_win + MS_O_FLAG) != ch->c_id) {
			ch->c_cost++;
			ch->c_out = 0;
			ch->c_nowin = 1;
			ch->c_polls = 0;
			return -2;
		}
		if (ms_answered( ch)) {
			ch->c_polls = n + 1;
			return 0;
		}
	}
	ch->c_polls = n;
	return -1;
}

/* c_xact for _load (the root pass: no sleep, no clock): never posts over an
 * unanswered request or past the budget, polls at most MS_LOAD_POLLS times.
 * 0 answered and fetched, -1 not, -2 no window. */
int
ms_xact_load( ch, pkt, fetch)
struct ms_chan	*ch;
ms_u8		*pkt;
int		fetch;
{
	int	r;

	if (ch->c_out && !ms_answered( ch))
		return -1;
	if (ms_spent( ch) || ms_post( ch, pkt) != 0)
		return -1;
	if ((r = ms_poll( ch, (ms_u32)MS_LOAD_POLLS)) != 0)
		return r;
	ms_fetch( ch, pkt, fetch);
	return 0;
}

/* ":" + path as a length-prefixed name at p; the Main takes a name that starts
 * with ':' from the Share's root whatever the key (SHARE-PROTOCOL.md section 4,
 * the path rules).  Its length. */
static int
ms_bstr_path( p, path)
ms_u8	*p;
char	*path;
{
	int	n = 0;

	p[1] = ':';
	while (path[n] != 0) {
		if (n >= MS_PATH_MAX)
			return -1;
		p[2 + n] = (ms_u8)path[n];
		n++;
	}
	p[0] = (ms_u8)(n + 1);
	return n + 1;
}

static void
ms_head( pkt, sz, type, key)
ms_u8	*pkt;
int	sz;
ms_u32	type, key;
{
	ms_put32( pkt + MS_O_SZ, (ms_u32)sz);
	ms_put32( pkt + MS_O_TYPE, type & M32);
	ms_put32( pkt + MS_O_KEY, key & M32);
}

/* LOCATE_OBJECT (SHARED_LOCK) of a share-relative path.  The size, or -1. */
int
ms_enc_locate( pkt, key, path)
ms_u8	*pkt;
ms_u32	key;
char	*path;
{
	int	n = ms_bstr_path( pkt + MS_O_LOC_NAME, path);

	if (n < 0)
		return -1;
	ms_head( pkt, MS_LOC_SIZE + n, (ms_u32)MS_A_LOCATE_OBJECT, key);
	ms_put32( pkt + MS_O_LOC_MODE, (ms_u32)MS_SHARED_LOCK & M32);
	return MS_LOC_SIZE + n;
}

/* FINDINPUT / FINDUPDATE / FINDOUTPUT of a share-relative path. */
int
ms_enc_find( pkt, type, key, path)
ms_u8	*pkt;
ms_u32	type, key;
char	*path;
{
	int	n = ms_bstr_path( pkt + MS_O_FIND_NAME, path);

	if (n < 0)
		return -1;
	ms_head( pkt, MS_FIND_SIZE + n, type, key);
	return MS_FIND_SIZE + n;
}

/* FREE_LOCK / END / HELLO: sz, type, key. */
int
ms_enc_key( pkt, type, key)
ms_u8	*pkt;
ms_u32	type, key;
{
	ms_head( pkt, MS_GEN_SIZE, type, key);
	return MS_GEN_SIZE;
}

int
ms_enc_examine( pkt, type, key, diskkey)
ms_u8	*pkt;
ms_u32	type, key, diskkey;
{
	ms_head( pkt, MS_EX_REQ_SIZE, type, key);
	ms_put32( pkt + MS_O_EX_DISKKEY, diskkey & M32);
	return MS_EX_REQ_SIZE;
}

/* READ into the window's data page (the Main ignores the address and clamps
 * the length to 0x1000; we never ask for more). */
int
ms_enc_read( pkt, handle, len)
ms_u8	*pkt;
ms_u32	handle, len;
{
	if (len > MS_DATA_MAX)
		len = MS_DATA_MAX;
	ms_head( pkt, MS_RW_SIZE, (ms_u32)MS_A_READ, handle);
	ms_put32( pkt + MS_O_RW_ADDR, (ms_u32)(MS_WIN_PHYS + MS_O_DATA));
	ms_put32( pkt + MS_O_RW_LEN, len);
	return MS_RW_SIZE;
}

int
ms_enc_seek( pkt, handle, pos, mode)
ms_u8	*pkt;
ms_u32	handle, pos;
int	mode;
{
	ms_head( pkt, MS_SEEK_SIZE, (ms_u32)MS_A_SEEK, handle);
	ms_put32( pkt + MS_O_SEEK_POS, pos & M32);
	ms_put32( pkt + MS_O_SEEK_MODE, (ms_u32)mode & M32);
	return MS_SEEK_SIZE;
}

int
ms_enc_info( pkt)
ms_u8	*pkt;
{
	ms_head( pkt, MS_INFO_REQ_SIZE, (ms_u32)MS_A_INFO, (ms_u32)0);
	ms_put32( pkt + 12, (ms_u32)0);
	ms_put32( pkt + 16, (ms_u32)0);
	return MS_INFO_REQ_SIZE;
}

/* 1 = the Main says success; else *errp = its error code. */
int
ms_dec_ok( pkt, errp)
ms_u8	*pkt;
int	*errp;
{
	if (ms_get32( pkt + MS_O_SUCCESS) != 0) {
		*errp = 0;
		return 1;
	}
	*errp = ms_sget32( pkt + MS_O_ERROR);
	if (*errp == 0)
		*errp = MS_ERR_ACTION_NOT_KNOWN;
	return 0;
}

/* Days since 1978-01-01, minutes, ticks (1/50 s) -> Unix seconds. */
ms_u32
ms_unixtime( days, mins, ticks)
ms_u32	days, mins, ticks;
{
	return ((days + MS_EPOCH_DAYS) * 86400 + mins * 60 + ticks / MS_TICKS_PER_SEC) & M32;
}

/* An EXAMINE_OBJECT / EXAMINE_NEXT answer.  -1 when it names an entry type
 * the Main does not send. */
int
ms_dec_examine( pkt, a)
ms_u8		*pkt;
struct ms_attr	*a;
{
	int	type = ms_sget32( pkt + MS_O_EX_TYPE);
	int	n, i;

	if (type == MS_ST_USERDIR)
		a->a_isdir = 1;
	else if (type == MS_ST_FILE)
		a->a_isdir = 0;
	else
		return -1;
	a->a_size = a->a_isdir ? 0 : ms_get32( pkt + MS_O_EX_SIZE);
	a->a_mtime = ms_unixtime( ms_get32( pkt + MS_O_EX_DATE), ms_get32( pkt + MS_O_EX_DATE + 4),
	    ms_get32( pkt + MS_O_EX_DATE + 8));
	a->a_diskkey = ms_get32( pkt + MS_O_EX_DISKKEY);
	n = pkt[MS_O_EX_NAME];
	for (i = 0; i < n && pkt[MS_O_EX_NAME + 1 + i] != 0; i++)
		a->a_name[i] = (char)pkt[MS_O_EX_NAME + 1 + i];
	a->a_name[i] = 0;
	a->a_namelen = i;
	return 0;
}

int
ms_class( err)
int	err;
{
	switch (err) {
	case 0:
		return MS_X_OK;
	case MS_ERR_OBJECT_NOT_FOUND:
	case 204:	/* ERROR_DIR_NOT_FOUND */
		return MS_X_NOENT;
	case MS_ERR_OBJECT_WRONG_TYPE:
		return MS_X_WRONGTYPE;
	case MS_ERR_OBJECT_IN_USE:
		return MS_X_BUSY;
	}
	return MS_X_IO;
}

/* dst = parent "/" name (no leading '/'; "" is the root).  dst holds
 * MS_PATH_MAX + 1.  -1: too long, or a name the Main would not take as one
 * component ("", ".", "..", or one with a '/'). */
int
ms_path_child( dst, parent, name, namelen)
char	*dst, *parent, *name;
int	namelen;
{
	int	n = 0, i;

	if (namelen <= 0 || (name[0] == '.' && (namelen == 1 || (namelen == 2 && name[1] == '.'))))
		return -1;
	for (i = 0; i < namelen; i++)
		if (name[i] == '/' || name[i] == 0)
			return -1;
	while (parent[n] != 0) {
		if (n >= MS_PATH_MAX)
			return -1;
		dst[n] = parent[n];
		n++;
	}
	if (n > 0) {
		if (n + 1 > MS_PATH_MAX)
			return -1;
		dst[n++] = '/';
	}
	if (n + namelen > MS_PATH_MAX)
		return -1;
	for (i = 0; i < namelen; i++)
		dst[n++] = name[i];
	dst[n] = 0;
	return n;
}

/* dst = the parent of path ("" for a top-level name and for the root). */
int
ms_path_parent( dst, path)
char	*dst, *path;
{
	int	n, cut = 0;

	for (n = 0; path[n] != 0 && n < MS_PATH_MAX; n++)
		if (path[n] == '/')
			cut = n;
	for (n = 0; n < cut; n++)
		dst[n] = path[n];
	dst[cut] = 0;
	return cut;
}

/* An inode number from the path: FNV-1a 32; the root is 2, nothing else is
 * below 3. */
ms_u32
ms_ino( path)
char	*path;
{
	ms_u32	h = 2166136261;

	if (path[0] == 0)
		return 2;
	while (*path != 0) {
		h ^= (ms_u8)*path++;
		h = (h * 16777619) & M32;
	}
	if (h < 3)
		h += 3;
	return h;
}

int
ms_reclen( namelen)
int	namelen;
{
	return (MS_DIRENT_HDR + namelen + 1 + 3) & ~3;
}

/* copy at most size - 1 bytes and a NUL (the DDI has no strncpy). */
int
ms_strlcpy( dst, src, size)
char	*dst, *src;
int	size;
{
	int	n = 0;

	if (size <= 0)
		return 0;
	while (src[n] != 0 && n < size - 1) {
		dst[n] = src[n];
		n++;
	}
	dst[n] = 0;
	return n;
}

/* --- the operations: the request sequences the filesystem uses ------------------
 * Each takes the channel (its c_xact posts, waits and fetches) and a packet
 * buffer of MS_PKT_BUF bytes, 4-aligned.  The kernel glue and the host test
 * run the same sequences. */

/* the answer size to fetch for an EXAMINE: the fixed part and the name */
#define	MS_EX_FETCH	(MS_O_EX_NAME + 1 + MS_NAME_MAX)

static int
ms_xact( ch, pkt, fetch)
struct ms_chan	*ch;
ms_u8		*pkt;
int		fetch;
{
	return (*ch->c_xact)( ch, pkt, fetch);
}

/* HELLO: a Main answers success only when its doorbell service is live, and
 * a Main without it 209, "not known" (SHARE-PROTOCOL.md sections 4 and 5).
 * Any other answer did not come from a Main: -2. */
int
ms_op_hello( ch, pkt)
struct ms_chan	*ch;
ms_u8		*pkt;
{
	ms_u32	ok, err;

	ms_enc_key( pkt, (ms_u32)MS_A_MISTER_HELLO, (ms_u32)0);
	if (ms_xact( ch, pkt, MS_GEN_SIZE) != 0)
		return -1;
	ok = ms_get32( pkt + MS_O_SUCCESS);
	err = ms_get32( pkt + MS_O_ERROR);
	if (ok == 1 && err == 0)
		return 1;
	if (ok == 0 && err == MS_ERR_ACTION_NOT_KNOWN)
		return 0;
	return -2;
}

int
ms_op_free( ch, pkt, key)
struct ms_chan	*ch;
ms_u8		*pkt;
ms_u32		key;
{
	ms_enc_key( pkt, (ms_u32)MS_A_FREE_LOCK, key);
	return ms_xact( ch, pkt, MS_GEN_SIZE) != 0 ? MS_X_IO : MS_X_OK;
}

static int
ms_locate( ch, pkt, path, keyp)
struct ms_chan	*ch;
ms_u8		*pkt;
char		*path;
ms_u32		*keyp;
{
	int	err;

	if (ms_enc_locate( pkt, (ms_u32)0, path) < 0)
		return MS_X_NAME;
	if (ms_xact( ch, pkt, MS_GEN_SIZE + 4) != 0)
		return MS_X_IO;
	if (!ms_dec_ok( pkt, &err))
		return ms_class( err);
	*keyp = ms_get32( pkt + MS_O_RES1);
	return MS_X_OK;
}

/* lock + EXAMINE_OBJECT; the lock is kept (*keyp) when the answer is ok */
static int
ms_lock_examine( ch, pkt, path, keyp, a)
struct ms_chan	*ch;
ms_u8		*pkt;
char		*path;
ms_u32		*keyp;
struct ms_attr	*a;
{
	int	x, err;

	if ((x = ms_locate( ch, pkt, path, keyp)) != MS_X_OK)
		return x;
	ms_enc_examine( pkt, (ms_u32)MS_A_EXAMINE_OBJECT, *keyp, (ms_u32)0);
	if (ms_xact( ch, pkt, MS_EX_FETCH) != 0)
		return MS_X_IO;		/* the Main is gone: the lock with it */
	if (!ms_dec_ok( pkt, &err))
		x = ms_class( err);
	else if (ms_dec_examine( pkt, a) != 0)
		x = MS_X_IO;
	if (x != MS_X_OK)
		(void)ms_op_free( ch, pkt, *keyp);
	return x;
}

/* the attributes of a share-relative path: LOCATE, EXAMINE_OBJECT, FREE_LOCK */
int
ms_op_stat( ch, pkt, path, a)
struct ms_chan	*ch;
ms_u8		*pkt;
char		*path;
struct ms_attr	*a;
{
	ms_u32	key;
	int	x;

	if ((x = ms_lock_examine( ch, pkt, path, &key, a)) != MS_X_OK)
		return x;
	return ms_op_free( ch, pkt, key);
}

/* a directory to list: the lock's EXAMINE_OBJECT makes the Main take a
 * snapshot of its entries (SHARE-PROTOCOL.md section 4), which
 * ms_op_dir_entry then reads by index.  The caller frees the lock. */
int
ms_op_dir_open( ch, pkt, path, keyp)
struct ms_chan	*ch;
ms_u8		*pkt;
char		*path;
ms_u32		*keyp;
{
	static struct ms_attr	da;	/* off the (small) kernel stack; callers are serialised */
	struct ms_attr	*a = &da;
	int		x;

	if ((x = ms_lock_examine( ch, pkt, path, keyp, a)) != MS_X_OK)
		return x;
	if (!a->a_isdir) {
		(void)ms_op_free( ch, pkt, *keyp);
		return MS_X_WRONGTYPE;
	}
	return MS_X_OK;
}

/* entry `index` (0-based) of the snapshot: EXAMINE_NEXT with disk_key =
 * 666 + index.  MS_X_END past the last; MS_X_NOENT for an entry that vanished
 * or is neither a file nor a directory (skip it). */
int
ms_op_dir_entry( ch, pkt, key, index, a)
struct ms_chan	*ch;
ms_u8		*pkt;
ms_u32		key, index;
struct ms_attr	*a;
{
	int	err;

	ms_enc_examine( pkt, (ms_u32)MS_A_EXAMINE_NEXT, key, (ms_u32)MS_DISK_KEY0 + index);
	if (ms_xact( ch, pkt, MS_EX_FETCH) != 0)
		return MS_X_IO;
	if (!ms_dec_ok( pkt, &err))
		return err == MS_ERR_NO_MORE_ENTRIES ? MS_X_END : ms_class( err);
	return ms_dec_examine( pkt, a) != 0 ? MS_X_NOENT : MS_X_OK;
}

int
ms_op_open( ch, pkt, path, hp)
struct ms_chan	*ch;
ms_u8		*pkt;
char		*path;
ms_u32		*hp;
{
	int	err;

	if (ms_enc_find( pkt, (ms_u32)MS_A_FINDINPUT, (ms_u32)0, path) < 0)
		return MS_X_NAME;
	if (ms_xact( ch, pkt, MS_GEN_SIZE + 4) != 0)
		return MS_X_IO;
	if (!ms_dec_ok( pkt, &err))
		return ms_class( err);
	*hp = ms_get32( pkt + MS_O_RES1);
	return MS_X_OK;
}

int
ms_op_close( ch, pkt, h)
struct ms_chan	*ch;
ms_u8		*pkt;
ms_u32		h;
{
	ms_enc_key( pkt, (ms_u32)MS_A_END, h);
	return ms_xact( ch, pkt, MS_GEN_SIZE) != 0 ? MS_X_IO : MS_X_OK;
}

/* Up to len (<= 4096) bytes at off into dst (4-aligned, room for len rounded
 * up to 4).  *posp is where the Main's handle stands: a SEEK first when it is
 * not off.  The bytes read (0 at the end), or -MS_X_*. */
int
ms_op_read( ch, pkt, h, posp, off, len, dst)
struct ms_chan	*ch;
ms_u8		*pkt;
ms_u32		h;
ms_u32		*posp;
ms_u32		off;
int		len;
ms_u8		*dst;
{
	int	err;
	ms_u32	got;

	if (len <= 0)
		return 0;
	if (len > MS_DATA_MAX)
		len = MS_DATA_MAX;
	if (*posp != off) {
		ms_enc_seek( pkt, h, off, MS_OFFSET_BEGINNING);
		if (ms_xact( ch, pkt, MS_GEN_SIZE + 4) != 0)
			return -MS_X_IO;
		if (!ms_dec_ok( pkt, &err)) {
			*posp = (ms_u32)0xFFFFFFFF;	/* unknown: seek again next time */
			return err == MS_ERR_SEEK_ERROR ? 0 : -ms_class( err);
		}
		*posp = off;
	}
	ms_enc_read( pkt, h, (ms_u32)len);
	if (ms_xact( ch, pkt, MS_GEN_SIZE + 4) != 0) {
		*posp = (ms_u32)0xFFFFFFFF;
		return -MS_X_IO;
	}
	if (!ms_dec_ok( pkt, &err)) {
		*posp = (ms_u32)0xFFFFFFFF;
		return -ms_class( err);
	}
	got = ms_get32( pkt + MS_O_RES1);
	if (got & 0x80000000)		/* a negative count: the Main's read failed */
		return -MS_X_IO;
	if (got > (ms_u32)len)		/* never more than asked: it sizes our copy */
		got = (ms_u32)len;
	if (got > 0) {
		ms_wcopy( dst, ch->c_win + MS_O_DATA, (int)got);
		ch->c_cost += (got + 3) >> 2;
	}
	*posp = (off + got) & M32;
	return (int)got;
}

int
ms_op_info( ch, pkt, totalp, usedp)
struct ms_chan	*ch;
ms_u8		*pkt;
ms_u32		*totalp, *usedp;
{
	int	err;

	ms_enc_info( pkt);
	if (ms_xact( ch, pkt, MS_INFO_RES_SIZE) != 0)
		return MS_X_IO;
	if (!ms_dec_ok( pkt, &err))
		return ms_class( err);
	*totalp = ms_get32( pkt + MS_O_INFO_TOTAL);
	*usedp = ms_get32( pkt + MS_O_INFO_USED);
	return MS_X_OK;
}

/* --- the load-time probe ----------------------------------------------------------
 * What a bring-up reads off the console even when no shell is reached:
 * HELLO, the Share root's entries, and the size, MD5 and System V sum of
 * MS_PROBE_FILE in the Share's root, read through the same window, sequences
 * and copies a mount uses.  ch->c_xact is ms_xact_load (or the host test's
 * stand-in) and ch->c_budget bounds the whole run: every loop below makes one
 * request per turn at least, and a request past the budget is never posted, so
 * the probe ends after at most c_budget window accesses plus one request
 * (MS_LOAD_POLLS polls for one that is not answered).  pr is printf; buf holds
 * MS_DATA_MAX bytes, 4-aligned. */
static struct ms_attr	ms_pattr;
static struct ms_md5	ms_pmd5;

int
ms_probe( ch, pkt, buf, pr)
struct ms_chan	*ch;
ms_u8		*pkt;
ms_u8		*buf;
int		(*pr)();
{
	struct ms_attr	*a = &ms_pattr;
	char		hex[33];
	ms_u32		key, i, h, pos, total, sum;
	int		x, n, nf = 0, nd = 0;

	(*pr)( "mistershare: probe: HELLO (at most %d polls a request, %d window accesses in all)\n",
	    MS_LOAD_POLLS, MS_LOAD_BUDGET);
	x = ms_op_hello( ch, pkt);
	if (x == -2) {
		(*pr)( "mistershare: probe: the answer is not a Main's: no Share here, probe stopped\n");
		return MS_P_NOTMAIN;
	}
	if (x < 0 && ch->c_nowin) {
		(*pr)( "mistershare: probe: the window at 0x%x does not keep what is written: no Share here, probe stopped\n",
		    MS_WIN_PHYS);
		return MS_P_NOWIN;
	}
	if (x < 0) {
		(*pr)( "mistershare: probe: the Main does not answer (Share offline, gave up after %d polls); a mount retries\n",
		    (int)ch->c_polls);
		return MS_P_SILENT;
	}
	(*pr)( "mistershare: probe: the Main answers, doorbell %s\n", x ? "yes" : "no (window only)");
	x = ms_op_dir_open( ch, pkt, "", &key);
	if (x != MS_X_OK) {
		(*pr)( "mistershare: probe: the root does not list (%d)\n", x);
		goto out;
	}
	for (i = 0; i < MS_PROBE_ENTRIES; i++) {
		x = ms_op_dir_entry( ch, pkt, key, i, a);
		if (x == MS_X_END || (x != MS_X_OK && x != MS_X_NOENT))
			break;
		if (x != MS_X_OK)
			continue;
		if (a->a_isdir)
			nd++;
		else
			nf++;
		if (nd + nf <= MS_PROBE_LIST)
			(*pr)( "mistershare: probe:   %s %d %s\n", a->a_isdir ? "d" : "f", (int)a->a_size, a->a_name);
	}
	(void)ms_op_free( ch, pkt, key);
	(*pr)( "mistershare: probe: root: %d file(s), %d dir(s)%s\n", nf, nd,
	    x == MS_X_END ? "" : " (listing cut short)");

	x = ms_op_stat( ch, pkt, MS_PROBE_FILE, a);
	if (x != MS_X_OK || a->a_isdir) {
		(*pr)( "mistershare: probe: no %s in the Share's root\n", MS_PROBE_FILE);
		goto out;
	}
	if (ms_op_open( ch, pkt, MS_PROBE_FILE, &h) != MS_X_OK) {
		(*pr)( "mistershare: probe: %s does not open\n", MS_PROBE_FILE);
		goto out;
	}
	ms_md5_init( &ms_pmd5);
	sum = 0;
	pos = 0;
	n = 0;
	for (total = 0; total < MS_PROBE_MAX; total += (ms_u32)n) {
		n = ms_op_read( ch, pkt, h, &pos, total, MS_DATA_MAX, buf);
		if (n <= 0)
			break;
		ms_md5_update( &ms_pmd5, buf, n);
		sum = ms_sysv_sum( sum, buf, n);
		ch->c_cost += (ms_u32)n >> 4;	/* the sums' CPU time, in the same unit (rough) */
	}
	(void)ms_op_close( ch, pkt, h);
	ms_md5_final( &ms_pmd5, hex);
	(*pr)( "mistershare: probe: %s %d bytes%s md5 %s sum %d %d\n", MS_PROBE_FILE, (int)total,
	    n < 0 ? " (READ FAILED)" : (total >= MS_PROBE_MAX ? " (first 1 MiB)" : ""), hex,
	    (int)ms_sysv_fold( sum), (int)((total + 511) / 512));
out:
	(*pr)( "mistershare: probe: done, %u window accesses%s\n", (unsigned)ch->c_cost,
	    ms_spent( ch) ? " (the budget is spent: the probe stopped there)" : "");
	return MS_P_DONE;
}

/* --- MD5 (RFC 1321) ---------------------------------------------------------- */
static ms_u32 ms_md5_k[64] = {
	0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee, 0xf57c0faf, 0x4787c62a, 0xa8304613, 0xfd469501,
	0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be, 0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821,
	0xf61e2562, 0xc040b340, 0x265e5a51, 0xe9b6c7aa, 0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
	0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed, 0xa9e3e905, 0xfcefa3f8, 0x676f02d9, 0x8d2a4c8a,
	0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c, 0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70,
	0x289b7ec6, 0xeaa127fa, 0xd4ef3085, 0x04881d05, 0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
	0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039, 0x655b59c3, 0x8f0ccc92, 0xffeff47d, 0x85845dd1,
	0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1, 0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391
};
/* the rotations, by round: a table, so no shift count is a literal */
static ms_u8 ms_md5_r[16] = {
	7, 12, 17, 22, 5, 9, 14, 20, 4, 11, 16, 23, 6, 10, 15, 21
};

static ms_u32
ms_rotl( x, n)
ms_u32	x;
int	n;
{
	x &= M32;
	return ((x << n) | (x >> (32 - n))) & M32;
}

static void
ms_md5_block( m, p)
struct ms_md5	*m;
ms_u8		*p;
{
	ms_u32	w[16], a, b, c, d, f, t;
	int	i, g;

	for (i = 0; i < 16; i++)
		w[i] = (ms_u32)p[4 * i] | ((ms_u32)p[4 * i + 1] << 8)
		    | ((ms_u32)p[4 * i + 2] << 16) | ((ms_u32)p[4 * i + 3] << 24);
	a = m->m_s[0]; b = m->m_s[1]; c = m->m_s[2]; d = m->m_s[3];
	for (i = 0; i < 64; i++) {
		if (i < 16) {
			f = (b & c) | (~b & d);
			g = i;
		} else if (i < 32) {
			f = (d & b) | (~d & c);
			g = (5 * i + 1) & 15;
		} else if (i < 48) {
			f = b ^ c ^ d;
			g = (3 * i + 5) & 15;
		} else {
			f = c ^ (b | (~d & M32));
			g = (7 * i) & 15;
		}
		t = d;
		d = c;
		c = b;
		b = (b + ms_rotl( (a + (f & M32) + ms_md5_k[i] + w[g]) & M32,
		    (int)ms_md5_r[((i >> 4) << 2) | (i & 3)])) & M32;
		a = t;
	}
	m->m_s[0] = (m->m_s[0] + a) & M32;
	m->m_s[1] = (m->m_s[1] + b) & M32;
	m->m_s[2] = (m->m_s[2] + c) & M32;
	m->m_s[3] = (m->m_s[3] + d) & M32;
}

void
ms_md5_init( m)
struct ms_md5	*m;
{
	m->m_s[0] = 0x67452301;
	m->m_s[1] = 0xefcdab89;
	m->m_s[2] = 0x98badcfe;
	m->m_s[3] = 0x10325476;
	m->m_lo = m->m_hi = 0;
}

void
ms_md5_update( m, p, n)
struct ms_md5	*m;
ms_u8		*p;
int		n;
{
	int	have = (int)(m->m_lo & 63);

	m->m_lo = (m->m_lo + (ms_u32)n) & M32;
	if (m->m_lo < (ms_u32)n)
		m->m_hi++;
	while (n > 0) {
		m->m_buf[have++] = *p++;
		n--;
		if (have == 64) {
			ms_md5_block( m, m->m_buf);
			have = 0;
		}
	}
}

/* the digest as 32 lower-case hex digits and a NUL, as md5sum prints it */
void
ms_md5_final( m, hex)
struct ms_md5	*m;
char		*hex;
{
	ms_u8	pad[72];
	ms_u32	lo = m->m_lo, hi = m->m_hi;
	int	n = (int)(lo & 63), i, padn;

	padn = (n < 56) ? 56 - n : 120 - n;
	pad[0] = 0x80;
	for (i = 1; i < padn; i++)
		pad[i] = 0;
	/* the length in bits, little-endian */
	pad[padn + 0] = (ms_u8)(lo << 3);
	pad[padn + 1] = (ms_u8)(lo >> 5);
	pad[padn + 2] = (ms_u8)(lo >> 13);
	pad[padn + 3] = (ms_u8)(lo >> 21);
	pad[padn + 4] = (ms_u8)((lo >> 29) | (hi << 3));
	pad[padn + 5] = (ms_u8)(hi >> 5);
	pad[padn + 6] = (ms_u8)(hi >> 13);
	pad[padn + 7] = (ms_u8)(hi >> 21);
	ms_md5_update( m, pad, padn + 8);
	for (i = 0; i < 16; i++) {
		unsigned v = (unsigned)((m->m_s[i >> 2] >> ((i & 3) * 8)) & 0xFF);

		hex[2 * i] = "0123456789abcdef"[v >> 4];
		hex[2 * i + 1] = "0123456789abcdef"[v & 15];
	}
	hex[32] = 0;
}

/* --- the System V `sum` (AMIX /usr/bin/sum, GNU `sum -s`) ---------------------- */
ms_u32
ms_sysv_sum( s, p, n)
ms_u32	s;
ms_u8	*p;
int	n;
{
	while (n-- > 0)
		s = (s + *p++) & M32;
	return s;
}

unsigned
ms_sysv_fold( s)
ms_u32	s;
{
	ms_u32	r = (s & 0xFFFF) + ((s >> 16) & 0xFFFF);

	return (unsigned)((r & 0xFFFF) + (r >> 16));
}
