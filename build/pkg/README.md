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
| `pkgmeta` | checks `package.sh` and writes pkginfo, the catalog line, our catalog configuration lines and the index; also the one-version guard |
| `stock-pages` | the page names of the stock man index (names only), for the man-page warning; `pkgmeta stock-pages <whatis>` writes it |
| `check-packages` | CI's check of `userland/packages` and `userland/base/pkg`, and of the shared directories in `kernel/`'s prototypes |
| `tests/` | the host tests, `make -C build test` |

## The package directory

```
<name>/
  package.sh        the metadata: KEY=value assignments only
  build.sh          optional hooks only (see the top of pkgbuild.sh)
  src/              our own source, when there is no upstream tarball
  prototype         the hand-written SVR4 payload; `i pkginfo' is generated
  postinstall ...   install scripts of its own, when INSTALL_SCRIPTS names them
  patches/*.patch   applied in name order, each with its reason in its header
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
| `LICENSE` | an SPDX identifier |
| `URL`, `SHA256` | the source tarball and its sha256; neither, when the source is in the tree |
| `SRCPKG=""` | build from another package's `src/` (`amix-benchmark-gcc14` from `amix-benchmark`) |
| `FORKPIN=""` | build from a fork that a pin file in the checkout names (`kernel/drivers/z3660rtg/z3660rtg.pin`, `<url> <40-hex commit>`): the `git archive` of that commit, fetched by hash into `out/cache/forks/<name>` (`xztop` from amix-z3660rtg). No `URL`, `SHA256` or `src/` beside it |
| `FORKDIRS=""` | directories of pinned forks added to the source, whatever it is: triples `<pin file> <path in the fork> <path in the tree>`, space- or newline-separated (`userland/packages/x11r6.3/xrtg-amix.pin x11r6.3/hw/amix/rtg/va2000 programs/Xserver/hw/amix/rtg/va2000`). After the source is unpacked and before the patches (so a patch can wire a copied directory in), each is the `git archive` of that path at the pin's commit, fetched by hash into `out/cache/forks/<pin name>` as for `FORKPIN`. A path in the tree that already exists, or a path in the fork that is not a directory with files, is refused. `BUILD.txt` and the lock name each: `source <pin> <url> <commit> <path in the fork> digest <sha256 of its files>` |
| `STYLE=configure` | `styles/<STYLE>.sh` |
| `TOOLCHAIN=gcc14` | `gcc14`, or `period` (gcc-cross-amix) for a tool that must link only the stock libraries, or `none` for a script-only package that compiles nothing: no compiler gates, every compiler is `common/nocc`, which refuses to run, and the build is refused if its make.log shows a compile or link line or its payload holds an object |
| `PREFIX=/opt/amix` | the install prefix |
| `SYSTEM_PATHS=""` | the paths outside `PREFIX`, `/opt/amix/man`, `/etc` and `/var` that the package may own, space-separated: each a directory (everything under it) or a file, at least two levels deep (`/usr/sbin`, `/usr/bin/patch`); one level deep only for a mount point, a single `d` line with nothing under it (cdfs's `/cdrom`). For a base package's boot-path tools; a package without it stays in those four trees |
| `DEPENDS=""`, `BUILD_DEPENDS=""` | catalog names, space-separated. A `DEPENDS` word may carry a floor, `name>=version` (`amixrt>=1.0-5`), the lowest version of it the package works with: it goes into the catalog line and `deps.conf` as written, apkg 0.3.14 upgrades an installed dependency below it, and an older apkg refuses the package as a missing dependency. `BUILD_DEPENDS` takes names only |
| `STOCK_ETC=""` | stock `/etc` files the package carries as shipped, space-separated absolute paths (`/etc/inittab`). Each is one `f` or `e` line of the prototype and a regular file of amix-system's `etc/` in `system/MANIFEST.sha256`. After the stage hook the driver copies each from the amix-system checkout (`AMIX_SYSTEM`) into the payload, refusing one whose sha256 differs from the manifest's. The bytes never enter this repository (`tools/privacy-check` refuses them), only the path |
| `STOCK_PATCHED=""` | stock files the package ships patched, space-separated `<path>=<sha256>` words (`/usr/lib/libc.so.1=f57f…`, all 64 hex digits). Each path is a regular file in `system/MANIFEST.sha256` and one `f` line of the prototype, in neither `STOCK_ETC` nor `PREBUILT`; the sha256 is what the payload's file must be after the stage hook, never the stock file's. It needs `TOOLCHAIN=period`, whose tools read stock objects. The source is amix-system: no `URL`, `FORKPIN` or `SRCPKG`, and a `src/` only if the hooks use one. Before the stage hook the driver checks the amix-system file (`AMIX_SYSTEM`) against the manifest; the hook copies it into `$DEST` and patches it; after the hook the driver requires an ELF object with exactly the listed sha256. Nothing may be compiled (a compile or link line in `make.log` is refused), every ELF of the payload must be listed, and each listed one goes through the ELF, undefined-symbol and 68060 gates and is never stripped. `BUILD.txt` and the lock name the stock and the patched sha256 |
| `MAN_REPLACES=""` | the stock binaries the package replaces and the page shown for each, `<binary path> <sect> <page name>` triples (`/usr/sbin/tar 1 heirloom-tar`). Each binary is an object of the prototype, each page `/opt/amix/man/<sect>/<page>` is in it, and so is `/opt/amix/man/replaces.d/<PKG>`, which the stage hook writes with `amix_man_replaces` (`userland/packages/tools/manpages.sh`) for amix-base's `man` (`userland/base/docs/man.md`). `check` counts such a binary as documented by its page |
| `SOURCE_EPOCH=""` | the time, in seconds, of every time stamp of the rolled datastream. Unset, the time of the last commit that changed the package directory. One version is one set of bytes in every release, so the epoch belongs to the package version, never to a release; set it when that commit time would move without a new version |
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
stays as it is. A `BUILD_DEPENDS` package's tree is then its `-shared` one
where that was built. The hooks see the variant as `$VARIANT` (`static` or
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
