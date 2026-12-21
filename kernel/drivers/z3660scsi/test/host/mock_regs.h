#ifndef Z3660_MOCK_REGS_H
#define Z3660_MOCK_REGS_H
/*
 * HOST_TEST register seam.  Force-included (-include) into the z3660.c compile
 * so the driver's own "#ifndef HOST_TEST" WRLONG/RDLONG definitions are skipped
 * and these take their place, routing every mailbox access into the mock piscsi
 * firmware model in mock_piscsi.c instead of a real volatile MMIO deref.
 *
 * Register cells are unsigned long (64-bit on LP64 Linux) so that a host buffer
 * POINTER handed to READ_ADDR3 / WRITE_ADDR3 survives intact.  On real hardware
 * that slot carries a 32-bit Amiga physical address that the CALLER produced with
 * vtop() before filling cp->addr -- the driver stores cp->addr straight into the
 * register and never translates it (NOTES.md 2026-07-11 (a): a vtop() inside
 * z3660.c would double-translate).  Under HOST_TEST that same contract makes
 * vtop() effectively the identity (the test stores the raw host buffer pointer in
 * cp->addr) and we pass the pointer through unmapped.
 */
extern unsigned long z3660_mock_rdlong(unsigned int cmd);
extern void          z3660_mock_wrlong(unsigned int cmd, unsigned long val);

extern unsigned short z3660_mock_vposr(void);

#define WRLONG(cmd,val)	z3660_mock_wrlong((unsigned int)(cmd), (unsigned long)(val))
#define RDLONG(cmd)	z3660_mock_rdlong((unsigned int)(cmd))
/* the machine gate's Agnus/Alice id read ($DFF004), a real deref on metal */
#define RDVPOSR()	z3660_mock_vposr()
/* the boot's memory regions (bootinfo.memory[i].mh_Lower / mh_Upper) */
extern unsigned long z3660_mock_memlo(int i);
extern unsigned long z3660_mock_memhi(int i);
#define BI_MEMLO(i)	z3660_mock_memlo(i)
#define BI_MEMHI(i)	z3660_mock_memhi(i)
/*
 * The module form's fixed-window gate (src/z3660gate.c) reads through these:
 * the Kickstart ROM, the window and memory from the gate's model machine
 * (z3660gate_model.c, a ROM with the A4000 tag after mock_reset()), VPOSR,
 * bprobe and the memory regions from the mocks above, the ConfigDevs from
 * the model's bootinfo.
 */
#include "z3660gate_model.h"
#undef	ZFW_VPOSR
#undef	ZFW_PROBE
#undef	ZFW_BI32
extern unsigned long z3660_mock_bi32(unsigned long off);
#define	ZFW_VPOSR()	z3660_mock_vposr()
#define	ZFW_PROBE(a)	bprobe( (char *)(a), -1)
#define	ZFW_BI32(o)	z3660_mock_bi32( (unsigned long)(o))
#endif
