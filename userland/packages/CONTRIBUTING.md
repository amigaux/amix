# Contributing to userland/packages

This directory turns upstream GNU/BSD sources into SVR4 `.pkg` datastreams for Amiga UNIX (Amix).
The technical guide every recipe inherits is [`docs/porting.md`](docs/porting.md); read its §0 before
porting anything. A new package, step by step: [`docs/first-package.md`](docs/first-package.md). What it takes to build at all (the toolchains, the sysroot, the host pkgtools) is
in [`build/pkg/README.md`](../../build/pkg/README.md).

## Layout

- **One directory per package**, `<name>/`, named for its catalog name. The full shape and every
  `package.sh` key are in [`build/pkg/README.md`](../../build/pkg/README.md#the-package-directory):
  - `package.sh`: the metadata, `KEY=value` assignments only — name, instance, version and
    revision, summary, category, set, licence, the source URL and its sha256, the build style;
  - `build.sh`: the build hooks (configure arguments, configure seeds, asserts, staging); required,
    as it holds the `stage` hook;
  - `src/`: our own source, when there is no upstream tarball;
  - `prototype`: the SVR4 payload, written by hand, with an `i pkginfo` line (the pkginfo file it
    names is generated from `package.sh`);
  - `postinstall`, `preremove` (and `preinstall`, `postremove`): install scripts of the package's own, for what a prototype line cannot say; each is named in `package.sh`'s `INSTALL_SCRIPTS` and on an `i <name>` line of the prototype (see build/pkg/README.md);
  - `patches/*.patch`: unified diffs applied in name order, each with its reason in its header;
  - `tests/smoke.sh`: the on-box acceptance check;
  - `README.md`: what the port needed, and why.
- **The shared harness** (the build environment, the fetcher, the gates, the roll, `amix-cpp`,
  the `amix-pwgr.c` and `amix-ftruncate.c` shims) is in `build/pkg/common/`, and the driver is
  `build/pkg/pkgbuild.sh`. Both belong to the build framework; a change there is a change to
  `build/`, not to a package.
- **After changing any `package.sh`**, regenerate the index and the catalog fragments with
  `python3 -I build/pkg/pkgmeta index userland/packages userland/base/pkg -o userland/packages/INDEX.md`
  and `python3 -I build/pkg/pkgmeta fragments userland/packages userland/base/pkg -o userland/packages/conf`
  (from the top of amix; the base package's recipe in `userland/base/pkg` is part of both); CI's `make -C build check-packages` fails while they are stale.
- **Everything a build produces** goes under the ignored `out/`: `out/build/userland/` for
  `make recipes/<name>`, `out/pkg/` for `build/pkg/pkgbuild.sh` run by hand. Work trees, fetched
  source tarballs, `.pkg` datastreams, staging roots and logs. Git tracks recipes, tools and docs
  only.

## Rules every recipe follows

1. **Never vendor upstream source.** Fetch at build time from one URL, check it against one
   sha256, and verify the digest *before* extracting (`build/pkg/common/fetch.sh`).
2. **Every package ships its upstream licence text** under `<prefix>/doc/<tool>/`, listed in the
   `prototype`, and names its licence as an SPDX identifier or expression in `package.sh`
   (`LICENSE`).
3. **Nothing SVR4-derived is committed here.** That covers stock Amix headers, libraries, objects
   and binaries. The toolchain's sysroot provides them at build time.
4. **The gates must pass.** Among them: no implicit declarations, the m68k SVR4 ELF check, every
   undefined symbol resolved by a library the binary loads, the no-imported-assembly check, the
   68060 **D4** gate (no 64-bit multiply/divide, `movep`, `cmp2`, `chk2` or `cas2` in any file,
   archive or rolled datastream), the FPU and 64-bit `printf` gates, and the prototype equal to the
   staged payload. Every message and what to change is in
   [`build/pkg/README.md`](../../build/pkg/README.md#gates-what-fails-a-build-and-what-to-change);
   `build/pkg/tests/` holds the gates' self-tests.
5. **Scripts that run on the box are pre-POSIX Bourne shell** (`docs/porting.md` §3.6). Install
   scripts are named in `INSTALL_SCRIPTS` (`dropbear` and `libsockfix` ship them); use one only
   for what a prototype line cannot say.
6. **`PKG` names are at most 9 characters** and `ARCH=Amiga`. Stock `pkgadd` silently drops a
   longer name. When the catalog name differs from the instance (`tar` for `gtar`,
   `amix-benchmark` for `amixbench`), `pkgmeta fragments` writes the `names.conf` line.
7. **Prefix:** new packages install under `/opt/amix` ([`docs/coexistence.md`](docs/coexistence.md)).
   `/usr/local` is left to the box's user. The two oldest packages (`acompat`, `patch`) predate
   this and still use `/usr/local`.
8. **One version, one set of bytes.** A changed package takes a new `PKGREV`; a version that has
   been rolled into a catalog is never rolled again with other bytes. The build epoch is
   `package.sh`'s `SOURCE_EPOCH`, else the time of the package directory's last commit, so any
   commit there (a README, a prototype comment) moves it. Before changing anything in a published
   package's directory without bumping `PKGREV`, make sure its `package.sh` sets `SOURCE_EPOCH`; if
   it does not, add it in the same commit as a literal number: the time of the commit that set the
   version, which
   `git log -1 --format=%ct -E -G '^(VERSION|PKGREV)=' -- <dir>/package.sh` prints (and
   `make -C build check-packages` names); a rebuild's md5 must match the published package. A
   `SOURCE_EPOCH=$(git log …)` line pins nothing: it is evaluated on every build and follows every
   new commit ([`docs/first-package.md`](docs/first-package.md#11-the-epoch-commit-first)).

## Format, catalog and publishing

The `.pkg` datastream format, the catalog format and the provenance sets are defined by
[`userland/pkgtools`](../pkgtools/) (its `NOTES.md` is the authority). This directory's userland
names its set (`SET`: `extra` for added userland, `base` for what every install carries) and its
category in `package.sh`; both are catalog fields, not directories. A release's repository has one
flat `pkgs/` directory: `http://pkg.amigaux.org/1.1/pkgs/` for 1.1.

Publishing to `http://pkg.amigaux.org/1.1` is a manual step done by the maintainer with pkgtools'
`tools/repo/publish.sh`. The host and docroot are set in `PUBLISH_DEST` at publish time and are not
recorded here. Pull requests never publish anything. A rebuilt package gets a new package revision
(`-2`, `-3`, …) so that `apkg upgrade` sees it.

## Pull-request checklist

A pull request for a package touches only that package's directory and the generated files:

- [ ] `userland/packages/<name>/`: `package.sh`, `build.sh`, `prototype`, `patches/`, `tests/`,
      `README.md`, and nothing else in the tree. A change to `build/pkg` or another directory is a
      pull request of its own.
- [ ] A changed published package has a new `PKGREV`, or a literal `SOURCE_EPOCH` (rule 8).
- [ ] `INDEX.md` and `conf/` regenerated with the two `pkgmeta` commands above, and committed.
- [ ] `make -C build check-packages` and `make -C build test` pass on your machine.
- [ ] `make recipes/<name> SYSTEM=…` builds the package with every gate passing, and the README says
      what you ran on an Amix box, if anything.

CI does not build packages: it runs the privacy check, the host tests (`check-packages` among
them), the dlm kit and the harness self-tests, and the distfiles job
([`docs/ci.md`](../../docs/ci.md)). Building the package is yours to do. For a new source (`URL` and `SHA256`), the distfiles job stays red until a
maintainer uploads its copy to `amigaux/amix-distfiles`. CI is not yet required for a merge.

## Commit messages

Use an imperative subject of at most 72 characters that says what changed. The body is optional
and short: why, plus the hashes, checksums or measured numbers a reader cannot get from the diff.
Put analysis in the recipe's README or in `docs/porting.md`, not in the commit message.
