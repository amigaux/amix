# z3660scsi — the root-class module

The Z3660 SCSI driver (`src/z3660.c`) as an Amix loadable kernel module of
class `root`: the module core's root pass (`marc_root`) loads it before the
root filesystem is mounted, and it registers the board with sd. The
contracts are kernel/dlm's C4-2 (the root-class driver form, version 1), C4-1
(`sd_register` and the four cards, version 2), C3-1 (the object) and C3-6
(what a driver changes). One source: `-DZ3660SCSI_MODULE` selects the module
form; without it the file is the static driver, byte for byte.

## Build

```sh
make -C module                 # build/k30/mod.d/z3660scsi, build/k46/mod.d/z3660scsi
make -C module k30             # one line (or k46)
make -C module static          # the static object compiled against each kit, and its sha256
make -C module clean
make -C module DIAG=1          # a diagnostic build (-DZ3660_DIAG): also the page-cross ring and the fault knob
make -C module PROBE=1         # a measurement build (-DZ3660_PROBE): per-request counters and beam-line times
```

The kits are kernel/dlm's ABI kits (`DLM=…/kernel/dlm`, default this amix
checkout's `kernel/dlm/build/kit/<line>`), or name them with `KIT_k30=` / `KIT_k46=`.
Build against kabi `k30.1.1` / `k46.1.1` or later (KIT_REV 96205b6 or
later; 1.0.0-2 was built with KIT_REV 230a1e8, which stamps `k30.1.2` /
`k46.1.2`). Every name the module imports (`autocon`, `bcopy`, `cputype`,
`mod_miscops`, `printf`, `sd_register`, `sptalloc`) is a kabi 1.0 name, and
`sd_limits` (C4-7) is referenced weakly, so the stamp stays the lowest
kabi and the object loads on a kernel before the segment minor. The
pinned cross tools (`m68k-cbm-sysv4-*`) and `python3` must be on `PATH`.

`make static`'s k30 sum is the static object's (`4ef07475…`, module 1.0.0-6
on the 33ebadc kit). The 040/060 static object is built by the driver-line
relink with its own flags and 4 KiB-page source rewrite, so the kit's k46
compile is not that object; its pin (`b43e36e7…`) is checked by that relink.

## The module

| Item | Content |
|---|---|
| `.moddata` | `name=z3660scsi`, `class=root`, `match=zorro:144b:01,mobo:z3660-window`, `rank=z3660`, `unload=never`, `param=cache:int:-1:-1:60`, `param=limits:int:1:0:1`, `param=fixed:int:0:-1:1`, `cpu=68030` / `68040`, `kabi` the kit's; no `majors` (sd owns the disk majors) |
| Wrapper | `MOD_HDRV_WRAPPER(z3660scsi, z3660scsi_load, 0, z3660scsi_halt, …)`: no switch-table slot, no `_unload` |
| `_load` | the cache arm (below), the `fixed=` mode, then `z3660map()` polled (autocon first, the fixed base `0x10000000` only past the fixed-window gate below, the ZS-02 signature, the unit sweep), then `sd_register(z3660queue, 0, base, "Z3660 SCSI", 1)`, then the C4-7 limits (below) |
| `_halt` | touches no register: the mailbox is idle between transactions; records `z3660_halted` |
| Interrupts | none: the piscsi mailbox is synchronous; `root_defer` is not called |
| DMA | none through the module's memory: the firmware moves data to the caller's buffer as the static driver's requests do |
| Version | `VERSION` (`1.1.0-1`: the C4-7 limits, 64 KiB commands through `z3660queuex`; the fixed window's gate, which makes no write and leaves the window alone on a machine not identified as an A3000 or A4000, with another board or a mirror of memory there, one informational console line saying which, and the `fixed` parameter, which `modreg.local.d/z3660-window` sets for z3660scsi and z3660eth together (amix issue 19); the two were each a `1.0.0-7` of their own line before; `1.0.0-6`: a READ/WRITE whose 32-bit LBA plus count wraps past zero is refused like any other past the end; `1.0.0-5`: the DI-1 diagnostics only with `-DZ3660_DIAG`, the empty units on one console line; `1.0.0-4`: an unmapped unit answers INQUIRY as no device; `1.0.0-3`: the fixed window's gate; `1.0.0-2`: the cache arm), the package version |

## What `_load` does in the root pass

`_load` runs in process 0 inside `rth1_mountroot`, at **level 7 with the
clock stopped** (C4-2 §2). There it:

- sets the cache arm `z3660_cache` from `cputype` and the `cache=`
  parameter (below), before anything reads it;
- reads and writes the Z3660 window's mailbox registers, polled, every
  write armed against the address-capture race (ZS-05) exactly as the
  static driver does;
- asks `autocon()` for the ConfigDev;
- with no ConfigDev, passes the fixed window `0x10000000` through the gate
  of `src/z3660gate.c` before any access of its own (below);
- maps the window: the identity map below `0x40000000` (the shipped
  config), `sptalloc()` for a board above it (autoconfig_rtg YES);
- prints the unit sweep's console lines: the units with no drive mapped on
  one line (`z3660: units 1-7: no drive mapped`), a bad geometry on its own;
- calls `sd_register()` once: the Z3660 is the CPU card, one board at most,
  and the driver's state is single-instance (`c` = 0);
- returns 0; `ENXIO` with no board: one console line when the gate refused
  the fixed window (it says which check), **silently** when the gate passed
  and the signature found no piscsi mailbox (the static driver's "no piscsi
  mailbox" line is not printed in the module form); `ENOMEM` when the high window cannot be
  mapped; `ENXIO` from the cache-inhibit assertion (only with `z3660_cache`
  40/60 and `z3660_ci_enforce` set); or `sd_register`'s errno.

## The cache arm (ZS-06)

`z3660_cache` selects the driver's data-cache maintenance: 0 = none, 40 =
the 68040's, 60 = the 68060's (`cpushl`/`cinvl` around each transfer, and
the attach check that the board window is reached cache-inhibited,
`docs/BLIZZARD-F3.md`). The static k46 kernels get 60 stamped into the
linked image by the 040/060 port's `f4arms --cache 60` pass. A module
kernel runs no such pass, so the module sets the arm itself at `_load`, as
kernel/dlm C4-2 §1.1 requires of every module that replaces a static driver.

**Why:** the first module kernel on the A4000T's real 68060 (kern46m
-81) ran with the module's own `.data` word, 0. No line op ran, a dirty
copyback line was written back over the data the Z3660's ARM had just put
in DDR, and the first directory lookup failed (`swapconf` panicked:
`lookupname /dev/dsk/c6d0s2 failed - error 20`) — the copyback mechanism of August's metal A/B.
Emulators need 0, so every emulator row had passed.

| `cputype` | `cache=` absent or `-1` | `cache=0` | `cache=40` / `60` | anything else |
|---|---|---|---|---|
| 30 | 0 | 0 | 0, refused, one line | 0, one line |
| 40 | 40 | 0 | as given | 40, one line |
| 60 | 60 | 0 | as given | 60, one line |
| other | 0 | 0 | 0, refused, one line | 0, one line |

`.moddata`: `param=cache:int:-1:-1:60` (default -1 = from `cputype`).
kmem witnesses: `z3660_cache_src` (0 = from `cputype`, 1 = the parameter)
and `z3660_cache_bad` (parameters refused or not understood).

**On k30 the arm is 0, always.** `cpushl`/`cinvl` are line F on a 68030; the
Z3660's UAE_030 core emulates no 030 data cache; and no real 68030 hosts
the piscsi mailbox (the Z3660 is the CPU card).

**The on-box check** after a boot on the 060 (kern46m -81): read with
`/dev/kmem` that `z3660_cache` = `0x3c` (60), `z3660_push_n` > 0 and
`z3660_ci_ok` = 1. The host harness gates the same three on its 060 cell
(`test/host/z3660_modtest.c`, `test_zs06_arm()`).

## The C4-7 limits

After a successful `sd_register` the module declares the controller's
limits (kernel/dlm C4-7 §3, §6) with `DDI_SD_LIMITS(z3660queue, 0, &lim)`:
one segment a command of up to 64 KiB (`MAXXFER`), 16-byte aligned, a
multiple of 512, `SDL_ALLRAM` with reach `0x0FFFFFFF`. The firmware moves up
to 64 KiB in one request from any physically contiguous buffer it reaches;
the reach keeps every buffer at or below the DDR window, so the write
staging rule above still covers anything the firmware would bounce. On a
kernel with the segment minor (k30.1.6, k46.1.7) dd then sends 64 KiB
commands through its bounce region to `z3660queuex`, which runs them through
the same path as `z3660queue` and sets `sx_resid` at completion (0 when the
data moved, `nbyte` otherwise). A command with `SDX_SEG` set is refused
(one segment only). The page-cross census does not count these commands:
their buffer is contiguous by contract.

`param limits=0` in `/etc/conf/modreg.local.d/z3660scsi` declares none.
kmem witnesses: `z3660_limits` (the parameter) and `z3660_lim_rc` (-1 not
called, else `sd_limits`' result: 0 accepted, 89 `ENOSYS` on a kernel
before the segment minor, where nothing changes), `z3660_xseg` (segment
lists refused).

Where one request's time goes on the A4000T's 68060 (k46 -66, no segment
minor, so every command is 2 KiB; µs per request, firmware from its
`PSTATR` totals, driver from beam-line times in a `PROBE=1` build):

| Row | Wall | Firmware/SD | Doorbell handshake | Driver | Above the driver |
|---|---:|---:|---:|---:|---:|
| raw write, 2 KiB | 3487 | 2034 | 19 | 213 | 1221 |
| raw read, 2 KiB | 1809 | 534 | 17 | 268 | 990 |
| raw read, 64 KiB | 1186 | 440 | 9 | 245 | 492 |
| ufs write, 64 KiB | 3536 | 1128 | 20 | 268 | 2120 |

The firmware's cost is per request (a 2 KiB write costs the card about
2 ms, a 4 KiB write about 1.1 ms), and so is everything above the driver;
the driver's own share, about 15 mailbox accesses and the cache line work,
is a tenth or less. 64 KiB commands divide both large parts by up to 32.
Removing the per-command drive-select write and skipping unchanged
descriptor cells saved about 15–20 µs a request (1–2%), within the noise,
and is not in the shipped object.

## What it cannot do there, and does not

- sleep, `timeout()`, `delay()`, or wait for any interrupt or `lbolt`;
- allocate with `KM_SLEEP` (it allocates nothing: its state is its own
  `.data`/`.bss`);
- open a file or take a page fault;
- run an interrupt self-test (the board has no interrupt);
- take the mailbox bracket: `spl6` moves the level to 4, which in the root
  pass would lower it from 7. `_load` does the bracket's nesting
  accounting without the spl.

After `_load`, sd's first open (`rth1_apply`, still in the root pass) calls
`z3660queue()`, whose `spl6` bracket moves the level to 4 and back for each
transaction, as the static driver does at the same point today.

## The fixed-window gate (`src/z3660gate.c`)

The `mobo:` match key always matches, so `_load` runs on every machine. With
the Z3660 set to `autoconfig_rtg NO` the board's window sits at the fixed
address `0x10000000` with no AutoConfig entry; on another machine the same
address can be empty Zorro III space, another board or memory. On an A1200
with a TF1260 it mirrors the card's RAM at `0x08000000`, and the module
1.0.0-6's signature writes landed in the kernel's own code there (amix issue
19: an Illegal Instruction panic at the first `sh`). The gate is one text
in two modules (z3660scsi, z3660eth); it makes **no write** and runs these
checks in order, each refusal with its own counter (kmem, by name) and one
console line, information rather than an error, since a machine without a
Z3660 is the usual case:

| Check | Console line (z3660eth's start `zen:`) |
|---|---|
| `fixed=-1` | `z3660: 0x10000000 left alone (fixed=-1)` |
| a | `z3660: no Z3660 expected on an A600/A1200-class machine; 0x10000000 left alone (fixed=1 probes it)`; for the others `…expected on a machine not identified as an A3000 or A4000; …`, `…expected: an A4000 Kickstart without the AGA chipset; …`, `…expected: an A3000 Kickstart without the ECS chipset; …` |
| b | `z3660: 0x10000000 left alone: memory 0x8000000-0x18000000 lies there` |
| c | `z3660: 0x10000000 left alone: board 202:54 at 0x10000000 lies there` |
| d | `z3660: no Z3660 at 0x10000000 (a read at 0x10002024 took a bus error)` |
| e | `z3660: 0x10000000 left alone: it mirrors memory at 0x8000000` |

No line is printed when the gate passes. The checks:

| Check | Refuses when | Counter |
|---|---|---|
| — | `fixed=-1` | `z3660_fixed_never` |
| a, the machine | it is not identified as an A3000, A3000T, A4000 or A4000T: the Kickstart's resident tags (`card.resource` = the A600/A1200 class; `A3000 bonus` with the ECS Agnus; `A4000 bonus`, or the 3.0 A4000's `A1000 Bonus`, with the AGA Alice) read from the ROM and the chipset id from `VPOSR`, both decoded on every Amiga; skipped with `fixed=1` | `z3660_fixed_machine` (`z3660_fixed_model` 3000, 4000, 1200 or 0) |
| b, memory | a region the boot handed the kernel (bootinfo's MemHeaders) overlaps `0x10000000`–`0x10090000` | `z3660_fixed_ram` |
| c, boards | another board of the boot's AutoConfig list (not `zorro:144b:01`) overlaps it | `z3660_fixed_board` |
| d, the probe | a one-byte `bprobe` of `0x10002024` takes a bus error | `z3660_fixed_berr` |
| e, a mirror | the window's staging aperture (`+0x80000`, 64 KB) holds the same bytes as the same offsets at a place a mirror could map it to in listed memory | `z3660_fixed_mirror` |

`z3660_fixed_ok` counts passes, `z3660_fixed_undecided` the passes where the
mirror check found nothing informative to compare, `z3660_fixed_at` the
address the last refusal named, `z3660_fixed_mode` the mode in force and
`z3660_fixed_bad` a `fixed=` value refused.

**The parameter**, `param=fixed:int:0:-1:1` in z3660scsi and z3660eth, like
the Gayle IDE module's `board`: `0` auto (every check); `1` force (check a
skipped, b to e still apply: for a machine whose Kickstart carries no tag,
such as an A3000 on a 2.0 Kickstart, or a Z3660 on another machine); `-1`
never. One line sets both modules, so the disk and the network go
together: `param fixed=1` in `/etc/conf/modreg.local.d/z3660-window` (kbootset
1.1.0.261221-52 or later), then `kbootset build && kbootset commit`. A
module's own file, `/etc/conf/modreg.local.d/z3660scsi` or `…/z3660eth`,
overrides it for that module. kbootset writes a `param` record only for a
value other than 0, the default; a generation holds at most 32 such records
(kbootset's limit, kernel/dlm spec 40 §3.1).

**Limits.**

- Check a identifies the Kickstart, not the board: an A4000 Kickstart
  remapped onto another machine passes it; checks b to e still apply.
  Ramsey and Gary are not read (local I/O; a speculative read there can
  hang the bus).
- The mirror check reads only where memory holds three or more different
  longs in a 64-byte run, so blank or two-value data on either side never
  makes a board look like a mirror; a mirror of memory that is blank over the
  whole 64 KB at every place passes (`z3660_fixed_undecided`). Memory above
  1 GB is not read.
- `bprobe` catches a bus error, not a cycle that nothing terminates. On a
  CPU card with no bus timeout for `0x10000000` the probe read hangs the
  box. Measured on the Z3660, reading empty Zorro III space: its 68060 takes
  a bus error after 283–295 ms (refused by check d); its emulated 68030 reads
  `0xFF` with no fault in about 64 µs, and the signature refuses all ones.
- A device other than listed memory or a listed board, answering at
  `0x10000000` with data that is not a mirror, still receives the
  signature's writes: two longs at `0x10002024` and `0x10002244`, and two at
  `0x10002090`.

The static driver is unchanged: it keeps the AGA test and the 1.0.0-3 gate
(memory, `bprobe`).

## Package (C3-5)

The package carries the module object and its `modreg` line only; no device
nodes (sd lays the disk nodes). One package per line: the kabi differs.
