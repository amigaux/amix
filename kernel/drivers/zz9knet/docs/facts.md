# The ZZ9000's ethernet, as the driver relies on it

What the driver assumes about the card, each with where it was read. The
sources were read for facts only (see NOTICE); no code was copied. "Firmware"
is MNT's ZZ9000 firmware (ZZ9000OS) as published on 2026-11-28; "the maker's
driver" is MNT's ZZ9000Net.device of the same date; "NetBSD" is
sys/arch/amiga/dev/zz9k_if.c; "the emulator" is Amiberry's ZZ9000 emulation
in this workspace's fork. **None of it has been checked on a real card.**
Tags: ✅ stated by the named source's code; 🟡 follows from reading it, not
observed.

## F1. Identity and layout ✅

AutoConfig manufacturer 0x6d6e (28014), product 3 for the Zorro II form and 4
for the Zorro III form (the emulator's board table, NetBSD). Everything the
ethernet uses lies in the board's first 64 KiB: registers at 0x0000–0x00FF,
the frame shown at 0x2000–0x5FFF, the boot ROM at 0x6000–0x7FFF, the frame to
send at 0x8000–0x9FFF, USB storage from 0xA000; card memory from 0x10000
(firmware address decode and memory map). The same offsets on both forms (the
maker's driver).

## F2. Registers ✅

16 bits wide (firmware register list, the maker's driver, NetBSD):

| Offset | Write | Read |
|---|---|---|
| 0x04 CONFIG | bit 3 set: acknowledge (bit 4 ethernet, bit 5 audio, bit 6 vblank); bit 3 clear and bit 7 clear: bit 0 is the ethernet interrupt enable, and 0 also clears a pending one; bit 7 set: the vblank enable only | bit 0 ethernet pending, bit 1 audio |
| 0x80 ETH_TX | the frame's length: the card sends the TX window | the send result, 0 = sent |
| 0x82 ETH_RX | any value: release the frame shown | |
| 0x84, 0x86, 0x88 MAC | the station address, two bytes each; a write to 0x88 applies it | the station address |
| 0xC0 | | firmware version, major and minor |

0x8C, 0x8E, 0xE8 and 0xEA are unused in the firmware (the emulator answers
them; the driver does not use them).

## F3. Transmit ✅ / 🟡

Copy the bare frame to 0x8000 and write its length to 0x80; a read of 0x80
gives the result, 0 when sent (firmware, the maker's driver, NetBSD). The
firmware sends inside the register write (🟡: from its handler calling the
send routine; the time the bus cycle is held on a card is not measured).

## F4. Receive: one frame at a time ✅

The card shows one frame at 0x2000: a 16-bit length, a 16-bit serial, then
the frame. Any write to 0x82 releases it and shows the next. There is no
cursor register and no view of the other frames held (firmware, the maker's
driver, NetBSD).

## F5. The serial ✅

The serial counts every frame the card received, dropped ones too, so gaps
are normal; it wraps at 65536. Whether a frame is new is the driver's
comparison with the serial it took last (firmware receive interrupt; the
maker's driver and NetBSD both compare for equality only).

## F6. The backlog ✅

The firmware holds 32 frames; when full, a new frame is dropped and the held
ones stay (firmware FRAME_MAX_BACKLOG and receive routine).

## F7. The window after the backlog empties 🟡

When the last frame held is released, the firmware returns to its first slot
and does not clear it: the window shows that slot's earlier frame again, with
its older serial. A driver that only tests "differs from the last serial"
takes it twice. This driver takes a frame only when its serial is 1–32767
ahead of the last one taken. Not observed on a card.

## F8. Interrupts ✅ / 🟡

The default line is INT6 (EXTER); the card can be set up to raise INT2 (PORTS)
instead (🟡: the maker's driver picks its interrupt chain from ENV:ZZ9K_INT2
and the emulator from zz9000_int2; how a card is set to INT2 is not in the
firmware's register file). The firmware raises the ethernet interrupt again on
every pass of its main loop while it holds a frame and the enable is on
(firmware main loop). Nobody but the card's driver acknowledges it: on INT6 an
unacknowledged one keeps the line asserted.

## F9. The station address ✅

Every card starts with the same address, 68:82:F2:00:01:00 (firmware). Two
ZZ9000s on one network collide unless one is changed. The maker's driver
writes the first two words twice each before the last (no reason given); this
driver does the same.

## F10. No link state ✅

The firmware sets the PHY up at start and offers no register for the link or
its speed (firmware; NetBSD reads none either).

## F11. The emulator ✅

Amiberry emulates the card's ethernet with backends `slirp` (the default),
`slirp_inbound`, a host tap or bridge by interface name, and pcap when built
(`zz9000_net=`, `zz9000_int2=`). It differs from the firmware in ways a test
must allow for: an empty window reads zero (F7 cannot happen there); serials
number queued frames only, starting at 2 (F5's gaps do not happen); its queue
holds 128 frames (F6: 32); 0x82 releases only for the frame's serial or 1;
0x8C, 0x8E, 0xE8 and 0xEA answer.
