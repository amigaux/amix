/*
 * z3660gate_model.c -- the machine the gate's host tests run on; see
 * z3660gate_model.h.  Plain host C.
 *
 * The same file, byte for byte, is beside each copy of z3660gate.c's tests.
 * MIT licence, see LICENSE in the directory that holds this copy.
 */
#include <stdio.h>
#include <string.h>
#include "z3660gate_model.h"

unsigned char	zm_rom[ZM_ROM_LEN];
unsigned char	zm_bootinfo[1900];
unsigned short	zm_vposr;
int		zm_win_mode;
unsigned long	zm_mirror_to;
int		zm_probe_fault;
unsigned long	zm_blank_lo, zm_blank_hi, zm_blank_v0, zm_blank_v1;
unsigned long	zm_rd_rom, zm_rd_win, zm_rd_mem, zm_rd_high, zm_rd_vposr;
unsigned long	zm_rd_bi, zm_probe_calls, zm_probe_addr;
unsigned long	zm_rd_win_lo, zm_rd_win_hi;

static void put16( p, v) unsigned char *p; unsigned long v;
{ p[0] = (unsigned char)(v >> 8); p[1] = (unsigned char)v; }
static void put32( p, v) unsigned char *p; unsigned long v;
{ put16( p, v >> 16); put16( p + 2, v & 0xFFFF); }

void
zm_reset()
{
	memset( zm_rom, 0, sizeof zm_rom);
	memset( zm_bootinfo, 0, sizeof zm_bootinfo);
	zm_vposr = 0x2300;			/* AGA Alice */
	zm_win_mode = ZM_WIN_CARD;
	zm_mirror_to = 0;
	zm_probe_fault = 0;
	zm_blank_lo = zm_blank_hi = 0;
	zm_blank_v0 = zm_blank_v1 = 0;
	zm_rd_rom = zm_rd_win = zm_rd_mem = zm_rd_high = zm_rd_vposr = 0;
	zm_rd_bi = zm_probe_calls = zm_probe_addr = 0;
	zm_rd_win_lo = ~0UL;
	zm_rd_win_hi = 0;
}

/*
 * A ROM with one resident tag per name, laid out as a Kickstart lays them:
 * the tag (0x4AFC, rt_MatchTag = its own address, rt_EndSkip just past it,
 * rt_Name), a decoy 0x4AFC whose match tag is wrong, and the name strings
 * further up.
 */
void
zm_kick( names, n)
char	**names;
int	n;
{
	unsigned long	t, s;
	int		i;

	memset( zm_rom, 0, sizeof zm_rom);
	put16( zm_rom + 0x40, 0x4AFC);		/* a decoy: not its own address */
	put32( zm_rom + 0x42, 0x12345678UL);
	for (i = 0; i < n; i++) {
		t = 0x400 + (unsigned long)i * 0x100;
		s = 0x40000 + (unsigned long)i * 0x40;
		put16( zm_rom + t, 0x4AFC);
		put32( zm_rom + t + 2, ZM_ROM_LO + t);
		put32( zm_rom + t + 6, ZM_ROM_LO + t + 26);
		put32( zm_rom + t + 14, ZM_ROM_LO + s);
		strcpy( (char *)zm_rom + s, names[i]);
	}
}

/* a Kickstart file: 512 KB as is, 256 KB twice (it mirrors at 0xF80000), a
 * 1 MB image's upper half (the part at 0xF80000) */
int
zm_load_rom( path)
char	*path;
{
	static unsigned char	buf[0x100000];
	FILE	*f;
	long	n;

	if ((f = fopen( path, "rb")) == 0)
		return -1;
	n = (long)fread( buf, 1, sizeof buf, f);
	fclose( f);
	if (n == 0x40000) {
		memcpy( zm_rom, buf, 0x40000);
		memcpy( zm_rom + 0x40000, buf, 0x40000);
	} else if (n == 0x80000)
		memcpy( zm_rom, buf, 0x80000);
	else if (n == 0x100000)
		memcpy( zm_rom, buf + 0x80000, 0x80000);
	else
		return -1;
	return 0;
}

void
zm_mem( i, lo, hi)
int		i;
unsigned long	lo, hi;
{
	put32( zm_bootinfo + 16 * 68 + i * 32 + 20, lo);
	put32( zm_bootinfo + 16 * 68 + i * 32 + 24, hi);
}

void
zm_board( i, mfr, prod, a, s)
int		i, mfr, prod;
unsigned long	a, s;
{
	zm_bootinfo[i * 68 + 17] = (unsigned char)prod;
	put16( zm_bootinfo + i * 68 + 20, (unsigned long)mfr);
	put32( zm_bootinfo + i * 68 + 32, a);
	put32( zm_bootinfo + i * 68 + 36, s);
}

/* busy memory: a value per long that no neighbour repeats */
unsigned long
zm_memval( a)
unsigned long	a;
{
	unsigned long	x;

	a &= ~3UL;
	if (a >= zm_blank_lo && a < zm_blank_hi)
		return ((a >> 2) & 1) ? zm_blank_v1 : zm_blank_v0;
	x = (a ^ 0x9E3779B9UL) * 2654435761UL;
	return (x ^ (x >> 15)) & 0xFFFFFFFFUL;
}

/* what the window at offset o answers, as a long */
static unsigned long
winval( o)
unsigned long	o;
{
	unsigned long	x;

	switch (zm_win_mode) {
	case ZM_WIN_ZERO:
		return 0;
	case ZM_WIN_ONES:
		return 0xFFFFFFFFUL;
	case ZM_WIN_MIRROR:
		return zm_memval( zm_mirror_to + o);
	case ZM_WIN_PATTERN:
		return ((o >> 2) & 1) ? zm_blank_v1 : zm_blank_v0;
	default:
		x = ((o & ~3UL) ^ 0x7F4A7C15UL) * 40503UL + 0x1234567UL;
		return (x ^ (x >> 13)) & 0xFFFFFFFFUL;
	}
}

static unsigned long
rd( a, n)
unsigned long	a;
int		n;
{
	unsigned long	v;
	int		sh;

	if (a >= ZM_ROM_LO && a + n <= ZM_ROM_LO + ZM_ROM_LEN) {
		zm_rd_rom++;
		for (v = 0, sh = 0; sh < n; sh++)
			v = (v << 8) | zm_rom[a - ZM_ROM_LO + sh];
		return v;
	}
	if (a >= ZM_WIN && a < ZM_WIN + ZM_WIN_LEN) {
		zm_rd_win++;
		if (a - ZM_WIN < zm_rd_win_lo)
			zm_rd_win_lo = a - ZM_WIN;
		if (a - ZM_WIN > zm_rd_win_hi)
			zm_rd_win_hi = a - ZM_WIN;
		v = winval( a - ZM_WIN);
	} else {
		zm_rd_mem++;
		if (a >= 0x40000000UL)
			zm_rd_high++;
		v = zm_memval( a);
	}
	if (n == 4)
		return v;
	sh = (int)(3 - (a & 3)) * 8;		/* big-endian lanes of the long */
	return n == 2 ? (v >> (sh & ~15)) & 0xFFFF : (v >> sh) & 0xFF;
}

unsigned long zm_r8( a) unsigned long a; { return rd( a, 1); }
unsigned long zm_r16( a) unsigned long a; { return rd( a, 2); }
unsigned long zm_r32( a) unsigned long a; { return rd( a, 4); }

unsigned long
zm_bi8( o)
unsigned long	o;
{
	zm_rd_bi++;
	return zm_bootinfo[o];
}

unsigned long
zm_bi16( o)
unsigned long	o;
{
	zm_rd_bi++;
	return ((unsigned long)zm_bootinfo[o] << 8) | zm_bootinfo[o + 1];
}

unsigned long
zm_bi32( o)
unsigned long	o;
{
	return (zm_bi16( o) << 16) | zm_bi16( o + 2);
}

unsigned short
zm_vposr_rd()
{
	zm_rd_vposr++;
	return zm_vposr;
}

int
zm_probe( a)
unsigned long	a;
{
	zm_probe_calls++;
	zm_probe_addr = a;
	return zm_probe_fault;
}
