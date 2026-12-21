/*
 * z3660eth.c -- Z3660 accelerator onboard ethernet for Amix (SVR4 / 68030).
 *
 * The native STREAMS/DLPI ethernet analogue of the z3660.c SCSI driver.  The
 * Z3660 firmware already moves whole ethernet frames between the 68k guest and
 * the Zynq GEM for AmigaOS's SANA-II Z3660Net.device; this driver speaks the
 * SAME firmware mailbox (a tiny MMIO register + two shared DDR frame windows)
 * but presents it to Amix as a DLPI Style-1 connectionless ethernet provider.
 * It is NOT NIC emulation.  The board is the same Zorro III combo board the
 * SCSI/RTG side enumerates (manuf 0x144B, product 0x01).
 *
 * Protocol (board_base-relative, all big-endian MMIO -- see z3660eth.h, verified
 * against z3660-drivers/common/z3660_regs.h + Z3660/src/{ethernet.c,rtg/rtg.c}):
 *   ZZ_CONFIG(0x104)  enable=1 / ack-ETH=24 / disable=0   (mutually exclusive)
 *   ZZ_ETH_TX(0x190)  W byte-length = trigger TX (synchronous ~1ms); R = result
 *   ZZ_ETH_RX(0x194)  W any = advance/free the current RX backlog slot
 *   ZZ_ETH_MAC_HI/LO  the firmware-owned station MAC
 *   ZZ_ETH_RX_ADDR(0x1A4) R = board-relative byte offset of the current RX slot
 *   ZZ_INT_STATUS(0x1A8)  R = pending bits (ETH=1)
 *   TX frame  @ board+0x07EE0000 (bare frame), RX backlog ring @ board+0x07ED0000
 *   (32 usable slots x 2048; each slot = 4-byte [len][serial] header + payload).
 *
 * RX delivery: the firmware raises the receive interrupt as Amiga INT6/EXTER,
 * for which Amix has NO driver hook (only int2_tbl, walked at level 2).  So this
 * driver DRAINS the backlog from a clock-level timeout() poll callout by default
 * (z3660eth_poll -> z3660eth_drain), and from the read service procedure when
 * a full upstream queue held a frame in the backlog (RX backpressure, at
 * z3660eth_drain).  z3660ethintr() is provided for a future
 * interrupt-driven path (int2_tbl via board-mod, or a p6int/int6_tbl change) but
 * is not wired into kernel.c.  TX is synchronous and needs no interrupt.
 *
 * Built with -DZ3660ETH_MODULE the same source is the loadable module (kernel/dlm
 * C3-6; the section at the end of this file): if_attach instead of the ifstats
 * link, and an optional INT6 receive path whose level-6 handler only
 * acknowledges, masks and flags, the drain staying at IPL 4.  z3660ethintr()
 * and z3660ethinit() are not in the module.
 *
 * Cache coherency, 030 line: the eth windows are CACHEABLE (AMIX section 0 is
 * mapped with cache-inhibit clear -- see the mapping note above z3660eth_map())
 * and per-page cache-inhibit is impossible whichever way the board is mapped:
 * THIS kernel has no PG_CI bit at all (immu.h:68-75 defines only PG_ADDR/PG_LOCK/
 * PG_M/PG_REF/PG_W/PG_V), so an sptalloc'd mapping is no less cacheable.
 *
 * That is an 030 fact and it does NOT generalise.  The 040/060 kernel writes a
 * two-bit CM field in its leaf PTEs (bits 6-5, hat_cm_ram -- copyback since
 * 2026-07-30), and on that line DTT0 = 0x003fc060 makes the whole low 1 GB --
 * every window the direct-map arm touches -- cache-INHIBITED for free, while the
 * sptalloc arm would take hat_cm_ram and be unusable.  The two mapping arms are
 * therefore NOT cache-equivalent there.  See docs/BLIZZARD-F3.md.
 *
 * Line-granular 040/060 maintenance and the attach-time free-ride assert live
 * below, gated by z3660eth_cache (0 = off, the shipping default; 40/60 poked
 * through /dev/kmem), in the static driver only: the module form leaves it out.  On the 030 line nothing of it is reachable, which is the
 * proven aen/z3660 no-flush behaviour, correct there because the 030 data cache
 * is effectively off in every validated config.
 * See docs/BLIZZARD-F3.md and ETHERNET-SCOPING.md sections 5/10.
 *
 * Detection mirrors z3660.c: autocon(0x144B0001) first; on a miss, and only on
 * AGA (VPOSR>=0x22, so the ECS build box never touches it), probe the fixed
 * combo base 0x10000000 -- one bprobe byte read first, so the empty Zorro III
 * space of a box without a Z3660 is a caught bus error and ENXIO -- and verify
 * the firmware MAC register answers.  The module form replaces the AGA test
 * and the bprobe with z3660gate.c, the gate it shares with z3660scsi: no
 * write, and the window only on a machine identified as an A3000 or A4000
 * (unless fixed=1), with no memory, no other board and no mirror of memory
 * there (amix issue 19: on an A1200 with a TF1260 the window mirrors the
 * kernel).  On
 * the WinUAE build box (which emulates an a2065, not the Z3660 GEM) detection
 * misses and open() returns ENXIO -- the compile/link/boot/register gate.
 *
 * Refs: hydra-amix aen/aen.c + hydra/hydra.c (STREAMS/DLPI skeleton),
 *       ../z3660scsi/src/z3660.c (Z3660 mailbox/sptalloc idiom), ETHERNET-SCOPING.md.
 */
#include "sys/types.h"
#include "sys/param.h"
#include "sys/signal.h"
#include "sys/errno.h"
#include "sys/psw.h"
#include "sys/pcb.h"
#include "sys/user.h"
#include "sys/sysmacros.h"	/* makedevice, getminor, getmajor */
#include "sys/immu.h"		/* PG_V, phystopfn, paddr_t */
#include "sys/stream.h"
#include "sys/stropts.h"
#include "sys/queue.h"
#include "sys/sbd.h"
#include "sys/debug.h"
#include "sys/systm.h"
#include "sys/cred.h"
#include "sys/dlpi.h"
#include "sys/ddi.h"
#include "sys/cmn_err.h"
#include "sys/socket.h"
#include "sys/sockio.h"
#include "net/if.h"
#include "z3660eth.h"
#ifdef Z3660ETH_MODULE
#include "sys/conf.h"		/* struct cdevsw, for struct mod_drv_data */
#include "sys/moddefs.h"	/* the ABI kit's wrapper (kernel/dlm C3-1, C3-6) */
#include "sys/amixddi.h"	/* the kit's DDI v1: if_attach, intr_attach, ... */
#endif

extern int	autocon();
extern caddr_t	sptalloc();
extern void	sptfree();
extern int	timeout();
extern void	bcopy(), bzero();

#ifndef min
#define min(a,b)	((a) < (b) ? (a) : (b))
#endif

extern char *panicstr;

void z3660eth_autoconfig();
#ifndef Z3660ETH_MODULE
void z3660ethinit();
void z3660ethintr();
#else
static void z3660eth_rx_work();
static void z3660eth_intr_start();
#endif
static void z3660eth_poll();
static void z3660eth_drain();
static void z3660eth_tx_drain();
static void toss_packet_up_stream();
static void z3660eth_rx_want();
static int  z3660eth_rx_backlog_full();
#ifdef Z3660ETH_MODULE
static int  z3660eth_rx_wedged();
#endif
static int  z3660ethopen(), z3660ethclose(), z3660ethwput(), z3660ethwsrv();
static int  z3660ethrsrv();
static void z3660ethioctl(), z3660eth_ioc_nak();
static int  z3660eth_ioc_arg();
static int  z3660ethproto(), z3660ethxmit();
static int  z3660eth_map(), z3660eth_initialize();
static void z3660eth_unmap();
static int  z3660eth_absent();

static struct module_info z3660eth_minfo =
{
    0x7A65, "zen", Z3660ETH_MIN, Z3660ETH_MAX, Z3660ETH_HIWAT, Z3660ETH_LOWAT,
};

static struct qinit z3660ethrinit =
{
    NULL, z3660ethrsrv, z3660ethopen, z3660ethclose, NULL, &z3660eth_minfo, NULL,
};

static struct qinit z3660ethwinit =
{
    z3660ethwput, z3660ethwsrv, NULL, NULL, NULL, &z3660eth_minfo, NULL,
};

struct streamtab z3660ethinfo =		/* goes in cdevsw[].d_str */
{
    &z3660ethrinit, &z3660ethwinit, NULL, NULL,
};

#ifndef Z3660ETH_MODULE
extern struct ifstats *ifstats;	/* the module uses if_attach (sys/amixddi.h) */
#endif

static z3660eth_board_t z3660eth_board[Z3660ETH_MAXBOARDS];
static int z3660eth_number_of_boards;
static int z3660eth_autoconfigured;

/* diagnostics (read via /dev/mem on real HW, like z3660.c) */
unsigned long z3660eth_board_phys, z3660eth_machi, z3660eth_maclo;
unsigned char z3660eth_present;
unsigned char z3660eth_direct_map;	/* 1 = section-0 identity, 0 = sptalloc'd */

/*
 * Since 2026-09-27 a failed probe is remembered per board (info->map_verdict)
 * so later opens neither map nor probe again, and it prints ONE console line.
 * z3660eth_reprobe is the re-probe knob: poke it nonzero through /dev/kmem and
 * the next open forgets one cached verdict and probes afresh (the knob clears
 * itself).  For a firmware whose ethernet comes up after the first open; there
 * is no Zorro hot-plug.  The counters are diagnostics for /dev/kmem readers.
 */
long z3660eth_reprobe;
unsigned long z3660eth_map_fails;	/* probes that ended in a failure verdict */
unsigned long z3660eth_spt_freed;	/* kernel-VA pages returned by sptfree() */

/*
 * RX backpressure counters (z3660eth_drain), kmem-readable; the status struct
 * is the GET_STATUS ABI and stays as it is.
 *   rx_holds        drains that stopped with a frame left in the ring
 *   rx_resumed      drains run by the read service procedure (back-enabled)
 *   rx_force_slots  frames released past Z3660ETH_RX_HOLD_SLOTS
 *   rx_force_ticks  frames released past Z3660ETH_RX_HOLD_TICKS
 * A forced frame still goes to every stream that can take it; each stream that
 * cannot is counted in couldnt_put, which has no other source now.
 */
unsigned long z3660eth_rx_holds, z3660eth_rx_resumed;
unsigned long z3660eth_rx_force_slots, z3660eth_rx_force_ticks;
#ifdef Z3660ETH_MODULE
/*
 * Ring resyncs (z3660eth_rx_wedged), kmem-readable: how many times the drain
 * stepped the firmware cursor past a slot it had already consumed, and the
 * last one as (slot byte offset in the ring) | (serial gap at slot 0, else 0).
 */
unsigned long z3660eth_rx_resyncs, z3660eth_rx_resync_last;
#endif

#ifdef Z3660ETH_MODULE
/*
 * Module form only (kernel/dlm C3-6 section 2): the interrupt path the static
 * kernels never had.  The parameters come from the manifest through _load:
 *   z3660eth_intr    0 = polled (the default), 6 = the INT6 chain
 *   z3660eth_intrl2  with intr=6: 1 = the drain runs in a level-2 handler the
 *                    level-6 handler raises through PORTS, 0 = in the poll tick
 * z3660eth_intr_mode is what runs: 6 only after intr_attach and the self-test
 * passed.  int_on and int_pending are the only state the level-6 handler
 * shares with the lower levels, and only under the board's own mask (the
 * comment above z3660eth_int6).
 */
long z3660eth_intr, z3660eth_intrl2 = 1, z3660eth_intr_mode;
static int z3660eth_intr_tried;
static volatile int z3660eth_int_on;		/* the board's ETH interrupt is enabled */
static volatile int z3660eth_int_pending;	/* level 6 masked it: drain, then re-enable */
static volatile int z3660eth_l6_test, z3660eth_l2_test;	/* the attach self-test */
unsigned long z3660eth_int6_n, z3660eth_int2_n;		/* claims, kmem-readable */
#endif

/*
 * The tail of a probe-failure console line.  The static driver probes at open
 * and again later; the module probes once, in _load, and a failure there means
 * the module is not kept (C3-6 section 1.1: a console line per refusal).
 */
#ifdef Z3660ETH_MODULE
#define Z3660ETH_FAILS	"module not loaded, errno"
#define Z3660ETH_RETRY	"module not loaded"
#else
#define Z3660ETH_FAILS	"opens fail errno"
#define Z3660ETH_RETRY	"will retry"
#endif

#ifdef Z3660ETH_MODULE
/*
 * The module form: the fixed base passes z3660gate.c (the same text in
 * z3660scsi) before any access of z3660eth_map's own.  It makes no write:
 * the machine identified as an A3000 or A4000 (unless fixed=1), no boot
 * memory region and no other AutoConfig board over the window, a read-only
 * bprobe that does not fault, and the window not a mirror of memory.
 * 0 = go on to the MAC reads; ENXIO = refused, one "zen:" console line, the
 * window never written.  The parameter `fixed` (0 auto, 1 force, -1 never)
 * as z3660scsi's; the counters are z3660eth_fixed_*.
 */
#ifdef __STDC__
#define ZFW(n)	z3660eth_fixed_ ## n
#else			/* the kernel build's -traditional cpp */
#define ZFW(n)	z3660eth_fixed_/**/n
#endif
#define ZFW_TAG	"zen"
#include "z3660gate.c"
#endif

static unsigned char z3660eth_bcast[ETH_ADDRESS_SIZE] = {
    0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
};

/* ----------------------------------------------------------------------------
 * ZS-05 -- the address-capture rule (Z3660 FPGA, real-CPU path; 2026-10-26;
 * kernel/drivers/z3660scsi 90d03ae is the reference, its NOTES.md 2026-10-26).
 *
 * The FPGA captures a register access's address for the ARM (rtg.c
 * rtg_thread(): zaddr = gpio & 0x1FFFFF) and on back-to-back cycles samples
 * RISING address bits too early: the access is delivered at (previous address
 * AND this address), silently, and the ARM services it there, a write with
 * whatever its DDR mirror holds for that cell.  In this driver: the INT6
 * acknowledge R $1A8 -> W $104 lands at $100 = REG_ZZ_MODE ("[RTG] Error mode:
 * 255" on both boxes, the acknowledge lost); the drain's R $1A4 -> W $194
 * lands at $184 = ACC_OP, silently, and the ETH_RX strobe is lost (one of the
 * two ways into the wedge 1.0.0-4 resyncs past).  Every pair: NOTES.md.
 *
 * RULE: every board register access is issued right after a read of an offset
 * that has no bit the access's offset lacks, with nothing in between -- then
 * the AND is the access's own address.  The macros below are the only way this
 * driver touches a board register; each is ONE asm block run with the IPL
 * raised to 7 for its two to four instructions, so no interrupt handler's board
 * access (this driver's own INT6, z3660scsi's piscsi mailbox) or exception
 * stacking can land between the arming read and the access.
 *
 *   Z3660ETH_WRA(regs, arm, off, val)     read arm, write off
 *   Z3660ETH_WRV(regs, off, val, res)     read off, write off, nop, read off
 *   Z3660ETH_RDA(regs, off, res)          read off (discarded), read off
 *
 * The arms, each side-effect free in the fork, in stock firmware and in the
 * amiberry model (rtg.c read_rtg_register(): pure reads; amiberry
 * eth_reg_read()):
 *   CONFIG $104 (write-only)  armed by RX_ADDR $1A4 (the cursor, a pure read)
 *   ETH_RX $194 (write-only)  armed by MAC_LO  $19C ($1A4/$1AC lack bit $10)
 *   ETH_TX $190               armed by itself (the send result); WRV reads
 *                             the result in the same block, so it is never
 *                             a read with an arbitrary predecessor either
 * RDA is for the reads whose predecessor is arbitrary or rises (the MAC probe,
 * the drain cursor, INT_STATUS): its arming read may itself be misdelivered,
 * which costs nothing, and the read that counts follows its own address.
 *
 * The ETH_TX write is the synchronous ~1 ms trigger; IPL 7 across it delays
 * no interrupt that would otherwise be taken: none is taken inside a bus
 * cycle, and the block restores SR right after the result read.
 * ------------------------------------------------------------------------- */
#define ZZ_ARM_CONFIG	ZZ_ETH_RX_ADDR	/* $1A4 covers $104 */
#define ZZ_ARM_ETH_RX	ZZ_ETH_MAC_LO	/* $19C covers $194 */
#if (ZZ_CONFIG & ~ZZ_ARM_CONFIG) != 0 || (ZZ_ETH_RX & ~ZZ_ARM_ETH_RX) != 0
#error "z3660eth: an offset has a bit its arming register lacks (ZS-05)"
#endif

#ifdef Z3660ETH_HOSTTEST
/*
 * The host tests (module/host/) build this file for the host: there the
 * board's register file is a model behind two functions, and the three
 * access forms keep their meaning (write; write and read the result; read).
 */
extern unsigned long	zz_host_rd();
extern void		zz_host_wr();
#define Z3660ETH_WRA(r_, a_, o_, x_)	zz_host_wr((o_), (unsigned long)(x_))
#define Z3660ETH_WRV(r_, o_, x_, res_)	\
	((res_) = (zz_host_wr((o_), (unsigned long)(x_)), zz_host_rd(o_)))
#define Z3660ETH_RDA(r_, o_, res_)	((res_) = zz_host_rd(o_))
#else
#define Z3660ETH_WRA(r_, a_, o_, x_) do { unsigned long z_sr_, z_t_;		\
	__asm__ __volatile__("mov.w %%sr,%0\n\tor.w &0x700,%%sr\n\tmov.l (%2),%1\n\tmov.l %4,(%3)\n\tmov.w %0,%%sr" \
	    : "=&d" (z_sr_), "=&d" (z_t_)					\
	    : "a" ((r_) + (a_)), "a" ((r_) + (o_)), "d" ((unsigned long)(x_))	\
	    : "memory"); } while (0)
#define Z3660ETH_WRV(r_, o_, x_, res_) do { unsigned long z_sr_, z_t_;		\
	__asm__ __volatile__("mov.w %%sr,%0\n\tor.w &0x700,%%sr\n\tmov.l (%2),%1\n\tmov.l %3,(%2)\n\tnop\n\tmov.l (%2),%1\n\tmov.w %0,%%sr" \
	    : "=&d" (z_sr_), "=&d" (z_t_)					\
	    : "a" ((r_) + (o_)), "d" ((unsigned long)(x_)) : "memory");	\
	(res_) = z_t_; } while (0)
#define Z3660ETH_RDA(r_, o_, res_) do { unsigned long z_sr_, z_t_;		\
	__asm__ __volatile__("mov.w %%sr,%0\n\tor.w &0x700,%%sr\n\tmov.l (%2),%1\n\tmov.l (%2),%1\n\tmov.w %0,%%sr" \
	    : "=&d" (z_sr_), "=&d" (z_t_)					\
	    : "a" ((r_) + (o_)) : "memory");				\
	(res_) = z_t_; } while (0)
#endif /* Z3660ETH_HOSTTEST */

/* the board's interrupt control, and the RX strobe: always armed */
#define Z3660ETH_CONFIG(r_, x_)	Z3660ETH_WRA((r_), ZZ_ARM_CONFIG, ZZ_CONFIG, (x_))
#define Z3660ETH_RX_STROBE(r_)	Z3660ETH_WRA((r_), ZZ_ARM_ETH_RX, ZZ_ETH_RX, 1)

#ifndef Z3660ETH_MODULE
/* ----------------------------------------------------------------------------
 * BLIZZARD F3-M0 -- the 040/060 gate, and the free ride asserted instead of
 * silently depended on.  Full argument in docs/BLIZZARD-F3.md.
 *
 * THE GATE.  This file is compiled ONCE, with -m68020, and the one object is
 * linked into kernels that run on an emulated 030, an emulated 040 and (from
 * BLIZZARD F4) a real 68060.  There is no compile-time discriminator, and
 * `cputype' may NOT be referenced -- the stock kernel has no such symbol, so an
 * extern to it would break the nm -u clean gate on the 030 line.  So the class
 * is a driver-owned global, default OFF, poked through /dev/kmem exactly like
 * the port lane's hg_on / i40_on / hat_cm_ram.  With it 0 no 040/060 opcode in
 * this file is reachable, which is every shipping image today.
 *
 * THE FREE RIDE.  On the 040/060 line pstart040.s loads DTT0 = 0x003fc060: the
 * whole low 1 GB is cache-inhibited for DATA, so on the direct-map arm every
 * window this driver touches is CI without the driver knowing it.  That is a
 * kernel constant no code here names, and the port lane has a written plan to
 * narrow it (DTT0-NARROWING-SPEC.md stage N1 keeps only the low 16 MiB, which
 * is far below this board's 0x10000000).  Check it at attach and say so out
 * loud when it stops being true, rather than discovering it as torn frames.
 *
 * THE SAME REGISTER ALSO GIVES US THE ADDRESSES.  CPUSHL/CINVL select a line by
 * PHYSICAL address and this driver holds kernel VAs; a TTR match is what makes
 * a logical address a physical one here.  So the line ops are armed only when
 * ALL FOUR hold: the gate is on, the direct-map arm was taken, phystokv() is
 * really the identity over both mapped regions, and a TTR covers both of them
 * cache-inhibited.  On the sptalloc arm the VA has no relation to the board's
 * physical address, and a CINVL on it would discard an unrelated dirty line
 * belonging to some other subsystem -- a fix that destroys data is worse than
 * no fix, so maintenance DISARMS there rather than guessing.
 * ------------------------------------------------------------------------- */
long z3660eth_cache;		/* 0 = off (default), 40 = 68040 DC, 60 = 68060 DC */
long z3660eth_ci_enforce;	/* 0 = warn on a failed free-ride check, else refuse */

/* attach-time capture + verdict, all kmem-readable (docs/BLIZZARD-F3.md 7) */
unsigned long z3660eth_dtt0, z3660eth_dtt1, z3660eth_cacr;
unsigned long z3660eth_ci_ok;		/* 0 = not checked, 1 = verified, 2 = FAILED */
unsigned long z3660eth_maint_on;	/* 1 = the four conjuncts hold; line ops armed */
unsigned long z3660eth_sptalloc_unsafe;	/* sptalloc arm taken with a live data cache */

/*
 * 040/060 control-register reads, as raw .word so the -m68020 assembler accepts
 * them, with the destination pinned by an explicit register variable.  Verified
 * against this toolchain (gcc 2.7.2.3 / GNU as 2.8.1) by assembling the mnemonic
 * and disassembling the word, both directions:
 *   4e7a 0006 = movec %dtt0,%d0   4e7a 0007 = movec %dtt1,%d0
 *   4e7a 0002 = movec %cacr,%d0
 * Every caller is gated on z3660eth_cache != 0, so none of this is reachable on
 * the 68030 line, where these words would fault.
 */
static unsigned long
z3660eth_rd_dtt0()
{
    register unsigned long v __asm__("d0");

    __asm__ __volatile__(".word 0x4e7a,0x0006" : "=d" (v));
    return v;
}

static unsigned long
z3660eth_rd_dtt1()
{
    register unsigned long v __asm__("d0");

    __asm__ __volatile__(".word 0x4e7a,0x0007" : "=d" (v));
    return v;
}

static unsigned long
z3660eth_rd_cacr()
{
    register unsigned long v __asm__("d0");

    __asm__ __volatile__(".word 0x4e7a,0x0002" : "=d" (v));
    return v;
}

/*
 * Classify one transparent-translation register against one address, for
 * SUPERVISOR DATA accesses:
 *   0 = does not cover this address
 *   1 = covers it, cache-inhibited	(the free ride)
 *   2 = covers it, CACHED		(the free ride is gone)
 *
 * TTR layout (040 and 060 alike; the decode is confirmed by pstart040.s's own
 * comments, which call ITT0 0x003fc000 "WT-cacheable" and DTT1 0x807fa060
 * "cache-inhib"):
 *   31-24 base   23-16 mask   15 E   14-13 S   6-5 CM
 *   (CM: 0 WT, 1 copyback, 2 CI-serialized, 3 CI-nonserialized)
 */
static int
z3660eth_ttr_class(t, a)
unsigned long t, a;
{
    unsigned long base, mask, s, cm;

    if ((t & 0x8000) == 0)		/* E: a disabled TTR covers nothing */
	return 0;
    s = (t >> 13) & 3;			/* 0 = user only, 1 = supervisor, 2/3 = both */
    if (s == 0)
	return 0;
    base = (t >> 24) & 0xFF;
    mask = (t >> 16) & 0xFF;
    if ((((a >> 24) & 0xFF) & ~mask) != (base & ~mask))
	return 0;
    cm = (t >> 5) & 3;
    return (cm >= 2) ? 1 : 2;
}

/*
 * Check one mapped region, exhaustively.  A TTR's match function depends only on
 * address bits 31-24, so ONE probe per 16 MB block covers the whole block, and
 * stepping the blocks covers the region -- which endpoint sampling would not,
 * because a mask with non-adjacent bits covers a NON-CONTIGUOUS set of blocks
 * and this driver's frame region sits 0x07ED0000 above its register region.
 * Returns 1 if any block is not reached cache-inhibited.
 */
static int
z3660eth_ci_span(lo, hi)
unsigned long lo, hi;			/* lo inclusive, hi exclusive */
{
    unsigned long a, last;
    int bad = 0, c0, c1;

    a = lo;
    last = (hi - 1) & ~0x00FFFFFFL;
    for (;;) {
	c0 = z3660eth_ttr_class(z3660eth_dtt0, a);
	c1 = z3660eth_ttr_class(z3660eth_dtt1, a);
	if (c0 == 2 || c1 == 2 || (c0 == 0 && c1 == 0)) {
	    bad = 1;
	    cmn_err(CE_WARN,
		"zen: VA 0x%x is NOT cache-inhibited (dtt0 0x%x dtt1 0x%x)",
		a, z3660eth_dtt0, z3660eth_dtt1);
	}
	if ((a & ~0x00FFFFFFL) >= last)
	    break;
	a = (a & ~0x00FFFFFFL) + 0x01000000L;
    }
    return bad;
}

/*
 * F3-M0.  Run once per successful map, before the first register read, so a
 * machine whose mailbox would answer out of a stale cache line says so before
 * anything is believed.  Returns 0 to continue, ENXIO to refuse the attach --
 * only when z3660eth_ci_enforce is set, because a first-silicon boot that
 * refuses its own network device tells you nothing.
 */
int
z3660eth_ci_check(board_index)
int board_index;
{
    z3660eth_info_t *info = &z3660eth_board[board_index].z3660eth_info;
    unsigned long base = (unsigned long)info->board_base;
    int bad;

    z3660eth_ci_ok = 0;
    z3660eth_maint_on = 0;
    if (z3660eth_cache == 0)		/* emulated CPU: nothing to check, nothing to do */
	return 0;

    z3660eth_dtt0 = z3660eth_rd_dtt0();
    z3660eth_dtt1 = z3660eth_rd_dtt1();
    z3660eth_cacr = z3660eth_rd_cacr();

    bad  = z3660eth_ci_span(base, base + ZZ_REGS_BYTES);
    bad |= z3660eth_ci_span(base + ZZ_RXBACKLOG_OFF, base + ZZ_WINDOW_TOP);

    if (z3660eth_direct_map == 0) {
	z3660eth_sptalloc_unsafe++;
	bad = 1;
	cmn_err(CE_WARN,
	    "zen: sptalloc mapping arm is unsupported with a live data cache");
    } else if ((unsigned long)info->regs != base ||
	       (unsigned long)info->frame != base + ZZ_RXBACKLOG_OFF) {
	bad = 1;
	cmn_err(CE_WARN,
	    "zen: phystokv is not the identity (base 0x%x regs 0x%x frame 0x%x)",
	    base, (unsigned long)info->regs, (unsigned long)info->frame);
    }

    if (bad == 0) {
	z3660eth_ci_ok = 1;
	z3660eth_maint_on = 1;
	return 0;
    }
    z3660eth_ci_ok = 2;
    cmn_err(CE_WARN, "zen: cache-inhibit assertion FAILED (cache=%d cacr 0x%x)",
	(int)z3660eth_cache, z3660eth_cacr);
    return z3660eth_ci_enforce ? ENXIO : 0;
}

/* ----------------------------------------------------------------------------
 * BLIZZARD F3-M2 -- 68040/68060 data-cache maintenance for the shared eth DDR
 * windows.  Replaces a block that was #ifdef'd behind a -D nobody passed and was
 * wrong four ways when read (docs/BLIZZARD-F3.md 3).  No #ifdef now: compiled in
 * always, gated at run time -- a -D nobody passes is not a switch, it is a way
 * to keep code from ever being reviewed.
 *
 * Line ops as raw .word so the -m68020 assembler accepts them, with the address
 * pinned in %a0 by an explicit register variable.  Encodings measured against
 * this toolchain in both directions (as -m68040 -> word, objdump -> mnemonic):
 *   f468 = cpushl dc,%a0@	f448 = cinvl dc,%a0@	4e71 = nop
 *
 * PUSH AND INVAL ARE NOT THE SAME OPERATION.  They used to be: both expanded to
 * cpushl.  In general that writes stale CPU bytes back over fresh device bytes;
 * in THIS driver it cannot, because the RX ring is device-write-only.  What it
 * does do here is worse for being quiet: on the 68060, CPUSHL's invalidation is
 * conditional on CACR.DPI -- clear pushes and invalidates, SET pushes and leaves
 * the line VALID -- so with DPI set a push-as-invalidate does not invalidate at
 * all, the next drain re-reads the same line, and the driver re-delivers a stale
 * frame or misses a serial.  Hence two ops, and every push is followed by an
 * explicit CINVL (harmless on the 040) so one sequence is right on both parts
 * with no CPU-class branch.  CACR is captured at attach so a set DPI is visible
 * rather than inferred.
 *
 * PUSH BEFORE THE CPU WRITES, NEVER INVALIDATE AFTER.  CINVL DISCARDS a dirty
 * line without writing it back, and these ranges round outward to 16-byte lines
 * covering bytes the driver never touched.  The rounding is safe here for a
 * reason derived per window, not inherited: the RX ring is written only by the
 * firmware, so no line covering it can be dirty and an invalidate can discard
 * nothing; the TX window is written only by the CPU, so it takes a PUSH, which
 * writes those neighbours back before invalidating them.  BOTH HALVES OF THAT
 * ARGUMENT DIE if a future zero-copy RX ever writes into a slot.
 * ------------------------------------------------------------------------- */
unsigned long z3660eth_push_n, z3660eth_inv_n;		/* line-op invocations   */
unsigned long z3660eth_push_bytes, z3660eth_inv_bytes;	/* bytes, pre-rounding   */
unsigned long z3660eth_sync_n;				/* barriers executed     */
unsigned long z3660eth_range_ovf;			/* impossible range refused */

#define Z3660ETH_CPUSHL(p) __asm__ __volatile__(".word 0xf468" : : "a" (p) : "memory")
#define Z3660ETH_CINVL(p)  __asm__ __volatile__(".word 0xf448" : : "a" (p) : "memory")
#define Z3660ETH_NOP()	   __asm__ __volatile__(".word 0x4e71" : : : "memory")
#define Z3660ETH_LINEPTR   register unsigned char *p __asm__("a0")

/*
 * Push-and-invalidate every line covering [va, va+len).  `va' is a kernel VA
 * that has been PROVEN equal to the physical address (z3660eth_ci_check), which
 * is what the line ops select by; z3660eth_maint_on is 0 whenever that proof is
 * unavailable, so nothing here ever fires at an address it did not verify.
 */
static void
z3660eth_push(va, len)
unsigned long va, len;
{
    Z3660ETH_LINEPTR;
    unsigned long end;

    if (z3660eth_cache == 0 || z3660eth_maint_on == 0 || len == 0)
	return;
    if (va + len < va) {			/* wrap: refuse rather than loop wild */
	z3660eth_range_ovf++;
	return;
    }
    p = (unsigned char *)(va & ~15L);
    end = (va + len + 15) & ~15L;
    while ((unsigned long)p < end) {
	Z3660ETH_CPUSHL(p);
	Z3660ETH_CINVL(p);
	p += 16;
    }
    z3660eth_push_n++;
    z3660eth_push_bytes += len;
}

/*
 * Invalidate every line covering [va, va+len) -- RX ring only, where nothing the
 * CPU wrote can live (see the block comment above).
 */
static void
z3660eth_inval(va, len)
unsigned long va, len;
{
    Z3660ETH_LINEPTR;
    unsigned long end;

    if (z3660eth_cache == 0 || z3660eth_maint_on == 0 || len == 0)
	return;
    if (va + len < va) {
	z3660eth_range_ovf++;
	return;
    }
    p = (unsigned char *)(va & ~15L);
    end = (va + len + 15) & ~15L;
    while ((unsigned long)p < end) {
	Z3660ETH_CINVL(p);
	p += 16;
    }
    z3660eth_inv_n++;
    z3660eth_inv_bytes += len;
}

/*
 * The store/load ordering barrier.  DTT0 is CM=11, cache-inhibited NONSERIALIZED,
 * so a doorbell write and the load that follows it are ordered only because the
 * 68060 store buffer is currently OFF (CACR bit 29; the port lane lists turning
 * it on as candidate 1).  The pair that matters is a LOAD passing a buffered
 * STORE to the same register: on TX that returns the PREVIOUS frame's result and
 * mis-scores this one; on RX it returns the pre-strobe cursor and ends the drain
 * a tick early.  Placed now, gated, so it is in the code before the knob arms the
 * hazard -- it costs nothing today.
 *
 * NOT gated on z3660eth_maint_on: it takes no address, so the identity proof the
 * line ops need does not apply to it.
 *
 * THAT `nop' SERIALIZES PENDING WRITES ON THE 68060 IS ASSUMED, NOT MEASURED --
 * owed a read of the MC68060UM before the store-buffer rung, on the discipline
 * that made the port lane settle PCR bit 1 from the manual before any PCR code.
 */
static void
z3660eth_sync()
{
    if (z3660eth_cache == 0)
	return;
    Z3660ETH_NOP();
    z3660eth_sync_n++;
}
#else	/* Z3660ETH_MODULE */
/*
 * The module form leaves the 040/060 cache block out: no manifest parameter
 * sets z3660eth_cache and /dev/kmem cannot reach the module's copy, so it could
 * never arm.  The calls in the shared code stay, as no-ops; a cache= parameter
 * would bring the block back.
 */
#define z3660eth_ci_check(b)	0
#define z3660eth_push(va, len)	((void)0)
#define z3660eth_inval(va, len)	((void)0)
#define z3660eth_sync()		((void)0)
#endif	/* Z3660ETH_MODULE */

/*
 * Is hi a MAC_HI word the firmware can return?  It puts MAC bytes 0 and 1 in
 * the low half and nothing above, and a station address is unicast (byte 0,
 * bit 0 clear) and not 00:00.  An open bus reads 0xFF or 0x00 in every lane,
 * a partly floating one a mix of the two; none of them passes.  The address
 * itself is a firmware setting, so no vendor prefix is checked.
 * module/test-mac.sh runs this text on the host.
 */
static int
z3660eth_machi_ok(hi)
unsigned long hi;
{
    return (hi & 0xFFFF0000) == 0 && (hi & 0x0100) == 0 && (hi & 0xFFFF) != 0;
}

/* ----------------------------------------------------------------------------
 * Discovery + mapping.  Fills board->z3660eth_info {board_base, regs, frame,
 * txwin, paddress}.  0 on success; ENXIO when no Z3660 is present; ENOMEM on a
 * mapping failure.  Same AGA-gated discovery as z3660map() in z3660.c, but it
 * verifies via the firmware MAC register instead of the SCSI mailbox.
 *
 * MAPPING STRATEGY -- why the metal box needs no sptalloc() at all.
 *
 * AMIX's supervisor root table has FOUR level-A entries, one per 1 GB section
 * (tc_on encodes TIA=2; the table is built in ml/exp pstart()).  Entry 0, which
 * covers VA 0x00000000-0x3FFFFFFF, is a single EARLY-TERMINATION page descriptor
 * whose page address is 0 -- i.e. a straight identity map of the whole low 1 GB,
 * RAM or not.  That is why immu.h:348 can define phystokv(p) as (p), and why
 * every stock Amiga driver simply dereferences the address autocon() gave it
 * (the custom chips at 0xDFFxxx and the A3000 SCSI at 0xDD0000 are far above
 * physical RAM and are reached exactly this way -- this driver's own AGA gate
 * reads VPOSR = 0xDFF004 before it has mapped anything).  Only section 1
 * (VSECT1 = 0x40000000, the kernel-virtual arena) is page-table-backed, and
 * section 1 is what sptalloc() hands addresses out of.
 *
 * Note this is NOT the 68030 transparent-translation registers: amiga/boot/
 * copyit.s:87-88 pmoves ZERO into %tt0/%tt1, and ttrap.s:326-329's "tt0_on"
 * word 0x003F0143 has E=0 -- its own comment says "Disable".  TT is off in AMIX;
 * the low-1 GB identity map is a page-table early termination.  Same 0x40000000
 * boundary, different mechanism.
 *
 * So when the board sits below VSECT1 -- the shipped Z3660 config, autoconfig_rtg
 * NO, fixed base 0x10000000 with the frame windows at 0x17ED0000/0x17EE0000 --
 * its physical address ALREADY IS a valid supervisor VA and no mapping call is
 * needed.  Taking that path is not cosmetic: sptalloc() draws from sptmap, a
 * HARDCODED 2048-page (4 MB) resource map that page[] -- sized by presented RAM
 * -- is carved out of first.  Past ~83 MB of RAM no 64-page contiguous run was
 * left, the frame sptalloc() returned 0, and this function reported ENOMEM,
 * printing "no Z3660 ethernet found" for a board that was perfectly visible and
 * whose SCSI half was at that moment serving the root filesystem.  Mapping
 * directly removes zen0 from that allocation budget entirely.
 *
 * sptalloc() is kept for a board at or above VSECT1 -- autoconfig_rtg YES puts
 * the combo window at 0x40000000, inside the page-table-backed section, exactly
 * the case a4091.c:152-153 handles.  The direct path is chosen only when the
 * ENTIRE span the driver touches (base .. base+ZZ_WINDOW_TOP) stays below
 * VSECT1, so a board based just under the boundary still takes the safe path.
 * Cache semantics are identical either way ON THE 030 LINE ONLY -- on the
 * 040/060 line the arms differ and only the direct one is supported (file
 * header; docs/BLIZZARD-F3.md).
 * ------------------------------------------------------------------------- */
static int
z3660eth_map(board_index)
int board_index;
{
    z3660eth_board_t *board = &z3660eth_board[board_index];
    z3660eth_info_t *info = &board->z3660eth_info;
    long base, size;
    unsigned long hi, lo, bp;
    int e;

    if (info->regs)
	return 0;
    if (info->map_verdict) {		/* probed before and failed */
	if (!z3660eth_reprobe)
	    return info->map_verdict;
	z3660eth_reprobe = 0;
	info->map_verdict = 0;
    }

    if (!autocon(Z3660_PROD, board_index, &base, &size)) {
	if (board_index != 0)
	    return z3660eth_absent(board_index, ENXIO, "no board", 0);
#ifdef Z3660ETH_MODULE
	base = Z3660_FIXED;		/* the gate decides, writing nothing */
	if ((e = z3660eth_fixed_gate((unsigned long)base,
				     (unsigned long)ZZ_WINDOW_TOP)) != 0) {
	    /* z3660eth_absent's verdict, with the gate's own line only */
	    z3660eth_unmap(info);
	    z3660eth_present = 0;
	    z3660eth_map_fails++;
	    info->map_verdict = e;
	    return e;
	}
#else
	if ((((*(volatile unsigned short *)VPOSR) >> 8) & 0x7F) < 0x22)
	    /* ECS/OCS build box -- no Z3660 here */
	    return z3660eth_absent(board_index, ENXIO, "not AGA", 0);
	base = Z3660_FIXED;		/* AGA: probe the fixed combo window */
	/*
	 * No AutoConfig entry vouches for this address: on an A4000 without
	 * a Z3660 it is empty Zorro III space, and a plain read there is a
	 * bus error.  One byte read with the fault caught first; the window
	 * is below VSECT1, so the physical address is the kernel VA.  A pure
	 * read: the RDA probe below re-arms its own address.
	 */
	if (bprobe((caddr_t)phystokv((paddr_t)base + ZZ_ETH_MAC_HI), -1))
	    return z3660eth_absent(board_index, ENXIO,
				   "bus error at the fixed window", 0);
#endif
    }

    info->board_base = base;
    bp = (unsigned long)base;
    z3660eth_board_phys = bp;

    /*
     * Whole window inside the identity-mapped section 0?  Then the physical
     * address is the kernel VA.  The subtraction cannot wrap: bp < VSECT1.
     */
    if (bp < (unsigned long)VSECT1 &&
	((unsigned long)VSECT1 - bp) >= (unsigned long)ZZ_WINDOW_TOP) {
	z3660eth_direct_map = 1;
	info->spt_mapped = 0;
	info->regs  = (volatile unsigned char *)phystokv((paddr_t)base);
	info->frame = (volatile unsigned char *)
			phystokv((paddr_t)base + ZZ_RXBACKLOG_OFF);
    } else {
	z3660eth_direct_map = 0;
	info->spt_mapped = 1;		/* from here every failure must unmap */
	info->regs = (volatile unsigned char *)sptalloc(ZZ_REGS_PAGES, PG_V,
			phystopfn((paddr_t)base), 0);
	info->frame = (volatile unsigned char *)sptalloc(ZZ_FRAME_PAGES, PG_V,
			phystopfn((paddr_t)base + ZZ_RXBACKLOG_OFF), 0);
    }
    if (info->regs == 0 || info->frame == 0) {
	/*
	 * sptalloc failure (sptmap exhausted), or a base of 0.  Free whichever
	 * half DID map.  Not cached: VA pressure is transient, so the next open
	 * tries again -- which is safe now that nothing is kept on failure.
	 */
	z3660eth_unmap(info);
	z3660eth_map_fails++;
	if (!info->nomem_said) {
	    info->nomem_said = 1;
	    cmn_err(CE_NOTE,
		"zen: no Z3660 ethernet found (kernel VA map failed); "
		Z3660ETH_RETRY);
	}
	return ENOMEM;
    }
    info->txwin = info->frame + ZZ_TXWIN_OFF;

    /*
     * F3-M0: assert the free ride BEFORE the first register read, so a stale
     * cache line cannot be mistaken for a firmware answer.  A no-op with
     * z3660eth_cache == 0, which is every shipping image.
     */
    if ((e = z3660eth_ci_check(board_index)) != 0)
	return z3660eth_absent(board_index, e, "cache-inhibit check refused",
			       0);

    /* verify the firmware ethernet register file answers (open bus => absent) */
    Z3660ETH_RDA(info->regs, ZZ_ETH_MAC_HI, hi);	/* ZS-05: the predecessor */
    Z3660ETH_RDA(info->regs, ZZ_ETH_MAC_LO, lo);	/* is anyone's; $198->$19C rises */
    z3660eth_machi = hi;
    z3660eth_maclo = lo;
    if (!z3660eth_machi_ok(hi))		/* open bus / not a Z3660 window */
	return z3660eth_absent(board_index, ENXIO, "MAC reads", 1);

    info->paddress[0] = (unsigned char)(hi >> 8);
    info->paddress[1] = (unsigned char)hi;
    info->paddress[2] = (unsigned char)(lo >> 24);
    info->paddress[3] = (unsigned char)(lo >> 16);
    info->paddress[4] = (unsigned char)(lo >> 8);
    info->paddress[5] = (unsigned char)lo;

    z3660eth_present = 1;
    return 0;
}

/*
 * Undo z3660eth_map()'s mapping.  THE RULE: map, probe, free on failure.  The
 * sptalloc arm draws from sptmap, a fixed kernel-VA resource map that nothing
 * else returns pages to; before 2026-09-27 every failed probe kept 1 + ZZ_FRAME_PAGES
 * pages (33 at NBPP 4096, 65 at 2048); on the emulator S99zen's 16 boot-time
 * opens left 18 free sptmap pages (549 without S99zen), so raw I/O and big kmem
 * pools slept forever on Km_BigWanted.
 * flag 0 = unmap only: these are board pages, never page[] frames to release.
 * The direct-map arm is an identity VA with nothing to give back.  close() never
 * unmaps (a mapped board stays mapped for the kernel's life, and map() returns
 * early on it), so this is the only teardown path.
 */
static void
z3660eth_unmap(info)
z3660eth_info_t *info;
{
    if (info->spt_mapped) {
	if (info->regs) {
	    sptfree((caddr_t)info->regs, ZZ_REGS_PAGES, 0);
	    z3660eth_spt_freed += ZZ_REGS_PAGES;
	}
	if (info->frame) {
	    sptfree((caddr_t)info->frame, ZZ_FRAME_PAGES, 0);
	    z3660eth_spt_freed += ZZ_FRAME_PAGES;
	}
	info->spt_mapped = 0;
    }
    info->regs = 0;
    info->frame = 0;
    info->txwin = 0;
}

/*
 * A failure verdict: unmap, cache errno e for this board so later opens return
 * it without mapping or probing, and say so on the console ONCE (per verdict).
 * The line keeps the "zen: no Z3660 ethernet found" prefix bench logs grep for.
 * showmac: append the two MAC register words the probe read.
 */
static int
z3660eth_absent(board_index, e, why, showmac)
int board_index, e;
char *why;
int showmac;
{
    z3660eth_info_t *info = &z3660eth_board[board_index].z3660eth_info;

    z3660eth_unmap(info);
    z3660eth_present = 0;
    z3660eth_map_fails++;
    info->map_verdict = e;
    if (showmac)
	cmn_err(CE_NOTE,
	    "zen: no Z3660 ethernet found (%s 0x%x 0x%x); " Z3660ETH_FAILS " %d",
	    why, z3660eth_machi, z3660eth_maclo, e);
    else
	cmn_err(CE_NOTE,
	    "zen: no Z3660 ethernet found (%s); " Z3660ETH_FAILS " %d", why, e);
    return e;
}

void
z3660eth_autoconfig()
{
    if (z3660eth_autoconfigured)
	return;
    z3660eth_autoconfigured = 1;
    z3660eth_number_of_boards = 0;

    /* a failure prints its own single line from z3660eth_map() */
    if (z3660eth_map(0) == 0)
	z3660eth_number_of_boards = 1;
}

/*
 * Bring a board up: ensure mapped, init the per-stream array, enable firmware
 * eth interrupt delivery, and start the RX poll callout.  Returns 0, or the
 * errno z3660eth_map() gave (ENXIO absent -- cached; ENOMEM no kernel VA).
 */
static int
z3660eth_initialize(board_index)
int board_index;
{
    z3660eth_board_t *board = &z3660eth_board[board_index];
    z3660eth_info_t *info = &board->z3660eth_info;
    z3660eth_t *zp;
    int n, e;

    if ((e = z3660eth_map(board_index)) != 0)
	return e;

    for (n = 0, zp = board->z3660eth; n < Z3660ETH_MAXDEV; ++n, ++zp) {
	zp->q = (queue_t *)NULL;
	zp->sap = 0;
	zp->state = DL_UNBOUND;
    }

    info->last_serial = 0;		/* firmware's first serial is 1 */
    info->rx_held = 0;
    info->tx_busy = 0;

    bzero((caddr_t)&board->z3660eth_status, sizeof(board->z3660eth_status));
    board->z3660eth_status.board_state = Z3660ETH_BOARD_RUNNING;

    /*
     * CRITICAL: do NOT enable the firmware eth INT6 (write 0/DISABLE, not 1).
     * AMIX has NO level-6 eth handler.  The firmware raises INT6 on every received
     * frame (rtg.c:336, gated by interrupt_enabled_ethernet = CONFIG bit0); AMIX's
     * p6int->aciabintr runs but never acks the eth source, so INT6 stays asserted
     * and the level-6 interrupt STORMS -> hard-lock.  (Diagnosed on real HW
     * 2026-06-21 from the serial [PC] heartbeat: locked in p6int/aciabintr/intret
     * as the LAN's ARP broadcasts flooded RX.)  We POLL the backlog, and RX fills
     * it regardless of this flag (ethernet.c only gates a debug print on it), so
     * writing 0 keeps the full datapath AND clears any pending INT6 (rtg.c:1168-9).
     * Interrupt-driven RX is a future board-mod / int6_tbl option (ETHERNET-SCOPING Q1).
     */
    Z3660ETH_CONFIG(info->regs, ZZ_CONFIG_DISABLE);

    if (!info->poll_running) {
	info->poll_running = 1;
	info->poll_id = timeout(z3660eth_poll, (caddr_t)(long)board_index,
				Z3660ETH_POLL_TICKS);
    }
#ifdef Z3660ETH_MODULE
    z3660eth_intr_start(board_index);	/* intr=6: attach once, self-test, enable */
#endif
    return 0;
}

/* ----------------------------------------------------------------------------
 * STREAMS open/close -- clone/dev_t machinery copied from hydra/aen (the double
 * open under /dev/ip and /dev/arp depends on the makedevice() minor rewrite).
 * ------------------------------------------------------------------------- */
static int
z3660ethopen(q, devp, flag, sflag, credp)
register queue_t *q;
dev_t *devp;
int flag, sflag;
cred_t *credp;
{
    register z3660eth_t *zp;
    register int minor_device, board_index, sap_index;
    z3660eth_board_t *board;
    int s, e;

    if (sflag == MODOPEN || sflag == CLONEOPEN)
	return EINVAL;

    z3660eth_autoconfig();

    minor_device = getminor(*devp);
    board_index = minor_device & 0x0F;
    sap_index = (minor_device & 0xF0) >> 4;

    if (board_index >= Z3660ETH_MAXBOARDS)
	return ENODEV;
    board = &z3660eth_board[board_index];

    if (board->z3660eth_status.board_state != Z3660ETH_BOARD_RUNNING) {
	/* no Z3660 present (e.g. WinUAE build box): ENXIO, cached, silent */
	if ((e = z3660eth_initialize(board_index)) != 0)
	    return e;
    }
    if (board->z3660eth_info.regs == 0)
	return ENXIO;

    if (sap_index == 0) {
	for (sap_index = 0, zp = board->z3660eth;
	     sap_index < Z3660ETH_MAXDEV;
	     sap_index++, zp++)
	    if (!zp->q)
		break;
    } else
	--sap_index;

    if (sap_index >= Z3660ETH_MAXDEV)
	return ENOSPC;

    *devp = makedevice(getmajor(*devp), (((sap_index + 1) << 4) | board_index));

    zp = &board->z3660eth[sap_index];

    /*
     * M2: publish the slot atomically w.r.t. the poll callout, whose RX demux
     * (toss_packet_up_stream) routes on zp->q, flags and sap.  close() clears
     * only zp->q, so without the mask a tick between `zp->q = q' and the field
     * resets would deliver frames up the new stream under the PREVIOUS
     * occupant's sap / RAW flag.  zp->q is still stored last.
     */
    s = splz3660eth();
    if (zp->q) {
	splx(s);
	return EBUSY;
    }
    q->q_ptr = (char *)zp;
    WR(q)->q_ptr = (char *)zp;
    zp->board_index = board_index;
    zp->flags = 0;
    zp->state = DL_UNATTACHED;
    zp->sap = 0;
    zp->q = q;
    splx(s);

#ifndef Z3660ETH_MODULE
    if (!board->ifstats.ifs_name) {
	board->ifstats.ifs_name = "zen";
	board->ifstats.ifs_mtu = Z3660ETH_MTU;
	board->ifstats.ifs_next = ifstats;
	ifstats = &board->ifstats;
    }
#endif				/* the module's _load did if_attach() */
    board->ifstats.ifs_unit = board_index;
    board->ifstats.ifs_active = 1;
    board->if_flags = IFF_BROADCAST | IFF_NOTRAILERS | IFF_RUNNING;

    return 0;
}

static int
z3660ethclose(q)
register queue_t *q;
{
    register z3660eth_t *zp = (z3660eth_t *)q->q_ptr;
    register z3660eth_board_t *board = &z3660eth_board[zp->board_index];
    z3660eth_info_t *info = &board->z3660eth_info;
    int dev;

    zp->q = 0;
    OTHERQ(q)->q_ptr = NULL;
    q->q_ptr = NULL;

    for (dev = 0, zp = board->z3660eth; dev < Z3660ETH_MAXDEV; ++dev, ++zp)
	if (zp->q)
	    break;

    if (dev >= Z3660ETH_MAXDEV) {		/* last stream closed */
	if (info->poll_running) {
	    info->poll_running = 0;
	    untimeout(info->poll_id);
	}
	if (info->regs)
	    Z3660ETH_CONFIG(info->regs, ZZ_CONFIG_DISABLE);
#ifdef Z3660ETH_MODULE
	z3660eth_int_on = 0;		/* after the board's interrupt is off */
	z3660eth_int_pending = 0;
#endif
	board->z3660eth_status.board_state = Z3660ETH_BOARD_RESET;
	board->ifstats.ifs_active = 0;
    }
    return 0;
}

static int
z3660ethwput(q, mp)
register queue_t *q;
register mblk_t *mp;
{
    switch (mp->b_datap->db_type) {
    case M_FLUSH:
	if (*mp->b_rptr & FLUSHW) {
	    flushq(q, FLUSHALL);
	    *mp->b_rptr &= ~FLUSHW;
	}
	if (*mp->b_rptr & FLUSHR)
	    qreply(q, mp);
	else
	    freemsg(mp);
	break;

    case M_PROTO:
    case M_PCPROTO:
	/*
	 * NOT masked as a whole (the hydra idiom was): proto reaches xmit, and
	 * a mask here would hold IPL 4 across the ~1 ms TX trigger.  The few
	 * sections that race the poll callout mask themselves (NOTES.md).
	 */
	if (q->q_first || !z3660ethproto(q, mp))
	    putq(q, mp);		/* behind what waits, in order */
	break;

    case M_IOCTL:
    case M_IOCDATA:
	z3660ethioctl(q, mp);
	break;

    default:
	freemsg(mp);
	break;
    }
    return 0;
}

static int
z3660ethwsrv(q)
queue_t *q;
{
    mblk_t *mp;

    /*
     * Run what waits: deferred transmits and requests whose answer found no
     * memory.  No TX-completion IRQ exists; the poll tick calls
     * z3660eth_tx_drain too, so nothing depends on a back-enable.
     */
    while ((mp = getq(q)) != NULL) {
	if (!z3660ethproto(q, mp)) {
	    putbq(q, mp);
	    break;
	}
    }
    return 0;
}

/*
 * Transmit one DL_UNITDATA_REQ.  Returns 1 if the mblk was consumed (sent or
 * dropped), 0 if it must be re-queued (txwin busy with another transmit).  The
 * single shared txwin is serialised by info->tx_busy WITHOUT holding raised spl
 * across the ~1ms synchronous trigger (per ETHERNET-SCOPING.md Q2/Q7).  Only the
 * claim (test-and-set) is masked; the release is one aligned store of a volatile
 * int and needs no mask.  See NOTES.md "Interrupt masking", pair M1.
 */
static int
z3660ethxmit(q, mp)
queue_t *q;
mblk_t *mp;
{
    register z3660eth_t *zp = (z3660eth_t *)q->q_ptr;
    z3660eth_board_t *board = &z3660eth_board[zp->board_index];
    z3660eth_info_t *info = &board->z3660eth_info;
    dl_unitdata_req_t *dp = (dl_unitdata_req_t *)mp->b_rptr;
    static unsigned char tmp[ETH_MAXPACKET + 2];
    unsigned char *ap;
    mblk_t *m;
    int s, n, pktsize;
    unsigned long rc;

    /*
     * The request first: a destination of 6 bytes inside the request block
     * (the offset and length come from whoever sent it), and a bound stream
     * (the frame's type is the bound SAP).  Anything else is dropped and
     * counted, never read past.
     */
    if (blklen(mp) < (int)sizeof(dl_unitdata_req_t) ||
	dp->dl_dest_addr_length < ETH_ADDRESS_SIZE ||
	dp->dl_dest_addr_offset > (ulong)(blklen(mp) - ETH_ADDRESS_SIZE)) {
	board->z3660eth_status.tx_bad_req++;
	board->ifstats.ifs_oerrors++;
	freemsg(mp);
	return 1;
    }
    if (zp->state != DL_IDLE) {
	board->z3660eth_status.tx_unbound++;
	board->ifstats.ifs_oerrors++;
	freemsg(mp);
	return 1;
    }

    s = splz3660eth();			/* M1: atomic claim of txwin + tmp[] */
    if (info->tx_busy || info->regs == 0) {
	splx(s);
	return 0;			/* defer; caller re-queues */
    }
    info->tx_busy = 1;
    splx(s);

    pktsize = ETH_HEADER_SIZE;
    ap = mp->b_rptr + dp->dl_dest_addr_offset;
    bcopy((caddr_t)ap, (caddr_t)&tmp[0], ETH_ADDRESS_SIZE);
    bcopy((caddr_t)info->paddress, (caddr_t)&tmp[6], ETH_ADDRESS_SIZE);
    bcopy((caddr_t)&zp->sap, (caddr_t)&tmp[12], ETH_TYPE_SIZE);  /* big-endian, no swap */
    board->z3660eth_status.last_tx_sap = zp->sap;

    n = ETH_MAXDATA;
    for (m = mp->b_cont; m && n > 0; m = m->b_cont) {
	int copy = min(blklen(m), n);		/* n>0 here, so copy is never negative */
	if (copy <= 0)
	    continue;				/* skip empty mblk; never overrun tmp[] */
	bcopy((caddr_t)m->b_rptr, (caddr_t)&tmp[pktsize], copy);
	pktsize += copy;
	n -= copy;
    }
    freemsg(mp);

    if (pktsize < ETH_MINPACKET) {
	bzero((caddr_t)&tmp[pktsize], ETH_MINPACKET - pktsize);
	pktsize = ETH_MINPACKET;
    }

    bcopy((caddr_t)tmp, (caddr_t)info->txwin, pktsize);
    /*
     * Push the frame out of the data cache before the trigger, so the ARM reads
     * current bytes.  tmp[] itself is NOT maintained: kernel BSS with exactly one
     * alias, written and read by the CPU only, so it is self-coherent under any
     * cache mode -- maintaining it would only drag its BSS neighbours into a
     * rounded range.  (docs/BLIZZARD-F3.md 5.1)
     */
    z3660eth_push((unsigned long)info->txwin, (unsigned long)pktsize);
    z3660eth_sync();

    /*
     * trigger: synchronous, ~1ms -- no spl section around it.  ZS-05: armed by
     * a read of ETH_TX itself, the result read in the same block after a nop
     * (the barrier z3660eth_sync() gave here: the result load must not pass
     * the trigger store); IPL 7 for the block's instructions only, which
     * delays no interrupt (see the ZS-05 comment).
     */
    Z3660ETH_WRV(info->regs, ZZ_ETH_TX, pktsize, rc);

    info->tx_busy = 0;			/* release: volatile store, after the rc load */

    if (rc == 0) {
	board->z3660eth_status.packets_sent++;
	board->ifstats.ifs_opackets++;
	if (zp->sap == ETHERTYPE_ARP) board->z3660eth_status.tx_arp++;
	if (zp->sap == ETHERTYPE_IP)  board->z3660eth_status.tx_ip++;
    } else if (rc == 1) {
	board->z3660eth_status.tx_nolink++;	/* no carrier yet; frame dropped */
    } else {
	board->z3660eth_status.tx_errors++;
	board->ifstats.ifs_oerrors++;
    }
    return 1;
}

/* ----------------------------------------------------------------------------
 * RX backlog drain.  Re-reads ZZ_ETH_RX_ADDR every iteration (the cursor only
 * advances on the ZZ_ETH_RX strobe), breaks on the serial sentinel, strobes to
 * free each slot.  Callable from the poll callout, the read service procedure
 * (masked to the callout's IPL 4 there) OR a future ISR.
 *
 * BACKPRESSURE.  A frame is never freed because an upstream queue is full.  The
 * verdict (z3660eth_rx_want) comes from the header alone, BEFORE the slot is
 * released: if a stream that wants the frame cannot take it now, the drain stops
 * and leaves the frame, and everything behind it, in the firmware backlog.  The
 * failed canput() marks that upstream queue QWANTW; when it drains, STREAMS
 * back-enables our read queue and z3660ethrsrv resumes here, usually within the
 * same tick, and otherwise the next poll tick does.  Freeing the frame instead
 * (the old shape) lost every frame past the upstream queue's high-water mark in
 * one drain: on metal 4 in 5 datagrams at 1600/s and the TCP push's retransmits.
 *
 * The hold is bounded (z3660eth.h, Z3660ETH_RX_HOLD_*): past either guard the
 * frame goes to every stream that can take it and is dropped for the rest
 * (couldnt_put), so a stuck stream cannot wedge the interface and the firmware
 * backlog never reaches the TX staging frame or its whole-backlog discard
 * because of a hold.
 * ------------------------------------------------------------------------- */

/*
 * Which streams want this frame -- the same demux as toss_packet_up_stream --
 * and which of them can take it now.  Bit j stands for stream j.  canput() on a
 * full queue also sets QWANTW there, which is what back-enables z3660ethrsrv.
 * Reads only the header (`packet' holds Z3660ETH_RX_PEEK bytes at this point).
 */
static void
z3660eth_rx_want(board_index, packet, wantp, readyp)
int board_index;
unsigned char *packet;
int *wantp, *readyp;
{
    z3660eth_board_t *board = &z3660eth_board[board_index];
    z3660eth_t *zp = board->z3660eth;
    ether_header_t *eh = (ether_header_t *)packet;
    int j, want = 0, ready = 0;

    for (j = 0; j < Z3660ETH_MAXDEV; j++, zp++) {
	if (!zp->q)
	    continue;
	if (!(zp->flags & Z3660ETH_RAW_DATA)) {
	    if (zp->sap != eh->ether_type)
		continue;
	    if (bcmp((char *)eh->ether_dhost,
		     (char *)board->z3660eth_info.paddress, ETH_ADDRESS_SIZE) &&
		bcmp((char *)eh->ether_dhost,
		     (char *)z3660eth_bcast, ETH_ADDRESS_SIZE))
		continue;
	}
	want |= 1 << j;
	if (canput(zp->q->q_next))
	    ready |= 1 << j;
    }
    *wantp = want;
    *readyp = ready;
}

/*
 * Has the firmware backlog reached Z3660ETH_RX_HOLD_SLOTS slots?  `off' is the
 * cursor (the held frame's slot) and `serial' its serial.  The backlog is linear
 * and restarts at slot 0 only when the driver has caught up, so slot k of this
 * round carries serial (serial + k - head); a slot left over from an earlier
 * round carries an older one.  One header read at the limit slot answers it.
 */
static int
z3660eth_rx_backlog_full(info, off, serial)
z3660eth_info_t *info;
unsigned long off;
unsigned short serial;
{
    /*
     * Byte offsets, and the slot distance counted by stepping: a divide or
     * shift by 11 (the 2048-byte slot stride) trips the 060 port's page-
     * geometry gate, which cannot tell a slot stride from a page size.
     */
    unsigned long o = off - ZZ_RXBACKLOG_OFF;
    unsigned long lim = (Z3660ETH_RX_HOLD_SLOTS - 1) * ZZ_FRAME_SIZE;
    unsigned short ahead = 0;
    volatile unsigned char *p;
    unsigned short s;

    if (o >= lim)
	return 1;
    for (; o < lim; o += ZZ_FRAME_SIZE)
	ahead++;			/* at most Z3660ETH_RX_HOLD_SLOTS - 1 */
    p = info->frame + lim;
    z3660eth_inval((unsigned long)p, (unsigned long)ZZ_RX_FRAME_PAD);
    s = (p[2] << 8) | p[3];
    return s == (unsigned short)(serial + ahead);
}

#ifdef Z3660ETH_MODULE
/*
 * The cursor's slot carries the serial of the frame the driver consumed last
 * (`serial'): the ring is empty -- or the firmware and the driver disagree, and
 * then the drain would read "empty" for ever while the firmware fills the
 * other 31 slots and tail-drops (A4000D metal: "backlog 32 fetched 0").
 * Two ways in, both a frame the firmware still counts as unfetched:
 *   - the ETH_RX strobe for that frame never reached ethernet_receive_frame;
 *   - the catch-up in ethernet_receive_frame (10c7501 ethernet.c:734-744)
 *     resets the backlog and only then writes the released serial into slot 0;
 *     an RX interrupt in between lands a new frame in slot 0, whose serial is
 *     then overwritten with the old one.
 * Empty exists only at slot 0 (the firmware moves the cursor to a slot k > 0
 * only onto a frame), so at k > 0 this is always the lost strobe.  At slot 0
 * slot 1 decides: a frame there is serial + 1 (lost strobe) or serial + 2 (the
 * overwritten frame was serial + 1); a slot left from an earlier round is
 * older.  Slot 0 is read again after slot 1: the firmware writes slot 0 before
 * slot 1 in a round, so a frame landing between the reads is seen there.
 */
static int
z3660eth_rx_wedged(info, off, serial)
z3660eth_info_t *info;
unsigned long off;
unsigned short serial;
{
    volatile unsigned char *p;
    unsigned short gap;

    if (off != ZZ_RXBACKLOG_OFF) {
	z3660eth_rx_resync_last = off - ZZ_RXBACKLOG_OFF;
	return 1;
    }
    p = info->frame + ZZ_FRAME_SIZE;
    z3660eth_inval((unsigned long)p, (unsigned long)ZZ_RX_FRAME_PAD);
    gap = (unsigned short)(((p[2] << 8) | p[3]) - serial);
    if (gap != 1 && gap != 2)
	return 0;
    p = info->frame;
    z3660eth_inval((unsigned long)p, (unsigned long)ZZ_RX_FRAME_PAD);
    if ((unsigned short)((p[2] << 8) | p[3]) != serial)
	return 0;
    z3660eth_rx_resync_last = gap;
    return 1;
}
#endif

static void
z3660eth_drain(board_index)
int board_index;
{
    z3660eth_board_t *board = &z3660eth_board[board_index];
    z3660eth_info_t *info = &board->z3660eth_info;
    static unsigned char rxbuff[MAX_BUFFER_LENGTH];
    volatile unsigned char *slot;
    unsigned long off;
    unsigned short serial;
    int len, loop = 0, want, ready;
#ifdef Z3660ETH_MODULE
    int resynced = 0;
#endif

    if (info->regs == 0)
	return;
    board->z3660eth_status.drain_calls++;

    while (++loop <= 256) {
	Z3660ETH_RDA(info->regs, ZZ_ETH_RX_ADDR, off);	/* ZS-05: W $194 -> R $1A4 rises */

	if (off < ZZ_RXBACKLOG_OFF ||
	    off >= ZZ_RXBACKLOG_OFF + ZZ_RX_MAX_SLOTS * ZZ_FRAME_SIZE) {
	    board->z3660eth_status.rx_overrun++;
	    break;
	}
	slot = info->frame + (off - ZZ_RXBACKLOG_OFF);

	/*
	 * Invalidate the header line before reading it, every iteration.  The
	 * firmware publishes the serial LAST (ethernet.c: memcpy payload, then
	 * len at +0..1, then serial at +2..3) and rewrites it again at strobe
	 * time when the backlog wraps -- so the header may never be read from a
	 * line that survived a strobe.  `slot' needs no barrier against the
	 * cursor read above: it is COMPUTED from it, so the address does not
	 * exist until that load has returned.
	 */
	z3660eth_inval((unsigned long)slot, (unsigned long)ZZ_RX_FRAME_PAD);
	serial = (slot[2] << 8) | slot[3];
	if (serial == info->last_serial) {
#ifdef Z3660ETH_MODULE
	    /* intr=6 only, once per drain: step past it, deliver nothing */
	    if (z3660eth_intr_mode == 6 && !resynced &&
		z3660eth_rx_wedged(info, off, serial)) {
		resynced = 1;
		z3660eth_rx_resyncs++;
		Z3660ETH_RX_STROBE(info->regs);
		z3660eth_sync();
		continue;
	    }
#endif
	    info->rx_held = 0;		/* ring drained (a held frame, if any, */
	    break;			/* went with a firmware backlog reset) */
	}

	len = (slot[0] << 8) | slot[1];
	board->z3660eth_status.last_serial = serial;
	board->z3660eth_status.last_rx_len = len;

	if (len < ETH_HEADER_SIZE || len > MAX_BUFFER_LENGTH) {
	    board->z3660eth_status.rx_bad_size++;
	    board->z3660eth_status.rx_errors++;
	    board->ifstats.ifs_ierrors++;
	    info->last_serial = serial;
	    info->rx_held = 0;
	    Z3660ETH_RX_STROBE(info->regs);
	    z3660eth_sync();
	    continue;				/* payload never read: no invalidate */
	}

	/*
	 * Only now, AFTER the serial has certified the payload, invalidate it.
	 * The outward 16-byte rounding covers the header line (already consumed)
	 * and the slot's unused tail -- both device-written, never CPU-written,
	 * so the invalidate can discard nothing.  rxbuff[] and the mblk it feeds
	 * are NOT maintained: single alias, CPU only, never seen by the device.
	 * The header comes first, for the verdict; the rest only if a stream
	 * takes the frame (a frame nobody wants is never copied in full).
	 */
	z3660eth_inval((unsigned long)(slot + ZZ_RX_FRAME_PAD), (unsigned long)len);
	bcopy((caddr_t)(slot + ZZ_RX_FRAME_PAD), (caddr_t)rxbuff,
	      min(len, Z3660ETH_RX_PEEK));
	z3660eth_rx_want(board_index, rxbuff, &want, &ready);

	if (want & ~ready) {
	    /* a stream that wants it is full: hold, unless a guard has tripped */
	    if (!info->rx_held || info->rx_hold_serial != serial) {
		info->rx_held = 1;
		info->rx_hold_serial = serial;
		info->rx_hold_since = (long)lbolt;
	    }
	    if (z3660eth_rx_backlog_full(info, off, serial))
		z3660eth_rx_force_slots++;
	    else if ((long)lbolt - info->rx_hold_since >= Z3660ETH_RX_HOLD_TICKS)
		z3660eth_rx_force_ticks++;
	    else {
		z3660eth_rx_holds++;
		break;				/* leave it in the ring */
	    }
	}

	if ((want & ready) && len > Z3660ETH_RX_PEEK)
	    bcopy((caddr_t)(slot + ZZ_RX_FRAME_PAD + Z3660ETH_RX_PEEK),
		  (caddr_t)(rxbuff + Z3660ETH_RX_PEEK), len - Z3660ETH_RX_PEEK);

	info->last_serial = serial;
	info->rx_held = 0;
	Z3660ETH_RX_STROBE(info->regs);	/* advance/free the slot (ZS-05: armed) */
	z3660eth_sync();		/* next cursor read must not pass the strobe */

	board->z3660eth_status.packets_received++;
	board->ifstats.ifs_ipackets++;

	/*
	 * NOTE (Q4, ETHERNET-SCOPING.md): `len` is the firmware-reported frame
	 * length.  Whether it includes the 4-byte FCS is real-HW-confirmable; if
	 * a one-frame probe shows trailing FCS, subtract ETH_CRC_LEN here.  The
	 * scoping verdict is "do NOT subtract by default" -- delivered as-is.
	 */
	toss_packet_up_stream(rxbuff, board_index, len, ready);
    }
}

/* The clock-level poll callout: drain RX, then any deferred TX, then re-arm. */
static void
z3660eth_poll(arg)
caddr_t arg;
{
    int board_index = (int)(long)arg;
    z3660eth_board_t *board = &z3660eth_board[board_index];
    z3660eth_info_t *info = &board->z3660eth_info;

    if (panicstr)
	return;

    if (board->z3660eth_status.board_state == Z3660ETH_BOARD_RUNNING) {
#ifndef Z3660ETH_MODULE
	z3660eth_drain(board_index);
#else
	z3660eth_rx_work(board_index);	/* the drain, and intr=6's re-enable */
#endif
	z3660eth_tx_drain(board_index);
    }
    if (info->poll_running)
	info->poll_id = timeout(z3660eth_poll, arg, Z3660ETH_POLL_TICKS);
}

/*
 * Read service procedure.  Nothing is ever queued on the read side: STREAMS
 * back-enables this queue when an upstream queue that refused a frame (the
 * canput in z3660eth_rx_want) has drained below its low-water mark, and this
 * resumes the drain then, instead of a tick later.  It runs from queuerun,
 * outside the poll callout, so the drain is masked here to the callout's own
 * IPL 4: the two drainers never interleave on the ring, rxbuff or last_serial.
 * Holding IPL 4 across the drain is what the callout does already.
 */
static int
z3660ethrsrv(q)
queue_t *q;
{
    z3660eth_t *zp = (z3660eth_t *)q->q_ptr;
    z3660eth_board_t *board;
    int s;

    if (zp == NULL || panicstr)
	return 0;
    board = &z3660eth_board[zp->board_index];
    s = splz3660eth();
    if (board->z3660eth_status.board_state == Z3660ETH_BOARD_RUNNING &&
	board->z3660eth_info.rx_held) {
	z3660eth_rx_resumed++;
	z3660eth_drain(zp->board_index);
    }
    splx(s);
    return 0;
}

/*
 * Drain frames deferred by xmit (txwin-busy).  Mirrors hydra transmit_interrupt.
 *
 * A stream that cannot transmit right now ends ITS drain (break), not the whole
 * sweep: `return` here -- the inherited hydra shape -- starved every stream after
 * the first blocked one for a full poll tick, even though the blocking condition
 * (info->tx_busy, or regs == 0) is per-board and the next stream would simply
 * defer too.  The cost of continuing is one getq/putbq pair per remaining stream
 * (Z3660ETH_MAXDEV is 5); the cost of returning was a whole tick of head-of-line
 * blocking for every other bound SAP.
 */
static void
z3660eth_tx_drain(board_index)
int board_index;
{
    z3660eth_t *zp = z3660eth_board[board_index].z3660eth;
    mblk_t *mp;
    int n;

    for (n = 0; n < Z3660ETH_MAXDEV; n++, zp++) {
	if (zp->q) {
	    queue_t *wrq = WR(zp->q);
	    while ((mp = getq(wrq)) != NULL) {
		if (!z3660ethproto(wrq, mp)) {
		    putbq(wrq, mp);
		    break;		/* this stream only -- try the next */
		}
	    }
	}
    }
}

/*
 * Interrupt service for a future interrupt-driven RX path (not wired into
 * kernel.c by default -- AMIX has no level-6 driver hook; see Q1).  Polls the
 * firmware INT_STATUS, acks ETH, and drains.
 *
 * WARNING: shares the static rxbuff in z3660eth_drain with the poll callout and
 * z3660ethrsrv.  If this ISR is ever registered (int2_tbl via board-mod, or an
 * int6_tbl change), DISABLE the poll first and check that z3660ethrsrv's mask
 * still covers its level -- do not run two drainers concurrently.
 */
#ifndef Z3660ETH_MODULE
void
z3660ethintr()
{
    int i;

    if (panicstr)
	return;

    for (i = 0; i < Z3660ETH_MAXBOARDS; i++) {
	z3660eth_board_t *board = &z3660eth_board[i];
	z3660eth_info_t *info = &board->z3660eth_info;

	if (board->z3660eth_status.board_state == Z3660ETH_BOARD_RUNNING &&
	    info->regs != 0) {
	    unsigned long st;

	    Z3660ETH_RDA(info->regs, ZZ_INT_STATUS, st);
	    if (st & ZZ_INT_ETH) {
		Z3660ETH_CONFIG(info->regs, ZZ_CONFIG_ACK_ETH);
		z3660eth_drain(i);
	    }
	}
    }
}
#endif /* !Z3660ETH_MODULE: the module's level-6 handler is z3660eth_int6 */

/* ----------------------------------------------------------------------------
 * DLPI protocol engine -- the seven primitives (Style-1 connectionless
 * ethernet), from hydra.  DL_UNITDATA_REQ feeds z3660ethxmit.
 *
 * Returns 1 when the request is done with (answered, sent or dropped), 0
 * when it must wait and stays the caller's, untouched: both transmit paths
 * busy, or no memory for the answer.  The caller queues it (wput) or puts it
 * back (wsrv, z3660eth_tx_drain), and the poll tick runs the queues again, so
 * a request whose answer found no memory is answered later instead of never
 * (slink, ifup and dhcpc wait for the answer).  A state changes only once its
 * answer exists, so a retried request acts once.
 * ------------------------------------------------------------------------- */

/* DL_OK_ACK for `prim'; 0 when there is no memory */
static int
z3660eth_ok_ack(q, mp, prim)
queue_t *q;
mblk_t *mp;
ulong prim;
{
    mblk_t *a;
    dl_ok_ack_t *okp;

    if (!(a = allocb(sizeof(dl_ok_ack_t), BPRI_MED)))
	return 0;
    okp = (dl_ok_ack_t *)a->b_wptr;
    a->b_datap->db_type = M_PCPROTO;
    okp->dl_primitive = DL_OK_ACK;
    okp->dl_correct_primitive = prim;
    a->b_wptr += sizeof(dl_ok_ack_t);
    freemsg(mp);
    qreply(q, a);
    return 1;
}

/*
 * DL_ERROR_ACK naming the offending primitive; 0 when there is no memory.
 * Unknown primitives get DL_BADPRIM: silently freeing them (the inherited
 * behaviour) left the DLS user waiting for an ack that never came.
 */
static int
z3660eth_error_ack(q, mp, prim, err)
queue_t *q;
mblk_t *mp;
ulong prim, err;
{
    mblk_t *a;
    dl_error_ack_t *ep;

    if (!(a = allocb(sizeof(dl_error_ack_t), BPRI_MED)))
	return 0;
    ep = (dl_error_ack_t *)a->b_wptr;
    a->b_datap->db_type = M_PCPROTO;
    ep->dl_primitive = DL_ERROR_ACK;
    ep->dl_error_primitive = prim;
    ep->dl_errno = err;
    ep->dl_unix_errno = 0;
    a->b_wptr += sizeof(dl_error_ack_t);
    freemsg(mp);
    qreply(q, a);
    return 1;
}

static int
z3660ethproto(q, mp)
queue_t *q;
mblk_t *mp;
{
    register z3660eth_t *zp = (z3660eth_t *)q->q_ptr;
    z3660eth_board_t *board;
    ulong prim;

    /* a message too short to hold a primitive is dropped unread */
    if (zp == NULL || blklen(mp) < (int)sizeof(ulong)) {
	freemsg(mp);
	return 1;
    }
    board = &z3660eth_board[zp->board_index];
    prim = ((union DL_primitives *)mp->b_rptr)->dl_primitive;

    switch (prim) {
    case DL_UNITDATA_REQ:
	return z3660ethxmit(q, mp);

    case DL_ATTACH_REQ:
	if (!z3660eth_ok_ack(q, mp, prim))
	    return 0;
	zp->state = DL_UNBOUND;
	return 1;

    case DL_DETACH_REQ:
	if (!z3660eth_ok_ack(q, mp, prim))
	    return 0;
	zp->state = DL_UNATTACHED;
	return 1;

    case DL_UNBIND_REQ:
	if (!z3660eth_ok_ack(q, mp, prim))
	    return 0;
	zp->state = DL_UNBOUND;
	zp->sap = 0;
	return 1;

    case DL_BIND_REQ:
    {
	dl_bind_req_t *reqp = (dl_bind_req_t *)mp->b_rptr;
	dl_bind_ack_t *ackp;
	mblk_t *a;
	ulong sap;

	if (blklen(mp) < (int)sizeof(dl_bind_req_t))
	    return z3660eth_error_ack(q, mp, prim, (ulong)DL_BADPRIM);
	sap = reqp->dl_sap;
	if (sap > 0xFFFF)		/* an ethertype is 16 bits */
	    return z3660eth_error_ack(q, mp, prim, (ulong)DL_BADSAP);
	if (!(a = allocb(sizeof(*ackp) + ETH_ADDRESS_SIZE, BPRI_MED)))
	    return 0;
	a->b_datap->db_type = M_PCPROTO;
	ackp = (dl_bind_ack_t *)a->b_wptr;
	ackp->dl_primitive = DL_BIND_ACK;
	ackp->dl_sap = sap;
	ackp->dl_addr_length = ETH_ADDRESS_SIZE;
	ackp->dl_addr_offset = sizeof(*ackp);
	ackp->dl_max_conind = 0;
	ackp->dl_growth = 0;
	a->b_wptr += sizeof(*ackp);
	bcopy((caddr_t)board->z3660eth_info.paddress, (caddr_t)a->b_wptr,
	      ETH_ADDRESS_SIZE);
	a->b_wptr += ETH_ADDRESS_SIZE;
	zp->sap = (unsigned short)sap;
	zp->state = DL_IDLE;
	board->z3660eth_status.last_bound_sap = zp->sap;
	freemsg(mp);
	qreply(q, a);
	return 1;
    }

    case DL_INFO_REQ:
    {
	dl_info_ack_t *ackp;
	mblk_t *a;

	if (!(a = allocb(sizeof(dl_info_ack_t) + ETH_ADDRESS_SIZE, BPRI_MED)))
	    return 0;
	a->b_datap->db_type = M_PCPROTO;
	ackp = (dl_info_ack_t *)a->b_wptr;
	ackp->dl_primitive = DL_INFO_ACK;
	ackp->dl_max_sdu = ETH_MAXDATA;
	ackp->dl_min_sdu = 1;
	ackp->dl_addr_length = ETH_ADDRESS_SIZE;
	ackp->dl_mac_type = DL_ETHER;
	ackp->dl_reserved = 0;
	ackp->dl_current_state = zp->state;
	ackp->dl_max_idu = ETH_MAXDATA;
	ackp->dl_service_mode = DL_CLDLS;
	ackp->dl_qos_length = 0;
	ackp->dl_qos_offset = 0;
	ackp->dl_qos_range_length = 0;
	ackp->dl_qos_range_offset = 0;
	ackp->dl_provider_style = DL_STYLE1;
	ackp->dl_growth = 0;
	if (zp->state == DL_IDLE) {
	    ackp->dl_addr_offset = sizeof(dl_info_ack_t);
	    a->b_wptr += sizeof(dl_info_ack_t);
	    bcopy((caddr_t)board->z3660eth_info.paddress, (caddr_t)a->b_wptr,
		  ETH_ADDRESS_SIZE);
	    a->b_wptr += ETH_ADDRESS_SIZE;
	} else {
	    ackp->dl_addr_offset = 0;
	    a->b_wptr += sizeof(dl_info_ack_t);
	}
	freemsg(mp);
	qreply(q, a);
	return 1;
    }

    default:
	return z3660eth_error_ack(q, mp, prim, (ulong)DL_BADPRIM);
    }
}

/* ----------------------------------------------------------------------------
 * RX -> DLPI delivery.  SAP demux, own-MAC/broadcast filter, DL_UNITDATA_IND.
 * Adapted from hydra/aen toss_packet_up_stream.  `count` is the full frame length
 * (header + payload); z3660eth_drain has already range-checked it to
 * [ETH_HEADER_SIZE, MAX_BUFFER_LENGTH], so `length` below is in [0, 1504].
 *
 * `ready` is z3660eth_rx_want's verdict, taken before the slot was released:
 * bit j set = stream j can take the frame.  The drain releases a frame with a
 * clear bit for a stream that wants it only past a hold guard, so couldnt_put
 * counts exactly those.  The payload in `packet` is present only when some
 * wanting stream is ready; nothing here reads it otherwise.
 *
 * NO TRAILER DECODE -- deliberately.  The stock aen/hydra ancestor decoded the
 * 4.2BSD trailer encapsulation (ethertype 0x1000..0x1010) here; that arm was
 * inherited verbatim and has been DELETED because it was doubly unsafe:
 *   * length = (ethertype - ETHERTYPE_TRAIL) * 512 reaches 8192, and the trailer
 *     count word was then read at packet[ETH_HEADER_SIZE + length + ETH_TYPE_SIZE]
 *     = up to offset 8208 of the 1518-byte rxbuff -- a ~6.7 KB out-of-bounds read;
 *   * the resulting trailn could be NEGATIVE, so allocb(length + trailn) was
 *     smaller than the following bcopy(..., length) -- an mblk heap overflow.
 * It was dead for legitimate traffic (SVR4 IP never negotiates trailers, open()
 * advertises IFF_NOTRAILERS, and bring-up is `ifconfig zen0 ... -trailers`), but
 * it was reachable by any crafted frame off the wire.  Trailer-tagged frames now
 * take the ordinary path: sap stays 0x1000..0x1010, no stream binds those SAPs,
 * so they are counted in rx_no_sap and dropped.  Every other ethertype (IP 0x0800,
 * ARP 0x0806, ...) already took the else-arm, so normal RX is byte-for-byte
 * unchanged.  Do not reintroduce a decode arm.
 * ------------------------------------------------------------------------- */
static void
toss_packet_up_stream(packet, board_index, count, ready)
char *packet;
int board_index, count, ready;
{
    int j, length;
    unsigned short sap;
    z3660eth_board_t *board = &z3660eth_board[board_index];
    z3660eth_info_t *info = &board->z3660eth_info;
    z3660eth_t *zp = board->z3660eth;
    ether_header_t *packet_header = (ether_header_t *)packet;
    int sap_matched = 0;

    sap = packet_header->ether_type;
    board->z3660eth_status.last_rx_sap = sap;
    if (sap == ETHERTYPE_ARP) board->z3660eth_status.rx_arp_seen++;
    if (sap == ETHERTYPE_IP)  board->z3660eth_status.rx_ip_seen++;

    length = count - ETH_HEADER_SIZE;

    for (j = 0; j < Z3660ETH_MAXDEV; j++, zp++) {
	mblk_t *mp = (mblk_t *)NULL;

	if (!zp->q)
	    continue;

	if (zp->flags & Z3660ETH_RAW_DATA) {
	    if (ready & (1 << j)) {
		if ((mp = allocb(count, BPRI_MED)) != NULL) {
		    mp->b_datap->db_type = M_DATA;
		    bcopy((caddr_t)packet, (caddr_t)mp->b_wptr, count);
		    mp->b_wptr += count;
		    putnext(zp->q, mp);
		} else
		    board->z3660eth_status.allocbs_failed++;
	    } else
		board->z3660eth_status.couldnt_put++;
	} else if (zp->sap == sap) {
	    sap_matched = 1;

	    if (bcmp((char *)packet_header->ether_dhost,
		     (char *)info->paddress, ETH_ADDRESS_SIZE) &&
		bcmp((char *)packet_header->ether_dhost,
		     (char *)z3660eth_bcast, sizeof(z3660eth_bcast))) {
		board->z3660eth_status.rx_not_for_us++;
		continue;
	    }

	    if (ready & (1 << j)) {
		if ((mp = allocb(sizeof(union DL_primitives) +
				 (2 * ETH_ADDRESS_SIZE), BPRI_MED)) != NULL &&
		    (mp->b_cont = allocb(length, BPRI_MED)) != NULL) {
		    register dl_unitdata_ind_t *dp =
			(dl_unitdata_ind_t *)mp->b_wptr;

		    dp->dl_primitive = DL_UNITDATA_IND;
		    dp->dl_dest_addr_length = ETH_ADDRESS_SIZE;
		    dp->dl_dest_addr_offset = sizeof(union DL_primitives);
		    dp->dl_src_addr_length = ETH_ADDRESS_SIZE;
		    dp->dl_src_addr_offset =
			sizeof(union DL_primitives) + ETH_ADDRESS_SIZE;
		    dp->dl_reserved = 0;

		    bcopy((caddr_t)&packet_header->ether_dhost,
			  (caddr_t)mp->b_wptr + dp->dl_dest_addr_offset,
			  ETH_ADDRESS_SIZE);
		    bcopy((caddr_t)&packet_header->ether_shost,
			  (caddr_t)mp->b_wptr + dp->dl_src_addr_offset,
			  ETH_ADDRESS_SIZE);
		    mp->b_wptr += sizeof(union DL_primitives) +
			(2 * ETH_ADDRESS_SIZE);
		    mp->b_datap->db_type = M_PROTO;

		    bcopy((caddr_t)&packet[ETH_HEADER_SIZE],
			  (caddr_t)mp->b_cont->b_wptr, length);
		    mp->b_cont->b_wptr += length;
		    mp->b_cont->b_datap->db_type = M_DATA;

		    putnext(zp->q, mp);
		    board->z3660eth_status.rx_delivered++;
		} else {
		    board->z3660eth_status.allocbs_failed++;
		    if (mp)
			freemsg(mp);
		}
	    } else
		board->z3660eth_status.couldnt_put++;
	}
    }

    if (!sap_matched)
	board->z3660eth_status.rx_no_sap++;
}

/* ----------------------------------------------------------------------------
 * ioctls: SIOC*IFFLAGS ack, board count, config + status snapshots.
 * ------------------------------------------------------------------------- */

/*
 * NAK an M_IOCTL the way the rest of the driver does (M_IOCNAK + errno back up
 * the read side), dropping any data block still attached to it.
 */
static void
z3660eth_ioc_nak(q, mp, err)
queue_t *q;
mblk_t *mp;
int err;
{
    register struct iocblk *iocbp = (struct iocblk *)mp->b_rptr;

    if (mp->b_cont) {
	freemsg(mp->b_cont);
	mp->b_cont = NULL;
    }
    mp->b_datap->db_type = M_IOCNAK;
    iocbp->ioc_count = 0;
    iocbp->ioc_rval = 0;
    iocbp->ioc_error = err;
    putnext(RD(q), mp);
}

/*
 * Fetch the user-address argument of a TRANSPARENT M_IOCTL out of its b_cont,
 * with the checks stock aen.c omits.  aen (and this driver before this change)
 * did an unconditional
 *	caddr_t arg = *(caddr_t *)mp->b_cont->b_rptr;
 * so a malformed ioctl -- an M_IOCTL with NO b_cont at all, which is exactly what
 * a non-TRANSPARENT I_STR ioctl carrying zero bytes of data looks like -- was a
 * kernel NULL-deref reachable from an unprivileged ioctl() on /dev/zen0.  A
 * b_cont shorter than a pointer would likewise over-read it.
 *
 * Returns 1 with *argp set (0 for the non-TRANSPARENT case, where there is no
 * user address to fetch and the caller does not use it), or 0 => the caller must
 * NAK with EINVAL.
 */
static int
z3660eth_ioc_arg(mp, iocbp, argp)
mblk_t *mp;
struct iocblk *iocbp;
caddr_t *argp;
{
    *argp = (caddr_t)0;

    if (iocbp->ioc_count != TRANSPARENT)
	return 1;
    if (mp->b_cont == NULL || blklen(mp->b_cont) < (int)sizeof(caddr_t))
	return 0;
    *argp = *(caddr_t *)mp->b_cont->b_rptr;
    return 1;
}

static void
z3660ethioctl(q, mp)
queue_t *q;
mblk_t *mp;
{
    register struct iocblk *iocbp = (struct iocblk *)mp->b_rptr;
    register z3660eth_t *zp = (z3660eth_t *)q->q_ptr;
    register z3660eth_board_t *board = &z3660eth_board[zp->board_index];

    /*
     * M_IOCDATA: the stream head's reply to a prior M_COPYOUT/M_COPYIN.  We only
     * ever issue M_COPYOUT (cp_private==0), so just ack the completion -- never
     * fall through to the command switch (its b_cont is NULL after a copyout, so
     * re-reading the user arg would NULL-deref).  Mirrors aen/hydra.
     */
    if (mp->b_datap->db_type == M_IOCDATA) {
	register struct copyresp *csp = (struct copyresp *)mp->b_rptr;
	if (csp->cp_rval) {		/* copyout failed */
	    freemsg(mp);
	    return;
	}
	mp->b_datap->db_type = M_IOCACK;
	freemsg(unlinkb(mp));
	iocbp->ioc_count = 0;
	iocbp->ioc_rval = 0;
	iocbp->ioc_error = 0;
	putnext(RD(q), mp);
	return;
    }

    switch (iocbp->ioc_cmd) {
    case SIOCSIFFLAGS:
    case SIOCGIFFLAGS:
	mp->b_datap->db_type = M_IOCACK;
	putnext(RD(q), mp);
	return;

    case Z3660ETH_NUMBER_OF_BOARDS:
    {
	caddr_t arg;

	if (!z3660eth_ioc_arg(mp, iocbp, &arg)) {
	    z3660eth_ioc_nak(q, mp, EINVAL);
	    return;
	}
	if (mp->b_cont) {
	    freemsg(mp->b_cont);
	    mp->b_cont = NULL;
	}
	if (!(mp->b_cont = allocb(sizeof(int), BPRI_MED))) {
	    z3660eth_ioc_nak(q, mp, ENOMEM);
	    return;
	}
	*(int *)mp->b_cont->b_rptr = z3660eth_number_of_boards;
	mp->b_cont->b_wptr += sizeof(int);
	if (iocbp->ioc_count == TRANSPARENT) {
	    struct copyreq *creq = (struct copyreq *)mp->b_rptr;
	    mp->b_datap->db_type = M_COPYOUT;
	    creq->cq_addr = arg;
	    mp->b_wptr = mp->b_rptr + sizeof *creq;
	    creq->cq_size = sizeof(int);
	    creq->cq_flag = 0;
	    creq->cq_private = (mblk_t *)0;
	} else {
	    iocbp->ioc_count = sizeof(int);
	    mp->b_datap->db_type = M_IOCACK;
	}
	putnext(RD(q), mp);
	return;
    }

    case Z3660ETH_GET_STATUS:
    {
	caddr_t arg;
	int s;

	if (!z3660eth_ioc_arg(mp, iocbp, &arg)) {
	    z3660eth_ioc_nak(q, mp, EINVAL);
	    return;
	}
	if (mp->b_cont) {
	    freemsg(mp->b_cont);
	    mp->b_cont = NULL;
	}
	if (!(mp->b_cont = allocb(sizeof(z3660eth_status_t), BPRI_MED))) {
	    z3660eth_ioc_nak(q, mp, ENOMEM);
	    return;
	}
	/*
	 * M3: one consistent snapshot.  The poll callout bumps these counters
	 * (RX drain, deferred TX, tx_nolink); unmasked, a tick mid-copy yields a
	 * torn record (packets_received and if_ipackets from different ticks).  108 bytes of
	 * moves; allocb stays outside the window.
	 */
	s = splz3660eth();
	board->z3660eth_status.if_ipackets = board->ifstats.ifs_ipackets;
	board->z3660eth_status.if_opackets = board->ifstats.ifs_opackets;
	board->z3660eth_status.if_ierrors = board->ifstats.ifs_ierrors;
	board->z3660eth_status.if_oerrors = board->ifstats.ifs_oerrors;
	*(z3660eth_status_t *)mp->b_cont->b_rptr = board->z3660eth_status;
	splx(s);
	mp->b_cont->b_wptr += sizeof(z3660eth_status_t);
	if (iocbp->ioc_count == TRANSPARENT) {
	    struct copyreq *creq = (struct copyreq *)mp->b_rptr;
	    mp->b_datap->db_type = M_COPYOUT;
	    creq->cq_addr = arg;
	    mp->b_wptr = mp->b_rptr + sizeof *creq;
	    creq->cq_size = sizeof(z3660eth_status_t);
	    creq->cq_flag = 0;
	    creq->cq_private = (mblk_t *)0;
	} else {
	    iocbp->ioc_count = sizeof(z3660eth_status_t);
	    mp->b_datap->db_type = M_IOCACK;
	}
	putnext(RD(q), mp);
	return;
    }

    /*
     * Declared in z3660ethuser.h but never implemented.  Given their own case
     * labels rather than left to fall into the default arm so the state is
     * visible at the point a future implementor will look: these are recognised
     * commands with no implementation, not unknown commands.  Behaviour is the
     * same EINVAL NAK either way.
     */
    case Z3660ETH_CLEAR_STATUS:
    case Z3660ETH_GET_CONFIG:
	z3660eth_ioc_nak(q, mp, EINVAL);
	return;

    default:
	z3660eth_ioc_nak(q, mp, EINVAL);
	return;
    }
}

/*
 * Boot init.  NOT registered in init_tbl (lazy-open model, like aen) so the
 * GEM-less WinUAE build box boots cleanly and open() simply ENXIOs.  Provided
 * for completeness / future use.
 */
#ifndef Z3660ETH_MODULE
void
z3660ethinit()
{
    z3660eth_autoconfig();
}
#endif /* the module's z3660eth_load does this */

#ifdef Z3660ETH_MODULE
/* ----------------------------------------------------------------------------
 * The module form (kernel/dlm docs/contracts/C3-6-driver-to-module.md, version 1,
 * section 2).  Built with -DZ3660ETH_MODULE, once per kernel line (k30, k46);
 * without it this file is the static driver, byte for byte.  The ABI kit's
 * mkmod adds .moddata (module/Master) and modfix the section type.
 *
 *   class=boot, unload=never, majors=c:51: the core registers major 51 from
 *   z3660eth_drvdata; no code here touches cdevsw.  The interface goes on the
 *   stock list with if_attach(), never by linking into ifstats.
 *
 * INTERRUPTS.  Polled stays the default (intr=0): the poll callout drains, as in
 * the static driver.  With intr=6 the first open attaches z3660eth_int6 to the
 * level-6 chain (and z3660eth_int2 to the level-2 chain when intrl2=1), raises
 * the chain once from software as a self-test, and only then enables the
 * board's ETH interrupt.  Any failure leaves it polled.
 *
 * THE LEVEL-6 RULE (C3-6 section 1.3).  No spl masks level 6 in these kernels
 * (spl5-spl7 raise to 4), so z3660eth_int6 calls no DDI function: it reads
 * INT_STATUS, writes ZZ_CONFIG_DISABLE (which both acknowledges the ETH
 * interrupt and masks it: the firmware clears it and stops re-raising,
 * rtg.c REG_ZZ_CONFIG), records int_pending, and with intrl2 raises PORTS
 * (INTREQ = SETCLR|PORTS).  The drain runs at IPL 4: in the level-2 handler
 * under splz3660eth(), or in the next poll tick (itself at IPL 4).  Either way
 * z3660eth_rx_work clears int_pending and re-enables the board.  int_pending is
 * set only with the board's interrupt already off, so the lower half reads and
 * clears it under the board's mask.  A frame that arrives while the interrupt
 * is off is not lost: the firmware re-raises while the backlog is non-empty
 * (rtg.c ethernet_thread), and the poll tick drains every tick in all modes.
 * With intr=6 the drain also resyncs a ring whose cursor slot carries the
 * serial it consumed last while the firmware holds a backlog
 * (z3660eth_rx_wedged, above z3660eth_drain).
 * ------------------------------------------------------------------------- */

#define Z3660ETH_MAJOR		51	/* = .moddata majors=c:51, the registry's */
#define AMIGA_INTREQ		0xDFF09C	/* Paula INTREQ, identity-mapped (like VPOSR) */
#define INTREQ_SETCLR		0x8000
#define INTREQ_EXTER		0x2000	/* level 6 */
#define INTREQ_PORTS		0x0008	/* level 2 */
#define Z3660ETH_SELFTEST_SPIN	200000	/* polls of the level-6 test flag */
#define Z3660ETH_SELFTEST_TICKS	4	/* one-tick sleeps for the level-2 flag */

#ifdef Z3660ETH_HOSTTEST
extern void	zz_host_raise();
#define RAISE_INTREQ(bits)	zz_host_raise(bits)
#else
#define RAISE_INTREQ(bits) \
	(*(volatile unsigned short *)AMIGA_INTREQ = (unsigned short)(INTREQ_SETCLR | (bits)))
#endif

/*
 * Level 6, called on every INT6 (CIA-B and the firmware alike) with the board
 * as its argument.  NO DDI CALL, NO spl, NO STREAMS: board registers and this
 * driver's own variables only.  Returns nonzero only when this board raised it.
 */
static int
z3660eth_int6(arg)
char *arg;
{
    z3660eth_board_t *board = (z3660eth_board_t *)arg;
    volatile unsigned char *regs = board->z3660eth_info.regs;
    unsigned long st;

    if (z3660eth_l6_test) {		/* the self-test's software EXTER */
	if (z3660eth_intrl2) {
	    z3660eth_l2_test = 1;	/* set before l6_test clears: no gap */
	    RAISE_INTREQ(INTREQ_PORTS);
	}
	z3660eth_l6_test = 0;
	return 1;
    }
    if (regs == 0)
	return 0;
    Z3660ETH_RDA(regs, ZZ_INT_STATUS, st);	/* ZS-05: the predecessor is anyone's */
    if (st == 0xFFFFFFFF || (st & ZZ_INT_ETH) == 0)
	return 0;
    Z3660ETH_CONFIG(regs, ZZ_CONFIG_DISABLE);	/* acknowledge and mask (armed) */
    if (z3660eth_int_on) {
	z3660eth_int_on = 0;
	z3660eth_int_pending = 1;
	z3660eth_int6_n++;
	if (z3660eth_intrl2)
	    RAISE_INTREQ(INTREQ_PORTS);
    }
    return 1;
}

/*
 * Level 2, called on every PORTS interrupt: returns at once unless the level-6
 * handler left work.  The drain runs at IPL 4 (splz3660eth), as the poll
 * callout and z3660ethrsrv run it, so the three never interleave.
 */
static int
z3660eth_int2(arg)
char *arg;
{
    z3660eth_board_t *board = (z3660eth_board_t *)arg;
    int s;

    if (z3660eth_l2_test) {
	z3660eth_l2_test = 0;
	return 1;
    }
    if (!z3660eth_int_pending)
	return 0;
    s = splz3660eth();
    if (board->z3660eth_status.board_state == Z3660ETH_BOARD_RUNNING) {
	z3660eth_int2_n++;
	z3660eth_rx_work(0);
    } else
	z3660eth_int_pending = 0;	/* closed: the next open re-enables */
    splx(s);
    return 1;
}

/*
 * The RX lower half, at IPL 4 (the poll callout, or z3660eth_int2).  A set
 * int_pending means the level-6 handler has already turned the board's
 * interrupt off, so it is cleared here under the board's mask, the backlog is
 * drained, and then the interrupt goes back on.  A clear one is a plain drain.
 */
static void
z3660eth_rx_work(board_index)
int board_index;
{
    z3660eth_board_t *board = &z3660eth_board[board_index];
    z3660eth_info_t *info = &board->z3660eth_info;

    if (!z3660eth_int_pending) {
	z3660eth_drain(board_index);
	return;
    }
    z3660eth_int_pending = 0;
    z3660eth_drain(board_index);
    if (z3660eth_intr_mode == 6 && info->regs &&
	board->z3660eth_status.board_state == Z3660ETH_BOARD_RUNNING) {
	z3660eth_int_on = 1;		/* before the enable: see z3660eth_int6 */
	Z3660ETH_CONFIG(info->regs, ZZ_CONFIG_ENABLE);
    }
}

/*
 * intr=6, once per module life: attach the handlers and raise the chain from
 * software (INTREQ EXTER, as the firmware's INT6 arrives; p6int acknowledges
 * it and calls the stock CIA-B handler first, as on every firmware INT6).
 * The test passes when the level-6 handler took its flag and, with intrl2,
 * the level-2 handler took the one it raised.  Process context, the board's
 * interrupt off, and IPL 4: the stock qattach() calls a driver's open with
 * SR = 0x2400.  Level 6 passes IPL 4, so its flag is polled; the PORTS the
 * level-6 handler raises waits for the IPL to drop, so the open sleeps a
 * tick at a time (the stock delay(): timeout, then sleep, at IPL 4, which
 * holds off the level-2 clock, so the wakeup cannot come first) and the next
 * process or the idle loop takes it.
 * 0, or an errno with nothing left attached.
 */
static int
z3660eth_intr_setup(board)
z3660eth_board_t *board;
{
    int e, i, s;

    if ((e = intr_attach(6, z3660eth_int6, (char *)board, "z3660eth")) != 0) {
	cmn_err(CE_NOTE, "zen: level-6 attach failed (errno %d); polled", e);
	return e;
    }
    if (z3660eth_intrl2 &&
	(e = intr_attach(2, z3660eth_int2, (char *)board, "z3660eth")) != 0) {
	(void)intr_detach(6, z3660eth_int6, (char *)board);
	cmn_err(CE_NOTE, "zen: level-2 attach failed (errno %d); polled", e);
	return e;
    }
    z3660eth_l2_test = 0;
    z3660eth_l6_test = 1;
    RAISE_INTREQ(INTREQ_EXTER);
    for (i = 0; i < Z3660ETH_SELFTEST_SPIN; i++)
	if (!z3660eth_l6_test)
	    break;
    for (i = 0; !z3660eth_l6_test && z3660eth_l2_test &&
	i < Z3660ETH_SELFTEST_TICKS; i++) {
	s = splz3660eth();
	(void)timeout(wakeup, (caddr_t)&z3660eth_l2_test, 1);
	(void)sleep((caddr_t)&z3660eth_l2_test, PZERO - 1);
	splx(s);
    }
    if (z3660eth_l6_test || z3660eth_l2_test) {
	z3660eth_l6_test = z3660eth_l2_test = 0;
	if (z3660eth_intrl2)
	    (void)intr_detach(2, z3660eth_int2, (char *)board);
	(void)intr_detach(6, z3660eth_int6, (char *)board);
	cmn_err(CE_NOTE, "zen: interrupt self-test failed; polled");
	return EIO;
    }
    cmn_err(CE_NOTE, "zen: INT6 receive, drain at %s", z3660eth_intrl2 ?
	"level 2" : "the poll tick");
    return 0;
}

/* From z3660eth_initialize (first open, after the poll is armed). */
static void
z3660eth_intr_start(board_index)
int board_index;
{
    z3660eth_board_t *board = &z3660eth_board[board_index];
    z3660eth_info_t *info = &board->z3660eth_info;
    int s;

    if (z3660eth_intr == 6 && !z3660eth_intr_tried) {
	z3660eth_intr_tried = 1;
	if (z3660eth_intr_setup(board) == 0)
	    z3660eth_intr_mode = 6;
    }
    if (z3660eth_intr_mode != 6 || info->regs == 0)
	return;
    s = splz3660eth();			/* against z3660eth_int2 and the tick */
    z3660eth_int_pending = 0;
    z3660eth_int_on = 1;		/* before the enable: see z3660eth_int6 */
    Z3660ETH_CONFIG(info->regs, ZZ_CONFIG_ENABLE);
    splx(s);
}

/*
 * One "name=value" of the manifest's parameter string (names separated by
 * spaces; 0 when there are none), as a non-negative decimal; `dflt' (the
 * .moddata default) when the name is absent or its value is not a number.
 */
static long
z3660eth_param(params, name, dflt)
char *params, *name;
long dflt;
{
    char *p = params, *n;
    long v;

    if (p == 0)
	return dflt;
    while (*p) {
	while (*p == ' ')
	    p++;
	for (n = name; *n && *p == *n; n++, p++)
	    ;
	if (*n == 0 && *p == '=') {
	    p++;
	    if (*p < '0' || *p > '9')
		return dflt;
	    for (v = 0; *p >= '0' && *p <= '9'; p++)
		v = v * 10 + (*p - '0');
	    return (*p == 0 || *p == ' ') ? v : dflt;
	}
	while (*p && *p != ' ')
	    p++;
    }
    return dflt;
}

/*
 * _load: once, process context, before the core installs the cdevsw row.  Finds
 * and maps the board as the first open of the static driver does, turns its
 * interrupt off and puts zen on the interface list, the last step and its only
 * registration.  ENXIO without a board.  Every nonzero return prints one "zen:"
 * line naming the reason (z3660eth_map prints its own) and leaves nothing:
 * z3660eth_map unmaps its own failures, and nothing is armed or attached yet.
 */
int
z3660eth_load(params)
char *params;
{
    z3660eth_board_t *board = &z3660eth_board[0];
    z3660eth_info_t *info = &board->z3660eth_info;
    int e;

    z3660eth_intr = z3660eth_param(params, "intr", 0L);
    z3660eth_intrl2 = z3660eth_param(params, "intrl2", 1L);
    z3660eth_fixed_param(params);	/* fixed=: the gate's mode (z3660gate.c) */
    if (z3660eth_intr != 0 && z3660eth_intr != 6) {
	cmn_err(CE_NOTE, "zen: intr=%d is not 0 or 6; polled", (int)z3660eth_intr);
	z3660eth_intr = 0;
    }
    if (z3660eth_intrl2 != 0 && z3660eth_intrl2 != 1)
	z3660eth_intrl2 = 1;

    z3660eth_autoconfigured = 1;	/* z3660eth_autoconfig() is this, here */
    if ((e = z3660eth_map(0)) != 0) {
	z3660eth_autoconfigured = 0;
	return e;
    }
    Z3660ETH_CONFIG(info->regs, ZZ_CONFIG_DISABLE);

    board->ifstats.ifs_name = "zen";
    board->ifstats.ifs_mtu = Z3660ETH_MTU;
    board->ifstats.ifs_unit = 0;
    board->ifstats.ifs_active = 0;
    if ((e = if_attach(&board->ifstats)) != 0) {
	cmn_err(CE_NOTE, "zen: if_attach failed (errno %d); module not loaded", e);
	z3660eth_unmap(info);
	z3660eth_present = 0;
	z3660eth_autoconfigured = 0;
	return e;
    }
    z3660eth_number_of_boards = 1;
    return 0;
}

/*
 * unload=never: the core never unloads the module on request (its unload
 * entry is gated on unload=allowed).  It does call _unload when a linkage
 * fails to install after _load succeeded (dlm_core.c lf_fail), before any
 * open can have happened: then everything _load did is undone here, in
 * reverse order, so the core's registration backstop finds nothing.
 * Anything an open started (a stream, the poll, the interrupt chain) is EBUSY.
 */
int
z3660eth_unload()
{
    z3660eth_board_t *board = &z3660eth_board[0];
    z3660eth_info_t *info = &board->z3660eth_info;
    int n;

    if (info->poll_running || z3660eth_intr_mode == 6)
	return EBUSY;
    for (n = 0; n < Z3660ETH_MAXDEV; n++)
	if (board->z3660eth[n].q)
	    return EBUSY;
    if (info->regs)
	Z3660ETH_CONFIG(info->regs, ZZ_CONFIG_DISABLE);
    if (z3660eth_number_of_boards)
	(void)if_detach(&board->ifstats);
    z3660eth_number_of_boards = 0;
    z3660eth_unmap(info);
    info->map_verdict = 0;
    z3660eth_present = 0;
    z3660eth_autoconfigured = 0;
    return 0;
}

/*
 * _halt (stage 4 on): no sleep, interrupts perhaps off.  The board's interrupt
 * off at the board, and the poll stopped (untimeout never sleeps).
 */
void
z3660eth_halt()
{
    z3660eth_info_t *info = &z3660eth_board[0].z3660eth_info;

    if (info->regs)
	Z3660ETH_CONFIG(info->regs, ZZ_CONFIG_DISABLE);
    z3660eth_int_on = 0;
    if (info->poll_running) {
	info->poll_running = 0;
	untimeout(info->poll_id);
    }
}

/*
 * The STREAMS row: d_str only.  The function entries are 0, which the core
 * reads as nodev (nodev itself is not DDI); d_open/d_close are the core's
 * trampolines.  drv_cmajor is the .moddata major.
 */
#ifndef Z3660ETH_HOSTTEST
struct mod_drv_data z3660eth_drvdata[] = {
    {
	{ 0 }, 0, 0,
	{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, (struct tty *)0, &z3660ethinfo, (int *)0 },
	Z3660ETH_MAJOR, 1,
    },
};

MOD_DRV_WRAPPER(z3660eth, z3660eth_load, z3660eth_unload, z3660eth_halt,
		"Z3660 ethernet (zen)");
#endif /* !Z3660ETH_HOSTTEST */
#endif /* Z3660ETH_MODULE */
