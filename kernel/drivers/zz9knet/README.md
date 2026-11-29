# kernel/drivers/zz9knet — MNT ZZ9000 ethernet for Amix

`zz9knet` drives the ethernet port of an MNT ZZ9000 card, as a Zorro II or a
Zorro III board, on both kernel lines (k30, the 68030; k46, the 68040 and
68060). It is a STREAMS DLPI ethernet provider like the system's other
ethernet drivers: the interface is `zzn0` (and `zzn1` for a second card),
configured in `/etc/inet/interfaces` and brought up by `ifup`.

**Status: tested in emulation only; a real-card result for a related driver
is reported by pete02a.** Nobody has run this driver on a ZZ9000 yet.
pete02a's own driver ran on a real Zorro III card with firmware 2.9.1 (see
[Credits](#credits)); that is a different driver, and its result is theirs,
not a test of this one. What is unproven is listed under [Tested](#tested).
Reports from real cards are welcome.

## Firmware lines

ZZ9000 cards run one of two firmware lines, and they show received frames
differently. zz9knet supports both, tells them apart at start-up and
follows each one's rules; nothing needs setting.

| Line | Versions read | How the driver knows it | Tested on |
|---|---|---|---|
| MNT | MNT Research's own firmware, main at 55948dc (reports 1.13) | anything that is not the 2.8 line | the host tests' model of it, and reading its source |
| 2.8 | BlitterStudio's 2.8.0, 2.8.1, 2.9.0, 2.9.1 | a version of 2.8 or more, or bit 0 of the capability word at 0x8A | the emulator (which behaves as 2.8), the host tests' model of 2.9.1 |

The differences are in [docs/facts.md](docs/facts.md) (F12). A firmware the
driver has not seen is taken as MNT's line, whose rules never deliver a
frame twice; the parameter `fwline` names the line if that is wrong.

## Using it

The packages are `zz9knet-k30` and `zz9knet-k46` (pkginst `zz9knet30`,
`zz9knet46`). They need kbootset 1.1.0.261128-47 or later, the first whose
registry knows character major 57. The module is boot class: it loads at
start-up when a ZZ9000 is present, beside the card's graphics driver
`z3660rtg`, and prints one line per card:

```
zzn0: ZZ9000, Zorro 3 at 0x40000000, firmware 2.9 (2.8 line), 02:66:01:00:00:03 (set by mac=), polled, link up
```

The bracket names the firmware line found; on the 2.8 line from 2.8.1 on
the line ends with the link (`link up`, `no link yet`), and a link that
comes up later is said as `zzn0: link up`.

Settings go in `/etc/conf/modreg.local.d/zz9knet`, one `param name=value` a
line, then `kbootset build` and `kbootset commit`; they take effect at the
next start. zz9knet(7) has the detail.

| Parameter | Default | Meaning |
|---|---|---|
| `intr` | `0` | `0`: polled, every clock tick. `6`: the card's INT6 (its default line). `2`: INT2, for a card set up to raise it. |
| `mac` | `card` | The first card's station address, `02:66:01:00:00:03`, or `card` to keep the card's own. |
| `mac1` | `card` | The same for the second card. |
| `fwline` | `auto` | The firmware line: `auto` tells it at start-up, `mnt` or `2.8` names it. |

**Every ZZ9000 starts with the same station address, 68:82:f2:00:01:00.**
With more than one on a network, give all but one their own with `mac=`.

## How it works

The card shows the host one received frame at a time, with a 16-bit length
and a 16-bit serial in front of it; the driver writes the frame's serial to
a register to release it, and the card shows the next. To send, the host
copies a frame into a window and writes its length; the card sends inside
that write. The card's facts, each with where it was read, are in
[docs/facts.md](docs/facts.md).

Four things in the driver come from how the card behaves:

- **The serial rule.** The card counts every frame it receives, also the
  ones it drops when its backlog is full. The driver takes a frame when its
  serial is 1–32767 ahead of the last one taken.
  - On **MNT's line**, when its 32-frame backlog empties the card shows its
    first slot's old frame again, and this rule keeps it from being
    delivered twice.
  - On the **2.8 line** the card clears a frame once it is released, so a
    frame it shows is always new. When the firmware restarts its receive
    side (after a send that took over 1 ms, or a new station address) its
    serials start again at 2, behind the last one taken. The driver then
    takes the frame shown once it has shown unchanged for two clock ticks,
    and counts on from it: no frame is lost and nothing waits a second. The
    two ticks are there because a 2.8.x card can answer with a header a few
    milliseconds old.
- **The release.** The driver releases a frame by writing its serial, which
  both lines take (the 2.8 line takes nothing else but a bare 1). It never
  writes to the release register while the window is empty.
- **The watchdog, MNT's line only.** If the card held frames while showing
  one the rule does not take, receive would stop for good: it moves on only
  after a release. The driver cannot read the card's backlog, so it
  releases when nothing new has shown for a second and the window shows an
  old frame, and when three interrupts in a row found nothing new. With
  nothing held, a release does nothing on the card. When a release moves
  the window to a frame the rule would not take, the driver takes it
  anyway: the card has just shown it. On the 2.8 line the driver never
  releases a frame it has not read, because there a release takes whatever
  is shown, also a frame that has just arrived.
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

On Zorro III the driver reads a frame's header as one longword, as the 2.8
line writes it, so the length and the serial always belong to one frame. A
2.8-line card can be asked to place frames 2 bytes later (bit 15 of the
length says so); the driver never asks, but takes such a frame if it sees
one.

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
model card in three kinds: MNT's firmware (32 slots, serials from 1 that
count drops, the old frame shown again, any write releasing, 0x8A reading
0), the 2.8 line as 2.9.1 (128 slots, a released slot cleared, serials that
count drops and skip 0 and 1, the release by serial or 1 only, the
capability word and link at 0x8A, the 2-byte offset, a receive side that
restarts on a new station address or on demand) and the emulator. Every
test runs against the MNT and the 2.8 models; a few more against the
emulator's. They cover delivery on both bus widths, the header as one
longword on Zorro III, every release by the frame's serial, no release of
an empty window (also with a frame arriving just after the driver looked),
transmit and its failure, the serial rule across gaps and the 16-bit wrap,
the old frame shown again (MNT), the 2.8 line's restart (all frames
delivered, none lost), the 2-byte offset, the link, the line's detection
and `fwline`, the watchdog (polled, and three empty interrupts), both
interrupt modes, a card on the other line, interrupts that stop, a failed
self-test or attach, `mac=` and `mac1=` with two cards, bad addresses, lack
of memory, and unload.

## Tested

In emulation only, in the workspace's Amiberry build, whose ZZ9000 emulation
offers the card's ethernet through a host tap. **The emulator behaves as the
2.8 line** (it reports firmware 2.8, clears a released frame and takes only
the frame's serial or 1 as a release), so every row below ran the driver's
2.8-line path, and the release by serial ran under the emulator's rule that
refuses anything else. **MNT's line is covered by the host tests' model of
its firmware and by reading that firmware's source only**; the two rows with
`fwline=mnt` ran the MNT path's code against the emulator (which never shows
an old frame again), not against MNT's firmware.

Each row is a released 1.1.2 system (kbootset 1.1.0.261115-46, apkg 0.3.13)
that installs zz9knet with `apkg install`, which brings kbootset
1.1.0.261128-47 as the package's floor, gives the card its own address with
`mac=`, and boots it. "ftp" is three round trips of 4 MiB from the host over
zzn0, compared by sha256; "ping" is the guest's pings of the host at 56, 1000
and 1472 bytes and a run of 20, and the host's 10 pings of the guest. Every
row's ping and ftp lost nothing, no row counted a receive or transmit error,
a serial gap, a watchdog release or a resync, and every row's status record
named the line in use: the 2.8 line, detected (MNT's in the two `fwline=mnt`
rows). The console line, where the rows' screen captures read it, said
`firmware 2.8 (2.8 line)`.

1.1.0-1, on 2026-11-29:

| Row | Line | Board | intr | What ran | Result |
|---|---|---|---|---|---|
| N1107 | k46 | Zorro III | 0 | ping, ftp | pass |
| N1108 | k46 | Zorro III | 2 | ping, ftp | pass |
| N1109 | k30 | Zorro III | 6 | ping, ftp | pass |
| N1110 | k46 | Zorro II | 0 | ping, ftp | pass |
| N1111 | k46 | Zorro II | 2 | ping, ftp | pass |
| N1112 | k30 | Zorro II | 0 | ping, ftp | pass |
| N1113 | k30 | Zorro II | 2 | ping, ftp | pass |
| N1114 | k46 | Zorro III | 6 | 30-minute soak: ftp round trips of 2 MiB back to back, the host pinging every 50 ms, a CPU-busy loop on the guest | pass: 782 rounds, 35,311 pings, none lost; 2.1 million frames, no gap |
| N1115 | k30 | Zorro II | 6 | the same soak | pass: 383 rounds, 35,521 pings, none lost; 1.07 million frames, no gap |
| N1116 | k46 | Zorro III | 2 | a card left on INT6 | pass: the driver said so, polled, ftp passed |
| N1117 | k30 | Zorro II | 6 | ten ifdown/ifup cycles under a running ping, then ping and ftp | pass |
| N1118, N1119 | k46 | Zorro III | 0 | two cards on one network, each with its own mac=, pinging each other | pass |
| N1120 | k46 | Zorro III | 6 | a Z3660 with its own ethernet (zen0) beside the ZZ9000 (zzn0): the rig's commands over zen0, ping and ftp over zzn0 | pass |
| N1121 | k30 | Zorro III | 6 | X on the same card (xstart, Xzz9000 at 1024x768, through z3660rtg) while the guest pinged the host 500 times at 1472 bytes | pass: the server still ran after |
| N1122 | k46 | Zorro III | 6 | `fwline=mnt`: the MNT path, its releases by serial under the emulator's rule | pass: no release refused, no watchdog release |
| N1123 | k30 | Zorro II | 0 | the same, polled | pass |
| N1124 | k46 | Zorro III | 6 | the upgrade: 1.0.0-1 installed and running, then `apkg upgrade zz9knet-k46`, one power cycle, then ping and ftp | pass: 1.1.0-1 came up by itself, the local parameters kept |
| N1125 | k30 | Zorro II | 6 | the same upgrade on k30 | pass |
| N1126, N1127 | k30 | Zorro II | 6 | the soak again, 1.1.0-1 (N1126) and 1.0.0-1 (N1127) side by side under one host load | pass: 492 and 499 rounds, 35,445 and 35,438 pings, none lost; 1.0.0-1 counted 42 serials skipped, 1.1.0-1 none |

N1115 ran while the host carried about ten other emulators; the side-by-side
pair shows the k30 soak's rate is the same for 1.1.0-1 and 1.0.0-1.

The 1.0.0-1 rows of 2026-11-28 (N1087–N1104) ran the same list; the ftp
rates of 1.1.0-1 match theirs. Their two soaks counted 62 and 44 serials
"skipped" where the emulator skips 0 and 1 at each wrap; 1.1.0-1 knows the
2.8 line does that and counts none.

**Unproven without a real card, on both lines:**

- the real card's timing: how long the bus is held while the card sends, how
  soon it interrupts after a frame arrives, and how often it raises again;
- frame copies by longwords on Zorro III (pete02a's driver used words only);
- whether the card needs the station address's first words written twice
  (the maker's driver does it; so does this one);
- how a card is set up to raise INT2, and `intr=2` on one;
- the real Zorro III window: its size and where AutoConfig places it;
- the non-cacheable mapping on a real 68040 or 68060 with the card.

**On MNT's line** (host model and source only): that a real card reads 0 at
0x8A and is detected as MNT's; the old frame shown again after the backlog
empties, the serial counting dropped frames, the 32-frame backlog and the
watchdog's release; that any value written releases.

**On the 2.8 line:** the receive-side restart and the two-tick resync (host
model only; the emulator never restarts); a 2.8.x card's stale header
against the two-tick wait; the link bit and the capability word (the
emulator has neither, so it is detected by its version alone); the 2-byte
frame offset (host model only); 2.8.0, 2.8.1 and 2.9.0 each, read but not
modelled apart. The release by serial on a real 2.9.1 card is reported by
pete02a for their driver.

## Credits

The 2.8 line's corrections in 1.1.0-1 come from the work of **pete02a**
(github.com/pete02a/amix-zz9000-lan-preview, MIT), a fellow developer whose
own ZZ9000 ethernet driver for Amix and its results on a real card (a Zorro
III ZZ9000 with firmware 2.9.1) showed where this driver's facts, read from
MNT's firmware, did not hold for the firmware most cards now run.

- **Their findings:** the card wants the frame's serial as the release; the
  send result is in the high byte on real firmware; the register at 0x8A
  (capabilities and link) and the 2-byte frame offset exist; 16-bit access,
  the release by serial and plain sending work on a real Zorro III card with
  2.9.1 (their test, not ours).
- **Ours:** checking each point in the firmware's source, per release;
  telling the two lines apart; the resync after a restart; keeping MNT's
  line working; the code, the host models and the emulator rows. No code
  was taken from their driver.

## Licence

MIT, see [LICENSE](LICENSE). Written for this repository from its own xsurf
and z3660eth drivers; the card's facts were read from MNT's firmware and
AmigaOS driver, BlitterStudio's 2.8-line firmware, pete02a's driver, NetBSD's
driver and the emulator, for facts only. See [NOTICE](NOTICE).
