# watch

## Overview

`watch` periodically executes a command and prints its output. Unlike procps `watch`, it does not take over the screen: the terminal is cleared between runs only with `--clear`.

This package provides `watch` 0.4.0 for AMIX.

## Upstream

- **Project:** https://github.com/tj/watch
- **Version:** 0.4.0
- **Source archive:** `https://github.com/tj/watch/archive/refs/tags/0.4.0.tar.gz`
- **SHA256:** `d37ead189a644661d219b566170122b80d44f235c0df6df71b2b250f3b412547`
- **License:** MIT

The upstream source archive identifies the MIT licence in its `package.json` files. It does not contain a separate licence text file, so the package ships `files/LICENSE`: the SPDX `MIT` text headed by the copyright line of `src/watch.c` in the 0.4.0 archive, `Copyright (c) 2011 TJ Holowaychuk <tj@vision-media.ca>`. The bundled `deps/ms` files carry `Copyright (c) 2012 TJ Holowaychuk` (MIT in its `package.json`); `deps/asprintf` carries `copyright (c) 2014 joseph werle` and names no licence in the archive.

## AMIX build

The package is built using the AMIX GCC 14 cross-toolchain.

- **Architecture:** Motorola m68k
- **Target:** AMIX SVR4
- **Minimum CPU:** Motorola 68020
- **Installation prefix:** `/opt/amix`
- **Build style:** `make`
- **Variant:** Static package variant

The build uses the upstream Makefile with AMIX compatibility support.

## AMIX modifications

### 01-amix-vasprintf-use-vsnprintf.patch

Changes the second formatting pass in `deps/asprintf/asprintf.c` from `vsprintf()` to `vsnprintf()`.

This avoids relying on AMIX libc's `vsprintf()` implementation for 64-bit format conversions and bounds the write to the allocated buffer size.

### Compatibility library

The package uses the following compatibility functions:

- `nanosleep`
- `printf` (including the compatible `fprintf` implementation)
- `strtoll`
- `strtoull`

The GCC 14 build also uses the AMIX `libamixc99` implementations of `snprintf`, `strcasecmp` and `usleep`.

## Installation

The package installs:

| Path | Description |
|---|---|
| `/opt/amix/bin/watch` | Executable |
| `/opt/amix/man/1/watch` | Manual page |
| `/opt/amix/man/whatis.d/watch` | Manual-page index fragment |
| `/opt/amix/doc/watch/Readme.md` | Upstream README |
| `/opt/amix/doc/watch/LICENSE` | Licence text (`files/LICENSE`) |
| `/opt/amix/doc/watch/COMPAT-NOTICES` | Compatibility notices |

## Usage

Run a command repeatedly, refreshing its output at the default interval:

```sh
watch command
```

Specify an update interval:

```sh
watch -i 2 command
```

Consult the installed manual page for the complete option list:

```sh
man watch
```

`watch` runs until it is interrupted with `Ctrl-C`, or with `-x` until the command fails.

`watch --version` prints `0.3.1`: upstream's 0.4.0 tag left the version string in `src/watch.c` unchanged. The package keeps upstream's string.

## Packaging notes

The package supplies a manual page because the upstream source archive does not include one. The package manual page is maintained under `man/` in the AMIX package directory.

The upstream README is installed separately from this package README.

## Test Result

The package has been tested on an Emulator

Built with `make recipes/watch` in the build container, every gate passing; two rolls were
byte-identical. Run in Amiberry on an emulated 68030 machine with the amix 1.1 k30 base image:
installed with `apkg` from a local repository, `pkgchk` clean, `man watch` formats the page,
`tests/smoke.sh` printed `RES smoke PASS`, and `pkgrm` removed the package again.
