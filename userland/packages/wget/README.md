# GNU Wget for AMIX

GNU Wget 1.25.0 is a non-interactive network downloader supporting HTTP,
HTTPS and FTP. This package provides an OpenSSL-enabled build for
Amiga UNIX, with OpenSSL statically linked.

## Version and provenance

- Upstream: GNU Wget 1.25.0
- Source: https://ftp.gnu.org/pub/gnu/wget/wget-1.25.0.tar.gz
- SHA256: `766e48423e79359ea31e41db9e5c289675947a7fcf2efdcedb726ac9d0da3784`
- Licence: GPL-3.0-or-later; the OpenSSL linked in is Apache-2.0, with
  BSD-2-Clause code in libcrypto (`doc/wget/LICENSE.openssl`,
  `NOTICE.aes`, `NOTICE.muldi3`) and its m68k bignum and Poly1305
  routines (`NOTICE.m68k`)

## Build configuration

Built with the AMIX GCC 14 m68k toolchain using the configure package
framework.

Configure options:

- `--with-ssl=openssl`
- `--without-libpsl`
- `--without-zlib`
- `--disable-pcre2`
- `--disable-pcre`
- `--disable-threads`

OpenSSL is supplied by the `openssl` build dependency and linked statically.
It is therefore not a runtime package dependency. The package depends on
`ca-cert`, the CA certificate bundle, so verified HTTPS works once it is
installed. The executable's dynamic dependencies are the AMIX
`libsocket.so`, `libnsl.so` and system libc.

The package uses AMIX compatibility implementations for `fnmatch`,
`isblank`, `nanosleep` (called by OpenSSL 3.5's libcrypto) and `printf`.
The HSTS database reader uses Wget's configured gnulib `rpl_strtoll`
implementation for checked 64-bit conversion.

## AMIX patches

1. `01-amix-sig-atomic-t-probe.patch` — limit the configure
   `sig_atomic_t` type probe to the relevant signal header.
2. `02-amix-chdir-long-fallback.patch` — use `chdir()` on AMIX, which
   lacks the interfaces required by gnulib's `chdir-long` implementation.
3. `03-amix-flock-types.patch` — include system types before AMIX's
   file-locking header.
4. `04-amix-getrlimit-prototype.patch` — declare `getrlimit()` because
   AMIX's public resource header omits its prototype.
5. `05-amix-getprogname-fallback.patch` — provide the AMIX fallback for
   `getprogname()`, for which no public interface is available.
6. `06-amix-assert-reinclude.patch` — allow gnulib's assert wrapper to be
   included again after the AMIX GCC 14 wrapper guard is cleared.
7. `07-amix-select-prototype.patch` — provide the missing AMIX `select()`
   prototype.
8. `08-amix-skip-unused-wmempcpy.patch` — avoid building an unused
   gnulib `wmempcpy` replacement on AMIX, which has no wide-character API.
9. `09-amix-sanitize-version-paths.patch` — remove transient build-container
   paths from Wget's informational compiler and linker strings.
10. `10-amix-hsts-strtoll.patch` — replace the HSTS database reader's
    native `sscanf()` 64-bit conversions with checked `strtoll()` calls.
    AMIX's native `sscanf()` does not reliably store those 64-bit values.

## Installation

Installs under `/opt/amix`:

- `bin/wget` — executable.
- `etc/wgetrc` — sample configuration, registered as a conffile.
- `man/1/wget` — Wget manual.
- `man/5/wgetrc` — Wget configuration manual.
- `man/whatis.d/wget` — manual index entry.
- `doc/wget/` — upstream README, NEWS, COPYING and compatibility notices.

The Mozilla CA certificate bundle is supplied separately by the `ca-cert`
package, which this package depends on: Wget verifies certificates against
`/opt/amix/ssl/cert.pem`. Without the bundle, every HTTPS download fails
certificate verification (exit status 5).

## Architecture and limitations

The executable is an m68k SVR4 ELF binary built for the 68020–060 target.
It requires an FPU: a 68881/68882, or the integrated FPU in a 68040 or
68060.

This build does not include zlib, libpsl, PCRE/PCRE2 or thread support.
OpenSSL is statically linked; the AMIX socket, network-service and C
libraries remain runtime dependencies.

## Test result

### 1.25.0-2

1.25.0-2 is the same Wget built against OpenSSL 3.5.10-2, whose m68k
bignum and Poly1305 routines make the handshake cheaper. It was tested
under Amiberry on the 1.1 images (68030 kernel and 68060 kernel), against
test servers that allow only TLS 1.2 or only TLS 1.3:

- `apkg upgrade wget` from 1.25.0-1 kept a local line in
  `/opt/amix/etc/wgetrc` and wrote no `.new` file; `pkgchk` was clean;
  `tests/smoke.sh` passed 9, failed 0, skipped 0.
- HTTPS downloads of 1 KiB and 1 MiB over TLS 1.2 and TLS 1.3 with the
  test CA as `--ca-certificate` arrived byte for byte. With the default
  trust store (`ca-cert`), the test server's certificate was refused
  (exit status 5) and `ftp.gnu.org` was verified and downloaded.
- HTTP downloads were unchanged: 1 KiB in 0.03-0.07 s, 4 MiB in
  2.4-2.5 s (68060 kernel) and 3.8-4.1 s (68030 kernel).
- A 1 KiB HTTPS download, mostly the handshake, mean of 5 (1.25.0-1 →
  1.25.0-2):

  | | TLS 1.2 | TLS 1.3 |
  |---|---|---|
  | 68030 kernel | 2.59 s → 2.36 s | 2.68 s → 2.35 s |
  | 68060 kernel | 1.63 s → 1.44 s | 1.58 s → 1.38 s |

### 1.25.0-1

Built successfully with:

`make recipes/wget SYSTEM=../amix-system/`

The package build passed the strict declaration, pointer conversion,
alignment, assembly, ELF, undefined-symbol, prototype, compatibility,
licence, manual, 68060 D4, FPU and LLPRINTF gates. The D4 scanner emitted
two non-fatal switch-table analysis notes; the gate passed.

Installed and tested on AMIX 4.0, ABI 2.1c, m68k:

- Package installation and `pkgchk` succeeded.
- `tests/smoke.sh`: **9 passed, 0 failed, 0 skipped** with `ca-cert`
  installed.
- HTTP download from example.com succeeded.
- Verified HTTPS download from example.com succeeded.
- A self-signed HTTPS certificate was rejected with Wget exit status 5.
- The HSTS reader parsed both 64-bit database values above
  `INT32_MAX` and applied the policy.
- A live HSTS policy was received from `hsts.badssl.com` and persisted
  in the database.
- A separate Wget process read the persisted policy and upgraded the
  HTTP URL to HTTPS.
- The upgraded HTTPS probe subsequently timed out with exit status 4.
  The URL transformation had already occurred; this was recorded as
  a network limitation, not an HSTS test failure.
- Package removal succeeded using `/usr/apkg/bin/pkgrm`.

The trusted HTTPS and live HSTS tests require the separate `ca-cert`
package to be installed.
