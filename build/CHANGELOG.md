# Changelog

## 2026-12-29 — nightly: no shell error for a published tree with no catalog (bde548c5)

nightly-dist prints no shell error when the published tree it checks has no catalog; the line still stops at the step previous.

## 2026-12-29 — nightly: the published tree is checked before a line builds (5b6cc7fd, 86a9ec0a)

nightly-dist checks a line's published tree against the published locks before it builds; a stale, unknown or missing tree stops the line at once (step previous). docs/BUILDING.md says when the tree is refreshed.

## 2026-12-26 — check-ramdisks holds the netinstall images' /install to the tree (70282680)

- check-ramdisks reads each pinned netinstall RAM disk and compares its /install files with the tree the pins sit in, besides the modules it already checked; check-packages runs it. Tests in build/pkg/tests/test-ramdisks; docs/BUILDING.md names the cache variable.

## 2026-12-23 — check-ramdisks reads build/pkg/ramdisks-other-line (b7654ade)

RAM-disk images a line took from another line are still read, and their differing modules are printed NOT CHECKED with both sums instead of failing. This line lists ni-k30, ni-k46 and rdm-k30, made for 1.1; its own installer RAM disks have not been made.

## 2026-12-23 — check-ramdisks: installer RAM disks checked against the module pins (8ff5b7ca)

check-packages compares every module object in the installer RAM disks that media/inputs pins with the tree's module pins for its line, so a boot-module pin moved without new RAM disks fails at its own commit (it first showed at make dist's media step, z3660eth 1.0.0-15 on the 1.1.5 netinstall images); host test test-ramdisks in make test.

## 2026-12-23 — test-dist covers a static dependency in a shared dist (8e821109)

- test-dist checks a static recipe's `<dir>#static` dependency in a shared dist: built or kept by its stamp, its package kept out of the catalog, both trees in run-trees. On this line roll_recipe keeps the per-tree userland_pkg and skips it for a `#static` tree.

## 2026-12-23 — check-carried counts only the variant make dist builds (5b3cc1e4)

- A recipe that gains a shared variant is built as that variant only, so its published static version needs a carried line; check-carried (make test) now sees that, as the lock step already did. release/carried-1.1 keeps the static openssl 3.5.10-2 (7cc33cdc).

## 2026-12-23 — a recipe links a dependency's staged shared libraries (6bc2faf6)

- `amix_dep_shlibs <dep> <lib>...` in a recipe's build.sh gives `$AMIX_DEPLIBS_LDFLAGS`, `$AMIX_DEPLIBS_RPATH` and `$AMIX_DEPLIBS_RPATH_LINK` for a dependency's staged shared libraries, and the builder checks that the result needs them (NEEDED) and carries no build path. A static recipe in a shared dist gets `<dir>#static`.
- All 49 packages roll byte-equal to the record with it; wget 1.25.0-2 and openssl 3.5.10-2 equal their published bytes; make test green.
- docs/WHATS-NEW.md: 1.1.5 released 2026-12-23 (b7d7cc58).

## 2026-12-22 — docs/WHATS-NEW.md: GNU MP in 1.1.5 (7a0ebcb9)

GNU MP 6.3.0-1, new, contributed by SonnyJim.

## 2026-12-22 — docs: WHATS-NEW has 1.1.4 and the package updates after it (b0ab0ea1)

docs/WHATS-NEW.md has the 1.1.4 release and each package update after it, 2026-12-01 to 2026-12-17.

## 2026-12-22 — docs/WHATS-NEW.md: 1.1.5, in preparation (3aa22637)

## 2026-12-21 — pkgbuild stops when a recipe's argument hook fails (164d1f2c)

- pkgbuild.sh stops, naming the hook and its exit status, when a recipe's configure_args or make_args hook fails; before, the package was built with only the options printed so far. The hook must end with status 0, and a command substitution inside an argument is assigned to a variable first (build/pkg/README.md). 12 new checks in test-pkgbuild (161/161).

## 2026-12-21 — pkgbuild stops when an options hook fails (a1266ca5)

- pkgbuild stops when a recipe's configure_args or make_args hook fails, naming the hook and its exit status. Before, such a build went on with only the options printed so far. No package changes.

## 2026-12-17 — COMPAT for packages that ship a static library (4ab6f096, bf1f53ec)

- A staged .a now uses a listed COMPAT call when a member leaves it undefined; the archive holds no call's code (an archive with $AMIX_COMPAT_LIB's members is refused), the build records its calls in $BUILD/compat-left, and the program that links it lists them in its own COMPAT, which holds the one copy and ships the notices.
- A configure or link that misses a COMPAT call fails with the call to add and the BUILD_DEPENDS library that calls it. New: compatmeta defined-by.
- No package's bytes change (openssl and wget built before and after: identical). The packages README says what a library port lists.

## 2026-12-17 — privacy-allow covers the RFC 9500 test key (cf1ffb05)

- The published testRSA2048 key of RFC 9500 section 2.1 in the openssl smoke test, pinned to that file and its marker line.

## 2026-12-16 — the checks' allowlists cover OpenSSL's published test data (664e6623, 32fc9e5d)

- privacy-allow: the X25519 known-answer key of RFC 7748 section 6.1 in the openssl smoke test.
- release-allow: OpenSSL's upstream example text in ossl-cmp(1), x509v3_config(5) and openssl.cnf (example private addresses and the commented "password = secret" placeholders), each entry pinned to its file and value; a planted address or password in the same file still fails.

## 2026-12-15 — the mkstemp compat test no longer fails by chance (d0282d39)

- The test failed whenever the first generated character was X; it now checks for six letters or digits, and a second name that differs.

## 2026-12-14 — licence texts, draft builds, clearer gate messages, COMPAT=bzero (30d1c3e3, dcb5d16b)

- A recipe names its licence text with `LICENSE_TEXT` (a file it ships, or `spdx` for a text from build/pkg/licenses) and may give a `COPYRIGHT` line. A recipe whose package ships no licence text is refused.
- A package directory with no commit yet builds as a draft: epoch 946684800, a `-draft` PSTAMP, "draft no-commit" in BUILD.txt. `make dist`, the catalogs and mklock refuse drafts.
- `EXTRA_CFLAGS`, `MAKE_CFLAGS`, `ASM_REVIEWED`, `ZERO_OK` or `AMIX_LL_PRINTF_REVIEWED` set in package.sh is refused with a message naming the variable and build.sh, where it was silently dropped before.
- Gate messages name build.sh and the gate that failed.
- `COMPAT=bzero` gives a package bzero as a function.
- No published package changes: a full dist rebuilt every package of the published lock to the same bytes.

## 2026-12-13 — licence texts, draft builds, clearer gate messages, COMPAT=bzero (ae78b7b4, dba3b0f5)

- LICENSE_TEXT=spdx with COPYRIGHT writes the package's licence text from SPDX texts kept in build/pkg/licenses (MIT, ISC, Zlib, BSD-2/3-Clause, GPL-2.0/3.0, LGPL-2.0/2.1), and every build checks that the payload holds a non-empty licence text. COMPAT-NOTICES no longer counts as one.
- A recipe directory with no commit and no SOURCE_EPOCH builds as a draft at 946684800, marked in PSTAMP (-draft) and BUILD.txt; make userland, the catalogs, pkgmeta guard and mklock refuse a draft.
- A package.sh that sets a build.sh variable (EXTRA_CFLAGS, MAKE_CFLAGS, ASM_REVIEWED, ZERO_OK, AMIX_LL_PRINTF_REVIEWED) is refused before anything is built; the gate messages say build.sh; a failed payload gate's last line names the gate.
- COMPAT: bzero as a function of its own (COMPAT=bzero). A package that lists it gets the declaration in place of the <strings.h> macro, so it may define its own or take its address; every other package sees the same header bytes as before.
- A full dist roll gives the same package bytes as before.

## 2026-12-11 — make recipes/<name>: reuse and replacement together (merge of master)

A reused dependency's file also replaces earlier versions of its package in out/userland/pkgs; only the file a package's own build names is copied there. `make dist` and `make userland` reuse nothing.

## 2026-12-11 — make recipes/<name> replaces the package's earlier file (79810022)

Rolling one recipe after a version bump left both versions in out/userland/pkgs, and the catalogs step refused them. The rolled file now replaces the others of its package there, with one line naming them; a failed build removes nothing.

## 2026-12-11 — make dist leaves the checkout's package engine alone (a7a270af)

The apkg and release steps build pkgtools in copies under out/build/. Before, the container's engine and apkg replaced the ones built in userland/pkgtools on the host, which then failed with "cpio: not found" or were built again. The packages and the catalog are the same bytes.

## 2026-12-11 — nightly-dist: the whole refusal in the summary (612d102b)

A refusal that names no recipe is given as it stands instead of by its first word, and a step that exited 3 is quoted by its own [MISSING] line.

## 2026-12-11 — the hand-in store carries media input images (ded0ab06)

`media/inputs/<any>.handin` pins one image (`out/handin/<kit>/<name> <sha256>`); `build/pkg/handin` put, get and check cover it, and the media step places it from HANDIN_STORE. Without such a file nothing changes.

## 2026-12-11 — COMPAT: the libc calls Amix lacks; unchanged dependencies are kept (59c26e70, b4751d4a, 9cc6ef51, b75c62d4)

- A recipe lists the missing libc calls it needs, `COMPAT="strtoll mkstemp"`, and the build compiles them into the package from build/pkg/common/compat: 29 calls with their headers, a licence notice in the package, and gates that refuse an unknown or unused one. Each has a test that runs as m68k code on the build host and, in the compat-test package, on Amix.
- `make recipes/<name>` no longer rebuilds a dependency that has not changed. It prints "reused", or what changed. `REBUILD=1` builds them all; `make dist` and `make userland` reuse nothing.
- check-packages looks at INDEX.md and conf/ last, so stale generated files on a pull request hide no other fault.
- The fetcher's message names package.sh's SHA256 as the pin. docs/ci.md says when "host tests" is expected to be red.

## 2026-12-11 — build/pkg/README.md: hooks, variables and every gate (733854a3)

The styles, hooks and variables a recipe uses, and a table of every gate message with its meaning and remedy; build.sh is required; the prototype carries `i pkginfo`.

## 2026-12-10 — scan060-g14: tables whose cases lie before them; dist image job shows its build (c95e8036, ea0a1342)

- scan060-g14 sizes a constant-index switch table whose cases all lie before the dispatch (ncdu 1.19). Every entry must land on an instruction start inside the function, and nothing the scanner finds may lead into the table's words; each accepted table gets a NOTE. Before, such a table counted as empty and the file was refused. Verdicts over the published 1.1 packages are unchanged.
- dist workflow: the from-source image build shows its output as it runs, and its step ends after 150 minutes, so a hang names its step.

## 2026-12-10 — in-short workflow: the kernel-space packages in a fork's clone (f7e1b1ab)

A second job builds the kernel-space packages in a clone of a fork that has master alone, where a pinned commit of another branch has to be fetched from the public repository (tools/fork-clone-test). It fails when a pin names a commit nobody published or the build does not fetch it; with no such pin it passes with a warning that the fetch was not tested.

## 2026-12-10 — in-short workflow: the build guide's commands run as written (8a234deb)

The "In short" commands of docs/BUILDING.md run as written on a GitHub runner, weekly and on pushes that touch the build or the guide. tools/in-short takes them from the guide between its markers, for the workflow and for tools/vm-test, and fails when the markers are missing or malformed. docs/ci.md describes the job.

## 2026-12-10 — BUILDING: "Permission denied" in a container; test-dist follows the ids option (b0232759, f925719a)

- docs/BUILDING.md: what "Permission denied" inside the container means under SELinux and rootless podman, how to use podman (CONTAINER=podman), and which distributions were tested on a fresh install.
- test-dist checks the ids option as dist.sh passes it for docker, and for podman. Since 47830c69 the test looked for the old two-word form and failed; the build itself was not affected.

## 2026-12-10 — make dist under rootless podman; vm-test keeps a pass (e2afd07c, 47830c69)

- build, toolchain: make dist and the kernel kit build work under rootless podman: the user's ids are mapped with --userns=keep-id. Before, the container's user owned nothing of the mounted checkout and the build stopped at its first write. Docker is unchanged. Shown by a full make dist on a fresh Fedora 45 with podman.
- tools/vm-test: a later --write-result keeps the verdict of a run that passed.

## 2026-12-10 — scan060-g14: far-set table bases, long masks, known limits (a536d628, 04a5da32, 77c978fa)

- scan060-g14 keeps a switch table read through an address register set to it outside the 16-instruction window when every path to the load sets the register to the table (reaching definitions over the final listing). Before, such a dispatch was refused as unbounded.
- A compare-bounded table without that proof keeps its verdict and is counted in a NOTE by shape (swapped base and index, spilled base, another address on a path, an entry on a path): 210 tables in 82 published files. The scanner's text names these limits, and that C++ landing pads are not counted as entries.
- Only a long and (`andil`, `andl`) is taken as a bound on a table's long index.
- Verdicts over the published 1.1 packages are unchanged; the D4 gate's note heading covers every scanner NOTE.

## 2026-12-10 — containers run with SELinux labels off; scan060-g14 tables; vm-test locks (a83dd077, 12c08491, 39a51462, decf46fe, fe509834)

- build, toolchain, tools: the build's containers run with --security-opt label=disable, so on Fedora (SELinux enforcing) they can read the mounted checkout without relabelling it. Before, check-image failed, make tools rebuilt the published images from source and make dist stopped at its first step. docs/BUILDING.md says so under What you need. Shown by a full make dist on a fresh Fedora 45.
- build/pkg: scan060-g14.py sizes a switch table whose offsets are read through an address register (`movew %aN@(0,%dI:l)`) by its byte, bit-field, bias or constant-index rule, when %aN is shown to hold the table. Before, such a dispatch was refused as unbounded. Verdicts over the published 1.1 packages are unchanged.
- tools/vm-test keeps each run's lock beside its sha256, and against another commit's lock says when only that commit's own lines differ (amix, kit, media-epoch, media).
- The top README names what you need before the one-package commands too.

## 2026-12-10 — tools/vm-test: the guide's path on a fresh install; README order (0709bf18, 7b92662e)

tools/vm-test runs the build guide (host-setup, clone, make tools, make dist) on a fresh Debian, Ubuntu or Fedora cloud image in a throw-away virtual machine and compares the lock with a reference; tools/test-vm-test checks it on the host, and docs/ci.md says when it is run. The top README names what you need before the build commands.

## 2026-12-09 — check-packages: published versions are carried, and their epoch may not move (678fbeea, d3cb9151)

Every published version the recipes no longer build has its carried-1.1 line (build/pkg/check-carried, in make test), and a published version's epoch may not move (pkgmeta epochs). The same checks as on the development line.

## 2026-12-09 — carried-1.1 keeps the four versions the update replaces; dist proofs queue (ec3affff, f7d26455)

release/carried-1.1 names kbootset-1.1.0.261206-49, amxbase-1.0-44, python3-3.11.18-6 and amixbch14-1.3-11, each with the commit of the first published lock whose run built it, so the lock keeps them when the 12-09 update replaces them. dist.yml: a push during a proof waits, and only the newest waiting push runs after it; no proof is cancelled.

## 2026-12-09 — dist.yml: the proof runs in the published build image (424f93de)

The dist proof runs make dist in the published build image when it is the checkout's pins, the image every builder gets, and says in the summary's first lines which image it used. A new image-from-source job builds both images from the pins and compares them with the published ones; a snapshot-service outage there is a warning, any other failure red. A push cancels an earlier push's proof; the weekly and by-hand runs are never cancelled.

## 2026-12-09 — ci.yml's kit job takes the published build image; test fixes (bd4d889f, e4aa1064)

ci.yml's kit job takes the published build image when it is the checkout's pins, the path every builder takes, and builds the image only for a re-pin; it had built from source after a cache miss and failed while snapshot.ubuntu.com answered 5xx. test-check-distfiles needs no git identity or config of the machine (it failed on CI runners). test-dist's stand-in make dist has the progress lines.

## 2026-12-09 — host-setup: the measured host packages and a first check; progress lines (a0c425f4, 11ca1a8f, bbb59613, cb1c6854, 24200bce, cc54f2f5, bd1f6420, 56bae07f)

tools/host-setup prints, checks or installs the host packages a build needs, measured on bare Debian 13, Ubuntu 24.04, Fedora 45 and Arch images (Debian 12 by package versions); docs/BUILDING.md "What you need" opens with them and the README points there. make tools, make dist, make recipes, amix-cc and the image tools stop at once, naming the package or the fix, when docker is missing, not running or not the user's, or git, curl or buildx is missing; a missing docker is no longer taken for a failed pull. make dist and make tools say a line as each step, kernel, driver, kernel-space directory and package starts and ends, naming its log; built bytes are unchanged. A source whose site does not answer is one line when our copy is taken. docs/BUILDING.md has "Watching a build". dist.yml's bare-host job builds with only host-setup's list on the four bare images, weekly (tools/bare-host-test).

## 2026-12-09 — pkgmeta epochs names versions no published run built with the pinned gcc14 (7b18f137)

pkgmeta epochs notes, without failing, the published gcc14 versions that no published run built with the pinned gcc14-cross-amix; release/README.md says so beside the published-lock rule.

## 2026-12-09 — published package files keep their bytes; check-distfiles; make tools says what comes next (10f23d39, 1d9a87cd, aa36661d, 8663bd8a)

make lock refuses a package file that a published lock names when its bytes differ: a rebuild that differs takes a new version. tools/check-distfiles checks every source pin's copy on amix-distfiles, weekly (the distfiles workflow) and in CI for changed pins; six copies that were missing are uploaded. make tools ends by saying the build images are ready and names the commands that use them. test-amix-cc's nested --fix test no longer runs live.

## 2026-12-09 — make dist stops at once; the dist proof keeps its files (790b1145, 5466512c, f14fe6ed, 44da4467)

make dist stops before its first step, naming the command, when it has neither the content check's two lists nor RELEASE_PUBLIC=1, or no amix-system checkout; it used to build for an hour and then gap at release and media. The dist proof copies its logs, locks and catalogs into kept/ and the artifact uploads only that and the step logs by name (the globs had hit root-only directories in the media staging tree). The push trigger no longer includes docs/BUILDING.md and includes the release content check's files in tools/. test-amix-cc --fix writes image.ref's digest into amix-cc and docs/BUILDING.md. docs/ci.md says the runner's image is its own build.

## 2026-12-09 — tools/amix-cc: compile your own C program (35dbeaf5)

tools/amix-cc compiles a C program for Amix with only docker, using the published build image and our packages' flags. docs/BUILDING.md "Compile your own program" covers compiling, copying the program to the box and running it; the README points to it. test-amix-cc runs in CI. Proven on the 1.1 k30 and k46 base images.

## 2026-12-09 — the dist workflow runs weekly and on build pushes (ed138108)

.github/workflows/dist.yml (make dist twice from two clean clones on a GitHub runner, locks compared) ran by hand only, last on 2026-11-07. It now also runs every Monday and on every push to master that touches the build (build, userland, kernel, toolchain, system, release, media, the workflow itself, docs/BUILDING.md; not a push of CHANGELOG.md files alone). It is not a required check: a red run starts an investigation. Scheduled and pushed runs take no lock of record and compare the two runs with each other. The proof step may take 300 minutes. docs/ci.md says when it runs and how a red run is classed.

## 2026-12-09 — make dist fetches a pinned amix commit a clone lacks (ffe9fe76, 1359dbab)

make dist fetches a pinned amix commit a clone lacks (one branch, a fork) by its hash, from origin or the public amix, into out/cache/amix-repo, and stops naming the git fetch when it cannot. check-packages notes pins on another line and fails one in no branch of origin. BUILDING.md says so. Before, a clone of master alone stopped in kspace at zz9knet ("amix-dlm has no commit 8ec3a8d6").

## 2026-12-08 — a hand-in store; the nightly keeps a green tree (90cd98cf, e4a1efe6)

build/pkg/handin keeps the objects make dist does not build in a store outside the repository, by sha256 (put, get, check, key). With HANDIN_STORE set, the kspace step places the pins' hand-ins from it first; one the store lacks is a [MISSING] line naming the directory that hands it in. Without HANDIN_STORE nothing changes.

nightly-dist keeps a GREEN line's release tree at NIGHTLY_TREE_<line>/<line>-<commit>, with a MANIFEST line and <line>-current; the three newest stay, and any with KEEP.

## 2026-12-06 — make lock refuses test media (07930b0a)

A build whose out/media/MEDIA.txt starts "# TEST MEDIA" (MEDIA_TEST) is never locked, with or without LOCK; a build with release media or no media locks as before.

## 2026-12-06 — dist: the media step passes MEDIA_TEST (c84138ec)

make dist's media step passes MEDIA_TEST into its container when it is set, so `make dist media MEDIA_TEST=<label>` makes test media; unset, the step runs as before.

## 2026-12-06 — host pkgtools built for another directory are rebuilt; gcc14-pin's refusal (5000158c, 85540bc0)

Host pkgtools built for another directory (the build container's /src, or another checkout) are built again where they are, with one line saying why: run-selftests, amix-env.sh and make dist's own copy in out/build/pkgtools-host (common/pkgtools-host.sh, test-pkgtoolshost). run-selftests keeps its temporary files in one directory removed on exit; the makedepend wrapper no longer leaves its file behind. gcc14-pin.sh: a refused host GCC 14 tree names the build container and toolchain/extract-g14.sh; layout.sh says the shared tree holds one line's pin.

## 2026-12-04 — nightly-dist: a line's extra step (4faf8947)

NIGHTLY_EXTRA_<line> gives a line one more step after the lock, a script in the line's clone run on the host from the clone's top with DIST_OUT, SYSTEM and NIGHTLY_LINE set and the rest of the environment as given (so machine paths stay out of the repository); its exit status counts as a step's, and a path outside the clone or a script the clone lacks stops the line. Without the variable a line runs as before.

## 2026-12-03 — nightly-dist builds a line again when its published tree changes (145be289)

status-<line> records the published tree's catalog md5 after the date, and a line is skipped only when both its head and that md5 are unchanged (a status without the md5 counts as changed); the result gets release_previous_md5 and dist.log says why a head was built again.

## 2026-12-01 — check-carried: the carried lists checked at the version bump (3b56cff7, 107d078a)

build/pkg/check-carried checks release/carried-* against the versions the recipes declare, in a fraction of a second. make -C build test (tests/test-carried), check-packages and the first step of nightly-dist run it, so a version bump without its carried line fails at its own commit. A version that is computed, or not a literal assignment at a line's start, is refused by file and line. Every problem is named in one run.

## 2026-11-30 — the carried lists are checked before a build (ab93be68, a0f03ff4)

check-packages refuses a published package file the recipes no longer build when release/carried-<rel> lacks its line with the published sha256 (pkgmeta carried: the published locks' release lines against package.sh, the kernel pin.sh files and pkgtools' APKG/APKGENG versions; reads files only, about 0.2 s), and a carried line for a file still built or never published; each missing line is printed in full. mklock names every carried-list problem in one run, then fails with the count. A version bump of a published package now fails at its own commit, not at the lock step of a full make dist.

## 2026-11-28 — catalogs names every kernel-space package (91979638)

make dist's catalogs step fails when a kernel-space row (#kpkg) has no line in kernel/conf/names.conf, naming the package and the line to add, and leaves no kernel-space catalog; before, such a package was listed by its bare instance (zz9knet30, not zz9knet-k30). BUILDING.md's catalogs row says so. test-dist 137/137.

## 2026-11-28 — the drivers step builds zz9knet (87ee3663)

make dist's drivers step builds kernel/drivers/zz9knet/module on both lines, beside a4091, z3660scsi, z3660eth and xsurf, and kspace rolls zz9knet30/zz9knet46-1.0.0-1 from it. CI runs zz9knet's host tests (docs/ci.md), and BUILDING.md's drivers row names it. test-dist 135/135.

## 2026-11-28 — build/pkg ships a recipe's own install scripts (bd981475)

package.sh INSTALL_SCRIPTS names any of preinstall, postinstall, preremove and postremove, each a file of the package directory on an `i` line of the prototype; the driver copies them beside pkginfo and the roll stamps them with the epoch, so two rolls are the same bytes. pkgmeta check refuses request and checkinstall (apkg's pkgadd -n cannot ask), a missing, empty, duplicated or unlisted script, and any other i line; CONFFILES' class scripts go on beside them.

## 2026-11-27 — check-packages refuses a published version whose epoch has moved (328632b7)

check-packages refuses a published version whose epoch has moved (pkgmeta epochs): a recipe whose version release/'s locks or carried-* lists name needs SOURCE_EPOCH, or its directory's last commit must be the one that set its VERSION/PKGREV; the message names the package, the commit and the SOURCE_EPOCH to pin; a shallow clone is refused. nightly-dist names a tool's refusal (a published version rebuilt with other bytes) and never an earlier step's [FAIL] line. gcc14-env.sh's header and build/pkg/README.md's check-packages text match the code.

## 2026-11-27 — test-pkgbuild: the stub roll stamps times with the epoch (b69eceee)

The test's stub roll stamps every time with SOURCE_DATE_EPOCH, as the real roll does, so the VARIANT=shared check no longer fails when two builds stage in different seconds; package bytes unchanged.

## 2026-11-27 — nightly-dist: a published tree per line (0fbfe344)

NIGHTLY_PREVIOUS_<line> names the published tree each line's release step builds on, or none for a fresh release tree (next is not a 1.1 point release); RELEASE_PREVIOUS is the fallback; STOCK defaults per line; the result records release_previous.

## 2026-11-27 — nightly-dist; DIST_NETWORK (f01cd6bf)

nightly-dist runs the full make dist of each line from a fresh clone at its head through the lock step, with the release step on a published tree; a dated result per line (status, rc, time, the failing step and recipe with its log tail, catalog md5, lock sha256), a status line and a summary; an unchanged head is skipped, caches are carried to the next night, results older than 3 days are reduced to their logs. dist.sh: DIST_NETWORK, the steps' container network (none: every input from the caches).

## 2026-11-27 — test-pkgbuild's stub roll stamps with the epoch (663d2250)

test-pkgbuild's stub roll stamps every time with the epoch (663d2250, from next's b69eceee): the VARIANT=shared check, which compares two rolls of one package, no longer fails when they stage in different seconds.

## 2026-11-25 — the shared variant is the build default; DIST_OUT (12d473e6, 255aa056)

pkgbuild.sh, make dist and pkgmeta (pkginfo, catalog, fragments, build-order) take VARIANT=shared unless told VARIANT=static; userland/packages/conf holds the shared fragments, and a static catalog generates its own; check-packages checks both variants' build order. `make DIST_OUT=<dir>` builds into an output tree of its own, mounted over /src/out in the container, so two rolls can run at once with the same bytes (x11r63 6.3-15.s 15909334, motif 2.3.8-3.s 2af365c8, cde 2.5.3-4.s a726c8c9 from concurrent rolls).

## 2026-11-24 — pkgmeta: dependency floors in DEPENDS (e8d07248)

DEPENDS and SHARED_DEPENDS accept `name>=version` (amixrt>=1.0-5) and pass the word as written into the catalog line and deps.conf; BUILD_DEPENDS stays bare names. pkgbuild's amixrt/cxxrt check reads a floored word by its name. Recipes without a floor give byte-identical output.

## 2026-11-24 — scan060-g14: libm.a's gamma.o tables are known stock data (c99c83e4)

scan060-g14.py takes libm.a's gamma.o coefficient tables (sqrtpi through c, the 0x1f0 bytes ahead of _gamma, in .text) as known stock data, matched by the member's sha256. In dtksh, q4 decoded as movepw and failed the 68060 gate. Scans of existing programs are unchanged.

## 2026-11-23 — gates: the awk 060 scanner skips scan060-g14.py's data ranges (e9a389c6)

Under TOOLCHAIN=gcc14 the 68060 gate's awk scanner drops hits inside the data ranges scan060-g14.py prints with its new --data-ranges mode: sized switch tables, known stock data and data objects in .text. Before, it read a pointer in libelf.a xlate.o's x32 as cas2w and failed cde's shared dtsession. Real cas2 and 64-bit mul/div in code still fail the gate; objects, archives and the period toolchain are unchanged. Package bytes unchanged.

## 2026-11-23 — scan060-g14: libelf.a's xlate.o tables are known stock data (8b31502a)

scan060-g14.py takes libelf.a's xlate.o tables in .text (x32, fmsize, mtype) as known stock data, by the member's sha256 (1b0a1ad7); a pointer in x32 decoded as movep.l failed the D4 gate on cde's shared dtsession. The gcc14 gate selftest gains a stripped libelf probe that needs the sysroot to pass. Package bytes unchanged.

## 2026-11-23 — pkgbuild: the NEEDED gate knows the shared C++ runtime (04dd3767)

A binary that NEEDs libstdc++.so.6 must name cxxrt in package.sh's DEPENDS, as one that NEEDs libamixrt.so.1 names amixrt; the cxxrt package itself is exempt. The image's sysroot does not hold libstdc++.so.6, so a bare NEEDED of it, found nowhere on the binary's RPATH or in the sysroot's /usr/lib, now resolves to the pinned file of the gcc14 prefix (m68k-elf/lib/cxxrt/libstdc++.so.6, 62530457), which the cxxrt package ships as /usr/lib/libstdc++.so.6. Package bytes unchanged (bzip2-1.0.8-5 14d6e119).

## 2026-11-23 — make dist runs the images toolchain/image.ref names (fccf7a97)

Every make dist step but tools ran whatever amix-toolchain:dist (:media) was tagged locally; with master and next pinning different toolchains and images, one shared tag always left one line refused by check-image. A step now runs, in order: AMIX_IMAGE (AMIX_MEDIA_IMAGE) when set; else the image toolchain/image.ref names, by digest, which the new `toolchain/image-pull --use dist|media` fetches and checks as `make tools` does when it is not here yet, tagging nothing; else, without image.ref or with TOOLS_FROM_SOURCE=1, the local tags. An image.ref image that cannot be taken stops the step instead of falling back. Package bytes unchanged (bzip2-1.0.8-5 14d6e119 both ways). docs/BUILDING.md and toolchain/README.md say which image a step runs.

## 2026-11-23 — make kspace keeps the amix-paula repository in out/cache (800261b4)

make kspace keeps the amix-paula repository the kernel recipes read in out/cache/paula-repo, as it keeps the port's, so it is fetched once rather than at every run.

## 2026-11-23 — kspace keeps the amix-paula repository in out/cache (bb895bb2)

make dist's kspace step sets AMIX_PAULA_REPO to out/cache/paula-repo, beside AMIX_PORT_REPO, so the kernel recipes keep amix-paula across runs. They made it under out/build/kspace, which the step deletes at every start, so each run fetched amix-paula from GitHub again. test-dist checks the setting. The same change as next's 800261b4.

## 2026-11-22 — pkgbuild reads a shared object's undefined symbols from .dynsym too (214a657b)

The UNDEF gate reads a shared object's undefined symbols from its dynamic symbol table as well as its full one, so a stripped prebuilt is checked (libstdc++.so.6: 89, all defined by libamixrt.so.1 and libc.so.1; nm -u alone saw none), and refuses one nm reads no symbol from.

## 2026-11-22 — scan060-g14 sizes a PIC switch table whose base comes from the GOT (164bc608)

scan060-g14.py takes `moveal %a5@(d),%aN' as the table base of the bound-past-a-blt form when %a5 was set to the GOT by the function's lea and the slot GOT+d is an R_68K_RELATIVE to the table after the jmp (libstdc++.so.6's ctype<char>::is, six sites); libstdc++.so.6 now scans clean, 50 tables sized, and the 585 ELFs re-scanned give the same outputs.

## 2026-11-22 — gcc14-pin.sh pins libstdc++.so.6 (1a8817a0)

gcc14-pin.sh pins the shared C++ runtime, m68k-elf/lib/cxxrt/libstdc++.so.6 (625304574344, 1796012 bytes, NEEDED libamixrt.so.1; the same bytes in 276ef49 and next's d5a43a7), so a package ships it as PREBUILT.

## 2026-11-22 — repro-selftest builds the shared host tools once (4f21caa2)

repro-selftest builds build/hosttools once from the checkout and hands the set to both rolls (AMIX_HOSTTOOLS_BIN); its copies of build/ have no fetch-distfile or distfile cache, so run-selftests failed at repro since the host tools came in.

## 2026-11-22 — a recipe's shared variant, VARIANT (7b51a824)

A recipe with prototype.shared builds, with VARIANT=shared, the same package at VERSION-SHARED_PKGREV (PKGREV.word, 14.s: apkg's vercmp orders it right at any width) with the SHARED_ summary, description and dependencies, in <name>-shared. make dist VARIANT=shared picks it for the userland build and its catalog; static is the default and its bytes are unchanged (x11r6.3 6.3-14, motif 2.3.8-2). A recipe without prototype.shared builds static and says so.

## 2026-11-22 — gcc14-pin.sh for 276ef49; a shared object's environ (790fa636, b46e131f)

gcc14-pin.sh pins 276ef49's specs and libamixrt.so.1. The UNDEF gate takes environ and _environ as defined for a shared object, since every program now exports them; an executable's, and any other symbol, still fail.

## 2026-11-22 — scan060-g14 --explain reads hit addresses of any width (764aa717)

scan060-g14.py --explain reads scan060.py's hit addresses at any width, so a shared object's (linked at 0) are explained, and refuses a hit file whose hit lines do not match its HITS count; libXaw.so.6.1 now passes D4, no other verdict changed over 585 ELFs.

## 2026-11-20 — gcc14-pin.sh for 9d13dcd; amix_g14_fold_check (15a66acd)

gcc14-pin.sh pins 9d13dcd's cc1, libgcc.a, libamixc99.a, specs and libamixrt.so.1; amix_g14_fold_check refuses a compiler, or recipe flags, that leave fold-mem-offsets on, both bare and with AMIX_CFLAGS. gate-gcc14-selftest 32 checks.

## 2026-11-19 — scan060-g14: one instruction between a table load and its jmp (f5ce019f)

For the trusted-by-shape rule, scan060-g14.py reads past exactly one instruction between a table load and its jmp (libstdc++'s __facet_shims::__time_get<char>) when it changes no control flow, writes neither the index nor the jmp register and no branch lands on it; the NOTE names it. CDE's dtappgather and dtsearchpath now pass D4; no other verdict changed over the 543 ELFs and CDE.

## 2026-11-19 — scan060-g14 reads two libstdc++ switch forms (519664b5, 1c860f0e)

scan060-g14.py sizes two switch forms of the toolchain's libstdc++.a by their bound checks: a masked dispatch block entered only through `cmp #N,%dI; bls` (libiberty's d_special_name, 54 entries), and a bound branch after another conditional branch with the table base loaded by `moveal #T` (std::ctype<char>::is); widened, moved or removed bounds stay untrustworthy. --explain takes a scan060.py hit inside an instruction of its re-synced listing as a decode out of sync. No verdict changed over the 543 ELFs of the current payloads and the 1.1.2 catalogue; 38 of CDE 2.5.3's 41 refused programs now pass D4.

## 2026-11-19 — amix-xcpp and imakecpp quiet (6527ba04)

amix-xcpp and imakecpp no longer print cpp's "undefining __STDC_HOSTED__" warning on every run; output, predefines and exit status are unchanged. test-hosttools 26/26.

## 2026-11-19 — shared host tools and their gate (653c955c, ab3cd1a1, d58094bc, f1b5d5fc, 53f6bf82)

build/hosttools builds imake, makedepend, bdftopcf, mkfontdir, amix-xcpp and gencat from our pinned sources; pkgbuild.sh puts them first on PATH and hosttools.sh refuses a build that runs the build host's copies. bdftopcf and mkfontdir reproduce x11r63 6.3-11's 468 PCFs and 3 fonts.dir. gencat matches the stock AMIX 2.1c gencat byte for byte on tests/test.msg and on CDE 2.5.3's dtcalc.msg, in both formats; it exits 1 when a source error leaves nothing written (stock exits 0). docs/build-tools.md lists the container's tools and those built from source.

## 2026-11-17 — the release step runs older-apkg-check (7496d031)

After assemble-release.py, make dist's release step runs pkgtools' older-apkg-check.sh on out/release/1.1: the apkg of every earlier release of the series, built from its tag, must read every live row. A refused row fails the step; exit 3 (no git, tag or cc to check with) is a gap. The published 1.1.2 tree fails it (xsurf 1.0.0-4's kbootset= under apkg 0.3.11); the be3d20f1 tree passes, va2000 the only WAIT rows. test-dist 115/115.

## 2026-11-16 — release-together: the release step checks together-<release> (8ed5810c)

build/release-together reads release/together-<release> and the release catalog's live rows; the release step refuses a tree that breaks a rule (apkg's version order). test-together 10/10.

## 2026-11-15 — pkgroll: CONFFILES split as pkgmeta splits it (7c01eec0)

pkgroll.sh splits CONFFILES on tabs and newlines as well as blanks and commas, as pkgmeta does.

## 2026-11-15 — CONFFILES under a package's own PREFIX (189f6100)

pkgmeta lets CONFFILES name files under the package's own PREFIX as well as /etc and /var (X keeps its configuration in /opt/amix/X11R6/lib/X11); the class scripts and the roll are unchanged.

## 2026-11-15 — FORKDIRS; dist.sh builds va2000 (cf99407e, 5e281ea4, f52cc90d)

pkgbuild.sh takes FORKDIRS: directories of pinned forks are copied into a package's source before the patches; BUILD.txt and the lock name each (source <pin> <url> <commit> <path> digest <sha256>); pkgmeta checks the triples. dist.sh builds va2000 from its fork pin. build/pkg/README.md no longer names an internal reference.

## 2026-11-14 — kdrv rolls a recipe once its pinned source has the module (187b934e)

kdrv.sh takes KM_ONLY_IF_FILE, a file the pinned source holds once it has the recipe's module. While that file is absent, the recipe is said not to be in the pinned source yet, rolls nothing and is no gap; once it is there, a missing object is [MISSING] as usual. test-kdrv 11/11.

## 2026-11-14 — the drivers step builds xsurf (209969f0, e9338dad)

make dist's drivers step builds kernel/drivers/xsurf/module on both lines, beside a4091, z3660scsi and z3660eth, and kspace rolls xsurf30/xsurf46-1.0.0-1 from it. CI runs xsurf's host tests (docs/ci.md), and BUILDING.md's drivers row names it.

## 2026-11-11 — make tools pulls the published images (66798f35)

make tools pulls the published build images when toolchain/image.ref is present, and builds them on any failure, saying which it did. TOOLS_FROM_SOURCE=1 builds them and compares them with the published pair.

## 2026-11-10 — relative paths from the checkout's top; SOURCE_DATE_EPOCH dates the media (5a775c1, b2d70dd)

make dist reads a relative SYSTEM, LOCK, STOCK, RELEASE_PREVIOUS, ROM_MANIFEST, PRIVACY_PATTERNS or AMIX_DISTFILES from the top of the checkout, so `make tools SYSTEM=../amix-system` works as documented (it looked inside build/). SOURCE_DATE_EPOCH reaches the media step, and only it; the media's dates follow it, else the commit's time, and the lock's head gains a `media-epoch` line.

## 2026-11-07 — make tools checks the gcc14 tree digest (03886a3)

make tools checks the build container's GCC 14 against toolchain/gcc14-cross-amix.tree, as CI does, and stops before the media image when the digest differs. A new amix-system pin moves that digest too.

## 2026-11-06 — pkginfo lists the prototype's own classes after conffile (ca687f1)

pkginfo's CLASSES is `none`, then `conffile` when CONFFILES is set, then every other class the prototype names, in the order it first names them, so a device node whose group a conffile creates can be made after that file. The roll accepts classes after `none conffile`. pkgmeta refuses a class name other than 1-12 of a-z and 0-9 starting with a letter, and an object in class conffile that CONFFILES doesn't list.

## 2026-11-06 — kspace stops when a file built beside the packages is missing (9ca599c)

kspace stops with exit 1 when a kernel directory's recipes all roll (exit 0) but leave out a file it must build beside its packages, or leave a symlink there. `kspace_beside` in `build/dist.sh` lists them: kernel/dlm, `amix-cdboot`. An exit 3 stays a gap.

## 2026-11-05 — STOCK_PATCHED (1bbcbb8)

`STOCK_PATCHED` in package.sh, `<path>=<sha256>` words: a stock amix-system file the stage hook patches. The driver checks it against system/MANIFEST.sha256 before the hook and the payload's file against the listed sha256 after it. Needs TOOLCHAIN=period, and nothing may be compiled. Every ELF of the payload must be listed. The listed files are gated (ELF, undefined symbols, 68060) and never stripped. BUILD.txt and the lock carry a `stock` line per STOCK_ETC and STOCK_PATCHED file.

## 2026-11-05 — what make tools needs (77e858e)

`docs/BUILDING.md` says what `make tools` needs: a clone holding the pinned amix-system commit, and https to the Ubuntu snapshot and the toolchains' sources.

## 2026-11-05 — what the proof has shown (b644803)

`docs/BUILDING.md` and `release/README.md` say exactly what the proof has shown, on which machines and commits, and what it hasn't; the claim of the same bytes on every machine is gone.

## 2026-11-05 — a failed download says why and retries; only media may be a gap (f585f48, 6d21a89)

A stock package that can't be downloaded now says why: the fetch's output goes to `out/build/stock-fetch.log` and a failure prints its end. Downloads retry a dropped connection (`--retry-all-errors`); the sha256 still gates the bytes. `dist-proof` allows a gap only in `media`, which isn't in make dist yet; a gap in any other step stops the proof and the summary names its `[MISSING]` line. `dist.yml` prints `df` for both clones' filesystems after the proof, whatever its result. `tools/privacy-allow.txt` no longer exempts `root.shadow` under `media/`; any root hash in the tree is a hit.

## 2026-11-05 — release-check and privacy-check never pass without having looked (50e6735, 120f2b2)

`tools/release-check` no longer passes a 0-byte or truncated image, an empty directory, a file hidden by `.gitignore`, or empty lists, except a declared public rebuild, which says the lists were not used. Its verdict names what it read. `privacy-check` stops when it looked at nothing, and has `--empty-ok`.

## 2026-11-05 — a check that looked at nothing fails (5a0d731, 120f2b2, 4daeb6c, da55dbe)

dist-proof can put its second clone on another filesystem (`ELSEWHERE=`), which exposes directory-order faults; the summary names the machine, each filesystem and any step not compared. An exit 3 with no `[MISSING]` line now fails, and a lock of record works. `dist.yml` prints the runner's CPU, memory and disk, puts the second clone on its own filesystem, and has a `cold_image` input that rebuilds the image and lists every file against the cached one. `mklock`, `check-packages`, `pkgmeta` and the 68060 scan stop when they looked at nothing. A file a recipe builds beside its package reaches `out/<space>/beside/` and gets a `beside` lock line.

## 2026-11-05 — the dist workflow rebuilds as the public would (3e72129)

RELEASE_PUBLIC=1, stock packages from their release assets; its limit for the two runs is 180 minutes.

## 2026-11-05 — make dist runs on past a gap (d94eeb6)

A step's exit 3 no longer stops it: the lock is written and the gaps are named. Each step gets only its own inputs (STOCK had broken kernel-k46). Stock packages are fetched from release assets, the sha256 decides. RELEASE_PUBLIC=1 rebuilds without the private lists, same bytes. The lock records the media tools and the assets' URL file. The top Makefile hands on `apkg` and `release` too.

## 2026-11-04 — kmodpkg's notice headings (408e557)

kmodpkg heads a fork's licence in the copyright file by its component, without the build path.

## 2026-11-04 — What's new: the RAM-disk boot (38cb1f1)

docs: What's new lists the RAM-disk boot beside a software MapROM copy or a reset-proof RAD:.

## 2026-11-04 — release-check reads binaries; CI's merge-base fallback (ddb403c, 62e9598)

tools: release-check searches binary files and package members, images included, for the local patterns, by privacy-check's search and exemptions. ci: a push with no usable previous tip is checked from its merge base with origin/master; the logic moves to tools/ci-privacy-check.

## 2026-11-04 — privacy-check reads binaries (a31b586)

tools: privacy-check searches binary files for the local patterns (also as UTF-16) and refuses compiled Python (*.pyc, __pycache__/) in class 4. The repository's .gitignore now keeps compiled Python out everywhere.

## 2026-11-04 — NOTICES: rdate's acknowledgement (3135981)

release/NOTICES.md adds the acknowledgement rdate's rdate.c and rfc868time.c require ("This product includes software developed by Christos Zoulas.").

## 2026-11-04 — CI's host job checks out the whole history (f502489)

The host job's checkout fetches the whole history, so pkgtools' apkg suite runs its checks of the older client from history too (573 checks, 8 skip lines).

## 2026-11-04 — CI runs the pkgtools tests; NOTICES gains two acknowledgements (2a273e0, 0a0f248)

CI's host job runs `make -C userland/pkgtools test` with the m68k binutils, fakeroot and ncompress installed; PKGTOOLS_REQUIRE makes those tools and the host engine required, so their absence fails the step instead of skipping. docs/ci.md lists the step and the skips that stay. release/NOTICES.md adds the acknowledgements kern46m's floating-point emulation (University of California, Lawrence Berkeley Laboratory) and prngd (University of California, Berkeley and its contributors) require.

## 2026-11-04 — scan060-g14 notes a run without a sysroot (1b58b0f)

scan060-g14.py prints one NOTE when it runs without AMIX_SYSROOT: the known stock data in .text (KNOWN_STOCK_DATA) is then not applied. Its verdicts are unchanged.

## 2026-11-03 — release-check refuses a known-bad module (6b800be)

tools/release-check refuses an artefact carrying a module listed in tools/known-bad-modules.txt: a file or package member whose sha256 is listed, or nine in ten of the module's 512-byte pieces found at any offset in an image, ISO, floppy image or package (each piece found by a 16-byte anchor and confirmed by its sha256, so the list holds no module bytes). The first entry is the z3660scsi build from before its fixed-window gate. A floppy image or a single package is now read as a file instead of refused.

## 2026-11-03 — pkgmeta: a one-level mount point in SYSTEM_PATHS (772f99f)

A one-level SYSTEM_PATHS entry passes only as a mount point: one d line of that path with nothing under it (for the userland cdfs package's /cdrom). A file at the path, anything under it, or a whole top-level tree is still refused.

## 2026-11-02 — release-check's image mode tested on a real ufs (1aba914)

tools/test-release-check reads two ufs disk image fixtures, a clean one and one with a planted shadow hash and private address, fetched as distfiles (amix-distfiles release-check-fixtures-1).

## 2026-11-02 — release step scans with the GCC 14 sysroot; release-allow; gcc14 dcfd12d (c85a9ee, 3709c53, 07db7ea)

- make dist release scans with GCC 14's sysroot, so stock members' tables in .text are data as in the D4 gate.
- release-allow: the NNTP example addresses in pubsrc-2.1 and three 1991 X sources in Xsource-2.1 and X11r5src-2.1.
- gcc14-cross-amix dcfd12d: libamixrt.so.1 installed stripped (22728 bytes); nothing else in the image changes.

## 2026-11-02 — release-check; scan060-g14 section names; make dist apkg and release steps (30317c8, f5cbac3, c4349cb)

- tools/release-check: the content check for published files, moved from the media build: disk images (ufs slices file by file, other slices raw, swap must be zero, no build-box traces), ISOs, and repository trees with each package datastream read member by member; the ROM register and private patterns are given by path.
- scan060-g14 takes each code section's name from objdump -h, so a kernel whose .text has sh_name 0 decodes.
- make dist apkg (APKG and APKGENG into out/apkg) and make dist release (pkgtools' assemble-release into out/release/1.1, checked by release-check); the lock records both.

## 2026-11-02 — scan060-g14 decodes only the executable sections (f07fdb0)

scan060-g14 names each executable section for objdump (-j): with an address range alone, -D also decoded the .debug_* sections at address 0 of an unstripped shared library (libamixrt.so.1) and reported movep.

## 2026-11-02 — the build container carries its pins (3a30b19)

The build container carries the pins it was built from in /opt/amix/PINS; make dist runs toolchain/check-image first and stops on an image built from other pins or without the stamp. A stamped image of 33ebadc/43825b2 has the same TOOLCHAIN.sha256 as the unstamped one.

## 2026-11-02 — scan060-g14 decodes data objects in .text as data (c54a4c7)

scan060-g14 decodes a sized data object in .text (values-Xa.o's _lib_version) as data and runs objdump -D per executable section; under -d the object's hex dump hid the rest of .text and read as instructions.

## 2026-11-02 — make dist lists only tracked module and driver directories (d818fd4)

make dist lists module and driver directories by the files git tracks there (git ls-files). A leftover untracked directory under kernel/drivers or kernel/modules, such as a removed driver's gitignored build output, is no longer a recipe: the kspace step does not name it or exit 3 over it, and the modules step neither builds it nor takes its objects. Rolled bytes are unchanged.

## 2026-11-02 — pkgmeta dirs reads only tracked prototypes (e4aa3cf)

pkgmeta dirs reads only the prototypes git tracks, so make dist's kspace step no longer reads build output (after kernel-k46, kernel/port/build/cuts holds a cut's whole old tree with root bin man directories). In a git checkout dirs lists the tree with git ls-files and refuses when git cannot list it; a tree outside git, such as the tests' temporary trees, is still walked.

## 2026-11-02 — repro-selftest fixture: man directories root sys (122fe12)

The repro-selftest fixture recipe declares /opt/amix/man and /opt/amix/man/1 as 0755 root sys. The shared-directory rule refused the old root bin, and the container selftests failed at pkgbuild.sh.

## 2026-11-02 — MAN_REPLACES (7cf3775)

The package.sh key MAN_REPLACES lists the stock binaries a package replaces as `<binary path> <sect> <page name>` triples. pkgmeta check counts such a binary as documented by its page and refuses malformed entries, a page the prototype lacks, or a missing replaces.d/<PKG>.

## 2026-11-02 — shared directories are 0755 root sys in every prototype (80570cc)

pkgmeta check refuses a recipe whose prototype declares a shared directory (/opt, /opt/amix, /opt/amix/doc, /opt/amix/man and its sections, whatis.d, replaces.d) with other than 0755 root sys. The new pkgmeta dirs applies the same rule to the kernel-space prototypes; check-packages (CI) and make dist's kspace step run it.

## 2026-11-02 — the LLPRINTF gate reads only data sections (2647684)

The LLPRINTF gate reads strings only from an ELF's .rodata* and .data* sections, one section at a time, and reads a file without section headers whole, so code bytes no longer count as format strings (the cfb16 Xzz9000 matched "%Lo" in .text). The gcc14 env exports OBJCOPY.

## 2026-11-01 — FORKPIN sources; @PKG@ and depend in module recipes (67b1827)

pkgbuild builds from a fork a checkout pin names (package.sh FORKPIN: the git archive of its commit, fetched by hash into out/cache/forks/<name>). Module recipes take @PKG@ (the line's instance) in the prototype and KM_FILES, and a depend file as i depend.

## 2026-11-01 — shared-object gates, PREBUILT, the DES tables; fork driver recipes (24a07a6..89c6146)

- pkgbuild refuses a payload whose ELF NEEDs libamixrt.so.1 unless DEPENDS names amixrt. The new package.sh key PREBUILT ships pinned-prefix ELFs (sha-checked, not stripped). A shared object resolves against libc.so.1, the interpreter. The UNDEF gate counts strong undefined references only.
- scan060-g14 knows crypt(3)'s DES tables in .text (libcrypt.a's des_crypt.o, libc's crypt.o) as data by the member's sha256.
- Package recipes for the gayle and cdfs fork drivers under kernel/drivers; cdfs pinned at e63c513.

## 2026-11-01 — kdrv.sh for driver recipes; KM_PKG_VERSION; guarded deletes; What's new (a9ae32e, 1103523, 5b5c455, aa3b502)

build/pkg/common/kdrv.sh is the body of a driver directory's pkg/build.sh: it rolls each recipe for k30 and k46
from the objects make dist's drivers step built, exits 3 with a [MISSING] line for an object not built and 2 for an
unknown name, and runs an optional kdrv_prepare in its own compiler environment. kmodpkg.sh takes KM_PKG_VERSION, a
package-only revision. Every delete on a variable path in build/ and toolchain/ uses ${var:?}. Locks are identical
before and after. docs/WHATS-NEW.md lists new packages and features per release, linked from README.md.

## 2026-11-01 — gates for shared objects and their libraries (bcca619)

scan060-g14.py takes a shared object's function bounds from its STT_FUNC symbols, so a PIC switch's table label no
longer ends a function; executables keep their label bounds. The NEEDED gate checks shared objects too: no
interpreter, a SONAME, the same NEEDED rules; an RPATH may name only the box's own absolute directories under
/opt/amix or /usr; RUNPATH and TEXTREL are refused. pkgbuild's UNDEF gate finds a bare NEEDED through the binary's
DT_RPATH (in the package, then its BUILD_DEPENDS trees, then the sysroot), then in the sysroot's /usr/lib; a NEEDED
found nowhere fails, naming where it looked.

## 2026-10-31 — gcc14-pin.sh at f40055b; make dist's locks re-measured (3162004, 5d2e382, b8e8252)

build/pkg/common/gcc14-pin.sh pins f40055b and its two changed files. dist-proof gives two identical locks; against
the previous lock only the amix commit, the image, the gcc14 pin and the kits' KIT_REV label differ, and of the
packages only amixbch14's BUILD-INFO and PROVENANCE text files (the toolchain line) move. make dist's [MISSING] lines
name the missing input only; the privacy check's class 2 is "local tool files". A top-level CONTRIBUTING.md covers
sending a change, the licence, what never goes in, building and testing, commit messages and bugs.

## 2026-10-31 — make dist builds its own host pkgtools in out/build (781d869)

make dist builds its host pkgmk and pkgtrans in a copy of userland/pkgtools under out/build/pkgtools-host/, never
the checkout's build-host/: build-host.sh bakes its absolute directory into the tools as BINDIR, so tools built in a
checkout on the host named a cpio path the container lacks. A stamp of the copied files' digest skips a rebuild of
the same sources. test-dist 43/43.

## 2026-10-31 — make dist's userland step builds in BUILD_DEPENDS order (e90b0b8)

The new `pkgmeta build-order` lists each recipe after the packages its BUILD_DEPENDS names (a cycle or an unknown
name is refused); `--for` gives one package and what it needs. make dist's userland step and recipes/<name> roll in
that order, so python3 comes after pth and zlib (dist.yml run 41217293592 failed on that). test-pkgmeta 153/153.

## 2026-10-31 — the proof of make dist, run by hand in CI (b43f795)

build/dist-proof WORKDIR [COMMIT] runs make dist twice, from two clean clones at two paths, and compares the locks
(with LOCK=, each is also checked against the lock of record; exit 3 is a known gap). .github/workflows/dist.yml runs
it on workflow_dispatch only (timeouts: job 345 min, image 210, proof 120; image cached under ci.yml's key, which now
covers toolchain/sysroot-links; no registry, no secrets; artifact dist-proof). dist.sh mounts the image's passwd and
group with the caller's uid/gid added, for CI runners. release/README: the lock of record comes when 1.1 is frozen. Local
proof: two identical locks, 93 lines.

## 2026-10-31 — make dist builds kernel-k46; the NEEDED gate takes a path that is its library's SONAME (586d9f1, 118a966)

make dist's kernel-k46 step runs the port's hook kernel/port/cuts/build.sh with GCA, G14 and AMIX_SYSTEM, as
kernel-k30 runs k30's; its `kernel k46` lines go to out/kernels/k46.list and the lock, and a hook that prints none
fails the step. The rehearsal pair reproduces -53's seven sums and rolls kern46m -53 (6384988e), locks identical.
The gcc14 NEEDED gate accepts a DT_NEEDED path when the sysroot library at that path has it as its SONAME
(/usr/lib/libc.so.1; /usr/amiga/lib/libscreen.so as the stock X servers record it); other paths are still refused.

## 2026-10-31 — pkgbuild exports the package epoch for the whole build; two identical rehearsal locks (12c0b43)

pkgbuild.sh works out the package epoch (package.sh SOURCE_EPOCH, else the package directory's last commit) before
configure and exports SOURCE_DATE_EPOCH for the whole build, not only the roll, so GCC's __DATE__/__TIME__ are the
package's own; vim 9.1's version string had made two make dist runs differ. test-pkgbuild 72/72. The rehearsal pair
at 12c0b43 (two clones, different paths) gives byte-identical locks: 81 lines, 20 userland and 8 kspace packages.

## 2026-10-31 — scan060-g14 sizes bfextu and byte-indexed tables (ccbe90a)

A table indexed by `bfextu <ea>,<off>,<w>,%dI` is sized at exactly 2^w entries. A table whose index is provably a
byte or word (an and-mask, or a zero-extended load) and has no compare is sized from its own run of entries, only
when the run ends on a word that cannot be an entry; a NOTE names it as trusted by shape and the D4 gate lists the
NOTEs. A compare's bound is never overridden; two-level dispatches are refused. python3.11: textio.c's table now
sized; _PyBytes_FormatEx's stays UNTRUSTWORTHY. Verdicts on all 120 GCC 14 ELFs unchanged; selftest 21/21.

## 2026-10-31 — kmodpkg: the port commit for the k46 kit; the module's kabi from modcheck (5d283f4)

kmodpkg.sh asks for the kit with the port commit (KM_PORT_COMMIT, else kernel/port/port.pin's hash), so a bare
AMIX_PORT_REPO still gives the k46 kit its include-modelb. The module's kabi is the one modcheck says ok for (the
lowest its imports need, as mkmod tags it), not the kit's KABI: a k30.1.2 module rolls on a k30.1.3 kit and its
.moddata and copyright say k30.1.2. test-kmroot 12/12 (8/12 against the old script).

## 2026-10-31 — the first make dist rehearsal: two identical locks (2234f49, 6f3f516, f86507a, 1781a2c)

Two clean full clones, in the container, at different paths and times, give line-for-line identical locks (the
first such run: kit, kernel-k30, modules, drivers, 12 userland packages, both catalogs). Fixes it needed: the
kspace, userland and recipes steps build the host pkgmk/pkgtrans when a clean clone has none (2234f49); the
build-host-path check passes one-component paths such as /src (f86507a). Also: TOOLCHAIN=none for script-only
packages, where any compile is refused (6f3f516); dlm-src.sh's amix_src_treeish probes kernel/dlm before the root,
since amix has its own top-level Makefile (1781a2c).

## 2026-10-31 — amix-decls.h declares readv, writev, cbrt, copysign, isinf (a651b24); scan060-g14 sizes vim's switch tables (8bfb296)

amix-decls.h declares readv/writev (libc.so.1), cbrt and copysign (libm.a) and makes isinf gcc's builtin, as C99 has it
(isinf is in no AMIX library); what the X11/CDE trial needed for GNU Pth, FFmpeg and vim. The gcc14 060 scanner reads a
bound check before a bias and sizes a constant-index table from its entries (a NOTE names the limit); vim's gate is
CLEAN. gate-gcc14-selftest 20/20.

## 2026-10-31 — the kspace catalog names its packages from kernel/conf (0acf9a5); kernel-k30 runs k30's hook (e39cd58)

The catalogs step passes kernel/conf as the kernel-space catalog's --packages-conf, so a kernel package is catalogued
under its name (zeth46 as z3660eth-k46); a kspace staging dir with packages and no names.conf is refused. make dist's
kernel-k30 step runs `sh kernel/k30/cuts/build.sh` (the cut of record, sums refused if they differ); its `kernel k30
<path> <sha256>` lines go to out/kernels/k30.list and the lock. On the host all seven -63 sums reproduce in 16 s.
test-dist 35/35, test-lock 13/13.

## 2026-10-31 — the original site first, our copy as the fallback (80d9050); a kspace hook's exit 3 (7ce5a35)

amix_fetch tries, in order: the cache, AMIX_DISTFILES, the recipe's URL (the original site), then each fallback; the
sha256 decides every time, and a failed fetch names each source tried. pkgbuild.sh passes our copy as the fallback:
amigaux/amix-distfiles releases/download/<NAME>-<VERSION>/<the URL's file> (2026-10-31). A kernel/<dir>/pkg/
build.sh that exits 3 (an input outside its recipe absent) is recorded as waiting; the kspace step runs the rest and
ends with 3; any other non-zero still fails. test-fetch 12/12, test-dist 31/31.

## 2026-10-31 — KM_ROOT (a7e3dd8); the catalogs step (c8f419a)

amix_kmodpkg reads a recipe's object, VERSION, licences, depend= modules and KM_FILES at $KM_ROOT/<path>: the siblings
by default (amix-packages), the checkout for an in-amix recipe. A refused licence or depend= input now stops the roll
(it ran in a subshell and carried on). make dist's catalogs step calls pkgtools' gen-catalog.py as it is
over out/kspace/pkgs and out/userland/pkgs, with the staging root's confs and each space's own, into
out/{kspace,userland}/{catalog,catalog.md5}; the catalogs carry no time stamp, two runs are identical, and the lock's
catalog line is `catalog <space> md5 <md5> sha256 <sha256>`. test-kmroot 6/6, test-dist 30/30, test-lock 13/13.

## 2026-10-31 — a source from AMIX_DISTFILES (b880adb); kfsmod.sh and kmodpkg.sh take the toolchain from layout.sh (281127d)

amix_fetch reads $AMIX_DISTFILES/<the URL's last component> first and copies it in when it holds the pinned bytes;
other bytes give a warning and the URL is fetched as before; the sha256 stays the pin. Our copies are
amigaux/amix-distfiles release assets (releases/download/<name>-<version>/<file>); make dist passes AMIX_DISTFILES
read-only at /distfiles. test-fetch 7/7, offline. kfsmod.sh's modcheck and rebuild and kmodpkg.sh's modcheck source
layout.sh's AMIX_CROSS_ENV instead of the siblings' gcc-cross-amix (the k30 recipes failed at "modcheck refuses ufs");
test-kfsmod 3/3, including a static check that no common script sources through $AMIX_SIBLINGS.

## 2026-10-31 — a pinned commit is fetched by its full hash only (4952ec6)

git cannot fetch a short hash: make dist refuses a port.pin or fork pin whose commit is not 40 hex digits; the kspace
step pre-fetches port.pin's full commit into out/cache/port-repo; dlm-src.sh's fallback fetches only a full hash and
refuses a short one missing from AMIX_PORT_REPO, keeping the kit's PORT_REV label as given (fixes 38feabe). CI runs z3660eth's host test. test-dlmsrc 8/8, test-dist 26/26.

## 2026-10-31 — make dist's drivers step builds every module on the kit; CI driver host tests (ca08c0e)

The drivers step builds every driver module on both lines against this checkout's kabi 1.3 kit:
kernel/drivers/{a4091,z3660scsi,z3660eth}/module (a4091's also a4kt710) and the forks cdfs, gayle-ide, paula and
z3660rtg, each fetched at its pin by commit into out/cache/forks and built with its own Makefile. Every build starts
clean; z3660rtg links against our own monsw objects, not the retired stand-in. Objects go to out/modules/<line>/<name>
and the lock. Two clean runs give 20 byte-identical objects. CI runs a4091's and z3660scsi's host tests. test-dist 24/24.

## 2026-10-31 — dlm-src.sh takes the toolchain and the port from layout.sh (38feabe)

amix_dlm_build and amix_dlm_kit source layout.sh's AMIX_CROSS_ENV and pass its directory as GCA, instead of reaching
the checkout's siblings (wt/ in a worktree, / in the container). The ABI kit's port is AMIX_PORT_REPO; a recipe's
pinned port commit missing from it is fetched by hash from AMIX_PORT_URL. make dist's kspace step sets both (a cache
repository and port.pin's URL). test-dlmsrc 6/6.

## 2026-10-31 — make dist's kspace step calls each kernel/<dir>/pkg/build.sh (880ede1)

The kspace step runs every kernel/<dir>/pkg/build.sh in provider order (kernel/dlm, kernel/k30, kernel/port, each
kernel/modules/<m>, each kernel/drivers/<d>) with AMIX_BUILD_ROOT=out/build/kspace, copies their .pkg files into
out/kspace/pkgs and runs the one-version guard. A directory without a build.sh is named and the step
exits 3 after running the ones present; a failing build.sh stops it. test-dist 21/21.

## 2026-10-31 — the lock format and make lock (3be5063)

release/README.md specifies `#amix-lock 1`: the head (the amix commit, the epoch rule, a `dirty` line when
tracked files differ, the image); the inputs (every pin, distfile and the system manifest); the outputs (kit.digests,
modules, packages and catalogs per space, media, each by sha256); and the named exceptions. Sections in a fixed order,
lines sorted, one build one lock. build/mklock writes out/lock as dist's last step; `make lock LOCK=<file>` writes
nothing and refuses a build whose lock differs, naming each line. test-lock 12/12.

## 2026-10-31 — make dist exists: the driver, partial targets, docs/BUILDING.md (bfcfe76); static libraries as ar D writes them (56ffa22)

build/dist.sh is the driver, build/Makefile has its targets and the top Makefile only delegates. Steps in
order: kit, kernel-k30, kernel-k46, modules, drivers, kspace, userland, catalogs, media, lock; dist runs them all and
stops at the first that fails or is not there yet (exit 3, naming it). kit, modules and userland build. Each
step runs in the build container as the calling user, the checkout at /src and the system input read-only at /system;
it refuses a missing or mismatched system input and a shallow clone. docs/BUILDING.md describes the steps, out/ and the
reproducibility rules. A payload's static libraries get the member headers `ar D` writes (arnorm.py; dsnorm refuses
otherwise). test-dist 18/18, test-arnorm 6/6.

## 2026-10-31 — the engine normalises the roll; dsnorm.py only checks it (d5c4eb5)

The roll leaves the normalising to pkgtools' pkgmk and pkgtrans (ad02a5a), which write the datastream normalised under
SOURCE_DATE_EPOCH; dsroll.sh no longer touches the payload, control files or spool modes, and common/sortedfind/ is
gone. dsnorm.py is now a check that never writes: it refuses, naming the fault, a datastream that is unsorted, not
newc, with ino out of archive order, uid/gid/dev not 0, an mtime or pkgmap modtime off the epoch, a wrong directory
nlink or a payload mode that differs from pkgmap's. The host-path and CLASSES/PSTAMP gates stay. repro-selftest 7/7.

## 2026-10-31 — gcc14 remaps build paths; a host path in its payload refused (655529c)

gcc14-env.sh puts -ffile-prefix-map on CC and CXX: the build tree becomes /build, the checkout /src and the
toolchain /gcc14, the build tree's map last. The roll refuses a build-host path in a gcc14 payload; for the period
compiler, which has no such flag and gets fixed paths from make dist's container, it still only reports one.
repro-selftest 7/7.

## 2026-10-31 — the roll refuses a class CLASSES does not list; module node classes (e9f43c6)

The roll refuses, before pkgmk, an object whose class pkginfo's CLASSES does not list (stock pkgadd installs only the
listed classes and skips the rest silently, while pkgmk only warns), and a pkginfo without PSTAMP (pkgmk would write the
build host's name and the date). kpkgroll's pure-files gate takes a module's device node in its module's class (the
mod.d name, amix-dlm C3-5 v18 §1.2), or in none for a package minted before v18. New host test test-classes 13/13.

## 2026-10-31 — the roll's epoch is the package version's own (a73c4c7)

pkgbuild.sh gives the roll package.sh's new optional SOURCE_EPOCH key (seconds; pkgmeta refuses anything
else); without it, the time of the last commit that changed the package directory; never the environment's
SOURCE_DATE_EPOCH (such as the build container's). Without a key and without a commit, the build is refused.
test-pkgbuild 65/65 with a hostile SOURCE_DATE_EPOCH set; repro-selftest 6/6.

## 2026-10-31 — the package roll is byte-reproducible (01aad1b)

dsroll.sh is the pkgmk/pkgtrans step of both amix_pkgroll and amix_kpkgroll: the staged payload and control files are
set to SOURCE_DATE_EPOCH before pkgmk; dsnorm.py gives every spool object its pkgmap mode and the epoch and sets
pkgmap's modtime column to it; pkgtrans archives in sorted order; each newc header is rewritten in place (ino renumbered
in archive order with hard links kept together, uid/gid/dev 0, mtime the epoch). A control file naming the build tree
is refused. pkgbuild.sh takes SOURCE_DATE_EPOCH as given, else the package directory's last commit time; kmodpkg uses
KM_SOURCE_EPOCH. Two rolls from different paths, times and umasks give identical bytes (repro-selftest.sh, test-dsnorm).

## 2026-10-31 — check-packages covers userland/base/pkg; stock and directory man pages (f5b513b)

pkgmeta check, index and fragments take several packages directories as one catalog: one version guard and one owner
per conffile across them, one INDEX.md and conf/ in the first, other directories' packages linked by relative path.
check-packages checks userland/packages and userland/base/pkg together and skips a missing directory. The man-page
warning counts a directory's page for the files in it and the stock page of a STOCK_ETC file's name (case blind), from
build/pkg/stock-pages (3558 names, made by `pkgmeta stock-pages <whatis>`); it still warns where no page exists.
test-pkgmeta 145/145.

## 2026-10-31 — STOCK_ETC takes stock /etc defaults from amix-system (1608a4a)

A package.sh key STOCK_ETC names stock /etc files by path; after the stage hook the driver copies each from the
amix-system checkout and refuses one whose sha256 is not system/MANIFEST.sha256's or that the stage hook also
staged. pkgmeta check refuses a path not under /etc, not a regular file in the manifest, or not exactly one f or e
prototype line. The bytes never enter amix. The period 68060 datastream gate passes a data-only package.
test-pkgmeta 128/128, test-pkgbuild 61/61; the base package's seven conffiles roll and install equal to amix-system.

## 2026-10-30 — SYSTEM_PATHS, the base set, period builds, ESSENTIAL (ccb02f3, 9dbd943)

pkgmeta check refuses a prototype object outside PREFIX, /opt/amix/man, /etc, /var and the paths a new SYSTEM_PATHS
key names (a base package's /usr paths). SET gains `base` (every install), written first in sets.conf.
CONFFILES must be under /etc or /var. TOOLCHAIN=period builds through the driver: binutils 2.8.1's nm has no -D for
the stock libc.so.1, which had emptied the undefined-symbol gate and refused every period executable. ESSENTIAL=yes
writes APKG_ESSENTIAL=yes into pkginfo (apkg then refuses removal); any value but yes or no is refused.
test-pkgmeta 118/118, test-pkgbuild 55/55; a period base-style package rolls and installs under heirloom pkgadd -R.

## 2026-10-30 — the man-page warning reads /opt/amix/man/<sect>/<name> (92e2f36)

pkgmeta's man-page warning knows the packages' page layout (userland/packages/docs/man-pages.md): a file under man/
whose parent is a bare section number is a page named by its whole basename, aliases included; the classic
man<sect>/<name>.<sect> form still works. check-packages: 0 warnings over 13 recipes (was 13). test-pkgmeta 96/96.

## 2026-10-30 — the roll makes CONFFILES lines e conffile with their scripts (936af77)

pkgroll's amix_conffiles makes each CONFFILES line of the work prototype `e conffile` and adds
userland/pkgtools' i.conffile and r.conffile beside it as `i` lines, with no host path in the prototype; a path not
rewritten exactly once refuses the roll. Without CONFFILES the bytes are unchanged. New host test test-conffile
14/14; a toy package rolled at -1 and -2 keeps an edited file across pkgadd -R and writes .new.

## 2026-10-30 — CONFFILES, run-level link bands and man-page warnings (318c390)

package.sh may list CONFFILES. pkgmeta check refuses a CONFFILES path that is not an f or e line of
the prototype or is on two of its lines, one under PREFIX or outside /etc and /var or relative, an e object CONFFILES
does not list, one conffile listed by two packages, an object under /etc/rc.d, and a run-level link outside the boot
bands; pkginfo says CLASSES=none conffile for such a package and is unchanged otherwise. pkgmeta check warns about
commands and config files without a man page (5 current packages flagged). test-pkgmeta 93/93.

## 2026-10-30 — the s5 gate marks long-named packages UFS-only (a77c318); interim driver removed (ca7a835)

pkgroll.sh's s5 gate (GATE 3, amix_s5_mark) marks a package with an object basename over 14 bytes UFS-only:
APKG_FSTYPE=ufs goes into its pkginfo and the s5 rule is waived; a malformed APKG_FSTYPE, or one naming s5 when
the package has long names, is refused; packages without long names roll byte-identical. New host test test-s5mark
26/26. The interim driver build/pkg/common/pkgbuild.sh is removed; build/pkg/pkgbuild.sh drives every package.

## 2026-10-30 — gcc14-pin.sh re-pinned to the container build (5bd9c23)

gcc14-pin.sh pins cc1 ff4241a6, libgcc.a bb531a7d, libamixc99.a 78436c8b, specs 0e0d3ff1 (the container build of
b51ff39); G14 defaults to the extracted copy in out/toolchain/gcc14-cross-amix. gate-gcc14-selftest runs in CI without
the skip (PASS 19). Every gcc14 package is re-minted on the new pin before the next publish.

## 2026-10-30 — PROTO skips unlisted parent dirs; optional APKG_DESC (651c753)

pkgbuild.sh's prototype check leaves out staged directories that are only parents of listed paths (/usr and /usr/bin
under PREFIX=/usr/local); staged-only files, links and other directories are still refused, and the ok line names the
skipped parents. package.sh may set APKG_DESC, written to pkginfo after PSTAMP and used as the catalog description;
unset, every pkginfo is unchanged. test-pkgmeta 63/63, test-pkgbuild 44/44.

## 2026-10-30 — the packaging harness in the amix layout (5f48444)

build/pkg/common (moved in with the packages, 5649328) finds itself through AMIX_PKG_COMMON and builds into out/pkg.
The gate060, gate-gcc14 and onever selftests moved to build/pkg/tests and take the tree from layout.sh; `make -C build
selftests` runs them in the CI kit job (onever skips without the kspace catalog of record; gate-gcc14 skips because the
container's gcc14 is not the pinned prefix). The build container gains cpio. diffutils rolls from the amix layout with
sum -r identical to its recorded build.

## 2026-10-30 — build/pkg ready for the packages move-in (d9aa6fd)

pkgbuild.sh defaults to build/pkg/common; layout.sh gives the harness the tree: toolchains by GCA/G14 (the harness's
gcc14 pin must equal toolchain/gcc14-cross-amix.pin), pkgtools' host pkgmk/pkgtrans and scan060.py, kernel/dlm and
kernel/modules in-tree, output in out/pkg; an AMIX_PKG_COMMON naming amix-packages' recipes/common still works as it
is. New: styles/hooks.sh; source in the tree (src/, or SRCPKG's src/) when URL/SHA256 are unset; `pkgmeta index` writes
INDEX.md, never a README; index and fragments --check; check-packages in CI. VENDOR stays amix-packages. test-pkgmeta
59/59, test-pkgbuild 39/39; diffutils, coreutils and bzip2 build identically through the new driver.

## 2026-10-30 — build/pkg: the packaging framework (12153bd)

pkgbuild.sh builds and rolls a package from its package directory in two styles (styles/configure.sh,
styles/make.sh). pkgmeta checks package.sh and generates pkginfo, the catalog v1 line, the names/cats/deps/sets.conf
lines and the packages index, and holds the one-version-per-name guard over recipes, catalogs and staged packages.
pkginfo and catalog lines equal the interim driver's byte for byte for diffutils, bzip2 and coreutils. Host test
`make -C build test` (36/36), run in CI.
