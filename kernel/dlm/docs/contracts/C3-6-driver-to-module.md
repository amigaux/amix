# C3-6 — what a driver changes to become a module, version 19

- **Status:** agreed 2026-10-26, version 1; version 2
  (2026-10-26, from the z3660rtg module build): the console
  hook's `cp` is the console, not the screen (§1.4); `_halt` returns
  nothing (§1.1); z3660rtg's `_unload`, font, console modes and blitter
  parameters (§3); from the z3660eth module build: the STREAMS row is zeros
  but `d_str`, interrupts attach at first open with a software self-test
  (§1.3), z3660eth's handlers, `intrl2` and its acknowledge-and-mask
  write (§2), the k46 page-geometry headers in the kit (§1.7);
  z3660eth's `match=` (§2: a boot-class module needs one, C3-5);
  version 3 (2026-10-26): every module has an `_unload`,
  which the core also calls when a load fails after `_load` succeeded
  (§1.1, §2); version 4 (2026-10-26): the interrupt level
  each entry runs at, and where a self-test can complete (§1.3); version
  5 (2026-10-27, from the Gayle IDE module design): a self-test by a real
  command where a software raise cannot set the board's pending state
  (§1.3); version 6 (2026-10-28, from the Paula module): a chained
  level-2 handler cannot see CIA-A's interrupt bits (§1.3); version 7
  (2026-10-31): a network driver's DLPI checklist, the rules
  the one DHCP client and `ifup` rely on instead of per-driver code
  (§1.8); version 8 (2026-10-31): the `link.d` major is
  optional for a registry module, and a node's class is its module's
  (§1.8); version 9 (2026-10-31): the memory rule covers every entry
  point that runs in a user's call, not only `_load`, and at first use
  a module prefers `KM_NOSLEEP` with a clean `ENOMEM` (§1.1); version 10
  (2026-11-01, from the z3660rtg review fixes): z3660rtg's parameters
  (`maxarea` defaults to 8192; `fixed` and `kvfb`) and its mapping of a
  board window above `VSECT1` (§3); version 11 (2026-11-14): a driver
  whose interrupt path passes a self-test with a real board interrupt
  and falls back to polling when interrupts stop may default to
  interrupts (§1.3); version 12 (2026-11-14): the modules that do are
  buddha and xsurf; the Gayle IDE module as of 1.1 meets the first
  condition and not the second (§1.3); version 13 (2026-11-15, for the
  VA2000 and z3660rtg modules): a framebuffer window's cache class on
  k46, `fb_register` (k46.1.6), settles the open item (§1.5, §3, §5,
  §6); version 14 (2026-11-15): where the VA2000 module calls it (§5);
  version 19 (2026-12-21, amix issue 19): z3660eth's fixed window is
  probed only past the gate it shares with z3660scsi, with the same
  parameter `fixed`, which `modreg.local.d/z3660-window` sets for both
  (§2); versions 15 to 18 are changes of the next release, not in this
  one. The
  driver-change brief for z3660eth, z3660rtg and monsw.
  Other repositories build against this text; a change from here is a
  contract change with a version bump.
- **Implements:** `docs/spec/20-module-format-and-abi.md` §2–§5,
  `30-module-core.md` §3–§4; it applies C3-1 (the object), C3-2 (the
  symbols and DDI v1) and C3-5 (the package) to three drivers
- **For:**
  - amix-z3660net: z3660eth;
  - amix-z3660rtg: z3660rtg, today's static `zz9000`;
  - amix-modules: monsw (2026-10-26).
- **Built with:** the ABI kit (amix-dlm): headers, `mkmod`/`modfix`,
  the checker, the make fragment.

The static form of each driver stays buildable until the stage-3 exit:
one source, with the module glue under a switch (`-D<DRIVER>_MODULE`, the
driver's choice of name). A module is built once per line (k30, k46) with
that line's flags. The kabi differs, so the k30 and k46 objects are two
packages.

## 1. The rules, for every driver

### 1.1 The wrapper and the three entry points

- One wrapper per module, from the kit's `<sys/moddefs.h>`: a character
  or STREAMS driver uses `MOD_DRV_WRAPPER(prefix, load, unload, halt,
  desc)` with a `prefix_drvdata[]` holding its `cdevsw` row and major
  (C3-1 §2). The prefix may stay the driver's own (`zz9000`, `z3660eth`);
  the module **name**, which is the file name, is the registry's (§2–§4).
- **`_load(params)`**:
  - called once, in process context; it may sleep;
  - kmem: at most 256 KiB per request, `KM_SLEEP` only up to that, and a
    `KM_NOSLEEP` request checked. A running box gives no more than 256 KiB
    in one piece on k46, and a `KM_SLEEP` request above what it can give
    never returns (30 §8, U4). A larger buffer is built from pieces. The
    rule is the module's in every entry point, below;
  - called **before** the core installs the linkages, so the `cdevsw`
    row does not exist yet: nothing in `_load` may rely on it;
  - `params` is the manifest's `param <module>.<name>=<value>` records as
    one string, `name=value` separated by spaces, or 0 when there are
    none; it is valid only during `_load`, so copy what you keep, and
    apply the `.moddata` defaults yourself for names that are absent;
  - does what the static driver's init did (`init_tbl`, `io_init`, the
    `parinit` wrapper): find the board, map its windows, set its state;
  - returns 0, `ENXIO` when there is no board (the module is then not
    kept, C3-1 §3), or another errno. On any nonzero return it leaves
    nothing behind: no timeout armed, no handler attached, no hook set,
    no mapping kept, the board's interrupt off.
- **Memory in every entry point** (version 9). The kmem rule above holds
  in every routine the kernel calls in a user's process, not only
  `_load`: a device's open, close, read, write and ioctl; a STREAMS
  open; a filesystem's `vfs_mount` and the other vfs and vnode
  operations. A demand-class module's `_load` and its first entry point
  run at first use, after multi-user, where the core itself takes no
  memory it cannot fail on (core patch 0049). In those paths a module
  prefers `KM_NOSLEEP` and fails the call cleanly with `ENOMEM`, leaving
  nothing half-built, over a `KM_SLEEP` that may wait for good when the
  kernel map is short. A buffer whose size the caller decides (a
  directory read, a transfer) is bounded, not grown without limit. A
  boot- or root-class module's `_load`, before multi-user, may use
  `KM_SLEEP` up to 256 KiB as before. Whether a `KM_SLEEP` request of a
  page or less (the buddy pools) can wait for good when the pools
  cannot grow is not measured; until it is, the same preference holds
  for small requests at first use.
- **`_unload()`**: every module has one. It undoes all of `_load`, and
  every hook, handler, timeout and mapping set since, in reverse order,
  and returns 0 or `EBUSY`. The core calls it in two cases:
  - at `moduload`, only with `unload=allowed`, and only when nothing
    holds the module (an open STREAMS queue or device holds it; a module
    that names it in `depend` holds it);
  - whatever `unload=` says, when a load fails after `_load` returned 0
    (the driver's linkage refused, for example). Its return is then
    ignored, and the module is freed.

  `unload=never` refuses `moduload`; it does not spare a driver its
  `_unload`. Anything still pointing into the module after it (an
  interrupt handler, an `ifstats` link, the console hook) is removed by
  the core's backstop and named on the console, but a driver must not
  rely on that.
- **`_halt()`**: called from the halt pass from stage 4 on, newest module
  first, with no sleep and interrupts perhaps off. A driver whose board
  can interrupt or write memory stops it here (its interrupt off at the
  board). Write it now; until stage 4 nothing calls it. It returns
  nothing (`void`, as `mw_halt` in `<sys/moddefs.h>` and C3-1 §2); the
  wrapper's halt entry may be 0 when there is nothing to stop.

### 1.2 Majors from `.moddata`, never a switch-table edit

- `.moddata` `majors=c:<n>` names each major, and `prefix_drvdata[]`'s
  `drv_cmajor` is the same number. The registry
  (`abi/registry/majors`) must give that major to the module's name, or
  the core refuses it (`ECONFIG`).
- Gone in the module form: the `master.d/kernel.c` row edit, the
  `init_tbl` entry, the `parinit` wrapper, the relocation patches of the
  `cdevsw` row (`patch_*_cdevsw.py`), and any store into `cdevsw` at run
  time. The module kernel's acceptance asks for majors 49, 51 and 52
  neither used nor filled at boot.
- A STREAMS driver keeps its `streamtab`; its row is zeros except
  `d_str` (`nodev` is not a DDI name: the core reads a zero entry as
  `nodev`, `dlm_slot.c`). The core installs its own open and close
  trampolines in the row and holds the module from the open that sets
  `q_ptr` to the close.
- `/dev` nodes are made by the package or the installer,
  as today.

### 1.3 Interrupts: `intr_attach`, and when polled stays the default

- No patch of `int2_tbl`, `p6int` or `aciabintr`. A handler goes on a
  chain with `intr_attach(level, fn, arg, name)` (level 2 or 6) and comes
  off with `intr_detach(level, fn, arg)`; both in process context.
  Errors: `EINVAL` (level), `EEXIST`, `ECONFIG` (the chain is full: 8 per
  level), `ENXIO` (level 2 before the core armed it).
- The handler is called as `fn(arg)` every time its level fires, whatever
  raised it, and returns nonzero only when its own board did. It must
  return fast when its board did not.
- **A driver with a polled mode keeps it as the default** (30 §4),
  **unless** (version 11) both of these hold, as in the buddha and
  xsurf modules:
  - its interrupt path is enabled only after a self-test in which the
    board itself raises an interrupt, by a real command (as the Gayle
    IDE's below), and the attached handler claims it; a software raise
    alone does not qualify;
  - it falls back to polling when interrupts stop (a command that
    completes, or times out, with no interrupt counted) and says so on
    the console.

  Such a driver may default to interrupts. **A known gap (version
  12):** the Gayle IDE module as of 1.1 meets the first condition and
  not the second. Its self-test is a real READ VERIFY, counted only when
  the board's INTRQ mirror shows it, but when interrupts stop after the
  test passed, its watchdog fails each request after 20 s (`command timed
  out`), resets the port and stays in interrupt mode, so every later
  command times out the same way. Its next version closes the gap.

  Either way it attaches only once its board is set up to interrupt, in
  process context (the first open, or `_load` if the board is set up
  there), enables the board's interrupt only after the self-test passes,
  and stays polled if either fails. The choice is a module parameter (`param intr:int:0:0:6` or as
  fits), whose 0 always means polled; its default is polled unless both
  conditions above hold.
- **The self-test** raises the level from software and checks that the
  handler ran and claimed: for level 6, `INTREQ` (0xdff09c) = 0xa000
  (SETCLR | EXTER) with the board's own interrupt-pending state set, as
  the board would. The stock CIA-B handler runs once as well, as it does
  for every level-6 interrupt the board raises; that is harmless.
- **A board whose pending state software cannot set** self-tests with a
  real command that interrupts and moves no data, in process context
  with the queue idle. The A4000's Gayle IDE is one: its handler claims
  only with the INTRQ mirror set (0xDD3020 bit 7), which an `INTREQ`
  raise does not set, so the driver issues ATA READ VERIFY SECTOR(S) (one
  sector) and waits in one-tick `timeout`/`sleep` rounds for its handler
  to count the interrupt.
- **The level each entry runs at** (version 4; read from both kernels of
  record). A software raise is taken only above the level the
  code runs at:
  - **`_load` of a boot- or demand-class module, and `_unload`:** process
    context, level 0. A spin sees both level 2 and level 6.
  - **A character driver's `d_open`** (not STREAMS): the opener's process
    context. The stock `spec_open` does not raise the level.
  - **A STREAMS driver's or module's open: level 4.** The stock
    `qattach()` sets SR to 0x2400 around the call, and the core's open
    trampoline leaves it there. Level 6 is taken, but a raised PORTS
    (level 2) stays pending until the open returns, so a spin there sees
    level 6 only. Wait for level 2 with a sleep instead: a `timeout` and
    `sleep` round of one tick, a few times, which lets the level fall
    (z3660eth 1.0.0-3). Or run that half of the test at `_load`.
  - **Root class at `marc_root` (stage 4): level 7, the clock stopped
    (U1).** No raise is taken there and nothing may sleep. A self-test
    cannot run at that point: it waits for a later process-context point
    (the first open, or a pass after boot), and the driver stays polled
    until it passes.
- **Level 6.** No spl masks level 6 in these kernels: `spl5`–`spl7`
  raise to level 4 only (C3-2 §3). So:
  - a level-6 handler shares no state with its own lower-level code
    except under the board's own mask: the lower-level code disables the
    board's interrupt around the shared state and enables it after;
  - **a level-6 handler calls no DDI function.** STREAMS, `timeout`,
    `wakeup` and the allocators protect their state with spl, which a
    level-6 interrupt passes straight through. The handler acknowledges
    its board, masks it, records what happened in the driver's own
    variables, and hands the work to code at level 4 or below: the
    polled path picks it up on its next tick, or a level-2 handler of
    the same driver, attached with it, does the work after the level-6
    handler raises PORTS (a write of 0x8008, SETCLR | PORTS, to `INTREQ`
    at 0xdff09c). The level-2 handler
    claims only when the driver's own flag is set. M-INT1
    measures which of the two the driver keeps;
  - level-2 handlers run below level 4 and may call the DDI as the stock
    level-2 drivers do.
- **A chained level-2 handler cannot see CIA-A's interrupt bits**
  (version 6). The chain runs after the stock handlers. By then the stock
  `aciaaintr` has read CIA-A's ICR once, and that read clears every
  pending bit, including those of sources it ignores (timer B). A module
  that runs a CIA-A source therefore cannot tell from the ICR that it
  fired. It infers the event from the source's own state.
  - The Paula module (amix-paula) runs CIA-A timer B **one-shot**. An
    underflow stops the timer and clears CRB's START bit. Its level-2
    handler claims only while the driver is active with START clear, then
    restarts the timer from the latch and does one tick's work. CIA-A
    timer A, the clock, calls the chain on every 50 Hz tick, so a missed
    interrupt is caught within one clock tick.
  - Each period is longer than a continuous timer's by the time from the
    underflow to the restart. That is tens of microseconds against a
    20 ms period (about 0.1 %), and a little more on k30.
  - A drift-free form needs a core hook that reads the ICR once and hands
    each module its bits. That is deferred until the one-shot slowdown
    is measured on metal.
- `_unload` and `_halt` turn the board's interrupt off before
  `intr_detach`.

### 1.4 The console: `cons_hook_set`

- No `conputc` swap, no `c1.c` edit, no `scrcon_put` patch. A driver that
  shows the console registers `fn` with `cons_hook_set(fn)` and removes it
  with `cons_hook_clear()`; one hook at a time (a second is `EBUSY`).
- `fn(cp, p, n)` sees every write to the console, from a virtual terminal
  or from the kernel's `printf`, before the native screen code. These are
  the stock `scrcon_put`'s arguments: `cp` is the **console**, a
  `struct console *` (`amiga/console/console.h` in the kit's `stock/usr/sys`;
  `coputc` passes `&consoles[0]`), and `p` and `n` are the bytes. It
  returns nonzero if it took the write, zero to let the native code draw
  it. It takes only writes to the screen it shows:
  **`cp->screen == displayedscreen`**, the test `c1.c` itself makes.
  `displayedscreen` is the kernel's `struct screen *` (DDI v1 data,
  read-only); no stock header declares it, so the driver declares
  `extern struct screen *displayedscreen;`.
- It is called with the writer's context and spl, which may be an
  interrupt's, and must not sleep.
- `_unload` clears the hook first.

### 1.5 Memory and device windows

- **No DMA interface in DDI v1.0** (C3-2 §3, the 2026-10-26 decision). A
  stage-3 module never gives the address of its own memory (its `.data`
  or `.bss`, `kmem_alloc`, `sptalloc` of RAM) to a board as a physical
  address. Memory the board writes and the CPU reads stays on the board,
  or waits for the stage-4 DMA interface.
- **Device windows** are reached as the kernel maps them, never by
  assuming virtual = physical elsewhere:
  - `phystokv()` (the identity, `<sys/immu.h>`) only for a physical
    range the kernel maps one to one: below `VSECT1`, on both lines, as
    the static drivers do today;
  - otherwise `sptalloc(npages, PG_V, phystopfn(base))` and `sptfree` in
    `_unload`; on k46 `dev_kvmap`/`dev_kvunmap` are in the DDI as well;
  - a `d_mmap` returns `phystopfn()` of device memory only.
- A mapping made in `_load` or at open is released in `_unload`.
- **A framebuffer's cache class** (version 13, k46). The pages a
  `d_mmap` hands out are mapped non-cacheable serialised on k46. A
  framebuffer needs no serialisation: `fb_register(pa, len)` from
  `_load` puts its window in the non-cacheable, not serialised class,
  as `hat_cm_fb_add` does for a static driver. Never the register page.
  Through the kit's `DDI_FB_REGISTER` one source builds for both lines
  and loads on a kernel without it (§5).

### 1.6 Only allowlisted symbols

- Every undefined symbol of the module object is a name of
  `abi/<line>/ddi.list` (DDI v1, C3-2 §3) or a global of a module named
  in `depend` (C3-2 §1). The core refuses any other (`ERELOC`), and the
  kit's checker refuses it at build time. A **weak** undefined symbol is
  not counted: it resolves to 0 when nothing defines it (C3-1 §1), as the
  wrapper macros' `<prefix>_conf_data` does.
- Not in the DDI and gone in the module form: `cdevsw`, `bdevsw`,
  `int2_tbl`, `conputc`, `ifstats` and every other kernel global the
  driver reached directly. `ifstats` becomes `if_attach(ifs)` /
  `if_detach(ifs)` (the driver's `struct ifstats`, which begins with its
  link, goes on or off the stock list; `EEXIST`, `ENOENT`).
- A symbol the driver needs and the DDI lacks is asked for, not worked
  around: it enters DDI v1 as a minor (C3-2 §3), after review.

### 1.7 Built with the kit

- The line's pinned gcc-cross-amix (`gcc-2.7.2.3-33ebadc`) with
  `AMIX_KERNEL_CFLAGS` and the 060-safe rewrite (C3-1 §1), against the
  kit's headers and the pinned sysroot; on k46 also the 4 KiB page
  geometry the static build uses: the kit's k46 `sys/immu.h` and
  `sys/param.h` are the port's 4 KiB forms (`include-modelb/`), so
  `phystopfn` and `btop` are right; page counts the driver writes as
  numbers are its own to convert.
- `ld -r` of everything the module needs that the kernel does not
  export (a font object, for example) into the one module object.
- `mkmod` writes `.moddata` from the driver's key list: `name`, `kabi`
  (`k30.1.0` / `k46.1.0`), `cc`, `cpu`, `class`, `majors`, `depend`,
  `unload`, each `param`, `desc` (C3-1 §3); `modfix` sets the section
  type.
- The kit's checker passes: the format, the relocation types, the
  undefined symbols against the allowlist, the 68060 scan.
- The kit's make fragment does all of the above; a driver's makefile
  includes it and names its sources and keys. Until the kit exists
  (amix-dlm, next after this contract), the source changes of §2–§4
  can be made and compiled; the module objects are made with the kit.

### 1.8 A network driver: the DLPI checklist (version 7)

The system brings every interface up with one `ifup` and one DHCP client,
`dhcpc`, neither with code for a particular driver. That holds only while each Ethernet driver gives what is
listed here. A driver that cannot is asked about before it ships, not
worked around in the client. The aen
column is proven in emulation (the A2065 under amiberry); the
z3660eth column is read from its source, and is still to be proven
on metal.

**DLPI, against the stock `<sys/dlpi.h>`** (AT&T `head.sys:sys/dlpi.h
1.2`: no `DL_VERSION`, no `DL_PHYS_ADDR_REQ`, no multicast or promiscuous
primitives, and a `dl_info_ack_t` with no SAP-length or broadcast-address
fields):

| # | Must | Why | aen | z3660eth |
|---|---|---|---|---|
| 1 | answer `DL_INFO_REQ` with `DL_INFO_ACK`, and state the provider style truthfully | the client sends `DL_ATTACH_REQ` only to a Style 2 provider | Style 1 | Style 1 |
| 2 | Style 1, or a Style 2 that answers `DL_ATTACH_REQ` (`DL_OK_ACK` or `DL_ERROR_ACK`) | a dropped attach leaves only the client's alarm | Style 1; drops ATTACH unanswered | Style 1; OK_ACK |
| 3 | answer `DL_BIND_REQ` for SAP 0x0800 with `DL_BIND_ACK`, the station's own 6-byte MAC as its address | the only place the client learns the MAC: there is no `DL_PHYS_ADDR_REQ`, and `DL_INFO_ACK` carries it only once bound | yes | yes |
| 4 | let a further stream bind 0x0800 while IP is linked on another, with at least one stream slot free after IP and ARP | the client binds beside the running IP; `slink` already takes two streams | yes; 5 slots | yes; 5 slots |
| 5 | send `DL_UNITDATA_REQ` with a 6-byte destination, the ethertype taken from the bound SAP, a short frame padded to 60 bytes | the client builds IP and UDP itself and sends to `ff:ff:ff:ff:ff:ff` | yes; padding not zeroed | yes |
| 6 | deliver a received broadcast or unicast frame of the bound SAP to **every** stream bound to it, as `DL_UNITDATA_IND` | the client's stream and IP's both see the server's reply | yes | yes |
| 7 | let any open stream be closed while IP stays linked | the client closes its stream once it holds a lease and renews over UDP | yes | yes |

Allowed, because the client copes, but not to be copied:

- an unknown primitive freed without a reply (aen); answer it with
  `DL_ERROR_ACK`/`DL_BADPRIM`, as z3660eth does;
- `DL_UNITDATA_IND` arriving on a reused stream slot before its bind is
  acknowledged (aen keeps the slot's previous SAP and state);
- a frame length that counts the padding (aen): the client trusts only the
  IP and UDP lengths.

**What else the driver's package carries:**

- **One `link.d` line**, `/etc/inet/link.d/<module>`, named for
  the module so that `rc_mknod` can ask the registry for its major:
  `<ifname prefix> <node prefix> <first unit> [<major>]`, for example
  `zen /dev/zen 0 51`. The major is optional when the file's name is a
  module of the registry, because `kbootset major <name>` gives it
  (C2-4 §15), and required otherwise: the stock A2065's `aen /dev/aen 0
  18` keeps it (version 8). `ifup` finds units by opening `<node><n>` from the
  first unit until the open fails, so **an open of a unit with no board
  fails at once** (`ENXIO` or `ENODEV`), never hangs. When it cannot
  promise that yet, an optional fifth column names a presence command, as
  `aen -S` does.
- **Its nodes as package objects**, at the registry's major
  (§1.2), in the class named for the module (C3-5 §1.2, version 18); the
  boot step re-creates a missing one with `kbootset major` (C2-4 §15).
- **No rc script of its own** to bring the interface up, set its address
  or start a client. Settings live in `/etc/inet/interfaces`, which no
  package owns.

## 2. z3660eth (amix-z3660net)

What it does today (amix-z3660net `src/z3660eth.c`; the k46 relink in
amix-040-060-port; the k30 source-kernel path in amix-kerntools):

- a STREAMS/DLPI driver, `streamtab z3660ethinfo`, on major 51:
  - on k46 the `parinit` glue stores `&z3660ethinfo` into
    `cdevsw[51].d_str` at boot;
  - on k30 the `kernel.c` row is edited;
- `z3660ethinit` is registered nowhere; the board is found and mapped at
  first open (lazy open);
- polled RX: `timeout(z3660eth_poll, …, 1)` re-armed every tick from
  open, `untimeout` at last close;
- the board's ethernet interrupt is written off (`ZZ_CONFIG_DISABLE`) at
  init and last close: an enabled INT6 with no handler stormed and hung
  real hardware; `z3660ethintr()` exists, unwired;
- the board window by `phystokv(base)` below `VSECT1`, else `sptalloc`;
  RX and TX through static buffers; board state in `z3660eth_board[]`;
- imports `ifstats` directly; every other import is in DDI v1.

The module:

| Item | Content |
|---|---|
| `.moddata` | `name=z3660eth`, `class=boot`, `majors=c:51`, `unload=never`, `cpu=68030` (k30) / `68040` (k46), `param=intr:int:0:0:6`, `param=intrl2:int:1:0:1` (with `intr=6`: 1 drains in a level-2 handler raised through PORTS, 0 in the poll tick; M-INT1 chooses), `param=fixed:int:0:-1:1` (the fixed window's gate, as z3660scsi's: 0 auto, 1 the machine check skipped, -1 never; `/etc/conf/modreg.local.d/z3660-window` sets it for both modules, C3-5 §2); `match=zorro:144b:01,mobo:z3660-window`: a boot-class module must carry `match=` (C3-5 §2, gate 3), and with the fixed-base fallback the board can be present without an AutoConfig entry, which is the case the registry's `mobo:z3660-window` probe covers (20 §6) |
| Wrapper | `MOD_DRV_WRAPPER(z3660eth, …)`, the row zeros except `d_str = &z3660ethinfo`, `drv_cmajor` 51 |
| `_load` | find the board as the first open does today (`autocon(0x144B0001)`, then the fixed window `0x10000000`, in the module only past the gate of `src/z3660gate.c`, one text with z3660scsi: no write; the machine identified as an A3000 or A4000 from its Kickstart's resident tags and the chipset id (unless `fixed=1`), no boot memory and no other AutoConfig board over the window, no bus error, no mirror of memory there; one informational console line when it leaves the window alone, none when it passes); `ENXIO` if none. Map the board here (as the module form does), or lazily at first open; `ENOMEM` when no kernel address space is left for it. Write `ZZ_CONFIG_DISABLE`. `if_attach(&ifstats of the board)` here or at first open (once), instead of linking into `ifstats` |
| Interrupts | polled stays the default (`intr=0`). `intr=6`, at the first open: `intr_attach(6, z3660eth_int6, board, "z3660eth")`, and with `intrl2=1` also `intr_attach(2, z3660eth_int2, board, "z3660eth")`; the self-test (§1.3); then the board's interrupt on; polled on any failure. `z3660eth_int6` only acknowledges, masks and flags: on this board one write, `ZZ_CONFIG_DISABLE`, both acknowledges and masks (an acknowledge alone does not mask; the firmware treats acknowledge and enable/disable as exclusive). The drain runs at level 4 or below, in `z3660eth_int2` or the poll tick, never at level 6; the static `z3660ethintr`, which drains at its own level, is not attached. M-INT1 on metal decides the default; the emulator raises no INT6 |
| Memory | unchanged (board window, static buffers); §1.5 holds as is |
| Symbols | `ifstats` → `if_attach`, `if_detach` in `_unload` (§1.1); add `intr_attach`/`intr_detach` |
| `_halt` | `ZZ_CONFIG_DISABLE`, and stop the poll if it can without sleeping |
| `_unload` | present, though `unload=never` refuses `moduload`: the core calls it after a failed load (§1.1). `untimeout`, interrupt off, `intr_detach`, `if_detach`, `z3660eth_unmap` (last close does not unmap today), reset `map_verdict` |
| Kept | `/dev/zen0` (c 51 0). `S99zen` went in amix f0385cb: the package ships `link.d/z3660eth` (`zen /dev/zen 0 51`) and `ifup` brings zen0 up (§1.8) |

## 3. z3660rtg (amix-z3660rtg)

What it does today (`overlay/usr/sys/amiga/driver/zz9000/zz9000.c`; the k46
relink; amix-kerntools' `chardevs.conf`):

- a character driver on major 49: open, close, read, write, ioctl, mmap;
  `zz9000init` (`zz9k_probe(0)`) from `init_tbl` (kerntools) or the
  `parinit` wrapper (the port);
- no interrupts and no timeouts;
- the board window at its physical address (the probe requires it in the
  low 1 GB); `d_mmap` returns `phystopfn(zz9k_devphys(…))`;
- the console by swapping the kernel's `conputc` pointer, from the ioctl
  `ZZ9KIOC_CONSOLE` only (never at boot); the `c1.c` hook of kerntools'
  `console=` option is opt-in and off;
- imports `autocon bootinfo conputc copyin copyout printf uiomove`, the
  three `monsw_*` with `-DZZ9K_MONSW`, `hat_cm_fb_add` with
  `-DZZ9K_FB_NC`; `../../console/sunfont.o` is linked into its object;
- compile-time options: the target (`ZZ9K_TARGET_Z3660` or ZZ9000), the
  console geometry, `ZZ9K_NO_BUILTINFONT`.

The module:

| Item | Content |
|---|---|
| `.moddata` | `name=z3660rtg`, `class=demand` (it loads at the first open of `/dev/zz9000`), `majors=c:49`, `depend=monsw`, `unload=allowed`, `cpu=68030` / `68040` |
| Wrapper | `MOD_DRV_WRAPPER(zz9000, …)`, the six entry points in the row, `drv_cmajor` 49 |
| `_load` | `zz9k_probe(0)`; `ENXIO` if no board. No console at load: as today it is the ioctl's |
| Console | `ZZ9KIOC_CONSOLE` ENABLE and REDIRECT (the same today): `cons_hook_set(zz9k_cons_hook)`, where the hook takes `(cp, p, n)` and returns nonzero only for writes with `cp->screen == displayedscreen` that it drew (not passed on); the per-character `zz9k_conputc` becomes a loop over `p`. DISABLE: `cons_hook_clear()`. No `conputc`. **By design the hook also takes virtual-terminal writes** to the displayed screen, where the `conputc` swap saw only the kernel's `printf`: the RTG then shows that screen as the native code would |
| Memory | `d_mmap` hands out device pages only (§1.5). A board window below `VSECT1` is reached through `phystokv()`, as the static driver does. A window above it (a Z3660 whose RTG AutoConfig puts it at `0x40000000`, or `0x50000000` behind a 256 MB RAM board) is mapped in two parts only: the register page and the first `kvfb` MiB of the framebuffer, which the console and the driver's own drawing stay inside. On k46 `dev_kvmap` (cache class `0x40`, non-cacheable serialised, for the registers; `0x60`, non-cacheable, for the framebuffer; flags 1, no sleep); on k30 `sptalloc(…, PG_V, phystopfn(…), 0)`, whose pages are not data-cached there, from the 4 MiB pool other drivers share. The framebuffer part halves until it fits; a mapping that fails fails the probe. Both are released in `_unload`. `d_mmap` still returns physical page frames and reaches the whole framebuffer. Only board rows whose device space is the framebuffer alone are attached this way |
| Symbols | `conputc` → `cons_hook_set`/`cons_hook_clear`, plus `displayedscreen`; `monsw_*` through `depend=monsw`; for a window above `VSECT1` `dev_kvmap`/`dev_kvunmap` (k46) or `sptalloc`/`sptfree` (k30), all DDI v1 minor 0. the framebuffer's cache class through `DDI_FB_REGISTER` (§5, version 13), not `hat_cm_fb_add`: the module is built without `-DZZ9K_FB_NC` |
| Font | `sunfont.o` linked into the module object (§1.7), and the module built **without** `ZZ9K_NO_BUILTINFONT` (that option stays for the static k46 relinks). The kit provides a `sunfont.o` the cross tools can link (the stock `sunfont.s` is m4 and SVR4 assembler syntax). `builtinfont` is also a stock k30 kernel name: the module makes it local (`objcopy --localize-symbol=builtinfont`, the make fragment's `LOCALIZE`) so it never shadows or exports it |
| Parameters | the kernel-patchable `zz9k_*` knobs have no patch path in a module, so each is a parameter: `param=blit:bool:1` (use the card's blitter); `param=maxarea:int:8192:0:3686400` (pixels per blitter band; 0 is the default, 8192); `param=fixed:bool:0` (1 also tries the board rows at a fixed base, `0x10000000`, which have no AutoConfig entry, as an emulator's stand-in; off by default, because such a probe reads a fixed address on any machine with the right chipset); `param=kvfb:int:0:0:46` (MiB of the framebuffer mapped for a window above `VSECT1`; 0 is the line's default, 8 on k46 and 2 on k30) |
| Targets | one module per line serves both targets: the probe tells the ZZ9000 and the Z3660 apart at run time, so the target is no longer a compile-time switch in the module form; one name, one major (§6) |
| `_unload` | `cons_hook_clear()` if the console is on; the switch back to native (`ZZ9K_MONSW_SET(0)`, as DISABLE does); `monsw_unregister()` for each board it registered (monsw keeps a pointer to the board's name, which is in this module's `.data`). No timeout and no interrupt is armed. The core does not call it while `/dev/zz9000` is open |
| `_halt` | none, the wrapper's entry 0 (the board neither interrupts nor writes memory) |

## 4. monsw

Its home is **kernel/modules** in amix (`monsw/module/`: `Makefile` on the kit's
fragment, `Master`, `VERSION`), copied from `amix-040-060-port/src/monsw.c`;
the port keeps its static copy until the static kernels retire.

What it does today (`amix-040-060-port/src/monsw.c`, `src/sys/monsw.h`):
`/dev/monsw` on major 52 (open, close, ioctl), `monswinit` from the
`parinit` wrapper, the kernel API `monsw_set`, `monsw_register`,
`monsw_unregister`, `monsw_lastclose` for the RTG driver, and the
patchable `int monsw_config = -1`. It drives the CIA-B PRA/DDRA bits at
IPL 4 and has static state only. Imports `copyout drv_priv printf`.

The module:

| Item | Content |
|---|---|
| `.moddata` | `name=monsw`, `class=demand` (the first open of `/dev/monsw`, or as z3660rtg's dependency: the core loads a dependency first), `majors=c:52`, `unload=never`, `cpu=68030` / `68040`, `param=config:int:-1:-1:51` |
| Wrapper | `MOD_DRV_WRAPPER(monsw, …)`, open/close/ioctl in the row, `drv_cmajor` 52 |
| `_load` | `monswinit`'s work; `config` from `params` replaces the patched `monsw_config` (a value other than -1 acts as the patched one does today: `MONSWIOC_SETCFG` returns `EBUSY`). A box's value (34 on the A4000 test boxes) goes in `/etc/conf/modreg.local.d/monsw` or the installer's `modreg.d` default |
| Exports | `monsw_set`, `monsw_register`, `monsw_unregister`, `monsw_lastclose` stay globals of the module: z3660rtg reaches them through `depend=monsw`, never through the kernel's allowlist (C3-2 §1) |
| Symbols | unchanged; all in DDI v1 |
| `_halt` | none, the wrapper's entry 0 |

## 5. The framebuffer cache class (version 13)

On k46 a page with no page structure, which is what a driver's `d_mmap`
hands out, is mapped non-cacheable serialised (0x40), so every store to
it waits for the one before. A framebuffer is memory-like: in the
non-cacheable, not serialised class (0x60) its stores drain through the
68060's store buffer, and write-to-write order is kept on both CPUs, so
a framebuffer store is never overtaken by a later register store. The
port gives a static driver that class with `hat_cm_fb_add(lo_pfn,
hi_pfn)` (`hat040.s`, its table `hat_cm_fb`): two slots, each a
half-open range of page frames, installed before the device can be
mapped and never changed or removed, because a mapping can outlive the
open, and a page classed two ways is the alias the port's page-table
rules refuse. The first users are the VA2000 module (two boards at
most) and z3660rtg.

A module gets it from **`fb_register(pa, len)`**, k46.1.6, the core's own
provider (`core/plat/k46/line.c`), not `hat_cm_fb_add` itself:
- **From `_load` only** (core patch 0056's `dlm_curname`, as
  `vfs_register` and `root_defer` know their caller), which is before
  any open or mapping of the device, as the port's contract asks.
  `EINVAL` from anywhere else.
- **The range is checked:** `pa` and `len` page-aligned (4 KiB), not
  empty, not wrapping, and inside one AutoConfig board's window in
  bootinfo (`cd_BoardAddr`, `cd_BoardSize`) whose memory is not the
  kernel's (`ERTF_MEMLIST` clear). So a module can neither class another
  board's registers nor RAM. `EINVAL` otherwise. The framebuffer only:
  the register page stays outside, serialised.
- **The two slots are held by name.** The first free slot goes to the
  calling module for the rest of the boot. A window that overlaps one
  another module holds, or one the kernel's own drivers installed, is
  `EBUSY`; with both slots held, `ENOSPC`. Nothing is released at
  unload: the port's table cannot change. The same module asking for
  the same window again, after an unload and a reload, gets 0; any
  other window of its own overlapping it is `EBUSY`.
- **One console line** for each refusal and for each window installed
  (`dlm: <module>: framebuffer 0x…+0x… non-cacheable, not serialised`).
  A refusal is never fatal: the window stays serialised and the driver
  works on.

Why a wrapper and not `hat_cm_fb_add` in the DDI: `hat_cm_fb_add` takes
any range from anyone (another board's registers, all of a slot's
space), says nothing of who holds a slot, so a second driver's identical
range is "accepted" while the first owns it, and it ties every module to
the port's table, its units and its two slots. `fb_register` keeps the
port's contract (before any mapping, never changed) and adds the range
rule and the holders. If the port grows its table, only the provider
changes.

**The kernel side.** A k46 cut that claims 1.6 carries core 0056 and
the provider in `core/plat/k46/line.c`, both from this repository; the
block generator then lists `fb_register`, and the post-link gate checks
that it is defined. The port's sources do not change: `hat_cm_fb` and
`hat_cm_fb_add` are globals of `hat040.s` already, and the provider
reads the table as two `{lo, hi}` pairs. If the port changes that
layout or the number of slots, the provider changes with it.

**k30.** The 68030 has no such class: its page descriptors have a
cache-inhibit bit only, a device page is never cached, and no store
waits in a buffer. There is no `fb_register` on k30 and no k30 minor 6.

**One source for both lines.** The kit's `<sys/amixddi.h>` (with the
line's `<sys/ddiline.h>`) gives `DDI_FB_REGISTER_DECL;` once at file
scope and `DDI_FB_REGISTER(pa, len)`. On k46 the reference is weak
(C3-2 §2): the module keeps the minor its other names give it, loads on
a kernel before 1.6, and there the call gives `ENOSYS`. On k30 it is
`ENOSYS` with no reference. A driver treats `ENOSYS` as "nothing to do"
and any other refusal as one console line. The VA2000 module calls it
from its `_load`, in the module wrapper file, once `va2000init` has
found the first board (version 14), not in `va2000_map_regs` where the
static form calls `hat_cm_fb_add`: that routine is also reached from
open for a second board found late, where the call would always get
`EINVAL`. The window is the board's base + 0x10000 to the end of its
aperture; the register page below it stays serialised. A second board
keeps the default class in the module form, which leaves the second
slot free. z3660rtg calls it where it calls `hat_cm_fb_add` under
`-DZZ9K_FB_NC` (the framebuffer window, `fb_phys` and `fb_size`).

## 6. Settled at agreement (2026-10-26)

- §1's rules as written, for every driver turned into a module.
- **`hat_cm_fb_add` stays out of the stage-3 z3660rtg module.** The module
  maps its windows without it and builds without `-DZZ9K_FB_NC` (§5).
  Version 13 gives a module the class through `fb_register` instead
  (§5).
- **monsw's source location** (2026-10-26): amix-modules. `<sys/monsw.h>`, which
  z3660rtg's module build includes on both lines, ships with the ABI kit
  (`include/sys/monsw.h`): from the port's copy (version 2) today, and
  from amix-modules once monsw moves there. A module author builds
  against the kit alone.
- **z3660rtg is one module per line with a run-time probe for both
  targets** (ZZ9000 and Z3660): one name, one major.
- **The INT6 path's second half** (§1.3), the poll tick or a level-2
  handler raised through PORTS, is M-INT1's to decide on metal. Polled
  stays the default, and the contract keeps both forms.
- **`unload=never` for z3660eth and monsw.** The allowed-unload test
  uses z3660rtg.
