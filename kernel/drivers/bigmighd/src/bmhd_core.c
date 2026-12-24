/*
 * bmhd_core.c -- the portable half of the AMIX bigmighd driver: encode a BMHD
 * command block, read an IDENTIFY reply, decide what a SCSI request from sd
 * becomes, and answer the requests the disk never sees (INQUIRY, READ
 * CAPACITY, MODE SENSE, REQUEST SENSE).  No kernel call and no board access in
 * this file, so a host test compiles it unchanged.
 *
 * Copyright (c) 2026 Ruben Aparicio (@raparici), the BigMig project.
 *
 * SPDX-License-Identifier: MPL-2.0 OR MIT
 *
 * Dual-licensed: you may use this file under the terms of the Mozilla Public
 * License, v. 2.0 (https://mozilla.org/MPL/2.0/) or of the MIT License, at
 * your option.  Both texts are in the LICENSE file beside the sources.
 *
 * The SCSI side follows the answers amigaux's z3660scsi driver gives the same
 * sd/dd layer (amigaux/amix kernel/drivers/z3660scsi, MIT, Jussi Alanaara and
 * contributors): the same opcode set, the same MODE SENSE shape, the same
 * refusals (a READ/WRITE whose LBA + count passes the end, or that asks for more
 * than the caller's buffer holds, fails before any transfer; a CD write gets
 * DATA PROTECT).  It is our own code, written against that behaviour, so that
 * dd sees a controller it already knows how to talk to.
 */
#include "bmhd_proto.h"

#define	M32	0xFFFFFFFF

void
bmhd_put32( p, v)
bm_u8	*p;
bm_u32	v;
{
	p[0] = (bm_u8)(v >> 24);
	p[1] = (bm_u8)(v >> 16);
	p[2] = (bm_u8)(v >> 8);
	p[3] = (bm_u8)v;
}

void
bmhd_put16( p, v)
bm_u8	*p;
bm_u32	v;
{
	p[0] = (bm_u8)(v >> 8);
	p[1] = (bm_u8)v;
}

bm_u32
bmhd_get32( p)
bm_u8	*p;
{
	return ((bm_u32)p[0] << 24) | ((bm_u32)p[1] << 16)
	     | ((bm_u32)p[2] << 8) | (bm_u32)p[3];
}

bm_u32
bmhd_get16( p)
bm_u8	*p;
{
	return ((bm_u32)p[0] << 8) | (bm_u32)p[1];
}

/*
 * Fill a command block for one command.  Every byte of the 116 is written:
 * the reply fields are zeroed, so a stale IDENTIFY reply can never be read as
 * a fresh one, and hc_Status starts BUSY as the AmigaOS driver seeds it.
 */
void
bmhd_encode( c, cmd, unit, block, count, buffer)
bm_u8	*c;
bm_u32	cmd, unit, block, count, buffer;
{
	int	i;

	for (i = 0; i < BMHD_CMD_SIZE; i++)
		c[i] = 0;
	bmhd_put32( c + BMHD_O_MAGIC, (bm_u32)BMHD_MAGIC);
	bmhd_put16( c + BMHD_O_VERSION, (bm_u32)BMHD_VERSION);
	bmhd_put16( c + BMHD_O_COMMAND, cmd);
	bmhd_put16( c + BMHD_O_UNIT, unit);
	bmhd_put16( c + BMHD_O_STATUS, (bm_u32)BMHD_BUSY);
	bmhd_put32( c + BMHD_O_BLOCK, block & M32);
	bmhd_put32( c + BMHD_O_COUNT, count & M32);
	bmhd_put32( c + BMHD_O_BUFFER, buffer & M32);
}

bm_u32
bmhd_status( c)
bm_u8	*c;
{
	return bmhd_get16( c + BMHD_O_STATUS);
}

/*
 * Take an IDENTIFY reply into the geometry table.  Units 0-3 are the disk
 * slots: present when the host reports blocks.  A disk slot flagged CDROM is
 * left absent on purpose: the firmware sizes its cache handoff by unit number
 * (units below 4 in 512-byte sectors), so a 2048-byte medium there would be
 * maintained over a quarter of its buffer.  Units 4-7 are the four permanent CD
 * drives, present whenever the host has the CD extension ('BMCD'), empty or
 * not.  first = 1 at attach; afterwards a moved change counter raises UNIT
 * ATTENTION once on that drive.  Returns the number of units present.
 */
int
bmhd_identify_apply( c, g, first)
bm_u8			*c;
struct bmhd_geom	*g;
int			first;
{
	int	u, n;
	bm_u32	nb, fl, ch;

	n = 0;
	for (u = 0; u < BMHD_DISKS; u++) {
		nb = bmhd_get32( c + BMHD_O_UNITBLOCKS + 4 * u);
		fl = bmhd_get32( c + BMHD_O_UNITFLAGS + 4 * u);
		g[u].bs = 512;
		g[u].cd = 0;
		g[u].change = 0;
		g[u].attention = 0;
		g[u].ro = (fl & BMHD_UF_READONLY) ? 1 : 0;
		if (nb != 0 && (fl & BMHD_UF_CDROM) == 0) {
			g[u].present = 1;
			g[u].nblocks = nb;
			n++;
		} else {
			g[u].present = 0;
			g[u].nblocks = 0;
		}
	}
	if (bmhd_get32( c + BMHD_O_EXTMAGIC) != (bm_u32)BMHD_CDBOX_MAGIC) {
		for (u = BMHD_CD_BASE; u < BMHD_UNITS; u++) {
			g[u].present = 0;
			g[u].nblocks = 0;
			g[u].bs = 2048;
			g[u].cd = 1;
			g[u].ro = 1;
		}
		return n;
	}
	for (u = 0; u < BMHD_UNITS - BMHD_CD_BASE; u++) {
		struct bmhd_geom	*d = &g[BMHD_CD_BASE + u];

		nb = bmhd_get32( c + BMHD_O_CDBLOCKS + 4 * u);
		ch = bmhd_get32( c + BMHD_O_CDCHANGE + 4 * u);
		if (!first && d->present && ch != d->change)
			d->attention = 1;
		d->present = 1;
		d->cd = 1;
		d->ro = 1;
		d->bs = 2048;
		d->nblocks = nb;
		d->change = ch;
		n++;
	}
	return n;
}

/*
 * May [pa, pa + len) be handed to the firmware as it is?  win holds nwin
 * [lo, hi) pairs.  Start and length 64-byte aligned, no wrap, whole range in
 * one window.
 */
int
bmhd_direct_ok( pa, len, win, nwin)
bm_u32	pa, len;
bm_u32	*win;
int	nwin;
{
	bm_u32	end;
	int	i;

	pa &= M32;
	len &= M32;
	if (len == 0 || ((pa | len) & (BMHD_ALIGN - 1)) != 0)
		return 0;
	end = (pa + len) & M32;
	if (end < pa)
		return 0;
	for (i = 0; i < nwin; i++)
		if (pa >= win[2 * i] && end <= win[2 * i + 1])
			return 1;
	return 0;
}

static void
sense( g, k, a, q)
struct bmhd_geom	*g;
int			k, a, q;
{
	g->skey = (bm_u8)k;
	g->sasc = (bm_u8)a;
	g->sascq = (bm_u8)q;
}

/*
 * What does this request become?  g is the unit's geometry (absent units
 * included); nbyte the caller's buffer.  Sense for a CHECK goes into g.
 */
void
bmhd_plan( cdb, nbyte, g, p)
bm_u8			*cdb;
bm_u32			nbyte;
struct bmhd_geom	*g;
struct bmhd_plan	*p;
{
	bm_u32	block, count, nb;
	int	op;

	op = cdb[0];
	p->kind = BMHD_P_FAIL;
	p->write = 0;
	p->block = 0;
	p->count = 0;

	if (!g->present) {
		/* no drive behind this target: INQUIRY says so (peripheral
		 * qualifier 3), everything else fails as with no device */
		if (op == SC_INQUIRY || op == SC_REQ_SENSE)
			p->kind = BMHD_P_SYNTH;
		return;
	}

	switch (op) {
	case SC_TUR:
		if (g->cd && g->attention) {
			g->attention = 0;
			sense( g, 0x06, 0x28, 0x00);	/* medium may have changed */
			p->kind = BMHD_P_CHECK;
		} else if (g->cd && g->nblocks == 0) {
			sense( g, 0x02, 0x3A, 0x00);	/* medium not present */
			p->kind = BMHD_P_CHECK;
		} else
			p->kind = BMHD_P_GOOD;
		return;

	case SC_READ_CAP10:
		if (g->nblocks == 0) {
			sense( g, 0x02, 0x3A, 0x00);
			p->kind = BMHD_P_CHECK;
			return;
		}
		p->kind = BMHD_P_SYNTH;
		return;

	case SC_REQ_SENSE:
	case SC_INQUIRY:
	case SC_MODE_SENSE6:
		p->kind = BMHD_P_SYNTH;
		return;

	case SC_MODE_SENSE10:
		/* the CD form only, as z3660scsi; a disk never needed it */
		p->kind = g->cd ? BMHD_P_SYNTH : BMHD_P_FAIL;
		return;

	case SC_START_STOP:
	case SC_PREVENT:
	case SC_VERIFY_10:
		p->kind = BMHD_P_GOOD;
		return;

	case SC_SYNC_CACHE:
		p->kind = (g->cd || g->ro) ? BMHD_P_GOOD : BMHD_P_FLUSH;
		return;

	case SC_WRITE_6:
		p->write = 1;
		/* fall through */
	case SC_READ_6:
		block = ((bm_u32)(cdb[1] & 0x1F) << 16) | ((bm_u32)cdb[2] << 8) | cdb[3];
		count = cdb[4];
		if (count == 0)
			count = 256;
		break;

	case SC_WRITE_10:
		p->write = 1;
		/* fall through */
	case SC_READ_10:
		block = bmhd_get32( cdb + 2);
		count = bmhd_get16( cdb + 7);
		if (count == 0) {
			p->kind = BMHD_P_GOOD;		/* a zero-length transfer */
			p->write = 0;
			return;
		}
		break;

	default:
		return;					/* BMHD_P_FAIL */
	}

	/* READ / WRITE */
	if (p->write && (g->cd || g->ro)) {
		sense( g, 0x07, 0x27, 0x00);		/* DATA PROTECT, write protected */
		p->kind = BMHD_P_CHECK;
		p->write = 0;
		return;
	}
	nb = g->nblocks;
	if (nb == 0) {
		if (g->cd) {
			sense( g, 0x02, 0x3A, 0x00);
			p->kind = BMHD_P_CHECK;
		}
		p->write = 0;
		return;
	}
	/* never form block + count: a 32-bit LBA near the top would wrap */
	if (block >= nb || count > nb - block) {
		p->write = 0;
		return;					/* BMHD_P_FAIL */
	}
	/* never transfer more than the caller's buffer holds: dd counts a CD in
	 * 512-byte units (z3660scsi's ZS-04), so its 2048-byte READ would
	 * overrun by four */
	if (count > nbyte / g->bs) {
		p->write = 0;
		return;					/* BMHD_P_FAIL */
	}
	p->kind = BMHD_P_RW;
	p->block = block;
	p->count = count;
}

static void
setb( d, nbyte, i, v)
bm_u8	*d;
bm_u32	nbyte;
int	i, v;
{
	if ((bm_u32)i < nbyte)
		d[i] = (bm_u8)v;
}

static void
sets( d, nbyte, at, s, n)
bm_u8	*d;
bm_u32	nbyte;
int	at, n;
char	*s;
{
	int	i;

	for (i = 0; i < n; i++)
		setb( d, nbyte, at + i, s[i]);
}

static void
put32n( d, nbyte, at, v)
bm_u8	*d;
bm_u32	nbyte;
int	at;
bm_u32	v;
{
	setb( d, nbyte, at, (int)((v >> 24) & 0xFF));
	setb( d, nbyte, at + 1, (int)((v >> 16) & 0xFF));
	setb( d, nbyte, at + 2, (int)((v >> 8) & 0xFF));
	setb( d, nbyte, at + 3, (int)(v & 0xFF));
}

/*
 * Answer a request planned BMHD_P_SYNTH into data (nbyte bytes; never past
 * it).  The vendor/product strings are 8 + 16 + 4 bytes, space padded.
 */
void
bmhd_synth( cdb, nbyte, g, unit, data)
bm_u8			*cdb;
bm_u32			nbyte;
struct bmhd_geom	*g;
int			unit;
bm_u8			*data;
{
	static char	disk_id[] = "BigMig  bigmigHD disk   0.1 ";
	static char	cd_id[]   = "BigMig  bigmigHD CD-ROM 0.1 ";
	bm_u32		i, lim, lba, nbk;

	if (data == 0)
		return;
	switch (cdb[0]) {
	case SC_INQUIRY:
		lim = nbyte < 36 ? nbyte : 36;
		for (i = 0; i < lim; i++)
			data[i] = 0;
		if (!g->present) {
			setb( data, nbyte, 0, 0x7F);	/* PQ 3, type 0x1F: no device */
			setb( data, nbyte, 2, 0x02);
			setb( data, nbyte, 3, 0x02);
			setb( data, nbyte, 4, 0x1F);
			return;
		}
		setb( data, nbyte, 0, g->cd ? 0x05 : 0x00);
		setb( data, nbyte, 1, g->cd ? 0x80 : 0x00);	/* RMB */
		setb( data, nbyte, 2, 0x02);			/* SCSI-2 */
		setb( data, nbyte, 3, 0x02);
		setb( data, nbyte, 4, 36 - 5);
		sets( data, nbyte, 8, g->cd ? cd_id : disk_id, 28);
		return;

	case SC_REQ_SENSE:
		lim = nbyte < 18 ? nbyte : 18;
		for (i = 0; i < lim; i++)
			data[i] = 0;
		/* nothing pending: the all-zeros answer dd has always had */
		if (g->skey) {
			setb( data, nbyte, 0, 0x70);	/* current, fixed format */
			setb( data, nbyte, 2, g->skey);
			setb( data, nbyte, 7, 0x0A);
			setb( data, nbyte, 12, g->sasc);
			setb( data, nbyte, 13, g->sascq);
		}
		g->skey = g->sasc = g->sascq = 0;	/* consumed on read */
		return;

	case SC_READ_CAP10:
		lba = g->nblocks - 1;
		put32n( data, nbyte, 0, lba);
		put32n( data, nbyte, 4, g->bs);
		return;

	case SC_MODE_SENSE6:
		lim = nbyte < 12 ? nbyte : 12;
		for (i = 0; i < lim; i++)
			data[i] = 0;
		nbk = (g->nblocks - 1) & 0xFFFFFF;
		setb( data, nbyte, 0, 3 + 8);		/* mode data length */
		setb( data, nbyte, 2, g->ro ? 0x80 : 0x00);	/* WP */
		setb( data, nbyte, 3, 8);		/* block descriptor length */
		setb( data, nbyte, 5, (int)((nbk >> 16) & 0xFF));
		setb( data, nbyte, 6, (int)((nbk >> 8) & 0xFF));
		setb( data, nbyte, 7, (int)(nbk & 0xFF));
		setb( data, nbyte, 9, (int)((g->bs >> 16) & 0xFF));
		setb( data, nbyte, 10, (int)((g->bs >> 8) & 0xFF));
		setb( data, nbyte, 11, (int)(g->bs & 0xFF));
		return;

	case SC_MODE_SENSE10:
		lim = nbyte < 16 ? nbyte : 16;
		for (i = 0; i < lim; i++)
			data[i] = 0;
		nbk = (g->nblocks - 1) & 0xFFFFFF;
		setb( data, nbyte, 1, 8 + 8 - 2);	/* mode data length */
		setb( data, nbyte, 3, 0x80);		/* WP: CD only */
		setb( data, nbyte, 7, 8);
		setb( data, nbyte, 9, (int)((nbk >> 16) & 0xFF));
		setb( data, nbyte, 10, (int)((nbk >> 8) & 0xFF));
		setb( data, nbyte, 11, (int)(nbk & 0xFF));
		setb( data, nbyte, 13, (int)((g->bs >> 16) & 0xFF));
		setb( data, nbyte, 14, (int)((g->bs >> 8) & 0xFF));
		setb( data, nbyte, 15, (int)(g->bs & 0xFF));
		return;
	}
	(void)unit;
}
