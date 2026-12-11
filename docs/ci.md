# Continuous integration

`.github/workflows/ci.yml` runs on every push to `master` and on every pull
request against it. It is not required for a merge yet; a red run is a
finding to fix, not a gate. One red is expected: the job "host tests" on an
outside pull request that adds a package or changes a `package.sh`. Its last
step wants `INDEX.md` and `conf/` regenerated, and a new revision of a
published package needs its `release/carried-*` line already in
`make -C build test`. The maintainers add both when they merge
([CONTRIBUTING](../userland/packages/CONTRIBUTING.md#ci-on-a-pull-request)).

## What it runs

| Job | Step | Command |
|-----|------|---------|
| privacy | the privacy check over the new commits | `tools/ci-privacy-check` (`tools/privacy-check --range BASE..HEAD`) |
| distfiles | the copies on amix-distfiles of the source pins the push or pull request changes | `tools/check-distfiles --since BASE` |
| tests | the privacy check's self-test | `tools/test-privacy-check` |
| tests | the release content check's self-test (directories, datastreams, ISOs, floppy and disk images, known-bad modules, and two ufs disk images fetched as distfiles) | `tools/test-release-check` |
| tests | amix-cc's self-test (a stub in place of docker) | `tools/test-amix-cc` |
| tests | check-distfiles' self-test (a stub in place of curl) | `tools/test-check-distfiles` |
| tests | host-setup's self-test (stub os-release files and a stub docker; the install lines in docs/BUILDING.md are the script's) | `tools/test-host-setup` |
| tests | in-short's self-test (exactly the guide's marked block; refused when a marker is missing; the in-short workflow and vm-test hold no copy) | `tools/test-in-short` |
| tests | fork-clone-test's self-test, with a stand-in public repository (a pin on another branch fetched; red when neither the fork nor the public repository has it) | `tools/test-fork-clone-test` |
| tests | vm-test's self-test, no machine booted (arguments, the guide's in-short block, the seed, checksum signatures with a test key, the kept keys, the result) | `tools/test-vm-test` |
| tests | kernel/dlm host tests | `make -C kernel/dlm test` |
| tests | kernel/modules monsw host test | `make -C kernel/modules/monsw/module test` |
| tests | kernel/modules ramdisk host test | `make -C kernel/modules/ramdisk/module test` |
| tests | kernel/drivers a4091 host tests | `make -C kernel/drivers/a4091/test/host check` |
| tests | kernel/drivers z3660scsi host tests | `make -C kernel/drivers/z3660scsi/test/host check` |
| tests | kernel/drivers z3660eth host test (its parameter parser) | `make -C kernel/drivers/z3660eth/module test` |
| tests | kernel/drivers xsurf host tests | `make -C kernel/drivers/xsurf/module test` |
| tests | kernel/drivers zz9knet host tests | `make -C kernel/drivers/zz9knet/module test` |
| tests | build/pkg host tests (pkgmeta, the driver, the roll's normaliser, the COMPAT members, the dependency stamps); the carried lists of this checkout (`build/pkg/check-carried`) | `make -C build test` |
| tests | pkgtools: the host engine, then its eight suites (apkg, the kbootset consumer, conffile end to end, the no-http variant, conffile, contents-fsck, migrate, the repository tools) | `PKGTOOLS_REQUIRE="objdump fakeroot compress engine" make -C userland/pkgtools test` |
| tests | toolchain host tests (the distfile fetch, the m68k-gnu-bin shim, check-image, the image manifest) | `sh toolchain/test-tools` |
| tests | userland/packages and userland/base/pkg: every package.sh; the COMPAT members and their table in the README; the shared directories and the amix pins of the kernel-space recipes; a published version's epoch has not moved (reads the full history); every published version the recipes no longer build has its `release/carried-*` line; last, `INDEX.md` and `conf/` in userland/packages current: they are stale, and the job red, on an outside pull request that changes a `package.sh`, until the maintainers regenerate them at the merge | `make -C build check-packages` |
| kit | amix-system at its pin, checked | `system/fetch-amix-system DIR` |
| kit | the published build container, when it is the checkout's pins; else built here (or the cached build) | `toolchain/image-pull --use dist toolchain/image.ref`, `toolchain/check-image`; else `toolchain/container-build.sh DIR amix-toolchain:ci` |
| kit | the image's gcc14 is the pinned build (`toolchain/gcc14-cross-amix.tree`) | `toolchain/extract-g14.sh --check amix-toolchain:ci` |
| kit | the dlm kit, its tests and every module, in the container | `toolchain/container-kit.sh amix-toolchain:ci` |
| kit | the packaging harness selftests (68060 and gcc14 gates, one-version guard, the COMPAT calls run as m68k code, the reproducible roll, the host tools), in the container | `make -C build selftests` |

The range of the privacy check is the pull request's base to its head, or for
a push the previous tip of `master` to the new one. When a push has no previous
tip it can use, the range starts at the merge base with `origin/master`, since
published history is not judged again; a push of `master` itself then has no new
commits to check, and the maintainer's pre-push check has already read them.
With no history in common, everything is new (`--all`).

## Public rules only

The privacy check has public classes (private addresses, local tool files,
secrets, images and oversized blobs, the system files in
`system/MANIFEST.sha256`, AI attribution in our messages) and a maintainer's
local extras, read from the `PRIVACY_PATTERNS` and `PRIVACY_BLOCKED`
environment variables. The local list never enters this repository, so CI
runs the public classes only and says so in its log. Every maintainer's push
still runs the full check, local list included, from the pre-push hook.

## The kit job

The kit job takes the build container `toolchain/image.ref` names, by digest,
as `make tools` gives it to every builder, when that image is this checkout's
pins (`toolchain/check-image`, and its gcc14 against
`toolchain/gcc14-cross-amix.tree`); so every push also tests the path an
outside builder takes. A push that re-pins a toolchain or the system files,
before the new images are published, builds the container here instead, from
the two toolchain pins and the AMIX system files. Then it builds the dlm ABI kit for both
kernel lines, its tests and both lines of every module in kernel/modules,
all with the pinned compilers. The system files come from
`amigaux/amix-system` at the commit in `system/amix-system.pin`, checked
against `system/MANIFEST.sha256` and `system/SYMLINKS` before anything is
built; the 68040/68060 port comes from `kernel/port/port.pin`.

Building the container is most of the time, so a built image is cached: a
`docker save` of it, compressed with zstd, under a key made from the files
it is built from (`Containerfile`, the pins, `base-*.distfile`, `container-build.sh`
and the `system/` pin, manifest and check). Any change to those builds a new image;
anything else loads the cached one. The image is about 650 MB of the
repository's 10 GB cache, and only the newest is useful: when a push to
`master` saves a new image, the job deletes the images of every other key
(it has `actions: write` for that alone). A restore that fails on the cache
service's side is tried once more before the image is built from scratch,
and the build retries apt against the Ubuntu snapshot service, which answers
5xx at times, for minutes: an index it cannot fetch fails the update, which
is tried again. The step summary lists the digest of
each kit and the sha256 of each module object; `kit.conf` and `NOTICE` name
the amix commit, so the kit's second digest leaves them out.

The harness selftests build the host packaging tools
(`userland/pkgtools/heirloom/build-host.sh`) first. The one-version guard's
selftest needs the kernel-space catalog of record, which stays in the
amix-packages clone until the kernel-space packages move; CI has none, so it
skips (exit 77) with a warning on the run. Locally it finds amix-packages
beside the main working tree, or `AMIX_KSPACE_REPO`. The reproducible-roll
selftest is the gate that a rolled `.pkg` is byte-identical when rolled again
from another path, at another time, under another umask and on another
filesystem (the container's `/tmp` and `/dev/shm`).

The container's gcc14 is the one gcc14 packages are built with, in CI and
on the host (`toolchain/extract-g14.sh` copies it out). The kit job checks
the image against its pin first, so the gcc14 gates' selftest runs against
the pinned compiler.

The pkgtools step needs m68k binutils (`binutils-m68k-linux-gnu`), `fakeroot`
and `compress` (`ncompress`), which the job installs. `PKGTOOLS_REQUIRE` makes
each of them, and the host engine, a requirement: a missing one fails the step
instead of skipping the checks that use it. The checks that need inputs kept
outside this repository still skip, each named on its own line in the log:
contents-fsck's factory database cases; and among the repository tools, the
published tree's pinned constants, the amix-packages kernel-space comparison,
the m4 checks (the stock Cdev package and the install disk), and the checks
that need the cross-built Amix binaries (apkg.conf's classes, installf, APKG
removing itself, the APKGENG mark).

The kit job does not build the kernels or the media; the dist workflow does. Host-test cases
that need inputs outside this repository (stock kernels, floppies) skip
themselves and say so.

## Running it locally

Each step is an ordinary command; run it from the top of the repository. The
host tests need a C compiler, `make`, `python3` and zlib's headers
(`zlib1g-dev` on Debian and Ubuntu); the pkgtools step also needs
`binutils-m68k-linux-gnu`, `fakeroot` and `ncompress`. The kit job needs docker (or podman,
with `CONTAINER=podman`) and network access to GitHub and the GNU mirrors.

## The dist workflow

`.github/workflows/dist.yml` is the proof of make dist. It runs on `master`
only:

- weekly, on Mondays at 04:23 UTC;
- on every push to `master` that touches the build: `build/`, `userland/`,
  `kernel/`, `toolchain/`, `system/`, `release/`, `media/`, the workflow
  itself, or the content check the release and media steps run
  (`tools/release-check`, `tools/privacy-check`, `tools/lib/`, its allow and
  known-bad lists), or the host packages (`tools/host-setup`,
  `tools/bare-host-test`). A push that changes only `CHANGELOG.md` files, or only
  other files (`docs/`, the rest of `tools/`, the READMEs at the top), does not
  start it. Other documents inside them do: the kit carries `kernel/dlm`'s, and a
  commit in a package's directory moves that package's time stamps. A push
  during a proof waits for it, and only the newest waiting push runs after it
  (no proof is cancelled; a newer pending one replaces an older);
- by hand (workflow_dispatch) before every release, and whenever a maintainer
  wants one.

The weekly run and a run by hand each have a group of their own, so a push
neither waits for them nor replaces them.

Like `ci.yml` it is not required for a push: a red run starts an
investigation, it does not block anything. It fetches amix-system at its pin, takes the build
container from the same cache as the kit job (the same key, so either job's
image serves both), and runs `build/dist-proof`: make dist twice, from two
clean clones of the commit at two different paths and on two filesystems, and
the two locks compared. The second filesystem is a fresh ext4 in a sparse file,
mounted for the job: its directory hash seed is its own, so a build that depends
on the order a directory lists in fails here. Given a lock of record (`release/amix-<version>.lock`, the
dispatch's `lock` input), each run is also checked against it. A scheduled or
pushed run has none: a lock of record names the commit it was built at and is
committed after it, so no `HEAD` of `master` has its own; those runs compare
their two locks with each other, and the summary says so. The release step
runs as a public rebuild (`RELEASE_PUBLIC=1`, `docs/BUILDING.md`), with the stock
packages from their release assets and no published tree, so its tree has no older
versions. Only `media` may be a known gap, while an input it takes by sha256 is
not to be had; a gap in any other step, or any other failure, fails the run. The summary lists each step and the lock's
sha256, and after the proof the free space of both clones' filesystems, whatever the
result. The locks, the step logs and the catalogs are kept as the run's `dist-proof`
artifact: `build/dist-proof` copies them into `proof/kept/<run>/`, and only
that directory is uploaded, since `out/build` holds staging trees with
directories only root may list. The step logs are also taken from the two run
directories by name, in case the job is cut off before dist-proof copies them. A cold image build reports its time in the summary. The job's
limit is 345 minutes (the image build 210, the two make dist runs 300).
The proof job also writes `tools/host-setup --check` into the summary: the
runner has the tools docs/BUILDING.md names, and many more.

Beside it, the `bare-host` job tests that list itself: for each of
`debian:stable`, `ubuntu:24.04`, `fedora:latest` and `archlinux:latest`,
`tools/bare-host-test` starts the bare image, installs only what
`tools/host-setup` names for it (no recommended packages), and as a user in the
docker group runs `tools/host-setup --check`, a clone, `system/fetch-amix-system`,
`make tools`, `tools/amix-cc` and `make recipes/grep`, driving the runner's
docker through its socket. A list that has lost a package, or a distribution
that has renamed one, shows here within a week. About 3 minutes an image.

### A red run

A red run is read the working day it happens, and a red run on `master` comes
before new work. Each is one of three kinds, and the fix follows the kind:

- **Our commit.** A change in this repository broke the build or made it
  depend on the machine: the step log names the step, and the commit range
  since the last green run holds the cause. It is fixed on `master` like any
  release-line fault.
- **The outside world changed.** Something the build fetches or runs on, and
  does not pin, behaved differently: the runner's image, a site that was down,
  the snapshot service, a kernel limit the runner sets otherwise. The build is
  made independent of it where it can be; what a stranger could meet as well
  gets a line in `docs/BUILDING.md`.
- **The test is wrong.** The workflow or `build/dist-proof` judged a good build
  bad (a timeout too short, a full disk of its own making, a check that no
  longer fits). The workflow is fixed; nothing in the build changes.

Before a release it is run by hand on the commit the release is made from,
and that run must be green.

The job records the runner's CPU model and CPU count, memory and disk space in
the summary. Both clones run on that one runner, so the two locks say nothing
about another machine; a lock from another machine has to be compared by hand,
and shows only that those two machines agree. The CPU model names one x86-64
part, and the next run may get another.

The artifact also holds `image/ci.manifest.gz`, every file of the image the job
used (`toolchain/image-manifest`). The lock's image line covers only the
toolchains under `/opt`; this is how the rest of two images is compared. The
dispatch's `cold_image` input builds the image from scratch even when the cache
has it, leaves the cache as it is, keeps `image/cached-vs-cold.diff`, and runs
make dist in the new image.

The image is the published one `toolchain/image.ref` names, by digest, the
one `make tools` gives every builder, when it is this checkout's pins: so a
green run says this commit builds the same bytes twice in the published
image. A push that re-pins a toolchain or the system files before the new
images are published, or a dispatch with `cold_image`, builds the image here
from `toolchain/Containerfile` and the pins (or loads the cache of such a
build) instead. The summary's first lines say which image the run used: the
published one with its digest, or built here and why.

Beside the proof, the `image-from-source` job builds both images from the pins
on a runner with no layer cache and compares their toolchain files with the
published images' (`make tools` with `TOOLS_FROM_SOURCE=1`): a green job says
the recipe still builds what is published. The image's apt reads the Ubuntu
snapshot service, which answers 5xx at times, for hours; a build stopped by
that alone ends with a "snapshot service down" warning in the summary, not
red, and says nothing either way. Any other failure is red.

The container runs as the runner's uid, which has no name in the image:
`build/dist.sh` mounts the image's passwd and group with the caller added,
since the host pkgtools' smoke tests ask `id`.

## The in-short workflow

`.github/workflows/in-short.yml` runs the commands of `docs/BUILDING.md`'s
"In short", as written, on a GitHub runner: what a reader who follows the
guide gets. `tools/in-short` prints the block between the guide's `in-short`
markers, and the job runs that in an empty directory, with none of our settings,
stopping at the first command that fails. It fails as well when the markers are
missing. So the clone is the guide's own, a plain `git clone` of the public
repository, and builds `master`'s tip: the pushed commit, unless another push
came first. The summary names the commit built.

It runs on `master` only, and is not required for a push:

- weekly, on Mondays at 05:23 UTC;
- on every push to `master` that touches the build, as the dist workflow (not
  for that workflow's own files), and one that touches `docs/BUILDING.md`, the
  top `Makefile`, `tools/in-short`, `tools/fork-clone-test` or the workflow
  itself. `CHANGELOG.md` files alone do not start it. A push during a run
  waits for it, and only the newest waiting push runs after it;
- by hand (workflow_dispatch) before every release.

It has a queue of its own: it neither holds up the dist workflow nor is
replaced by it. It builds once, so it proves the guide, not the bytes; the
summary gives the catalog's md5 and the lock's sha256, and the `in-short`
artifact holds the lock, the catalog and the build logs. The lock is to be the
dist workflow's for the same commit. A red run is classed as above (A red run).

The workflow's second job, `fork`, builds as the owner of a fork does. A
kernel-space recipe may pin an amix commit of another branch (a kit commit of
`next`), which a fork made of `master` alone lacks, and so does its clone: the
build has to fetch it by its hash from the public repository.
`tools/fork-clone-test` makes such a fork of the pushed commit (one branch, no
tag), clones it, and runs make dist's kernel-space steps there (`kit` to
`kspace`). It names each pin the clone lacks and checks that the build fetched
it. A commit that neither the fork nor the public repository has, or a build
that does not fetch, fails the `kspace` step, and the job is red. When every pin
is in `master`'s history there is nothing to fetch: the job is green with a
"no pin to fetch" warning, since it then proves only that the steps build.

## The fresh-install test

The runner always has docker and git, and it is one Ubuntu. What it cannot
show, a machine that has never had either, and the other distributions, a
virtual machine shows: `tools/vm-test DISTRO`, on a Linux host with KVM, run
by hand monthly and before a release, not in CI. It boots the distribution's
current cloud image (Debian 13, Ubuntu 22.04, Fedora's current release),
after checking it against the vendor's signed checksums (the keys are in
`tools/vm-test.keys/`), with nothing of the host inside but a git bundle of
the commit. There, as a user with sudo, it runs `tools/host-setup --run`, then
in a new login the `docs/BUILDING.md` "In short" block, the lines between its
`in-short` markers (`tools/in-short`), with the clone made from the bundle, so the guide and the
test cannot drift. Each run writes `result`: the image and its sum, the
machine, the commit, each step's rc and seconds, the catalog's md5, the lock's
sha256 (with `--against`, compared with the dist workflow's lock of the same
commit) and the verdict. The machine is thrown away after each run. Sizes are
`--cores 4 --mem 8` and `--cores 2 --mem 4`; with `--podman`, Fedora's own
podman takes docker's place. A red run is classed as above (A red run).

## The distfiles workflow

A build takes each source from its original site, and when that fails from
our copy, a release asset of `amigaux/amix-distfiles`; the sha256 pin decides
either way. A copy that is missing is only noticed the day the original site
is down, so `.github/workflows/distfiles.yml` checks every copy: weekly, on
Mondays at 04:53 UTC, and by hand. It needs no build and takes a few minutes.
`tools/check-distfiles` downloads each copy and compares it with its pin: a
copy that is missing or has other bytes fails the run. It also asks each
original for its first byte, and lists the ones that do not answer as
warnings: those are the sources whose copy is carrying builds that week. The
summary shows the failures and the warnings. The `distfiles` job of `ci.yml`
runs the same check on the pins a push or pull request changes, so a new pin
whose copy is not uploaded shows at once. Uploading a copy is a publish, done
by a maintainer.
