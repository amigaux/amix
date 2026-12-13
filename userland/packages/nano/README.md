# nano — GNU nano 9.3 for Amix

GNU nano, the small and friendly terminal text editor, under `/opt/amix`:

- `/opt/amix/bin/nano`, and `/opt/amix/bin/rnano`, a hard link to it that runs nano in restricted
  mode (no files other than those named on the command line, no shell commands, no browser);
- upstream's syntax highlighting files in `/opt/amix/share/nano`, and the less common ones in
  `/opt/amix/share/nano/extra`;
- a sample configuration, `/opt/amix/share/examples/nano/sample.nanorc`;
- the pages `nano(1)`, `rnano(1)` and `nanorc(5)`.

Stock Amix has no `nano` and no `rnano`, so both run by name once `/opt/amix/bin` is on the PATH
(the login PATH has it last).

    sh build/pkg/pkgbuild.sh userland/packages/ncurses     # first: nano links it
    sh build/pkg/pkgbuild.sh userland/packages/nano

or `make recipes/nano SYSTEM=<amix-system checkout>`, which builds ncurses first by itself.

Package: `nano`, category `editor`, set `extra`. Licence: GPL-3.0-or-later (`COPYING` in
`/opt/amix/doc/nano`). Built with GCC 14 (`-m68020-60 -mno-strict-align -O2`), linked
statically against ncurses 6.6 (`BUILD_DEPENDS="ncurses"`, no run-time dependency). The port was
contributed through a pull request and finished by the maintainers.

## Source

GNU nano 9.3, `https://www.nano-editor.org/dist/v9/nano-9.3.tar.xz`, sha256 `a9affc52…5897cb0d`:
the release tarball, signed by its maintainer (key `168E6F42…B8E1961F`). The same bytes are on
`ftp.gnu.org/gnu/nano/`; the `.tar.gz` of the same release unpacks to the same tree.
`AMIX_DISTFILES` names a local copy.

## Using it

    nano file           # ^O writes, ^X leaves; ^G is the help
    rnano file          # restricted: only this file

**Syntax highlighting** is off until a nanorc includes the syntax files. No system nanorc is
installed: nano reads `/etc/nanorc` (for everyone), then `~/.nanorc`. To turn highlighting on for
yourself,

    echo 'include "/opt/amix/share/nano/*.nanorc"' >> ~/.nanorc

or copy `/opt/amix/share/examples/nano/sample.nanorc` to `~/.nanorc` (or to `/etc/nanorc`) and
remove the `#` in front of its `include /opt/amix/share/nano/*.nanorc` line; the sample's other
lines explain each setting.

The colours need a terminal type whose terminfo entry has 8 colours or more (`tput colors`) and
16 colour pairs or more (`tput pairs`): nano numbers a syntax's colour pairs from 14 up. On an
entry with fewer, nano shows the text uncoloured, with no error. None of the stock entries
(`vt100`, `xterm`, `ansi`, ...) has colours, and the `dtterm` entry the `cde` package installs
has 8 colours but only 8 pairs, so out of the box nano shows no syntax colour; an entry with more
pairs, compiled with `tic`, brings it.

Seven syntax files are renamed to fit the 14 bytes of a name on s5, so the package installs on an
s5 file system too; the `*.nanorc` pattern finds them all the same. Their syntax names (what
`nano -z` lists and `-Y` takes) are upstream's:

| Upstream file | Installed as |
|---|---|
| `autoconf.nanorc` | `autoc.nanorc` |
| `changelog.nanorc` | `chlog.nanorc` |
| `javascript.nanorc` | `js.nanorc` |
| `makefile.nanorc` | `make.nanorc` |
| `markdown.nanorc` | `mdown.nanorc` |
| `nanohelp.nanorc` | `nhelp.nanorc` |
| `nftables.nanorc` | `nft.nanorc` |

## Patches

| Patch | Why |
|---|---|
| `01-nano-portability.patch` | gnulib's `getdtablesize` and `getprogname` have no case for Amix: they return `OPEN_MAX` and `"nano"`. gnulib's `wmempcpy` copies by hand, as the stock libc has no `wmemcpy`. The `assert.h` test in `m4/assert_h.m4` leaves Amix's `assert` macro defined. |
| `02-amix-ncurses-configure.patch` | `configure.ac`: on `*sysv*` hosts, skip the pkg-config probes (no pkg-config, no ncursesw) and link `-lncurses`. `pre_configure` runs `autoconf` and stops if the `PKG_CHECK_MODULES` macro is still there. |
| `03-amix-files.patch` | `src/files.c`: prototypes for `gethostname` and `fchmod`, which no Amix header declares; the backup's time stamps copied field by field (Amix's `st_atim` is a `timestruc_t`, not a `struct timespec`); `mkstemps`, which gnulib supplies, for the backup's temporary name, as the stock libc has no `mkstemp`. |
| `04-amix-winio-format.patch` | `src/winio.c`: the cursor position, the percentage and the line numbers are formatted with `%i`/`%d` and `int` casts instead of `%zi`/`%zd`. They go to the stock `sprintf`, which knows no `z`. |
| `05-amix-history-nano.patch` | The same for the positions history (`src/history.c`); the emergency save file's name formats the pid as `unsigned long`; `struct sigaction` is zeroed with `{0}`, as the first member of Amix's is an `int` (`sa_flags`). |
| `06-browser-snprintf.patch` | The file browser's size column: `snprintf` with `%lu` and an `unsigned long`. Upstream's `%ju` reached the stock `sprintf` as `%llu` through gnulib's `vasnprintf`, which reads it as a `long`, and every file showed `0  B`. The value printed is below 1024. |
| `07-amix-minibar-count.patch` | The line count the minibar (`--minibar`) shows after a file is read or written: `%lu` instead of `%zu`, which the stock `sprintf` does not know. |
| `08-amix-hex-colour-scanf.patch` | The `#rgb` colours of four syntax files (`default`, `guile`, `sql`, `xml`): each digit read with `%1x` into an `unsigned int`. The stock `sscanf` takes `%X` as a `long` conversion (the old Unix meaning) and ignores the `h`, so upstream's `%1hX` stored four bytes into each `unsigned short`, overwrote the saved frame pointer, and nano died of a bus error as it loaded any of the four. |

## Build notes

- **ncurses** comes from its own build in the same build root (`$AMIX_BUILD_ROOT/ncurses/dest`);
  `pre_configure` stops if its header or `libncurses.a` is missing.
- **Libraries:** `LIBS="-lnsl -lgen"`: `gethostname` is in `libnsl.so`, `basename` and `dirname`
  in `libgen.a`. Nothing else is linked: nano uses no zlib.
- **Configure:** `--disable-threads`; `--sysconfdir=/etc`, so the system nanorc is `/etc/nanorc`.
  UTF-8 and NLS are off (the stock libc has no wide-character or message catalogue support), and
  so is libmagic. The configure seeds: `gl_cv_cc_wallow=none` and
  `gl_cv_func_fnmatch_posix=yes`.
- **COMPAT** `fnmatch isblank printf`: the stock libc lacks `fnmatch` and `isblank`, and `printf`
  gives nano a `printf`/`fprintf` that prints `%zu` and 64-bit values right (`--help`,
  `--version`, the messages on exit).
- **Regular expressions:** the stock libraries have no POSIX `regcomp`, so nano uses the regex
  that gnulib bundles (glibc's engine), compiled into the binary. The syntax files' expressions are
  extended regular expressions with GNU's `\<`, `\>` and `\b`. Every shipped syntax file compiles
  with it: the smoke test loads each one by name and finds no error.
- **`scanf` formats:** nano has one `sscanf`, for the `#rgb` colours (patch 08).
- **`printf` formats:** `snprintf` and `vsnprintf` are gnulib's (`vasnprintf`); it formats each
  conversion with the stock `sprintf`, which is right for everything but `ll` (and so `j`),
  which no format of nano's uses any more (patch 06). `sprintf` itself is the stock one, so
  every format nano hands it directly is free of `z` and `ll` (patches 04, 05, 07). The build's
  LLPRINTF gate finds no 64-bit conversion in the binary.
- **Not shipped:** the HTML and info manuals (`nano(1)` and `nanorc(5)` say the same), the
  translations.
- **ptyrun:** `post_build` also compiles `tests/ptyrun.c`, the pseudo-terminal driver the smoke
  test runs nano on. It stays in the build tree; `tests/fixtures` copies it beside the test.

## Limits

- No UTF-8 or other multibyte text, no translations.
- `nanorc(5)` gives one link to upstream's FAQ with `.UR`, a macro the 1991 `-man` package does
  not have; the pages otherwise format with the stock `nroff`.
- Reported with the port: over telnet the screen is at times redrawn wrongly, over `ssh` not.

## Gates

`make recipes/nano` passes every gate: no implicit declarations, the m68k SVR4 ELF check, every
undefined symbol resolved by `libnsl.so` and `libc.so.1`, the 68060 D4 gate, the FPU gate, the
LLPRINTF gate (no 64-bit conversion), the s5 name check, and the prototype equal to the staged
tree. Two rolls give the same bytes.

## Test result

`tests/smoke.sh` runs on the box as root after the package is installed. nano needs a terminal, so
the test runs it on a pseudo-terminal with `tests/ptyrun` and types at it: an edit written with
`^O` and left with `^X` (TERM=vt100), the minibar's line count, the browser's size column for a
100-byte and a 3000-byte file (`100  B`, `2 KB`), every syntax file loaded by name (`-Y`) with no
error, the colours on `TERM=dtterm` (skipped while that entry has fewer than 16 pairs), the shipped `sample.nanorc`, and `rnano` refusing a command
in restricted mode. It ends with `RES smoke PASS`.

Built with `make recipes/nano` in the build container, every gate passing; two rolls were
byte-identical. Run in Amiberry on an emulated 68030 machine with the amix 1.1 k30 base image:
installed with `apkg` from a local repository, `pkgchk` clean, `tests/smoke.sh` printed
`RES smoke PASS`, `man nano`, `man rnano` and `man 5 nanorc` format the pages, and `apkg remove`
removed the package and every path of its own.
