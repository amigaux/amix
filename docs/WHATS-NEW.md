# What's new

New packages and features, one line each, newest release first. Fixes and
internals are in each directory's `CHANGELOG.md`.

## Coming to 1.1 as packages

Added to the repository as they are ready and installed with `apkg`; no new release is needed.

- A web browser with HTTPS (text mode first, then graphical), and the HTTPS library and root certificates it needs.
- More window managers.

## Planned for 1.2

From 1.1 on, later releases upgrade an installed 1.1 system in place, with its packages through `apkg`: 1.1 is the last release that only installs clean.

Plans, with no dates; they may change.

- Offloading work such as crypto and video to the Z3660/ZZ9000's second core when one is present.
- The A600 (with a 68030 accelerator).
- Fast RAM at or above 1 GiB on the 68030 and 68040/68060, which opens the Blizzard 1230-IV/1240/1260, TF536, TF330 and ACA cards.
- `crash` and `adb` on the 68040/68060 kernel, as a boot option.
- `apkg remove` no longer breaks other packages: it keeps a package that an installed one needs, names the packages that need it, and removes it together with them, or with `--force-depends` (apkg 0.3.34).

## Package updates, 2026-12-29

Added to the 1.1 repository as a package; no new release or media. A 1.1 to 1.1.6 system takes it with `apkg` from `http://pkg.amigaux.org/1.1`.

- `ambtool` 0.1.0-1: control Amiberry from Amix (preferences, file copy to and from the host, host clipboard, floppy images); contributed by SonnyJim.

## Package updates, 2026-12-28

Added to the 1.1 repository as packages; no new release or media. A 1.1 to 1.1.6 system takes them with `apkg` from `http://pkg.amigaux.org/1.1`.

- Removing and installing a kernel-space package in the same boot no longer makes the next boot use the wrong set of modules (`kbootset` 1.1.0.261227-53).
- On a Z3660 with a real 68060, X no longer draws a copied or filled area in the wrong place now and then: the driver writes each blitter setting twice (`z3660rtg-k30`, `z3660rtg-k46` 1.1.2-7). Tested on a real A4000 with a Z3660. Screen copies get about 10 % slower. The cause is corrected in the Z3660 firmware update of 2026-12-28.
- A ZZ9000 can use its card blitter with the module parameter `blit=2`; it stays off by default and is meant for an emulated ZZ9000 and for testing a real card (`z3660rtg` 1.1.2-7, contributed by Ruben Aparicio).

## 1.1.6

Released 2026-12-27: a point release with new install media, ready installed disk images and a Z3660 SD card kit. Its packages go into the 1.1 repository (`http://pkg.amigaux.org/1.1`), and a 1.1 to 1.1.5 system takes them in place with `apkg`. Release notes: `media/docs/releases/1.1.6.md`.

- The media install the packages published since 1.1.5, among them the Z3660 drivers that find the card again in its 68030 mode on an A4000 or A4000T, so the installer offers its disks again (`z3660scsi-k30`, `z3660scsi-k46` 1.0.0-11, `z3660eth-k30`, `z3660eth-k46` 1.0.0-15), `dhcp-client` 1.0-11, `openssl` 3.5.10-2.s and `olha` 0.4.4-1; `/etc/amigaux-release` reads `amigaux 1.1.6` (`amix-base` 1.0-61).
- The shutdown stall at the run level change is corrected in `/sbin/init`, with the original kept as `/sbin/init.stock` and `initwatch` as a second net; `/usr/sbin/initfix revert` puts the original back (`amix-base` 1.0-61, `initfix(1M)`). Run on a real A4000 with a Z3660.
- The root disk's own `/etc/vfstab` lines, `/home` among them, are always mounted after a Zorro III board's base moves; lines of other disks are held as before (`amix-base` 1.0-61, `mountfsys(1M)`).
- Preset 4 in the Z3660 SD card kit (`amix-1.1.6-z3660-sd-kit.zip`) installs Amix in the Z3660's 68030 mode from the install CD's image, with your own A3000 Kickstart 3.1 (40.68) file. Run on a real A4000. The Z3660 firmware is 1.1.5's, unchanged.

## Package updates, 2026-12-23

Added to the 1.1 repository as packages; no new release or media. A 1.1 to 1.1.5 system takes them with `apkg` from `http://pkg.amigaux.org/1.1`.

- OpenSSL with shared libraries: `libssl.so.3` and `libcrypto.so.3` in `/opt/amix/lib` beside the static ones, and the `openssl` command linked against them (`openssl` 3.5.10-2.s).
- The Z3660 is found again in its 68030 mode on an A4000 or A4000T, where 1.1.5's drivers took it for absent (`z3660scsi-k30`, `z3660scsi-k46` 1.0.0-11, `z3660eth-k30`, `z3660eth-k46` 1.0.0-15). Tested on a real A4000 with the Z3660 in its 68030 mode.
- A DHCP interface gets its static fallback address when no server answers, and the lease once the server answers; before, it could stay with no address (`dhcp-client` 1.0-11, with `amix-base` 1.0-56).
- LHA archives: create and extract `.lha` and `.lzh` files, also as `lha` (`olha` 0.4.4-1, new, contributed by SonnyJim).

## 1.1.5

Released 2026-12-23: a point release with new install media and ready installed disk images. Its packages go into the 1.1 repository (`http://pkg.amigaux.org/1.1`), and a 1.1 to 1.1.4 system takes them in place with `apkg`. Release notes: `media/docs/releases/1.1.5.md`.

- An A1200 with a TF1260 starts again: the Z3660 drivers no longer write to the Z3660's fixed memory window before they know a Z3660 is there (`z3660scsi-k30`, `z3660scsi-k46` 1.0.0-10, `z3660eth-k30`, `z3660eth-k46` 1.0.0-14, with `kbootset` 1.1.0.261221-52). One line in `/etc/conf/modreg.local.d/z3660-window` sets the window's probe for both drivers.
- The 68030 installer starts with the CD drive at any SCSI id of an A3000's own controller, and repair asks for the disc to be taken out before it looks for disks.
- The media install the packages published since 1.1.4, among them `apkg` 0.3.18.4, `dropbear` 2026.94-12 with `sftp-server` 10.6p2-1, `libsockfix` 1.0-2 and `x11r6.3` 6.3-17.s; `/etc/amigaux-release` reads `amigaux 1.1.5` (`amix-base` 1.0-55).
- GNU MP, the arbitrary-precision arithmetic library, for programs built with the GCC 14 cross-toolchain, with `gmp-test` to check it (`gmp` 6.3.0-1, new, contributed by SonnyJim); it needs an FPU.
- The Z3660 firmware 1.1.5 (`z3660-firmware-1.1.5-E459ECAE.bin`, CRC32 E459ECAE): with a real 68060 or 68040, a start from power-off no longer stops now and then at a black screen right after the Z3660's boot screen. It and the Z3660 SD card kit that carries it (`amix-1.1.5-z3660-sd-kit.zip`) are files of the amix-media 1.1.5 release.

## Package updates, 2026-12-17

Added to the 1.1 repository as packages; no new release or media. A 1.1 to 1.1.4 system takes them with `apkg` from `http://pkg.amigaux.org/1.1`.

- OpenSSL runs RSA, P-256 and ChaCha20-Poly1305 1.3 to 1.8 times as fast on the 68030 and 68060 (`openssl` 3.5.10-2), and `wget` built on it makes HTTPS connections 9–13 % faster (`wget` 1.25.0-2).
- `ncftp` 3.2.7-3: passive uploads arrive whole, passive downloads are as fast as active ones, and passive mode is the default again.
- A `connect()` on a socket made non-blocking with `O_NONBLOCK` works as with `O_NDELAY`; the stock library lost the first data written (`libsockfix` 1.0-2).

## Package updates, 2026-12-16

Added to the 1.1 repository as packages; no new release or media. A 1.1 to 1.1.4 system takes them with `apkg` from `http://pkg.amigaux.org/1.1`.

- `wget` 1.25.0-1: HTTP, HTTPS and FTP downloads, with verified HTTPS out of the box (it brings `ca-cert`); it needs an FPU.
- OpenSSL 3.5, the `openssl` command and the static libraries for building programs (`openssl` 3.5.10-1, UFS only); it needs an FPU.
- Mozilla's CA root certificates as OpenSSL's default bundle (`ca-cert` 2026.11.20-1).
- NcFTP, an FTP client with its batch and bookmark tools (`ncftp` 3.2.7-1); it needs an FPU.
- The game dopewars, single-player and over the network (`dopewars` 1.4.8-1).
- What the boot starts (cron, rsh and rexec, SSH sessions, the display manager's sessions) gets a login's file size limit, 2 GiB, in place of the kernel's 256 MiB (`amix-base` 1.0-54).
- `apkg remove` keeps a kernel module that another installed module depends on, and says what to remove first (`apkg` 0.3.18.4).

## Package update, 2026-12-15

Added to the 1.1 repository as packages; no new release or media. A 1.1 to 1.1.4 system takes them with `apkg` from `http://pkg.amigaux.org/1.1`.

- The engine's `pkgrm` keeps the essential and kernel-space packages unless given `-E`; one `apkg upgrade` from 1.1.4 lays the engine, then apkg (`APKGENG` 1.12.13, `apkg` 0.3.18.3).

## Package updates, 2026-12-13

Added to the 1.1 repository as packages; no new release or media. A 1.1 to 1.1.4 system takes them with `apkg` from `http://pkg.amigaux.org/1.1`.

- SFTP for dropbear: OpenSSH's `scp` and `sftp` now work against Amix (`sftp-server` 10.6p2-1, `dropbear` 2026.94-12); after upgrading dropbear, run `apkg install sftp-server`. Tested in emulation only.
- GNU nano, the editor (`nano` 9.3-1).
- `watch`, which runs a command at an interval and prints its output (`watch` 0.4.0-1).
- thttpd, a small HTTP server, off until `/etc/rc.conf` says `thttpd=yes` (`thttpd` 2.29-1).

## Package updates, 2026-12-11

Added to the 1.1 repository as packages; no new release or media. A 1.1 to 1.1.4 system takes them with `apkg` from `http://pkg.amigaux.org/1.1`.

- The X server no longer hangs when a local program connects just as the last other one leaves (`x11r6.3` 6.3-17.s).
- CDE's File Manager no longer freezes at the front panel's Home icon or after a typed path (`cde` 2.5.3-5.s).
- With a ZZ9000 in Zorro III mode on a 68040 or 68060, the display driver leaves the kernel room in its address space while X runs; before, programs and package upgrades could fail there (`z3660rtg-k46` 1.1.2-5).

## Package update, 2026-12-10

Added to the 1.1 repository as packages; no new release or media. A 1.1 to 1.1.4 system takes them with `apkg` from `http://pkg.amigaux.org/1.1`.

- Installs survive a power cut: what the engine writes is on the disk before it is committed, and a cut while apkg updates its own engine is put right by the next `apkg upgrade` or `apkg recover` (`apkg` 0.3.18.2, `APKGENG` 1.12.12).
- `kbootset check` names the device numbers an older boot generation lacks in a note instead of failing (`kbootset` 1.1.0.261209-51).

## Package update, 2026-12-09

Added to the 1.1 repository as packages; no new release or media. A 1.1 to 1.1.4 system takes them with `apkg` from `http://pkg.amigaux.org/1.1`.

- After a disk controller is added or removed, a `/etc/vfstab` line whose disk was renamed is held instead of mounted wherever the old name now points, and the root disk's swap is kept under its new name (`amix-base` 1.0-49).
- `kbootset` says a swap shortage as such, with what to do, and needs much less memory for a build or a commit (`kbootset` 1.1.0.261209-50).
- Python's regular expressions that begin with two or more literal characters find text holding characters from U+0100 to U+FFFF again (`python3` 3.11.18-7).
- `dbclient` works with its input from `/dev/null`, and a short command run on a pty keeps its output (`dropbear` 2026.94-11).

## Package update, 2026-12-08

Added to the 1.1 repository as packages; no new release or media. A 1.1 to 1.1.4 system takes them with `apkg` from `http://pkg.amigaux.org/1.1`.

- Users other than root can log in over SSH, and an upgrade restarts a running server (`dropbear` 2026.94-9).

## Package updates, 2026-12-07

Added to the 1.1 repository as packages; no new release or media. A 1.1 to 1.1.4 system takes them with `apkg` from `http://pkg.amigaux.org/1.1`.

- The boot's swap step adds a swap slice only on the root disk; before, after the disks were renumbered, it could take another disk's slice as swap and overwrite it (`amix-base` 1.0-44).
- An SSH session runs without a pty when none can be had (`dropbear` 2026.94-8).
- The system log starts on every boot, also when its old pid file names another process (`syslog` 1.0-3).

## Package update, 2026-12-06

Added to the 1.1 repository as packages; no new release or media. A 1.1 to 1.1.4 system takes them with `apkg` from `http://pkg.amigaux.org/1.1`.

- A faster start: on a 1.1.4 system with 64 MB, from the loader to the login prompt in 35 s instead of 87 s on the 68030 kernel, and in about 60 s instead of 82 s on the 68040/68060 kernel, in emulation (`kbootset` 1.1.0.261206-49, `amix-base` 1.0-42).

## Package update, 2026-12-01

Added to the 1.1 repository as packages; no new release or media. A 1.1 to 1.1.4 system takes them with `apkg` from `http://pkg.amigaux.org/1.1`.

- `xstart` run by a user other than root on a graphics card stops and says why: X on the card starts only as root (`amix-base` 1.0-41).

## 1.1.4

Released 2026-11-30: a point release with new install media and ready installed disk images. Its packages go into the 1.1 repository (`http://pkg.amigaux.org/1.1`), and a 1.1 to 1.1.3 system takes them in place with `apkg`.

- The MNT ZZ9000's Ethernet on the install media and on every installed system (`zz9knet-k30`, `zz9knet-k46` 1.1.0-1): a fresh install on a machine whose only network card is a ZZ9000 comes up with the network, and the first-boot dialog offers `zzn0` and asks for its station address. The driver works with MNT's own ZZ9000 firmware and BlitterStudio's 2.8.0–2.9.1. Tested in emulation only.
- Six ready installed disk images, for the 68030 and the 68040/68060 lines each: 4g for the Z3660 and the A3000's own SCSI, ide-2g for the IDE master of an A1200 or A4000, buddha-2g for the first port of a Buddha.
- The fixed socket libraries (`libsockfix` 1.0-1) on every new install.
- `apkg info`, `apkg list` and `apkg search` describe each kernel module package, and installing from a CD asks for it on `/cd` (`apkg` 0.3.18).
- A command run over SSH finds the same programs a login does (`dropbear` 2026.94-7).
- The installer's swap question on an 8 MB 68030 warns past 107 MB, what the kernel can use at that memory.

## Package update, 2026-11-29

Added to the 1.1 repository as packages; no new release or media. A 1.1 to 1.1.3 system takes them with `apkg` from `http://pkg.amigaux.org/1.1`.

- The MNT ZZ9000's ethernet port, as the interface `zzn0` (`zz9knet-k30`, `zz9knet-k46` 1.0.0-1, with `kbootset` 1.1.0.261128-47); tested in emulation only, not on a real card.
- The socket library no longer loses memory on each socket, `accept` or DNS lookup that reuses a descriptor (`libsockfix` 1.0-1); `apkg install libsockfix`, and removing it puts the stock libraries back.

## 1.1.3

Released 2026-11-27, as packages only: no new install media. A 1.1, 1.1.1 or 1.1.2 system takes them with `apkg` from `http://pkg.amigaux.org/1.1`; a new install uses the 1.1.2 media, then `apkg`.

- CDE, the Common Desktop Environment, with the desktop Korn shell `dtksh` (`cde` 2.5.3-4.s). Installing it takes three steps, in order: `apkg upgrade apkg`, `apkg upgrade`, `apkg install cde`, with a power cycle after the second when `apkg` ends with `power-cycle to boot it`.
- X11R6.3, Motif and CDE built with shared libraries, on our patched C library runtime (`x11r6.3` 6.3-15.s, `motif` 2.3.8-3.s, `amixrt` 1.0-5); only the shared versions ship. A CDE session uses about 3.5–4 MB less memory; login takes about 5–6 s longer, and each program starts about 0.4–0.9 s slower.
- Motif, the toolkit, with the `mwm` window manager (`motif` 2.3.8-3.s).
- New X clients, `xeyes` and `xedit` (`x11contrib` 6.0-1.s); `apkg install x11contrib`.
- New libraries that come with CDE: the C++ runtime (`cxxrt` 1.0-1), POSIX regular expressions (`regex` 3.8-2) and JPEG (`libjpeg` 9f-1).
- `xztop` in the shared form (`xztop` 1.1.1-3.s).
- `apkg` 0.3.15: an install or upgrade that stops part-way is reported as partially installed, with the command that lays the package again.

## 1.1.2

A point release with new kernels on both lines. Its packages go into the 1.1 repository (`http://pkg.amigaux.org/1.1`), and a 1.1 or 1.1.1 system takes them in place with `apkg`; the 1.1 module packages keep working with the new kernels.
The VA2000 and ZZ9000 support is tested in emulation only, not on real cards.

- The MNT VA2000 graphics card: its kernel module (`va2000-k30`, `va2000-k46` 1.1.0-2, `/dev/va2000`) and X on it, started with `xstart` from the card file the package installs (`/etc/display.d/va2000`); beside another card, `card` in `/etc/display` chooses.
- The MNT ZZ9000 in Zorro II or Zorro III, on its own or beside the Z3660, then as the second display unit `/dev/zz9001` (`z3660rtg-k30`, `z3660rtg-k46` 1.1.2-3); `zz9k_probe` tells which board is behind each unit. A Zorro III ZZ9000 on the 68030 needs the new 68030 kernel.
- On a Z3660 running its emulated 68030, the Z3660's graphics are found automatically; 1.1 and 1.1.1 needed a hand-set `param fixed=1`. `fixed` is now a number: 0 (the default) automatic, 1 as before, -1 never (`z3660rtg` 1.1.2-3).
- X: one server, `Xrtg`, for every card it knows (Z3660, ZZ9000, VA2000), with `-card` and `-dev` to choose; a TERM to `xinit` ends the session and the server, as a hangup does. An upgrade keeps edited X configuration files and puts the new ones beside them as `.new` (`x11r63` 6.3-11).
- `xstart` picks the display by asking each card file's probe which board is there, and ends a server that `xinit` left running; `shutdown` waits until the system has really changed state (`amix-base` 1.0-36).
- The X-Surf-100 and X-Surf follow the link (state, speed, duplex) and say when it is lost; the probe accepts more cards and gives the reason when it refuses one; the new `xsf` tool shows the board, its link and counters (`xsurf-k30`, `xsurf-k46` 1.0.0-4).
- The 68040/68060 kernel `kern46m` k46.1.6.261115-67: a graphics card's framebuffer can use the fast non-cacheable class, and a root disk that cannot be mounted panics once, not twice.
- The 68030 kernel `kern30m` k30.1.5.261115-78: programs drawing on a Zorro III graphics card are no longer killed at random, a root disk that cannot be mounted panics once, and the panic backtrace stops at the outermost frame.
- `kbootset` 1.1.0.261115-46, which knows the VA2000 module.
- `apkg` 0.3.13: a plain `apkg upgrade` repairs an install that was cut short, a module package brings the `kbootset` it needs first, and a file that becomes a configuration file takes the new version when nobody edited it.
- `prngd` 0.9.29-4: `prngd.conf` is kept across upgrades.
- Memory limits are as in 1.1 and 1.1.1, on both kernel lines: a program's data and address space are unlimited, soft and hard, and only its stack is limited, to 16 MiB; `ulimit -d` and `ulimit -v` set a limit. A later kernel brings back the stock 16 MiB soft limits for data and address space as the default.

## 1.1.1

A point release on the 1.1 kernels. Its packages go into the 1.1 repository (`http://pkg.amigaux.org/1.1`), and a 1.1 system takes them in place with `apkg`.
Both new drivers are tested in emulation only, not on real cards.

- The Individual Computers Buddha and Catweasel Z-II IDE ports: disks and ATAPI CD-ROM drives, the root disk included (`buddha-k30`, `buddha-k46` 1.1.0-4).
- The Individual Computers X-Surf-100 and X-Surf ethernet cards, as the interface `xsf0` (`xsurf-k30`, `xsurf-k46` 1.0.0-3).
- `kbootset` 1.1.0.261114-45, which knows both drivers.
- New media replace 1.1's: the install CD, the network installer, the boot floppies and the Z3660 boot disk install onto a disk on a Buddha, and the CD and the network installer also onto one on a Catweasel Z-II.
- Every installed system carries both new drivers, and the network installer can also install over an X-Surf.
- Two new ready installed disk images, for the first port's master of a Buddha: one for the 68030, one for the 68040/68060.

## 1.1

- Loadable kernel modules on the 68030 and the 68040/68060, loaded at boot or on demand.
- Filesystems as modules, loaded when a filesystem of their type is mounted.
- One install CD for every 1.1 machine and both kernel lines, booted from the CD, boot floppies or a Z3660 boot disk.
- Install over the network, or from RAM-disk boot floppies.
- RAM-disk boot beside a software MapROM copy or a reset-proof `RAD:`: the boot loader places the image below the memory AmigaOS keeps at the top (tested in emulation: the A1200 with a 68030 and a 68040).
- The A4000's IDE disk as an install target and root disk (`gayle-ide`).
- The A4000T's onboard SCSI controller as the root disk (`a4kt710`).
- The A1200 with a 68030, 68040 or 68060 accelerator whose fast RAM sits below 1 GiB, rooted on its own IDE port (tested: Blizzard 1230-III, DKB 1240).
- The A3000, its onboard SCSI as the root disk.
- The Z3660 in its 68030 mode.
- X11R6.3 on the Z3660 graphics card (`x11r6.3`, `z3660rtg`).
- Paula audio: the `paula` driver and `/dev/paula`.
- `ztop` and `xztop`: the Z3660 board's sensors in a terminal and in an X window.
- SSH: `dropbear`, the server and client with scp, in the base set and on by default (`dropbear=no` in `/etc/rc.conf` turns it off), with a faster key exchange.
- Time sync: the clock set from time servers at boot and hourly (`ntp=yes`, the default; DHCP-announced servers first, then the pool), and the battery clock written with a corrected `setclk`.
- CDs: the `cdfs` filesystem module and its mount helper, in the base set.
- `libcfix`, in the base set: the system's C library with two memory-allocation faults fixed; a program that ran short of memory could have its data overwritten without any error (Vim saved files with lines missing).
- A `tar` that reads modern archives (GNU, ustar, pax) without crashing, from the Heirloom Toolchest.
- `/dev/random`: the `random` module.
- `sar`, `sadc` and `timex -s` work with the filesystems loaded as modules.
- `crash` starts on the 68030 line.
- New packages: `python3`, `vim`, `rsync`, `ncurses`, `pth`, `bzip2`, `prngd`, `coreutils`, `diffutils`, `libzz9k`.
- Shared libraries with GCC 14 (`gcc -shared`).
- Package repositories per release (`http://pkg.amigaux.org/1.1`).
- `make dist` builds the release reproducibly from this repository.
- Memory limits: a program's data and address space are unlimited, soft and hard, and only its stack is
  limited, to 16 MiB. A user, or `/etc/profile` for everyone, can set a limit with `ulimit -d` and `ulimit -v`.
- Network and print services that few machines need start only when `/etc/rc.conf` turns them on.
