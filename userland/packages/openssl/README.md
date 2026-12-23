# OpenSSL 3.5.10 for AMIX

OpenSSL provides cryptographic libraries, TLS functionality and a command-line utility. This package adds a GCC 14-compatible OpenSSL 3.5.10 installation under `/opt/amix`: the `openssl` command, `libcrypto.a` and `libssl.a` with their headers, the configuration file `/opt/amix/ssl/openssl.cnf` and manual pages. Its shared variant, 3.5.10-2.s, adds the shared libraries `libcrypto.so.3` and `libssl.so.3` (*The shared variant*, below).

The port to AMIX is SonnyJim's: the recipe, its patches, the build hooks and the gate reviews were contributed as OpenSSL 1.1.1w. This package moves that port to the 3.5 line, adds two m68k assembly files from NetBSD and two of ours; what changed and why is listed below.

Maintainer: AMIX package maintainers.

## Version

- **Upstream:** OpenSSL 3.5.10, of the 3.5 long-term support line (supported to 2030-04-08).
- **Source:** [Official OpenSSL GitHub release archive](https://github.com/openssl/openssl/releases/download/openssl-3.5.10/openssl-3.5.10.tar.gz), with our copy in amix-distfiles as the fallback.
- **SHA256:** `809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03`
- **Licence:** Apache-2.0 (OpenSSL, and our m68k files); BSD-2-Clause (the two NetBSD files, below).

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
| Our `bn-m68k.S`: the bignum word routines `bn_mul_add_words`, `bn_mul_words`, `bn_sqr_words`, `bn_add_words` and `bn_sub_words` (patch 09; 3.5.10-2) | RSA and the other bignum work spend most of their time there; written for the 68020-68060 on 16x16->32 `mulu.w`, it signs with RSA-2048 1.5 times as fast on the real 68060 (below). |
| Our `poly1305-m68k.S`, written by `files/gen-poly.py`: `poly1305_blocks` (patch 10; 3.5.10-2) | The C code makes 16 calls to `__muldi3` a block for its 64-bit products; the assembly makes none, so ChaCha20-Poly1305 is 1.75 times as fast on the real 68060, and it takes no branch on secret values (below). |
| `ossl_fnv1a_hash` in two 32-bit halves (patch 11; 3.5.10-2) | OpenSSL 3.5's hash tables (names, properties) hash every key byte with a 64-bit multiply, a `__muldi3` call on the 68060; the same values from 32-bit products. |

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
| `09-amix-bn-m68k.patch` | Builds our `bn-m68k.S` into `libcrypto` and leaves the five C word routines it replaces out of `bn_asm.c`. |
| `10-amix-poly1305-m68k.patch` | Builds our `poly1305-m68k.S` into `libcrypto` and leaves the 32-bit C `poly1305_blocks` out of `poly1305.c`. |
| `11-amix-fnv1a-halves.patch` | Computes `ossl_fnv1a_hash` (FNV-1a, 64 bits) in two 32-bit halves: the same values, without a 64-bit multiply. |

## Build notes

The package uses `STYLE=hooks` because OpenSSL uses its own Perl `Configure` system rather than Autoconf.

The build uses the AMIX GCC 14 toolchain and the following configuration:

- `amix-m68k`: the `gcc` target with `bn_ops` `THIRTY_TWO_BIT` (`files/99-amix.conf`).
- `no-shared`: builds static libraries only.
- `no-asm`: none of OpenSSL's own assembly (it has none for m68k); the two NetBSD files come in through patch 06, ours through patches 09 and 10.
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

### Our m68k files

| File (`files/`) | What |
|---|---|
| `bn-m68k.S` | `bn_mul_add_words`, `bn_mul_words`, `bn_sqr_words`, `bn_add_words`, `bn_sub_words` for 32-bit words: each 32x32 product from four 16x16->32 `mulu.w`, carries through `addx`/`subx` |
| `gen-poly.py` | Writes `poly1305-m68k.S` at build time (`build.sh`): `poly1305_blocks` with OpenSSL's 32-bit state (`h[5]`, `r[4]`, base 2^32), every 32x32 product in 16-bit columns of `mulu.w`, and four 32-bit `mulu.l` for the small `h4` terms |

Written for this package (Apache-2.0, as OpenSSL; `NOTICE.m68k` in the package names them). They use no 64-bit `mulu.l`/`divu.l`, so the same code runs on the 68020, 68030, 68040 and 68060. Each was checked on the host under qemu (68020, 68030, 68040, 68060) against Python's integers, and on the boxes by OpenSSL's own `bntest`, `poly1305_internal_test` and `evp_test` files; `post_build` checks that `libcrypto.a` defines each routine once. In `bin/openssl`, `bn-m68k.o` is 352 bytes of code and `poly1305-m68k.o` 1,132, 32 bytes less than the C `poly1305_blocks` it replaces.

### Per-object flags

`build.sh` appends them to the generated `Makefile`, the way the dropbear recipe does:

- `-fno-jump-tables` for `ssl/bio_ssl.c` and `crypto/x509/v3_timespec.c`, whose switch tables the 68060 gate cannot size, and for `apps/s_client.c`, where it decodes across the end of one;
- `-DOPENSSL_SMALL_FOOTPRINT` for `crypto/bn/*` and `crypto/sha/sha512.c`;
- the CPU flags alone for the four assembly objects (no `-include` of the C declarations header).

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

## Constant time

Whether the time or the memory addresses of our assembly depend on secret operand values (not on lengths), against the C it replaces in this build (`bn_asm.c` with `THIRTY_TWO_BIT` and no `BN_LLONG`, compiled `-m68020-60 -O2`; the 32-bit `poly1305_blocks` of `poly1305.c`):

| Code | Branches | Memory addresses | Instructions on secret values |
|---|---|---|---|
| `bn-m68k.S` | the loop count only (the length) | the next word of each array, in order | `mulu.w`, `add`/`addx`, `sub`/`subx`, `swap`, `move`, `clr.w` |
| `bn_asm.c`, as compiled (3.5.10-1) | the loop count only; carries by `scs`/`shi` (set, no branch) | the same | `mulu.w`, `add`/`sub`, `lsr.l`/`lsl.l` by a register that always holds 16, `scs`/`shi`, `extb` |
| `poly1305-m68k.S` | the block count only | fixed stack-frame offsets | `mulu.w`, 32-bit `mulu.l` (`h4` times `r0`/`s1`..`s3`), `add`/`addx`, `lsr.l #2`, `ror.w #8`, `swap`, `and` |
| `poly1305.c`, as compiled (3.5.10-1) | the block count, and one `bcc` on a carry inside each of its 16 `__muldi3` calls a block (NetBSD's `muldi3.S`): on secret values | fixed offsets | `mulu.w`, `muls.l` in `__muldi3`, `add`/`addx` |

No division and no shift or rotate by a register count is used on secret values by either assembly file. On the 68060, `mulu.w` and the 32-bit `mulu.l`, the multiply forms used, are timed on the A4000T below; Motorola's timing tables for the 68020/68030 and the 68040 give a single time for each multiply form, with no term for the operand value (the 68000's had one), and we have no 68020-68040 board to measure.

Verdict: the bignum assembly does what the C does, with no data-dependent branch, address or shift; the Poly1305 assembly removes the C path's secret-dependent branch. Neither is worse than the C it replaces. AES (NetBSD's table-driven `aes-m68k.S`, as OpenSSL's own C `aes_core.c` is) is unchanged by 3.5.10-2. `ossl_fnv1a_hash` (patch 11) hashes the keys of OpenSSL's internal name and property tables, not secrets.

## Linkage

This section describes the static variant, 3.5.10-2; the shared one is under *The shared variant*. The package installs:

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
- `doc/openssl/LICENSE`, `doc/openssl/NOTICE.aes`, `doc/openssl/NOTICE.m68k`, `doc/openssl/NOTICE.muldi3`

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
- Dynamic shared-object loading (`no-dso`) and engine support are disabled: no provider or engine is loaded from a file, and the legacy and default providers are inside `libcrypto`. The static variant installs only the static libraries.
- No `c_rehash` (Perl); `openssl rehash` does its work.
- UFS only (above).
- `s_client` and `s_server` wait on standard input with `select()`, which AMIX refuses for `/dev/null` ("bad select 19"). In a script, give them a pipe: `echo Q | openssl s_client -connect host:443`.
- Against 1.1.1w, 3.5 costs time and memory on these machines (3.5.10-1, measured on the real 68060s): a program's first TLS context takes 0.7-0.8 s (1.1.1w 0.05 s), a handshake 1.0-1.8 s more, a TLS process about 1.5 MB more memory, and a program linked with the libraries about 1.2 MB more disk. 3.5.10-2 takes about 0.12 s off the first context and 0.5 s off a handshake (below).

## Gates

Built with `make recipes/openssl` in the make-dist container:

- GCC 14 strict compilation: no implicit declarations, no pointer/integer conversions, no `-Wno-error`; `-mno-strict-align` on all 1,135 compile lines.
- COMPAT: `nanosleep`, `printf`, `strtoimax`, `strtoll`, `strtoull`, `strtoumax`, all used by `openssl`.
- 68060 gate: clean on all three scanners (no 64-bit `mul`/`div`, `movep`, `cmp2`/`chk2`/`cas2`; 281 switch tables sized), with the known-limit note for 4 tables.
- FPU: `openssl` 624, `libcrypto.a` 253, `libssl.a` 3 FPU instructions, none 040/060-only: they need a 68881/68882, a 68040 or 68060 FPU, or the software FPU of the 68LC060 kernels.
- LLPRINTF: reviewed (above).
- UNDEF/NEEDED: `libsocket.so`, `libnsl.so`, `/usr/lib/libc.so.1`.
- PROTO (226 paths), LICENCE (`LICENSE`, `NOTICE.aes`, `NOTICE.m68k`, `NOTICE.muldi3`), MAN (59 pages).
- UFS mark: `APKG_FSTYPE=ufs`, the four headers above.
- CONFFILES: `openssl.cnf` as `e conffile`, with `i.conffile` and `r.conffile`.

Sizes as rolled: `bin/openssl` 3,487,820 bytes, `libcrypto.a` 6,445,682, `libssl.a` 837,868; the package 13.8 MB.

## The shared variant

`VARIANT=shared` builds OpenSSL with its libraries shared, version `3.5.10-<PKGREV>.s`
(`SHARED_PKGREV`), from `prototype.shared` in the build tree `openssl-shared`. **It is the default
variant**, as for X11R6.3, Motif and CDE. `VARIANT=static` builds the static one, from
`prototype`, its bytes those of the published 3.5.10-2. It is the same package (`openssl`, the
same paths and configuration file), so a machine has one variant or the other; an `apkg upgrade`
moves an installed 3.5.10-2 to 3.5.10-2.s.

- **`libcrypto.so.3` and `libssl.so.3`** in `/opt/amix/lib`, each the file its soname names, with
  `libcrypto.so` and `libssl.so` links to the absolute path beside them (the stock `pkgadd`), and
  the `openssl` command linked against them. `libcrypto.a` and `libssl.a` are installed too; with
  `shared` on, OpenSSL compiles them position-independent as well, so they differ from the
  static variant's (*Static links against this variant*, below).
- **The Configure target `amix-m68k-shared`** (`files/99-amix.conf`) is `amix-m68k` with GNU
  ld's shared rules (`linux-shared`: `gcc -shared -Wl,-Bsymbolic`), `-fPIC`, and the file names
  `.so.3`. The `-shlib-` objects get the same per-object flags as the static ones.
- **No symbol versions.** OpenSSL's own export lists name versions (`OPENSSL_3.0.0` and on);
  Amix's runtime linker does not know them, and the harness's UNDEF gate would read
  `name@OPENSSL_3.0.0` as another name. The build keeps the lists (5,742 and 600 names) as one
  anonymous version node with `local: *`, so every other symbol stays hidden.
- **A position-independent `__fixdfdi`** (`files/fixdfdi.c`, CDE's) links ahead of `libgcc.a`'s,
  whose absolute call to `__fixunsdfdi` would be a text relocation in `libcrypto.so.3`
  (`crypto/params.c` converts a double to an int64). It goes when the toolchain's `libgcc` is
  position-independent.
- **`-fno-jump-tables` on `libcrypto-shlib-bss_file.o`**: the 68060 gate cannot size the two
  switch tables of the position-independent `file_ctrl`.
- **`amixrt` 1.0-5 or later** (`SHARED_DEPENDS="amixrt>=1.0-5"`): the libraries take
  `gettimeofday`, `vsnprintf`, `syslog`, `openlog` and `closelog` from `libamixrt.so.1`; the
  syslog calls are new in 1.0-5. The 1.1 images have 1.0-5.
- **Nothing is loaded at run time** but the two libraries: `no-dso` puts the legacy and default
  providers into `libcrypto`, and no module directory is made. Our four assembly files are
  position-independent as they are and go into `libcrypto.so.3` unchanged.
- **The gates of the variant** (`post_build`): each file's `NEEDED` list is the expected one
  (`libcrypto.so.3`: `libsocket.so libnsl.so libamixrt.so.1`; `libssl.so.3`: `libcrypto.so.3`
  and those three; `openssl`: `libssl.so.3 libcrypto.so.3 libsocket.so libnsl.so`), the sonames
  and the `DT_RPATH /opt/amix/lib` are there, there is no `VERSYM`, `VERDEF` or `VERNEED`, no
  versioned dynamic symbol and no text relocation, and the toolchain's `check-got-addend` (843
  objects) and `check-dynstr-order` pass. A build that links one library more, or keeps
  OpenSSL's version nodes, stops there.
- `openssl(1)` has a section *SHARED LIBRARIES* in this variant only: where the libraries are and
  how a program links them.

Sizes as rolled: `libcrypto.so.3` 3,360,020 bytes, `libssl.so.3` 540,304, `bin/openssl` 737,364,
`libcrypto.a` 6,790,690, `libssl.a` 868,344; the package 15.3 MB (the static variant 13.8 MB).

### Linking against the shared libraries

A program that links OpenSSL builds its own shared variant against this one. Its recipe needs,
in `package.sh`, beside its own values:

```sh
BUILD_DEPENDS="openssl"
SHARED_PKGREV=1.s                     # with a prototype.shared
SHARED_DEPENDS="openssl>=3.5.10-2.s amixrt>=1.0-5 ca-cert"   # ca-cert if it verifies servers
```

and, in `build.sh` for `VARIANT=shared`, these two lines before the program is configured:

```sh
amix_dep_shlibs openssl /opt/amix/lib/libcrypto.so.3 /opt/amix/lib/libssl.so.3
export LDFLAGS="$AMIX_DEPLIBS_LDFLAGS $LDFLAGS $AMIX_DEPLIBS_RPATH"
```

with the headers from `-I$(dep_tree openssl)/dest/opt/amix/include` and the libraries as
`-lssl -lcrypto -lsocket -lnsl`.

- `amix_dep_shlibs` (`build/pkg/README.md`, *Linking a dependency's shared library*) makes a link
  directory with `libcrypto.so.3`, `libssl.so.3` and their `lib*.so` names and no archive. The
  staged `lib*.so` links name `/opt/amix/lib`, which the build host lacks, and without the helper
  `ld` takes `libcrypto.a` and `libssl.a` without a word. After the stage the build fails unless
  the payload lists both libraries as `NEEDED` (`DEPLIBS ok` in the log); `--for
  /opt/amix/bin/<program>` names the file that must.
- `$AMIX_DEPLIBS_LDFLAGS` goes before any `-L` of OpenSSL's own `lib` directory, which holds the
  `.a` files.
- No `-rpath-link` with a build path: some programs record their link line (wget's version text
  does), and the package step refuses a build path in a payload. `$AMIX_DEPLIBS_RPATH_LINK` is
  only for a link that names `-lssl` without `-lcrypto`.
- Its `COMPAT` lists only what the program itself calls: `nanosleep` and `printf`, which the
  static libraries brought, are inside the shared ones.
- Check: the program's `NEEDED` names `libssl.so.3` and `libcrypto.so.3`, and it is a few hundred
  KB, not 3 MB.
- For git: leave `OPENSSLDIR` unset and give the flags above in `CFLAGS` and `LDFLAGS`; git's
  Makefile turns `OPENSSLDIR` into `-L<dir> -Wl,-rpath,<dir>`, a build path in the binary. git
  links OpenSSL for `imap-send` and for `OPENSSL_SHA1`/`OPENSSL_SHA256`; its HTTPS goes through
  libcurl, so TLS comes from a curl package linked this way (there is none yet).

A static recipe (no `prototype.shared`) that lists `openssl` in `BUILD_DEPENDS` links the static
variant's tree, which a shared `make dist` builds for it (`openssl#static`), as wget does.

A security update of OpenSSL 3.5 is then one package: the programs built this way load the new
libraries. A program linked with the static libraries must be built again.

### Static links against this variant

`libcrypto.a` and `libssl.a` of the shared variant are position-independent. A program linked
statically against them is larger and keeps more private data: `wget` 1.25.0, linked once against
each, grows from 3,117,616 to 3,262,956 bytes, with its data from 42,524 to 330,144 bytes, since
the libraries' tables of pointers are writable data in position-independent code. The packages
of this repository are built against the static variant's tree; on the box, a program that links
the static libraries of the shared variant pays this.

## Test result

`tests/smoke.sh` runs on the box as root after the package is installed: the version and
`OPENSSLDIR`, known answers for SHA-256, AES-128 (FIPS-197), X25519 (RFC 7748), an RSA-2048
signature and its verification (the RFC 9500 test key; the bignum routines), a P-256 ECDSA
verification (RFC 6979 A.2.5), ChaCha20 and Poly1305 (RFC 8439 2.4.2 and 2.5.2), 32 hex digits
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

### 3.5.10-2

The rolled package was installed with `apkg` as an upgrade of 3.5.10-1 (with `ca-cert`, from local
repositories) on the 1.1 k30 image (68030) and the 1.1 k46 image (68060) in Amiberry, and on an
A4000T with a 68060 (the 1.1.2 k46 disk):

- `tests/smoke.sh` passing before and after the upgrade; `pkgchk` clean; an edited `openssl.cnf`
  kept (the default is unchanged from 3.5.10-1, so no `openssl.cnf.new`);
- OpenSSL's own tests, built against the package's `libcrypto.a` and `libssl.a`, all passing:
  `bntest` (built-in and the `bnsum`, `bnmul`, `bnshift`, `bnexp`, `bnmod`, `bngcd` files),
  `bn_internal_test`, `poly1305_internal_test`, `chacha_internal_test`, `rsa_test`, `rsa_mp_test`,
  `ectest`, `ecdsatest`, `ec_internal_test`, and `evp_test` over the Poly1305, ChaCha20-Poly1305,
  RSA, ECDSA (with RFC 6979), ECDH, ECC and X25519/X448 files;
- `curl` 8.24.0 linked with each version, against local test servers: TLS 1.2 and 1.3 handshakes
  with RSA and ECDSA certificates, and 1 MiB downloads over ChaCha20-Poly1305.

Speed against 3.5.10-1 (operations per second, 3.5.10-2 over 3.5.10-1; `openssl speed`, and RSA
from a small timing program):

| | 68030 (Amiberry) | 68060 (Amiberry) | 68060 (A4000T) |
|---|---|---|---|
| RSA-2048 sign | 1.64 | 1.59 | 1.53 |
| RSA-2048 verify | 1.70 | 1.61 | 1.52 |
| ECDSA P-256 sign | 1.52 | 1.48 | 1.31 |
| ECDH P-256 | 1.42 | 1.52 | 1.28 |
| ChaCha20-Poly1305, 16 KiB | 1.49 | 1.58 | 1.76 |

On the A4000T, a program's first `SSL_CTX_new` takes 0.55 s (3.5.10-1 0.67 s; 0.67 s also with
3.5.10-2's assembly but without patch 11), and a `curl` handshake with a CA file of two roots
1.66 s (3.5.10-1 2.18 s; median of 20). With a full Mozilla bundle (115 roots), loading the bundle
(2.4 s) dominates and the handshake is 4.30 s (3.5.10-1 4.47 s).

### 3.5.10-2.s

Built with `make recipes/openssl VARIANT=shared` in the build container, every gate passing;
three rolls in three output trees were byte-identical. `VARIANT=static` rolled the published
3.5.10-2 byte for byte, and `wget` built after it the published 1.25.0-2. A build that linked one
library more, and one that kept OpenSSL's version nodes, stopped at the variant's gates.

On the 1.1 k30 image (68030) and the 1.1 k46 image (68060) in Amiberry, with `apkg` from local
repositories (the published 3.5.10-2, `wget` 1.25.0-2 and `ca-cert`, then this variant and a test
build of `wget` linked against it):

- installed static, then `apkg upgrade openssl` to 3.5.10-2.s: `pkgchk` clean and
  `tests/smoke.sh` passing before and after; the static `wget` still verified a TLS 1.3 server;
- the test `wget` (`NEEDED libssl.so.3 libcrypto.so.3`, 483,760 bytes) by `apkg upgrade wget`:
  verified fetches from `s_server` forced to TLS 1.2 and to TLS 1.3;
- removed `wget`, then `openssl`; then `apkg install wget` alone brought 3.5.10-2.s by its
  dependency, `pkgchk` clean, smoke and both TLS versions passing;
- removed `openssl` first: `apkg` removes it (it checks no reverse dependencies for userland
  packages), and the test `wget` then stops at start-up (`can't find libssl.so.3`); then `wget`
  and `ca-cert`. The contents file had as many lines as before, and `contents-fsck` was clean.
