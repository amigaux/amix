# Host test harness for `src/z3660.c`

Compiles the **real** driver source on host `gcc` against a mock piscsi mailbox
and byte-checks its CD-ROM and disk CDB synthesis — no Amiga, no firmware, no
emulator. Catches CDB-shape regressions (the kind that only surface at a real
`mount`) in a sub-second host build.

```sh
make -C test/host check     # the default build, then the DIAG build; exit 0 == all pass
make -C test/host check-diag   # the DIAG build only (-DZ3660_DIAG, in build-diag)
make -C test/host check-m68k   # the default build for m68k, run under qemu-m68k
make -C test/host check-probe  # the measurement build only (-DZ3660_PROBE, in build-probe)
make -C test/host clean
```

`check` runs twice. The default build compiles the driver as it ships, without
the DI-1 diagnostics, and gates that neither the page-cross ring nor the fault
knob is in the object while `z3660_pagecross_n` still counts. The DIAG build
(`-DZ3660_DIAG`) adds `test_pagecross_ring()` and `test_fault_knob()`.

`check-m68k` builds the same harness with `m68k-linux-gnu-gcc` (in
`build-m68k`) and runs both binaries under `qemu-m68k` user mode
(`QEMU_LD_PREFIX=/usr/m68k-linux-gnu`). There `long` is 32 bits and the byte
order is big-endian, as on the target, so 32-bit arithmetic wraps as it does in
the kernel; on an LP64 host it does not. The bounds test below fails there
without the fix and passes with it; the host build passes either way.

## What it exercises

Current run: **234 gating assertions passed, 0 failed** in the default build
(264 in the DIAG build; the same 234 under `check-m68k`), plus 6/6 stretch parity against the firmware's CD
oracle; then `z3660_modtest`, the root-class module form
(`-DZ3660SCSI_MODULE`, a mock `sd_register` and `sd_limits`): **68 passed, 0 failed**
(`module/README.md`), 31 of them the ZS-06 cache arm: `cputype` 30/40/60 ×
`cache=` absent, -1, 0, 40, 60, 99 and not a number, the parser's shape, and
on the 060 with no parameter `z3660_ci_ok` 1 and a READ that pushes. Mutation
checked: without the arm, or with it after `z3660map()`, the 060 cells fail.
13 are the C4-7 limits (`test_c47_limits()`): the declaration's fields
(`SDL_ALLRAM`, 64 KiB, align 16, granule 512, reach `0x0FFFFFFF`, the
queue entry), a 64 KiB READ and WRITE through `sl_queue` with one doorbell
each and `sx_resid` 0, no page-cross census for them while a stock
page-crossing READ after them is still counted, `SDX_SEG` refused, a READ
past the end failing with `sx_resid` = `nbyte`, the stock entry writing no
resid, `limits=0` and `cache=0 limits=1`, `ENOSYS` from an older kernel, and
no `sd_limits` call when `sd_register` fails. Mutation checked: without the
resid, or without the census skip, one cell fails each.

`z3660queue()` is driven with a hand-built `struct sdcom` and completes
**in-context**: since a5af58a the driver delivers through `z3660_complete()`
before `z3660queue()` returns — there is no `timeout()` deferral any more, and a
driver-owned FIFO flattens `dd.c`'s completion→re-issue recursion (`NOTES.md`
2026-07-12). `kstubs.c` still defines a `timeout()`, but only as an inert stub of
the historical kernel service; nothing calls it.

The driver is compiled **unmodified** apart from one inert seam: its `WRLONG`/
`RDLONG` MMIO macros are wrapped in `#ifndef HOST_TEST`, and the harness
force-includes `mock_regs.h` (`-include`) to route every register access into
the mock instead of a real volatile dereference. Without `-DHOST_TEST` the
driver is byte-for-byte unchanged (the kerntools build compiles it via
`driver.conf` exactly as before).

Gating (mount-critical, gate the exit code):

- CD-ROM (`pdt=0x05`): INQUIRY (36-byte match), READ CAPACITY(10), READ(10)
  single/multi-sector and at a nonzero LBA (block-index scaling), WRITE(6)/
  WRITE(10) rejection → CHECK CONDITION + DATA PROTECT sense (consumed-on-read).
- Disk (`pdt=0x00`): INQUIRY / READ CAPACITY / READ(10) / WRITE(10) byte
  behavior **frozen** as the current driver emits it (the real box boots on
  this path; the oracle's disk strings do *not* apply here).
- Disk READ/WRITE bounds (`test_disk_bounds()`): the last block reads; a
  request at the block count, straddling the end or far past it is refused
  with no doorbell; so is one whose 32-bit LBA plus count wraps past zero
  (`0xFFFFFFFF` × 2, `0xFFFFFF00` × 256, and two WRITEs), and LBA 0 is left
  untouched. Only `check-m68k` makes the wrap real.
- TEST UNIT READY GOOD for both.
- Console: the units with no drive mapped are named on one line after the
  attach sweep (`z3660: units 1-5,7: no drive mapped`, `test_nodrv_line()`);
  a bad geometry keeps its own line.
- INQUIRY per unit (`test_inquiry_unit_types()`, `test_inquiry_late_map()`):
  a mapped disk answers type 0 and a mapped CD type 5; an unmapped or
  bad-geometry unit answers `7F 00 02 02 1F` (peripheral qualifier 3, type
  0x1F, no device), GOOD; a unit mapped later answers with its own type.
- **ZS-02 detection** (`test_zs02_detection()`, run last): an absent board on an
  all-zero, all-ones, address-echo, last-value-latch or RAM bus is refused with
  nothing swept, named or rung; the real signature attaches at the fixed base;
  ECS never touches the window; a ConfigDev board whose mailbox is silent at
  attach is attached with the sweep deferred and names no phantom units until
  the mailbox answers (`NOTES.md` 2026-09-27).
- **ZS-05 address capture** (`test_zs05_capture()`, run last): no driver write in
  any scenario has an address bit its predecessor lacked (`mock_rise_wr`); under the
  AND-capture model (`mock_capture_and`) an unarmed `$090 → $240` rings a WRITE
  doorbell, while the armed driver moves every byte right with no phantom; a dropped
  descriptor write is read back, rewritten and lands at its own LBA; one that will
  not latch fails the request with no doorbell (`NOTES.md` 2026-10-26).
- Board mapping: `z3660map()` takes the **direct** (section-0 identity) arm and
  calls no `sptalloc()` — see below.
- **Per-CDB round-trip budget** — see below.
- Completion trampoline: a 50-deep re-issue chain through a *persistent* `sdcom`
  (mimicking `dd.c`'s `&dp->com` + `ihandle`) — all 51 completions delivered,
  nesting depth ≤ 2 (iterative, not one frame per I/O), FIFO never overran, no
  mailbox re-entry.
- `spl6` bracket: a simulated clock callout fired from inside an in-flight
  mailbox command is deferred; with the bracket artificially removed
  (`mock_spl_disabled`) the nested transaction is counted and the outer READ is
  visibly corrupted.
- **BLIZZARD F3 cache maintenance** (18 gates, see `../../docs/BLIZZARD-F3.md`):
  that `z3660_cache = 0` — the shipping default — reaches no line op on any path;
  that each maintenance boundary pushes exactly its chunk and only there
  (per chunk, not per command); that the READ **bounce** arm must *not* invalidate,
  because it would discard the `bcopy`; that the WRITE-side staging branch stays
  unreachable (`z3660_bounce_wr_n == 0`); that the S11 page-cross census counts,
  does **not** refuse, and still runs with the gate off; and both arms of the F3-M0
  free-ride assertion — the shipped `DTT0` passes, a cacheable or an uncovered TTR
  fails, and the `sptalloc` arm is refused under `z3660_ci_enforce`.

Page-size neutrality is re-run by hand rather than gated: set `NBPP` in
`stubs/sys/immu.h` and `F3_NBPP` in `z3660_test.c` to 4096 and the same 95
assertions pass, so the derived window geometry *and* the datapath are
page-size-agnostic (re-verified 2026-09-01).

## The fixed-window gate (`src/z3660gate.c`)

`z3660gate_test` (built and run by `check` and `check-m68k`) compiles the gate
alone against `z3660gate_model.c`, a model machine: a Kickstart ROM image whose
resident tags the cell names, the `VPOSR` id, bootinfo's ConfigDevs and
MemHeaders, a window that is a card, all zero, all ones, a pattern or a mirror
of listed memory (with blank runs), and counters of every read by place.
Current run: **65 passed, 0 failed**: the `fixed=` parser; `fixed=-1`; check a
over A4000, A4000T, A3000, A1200, A600, A500 and A2000 tag sets and chipsets and
`fixed=1`; checks b and c (memory and boards over, beside and inside the
window, the Z3660's own ConfigDev skipped); check d; check e (the issue-19
TF1260 shape, `mh_Lower` not 64 KB aligned, a 64 MB part, a chip RAM mirror,
blank and two-value memory, chance zero/ones data); no read at or above 1 GB;
and in every cell no write anywhere. `z3660_modtest` adds the module's `_load`
cells over the gate (an A1200 Kickstart refused, `fixed=1`, `fixed=1 limits=0`
together, an A3000 on ECS,
`fixed=-1`, a bad value, another board, AutoConfig on ECS, a mirror), each
checking its console line in full.  z3660eth runs the same test (`test/gate.sh`).
`build/z3660gate_test --rom VPOSR FILE...` runs check a over real Kickstart
images and prints each verdict. The gate and its three test files are one
text in `kernel/drivers/z3660scsi` and `kernel/drivers/z3660eth`;
`z3660gate-pin.sh` checks each copy against `z3660gate.sha256`, the same file
in both.

## Round-trip budget: why register accesses are the unit of cost

On real hardware every mailbox register access is a **cross-core round trip**, not a
bus cycle: core1 (the guest's own CPU) publishes the access and then hard-spins,
retiring no 68k instructions, until core0 services it from a cooperative protothread
loop that handles at most one access per iteration (`../Z3660`
`docs/piscsi-service-path.md` §1.1–1.3). A command's cost is therefore set by how
many registers it touches, not by how many bytes it moves — so the mock counts every
`WRLONG`/`RDLONG` (`mock_trips*`, reset by `mock_trips_reset()`), and that count is a
faithful, mock-independent proxy for metal cost.

`test_hotpath_trip_budget()` gates the exact per-CDB totals — **15** for a 2 KB
READ(10), **13** for a WRITE(10) since ZS-05 (6 and 5 before: the arming reads and
the descriptor read-backs are the difference) — and, separately, that the three static per-unit
geometry registers (`BLOCKSIZE0+4n`, `BLOCKS0+4n`, `PDT`) are **not touched at all**
on the command path, and that `DRVNUMX` is written exactly once. Before the per-unit
geometry cache those figures were 10 and 9, with a redundant second `DRVNUMX` write.
The named category counters matter: a regression that reinstated one re-fetch fails
by name rather than as an opaque total. `test_direct_mapping()` additionally gates the
probe's breakdown (each attach read armed, so 16 × BLOCKSIZE, 4 × BLOCKS, 4 × PDT for
the two mapped units) to pin the cache fill to
**attach**, so it cannot silently drift back into the command path.

A cheap-but-wrong cache would pass every count, so the same gate re-checks READ
CAPACITY(10)'s reported block size and block count against the mock's geometry while
asserting it cost no wire reads (2 trips: the armed DRVNUMX select).

`check-probe` adds `test_probe_lean()` to the measurement build: with
`z3660_lean` bit 0 the READ/WRITE path skips the DRVNUMX select, with bit 1
a descriptor cell this driver latched since attach is checked by one
read-back instead of rewritten (never ADDR4, and the READ and WRITE latches
apart); the trip counts it gates are 15, 13, 11, 12 and 13 for READs and 9
for a WRITE. On the 68060 those cuts saved about 15–20 µs of a 1.2–3.5 ms
request (`module/README.md`), so they stay out of the shipped object.

Stretch (reported, never gated): a parity table of the driver against the CD
half of the firmware oracle
(`Z3660_emu/test/host/scsi_cd_test.cpp`), including the MODE SENSE(6)/(10) rows.

## LOCKSTEP contract

`mock_piscsi.c` is a mock of the **firmware** register semantics — the firmware
owns the protocol. Its behavior is transcribed register-by-register from

- `Z3660/.../Z3660/src/scsi/scsi.c` — `handle_piscsi_reg_write()` (~1043),
  `handle_piscsi_reg_read()` (~1600)
- `Z3660/.../Z3660/src/scsi/z3660_scsi_enums.h` — register offsets

and mirrored by `Z3660_emu/src/uae/a3000_scsi.cpp`. The register offsets are a
local copy (the firmware header is not included — same discipline
`a3000_scsi.cpp` follows); if the firmware renumbers a register, **both**
`src/z3660.c` and `mock_piscsi.c` must change together. Notable stateful
semantics reproduced: `PDT`/`DRVTYPE` depend on the last drive select, and a
`BLOCKSIZE0+4n` / `BLOCKS0+4n` read *reassigns* the current drive as a side
effect.

Pointer handling: on real hardware the **caller** hands the driver a physical
address — the stock disk path at `amiga/alien/dd.c:240`, and `amix-cdfs`'s
`amix_kern_media.c`, both `vtop()` before filling `sc.addr`. The driver stores
`cp->addr` straight into `*_ADDR3` and **never translates it**; adding a `vtop()`
inside `z3660.c` would double-translate, and was evaluated and rejected as a
non-fix (`NOTES.md` 2026-07-11 §(a) — do not resurrect it). Under `HOST_TEST`
that same contract makes `vtop()` effectively the identity (the test stores the
raw host buffer pointer in `cp->addr`) and the mock passes it through unmapped —
register cells are `unsigned long` so a 64-bit pointer survives the `*_ADDR3`
slot (LP64 hosts only).

## Board mapping: the harness exercises the arm the metal box runs

`z3660map()` has two arms. Below `VSECT1` (`0x40000000`) the board's physical
address already *is* a valid supervisor VA — AMIX identity-maps the low 1 GB
through a section-0 early-termination descriptor — so the driver dereferences it
and calls nothing; at or above `VSECT1` it falls back to `sptalloc()`. The
shipped config (`autoconfig_rtg NO`, fixed base `0x10000000`) takes the direct
arm, and `mock_piscsi.c`'s `autocon()` reports that same base, so **the harness
tests the shipping path**.

The host has no identity map, so `phystokv()` is routed through the mock
(`z3660_mock_phystokv()` in `mock_piscsi.c`, wired in `stubs/sys/immu.h`) and
returns the same `g_regs`/`g_bounce` buffers the `sptalloc()` stub returns. Both
arms therefore land on the mock's buffers — which is exactly why
`test_direct_mapping()` gates on the driver's `z3660_direct_map` flag: without
it, a regression that silently reverted to `sptalloc()` would leave every other
test passing. Moving `MOCK_BOARD_BASE` to `0x40000000` flips the flag and fails
three gates — the direct-map gate itself, plus the two F3-M0 assertions that key
off it — while the other 92 pass, which is also how the retained high-base arm
stays proven.
