# GMP 6.3.0 for AMIX

GNU MP (GMP) is a library for arbitrary-precision arithmetic. It provides
integer, rational and floating-point arithmetic, with no fixed limit on
the precision other than available memory.

This package provides the static C library and its generated public header
for programs built with the AMIX GCC 14 cross-toolchain, and `gmp-test`,
which checks the installed library.

## Using the library

Compile with `-I/opt/amix/include` and link with
`/opt/amix/lib/libgmp.a`, or with `-L/opt/amix/lib -lgmp`. The page
`gmp(3)` says the same on the box; the full manual is at
<https://gmplib.org/manual/>.

The system's own `cc` can also link the library, but not all of it.
Programs that calculate and convert with `mpz_get_str` link. The
`gmp_printf` family does not: it needs `snprintf` and `vsnprintf`, which
the cross-toolchain's C library supplies and the AMIX C library does not
have.

## Porting notes

### Build configuration

The initial port deliberately uses a conservative configuration:

- `--disable-assembly` selects GMP's generic C implementation instead of
  architecture-specific assembly routines. This provides a portable
  baseline for the AMIX m68k toolchain.
- `--disable-shared` and `--enable-static` build the static library only.
- `--disable-cxx` excludes the C++ interface; the C API is the required
  interface for the intended consumers.
- An explicit build triplet is supplied for cross-compilation. It comes
  from `configfsf.guess`: GMP's `config.guess` names the build host's
  CPU, so it differs from one build machine to the next. The package
  bytes are the same with either.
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

The package patch sets `__GMP_CC` to the compiler's name,
`m68k-elf-gcc`, without the host toolchain path, the build-directory
arguments or the framework's `-D` options.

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

This includes programs that use only the integer functions. GMP's general
division (`mpn_tdiv_qr`, `mpn_div_q`) saves a floating-point register on
entry, so every call executes an FPU instruction.

### Installation

The package installs:

- `/opt/amix/include/gmp.h`
- `/opt/amix/lib/libgmp.a`
- `/opt/amix/bin/gmp-test`
- `/opt/amix/man/` — `gmp(3)` and `gmp-test(1)`, written for this package,
  as upstream has only a Texinfo manual
- `/opt/amix/doc/gmp/` — upstream documentation and licence texts

No shared libraries, C++ bindings or pkg-config metadata are provided.

### Licensing

GMP is available under either the GNU Lesser General Public License
version 3 or later, or the GNU General Public License version 2 or
later, at the user's choice.

The texts are in `/opt/amix/doc/gmp/`: `COPYING.LGPLv3`, `COPYINGv3` and
`COPYINGv2`. The LGPLv3 is a set of permissions added to the GPLv3, so
both are needed. Upstream's file name `COPYING.LESSERv3` is 16 bytes,
and the AMIX s5 file system allows 14.

A program that links this static library contains GMP. Under the LGPLv3
(section 4) it says that it uses GMP, comes with both licence texts, and
lets its user link it again with a changed GMP. For a program whose
source is available, the source does that; a closed program supplies its
object files.

## Tests

`tests/smoke.sh` runs on the box after installation:

1. `gmp-test`, built with the cross-compiler against this `libgmp.a`:
   ten checks against values computed without GMP (decimal conversion,
   division, `mpz_powm`, GCD, modular inverse, `double`, formatted
   output).
2. A program compiled on the box with its own `cc`, which calculates
   \(2^{256}-1\) and matches the expected 78 digits.

Both pass on emulated machines with a 68030 and a 68060, and `pkgadd`,
`pkgchk` and `pkgrm` are clean there.

GMP's own test suite, cross-built with the package's compiler and flags,
ran on both machines: 176 of its 178 programs pass. `mpn/t-addaddmul`
skips itself, as the function it tests is not in a plain C build.
`mpf/t-get_d` aborts: it compares a value held in an 80-bit FPU register
with one rounded to 64 bits. Built with `-fexcess-precision=standard` it
passes against the same `libgmp.a`.
