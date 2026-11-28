# kernel/drivers/zz9knet — MNT ZZ9000 ethernet for Amix

`zz9knet` drives the ethernet port of an MNT ZZ9000 card, as a Zorro II or a
Zorro III board, on both kernel lines (k30, the 68030; k46, the 68040 and
68060). It is a STREAMS DLPI ethernet provider like the system's other
ethernet drivers: the interface is `zzn0` (and `zzn1` for a second card),
configured in `/etc/inet/interfaces` and brought up by `ifup`.

**Status: tested in emulation only, never on a real card.** Nobody has run
it on a ZZ9000 yet. What that leaves unproven is listed under
[Tested](#tested). Reports from real cards are welcome.

## Using it

The packages are `zz9knet-k30` and `zz9knet-k46` (pkginst `zz9knet30`,
`zz9knet46`). They need kbootset 1.1.0.261128-47 or later, the first whose
registry knows character major 57. The module is boot class: it loads at
start-up when a ZZ9000 is present, beside the card's graphics driver
`z3660rtg`, and prints one line per card:

```
zzn0: ZZ9000, Zorro 3 at 0x40000000, firmware 2.8, 02:66:01:00:00:03 (set by mac=), polled
```

Settings go in `/etc/conf/modreg.local.d/zz9knet`, one `param name=value` a
line, then `kbootset build` and `kbootset commit`; they take effect at the
next start. zz9knet(7) has the detail.

| Parameter | Default | Meaning |
|---|---|---|
| `intr` | `0` | `0`: polled, every clock tick. `6`: the card's INT6 (its default line). `2`: INT2, for a card set up to raise it. |
| `mac` | `card` | The first card's station address, `02:66:01:00:00:03`, or `card` to keep the card's own. |
| `mac1` | `card` | The same for the second card. |

**Every ZZ9000 starts with the same station address, 68:82:f2:00:01:00.**
With more than one on a network, give all but one their own with `mac=`.

## How it works

The card shows the host one received frame at a time, with a 16-bit length
and a 16-bit serial in front of it; a write to a register releases it and
shows the next. To send, the host copies a frame into a window and writes its
length; the card sends inside that write. The card's facts, each with where
it was read, are in [docs/facts.md](docs/facts.md).

Three things in the driver come from how the card behaves:

- **The serial rule.** The card counts every frame it receives, also the
  ones it drops when its 32-frame backlog is full, and when its backlog
  empties it shows its first slot's old frame again. So the driver takes a
  frame only when its serial is 1–32767 ahead of the last one taken. A frame
  shown again is never delivered twice.
- **The watchdog.** If the card held frames while showing one the rule does
  not take, receive would stop for good: it moves on only after a release.
  The driver cannot read the card's backlog, so it releases when nothing new
  has shown for a second and the window is not empty, and when three
  interrupts in a row found nothing new. With nothing held, a release does
  nothing on the card. When a release moves the window to a frame the rule
  would not take, the driver takes it anyway: the card has just shown it.
- **Interrupts.** No `spl` masks level 6 in these kernels, so with `intr=6`
  the level-6 handler only turns the card's interrupt off (which also clears
  it), notes the work and raises level 2 from software; the frames are taken
  at level 2, and the interrupt goes back on. With `intr=2` the level-2
  handler does it all. In both modes a handler also sits on the other line: a
  card that raises the line it was not said to use would otherwise keep that
  line asserted with nobody acknowledging it. The driver then turns the
  card's interrupt off, polls and says so. A start-up self-test checks the
  handlers by raising the line from software (the card itself interrupts only
  while it holds a frame); after that, a frame that waits three ticks with no
  interrupt puts the board back to polling.

Polled mode is the default because it needs nothing from the card's set-up
and costs one register read per tick when idle.

## Layout

| Path | Content |
|---|---|
| `src/zz9knet.c` | STREAMS/DLPI, the interrupt handlers and self-tests, the tick, the module's entry points |
| `src/zk_board.c` | the card: finding and mapping it, its registers, receive (the serial rule, the watchdog), transmit |
| `src/zz9knet.h`, `src/zzk.h`, `src/zz9knetuser.h` | the driver's definitions, the kernel interfaces it uses, the status record |
| `module/` | the module build (`Makefile`, `Master`, `VERSION`) and the host tests (`host/`) |
| `pkg/` | the package recipe: `pin.sh`, `pkginfo.k30`, `pkginfo.k46`, `prototype`, `modreg`, `zz9knet.whatis`, `build.sh` |
| `link.d/zz9knet` | the entry ifup reads |
| `man/zz9knet.7` | the page |
| `docs/facts.md` | the card's behaviour, with sources |

## Building and testing

```sh
make -C module            # both lines, with the dlm ABI kit (DLM=, or KIT_k30= / KIT_k46=)
make -C module test       # the host tests (any host cc)
```

The module maps the first 64 KiB of the board as each line maps a board
window: on k46 non-cacheable through `dev_kvmap`; on k30 the identity below
1 GiB (Zorro II) and `sptalloc` above it (Zorro III). Frames move by
longwords on Zorro III and by words on Zorro II. The card never writes into
Amiga memory, so nothing needs a bounce buffer.

The host tests build the driver's own sources against a model kernel and a
model card in two flavours: the firmware's behaviour (32 slots, serials that
count drops, the old frame shown again, any write releasing) and the
emulator's (an empty window that reads zero, serials for queued frames
only, a 128-frame queue). They cover delivery on both bus widths, transmit
and its failure, the serial rule across gaps and the 16-bit wrap, the frame
shown again after the backlog empties, the watchdog (polled, and three empty
interrupts), both interrupt modes, a card on the other line, interrupts that
stop, a failed self-test or attach, `mac=` and `mac1=` with two cards, bad
addresses, lack of memory, and unload.

## Tested

In emulation only, in the workspace's Amiberry build, whose ZZ9000 emulation
offers the card's ethernet through a host tap. The emulation rows are still
to run; their results will be listed here.

**Unproven without a real card:**

- the real card's timing: how long the bus is held while the card sends, how
  soon it interrupts after a frame arrives, and how often it raises again;
- the old frame shown again after the backlog empties, the serial counting
  dropped frames and the 32-frame backlog: the emulator does none of these,
  so they are covered by the host tests only;
- whether the card needs the station address's first words written twice
  (the maker's driver does it; so does this one);
- how a card is set up to raise INT2, and `intr=2` on one;
- the real Zorro III window: its size and where AutoConfig places it;
- the non-cacheable mapping on a real 68040 or 68060 with the card;
- link negotiation, which no register shows.

## Licence

MIT, see [LICENSE](LICENSE). Written for this repository from its own xsurf
and z3660eth drivers; the card's facts were read from the maker's firmware
and AmigaOS driver, NetBSD's driver and the emulator, for facts only. See
[NOTICE](NOTICE).
