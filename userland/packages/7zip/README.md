# 7-Zip 26.06 for AMIX

This package provides the 7-Zip command-line archiver for AMIX under
`/opt/amix`. The public command is `7zip`; the upstream executable is
installed as `/opt/amix/bin/7zz`, with `/opt/amix/bin/7zip` as a symbolic
link to it.

Upstream: <https://github.com/ip7z/7zip>

## Version and source

The package builds the upstream 7-Zip 26.06 release from its pinned source
archive:

- Source: <https://github.com/ip7z/7zip/archive/refs/tags/26.06.tar.gz>
- SHA-256: `63bbf0ede83e4286ec8a2905ed732a12acc36dd4771984d870b054240ce761fa`

## Features

The AMIX build provides the upstream command-line archive operations and
formats included in the `Alone2` bundle. It supports creating, listing,
testing, updating, and extracting archives. RAR archive listing, testing,
and extraction are retained; RAR archive creation is not supported.

The executable is statically linked and has no external AMIX runtime package
dependencies. The package installs its manual page as
`/opt/amix/man/1/7zip` and supporting documentation and licence notices under
`/opt/amix/doc/7zip`.

## AMIX porting notes

The port includes compatibility code for AMIX interfaces that are absent or
differ from the interfaces expected by upstream 7-Zip:

- `compat/wchar.c`, `compat/wchar.h`, and `compat/wctype.h` provide the
  wide-character functions and classification routines needed by the
  command-line build. AMIX locales are treated as single-byte locales.
- `compat/amix-posix.c` and `compat/amix-posix.h` provide the AMIX
  `utimensat()` fallback, using `utime()` with one-second timestamp
  precision. Symlink no-follow timestamp updates are not supported by this
  fallback.
- The numbered patches in `patches/` adapt directory-entry handling,
  timestamp updates, system-information and processor-count fallbacks,
  WIM vector indexing, console-width detection, and the AMIX single-threaded
  build's independence from pthread headers and POSIX synchronization.

The package uses the GCC 14 AMIX cross-toolchain and the target's normal
68020–68060 compiler flags. The build keeps the warning and alignment gates
in place and uses the portable C/C++ implementation rather than upstream
architecture-specific assembly.

## Threading and benchmark results

The package is built in upstream single-threaded mode (`ST_MODE=1`). AMIX's
Pth pthread layer is cooperative, and the target reports only one hardware
CPU thread. The threaded build therefore adds scheduling and memory overhead
without providing parallel CPU execution on this target.

A short target-side comparison used the same 7-Zip benchmark command shape
(`b 1 -md=16`) on the single-threaded and threaded binaries:

| Build | Setting | Compression | Decompression | Reported RAM |
|---|---:|---:|---:|---:|
| Single-threaded | `-mmt=1` | **15 KiB/s** | 185 KiB/s | 4 MB |
| Threaded | `-mmt=1` | 9 KiB/s | 186 KiB/s | 4 MB |
| Threaded | `-mmt=2` | 7 KiB/s | 193 KiB/s | 11 MB |

In these runs, the threaded build compressed about 40% more slowly than the
single-threaded build with one worker. Asking the threaded build for two
workers reduced compression speed further and increased reported memory
usage. Decompression speeds were broadly similar across the three runs.

These are short, target-specific measurements, not performance guarantees.
The CPU frequency varied slightly between runs, and the target has only one
hardware CPU thread. The results nevertheless support using the
single-threaded build for AMIX: it compressed faster in the comparison,
used less memory than the two-worker configuration, and avoids the pthread header and link dependencies.

## CPU requirements

The executable requires a hardware floating-point unit (FPU). Suitable
configurations include a 68881 or 68882, or an FPU-equipped 68040 or 68060.
A 68020 or 68030 system without an external FPU is not supported.

Inspection of the built executable identified 317 FPU instructions and no
instructions exclusive to the 68040 or 68060 FPU implementations.

## Build configuration

The package uses the upstream `Alone2` command-line bundle and builds a
static executable. The AMIX recipe enables `ST_MODE=1` and does not include or link the
POSIX pthread implementation. It retains the package-local wide-character
and POSIX compatibility objects. RAR support remains enabled.

The target package is intended for AMIX; the host-side recipe and pinned
source archive are part of the AMIX userland package tree.

## AMIX patch series

The package carries six ordered patches against the pristine 7-Zip 26.06
source archive:

1. `0001-amix-svr4-dirent.patch` — SVR4 directory-entry compatibility.
2. `0002-amix-futimens-path-fallback.patch` — path-based timestamp fallback.
3. `0003-amix-system-fallbacks.patch` — system memory and processor-count
   fallbacks in the AMIX system-information code.
4. `0004-amix-wim-vector-index-type.patch` — WIM vector index type
   compatibility.
5. `0005-amix-default-console-width.patch` — AMIX default console width.
6. `0006-amix-single-thread-no-pthreads.patch` — single-threaded AMIX
   compatibility without pthread headers or POSIX synchronization.

The system-information changes and the single-threaded pthread changes
are consolidated because they modify the same source areas. The other
patches remain separate because they address independent compatibility
fixes.

## Threading and build-time headers

The AMIX package uses upstream single-threaded mode (`ST_MODE=1`, which
defines `Z7_ST`). The target has one hardware CPU, so the POSIX thread
layer is not used by this build.

Patch `0006-amix-single-thread-no-pthreads.patch` consolidates the
AMIX pthread compatibility changes. It retains the `timespec` include
protection for other AMIX configurations, avoids including `pthread.h`
for `AMIX && Z7_ST`, and provides local storage types for declarations
that remain in the shared source headers. It also excludes the POSIX
`CSynchro` implementation from the AMIX single-threaded build and makes
the unused POSIX multi-object wait operation return `WAIT_FAILED`.

Other build configurations retain their upstream pthread implementation.
The AMIX single-threaded build needs neither Pth headers nor Pth
libraries. The executable does not link `libpth` or `libpthread`;
Pth is neither a build-time nor runtime package dependency.

<!-- AMIX-7ZIP-HEADERS-FORMATS:BEGIN -->
## Supported archive and image formats

The following is the upstream 7-Zip 26.06 format support list used by
the standalone command-line build.

**Create and extract:**

- 7z
- XZ
- BZIP2
- GZIP
- TAR
- ZIP
- WIM

**Extract only:**

- APFS
- AR
- ARJ
- CAB
- CHM
- CPIO
- CramFS
- DMG
- EXT
- FAT
- GPT
- HFS
- IHEX
- ISO
- LZH
- LZMA
- MBR
- MSI
- NSIS
- NTFS
- QCOW2
- RAR
- RPM
- SquashFS
- UDF
- UEFI
- VDI
- VHD
- VHDX
- VMDK
- XAR
- Z

RAR support is extraction-only; this package does not create RAR archives.
The list describes the upstream 7-Zip 26.06 format capabilities. Individual
formats should still be smoke-tested on the AMIX target.

Reference: [7-Zip supported formats](https://www.7-zip.org/).
<!-- AMIX-7ZIP-HEADERS-FORMATS:END -->

## Test results

- **AMIX cross-build and staging (2026-12-24):** `make -C build
  recipes/7zip` completed in 5 minutes 4 seconds. All four staged licence
  documents matched their source texts byte-for-byte. The staged manual
  was verified at `/opt/amix/man/1/7zip`, with references to all four
  installed licence documents.
- **AMIX format smoke test (2026-12-24):** The on-box test
  `tests/smoke.sh` was run against `/opt/amix/bin/7zip` with a
  102,400-byte random input file. All seven create-and-extract formats
  (`7z`, `xz`, `bzip2`, `gzip`, `tar`, `zip` and `wim`) passed archive
  creation, integrity testing, extraction and byte-for-byte comparison
  against the original input. Result: **pass=7 fail=0 skip=32**.
  (`7-Zip smoke test completed without failures.`)
- **Extraction-only formats:** 32 checks were skipped because no fixture
  files are supplied

- **Target benchmark:** The single-threaded and threaded builds both ran
  the built-in benchmark on AMIX with `b 1 -md=16`. The measurements and
  rationale for the single-threaded configuration are recorded in
  [Threading and benchmark results](#threading-and-benchmark-results).
- **CPU instruction audit:** Inspection of the built executable identified
  317 FPU instructions and no instructions exclusive to the 68040 or 68060
  FPU implementations. The executable therefore requires an FPU, as
  described above.
- **Compatibility headers:** Source review verified the GCC 14-compatible
  `unsigned int` definition of `wint_t` and the wide-character declarations
  required by the port, including `wcscmp()`, `wmemcpy()` and `wcsstr()`.
- **Licence installation:** The four installed licence documents were
  verified byte-for-byte against their source texts.

The supported-format list above describes upstream 7-Zip capabilities;
it is not a claim that every listed format has been independently
verified on AMIX.
