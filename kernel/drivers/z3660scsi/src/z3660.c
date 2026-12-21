/*
 * z3660.c -- Z3660 accelerator onboard SCSI for Amix (SVR4 / 68030).
 *
 * The Z3660's "native SCSI" is NOT an NCR chip -- it is the PiStorm "piscsi"
 * mailbox protocol, ported to the Z3660's Zynq ARM (open source: shanshe/Z3660,
 * z3660-drivers/scsi/z3660_scsi.c).  There is no 53C710, no SCRIPTS, no DSA, no
 * SCSI bus phases and no interrupt/poll completion: it is a tiny synchronous MMIO
 * register mailbox.  The piscsi registers ride the Z3660's combined RTG+SCSI
 * window: with autoconfig_rtg YES it is a Zorro III AutoConfig board (manuf
 * 0x144B, product 0x01) and KS places it high (0x40000000+); with autoconfig_rtg
 * NO (the usual config) the very same window sits at a FIXED 0x10000000 and is
 * never autoconfigured at all.  On the stock 030 boot2 the bootinfo autocon table
 * is also unreliable on real metal (see grimoire-amix: hydra detection).  That is
 * the stock 030 boot2 only: boot2-040 hands the Z3660's ConfigDev over on metal
 * (amix-z3660rtg, A4000D, 2026-09-18), and the 2026-09-27 run on a real
 * 68060 attached autocon-first -- the 040/060 line registers this card only via
 * sd.c's autocon() loop, so rooting on it proves the hand-over (bench
 * run).  So detection
 * is multi-method, like the Hydra driver: try autocon() first, then -- only on
 * an AGA machine (VPOSR >= 0x22; the ECS build box must never touch it) -- probe
 * the fixed base directly.  Either way the mailbox must answer a signature the
 * open bus cannot fake (ZS-02, see z3660_sig()) before a single unit is trusted;
 * on the fixed base no signature means no board, and before the signature's
 * first write the fixed window must lie outside the boot's memory regions and
 * answer a read-only bprobe (z3660_fixed_gate()).  The module form replaces the
 * AGA test and that gate with z3660gate.c (the same text in z3660eth): no
 * write, and the window only on a machine identified as an A3000 or A4000
 * (unless fixed=1), with no memory, no other board and no mirror of memory
 * there (amix issue 19: on an A1200 with a TF1260 the window mirrors the
 * kernel).
 *
 * BOTH windows this driver maps are BOARD apertures, not kernel RAM -- including
 * the "bounce buffer", which is the FIRMWARE's own staging area seen through the
 * Zorro window (SCSI_NO_DMA_ADDRESS = RTG_BASE+0x80000, Z3660 src/memorymap.h),
 * never a DMA buffer this driver allocates.  So neither needs a mapping call at
 * all when the board sits below VSECT1; see the mapping note above z3660map().
 *
 * Protocol (board_base-relative, all 32-bit MMIO):
 *   register window  = board_base + 0x2000  (commands written/read as longs at
 *                      regs + cmd_offset)
 *   bounce buffer    = board_base + 0x80000 (<=64KB, the firmware's staging area
 *                      for transfers it cannot DMA directly)
 *
 *   CORRECTION 2026-08-24 (BLIZZARD F3): this comment used to claim "Amix RAM is
 *   < 0x08000000 so the firmware always bounces".  That is FALSE and it is
 *   load-bearing: AMIX_RAM_GUEST_BASE IS 0x08000000 (Z3660 src/amix_ram.h:41), so
 *   every AMIX physical address is at or above the threshold and NOTHING in AMIX
 *   RAM is ever staged by the driver -- the firmware DMAs straight into 68k RAM.
 *   Every "the bounce keeps us coherent" argument built on that sentence is void,
 *   which is why this driver needs real CPU cache maintenance on real silicon.
 *   See docs/BLIZZARD-F3.md.
 *
 *   A block READ/WRITE is:  write DRVNUMX(unit); write the operation's OWN address
 *   triple (read/write use separate registers, never shared) -- READ_ADDR1/2/3 =
 *   0x20/0x24/0x28, WRITE_ADDR1/2/3 = 0x240/0x244/0x248 -- ADDR1=block number,
 *   ADDR2=byte length, ADDR3=buffer phys addr; then write the command
 *   register (READ=0x04 / WRITE=0x00, value = unit).  That single command-register
 *   write is BOTH the trigger and the completion -- the ARM intercepts the Zorro III
 *   bus cycle and finishes the whole transfer before the write returns.  After a
 *   READ, read USED_DMA(0x9C): if nonzero the data is in the bounce buffer, copy it
 *   out.  Before a WRITE, if the buffer is < 0x08000000 copy it into the bounce.
 *   Since ZS-05 (2026-10-26) every one of those writes is ARMED by a read of an
 *   offset covering it, and each address-triple cell is read back before the
 *   command register is written -- see the ZS-05 block below WRLONG/RDLONG.
 *
 *   INQUIRY / READ_CAPACITY / MODE_SENSE / TEST_UNIT_READY are interpreted *here*
 *   (the firmware only does block read/write + geometry queries) -- mirroring
 *   piscsi_scsi() in z3660_scsi.c.  A unit with no drive mapped answers INQUIRY
 *   with the SCSI "no device" byte (peripheral qualifier 3, type 0x1F).
 *
 * z3660queue() plugs into Amix sd.c exactly like a4091queue(): sd.c gives us a CDB
 * in cp->cdb, target in cp->unit, buffer in cp->addr, length in cp->nbyte; we run
 * it and call (*cp->intr)(cp).  Add to sd.c scsicard[]:
 *     0x144B0001, &z3660queue, "Z3660 SCSI"
 *
 * STATUS: carries the AMIX root disk on real A4000+Z3660 (multiuser since the
 * 2026-06-13 metal boot; on 68LC060 silicon since 2026-08-26) and on the amiberry
 * fork's Z3660 native SCSI emulation.  The 040/060 cache-maintenance A/B (see
 * docs/BLIZZARD-F3.md) is still owed.  With no board, autocon() returns 0 and the
 * I/O fails gracefully, just like the A4091 driver when no A4091 is present.
 *
 * Built with -DZ3660SCSI_MODULE the same source is the root-class loadable
 * module z3660scsi (kernel/dlm contracts C4-1, C4-2; the section at the end of
 * this file): _load probes the board polled in the root pass and registers it
 * with sd_register(); the sd.c probe hook z3660present() and the empty
 * z3660intr() are not in the module.  Without the switch this file is the
 * static driver, byte for byte.
 *
 * Refs: repo/z3660-drivers/scsi/{z3660_scsi.c,z3660_scsi_enums.h},
 *       repo/KNOWN_ISSUES.md, ../a4091/src/a4091-wr.c (Amix framework).
 */
#include	"sys/types.h"
#include	"sys/immu.h"		/* PG_V, phystopfn, paddr_t */
#include	"sys/errno.h"
#include	"sys/inline.h"		/* spl6()/splx(): the mailbox-transaction bracket
					 * (spl6 => _spl4 => move.w #0x2400,%sr, IPL 4).
					 * Included like flop.c/hd.c; under HOST_TEST it
					 * resolves to test/host/stubs/sys/inline.h. */
#include	"rico.h"
#include	"sd.h"
#if	defined(Z3660SCSI_MODULE) && !defined(HOST_TEST)
#include	"sys/moddefs.h"		/* the ABI kit's wrapper (kernel/dlm C3-1, C4-2) */
#include	"sys/amixddi.h"		/* the kit's DDI: sd_register (C4-1) */
#endif
#ifdef	Z3660SCSI_MODULE
#include	"sys/sdseg.h"		/* C4-7: struct sdcomx, sd_limits (kits k30.1.6,
					 * k46.1.7); test/host/stubs under HOST_TEST */
#endif

#define	Z3660_PROD	0x144B0001	/* autocon pc = (manufacturer<<16)|product */
#define	Z3660_FIXED	0x10000000	/* combo window base when not autoconfigured */
#define	VPOSR		0xDFF004	/* Agnus/Alice id: bits 8-14 >= 0x22 -> AGA */
#define	PISCSI_OFFSET	0x00002000	/* register window within the board */
#define	BOUNCE_OFFSET	0x00080000	/* bounce buffer within the board */
#define	BOUNCE_BYTES	0x00010000	/* size of that bounce aperture: 64KB */
#define	MAXXFER		65536		/* max bytes per piscsi op */
/*
 * The WRITE-side staging threshold.  Its VALUE is right; the reason written
 * beside it for a year was not.  0x08000000 is AMIX_RAM_GUEST_BASE (Z3660
 * src/amix_ram.h:41) -- the BASE of AMIX RAM, not a ceiling -- so this test does
 * not mean "the firmware bounces AMIX RAM" (it never does, see the header
 * correction).  It means "this address is below AMIX RAM entirely", i.e. not
 * something the firmware can reach, and staging it is the conservative answer.
 * On every shipping configuration the branch is unreachable; z3660_bounce_wr_n
 * exists so that "unreachable" is measured rather than believed.
 */
#define	BOUNCE_THRESH	0x08000000	/* = AMIX_RAM_GUEST_BASE: below this is not AMIX RAM */
/*
 * Board-window geometry is expressed in BYTES, because every quantity above is a
 * fact about the FIRMWARE's address map (Z3660 src/memorymap.h), not about this
 * kernel's paging: the aperture is 64KB at board+0x80000 whatever a page happens
 * to be.  Page COUNTS are derived from these byte sizes further down, next to the
 * register offsets they are measured against -- never the other way round.  The
 * page count used to be the primary constant here (BOUNCE_PAGES 32, span =
 * BOUNCE_PAGES * NBPP), which silently made the span a function of the page size:
 * the same source that spans 64KB on this NBPP=2048 kernel would have claimed
 * 128KB of window -- and of sptmap -- on a 4KB-page kernel.
 */
#define	BOUNCE_SPAN	BOUNCE_BYTES	/* window span, in bytes, at any page size */
/* highest board-relative byte this driver ever touches, +1 (the bounce top;
 * the register window at PISCSI_OFFSET sits far below it) */
#define	Z3660_WINDOW_TOP	(BOUNCE_OFFSET + BOUNCE_SPAN)	/* 0x00090000 */

/* piscsi command-register offsets (added to the register-window base) */
#define	P_WRITE		0x00		/* trigger block WRITE  (value = unit) */
#define	P_READ		0x04		/* trigger block READ   (value = unit) */
#define	P_DRVNUM	0x08		/* read: the selected unit (piscsi_cur_drive) */
#define	P_DRVTYPE	0x0C
#define	P_BLOCKS	0x10
#define	P_READ_ADDR1	0x20		/* block number  */
#define	P_READ_ADDR2	0x24		/* byte length   (also signature cell 1) */
#define	P_READ_ADDR3	0x28		/* buffer address */
#define	P_DRVNUMX	0x90		/* select unit for subsequent ops */
#define	P_USED_DMA	0x9C		/* read after READ: !=0 => data is in bounce */
/*
 * Peripheral device type of the currently-selected unit: 0x00 = direct-access
 * disk, 0x05 = read-only CD-ROM.  This is the SINGLE source of device type.
 * P_PDT MUST stay in lockstep with the firmware register PISCSI_CMD_PDT (Z3660
 * src/scsi/z3660_scsi_enums.h) and its a3000_scsi mirror -- all three are 0xA0.
 */
#define	P_PDT		0xA0
#define	P_WRITE_ADDR1	0x240
#define	P_WRITE_ADDR2	0x244		/* byte length   (also signature cell 2) */
#define	P_WRITE_ADDR3	0x248
#define	P_BLOCKSIZE0	0x200		/* + unit*4, units 0..7 */
#define	P_BLOCKS0	0x220		/* + unit*4, units 0..7 */

/*
 * ZS-05: each doorbell is armed by its set's ADDR2, and USED_DMA by P_UDMA_ARM
 * -- undefined in the fork, in stock firmware and in amiberry (each read
 * handler's default: 0, no side effect); a future firmware must keep it so.
 */
#define	P_UDMA_ARM	0xBC
#if	(P_WRITE & ~P_WRITE_ADDR2) != 0 || (P_READ & ~P_READ_ADDR2) != 0 || \
	(P_USED_DMA & ~P_UDMA_ARM) != 0
#error	"z3660: an offset has a bit its arming register lacks (ZS-05)"
#endif
/*
 * Depth of the piscsi per-unit register arrays, and so of this driver's per-unit
 * geometry cache (see z3660_geom[] below): P_BLOCKSIZE0..+0x1C and
 * P_BLOCKS0..+0x1C, with P_WRITE_ADDR1 starting immediately after them at 0x240.
 */
#define	Z3660_NUNITS	8

/*
 * PAGE GEOMETRY -- derived from the byte sizes above, never primary.
 *
 * The only consumer of a page COUNT in this driver is sptalloc(), whose API takes
 * one (and which is reached only by the >= VSECT1 board; see z3660map()).  Both
 * counts are therefore a rounded-up conversion of a firmware byte size, so the
 * driver claims the same 64KB+register-file of BOARD WINDOW whatever the page
 * size -- 33 sptmap pages on this NBPP=2048 kernel, 17 on a 4KB-page one --
 * instead of silently doubling the span, and the sptmap bill, with the page size.
 *
 * REGS_BYTES is the piscsi register file itself: offsets 0x00 through the last
 * register this driver touches, P_WRITE_ADDR3, inclusive of its long.  It is
 * derived from that offset rather than written out, so adding a higher register
 * above cannot leave the mapping short.
 */
#define	Z3660_PAGES(b)	(((b) + NBPP - 1) / NBPP)	/* bytes -> pages, rounded up */
#define	REGS_BYTES	(P_WRITE_ADDR3 + 4)		/* 0x24C: the whole register file */
#define	REGS_PAGES	Z3660_PAGES( REGS_BYTES)
#define	BOUNCE_PAGES	Z3660_PAGES( BOUNCE_BYTES)

/*
 * Compile-time guards on that geometry.  Everything here is an integer macro, so
 * these are plain preprocessor conditionals -- the only assertion form this
 * K&R-era target compiler (gcc 2.7.2.3) supports with no generated code at all.
 *
 * Each page count is pinned from BOTH sides, because a hardcoded count fails in
 * both directions as the page size moves: too few pages leaves the tail of the
 * window unmapped, too many burns sptmap entries (the scarce resource this
 * driver's direct-map path exists to stop spending).  Together the pair asserts
 * count == ceil(bytes / NBPP) exactly.  Neither can fire while the counts stay
 * derived; that is the point -- they fire the moment someone re-hardcodes one,
 * which is exactly how the span became page-size-dependent in the first place.
 */
#if	BOUNCE_BYTES < MAXXFER
#error	"z3660: one MAXXFER chunk must fit the firmware bounce aperture"
#endif
#if	(BOUNCE_PAGES * NBPP) < BOUNCE_SPAN
#error	"z3660: BOUNCE_PAGES does not cover BOUNCE_SPAN -- derive it, do not hardcode it"
#endif
#if	((BOUNCE_PAGES - 1) * NBPP) >= BOUNCE_SPAN
#error	"z3660: BOUNCE_PAGES over-covers BOUNCE_SPAN -- wasted sptmap pages"
#endif
#if	(REGS_PAGES * NBPP) < REGS_BYTES
#error	"z3660: REGS_PAGES does not cover the piscsi register file"
#endif
#if	((REGS_PAGES - 1) * NBPP) >= REGS_BYTES
#error	"z3660: REGS_PAGES over-covers the piscsi register file"
#endif
/*
 * Z3660_WINDOW_TOP is a FIRMWARE byte bound (the top of the 64KB aperture at
 * board+0x80000), so it must evaluate to the same address on every page size.
 * This is the guard that would have caught the old page-count-primary shape: on a
 * 4KB-page kernel that spelling made the window top 0x000A0000.
 */
#if	Z3660_WINDOW_TOP != 0x00090000
#error	"z3660: the board window top must not vary with NBPP"
#endif
/*
 * sptalloc() maps by FRAME (phystopfn() truncates), so a board offset that is not
 * page-aligned would silently map a window shifted down to the frame boundary.
 * True for every page size up to 0x2000; assert it rather than assume it.
 */
#if	(PISCSI_OFFSET % NBPP) != 0 || (BOUNCE_OFFSET % NBPP) != 0
#error	"z3660: board window offsets must be page-aligned"
#endif

/* SCSI opcodes we interpret */
#define	C_TUR		0x00
#define	C_REQ_SENSE	0x03
#define	C_INQUIRY	0x12
#define	C_MODE_SENSE6	0x1A
#define	C_START_STOP	0x1B
#define	C_MODE_SENSE10	0x5A
#define	C_READ_CAP10	0x25
#define	C_READ_6	0x08
#define	C_WRITE_6	0x0A
#define	C_READ_10	0x28
#define	C_WRITE_10	0x2A

extern int	autocon();
extern caddr_t	sptalloc();
extern void	bcopy();
extern int	printf();

/* per-unit static-geometry cache; defined below, filled from z3660map() above it */
static void	z3660_geom_fill();
static void	z3660_geom_sweep();

static volatile uchar	*regs;		/* board+0x2000 register window  */
static volatile uchar	*bounce;	/* board+0x80000 bounce buffer   */
static long		board_phys;

#ifndef	HOST_TEST
#define	WRLONG(cmd,val)	(*(volatile ulong *)(regs + (cmd)) = (ulong)(val))
#define	RDLONG(cmd)	(*(volatile ulong *)(regs + (cmd)))
#define	RDVPOSR()	(*(volatile ushort *)VPOSR)
/*
 * The boot's memory regions: the stock kernel's struct bootinfo
 * (amiga/kernel/support.c) is 16 ConfigDev of 68 bytes, then 16 MemHeader of
 * 32 bytes with mh_Lower at +20 and mh_Upper at +24 -- the regions config()
 * builds main memory from.  Read by offset: the kit has no MemHeader.
 */
extern uchar	bootinfo[];
#define	BI_MEM(i,o)	(*(ulong *)(bootinfo + 16 * 68 + (i) * 32 + (o)))
#define	BI_MEMLO(i)	BI_MEM(i, 20)
#define	BI_MEMHI(i)	BI_MEM(i, 24)
#endif	/* !HOST_TEST: the host harness force-includes its own WRLONG/RDLONG/
	 * RDVPOSR/BI_MEMLO/BI_MEMHI (test/host/mock_regs.h) that drive a mock
	 * piscsi mailbox, a mock Agnus/Alice id and mock memory regions instead
	 * of real MMIO.  Inert for the kernel build. */
extern int	bprobe();	/* (caddr_t addr, int v): 1 = bus error */

/*
 * ZS-05 -- the address-capture rule (Z3660 FPGA, real-CPU path; 2026-10-26).
 *
 * The FPGA captures a register access's address for the ARM (REG1, rtg.c
 * rtg_thread(): zaddr = gpio & 0x1FFFFF) and on back-to-back 060 cycles it
 * samples RISING address bits too early: the access is delivered at
 * (previous address AND this address), silently, and the ARM services it
 * there with whatever its DDR mirror holds for that cell.  Seen on both boxes
 * as "[!!!PISCSI] Unhandled register write to 00000200" ($240 delivered at
 * $200) and in the ZZ window ($104 delivered at $100).  rtg.c's comment above
 * piscsi_reg_value() (same-clock event vs AXI write) is about the DATA; this
 * is the ADDRESS, and no firmware re-read can see it.  A phantom that lands on
 * a handled register is invisible to the firmware's "unhandled" print: a
 * descriptor write landing on $000/$004 is a WRITE/READ doorbell with stale
 * descriptors, a lost ADDR1 is a write to the previous request's LBA (DI-1's
 * picture), a lost doorbell is a request that reports GOOD and moved nothing.
 *
 * RULE: every mailbox write is issued right after a read of an offset that has
 * no bit the write's offset lacks, with nothing in between -- then the AND is
 * the write's own address.  The macros below are the only way this driver
 * writes the mailbox; each is ONE asm block (no stack or other bus cycle can
 * sit between the arming read and the write) run with the IPL raised to 7 for
 * its two or three cycles, so no interrupt handler's board access (z3660eth's
 * INT6 at level 6 is the live one) or exception stacking can land in between.
 *
 *   Z3660_WRA(cmd, val)       read cmd, write cmd
 *   Z3660_WRV(cmd, val, rb)   read cmd, write cmd, nop, read cmd back -> rb
 *   Z3660_RING(arm, cmd, val) read arm, write cmd (arm a superset of cmd)
 *   Z3660_RDX(arm, cmd, v)    read arm (discarded), read cmd -> v
 *   Z3660_RDA(cmd, v)         RDX with arm == cmd
 *
 * The arming read of the register itself is side-effect free for every
 * register armed this way (the descriptor cells return their latch; DRVNUMX
 * has no read case and returns 0; BLOCKSIZE0/BLOCKS0+4n re-select the same
 * unit) in the fork, in stock firmware and in the amiberry model.  RDA is for
 * the attach-time reads, whose predecessors are arbitrary.  USED_DMA cannot
 * arm itself (reading it consumes it), so it is armed by P_UDMA_ARM, an
 * offset no firmware defines (read: 0, no side effect).  NOTES.md 2026-10-26.
 */
#ifndef	HOST_TEST
#define	Z3660_WRA(cmd,val) do { ulong z_sr_, z_x_;				\
	__asm__ __volatile__( "mov.w %%sr,%0\n\tor.w &0x700,%%sr\n\t"		\
	    "mov.l (%2),%1\n\tmov.l %3,(%2)\n\tmov.w %0,%%sr"			\
	    : "=&d" (z_sr_), "=&d" (z_x_)					\
	    : "a" (regs + (cmd)), "d" ((ulong)(val)) : "memory"); } while (0)
#define	Z3660_WRV(cmd,val,rb) do { ulong z_sr_, z_x_;				\
	__asm__ __volatile__( "mov.w %%sr,%0\n\tor.w &0x700,%%sr\n\t"		\
	    "mov.l (%2),%1\n\tmov.l %3,(%2)\n\tnop\n\tmov.l (%2),%1\n\t"		\
	    "mov.w %0,%%sr"							\
	    : "=&d" (z_sr_), "=&d" (z_x_)					\
	    : "a" (regs + (cmd)), "d" ((ulong)(val)) : "memory");		\
	(rb) = z_x_; } while (0)
#define	Z3660_RING(arm,cmd,val) do { ulong z_sr_, z_x_;			\
	__asm__ __volatile__( "mov.w %%sr,%0\n\tor.w &0x700,%%sr\n\t"		\
	    "mov.l (%2),%1\n\tmov.l %4,(%3)\n\tmov.w %0,%%sr"			\
	    : "=&d" (z_sr_), "=&d" (z_x_)					\
	    : "a" (regs + (arm)), "a" (regs + (cmd)), "d" ((ulong)(val))	\
	    : "memory"); } while (0)
#define	Z3660_RDX(arm,cmd,v) do { ulong z_sr_, z_x_;				\
	__asm__ __volatile__( "mov.w %%sr,%0\n\tor.w &0x700,%%sr\n\t"		\
	    "mov.l (%2),%1\n\tmov.l (%3),%1\n\tmov.w %0,%%sr"			\
	    : "=&d" (z_sr_), "=&d" (z_x_)					\
	    : "a" (regs + (arm)), "a" (regs + (cmd)) : "memory");		\
	(v) = z_x_; } while (0)
#define	Z3660_RDA(cmd,v)	Z3660_RDX(cmd,cmd,v)
#else	/* the harness sees the same access sequence through the mock seam */
#define	Z3660_WRA(cmd,val)	do { (void)RDLONG(cmd); WRLONG(cmd,val); } while (0)
#define	Z3660_WRV(cmd,val,rb)	do { (void)RDLONG(cmd); WRLONG(cmd,val);	\
				     (rb) = RDLONG(cmd); } while (0)
#define	Z3660_RING(arm,cmd,val)	do { (void)RDLONG(arm); WRLONG(cmd,val); } while (0)
#define	Z3660_RDX(arm,cmd,v)	do { (void)RDLONG(arm); (v) = RDLONG(cmd); } while (0)
#define	Z3660_RDA(cmd,v)	Z3660_RDX(cmd,cmd,v)
#endif

/* last-transaction diagnostics (read via /dev/mem or a probe tool) */
ulong	z3660_lastblock, z3660_lastlen, z3660_blocks0, z3660_dma;
uchar	z3660_rc, z3660_lastcmd, z3660_present;
uchar	z3660_direct_map;	/* 1 = section-0 identity, 0 = sptalloc'd */

/*
 * Pending REQUEST SENSE data for the next C_REQ_SENSE.  A zero key means
 * "nothing pending" -- the disk path never sets it, so its REQUEST SENSE keeps
 * returning all-zeros exactly as before.  A CD-ROM WRITE reject sets DATA
 * PROTECT here (0x07/0x27/0x00), mirroring set_sense() in the a3000_scsi mirror.
 */
static uchar	z3660_sense_key, z3660_sense_asc, z3660_sense_ascq;

/*
 * Permanent mailbox-transaction reentrancy detector (production; both counters
 * are non-static so a userland tool can read them via /dev/kmem).  Every
 * synchronous piscsi transaction is bracketed by z3660_enter()/z3660_leave():
 *
 *   z3660_enter() raises to spl6 -- masking the CIA-A level-2 clock interrupt
 *   that is the SOLE trigger of timeout() callout dispatch (see NOTES.md
 *   "callout-IPL"), so a clock-driven completion can never dispatch z3660done ->
 *   ihandle -> startio -> a NESTED mailbox transaction inside an in-flight one --
 *   then bumps z3660_nest_depth.
 *
 *   z3660_leave() drops the depth and restores the caller's IPL.
 *
 * If a transaction is ever entered while another is still in flight
 * (z3660_nest_depth != 0) z3660_nest_hits is bumped.  With the bracket in place
 * that must stay 0 forever; a nonzero z3660_nest_hits is proof the guard was
 * breached.  The accounting is a couple of cheap, branch-light instructions and
 * stays in the shipping driver.
 */
ulong	z3660_nest_depth, z3660_nest_hits;

#ifdef	Z3660SCSI_MODULE
/*
 * C4-7 (kernel/dlm docs/contracts/C4-7-sd-segments.md): the extended command
 * in flight, or 0 for a stock one.  Set by z3660queuex() for the length of its
 * z3660queue() call, inside which nothing else can start a transaction (the
 * bracket); z3660_rw() reads it to leave contiguous commands out of the page-
 * cross census, and z3660queue() to set sx_resid before the completion.
 */
static struct sdcomx	*z3660_xcur;
#endif

#ifdef	Z3660_PROBE
/*
 * Measurement build only (-DZ3660_PROBE; never in a shipped object): per
 * request counters and times, kmem-readable as `modadmin -p z3660_probe:28`.
 * Times are beam lines (VPOSR/VHPOSR, 64 us a line on PAL), one interval at
 * a time, each under a frame; over thousands of requests the means are much
 * finer than a line.  Per READ/WRITE chunk:
 *   lpre  the cache prepare, any staging copy and the address triple
 *         (9 mailbox accesses: arming read, write, read-back, three times);
 *   lbell the doorbell (2 accesses: arming read, then the trigger write, which
 *         returns when the firmware has served the request);
 *   lpost USED_DMA (2 accesses), then the bounce copy or the invalidate.
 * lq is the whole z3660queue() call of a READ/WRITE, preamble included (the
 * armed DRVNUMX select, 2 accesses), completion excluded.  sz[] buckets by
 * cp->nbyte: 0, <=512, <=2K, <=4K, <=8K, <=16K, <=64K, more.
 */
struct z3660_probe {
	ulong	magic;			/*   0: 0x5A335052 "Z3PR"                   */
	ulong	cmds, reads, writes;	/*   4: every command; READs; WRITEs        */
	ulong	other, fails, xcmds;	/*  16: non-R/W; okay false; sdcomx ones    */
	ulong	bytes, chunks;		/*  28: R/W bytes; mailbox requests          */
	ulong	staged, bounced;	/*  36: WRITE staging copies; READ bounces   */
	ulong	sz[8];			/*  44                                       */
	ulong	lbolt0, lbolt1;		/*  76: first and last counted command       */
	ulong	lq, lpre, lbell, lpost;	/*  84                                       */
	ulong	frame;			/* 100: lines per frame (313 PAL, 263 NTSC)  */
	ulong	lqmax, lbellmax;	/* 104: the longest of each, in lines        */
};
struct z3660_probe	z3660_probe = { 0x5A335052 };
#ifdef	HOST_TEST
static long	lbolt;			/* the harness has no clock: every time 0 */
#define	Z3660_BEAM(r)	0
#else
extern long	lbolt;
#define	Z3660_BEAM(r)	(*(volatile ushort *)(r))
#endif

static ulong
z3660_pline()
{
	ushort	p, h;

	p = Z3660_BEAM( 0xDFF004);
	h = Z3660_BEAM( 0xDFF006);
	if (z3660_probe.frame == 0)
		z3660_probe.frame = (p & 0x1000) ? 263 : 313;
	return ((ulong)(p & 1) << 8) | (ulong)(h >> 8);
}

static ulong
z3660_pdelta( a, b)
ulong	a, b;
{
	return (b + z3660_probe.frame - a) % z3660_probe.frame;
}

static void
z3660_probe_cmd( cp, rw, lines)
struct sdcom	*cp;
int		rw;
ulong		lines;
{
	ulong	n;
	int	b;

	n = (ulong)cp->nbyte;
	if (z3660_probe.cmds == 0)
		z3660_probe.lbolt0 = (ulong)lbolt;
	z3660_probe.lbolt1 = (ulong)lbolt;
	z3660_probe.cmds++;
	if (!cp->okay)
		z3660_probe.fails++;
#ifdef	Z3660SCSI_MODULE
	if (z3660_xcur)
		z3660_probe.xcmds++;
#endif
	if (rw == 0) {
		z3660_probe.other++;
		return;
	}
	if (rw == 1)
		z3660_probe.reads++;
	else
		z3660_probe.writes++;
	z3660_probe.bytes += n;
	z3660_probe.lq += lines;
	if (lines > z3660_probe.lqmax)
		z3660_probe.lqmax = lines;
	b = n == 0 ? 0 : n <= 512 ? 1 : n <= 2048 ? 2 : n <= 4096 ? 3
	  : n <= 8192 ? 4 : n <= 16384 ? 5 : n <= 65536 ? 6 : 7;
	z3660_probe.sz[b]++;
}
#define	Z3660_PT(v)	((v) = z3660_pline())
#else
#define	Z3660_PT(v)
#endif

/*
 * ---------------------------------------------------------------------------
 * BLIZZARD F3 -- CPU data-cache coherence on real 68040/68060 silicon.
 * Full rationale, suspect table and metal protocol: docs/BLIZZARD-F3.md.
 * ---------------------------------------------------------------------------
 *
 * WHY THERE WAS NEVER ANY CACHE CODE HERE.  Every deployment of this driver so
 * far has run on an EMULATED CPU -- the Z3660 carries the guest 030/040 on
 * core1's interpreter and the socketed 68LC060 is a bus-parked passenger.  An
 * interpreter has no data cache, so the maintenance this file never did cost
 * nothing.  BLIZZARD F4 puts this code on silicon that has caches, and there
 * the same program is wrong in both directions: a WRITE hands the firmware a
 * physical page whose newest bytes are still in the CPU's cache, and a READ
 * lets the ARM overwrite a page whose stale dirty lines are evicted over the
 * fresh bytes afterwards.
 *
 * WHAT DOES *NOT* SAVE US.  Three things are routinely mistaken for coherence
 * here and none of them reaches this class:
 *   - DTT0 = 0x003fc060 (pstart040.s:326) inhibits the low 1 GB for data, but a
 *     TTR matches LOGICAL addresses.  It covers THIS DRIVER'S accesses (cp->addr
 *     is a physical address by contract, dereferenced through the low identity
 *     alias) and the board window.  It does NOT cover the same physical page's
 *     other aliases -- and user pages are copyback (hat_cm_ram = 0x20, default
 *     since 2026-07-30), which is exactly where a raw-I/O buffer lives.
 *   - /SNOOP covers 68k local-bus cycles only; the piscsi path has the ARM write
 *     Zynq DDR from its own memory system, which is not a 68k bus cycle at all,
 *     and on v0.2 boards the net is a no-connect anyway.
 *   - the bounce buffer.  See the BOUNCE_THRESH correction above: nothing in
 *     AMIX RAM is ever staged, so there is no copy step to be coherent behind.
 *
 * THE GATE.  This file is compiled ONCE, with -m68020, and the one object is
 * linked into kernels that run on an emulated 030, an emulated 040 and (from F4)
 * a real 68060.  There is no compile-time discriminator available, and `cputype`
 * may NOT be referenced -- the stock kernel has no such symbol, so an extern to
 * it would break the nm -u clean gate on the 030 line.  So the class is a
 * driver-owned global, default OFF, poked through /dev/kmem exactly like the
 * port lane's hg_on / i40_on / hat_cm_ram:
 *
 *     z3660_cache = 0   no cache instruction is reachable.  THE SHIPPING
 *                       DEFAULT: every existing image behaves as it always has,
 *                       for the cost of one tstl/beq per boundary.
 *                 = 40  real 68040 data cache
 *                 = 60  real 68060 data cache
 *
 * That default is what makes it safe to land this before F4 rather than after,
 * and it makes F4's proof single-variable: same kernel, same object, flag off
 * versus flag on.
 */
long	z3660_cache;		/* 0 = off (default), 40 = 68040 DC, 60 = 68060 DC */
long	z3660_ci_enforce;	/* 0 = warn on a failed free-ride check, else refuse */

/* attach-time capture + verdict (all kmem-readable; see docs/BLIZZARD-F3.md §7) */
ulong	z3660_dtt0, z3660_dtt1, z3660_cacr;
ulong	z3660_ci_ok;		/* 0 = not checked, 1 = free ride verified, 2 = FAILED */
ulong	z3660_map_fails;	/* z3660map() mapping failures (ENOMEM)       */
ulong	z3660_short_n;		/* READ/WRITE refused: blocks*bs > nbyte (ZS-04) */
ulong	z3660_sptalloc_unsafe;	/* sptalloc arm taken with maintenance armed */

#ifndef	HOST_TEST
/*
 * 040/060 control-register reads, as raw .word so the -m68020 assembler accepts
 * them, with the destination pinned by an explicit register variable.  Verified
 * against this toolchain (gcc 2.7.2.3 / GNU as 2.8.1) by disassembly:
 *   4e7a 0006 = movec %dtt0,%d0   4e7a 0007 = movec %dtt1,%d0
 *   4e7a 0002 = movec %cacr,%d0
 * Every caller is gated on z3660_cache != 0, so none of this is reachable on the
 * 68030 line, where these words would take a line-F exception.
 */
static ulong
z3660_rd_dtt0()
{
	register ulong	v __asm__("d0");

	__asm__ __volatile__( ".word 0x4e7a,0x0006" : "=d" (v));
	return v;
}

static ulong
z3660_rd_dtt1()
{
	register ulong	v __asm__("d0");

	__asm__ __volatile__( ".word 0x4e7a,0x0007" : "=d" (v));
	return v;
}

static ulong
z3660_rd_cacr()
{
	register ulong	v __asm__("d0");

	__asm__ __volatile__( ".word 0x4e7a,0x0002" : "=d" (v));
	return v;
}
#else	/* HOST_TEST: the harness supplies the register values so BOTH arms of the
	 * free-ride check can be driven -- a check only ever exercised on its
	 * passing arm is not a check. */
ulong	z3660_test_dtt0 = 0x003fc060;	/* the shipped pstart040.s value */
ulong	z3660_test_dtt1 = 0x807fa060;
ulong	z3660_test_cacr = 0x80008000;
static ulong z3660_rd_dtt0() { return z3660_test_dtt0; }
static ulong z3660_rd_dtt1() { return z3660_test_dtt1; }
static ulong z3660_rd_cacr() { return z3660_test_cacr; }
#endif	/* HOST_TEST */

/*
 * Classify one transparent-translation register against one address, for
 * SUPERVISOR DATA accesses:
 *   0 = does not cover this address
 *   1 = covers it, cache-inhibited      (the free ride)
 *   2 = covers it, CACHED               (the free ride is gone)
 *
 * TTR layout (040 and 060 alike; decode confirmed by pstart040.s's own comments,
 * which call ITT0 0x003fc000 "WT-cacheable" and DTT1 0x807fa060 "cache-inhib",
 * and record that serializing DTT0 meant CM 0x60 -> 0x40):
 *   31-24 base   23-16 mask   15 E   14-13 S   6-5 CM   (CM: 0 WT, 1 copyback,
 *   2 CI-serialized, 3 CI-nonserialized)
 */
static int
z3660_ttr_class( t, a)
ulong	t, a;
{
	ulong	base, mask, s, cm;

	if ((t & 0x8000) == 0)			/* E: disabled TTRs cover nothing */
		return 0;
	s = (t >> 13) & 3;			/* 0 = user only, 1 = supervisor only, 2/3 = both */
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
 * F3-M0 -- assert the free ride instead of depending on it silently.
 *
 * The whole board window must be reached cache-inhibited, or this driver cannot
 * talk to the mailbox at all on a machine with a live data cache.  Today that is
 * true by accident of a kernel constant no code here names.  Check it once, at
 * attach, and say so out loud when it stops being true -- this is what catches a
 * future kernel that narrows DTT0 (already booked in the port lane as a separate
 * milestone) before the mailbox starts answering out of a stale cache line.
 *
 * The TTR granularity is 16 MB, so a 0x90000-byte window straddles at most one
 * boundary: checking both endpoints is exhaustive.  A covering-but-cached TTR
 * fails regardless of which register it is, and an address covered by NO enabled
 * TTR fails too -- it would fall to the page tables, whose cache mode this
 * driver cannot read and must not assume.
 *
 * Returns 0 to continue, ENXIO to refuse the attach (only when z3660_ci_enforce
 * is set: a first-silicon boot that refuses its own root device tells you
 * nothing, so the default is to measure loudly and carry on).
 *
 * Non-static so the host harness can drive BOTH arms: a check only ever
 * exercised on its passing arm is not a check.
 */
int
z3660_ci_check( lo, hi)
ulong	lo, hi;			/* board window: lo inclusive, hi exclusive */
{
	ulong	a;
	int	i, c0, c1, bad;

	if (z3660_cache == 0) {		/* emulated CPU: nothing to check, nothing to do */
		z3660_ci_ok = 0;
		return 0;
	}
	z3660_dtt0 = z3660_rd_dtt0();
	z3660_dtt1 = z3660_rd_dtt1();
	z3660_cacr = z3660_rd_cacr();

	bad = 0;
	for (i = 0; i < 2; ++i) {
		a  = i ? (hi - 1) : lo;
		c0 = z3660_ttr_class( z3660_dtt0, a);
		c1 = z3660_ttr_class( z3660_dtt1, a);
		if (c0 == 2 || c1 == 2 || (c0 == 0 && c1 == 0)) {
			bad = 1;
			printf( "z3660: board VA 0x%x is NOT cache-inhibited (dtt0 0x%x dtt1 0x%x)\n",
				a, z3660_dtt0, z3660_dtt1);
		}
	}
	/*
	 * The sptalloc arm is a separate failure: its window is page-table-backed,
	 * and on the 040/060 line sptalloc() ignores its mode argument, so
	 * segkmem_mapin builds a CM=00 leaf -- WRITETHROUGH CACHEABLE (port
	 * src/devkvmap040.s header; src/segkmem040.s B1 note).  Not copyback, not
	 * NCS.  See the mapping note above z3660map().
	 */
	if (z3660_direct_map == 0) {
		z3660_sptalloc_unsafe++;
		bad = 1;
		printf( "z3660: sptalloc mapping arm is unsupported with a live data cache\n");
	}
	if (bad == 0) {
		z3660_ci_ok = 1;
		return 0;
	}
	z3660_ci_ok = 2;
	/* say what happens next: the default carries on, it does not refuse */
	printf( "z3660: cache-inhibit assertion FAILED (cache=%d cacr 0x%x), %s\n",
		(int)z3660_cache, z3660_cacr,
		z3660_ci_enforce ? "attach refused" : "not enforced, continuing");
	return z3660_ci_enforce ? ENXIO : 0;
}

/*
 * ---------------------------------------------------------------------------
 * F3-M1 -- the maintenance itself.
 * ---------------------------------------------------------------------------
 *
 * Line ops as raw .word, verified against this toolchain by disassembly:
 *   f468 = cpushl dc,%a0@     f448 = cinvl dc,%a0@     4e71 = nop
 *
 * WHY EVERY PUSH IS FOLLOWED BY AN INVALIDATE.  On the 68040 CPUSHL pushes AND
 * invalidates.  On the 68060 that invalidation is conditional on CACR.DPI --
 * clear pushes and invalidates, set pushes and leaves the line VALID.  The port
 * lane's own DMA contract (docs/contracts/A3091-B2-PREPARE-PATCH-SPEC.md) records
 * the explicit CINVL as harmless on the 040 and recommends it wherever invalid
 * state is part of the contract, which it is here.  One unconditional sequence is
 * then correct on both parts with no CPU-class branch, and CACR is captured at
 * attach so a set DPI is visible rather than inferred.
 *
 * WHY PUSH BEFORE, NEVER INVALIDATE AFTER, ON ANYTHING THE CPU WRITES.  CINVL
 * DISCARDS a dirty line without writing it back.  These ranges round outward to
 * 16-byte lines that also cover bytes this driver never touched; invalidating
 * after would throw away whatever else lived in those lines.  CPUSHL writes them
 * back first, so it is safe on a partial line where CINVL is not.
 */
ulong	z3660_push_n, z3660_inv_n;		/* line-op invocations                 */
ulong	z3660_push_bytes, z3660_inv_bytes;	/* bytes covered (pre-rounding)        */
ulong	z3660_bounce_wr_n;			/* WRITE staging fired -- expect 0     */
ulong	z3660_bounce_rd_n;			/* READ came back via the bounce       */
ulong	z3660_pagecross_n;			/* chunks spanning a page boundary     */
ulong	z3660_range_ovf;			/* impossible range refused            */

#ifdef	Z3660_DIAG
/*
 * Z3660_DIAG -- the DI-1 diagnostics below (the page-cross ring and the fault
 * knob) are compiled only with -DZ3660_DIAG, for a diagnostic cut.  The
 * shipped object has neither: no ring memory, no knob, no test on the I/O
 * path.  z3660_pagecross_n, the census counter, stays in every build.
 */

/*
 * PAGE-CROSS RING (DI-1 diagnostic, read-only).  z3660_pagecross_n says HOW MANY
 * chunks crossed a page edge; this says WHICH.  Every crossing the census counts
 * is also copied into a 16-entry ring that a running kernel exposes to
 * kmemdump / adb / READ_MEM.  Recording only: the transfer that follows is
 * byte-for-byte the one it always was, and nothing here ever reads the ring.
 *
 * Fixed layout, every field a 32-bit big-endian ulong (offsets asserted below
 * for the kernel; decode recipe in NOTES.md and docs/PAGECROSS-RING.md):
 *
 *   z3660_pagecross_ring   +0          magic 0x5A504352 "ZPCR" (initialized data)
 *                          +4 + 32*i   entry i, i = 0..15:
 *     +0  seq     z3660_pagecross_n just after this crossing (1, 2, ...);
 *                 0 = slot never written
 *     +4  flags   bit 0: 1 = WRITE (TO_DEVICE), 0 = READ
 *     +8  unit    piscsi unit
 *     +12 block   LBA of THIS chunk, in the unit's blocks
 *     +16 len     bytes of this chunk
 *     +20 pa      physical start of this chunk (handed to the firmware as *_ADDR3)
 *     +24 req     cp->addr: the start of the whole request as the caller handed
 *                 it.  The caller's kernel VA is NOT visible here -- startio()
 *                 vtop()s before z3660queue() runs and this driver is forbidden to
 *                 translate back -- so this is the physical request base; pa-req
 *                 is the chunk's offset inside the request.
 *     +28 reqlen  bytes of the whole request (blocks * bs)
 *
 *   z3660_pagecross_ring_idx   the slot the NEXT crossing will take (0..15); the
 *                 newest entry is (idx - 1) & 15.  Slots wrap; seq orders them.
 */
#define	Z3660_PCR_N	16			/* ring entries (power of two) */
#define	Z3660_PCR_MAGIC	0x5A504352		/* "ZPCR" */
#define	Z3660_PCR_WRITE	0x1			/* flags bit 0 */

struct z3660_pcent {
	ulong	seq, flags, unit, block, len, pa, req, reqlen;
};
struct z3660_pcring {
	ulong			magic;
	struct z3660_pcent	e[Z3660_PCR_N];
};
struct z3660_pcring	z3660_pagecross_ring = { Z3660_PCR_MAGIC };
ulong	z3660_pagecross_ring_idx;		/* next slot to write, 0..15   */

#ifndef	HOST_TEST
/* the documented offsets ARE the layout: 4 + 16 * 32 bytes, no padding */
typedef char	z3660_pcr_layout_check[
	(sizeof (struct z3660_pcent) == 32 &&
	 sizeof (struct z3660_pcring) == 4 + Z3660_PCR_N * 32) ? 1 : -1];
#endif

static void
z3660_pcr_note( unit, write, block, len, pa, req, reqlen)
int	unit, write;
ulong	block, len, pa, req, reqlen;
{
	struct z3660_pcent	*e;

	e = &z3660_pagecross_ring.e[z3660_pagecross_ring_idx & (Z3660_PCR_N - 1)];
	e->flags  = write ? Z3660_PCR_WRITE : 0;
	e->unit   = (ulong)unit;
	e->block  = block;
	e->len    = len;
	e->pa     = pa;
	e->req    = req;
	e->reqlen = reqlen;
	e->seq    = z3660_pagecross_n;		/* last: a non-zero seq = complete */
	z3660_pagecross_ring_idx = (z3660_pagecross_ring_idx + 1) & (Z3660_PCR_N - 1);
}

/*
 * FAULT KNOB -- DI-1 DIAGNOSTIC CUTS ONLY, NEVER IN A SHIPPING CHAIN.
 * The emulated Z3660 mailbox is synchronous and cannot fail a transfer, so the
 * kernel's own error -> retry handling (dd.c's sdintr retry, the completion
 * order shims) is unreachable on the rig.  These patchable longs let the host
 * (amiberry WRITE_MEM) or adb -w arm ONE driver-side fault on the next block
 * WRITE whose starting LBA is z3660_fault_lba (docs/FAULT-KNOB.md):
 *
 *   z3660_fault_lba   0 = off, the default: one tstl per READ/WRITE and
 *                     nothing else.  Else the starting LBA, in the unit's
 *                     blocks, of the WRITE to fault.  Cleared to 0 when the
 *                     knob fires: one-shot.
 *   z3660_fault_mode  0 = REFUSE: complete exactly as a z3660map() failure
 *                         does (status 0xff, okay FALSE), no transfer, no
 *                         doorbell.
 *                     1 = SHIFT: do the WRITE with the block register set to
 *                         block + z3660_fault_shift, reported GOOD: the payload
 *                         lands at the wrong LBA, a misplaced piece made at the
 *                         mailbox.  REFUSE instead if the shifted range would
 *                         start below 0 or pass the unit end.
 *                     any other value = REFUSE.
 *   z3660_fault_n     times the knob fired, in either mode.
 *   z3660_fault_shift SHIFT's signed offset in blocks, default +4 (2 KiB on a
 *                     disk).  -4 armed on the third 2 KiB piece of an 8 KiB
 *                     inode-block write is DI-1's picture
 *                     (docs/DI-1-misplaced-write.md §4.1).
 *
 * Reads, writes starting at any other LBA, CD-ROM writes and every request a
 * guard below refuses are untouched: the test runs after ZS-04, so it only
 * ever replaces a transfer that would otherwise have happened.  All four are
 * explicitly initialized, so gcc 2.7.2.3 places them in .data (not COMMON):
 * each has a fixed .data offset in the object and file bytes in the kernel.
 */
ulong	z3660_fault_lba   = 0;			/* 0 = off; else the WRITE LBA */
ulong	z3660_fault_mode  = 0;			/* 0 REFUSE, 1 SHIFT           */
ulong	z3660_fault_n     = 0;			/* times fired                 */
long	z3660_fault_shift = 4;			/* SHIFT: blocks added, signed */
#endif	/* Z3660_DIAG */

#ifndef	HOST_TEST
#define	Z3660_CPUSHL(p)	__asm__ __volatile__( ".word 0xf468" : : "a" (p) : "memory")
#define	Z3660_CINVL(p)	__asm__ __volatile__( ".word 0xf448" : : "a" (p) : "memory")
#define	Z3660_NOP()	__asm__ __volatile__( ".word 0x4e71" : : : "memory")
#define	Z3660_LINEPTR	register uchar *p __asm__("a0")
#else	/* the harness has no m68k cache to maintain; the ranging logic is still
	 * walked, and the counters still move, so both are testable on the host. */
#define	Z3660_CPUSHL(p)	((void)(p))
#define	Z3660_CINVL(p)	((void)(p))
#define	Z3660_NOP()	((void)0)
#define	Z3660_LINEPTR	uchar *p
#endif

/*
 * Push-and-invalidate every line covering [pa, pa+len).  `pa` is a PHYSICAL
 * address -- which is what this driver holds anyway (cp->addr is physical by
 * contract, NOTES.md 2026-07-11 (a)) and exactly what the line ops want: they
 * select by physical line on a physically-tagged cache, so one op covers EVERY
 * virtual alias of that RAM, including the copyback user mapping a raw-I/O
 * buffer actually lives in.  No vtop, no bp_map, no alias bookkeeping.
 */
static void
z3660_push( pa, len)
ulong	pa, len;
{
	Z3660_LINEPTR;
	ulong	end;

	if (z3660_cache == 0 || len == 0)
		return;
	if (pa + len < pa) {			/* wrap: refuse rather than loop wild */
		z3660_range_ovf++;
		return;
	}
	p   = (uchar *)(pa & ~15UL);
	end = (pa + len + 15) & ~15UL;
	while ((ulong)p < end) {
		Z3660_CPUSHL( p);
		Z3660_CINVL( p);
		p += 16;
	}
	z3660_push_n++;
	z3660_push_bytes += len;
}

/*
 * Invalidate every line covering [pa, pa+len) -- FROM_DEVICE completion only,
 * and only on the direct-DMA arm.
 *
 * The outward rounding is safe HERE in a way it is not in general: the same
 * range was pushed-and-invalidated before the transfer was armed, the whole
 * transaction runs at spl6, the mailbox op is synchronous, and the 040/060 data
 * cache does not prefetch -- so no line covering the range can be dirty when
 * this runs, and the invalidate cannot discard anything.  That argument is the
 * thing that stops being true if this driver ever becomes asynchronous.
 */
static void
z3660_inv( pa, len)
ulong	pa, len;
{
	Z3660_LINEPTR;
	ulong	end;

	if (z3660_cache == 0 || len == 0)
		return;
	if (pa + len < pa) {
		z3660_range_ovf++;
		return;
	}
	p   = (uchar *)(pa & ~15UL);
	end = (pa + len + 15) & ~15UL;
	while ((ulong)p < end) {
		Z3660_CINVL( p);
		p += 16;
	}
	z3660_inv_n++;
	z3660_inv_bytes += len;
}

/*
 * S4 -- the doorbell/readback ordering barrier.
 *
 * DTT0 is CM=11, cache-inhibited NONSERIALIZED, so the doorbell write and the
 * USED_DMA read that follows it are ordered only because the 060 store buffer is
 * currently OFF (CACR bit 29; 060-D-CACHE-KNOBS-PLAN.md lists turning it on as
 * candidate 1).  The moment that knob lands, the read could overtake a buffered
 * doorbell and return the PREVIOUS transaction's USED_DMA -- which would send the
 * driver down the wrong completion arm, silently.
 *
 * The barrier is placed now, gated, so it is in the code before the hazard is
 * armed.  It costs nothing today.  THAT `nop` SERIALIZES PENDING WRITES ON THE
 * 68060 IS ASSUMED, NOT MEASURED: the claim is owed a read of the MC68060UM
 * before the store-buffer rung, on the same discipline that made F1-M0 settle
 * PCR bit 1 from the manual before any PCR code shipped.
 */
static void
z3660_sync()
{
	if (z3660_cache == 0)
		return;
	Z3660_NOP();
}

static int
z3660_enter()
{
	int	s;

	s = spl6();				/* mask the clock; token = prior IPL */
	z3660_nest_hits += (z3660_nest_depth != 0);
	z3660_nest_depth++;
	return s;
}

static void
z3660_leave( s)
int	s;
{
	z3660_nest_depth--;
	splx( s);				/* restore the caller's IPL */
}

/*
 * ZS-02 -- the mailbox signature.  Detection may only claim a board whose
 * mailbox answers something the OPEN BUS cannot produce.  The old test,
 * DRVTYPE in {0,1}, is passed by a bus that reads all-zero (the all-zero hole).
 *
 * The piscsi protocol has no version or magic register (z3660_scsi_enums.h,
 * fork and stock alike), so the signature is built from what every firmware
 * does have, fork (scsi.c handle_piscsi_reg_write/handle_piscsi_read) and
 * stock (upstream main, same functions) and the amiberry emulation alike:
 *
 *   1. two STORAGE registers, written with two different keys and read back
 *      in the order they were written:
 *        P_READ_ADDR2  (0x24)  <- Z3660_SIG_K1 0xA55A3CC3, must read K1
 *        P_WRITE_ADDR2 (0x244) <- Z3660_SIG_K2 0x3CC3A55A, must read K2
 *      All-zero and all-ones fail (neither key is 0 or ~0), an address echo
 *      fails (neither key is a board address or offset, in either half), and
 *      a bus that holds the LAST driven value fails because 0x24 is read
 *      after 0x244 was written and returns K2, not K1.
 *   2. a cross-register coupling RAM cannot fake: P_DRVNUMX (0x90) is written
 *      with two different units and P_DRVNUM (0x08), which is never written,
 *      must follow it both times (it returns piscsi_cur_drive).  Plain memory
 *      at the probe address passes 1 and fails this.
 *   3. P_DRVTYPE (0x0C) in {0,1} for the unit left selected, as before.
 *
 * Both ADDR2 cells are length registers that every transfer rewrites before
 * its doorbell, and DRVNUMX is rewritten by every command, so the probe leaves
 * nothing behind.  `leave` is the unit left selected afterwards; the first
 * coupling value is leave^1, so it always differs from the second.
 * 1 = answered; the values read are kept in z3660_sig_rd[] for kmem.
 */
#define	Z3660_SIG_K1	0xA55A3CC3UL
#define	Z3660_SIG_K2	0x3CC3A55AUL

ulong	z3660_sig_ok;		/* 1 once the mailbox has answered the signature */
ulong	z3660_sig_fails;	/* signature attempts that failed                */
ulong	z3660_sig_deferred;	/* 1 = AutoConfig board attached, sweep deferred */
ulong	z3660_sig_rd[5];	/* last reads: ADDR2 x2, DRVNUM x2, DRVTYPE      */

static int
z3660_sig( leave)
int	leave;
{
	ulong	p;

	p = (ulong)(leave ^ 1);
	Z3660_WRA( P_READ_ADDR2,  Z3660_SIG_K1);	/* ZS-05: every access armed */
	Z3660_WRA( P_WRITE_ADDR2, Z3660_SIG_K2);
	Z3660_RDA( P_READ_ADDR2, z3660_sig_rd[0]);	/* first written, read first */
	Z3660_RDA( P_WRITE_ADDR2, z3660_sig_rd[1]);
	Z3660_WRA( P_DRVNUMX, p);
	Z3660_RDA( P_DRVNUM, z3660_sig_rd[2]);
	Z3660_WRA( P_DRVNUMX, leave);
	Z3660_RDA( P_DRVNUM, z3660_sig_rd[3]);
	Z3660_RDA( P_DRVTYPE, z3660_sig_rd[4]);	/* firmware returns 0 or 1 */
	if (z3660_sig_rd[0] == Z3660_SIG_K1 && z3660_sig_rd[1] == Z3660_SIG_K2 &&
	    z3660_sig_rd[2] == p && z3660_sig_rd[3] == (ulong)leave &&
	    z3660_sig_rd[4] <= 1) {
		z3660_sig_ok = 1;
		return 1;
	}
	z3660_sig_fails++;
	return 0;
}

#ifdef	Z3660SCSI_MODULE
/*
 * The module form: the fixed base passes z3660gate.c (the same text in
 * z3660eth) before its first access.  It makes no write: the
 * machine identified as an A3000 or A4000 (unless fixed=1), no boot memory
 * region and no other AutoConfig board over the window, a read-only bprobe
 * that does not fault, and the window not a mirror of memory.  0 = go on to
 * the signature; ENXIO = refused, one console line, the window never
 * written.  z3660_fixed_ram and z3660_fixed_berr keep their names; the
 * other counters are z3660_fixed_* too (z3660gate.c).
 */
#ifdef	__STDC__
#define	ZFW(n)	z3660_fixed_ ## n
#else			/* the kernel build's -traditional cpp */
#define	ZFW(n)	z3660_fixed_/**/n
#endif
#define	ZFW_TAG	"z3660"
#include	"z3660gate.c"
#else	/* the static driver, unchanged */
/*
 * The fixed base before its first access.  Nothing has proved a board there:
 * on an AGA box without a Z3660 the address is empty Zorro III space (where
 * the access ends in a bus error) or something else's memory (the
 * signature's writes would land in it).  So, with no access at all, refuse a window that
 * overlaps a memory region the boot handed the kernel; then read one byte of
 * the first signature cell with bus errors caught (bprobe, read-only), the
 * cell z3660_sig()'s first arming read takes next.  0 = go on to the
 * signature; ENXIO = no board, the window is never written.
 */
ulong	z3660_fixed_ram;	/* fixed window refused: overlaps a memory region */
ulong	z3660_fixed_berr;	/* fixed window refused: the probe read faulted   */

static int
z3660_fixed_gate()
{
	ulong	lo, hi, b, t;
	int	i;

	b = (ulong)Z3660_FIXED;
	t = b + (ulong)Z3660_WINDOW_TOP;
	for (i = 0; i < 16; i++) {
		lo = BI_MEMLO( i);
		hi = BI_MEMHI( i);
		if (lo < hi && lo < t && hi > b) {
			z3660_fixed_ram++;
			return ENXIO;
		}
	}
	if (bprobe( (caddr_t)(b + PISCSI_OFFSET + P_READ_ADDR2), -1)) {
		z3660_fixed_berr++;
		return ENXIO;
	}
	return 0;
}

#endif	/* Z3660SCSI_MODULE */

/*
 * Map the register window and the bounce buffer into kernel VA and verify the
 * mailbox answers.  0 on success; ENXIO when no Z3660 is present.
 *
 * Detection is multi-method (hydra-style): bootinfo's autocon table first;
 * when that misses (table unreliable on 2.1, or the board is outside the
 * autoconfig chain at the fixed base) probe Z3660_FIXED directly -- but only
 * on AGA, so the ECS build box (no Z3660, open bus at 0x10000000) never goes
 * there.  The mailbox is then verified by the ZS-02 signature (z3660_sig()).
 *
 * DECISION ORDER (ZS-02, NOTES.md 2026-09-27):
 *   1. autocon(0x144B0001) -- the board's own ConfigDev.  AutoConfig has
 *      already proved a Z3660 is there, so a signature that does not answer
 *      YET does not un-find it: the board attaches, the unit sweep is deferred
 *      (one console line), and every later command re-tries the signature
 *      before it trusts any geometry (z3660_geom_get()).
 *   2. only when autocon() finds nothing, and only on AGA (VPOSR >= 0x22):
 *      the fixed base 0x10000000.  Here nothing but the signature says a Z3660
 *      is present, so no signature means ENXIO and the window is dropped.
 *      Before the signature's first write, z3660_fixed_gate(): ENXIO when
 *      the window overlaps a boot memory region (no access), or when a
 *      read-only bprobe of the first signature cell takes a bus error.
 *
 * MAPPING STRATEGY -- why the metal box needs no sptalloc() at all.
 *
 * AMIX's supervisor root table has FOUR level-A entries, one per 1 GB section
 * (tc_on encodes TIA=2; the table is built in ml/exp pstart()).  Entry 0, which
 * covers VA 0x00000000-0x3FFFFFFF, is a single EARLY-TERMINATION page descriptor
 * whose page address is 0 -- a straight identity map of the whole low 1 GB, RAM
 * or not.  That is why immu.h defines phystokv(p) as (p), why stock Amiga
 * drivers simply dereference the address autocon() gave them, and why the AGA
 * gate above can read VPOSR at 0xDFF004 before anything has been mapped.  Only
 * section 1 (VSECT1 = 0x40000000, the kernel-virtual arena) is page-table-backed,
 * and section 1 is what sptalloc() hands addresses out of.
 *
 * This is NOT the 68030 transparent-translation registers: amiga/boot/copyit.s
 * pmoves ZERO into %tt0/%tt1, and ttrap.s's "tt0_on" word 0x003F0143 has E=0 --
 * its own comment says "Disable".  TT is off in AMIX; the low-1 GB reachability
 * is a page-table early termination.  Same 0x40000000 boundary, different
 * mechanism than the "TT-gap safe" story this driver used to tell.  (The driver
 * already depends on that identity in its datapath: cp->addr is a PHYSICAL
 * address by contract -- see NOTES.md 2026-07-11 (a) -- and z3660_rw() both
 * bcopy()s through it and hands it to the firmware as *_ADDR3 unchanged.)
 *
 * So when the board sits below VSECT1 -- the shipped Z3660 config, autoconfig_rtg
 * NO, fixed base 0x10000000 -- its physical address ALREADY IS a valid supervisor
 * VA and no mapping call is needed.  That matters: sptalloc() draws from sptmap,
 * a HARDCODED 2048-page (4 MB) resource map that page[] -- sized by presented RAM
 * -- is carved out of first, so its free runs shrink as RAM grows (this is what
 * made the sibling z3660eth driver's 65-page mapping fail past ~83 MB, printing
 * "no Z3660 ethernet found" for a perfectly visible board).  The pages here
 * (REGS_PAGES + BOUNCE_PAGES -- 33 on this NBPP=2048 kernel) were sitting inside
 * that budget for no reason.
 *
 * BOTH windows can go direct because BOTH are board apertures, not kernel RAM.
 * The register window is obvious.  The bounce buffer is the subtler one: despite
 * the name it is NOT memory this driver allocates for DMA staging -- it is the
 * FIRMWARE's staging area at a fixed board offset (Z3660 src/memorymap.h:
 * SCSI_NO_DMA_ADDRESS = RTG_BASE+0x80000), which both sides address by that
 * offset and which the driver only ever bcopy()s to/from.  Its address is never
 * vtop()'d and never handed to the firmware (*_ADDR3 always carries the caller's
 * buffer), so moving it from an sptalloc'd VA to its physical address is
 * invisible to the datapath.  Hence 33 pages freed, not 1.
 *
 * sptalloc() is kept for a board at or above VSECT1 -- autoconfig_rtg YES puts
 * the combo window at 0x40000000, inside the page-table-backed section, exactly
 * the case a4091-init.c has always handled.  The direct path is chosen only when
 * the ENTIRE span the driver touches (base .. base+Z3660_WINDOW_TOP) stays below
 * VSECT1, so a board based just under the boundary still takes the mapped path
 * rather than running off the end of section 0.
 *
 * CACHE SEMANTICS -- CORRECTED 2026-08-24 (BLIZZARD F3).  This paragraph used to
 * say the two arms were identical because "this kernel has no PG_CI bit at all".
 * That is a 68030 fact (stock immu.h defines only PG_ADDR/PG_LOCK/PG_M/PG_REF/
 * PG_W/PG_V) restated as a universal one, and on the 040/060 kernel line it is
 * false: a leaf PTE there carries a two-bit CM field at bits 6-5 which the kernel
 * already writes (hat_cm_ram = 0x20 copyback for managed RAM; u-area leaf 0x60 =
 * noncachable).  The two arms are NOT alike:
 *
 *   DIRECT arm (below VSECT1, the shipped config): the board window is reached
 *   through the low identity alias, and pstart040.s:326 sets DTT0 = 0x003fc060 --
 *   the whole low 1 GB cache-inhibited for DATA.  The mailbox and the bounce
 *   aperture are CI for free.  This driver depends on that, so as of F3-M0 it
 *   ASSERTS it at attach (z3660_ci_check) instead of assuming it.
 *
 *   SPTALLOC arm (board at/above VSECT1, i.e. autoconfig_rtg YES): the mapping is
 *   page-table-backed.  CORRECTED 2026-09-27: it is NOT copyback via hat_cm_ram
 *   -- hat_cm_ram applies to managed pages only; an unmanaged device page mapped
 *   for a USER (hat_devload) gets Lcm_dev, unconditionally NCS on the r13 /
 *   candidate-2 / candidate-3 kernels, which have no hat_cm_fb table, and NCS on
 *   the driver-line base unless a registered framebuffer range makes it NC
 *   (measured on the bench).  But this arm is a
 *   KERNEL mapping that never reaches Lcm_sel: sptalloc() ignores its mode and
 *   segkmem_mapin copies a CM=00 template, i.e. WRITETHROUGH CACHEABLE (port
 *   src/devkvmap040.s header).  A cacheable mailbox is still a broken one, so
 *   this arm stays UNSUPPORTED on real 040/060 silicon (the remedy is an NCS
 *   dev_kvmap, as va2000 does); it is detected and counted
 *   (z3660_sptalloc_unsafe), not silently taken.
 *
 * Neither mapping was ever freed, on either path.
 */
static int
z3660map()
{
	long	base, size;
	ulong	bp;
	int	e, found;

	if (regs)
		return 0;
	found = autocon( Z3660_PROD, 0, &base, &size);
	unless (found) {
#ifdef	Z3660SCSI_MODULE
		base = Z3660_FIXED;	/* the gate decides, writing nothing */
		if (z3660_fixed_gate( (ulong)base, (ulong)Z3660_WINDOW_TOP)) {
			z3660_present = 0;
			return ENXIO;	/* refused: one console line said why */
		}
#else
		/*
		 * Agnus/Alice id = VPOSR bits 8..14: 0x00/0x10 OCS NTSC/PAL,
		 * 0x20/0x30 ECS PAL/NTSC, 0x22/0x23/0x32/0x33 AGA Alice.
		 * AGA is the LOW NIBBLE >= 2, not the whole id >= 0x22
		 * (NTSC ECS 0x30 is not AGA).
		 */
		if ((((RDVPOSR() >> 8) & 0x7F) & 0x0F) < 2) {
			z3660_present = 0;
			return ENXIO;	/* ECS/OCS machine -- no Z3660 here */
		}
		base = Z3660_FIXED;	/* AGA: probe the fixed combo window */
		if (z3660_fixed_gate()) {
			z3660_present = 0;
			return ENXIO;	/* memory there, or nothing answers */
		}
#endif
	}
	board_phys = base;
	bp = (ulong)base;

	/*
	 * Whole window inside the identity-mapped section 0?  Then the physical
	 * address is the kernel VA.  The subtraction cannot wrap: bp < VSECT1.
	 */
	if (bp < (ulong)VSECT1 &&
	    ((ulong)VSECT1 - bp) >= (ulong)Z3660_WINDOW_TOP) {
		z3660_direct_map = 1;
		regs   = (volatile uchar *)phystokv( (paddr_t)base + PISCSI_OFFSET);
		bounce = (volatile uchar *)phystokv( (paddr_t)base + BOUNCE_OFFSET);
	} else {
		z3660_direct_map = 0;
		regs   = (volatile uchar *)sptalloc( REGS_PAGES, PG_V,
				phystopfn( (paddr_t)base + PISCSI_OFFSET), 0);
		bounce = (volatile uchar *)sptalloc( BOUNCE_PAGES, PG_V,
				phystopfn( (paddr_t)base + BOUNCE_OFFSET), 0);
	}
	if (regs == 0 || bounce == 0) {
		regs = 0;		/* sptalloc failure, or a base of 0 */
		if (z3660_map_fails++ == 0)	/* retried per command: say it once */
			printf( "z3660: cannot map the board at 0x%x\n", (int)bp);
		return ENOMEM;
	}
	unless (z3660_sig( 6)) {
		unless (found) {
			regs = 0;		/* fixed base: open bus, not a piscsi window */
			z3660_present = 0;
#ifndef	Z3660SCSI_MODULE	/* the module's ENXIO is silent (C4-2 section 2) */
			if (z3660_sig_fails == 1)
				printf( "z3660: no piscsi mailbox at 0x%x\n", (int)bp);
#endif
			return ENXIO;
		}
		/* AutoConfig found it; the mailbox is not answering yet */
		z3660_sig_deferred = 1;
		printf( "z3660: board at 0x%x not answering the mailbox signature; unit sweep deferred\n",
			(int)bp);
	}
	z3660_present = 1;
	/*
	 * F3-M0: with a live CPU data cache, assert that the whole board window
	 * really is reached cache-inhibited before trusting a single further
	 * mailbox answer.  A no-op (and executes no 040/060 instruction) while
	 * z3660_cache is 0, which is every emulated deployment.
	 */
	if (e = z3660_ci_check( bp, bp + (ulong)Z3660_WINDOW_TOP)) {
		regs = 0;
		return e;
	}
	/*
	 * ATTACH: fill the per-unit static-geometry cache in one sweep of all 8
	 * piscsi units, so that no CDB ever pays for block size / block count /
	 * device type again.  See the cache's own comment below for the full
	 * invalidation rationale -- in short, every firmware remap is bracketed by
	 * a 68k reset that reloads this kernel, so the cache cannot go stale.
	 * Runs inside the caller's spl6 mailbox bracket, like the probe above.
	 * Only on a mailbox that answered the signature: a sweep of a window that
	 * reads zeros would name every unit "no drive mapped" (the 2026-09-27
	 * emulator sptalloc-arm console lines, NOTES.md).
	 */
	if (z3660_sig_ok)
		z3660_geom_sweep();
	return 0;
}

#ifndef	Z3660SCSI_MODULE	/* the module registers from z3660scsi_load */
/*
 * sd.c probe hook (see templates/sd.c.in @DRIVER_PROBES@): register the card
 * even when autocon() knows nothing about it.  Returns 1 and the board base
 * when the mailbox is alive.
 */
int
z3660present( ap)
char	**ap;
{
	int	r, s;

	s = z3660_enter();		/* the probe issues a mailbox register sequence */
	r = z3660map();
	z3660_leave( s);
	if (r)
		return 0;
	*ap = (char *)board_phys;
	return 1;
}
#endif	/* !Z3660SCSI_MODULE */

/*
 * ---------------------------------------------------------------------------
 * Per-unit static-geometry cache -- why it exists, and why it never needs
 * invalidating.
 * ---------------------------------------------------------------------------
 *
 * COST.  Every access to this board's window is a CROSS-CORE ROUND TRIP, not a
 * bus cycle: core1 (the guest's own CPU) publishes the access into the shared
 * struct and then HARD-SPINS, retiring no 68k instructions, until core0 picks it
 * up from a cooperative protothread loop that services at most ONE access per
 * iteration -- with the RTG paths, the ethernet thread and an unconditional
 * MPEG-decode call all sitting on the critical path of every one of them (Z3660
 * docs/piscsi-service-path.md 1.1-1.3).  A command's cost is therefore dominated
 * by how many REGISTERS it touches, not by how many bytes it moves.
 *
 * The pre-cache driver spent TEN round trips on a 2 KB READ and nine of them
 * carried no payload.  Four were pure waste, re-fetched on every single CDB:
 *
 *   P_BLOCKSIZE0 + unit*4   block size of the unit
 *   P_PDT                   peripheral device type (0x00 disk / 0x05 CD-ROM)
 *   P_BLOCKS0 + unit*4      block count of the unit
 *   P_DRVNUMX               a second, redundant unit select inside z3660_pdt()
 *
 * Caching those per unit leaves SIX trips for a READ and FIVE for a WRITE --
 * the descriptor triple, the doorbell, and the USED_DMA readback, i.e. only the
 * accesses that actually carry the request.  Nothing on the wire changes: no new
 * register, no new command, no reordering the firmware can observe (see ORDERING
 * below).  The firmware needs no change for this.
 *
 * WHEN COULD A CACHED FACT LEGITIMATELY CHANGE?  All three are fields of the
 * firmware's devs[unit] entry, and every one of them is written ONLY by
 * piscsi_map_drive() (Z3660 src/scsi/scsi.c): block_size at :924/:938/:953, pdt
 * from its is_cd argument, and the block count is derived from d->fs, the
 * f_size() of the backing .hdf captured when that file was opened.  These are
 * fixed-size image files opened once.  The firmware never resizes, re-opens or
 * re-types a mapped unit while the guest runs, and it has no media-change or
 * hot-attach path at all -- config.cd_target[] is consulted only inside
 * piscsi_init().
 *
 * piscsi_map_drive() has exactly two entry points, piscsi_init() and the drive
 * refresh, and BOTH run only with the 68k held in reset: main.c reset_thread()
 * calls piscsi_refresh_drives() and then sets state68k = M68K_RESET, and
 * cpu_emulator.c's reset arm calls piscsi_init() while the 68k is still held.
 * So every remap is bracketed by a guest reset, which reloads the AMIX kernel
 * and zeroes this driver's BSS along with it.  The cache therefore CANNOT
 * outlive the facts it caches, and no runtime invalidation hook is needed -- or
 * even reachable: there is no wire signal by which the guest could learn of a
 * remap, so a driver-side invalidate could never be triggered in the first
 * place.  Rescan/re-probe is covered too: z3660map() refills the whole cache,
 * and it re-runs whenever `regs` is 0.
 *
 * The ONE fact a rescan can genuinely change is whether a unit has a drive
 * mapped at all, so that fact is deliberately left UNCACHED: an entry is marked
 * valid only when the unit reports a nonzero block count -- the driver's own
 * long-standing "the firmware has no drive mapped here" test.  A unit that was
 * empty at attach is thus re-read on every command to it, exactly as before.
 * That is off the hot path, because such a command is refused without touching
 * the medium anyway.
 *
 * ORDERING (the one protocol subtlety).  P_PDT is not addressed per unit: it
 * returns devs[piscsi_cur_drive].pdt, so the unit must be SELECTED first (as
 * backend_drive_present()/fetch_geometry() do in the a3000_scsi Path B mirror).
 * And a read of P_BLOCKSIZE0+4n / P_BLOCKS0+4n REASSIGNS piscsi_cur_drive to n
 * as a side effect (scsi.c :1998, :1944) -- which is why the fill below does
 * both of those reads BEFORE writing P_DRVNUMX and reading P_PDT.  Since all
 * four accesses concern the same unit the firmware is left with
 * piscsi_cur_drive == unit either way, identical to the pre-cache sequence.  On
 * the command path the surviving P_DRVNUMX write still leaves
 * piscsi_cur_drive == unit before the doorbell, which keeps the firmware's
 * `val != piscsi_cur_drive` warning (scsi.c :1388) silent; the data path itself
 * indexes devs[val] from the doorbell's own value, never the selected drive.
 *
 * If a future firmware ever DOES gain a live remap or a media change, it must
 * announce it on the wire (a change counter, or an interrupt).  That is a
 * protocol change, owned by the Z3660 repo -- and this cache is the reason it
 * cannot be introduced there silently.
 */
/*
 * Non-static so a userland tool can read the latched geometry via /dev/kmem --
 * the same diagnostic convention as z3660_lastblock/z3660_blocks0 above.
 */
struct z3660_unitgeom {
	ulong	bs;		/* block size; 512 for a skipped/absent unit          */
	ulong	nblocks;	/* total blocks; 0 == no drive mapped at this unit     */
	ulong	pdt;		/* 0x00 direct-access disk, 0x05 read-only CD-ROM      */
	ulong	valid;		/* nonzero == bs/nblocks/pdt are cached and usable     */
};
struct z3660_unitgeom	z3660_geom[Z3660_NUNITS];

/*
 * The answer for a unit outside the piscsi per-unit arrays -- byte-for-byte what
 * the pre-cache accessors returned when handed an out-of-range unit: block size
 * 512, no blocks (so every data command to it is refused), device type disk.
 */
static struct z3660_unitgeom	z3660_geom_absent = { 512, 0, 0x00, 0 };

/*
 * STOCK-FIRMWARE HARDENING (2026-09-26).  Amix must run on the stock Z3660
 * firmware, which lacks the fork's piscsi_unit_blocks() guard (Z3660 c0510a7).
 * In stock, a read of P_BLOCKS0+4n computes devs[n].fs / devs[n].block_size
 * unguarded (scsi.c, handle_piscsi_read(), PISCSI_CMD_BLOCKS0..7), and
 * block_size is 0 for every unit with no drive mapped: devs[] is BSS, only
 * piscsi_map_drive() assigns it, and piscsi_shutdown() zeroes it again.  The
 * 64-bit quotient then comes out of the EABI divide helper with a zero
 * divisor: 0 while fs is still 0, but all-ones (0xFFFFFFFF on the wire) once
 * a unit has been mapped and shut down, since shutdown clears block_size and
 * leaves fs stale.  The pre-hardening fill read P_BLOCKS0 for all 8 units at
 * attach, so it asked stock firmware to divide by zero on every boot.
 *
 * P_BLOCKSIZE0+4n, by contrast, is a plain devs[n].block_size load in EVERY
 * firmware.  So it is read FIRST, and a unit whose block size is not a power
 * of two in 512..4096 is skipped right there: P_BLOCKS0 is never read for it
 * (no divide asked of any firmware), nothing is cached, it keeps the absent
 * answer (bs 512, 0 blocks, pdt 0 -- byte-identical to what the fork firmware's
 * 0-block unit always produced), and every data command to it is refused
 * before a doorbell.  A valid block size with a 0 block count is skipped the
 * same way.  Each skipped unit is named on the console once per boot: the
 * units with no drive mapped (block size 0) together on one line after the
 * sweep, "z3660: units 1-5,7: no drive mapped"; a bad geometry on a line of
 * its own.
 */
ulong	z3660_skipmask;		/* bit n: unit n was skipped (and reported)   */
ulong	z3660_skip_msgs;	/* console lines emitted by the skip path     */
static ulong	z3660_nodrv_new;	/* units skipped as unmapped, not yet named */
ulong	z3660_skip_recovered;	/* skipped units that later answered valid    */

/* the only block sizes a real piscsi unit reports: 512 (disk) .. 2048 (CD) */
static int
z3660_bs_ok( bs)
ulong	bs;
{
	return bs >= 512 && bs <= 4096 && (bs & (bs - 1)) == 0;
}

static void
z3660_geom_skip( unit, bs, nb)
int	unit;
ulong	bs, nb;
{
	/* the absent answer, field by field (no struct copy -> no memcpy ref) */
	z3660_geom[unit].bs      = z3660_geom_absent.bs;	/* 512 */
	z3660_geom[unit].nblocks = z3660_geom_absent.nblocks;	/* 0   */
	z3660_geom[unit].pdt     = z3660_geom_absent.pdt;	/* disk */
	z3660_geom[unit].valid   = 0;
	if ((z3660_skipmask & (1UL << unit)) == 0) {
		z3660_skipmask |= 1UL << unit;
		if (bs == 0) {
			z3660_nodrv_new |= 1UL << unit;	/* named by z3660_nodrv_say() */
			return;
		}
		z3660_skip_msgs++;
		printf( "z3660: unit %d: bad geometry (blocksize 0x%x, blocks 0x%x), skipped\n",
			unit, (int)bs, (int)nb);
	}
}

/*
 * Name the units newly skipped with no drive mapped, on one line: runs of
 * three or more as a range ("units 1-5,7", "unit 3").  Unit numbers are one
 * digit (Z3660_NUNITS 8), so the line is built in place without sprintf.
 */
static void
z3660_nodrv_say()
{
	char	b[2 * Z3660_NUNITS + 1];
	int	i, j, n, k;

	if (z3660_nodrv_new == 0)
		return;
	n = k = 0;
	for (i = 0; i < Z3660_NUNITS; i = j) {
		if ((z3660_nodrv_new & (1UL << i)) == 0) {
			j = i + 1;
			continue;
		}
		for (j = i + 1; j < Z3660_NUNITS && (z3660_nodrv_new & (1UL << j)); ++j)
			;
		if (k)
			b[k++] = ',';
		b[k++] = '0' + i;
		n += j - i;
		if (j - i >= 3) {
			b[k++] = '-';
			b[k++] = '0' + (j - 1);
		} else if (j - i == 2) {
			b[k++] = ',';
			b[k++] = '0' + (j - 1);
		}
	}
	b[k] = 0;
	z3660_nodrv_new = 0;
	z3660_skip_msgs++;
	printf( "z3660: unit%s %s: no drive mapped\n", n > 1 ? "s" : "", b);
}

/*
 * Read one unit's static geometry off the mailbox and latch it: four round trips
 * for a present unit, paid once per unit at attach; ONE (the block size) for a
 * skipped one.  See ORDERING above for why the two per-unit array reads must
 * precede the P_DRVNUMX select and the P_PDT read, and STOCK-FIRMWARE HARDENING
 * for why the block size is read, and judged, before the block count.
 */
static void
z3660_geom_fill( unit)
int	unit;
{
	ulong	bs, nb;

	ulong	pdt;

	Z3660_RDA( P_BLOCKSIZE0 + unit * 4, bs);	/* no divide in any firmware */
	if (!z3660_bs_ok( bs)) {
		z3660_geom_skip( unit, bs, 0UL);
		return;
	}
	Z3660_RDA( P_BLOCKS0 + unit * 4, nb);	/* safe: block_size != 0 here */
	if (nb == 0) {
		z3660_geom_skip( unit, bs, nb);
		return;
	}
	Z3660_WRA( P_DRVNUMX, unit);
	Z3660_RDA( P_PDT, pdt);
	z3660_geom[unit].pdt     = pdt;
	z3660_geom[unit].bs      = bs;
	z3660_geom[unit].nblocks = nb;
	z3660_geom[unit].valid   = 1;		/* unmapped units stay re-readable */
	/*
	 * A skip is not a mask: the unit is re-read on every command.  So when a
	 * unit that was named "skipped" answers with a drive after all (the
	 * emulator's sptalloc arm read zeros at attach, NOTES 2026-09-27), the
	 * console says so and the skip bit is withdrawn -- z3660_skipmask then
	 * names exactly the units that are skipped NOW.
	 */
	if (z3660_skipmask & (1UL << unit)) {
		z3660_skipmask &= ~(1UL << unit);
		z3660_skip_recovered++;
		printf( "z3660: unit %d: drive answering now (skipped earlier)\n", unit);
	}
}

static void
z3660_geom_sweep()
{
	int	i;

	for (i = 0; i < Z3660_NUNITS; ++i)
		z3660_geom_fill( i);
	z3660_nodrv_say();
}

/*
 * The single geometry entry point on the command path: a cache hit costs no
 * mailbox traffic whatsoever.  A miss can only be a unit that had no drive
 * mapped when the cache was filled, and it then costs exactly what the pre-cache
 * driver always spent -- once per command, not once per fact.
 *
 * A board attached with the sweep deferred (AutoConfig found it, the mailbox
 * did not answer the signature) re-tries the signature first: until it answers,
 * nothing is read, cached or named, and the unit gets the absent answer, so
 * every data command to it is refused exactly as an unmapped unit's would be.
 * The first command after it answers runs the deferred sweep, and re-selects
 * its own unit, which the sweep moved.
 */
static struct z3660_unitgeom *
z3660_geom_get( unit)
int	unit;
{
	if (unit < 0 || unit >= Z3660_NUNITS)
		return &z3660_geom_absent;
	if (z3660_geom[unit].valid == 0) {
		if (z3660_sig_ok == 0) {
			unless (z3660_sig( unit))
				return &z3660_geom_absent;
			z3660_geom_sweep();
			Z3660_WRA( P_DRVNUMX, unit);
			return &z3660_geom[unit];
		}
		z3660_geom_fill( unit);
		z3660_nodrv_say();
	}
	return &z3660_geom[unit];
}

#ifdef	HOST_TEST
/*
 * Harness-only: forget the board so another detection cell can run in the
 * same process.  Not compiled into the kernel.
 */
void
z3660_test_unmap()
{
	int	i;

	regs = 0;
	bounce = 0;
	board_phys = 0;
	z3660_present = 0;
	z3660_direct_map = 0;
	z3660_sig_ok = 0;
	z3660_sig_fails = 0;
	z3660_sig_deferred = 0;
	z3660_skipmask = 0;
	z3660_skip_msgs = 0;
	z3660_nodrv_new = 0;
	z3660_skip_recovered = 0;
	z3660_map_fails = 0;
#ifdef	Z3660SCSI_MODULE
	z3660_fixed_reset();
#else
	z3660_fixed_ram = 0;
	z3660_fixed_berr = 0;
#endif
	for (i = 0; i < Z3660_NUNITS; ++i) {
		z3660_geom[i].bs = 512;
		z3660_geom[i].nblocks = 0;
		z3660_geom[i].pdt = 0;
		z3660_geom[i].valid = 0;
	}
}
#endif	/* HOST_TEST */

/*
 * ZS-05 descriptor read-back.  Each descriptor cell is written armed and read
 * straight back (Z3660_WRV); the read handler returns the ARM's own latch
 * (piscsi_u32_read/write[i], scsi.c handle_piscsi_read(), fork and stock), so
 * a write the ARM did not take -- an address-capture phantom outside the
 * arming rule, or the data race of docs/DI-1-misplaced-write.md 4.1 -- shows
 * as a mismatch.  A mismatch is rewritten once; a second one fails the request
 * before its doorbell (EIO), so no transfer runs on a descriptor the ARM does
 * not hold.  The counters and the last mismatch are kmem-readable.
 */
ulong	z3660_rb_retry;		/* descriptor mismatches rewritten              */
ulong	z3660_rb_fail;		/* requests failed: mismatch survived a rewrite */
ulong	z3660_rb_last[3];	/* last mismatch: offset, written, read back    */

#ifdef	Z3660_PROBE
/*
 * Probe build only: z3660_lean, a kmem switch for measuring two trip cuts on
 * one boot (0, the default, is the shipping behaviour):
 *   bit 0  no DRVNUMX select before a READ/WRITE: the firmware takes the unit
 *          from the doorbell's value (scsi.c: d = &devs[val]), and the
 *          geometry reads select their own unit (z3660_geom_fill());
 *   bit 1  a descriptor cell that holds the value this driver last latched
 *          there since attach is checked with an armed read (2 accesses)
 *          instead of rewritten (arm, write, read-back: 3).
 * z3660_lean_skip counts the cells checked instead of written.
 */
ulong	z3660_lean, z3660_lean_skip;
static ulong	z3660_cellv[6];		/* READ_ADDR1-3, WRITE_ADDR1-3 */
static uchar	z3660_cellok[6];	/* latched by this driver since attach */
#define	Z3660_CELL(c)	((c) >= P_WRITE_ADDR1 ? 3 + ((c) - P_WRITE_ADDR1) / 4 : ((c) - P_READ_ADDR1) / 4)
#endif

static int
z3660_set( cmd, val)
int	cmd;
ulong	val;
{
	ulong	rb;
#ifdef	Z3660_PROBE
	int	ci = Z3660_CELL( cmd);

	if ((z3660_lean & 2) && z3660_cellok[ci] && z3660_cellv[ci] == val) {
		Z3660_RDA( cmd, rb);
		if (rb == val) {
			z3660_lean_skip++;
			return 0;
		}
	}
	z3660_cellok[ci] = 0;
#endif

	Z3660_WRV( cmd, val, rb);
	if (rb == val) {
#ifdef	Z3660_PROBE
		z3660_cellv[ci] = val;
		z3660_cellok[ci] = 1;
#endif
		return 0;
	}
	z3660_rb_last[0] = (ulong)cmd;
	z3660_rb_last[1] = val;
	z3660_rb_last[2] = rb;
	if (z3660_rb_retry++ == 0)
		printf( "z3660: mailbox 0x%x read back 0x%x, wrote 0x%x; rewritten\n",
			cmd, (int)rb, (int)val);
	Z3660_WRV( cmd, val, rb);
	if (rb == val)
		return 0;
	if (z3660_rb_fail++ == 0)
		printf( "z3660: mailbox 0x%x will not latch 0x%x; request failed\n",
			cmd, (int)val);
	return 1;
}

/* the descriptor triple at a1 (READ_ADDR1 or WRITE_ADDR1); 0 = all latched */
static int
z3660_desc( a1, block, len, pa)
int	a1;
ulong	block, len, pa;
{
	if (z3660_set( a1, block) || z3660_set( a1 + 4, len) ||
	    z3660_set( a1 + 8, pa))
		return EIO;
	return 0;
}

/*
 * Run one block READ or WRITE through the piscsi mailbox, chunked to <=64KB.
 * block = starting LBA, blocks = block count, bs = block size, data = buffer.
 * 0, or EIO when a descriptor would not latch (no doorbell for that chunk).
 */
static int
z3660_rw( unit, write, block, blocks, bs, data)
int	unit, write;
ulong	block, blocks, bs;
uchar	*data;
{
	ulong	chunk, len, i, perchunk, pa;
#ifdef	Z3660_PROBE
	ulong	ta, tb, tc, td, d;
#endif
#ifdef	Z3660_DIAG
	ulong	req, reqlen;

	req    = (ulong)data;			/* page-cross ring context only */
	reqlen = blocks * bs;
#endif
	perchunk = MAXXFER / bs;
	if (perchunk == 0)
		perchunk = 1;

	while (blocks > 0) {
		chunk = (blocks < perchunk) ? blocks : perchunk;
		len   = chunk * bs;
		pa    = (ulong)data;
		Z3660_PT( ta);

		/*
		 * S11 census (docs/BLIZZARD-F3.md 3.4).  cp->addr is ONE vtop(),
		 * valid for exactly one page, and the firmware transfers len bytes
		 * LINEARLY from it -- while kmem is virtually contiguous and
		 * PHYSICALLY SCATTERED, so a chunk running past the page end writes
		 * an unrelated frame.  That is the 2026-07-13 cdfs wild write, and
		 * amix-cdfs refuses it outright (amix_kern_media.c:196-201).
		 *
		 * This round COUNTS and does NOT refuse, deliberately.  The raw path
		 * is broken up by amiga_dma_pageio() and the belief is that every
		 * request is page-bounded -- but that belief has never been
		 * instrumented, and this driver is the root device of two kernel
		 * lines.  Refusing on an untested belief risks more than it buys.
		 * The counter decides, in either direction: 0 across a boot and an
		 * install makes the guard a permanent refusal; non-zero means the
		 * shipping path needs the chunk SPLIT at the page boundary, not
		 * refused.  With Z3660_DIAG each counted crossing is also copied
		 * into z3660_pagecross_ring (record only), so the addresses
		 * behind a non-zero count can be read off a running kernel.
		 */
		if ((pa & (ulong)(NBPP - 1)) + len > (ulong)NBPP
#ifdef	Z3660SCSI_MODULE
		    /* a C4-7 command's segment is contiguous by contract (2.1) */
		    && z3660_xcur == 0
#endif
		    ) {
			z3660_pagecross_n++;
#ifdef	Z3660_DIAG
			z3660_pcr_note( unit, write, block, len, pa, req, reqlen);
#endif
		}

		if (write) {
			/*
			 * TO_DEVICE prepare.  Before the staging bcopy as well as
			 * before the doorbell: that bcopy READS `data` through the
			 * cache-inhibited alias, so it would stage stale RAM if a
			 * dirty alias line held newer bytes.
			 */
			z3660_push( pa, len);
			if (pa < BOUNCE_THRESH) {
				z3660_bounce_wr_n++;	/* unreachable on AMIX RAM */
#ifdef	Z3660_PROBE
				z3660_probe.staged++;
#endif
				bcopy( (caddr_t)data, (caddr_t)bounce, (int)len);
			}
			if (z3660_desc( P_WRITE_ADDR1, block, len, pa))
				return EIO;
			Z3660_PT( tb);
			Z3660_RING( P_WRITE_ADDR2, P_WRITE, unit);	/* trigger (sync) */
			Z3660_PT( tc);
			/* no completion op: TO_DEVICE never invalidates */
		} else {
			/*
			 * FROM_DEVICE prepare: no dirty line may survive to be
			 * evicted over the fresh bytes afterwards, and no stale
			 * valid line may survive to be read instead of them.
			 */
			z3660_push( pa, len);
			if (z3660_desc( P_READ_ADDR1, block, len, pa))
				return EIO;
			Z3660_PT( tb);
			Z3660_RING( P_READ_ADDR2, P_READ, unit);	/* trigger (sync) */
			Z3660_PT( tc);
			z3660_sync();		/* S4: doorbell must precede the readback */
			Z3660_RDX( P_UDMA_ARM, P_USED_DMA, z3660_dma);
			if (z3660_dma != 0) {
				/*
				 * BOUNCE arm -- the CPU writes `data`, through the
				 * CI alias, and the prepare above left no cached
				 * line covering it, so it is already coherent.
				 * MUST NOT invalidate here: a 16-byte-rounded cinvl
				 * over a CPU-written range would discard the bytes
				 * just written along with their line neighbours.
				 */
				z3660_bounce_rd_n++;
#ifdef	Z3660_PROBE
				z3660_probe.bounced++;
#endif
				bcopy( (caddr_t)bounce, (caddr_t)data, (int)len);
			} else {
				/* DIRECT arm -- the ARM wrote RAM behind the CPU's
				 * back; invalidate before any consumer reads it. */
				z3660_inv( pa, len);
			}
		}
#ifdef	Z3660_PROBE
		Z3660_PT( td);
		z3660_probe.chunks++;
		z3660_probe.lpre  += z3660_pdelta( ta, tb);
		d = z3660_pdelta( tb, tc);
		z3660_probe.lbell += d;
		if (d > z3660_probe.lbellmax)
			z3660_probe.lbellmax = d;
		z3660_probe.lpost += z3660_pdelta( tc, td);
#endif

		block  += chunk;
		blocks -= chunk;
		data   += len;
	}
	return 0;
}

/*
 * Completion worker: run cp->intr(cp).  Invoked by z3660_complete()'s drain
 * loop (below), NOT inline from the sdqueue/ddstrategy call chain and NOT from a
 * clock callout.  The piscsi op itself is synchronous; the only reason
 * completion is not a bare inline (*cp->intr)(cp) is that dd.c's disk completion
 * re-issues the next I/O (ihandle -> startio -> sdqueue -> z3660queue), which
 * would recurse one kernel-stack frame per chunk (stack death on the first big
 * multi-chunk burst -- observed on real HW ~100 I/Os into boot).  z3660_complete()
 * flattens that recursion; see its comment for the full lifetime rationale (why a
 * timeout()-deferred cp is fatal on the cdfs CD-read path).
 */
static void
z3660done( cp)
struct sdcom	*cp;
{
	(*cp->intr)( cp);
}

/*
 * Synchronous, iterative completion delivery.
 *
 * The piscsi op is synchronous, so the request is finished by the time
 * z3660queue() gets here -- the completion MUST be delivered while the caller's
 * context is still current, because the caller's `cp` (sdcom) may live on the
 * caller's PER-PROCESS kernel stack.  It does on the cdfs CD-read path: the
 * in-kernel media backend (../amix-cdfs platform/amix-kernel/amix_kern_media.c,
 * amix_kern_submit) declares `amix_kern_req_t req;` on the stack, hands sdqueue
 * `&req.sc`, and blocks in sleep() until the completion fires.  sdqueue() is a
 * bare pass-through (scsi.c: (*queue[card].f)(c, cp)), so that stack address is
 * exactly the `cp` reaching us.
 *
 * The old code deferred completion to a clock (IPL4) callout --
 * timeout(z3660done, cp, 1) -- purely to break dd.c's completion->re-issue
 * recursion.  That is safe ONLY for a persistent cp: the disk path passes
 * &dp->com (a global in ddtab[][], mapped identically in every context) and
 * gsioctl a static sdcom.  For the cdfs stack cp it is fatal: the callout fires
 * ~1 tick later from whatever process is current (the caller is asleep, usually
 * switched out), and a per-process kernel-stack VA (~0x40001xxx, the u-area
 * window) then resolves into a DIFFERENT process's stack -- so z3660done reads a
 * garbage cp->intr (run-to-run "variable garbage", varying pid) and jumps
 * through it.  That is the CD mount panic: the corrupting completion is always
 * a CD READ(10) (lastcmd=0x28) with cp on the stack, while every disk completion
 * (persistent cp=0x80FDxxx) stays healthy.  depth==0/hits==0 -- not reentrancy,
 * not a DMA scribble: a pointer-lifetime bug in the deferred completion.
 *
 * Fix: deliver synchronously here, before z3660queue() returns, so cp is always
 * dereferenced in the context that owns it.  To keep dd.c's disk burst from
 * recursing (the sole reason timeout() ever existed), a small driver-owned FIFO
 * plus a `completing` guard flattens it: the first completion runs the drain
 * loop; a completion re-issued from inside an intr() (ihandle -> startio ->
 * sdqueue -> z3660queue -> here) merely appends to the FIFO and returns, and the
 * loop picks it up.  So the multi-chunk burst is delivered iteratively at a
 * fixed, small stack depth -- never one frame per I/O.  spl6 brackets only the
 * O(1) FIFO bookkeeping (serializing it against a clock-callout-driven re-issue);
 * the intr() call itself runs at the caller's IPL, exactly as before.
 */
#define	Z3660_CQ	32		/* completion FIFO depth (power of 2)          */
static struct sdcom	*z3660_cq[Z3660_CQ];
static uint		z3660_cq_head, z3660_cq_tail;
static int		z3660_completing;
ulong			z3660_cq_overflow;	/* kmem-readable: FIFO overrun count   */

static void
z3660_complete( cp)
struct sdcom	*cp;
{
	struct sdcom	*p;
	uint		nt;
	int		s;

	s = spl6();			/* serialize the FIFO vs a callout-driven re-issue */
	nt = (z3660_cq_tail + 1) & (Z3660_CQ - 1);
	if (nt == z3660_cq_head) {
		z3660_cq_overflow++;	/* full -- must never happen (see Z3660_CQ sizing) */
		splx( s);
		return;
	}
	z3660_cq[z3660_cq_tail] = cp;
	z3660_cq_tail = nt;
	if (z3660_completing) {		/* an outer drain loop already owns delivery */
		splx( s);
		return;
	}
	z3660_completing = 1;
	while (z3660_cq_head != z3660_cq_tail) {
		p = z3660_cq[z3660_cq_head];
		z3660_cq_head = (z3660_cq_head + 1) & (Z3660_CQ - 1);
		splx( s);		/* run the completion at the caller's IPL */
		z3660done( p);		/* (*p->intr)(p); may re-enter here */
		s = spl6();
	}
	z3660_completing = 0;
	splx( s);
}

/*
 * Deliver a finished command.  For a C4-7 command (z3660_xcur, set by
 * z3660queuex() around its z3660queue() call) first set sx_resid, all or
 * nothing as C4-7 2.2 allows: 0 when the command moved its data, nbyte when
 * it failed or ended in CHECK CONDITION.  z3660_xcur is cleared before the
 * completion runs, because dd's completion may queue the next command.
 */
#ifdef	Z3660SCSI_MODULE
static void
z3660_done( cp)
struct sdcom	*cp;
{
	struct sdcomx	*x;

	if ((x = z3660_xcur) != 0) {
		z3660_xcur = 0;
		x->sx_resid = (cp->okay && cp->status == 0) ? 0 : cp->nbyte;
	}
	z3660_complete( cp);
}
#else	/* the static driver has no C4-7 entry: the object stays as it was */
#define	z3660_done(cp)	z3660_complete(cp)
#endif

/*
 * Generic SCSI queue entry -- mirrors a4091queue()/a3091queue().  Interprets the
 * CDB from cp->cdb (the piscsi firmware only does block I/O + geometry, so the
 * non-data commands are synthesised here, as in z3660_scsi.c:piscsi_scsi()).
 */
bool
z3660queue( c, cp)
int		c;
struct sdcom	*cp;
{
	int	e, i, unit, write, s;
	ulong	block, blocks, bs, nb, pdt;
	uchar	*data;
	uchar	op;
	struct z3660_unitgeom	*g;
#ifdef	Z3660_PROBE
	ulong	tq0, tq1;
	int	rw = 0;			/* 0 other, 1 READ, 2 WRITE */
#endif

	/*
	 * Bracket the ENTIRE transaction -- register setup, the synchronous
	 * command trigger, and every status readout -- at spl6.  This is the one
	 * spl in the driver; without it a clock tick mid-transaction dispatches a
	 * nested z3660queue() that scrambles the shared mailbox registers of the
	 * in-flight op (see NOTES.md "callout-IPL").  z3660map() and the geometry/
	 * rw helpers all run inside this bracket.
	 */
	s = z3660_enter();
	Z3660_PT( tq0);

	if (e = z3660map()) {
		cp->status = 0xff; cp->okay = FALSE;
		z3660_leave( s);
		z3660_done( cp);		/* deliver OUTSIDE the mailbox bracket */
		return TRUE;
	}

	unit = (int)cp->unit;
	data = (uchar *)cp->addr;
	op   = cp->cdb[0];
	z3660_lastcmd = op;

	/*
	 * Select the unit for this command -- the ONE surviving preamble round
	 * trip.  Block size, block count and device type then come from the
	 * per-unit cache filled at attach (z3660_geom_get(), no mailbox traffic on
	 * a hit); before that cache existed these three facts cost four further
	 * round trips on every single CDB.
	 */
#ifdef	Z3660_PROBE
	unless (z3660_lean & 1)
#endif
	Z3660_WRA( P_DRVNUMX, unit);	/* ZS-05: armed, like every mailbox write */
	g   = z3660_geom_get( unit);
	bs  = g->bs;
	pdt = g->pdt;			/* 0x00 disk, 0x05 CD-ROM (sole device-type source) */

	cp->status = 0;			/* default GOOD */
	cp->okay   = TRUE;
	write      = 0;

	/*
	 * S8 -- the synthesised responses below (REQUEST SENSE 18, INQUIRY 36,
	 * READ CAPACITY 8, MODE SENSE(6) 12, MODE SENSE(10) 16 bytes) are written
	 * into the caller's buffer by the CPU, through the cache-inhibited low
	 * alias, and read back by the consumer through whatever alias it owns.
	 * Push-and-invalidate FIRST, so any dirty line covering the range reaches
	 * RAM (preserving the neighbours that share these sub-cache-line ranges)
	 * and no stale line survives to be served instead.  Never invalidate AFTER
	 * a CPU-written range: see docs/BLIZZARD-F3.md 3.2.
	 *
	 * Block READ/WRITE are absent from this list on purpose -- their
	 * maintenance is per chunk, at the DMA boundary inside z3660_rw().
	 */
	switch (op) {
	case C_REQ_SENSE:
	case C_INQUIRY:
	case C_READ_CAP10:
	case C_MODE_SENSE6:
	case C_MODE_SENSE10:
		if (data && cp->nbyte)
			z3660_push( (ulong)data, (ulong)cp->nbyte);
		break;
	default:
		break;
	}

	switch (op) {
	case C_TUR:
	case C_START_STOP:
		break;

	case C_REQ_SENSE:
		if (data) {
			for (i = 0; i < (int)cp->nbyte && i < 18; ++i)
				data[i] = 0;		/* default: NO SENSE */
			/*
			 * Return a pending condition (a CD-ROM WRITE reject) in
			 * fixed format; dd.c reads data[2] (key) and data[12]
			 * (ASC).  Consumed on read.  With nothing pending this
			 * leaves the historical all-zeros disk response intact.
			 */
			if (z3660_sense_key && cp->nbyte >= 14) {
				data[0] = 0x70;		/* current error, fixed fmt */
				data[2] = z3660_sense_key;
				data[7] = 0x0A;		/* additional sense length  */
				data[12] = z3660_sense_asc;
				data[13] = z3660_sense_ascq;
			}
			z3660_sense_key = z3660_sense_asc = z3660_sense_ascq = 0;
		}
		break;

	case C_INQUIRY:
		if (data) {
			for (i = 0; i < (int)cp->nbyte; ++i) data[i] = 0;
			if (!g->valid) {
				/*
				 * No drive mapped (or no signature yet): the
				 * SCSI "no device" answer, peripheral qualifier
				 * 3 / type 0x1F, completed GOOD.  A failed
				 * command would copy no data out through
				 * /dev/scsi, and a caller that reads the
				 * buffer anyway sees a disk.
				 */
				if (cp->nbyte >= 5) {
					data[0] = 0x7F;		/* PQ 3, type 0x1F        */
					data[2] = 0x02;		/* SCSI-2                 */
					data[3] = 0x02;		/* response data format 2 */
					data[4] = 0x1F;		/* additional length (36) */
				}
			} else if (pdt == 0x05) {
				/*
				 * CD-ROM -- byte-match the a3000_scsi Path B
				 * mirror: 05 80 02 02 1F 00 00 00, vendor
				 * "Z3660   ", product "AMIX CD-ROM     ", rev
				 * "0.1 " (36-byte SCSI-2 INQUIRY).
				 */
				if (cp->nbyte >= 5) {
					data[0] = 0x05;		/* CD-ROM device type     */
					data[1] = 0x80;		/* RMB = removable medium */
					data[2] = 0x02;		/* SCSI-2                 */
					data[3] = 0x02;		/* response data format 2 */
					data[4] = 0x1F;		/* additional length (36) */
				}
				{ static char cdid[] = "Z3660   AMIX CD-ROM     0.1 ";
				  for (i = 0; i < 28 && (8 + i) < (int)cp->nbyte; ++i)
					data[8 + i] = cdid[i]; }
			} else {
				/* direct-access disk -- unchanged (validated path) */
				if (cp->nbyte >= 5) {
					data[0] = 0x00;		/* direct-access device   */
					data[1] = 0x00;		/* fixed (not removable)  */
					data[2] = 0x02;		/* SCSI-2                 */
					data[3] = 0x02;		/* response data format 2 */
					data[4] = 40 - 4;	/* additional length      */
				}
				{ static char id[] = "Z3660   PiSCSI Disk      0.1 ";
				  for (i = 0; i < 28 && (8 + i) < (int)cp->nbyte; ++i)
					data[8 + i] = id[i]; }
			}
		}
		break;

	case C_READ_CAP10:
		if (data && cp->nbyte >= 8) {
			ulong	lba;
			blocks = g->nblocks;
			lba = blocks - 1;			/* returned LBA = last block */
			data[0] = (lba >> 24); data[1] = (lba >> 16);
			data[2] = (lba >> 8);  data[3] = lba;
			data[4] = (bs >> 24);  data[5] = (bs >> 16);
			data[6] = (bs >> 8);   data[7] = bs;
		}
		break;

	case C_MODE_SENSE6:
		if (data && cp->nbyte >= 12) {
			ulong	nbk;
			for (i = 0; i < (int)cp->nbyte; ++i) data[i] = 0;
			blocks  = g->nblocks;
			nbk     = (blocks - 1) & 0xFFFFFF;	/* 24-bit block count  */
			data[0] = 3 + 8;			/* mode data length        */
			if (pdt == 0x05)
				data[2] = 0x80;			/* CD-ROM: write-protected (WP) */
			data[3] = 8;				/* block descriptor length */
			data[5] = (nbk >> 16); data[6] = (nbk >> 8); data[7] = nbk;
			data[9] = (bs >> 16);  data[10] = (bs >> 8); data[11] = bs;
		}
		break;

	case C_MODE_SENSE10:
		/*
		 * CD-ROM MODE SENSE(10).  The driver never had a 0x5A case, so a
		 * CD MODE SENSE(10) used to fall to the default hard error; cdfs
		 * never issues it, but the a3000_scsi Path B mirror answers it,
		 * so match that oracle: 8-byte header + 8-byte block descriptor,
		 * no rigid-geometry pages, WP set.  A disk (pdt != 0x05) is left
		 * to the SAME hard error as before -- the disk path is untouched.
		 */
		if (pdt == 0x05 && data && cp->nbyte >= 16) {
			ulong	nbk;
			for (i = 0; i < (int)cp->nbyte; ++i) data[i] = 0;
			blocks  = g->nblocks;
			nbk     = (blocks - 1) & 0xFFFFFF;	/* 24-bit block count  */
			data[0] = 0; data[1] = 8 + 8 - 2;	/* mode data length 0x000E */
			data[3] = 0x80;				/* CD-ROM: write-protected (WP) */
			data[7] = 8;				/* block descriptor length */
			data[9]  = (nbk >> 16); data[10] = (nbk >> 8); data[11] = nbk;
			data[13] = (bs >> 16);  data[14] = (bs >> 8);  data[15] = bs;
			break;
		}
		cp->status = 0xff; cp->okay = FALSE;	/* disk / short buf: as before */
		break;

	case C_WRITE_6:
		write = 1;
		/* fall through */
	case C_READ_6:
		block  = ((ulong)(cp->cdb[1] & 0x1f) << 16)
		       | ((ulong)cp->cdb[2] << 8) | cp->cdb[3];
		blocks = cp->cdb[4];
		if (blocks == 0) blocks = 256;
		goto rw;

	case C_WRITE_10:
		write = 1;
		/* fall through */
	case C_READ_10:
		block  = ((ulong)cp->cdb[2] << 24) | ((ulong)cp->cdb[3] << 16)
		       | ((ulong)cp->cdb[4] << 8)  | cp->cdb[5];
		blocks = ((ulong)cp->cdb[7] << 8)  | cp->cdb[8];
	rw:
#ifdef	Z3660_PROBE
		rw = write ? 2 : 1;
#endif
		z3660_lastblock = block;
		z3660_lastlen   = blocks * bs;
		/*
		 * CD-ROM is read-only: reject WRITE(6)/WRITE(10) with a
		 * CHECK CONDITION / DATA PROTECT sense, exactly as the
		 * a3000_scsi Path B mirror does -- never touch the medium.
		 * okay = TRUE + a non-zero SCSI status is the framework's
		 * "command completed, CHECK CONDITION" signal (see a3091.c);
		 * dd.c then issues REQUEST SENSE and reads DATA PROTECT.
		 */
		if (write && pdt == 0x05) {
			z3660_sense_key  = 0x07;	/* DATA PROTECT    */
			z3660_sense_asc  = 0x27;	/* write protected */
			z3660_sense_ascq = 0x00;
			cp->status = 0x02;		/* CHECK CONDITION */
			cp->okay   = TRUE;
			break;
		}
		nb = g->nblocks;
		z3660_blocks0 = nb;
		/* nb == 0 means the firmware has no drive mapped at this unit --
		 * it would silently no-op the I/O and we must NOT report GOOD.
		 * The range test never forms block + blocks: with a 32-bit LBA
		 * near 2^32 that sum wraps past zero and would pass. */
		if (blocks == 0 || nb == 0 || !g->valid
		    || block >= nb || blocks > nb - block) {
			cp->status = 0xff; cp->okay = FALSE;
			break;
		}
		/*
		 * ZS-04: never transfer more than the caller's buffer holds.
		 * dd.c counts in 512-byte units on EVERY unit (alien/dd.c BSIZE:
		 * count = b_bcount/512, nbyte = b_bcount), so on a 2048-byte CD
		 * its CDB asks for 4x nbyte, and the firmware writes that LINEARLY
		 * from one physical page over unrelated frames -- the 2026-10-02
		 * A4000T raw-dd kernel hang.  Its LBA is in 512 units too, so the
		 * data would be wrong anyway: fail it (EIO), no doorbell.  cdfs
		 * sends nbyte == blocks * 2048 and passes; disks (bs 512) pass
		 * for every dd.c request, as before.
		 */
		if (blocks > (ulong)cp->nbyte / bs) {
			z3660_short_n++;
			cp->status = 0xff; cp->okay = FALSE;
			break;
		}
#ifdef	Z3660_DIAG
		/* DI-1 fault knob, diagnostic cuts only (see z3660_fault_lba) */
		if (z3660_fault_lba != 0 && write && block == z3660_fault_lba) {
			long	to;

			z3660_fault_lba = 0;		/* one-shot */
			z3660_fault_n++;
			to = (long)block + z3660_fault_shift;
			if (z3660_fault_mode == 1 && to >= 0
			    && (ulong)to < nb && blocks <= nb - (ulong)to) {
				if (z3660_rw( unit, write, (ulong)to, blocks, bs, data)) {
					cp->status = 0xff; cp->okay = FALSE;
				}
				break;
			}
			cp->status = 0xff; cp->okay = FALSE;	/* as a map failure */
			break;
		}
#endif
		if (z3660_rw( unit, write, block, blocks, bs, data)) {
			cp->status = 0xff; cp->okay = FALSE;	/* ZS-05: EIO */
		}
		break;

	default:
		cp->status = 0xff; cp->okay = FALSE;
		break;
	}

	z3660_rc = cp->okay ? 0 : 0xff;
#ifdef	Z3660_PROBE
	Z3660_PT( tq1);
	z3660_probe_cmd( cp, rw, z3660_pdelta( tq0, tq1));
#endif
	z3660_leave( s);
	z3660_done( cp);			/* deliver OUTSIDE the mailbox bracket */
	return TRUE;
}

#ifdef	Z3660SCSI_MODULE
/*
 * C4-7 section 3: the extended commands, through sl_queue.  Declared without
 * SDL_SEG (one address and a length per firmware request), so dd sends one
 * segment of up to 64 KiB from its bounce region, as an sdcomx without
 * SDX_SEG; one with the flag is refused (okay false, sx_resid nbyte), never
 * run.  The command itself is the stock part, run by z3660queue(), which
 * sets sx_resid before the completion (z3660_done()).
 */
ulong	z3660_xseg;		/* kmem: SDX_SEG commands refused (must stay 0) */

bool
z3660queuex( c, cpx)
int		c;
struct sdcomx	*cpx;
{
	if (cpx->sx_flags & SDX_SEG) {
		z3660_xseg++;
		cpx->sx_com.status = 0xff;
		cpx->sx_com.okay = FALSE;
		cpx->sx_resid = cpx->sx_com.nbyte;
		z3660_complete( &cpx->sx_com);
		return TRUE;
	}
	z3660_xcur = cpx;
	(void)z3660queue( c, &cpx->sx_com);
	return TRUE;
}
#endif

#ifndef	Z3660SCSI_MODULE
void
z3660intr()
{
}
#endif

#ifdef	Z3660SCSI_MODULE
/* ----------------------------------------------------------------------------
 * The root-class module form (kernel/dlm docs/contracts/C4-2-root-class-driver.md
 * version 1, C4-1 version 2).  Built with -DZ3660SCSI_MODULE once per kernel
 * line (k30, k46); module/Master gives the .moddata keys: class=root,
 * match=zorro:144b:01,mobo:z3660-window, rank=z3660, unload=never, no majors
 * (sd owns the disk majors, C4-2 section 1).
 *
 * _load runs in marc_root: process 0, inside rth1_mountroot, before the root
 * is mounted, at LEVEL 7 WITH THE CLOCK STOPPED (C4-2 section 2).  What it
 * does there is z3660present()'s work and nothing more: z3660map() -- autocon()
 * first, the fixed base 0x10000000 only past z3660gate.c's gate (the `fixed`
 * parameter; an A3000 or A4000, no memory, no other board, no bus error and no
 * mirror there; it writes nothing), the ZS-02
 * signature, the attach-time unit sweep -- all of it polled register reads
 * and writes, every write armed (ZS-05), then one sd_register().  It
 * allocates no memory (the driver's state is its own .data/.bss), sleeps on
 * nothing, sets no timeout, waits for no interrupt and opens no file.  It
 * does NOT take the mailbox
 * bracket (z3660_enter()): spl6 is an absolute move to IPL 4, and here it
 * would LOWER the level from 7; at level 7 no clock callout can nest a
 * transaction, which is all the bracket is for.  The board has no interrupt
 * (the piscsi mailbox is synchronous), so root_defer() is not called.
 *
 * One board at most: the Z3660 is the CPU card, and the driver's state (regs,
 * bounce, the geometry cache) is single-instance, so c is always 0.
 * Returns 0 linked; ENXIO with no board: one console line when the gate
 * refused the fixed window, silently when the gate passed and the window has
 * no piscsi mailbox;
 * ENOMEM when the high window cannot be mapped (z3660map names it), ENXIO from
 * the cache-inhibit assertion (z3660_cache 40/60 with z3660_ci_enforce set
 * only), or sd_register()'s
 * errno (EBUSY, EINVAL, ENOSPC), which the core prints.  An AutoConfig board
 * whose mailbox does not answer the signature yet is registered with the
 * sweep deferred, as the static driver attaches it.
 *
 * Before z3660map() _load sets the cache arm, z3660_cache (ZS-06, C4-2
 * section 1.1): the static k46 driver gets 60 stamped by the port's f4arms
 * `--cache 60` pass, which a module kernel does not run, so the module sets
 * it itself from cputype and the `cache=` parameter (z3660_arm() below).
 *
 * What the root pass cannot do and this module therefore never does there:
 * sleep, timeout(), delay(), a KM_SLEEP allocation, an interrupt self-test,
 * file I/O.  After _load, sd's first open (rth1_apply, still in the root pass)
 * calls z3660queue(), whose spl6 bracket moves the level to 4 and back for each
 * transaction, exactly as the static driver does at the same point.
 * ------------------------------------------------------------------------- */

#define	Z3660SCSI_RANK	1	/* C4-1 section 4: class 1 z3660 = .moddata rank=z3660 */

extern int	sd_register();	/* (bool (*)(), uint, char *, char *, uint) */

ulong	z3660_halted;		/* kmem-readable: the halt pass ran (count)        */
ulong	z3660_halt_busy;	/* halt pass found a transaction in flight (never) */

/*
 * ZS-06 -- the cache arm, set at _load (C4-2 section 1.1).
 *
 * The static k46 kernels get z3660_cache = 60 stamped into the linked image
 * by the port's f4arms pass (patch_z3660_cache.py --set 60).  A module kernel
 * has no static driver for that pass to find, and the module's own .data word
 * (-fno-common) stayed 0: on the real 68060 no line op ran, a dirty copyback
 * line was written back over the data the ARM had just put in DDR, and the
 * first directory lookup failed (swapconf panic; the mechanism of August's metal A/B).
 *
 * So _load decides it, before z3660map() (whose cache-inhibit check reads it):
 *   - cputype 30: 0, always -- cpushl/cinvl are line F on the 030, and the
 *     Z3660's UAE_030 emulates no 030 data cache;
 *   - cache= absent or -1: by cputype (40 -> 40, 60 -> 60, anything else 0);
 *   - cache=0, 40 or 60: as given, but refused (0, one line) when cputype is
 *     not 40 or 60;
 *   - anything else (out of range, not a number): by cputype, one line.
 * z3660_cache_src says which: 0 = by cputype, 1 = the parameter.
 * module/Master: $param cache:int:-1:-1:60.
 */
#ifdef	HOST_TEST
extern long	cputype;		/* the harness's: 30, 40, 60 */
#define	DDI_CPUTYPE	cputype
#endif

long	z3660_cache_src;	/* kmem: 0 = z3660_cache from cputype, 1 = cache= */
ulong	z3660_cache_bad;	/* kmem: cache= refused or not understood (count) */

/*
 * A parameter (`cache=`, `limits=`) in the string the core passes to _load:
 * the manifest's "name=value ..." records, or 0 (C3-6 section 1.1); C3-1's
 * int form, decimal with an optional '-' (kernel/modules monsw_param's
 * shape).  Returns 0 if absent, 1 with *vp set if a decimal (saturating
 * above 100000), -1 if present but not a decimal.
 */
static int
z3660_param( params, name, vp)
char	*params, *name;
long	*vp;
{
	char	*p, *n;
	long	v;
	int	neg, nd;

	if ((p = params) == 0)
		return 0;
	for (;;) {
		while (*p == ' ')
			p++;
		if (*p == 0)
			return 0;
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
	if (nd == 0 || (*p != 0 && *p != ' '))
		return -1;
	*vp = neg ? -v : v;
	return 1;
}

static void
z3660_arm( params)
char	*params;
{
	long	cpu, v, bycpu;
	int	r;

	cpu = DDI_CPUTYPE;
	bycpu = (cpu == 40 || cpu == 60) ? cpu : 0;
	z3660_cache = bycpu;
	z3660_cache_src = 0;
	r = z3660_param( params, "cache=", &v);
	if (r == 0 || (r == 1 && v == -1))
		return;
	if (r == 1 && (v == 0 || v == 40 || v == 60)) {
		if (v != 0 && bycpu == 0) {
			z3660_cache_bad++;
			printf( "z3660: cache=%d refused on cputype %d; no cache maintenance\n",
				(int)v, (int)cpu);
			return;
		}
		z3660_cache = v;
		z3660_cache_src = 1;
		return;
	}
	z3660_cache_bad++;
	if (r == 1)
		printf( "z3660: cache=%d is not 0, 40 or 60; cache %d from cputype %d\n",
			(int)v, (int)bycpu, (int)cpu);
	else
		printf( "z3660: cache= is not a number; cache %d from cputype %d\n",
			(int)bycpu, (int)cpu);
}

/*
 * C4-7 section 6: the controller's limits, declared after sd_register.  The
 * firmware request is one physical address and a length (no segment list),
 * so no SDL_SEG: one segment of up to MAXXFER, 64 KiB, the firmware bounce
 * aperture's size.  Alignment 16 (the 040/060 cache line; the SD
 * controller's ADMA needs 4), length a multiple of 512 (whole sectors).
 * Reach: the firmware writes the Z3660 DDR (0x08000000-0x0FFFFFFF) directly
 * and stages anything else through its aperture, which this driver copies
 * (z3660_rw) -- for a READ always, for a WRITE below 0x08000000.  So it
 * reaches whatever RAM the CPU does up to 0x0FFFFFFF, the DDR included:
 * SDL_ALLRAM (C4-7 3.2) with reach 0x0FFFFFFF.  The reach also keeps every
 * buffer the kernel hands it inside what the WRITE staging rule covers.
 * dd's bounce region on -79 comes from dma_alloc whatever is declared.
 *
 * The reference is weak (DDI_SD_LIMITS): on a kernel before the segment
 * minor the call gives ENOSYS and the controller keeps today's commands.
 * Parameter limits=0 declares nothing.  z3660_lim_rc: -1 not called, else
 * sd_limits' result (0 accepted).
 */
#ifndef	HOST_TEST
DDI_SD_LIMITS_DECL;
#endif
static struct sdlim	z3660_lim = {
	SDLIM_VER, SDL_ALLRAM, MAXXFER, 1, 16, 512, 0, 0x0FFFFFFF, z3660queuex
};
long	z3660_limits = 1;	/* kmem: the limits parameter (0 = declare none) */
long	z3660_lim_rc = -1;	/* kmem: sd_limits' result, -1 = not called */

int
z3660scsi_load( params)
char	*params;
{
	int	e;
	long	v;

	z3660_arm( params);		/* ZS-06: before z3660map()'s ci_check */
	z3660_fixed_param( params);	/* fixed=: the gate's mode (z3660gate.c) */
	z3660_nest_hits += (z3660_nest_depth != 0);
	z3660_nest_depth++;		/* the accounting of z3660_enter(), no spl */
	e = z3660map();
	z3660_nest_depth--;
	if (e)
		return e;
	e = sd_register( z3660queue, 0, (char *)board_phys, "Z3660 SCSI",
	    Z3660SCSI_RANK);
	if (e) {
		printf( "z3660: sd_register failed (errno %d)\n", e);
		return e;
	}
	z3660_limits = 1;
	if (z3660_param( params, "limits=", &v) == 1 && v == 0)
		z3660_limits = 0;
	if (z3660_limits)
		z3660_lim_rc = DDI_SD_LIMITS( z3660queue, 0, &z3660_lim);
	return 0;	/* a refusal leaves today's commands; the core names it */
}

/*
 * _halt (C4-2 section 5): leave the mailbox idle.  Every transaction completes
 * inside z3660queue() under its bracket before it returns -- the doorbell write
 * is the completion -- so from uadmin's halt pass there is never a command in
 * flight and nothing to stop.  It therefore touches no register (each access
 * would be one more mailbox event, ZS-05) and only records that it ran.
 */
void
z3660scsi_halt()
{
	z3660_halted++;
	if (z3660_nest_depth != 0)
		z3660_halt_busy++;
}

#ifndef	HOST_TEST
/* no _unload: unload=never, a root-class module is pinned (C4-2 section 1) */
MOD_HDRV_WRAPPER(z3660scsi, z3660scsi_load, 0, z3660scsi_halt,
		"Z3660 SCSI (piscsi mailbox)");
#endif
#endif	/* Z3660SCSI_MODULE */
