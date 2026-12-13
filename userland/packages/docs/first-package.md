# Your first package

This page takes one upstream tarball to a package recipe in `userland/packages/<name>/`, in the
order you write the files. It assumes a configure-style C program built with GCC 14, the default.
What GCC 14 and Amix do to a port is in [`porting.md`](porting.md) §0; every `package.sh` key, the
hooks and the gates are in [`build/pkg/README.md`](../../../build/pkg/README.md).

The commands run from the top of an amix checkout.

## 1. Check your set-up

You need docker and a full clone (no `--depth`). Build an existing package first:

```sh
system/fetch-amix-system ../amix-system      # the Commodore system files, checked
make tools SYSTEM=../amix-system             # the build container
make recipes/grep SYSTEM=../amix-system
```

For a pull request, work in a clone of your fork and on a branch, never on `master`:
`git checkout -b add-foo master`
([the git steps](../CONTRIBUTING.md#the-git-steps-from-a-fork)).

What the host needs is in [`docs/BUILDING.md`](../../../docs/BUILDING.md#what-you-need). A build
leaves:

| Path | What |
|---|---|
| `out/build/userland/<name>.log` | the whole build log: fetch, patches, configure, make, gates, roll |
| `out/build/userland/<name>/` | `configure.log`, `make.log`, the work tree `work/<SRCDIR>/`, the staged payload `dest/`, `BUILD.txt` |
| `out/build/userland/<name>/src/` | the fetched tarball |
| `out/userland/pkgs/<PKG>-<VERSION>-<PKGREV>.pkg` | the rolled package |

Each run starts again from the tarball: it unpacks a fresh tree, applies the patches, configures
and builds. `make recipes/<name>` first builds every package the recipe's `BUILD_DEPENDS` names,
unless its last build still holds ([what is built again](../README.md#what-is-built-again)).

## 2. Choose the tool and its name

- Read [`porting.md`](porting.md) §0.3 and §0.7 against the program: libc functions Amix lacks (most
  are a word in `package.sh`'s [`COMPAT`](../README.md#calls-that-amixs-libc-lacks-compat)), wide
  characters, large files, locales. A program that needs many of them may be easier in an older
  release (§4).
- `NAME` is the catalog name and the directory's name. `PKG`, the SVR4 package instance, is at
  most 9 characters. [`../INDEX.md`](../INDEX.md) lists the names taken.

## 3. Get the source and its sha256

```sh
curl -LO https://ftp.gnu.org/gnu/foo/foo-1.2.tar.gz
sha256sum foo-1.2.tar.gz
```

`URL` is the upstream site's address of a `.tar.gz`, `.tgz`, `.tar.bz2` or `.tar.xz`, and `SHA256`
is its digest in 64 lowercase hex digits. The build checks the digest before it unpacks anything.
If the tarball does not unpack to `<NAME>-<VERSION>/`, set `SRCDIR` to the directory it does
unpack to. The build also knows a fallback copy of each source on `amigaux/amix-distfiles`; a
maintainer uploads it, so for a new `URL` the CI job that checks those copies, "source copies of
changed pins", stays red until then.

## 4. The skeleton

Three files are enough for a configure-style program. Replace `foo` and the values.

`foo/package.sh` holds assignments only:

```sh
# package.sh -- foo 1.2; assignments only.
NAME=foo
PKG=foo
VERSION=1.2
PKGREV=1
SUMMARY="foo 1.2 - what it does, in one line"
DESC="foo 1.2 under /opt/amix: what it adds over stock Amix, in one line."
CATEGORY=utility
SET=extra
LICENSE=GPL-3.0-or-later
URL=https://ftp.gnu.org/gnu/foo/foo-1.2.tar.gz
SHA256=0000000000000000000000000000000000000000000000000000000000000000
STYLE=configure
TOOLCHAIN=gcc14
PREFIX=/opt/amix
DEPENDS=""
BUILD_DEPENDS=""
COMPAT=""                # missing libc calls, e.g. "strtoll mkstemp"
```

- **Required:** `NAME`, `PKG`, `VERSION`, `PKGREV` (digits only), `SUMMARY`, `DESC`, `CATEGORY`,
  `SET`, `LICENSE`, and `URL` with `SHA256` unless the source is in the tree. The last six lines
  above are the defaults written out.
- `SUMMARY` and `DESC` are one line each, without `|`.
- **`CATEGORY`** is one of: system, network, utility, archive, library, shell, language, text,
  editor, documentation, development, multimedia, x11, games, source. Pick the one a user would
  browse for.
- **`SET`** is `extra` for added userland. `base` is in every install; it holds what a machine
  boots and runs with (the base system, its runtime libraries, fixes to stock programs).
- **`LICENSE`** is an SPDX identifier or expression (`GPL-2.0-or-later`,
  `"GPL-3.0-or-later OR BSD-2-Clause"`, `"MIT AND X11"`).

`foo/build.sh` defines hooks only:

```sh
# build.sh -- foo hooks for build/pkg/pkgbuild.sh; the reasons are in README.md.

configure_args() {
	echo --disable-largefile
}

stage() {
	mkdir -p "$DEST$PREFIX/bin" "$DEST$PREFIX/man/man1" "$DEST$PREFIX/doc/foo"
	cp src/foo "$DEST$PREFIX/bin/foo"
	cp doc/foo.1 "$DEST$PREFIX/man/man1/foo.1"
	cp COPYING README "$DEST$PREFIX/doc/foo/"
	chmod 0755 "$DEST$PREFIX/bin/foo"
	chmod 0644 "$DEST$PREFIX/man/man1/foo.1" "$DEST$PREFIX/doc/foo"/*
	# man pages: /opt/amix/man/<sect>/<name> and whatis.d (docs/man-pages.md)
	. "$HERE/../tools/manpages.sh"
	amix_man_relayout
	amix_man_whatis
}
```

`stage` is required: without it the build stops with `build.sh defines no stage hook`. It copies
the payload into `$DEST` with the binaries unstripped; the driver checks and strips them. The
upstream licence text goes under `$PREFIX/doc/<tool>/`.

`foo/prototype` lists the payload, written by hand:

```
# prototype -- foo 1.2 under /opt/amix (written by hand).
i pkginfo
d none /opt 0755 root sys
d none /opt/amix 0755 root sys
d none /opt/amix/bin 0755 root sys
f none /opt/amix/bin/foo 0755 root bin
d none /opt/amix/man 0755 root sys
d none /opt/amix/man/1 0755 root sys
f none /opt/amix/man/1/foo 0644 root bin
d none /opt/amix/man/whatis.d 0755 root sys
f none /opt/amix/man/whatis.d/foo 0644 root bin
d none /opt/amix/doc 0755 root sys
d none /opt/amix/doc/foo 0755 root sys
f none /opt/amix/doc/foo/COPYING 0644 root bin
f none /opt/amix/doc/foo/README 0644 root bin
```

Then check the metadata and build:

```sh
python3 -I build/pkg/pkgmeta check userland/packages/foo
make recipes/foo SYSTEM=../amix-system
```

Until the directory is committed, the build is a draft; why, and when to commit, is in
[section 11](#11-the-epoch-the-first-build-is-a-draft).

## 5. The hooks, in the order they run

| Phase | Hook | Style | What it does |
|---|---|---|---|
| configure | `pre_configure` | configure | export configure seeds (`ac_cv_…`) and other settings |
| configure | `configure_args` | configure | `echo` extra `./configure` arguments |
| configure | `post_configure` | configure | check `config.h` and what configure found |
| build | `make_args` | configure, make | `echo` extra make arguments or targets |
| build | `build` | hooks | configure and build yourself; append every compile line to `$BUILD/make.log` |
| build | `post_build` | all | check the build |
| stage | `stage` | all, required | copy the payload into `$DEST` |

All hooks run in the source tree. `STYLE=make` is for a plain Makefile: it passes `CC`, `AR`,
`RANLIB` and `CFLAGS` on make's command line. `STYLE=hooks` is for anything else (`zlib`,
`regex`); its `build` hook must log its compile lines, because the gates read `make.log`.

`build.sh` may also set these variables, all empty by default. They go in `build.sh` only: a
`package.sh` that sets one is refused before anything is built.

- `EXTRA_CFLAGS`: added to configure's and make's `CFLAGS`;
- `MAKE_CFLAGS`: added to make's only; `-include $AMIX_GCC14_DECLS` goes here
  ([`porting.md`](porting.md) §0.2);
- `ASM_REVIEWED`: why the assembly files in the source tree are safe (§0.7);
- `ZERO_OK`: payload paths allowed to be empty files;
- `AMIX_LL_PRINTF_REVIEWED`: why the 64-bit `printf` formats are safe (§0.4).

**Variables a hook may use.** At the top of `build.sh`: every `package.sh` key (`$NAME`, `$VERSION`,
`$PREFIX`, …), `$HERE` (the package directory), `$COMMON` (`build/pkg/common`), `$REPO` (the
checkout), `$VARIANT` (`static` or `shared`), and the toolchain: `$CC`, `$CXX`, `$AR`, `$RANLIB`,
`$LD`, `$NM`, `$STRIP`, `$OBJDUMP`, `$READELF`, `$AMIX_CFLAGS`, `$AMIX_SYSROOT`, `$AMIX_BUILD_ROOT`,
`$AMIX_GCC14_DECLS`. Inside a hook, also `$BUILD` (this build's directory), `$TREE` (the source
tree), `$DEST` (the staging root) and the function `dep_tree`. These four are set after `build.sh`
is read, so use them only inside hooks. The same goes for `$AMIX_COMPAT_LIB` and
`$AMIX_COMPAT_CPPFLAGS`, the archive and the header flags of the `COMPAT` calls, which a
configure-style build gets without your help.

## 6. Patches

A patch is a unified diff in `patches/`, applied in name order (`01-…`, `02-…`) from the top of
the source tree with `patch -p$PATCH_STRIP --batch --fuzz=0`. Fuzz 0 means the context lines must
match exactly; a shifted line number is fine. A patch that does not apply stops the build with
`patch 01-….patch did not apply cleanly`.

Make one in a scratch directory of your own, from a fresh copy of the tarball:

```sh
tar xzf foo-1.2.tar.gz
cp -R foo-1.2 foo-1.2.orig
# edit foo-1.2/...
diff -ru foo-1.2.orig foo-1.2 > userland/packages/foo/patches/01-what-it-fixes.patch
```

That diff names `foo-1.2.orig/src/x.c` and `foo-1.2/src/x.c`, so it applies with the default
`PATCH_STRIP=1`. A diff whose file names start at the tree's top (`src/x.c`) needs `PATCH_STRIP=0`
in `package.sh`. Put the reason for each patch in its header, above the first `---` line, where
`patch` ignores it. The build's own copy of the tree, `out/build/userland/<name>/work/<SRCDIR>/`,
is unpacked again on every run, so do not edit it.

## 7. Another package's headers and libraries: BUILD_DEPENDS

A recipe that compiles against another package names it in `BUILD_DEPENDS`. The build then
builds that package first, and its staged tree is `$AMIX_BUILD_ROOT/<dep>/dest`. Inside a hook,
`$(dep_tree <dep>)` gives the same directory, or the dependency's shared variant's when this is
the shared variant and that was built:

```sh
pre_configure() {
	NC="$(dep_tree ncurses)/dest$PREFIX"
	export CPPFLAGS="-I$NC/include/ncurses -I$NC/include" LDFLAGS="-L$NC/lib"
}
```

At the top of `build.sh`, write `$AMIX_BUILD_ROOT/ncurses/dest$PREFIX` instead (`vim/build.sh`
does). Never point a build at `/opt/amix/include` or `/opt/amix/lib`: those are the build host's
paths.

- **A static library** (`libncurses.a`, `libz.a`) is copied into the binary: the dependency goes
  in `BUILD_DEPENDS` only (`vim`, `python3`, `libzz9k`). `vim` links `libncurses.a`, so its
  `package.sh` has `BUILD_DEPENDS="ncurses"` and `DEPENDS=""`. Naming the library in `DEPENDS`
  as well would make the package manager install the library's package with the program, though
  nothing on the box uses it.
- **A shared library** is needed at run time: the dependency goes in `BUILD_DEPENDS` and in
  `DEPENDS`, and the program is linked with `-Wl,-rpath,/opt/amix/lib` so the box finds it. The
  build checks that every `NEEDED` library is found through the `RPATH` in the package, its
  `BUILD_DEPENDS` or the sysroot.
- **The GCC 14 runtimes.** A binary that needs `libamixrt.so.1` must name `amixrt` in `DEPENDS`,
  and one that needs `libstdc++.so.6` must name `cxxrt`. A `DEPENDS` word may carry a floor,
  `amixrt>=1.0-5`; `BUILD_DEPENDS` takes names only.

## 8. Writing the prototype

Each line is `<type> <class> <path> <mode> <owner> <group>`; the class is `none` unless the
package has config files (`CONFFILES`, in [`build/pkg/README.md`](../../../build/pkg/README.md)).

| Type | Meaning |
|---|---|
| `f` | a file |
| `d` | a directory |
| `s` | a symbolic link, `s none /opt/amix/bin/bar=/opt/amix/bin/foo`; the target must be absolute, because the stock `pkgadd` mangles a relative one |
| `l` | a hard link, written the same way |
| `e` | a config file the administrator edits; it must be listed in `CONFFILES` (an `f` line listed there works too) |
| `i` | `i pkginfo`, which you write yourself (the file it names is generated from `package.sh`), and any install script `INSTALL_SCRIPTS` lists |

- Files are `root bin`, directories `root sys`.
- The shared directories, `/opt`, `/opt/amix`, `/opt/amix/doc`, `/opt/amix/man`, its section
  directories, `whatis.d` and `replaces.d`, must be exactly `0755 root sys`: many packages declare them, and the
  stock `pkgadd` stops on any difference.
- Everything goes under `PREFIX`, `/opt/amix/man`, `/etc` or `/var`; a package that must
  install elsewhere names that path in `SYSTEM_PATHS`.
- **Names and s5.** The stock s5 filesystem keeps 14 bytes of a name. If any file or directory
  name in the package is longer, the build marks the package UFS-only (`APKG_FSTYPE=ufs` in its
  pkginfo) and apkg will not install it on s5. Keep every name within 14 bytes where you can.

The easy way to write it: build once, and read the failure. The build compares the prototype with
the staged tree and lists the difference, prototype-only paths on the left and staged-only paths
on the right:

```
[FAIL] prototype and staged tree differ (left: prototype only, right: staged only):
/opt/amix/doc/foo/README
	/opt/amix/man/1/bar
```

Here the prototype lists a README the stage hook did not copy, and the stage hook made a page the
prototype lacks. Add each staged path with its type, mode and owner, or stop staging it. The build compares paths
only; the modes in the package are the prototype's.

## 9. Man pages, the smoke test and the README

**Man pages.** Every command and config file ships a page, laid out as
`/opt/amix/man/<sect>/<name>` with a `whatis.d/<PKG>` fragment. `tools/manpages.sh` does the
layout; write a page of your own where upstream has none. The rules are in
[`man-pages.md`](man-pages.md). A missing page is a warning in `pkgmeta check`, not a failure.

> **Warning: `pkgmeta check` does not report upstream's layout as wrong.** A page staged the way
> upstream installs it, `$PREFIX/man/man1/<name>.1`, counts as a page, and nothing in the build
> complains, but the box's `man` does not find it there. Move it to its place in `stage()`
> with the last three lines of the skeleton's hook (section 4):
>
> ```sh
> . "$HERE/../tools/manpages.sh"
> amix_man_relayout
> amix_man_whatis
> ```
>
> and list `/opt/amix/man/<sect>/<name>` and `/opt/amix/man/whatis.d/<PKG>` in the prototype. For
> one section 1 page:
>
> ```
> d none /opt/amix/man/1 0755 root sys
> f none /opt/amix/man/1/foo 0644 root bin
> d none /opt/amix/man/whatis.d 0755 root sys
> f none /opt/amix/man/whatis.d/foo 0644 root bin
> ```
>
> with `d none /opt/amix/man 0755 root sys` above them, as in the skeleton.

**The smoke test**, `tests/smoke.sh`, runs on an Amix box as root after the package is installed.
`tests/smoke.sh` is required in every new package, also in a first pull request; only running it
on an Amix system is optional there, as the maintainers run it when they merge. (Some older
packages, mostly libraries, predate this and have none.) For a small tool, five lines are enough:

```sh
#!/bin/sh
#     sh tests/smoke.sh
out=`echo hello | /opt/amix/bin/foo`
if [ "$out" = "HELLO" ]; then echo "RES ok foo prints HELLO"; echo "RES smoke PASS"
else echo "RES FAIL foo printed: $out"; echo "RES smoke FAIL 1"; fi
```

For a library, check that its files are installed, or run a small test program the package
builds and ships beside the test. The rules for a longer test:

- Write it for the 1992 pre-POSIX Bourne shell: backticks, `expr`, no `$(...)`, no `grep -q`, no
  `local` ([`porting.md`](porting.md) §3.6).
- Give it the usage line `#     sh tests/smoke.sh`: it then runs from the package's staged
  directory, beside `tests/`.
- Check what the program prints or writes, not only its exit status.
- Print one `RES ok …` or `RES FAIL …` line per check, and end with `RES smoke PASS` or
  `RES smoke FAIL <n>` (`bzip2/tests/smoke.sh`).
- Test data: `tests/fixtures` lists files of the source tree to copy beside the test (upstream's
  test vectors), and `tests/mkfixture.py` makes `tests/fixture.tar` on the host.

After `make recipes/<name>`,
`AMIX_BUILD_ROOT=out/build/userland sh userland/packages/tools/pkg-smoke/prepare.sh userland/packages/<name>`
stages the package, its tests and an admin file in `out/pkg-smoke/stage/`; copy that directory to
the box's `/tmp/pks`, where `sh guest.sh /tmp/pks` installs the package, runs `pkgchk` and the
smoke test, and removes it again. Running that on an emulated Amix, from the download to the lines
for your pull request, is in [`testing.md`](testing.md).

**The README** says what the port needed and why, for the next person who changes it. The recipes
use these sections (`bzip2/README.md`, `rsync/README.md`):

1. one paragraph: what the package installs and what it adds over stock Amix; who maintains the
   port;
2. **Version**: which release and why, the source and its provenance;
3. **Patches**: one line per patch;
4. **Configure** or **Build notes**: each seed, flag and hook, with its reason;
5. **Linkage**: what the binaries need at run time;
6. **Limits**: what does not work, or was left out;
7. **Gates** and **Test result**: what the build checks, and what you ran on a box. The **Test
   result** section is required, and one line is enough. In a first pull request this line is
   fine: "Built with `make recipes/foo`; not run on an Amix system yet." The maintainers run the
   package on one when they merge.

## 10. Licence

Name the licence in `LICENSE` and ship its text under `/opt/amix/doc/<tool>/`, listed in the
prototype. A patch carries the licence of the program it changes.

The build checks that the payload holds a licence text: a file the prototype lists under a `doc/`
directory whose name holds `LICENSE`, `LICENCE`, `COPYING`, `COPYRIGHT` or `NOTICE`. Upstream's
text under another name is named in `package.sh`: `LICENSE_TEXT=/opt/amix/doc/foo/README`.

**When upstream ships no licence file**, the build writes it. In `package.sh`:

```sh
LICENSE=MIT
LICENSE_TEXT=spdx
COPYRIGHT="Copyright (c) 2019 A. N. Author"
```

`COPYRIGHT` is upstream's own copyright line, copied from the source files' headers or the README;
several lines go one a line inside the quotes. The build then writes `/opt/amix/doc/foo/LICENSE`
from the SPDX text of the licence, with `COPYRIGHT` in place of the template's holder line (MIT,
BSD, ISC; required there) or above the text (GPL, LGPL, Zlib), and lists it in the package itself:
do not copy it in `stage()`, and do not list it in the prototype. For `A AND B` or `A OR B` it
writes each text in turn. The licences it has a text for are listed in
[`build/pkg/licenses/README.md`](../../../build/pkg/licenses/README.md).

For any other licence (a `LicenseRef-` of upstream's own, an expression with `WITH`), write the
file yourself as `foo/files/LICENSE`:

1. take the licence's text from the SPDX list (`https://spdx.org/licenses/<identifier>.html`, the
   identifier you put in `LICENSE`);
2. head it with upstream's own copyright line, copied from the source files' headers or the
   README (in an MIT or BSD text it replaces the template's `<year> <copyright holders>` line);
3. install it in `stage()`:
   `cp "$HERE/files/LICENSE" "$DEST$PREFIX/doc/foo/LICENSE"`;
4. list it with one prototype line: `f none /opt/amix/doc/foo/LICENSE 0644 root bin`.

Say in the README where the copyright line came from. `INDEX.md`, generated from each
`LICENSE`, lists every package's licence; [`../NOTICE`](../NOTICE) names the third-party licences
in one paragraph. Leave both files alone in your pull request: the maintainers regenerate
`INDEX.md` and add the package's licence to `NOTICE` when they merge it.

## 11. The epoch: the first build is a draft

Every time stamp in a rolled package is the package's **epoch**: `SOURCE_EPOCH` in `package.sh`,
or else the time of the last commit that changed the package directory. A new directory with no
commit has neither, so until you commit it, `make recipes/foo` builds a **draft**: every time stamp
is 2000-01-01, the build log says

```
  epoch   946684800 (draft: userland/packages/foo has no commit yet)
=== foo 1.2-1 built as a DRAFT: commit the directory and build again for a build of record ===
```

the package's `PSTAMP` (`pkginfo -l` on the box) ends in `-draft`, and its `BUILD.txt` has a line
`draft no-commit`. A draft installs and runs like any build, so try the package with it. It is
never a build of record: a later `make recipes/foo` builds it again, and `make userland`,
`make dist`, `make catalogs` and `make lock` refuse it.

**Step: commit the package directory before the pull request, and build it again.**

```sh
git add userland/packages/foo && git commit -m "foo 1.2: new package"
make recipes/foo SYSTEM=../amix-system
```

That build has the commit's epoch and no draft mark. After that, uncommitted edits are built as they
are, and the epoch stays at the last commit until you commit again. `make userland` and `make dist`
stop with `[FAIL] no epoch: package.sh sets no SOURCE_EPOCH and … has no commit to take it from`
on a directory with no commit. **That error is not a reason to add `SOURCE_EPOCH`**: it asks for
the commit.

**A new package does not set `SOURCE_EPOCH`.** Leave it out of `package.sh` in your first pull
request: until the version is published, its epoch is free to follow your commits, and
`make -C build check-packages` asks nothing about it. It becomes required only after the version
is published (a lock or `carried-*` list under `release/` names it), and then only if a later commit
changes the directory without a new `PKGREV`. A maintainer may pin it when the version is
published.

Once a version is published, its bytes must never change, and any later commit to the directory,
even to the README, moves the epoch. `make -C build check-packages` then refuses the recipe and
prints the number to pin. Either take a new `PKGREV`, or pin the published epoch in `package.sh` as
a literal number, in the same commit as the change. The number is the time of the commit that set
the version:

```sh
git log -1 --format=%ct -E -G '^(VERSION|PKGREV)=' -- userland/packages/foo/package.sh
```

Write it as `SOURCE_EPOCH=<that number>`, then rebuild and compare the package's md5 with the
published one: that comparison decides, as the package may have been built from a later commit.
Never write `SOURCE_EPOCH=$(git log …)` in `package.sh`: it is evaluated on every build and moves
with every commit, so it pins nothing.

## 12. Before the pull request

```sh
python3 -I build/pkg/pkgmeta check userland/packages/foo
make -C build test
```

Do not regenerate or commit `INDEX.md`, `conf/` or `NOTICE`: the maintainers do that when they
merge, because these files would conflict between open pull requests. Until then the CI job
"host tests" is red on your pull request (its `make -C build check-packages` step finds `INDEX.md`
and `conf/` stale); that is expected and nothing for you to fix. A first-time contributor's CI
runs also wait for a maintainer's approval on GitHub before they start.

To run `make -C build check-packages` yourself, regenerate the files, run it, and put them back
before you commit:

```sh
python3 -I build/pkg/pkgmeta index userland/packages userland/base/pkg -o userland/packages/INDEX.md
python3 -I build/pkg/pkgmeta fragments userland/packages userland/base/pkg -o userland/packages/conf
make -C build check-packages
git checkout -- userland/packages/INDEX.md userland/packages/conf
```

The checklist, and what the maintainers add when they merge, are in
[`../CONTRIBUTING.md`](../CONTRIBUTING.md#pull-request-checklist).
New to git? The steps from your fork to the pull request are in
[The git steps, from a fork](../CONTRIBUTING.md#the-git-steps-from-a-fork).
