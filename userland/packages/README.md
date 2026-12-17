# userland/packages

Modern GNU/BSD tools for **Amiga Unix** (Amix — Commodore's AT&T SVR4.0 for the 68k, 1992),
cross-compiled and delivered as **SVR4 `.pkg` datastream packages** that the stock `pkgadd` on a
real Amix box can install.

This directory builds *packages*. The package *manager* (the Heirloom pkgtools engine, the
`/var/sadm` database, the remote `apkg` catalog client) is [`userland/pkgtools`](../pkgtools/),
whose `NOTES.md` is the authority on the `.pkg` format, the catalog and installation semantics.
The packaging framework that builds every package here is [`build/pkg`](../../build/pkg/).

This directory was the standalone repository amix-packages until 2026-10-30. It moved in with its
history rewritten (the kernel-space recipes, the registry and the publish records stayed behind),
so its commit hashes changed: [`docs/history-map.txt`](docs/history-map.txt) maps each old hash to
the new one. A hash cited in `CHANGELOG.md` or a README resolves through that map.

## The packages

[`INDEX.md`](INDEX.md) lists every package with its version, instance, category, set, toolchain and
licence. It is generated from each package's `package.sh`, as are the catalog lines in
[`conf/`](conf/).

| Group | Packages |
|---|---|
| Base set (in every install) | [`dropbear`](dropbear/) (SSH), [`rdate`](rdate/), [`cdfs`](cdfs/), [`heirloom-tar`](heirloom-tar/), and fixes to stock files: [`libcfix`](libcfix/), [`libsockfix`](libsockfix/), [`ftpdfix`](ftpdfix/); the base system itself is in [`userland/base/pkg`](../base/pkg/) |
| Utilities | [`grep`](grep/), [`less`](less/), [`coreutils`](coreutils/), [`diffutils`](diffutils/), [`patch`](patch/), [`make`](make/), [`rsync`](rsync/), [`prngd`](prngd/) |
| Archivers | [`gzip`](gzip/), [`bzip2`](bzip2/), [`tar`](tar/) (GNU tar, PKG `gtar`) |
| Editors and languages | [`vim`](vim/), [`python3`](python3/) |
| Libraries | [`zlib`](zlib/), [`ncurses`](ncurses/), [`regex`](regex/), [`pth`](pth/), [`libjpeg`](libjpeg/), [`libzz9k`](libzz9k/), [`acompat`](acompat/) (the period toolchain's libc shim) |
| X11 | [`x11r6.3`](x11r6.3/), [`motif`](motif/), [`cde`](cde/), [`x11contrib`](x11contrib/), [`xztop`](xztop/) |
| Benchmarks | [`amix-benchmark`](amix-benchmark/) (period toolchain), [`amix-benchmark-gcc14`](amix-benchmark-gcc14/) |

**Published.** The packages these recipes build are in the Amix 1.1 package repository,
`http://pkg.amigaux.org/1.1`, and install with `apkg` (`userland/pkgtools`). Each publication is
recorded in [`release/`](../../release/) (`amix-1.1-*-published.lock`). Publishing is a
maintainer's step; a pull request never publishes anything.

Most packages install under **`/opt/amix`**, which no stock package owns, so they coexist with stock
Amix instead of replacing it ([`docs/coexistence.md`](docs/coexistence.md)); X11 and Motif under
`/opt/amix/X11R6`, CDE under `/opt/amix/dt`. The two oldest packages (`acompat`, `patch`) predate
that policy and are still built at `/usr/local`.

## Building one package, the easy way

You need no cross compiler of your own. `make tools` gets the build container, which holds both
cross toolchains, the Amix sysroot and the host packaging tools, and `make recipes/<name>` builds
one package inside it. What the host needs (x86-64 Linux with docker, a full clone, disk, network)
is in [`docs/BUILDING.md`](../../docs/BUILDING.md#what-you-need). From a fresh clone:

```sh
git clone https://github.com/amigaux/amix.git && cd amix   # a full clone: no --depth
system/fetch-amix-system ../amix-system      # the Commodore system files, checked
make tools SYSTEM=../amix-system             # the build container, pulled and checked
make recipes/grep SYSTEM=../amix-system      # grep, after any package its BUILD_DEPENDS names
ls out/userland/pkgs/                        # grep-2.5.1a-10.pkg
```

The build's log is `out/build/userland/grep.log`; `configure.log`, `make.log` and the work tree
are in `out/build/userland/grep/`. A package rebuilt from an
unchanged recipe is the published package, byte for byte. To try it on a box, see
[Installing on an Amix box](#installing-on-an-amix-box) below. To stage it with its smoke test for
[`tools/pkg-smoke`](tools/pkg-smoke/), run
`AMIX_BUILD_ROOT=out/build/userland sh userland/packages/tools/pkg-smoke/prepare.sh userland/packages/grep`.

**A new package.** [`docs/first-package.md`](docs/first-package.md) walks through one, with a
minimal skeleton. Or copy the package closest to yours as a template: `gzip/` for a configure-style
GNU tool, or `zlib/` for a library. Then edit:
- `package.sh`: `NAME` (the directory's name), `PKG` (at most 9 characters), `VERSION`,
  `PKGREV=1`, `SUMMARY`, `DESC`, `CATEGORY`, `SET`, `LICENSE`, `URL`, `SHA256`, `DEPENDS` and
  `BUILD_DEPENDS`. Delete the template's `SOURCE_EPOCH` and `PATCH_STRIP`. Set `SRCDIR` only if the
  tarball does not unpack to `<NAME>-<VERSION>`.
- the rest: `build.sh` for the configure arguments, keeping only the seeds and checks your program
  needs; `prototype` for your files (the build fails while it differs from what was installed);
  `patches/` emptied; `tests/smoke.sh`, required in every new package, also in a first pull
  request (only running it on an Amix system is optional there); `README.md`, with a one-line
  **Test result** at least.

The rules are in [`CONTRIBUTING.md`](CONTRIBUTING.md), including the two lines that regenerate
the index after a `package.sh` change. The platform's traps are in
[`docs/porting.md`](docs/porting.md), and every `package.sh` key in
[`build/pkg/README.md`](../../build/pkg/README.md#the-package-directory). Commit the directory
first, because a package's time stamps are its last commit's. Then build it the same way:
`make recipes/<name> SYSTEM=../amix-system`.

### What is built again

`make recipes/<name>` always builds that package whole, from its tarball. A package it depends on is
built only when something that one is made of has changed. `make` prints which:

```
userland: ncurses (1 of 2) reused (stamp 5f0c1d2e3a4b)
userland: vim (2 of 2) ...; log out/build/userland/vim.log
```

or why not: `ncurses is built again: recipe changed`. Compared are the recipe's files and last
commit, the toolchain pins and the container image, `VARIANT`, the COMPAT calls it lists, the
packaging framework, the stamps of its own dependencies, and the files the last build left
(`build/depstamp` has the list). `make recipes/vim REBUILD=1 SYSTEM=…` builds them
all again. `make dist` and `make userland` never reuse anything.

An uncommitted change to a recipe is built like any other. Only the package's time stamps come from
the last commit, so build once more after you commit.

## Building a package on your own host

Without the container, with the toolchains set up by hand, from the top of amix:

```sh
sh build/pkg/pkgbuild.sh userland/packages/grep    # fetch (sha256-checked), patch, build, gate, roll
ls out/pkg/pkg/                                    # the .pkg datastreams; out/ is ignored
```

What a build needs is in [`build/pkg/README.md`](../../build/pkg/README.md): the two cross
toolchains at their pins in [`toolchain/`](../../toolchain/) (GCC 14 for userland, GCC 2.7.2.3 for
the period benchmark), an AMIX sysroot ([`system/`](../../system/)), and the host `pkgmk`/`pkgtrans`
from `userland/pkgtools`. Host tools: a POSIX shell, `python3`, `curl` or `wget`, `sha256sum`, and
`m68k-linux-gnu-objdump` for the 68060 scanner.

Sources are **never vendored**. Each `package.sh` carries one upstream URL and one sha256, and the
fetcher verifies the digest *before* extracting; our own code (`acompat`, the libamixcompat library; `amix-benchmark`)
is in the package's `src/`.

Every build ends in object-code gates rather than an exit status: an m68k SVR4 ELF check, every
undefined symbol resolved by a library the binary loads, a no-imported-assembly check, the 68060
gate (no 64-bit multiply or divide, `movep`, `cmp2`, `chk2` or `cas2`), the FPU and 64-bit `printf`
gates, and the check that the prototype is the staged payload. Each gate's message, and what to
change, is in [`build/pkg/README.md`](../../build/pkg/README.md#gates-what-fails-a-build-and-what-to-change).

## Calls that Amix's libc lacks: COMPAT

A port often stops at a handful of missing functions: `strtoll`, `mkstemp`, `setenv`,
`getaddrinfo`. Their sources are in one directory, [`build/pkg/common/compat`](../../build/pkg/common/compat/),
one file per call, each with its test. A recipe lists the ones its program calls, in `package.sh`:

```sh
COMPAT="strtoll mkstemp setenv"
```

The build compiles them into an archive of the package's own and gives the program their
declarations. No package depends on another for them, and nothing is installed for other programs
to link with.

Use COMPAT before you write a patch or carry a copy of the function. A patch is still right when
the program wants something Amix cannot do, or when its own replacement works already.

**What you must do** depends on the recipe's `STYLE`:

- `configure`: nothing more. The archive is in `LIBS` and the headers in `CPPFLAGS` before
  configure runs, so its tests find the calls. Delete any `ac_cv_func_<call>=no` seed and any
  patch that added the same function. For a Makefile that ignores `LIBS`, do as
  for `make`.
- `make`: the headers are in `CFLAGS` already. Give the archive to the Makefile's library variable
  in `make_args`, as below: with single quotes, so that make fills in the name.
- `hooks`: put `$AMIX_COMPAT_CPPFLAGS` on your compile lines and `$AMIX_COMPAT_LIB` last on the link
  line.

**Example.** `hello-1.0` calls `strtoll` and `asprintf`, and has a Makefile that takes `CFLAGS` and
`LDLIBS`:

```sh
# package.sh
STYLE=make
COMPAT="strtoll asprintf"

# build.sh: this Makefile links with $(LDLIBS)
make_args() { echo 'LDLIBS=$(AMIX_COMPAT_LIB)'; }
```

The log then says which calls went where:

```
  COMPAT ok  4 call(s) in libcompat.a: asprintf strtoll strtoull vasprintf
  COMPAT in  /opt/amix/bin/hello: asprintf strtoll strtoull vasprintf
  COMPAT notices /opt/amix/doc/hello/COMPAT-NOTICES: asprintf strtoll strtoull vasprintf
```

`strtoull` and `vasprintf` came along because the other two use them. The notices file holds the
licences of the calls in the package; the build writes it and its prototype lines, so add neither.

The build refuses a listed call that no staged program holds and no staged static library calls
(drop it from the list), and a call marked "programs only" in a shared library (it keeps state,
which the program would have twice).

**A library port that ships a static library** (`libfoo.a`) lists in `COMPAT` the calls its
objects call, as a program would. The archive holds none of their code: the build checks that a
member calls each listed call, and refuses an archive that took `$AMIX_COMPAT_LIB`'s members. A
program that links `libfoo.a` lists the calls it ends up needing in its own `COMPAT` and puts
`$AMIX_COMPAT_LIB` after `-lfoo` on its link line, so the program holds the one copy and ships the
notices. The program's build log names the calls of its `BUILD_DEPENDS` libraries:

```
  COMPAT from libfoo: its static libraries call strtoull; not in COMPAT: strtoull (list those a program here links)
```

A program that links `libfoo.a` without the call fails with what to add:

```
[FAIL] the link needs strtoull, which Amix's libc lacks: add strtoull to COMPAT in package.sh
       (TOOLCHAIN=gcc14) and put $AMIX_COMPAT_LIB last on the link line
       strtoull is called from the static library of libfoo (/opt/amix/lib/libfoo.a), which leaves it to the program
```

`COMPAT` needs `TOOLCHAIN=gcc14`. Adding it to a published package changes the package's bytes, so
it takes a new `PKGREV`.

### The calls

This table is generated: `python3 -I build/pkg/compatmeta table -o userland/packages/README.md`
writes it, and `make -C build check-packages` fails while it is stale.

<!-- compatmeta table -->
| In `COMPAT` | What it is | Note |
|---|---|---|
| `asprintf` | sprintf into a buffer from malloc, made to fit |  |
| `atoll` | a 64-bit decimal number from a string |  |
| `bzero` | bzero as a function, not the macro: for a package that defines its own bzero or takes its address |  |
| `clock_gettime` | the time of day, and a clock that only goes forward |  |
| `fnmatch` | the shell's file name patterns, with every POSIX flag |  |
| `ftruncate` | an ftruncate that does not panic the stock kernel | programs only; takes the place of the stock one |
| `getaddrinfo` | host and service names to socket addresses, IPv4 only | defines `freeaddrinfo`, `gai_strerror`; links `-lsocket -lnsl` |
| `getopt_long` | getopt with long options, as GNU has it | programs only |
| `getpagesize` | the size of a memory page, from sysconf |  |
| `gmtime_r` | UTC into the caller's struct tm |  |
| `inet_aton` | an IPv4 address from text, with an answer for "none" |  |
| `inet_ntop` | the text of an IPv4 address. Amix has no IPv6 |  |
| `inet_pton` | an IPv4 address from its text. Amix has no IPv6 |  |
| `isblank` | C99's isblank: a space or a tab, in every Amix locale |  |
| `localtime_r` | local time into the caller's struct tm |  |
| `mkstemp` | a new file of a name nobody else has, mode 0600 |  |
| `nanosleep` | a sleep shorter than a second, through poll(2) |  |
| `printf` | printf, fprintf, vprintf and vfprintf that print 64-bit values | defines `fprintf`, `vfprintf`, `vprintf`; takes the place of the stock one |
| `pwgr` | getpwnam, getpwuid, getgrnam and getgrgid defined inside the program, as small direct parsers of /etc/passwd and /etc/group | defines `getpwnam`, `getpwuid`, `getgrnam`, `getgrgid`; programs only; takes the place of the stock one |
| `round` | to the nearest integer, halfway cases away from zero (C99) |  |
| `setenv` | setenv and unsetenv, which SVR4.0 has only putenv for | defines `unsetenv`; programs only |
| `strndup` | a copy of at most n bytes of a string, from malloc |  |
| `strnlen` | strlen, looking at most n bytes |  |
| `strtof` | a float from a string, over the library's strtod |  |
| `strtoimax` | strtoll by the name \<inttypes.h> has |  |
| `strtok_r` | strtok with its position kept in \*save, not in a static |  |
| `strtoll` | a 64-bit signed number from a string, as C99 has it |  |
| `strtoull` | a 64-bit unsigned number from a string, as C99 has it |  |
| `strtoumax` | strtoull by the name \<inttypes.h> has |  |
| `vasprintf` | vsprintf into a buffer from malloc, made to fit |  |
<!-- /compatmeta table -->

Types and macros that Amix's headers lack come with any `COMPAT` line: `<inttypes.h>`,
`<strings.h>`, `struct timespec`, `socklen_t`, `S_ISLNK`, `isinf` and their like
([`include/`](../../build/pkg/common/compat/include/)). `<strings.h>` makes `bcopy`, `bzero`,
`bcmp`, `index` and `rindex` macros for the standard calls; a package that defines its own
`bzero` or takes its address lists `COMPAT=bzero`.

### What is found elsewhere, and what nobody has

| Call | Where it is |
|---|---|
| `snprintf`, `vsnprintf`, `usleep`, `strcasecmp`, `strncasecmp`, `strsignal` | in every GCC 14 program already (libamixc99) |
| `select`, `gettimeofday`, `realpath`, `syslog`, `vfork` | Amix's libc, linked statically; nothing to do |
| `gethostname`, `inet_ntoa`, `inet_addr`, sockets | `-lsocket -lnsl` |
| `basename`, `dirname` | `-lgen`, for programs |
| `regcomp`, `regexec` | the [`regex`](regex/) package |
| threads | the [`pth`](pth/) package: cooperative threads |
| `sprintf` and `vsprintf` of a 64-bit value | not possible to replace: libamixc99's `snprintf` calls Amix's `sprintf` itself. Change the call to `snprintf` |
| `sscanf` with `%lld` | nobody: it stores 32 bits of the 64. Parse with `strtoll` |
| wide characters (`<wchar.h>`), `iconv`, `getnameinfo`, the rest of C99's maths | nobody yet. Turn wide characters off in configure first. For a call that remains, carry a small replacement: Amix has only the C locale, so a character is one byte and one column. `cde/compat/lib/amix-compat.c` has `wcwidth` and others; `pre_configure` in `dropbear/build.sh` shows how to compile a file of your own into a configure-style program |
| `openat` and its family, IPv6, preemptive threads | Amix's kernel has none |

### Adding a call

1. Write `build/pkg/common/compat/<call>.c`. Its first comment names what it is and holds the
   header fields, which `build/pkg/compatmeta` describes and checks:

   ```c
   /*
    * strnlen.c -- strlen, looking at most n bytes.
    *
    * Defines: strnlen
    * Origin: this repository
    * License: MIT
    */
   ```

   A file from elsewhere may be MIT, BSD-2-Clause, BSD-3-Clause, ISC or public domain, with its
   copyright notice kept in the file. Never GPL, LGPL or CDDL. `Uses:`, `Needs:`, `Overrides:` and
   `Programs-only:` are for a call that uses another member, needs a library, replaces a stock
   function, or keeps state.
2. Declare it in the header of `compat/include/` that should have it, between `#ifdef COMPAT_<call>`
   and `#endif /* COMPAT_<call> */`. A package that does not list the call never sees it, and no
   other package is rebuilt for it.
3. Write its test, `compat/tests/<call>.c`, with `check.h`'s `CHECK`. Test the edges, the errors
   and what Amix does differently.
4. Add the call to `COMPAT` in `build/pkg/tests/box/compat-test/package.sh` and its program to
   that recipe's `prototype`.
5. Write the table above again, and run the checks:

   ```sh
   python3 -I build/pkg/compatmeta table -o userland/packages/README.md
   python3 -I build/pkg/tests/test-compat           # on this host, in seconds
   sh build/pkg/tests/compat-selftest.sh            # with the cross compiler
   ```

6. Try it on Amix: build `compat-test` ([`build/pkg/tests/README.md`](../../build/pkg/tests/README.md)),
   install it and run `/opt/amix/bin/compat-test`. Several calls passed on the host and failed only
   there.

## Installing on an Amix box

The easy way is `apkg install <name>` from the 1.1 repository (see `userland/pkgtools`). By hand:
transfer the `.pkg` (FTP in **binary** mode, or scp), then, as root:

```sh
pkgadd -n -a ./admin -d ./grep-2.5.1a-10.pkg grep
pkgchk grep                       # re-checks every object against the DB; returns 0
/opt/amix/bin/grep --version
pkgrm grep                        # cleanly reverses the install
```

The `admin` file is what makes it non-interactive — `pkgadd -n` alone aborts on the first question.
`docs/porting.md` §7 gives the working set of admin settings, and the whole smoke loop as it was
actually run. [`tools/pkg-smoke`](tools/pkg-smoke/) stages that loop for one package.

**`/opt/amix/bin` is LAST on an installed system's login PATH** (`/etc/profile.d/opt-amix.sh`,
written at first boot), so stock tools keep their names: a tool stock lacks (`less`, `gzip`, `rsync`)
runs by name, and a tool stock also has (`tar`, `grep`, `diff`, `make`, `ls`) runs the stock program.
To run ours, use its full path (`/opt/amix/bin/grep`), or put `/opt/amix/bin` first in your own PATH:

```sh
PATH=/opt/amix/bin:$PATH        # in ~/.profile
export PATH
```

No package here edits `/etc/profile` or symlinks into a stock directory. The reasoning, and the
`pkgadd` conflict behaviour behind it, is in [`docs/coexistence.md`](docs/coexistence.md) §2–§4.

## Questions porters ask

**Is there a `regex.h`?** Not in libc, which has only the older `regcmp`. The [`regex`](regex/)
package installs `regex.h`, `libregex.a` and `libregex.so.1` under `/opt/amix`. In a recipe, put
`regex` in `BUILD_DEPENDS` and take its headers and libraries from
`$(dep_tree regex)/dest/opt/amix/include` and `…/lib`, never from `/opt/amix`, which is the build
host's. `-lregex` links the shared library: then `regex` also goes in `DEPENDS` and the binary
needs `-Wl,-rpath,/opt/amix/lib`. `-Wl,-Bstatic -lregex -Wl,-Bdynamic` links the archive instead.

**Why did `make recipes/vim` rebuild ncurses again?** Its line in the output says why: something
ncurses is built from has changed since its last build, or the files it left have
([What is built again](#what-is-built-again)). vim itself is always built.

**The build stops with `assembly in the tree and no ASM_REVIEWED`.** The source tree holds a `.s` or
`.S` file, used or not. Make sure the build does not use it (configure switches such as
`--disable-asm`), and say why in `build.sh`: `ASM_REVIEWED="the asm fast path is off: …"`
(`zlib/build.sh`). Imported assembly is banned because the assembler accepts some forms
silently and wrongly ([`docs/porting.md`](docs/porting.md) §2.2.2).

**"implicit declaration of `socket`" (or `select`, `syslog`, `gethostname`).** The stock headers do
not declare them all. Add `MAKE_CFLAGS="-include $AMIX_GCC14_DECLS"` to `build.sh`, and link
`-lsocket -lnsl` in that order. Do not silence the error with `-Wno-error`: the build refuses it
([`docs/porting.md`](docs/porting.md) §0.2).

**Which functions does libc have?** List them from the sysroot in the build container:

```sh
docker run --rm "$(tools/amix-cc --image)" sh -c \
  's=$(m68k-elf-gcc -print-sysroot); m68k-elf-nm --defined-only "$s/usr/lib/libc.so.1"; m68k-elf-nm --defined-only "$s/usr/ccs/lib/libc.so"'
```

The first is the shared libc; the second holds the members linked statically (`select`,
`syslog`, `gettimeofday`, `realpath`, …). `nm -D` prints nothing for this libc. Every GCC 14
binary also gets `snprintf`, `vsnprintf`, `usleep`, `strcasecmp`, `strncasecmp` and `strsignal`
from libamixc99 ([`docs/porting.md`](docs/porting.md) §0.3).

**What about `mkstemp`, `setenv`, `fnmatch`, `strtoll`?** List them in `package.sh`:
`COMPAT="mkstemp setenv"`. The build compiles them into your package
([Calls that Amix's libc lacks](#calls-that-amixs-libc-lacks-compat)). `acompat` is the period
toolchain's and is refused under GCC 14.

**What about `%lld`, `%zu`, `%j` and `sscanf`?** The stock `printf` family prints `%lld` as `%ld`
and knows no `%z`, and its `sscanf` stores 32 bits into a `long long` (`heirloom-tar/README.md`).
Format these with `snprintf`: libamixc99's handles `ll` and `z`, but reads `%j` as 32 bits, so cast
an `intmax_t` to `long long` and use `%lld`. Parse 64-bit numbers with `strtoll`
(`COMPAT="strtoll"`). The LLPRINTF gate fails a binary that imports the stock `printf` and holds a 64-bit
format; when every such site is safe, say why in `AMIX_LL_PRINTF_REVIEWED`, in `build.sh`
([`docs/porting.md`](docs/porting.md) §0.4).

**How do I depend on another package?** For its headers or a static library: `BUILD_DEPENDS` only.
For a shared library or a program used at run time: `BUILD_DEPENDS` and `DEPENDS`, with an RPATH
for the library. A binary that needs `libamixrt.so.1` or `libstdc++.so.6` must name `amixrt` or
`cxxrt` in `DEPENDS`. Details: [`docs/first-package.md`](docs/first-package.md) §7.

**Which package provides a header?** Search the prototypes, from the top of amix:
`grep -l 'include/zlib.h' userland/packages/*/prototype*`. The ncurses headers are under
`/opt/amix/include/ncurses`.

**Where do man pages and licences go?** Pages to `/opt/amix/man/<sect>/<name>`, with a
`whatis.d/<PKG>` fragment, by `tools/manpages.sh` ([`docs/man-pages.md`](docs/man-pages.md)).
The licence text and other docs to `<prefix>/doc/<tool>/`, not `share/doc`. When upstream ships
no licence file, `LICENSE_TEXT=spdx` and `COPYRIGHT` in `package.sh` have the build write it
([`docs/first-package.md`](docs/first-package.md) §10).

**How do I test without Amiga hardware?** In the Amiberry emulator, with the release's
ready-installed 68030 disk image and your own Kickstart ROM image:
[`docs/testing.md`](docs/testing.md) goes from the download to the test lines for your pull
request.

**Where do I ask, and why is CI red on my pull request?** Questions go to the project's Discussions
or an issue (the top-level [`CONTRIBUTING.md`](../../CONTRIBUTING.md)), or on the pull request
itself. CI is not yet required for a merge ([`docs/ci.md`](../../docs/ci.md)). Two jobs are expected
to be red on a package's pull request until a maintainer acts: "host tests" and "source copies of
changed pins" ([CI on a pull request](CONTRIBUTING.md#ci-on-a-pull-request)).

## The documents

| File | What it is |
|---|---|
| [`docs/first-package.md`](docs/first-package.md) | A new package from start to finish: the skeleton, patches, hooks, dependencies, the prototype, tests and the epoch |
| [`docs/testing.md`](docs/testing.md) | Testing a package without an Amiga: the emulator, the ready disk image, the smoke test and what to paste into the pull request |
| [`docs/porting.md`](docs/porting.md) | The constraints every recipe inherits: what GCC 14 and Amix's libc give a port (§0), and the period toolchain's traps |
| [`build/pkg/README.md`](../../build/pkg/README.md) | Every `package.sh` key, the hooks and their variables, and every gate's message with what to change |
| [`docs/man-pages.md`](docs/man-pages.md) | Where a package's man pages go, and the `whatis` fragment |
| [`docs/build-tools.md`](../../docs/build-tools.md) | Which build-host tools a recipe may run, and where they come from |
| [`docs/coexistence.md`](docs/coexistence.md) | How these packages sit beside stock Amix — the `/opt/amix` prefix, the never-overwrite rule, PATH order, and the stock-userland audit |
| [`docs/recipes.md`](docs/recipes.md) | The traps the recipes encode, and why they are written by hand |
| [`docs/history-map.txt`](docs/history-map.txt) | Old amix-packages commit hashes → amix hashes |
| [`CONTRIBUTING.md`](CONTRIBUTING.md) | The package directory, the rules every recipe follows, and how publishing works |
| [`CHANGELOG.md`](CHANGELOG.md) | What landed, when, and what it cost |
| [`INDEX.md`](INDEX.md), [`conf/`](conf/) | The package table and our catalog configuration lines, generated from each `package.sh` by `build/pkg/pkgmeta` (`index`, `fragments`); never edited by hand |
| [`tools/`](tools/) | The on-box acceptance: [`pkg-smoke/`](tools/pkg-smoke/README.md) stages one package's smoke test, `client-e2e-onbox.sh` runs `apkg` install → smoke → `pkgchk` → remove |

**On citations.** `../<repo>/…` citations name sibling Amix repositories. They record where a claim was measured, not a link you can follow. Commit hashes cited
before 2026-10-13 refer to the pre-public development history.

## Licensing

- **Upstream packages** keep their own licences, listed per package in `INDEX.md`. Every package
  ships its upstream licence text under `<prefix>/doc/<tool>/`. Nothing SVR4-derived is committed
  here, and no upstream source tree is vendored.
- **`acompat`** (the libamixcompat library) is first-party and BSD-2-Clause; its text is
  [`acompat/LICENSE`](acompat/LICENSE).
- **The rest of this directory** — the recipes, `tools/`, the benchmark sources and the
  documentation — is **MIT**, copyright 2026 Jussi Alanärä ([`LICENSE`](LICENSE)), except where a
  file says otherwise. The MIT grant does **not** extend to any packaged upstream program, its
  source or the binaries built from it, nor to the `*/patches/` diffs, which are offered under the
  licence of the program each one modifies.
- **Stock Amix objects.** Built binaries link the stock Amix startup objects and the box's shared
  `libc.so.1`; on 2026-09-23 Amiga Corporation approved distributing the Commodore Amiga binaries
  this project builds on. Trademark and attribution notes: [`NOTICE`](NOTICE).
