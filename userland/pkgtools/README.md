# userland/pkgtools

Remote package management for **Amiga Unix (Amix)** — Commodore's 1992 SVR4.0 port to the
68030 Amiga.

This directory of amix was the standalone repository amix-packagemanager until 2026-10-30, when
it moved in with its history and its commit hashes kept: a hash cited in NOTES.md or
CHANGELOG.md resolves in amix as it is. Commits from before the move have their paths at the
top level (`src/apkg/...`), so archive one from amix's top directory.

Amix ships the stock SVR4 `pkg` tooling — `pkgadd`, `pkgrm`, `pkginfo`, `pkgtrans`, the `.pkg`
datastream format and the `/var/sadm` installed-product database — and that is all it ships.
There is **no remote repository support** of any kind: a package reaches the box because you
carried it there. And the factory installed-product database is **corrupt out of the box**: the
X11R5 package installed a file literally named `TrueType Fonts`, and because `contents(4)` is
whitespace-delimited with no quoting, that one record makes every stock tool that fully parses the
database abort — `pkgrm` and `pkginfo -l` are dead on a factory install.

This directory fixes both, without replacing the packaging model Amix already has. The SVR4 `pkg`
model and the live `/var/sadm` database stay; a repaired engine and a small HTTP client are added
beside them, under a parallel prefix, so the stock tools keep working the whole time.

**Status: shipped and in use.** The direction was decided 2026-07-04 and everything below is
bench-verified on a real Amix 2.1c system; the live package repositories are at
<http://pkg.amigaux.org/>: the 1.0 tree at the top (`/`), 1.1's under `/1.1`. Development state and history:
[NOTES.md](NOTES.md) (the authority) and [CHANGELOG.md](CHANGELOG.md).

## What is here

| Component | Path | What it is |
|---|---|---|
| **apkg** | [`src/apkg/`](src/apkg/) | The remote client. A single C89 binary (`update`/`list`/`search`/`info`/`download`/`install`/`upgrade`/`remove`) that fetches a catalog and packages over plain HTTP/1.0, md5-verifies them, resolves dependencies recursively, and drives the local `pkgadd`/`pkgrm`. Also installs from a mounted CD or a raw disk slice. |
| **the engine** | [`heirloom/`](heirloom/) | [Heirloom pkgtools](http://heirloom.sourceforge.net/pkgtools.html) — the open (CDDL) SVR4 `pkg` implementation — cross-ported to m68k SVR4 ELF, with eleven bench-verified root causes fixed. Notably its `contents` parser tolerates the factory corruption that kills the stock tools. Port log: [`heirloom/AMIX-PORT.md`](heirloom/AMIX-PORT.md). |
| **contents-fsck** | [`src/contents-fsck/`](src/contents-fsck/) | Standalone checker/repairer for `/var/sadm/install/contents`. Single C89 file, libc only. Report mode names every malformed record with a reason; repair mode never writes in place. Run against the live 28,716-record factory database. |
| **conffile** | [`src/conffile/`](src/conffile/) | The shared class action scripts `i.conffile`/`r.conffile` every package with an edit-in-place config file carries: an upgrade keeps an edited file and writes the new default beside it as `<file>.new` (`conffile(5)`). Bourne sh and core tools only, so they run under any installer. |
| **migration** | [`tools/migrate/`](tools/migrate/) | One-time `/var/sadm` migration: populate `VERSION=` into the installed database (the factory packages have none), create the missing `install/` directories, un-world-write the contents file. Pre-POSIX Bourne sh, idempotent. |
| **repo tools** | [`tools/repo/`](tools/repo/) | The host side: catalog generator, publisher, package builders, the authored dependency graph / category taxonomy / install sets, and the acceptance gates. Runs on Linux, python3 + sh. |

Architecture: [`docs/design.md`](docs/design.md).

## Installing apkg on a stock Amix box

`APKG` is built to install with **stock** `pkgadd` — that is the whole bootstrap. Get one file
onto the box (FTP is the proven bridge; mounting a modern NFS server does not work — Amix's 1992
client is NFSv2 over UDP only) and, as root:

```
# pkgadd -d APKG-0.2.3.pkg APKG
```

(`0.2.3` is the current shipped version at `pkg.amigaux.org`; earlier `APKG-0.1.pkg`, `APKG-0.2.pkg`
and `APKG-0.2.2.pkg` stay served, decatalogued, for recovery fetches only — NOTES.md.)

That lays down `/usr/apkg/bin/{apkg,contents-fsck,amix-sadm-migrate}`, `/etc/apkg.conf`,
`/var/apkg/`, the man page, and a single `/usr/bin/apkg` symlink so the client is on the default
PATH. Then bring the installed-product database up to date and fetch the catalog:

```
# /usr/apkg/bin/amix-sadm-migrate            (add -n first for a dry run)
# apkg update
# apkg install apkgeng                       (the repaired engine; apkg uses it from then on)
```

`apkg` prefers `/usr/apkg/bin/pkgadd` and falls back to the stock `/usr/sbin/pkgadd`
automatically, so it works before `APKGENG` is installed and is simply more capable after.
Install `apkgeng` early all the same: before 0.3.30, apkg on the stock engine could not upgrade a
package, itself included, nor install one with scripts.

`/etc/apkg.conf` is plain `key=value`. Besides `repo`, `cachedir`, `pkgadd`, `pkgrm` and `admin`
it carries every tunable of the fetch path — `timeout`, `connect_timeout`, `retries`,
`retry_delay`, `progress`, `bufsize`, `redirects`, `rcvbuf`, `sndbuf` — so nothing on that path
is a compiled-in number an operator cannot move. `apkg -v` prints the whole set back on one line. The one worth
understanding is `timeout` (default 300 s): it bounds network **silence**, not how long a
transfer may take, because the timer is re-armed by every chunk that arrives. Sizing it against
package size is a category error — an 8.2 MB package over the measured ~37 KB/s A4000D path is
~220 s of perfectly healthy, continuously flowing transfer. See `apkg(1)` for the full table.

### Which command to type

`apkg install <name>` and `apkg remove <name>` are the supported way to add and remove
packages. A `pkgadd` or `pkgrm` typed by hand skips what `apkg` does around them: the catalog's
dependencies, the journal from which `apkg recover` finishes a cut run, the essential check, and
for a kernel-space package its record and the boot generation.

From `APKGENG` 1.12.13 the engine's `/usr/apkg/bin/pkgrm` does not remove two kinds of package,
and says so in one line (exit 1, nothing removed):

* an **essential** package (`APKG_ESSENTIAL=yes` in its installed pkginfo, such as the base
  package) — the system may not boot without it. `apkg --force-remove-essential remove` or
  `pkgrm -E` overrides;
* a **kernel-space** package (one with a record `/var/apkg/kpkg/<pkginst>`) — remove it with
  `apkg remove`, which also deletes the record and builds the next boot generation.

`apkg` passes `-E` for these two cases itself, and only to an engine that takes it (`APKGENG`
1.12.13 or newer). The stock `/usr/sbin/pkgrm` has no such guards and is left as it is.

`apkg remove` keeps a module package while another installed module names its module in
`depend=` (monsw under z3660rtg): kbootset would refuse every later boot generation without
it, and its gate 3 refuses the remove in `apkg`'s compose check (on the release line, from apkg
0.3.18.4, `apkg` reads `depend=` itself). Remove the dependent package first, or both in one
call. A system an older apkg left in that state (every generation refused at gate 3, the
committed one still boots) gets out with `apkg install` of the module package again.

### Repairing the factory contents database

Worth doing on any factory install, whether or not you use `apkg` — the corrupt record is what
breaks stock `pkgrm` and `pkginfo -l`:

```
# contents-fsck /var/sadm/install/contents            see what is wrong
# contents-fsck -r -b /var/sadm/install/contents      write .fixed (+ .bak); never in place
# cp /var/sadm/install/contents.fixed /var/sadm/install/contents
```

Add `-s` to *drop* the spaced-pathname records instead of keeping them — the right choice on a
system that will only ever run the stock tools, since only the repaired engine parses them.
Details, including what each finding means: [`src/contents-fsck/README.md`](src/contents-fsck/README.md).

## Coexistence: nothing of the stock system is overwritten

This is a hard rule of the project, not a default:

* Everything installs under the parallel prefix **`/usr/apkg`** — client and engine binaries in
  `/usr/apkg/bin`, the sadm helpers (`pkginstall`, `pkgremove`) in `/usr/apkg/sadm/install/bin`
  (the engine's compiled-in `SADMDIR` is the parallel `/usr/apkg/sadm`), man pages in
  `/usr/apkg/man`.
* Stock `/usr/sadm`, the stock binaries in `/usr/bin` and `/usr/sbin`, and the factory `admin`
  file are **never** touched. The only object outside the parallel prefix is one added
  `/usr/bin/apkg` symlink, plus this project's own `/etc/apkg.conf` and `/var/apkg/`.
* **`/var/sadm` is shared** — the same installed-product database, read and written by both the
  stock tools and ours. That is the entire point: a package installed with `apkg` is visible to
  stock `pkginfo`, and if any of this goes wrong the stock tools are still there, unmodified, as
  the rescue path.

## Publishing a repository (maintainers)

A repository is a static file tree served over plain HTTP — a `catalog`, a `catalog.md5` and a
`pkgs/` directory — one per Amix release. The 1.0 tree is at the docroot (`http://pkg.amigaux.org`,
what a 1.0 system's `repo=` names); 1.1's is `http://pkg.amigaux.org/1.1`. No server-side software.
`publish.sh` takes the release as a required argument and writes only that release's tree.
`tools/repo/move-1.0-tree.sh` would move the 1.0 tree to `/1.0/` (a dry-run plan by default;
`docs/design.md` section 5.1); it has not been run, so a 1.0 system's `repo=` still works. The
host-side pipeline is:

```
tools/repo/build-packages.sh --all              mint APKG/APKGENG/cdfs/demo into build/repo-staging
python3 tools/repo/gen-catalog.py --isize <staging>
tools/repo/publish.sh --dry-run 1.1 <staging>   then without --dry-run
```

`build-packages.sh` builds with the **host-built** heirloom `pkgmk`/`pkgtrans` (they run on
Linux), enforces the ≤ 9-character PKG name that stock Amix `pkgadd` silently requires, and
verifies every datastream carries `070701` cpio members. APKG and APKGENG roll reproducibly:
each under its version's own epoch (`EPOCH_APKG`, `EPOCH_ENG` beside the versions), never the
environment's. `make dist [OUT=<dir>]` here builds everything they need (the host engine, then
apkg, contents-fsck and the engine for Amix) and rolls both into `<amix>/out/userland/pkgs`;
`make repro-check` does it twice, here and from a `git archive` of HEAD at another path, and
compares the bytes. `repackage-stock.py` is the same idea for
the 27 Amix 2.1 factory packages, rebuilt from the original install tape with modes, owners,
device nodes and symlinks read out of the cpio headers. `publish.sh` rsyncs the staging tree to
the repository root named by `PUBLISH_DEST` (required; there is no default host) and verifies the
result over HTTP.

**The publish path is fail-closed on private content.** `publish.sh` first runs
`gen-catalog.py --scan-private`, which refuses to publish a staging directory containing this
project's kernel packages — kernel packages are private by policy, and the publish path refuses
them. The scan keys on pkginfo markers rather than pathnames, so stock packages that ship
`/stand` content publish normally. A hit refuses the *whole* staging with exit 4, a scan that
cannot run also refuses, and there is **no `--force`**.

A second, independent gate, `tools/repo/payload-licence-gate.py`, answers a different question —
what does a payload carry? It refuses (exit 5, no `--force`) a Kickstart ROM image, which the
Amix permission does not cover. Stock Amix object code statically linked into a payload binary
(SVR4 `libm`) is permitted since 2026-10-30 and is recorded, one `embeds` line per binary, not
refused. Detail and history: NOTES.md 2026-10-30 and 2026-09-16.

The payload gate unpacks every package with the host-built `pkgtrans`. A checkout that has run
`make dist` holds the build container's copy instead: its compiled-in tool path does not exist on
the host, and the gate refuses because it cannot run. Run `heirloom/build-host.sh` in that
checkout first.

### Before publishing: the user-path gate

`tools/ugate/` tests a candidate repository the way its users meet it. Released, installed systems
boot in the emulator, one per row and in parallel, and run the plain `apkg` commands a user types
against the candidate served as a private repository. The gate reports each command's exit status
and output, the booted kernel, `pkgchk -n` and the bus errors. No box is prepared by hand: a
hand-upgraded package is exactly what hides a missing dependency floor. How to run it for a release
candidate and how to add a row: [`tools/ugate/README.md`](tools/ugate/README.md).

### Catalog format (v1)

Pipe-delimited text, one package per line, `#` comments:

```
#apkg-catalog 1
name|version|pkginst|filename|md5|size|deps|category|description[|offset]
```

`deps` is a comma-separated list of catalog names or `none`; a name may carry a floor,
`amixrt>=1.0-5`, the lowest version of it the package works with (apkg 0.3.14 upgrades an
installed one below it; an older apkg refuses the package as a missing dependency); `filename` is relative to `pkgs/`
and may contain `/` (the repository is organized into `stock/`, `base/`, `test/`, … purely as
metadata — reorganizing means regenerating the catalog, not moving a package's identity); `md5`
and `size` describe the file exactly as served (so, the `.Z` file for a compressed package). The
optional 10th field is a byte offset used only by the raw-slice source.

Because `#` lines are comments, a catalog may also carry **extension blocks** after the entries —
`#ext <name> <version>` followed by `#<name> <key> <value>` lines — which every existing client
already skips. One exists today: `isize`, the per-package installed size in bytes. A missing
`#isize` line means *unknown*, never zero. Full grammar: [`docs/design.md`](docs/design.md) §2.

## Building from source

Everything builds and tests on a plain Linux host (gcc, python3, cpio, rsync; fakeroot unlocks
a few more checks), which is where the packaging pipeline and most of the test suites run. From
`userland/pkgtools`, build the host engine first, because the repo tools' tests use its
`pkgmk`/`pkgtrans`:

```
heirloom/build-host.sh                                  # host engine + compat tests
bash tools/repo/tests/run-tests.sh                      # 443 (bash, not sh)
(cd src/apkg          && make test)                     # 497
(cd src/apkg          && sh tests/nohttp-variant.sh)    # 38 (the FILE+RAW, no-sockets build)
(cd src/contents-fsck && make test)                     # 19
sh tools/migrate/tests/run-tests.sh                     # 36
bash src/conffile/tests/run-tests.sh                    # 86 (the conffile class)
bash src/apkg/tests/conffile-e2e.sh                     # 52 (apkg + the engine, fakeroot)
sh src/apkg/tests/kbootset-consumer.sh                  # 12, against amix's kernel/dlm
```

After a container build (`make apkg`, `make dist`) run `heirloom/build-host.sh` again. The container
leaves its own copy in `heirloom/build-host`, with its paths compiled in (`/src/...`), and the tests
that use the real engine then fail with "truncated cpio archive".

The counts are those of a full amix checkout; a repo-tools check whose input is absent (a
fakeroot, the factory tape, another project's build output) is skipped and named. One apkg test
builds the 0.2.3 client from commit `cc02d52`, so a tarball without git history skips it.

The Amix targets need the `m68k-cbm-sysv4` cross toolchain, gcc-cross-amix (binutils 2.8.1 + GCC
2.7.2.3), pinned in amix's `toolchain/gcc-cross-amix.pin` (see `toolchain/README.md`), with a
sysroot populated from an Amix 2.1 system. As everywhere in amix, `GCA` names its `build/`
directory: the heirloom scripts and contents-fsck source `$GCA/env.sh` when the tools are not on
`PATH` (`AMIX_CROSS_ENV` or `CROSS_ENV` still name an `env.sh` directly, and `AMIX_SYSROOT` the
sysroot). Then `make amix` in either `src/` directory (apkg wants `. "$GCA/env.sh"` first), and
`heirloom/build-amix.sh` for the engine, `heirloom/build-amix-static.sh` for the install CD's
static set.

Two package builders read projects that are not in amix, from a checkout beside the amix
checkout unless a variable names it:

* `CDFS_REPO` — the cdfs port (amix-cdfs, a fork of ODFileSystem), whose built `mount` helper
  `tools/repo/build-packages.sh --cdfs` packages.
* `KERNTOOLS` — the private kerntools repository, for the `--kernbench`/`--kernz3660` kernel
  packages, which are never published.

Test runs on an Amix box use a WinUAE or Amiberry guest reachable over telnet/ftp;
[`configs/amix-winuae.example.uae`](configs/amix-winuae.example.uae) is the reference emulator
config, with `<ROM_DIR>`, `<HDF_DIR>` and `<MAC>` placeholders to fill in. Conventions and the
hard constraints: [`CONTRIBUTING.md`](CONTRIBUTING.md).

## Documentation

* [`NOTES.md`](NOTES.md) — session-by-session lab notes, newest first. The authority on current
  state; if any other document disagrees with it, it is stale.
* [`docs/design.md`](docs/design.md) — architecture of all five components, the catalog format,
  the source layer, the host pipeline.
* [`docs/requirements.md`](docs/requirements.md) — the original requirements and the decision of
  record.
* [`docs/stock-pkg-system.md`](docs/stock-pkg-system.md) — confidence-tagged map of the **stock**
  Amix packaging system, as Commodore shipped it.
* [`docs/s5-14char-collisions.md`](docs/s5-14char-collisions.md) — what an s5 filesystem's
  14-character names do to a large package set.
* [`heirloom/AMIX-PORT.md`](heirloom/AMIX-PORT.md) — the engine port log: every root cause, every
  deviation, the binary inventory.
* [`docs/direction-evaluation.md`](docs/direction-evaluation.md),
  [`docs/heirloom-pkgtools-dive.md`](docs/heirloom-pkgtools-dive.md) — historical; how the
  direction was chosen. Read them for "why not X?", not for current state.

## Licensing

This directory is a mosaic; the map is short.

| Path | License |
|---|---|
| `src/apkg/`, `src/conffile/`, `src/contents-fsck/`, `src/formats/`, `tools/`, and the Amix-specific files added under `heirloom/` (`compat/`, `sslstub/`, `mk.config.amix`, `build-*.sh`) | MIT — [`LICENSE`](LICENSE) |
| `heirloom/` (vendored engine) | CDDL 1.0, OpenSolaris SVR4 lineage with AT&T notices intact and portions © 2007 Gunnar Ritter, plus the Caldera license for the ancient UNIX parts — [`heirloom/LICENSE/`](heirloom/LICENSE/) |
| `heirloom/compat/{fnmatch.c,fnmatch.h,charclass.h}` | BSD-3 (VMware, Inc.; the Regents of the University of California), ISC and public domain (Todd C. Miller); OpenBSD via openssh-portable |
| `heirloom/compat/snprintf.c` | Powell/Weiss permissive |
| `research/heirloom/` | patches and extracts of the vendored engine; CDDL-derived |
| `src/apkg/md5.{c,h}` | public domain (Colin Plumb, 1993) |

Per-file headers are authoritative. Every Amix deviation inside the CDDL tree is marked with an
`AMIX PORT:` comment at the site and recorded in `heirloom/AMIX-PORT.md`, and each modified CDDL
file carries a "Portions Copyright" contributor line below its CDDL header.

Amiga UNIX is Commodore's; on 2026-09-23 Amiga Corporation approved distributing the Commodore
Amiga binaries this project builds on (see [`NOTICE`](NOTICE), which also carries the trademark
notices and the third-party attributions). This directory carries no Amix source, binary, manual, tape
or disk image; where the work needs to refer to factory material it does so by name, checksum and
pointer. Running the tools needs an Amix 2.1 system, real or emulated, and repackaging the factory
set needs a copy of the 2.1 install tape.
