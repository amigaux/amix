# build/pkg

The packaging framework. It builds a package from its package directory and
generates every piece of package metadata from that directory's `package.sh`,
so each fact about a package is written in one place.

| File | What |
|------|------|
| `pkgbuild.sh` | the driver: fetch (or copy the source in the tree), patch, configure and make (by style), the gates, stage, check the prototype, roll |
| `styles/<STYLE>.sh` | the build styles: `configure` (`./configure --host`, then make), `make` (a plain Makefile, tools given on make's command line) and `hooks` (the recipe's own `build` hook) |
| `layout.sh` | where the harness finds the toolchains, pkgtools and the build output in this checkout |
| `hosttools.sh` | the shared host tools (`build/hosttools`) first on a recipe's `PATH`, and the gate that the recipe used them |
| `common/` | the harness: environment, fetcher, gates and roll |
| `common/compat/`, `common/compat.sh` | the `COMPAT` calls: one source file a call, with its test, and the headers that declare them; the step that builds a package's archive and checks what its binaries took |
| `compatmeta` | checks `common/compat/` and answers for one package: the calls it takes, their digests, headers and notices |
| `pkgmeta` | checks `package.sh` and writes pkginfo, the catalog line, our catalog configuration lines and the index; also the one-version guard |
| `stock-pages` | the page names of the stock man index (names only), for the man-page warning; `pkgmeta stock-pages <whatis>` writes it |
| `check-packages` | CI's check of `userland/packages` and `userland/base/pkg`, and of the shared directories in `kernel/`'s prototypes |
| `tests/` | the host tests, `make -C build test` |

## The package directory

```
<name>/
  package.sh        the metadata: KEY=value assignments only
  build.sh          hooks only; required, as it holds the stage hook (below)
  src/              our own source, when there is no upstream tarball
  prototype         the hand-written SVR4 payload, with an `i pkginfo' line;
                    the pkginfo file it names is generated from package.sh
  postinstall ...   install scripts of its own, when INSTALL_SCRIPTS names them
  patches/*.patch   applied in name order, each with its reason in its header
  files/            files the stage hook installs as they are (a licence text,
                    a config)
  tests/smoke.sh    the on-box acceptance test
  README.md         porting decisions
```

`package.sh` keys, required unless a default is shown:

| Key | What |
|-----|------|
| `NAME` | the catalog name; the directory's name |
| `PKG` | the SVR4 package instance, at most 9 characters (stock `pkgadd` drops longer names without a word) |
| `VERSION`, `PKGREV` | the upstream version and the package revision; the package's version is `VERSION-PKGREV` |
| `SUMMARY` | one line; pkginfo `NAME` and the catalog description |
| `DESC` | one line; pkginfo `DESC` |
| `APKG_DESC=""` | one line; when set, pkginfo `APKG_DESC` (after `PSTAMP`), which the catalog description takes in place of `SUMMARY` |
| `CATEGORY` | one of the catalog groups: system, network, utility, archive, library, shell, language, text, editor, documentation, development, multimedia, x11, games, source |
| `SET` | the sets the package belongs to, space-separated: base, minimal, standard, full, developer, x11, extra. `base` is in every install, beside whichever set is chosen |
| `LICENSE` | an SPDX identifier or expression (`GPL-3.0-or-later OR BSD-2-Clause`); checked as non-empty only |
| `LICENSE_TEXT=""` | where the payload's licence text comes from. Empty: upstream's, which the stage hook installs and the prototype lists as an `f` line under a `doc/` directory whose file name holds `LICENSE`, `LICENCE`, `COPYING`, `COPYRIGHT` or `NOTICE` (the driver's `COMPAT-NOTICES` aside). Payload paths: upstream's text under another name, each an `f` line of the prototype (libjpeg's `README`). `spdx`: upstream ships none, and the driver writes `<PREFIX>/doc/<NAME>/LICENSE` after the stage hook from [`licenses/`](licenses/README.md), the texts of `LICENSE`'s identifiers, and adds its lines to the prototype; the stage hook must not stage it, nor the prototype list it. `LICENSE` is then identifiers joined by one of `AND` or `OR` (each text in turn, under its identifier), without `WITH` or a `LicenseRef-`. Every build checks that the payload holds the text, not empty |
| `COPYRIGHT=""` | with `LICENSE_TEXT=spdx` only: upstream's copyright lines, one a line, copied from its source files or README. They take the place of the holder line of an MIT, BSD-2-Clause, BSD-3-Clause or ISC text, which requires them, and head a text without one (GPL, LGPL, Zlib) |
| `URL`, `SHA256` | the source tarball and its sha256; neither, when the source is in the tree |
| `SRCPKG=""` | build from another package's `src/` (`amix-benchmark-gcc14` from `amix-benchmark`) |
| `FORKPIN=""` | build from a fork that a pin file in the checkout names (`kernel/drivers/z3660rtg/z3660rtg.pin`, `<url> <40-hex commit>`): the `git archive` of that commit, fetched by hash into `out/cache/forks/<name>` (`xztop` from amix-z3660rtg). No `URL`, `SHA256` or `src/` beside it |
| `FORKDIRS=""` | directories of pinned forks added to the source, whatever it is: triples `<pin file> <path in the fork> <path in the tree>`, space- or newline-separated (`userland/packages/x11r6.3/xrtg-amix.pin x11r6.3/hw/amix/rtg/va2000 programs/Xserver/hw/amix/rtg/va2000`). After the source is unpacked and before the patches (so a patch can wire a copied directory in), each is the `git archive` of that path at the pin's commit, fetched by hash into `out/cache/forks/<pin name>` as for `FORKPIN`. A path in the tree that already exists, or a path in the fork that is not a directory with files, is refused. `BUILD.txt` and the lock name each: `source <pin> <url> <commit> <path in the fork> digest <sha256 of its files>` |
| `STYLE=configure` | `styles/<STYLE>.sh` |
| `TOOLCHAIN=gcc14` | `gcc14`, or `period` (gcc-cross-amix) for a tool that must link only the stock libraries, or `none` for a script-only package that compiles nothing: no compiler gates, every compiler is `common/nocc`, which refuses to run, and the build is refused if its make.log shows a compile or link line or its payload holds an object |
| `PREFIX=/opt/amix` | the install prefix |
| `SYSTEM_PATHS=""` | the paths outside `PREFIX`, `/opt/amix/man`, `/etc` and `/var` that the package may own, space-separated: each a directory (everything under it) or a file, at least two levels deep (`/usr/sbin`, `/usr/bin/patch`); one level deep only for a mount point, a single `d` line with nothing under it (cdfs's `/cdrom`). For a base package's boot-path tools; a package without it stays in those four trees |
| `DEPENDS=""`, `BUILD_DEPENDS=""` | catalog names, space-separated. A `DEPENDS` word may carry a floor, `name>=version` (`amixrt>=1.0-5`), the lowest version of it the package works with: it goes into the catalog line and `deps.conf` as written, apkg 0.3.14 upgrades an installed dependency below it, and an older apkg refuses the package as a missing dependency. `BUILD_DEPENDS` takes names only |
| `COMPAT=""` | the libc calls the program uses and Amix lacks, names of `common/compat/`'s members, space-separated (`strtoll mkstemp`). They are compiled into an archive of the package's own; `configure` links it by itself, `make` and `hooks` recipes name `$AMIX_COMPAT_LIB`. `TOOLCHAIN=gcc14` only. The build refuses a listed call no staged binary holds, and adds the notices file `/opt/amix/doc/<NAME>/COMPAT-NOTICES` when a binary holds one. A static library lists the calls its objects call and holds none of their code: a staged `.a` whose members leave a listed call undefined counts as using it, the build writes those calls to `$BUILD/compat-left`, and a program that links the archive lists them in its own `COMPAT`, so it holds the one copy and ships the notices; a `BUILD_DEPENDS` consumer's log names them (`COMPAT from …`) |
| `STOCK_ETC=""` | stock `/etc` files the package carries as shipped, space-separated absolute paths (`/etc/inittab`). Each is one `f` or `e` line of the prototype and a regular file of amix-system's `etc/` in `system/MANIFEST.sha256`. After the stage hook the driver copies each from the amix-system checkout (`AMIX_SYSTEM`) into the payload, refusing one whose sha256 differs from the manifest's. The bytes never enter this repository (`tools/privacy-check` refuses them), only the path |
| `STOCK_PATCHED=""` | stock files the package ships patched, space-separated `<path>=<sha256>` words (`/usr/lib/libc.so.1=f57f…`, all 64 hex digits). Each path is a regular file in `system/MANIFEST.sha256` and one `f` line of the prototype, in neither `STOCK_ETC` nor `PREBUILT`; the sha256 is what the payload's file must be after the stage hook, never the stock file's. It needs `TOOLCHAIN=period`, whose tools read stock objects. The source is amix-system: no `URL`, `FORKPIN` or `SRCPKG`, and a `src/` only if the hooks use one. Before the stage hook the driver checks the amix-system file (`AMIX_SYSTEM`) against the manifest; the hook copies it into `$DEST` and patches it; after the hook the driver requires an ELF object with exactly the listed sha256. Nothing may be compiled (a compile or link line in `make.log` is refused), every ELF of the payload must be listed, and each listed one goes through the ELF, undefined-symbol and 68060 gates and is never stripped. `BUILD.txt` and the lock name the stock and the patched sha256 |
| `MAN_REPLACES=""` | the stock binaries the package replaces and the page shown for each, `<binary path> <sect> <page name>` triples (`/usr/sbin/tar 1 heirloom-tar`). Each binary is an object of the prototype, each page `/opt/amix/man/<sect>/<page>` is in it, and so is `/opt/amix/man/replaces.d/<PKG>`, which the stage hook writes with `amix_man_replaces` (`userland/packages/tools/manpages.sh`) for amix-base's `man` (`userland/base/docs/man.md`). `check` counts such a binary as documented by its page |
| `SOURCE_EPOCH=""` | the time, in seconds, of every time stamp of the rolled datastream. Unset, the time of the last commit that changed the package directory. One version is one set of bytes in every release, so the epoch belongs to the package version, never to a release; set it when that commit time would move without a new version. A directory no commit has touched yet builds as a draft (below) |
| `PREBUILT=""` | payload paths of ELFs the package ships ready-made from the pinned GCC 14 prefix (libamixrt.so.1); each must have the sha256 of a file `common/gcc14-pin.sh` pins and is not stripped. A build that then compiles nothing skips the flags gate, and any other ELF in its payload is refused |
| `ESSENTIAL=no` | `yes` or `no`; `yes` writes `APKG_ESSENTIAL=yes` into pkginfo (after `APKG_DESC`), and apkg then refuses to remove or purge the installed package (userland/pkgtools). For the base packages a machine cannot boot without |
| `CONFFILES=""` | config files the administrator edits in place, absolute paths under `/etc`, `/var` or the package's own `PREFIX` tree (X's `/opt/amix/X11R6/lib/X11/xinit/xinitrc`), space-separated; each is an `f` (or `e`) line of the prototype. pkginfo then says `CLASSES=none conffile`, followed by any other class the prototype names, in its order (a device node whose group a conffile creates goes in a class of its own, so pkgadd makes it after that file), and the roll makes each line `e conffile` and adds userland/pkgtools' `i.conffile` and `r.conffile`, which keep an edited file and put the new default beside it as `.new` |
| `INSTALL_SCRIPTS=""` | install scripts of the package's own, space- or comma-separated, of `preinstall`, `postinstall`, `preremove` and `postremove`: pkgadd runs the first two, pkgrm the others. For what a prototype line cannot say, such as a link whose target depends on the system it is installed on. Each is a file of that name in the package directory and one `i <name>` line of the prototype (and of `prototype.shared`); the driver copies it beside pkginfo, and the roll gives it the epoch's time and a fixed mode, as everything else, so two rolls are the same bytes. `request` and `checkinstall` are refused: apkg runs `pkgadd -n`, where neither may ask. A package with scripts installs and removes without questions only through APKGENG's pkgadd and pkgrm, apkg's path; the stock ones ask the super-user scripts question (userland/pkgtools `docs/stock-pkg-system.md`), as for `CONFFILES`' class scripts, which a package may have beside these |
| `SRCDIR=$NAME-$VERSION`, `PATCH_STRIP=1` | the tree the tarball unpacks to, and `patch -p` |
| `SHARED_PKGREV=""` | the shared variant's revision, for a recipe with a `prototype.shared`: `PKGREV`, a dot and a lowercase word (`14.s`, version `6.3-14.s`). apkg compares versions split at `.` and `-`, a numeric segment against a numeric one by number and any other pair as strings, so the word is a segment of its own: above `6.3-14`, below `6.3-15`, at any width. Required with a `prototype.shared`, refused without one |
| `SHARED_SUMMARY=""`, `SHARED_DESC=""`, `SHARED_DEPENDS=""`, `SHARED_BUILD_DEPENDS=""` | the shared variant's values in place of `SUMMARY`, `DESC`, `DEPENDS` and `BUILD_DEPENDS`, where set |

`pkgmeta` reads `package.sh` by sourcing it with `/bin/sh`, exactly as the
driver does, so the two never disagree about a value.

### Variants: static and shared

A recipe that builds its libraries both ways has a `prototype.shared` beside
its `prototype`. `VARIANT` (the driver's environment; `make dist
VARIANT=static` for the whole userland) picks the variant, `shared` unless it
says `static`. The shared variant is the same package
(`PKG`, catalog name, conffiles, source and epoch) at version
`VERSION-SHARED_PKGREV`, with the `SHARED_` values, rolled from
`prototype.shared` in `<build root>/<name>-shared/`, so the static build tree
stays as it is. A `BUILD_DEPENDS` package's tree (`dep_tree`) is its
`-shared` one when the build is the shared variant and that package has a
`prototype.shared`, else its static one: a static build links static trees
only. A tree that is not built fails the build, and so does one that `make
dist` did not build or keep in the same run (it lists them in
`out/build/userland/run-trees`, `AMIX_DEP_TREES`): an older tree would be
linked without a word. So in a shared `make dist`, a package with a
`prototype.shared` that a static recipe builds against is built twice, its
shared variant for the catalog and its static one for that consumer
(`pkgmeta build-order` lists it as `<dir>#static`, before the consumer); the
static one's package goes to `out/build/userland/pkg-dep/` and never into
the catalog. The hooks see the variant as `$VARIANT` (`static` or
`shared`), and `BUILD.txt` names it. A recipe without a `prototype.shared`
builds its one variant, static, under either value, and says so. `pkgmeta
check` checks both prototypes, and `check-packages` both variants'
`BUILD_DEPENDS` order and versions. `pkginfo`, `catalog`, `fragments` and
`build-order` give the shared variant unless `--variant static` says
otherwise, so `conf/` holds the shared variant's dependencies. Being one
package, a box has one variant or the other; a catalog holds the variant
its build was made with.

A package has one source: the tarball at `URL`, a fork at the commit a
checkout pin names (`FORKPIN`), or the source in the tree. That is the
package's own `src/`, or, with `SRCPKG`, the `src/` of the package it names.
The driver copies it to the build tree, so patches and builds never touch the
checkout. `BUILD.txt` records a digest of the copy, and for a fork its URL
and commit. `STOCK_PATCHED` is a fourth case: the source is the amix-system
file, and `BUILD.txt` names it, as it names each `STOCK_ETC` file, in a
`stock` line, which the lock carries.

## build.sh: styles, hooks and variables

`build.sh` is sourced by the driver after `package.sh` and the toolchain
environment, and defines shell functions (hooks) and a few variables. The
style (`STYLE`) decides what the driver runs between them. Every hook runs in
the source tree, `$TREE`, after the patches.

| Style | Configure | Build |
|---|---|---|
| `configure` | `pre_configure`, then `CC="$CC" CPP="$AMIX_CPP" CFLAGS="$AMIX_CFLAGS $EXTRA_CFLAGS $AMIX_CONFIGURE_LENIENT" ./configure --host="$AMIX_HOST_TRIPLET" --prefix="$AMIX_PREFIX" --disable-nls $(configure_args)`, output to `configure.log`, then `post_configure` | `make CFLAGS="$AMIX_CFLAGS $EXTRA_CFLAGS $MAKE_CFLAGS" $(make_args)`, output to `make.log` |
| `make` | nothing | `make CC="$CC" AR="$AR" RANLIB="$RANLIB" CFLAGS="$AMIX_CFLAGS $EXTRA_CFLAGS $MAKE_CFLAGS" $(make_args)`, output to `make.log` |
| `hooks` | nothing | the recipe's `build` hook, which writes `make.log` itself |

With `COMPAT`, configure also gets `$AMIX_COMPAT_LIB` in `LIBS` and
`$AMIX_COMPAT_CPPFLAGS` in `CPPFLAGS`, and make the latter in `CFLAGS`.

Then, for every style: `post_build`, then `stage`.

| Hook | Default | What it is for |
|---|---|---|
| `pre_configure` | nothing | export configure seeds (`ac_cv_…=…`) and `CPPFLAGS`/`LDFLAGS` |
| `configure_args` | nothing | print extra `./configure` arguments |
| `post_configure` | nothing | check what configure decided (`config.h`) |
| `make_args` | nothing | print extra make arguments or targets |
| `build` | fails: `STYLE=hooks and build.sh defines no build hook` | `STYLE=hooks` only: configure and build. The gates read `$BUILD/make.log`, so append every compile line to it (`make … >> "$BUILD/make.log" 2>&1`) |
| `post_build` | nothing | check the build (a symbol, a size) |
| `stage` | fails: `build.sh defines no stage hook` | copy the payload into `$DEST`, unstripped: the driver strips the ELFs |

A hook that fails stops the build. `configure_args` and `make_args` run under `set -e`, in a
shell of their own, before `configure` or `make` starts, and must end with status 0: a last line
`[ … ] && echo …` whose test is false is a failure (write `if`, or `[ ! … ] || echo …`). The shell
does not report a command that fails inside an argument, as in `echo --build=$(./config.guess)`:
assign it first, `b=$(./config.guess)`, then `echo --build=$b`.

Variables `build.sh` may set, reset to empty before it is sourced. They belong in `build.sh`
only: `package.sh` setting one is refused (`pkgmeta check`, before anything is fetched or
compiled), since the reset would clear it before any hook saw it.

| Variable | Effect |
|---|---|
| `EXTRA_CFLAGS` | added to `CFLAGS` for configure and make |
| `MAKE_CFLAGS` | added to make's `CFLAGS` only; `-include $AMIX_GCC14_DECLS` goes here (configure must not see it) |
| `ASM_REVIEWED` | why the assembly files in the tree are safe; without it, any `.s` or `.S` file there, used or not, fails the build |
| `ZERO_OK` | payload paths, space-separated, that may be empty files |
| `AMIX_LL_PRINTF_REVIEWED` | why the 64-bit `printf` formats in the binaries are safe (the LLPRINTF gate) |

What a hook can read:

| Variable | What |
|---|---|
| the `package.sh` keys | `$NAME`, `$PKG`, `$VERSION`, `$PREFIX`, `$SRCDIR`, … |
| `$HERE`, `$COMMON`, `$REPO` | the package directory, `build/pkg/common`, the checkout |
| `$VARIANT` | `static` or `shared` |
| `$CC`, `$CXX`, `$AR`, `$RANLIB`, `$LD`, `$NM`, `$STRIP`, `$OBJDUMP`, `$READELF`, `$OBJCOPY` | the cross tools; `$CC` already carries the target's predefines and `-ffile-prefix-map` |
| `$AMIX_CFLAGS`, `$AMIX_CPP`, `$AMIX_SYSROOT`, `$AMIX_PREFIX`, `$AMIX_HOST_TRIPLET` | flags, preprocessor, sysroot, prefix, `--host` |
| `$AMIX_CONFIGURE_LENIENT` | the `-Wno-error=…` flags for configure only |
| `$AMIX_GCC14_DECLS`, `$AMIX_GCC14_RPCGEN` | headers to `-include` in make's compiles: the declarations the stock headers lack, and what rpcgen's output needs besides (`common/gcc14/`) |
| `$AMIX_BUILD_ROOT` | where every package builds; a `BUILD_DEPENDS` package's staged tree is `$AMIX_BUILD_ROOT/<name>/dest` |
| `$BUILD`, `$TREE`, `$DEST` | this build's directory, the source tree, the staging root; set after `build.sh` is read, so use them inside hooks only |
| `$AMIX_COMPAT_LIB`, `$AMIX_COMPAT_CPPFLAGS` | with `COMPAT`: the calls' archive with the libraries it needs, and the flags for its headers; empty until after `build.sh` is read, so inside hooks only |
| `dep_tree <name>` | a function: `$AMIX_BUILD_ROOT/<name>-shared` when this is the shared variant and `<name>` has a `prototype.shared`, else `$AMIX_BUILD_ROOT/<name>`; add `/dest$PREFIX` for its include and lib directories. A tree that is not built, or that the run did not build or keep, fails the build |
| `amix_dep_shlibs [--for <path>]... <name> <library path>...` | a function (`common/deplibs.sh`): links `<name>`'s staged shared libraries, given by their paths on the box (`/opt/amix/lib/libcrypto.so.3`), from one link directory of this build; see below |
| `$AMIX_DEPLIBS_DIR`, `$AMIX_DEPLIBS_LDFLAGS`, `$AMIX_DEPLIBS_RPATH`, `$AMIX_DEPLIBS_RPATH_LINK` | after `amix_dep_shlibs`: the link directory, its `-L`, `-Wl,-rpath,` of the libraries' directories on the box, and the directory's `-Wl,-rpath-link,` |

A static library a package links in needs its package in `BUILD_DEPENDS`
only; a shared one also in `DEPENDS`, and the binary needs an RPATH under
`/opt/amix` or `/usr` (`-Wl,-rpath,/opt/amix/lib`). The walk-through is
`userland/packages/docs/first-package.md`. When that static library's
package lists `COMPAT` calls its objects call, the program lists those it
links in its own `COMPAT` (the build log's `COMPAT from <name>` line names
them) and puts `$AMIX_COMPAT_LIB` after the library on the link line.

**Linking a dependency's shared library.** A staged `lib<name>.so` is a link
to the library's path on the box (`/opt/amix/lib/libcrypto.so.3`), which
points nowhere in the build, so `ld` skips it and takes `lib<name>.a` from
the same directory without a word: the program comes out static, and only
its `NEEDED` list shows it. A hook that links the shared library calls

```sh
amix_dep_shlibs openssl /opt/amix/lib/libcrypto.so.3 /opt/amix/lib/libssl.so.3
export LDFLAGS="$AMIX_DEPLIBS_LDFLAGS $LDFLAGS $AMIX_DEPLIBS_RPATH"
```

`amix_dep_shlibs` refuses a package that is not in `BUILD_DEPENDS`, and a
path whose file in the package's tree (`dep_tree`, links followed inside the
tree) is not a shared object of that `SONAME`: a tree with only the static
archive fails the build there. Its link directory holds the `SONAME` and the
`lib<name>.so` link and no archive; `$AMIX_DEPLIBS_LDFLAGS` goes before any
`-L` of the package's own lib directory. After the stage the build fails
unless an ELF of the payload, or each `--for` path, lists every `SONAME` as
`NEEDED` (`DEPLIBS ok` lines in the log). `$AMIX_DEPLIBS_RPATH_LINK` is for
a link that names a library but not the ones it needs (`-lssl` without
`-lcrypto`); it is kept out of `$AMIX_DEPLIBS_LDFLAGS` because a program
that records its link line, as wget's version text does, would carry the
build path, and the package step refuses that.

## pkgmeta

```sh
build/pkg/pkgmeta check <package dir>|<packages dir>...
build/pkg/pkgmeta pkginfo <package dir>
build/pkg/pkgmeta catalog <package dir> --pkg <rolled .pkg>
build/pkg/pkgmeta fragments <packages dir>... [-o DIR [--check]]
build/pkg/pkgmeta index <packages dir>... [-o FILE] [--check]
build/pkg/pkgmeta stock-pages <stock /usr/share/man/whatis>
build/pkg/pkgmeta guard <catalog>|<directory of .pkg>...
build/pkg/pkgmeta dirs <prototype>|<tree>...
build/pkg/pkgmeta epochs <packages dir>... --release <release dir> [--lock <lock>]...
build/pkg/pkgmeta carried <packages dir>... --release <release dir> --kernel <kernel dir> --apkg <build-packages.sh>
```

- `check` also reads the prototype. It refuses an object outside `PREFIX`,
  the man tree `/opt/amix/man`, `/etc`, `/var` and `SYSTEM_PATHS` (a
  directory above one of them, `/opt` or `/usr`, may be listed), and a
  `SYSTEM_PATHS` entry that is relative, one level deep (but a mount point:
  the prototype's one line there a `d` of it, nothing under it), already
  inside those trees, or holds nothing. It refuses a `STOCK_ETC` path that is not under
  `/etc`, not a regular file in `system/MANIFEST.sha256`, or not exactly one
  `f` or `e` line of the prototype, and a `STOCK_PATCHED` word that breaks a
  rule of its row above. It refuses a `CONFFILES` path that the
  prototype does not have, has on more than one line, or has as anything but
  an `f` or `e` object; a path not under `/etc`, `/var` or `PREFIX`;
  an `e` object that `CONFFILES` does not list; one conffile listed by two
  packages; an object under `/etc/rc.d`; and a run-level link outside the
  boot bands: `S01`-`S09`, `S20`-`S29`, `S69`, `S70`-`S98`
  and `S99z*`, with `S10`-`S19` the installer's. It refuses an
  `INSTALL_SCRIPTS` name that is not one of the four, is listed twice, or is
  not a non-empty regular file of the package directory; a listed script
  without its `i` line; an `i` line other than `i pkginfo` and the listed
  scripts (`i <name>=<path>`, an unlisted script, CONFFILES' `i.conffile` and
  `r.conffile`, which the roll adds); and a file of one of the six SVR4
  script names that `INSTALL_SCRIPTS` does not list. It warns, without refusing,
  about every command (in a `bin/` or `sbin/` directory) and every config file
  (`CONFFILES`, and files in `/etc` other than run-level scripts) that has no
  man page in the payload: a file `…/man/<sect>/<name>`, the packages' layout
  (`userland/packages/docs/man-pages.md`; an alias is a page file too), or
  `…/man<sect>/<name>.<sect>`. A config file is also documented by the page
  of a directory it is in (`link.d(4)` covers `/etc/inet/link.d/aen`), and a
  `STOCK_ETC` file by the stock page of its name (`inittab(4)`), listed in
  `stock-pages`, and a binary in `MAN_REPLACES` by the page named there. It
  refuses a `MAN_REPLACES` entry that is not a triple, whose binary is not an
  absolute path in the prototype or is listed twice, whose section is not a
  man section, or whose page the prototype lacks, and a `MAN_REPLACES`
  without `/opt/amix/man/replaces.d/<PKG>` in the prototype.
- `check` and `dirs` refuse a shared directory that is not `d … 0755 root
  sys`: `/opt`, `/opt/amix`, `/opt/amix/doc`, `/opt/amix/man`, its sections
  (`/opt/amix/man/1`, `1m`, …), `whatis.d` and `replaces.d`. Many packages
  declare them, stock `pkgadd -n` stops on any attribute that differs from
  the one already registered, and under apkg the last package installed sets
  them. `dirs` reads a prototype file, or every `prototype*` file in a `pkg/`
  directory of a tree (not under `tests/`): the kernel-space recipes, whose
  prototypes are not `package.sh` recipes. In a git checkout it reads only
  tracked files, never build output (a cut's whole old tree under
  `kernel/port/build/cuts`), and refuses when git cannot list them. `check-packages` runs it on
  `kernel/`, and so does make dist's kspace step.
- `epochs` keeps a published version rebuilding to its published bytes. A
  recipe whose file name (`<PKG>-<VERSION>-<PKGREV>.pkg`, or the shared
  variant's) is a `pkg release/` line of a `release/amix-*.lock` (or of a
  `--lock` file) or a `release/carried-*` line is refused unless `package.sh`
  sets `SOURCE_EPOCH`, or the directory's last commit is the one that last
  changed its `VERSION` or `PKGREV` line. A later commit, even to a README,
  moves the epoch and so every time stamp of the datastream. The message
  names the package and the commit, and the remedy: `SOURCE_EPOCH=` the
  epoch of the commit that set the version (the published package's md5
  decides). It reads the git history and refuses a shallow clone or a tree
  outside a checkout rather than pass. `check-packages` runs it.
- `carried` keeps `release/carried-<release>` whole. Every package file
  that a `release/amix-*-published.lock` holds under `release/<release>`
  (but the stock packages) and that the recipes no longer build needs a
  carried line with the published sha256. The recipes are the packages
  directories' `package.sh` (both variants), the kernel-space `pin.sh`
  files under `--kernel` (read as text, never run), and pkgtools'
  `VER_APKG` and `VER_ENG`: the versions they declare. A version that is
  computed, set inside an `if`, or not a literal assignment at the start of
  a line is named by file and line and refused, since what it sets cannot be
  told without running it. A carried line for a file still built, or never
  published, is refused too. Every problem is a `[FAIL] carried:` line, all
  in one run; each missing line is printed in full, its commit that of the
  first published lock whose own run built the file. So a version bump of a
  published package fails at its own commit, not at the end of a make dist
  on the published tree. It reads files only, in a fraction of a second.
  `check-carried [TOP]` runs it on a checkout's own directories, and
  `check-packages`, `make -C build test` (`tests/test-carried`) and the first
  step of `build/nightly-dist` run that.
- `pkginfo` is what the roll packs.
- `catalog` prints the package's catalog v1 line, the one
  amix-packagemanager's `gen-catalog.py` writes for the rolled package:
  `name|version|pkginst|filename|md5|size|deps|category|description`.
- `fragments` prints our packages' lines of `names.conf` (only where the
  catalog name is not the lowercased instance), `cats.conf`, `deps.conf` and
  `sets.conf`. They are merged with the hand-written lines for the stock
  packages when the catalog is generated.
- `index` writes the table of packages to `INDEX.md` in the first packages
  directory, never to its README, which is written by hand. A package of
  another directory is linked by its relative path.
- Several packages directories given together are one catalog: one guard
  over all of them, one owner per conffile, one set of fragments and one
  index.
- With `--check`, `fragments` and `index` compare instead of writing.
  `check-packages` uses them on `userland/packages` and `userland/base/pkg`
  together: every `package.sh` passes `check`, and `userland/packages`'
  `INDEX.md` and `conf/` (the fragments) are current. A directory that does
  not exist is a failure, and so is no `package.sh` in any of them: nothing
  was checked. It also refuses a published version whose epoch has moved
  (`pkgmeta epochs`, below), and a carried list that is not every published
  version the recipes no longer build (`pkgmeta carried`).

## One version per name

A package name names one package, at one version. `pkgmeta check` over a
packages directory, `fragments` and `index` refuse two recipes with the same
instance, or an instance that is another package's catalog name. `pkgmeta
guard` applies the same rule to built output: a catalog, kernel-space rows
included, or a staging directory of rolled packages. It refuses any name or
instance that appears at two versions; the same version listed twice is
allowed. A changed package therefore takes a new revision and replaces the
old one; it does not sit beside it.

The roll keeps its own check: one version names one set of bytes. A version
already in a catalog of record is not rolled again with other bytes.

## Hand-ins

Some kernel-space objects are built outside make dist, with a kit or compiler
the build image does not carry. A recipe names such an object by its path
under `out/handin/<kit>/<name>` and by its sha256 (`KM_<LINE>_KIT`,
`KM_<LINE>_OBJ`, `KM_<LINE>_SHA` in a module's `pin.sh`; `<LINE>M_SRC` and
`<LINE>M_SRC_SHA`, else `<LINE>M_BUILDID`, in a kernel's). The objects are
never committed. `handin` keeps them in a store outside the repository, a
directory named by `--store` or `HANDIN_STORE`, by sha256:

```sh
build/pkg/handin put k30.3 a4091 <object>     # store an object as it is handed in
build/pkg/handin put k30.3 kern30m <dir>      # a kernel's files: the directory whole
build/pkg/handin check                        # every pin, and whether the store has it
build/pkg/handin get                          # place them under out/handin (or DIST_OUT)
build/pkg/handin key <file|dir>               # the key put gives it
```

A directory's key is the sha256 of its list, one `<sha256>  <path>` line per
file, sorted by path; a `BUILDID` file in it names the build, and one build has
one directory. With `HANDIN_STORE` set, make dist's kspace step runs `get`
first, on the host. An object the store lacks is a `[MISSING]` line naming the
directory whose recipe hands it in, and that recipe's gap.

## Building

```sh
sh build/pkg/pkgbuild.sh userland/packages/<name>
```

`make recipes/<name>` runs it in the build container, for the package and those
it builds against; one of those that has not changed since its last build is
reused (`REBUILD=1` builds them all). Built or reused, each one's file replaces
any earlier version of that package in `out/userland/pkgs`, and a build that
fails removes nothing.

A package directory that no commit has touched yet, the first build of a new
package, builds as a **draft**: at the fixed epoch 946684800 (2000-01-01 00:00
UTC), with `PSTAMP` ending in `-draft`, a `draft no-commit` line in `BUILD.txt`,
and the build's last line saying so. A draft is never reused by a later
`make recipes/<name>`, and it is never a build of record: the steps `userland`
and `dist` refuse the directory as before, `catalogs` refuses a draft in
`out/userland/pkgs`, and `lock` (mklock) a draft's `BUILD.txt`. Once the
directory is committed, it builds at its commit's epoch as any other.

The driver uses the harness in `build/pkg/common`: the build environment, the
fetcher, the gates and the roll. `layout.sh` tells the harness where things
are in this checkout:

- the toolchains: `GCA` and `G14` name their `build/` directories, as in the
  build container (`toolchain/README.md`). Unset, `GCA` is the
  `gcc-cross-amix` checkout beside the main working tree, and `G14` the
  container's gcc14 as `toolchain/extract-g14.sh` copies it, in the main
  working tree's `out/toolchain/gcc14-<D>`, `<D>` the first 16 hex digits of
  this checkout's `toolchain/gcc14-cross-amix.tree` (one copy per pinned
  build: a worktree on a line with another pin never takes it). The harness's gcc14 pin
  must be the commit in `toolchain/gcc14-cross-amix.pin`, and a
  `gcc-cross-amix` checkout the commit in `toolchain/gcc-cross-amix.pin` (the
  container's copy is made from the pin and has no history);
- pkgtools: the host `pkgmk` and `pkgtrans` that
  `userland/pkgtools/heirloom/build-host.sh` builds, and
  `userland/pkgtools/tools/repo/scan060.py`;
- kernel/dlm and kernel/modules in this checkout;
- `AMIX_SYSTEM`: the amix-system checkout `STOCK_ETC` files come from;
  unset, the one beside the main working tree (`system/fetch-amix-system`
  makes one at the pin);
- the output: `out/pkg` (ignored), or `AMIX_BUILD_ROOT` or
  `AMIX_GCC14_BUILD_ROOT` when set.

- the host tools whose output Amix reads: `gencat`, `bdftopcf`, `mkfontdir`,
  `imake` and `makedepend` come from `build/hosttools`, built from our
  pinned sources (`AMIX_HOSTTOOLS_BIN` names a built set's `bin/`; unset,
  `build/hosttools/build.sh` builds or reuses `out/hosttools`). Its `bin/`
  goes first on `PATH`, so a recipe calls them by name. `hosttools.sh`
  refuses a build in which one of them on `PATH` is not the shared set's,
  before the build or after the stage (a hook that put another directory
  first), or whose logs run the build host's copy by its absolute path (a
  path outside the shared set and the build directory, to an executable on
  this host). A tool the recipe builds in its own tree is not the host's.
  [docs/build-tools.md](../../docs/build-tools.md) says which tools come from
  the build container instead.

`AMIX_PKG_COMMON` names another harness. An amix-packages `recipes/common`
finds its repository and siblings itself, and the driver leaves it to do so.

The roll is reproducible (`common/dsroll.sh`): two rolls of one recipe from
the same inputs are the same bytes, wherever the checkout is, whoever rolls
it and whenever. Every time stamp of the datastream (pkgmap's modtime
column, each newc header) is the package version's epoch: `SOURCE_EPOCH` in
package.sh, else the time of the last commit that changed the package
directory. The driver hands it to the roll as `SOURCE_DATE_EPOCH`, replacing
any value from the environment (the build container's is for its own
files). Under it pkgmk and pkgtrans (userland/pkgtools) archive the members
in sorted order, and their headers say uid, gid and device 0, inode numbers
in archive order, modes from the prototype. `common/dsnorm.py` checks the
datastream for all of that and refuses anything else; it never rewrites it.
A control file that names the build tree or the checkout is refused.

The gcc14 compiler remaps the paths it writes (`__FILE__`, debug
information): `common/gcc14-env.sh` puts `-ffile-prefix-map` on `CC` and
`CXX`, so the build tree is `/build`, the checkout `/src` and the toolchain
`/gcc14`, wherever they are. A build-host path left in a gcc14 payload is
refused. The period compiler, gcc 2.7.2.3, has no such flag: in its payload
the same path is reported, and make dist gives it fixed paths in the build
container. `tests/repro-selftest.sh` proves all of it in CI.

Before pkgmk the roll refuses a pkginfo without `PSTAMP` (pkgmk would write
the build host's name and the date) and an object whose class pkginfo's
`CLASSES` does not list: stock pkgadd installs only the listed classes and
skips the others without a word. pkgmeta lists `none`, `conffile` with `CONFFILES`, then
the prototype's other classes in the order it first names them, and refuses
a class name other than 1-12 of a-z and 0-9 starting with a letter (its
`i.<class>` fits s5's 14 bytes) and a `conffile` line `CONFFILES` does not list. A kernel-space package's device nodes are
in their module's class, its file name in `/etc/conf/mod.d` (amix-dlm C3-5
v18 section 1.2), or in `none` for a package minted before v18.

The roll's s5 gate (`common/pkgroll.sh`, `amix_s5_mark`): a package whose
object names all fit s5's 14 bytes must have no two in one directory that
share their first 14; a package with a longer name is marked UFS-only,
`APKG_FSTYPE=ufs` in its pkginfo, which apkg refuses to install on s5.

Outputs: `<build root>/<name>/` (`<name>-shared/` for the shared variant:
the source, the build tree, the staged payload, the logs, `BUILD.txt` and
`catalog.line`, the package's catalog line) and
`<build root>/pkg/<PKG>-<VERSION>-<PKGREV>.pkg`.

## Gates: what fails a build, and what to change

In the order a build meets them. `…` stands for a path, a name or a list.
`pkgmeta` prints its problems as `pkgmeta: <recipe>: <message>`; the
driver's lines start with `[FAIL]` or with the gate's name, and are in the
recipe's build log.

| Message | Meaning | What to change |
|---|---|---|
| `pkgmeta: …: NAME is not set`, `NAME=… is not the directory name`, `PKG=… is over 9 characters`, `PKGREV=… is not a number`, `CATEGORY=… is not one of: …`, `SET: unknown set '…'`, `SUMMARY holds '\|'`, `URL is not set (and there is no src/)`, `SHA256 is not 64 lowercase hex digits`, `STYLE=… -- known: …` | a `package.sh` key is missing or malformed | the key, per the table above |
| `pkgmeta: …: … is set in package.sh, but it is build.sh's: …` | `EXTRA_CFLAGS`, `MAKE_CFLAGS`, `ASM_REVIEWED`, `ZERO_OK` or `AMIX_LL_PRINTF_REVIEWED` in `package.sh`, where no hook sees it | move the line to `build.sh` |
| `[FAIL] the payload of …: the LLPRINTF gate: …` (or the 68060, FPU or NEEDED gate) `(its lines above); no datastream rolled.` | the last line of a payload gate's refusal, naming the gate | the gate's own lines above it, in this table |
| `pkgmeta: …: DEPENDS: '…' is not a package name or name>=version`; `BUILD_DEPENDS: '…' is not a package name (a floor goes in DEPENDS)` | a dependency word is malformed | a catalog name; a floor only in `DEPENDS` |
| `pkgmeta: …: prototype: … is outside PREFIX=…, /opt/amix/man, /etc and /var; a system path is named in SYSTEM_PATHS` | the payload leaves the allowed trees | install under `PREFIX`, or name the path in `SYSTEM_PATHS` |
| `pkgmeta: …: prototype line N: d …: a shared directory is 0755 root sys` | a shared directory with other attributes | `0755 root sys` |
| `pkgmeta: …: prototype: e … is not in CONFFILES`, `CONFFILES: … is not in the prototype`, class, `/etc/rc.d` and run-level band messages | conffiles, classes or boot links break the rules of `check` (above) | the prototype or `CONFFILES` |
| `pkgmeta: …: prototype: i …: the only i lines are pkginfo and INSTALL_SCRIPTS' scripts`, `INSTALL_SCRIPTS: …` | an `i` line or install script the rules refuse | list the script in `INSTALL_SCRIPTS`, or remove it |
| `pkgmeta: warning: …: no man page for …` | a command or config file without a page; a warning only | ship a page (`userland/packages/docs/man-pages.md`) |
| `pkgmeta: …: the prototype ships no licence text: …`; `LICENSE_TEXT: … is not an f line of the prototype`; `LICENSE_TEXT=spdx: …`; `COPYRIGHT is set, but LICENSE_TEXT is not spdx …` | the payload would hold no licence text, or the framework cannot write it | list upstream's text in the prototype, name it in `LICENSE_TEXT`, or set `LICENSE_TEXT=spdx` and `COPYRIGHT` (the table above) |
| `[FAIL] no epoch: package.sh sets no SOURCE_EPOCH and … has no commit to take it from` | outside a git checkout; or the step `userland` (or `dist`), a build of record, met a directory with no commit | commit the directory, then build |
| `[FAIL] licence: the stage hook staged …/LICENSE, which LICENSE_TEXT=spdx writes`; `[FAIL] licence: …, the licence text, is not a non-empty file in the payload` | the stage hook and `LICENSE_TEXT` disagree | drop the hook's copy, or install upstream's text |
| `[FAIL] the harness pins gcc14-cross-amix …`; `[FAIL] no host pkgmk/pkgtrans …` | the build environment, not the recipe | `make tools`; build through `make recipes/<name>` |
| `[FAIL] … is not the pinned source tarball` | the fetched file's sha256 is not `SHA256` | fix `SHA256`, or the `URL` |
| `[FAIL] no source gave the pinned bytes, sha256 …` | neither `URL` nor the distfiles copy answered with those bytes | check the URL; offline, `AMIX_DISTFILES=<dir>` ([docs/BUILDING.md](../../docs/BUILDING.md)) |
| `[FAIL] unknown archive type: …`; `[FAIL] … not produced by the tarball` | not `.tar.gz`, `.tgz`, `.tar.bz2` or `.tar.xz`; or the tarball unpacks to another directory | `SRCDIR` |
| `[FAIL] patch … did not apply cleanly` | a patch needs fuzz or does not match (`--fuzz=0`) | regenerate it against the pinned source; `PATCH_STRIP` |
| `ASM WARN assembly sources present under …`, then `[FAIL] assembly in the tree and no ASM_REVIEWED in build.sh (why each file is safe)` | a `.s` or `.S` file anywhere in the source tree | disable its use and say so in `ASM_REVIEWED`, in `build.sh` |
| `[FAIL] build.sh's configure_args hook failed (exit status …); …` (or `make_args`) | a command in the hook failed, or its last one did; `configure` or `make` was not started | the hook: its own messages are above the line; a script the tarball holds without its execute bit is run with `sh` |
| `[FAIL] configure failed; see …/configure.log` | configure stopped | read `configure.log`, then `config.log` in the work tree; seeds in `pre_configure` |
| `[FAIL] make failed; see …/make.log` | the build stopped | read `make.log` |
| `[FAIL] implicit declarations or pointer/integer conversions in the build:` | `make.log` holds such a warning or error | `MAKE_CFLAGS="-include $AMIX_GCC14_DECLS"`, a declaration patch, or the missing library |
| `[FAIL] a -Wno-error flag reached the gcc14 build (configure-only leniency leaked):` | `AMIX_CONFIGURE_LENIENT` or another `-Wno-error` reached a make compile line, through a variable configure wrote into a Makefile other than `CFLAGS` | find that variable in the Makefile; set it in `make_args`, or patch it |
| `[FAIL] N of M gcc14 compile lines lack -mno-strict-align (gcc14-env.sh):` | compile lines without `$AMIX_CFLAGS` | build with `$AMIX_CFLAGS` |
| `[FAIL] … shows no m68k-elf-gcc compile line (-c): the -mno-strict-align check read nothing` | `make.log` holds no compile line: a `build` hook that logs nothing, or a quiet build system | log the compile lines (`V=1`, `>> "$BUILD/make.log"`) |
| `[FAIL] gcc14 build links libacompat -- libamixc99 owns snprintf/strcasecmp/usleep here` | `-lacompat` in a GCC 14 build | drop it |
| `[FAIL] TOOLCHAIN=none, but the build compiled or linked:`; `… but the payload holds objects:` (the same for `STOCK_PATCHED`) | a package declared to compile nothing compiled something | `TOOLCHAIN`, or the hooks |
| `[FAIL] build.sh defines no stage hook`; `[FAIL] STYLE=hooks and build.sh defines no build hook` | a required hook is missing | define it |
| `[FAIL] …: the build host's tools come before the shared set (…) on PATH:`; `[FAIL] the build ran the build host's own tools, not the shared set's (…):` | a hook changed `PATH`, or ran `/usr/bin/gencat` and the like by path | call those tools by name ([docs/build-tools.md](../../docs/build-tools.md)) |
| `pkgmeta: …: COMPAT: no call … in build/pkg/common/compat`; `COMPAT: … is in the member …; list that`; `COMPAT: … is in … already; nothing to list`; `COMPAT lists … twice` | a word in `COMPAT` that is no member | the member's name ([the table](../../userland/packages/README.md#calls-that-amixs-libc-lacks-compat)), or drop it |
| `[FAIL] COMPAT: … did not compile; see …`; `[FAIL] COMPAT: compat/….c defines …, its Defines line says …` | a fault in the shared source, not in the recipe | report it |
| `[FAIL] COMPAT lists …, but no staged program or shared library holds it, nor does a static library call it: …` | nothing in the package calls it, or the link does not name the archive | drop it from `COMPAT`, or link `$AMIX_COMPAT_LIB` |
| `[FAIL] COMPAT: … is a static library and holds the code of …` | the archive took members of `$AMIX_COMPAT_LIB` (a convenience library, `ar x`): every program that links it would get a copy, and the notices would ship apart from the code | build the archive from the package's own objects; the program that links it lists the calls |
| `[FAIL] the link needs …, which Amix's libc lacks: add … to COMPAT in package.sh …` | a link (configure or make) left a call undefined that a `COMPAT` member defines; a further line names the `BUILD_DEPENDS` static library that calls it | add the call to `COMPAT` and link `$AMIX_COMPAT_LIB` last |
| `[FAIL] the link needs …, which COMPAT's … defines, but $AMIX_COMPAT_LIB is not on that link line after what calls it …` | the call is listed, but the archive is missing from that link line or comes before the library that calls it | put `$AMIX_COMPAT_LIB` last on the link line |
| `[FAIL] COMPAT: … is a shared library and holds …, which is for programs only` | the call keeps state that the program would have twice | do not call it from the library |
| `[FAIL] COMPAT: the stage hook staged …, which the driver writes` | the recipe stages its own `COMPAT-NOTICES` | drop that line from `stage` |
| `[FAIL] STOCK_PATCHED …`, `[FAIL] STOCK_ETC …: the stage hook staged it too` | a stock file's rules (above) | the stage hook or the sha256 |
| `[FAIL] prototype and staged tree differ (left: prototype only, right: staged only):` | the paths of the prototype and of `$DEST` differ; modes are not compared | add the right-hand paths to the prototype or stop staging them; stage the left-hand ones or drop their lines |
| `[FAIL] empty file in the payload: … (regenerated by config/missing?); one meant to be empty goes in ZERO_OK in build.sh` | a 0-byte file, often a man page or info file `missing` replaced | fix the cause, or list it in `ZERO_OK`, in `build.sh` |
| `ELF FAIL … is not an m68k SVR4 ELF: …` | a payload binary built for the build host | build it with `$CC`; a helper for the build host stays out of `$DEST` |
| `[FAIL] … NEEDs libamixrt.so.1: package.sh DEPENDS must name amixrt` (and `libstdc++.so.6`, `cxxrt`) | a binary uses a GCC 14 runtime library | add `amixrt` or `cxxrt` to `DEPENDS` |
| `[FAIL] …: NEEDED … is not in its RPATH (…) in this package, its BUILD_DEPENDS (…) or the sysroot, nor in the sysroot's /usr/lib` | a shared library the binary needs cannot be found on the box's paths | its package in `BUILD_DEPENDS` (and `DEPENDS`), and `-Wl,-rpath,/opt/amix/lib` |
| `[FAIL] …: undefined symbols no NEEDED library defines: …` | a symbol that no library the binary loads defines (a libc gap, a missing `-l`) | link the library or provide the function ([porting.md](../../userland/packages/docs/porting.md) §0.3) |
| the same, naming `name@VERSION` symbols (`SSL_new@OPENSSL_3.0.0`) | the library was linked with a version script that has version nodes. Amix's runtime linker reads no symbol versions, and the gate compares plain names, so a versioned reference never matches | keep the export list as one anonymous node, `{ global: …; local: *; };`: the same symbols are exported and the rest stay hidden, and no version is recorded |
| `[FAIL] dep_tree … (…, variant …): its tree … is not built …`, `… was not built or kept in this run …: it may be stale`; `[FAIL] a BUILD_DEPENDS tree is missing or stale:` | the dependency's tree for this variant is not there, or is older than this run (`AMIX_DEP_TREES`). A shared build never falls back to a static tree | build the dependency first (`make recipes/<name>` builds what it needs), or both variants of it |
| `[FAIL] amix_dep_shlibs: … stages no shared library …`, `… is not a shared object named …`, `… is not in BUILD_DEPENDS` | the dependency's tree has no such shared library (only its archive, or the static tree), the path's file has another `SONAME`, or the package is not a `BUILD_DEPENDS` | the dependency's shared variant, the library's real path, `BUILD_DEPENDS` |
| `DEPLIBS FAIL … no ELF of the payload lists it as NEEDED: the link took the static archive …`, `… does not list it as NEEDED …` | a link after `amix_dep_shlibs` took the static archive: a `-L` of the package's own lib directory came before `$AMIX_DEPLIBS_LDFLAGS`, or the library was not linked at all | put `$AMIX_DEPLIBS_LDFLAGS` first; check the program's link line in `make.log` |
| `[FAIL] … is in PREBUILT, but …`; `[FAIL] …: an ELF in a build that compiled nothing, not in PREBUILT or STOCK_PATCHED` | `PREBUILT` rules (above) | `PREBUILT` |
| `D4 FAIL … -- scan060-g14.py: UNTRUSTWORTHY …: dispatch at …: no bound check found, table at … unsized` | a switch table whose bound the scanner cannot find, so it cannot read the code behind it. Position-independent code (`-fPIC`) makes such tables: a shared library's objects, and the objects of a static archive built `-fPIC`, in whatever program links them | compile that one object with `-fno-jump-tables` (a per-object rule in the recipe, as Motif's and OpenSSL's are), both its static and its shared object where the build makes two; not the whole build |
| `D4 FAIL … -- 64-bit mul/div/other: …`, `D4 FAIL … -- scan060…`, `[FAIL] the payload of …: the 68060 gate: …`, `060 FAIL datastream …` | instructions a 68060 does not have (64-bit `MUL.L`/`DIV.L`, `MOVEP`, `CAS2`, `CHK2`/`CMP2`) | change the code or flags that produce them; never `-m68060`-only forms |
| `FPU FAIL … -- 68040/68060-only FPU forms (a 68881/68882 lacks them):` | `fsmove`, `fdadd` and the like: from code compiled for `-m68040`/`-m68060`, or from a toolchain runtime member (libgcc, libamixc99) the binary links; the message names the function | keep `$AMIX_CFLAGS` (`-m68020-60`); avoid the runtime function named |
| `NEEDED FAIL … -- interpreter '…'`, `… is a path, not a bare name …`, `… RUNPATH or TEXTREL present`, `… RPATH '…' is not a directory of the box (/opt/amix/... or /usr/...)`, `… a shared object with no SONAME` | the dynamic section is wrong for Amix | `-Wl,-rpath` (not `--enable-new-dtags`), `-fPIC` for shared objects, `-Wl,-soname,…` |
| `LLPRINTF FAIL … -- imports … and carries 64-bit conversions:` … `set AMIX_LL_PRINTF_REVIEWED='<why it is safe>' in build.sh (not package.sh).` | the stock `printf` family prints `%lld` as `%ld` | route the conversion through `snprintf`, or review every site and say why in the variable, in `build.sh` |
| `[FAIL] PKG name '…' is N characters; stock pkgadd silently drops > 9`, `… must say ARCH=Amiga (not m68k)`, `… has no PSTAMP …`, `[FAIL] objects of a class pkginfo's CLASSES (…) does not list …`, `… member magic '…' != 070701` | pkginfo or datastream structure; with generated pkginfo, a recipe rarely meets these | `PKG`; the prototype's classes |
| `[FAIL] s5 14-byte name collision in …:`; `[FAIL] …: APKG_FSTYPE=… names s5, but object basenames exceed s5's 14 bytes:` | names s5 cannot hold | shorter names; a package with a longer name is marked UFS-only by itself |
| `[FAIL] CONFFILES: the prototype does not hold each listed path once` | `CONFFILES` and the prototype disagree | one line per conffile |
| `[FAIL] dsnorm: …` | the datastream is not reproducible: a time stamp, owner or build-host path | a host path baked into a file; report anything else |
| `one-version: … is already listed with other bytes:`, then `[FAIL] one-version: … not written to … (left as it was)` | this version was rolled before with other bytes | a new `PKGREV` |
| `pkgmeta: …/INDEX.md is out of date; run pkgmeta index …`; `names.conf, … out of date …; run pkgmeta fragments …`; `BUILD_DEPENDS cycle: …`; one-version and one-owner messages (`make -C build check-packages`) | the generated files or the recipe set disagree | a maintainer's step at the merge: run the printed `pkgmeta` command and commit the result. In a pull request leave these files alone |
| `…: … is published (…), and its epoch has moved: … pin it: SOURCE_EPOCH=N in package.sh (the epoch of H; the published package's md5 decides)` | a commit after a published version changes its bytes | a new `PKGREV`, or `SOURCE_EPOCH=N` as printed, a literal number |
| `[FAIL] carried: …` | a published version the recipes no longer build lacks its `release/carried-*` line | add the line the message prints (a maintainer's step) |
| `[FAIL] <recipe>: <url> has no copy on amix-distfiles` (CI's distfiles job) | the new source has no copy on the distfiles mirror yet | nothing: a maintainer uploads the copy |
