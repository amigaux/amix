/*
 * ms_proto.h -- the MiSTer Share protocol as the AMIX mistershare filesystem
 * speaks it (the Share window protocol), and the portable core (ms_core.c) that
 * encodes its requests, decodes its answers and bounds the load-time probe.
 *
 * Copyright (c) 2026 Ruben Aparicio (@raparici), the BigMig project.
 *
 * SPDX-License-Identifier: MPL-2.0 OR MIT
 *
 * Dual-licensed: you may use this file under the terms of the Mozilla Public
 * License, v. 2.0 (https://mozilla.org/MPL/2.0/) or of the MIT License, at
 * your option.  Both texts are in the LICENSE file beside the sources.
 *
 * Our own description of the protocol, written for this module: the values
 * below are the protocol's (offsets, sizes, codes), the names and the text are
 * ours.  Its reference
 * implementation is the BigMig Main (support/bigmig/bigmig_share.cpp, with the
 * packet layout of support/minimig/miminig_fs_messages.h), which this header
 * neither includes nor copies.  A host test reads those two Main files at
 * test time, from a Main checkout, and checks every value here against them.
 *
 * K&R C on purpose, as bmhd_proto.h: the kernel side is built with gcc 2.7.2.3
 * -traditional (the amigaux ABI kit), the host test with a modern cc -std=gnu89.
 * No prototypes in definitions, no const, no integer suffixes, no shifts by 11.
 * "unsigned long" is 64 bits on the host: every value that leaves this code is
 * masked to 32.
 */
#ifndef _MS_PROTO_H
#define _MS_PROTO_H

#define	MS_VERSION_STR		"0.1.3"

/* The filesystem type name: what vfs_register takes, what `mount -F` names and the
 * directory of the mount helper, /usr/lib/fs/<name>/mount.  SVR4's mount(1M) refuses a
 * type of more than MS_FSTYPE_MAX characters ("mount: FSType mistershare exceeds 8
 * characters", the board, 2026-12-19), so 0.1.2 renames it from 0.1.1's "mistershare".
 * The module keeps its name, mistershare.  The host test holds the name to the limit
 * and to the Master's $fs and the helper's FSTYPE (test_ms.c, check 9). */
#define	MS_FSTYPE		"mshare"
#define	MS_FSTYPE_MAX		8

typedef unsigned char	ms_u8;
typedef unsigned long	ms_u32;		/* >= 32 bits; masked where it matters */
typedef unsigned int	ms_w32;		/* exactly 32 bits on m68k and the host: window words */
typedef unsigned short	ms_w16;		/* exactly 16 bits: the flag words */

/* --- the window: 8 KB of guest physical address space (SHARE-PROTOCOL.md section 1) */
#define	MS_WIN_PHYS		0x00DD4000	/* where the guest sees it              */
#define	MS_WIN_SIZE		0x2000		/* its size                             */
#define	MS_O_FLAG		0		/* the handshake: two 16-bit words      */
#define	MS_O_REQ		4		/* a request, then its answer in place  */
#define	MS_O_DATA		0x1000		/* the 4 KB data page                   */
#define	MS_DATA_MAX		0x1000		/* the most one READ moves              */
#define	MS_DB_OFF		0x800		/* the firmware's doorbell word (section 5) */
/* A request or an answer must end below the doorbell word: with EMU68_SHARE_DOORBELL
 * the firmware takes every guest access to window+0x800 as SUBMIT/POLL. */
#define	MS_PKT_MAX		(MS_DB_OFF - MS_O_REQ)	/* 0x7FC */
#define	MS_PKT_BUF		512		/* our packet buffer: the largest answer is 296 */

/* the flag handshake (SHARE-PROTOCOL.md section 2) */
#define	MS_FLAG_ARM		0xA55A		/* written to +2 before a new id goes to +0 */
#define	MS_ID_SALT		77		/* an id's high byte = its low byte + 77    */

/* --- the actions mistershare sends (SHARE-PROTOCOL.md section 4) -------------- */
#define	MS_A_LOCATE_OBJECT	8
#define	MS_A_FREE_LOCK		15
#define	MS_A_EXAMINE_OBJECT	23
#define	MS_A_EXAMINE_NEXT	24
#define	MS_A_INFO		26
#define	MS_A_FINDINPUT		1005
#define	MS_A_END		1007
#define	MS_A_SEEK		1008
#define	MS_A_READ		82		/* the letter R */
#define	MS_A_MISTER_HELLO	0x4D534801	/* the BigMig capability query */

/* --- the error codes an answer carries ---------------------------------------- */
#define	MS_ERR_OBJECT_IN_USE	202
#define	MS_ERR_OBJECT_EXISTS	203
#define	MS_ERR_OBJECT_NOT_FOUND	205
#define	MS_ERR_ACTION_NOT_KNOWN	209
#define	MS_ERR_OBJECT_WRONG_TYPE 212
#define	MS_ERR_SEEK_ERROR	219
#define	MS_ERR_NO_MORE_ENTRIES	232

#define	MS_SHARED_LOCK		-2
#define	MS_OFFSET_BEGINNING	-1
#define	MS_ST_USERDIR		2
#define	MS_ST_FILE		-3
#define	MS_DISK_KEY0		666		/* a directory entry's index counts from here */

/* --- packet offsets, in bytes; every field is a 32-bit BE word but the names
 * (SHARE-PROTOCOL.md section 4 has the table) ---------------------------------- */
#define	MS_O_SZ			0	/* every packet: its length in bytes           */
#define	MS_O_TYPE		4	/* a request: its action                       */
#define	MS_O_SUCCESS		4	/* an answer: nonzero = done                   */
#define	MS_O_KEY		8	/* a request: the lock or file handle          */
#define	MS_O_ERROR		8	/* an answer: the error code                   */
#define	MS_O_RES1		12	/* an answer: its first result word            */
#define	MS_O_LOC_MODE		12	/* LOCATE: the access mode                     */
#define	MS_O_LOC_NAME		16	/* LOCATE: the name, length-prefixed           */
#define	MS_LOC_SIZE		17	/* LOCATE: the length without the name bytes   */
#define	MS_O_FIND_NAME		12	/* FINDINPUT: the name, length-prefixed        */
#define	MS_FIND_SIZE		13	/* FINDINPUT: the length without the name bytes */
#define	MS_O_EX_DISKKEY		12	/* EXAMINE: the entry key, both ways           */
#define	MS_EX_REQ_SIZE		16	/* EXAMINE: the request's length               */
#define	MS_O_EX_TYPE		16	/* EXAMINE answer: directory or file           */
#define	MS_O_EX_SIZE		20	/* EXAMINE answer: the size in bytes           */
#define	MS_O_EX_PROT		24	/* EXAMINE answer: the protection bits         */
#define	MS_O_EX_DATE		28	/* EXAMINE answer: days since 1978, minutes, 1/50 s */
#define	MS_O_EX_NAME		40	/* EXAMINE answer: the name, length-prefixed   */
#define	MS_EX_RES_SIZE		41	/* EXAMINE answer: the length without the name */
#define	MS_O_RW_ADDR		12	/* READ: a buffer address (not used)           */
#define	MS_O_RW_LEN		16	/* READ: how many bytes                        */
#define	MS_RW_SIZE		20	/* READ: the request's length                  */
#define	MS_O_SEEK_POS		12	/* SEEK: the new position                      */
#define	MS_O_SEEK_MODE		16	/* SEEK: from where                            */
#define	MS_SEEK_SIZE		20	/* SEEK: the request's length                  */
#define	MS_GEN_SIZE		12	/* length, action or result, key or error      */
#define	MS_INFO_REQ_SIZE	20	/* INFO: the request's length                  */
#define	MS_O_INFO_TOTAL		12	/* INFO answer: the size, 512-byte units       */
#define	MS_O_INFO_USED		16	/* INFO answer: the used part                  */
#define	MS_INFO_RES_SIZE	24	/* INFO answer: its length                     */

#define	MS_NAME_MAX		255	/* one length byte */
#define	MS_PATH_MAX		254	/* ":" + the share-relative path is one name  */

/* dates: days from 1970-01-01 to 1978-01-01, and ticks per second */
#define	MS_EPOCH_DAYS		2922
#define	MS_TICKS_PER_SEC	50

/* struct dirent: d_ino (4), d_off (4), d_reclen (2), d_name -- the glue checks it */
#define	MS_DIRENT_HDR		10

/* error classes the glue turns into errno */
#define	MS_X_OK			0
#define	MS_X_NOENT		1
#define	MS_X_WRONGTYPE		2
#define	MS_X_BUSY		3
#define	MS_X_IO			4
#define	MS_X_END		5	/* EXAMINE_NEXT: no more entries */
#define	MS_X_NAME		6	/* a name or path the protocol cannot carry */

/* the decoded answer to EXAMINE_OBJECT / EXAMINE_NEXT */
struct ms_attr {
	int	a_isdir;
	ms_u32	a_size;
	ms_u32	a_mtime;		/* Unix seconds */
	ms_u32	a_diskkey;
	int	a_namelen;
	char	a_name[MS_NAME_MAX + 1];
};

/* one channel: the mapped window and the request in flight */
struct ms_chan {
	volatile ms_u8	*c_win;		/* MS_WIN_SIZE bytes, mapped uncached */
	ms_w16		c_id;		/* the id of the last request posted  */
	int		c_out;		/* 1 = posted, not yet answered       */
	int		(*c_xact)();	/* (ch, pkt, fetchlen): post, wait, fetch; 0 = answered */
	ms_u32		c_cost;		/* window accesses so far: each is one firmware trap */
	ms_u32		c_budget;	/* 0, or no post and no poll once c_cost reaches it */
	ms_u32		c_polls;	/* the polls of the last ms_poll                 */
	int		c_nowin;	/* 1: the window did not keep the id we wrote    */
	void		(*c_poll)();	/* (ch) before each poll: 0 in the kernel; the host
					 * test's simulated Main runs from it          */
};

/* --- the load-time bounds.  In the root pass the clock is stopped (amigaux
 * kernel/dlm contract C4-2 section 2), so the bounds count window accesses,
 * each one firmware trap: ~1 us a trap, the figure bmhd_proto.h's
 * BMHD_POLL_LIMIT is sized with. */
#define	MS_LOAD_POLLS		1000000	/* one request: ~1 s; a parked Main answers in 20 ms */
#define	MS_LOAD_BUDGET		4000000	/* the whole probe: ~4 s                       */
#define	MS_PROBE_ENTRIES	256	/* root entries the probe walks at most        */
#define	MS_PROBE_LIST		8	/* of which it names                           */
#define	MS_PROBE_MAX		1048576	/* the probe file: at most 1 MiB summed        */
#define	MS_PROBE_FILE		"mistershare-probe.bin"

/* ms_probe's result */
#define	MS_P_DONE		0	/* the Main answered; the lines say the rest   */
#define	MS_P_SILENT		1	/* no answer to HELLO within MS_LOAD_POLLS     */
#define	MS_P_NOWIN		2	/* the window does not keep what is written    */
#define	MS_P_NOTMAIN		3	/* an answer no Main gives                     */

struct ms_md5 {
	ms_u32	m_s[4];
	ms_u32	m_lo, m_hi;		/* the length in bytes */
	ms_u8	m_buf[64];
};

/* ms_core.c */
extern void	ms_put32();		/* (p, v) */
extern ms_u32	ms_get32();		/* (p) */
extern int	ms_sget32();		/* (p) signed */
extern void	ms_st16();		/* (p, v) one 16-bit store, BE bytes */
extern unsigned	ms_ld16();		/* (p) one 16-bit load, BE bytes */
extern void	ms_wcopy();		/* (dst, src, nbytes) 32-bit words */
extern unsigned	ms_next_id();		/* (prev) */
extern int	ms_main_accepts();	/* (b0, b1, b2, b3) the flag bytes a Main serves */
extern int	ms_post();		/* (ch, pkt) 0 posted, -1 refused */
extern int	ms_answered();		/* (ch) */
extern void	ms_fetch();		/* (ch, pkt, len) */
extern int	ms_enc_locate();	/* (pkt, key, path) */
extern int	ms_enc_find();		/* (pkt, type, key, path) */
extern int	ms_enc_key();		/* (pkt, type, key) */
extern int	ms_enc_examine();	/* (pkt, type, key, diskkey) */
extern int	ms_enc_read();		/* (pkt, handle, len) */
extern int	ms_enc_seek();		/* (pkt, handle, pos, mode) */
extern int	ms_enc_info();		/* (pkt) */
extern int	ms_dec_ok();		/* (pkt, &err) */
extern int	ms_dec_examine();	/* (pkt, attr) */
extern int	ms_class();		/* (err) */
extern ms_u32	ms_unixtime();		/* (days, mins, ticks) */
extern int	ms_path_child();	/* (dst, parent, name, namelen) */
extern int	ms_path_parent();	/* (dst, path) */
extern ms_u32	ms_ino();		/* (path) */
extern int	ms_reclen();		/* (namelen) */
extern int	ms_strlcpy();		/* (dst, src, size) */
extern void	ms_md5_init();		/* (m) */
extern void	ms_md5_update();	/* (m, p, n) */
extern void	ms_md5_final();		/* (m, hex33) */
extern int	ms_spent();		/* (ch) the budget is used up */
extern int	ms_poll();		/* (ch, limit) 0 answered, -1 not (yet), -2 no window */
extern int	ms_xact_load();		/* (ch, pkt, fetchlen) c_xact for _load: polled, bounded */
extern int	ms_probe();		/* (ch, pkt, buf, pr) the load-time probe: MS_P_* */
extern int	ms_op_hello();		/* (ch, pkt) 1 doorbell yes, 0 no, -1 no answer, -2 not a Main */
extern int	ms_op_stat();		/* (ch, pkt, path, attr) MS_X_* */
extern int	ms_op_dir_open();	/* (ch, pkt, path, &key) */
extern int	ms_op_dir_entry();	/* (ch, pkt, key, index, attr) */
extern int	ms_op_free();		/* (ch, pkt, key) */
extern int	ms_op_open();		/* (ch, pkt, path, &handle) */
extern int	ms_op_read();		/* (ch, pkt, handle, &pos, off, len, dst) bytes or -MS_X_* */
extern int	ms_op_close();		/* (ch, pkt, handle) */
extern int	ms_op_info();		/* (ch, pkt, &total, &used) */
extern ms_u32	ms_sysv_sum();		/* (s, p, n) running byte sum */
extern unsigned	ms_sysv_fold();		/* (s) the 16-bit sum `sum` prints */

#endif /* _MS_PROTO_H */
