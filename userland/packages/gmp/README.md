# GMP 6.3.0 for AMIX

GNU MP (GMP) is a library for arbitrary-precision arithmetic. It provides
integer, rational and floating-point arithmetic, with no fixed limit on
the precision other than available memory.

This package provides the static C library and its generated public header
for programs built with the AMIX GCC 14 cross-toolchain.

## Porting notes

### Build configuration

The initial port deliberately uses a conservative configuration:

- `--disable-assembly` selects GMP's generic C implementation instead of
  architecture-specific assembly routines. This provides a portable
  baseline for the AMIX m68k toolchain.
- `--disable-shared` and `--enable-static` build the static library only.
- `--disable-cxx` excludes the C++ interface; the C API is the required
  interface for the intended consumers.
- An explicit build triplet is supplied for cross-compilation.
- `CC_FOR_BUILD=cc` selects the build-host compiler for GMP's native
  build-time helper programs.

GMP generates an architecture-specific `gmp.h` during configuration.
The package installs that generated header alongside `libgmp.a`.

### Compiler identification in gmp.h

GMP's generated header records the compiler and flags in the public
`__GMP_CC` and `__GMP_CFLAGS` macros.

The build framework supplies `CC` as a complete cross-compiler command,
including the toolchain's absolute path and build-specific prefix-map
arguments. Embedding that command in `gmp.h` would leak build-host paths
into the package.

The package patch keeps a useful m68k GCC compiler identity and the AMIX
target defines in `__GMP_CC`, without recording the host toolchain path
or build-directory arguments.

`__GMP_CFLAGS` records the configure-time `CFLAGS` string. This includes
the framework's temporary warning allowances used during configuration;
those allowances are not passed through to the actual library compilation.
The macro is informational and does not affect consumer compilation.

### Floating-point unit requirement

[measured] The package build's FPU gate reported:

`159 FPU instructions, none 040/060-only`

This result was produced by:

`make recipes/gmp SYSTEM=../amix-system/`

None of the detected instructions require features specific to the
68040 or 68060. Consequently, this build requires a hardware FPU:
a 68881/68882 or an integrated 68040/68060 FPU.

### Installation

The package installs:

- `/opt/amix/include/gmp.h`
- `/opt/amix/lib/libgmp.a`
- `/opt/amix/doc/gmp/` — upstream documentation and licence texts

Only the static C library and its public header are installed. No
executables, shared libraries, C++ bindings or pkg-config metadata
are provided.

### Licensing

GMP is available under either the GNU Lesser General Public License
version 3 or later, or the GNU General Public License version 2 or
later, at the user's choice.

Both upstream licence texts are included in `/opt/amix/doc/gmp/`.

## Test result

Built with:

`make recipes/gmp SYSTEM=../amix-system/`

Installed on AMIX and tested with `tests/smoke.sh`.

**PASS:** the test compiled and linked a C program against the installed
header and static library, calculated \(2^{256}-1\), converted the result
to decimal, and matched the expected 78-digit value.
