/*
 * z3660gate.c -- the gate before the Z3660's fixed window, one text for every
 * module that may look for the Z3660 there.
 *
 * The same file, byte for byte, is in kernel/drivers/z3660scsi/src and
 * kernel/drivers/z3660eth/src.  Each of those directories pins its sha256 in
 * its tests (the same value in both), so a change here is made in both
 * copies at once.
 *
 * WHY.  With the Z3660 set to autoconfig_rtg NO, its combined window (the
 * RTG registers, the piscsi mailbox at +0x2000, the ethernet registers, the
 * firmware's staging aperture at +0x80000) sits at the fixed address
 * 0x10000000 and no AutoConfig entry vouches for it.  On another machine the
 * same address is empty Zorro III space, another board, or memory.  On an
 * A1200 with a TF1260 it is a mirror of the card's RAM at 0x08000000, where
 * the kernel is loaded: z3660scsi's mailbox signature wrote four longs there
 * and they landed in the kernel's console code (amix issue 19).  The old
 * test, "the chipset is AGA", passes on every A1200.
 *
 * WHAT.  A module that finds no Z3660 in the AutoConfig list calls
 * ZFW(gate)(base, span) before its first access to the window; span is how
 * far above base the module reaches.  The gate makes no write of any kind.
 * It answers 0 (go on: the module's own identification, such as z3660scsi's
 * signature, follows) or ENXIO (no access beyond what the gate itself read,
 * and one console line says why: information, as a machine without a Z3660
 * is the usual case, not an error).  In this order:
 *
 *   0. fixed=-1: refused before anything is read.
 *   a. the machine is identified, read-only and positively, as an A3000,
 *      A3000T, A4000 or A4000T; anything else, or anything uncertain, is
 *      refused.  Skipped with fixed=1.  How: the Kickstart's resident tags
 *      (ROM at 0xF80000-0xFFFFFF, decoded on every Amiga) and the
 *      Agnus/Alice id in VPOSR (0xDFF004, the custom chips, decoded on every
 *      Amiga).  The Kickstarts of the A600/A1200 class (and the 3.1.4 and
 *      3.2 "A500" ones, the same ROM) carry card.resource, the PCMCIA
 *      resource no A3000 or A4000 Kickstart has; the A3000 Kickstarts from
 *      2.04 on carry "A3000 bonus" (3.0's beta "A3000 Bonus"), the A4000 and
 *      A4000T ones from 3.1 on "A4000 bonus", and the A4000's 3.0 (39.106)
 *      "A1000 Bonus".  So: card.resource refuses; an A4000 tag needs the AGA
 *      Alice (id low nibble 2 or 3), an A3000 tag the ECS Agnus (id 0x20 or
 *      0x30); no tag, or a tag with the wrong chipset, refuses.  Ramsey and
 *      Gary are not read: they are local I/O, and a speculative read there
 *      can hang the bus.  This identifies the Kickstart, not the board: an
 *      A4000 Kickstart remapped onto an A1200 passes it, which is why b to e
 *      follow.  An A3000 running a 2.0 (36.x) Kickstart has no tag and is
 *      refused unless fixed=1.
 *   b. no memory region the boot handed the kernel (bootinfo's 16
 *      MemHeaders) overlaps base..base+span.
 *   c. no board of the boot's AutoConfig list (bootinfo's 16 ConfigDevs)
 *      other than a Z3660 window (zorro:144b:01) overlaps it.
 *   d. one byte read at base+0x2024 (the mailbox's first signature cell, a
 *      plain storage register) with a bus error caught (bprobe) does not
 *      fault.  On an A4000 without a Z3660 the address is empty Zorro III
 *      space; on the real 68060 that read ends in a bus error.
 *   e. the window is not a mirror of listed memory.  Read-only: the gate
 *      compares the window's staging aperture (+0x80000, 64 KB: firmware
 *      memory on a Z3660, read by z3660scsi for every transfer it stages)
 *      with the same offsets at each place a mirror could map it to, and
 *      refuses when they hold the same bytes.  Details at ZFW(mirror).
 *
 * Each refusal has its own counter, readable with kmem by name; see the
 * declarations below.  The module's `fixed` parameter (C3-1 int, the
 * Master's `$param fixed:int:0:-1:1`): 0 auto (all checks), 1 force (check
 * a skipped, b to e still apply), -1 never.  Both modules declare it, and
 * kbootset sets both from the one line `param fixed=<v>` in
 * /etc/conf/modreg.local.d/z3660-window, a module's own modreg.local.d file
 * winning (kernel/dlm C3-5 section 2).  With no `fixed=` in the parameter
 * string the mode is 0.
 *
 * THE INCLUDING MODULE defines, before the #include:
 *   ZFW(n)    the name of the gate's item n, `<prefix>_fixed_ ## n` (the
 *             kernel build's cpp is -traditional and pastes with an empty
 *             comment between the two instead; __STDC__ tells them apart)
 *   ZFW_TAG   the module's console tag, a string
 * and has ENXIO and printf declared.  It calls ZFW(param)(params) in _load
 * before the gate, and ZFW(gate)(base, span) once.  The window and every
 * address read lie in the low 1 GB, which both kernel lines map one to one (phystokv(p) == p), so
 * the gate reads physical addresses directly; memory above 0x40000000 is
 * not read.  Under ZFW_HOOKS (the host tests) the includer supplies the
 * access macros instead: ZFW_R8, ZFW_R16, ZFW_R32 (a read at an address),
 * ZFW_VPOSR(), ZFW_BI8, ZFW_BI16, ZFW_BI32 (a field of bootinfo at a byte
 * offset) and ZFW_PROBE (bprobe of one byte: nonzero = bus error).
 *
 * MIT licence, see LICENSE in the directory that holds this copy.
 */

#ifndef	ZFW_HOOKS
extern unsigned char	bootinfo[];	/* the stock kernel's struct bootinfo */
extern int		bprobe();	/* (caddr_t addr, int v): 1 = bus error */
#define	ZFW_R8(a)	(*(volatile unsigned char *)(a))
#define	ZFW_R16(a)	(*(volatile unsigned short *)(a))
#define	ZFW_R32(a)	(*(volatile unsigned long *)(a))
#define	ZFW_VPOSR()	(*(volatile unsigned short *)0x00DFF004)
#define	ZFW_BI8(o)	(*(unsigned char *)(bootinfo + (o)))
#define	ZFW_BI16(o)	(*(unsigned short *)(bootinfo + (o)))
#define	ZFW_BI32(o)	(*(unsigned long *)(bootinfo + (o)))
#define	ZFW_PROBE(a)	bprobe( (char *)(a), -1)
#endif

/*
 * bootinfo (the stock kernel's amiga/kernel/support.c): 16 ConfigDev of 68
 * bytes (er_Product at +17, er_Manufacturer at +20, cd_BoardAddr at +32,
 * cd_BoardSize at +36; an empty slot is all zero), then 16 MemHeader of 32
 * bytes (mh_Lower at +20, mh_Upper at +24).  Read by offset: the kit has
 * neither structure.
 */
#define	ZFW_CD(i, o)	((i) * 68 + (o))
#define	ZFW_MH(i, o)	(16 * 68 + (i) * 32 + (o))

#define	ZFW_ROM_LO	0x00F80000UL	/* the Kickstart ROM, 512 KB */
#define	ZFW_ROM_HI	0x01000000UL
#define	ZFW_PROBE_OFF	0x2024UL	/* the mailbox's first signature cell */
#define	ZFW_AP		0x80000UL	/* the staging aperture the mirror check reads */
#define	ZFW_APLEN	0x10000UL
#define	ZFW_STEP	0x200UL		/* one sample per 512 bytes of it */
#define	ZFW_RUN		16		/* longs per sample */
#define	ZFW_NEED	8		/* informative samples per place */
#define	ZFW_LOW1G	0x40000000UL

/* kmem-readable, by name */
long		ZFW(mode);	/* the mode in force: 0 auto, 1 force, -1 never  */
unsigned long	ZFW(bad);	/* fixed= not -1, 0 or 1 (auto taken instead)    */
unsigned long	ZFW(never);	/* refused: fixed=-1                             */
unsigned long	ZFW(machine);	/* refused: not an A3000 or A4000 (check a)      */
unsigned long	ZFW(ram);	/* refused: a boot memory region overlaps (b)    */
unsigned long	ZFW(board);	/* refused: another AutoConfig board overlaps (c)*/
unsigned long	ZFW(berr);	/* refused: the probe read faulted (d)           */
unsigned long	ZFW(mirror);	/* refused: the window mirrors memory (e)        */
unsigned long	ZFW(undecided);	/* passed e with no informative sample anywhere  */
unsigned long	ZFW(ok);	/* passed every check                            */
long		ZFW(model);	/* check a: 3000, 4000, 1200 (card.resource), 0  */
unsigned long	ZFW(tags);	/* resident tags the ROM walk found              */
unsigned long	ZFW(at);	/* the address the last refusal named            */

/* the `fixed` parameter: C3-1's int form, decimal with an optional '-' */
void
ZFW(param)( params)
char	*params;
{
	static char	name[] = "fixed=";
	char	*p, *n;
	long	v;
	int	neg, nd;

	ZFW(mode) = 0;
	if ((p = params) == 0)
		return;
	for (;;) {
		while (*p == ' ')
			p++;
		if (*p == 0)
			return;
		for (n = name; *n && *p == *n; n++, p++)
			;
		if (*n == 0)
			break;
		while (*p && *p != ' ')
			p++;
	}
	neg = 0;
	if (*p == '-') {
		neg = 1;
		p++;
	}
	for (v = 0, nd = 0; *p >= '0' && *p <= '9'; p++, nd++)
		v = v < 100000 ? v * 10 + (*p - '0') : 100000;
	if (nd == 0 || (*p != 0 && *p != ' ')) {
		ZFW(bad)++;
		printf( "%s: fixed= is not a number; 0 (auto) taken\n", ZFW_TAG);
		return;
	}
	if (neg)
		v = -v;
	if (v < -1 || v > 1) {
		ZFW(bad)++;
		printf( "%s: fixed=%d is not -1, 0 or 1; 0 (auto) taken\n", ZFW_TAG,
			(int)v);
		return;
	}
	ZFW(mode) = v;
}

/* the NUL-terminated string at ROM address a is s (read inside the ROM only) */
static int
ZFW(romeq)( a, s)
unsigned long	a;
char		*s;
{
	for (; *s; s++, a++)
		if (a >= ZFW_ROM_HI || ZFW_R8( a) != (unsigned char)*s)
			return 0;
	return a < ZFW_ROM_HI && ZFW_R8( a) == 0;
}

#define	ZFW_K_CARD	1	/* card.resource: the A600/A1200 class      */
#define	ZFW_K_A3000	2	/* "A3000 bonus" / "A3000 Bonus"            */
#define	ZFW_K_A4000	4	/* "A4000 bonus" / "A4000 Bonus" / 3.0's "A1000 Bonus" */

/*
 * The Kickstart's resident tags, as exec's own walk finds them: a word
 * 0x4AFC whose rt_MatchTag (+2) holds its own address, rt_EndSkip at +6
 * (the walk goes on from there), rt_Name at +14.  Returns ZFW_K_* bits.
 */
static int
ZFW(kick)()
{
	unsigned long	a, n, e;
	int		k;

	k = 0;
	ZFW(tags) = 0;
	for (a = ZFW_ROM_LO; a + 26 <= ZFW_ROM_HI; ) {
		if (ZFW_R16( a) != 0x4AFC || ZFW_R32( a + 2) != a) {
			a += 2;
			continue;
		}
		ZFW(tags)++;
		n = ZFW_R32( a + 14);
		if (n >= ZFW_ROM_LO && n < ZFW_ROM_HI) {
			if (ZFW(romeq)( n, "card.resource"))
				k |= ZFW_K_CARD;
			else if (ZFW(romeq)( n, "A3000 bonus") ||
			    ZFW(romeq)( n, "A3000 Bonus"))
				k |= ZFW_K_A3000;
			else if (ZFW(romeq)( n, "A4000 bonus") ||
			    ZFW(romeq)( n, "A4000 Bonus") ||
			    ZFW(romeq)( n, "A1000 Bonus"))
				k |= ZFW_K_A4000;
		}
		e = ZFW_R32( a + 6);
		a = (e > a + 2 && e <= ZFW_ROM_HI) ? (e + 1) & ~1UL : a + 2;
	}
	return k;
}

/* check a: 0 = an A3000 or A4000, else what the machine is, as the
 * console line's "no Z3660 expected..." goes on */
static char *
ZFW(machine_why)()
{
	int	id, k;

	id = (ZFW_VPOSR() >> 8) & 0x7F;		/* Agnus/Alice id */
	k = ZFW(kick)();
	ZFW(model) = 0;
	if (k & ZFW_K_CARD) {
		ZFW(model) = 1200;
		return " on an A600/A1200-class machine";
	}
	if ((k & ZFW_K_A4000) && (id & 0x0F) >= 2) {
		ZFW(model) = 4000;
		return 0;
	}
	if ((k & ZFW_K_A3000) && (id == 0x20 || id == 0x30)) {
		ZFW(model) = 3000;
		return 0;
	}
	if (k & ZFW_K_A4000)
		return ": an A4000 Kickstart without the AGA chipset";
	if (k & ZFW_K_A3000)
		return ": an A3000 Kickstart without the ECS chipset";
	return " on a machine not identified as an A3000 or A4000";
}

/* the 16 longs at a hold at least three different values */
static int
ZFW(info)( a)
unsigned long	a;
{
	unsigned long	v0, v1, v;
	int		i, n;

	v0 = v1 = ZFW_R32( a);
	n = 1;
	for (i = 1; i < ZFW_RUN; i++) {
		v = ZFW_R32( a + 4 * i);
		if (v == v0 || v == v1)
			continue;
		if (n == 2)
			return 1;
		v1 = v;
		n = 2;
	}
	return 0;
}

/* the 16 longs at w and at p are the same, read in turns */
static int
ZFW(same)( w, p)
unsigned long	w, p;
{
	int	i;

	for (i = 0; i < ZFW_RUN; i++)
		if (ZFW_R32( w + 4 * i) != ZFW_R32( p + 4 * i))
			return 0;
	return 1;
}

/*
 * One place p a mirror could map the window's base to: 1 = the window
 * mirrors p, 0 = it does not, -1 = undecided.  Up to ZFW_NEED samples, each
 * the 16 longs at an offset of the staging aperture where the MEMORY side
 * is informative (three or more different values); the window is read only
 * at those offsets.  A mirror shows the same bytes; a board does not.
 * Memory that holds no informative run in the whole 64 KB decides nothing.
 */
static int
ZFW(place)( b, p)
unsigned long	b, p;
{
	unsigned long	o;
	int		k, eq, ne;

	k = eq = ne = 0;
	for (o = ZFW_AP; o < ZFW_AP + ZFW_APLEN && k < ZFW_NEED; o += ZFW_STEP) {
		if (!ZFW(info)( p + o))
			continue;
		k++;
		if (ZFW(same)( b + o, p + o))
			eq++;
		else
			ne++;
	}
	if (k == 0)
		return -1;
	return eq > ne;
}

/*
 * Check e.  The places: for each memory region of the boot (below 1 GB, the
 * part the gate may read) and each period 2^n from 64 KB to 512 MB, the
 * address p at or above the region's 64 KB-aligned start with p == b modulo
 * 2^n -- where a decoder that ignores the address bits from n up puts the
 * window -- when the aperture's 64 KB at p lie inside the region.  For the
 * TF1260 (RAM at 0x08000000, 0x10000000 decoded onto it) that is
 * 0x08000000, whose aperture offset is kernel text.
 *
 * Chance data: a sample counts only where memory holds three or more
 * different longs, so a blank board window (all zero or all ones, or a
 * stale pattern) beside blank memory decides nothing and is never refused;
 * and a mirror is found wherever the memory it mirrors holds anything at all
 * in those 64 KB, since the gate then reads the same bytes through the
 * window.  A mirror of memory that is blank or a two-value pattern across
 * the whole 64 KB, at every place, passes: ZFW(undecided) counts the passes
 * that compared nothing.  A sample whose memory changes between the two
 * reads counts against the mirror; the verdict is the majority of the
 * samples compared.
 */
static int
ZFW(mirror_at)( b)
unsigned long	b;
{
	unsigned long	lo, hi, base, m, p, last;
	int		i, n, r, any;

	any = 0;
	for (i = 0; i < 16; i++) {
		lo = ZFW_BI32( ZFW_MH( i, 20));
		hi = ZFW_BI32( ZFW_MH( i, 24));
		if (hi > ZFW_LOW1G)
			hi = ZFW_LOW1G;
		if (lo >= hi)
			continue;
		base = lo & ~0xFFFFUL;
		last = 1;			/* no place is odd */
		for (n = 16; n < 30; n++) {
			m = (1UL << n) - 1;
			p = (base & ~m) | (b & m);
			if (p < base)
				p += m + 1;
			if (p == last || p < base || p >= hi || p + ZFW_AP < lo ||
			    p + ZFW_AP + ZFW_APLEN > hi)
				continue;
			last = p;
			r = ZFW(place)( b, p);
			if (r > 0) {
				ZFW(at) = p;
				return 1;
			}
			if (r == 0)
				any = 1;
		}
	}
	if (!any)
		ZFW(undecided)++;
	return 0;
}

int
ZFW(gate)( b, span)
unsigned long	b, span;
{
	unsigned long	t, lo, hi, a, s;
	int		i, mfr, prod;
	char		*why;

	t = b + span;
	if (ZFW(mode) < 0) {
		ZFW(never)++;
		printf( "%s: 0x%x left alone (fixed=-1)\n", ZFW_TAG, (unsigned int)b);
		return ENXIO;
	}
	if (ZFW(mode) == 0 && (why = ZFW(machine_why)()) != 0) {
		ZFW(machine)++;
		printf( "%s: no Z3660 expected%s; 0x%x left alone (fixed=1 probes it)\n",
			ZFW_TAG, why, (unsigned int)b);
		return ENXIO;
	}
	for (i = 0; i < 16; i++) {
		lo = ZFW_BI32( ZFW_MH( i, 20));
		hi = ZFW_BI32( ZFW_MH( i, 24));
		if (lo < hi && lo < t && hi > b) {
			ZFW(ram)++;
			ZFW(at) = lo;
			printf( "%s: 0x%x left alone: memory 0x%x-0x%x lies there\n",
				ZFW_TAG, (unsigned int)b, (unsigned int)lo, (unsigned int)hi);
			return ENXIO;
		}
	}
	for (i = 0; i < 16; i++) {
		mfr = ZFW_BI16( ZFW_CD( i, 20));
		prod = ZFW_BI8( ZFW_CD( i, 17));
		a = ZFW_BI32( ZFW_CD( i, 32));
		s = ZFW_BI32( ZFW_CD( i, 36));
		if ((mfr == 0 && a == 0 && s == 0) || (mfr == 0x144B && prod == 1))
			continue;
		if (a < t && a + (s ? s : 1) > b) {
			ZFW(board)++;
			ZFW(at) = a;
			printf( "%s: 0x%x left alone: board %x:%x at 0x%x lies there\n",
				ZFW_TAG, (unsigned int)b, mfr, prod, (unsigned int)a);
			return ENXIO;
		}
	}
	if (ZFW_PROBE( b + ZFW_PROBE_OFF)) {
		ZFW(berr)++;
		ZFW(at) = b + ZFW_PROBE_OFF;
		printf( "%s: no Z3660 at 0x%x (a read at 0x%x took a bus error)\n",
			ZFW_TAG, (unsigned int)b, (unsigned int)(b + ZFW_PROBE_OFF));
		return ENXIO;
	}
	if (ZFW(mirror_at)( b)) {
		ZFW(mirror)++;
		printf( "%s: 0x%x left alone: it mirrors memory at 0x%x\n",
			ZFW_TAG, (unsigned int)b, (unsigned int)ZFW(at));
		return ENXIO;
	}
	ZFW(ok)++;
	return 0;
}

#ifdef	ZFW_HOOKS
/* host tests only: every counter back to 0 */
void
ZFW(reset)()
{
	ZFW(mode) = 0;
	ZFW(bad) = ZFW(never) = ZFW(machine) = ZFW(ram) = ZFW(board) = 0;
	ZFW(berr) = ZFW(mirror) = ZFW(undecided) = ZFW(ok) = 0;
	ZFW(model) = 0;
	ZFW(tags) = ZFW(at) = 0;
}
#endif
