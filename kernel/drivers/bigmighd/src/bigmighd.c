/*
 * bigmighd.c -- AMIX (Amiga UNIX, amigaux k46 line) root-class disk driver for
 * the BigMig bigmigHD board: the .hdf disks and CD images the MiSTer Main
 * serves, reached through the Emu68-A9 firmware's doorbell.
 *
 * Copyright (c) 2026 Ruben Aparicio (@raparici), the BigMig project.
 *
 * SPDX-License-Identifier: MPL-2.0 OR MIT
 *
 * Dual-licensed: you may use this file under the terms of the Mozilla Public
 * License, v. 2.0 (https://mozilla.org/MPL/2.0/) or of the MIT License, at
 * your option.  Both texts are in the LICENSE file beside the sources.
 *
 * WHAT IT IS
 * ----------
 * A loadable module of class root (amigaux kernel/dlm contracts C4-1, C4-2):
 * the core's root pass loads it before the root filesystem is mounted, _load
 * finds the board (Zorro III AutoConfig 0x626D/0x01), asks the host what is
 * attached (IDENTIFY) and registers the board with sd.  From then on sd hands
 * us SCSI requests (struct sdcom) and we answer them: block READ/WRITE become
 * one BMHD command each, everything else is answered here (bmhd_core.c).
 *
 * The board is the one bigmigHD.device drives under AmigaOS, and the protocol
 * is that driver's: a 116-byte big-endian command block in memory, its
 * physical address written as one longword to the board's second megabyte
 * (the write traps into the firmware: "the doorbell"), then the same address
 * READ until it stops answering 0xFFFF (each read is another trap, about a
 * microsecond).  One command at a time, no interrupt.
 *
 * AMIX target number = bigmigHD unit number: 0-3 the four disk slots (512-byte
 * sectors), 4-7 the four CD drives (2048-byte blocks).  Disk 0 alone is card 0
 * unit 0, so its root slice is /dev/dsk/c0d0s1.  Boot2's root hint (RTH1) names
 * the AmigaOS unit of the partition the strap booted, which is the same number.
 *
 * THE ADDRESSES WE HAND THE FIRMWARE
 * ----------------------------------
 * The firmware reads the command block, and does its cache handoff over the data
 * buffer, BY GUEST ADDRESS, through whatever guest mapping is live (with the guest
 * MMU on, its shadow tables).  So every address we give it is one where the AMIX
 * kernel's virtual address equals the physical one: below 1 GiB, which the k46
 * kernel maps one to one through DTT0 (supervisor).  sd's cp->addr is already a
 * physical address (dd does one vtop per request, as for any amigaux controller),
 * and the command block and the bounce buffer come from dma_alloc, which on k46
 * returns the physical address itself as the pointer (contract C4-5 section 3).
 * A buffer is sent as it is only when it is 64-byte aligned and inside a window
 * listed in bmhd_win (the firmware accepts it there AND VA = PA there); anything
 * else goes through the bounce buffer.
 *
 * Before each doorbell we read one byte of every page the firmware will touch,
 * through that identity alias.  Under the guest MMU this makes sure the shadow
 * holds the translation the firmware's own access will use; on a machine without
 * it the reads cost nothing.  (A firmware that translated these addresses itself
 * would not need it.)
 *
 * WHAT IT DOES NOT DO
 * -------------------
 * No interrupt (the board has none), so root_defer() is not called.  No 68040/060
 * data-cache maintenance: Emu68 has no 68k data cache, and the firmware does the
 * ARM-side handoff for every transfer, which is the only cache in the path.
 */
#include	"sys/types.h"
#include	"sys/errno.h"
#include	"rico.h"
#include	"sd.h"
#include	"sys/moddefs.h"
#include	"sys/amixddi.h"
#include	"bmhd_proto.h"

#define	BMHD_RANK	2		/* C4-1 section 4: class 2 zorro (.moddata rank=zorro) */
#define	BMHD_PAGE	4096		/* k46 NBPP */
#define	BOUNCE_BYTES	32768		/* the AmigaOS driver's bounce size */
#define	CMD_ROOM	128		/* the command block's slot, >= BMHD_CMD_SIZE */
#define	AREA_BYTES	(CMD_ROOM + BOUNCE_BYTES + BMHD_ALIGN)

extern int	autocon();		/* (prod, index, &base, &size) */
extern char	*dev_kvmap();		/* (phys, nbytes, cm, flags) k46 */
extern char	*dma_alloc();		/* (len, &pa) C4-5 section 3 */
extern void	bcopy();
extern int	printf();

/*
 * Where a buffer may go to the firmware as it is: BMHD_WINDOWS (bmhd_proto.h),
 * [lo, hi) pairs of guest physical addresses that (a) the firmware's bigmigHD
 * doorbell accepts and (b) the AMIX kernel reaches at VA = PA.  On the DE10 that
 * is the Zorro II fast RAM (8 MB) and, since 0.1.1, the BigMig CPU-local RAM at
 * 0x08000000-0x0FFFFFFF (128 MiB the firmware lists only when that option is
 * on; then it is also the k46 kernel's bind region).  The firmware also
 * accepts its Zorro III RAM (0x40000000) and the ZZ9000's VRAM, but those lie
 * above 1 GiB, where AMIX virtual addresses are not physical ones (0x40000000
 * is the u-area), so they are left out.  A low RAM region added for AMIX later
 * goes into BMHD_WINDOWS AND into the firmware's window list.
 */
static bm_u32	bmhd_win[] = { BMHD_WINDOWS };
#define	NWIN	((int)(sizeof( bmhd_win) / sizeof( bmhd_win[0]) / 2))

/* state; the names stay readable with /dev/kmem on a running box */
ulong			bmhd_board;	/* the board's physical base (autocon)        */
volatile ulong		*bmhd_bell;	/* the doorbell, mapped (dev_kvmap)            */
bm_u8			*bmhd_cmd;	/* the command block: VA = PA (dma_alloc)      */
ulong			bmhd_cmd_pa;
bm_u8			*bmhd_bounce;	/* 64-aligned, VA = PA                         */
ulong			bmhd_bounce_pa;
struct bmhd_geom	bmhd_geom[BMHD_UNITS];
int			bmhd_dead;	/* the host stopped answering: refuse all I/O  */
int			bmhd_busy;	/* a command is between doorbell and status    */

ulong	bmhd_rings;		/* doorbells rung                                */
ulong	bmhd_direct_n;		/* transfers handed over as they were           */
ulong	bmhd_bounce_n;		/* transfers bounced                             */
ulong	bmhd_timeouts;		/* poll bound tripped (the host is gone)         */
ulong	bmhd_herr_n;		/* commands the host answered with an error      */
ulong	bmhd_last_herr;		/* the last such status                          */
ulong	bmhd_maxpolls;		/* the longest wait, in polls                    */
ulong	bmhd_pagecross_n;	/* requests whose buffer crosses a page (counted, as z3660scsi does) */
ulong	bmhd_nested_n;		/* a command asked for while one was in flight (must stay 0) */
ulong	bmhd_halted;		/* the halt pass ran                             */

/*
 * Read one byte per page of [pa, pa + len) through the identity alias (see the
 * top of the file: it puts the translation the firmware will use in place).
 */
static void
bmhd_touch( pa, len)
ulong	pa, len;
{
	ulong	p, end;
	volatile bm_u8	*b;

	if (len == 0)
		return;
	end = pa + len;
	for (p = pa & ~(ulong)(BMHD_PAGE - 1); p < end; p += BMHD_PAGE) {
		b = (volatile bm_u8 *)(p < pa ? pa : p);
		(void)*b;
	}
}

/*
 * One command: fill the block, ring, poll.  Returns the host's status, or
 * BMHD_E_TIMEOUT (and the board is then dead for good: the host may still
 * write into a buffer we would otherwise reuse, which is a corruption, not an
 * error -- the AmigaOS driver's measured lesson).  Callers hold the
 * transaction bracket (spl6), or run at level 7 in _load.
 */
static bm_u32
bmhd_ring( cmd, unit, block, count, buf, len)
bm_u32	cmd, unit, block, count, buf, len;
{
	ulong	spins, st;

	if (bmhd_dead)
		return BMHD_E_TIMEOUT;
	if (bmhd_busy) {
		bmhd_nested_n++;	/* never: the bracket serialises us */
		return BMHD_E_PROTOCOL;
	}
	bmhd_busy = 1;
	bmhd_encode( bmhd_cmd, cmd, unit, block, count, buf);
	bmhd_touch( bmhd_cmd_pa, (ulong)BMHD_CMD_SIZE);
	bmhd_touch( (ulong)buf, (ulong)len);
	bmhd_rings++;
	*bmhd_bell = bmhd_cmd_pa;		/* the trap: the firmware takes the command */
	spins = 0;
	while ((st = (*bmhd_bell & 0xFFFF)) == BMHD_BUSY) {
		if (++spins > BMHD_POLL_LIMIT) {
			bmhd_timeouts++;
			bmhd_dead = 1;
			bmhd_busy = 0;
			printf( "bigmighd: the host did not answer command %d on unit %d; disk I/O stopped\n",
				(int)cmd, (int)unit);
			return BMHD_E_TIMEOUT;
		}
	}
	if (spins > bmhd_maxpolls)
		bmhd_maxpolls = spins;
	bmhd_busy = 0;
	if (st != BMHD_E_OK) {
		bmhd_herr_n++;
		bmhd_last_herr = st;
	}
	return st;
}

/*
 * A block transfer of count units of the unit's size at physical pa.  Direct
 * when bmhd_direct_ok() allows, else through the bounce buffer, one doorbell per
 * bounce-full.  pa is dereferenced through the identity alias for the copies, as
 * every amigaux controller does with sd's addresses.
 */
static bm_u32
bmhd_xfer( unit, write, block, count, pa)
int	unit, write;
bm_u32	block, count, pa;
{
	struct bmhd_geom	*g = &bmhd_geom[unit];
	bm_u32	len, per, n, nb, e, cmd;

	cmd = write ? BMHD_C_WRITE : BMHD_C_READ;
	len = count * g->bs;
	if ((pa & (BMHD_PAGE - 1)) + len > BMHD_PAGE)
		bmhd_pagecross_n++;
	if (bmhd_direct_ok( pa, len, bmhd_win, NWIN)) {
		bmhd_direct_n++;
		return bmhd_ring( cmd, (bm_u32)unit, block, count, pa, len);
	}
	bmhd_bounce_n++;
	per = BOUNCE_BYTES / g->bs;
	while (count > 0) {
		n = count < per ? count : per;
		nb = n * g->bs;
		if (write)
			bcopy( (caddr_t)pa, (caddr_t)bmhd_bounce, (int)nb);
		e = bmhd_ring( cmd, (bm_u32)unit, block, n, (bm_u32)bmhd_bounce_pa, nb);
		if (e != BMHD_E_OK)
			return e;
		if (!write)
			bcopy( (caddr_t)bmhd_bounce, (caddr_t)pa, (int)nb);
		pa += nb;
		block += n;
		count -= n;
	}
	return BMHD_E_OK;
}

/*
 * Completion.  Every command is finished before bigmighdqueue() returns, so the
 * completion is delivered there, in the caller's context (a caller's sdcom can
 * live on its kernel stack: amix-cdfs).  dd's completion issues the next request
 * from inside cp->intr(), which would recurse once per request; a small FIFO and
 * a "delivering" flag turn that recursion into a loop.  The technique is
 * amigaux z3660scsi's (its z3660_complete()), written again here.
 */
#define	BMHD_CQ		32		/* power of two */
static struct sdcom	*bmhd_cq[BMHD_CQ];
static int		bmhd_cq_head, bmhd_cq_tail, bmhd_delivering;
ulong			bmhd_cq_overflow;	/* must stay 0 */

static void
bmhd_complete( cp)
struct sdcom	*cp;
{
	struct sdcom	*p;
	int		s, nt;

	s = spl6();
	nt = (bmhd_cq_tail + 1) & (BMHD_CQ - 1);
	if (nt == bmhd_cq_head) {
		bmhd_cq_overflow++;
		splx( s);
		return;
	}
	bmhd_cq[bmhd_cq_tail] = cp;
	bmhd_cq_tail = nt;
	if (bmhd_delivering) {
		splx( s);
		return;
	}
	bmhd_delivering = 1;
	while (bmhd_cq_head != bmhd_cq_tail) {
		p = bmhd_cq[bmhd_cq_head];
		bmhd_cq_head = (bmhd_cq_head + 1) & (BMHD_CQ - 1);
		splx( s);
		(*p->intr)( p);
		s = spl6();
	}
	bmhd_delivering = 0;
	splx( s);
}

/*
 * sd's queue function: queuefn(c, cp).  The whole transaction -- the refresh,
 * the doorbell and its poll -- runs inside one spl6 bracket (level 4), so a
 * clock callout cannot start a second command while one is in flight: the
 * firmware takes one at a time and drops the first if a second arrives.
 */
bool
bigmighdqueue( c, cp)
int		c;
struct sdcom	*cp;
{
	struct bmhd_plan	p;
	struct bmhd_geom	*g;
	bm_u8	*data;
	bm_u32	e;
	int	s, unit, op;

	s = spl6();
	unit = (int)cp->unit;
	data = (bm_u8 *)cp->addr;
	op = cp->cdb[0];
	cp->status = 0;
	cp->okay = TRUE;

	if (bmhd_dead || unit < 0 || unit >= BMHD_UNITS) {
		cp->status = 0xff;
		cp->okay = FALSE;
		goto done;
	}
	g = &bmhd_geom[unit];

	/* a CD drive's tray is the host's: ask again when sd checks the medium */
	if (g->present && g->cd && (op == SC_TUR || op == SC_READ_CAP10)) {
		if (bmhd_ring( (bm_u32)BMHD_C_IDENTIFY, (bm_u32)unit, (bm_u32)0, (bm_u32)0,
		    (bm_u32)0, (bm_u32)0) == BMHD_E_OK)
			(void)bmhd_identify_apply( bmhd_cmd, bmhd_geom, 0);
	}

	bmhd_plan( cp->cdb, (bm_u32)cp->nbyte, g, &p);
	switch (p.kind) {
	case BMHD_P_GOOD:
		break;
	case BMHD_P_SYNTH:
		bmhd_synth( cp->cdb, (bm_u32)cp->nbyte, g, unit, data);
		break;
	case BMHD_P_CHECK:
		cp->status = 0x02;		/* CHECK CONDITION: dd asks REQUEST SENSE */
		break;
	case BMHD_P_FLUSH:
		e = bmhd_ring( (bm_u32)BMHD_C_FLUSH, (bm_u32)unit, (bm_u32)0, (bm_u32)0,
		    (bm_u32)0, (bm_u32)0);
		if (e != BMHD_E_OK) {
			cp->status = 0xff;
			cp->okay = FALSE;
		}
		break;
	case BMHD_P_RW:
		e = bmhd_xfer( unit, p.write, p.block, p.count, (bm_u32)data);
		if (e != BMHD_E_OK) {
			cp->status = 0xff;
			cp->okay = FALSE;
		}
		break;
	default:
		cp->status = 0xff;
		cp->okay = FALSE;
		break;
	}
done:
	splx( s);
	bmhd_complete( cp);
	(void)c;
	return TRUE;
}

/*
 * _load, in the core's root pass: process 0, level 7, the clock stopped (C4-2
 * section 2).  Polled throughout, no sleep, no timeout; the only allocation is
 * dma_alloc (never sleeps; the A4091 module takes its area the same way).
 * 0 linked; ENXIO no board (silent) or the host answers nothing usable;
 * ENOMEM no mapping or memory; or sd_register()'s errno.
 */
int
bigmighd_load( params)
char	*params;
{
	long	base, size;
	ulong	pa, va, u;
	char	*area;
	int	e, n;

	if (!autocon( BMHD_PROD, 0, &base, &size))
		return ENXIO;
	bmhd_board = (ulong)base;

	bmhd_bell = (volatile ulong *)dev_kvmap( (ulong)base + BMHD_DOORBELL_OFF,
	    BMHD_PAGE, 0x40, 1);
	if (bmhd_bell == 0) {
		printf( "bigmighd: cannot map the doorbell at 0x%x\n",
			(int)((ulong)base + BMHD_DOORBELL_OFF));
		return ENOMEM;
	}

	area = dma_alloc( (ulong)AREA_BYTES, &pa);
	if (area == 0) {
		printf( "bigmighd: no memory for the command block\n");
		return ENOMEM;
	}
	va = (ulong)area;
	/* the firmware needs VA = PA (top of file), and a window it accepts */
	pa = (pa + BMHD_ALIGN - 1) & ~(ulong)(BMHD_ALIGN - 1);
	va = (va + BMHD_ALIGN - 1) & ~(ulong)(BMHD_ALIGN - 1);
	if (va != pa || !bmhd_direct_ok( (bm_u32)pa, (bm_u32)(CMD_ROOM + BOUNCE_BYTES),
	    bmhd_win, NWIN)) {
		printf( "bigmighd: the command area at 0x%x (pa 0x%x) is outside the board's reach\n",
			(int)va, (int)pa);
		return ENOMEM;
	}
	bmhd_cmd = (bm_u8 *)va;
	bmhd_cmd_pa = pa;
	bmhd_bounce = (bm_u8 *)(va + CMD_ROOM);
	bmhd_bounce_pa = pa + CMD_ROOM;

	e = (int)bmhd_ring( (bm_u32)BMHD_C_IDENTIFY, (bm_u32)0, (bm_u32)0, (bm_u32)0,
	    (bm_u32)0, (bm_u32)0);
	if (e != BMHD_E_OK) {
		printf( "bigmighd: board at 0x%x: IDENTIFY answered %d\n", (int)base, e);
		return ENXIO;
	}
	n = bmhd_identify_apply( bmhd_cmd, bmhd_geom, 1);
	printf( "bigmighd: board at 0x%x, %d unit(s)", (int)base, n);
	for (u = 0; u < BMHD_DISKS; u++)
		if (bmhd_geom[u].present)
			printf( ", disk %d %d MB%s", (int)u,
				(int)(bmhd_geom[u].nblocks / 2048),
				bmhd_geom[u].ro ? " ro" : "");
	if (bmhd_geom[BMHD_CD_BASE].present)
		printf( ", CD drives 4-7");
	printf( "\n");

	e = sd_register( bigmighdqueue, 0, (char *)base, "bigmigHD", BMHD_RANK);
	if (e) {
		printf( "bigmighd: sd_register failed (errno %d)\n", e);
		return e;
	}
	(void)params;
	(void)size;
	return 0;
}

/*
 * _halt (C4-2 section 5): nothing is ever in flight between requests -- every
 * command completes inside bigmighdqueue() -- so there is nothing to stop.
 */
void
bigmighd_halt()
{
	bmhd_halted++;
}

/* no _unload: unload=never, a root-class module is pinned (C4-2 section 1) */
MOD_HDRV_WRAPPER(bigmighd, bigmighd_load, 0, bigmighd_halt,
		"bigmigHD (BigMig doorbell disk)");
