# kernel/drivers/mistershare — the MiSTer Share for Amix, read-only

`mistershare` is a filesystem module for the MiSTer Share on BigMig, a MiSTer
FPGA core (DE10-Nano) that pairs the Minimig Amiga chipset with an Emu68
68040/68060. The Share is a folder on the MiSTer's own storage that its menu
program (the Main) exports to the Amiga through a window at `0xDD4000`;
AmigaOS sees it as `SHARE:`. This module lets Amix read it:

```sh
mkdir -p /mnt/share
mount -F mshare -r share /mnt/share       # the spec is free text: the Share has no device
ls -la /mnt/share
umount /mnt/share
```

The filesystem type is `mshare` (`mount(1M)` takes at most 8 characters). It
is **read-only**: every write is refused with EROFS. Directories, regular
files, sizes, modification times and `statvfs` come from the Main; every node
shows the owner `uid=` / `gid=` (default 0). k46 only.

The mount helper `/usr/lib/fs/mshare/mount`, which `mount(1M)` execs for
`-F mshare`, is the userland package `mshare` (`userland/packages/mshare`).

**Status: its code ran on the board as a root-class module; this
demand-class build has not.** See [Tested](#tested).

## Using it

The package is `mistershare-k46` (pkginst `mshare46`), with the userland
package `mshare` for the helper. Demand class (C4-6): it loads at the first
`mount -F mshare`, on a module kernel of kabi minor 4 or later, and is never
unloaded. Settings go in `/etc/conf/modreg.local.d/mistershare`:

| Parameter | Default | Meaning |
|---|---|---|
| `uid` | `0` | the owner every node shows |
| `gid` | `0` | the group every node shows |
| `probe` | `0` | `1`: at load, print the Main's answer, the Share root's first entries and the md5 of `mistershare-probe.bin` there (a bring-up aid); bounded to about 1 s when no Main answers, about 4 s at most |

## How it works

The Main serves the Share through a request/response window: the module
writes a request packet into the window, raises a flag, and polls until the
Main has answered, one access per word. One request is in flight at a time;
it is polled 4000 times, then once a clock tick, and a Main that has not
answered after 1500 ticks (30 s at 50 Hz) fails the call with EIO. The
load-time probe never sleeps: it is bounded by window accesses (about 1 s with
no Main, about 4 s at most), and open bus is recognised at once by reading
back the request id. Before anything touches the window, `_load` reads one
byte of it with `bprobe`; a bus error there refuses every mount. The
packets are those of the MiSTer Main's shared-folder protocol (the layout
MiSTer's Minimig core uses for its shared folder), as BigMig's Main serves
them. `src/ms_proto.h` gives every value by byte offset; the names and the
code are written for this module.

- `src/ms_core.c` is portable: it encodes the requests, decodes the answers,
  bounds the polls and keeps the MD5 of the probe.
- `src/mistershare.c` is the Amix side: `vfsops` and `vnodeops` in the shape of
  cdfs's, the mount, `statvfs`, `readdir`, `read`, `getattr`, and the
  load-time probe.

## Known limits

- **`df -k` on a Share over 4 GiB** shows the size modulo 4 GiB. The stock
  `/usr/sbin/df` computes `f_blocks × f_frsize` in 32 bits before shifting by
  10 (its `mulsl`, then `lsrl #10`); plain `df` and `df -g` print the true
  counts. Nothing in the module can make that product fit.
- **Only for BigMig.** The window at `0xDD4000` is BigMig's; on other
  machines the address may decode to other hardware (on an A4000 it lies in
  the motherboard's `0xDD0000` range). The `bprobe` catches only a bus error,
  so `mount -F mshare` should not be run on a machine without BigMig. A
  `$match` on BigMig's own board (`zorro:626d:01`) instead of `always` is an
  open question for this package.
- Read-only. A writable Share is a design question for the Main (it is the
  trust boundary for the MiSTer's own storage), not a change of this module.

## Layout

| Path | Content |
|---|---|
| `src/ms_proto.h` | the Share protocol by byte offset, the request codes, the bounds |
| `src/ms_core.c` | portable: the window handshake, requests by byte offset, the request sequences, MD5 |
| `src/mistershare.c` | the Amix side: vfsops, vnodeops, the load-time probe |
| `module/` | the module build (`Makefile`, `Master`, `VERSION`) |
| `pkg/` | the package recipe: `pin.sh`, `pkginfo.k46`, `prototype`, `modreg`, `build.sh` |

## Building

```sh
make -C module            # k46, with the dlm ABI kit (DLM=, or KIT_k46=)
```

The host test of `ms_core.c` (against a simulated Main, with nine negative
controls) checks every value against the Main's own sources, so it lives in
the BigMig project's repository, not here.

## Tested

On BigMig on a DE10-Nano, as a **root-class** member of a boot store composed
over amigaux's published 1.1.4 k46 IDE image (that store was the only part of
the disk the BigMig test disks rewrote, and a root-class member lives in it).
With the helper of `userland/packages/mshare`: the mount, the `/etc/mnttab`
line, `mount -v`, `df` and `df -g` against the MiSTer's own numbers, `ls -la`
against the MiSTer's listing, `cat`, `sum` and `cmp` of a test file against
the MiSTer's, a write refused, the unmount. The load-time probe printed the
Main's answer, the root's entries and the right md5.

That was mistershare 0.1.2. This directory has 0.1.3: the same code, with
comment, licence and version-string changes, and the Master's `$class`
`demand` (it was `root` there). Not yet run: this demand-class build, its load at the first
mount, and a machine without BigMig (the mount should fail after the bounded
probe of the window).

## Licence

Dual-licensed: **MPL-2.0 OR MIT**, at your option; [LICENSE](LICENSE) holds
both texts and each file carries `SPDX-License-Identifier: MPL-2.0 OR MIT`. See [NOTICE](NOTICE).
