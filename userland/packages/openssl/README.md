# OpenSSL 3.5.10 for AMIX

OpenSSL provides cryptographic libraries, TLS functionality and a command-line utility. This package adds a GCC 14-compatible, static-only OpenSSL 3.5.10 installation under `/opt/amix`: the `openssl` command, `libcrypto.a` and `libssl.a` with their headers, the configuration file `/opt/amix/ssl/openssl.cnf` and manual pages.

The port to AMIX is SonnyJim's: the recipe, its patches, the build hooks and the gate reviews were contributed as OpenSSL 1.1.1w. This package moves that port to the 3.5 line and adds two m68k assembly files from NetBSD; what changed and why is listed below.

Maintainer: AMIX package maintainers.

## Version

- **Upstream:** OpenSSL 3.5.10, of the 3.5 long-term support line (supported to 2030-04-08).
- **Source:** [Official OpenSSL GitHub release archive](https://github.com/openssl/openssl/releases/download/openssl-3.5.10/openssl-3.5.10.tar.gz), with our copy in amix-distfiles as the fallback.
- **SHA256:** `809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03`
- **Licence:** Apache-2.0 (OpenSSL); BSD-2-Clause (the two NetBSD files, below).

OpenSSL 1.1.1, the contributed version, reached the end of its public support in September 2023; its later fixes are in paid releases only.

## What differs from the contributed 1.1.1w

| Change | Why |
|---|---|
| OpenSSL 3.5.10 in place of 1.1.1w | 1.1.1 gets no public fixes; 3.5 is the supported long-term line, and the one NetBSD builds for m68k. |
| Configure target `amix-m68k` (`files/99-amix.conf`): the `gcc` target with 32-bit bignum words and no `BN_LLONG` | NetBSD's m68k setting. A `BN_LLONG` product is a 64-bit multiply, which GCC makes a call to `__muldi3` for code that must run on a 68060; without it the word code multiplies 16-bit halves inline. RSA and other bignum work 70-84 % faster on the real 68060s. |
| NetBSD's `aes-m68k.S` in place of `aes_core.c`, and NetBSD's `muldi3.S` in `libcrypto.a` (patch 06, `files/`) | Measured on the A4000T (68060): AES-GCM 10-12 % and AES-CBC 23 % faster; X25519 and Ed25519 8 %, ChaCha20-Poly1305 5 %, TLS handshakes 2-5 % faster. Both run on the 68020-68060. |
| `-fno-reorder-blocks` | NetBSD's m68k flag: `openssl` 9.5 % and `libssl.a` 9 % smaller, the same speed. |
| `OPENSSL_SMALL_FOOTPRINT` for the bignum objects and `sha512.c` only | Loops in place of unrolled code. With the target above, on the A4000T: P-256 64-85 % and SHA-512 90 % faster than the contributed build; the 2048-bit Montgomery multiply gains 39 % (84 % with the target alone). Smaller code. |
| `no-dgram` | The datagram BIO needs `sockaddr_storage`, which AMIX lacks. It takes DTLS and QUIC with it. |
| Patch 01 (no IPv6 in the apps) dropped | 3.5's `apps/lib/s_socket.c` already tests `AF_INET6`. |
| Patches 02, 03, 05 regenerated for 3.5 | The same changes on the new sources. |
| Patch 04 (`ssl_ctrl` attribute) replaced by per-object `-fno-jump-tables` in `build.sh`, for `ssl/bio_ssl.c`, 3.5's `crypto/x509/v3_timespec.c` and `apps/s_client.c` | The 68060 gate cannot size the first two switch tables and decodes across the end of the third; the house way is a per-object flag, not a source attribute. |
| Patch 07: a numeric IPv4 host is taken by `inet_addr()` | Without `getaddrinfo()` OpenSSL asks `gethostbyname()`, and the stock one finds no dotted quad: `s_client -connect 192.0.2.1:443` failed with "calling gethostbyname()". |
| Patch 08: `<fcntl.h>` for `BIO_socket_nbio()` | 3.5 sets a socket blocking or not with `FIONBIO` or `fcntl()`, chosen by macros from headers `bio_sock.c` does not include on AMIX; without either it fails, and every `s_client` connect failed. |
| Patch 06 (pkg-config libraries) dropped; no `lib/pkgconfig` or `lib/cmake` files | AMIX has no pkg-config, and no recipe reads them. |
| No `CA.pl`/`tsget.pl` export to `build-tools/` | Not a framework interface (a dependent build gets the staged tree only), and nothing used them. |
| No `COMPAT-NOTICES` copy in the stage hook | The driver writes that file itself. |
| `openssl.cnf` is a conffile (`CONFFILES`); no `.dist` copies | An upgrade keeps an edited `openssl.cnf` and puts the new default beside it as `openssl.cnf.new`. |
| `ct_log_list.cnf` not shipped | Below, under Configuration. |
| Manual pages for every command and for `openssl.cnf` | The project ships a page per command and configuration file. |
| `SET=extra`, `CATEGORY=library`, no `SOURCE_EPOCH` | Not every machine needs it; it is first a library; a new package gets its epoch when it is published. |
| `tests/smoke.sh` | The on-box acceptance test. |

## Patches

Patches are applied in numeric order; 01, 04 and 06 of the contributed series are gone (above).

| Patch | Purpose |
|---|---|
| `02-amix-in_addr_t-fallback.patch` | Provides an `in_addr_t` fallback for AMIX system headers. |
| `03-amix-shut-rd.patch` | Defines the missing `SHUT_RD` socket shutdown constant. |
| `05-amix-buildinfo.patch` | Removes transient build-container paths and AMIX build-only include options from embedded compiler information. |
| `06-amix-m68k-asm.patch` | Builds NetBSD's `aes-m68k.S` in place of `aes_core.c` and adds NetBSD's `muldi3.S` to `libcrypto`. |
| `07-amix-numeric-host.patch` | Resolves a numeric IPv4 host with `inet_addr()`; the stock `gethostbyname()` does not. |
| `08-amix-nbio-fcntl.patch` | Includes `<fcntl.h>` in `bio_sock.c`, so `BIO_socket_nbio()` takes the POSIX `fcntl()` path. |

## Build notes

The package uses `STYLE=hooks` because OpenSSL uses its own Perl `Configure` system rather than Autoconf.

The build uses the AMIX GCC 14 toolchain and the following configuration:

- `amix-m68k`: the `gcc` target with `bn_ops` `THIRTY_TWO_BIT` (`files/99-amix.conf`).
- `no-shared`: builds static libraries only.
- `no-asm`: none of OpenSSL's own assembly (it has none for m68k); the two NetBSD files come in through patch 06.
- `no-threads`: disables OpenSSL's threading support.
- `no-dso`: disables dynamic shared-object loading.
- `no-engine`: disables engine support.
- `no-dgram`: no datagram BIO, so no DTLS and no QUIC.

The installation prefix is `/opt/amix`, with the OpenSSL configuration directory at `/opt/amix/ssl`.

The recipe builds `libcrypto.a`, `libssl.a` and the `openssl` application without invoking the general application and fuzz-program build targets.

### The NetBSD m68k files

| File (`files/`) | From NetBSD | sha256 | What |
|---|---|---|---|
| `aes-m68k.S` | `src/crypto/external/apache2/openssl/lib/libcrypto/arch/m68k/aes-m68k.S` v1.1 (netbsd-11), by Tetsuya Isaki and Y. Sugahara, 2016 | `e7b64daa47fe8c12b2c3de57f4c398d4707ca570a254d41e79065c97ea5a4b4d` | `AES_set_encrypt_key`, `AES_set_decrypt_key`, `AES_encrypt`, `AES_decrypt` |
| `muldi3.S` | `src/common/lib/libc/arch/m68k/gen/muldi3.S` v1.2 (netbsd-10 and -11), by Rin Okuyama for The NetBSD Foundation, 2020 | `d23e60769d655ebee8fc4bdd884296fd780e38046f548607dab8ad01217b10d2` | `__muldi3`, the 64-bit multiply, from 32-bit products only: the 68060 has no 64-bit `mulu.l`, and libgcc's would trap to the kernel's emulation |

Both are unchanged. `files/asm.h` is a stand-in for the three macros of NetBSD's `<machine/asm.h>` that `muldi3.S` uses; `build.sh` installs it as `crypto/amix/machine/asm.h`. The two objects are assembled with the CPU flags alone (`-m68020-60 -mno-strict-align`), and `post_build` checks that `libcrypto.a` holds them and no `aes_core.o`. Every program linked with `libcrypto.a` gets NetBSD's `__muldi3` in place of libgcc's.

Their notices go into the package as `/opt/amix/doc/openssl/NOTICE.aes` and `NOTICE.muldi3`, as their second condition asks of a binary distribution.

### Per-object flags

`build.sh` appends them to the generated `Makefile`, the way the dropbear recipe does:

- `-fno-jump-tables` for `ssl/bio_ssl.c` and `crypto/x509/v3_timespec.c`, whose switch tables the 68060 gate cannot size, and for `apps/s_client.c`, where it decodes across the end of one;
- `-DOPENSSL_SMALL_FOOTPRINT` for `crypto/bn/*` and `crypto/sha/sha512.c`;
- the CPU flags alone for the two NetBSD objects (no `-include` of the C declarations header).

### AMIX compatibility

The package uses the GCC 14 declaration header and the AMIX compatibility archive (`COMPAT`: `printf`, `strtoimax`, `strtoumax`, and `nanosleep`, which 3.5 uses where 1.1.1 did not). The archive is in the `openssl` link only; a program linking `libcrypto.a` names the calls it needs in its own `COMPAT`.

The Perl-based `c_rehash` utility is not packaged: `openssl rehash`, built in, does the same.

### Formatting compatibility

AMIX's stock libc `printf` family does not correctly handle all 64-bit integer format conversions.

OpenSSL's `%lld` and `%ju` formatting sites use `BIO_printf()` and `BIO_vprintf()`, which use OpenSSL's internal `_dopr` formatter rather than libc's `printf` implementation.

The executable also imports `vsprintf` through the native AMIX syslog implementation. The syslog call sites use ordinary conversions, not the flagged 64-bit formats. OCSP's variable messages are preformatted using `vsnprintf`. The corresponding `libsocket` syslog formats inspected during the port use ordinary `%s`, `%d` and `%x` conversions.

This has been reviewed and documented in `AMIX_LL_PRINTF_REVIEWED` in `build.sh`, allowing the LLPRINTF gate to verify the executable without replacing native syslog.

## Randomness

OpenSSL seeds its random generator from the operating system: `/dev/urandom` (then `/dev/random`), which the `random` kernel module provides (it is in the universal install profiles). It reads no EGD socket, so `prngd` is not used. Without the device it fails closed: key generation, `openssl rand` and TLS handshakes stop with an error; it never runs unseeded. `tests/smoke.sh` checks it.

## Linkage

The package installs:

- `libcrypto.a`
- `libssl.a`
- `openssl`

The OpenSSL libraries are static archives. The `openssl` executable is dynamically linked against the AMIX system libraries:

- `libsocket.so`
- `libnsl.so`
- `/usr/lib/libc.so.1`

A program using OpenSSL builds with `BUILD_DEPENDS="openssl"` and links `-lssl -lcrypto -lsocket -lnsl` from `$AMIX_BUILD_ROOT/openssl/dest/opt/amix/lib`, with the headers under `include/` there; there are no pkg-config files. It needs no run-time dependency on this package (the libraries are static), but it reads `/opt/amix/ssl` at run time: `openssl.cnf`, and the CA bundle of the `ca-cert` package.

## Installation layout

The package installs under `/opt/amix`:

- `bin/openssl`
- `include/openssl/`
- `lib/libcrypto.a`, `lib/libssl.a`
- `ssl/openssl.cnf` (a conffile)
- `ssl/certs/`
- `ssl/private/` (mode `0700`)
- `man/1/openssl`, `man/1/ossl-<command>`, `man/1/ossl-formatopt`, `ossl-nameopt`, `ossl-passopt`, `ossl-verifyopt`
- `man/5/openssl.cnf`, `man/5/x509v3_config`
- `man/whatis.d/openssl`
- `doc/openssl/LICENSE`, `doc/openssl/NOTICE.aes`, `doc/openssl/NOTICE.muldi3`

**UFS only.** Four of OpenSSL 3.5's headers have names over s5's 14 bytes (`configuration.h`, `core_dispatch.h`, `cryptoerr_legacy.h`, `sslerr_legacy.h`), and other headers include them by those names, so the roll marks the package `APKG_FSTYPE=ufs` and apkg will not install it on an s5 file system. Every system our installer makes has a UFS root, the 68030 line's too; only a system installed another way can have `/opt` on s5.

## Configuration

`/opt/amix/ssl/openssl.cnf` is OpenSSL's default configuration file, unchanged from upstream. It is a conffile: an upgrade keeps an edited one and installs the new default beside it as `openssl.cnf.new`. Its manual page is `openssl.cnf(5)`, with `x509v3_config(5)` for the certificate extensions.

The trust store is the `ca-cert` package's `/opt/amix/ssl/cert.pem`; install it for `openssl s_client`, `openssl verify` and programs built against these libraries to verify servers without `-CAfile`. Local CA certificates go into `/opt/amix/ssl/certs/`, followed by `openssl rehash /opt/amix/ssl/certs`.

`ct_log_list.cnf`, upstream's list of Certificate Transparency logs, is not shipped: upstream's is an empty template, and its name is over 14 bytes. A program that validates CT reads the file named by the `CTLOG_FILE` environment variable, so a user who needs it writes the list to a file of their own and points `CTLOG_FILE` at it (`ossl-s_client(1)`, `-ct`).

## Manual pages

`openssl(1)`, one page for each command this build has, the four pages of options the commands share, `openssl.cnf(5)` and `x509v3_config(5)`, made from upstream's POD with its own `pod2man` settings. Upstream's command pages are named `openssl-<command>`; most of those names are over s5's 14 bytes, and the plain command names would meet stock pages (`passwd`), so they are installed as `ossl-<command>`: `man ossl-req`, `man ossl-s_client`; `fipsinstall`'s is `ossl-fipsinst` (this build has no FIPS module, so the command has nothing to do), and `help` is in `openssl(1)`. The shared option pages are `ossl-formatopt`, `ossl-nameopt`, `ossl-passopt` and `ossl-verifyopt`, and `config(5)` is `openssl.cnf(5)`. The links between the pages follow the new names. The library's own pages (sections 3 and 7, about 2,000) are not installed.

## Limits

- `no-threads`: OpenSSL's locks are no-ops and its per-thread state is global. A program may use OpenSSL from one thread only; with the `pth` package, from one Pth thread, or where no call can yield inside OpenSSL.
- `no-dgram`: no DTLS and no QUIC.
- Only static OpenSSL libraries are installed; dynamic shared-object loading and engine support are disabled.
- No `c_rehash` (Perl); `openssl rehash` does its work.
- UFS only (above).
- `s_client` and `s_server` wait on standard input with `select()`, which AMIX refuses for `/dev/null` ("bad select 19"). In a script, give them a pipe: `echo Q | openssl s_client -connect host:443`.
- Against 1.1.1w, 3.5 costs time and memory on these machines (measured on the real 68060s): a program's first TLS context takes 0.7-0.8 s (1.1.1w 0.05 s), a handshake 1.0-1.8 s more, a TLS process about 1.5 MB more memory, and a program linked with the libraries about 1.2 MB more disk.

## Gates

Built with `make recipes/openssl` in the make-dist container:

- GCC 14 strict compilation: no implicit declarations, no pointer/integer conversions, no `-Wno-error`; `-mno-strict-align` on all 1,133 compile lines.
- COMPAT: `nanosleep`, `printf`, `strtoimax`, `strtoll`, `strtoull`, `strtoumax`, all used by `openssl`.
- 68060 gate: clean on all three scanners (no 64-bit `mul`/`div`, `movep`, `cmp2`/`chk2`/`cas2`; 281 switch tables sized), with the known-limit note for 4 tables.
- FPU: `openssl` 624, `libcrypto.a` 253, `libssl.a` 3 FPU instructions, none 040/060-only: they need a 68881/68882, a 68040 or 68060 FPU, or the software FPU of the 68LC060 kernels.
- LLPRINTF: reviewed (above).
- UNDEF/NEEDED: `libsocket.so`, `libnsl.so`, `/usr/lib/libc.so.1`.
- PROTO (225 paths), LICENCE (`LICENSE`, `NOTICE.aes`, `NOTICE.muldi3`), MAN (59 pages).
- UFS mark: `APKG_FSTYPE=ufs`, the four headers above.
- CONFFILES: `openssl.cnf` as `e conffile`, with `i.conffile` and `r.conffile`.

Sizes as rolled: `bin/openssl` 3,489,052 bytes, `libcrypto.a` 6,445,766, `libssl.a` 837,868; the package 13.8 MB.

## Test result

`tests/smoke.sh` runs on the box as root after the package is installed: the version and
`OPENSSLDIR`, known answers for SHA-256, AES-128 (FIPS-197) and X25519 (RFC 7748), 32 hex digits
from `rand`, an AES-256-CBC round trip, and a P-256 certificate made and verified. It ends with
`RES smoke PASS`.

Built with `make recipes/openssl` in the build container, every gate passing; two rolls from two
checkouts were byte-identical. Installed with `apkg` from a local repository, with `ca-cert`, on
the amix 1.1 k30 base image (68030) and the 1.1 k46 image (68060) in Amiberry, and on an A4000T
with a 68060:

- `pkgchk` clean and `tests/smoke.sh` passing, before and after an upgrade;
- `s_client` against local test servers: TLS 1.3 (P-256) and TLS 1.2 (RSA) verified with a test
  CA; an expired certificate, a wrong host name, an unknown CA and the default store without the
  test CA refused with the right verify error;
- on the A4000T, also public hosts: `example.com` (by name and by address) and `github.com`
  verified with the `ca-cert` bundle; `expired`, `self-signed`, `untrusted-root` and
  `wrong.host.badssl.com` refused with verify errors 10, 18, 19 and 62;
- an upgrade to a test `-2` kept an edited `openssl.cnf` and put the new default beside it as
  `openssl.cnf.new`; `apkg conffiles resolve` kept the edit and removed `.new`;
- `apkg remove` of both packages left the contents file as it was before, and `contents-fsck`
  found nothing.
