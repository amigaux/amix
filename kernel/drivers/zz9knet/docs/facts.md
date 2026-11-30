# The ZZ9000's ethernet, as the driver relies on it

What the driver assumes about the card, each with where it was read. The
sources were read for facts only (see NOTICE); no code was copied.

| Short name | Source |
|---|---|
| MNT firmware | MNT Research's ZZ9000 firmware (ZZ9000OS), source.mnt.re amiga/zz9000-firmware main at 55948dc (2026-10-05); it reports version 1.13 |
| 2.8 line | BlitterStudio's zz9000-firmware, tags v2.8.0 (672d096) to v2.9.1 (ffaf221), each read; "2.9.1" alone means that tag |
| the maker's driver | MNT's ZZ9000Net.device, as published on 2026-11-28 |
| NetBSD | sys/arch/amiga/dev/zz9k_if.c |
| the emulator | Amiberry's ZZ9000 emulation, this workspace's fork at 7fa1772 |
| pete02a's driver | the ZZ9000 ethernet driver for Amix by the GitHub user pete02a, github.com/pete02a/amix-zz9000-lan-preview at 295960de (MIT), with the real-card results its README reports |

**None of it has been checked on a real card by this project.** pete02a
reports a related driver working on a real Zorro III ZZ9000 with firmware
2.9.1 (F17); that is their result, not a test of this driver.
Tags: ✅ stated by the named source's code; 🟡 follows from reading it, not
observed.

## F1. Identity and layout ✅

AutoConfig manufacturer 0x6d6e (28014), product 3 for the Zorro II form and 4
for the Zorro III form (the emulator's board table, NetBSD). Everything the
ethernet uses lies in the board's first 64 KiB: registers at 0x0000–0x00FF,
the frame shown at 0x2000–0x5FFF, the boot ROM at 0x6000–0x7FFF, the frame to
send at 0x8000–0x9FFF, USB storage from 0xA000; card memory from 0x10000
(firmware address decode and memory map). The same offsets on both forms (the
maker's driver) and on both firmware lines.

## F2. Registers ✅

16 bits wide (firmware register list, the maker's driver, NetBSD). Both
firmware lines answer a register read with the aligned longword at the
address and give the 68k the half it asked for, so 0x82, 0x86, 0x8A and 0x8E
read as the low halves of 0x80, 0x84, 0x88 and 0x8C (MNT firmware and 2.8
line, register read path).

| Offset | Write | Read |
|---|---|---|
| 0x04 CONFIG | bit 3 set: acknowledge (bit 4 ethernet, bit 5 audio, bit 6 vblank); bit 3 clear and bit 7 clear: bit 0 is the ethernet interrupt enable, and 0 also clears a pending one; bit 7 set: the vblank enable only | bit 0 ethernet pending, bit 1 audio |
| 0x80 ETH_TX | the frame's length: the card sends the TX window | the send result, 0 = sent |
| 0x82 ETH_RX | release the frame shown (F4) | |
| 0x84, 0x86, 0x88 MAC | the station address, two bytes each; a write to 0x88 applies it | the station address |
| 0x8A | MNT firmware: unused, reads 0 (the low half of 0x88's longword); 2.8 line: ETH_CONFIG (F13) | |
| 0xC0 | | firmware version, major and minor |

0x8C and 0x8E are unused in MNT's firmware; the 2.8 line answers them with
its receive status and counts, and the emulator answers them too. The
driver does not use them. (The 2.8 line's 0x8A, 0x8C and 0x8E were pointed
out by pete02a's driver, which reads them; checked in the 2.8 line's
source.)

## F3. Transmit ✅ / 🟡

Copy the bare frame to 0x8000 and write its length to 0x80; a read of 0x80
gives the result, 0 when sent (firmware, the maker's driver, NetBSD). The
firmware sends inside the register write (🟡: from its handler calling the
send routine; the time the bus cycle is held on a card is not measured).
Both firmware lines put the result in the high byte of the word read
(their own "FIXME"), and the emulator in the low byte; 0 reads 0 either
way, and the driver tests for 0 only. (The two layouts were pointed out by
pete02a's driver, which decodes both.) The 2.8 line's results are 0 sent,
1 not ready, 2 and 3 buffer errors, 4 a timeout; a send that takes over
1 ms also restarts its receive side (F14).

## F4. Receive: one frame at a time ✅

The card shows one frame at 0x2000: a 16-bit length, a 16-bit serial, then
the frame. A write to 0x82 releases it and shows the next. There is no
cursor register and no view of the other frames held (firmware, the maker's
driver, NetBSD).

- **MNT firmware:** any value written releases.
- **2.8 line:** the value must be the serial of the frame shown; 1 is taken
  as an unchecked "release whatever is shown" kept for older drivers; 0 and
  any other value are refused and release nothing. (That a real card on
  2.9.1 wants the serial was shown by pete02a's driver, which releases with
  the serial it read; checked in the 2.8 line's source.)
- **The emulator:** the serial or 1, as the 2.8 line.

This driver writes the serial of the frame it read, which all three take.

## F5. The serial ✅

The serial counts every frame the card received, dropped ones too, so gaps
are normal; it wraps at 65536. Whether a frame is new is the driver's
comparison with the serial it took last (firmware receive interrupt; the
maker's driver and NetBSD both compare for equality only).

- **MNT firmware:** from 1, through 0 at the wrap.
- **2.8 line:** never 0 or 1: from 2, and 65535 is followed by 2. It starts
  at 2 again after a receive-side restart (F14).
- **The emulator:** from 2, skipping 0 and 1 at the wrap; serials for
  queued frames only, so no gaps.

## F6. The backlog ✅

When the backlog is full a new frame is dropped (its serial still counted)
and the held ones stay.

- **MNT firmware:** 32 frames (FRAME_MAX_BACKLOG).
- **2.8 line:** 128 frames (2.9.1 also: 64 receive descriptors, and pause
  frames sent from 120 held).
- **The emulator:** 128 frames.

## F7. The window after the backlog empties ✅ / 🟡

- **MNT firmware** 🟡: when the last frame held is released, the firmware
  returns to its first slot and does not clear it: the window shows that
  slot's earlier frame again, with its older serial. A driver that only
  tests "differs from the last serial" takes it twice. This driver takes a
  frame only when its serial is 1–32767 ahead of the last one taken. Not
  observed on a card.
- **2.8 line** ✅: a released slot is cleared, and so is the next one when
  the backlog empties: an empty window reads an all-zero header, and a
  frame shown is always one not yet released.
- **The emulator** ✅: an empty window reads zero.

## F8. Interrupts ✅ / 🟡

The default line is INT6 (EXTER); the card can be set up to raise INT2 (PORTS)
instead (🟡: the maker's driver picks its interrupt chain from ENV:ZZ9K_INT2
and the emulator from zz9000_int2; how a card is set to INT2 is not in the
firmware's register file). The firmware raises the ethernet interrupt again
while it holds a frame and the enable is on: MNT's on every pass of its main
loop, 2.9.x at most every 0.5 ms and only while the line is not already
pending (firmware main loop). Nobody but the card's driver acknowledges it:
on INT6 an unacknowledged one keeps the line asserted. CONFIG behaves the
same on both lines.

## F9. The station address ✅

Every card starts with the same address, 68:82:F2:00:01:00 (firmware). Two
ZZ9000s on one network collide unless one is changed. The maker's driver
writes the first two words twice each before the last (no reason given); this
driver does the same. On the 2.8 line the write to 0x88 also restarts the
receive side (F14); this driver writes it only at load, before receive
starts.

## F10. Link state ✅

- **MNT firmware:** none; it sets the PHY up at start and offers no register
  for the link or its speed (NetBSD reads none either).
- **2.8 line:** from 2.8.1, 0x8A bit 8 once auto-negotiation has completed
  and the controller runs; it is not cleared when a cable is pulled later
  (F13). 2.8.0 has no link bit.

## F11. The emulator ✅

Amiberry emulates the card's ethernet with backends `slirp` (the default),
`slirp_inbound`, a host tap or bridge by interface name, and pcap when built
(`zz9000_net=`, `zz9000_int2=`). It reports firmware 2.8 and behaves as the
2.8 line in the window (F7), the release (F4), the backlog (F6) and the
serials from 2 (F5), but numbers queued frames only, has no 0x8A
capability word (0x8A reads back what was last written there, 0 when
nothing was), no link and no receive-side restart. So rows in the emulator
exercise this driver's 2.8-line path; its MNT path is covered by the host
tests' model of MNT's firmware and by reading that firmware only.

## F12. The two firmware lines, and how the driver tells them ✅ / 🟡

| | MNT firmware (1.13) | 2.8 line (2.8.0–2.9.1) |
|---|---|---|
| version at 0xC0 | 1.13 | 2.8, 2.9 |
| 0x8A | reads 0 | capability word, bit 0 always set |
| backlog | 32 | 128 |
| empty window | an older frame shown again | all zero |
| 0x82 | any value releases | the serial (or 1) releases |
| serials | from 1, through 0 | from 2, never 0 or 1, from 2 after a restart |
| link | none | 0x8A bit 8 (2.8.1 on) |

The driver takes the 2.8 line's rules when the version reads 2.8 or more
or the capability word's bit 0 is set, else MNT's (✅ for the versions read:
MNT's 1.13 does neither; every 2.8-line tag does both; the emulator reports
2.8). 🟡 for firmware not read: BlitterStudio releases before 2.8.0, and
MNT releases other than main at 55948dc; for those MNT's rules are the safe
choice (they never take a frame twice), and the module parameter `fwline`
names the line.

## F13. The 2.8 line's 0x8A, ETH_CONFIG ✅

Read: bit 0 multicast hash, bit 1 link state (from 2.8.1), bit 2 receive
offset (from 2.9.0), bit 8 link ready (from 2.8.1; set once
auto-negotiation has completed and the controller runs, never cleared
again). Write: multicast hash commands, and 0x1000 | on for the receive
offset (F16). (Pointed out by pete02a's driver; checked in the 2.8 line's
source.)

## F14. The 2.8 line restarts its receive side ✅

Backlog cleared and the serial back to 0, so the next frame is 2, on: a
write to 0x88 (a new station address), a synchronous send that takes over
1 ms (2.8.0 on), a stall of the asynchronous send (2.9.0 on) and a change
of the receive offset (2.9.0 on). A driver that took frames by "1..32767
ahead" alone would call every frame after a restart old. This driver takes
a frame the rule does not take once the same header has shown for two clock
ticks (only on the 2.8 line, whose window never shows a released frame),
and counts from it. Not observed on a card; the host tests model it.

## F15. The 2.8.x stale header ✅ / 🟡

Up to 2.8.x the 68k's read of the window could be answered from the card's
L2 cache with a header 0.1–4 ms old, so an interrupt-driven driver could
see an interrupt for a frame not yet there; 2.9.0 invalidates the cache
(2.9.0's own note). 🟡: so a header may also show briefly as it was before
a release; the two-tick wait (F14) is longer than that.

## F16. The 2.8 line's receive offset ✅

From 2.9.0 a driver may ask (0x8A, 0x1000 | 1) for frames 2 bytes further
into the slot; such frames carry bit 15 in their length word. It is off
after every Amiga reset and this driver never turns it on, but a length
with bit 15 on the 2.8 line is taken as the frame at 0x2006. (Pointed out
by pete02a's driver, which honours the bit; checked in the 2.8 line's
source.) Since 2.8.0 the header is written as one aligned 32-bit store, so
a longword read of it is of one frame; this driver reads it so on Zorro
III.

## F17. A real-card result, reported by pete02a 🟡

pete02a's README reports their driver (a different driver, derived from
another fork of this project's z3660eth) running on a real ZZ9000 in an
A3000 with a 68040, Zorro III, firmware 2.9.1, Amix 1.1.2 on the 68040
line, polled: 16-bit register and window access, the release with the
serial, and the synchronous send worked. The README says these are earlier
results, not a run of the published tree, and gives no logs. It also
reports the Zorro II form tested on real hardware. Nothing about
interrupts, 32-bit access, the 68030 line or MNT's firmware. This project
has not reproduced it.
