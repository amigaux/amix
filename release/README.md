# release

`NOTICES.md` lists the acknowledgements the release notes must carry.

Lock files: the exact inputs and outputs of each release, written by
`make lock` (`build/mklock`) at the end of the make dist that built it.

- `amix-1.1.lock` (sha256 `671008eef95ec93ddfbb3834a4cfe65fe8ff0d63199d94d697b1f6aaee20e8c5`):
  1.1 as anyone rebuilds it, at the tag `1.1` with `RELEASE_PUBLIC=1`. A rebuild
  is proven against it.
- `amix-1.1-published.lock` (sha256 `caeca5303363d5de7695dc42d77461abe041e9339801748390d6cf1993f77992`):
  the record of what `http://pkg.amigaux.org/1.1` holds. It is the first lock
  plus a `previous` line, the digest of the catalog published before it; the
  published catalog (md5 `d630412aa9558451de52f10765e13951`) in place of the
  rebuild's; and the 24 older versions `carried-1.1` names, which that
  repository keeps. That earlier catalog is no longer served, so this lock
  is a record, not something a rebuild is checked against.

```sh
git show master:release/amix-1.1.lock > ../amix-1.1.lock
git checkout 1.1
make dist SYSTEM=$PWD/../amix-system RELEASE_PUBLIC=1 LOCK=$PWD/../amix-1.1.lock
```

The tag is older than this file, so the lock goes in as a copy from outside
the checkout, and at the tag the paths must be absolute (`docs/BUILDING.md`).

## A point release: 1.1.1

A point release adds to its release's repository; it does not start a new
one. 1.1.1 is built at its commit on the published 1.1 tree:

```sh
make dist SYSTEM=… RELEASE_PREVIOUS=<the published 1.1 tree>
```

The release step keeps every published file byte for byte (a published name
and version whose bytes differ is refused), adds the new versions, and moves
a live version that a newer one replaces to the catalog's older block, where
`carried-1.1` must name it. Against 1.1, 1.1.1 adds buddha-k30 and buddha-k46
1.1.0-4 and xsurf-k30 and xsurf-k46 1.0.0-3, and kbootset 1.1.0.261114-45
replaces 1.1.0.261105-43, which `carried-1.1` lists at the tag `1.1`. The
kernels and every other package are 1.1's. Its locks are as for 1.1, both
built at amix 7d9e944f:

- `amix-1.1.1.lock` (sha256 `29f765aecb959dbb1e031e10d1db513af09625d7f0c75c3b1f1cf72c0f6eec9f`):
  1.1.1 as anyone rebuilds it, with `RELEASE_PUBLIC=1` and no published tree.
  A rebuild is proven against it.
- `amix-1.1.1-published.lock` (sha256 `b37fb273039da097a2afc9477d11c8b09a956df18d0f3b81dda1ab0d674143fd`):
  the record of what `http://pkg.amigaux.org/1.1` holds with 1.1.1, the same
  build on the published 1.1 tree. It differs from the first only in its
  `previous` line (the digest of 1.1's catalog), the catalog (md5
  `ec6ab6f48fa71aec70df78717f35ab86` for the rebuild's
  `394ff54b7715ee3818beb8a575ac880d`) and the 26 older versions `carried-1.1`
  names. The media are the same bytes in both.

## A point release with new kernels: 1.1.2

1.1.2 is built the same way, at its commit on the published 1.1.1 tree. Against
1.1.1 it adds amix-base 1.0-36, APKG 0.3.13, kbootset 1.1.0.261115-46, both
kernels (kern30m k30.1.5.261115-78, kern46m k46.1.6.261115-67), prngd 0.9.29-4,
x11r6.3 6.3-11, xsurf-k30 and xsurf-k46 1.0.0-4, z3660rtg-k30 and -k46 1.1.2-3,
and the new va2000-k30 and va2000-k46 1.1.0-2. The versions they replace move
to the older block, and every 1.1.1 file is kept byte for byte. Its lock, built
at amix ec9dfd6e twice with the same result:

- `amix-1.1.2-published.lock` (sha256 `fc73999a22892c9bac3fb287a6facaed6103f8f31c8689ccfd9f5fe50124891d`):
  the record of what `http://pkg.amigaux.org/1.1` holds with 1.1.2 (catalog md5
  `5c958843dc71e9fda47246eba056610d`), the build on the published 1.1.1 tree.
  Its `previous` line is the digest of 1.1.1's catalog. The media were not
  part of this release: the step stops at the 1.1 RAM-disk images, which do
  not hold the new kernels' modules, so the lock has no lines for them.
- 2026-11-17, a catalog-only update: the repository's catalog went from md5
  `5c958843dc71e9fda47246eba056610d` to md5 `6c837186584ce26f812b1aa41c7d9e0f`
  (sha256 `4fb4ebff63a1364c9410282bd709c94ef894c37f6e23416f129ac9980cef06ea`).
  No package file changed. The only difference is in the two xsurf-k30 and
  xsurf-k46 1.0.0-4 lines, which lose `kbootset=1.1.0.261114-45`. That floor
  is at `module-floor-base`, and apkg 0.3.11 refused the line, so a 1.1 or
  1.1.1 box left xsurf out of its first upgrade. It was built at amix
  be3d20f1 on the published 1.1.2 tree, twice with the same result; the lock
  above stays the record of 1.1.2 as published.

A box upgrades with the apkg it has. On a 1.1 or 1.1.1 box (apkg 0.3.11),
the first `apkg upgrade` brings APKG 0.3.13. A module row that names a
kbootset above `module-floor-base` (`kernel/conf/kbootset.conf`, C2-2 v8),
such as va2000's, installs only after that, by name or in the next upgrade.
The release step checks this: pkgtools' `older-apkg-check.sh` runs the apkg
of every earlier release of the series, built from its tag, against the
written tree. A row it refuses fails the step; a row that only has to wait
is named on a WAIT line.

## A point release of packages: 1.1.3

1.1.3 is built the same way, at its commit on the published 1.1.2 tree as
served after the catalog-only update (catalog md5
`6c837186584ce26f812b1aa41c7d9e0f`). Its X11, Motif and CDE are the shared
variants. Against 1.1.2 it adds APKG 0.3.15, amix-base 1.0-38, amixrt 1.0-5,
x11r6.3 6.3-15.s, xztop 1.1.1-3.s, kern46m k46.1.6.261120-68, va2000-k30 and
-k46 1.1.0-3, xsurf-k30 and -k46 1.0.0-5, z3660rtg-k30 and -k46 1.1.2-4, new
revisions of 22 other userland packages, and the new cxxrt 1.0-1, regex 3.8-2,
libjpeg 9f-1, motif 2.3.8-3.s, cde 2.5.3-4.s and x11contrib 6.0-1.s: 40 new
files. The versions they replace move to the older block, and every 1.1.2 file
is kept byte for byte. Its lock, built at amix f9de17de (the tag `1.1.3`):

- `amix-1.1.3-published.lock` (sha256 `d99134508b908db93990f424f659114e0e85d69fbb844ae9bbe1a07d42692383`):
  the record of what `http://pkg.amigaux.org/1.1` holds with 1.1.3 (catalog md5
  `13364d8e9ed75a94f8444535d5bc5024`), the build on the published 1.1.2 tree.
  Its `previous` line is the digest of the 2026-11-17 catalog above. As for
  1.1.2, the media were not part of this release, so the lock has no lines
  for them.

The shared packages name their dependencies with version floors
(`amixrt>=1.0-5`), which apkg reads from 0.3.14 on. On a box with an older
apkg (0.3.11 or 0.3.13), x11r6.3, motif, cde, x11contrib and xztop install
once APKG 0.3.15 is in, by `apkg upgrade apkg` or in the next upgrade;
`older-apkg-check.sh` names them on WAIT lines.

`make lock LOCK=<file>` writes nothing; it refuses a build in `out/` whose
lock differs from `<file>`, and prints each line that differs (`-` in the lock
of record, `+` in this build).
Test media (`MEDIA_TEST`, whose `out/media/MEDIA.txt` starts `# TEST MEDIA`)
are never locked: `make lock` refuses them, with or without `LOCK`.

A package file that a `release/amix-*-published.lock` names with other bytes
is never locked: a published version never changes, so a rebuild that differs
(another compiler, say) needs a new version first. `make lock` names each such
file with both digests. `pkgmeta epochs` (check-packages) notes, without
failing, the published gcc14 versions that no published run built with the
pinned gcc14-cross-amix.

## A package update: 2026-11-29

Packages added to the 1.1 repository, with no release number and no tag. The
update is built the same way, at amix 86dd17fb, on the published 1.1.3 tree
(catalog md5 `13364d8e9ed75a94f8444535d5bc5024`). It adds kbootset
1.1.0.261128-47, which knows character major 57; zz9knet-k30 and zz9knet-k46
1.0.0-1, which need that kbootset; and libsockfix 1.0-1. Those are 4 new
files. kbootset 1.1.0.261115-46 moves to the older block, and the 178
published files are kept byte for byte. Its lock:

- `amix-1.1-2026-11-29-published.lock` (sha256 `645176bd0cc132b0779ab5a81f227c0b6c7b0bb7fa492c6ac7b9efa410930dcb`):
  the record of what `http://pkg.amigaux.org/1.1` holds with this update
  (catalog md5 `b58d588cb8be8768735a72256dca69b7`), the build on the published
  1.1.3 tree. Its `previous` line is the digest of 1.1.3's catalog, and it has
  no lines for the media.

## A point release: 1.1.4

1.1.4 is built the same way, at amix 2a4ea2ab (the tag `1.1.4`), on the
published tree as served after the 2026-11-29 update (catalog md5
`b58d588cb8be8768735a72256dca69b7`). Against it, it adds amix-base 1.0-40,
APKG 0.3.18, dropbear 2026.94-7, kbootset 1.1.0.261130-48, and zz9knet-k30 and
zz9knet-k46 1.1.0-1: 6 new files. The versions they replace move to the older
block, and the other 182 published files are kept byte for byte. Its lock:

- `amix-1.1.4-published.lock` (sha256 `47bb2d82d20192a6182ed31400f01b4bd9e2ec1316024a86643c284a7cdf24d8`):
  the record of what `http://pkg.amigaux.org/1.1` holds with 1.1.4 (catalog md5
  `17c5890b48a66096706d4aa2b06cca15`), the build on the published 2026-11-29
  tree. Its `previous` line is the digest of the 2026-11-29 catalog.

1.1.4 also has new install media, published as the release `1.1.4` of
`amigaux/amix-media`. The lock has no lines for the media themselves; it
names the network installer's RAM-disk images they start from (the
`media-ramdisk-1.1.4` distfiles).

## A package update: 2026-12-01

Packages added to the 1.1 repository, with no release number and no tag. The
update is built the same way, at amix 87fe018e, on the published 1.1.4 tree
(catalog md5 `17c5890b48a66096706d4aa2b06cca15`). It adds amix-base 1.0-41,
whose `xstart` refuses a start by an ordinary user on an RTG card and says
why: 1 new file. amix-base 1.0-40 moves to the older block, and the 188
published files are kept byte for byte. The lock is written at amix e71733da,
whose `carried-1.1` names amix-base 1.0-40. Its lock:

- `amix-1.1-2026-12-01-published.lock` (sha256 `93d4b0e331b696a66e7d437c99242ddea9957c8705c7f30c3f5b0af8114d7c46`):
  the record of what `http://pkg.amigaux.org/1.1` holds with this update
  (catalog md5 `67435a06a6900860af5042f90bd60287`), the build on the published
  1.1.4 tree. Its `previous` line is the digest of 1.1.4's catalog, and it has
  no lines for the media.

## A package update: 2026-12-06

Packages added to the 1.1 repository, with no release number and no tag. The
update is built the same way, at amix 52bcb02e, on the published tree as served
after the 2026-12-01 update (catalog md5 `67435a06a6900860af5042f90bd60287`).
It adds kbootset 1.1.0.261206-49, whose boot-time namelist reads only what it
is made from, and amix-base 1.0-42, whose `devnodes` lists only the driver
modules' nodes at boot while the package database is unchanged: 2 new files.
kbootset 1.1.0.261130-48 and amix-base 1.0-41 move to the older block, and the
191 published files are kept byte for byte. In emulation, on 1.1.4 systems with
64 MB, the time from the loader to the login prompt drops from 87 s to 35 s on
a 68030 kernel and from 82 s to about 60 s on a 68040/68060 kernel. The lock is
written at amix 1afcf6e7, whose `carried-1.1` names kbootset 1.1.0.261130-48
and amix-base 1.0-41. Its lock:

- `amix-1.1-2026-12-06-published.lock` (sha256 `1e79305b61b0919472278359f784ce393c1a4feb5d71f4b472c656127332c121`):
  the record of what `http://pkg.amigaux.org/1.1` holds with this update
  (catalog md5 `e5f07c17c9640b94a27158c8960353b8`), the build on the published
  2026-12-01 tree. Its `previous` line is the digest of the 2026-12-01 catalog,
  and it has no lines for the media.

## A package update: 2026-12-07

Packages added to the 1.1 repository, with no release number and no tag. The
update is built the same way, at amix 8eefdb4d, on the published tree as served
after the 2026-12-06 update (catalog md5 `e5f07c17c9640b94a27158c8960353b8`).
It adds amix-base 1.0-44, whose boot swap step adds a swap slice only on the
root disk. Before, when a disk controller was added or removed and the disks
were renumbered, the step could add the swap slice `/etc/vfstab` names on
another disk, and swapping overwrote that disk's data. 1 new file. amix-base
1.0-42 moves to the older block, and the 193 published files are kept byte for
byte. The lock is written at amix 9f8ae3c1, whose `carried-1.1` names amix-base
1.0-42. Its lock:

- `amix-1.1-2026-12-07-published.lock` (sha256 `f0c9e34e102c6c375ef436f9785970c151f5897f2d6e664a70eb9523270f9511`):
  the record of what `http://pkg.amigaux.org/1.1` holds with this update
  (catalog md5 `03af5936291dd274329905af702cf15b`), the build on the published
  2026-12-06 tree. Its `previous` line is the digest of the 2026-12-06 catalog,
  and it has no lines for the media.

## A second package update: 2026-12-07

Packages added to the 1.1 repository, with no release number and no tag. The
update is built the same way, at amix 56bfcfab, on the published tree as served
after the first 2026-12-07 update (catalog md5
`03af5936291dd274329905af702cf15b`). It adds dropbear 2026.94-8: when no pty
can be had, a session runs without one, where it used to fail with "shell
request failed" and close. 1 new file. dropbear 2026.94-7 moves to the older
block, and the 192 published packages are kept byte for byte. The running server
keeps the old binary until it is restarted (`sh /etc/init.d/dropbear stop`,
then `start`) or the system is rebooted. The lock is written at amix 0881d456,
whose `carried-1.1` names dropbear 2026.94-7. Its lock:

- `amix-1.1-2026-12-07-2-published.lock` (sha256 `aa0bee7d48416390277a63a58248f65622abaa4f622ac385fa4abf9da150a27d`):
  the record of what `http://pkg.amigaux.org/1.1` holds with this update
  (catalog md5 `c7aa6602e2b630360e6d7b195c3032a0`), the build on the tree of
  the first 2026-12-07 update. Its `previous` line is the digest of that tree's
  catalog, and it has no lines for the media.

## A third package update: 2026-12-07

Packages added to the 1.1 repository, with no release number and no tag. The
update is built the same way, at amix d499c97c, on the published tree as served
after the second 2026-12-07 update (catalog md5
`c7aa6602e2b630360e6d7b195c3032a0`). It adds syslog 1.0-3: the boot step takes
`/etc/syslog.pid` as the daemon's only when `ps` names that pid syslogd. The
file outlives the boot, and when a later boot gave its pid to another process,
syslogd was not started and stop signalled that process; a file naming anything
else is now removed and said in rc.log. 1 new file. syslog 1.0-2 moves to the
older block, and the 193 published packages are kept byte for byte. The lock is
written at amix ed189db3, whose `carried-1.1` names syslog 1.0-2. Its lock:

- `amix-1.1-2026-12-07-3-published.lock` (sha256 `6066141972ea74796bf9ce8d14f12663971d9ec979b79cd0fe9ad028589c1fc6`):
  the record of what `http://pkg.amigaux.org/1.1` holds with this update
  (catalog md5 `51ac79ce0784ba1ebde5be72cefb049c`), the build on the tree of
  the second 2026-12-07 update. Its `previous` line is the digest of that
  tree's catalog, and it has no lines for the media.

## A package update: 2026-12-08

Packages added to the 1.1 repository, with no release number and no tag. The
update is built the same way, at amix 3f522fbc, on the published tree as served
after the third 2026-12-07 update (catalog md5
`51ac79ce0784ba1ebde5be72cefb049c`). It adds dropbear 2026.94-9: users other
than root can log in over ssh (the session takes a user licence, as login
does), a login gets its terminal also when the pty helper is slow to start,
and an upgrade restarts a running server. Known: on a 68030 the first login
after the server starts can end without output; the next one works. 1 new
file. dropbear 2026.94-8 moves to the older block, and the 194 published
packages are kept byte for byte. The lock is written at amix 3f522fbc, whose
`carried-1.1` names dropbear 2026.94-8. Its lock:

- `amix-1.1-2026-12-08-published.lock` (sha256 `e337ef72c0032c52dd39d03905754a9fab6535d39b5c8877891b10ab5bbde6d5`):
  the record of what `http://pkg.amigaux.org/1.1` holds with this update
  (catalog md5 `cbd81d454650343b22508c821add4e66`), the build on the tree of
  the third 2026-12-07 update. Its `previous` line is the digest of that
  tree's catalog, and it has no lines for the media.

## A package update: 2026-12-09

Packages added to the 1.1 repository, with no release number and no tag. The
update is built the same way, at amix df4279fd, on the published tree as served
after the 2026-12-08 update (catalog md5
`cbd81d454650343b22508c821add4e66`). It adds kbootset 1.1.0.261209-50 (a
swap shortage is said as such, with what to do, and a build or commit needs
much less memory), amix-base 1.0-49 (a vfstab line whose controller card has
changed is held instead of mounted wherever its old name now points, and the
root disk's swap is kept under its new name), python3 3.11.18-7 (regular
expressions that begin with two or more literal characters find text holding
characters from U+0100 to U+FFFF again), amix-benchmark-gcc14 1.3-12 (one set
of bytes per revision) and dropbear 2026.94-11 (dbclient with stdin from
/dev/null). 5 new files. The versions they replace move to the older block,
and the 195 published packages are kept byte for byte. The lock is written at
amix baadb68f, whose `carried-1.1` names the replaced versions. Its lock:

- `amix-1.1-2026-12-09-published.lock` (sha256 `cf7ffd1d241e1db807d3251129bdaa90a4ef7076655a815f36be5da4355d912f`):
  the record of what `http://pkg.amigaux.org/1.1` holds with this update
  (catalog md5 `e4beb4f03e5f1c1517b0dd4a27188efc`), the build on the tree of
  the 2026-12-08 update. Its `previous` line is the digest of that tree's
  catalog, and it has no lines for the media.

## A package update: 2026-12-10

Packages added to the 1.1 repository, with no release number and no tag. The
update is built the same way, at amix 5552e39f, on the published tree as served
after the 2026-12-09 update (catalog md5
`e4beb4f03e5f1c1517b0dd4a27188efc`). It adds apkg 0.3.18.2 with its engine
APKGENG 1.12.12 (apkg updates its own engine under a saved copy, so a power
cut in that step is put right by the next `apkg upgrade` or `apkg recover`)
and kbootset 1.1.0.261209-51 (`kbootset check` names the majors an older
generation's table lacks in a note instead of failing). 3 new files. The
versions they replace move to the older block, and the 200 published files
are kept byte for byte. On an installed system the order is `apkg update`,
`apkg upgrade apkg`, `apkg upgrade`. The lock is the one the build wrote,
at amix 5552e39f, whose `carried-1.1` names the replaced versions. Its lock:

- `amix-1.1-2026-12-10-published.lock` (sha256 `1a1e79413d5feb2004617d0819b48d7eb04e942a8f8ee704cbb86117adeb1eca`):
  the record of what `http://pkg.amigaux.org/1.1` holds with this update
  (catalog md5 `730fbbf97edd7366d1a1a1d421e25920`), the build on the tree of
  the 2026-12-09 update. Its `previous` line is the digest of that tree's
  catalog, and it has no lines for the media.

## A package update: 2026-12-11

Packages added to the 1.1 repository, with no release number and no tag. The
update is built the same way, at amix 79aad6fe, on the published tree as served
after the 2026-12-10 update (catalog md5
`730fbbf97edd7366d1a1a1d421e25920`). It adds z3660rtg-k46 and z3660rtg-k30
1.1.2-5 (on a 68040 or 68060 with a ZZ9000 in Zorro III mode, the display
driver leaves the kernel room in its address space while X runs; before,
programs and package upgrades could fail there) and prngd 0.9.29-6 (its
description says that 1.1 has `/dev/random` and that nothing in 1.1 needs
prngd; the programs are unchanged). 3 new files. The versions they replace
move to the older block, and the 203 published packages are kept byte for
byte. On an installed system the order is `apkg update`, `apkg upgrade`. With
a ZZ9000 in Zorro III mode on a 68040 or 68060, run them when X has not been
started since the last boot, then power-cycle. The lock is the one the build
wrote, at amix 79aad6fe, whose `carried-1.1` names the replaced versions. Its
lock:

- `amix-1.1-2026-12-11-published.lock` (sha256 `3b42312a50b4c19b544fdd441457ff45f95ef7893b776dcce747e37bdaf3784a`):
  the record of what `http://pkg.amigaux.org/1.1` holds with this update
  (catalog md5 `863c22b164adde9fe063f00bdf4f923c`), the build on the tree of
  the 2026-12-10 update. Its `previous` line is the digest of that tree's
  catalog, and it has no lines for the media.

## A second package update: 2026-12-11

Packages added to the 1.1 repository, with no release number and no tag. The
update is built the same way, at amix 6a5f890a, on the published tree as served
after the first 2026-12-11 update (catalog md5
`863c22b164adde9fe063f00bdf4f923c`). It adds x11r6.3 6.3-17.s (the X server no
longer hangs when a local program connects just as the last other one leaves)
and cde 2.5.3-5.s (the File Manager no longer freezes at the Home icon of the
front panel or after a path is typed). 2 new files. The versions they replace
move to the older block, and the 206 published packages are kept byte for
byte. On an installed system the order is `apkg update`, `apkg upgrade`. No
power cycle is needed, but the running X server and CDE keep the old programs
until X is restarted. With `dtlogin`'s login screen: log out of CDE, log in as
root on a text login or over the network, and run

```sh
kill `cat /var/dt/Xpid`
sleep 10
sh /etc/init.d/display start
```

Stay logged in there until the login screen is back: a logout before that stops
`dtlogin` while it starts. An X started with `xstart` is left and started
again. A reboot does it too. A File Manager that had frozen outlives the
logout: end it with `kill`, or reboot.

The lock is the one the build wrote, at amix 6a5f890a, whose `carried-1.1`
names the replaced versions:

- `amix-1.1-2026-12-11-2-published.lock` (sha256 `8fe17a3d354ff96436bbc9cea87841edabb1955e28650dc2cbb688a863d2d9f5`):
  the record of what `http://pkg.amigaux.org/1.1` holds with this update
  (catalog md5 `977b11bfc9f873d56667ef89fe0fa9cf`), the build on the tree of
  the first 2026-12-11 update. Its `previous` line is the digest of that tree's
  catalog, and it has no lines for the media.

## A package update: 2026-12-13

Packages added to the 1.1 repository, with no release number and no tag. The
update is built the same way, at amix 5f285c3f, on the published tree as served
after the second 2026-12-11 update (catalog md5
`977b11bfc9f873d56667ef89fe0fa9cf`). It adds sftp-server 10.6p2-1, new
(OpenSSH's SFTP subsystem, so OpenSSH's `scp` and `sftp` work against Amix),
and dropbear 2026.94-12 (it depends on sftp-server, and says how to install it
when it is missing). 2 new files. The dropbear it replaces moves to the older
block, and the 208 published packages are kept byte for byte. On an installed
system the order is `apkg update`, `apkg upgrade`, `apkg install sftp-server`.
The lock is the one the build wrote, at amix 5f285c3f, whose `carried-1.1`
names the replaced version. Its lock:

- `amix-1.1-2026-12-13-published.lock` (sha256 `840afddcd3ad3db75ec875ff4511c20db5a9599d56d31584865d67eff1439b5a`):
  the record of what `http://pkg.amigaux.org/1.1` holds with this update
  (catalog md5 `22328d2b12b830d73e1de2c7a2de9a62`), the build on the tree of
  the second 2026-12-11 update. Its `previous` line is the digest of that
  tree's catalog, and it has no lines for the media.

## A point release: 1.1.5

1.1.5 is built the same way, at amix d16e5ee5, on the published tree as served
after the 2026-12-17 update (catalog md5 `18486df226ee10bf84d14ac1401ed5b2`).
Against it, it adds amix-base 1.0-55, gmp 6.3.0-1, new (contributed by
SonnyJim), kbootset 1.1.0.261221-52, z3660eth-k30 and z3660eth-k46 1.0.0-14,
and z3660scsi-k30 and z3660scsi-k46 1.0.0-10: 7 new files. The versions they
replace move to the older block, and the other 226 published packages are kept
byte for byte. Its lock:

- `amix-1.1.5-published.lock` (sha256 `1bd6e3906387a8b852b6fe104b83ed5a59934b4364f4b5bb48dac19beb1dbec2`):
  the record of what `http://pkg.amigaux.org/1.1` holds with 1.1.5 (catalog md5
  `79db8cd9c5e2904514f314081cdcfd63`), the build on the published 2026-12-17
  tree. Its `previous` line is the digest of the 2026-12-17 catalog.

1.1.5 also has new install media, published as the release `1.1.5` of
`amigaux/amix-media`. The build ran the media step, so the lock has their
lines (`media-tools`, `media-epoch` and a `media` line per file). The media
start from the RAM-disk images of the `media-ramdisk-1.1.5` distfiles. The
ready installed disk images are made from these media in emulation and have
no lines.

## A point release: 1.1.6

1.1.6 is built the same way, at amix ca91a56b, on the published tree as served
after the second 2026-12-23 update (catalog md5
`c6ffedd6dfe1692ac88b43864e860511`). Against it, it adds amix-base 1.0-61: 1
new file. The version it replaces moves to the older block, and the other 241
published packages are kept byte for byte. Its lock:

- `amix-1.1.6-published.lock` (sha256 `1622d0a0cc8136d26c97dfc870efaacd554b815a5b7779ddce51cc2b667899c5`):
  the record of what `http://pkg.amigaux.org/1.1` holds with 1.1.6 (catalog md5
  `893224e5382251a725e4e35b7796db3f`), the build on the tree of the second
  2026-12-23 update. Its `previous` line is the digest of that tree's catalog.

1.1.6 also has new install media, published as the release `1.1.6` of
`amigaux/amix-media`. They start from the netinstall RAM-disk images of the
`media-ramdisk-1.1.6` distfiles, made from this build's tree. The build itself
ran the media step on the `media-ramdisk-1.1.5` images, so the lock's `media`
lines for the boot floppies and the Z3660 boot disk are the published files,
and those for the two CDs are not: the release's `SHA256SUMS` has the
published CDs. The ready installed disk images are made from the media in
emulation and have no lines.

## The format

Text, one item per line, fields separated by single spaces. The first line
says which format it is. The head comes next, then sections in a fixed order,
each sorted in C order, so one build has one lock.

```
#amix-lock 1
amix <commit>                         the amix commit built
epoch package-version (...)           the epoch rule
dirty <sha256>                        only when tracked files differ from the commit
image <sha256>|host                   the build container's /opt/amix/TOOLCHAIN.sha256, or "host"
media-tools <sha256>                  the media image's /opt/amix-media/TOOLS, when the media step ran
media-epoch <seconds>                 the media's dates (SOURCE_DATE_EPOCH, else the commit's time), when it ran
previous <sha256>                     the catalog of the published tree the release is built on (RELEASE_PREVIOUS)

pin <path> <URL> <commit>             every one-line .pin in the checkout
pin <path> sha256 <sha256>            a .pin of another format, by its digest
distfile <path> <URL> <sha256> [<URL>...]
                                      every .distfile, as written: the original
                                      site, the sha256, then our copy
system <path> <sha256>                system/MANIFEST.sha256, system/SYMLINKS, system/stock-1.1.assets,
                                      release/carried-1.1
stock userland <name>-<version> <path> <sha256> [patched <sha256>]
                                      each amix-system file a userland package carries:
                                      copied (STOCK_ETC), or patched by its stage hook
                                      (STOCK_PATCHED); from the recipe's BUILD.txt
source userland <name>-<version> <pin> <URL> <commit> <path> digest <sha256>
                                      each directory of a pinned fork a userland package
                                      copies into its source (FORKDIRS): the path in the
                                      fork and the digest of its files; from BUILD.txt
compat userland <name>-<version> <call> sha256 <sha256>
compat userland <name>-<version> include/ digest <sha256>
                                      each shared source of a missing libc call a
                                      userland package is built with (COMPAT,
                                      build/pkg/common/compat), and the digest of the
                                      headers it sees; from BUILD.txt. check-packages
                                      refuses a published version whose records differ

kit <line> <kabi> <manifest> <norev> KIT_REV=<c> PORT_REV=<c>|-
                                      out/kit/kit.digests, verbatim (kernel/dlm)
kernel <line> <path> <sha256>         each file of a kernel cut, as its hook prints it
                                      (out/kernels/<line>.list; the cut of record's sums)
module <line>/<name> <sha256>         out/modules
pkg kspace|userland|apkg|release/<rel> <file> <size> <sha256>
                                      out/{kspace,userland}/pkgs, out/apkg, and
                                      out/release/<rel>/pkgs (base/, stock/ below it)
beside kspace|apkg <path> <size> <sha256>
                                      out/<space>/beside: what a recipe builds beside
                                      its packages, for the media
catalog kspace|userland|release/<rel> md5 <md5> sha256 <sha256>
                                      the catalog (its md5 names it); catalog.md5 must agree
media <path> <size> <sha256>          out/media

exception <name> <why>                what the proof does not compare byte for byte
```

The exceptions are the kits' revision lines (`kit.conf` and `NOTICE` name the
commits, so across commits the kit's `norev` digest is the one compared) and the installed
disk and SD images (bench-built, proven by their contents). A release is built from a clean commit: a lock with a `dirty`
line is not one of record.

## Packages that ship together

`together-<release>` lists pairs a release tree must carry together, one rule a
line: `<name> <version>: needs <name> <version>`. When the release catalog's live
row for the first name is at least its version, the second's must be at least
its version, or the release step refuses the tree (`build/release-together`,
versions in apkg's order). A module's own kbootset floor is not listed here: its
catalog row carries it (`kbootset=`).

## What a release's packages are

Every live package rebuilds at the release's commit. Every published version
stays, so a repository also holds older versions, which that commit does not
build. `carried-<release>` lists them: each file, its sha256 and the commit whose
make dist builds it. For 1.1, 24 of the 25 came out byte for byte at their commit:
the b97a720 rows once, on one local machine, the 6029ab5 rows in the proof there
(two clones, two file systems). x11r63-6.3-7 does so only on the file system it was
built on, as `carried-1.1` says. `build/dist-proof` does not rebuild them. `make lock`
refuses a tree whose older versions are not exactly those, by name and sha256.
`build/pkg/check-carried` refuses it sooner, at the commit that bumps a published
version without adding its line, from the versions the recipes declare (`make -C
build test` runs it): on master the line is for the version a bump replaces; on
next, for every published version next has moved past, the master releases' too.
For what the proof has shown of the live packages, see `docs/BUILDING.md`.
The stock packages are Commodore's: they are
checked by `userland/pkgtools/tools/repo/stock-<release>.lock`, not built.
