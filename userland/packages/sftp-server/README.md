# sftp-server — OpenSSH 10.6p2's sftp-server for Amix

The SFTP subsystem: `/opt/amix/libexec/sftp-server`, the program dropbear starts
when a client asks for `sftp`. OpenSSH 9.0 and later copy with SFTP by default,
so their `scp` and `sftp` need it on the server; without it a modern `scp` to the
box stops with "/opt/amix/libexec/sftp-server: No such file or directory".
The dropbear package depends on this one since 2026.94-12.

    sh build/pkg/pkgbuild.sh userland/packages/sftp-server   # build + roll (host)
    sh build/dist.sh recipes/sftp-server                     # the same, in the build container

Package: `sftp-server` (instance `sftpsrv`), category `network`, set `base`,
licence `SSH-OpenSSH`: OpenSSH's `LICENCE` is in `/opt/amix/doc/sftp-server/`,
with `COMPAT-NOTICES` for the three calls the build adds. It depends on
`amix-base`. One man page, `sftp-server(8)`. Built with GCC 14
(`-m68020-60 -mno-strict-align -O2`); the program is 70959+2584+3428 bytes
(text+data+bss) and runs without an FPU.

## Version: 10.6p2

The current OpenSSH portable release, from cdn.openbsd.org, pinned by sha256; its
signature checks against Damien Miller's release key (7168 B983 815A 5EEF 59A4
ADFD 2A3F 414E 7360 60BA). sftp-server is the program alone: no other OpenSSH
program is built or installed, and no SFTP client.

## Porting

- **What is built.** `make sftp-server` and nothing else. Of `libssh.a`, only
  the 16 objects sftp-server links (`sshbuf`, `log`, `misc`, `match`, `xmalloc`
  and a few more; `SFTP_LIBSSH` in `build.sh`); the rest of it is the key
  exchange, the ciphers and the channels of ssh and sshd, which a program with
  no network of its own does not reach. The same for `openbsd-compat`: the 25
  members sftp-server links (`SFTP_OPENBSD`, `SFTP_COMPAT`). The lists go into
  the generated Makefiles before their first rule, and a build that cannot
  place them stops.
- **Without OpenSSL, zlib, PAM, Kerberos, libedit and the toolchain hardening
  flags.** sftp-server uses no cryptography (the SSH server encrypts the
  session); `--without-hardening` because the build's own flags are the ones
  used (below), and the gates check those.
- **The build's flags everywhere.** The top Makefile compiles with make's
  `CFLAGS`, but `openbsd-compat` used configure's `CFLAGS_NOPIE` and `-fPIC`,
  which carry the configure-only `-Wno-error` flags and not the declarations
  of `AMIX_GCC14_DECLS`. Both Makefiles take make's `CFLAGS` instead, so every
  one of the 45 compile lines is under the gates (no implicit declaration, no
  `-Wno-error`, `-mno-strict-align` last).
- **Functions Amix's libc lacks.** Three come from the shared COMPAT set:
  `vasprintf` (misc.c's `xvasprintf`), `ftruncate` and `getpagesize`. The
  others are OpenSSH's own `openbsd-compat`, which upstream ships for every
  system: `strlcpy`, `strlcat`, `strsep`, `strmode`, `vis`/`strnvis`,
  `reallocarray`, `recallocarray`, `freezero`, `explicit_bzero`, `bzero`,
  `fmt_scaled`, `user_from_uid`, `group_from_gid`, `utimes`, `utimensat`,
  `fchmodat`, `fchownat`, `mbtowc`, and `getopt` with `optreset` (as
  `BSDgetopt`). COMPAT has none of those. Its `asprintf`, `inet_aton` and
  `strtoll` were in the first build and left with the unreached code.
- **Libraries.** `-lsocket -lnsl -lgen` and libc. `-lresolv` is dropped: it is
  for ssh's DNS host keys, and its `strcasecmp` clashes with libc's.
  configure's `-lucb` went when COMPAT's `getpagesize` came in.
- **Unreached code is not linked.** Each function in a section of its own and
  `--gc-sections`: misc.c's time and bandwidth helpers, which sftp-server never
  calls, went, and with them every FPU instruction (115 before, from them and
  libgcc's double conversions) and about 50 KB of text. `post_build` refuses a binary
  with an FPU instruction, so a 68030 without an FPU runs it.
- **64-bit printf.** File sizes and offsets are printed with `%llu`/`%lld`. All
  such strings go through libamixc99's `snprintf`/`vsnprintf`, which the binary
  defines (log.c's `do_log`, `ls_file`, `fmt_scaled`); libc's `fprintf` prints
  only the usage and lines with `%s`, `%d` and `%lu`, and `syslog` gets the
  formatted text as `%.500s` (`AMIX_LL_PRINTF_REVIEWED`).
- **Configure seeds.** `readv` and `writev` count as declared, as they are in
  make's compiles (`AMIX_GCC14_DECLS`, with `const struct iovec *`); else
  `openbsd-compat.h` declares them again without the `const`.
- **The patches** (`patches/`, each with its reason):
  - 01: `SSIZE_MAX`, which Amix's `<limits.h>` lacks, as `INT_MAX`
    (`ssize_t` is `int`).
  - 02: `bzero` a function. COMPAT's `<strings.h>` makes it a macro over
    `memset`, so configure found it declared but not defined, and
    `explicit_bzero.c` takes its address.
  - 03: `sshbuf_get_u32()` stores a `uint32_t` (`unsigned long` here), and
    three callers passed a `u_int *`: GCC 14 refuses the pointer.
  - 04: `read` passed to `atomicio()` with the type it wants: Amix declares
    `int read(int, void *, unsigned)`.
- **Files over 2 GB** do not exist on this system: `off_t` is 32 bits.

## Not here

- **The SFTP client** (`sftp`) and every other OpenSSH program: dropbear is the
  SSH server and client here.
- **A configuration file.** dropbear runs `/opt/amix/libexec/sftp-server`
  without options; `sftp-server(8)` gives them for a hand-written wrapper.

## Tests

- `tests/smoke.sh`, on the box as root: the program, `pkgchk`, `-Q requests`,
  `-h`, and an empty session.
- `tests/host.sh run`, on the bench host: OpenSSH's `scp` without `-O` both
  ways, `scp -O` beside it, a 9 MiB file both ways, and an `sftp` batch (`ls`,
  `put`, `get`, `rename`, `mkdir`, `rmdir`, `rm`), each file compared by
  `sum -r` on both ends or byte for byte.

## Acceptance

**Emulator, 2026-12-13, 10.6p2-1: PASS.** `sftpsrv-10.6p2-1.pkg`, 111616
bytes, md5 `2d281c6f41ed932d171bffbeb0689b7a`, sha256 `a979df22…c1ea` (four
rolls identical, the last on 2026-12-13). Kernel: the released kern30m -78
(68030), a 1.1 install with dropbear 2026.94-11, on A4000 + Z3660 (68030)
under the emulator; OpenSSH's `scp` and `sftp` on the host:

- **Before:** plain `scp` to the box ended "sh:
  /opt/amix/libexec/sftp-server: not found", rc 255.
- **`apkg install dropbear`** on a system with neither package (both
  removed first) installed `sftp-server` 10.6p2-1, then dropbear 2026.94-12,
  rc 0; `pkgchk` clean for both. Run twice, on two rows.
- **`apkg upgrade`** from dropbear 2026.94-11 upgraded dropbear and did not
  pull in `sftp-server` (apkg adds no dependency on an upgrade); dropbear's
  install script said so, and `apkg install sftp-server` then installed it,
  rc 0.
- **`tests/smoke.sh`:** 6 ok, no FAIL. **`tests/host.sh run`:** 14 ok, no
  FAIL, on each of three installs: `scp` without `-O` both ways (200 kB, `sum
  -r` equal on both ends), `scp -O` beside it, 9 MiB both ways (20–33 s each
  way), and the `sftp` batch (`ls`, `put` and `get` of 200 kB and 9 MiB with
  the same bytes back, `rename`, `mkdir`, `rmdir`, `rm`).
- **dropbear's own `tests/host.sh`** with this package installed: 24 ok, no
  FAIL, its plain `scp` (SFTP) row both ways included.
- **Both ways a dependency** (this package depending on dropbear as well):
  `apkg install dropbear` and `apkg install sftp-server` were each refused,
  "dependency cycle", exit 5, nothing installed. So only dropbear depends on
  this package.

Not tested: real hardware, a 68040 or 68060 kernel, files over 2 GB.
