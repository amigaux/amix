/*
 * bmhd_proto.h -- the bigmigHD doorbell protocol ('BMHD' v1), as the AMIX
 * driver speaks it, and the portable core (bmhd_core.c) that turns sd's SCSI
 * requests into BMHD commands.
 *
 * Copyright (c) 2026 Ruben Aparicio (@raparici), the BigMig project.
 *
 * SPDX-License-Identifier: MPL-2.0 OR MIT
 *
 * Dual-licensed: you may use this file under the terms of the Mozilla Public
 * License, v. 2.0 (https://mozilla.org/MPL/2.0/) or of the MIT License, at
 * your option.  Both texts are in the LICENSE file beside the sources.
 *
 * The protocol is the one bigmigHD.device (AmigaOS) defines in its
 * src/bigmighd.h, struct HDFCommand: 116 bytes, big-endian, one command at a
 * time, no interrupt.  This header does NOT include that file (it needs the
 * AmigaOS headers); it names the same layout by BYTE OFFSET, and a host test
 * compiles bigmighd.h's struct and checks every offset below against it.
 * Bump nothing here without bumping HDF_PROTO_VERSION there.
 *
 * K&R C on purpose: the kernel side is built with gcc 2.7.2.3 -traditional
 * (the amigaux ABI kit), the host test with a modern cc -std=gnu89.  So: no
 * prototypes in definitions, no const, no integer suffixes, no string
 * concatenation, no shifts by 11 (the kit's checker reads those as 2 KiB page
 * arithmetic).  "unsigned long" is 64 bits on the host: every value that
 * leaves this code is masked to 32.
 */
#ifndef _BMHD_PROTO_H
#define _BMHD_PROTO_H

typedef unsigned char	bm_u8;
typedef unsigned long	bm_u32;		/* >= 32 bits; masked where it matters */

/* --- the command block ---------------------------------------------------- */
#define	BMHD_MAGIC		0x424D4844	/* 'BMHD' */
#define	BMHD_VERSION		1
#define	BMHD_CMD_SIZE		116		/* sizeof(struct HDFCommand) */
#define	BMHD_BUSY		0xFFFF		/* hc_Status while in flight; doorbell read */

/* byte offsets into struct HDFCommand (bigmigHD.device src/bigmighd.h) */
#define	BMHD_O_MAGIC		0
#define	BMHD_O_VERSION		4	/* UWORD */
#define	BMHD_O_COMMAND		6	/* UWORD */
#define	BMHD_O_UNIT		8	/* UWORD */
#define	BMHD_O_STATUS		10	/* UWORD, written by the host */
#define	BMHD_O_BLOCK		12
#define	BMHD_O_COUNT		16
#define	BMHD_O_BUFFER		20
#define	BMHD_O_ACTUAL		24
#define	BMHD_O_UNITCOUNT	28
#define	BMHD_O_UNITBLOCKS	32	/* [4] */
#define	BMHD_O_UNITFLAGS	48	/* [4] */
#define	BMHD_O_EXTMAGIC		64
#define	BMHD_O_CDBLOCKS		68	/* [4] */
#define	BMHD_O_CDFLAGS		84	/* [4] */
#define	BMHD_O_CDCHANGE		100	/* [4] */

/* hc_Command */
#define	BMHD_C_IDENTIFY		0
#define	BMHD_C_READ		1
#define	BMHD_C_WRITE		2
#define	BMHD_C_FLUSH		3
#define	BMHD_C_TRACE		5
#define	BMHD_C_EJECT		6

/* hc_Status */
#define	BMHD_E_OK		0
#define	BMHD_E_NOUNIT		1
#define	BMHD_E_RANGE		2
#define	BMHD_E_IO		3
#define	BMHD_E_READONLY		4
#define	BMHD_E_BADBUFFER	5
#define	BMHD_E_PROTOCOL		6
#define	BMHD_E_TIMEOUT		0x100	/* ours: the poll bound tripped (not a host code) */

#define	BMHD_UF_READONLY	1
#define	BMHD_UF_CDROM		2
#define	BMHD_CDBOX_MAGIC	0x424D4344	/* 'BMCD' */

/* units: 0-3 disks (512-byte sectors), 4-7 CD drives (2048-byte blocks).
 * AMIX's SCSI target number IS the bigmigHD unit number, the same number the
 * OSD shows and the AmigaOS driver's io_Unit carries -- which is what lets
 * boot2's RTH1 hint (the AmigaOS unit of the boot partition) name our disk. */
#define	BMHD_DISKS		4
#define	BMHD_CD_BASE		4
#define	BMHD_UNITS		8

/* the doorbell: a longword write of the command block's address anywhere in
 * the board's second megabyte; a longword read there polls (BMHD_BUSY or the
 * status). */
#define	BMHD_DOORBELL_OFF	0x00100000
#define	BMHD_PROD		0x626D0001	/* autocon: (manufacturer << 16) | product */
#define	BMHD_BOARD_ID		0x626D0100	/* kinfo / boot2 RTH1 id of the board */

/* Polls before we call the host gone.  The AmigaOS driver's bound (0.6.x,
 * HDF_POLL_LIMIT): ~8 s at ~1 us a trap, 65x the worst measured round trip. */
#define	BMHD_POLL_LIMIT		0x00800000

/* Buffer rule for a direct transfer: 64-byte aligned start AND length (the
 * DE25's READ rule; it also keeps the firmware's whole-line cache invalidate
 * off our neighbours on the DE10's 32-byte lines), inside a window both the
 * firmware accepts AND where the AMIX kernel's virtual address equals the
 * physical one (DTT0's identity map below 1 GiB, so the firmware's cache
 * handoff by address hits the same bytes).  Anything else is bounced. */
#define	BMHD_ALIGN		64

/* The windows where a buffer may go to the firmware as it is: [lo, hi) pairs
 * of guest physical addresses that (a) the firmware's bigmigHD doorbell accepts
 * and (b) the AMIX k46 kernel reaches at VA = PA (DTT0's identity map below
 * 1 GiB).  bigmighd.c's bmhd_win[] is exactly this list, and so is the host
 * test's, so the test checks the table that ships.
 *   - the DE10's Zorro II fast RAM, 8 MB;
 *   - the BigMig CPU-local RAM at 0x08000000, 128 MiB (since 0.1.1): put into
 *     exec's MemList by the firmware only when that option is on.  While
 *     it is absent nothing hands out an address there (every buffer comes from
 *     the kernel's own bind region, which is then Zorro II), so the pair
 *     changes no decision until the region exists.
 * The firmware's Zorro III RAM (0x40000000) and the ZZ9000's VRAM lie above
 * 1 GiB, where AMIX virtual addresses are not physical ones: left out. */
#define	BMHD_WINDOWS	\
	0x00200000, 0x00A00000,		/* DE10 Zorro II fast RAM */	\
	0x08000000, 0x10000000		/* BigMig CPU-local RAM, absent unless the fw option is on */

/* --- per-unit geometry ---------------------------------------------------- */
struct bmhd_geom {
	bm_u32	nblocks;	/* in bs units; 0 = absent / empty tray */
	bm_u32	bs;		/* 512 or 2048 */
	bm_u32	change;		/* CD: the host's change counter */
	int	present;	/* the unit exists (a CD drive exists empty) */
	int	cd;		/* 1 = CD drive (read-only, removable) */
	int	ro;		/* read-only */
	int	attention;	/* CD: medium changed, report UNIT ATTENTION once */
	bm_u8	skey, sasc, sascq;	/* pending sense, consumed by REQUEST SENSE */
};

/* --- what one SCSI request becomes ------------------------------------------ */
#define	BMHD_P_GOOD	0	/* nothing to transfer: GOOD */
#define	BMHD_P_SYNTH	1	/* answered here: bmhd_synth() wrote the data */
#define	BMHD_P_RW	2	/* block transfer: block, count, write */
#define	BMHD_P_FLUSH	3	/* BMHD_C_FLUSH */
#define	BMHD_P_CHECK	4	/* CHECK CONDITION, sense set in the geometry */
#define	BMHD_P_FAIL	5	/* hard failure (status 0xff, okay FALSE) */

struct bmhd_plan {
	int	kind;
	int	write;
	bm_u32	block;		/* in the unit's bs */
	bm_u32	count;		/* in the unit's bs */
};

/* SCSI opcodes the driver answers (sd/dd and amix-cdfs send these) */
#define	SC_TUR		0x00
#define	SC_REQ_SENSE	0x03
#define	SC_READ_6	0x08
#define	SC_WRITE_6	0x0A
#define	SC_INQUIRY	0x12
#define	SC_MODE_SENSE6	0x1A
#define	SC_START_STOP	0x1B
#define	SC_PREVENT	0x1E
#define	SC_READ_CAP10	0x25
#define	SC_READ_10	0x28
#define	SC_WRITE_10	0x2A
#define	SC_VERIFY_10	0x2F
#define	SC_SYNC_CACHE	0x35
#define	SC_MODE_SENSE10	0x5A

/* bmhd_core.c */
extern void	bmhd_put32();	/* (bm_u8 *p, bm_u32 v) big-endian */
extern void	bmhd_put16();	/* (bm_u8 *p, bm_u32 v) */
extern bm_u32	bmhd_get32();	/* (bm_u8 *p) */
extern bm_u32	bmhd_get16();	/* (bm_u8 *p) */
extern void	bmhd_encode();	/* (bm_u8 *c, cmd, unit, block, count, buffer) */
extern bm_u32	bmhd_status();	/* (bm_u8 *c) */
extern int	bmhd_identify_apply();	/* (bm_u8 *c, struct bmhd_geom g[8], int first) */
extern int	bmhd_direct_ok();	/* (bm_u32 pa, bm_u32 len, bm_u32 *win, int nwin) */
extern void	bmhd_plan();	/* (bm_u8 *cdb, bm_u32 nbyte, struct bmhd_geom *g, struct bmhd_plan *p) */
extern void	bmhd_synth();	/* (bm_u8 *cdb, bm_u32 nbyte, struct bmhd_geom *g, int unit, bm_u8 *data) */

#endif	/* _BMHD_PROTO_H */
