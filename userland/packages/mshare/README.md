# mshare

The userland half of mshare, the read-only filesystem for the MiSTer Share on
BigMig: the mount helper `/usr/lib/fs/mshare/mount`. The filesystem itself is
a kernel module, in the kernel-space package `mistershare-k46`
(`kernel/drivers/mistershare`). Without this helper `mount -F mshare` fails
("operation not applicable to FSType mshare"): SVR4's `mount(1M)` mounts
nothing itself, it execs `/usr/lib/fs/<fstype>/mount`.

    mkdir -p /mnt/share
    mount -F mshare -r share /mnt/share
    umount /mnt/share

## Source

`src/mount.c`, written for this helper by the BigMig project, in the shape of
cdfs's `platform/amix/mount.c`: a bare `mount(2)` (`MS_DATA | MS_RDONLY`, type
`mshare`) and one `/etc/mnttab` line whose special is the mount point, as
cdfs's helper found `umount(1M)` needs. A failed append leaves the Share
mounted and says so (exit 0).

## Build

GCC 14 (`TOOLCHAIN=gcc14`), as cdfs's helper: `mount.c` alone, compiled and
linked apart so the gates see the compile, system headers only, and the build
fails on any warning. The file is K&R C and declares no `mount()` of its own,
so the box's own `cc` (gcc 1.40.5) also builds it, as a recovery route:
`cc -O -o /usr/lib/fs/mshare/mount mount.c`.

## Layout

| Path | Mode, owner | Why |
|---|---|---|
| `/usr/lib/fs/mshare/mount` | 0755 bin bin | the helper `mount(1M)` execs for `-F mshare` |
| `/usr/lib/fs/mshare` | 0755 bin bin | its directory, beside `ufs`, `s5`, `nfs` and `cdfs` |
| `/opt/amix/man/1m/mount_mshare` | 0644 root bin | the helper's manual page |
| `/opt/amix/doc/mshare/LICENSE` | 0644 root bin | the licence: MPL-2.0 OR MIT, both texts |

`/usr/lib/fs/mshare` holds exactly one file, for the reason cdfs's README
gives: a stray `umount` there makes `umount(1M)` fail.

## Why its own package, with no DEPENDS

As cdfs: the module is kernel space and rolls per kernel line; the helper is
one file. `DEPENDS` cannot name the module package; the description says it
is needed.

## Tested

On BigMig, with the mistershare module: this source built with this
repository's gcc14 recipe for the cdfs helper (warning-clean), and earlier with
the box's own `cc`; the mount, the `/etc/mnttab` line, `mount -v`, `df`,
`ls`, `cat`, `sum`, `cmp`, a refused write and the unmount. Not yet built by
this recipe in `make dist`.

## Licence

Dual-licensed, MPL-2.0 OR MIT at your option; [LICENSE](LICENSE) holds both
texts.
