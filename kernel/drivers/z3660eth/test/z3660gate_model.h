/*
 * z3660gate_model.h -- a machine for the host tests of the fixed-window
 * gate (src/z3660gate.c): a Kickstart ROM with resident tags, the Agnus/Alice
 * id, bootinfo's ConfigDevs and MemHeaders, memory, the window at 0x10000000
 * and bprobe.  Every read the gate makes lands here and is counted; the gate
 * has no write path, and the model has none either.
 *
 * The same file, byte for byte, is beside each copy of z3660gate.c's tests
 * (kernel/drivers/z3660scsi, kernel/drivers/z3660eth).
 * MIT licence, see LICENSE in the directory that holds this copy.
 */
#ifndef Z3660GATE_MODEL_H
#define Z3660GATE_MODEL_H

#define ZM_ROM_LO	0x00F80000UL
#define ZM_ROM_LEN	0x80000UL
#define ZM_WIN		0x10000000UL
#define ZM_WIN_LEN	0x08000000UL

/* what the window answers */
#define ZM_WIN_CARD	0	/* a board: its own bytes, unlike any memory  */
#define ZM_WIN_ZERO	1	/* reads all zero                              */
#define ZM_WIN_ONES	2	/* reads all ones                              */
#define ZM_WIN_MIRROR	3	/* the memory at zm_mirror_to + offset         */
#define ZM_WIN_PATTERN	4	/* memory's own blank pattern (zm_blank_*)     */

extern unsigned char	zm_rom[];		/* ZM_ROM_LEN bytes at ZM_ROM_LO */
extern unsigned char	zm_bootinfo[];		/* 1900 bytes                    */
extern unsigned short	zm_vposr;
extern int		zm_win_mode;
extern unsigned long	zm_mirror_to;
extern int		zm_probe_fault;
/* memory that holds the blank pattern: [zm_blank_lo, zm_blank_hi) reads
 * zm_blank_v0, zm_blank_v1 alternately by long; elsewhere memory is busy */
extern unsigned long	zm_blank_lo, zm_blank_hi, zm_blank_v0, zm_blank_v1;

/* counted reads */
extern unsigned long	zm_rd_rom, zm_rd_win, zm_rd_mem, zm_rd_high, zm_rd_vposr;
extern unsigned long	zm_rd_bi, zm_probe_calls, zm_probe_addr;
extern unsigned long	zm_rd_win_lo, zm_rd_win_hi;	/* lowest, highest window offset read */

void		zm_reset();
void		zm_kick();		/* (char **names, int n): a ROM with these resident names */
int		zm_load_rom();		/* (char *path): a Kickstart file; 0 = done */
void		zm_mem();		/* (int i, unsigned long lo, unsigned long hi) */
void		zm_board();		/* (int i, int mfr, int prod, unsigned long a, unsigned long s) */
unsigned long	zm_memval();		/* (unsigned long a): what memory holds at a */

unsigned long	zm_r8(), zm_r16(), zm_r32();	/* (unsigned long a) */
unsigned long	zm_bi8(), zm_bi16(), zm_bi32();	/* (unsigned long off) */
unsigned short	zm_vposr_rd();
int		zm_probe();			/* (unsigned long a) */

#define	ZFW_HOOKS	1
#define	ZFW_R8(a)	zm_r8( (unsigned long)(a))
#define	ZFW_R16(a)	zm_r16( (unsigned long)(a))
#define	ZFW_R32(a)	zm_r32( (unsigned long)(a))
#define	ZFW_VPOSR()	zm_vposr_rd()
#define	ZFW_BI8(o)	zm_bi8( (unsigned long)(o))
#define	ZFW_BI16(o)	zm_bi16( (unsigned long)(o))
#define	ZFW_BI32(o)	zm_bi32( (unsigned long)(o))
#define	ZFW_PROBE(a)	zm_probe( (unsigned long)(a))
#endif
