# kernel/drivers/bigmighd — the BigMig bigmigHD disk board for Amix

`bigmighd` drives the bigmigHD board of BigMig, a MiSTer FPGA core (DE10-Nano)
that pairs the Minimig Amiga chipset with an Emu68 68040/68060 on the board's
ARM. bigmigHD is how BigMig gives the Amiga its disks: the `.hdf` disk images
and the CD images the MiSTer's menu (the Main) has mounted. The board is a
Zorro III AutoConfig board, manufacturer `0x626D`, product `0x01`; under
AmigaOS `bigmigHD.device` drives it, and this module is its twin for Amix: the
same board, the same protocol, the same unit numbers.

It is a **root-class** module (kernel/dlm C4-1, C4-2): the core's root pass
loads it before the root is mounted, so the root can be a bigmigHD disk. k46
only: BigMig's CPU is a 68040 or 68060, and the driver maps the board with
`dev_kvmap`.

**Status: run on the board, not in an emulator.** No emulator has a bigmigHD
board. What ran, and where, is under [Tested](#tested).

## Units

| sd unit | bigmigHD unit | What | Name (the board alone, card 0) |
|---|---|---|---|
| 0–3 | 0–3 | the menu's Disk 0–3 (`.hdf`), 512-byte sectors | `c0d0` … `c3d0` |
| 4–7 | 4–7 | the four CD drives, 2048-byte blocks, read-only | `c4d0` … `c7d0` |

A root on bigmigHD unit `U` is named by the root record

    root sd id=626d0100 base=00000000 unit=U slice=1

With base 0 RTH1 matches the card by its id, wherever Kickstart placed the
board. A CD image should mount with cdfs as on any other controller,
`mount -F cdfs -r 0,4 /cdrom` (host test only, see [Tested](#tested)).

## Using it

The package is `bigmighd-k46` (pkginst `bmhd46`). The module has no
parameters and no device nodes of its own (sd owns the disk nodes). It loads
only when the board is present and prints one line per disk it finds.

**A disk moved to BigMig.** A disk installed on another controller (an image
written for IDE, say) carries a root record that names that controller. Before
the move, with `bigmighd-k46` installed, name the new one as C2-4 §6 says:

```sh
kbootset build --bootdev zorro:626d:01 --rootdev zorro:626d:01 \
	--root "sd id=626d0100 base=00000000 unit=0 slice=1"
kbootset commit
```

(unit 0: the disk will be the menu's Disk 0). This path has not been run;
the BigMig project's test disks were made host-side instead, by this
repository's kbootset (`-R <root> media --disk`, with the root record above)
over the published image's boot store, slice 3.

## How it works

The protocol is `bigmigHD.device`'s: a 116-byte big-endian command block in
memory, its physical address written as one longword to the board's second
megabyte (the write traps into the Emu68 firmware: "the doorbell"), then the
same address read until it stops answering `0xFFFF`. One command at a time, no
interrupt (the board has none), so `root_defer` is not called and the driver
polls.

- `_load` finds the board with AutoConfig, maps its doorbell, asks the host
  what is attached (IDENTIFY) and registers the board with sd, rank class
  `zorro`.
- sd hands it SCSI requests. Block READ and WRITE become one bigmigHD command
  each; INQUIRY, READ CAPACITY, MODE SENSE, REQUEST SENSE and TEST UNIT READY
  are answered in the driver, as `z3660scsi` answers them.
- **Addresses.** The firmware reads the command block and the data buffer by
  the guest's address, through whatever guest MMU mapping is live. So the
  driver hands it only addresses where Amix's virtual address equals the
  physical one (below 1 GiB, which k46 maps one to one through DTT0), and
  reads one byte of every page first so that the firmware's own access finds
  the translation. A buffer outside the board's windows (BigMig's Zorro II fast
  RAM, and its CPU-local RAM at `0x08000000`-`0x0FFFFFFF`), or not 64-byte
  aligned, goes through a 32 KiB bounce buffer from `dma_alloc`.
- No 68040/68060 data-cache maintenance: Emu68 has no 68k data cache, and the
  firmware does the ARM-side cache work for every transfer.
- **A host that stops answering** (about 8 s of polls) stops all disk I/O for
  the rest of the boot, on purpose: the host may still write into a buffer that
  would otherwise be reused.

## Layout

| Path | Content |
|---|---|
| `src/bmhd_proto.h` | the protocol by byte offset (`BMHD` v1, 116 bytes, big-endian), units, commands, errors, the window list |
| `src/bmhd_core.c` | portable: command encoding, IDENTIFY decoding, SCSI request planning, the answers given in the driver |
| `src/bigmighd.c` | the Amix side: `_load`, the doorbell, direct or bounced transfers, sd's queue function, completion |
| `module/` | the module build (`Makefile`, `Master`, `VERSION`) |
| `pkg/` | the package recipe: `pin.sh`, `pkginfo.k46`, `prototype`, `modreg`, `build.sh` |

## Building

```sh
make -C module            # k46, with the dlm ABI kit (DLM=, or KIT_k46=)
```

The host test of `bmhd_core.c` (with negative controls) checks it against
`bigmigHD.device`'s own header, so it lives in the BigMig project's
repository, not here.

## Tested

On BigMig on a DE10-Nano (Emu68-A9 firmware 0.9.390.9 to 0.9.392.1, 68040
and 68060 modes, the guest MMU on), as a member of a boot store composed with
this repository's kbootset over amigaux's published 1.1.4 k46 IDE image
(`amix-1.1.4-k46-ide-2g`): the root on bigmigHD unit 0, the first boot's
dialog to a login, the X server on BigMig's emulated ZZ9000, `cc` and
`ls -lR`.

| What | Result |
|---|---|
| `dd` of the raw disk, 1154 × 2 KiB | 2.2–2.5 s (firmware 0.9.390.9 on; 24.7 s on the first firmware) |
| `dd` of the raw disk, 37 × 64 KiB | 0.8 s |
| `kbootset status` | 0:40 |
| first boot, the dialog to the login | about 3 min |
| data read back | the same `sum` as on the host, every run |

The same module object ran in every row: bigmighd 0.1.1, sha256 `db1dc3fd…`.
This directory has 0.1.2, the same code with its comments and licence lines
changed and its version string moved (so its object has a new sha256).
Not tested on the board: cdfs on a CD unit (only the BigMig project's host
test, amix-cdfs's core reading an ISO through `bmhd_core.c`), two bigmigHD
boards (BigMig has one), a root on a CD unit.

## Licence

Dual-licensed: **MPL-2.0 OR MIT**, at your option; [LICENSE](LICENSE) holds
both texts and each file carries `SPDX-License-Identifier: MPL-2.0 OR MIT`. The SCSI answers follow this repository's `z3660scsi`
(MIT), written again here; see [NOTICE](NOTICE).
