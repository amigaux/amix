# toolchain

The cross compilers that build Amix, pinned by commit, and the recipe of the
build container that holds them. Their sources stay in their own
repositories; nothing here is vendored.

## The pins

| File | Toolchain | Builds |
|------|-----------|--------|
| `gcc-cross-amix.pin` | GCC 2.7.2.3 and binutils 2.8.1 for `m68k-cbm-sysv4` | kernel space: kernels, loadable modules, drivers, the dlm kit |
| `gcc14-cross-amix.pin` | GCC 14.2.0 and binutils 2.43.1 for `m68k-elf`, with AMIX's return convention (pointers in `%a0` and `%d0`, structs in memory) | userland: C and C++ programs and libraries |
| `gcc14-cross-amix.tree` | the build of that commit amix uses: the digest of the container's gcc14 file list (below) | |

Each pin is one line, `<repository URL> <full commit hash>`, the same format
as `kernel/port/port.pin`.

gcc14-cross-amix is pinned in the organisation's fork. Its branch
`upstream-58130fe-plus` is Antti Sokero's upstream at `58130fe` plus the
commits on their way to it: the runtime built for the whole 68020–68060 range
so it also runs on a 68881/68882 (and a check that it does), a refusal of a
sysroot without `stdint.h`, and shared libraries: `gcc -shared`,
libamixc99's `__cxa_finalize` for them, their constructors run after the
program's start-up, a binutils patch so gas keeps a PIC relocation
against an exported symbol (a library's pointer to its own exported data can
then be bound to the program's copy), and libamixrt.so.1, the runtime a
shared library needs, which the image also copies to the sysroot's
`usr/lib`, where the box has it. The release line pins the branch
`release-1.1`: the fork's `1.1` tag (the commit amix 1.1 was built with) plus
its 1.1.x fixes, today ld putting the library names first in `.dynstr`, where
AMIX's runtime linker reads them, and two checks (`check-dynstr-order.py`,
`check-got-addend.py`). The development line pins the fork's `next`, which has
those fixes too (`release-1.1` is merged into it, never the other way). Both
carry three GCC patches that `build-cross.sh` applies to the release: upstream's
fix for GCC PR target/126121 (`bset`/`bclr` on a byte in memory with a bit
number of 8 or more changed bit `n & 7`, where C changes nothing), a guard
against the bit-field clear at offset `7 - n` that the fix alone leaves, which
writes the byte before, and a fix to the fold-mem-offsets pass, which on m68k
deleted an add that a memory-to-memory move's destination still used, so the
store went one element too far. The specs also turn that pass off
(`-fno-fold-mem-offsets`) at every level, and the runtime libraries are built
without it. The fork's `tools/check-bset-mem.py` finds both PR 126121 forms in
objects, archives and programs, and `tools/test-wrong-code.sh` runs the cases;
both are in the image with the toolchain. Once upstream has the patches,
the pin moves back to upstream. Kernel-space code is never built with GCC 14: it
has to be object-compatible with what AMIX itself was built with.

Both toolchains need an AMIX sysroot (the system headers, libraries and
startup objects). That is the `usr/` tree of `amigaux/amix-system`; see
`system/README.md`.

## The build container

`Containerfile` builds both toolchains from their pins on a fixed base image
(Ubuntu 24.04, pinned by digest, host packages from a fixed archive
snapshot, the same release as CI's runner; the two packages https needs first
are that snapshot's too, pinned by sha256 in `base-*.distfile`). `container-build.sh`
prepares its inputs and runs the build, with the toolchains and amix-system each
exported at its pin under a fixed umask:

```sh
system/fetch-amix-system /path/to/amix-system                 # at its pin
toolchain/container-build.sh /path/to/amix-system            # docker
CONTAINER=podman toolchain/container-build.sh /path/to/amix-system
```

The media step's tools are in an image of their own, `Containerfile.media`,
layered on the build container by `container-media.sh`: xorriso from the same
Ubuntu snapshot, and amitools from its source archive (`amitools.distfile`), run
from where it is unpacked. Nothing below them is rebuilt, so the build container
keeps its digest and no package can see these tools; `container-media.sh` refuses
an image whose toolchains differ from the build container's. They live in
`/opt/amix-media`, and `TOOLS` there lists them for the lock's `media-tools` line.

It exports each toolchain's tree at the pinned commit with `git archive`,
fetched from the pin's URL, or from a local clone named by `GCA_REPO` or
`G14_REPO`. The GNU source tarballs are fetched by the build and checked
against their sha256, and the system input is checked against
`system/MANIFEST.sha256` first. A build from scratch takes about six minutes
on a 32-core machine, most of it GCC 14.

Reproducibility: every path inside the image is fixed (`/opt/amix-cross`,
`/opt/amix/...`), so no build folder, user name or host path of the machine
that builds it reaches the toolchains; `SOURCE_DATE_EPOCH` (fixed in
`Containerfile`, kept across pin changes) sets the dates, and the members of
every static archive are normalised to it. `/opt/amix/TOOLCHAIN.sha256` lists the sha256 of every
file under `/opt/amix-cross` and `/opt/amix`, so two builds' toolchains are compared by that one file:

```sh
docker run --rm amix-toolchain:<tag> cat /opt/amix/TOOLCHAIN.sha256 > a.sha256
```

That list leaves out the rest of the image: the Ubuntu base, the host compilers and
tools. `toolchain/image-manifest` covers all of it, one line per path with its
sha256, mode, owner and link target and without times, so `diff` compares two
images whatever their ids:

```sh
python3 -I toolchain/image-manifest amix-toolchain:<tag> > a.manifest
```

### The published images

Both images can also be taken ready-built from
`ghcr.io/amigaux/amix-toolchain`. `image.ref` names them by digest, one line each:

```
dist ghcr.io/amigaux/amix-toolchain@sha256:<digest>
media ghcr.io/amigaux/amix-toolchain@sha256:<digest>
```

When it is there, `make tools` runs `image-pull`. That pulls both by digest, so
it gets those bytes or nothing. It then checks them as a build is checked:
`check-image` for this checkout's pins, `extract-g14.sh --check` for the pinned
gcc14, and `container-media.sh --check` for the media image's toolchains, which
must be the build container's. Only then are they tagged `amix-toolchain:dist` and
`:media`. If a pull or a check fails, or there is no `image.ref`, `make tools`
builds them here instead and says which it did. The file is not a `.pin`:
those go into the image (`/opt/amix/PINS`), and an image cannot name its own digest.

make dist's steps also run the image `image.ref` names, by digest, rather than
the local tag: `image-pull --use dist` (or `media`) prints its reference, pulled
and checked as above if it is not here yet, and tags nothing. An explicit
`AMIX_IMAGE` (`AMIX_MEDIA_IMAGE`) still wins, and `TOOLS_FROM_SOURCE=1`, or no
`image.ref`, runs the local `amix-toolchain:dist` (`:media`) instead.

`make tools TOOLS_FROM_SOURCE=1` builds both here, then
`image-pull --compare` pulls the published ones and compares their
`/opt/amix/TOOLCHAIN.sha256`, and the media image's `/opt/amix-media/TOOLS`,
with the images just built. It fails if they differ, so anyone can check the
published images against the pins. `image-manifest` compares the rest of
an image.

`publish-image` puts them there. It runs the same checks on the local pair,
then pushes each under its name (`dist`, `media`) and under its name and pins
(`dist-<gcc-cross-amix>-<gcc14-cross-amix>-<amix-system>`, each the first 7
digits). It prints the two lines for `image.ref`. docker pushes the linux/amd64
image alone, without the index around it, because the build's provenance
attestation in that index names the directory the image was built in. Pushing
needs a login to the registry with a token that may write packages.

### Layout inside the image

| Path | What |
|------|------|
| `/opt/amix-cross/bin/m68k-cbm-sysv4-*` | gcc-cross-amix's tools; `-gcc` is its wrapper script |
| `/opt/amix-cross/m68k-cbm-sysv4/sysroot` | its sysroot |
| `/opt/amix/gcc-cross-amix/build/env.sh` | its environment (`PATH`, `AMIX_SYSROOT`, `AMIX_ROOT`) |
| `/opt/amix/gcc14-cross-amix/build/prefix/bin/m68k-elf-*` | GCC 14 |
| `/opt/amix/gcc14-cross-amix/build/prefix/m68k-elf/sysroot` | its sysroot, with the X11 pieces and `stdint.h`, and amix-system's absolute links into `usr/amiga` and `usr/ucblib` (`usr/lib/libscreen.so`, `usr/include/amiga`, `usr/ccs/lib/libdbm.a`, ...) made relative by `sysroot-links`, so they resolve there; `build/sysroot` links to it |
| `/opt/amix/amix-system/usr` | the AMIX root both were built from |
| `/opt/amix/host/bin/rpcgen` | rpcgen, built from the source distfile `rpcgen.distfile` (rpcsvc-proto) |
| `/opt/amix/TOOLCHAIN.sha256` | the hash list |
| `/opt/amix/PINS/*.pin` | the pins it was built from |

`GCA` and `G14` are set in the image's environment, and both toolchains are
on `PATH`, with `/opt/amix/host/bin`.

### Tcl, OpenSP, TI-RPC, the autotools and ksh

CDE builds its man pages and help volumes through its DocBook chain, which
needs a host Tcl (`/usr/lib/tcl8.6/tclConfig.sh`, the headers and the
library) and OpenSP's `onsgmls`. They are Ubuntu's `tcl8.6`, `tcl8.6-dev` and
`opensp` from the same archive snapshot as every other host package, so
`SNAPSHOT` pins their versions. They write nothing Amix reads as a binary
format (CDE's own `instant` is built by its recipe), so the snapshot's
packages serve, where rpcgen's output is compiled into Amix programs. They are
installed in the last stage, after the toolchains are built, so the
toolchains' builds never see them and keep their layers.

The same stage installs TI-RPC, `libtirpc-dev` and its run-time library
`libtirpc3t64`, for the host ToolTalk CDE's recipe builds to run
`tt_type_comp`. Its output, `types.xdr`, is XDR, the same bytes on any host,
so the snapshot's library serves as well.

autoconf (2.71), automake (1.16.5) and libtool (2.4.7) come from the same
stage, for a recipe that regenerates its build files: a source that ships no
`configure` (CDE's `autogen.sh`), or a patched `configure.ac` or
`Makefile.am`. Their output is shell and makefiles, but it changes with their
versions, so the snapshot is what keeps a regenerated `configure` the same;
docs/build-tools.md lists the exact package versions.

ksh (ksh93u+m 1.0.8) comes from the same stage, for CDE's build scripts
written for ksh93 (`dtdocbook2sdl`, `dtdocbook2man`, `sym2num`), which a
recipe runs with `KSH_FOR_BUILD=ksh`.

### rpcgen

rpcgen is built in the image from rpcsvc-proto's release tarball, pinned in
`rpcgen.distfile` and fetched by `container-build.sh` like the base packages,
not taken from Ubuntu: Amix code is compiled from what it writes, so its
version is ours to choose. Its output is written for glibc; `test-rpcgen
IMAGE` checks that it builds for Amix. It runs rpcgen on
`tests/rpcgen/amixtest.x` in both forms, socket-style (`-b`, the default) and
SVR4 TI-RPC (`-5`), compiles the client, server and XDR files with gcc14
against the sysroot and links them against `libnsl`. What the compile needs:
`-include` of `build/pkg/common/gcc14/amix-decls.h` and `amix-rpcgen.h`
(`AMIX_GCC14_DECLS`, `AMIX_GCC14_RPCGEN` in a recipe), and
`-Wno-unused-variable`. Link with `-lnsl`, or with `-lsocket -lnsl` for the
socket-style form. `hyper` does not work: Amix's libnsl has no 64-bit XDR
routine.

`toolchain/check-image` compares `/opt/amix/PINS` with the checkout's
`toolchain/*.pin` (`toolchain/check-image IMAGE` runs it in that image).
`make dist` runs it first inside the container and stops on any difference,
so a retagged or stale image cannot change a package's bytes unnoticed;
rebuild the image (`make tools`) after a pin changes. check-image does not
see `gcc14-cross-amix.tree`, which a new amix-system pin also moves (the GCC 14
sysroot holds its `usr`): `make tools` runs `extract-g14.sh --check` on the new
image, and a digest it refuses goes into that file with the pin.

## GCC 14 on the host

The gcc14 every package is built with is the container's: the build of the
commit in `gcc14-cross-amix.pin` that this Containerfile makes, pinned by
`gcc14-cross-amix.tree`. Its sysroot is inside the prefix, so the compiler
and the linker find it relative to where they are, and a copy outside the
container builds the same bytes. `extract-g14.sh` makes that copy:

```sh
toolchain/extract-g14.sh "$(toolchain/image-pull --use dist toolchain/image.ref)"   # into out/toolchain/
toolchain/extract-g14.sh --check amix-toolchain:<tag>    # only check the image
```

It refuses an image whose gcc14 file list does not have the pinned digest,
checks every copied file against that list, and keeps the list as
`TOOLCHAIN.sha256` in the copy. The default place is
`out/toolchain/gcc14-<D>` in the main working tree (ignored), `<D>` the first
16 hex digits of the checkout's `toolchain/gcc14-cross-amix.tree`: one copy
per pinned build, shared by the worktrees that pin it, so a worktree on a
line with another pin has its own and never takes another's or an older one.
`G14` is its `build/`, and that is build/pkg's default
(`build/pkg/layout.sh`); without the copy, a gcc14 build stops and names the
command above. Copies of pins no longer used can be deleted by hand. The packaging harness pins four
of its files (`build/pkg/common/gcc14-pin.sh`) and refuses any other
compiler.

Until 2026-10-30 the pin was a build of the same commit on a workstation.
The container's differs from it in every file the harness pins, none of it
in generated code: `specs` has no `-gz=zstd` (the container's binutils are
built without zstd); `cc1` and the other host programs were built by another
host compiler, and carry other build paths; `libgcc.a` and `libstdc++.a`
differ in their members' debug information and, in two `libstdc++.a`
members, in `__FILE__` strings, both of which name the build directory
(`/opt/amix/g14-work` here); `libamixc99.a` differs only in its archive
headers. None of that reaches a linked, stripped program: the container's
gcc14 builds kernel/dlm's box binaries byte-identical to the workstation
build's, kbootset `1511ef9b` (kbootset -28's) and modadmin `74aa6272`
(modtools -9's), measured 2026-10-31.

## How kernel/dlm uses them

kernel/dlm's kit build takes the toolchains through two variables:

- `GCA` is gcc-cross-amix's `build/` directory. The kit build sources
  `$GCA/env.sh` and uses the `m68k-cbm-sysv4` tools on `PATH`, the headers
  under `$AMIX_SYSROOT/usr/include`, and the stock headers under
  `$AMIX_ROOT/usr/include` and `$AMIX_ROOT/usr/sys`.
- `G14` is gcc14-cross-amix's `build/` directory, with the compiler in
  `prefix/` and the sysroot in `sysroot/`. Only the kit's tests and the
  boot-time tools need it, not the kit itself; they also run the checkout's
  `tools/check-68060-safe.py`, so `G14` has to sit inside a gcc14-cross-amix
  checkout, as it does in the image.

The 68040/68060 kit also needs `PORT`, a git checkout of the port at
`kernel/port/port.pin`. In the container, from the top of an amix checkout
mounted at `/src`:

```sh
docker run --rm --security-opt label=disable -v "$PWD":/src amix-toolchain:<tag> sh -c '
  . "$GCA/env.sh" &&
  make -C kernel/dlm kit GCA="$GCA" PORT=/path/to/port'
```

`container-kit.sh IMAGE` does the same from the top of a checkout: it
fetches the port at its pin, runs `make kit kit-test` in kernel/dlm and
builds both lines of every module in kernel/modules in the container, as the
calling user. It then prints a digest of each kit and the sha256 of each
module object. CI runs it on every push; see `docs/ci.md`.

The install prefix does not enter the kit's bytes. A kit built in the
container can still differ from one built elsewhere in the host-compiled
`modfix` and in the revision lines of `kit.conf` and `NOTICE`, so compare a
container kit with a container kit.

## What the kernel cuts take from here

The 68040/68060 port's cut and relink scripts need two things the image does
not carry as such:

- **NetBSD 10.1's `syssrc.tgz`** (the FPSP, the 060 package, the FPE),
  pinned in `netbsd-syssrc.distfile`: one line, `<URL> <sha256> [<URL>...]`.
  A distfile pin is not a `.pin` (a repository and a commit), and the image's
  cache key does not read it. The first URL is the original site,
  archive.netbsd.org (10.1 has already moved there from cdn.netbsd.org); the
  next is our copy, a release asset of
  [amigaux/amix-distfiles](https://github.com/amigaux/amix-distfiles) under
  the upstream's own name (`netbsd-10.1/syssrc.tgz`), for when it moves
  again. It is the file NetBSD publishes as
  `NetBSD-10.1/source/sets/syssrc.tgz`, 79497697 bytes, sha512
  `766ac21f…8c06926` as in NetBSD's `SHA512`, the same sha256 the port's
  `tools/netbsd-pin.sh` checks.

  ```sh
  toolchain/fetch-distfile toolchain/netbsd-syssrc.distfile    # -> out/cache/syssrc.tgz
  ```

  It is fetched at cut time into `out/cache` (ignored), not baked into the
  image, in build/pkg/common/fetch.sh's order: the cache, then
  `AMIX_DISTFILES=<dir>` (a local directory of distfiles, when it holds the
  pinned bytes), then each URL; the sha256 decides every time.
- **The `m68k-linux-gnu` tools** the scripts call by name (gcc as an
  assembler with cpp, as, ld, ar, nm, objcopy, objdump, readelf, size).
  `toolchain/m68k-gnu-bin <dir>` links each to gcc14's `m68k-elf-*` of the
  same name, so one set of binutils serves both; the directory goes first on
  `PATH`. The objects are not those of Ubuntu's m68k-linux-gnu binutils
  2.46, which the k46 cut 68060-261031-52 was made with: binutils 2.43.1
  relaxes the FPSP 040's `stan.s:231` `lea PITBL+0x200,%a1` to PC-relative,
  two bytes shorter, where 2.46 keeps it absolute (measured 2026-10-31). So
  -52 cannot be reproduced through the shim, and the k46 line is re-cut as
  -53 with it, so that one set of binutils serves both. An earlier
  comparison here reported the FPSP and ISP objects identical; it did not
  hold.

`sh toolchain/test-tools` is the host test of both and of `check-image`.

## Updating a pin

Change the commit in the `.pin` file, rebuild the container, and compare
`TOOLCHAIN.sha256` with the previous image's to see what moved. Leave
`SOURCE_DATE_EPOCH` in `Containerfile` as it is: every static archive's
members are normalised to it, so a new value would change both toolchains'
archives, and what links them, even where the new pin changes nothing.
