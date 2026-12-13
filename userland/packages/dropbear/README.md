# dropbear — Dropbear SSH 2026.94 for Amix

An SSH server and client for Amix 1.1. It is one binary,
`/opt/amix/sbin/dropbear`, which runs as the name it is called by:

- `dropbear`, the server;
- `dbclient`, the client, also installed as `ssh`;
- `dropbearkey`, which makes keys;
- `scp`.

A boot script, `/etc/init.d/dropbear`, starts the server and makes its host
key at the first start. There are man pages for `dropbear(8)`, `dbclient(1)`
(with `ssh(1)` as an alias), `dropbearkey(1)` and `scp(1)`. The stock system
has no SSH.

    sh build/pkg/pkgbuild.sh userland/packages/dropbear      # build + roll (host)
    sh build/dist.sh recipes/dropbear                        # the same, in the build container

Package: `dropbear`, category `network`, set `base` (on every install), MIT. The other licences of
its parts (libtomcrypt and libtommath, public domain; the OpenSSH- and PuTTY-derived
files, BSD/MIT) are in `/opt/amix/doc/dropbear/LICENSE`. It depends on
`amix-base` for `rc.subr`, and on `sftp-server` (since 2026.94-12), which
serves SFTP for OpenSSH's `scp` and `sftp`. At run time it needs `/dev/urandom`, the 1.1 random
module. Built with GCC 14 (`-m68020-60 -mno-strict-align -O2`).

## Version: 2026.94

2026.94 is the current release. Upstream keeps a C89 CI job and a small-code
build, and the release has the algorithms a 2026 server expects:
curve25519, ML-KEM, ed25519 and chacha20-poly1305.

Source: `https://matt.ucc.asn.au/dropbear/releases/dropbear-2026.94.tar.bz2`,
sha256 `e098034a…c41a6b1ae81`, with our copy in amigaux/amix-distfiles
(release `dropbear-2026.94`). The upstream `.asc` is a good signature from the
Dropbear release key `F734 7EF2 EE2E 07A2 6762 8CA9 4493 1494 F29C 6773`.

## Algorithms: lightest by default, never weak

The machines are 68030 to 68060 at 25 to 80 MHz, with no crypto hardware and
16 to 128 MB. Every algorithm the build does not offer is compiled out
(`localoptions.h`), so the binary carries no code that is never used. What is
offered was chosen by measuring each candidate on the box (below):

| Kind | Offered, in order | Out |
|---|---|---|
| key exchange | mlkem768x25519-sha256, curve25519-sha256 (and its @libssh.org name) | diffie-hellman-group14/16 (2048/4096-bit modexp), ecdh-sha2-nistp*, sntrup761x25519 |
| host key, server | ssh-ed25519; rsa-sha2-256 only with an RSA host key (off unless asked for) | ecdsa, ssh-dss, ssh-rsa (SHA-1) |
| host key, client | rsa-sha2-256, then ssh-ed25519 (`patches/03`) | the same |
| user key | ssh-ed25519, rsa-sha2-256 | ecdsa, sk-* (FIDO), ssh-dss, ssh-rsa (SHA-1) |
| cipher | chacha20-poly1305@openssh.com, aes128-ctr | aes256-ctr, aes-gcm, every CBC mode, 3des, none |
| MAC | hmac-sha2-256 (with aes128-ctr) | hmac-sha2-512, hmac-sha1, hmac-sha1-96 |
| compression | none | zlib |

Why this order, from the table below:

- **Key exchange.** Two X25519 operations are the whole cost of
  curve25519-sha256 for each side. ML-KEM-768 adds about 0.1 s to the server
  (one encapsulation) and 0.25 s to the client (key generation and
  decapsulation), 3 to 8 per cent. So the post-quantum hybrid
  mlkem768x25519-sha256 stays first, as upstream has it. It costs about 43 KB
  of the binary. With it, a session recorded today cannot be decrypted later
  by a quantum computer, and OpenSSH 10.1 and later warn about a session
  without it. Diffie-Hellman group14 costs 23 times curve25519 (two 2048-bit
  exponentiations, over a minute on the emulated 68030); the NIST P-256 ECDH
  costs twice curve25519; the client's sntrup761 key generation alone costs
  more than curve25519. All three are compiled out.
- **The server's host key.** The server signs once per connection: 3.2 s for
  ed25519 against 38 s for RSA-2048 and 130 s for RSA-3072 (Dropbear's RSA
  signature does no CRT). So the boot script makes only an ed25519 key. An
  RSA key, for a client without ed25519 (OpenSSH before 6.5, 2014), comes
  only with `dropbear_rsa=yes`.
- **The client's host key.** The client verifies once per connection, and
  verifying is the other way round. rsa-sha2-256 (e = 65537) takes
  0.4–0.9 s; this ed25519 (TweetNaCl's, which does two full scalar
  multiplications) takes 6–11 s. The client's order picks the algorithm, so
  `dbclient` asks a server for its RSA key first (`patches/03`) and uses
  ed25519 when the server has nothing else. Both are secure; RSA-2048 is
  NIST's 112-bit level, allowed through 2030.
- **User keys** follow the same arithmetic. On the box as a server, an
  ed25519 user key costs 8 s to verify and an RSA-3072 one under 1 s. On
  the box as a client, an ed25519 key costs 3 s to sign with and an RSA key
  38 s (2048 bits) to 130 s (3072). So: an ed25519 key for logging in *from* the box, and an RSA
  key is the faster one for logging in *to* it. Both work.
- **Cipher.** chacha20-poly1305 and aes128-ctr with hmac-sha2-256 move bulk
  data at the same rate. For the small packets of an interactive session
  chacha20-poly1305 is twice as fast (one primitive and a cheap MAC, against
  AES plus two SHA-256 compressions per packet). It comes first, with
  aes128-ctr as the fallback for peers without it. hmac-sha2-512 halves the
  rate, AES-GCM (libtomcrypt's table-free GHASH) runs at a tenth of it, and
  aes256-ctr adds cost for no gain at this level. All are compiled out.

### The measurements

`tests/bench/dbbench.c` times each primitive in CPU time (`times(2)`, 60 Hz).
It is built by `tests/bench/build.sh` from Dropbear's own `curve25519.c`,
`mlkem768.c`, `sntrup761.c` and `dh_groups.c` and its bundled libtomcrypt and
libtommath, with a fixed random stream, so it needs no `/dev/urandom`. It ran on two emulated rows, both Amix 1.1:

- **68030** with a 68882 (kernel 68030-261027-20);
- **68LC060** with no FPU (kernel 68060-261028-61).

Both are the Amiberry interpreter at `cpu_speed=max`, not cycle-exact, so the
figures are **relative only**. Compare algorithms on one row, and compare the
two rows only as ratios. A real machine's numbers will come from the metal
boxes. The shipped build is `DROPBEAR_SMALL_CODE` (the "small" columns); the
"fast" columns are the unrolled build.

Time per operation, ms (emulated):

| Operation | 030 small | 030 fast | LC060 small | LC060 fast |
|---|---:|---:|---:|---:|
| X25519 (one scalar multiplication) | 1521 | 1750 | 1458 | 1567 |
| ML-KEM-768 key generation | 111 | 110 | 114 | 94 |
| ML-KEM-768 encapsulation | 104 | 126 | 115 | 103 |
| ML-KEM-768 decapsulation | 131 | 192 | 135 | 105 |
| sntrup761 key generation | 4700 | 4283 | 3950 | 3892 |
| sntrup761 encapsulation | 155 | 134 | 125 | 128 |
| sntrup761 decapsulation | 296 | 258 | 312 | 267 |
| DH group14, one 2048-bit exponentiation | 38467 | 33100 | 31717 | 33567 |
| ECDH P-256 key generation | 3467 | 3833 | 2883 | 2775 |
| ECDH P-256 shared secret | 3217 | 3767 | 2650 | 2444 |
| Ed25519 key generation | 3225 | 3258 | 3317 | 3442 |
| Ed25519 sign | 3242 | 3925 | 3167 | 2658 |
| Ed25519 verify | 8133 | 10667 | 7950 | 5717 |
| RSA-2048 sign (as Dropbear: no CRT) | 38517 | 45383 | 34517 | 70900 |
| RSA-2048 verify | 525 | 410 | 429 | 471 |
| RSA-3072 sign | 130067 | 108900 | 119067 | 106650 |
| RSA-3072 verify | 848 | 869 | 906 | 755 |

One SSH packet's cipher and MAC, KB/s (emulated), for full 16 KB packets and
for 64-byte (keystroke-sized) ones:

| Cipher + MAC | 030 16 KB | 030 64 B | LC060 16 KB | LC060 64 B |
|---|---:|---:|---:|---:|
| chacha20-poly1305@openssh.com | 230 | 142 | 247 | 153 |
| aes128-ctr + hmac-sha2-256 | 226 | 72 | 250 | 75 |
| aes256-ctr + hmac-sha2-256 | 230 | 69 | 237 | 70 |
| aes128-ctr + hmac-sha2-512 | 106 | 15 | 124 | 19 |
| aes128-gcm | 24 | 16 | 23 | 16 |

What one connection costs each side, from the rows above (030 small, emulated
s):

| | key exchange | host key | total |
|---|---:|---:|---:|
| server, mlkem768x25519 + ed25519 | 3.0 + 0.1 | sign 3.2 | 6.4 |
| server, curve25519 + ed25519 | 3.0 | sign 3.2 | 6.3 |
| server, DH group14 + RSA-2048 | 77 | sign 38.5 | 115 |
| client, mlkem768x25519, RSA host key | 3.0 + 0.24 | verify 0.5–0.85 | 3.8–4.1 |
| client, mlkem768x25519, ed25519 host key | 3.0 + 0.24 | verify 8.1 | 11.4 |

Then add the user's authentication: a password costs one DES crypt, and a key
costs what the user-key bullet above says. The end-to-end handshake times
measured from the host are under Acceptance.

These tables were measured before patches 06 and 07. Those patches make
X25519 and every Ed25519 operation about three times faster and Poly1305
about 1.8 times; the rest is unchanged. Before and after, the same build
options, on the two 1.1 rows of the acceptance below (emulated ms, the mean
of the two rows; one run each, Poly1305 alone from a separate one, and the
unchanged primitives in the same run moved by up to a fifth either way,
which is the noise):

| Operation | before | after |
|---|---:|---:|
| X25519 (one scalar multiplication) | 1379 | 477 |
| Ed25519 key generation | 2500 | 870 |
| Ed25519 sign | 2668 | 920 |
| Ed25519 verify | 5634 | 1797 |
| Poly1305 alone, 16 KB (KB/s) | 619 | 1082 |
| chacha20-poly1305@openssh.com, 16 KB packets (KB/s) | 271 | 387 |

Every output on fixed inputs (the `DIGEST` lines: X25519, Ed25519, the
packet ciphers and the rest) is byte for byte the same before and after, and
the X25519, Ed25519 and Poly1305 test vectors pass on both rows (Acceptance).
A connection's server side (two X25519 multiplications and one Ed25519
signature) now costs about 1.9 s instead of about 5.4 s. On the hardware the
key exchange went from about 5.3 s to 1.5–1.9 s (Acceptance, the 2026-11-04
hardware row).

`DROPBEAR_SMALL_CODE`: the unrolled build is 17 KB larger and measures no
faster here. The interpreter models no instruction cache, and that cache is
what decides the question on a 68030 (256-byte I-cache) and a 68060 (8 KB).
So the shipped build keeps upstream's small code until the metal boxes say
otherwise.

## Porting

### Build (`build.sh`)

- **One multi-call binary** (`MULTI=1`, `PROGRAMS="dropbear dbclient dropbearkey scp"`).
  The four programs share libtomcrypt, libtommath and the protocol code, so
  one stripped binary of 285 KB (277 KB text, 4 KB data, 9 KB bss) is smaller
  than four; the other names are hard links.
  `dropbearconvert` (OpenSSH key import) is not built.
- **libtomcrypt and libtommath are bundled and linked in statically**
  (`--enable-bundled-libtom`). No other program on the box uses them, so a
  shared library would only add a second file and the runtime linker's work.
  libc, libsocket and libnsl are the system's shared ones.
- **Off:** `--disable-harden` (its `-pie` and RELRO do not exist on this
  system), `--disable-zlib`, `--disable-pam`, `--disable-lastlog`,
  `--disable-largefile`.
- **`localoptions.h`** sets the algorithms and the paths
  (`/etc/dropbear/host_ed25519`, `host_rsa`, `dropbear.pid`; every name within
  the 14 bytes an s5 file system keeps), and leaves out X11, agent and
  Unix-socket forwarding, PAM and the askpass helper. Upstream's
  `DROPBEAR_SMALL_CODE` stays on (see the measurements).
- **`DROPBEAR_SVR_DROP_PRIVS 0`.** Since 2026.89 the server drops to the user
  right after authentication. It keeps a saved utmp group so it can still
  write the login records (`setresgid(-1, -1, utmp)`). SVR4.0 can't set a
  saved group ID by itself, and its libc writes `utmpx` only for root (there
  is no `utmp_update` helper). So the server switches user when it starts
  the session's shell or command, as Dropbear did before 2026.89. The
  session's pty, `utmpx` and `wtmpx` records are written as root, and `who`
  shows the session.
- **`port/amix-compat.h`, `port/amix-compat.c`** (put ahead of every source
  with `-include`, and linked in), for what SVR4.0 spells differently or
  lacks:
  - `struct timespec` is SVR4's `struct timestruc` (same members), and
    `suseconds_t` is `long`;
  - `nanosleep` uses `poll(2)` (at 60 Hz a sleep rounds up to a tick);
  - `vasprintf` uses the toolchain's C99 `vsnprintf`;
  - `utimes` uses `utime(2)`, so file times are whole seconds;
  - `inet_aton` uses `inet_addr`. Dropbear's bundled `getaddrinfo` parses a
    dotted quad with it before trying `gethostbyname`, which on this system
    reads `/etc/hosts` only;
  - `fnmatch` uses libgen's `gmatch(3G)` (`port/include/fnmatch.h`; scp passes
    no flags);
  - `grantpt`, `unlockpt` and `ptsname` are declared (libc has them, no
    header declares them);
  - `SHUT_RD/WR/RDWR` are 0/1/2, and `IOV_MAX` is 16;
  - `O_NOFOLLOW` is 0. Dropbear passes it only next to `O_CREAT|O_EXCL`,
    which already refuses any existing name, symbolic links included
    (`tests/smoke.sh` checks this on the box).
- **`USE_DEV_PTMX`.** configure looks for `/dev/ptmx` only when it is not
  cross-compiling, so `build.sh` defines it after configure. The server
  takes a session's pty from `/dev/ptmx`, and the session's child pushes
  `ptem`, `ldterm` and `ttcompat` (`patches/05`). Without it, it tries BSD
  `/dev/ptyXX` names and no session gets a pty.
- **pwgr:** `build/pkg/common/amix-pwgr.c` is linked in, so the binary
  defines `getpwnam/getpwuid/getgrnam/getgrgid` itself. This avoids the
  stock shared libc's first-call `getpwnam` crash. `getspnam` is libc's static member (`/etc/shadow`), and `crypt` is the
  system's DES crypt from `/usr/lib/libcrypt.a` (Dropbear links `-lcrypt`).
- **`-fno-jump-tables` for `cli-runopts.c` and `svr-chansession.c`.** Two of
  their switches compile into dispatch shapes the 68060 gate's table scanner
  cannot size yet. Both are cold paths (option parsing, pty modes).
- **libtommath's include path** is appended to the driver's make `CFLAGS`
  (`override` in its Makefile); the driver's `CFLAGS` would replace it.

### Patches

| Patch | Why |
|---|---|
| `01-atomicio-read.patch` | Amix declares `read(int, void *, unsigned)`, and GCC 14's `size_t` is `unsigned long`: the same width but a different type, so `atomicio(read, …)` is an error. `amix_read` (`port/amix-compat.h`) is `read` cast to the type `atomicio` takes. |
| `02-scp-bwlimit-integer.patch` | `scp -l` parsed with `strtod` and computed in `double`, the only floating point in the program. On a 68LC040/68LC060 every FP instruction traps to the kernel's emulator. The limit is now a whole number of Kbit/s, computed in integers, and the binary carries no FPU instruction at all (checked with objdump). |
| `03-client-prefers-rsa-hostkey.patch` | The client asks for an RSA host key before an ed25519 one: verifying rsa-sha2-256 costs about a fifth of an ed25519 verify here, a tenth before patch 06 (the measurements). |
| `04-connect-ndelay.patch` | On this system a TCP `connect()` under `O_NONBLOCK` fails with `EAGAIN`, and the socket is writable with `SO_ERROR` 0 at once, even when the connection is refused. Dropbear took the `EAGAIN` for a failure, so `dbclient` reached no other machine ("Connect failed: No more processes"). Under `O_NDELAY` the connect is `EINPROGRESS`, then writable once connected, so the patch connects under `O_NDELAY` and goes to `O_NONBLOCK` once connected. A refused connection fails the `SO_ERROR` query with `EPIPE`, which is now the message instead of "unexpected failure". |
| `05-svr4-pty-child.patch` | Upstream pushes `ptem`, `ldterm` and `ttcompat` in the connection process, which is a session leader with no controlling tty. On SVR4, pushing `ldterm` there makes the pty that process's controlling tty, so the session's child, after its own `setsid()`, could never get it: `/dev/tty` failed with `ENXIO`, so there was no job control and ^C didn't reach the foreground job. The child now pushes the modules after `setsid()`, as SVR4's `telnetd` does. The master has no line discipline, so `tcgetattr` on it fails: the pty request's window size and the client's terminal modes are kept and set on the slave by the child once the modules are pushed. Before, every session had `ldterm`'s defaults, where `intr` is DEL, the key a modern terminal's Backspace sends. |
| `06-curve25519-mulsw.patch` | Dropbear's curve25519 and ed25519 code (TweetNaCl) keeps a field element as sixteen 64-bit limbs and multiplies them as 64×64 products. `-m68020-60` never emits the 64-bit `MULU.L`/`MULS.L` the 68060 lacks, so GCC makes each product a call to libgcc's `__muldi3` (four `MULU.W` and two `MULS.L` plus the call): 256 calls per field multiply. The multiply and square now carry each operand into sixteen signed 16-bit limbs and sum `MULS.W` products in 64 bits by add/addx, and the reduction by 38 is shifts and adds. The same values mod p, the same output bytes, constant time. |
| `07-poly1305-muluw.patch` | libtomcrypt's Poly1305 makes 25 32×32→64 products per 16-byte block, the same `__muldi3` calls. They are now 16×16→32 `MULU.W` products of the operands' halves: with the limbs under 2^27 and r and 5r under 2^29, only the low halves' sum needs 64 bits. The same tags, constant time. |
| `08-pty-fallback.patch` | When no pty can be had, the shell or command runs without one, as with OpenSSH's sshd, instead of failing the shell request and closing the connection. `pty_allocate` closes the master on every failure path (a failed `grantpt` or `unlockpt` left it open, holding a pty for the connection's life) and no longer copies a NULL `ptsname`. SVR4's `grantpt` forks and execs `/usr/lib/pt_chmod`; when the exec fails, its child returns from `grantpt` as a second server process on the same connection, and now logs why and exits at once. When `pt_chmod` runs and fails, `grantpt` leaves `errno` as it was, so that failure is logged by name. |
| `09-user-licence.patch` | The session child takes the user licence the kernel counts login sessions against, as stock `login` does: as root, after `initgroups` and before `setuid`, `sysm68k(_m68k_LIMUSER, EUA_ADD_USER)` (`EUA_UUCP` for a `uucico` shell). Without it the kernel killed a user other than root at the first fork in a session with a pty ("Un-licensed user attempted to fork"). The child of a session without a pty first becomes the leader of its own session, as under OpenSSH's sshd, so the licence is its own and goes back when it exits. Errors as in `login`: at the limit a user other than root is refused with `login`'s message; `EINVAL` is ignored. |
| `10-grantpt-sigchld.patch` | SVR4's `grantpt` forks `/usr/lib/pt_chmod` and waits for it with `waitpid`. The session's `SIGCHLD` handler is installed without `SA_RESTART`, so when `pt_chmod` was still running as the wait began, its exit interrupted the wait: `grantpt` failed with `EINTR` and the session had no pty ("grantpt: Interrupted system call"). `pt_chmod` is slow when it has to be read from the disk, as after the large reads of a package upgrade. `SIGCHLD` is now held while `grantpt` runs and is delivered after it returns. OpenSSH's `openpty` sets it to the default there instead, which would lose a session's exit in the meantime. |
| `11-pty-close-flush.patch` | A pty session reads and writes one fd, the pty master. When the child had exited, upstream closed the channel's write side, and for that fd this is `close()`: the read side went with it, even when the flushing step just before had kept it open because output was waiting. When the child's exit interrupted `select` before the server had read the output, the session sent the exit status and none of the output: on a 68030 about one short command in four run on a pty (`ssh -t host command`) ended with no output. The write side of a fd that is also the read side now waits for the flushing step, which closes both once nothing more is to be read. |
| `12-client-stdin-select.patch` | `select()` fails with `ENODEV` on a descriptor that is neither a file nor a STREAMS device, such as `/dev/null` or `/dev/zero`. `dbclient host cmd < /dev/null`, and `dbclient -B`, ended with "Error in select" before the command ran. When the channel is set up, such a stdin is replaced by an empty pipe, which reads as end of file at once (from `/dev/zero` too). stdout and stderr need nothing: the channel writes to them before it waits on them, and these devices take every write at once, so `> /dev/null` already worked. |

### 68LC060 and 68030: the 64-bit arithmetic

curve25519 and ed25519 (TweetNaCl-derived, `curve25519.c`), Poly1305 and ML-KEM
compute with 64-bit integers. GCC 14 with `-m68020-60` never emits the 64-bit
`MUL.L`/`DIV.L` forms a 68060 lacks; a 64-bit product goes through libgcc's
`__muldi3`, which uses 16- and 32-bit multiplies and costs a call each time.
The field arithmetic of curve25519 and ed25519 and the Poly1305 block are the
hot ones, so patches 06 and 07 build them from 16x16->32 multiplies
(`MULS.W`/`MULU.W`) and add/addx instead; ML-KEM, ed25519's reduction mod the
group order and libtommath still call `__muldi3`, off the hot paths. The 68060
gate proves the shipped binary has no 64-bit form. None of this is floating
point, and the binary has no FPU instruction at all, so the FPU-less 68LC060
runs it without the kernel's emulator. The known-answer tests (RFC 7748
X25519, RFC 8032 Ed25519, RFC 4231 HMAC-SHA-256, libtomcrypt's ChaCha20,
Poly1305, AES and SHA-2 vectors) pass on both rows, and every other
primitive's output on fixed inputs matches the build host's byte for byte
(`dbbench`, below). That includes ML-KEM, sntrup761, RSA, ECDH and DH, which
covers the big-endian and 32-bit word paths.

### Install

- **Host keys are made at the first start, never shipped.** The boot script
  runs `dropbearkey -t ed25519` from `/dev/urandom` when
  `/etc/dropbear/host_ed25519` is missing. With `dropbear_rsa=yes` in
  `/etc/rc.conf` it also makes a 3072-bit RSA key and passes it with `-r`.
  The server starts as soon as the ed25519 key exists: at once, or at the
  first start in the background (`rc_bg`) a few seconds later, so the boot
  goes on. The RSA key comes after that, in the same background run at
  `nice -10`, with the server already answering. It takes over 12 minutes of
  CPU on a 68060 (12:32 measured on an A4000) and hours on a 68030. When it's
  ready, the server is restarted with both keys. The run is bounded by
  `dropbear_keytime=` (default 86400 s): the old 900 s bound killed the RSA
  run on every boot before its key was renamed, so the server never started.
  The run's shell and `dropbearkey` are in `/etc/dropbear/keygen.pid`, so
  `stop` ends them at any stage, and a start after a run that died ends its
  leftover `dropbearkey` first. The run ignores the hangup signal, so a start
  by hand survives the end of the login that ran it. Each key is written as `new_<type>` and
  renamed when complete, so a stopped run leaves no half key and the next
  start begins that key again. The keys are no object of the
  package, so no two machines share one, an update never replaces one, and
  `pkgrm` leaves them (and so `/etc/dropbear`).
- **An upgrade restarts a running server.** This system has no re-exec
  (upstream's is Linux-only), so a server keeps running the binary it
  started with. Since 2026.94-9 the package's one install script,
  `postinstall`, stops and starts a server that is running, so the next
  connection gets the new binary; it says so in the install's output.
  It also says when `/opt/amix/libexec/sftp-server` is missing, with the
  command that installs it: `apkg upgrade` pulls in no dependency a new
  version adds, so an upgrade from 2026.94-11 or earlier leaves SFTP out
  until `apkg install sftp-server`. `scp -O` works meanwhile. A fresh
  `apkg install dropbear` installs `sftp-server` first and prints nothing
  about it.
  Open sessions are processes of their own and stay, the one running the
  upgrade too. A server that is not running, or that `dropbear=no` switches
  off, is left as it is. A restart that fails is said (start it by hand;
  `/var/adm/rc.log` says why), and the install still succeeds. A client that
  shares one connection among its sessions (OpenSSH's `ControlMaster`) keeps
  reaching the old server's session until that connection closes
  (`ssh -O exit box`).
- **No conffile.** Dropbear has no configuration file. Its settings are
  `dropbear=`, `dropbear_port=`, `dropbear_rsa=`, `dropbear_flags=` and
  `dropbear_keytime=` in `/etc/rc.conf`, which the installer writes and no
  package owns, so an upgrade never touches them; `dropbear=no` switches the
  server off. Each is documented in `dropbear(8)`, BOOT SCRIPT.
- **A remote command's PATH** (`ssh box command`, and the `scp` or `rsync` an
  `ssh` starts) is the order a login gets: stock `/etc/profile`'s
  directories, `/usr/amix/bin` before `/usr/bin` (amix-base's `profile.d`),
  `/opt/amix/bin` last (the first boot's `opt-amix.sh`). No login shell runs
  for such a command, so `localoptions.h` holds the list; `$HOME/bin` and the
  current directory are left out. So `tar`, `grep`, `make` and `ls` are the
  stock ones, `man` is the wrapper that knows the packages' pages, `cc` is
  found, and `rsync` and `scp`, which stock lacks, still come from
  `/opt/amix/bin`. Until 2026.94-6 the list was
  `/opt/amix/bin:/usr/bin:/usr/ucb` (root: `…:/usr/sbin:/usr/bin:/sbin:/etc`),
  which put the packages' GNU tools first. An interactive login is unchanged:
  its shell sets PATH from `/etc/profile`. The list is built into the
  binary; until 2026.94-9 a server that was already running kept the old
  list after an upgrade until it was restarted.
- **A login shell must be listed in `/etc/shells`.** A user whose shell
  (the last field of `/etc/passwd`; empty means `/bin/sh`) is not in the list
  is refused whatever the password or key: the client says "Permission
  denied", `/var/log/security` "User '…' has invalid shell, rejected". The
  stock system ships the list (`/etc/shells`, a link to `/etc/inet/shells`:
  `sh`, `ksh`, `csh` and `jsh` in `/bin`, `/usr/bin`, and `sh`, `jsh` in
  `/sbin`). Without the file the server takes only `/bin/sh` and `/bin/csh`.
  A shell built or installed by hand is added as a line of its own, as root:
  `echo /usr/local/bin/bash >> /etc/inet/shells`.
- **A login with no pty.** The system has 32 ptys. When the server cannot
  give a session one, the client says "PTY allocation request failed" and
  the shell or command runs without one (no job control, no line editing),
  as with `ssh -T`. OpenSSH's client goes on only when it asked for the pty
  itself: with `ssh -t` it closes the session instead. Until 2026.94-7 the
  shell request failed too and the connection closed. `/var/log/security`
  (facility `auth`) names the cause before "No pty: the session runs
  without one":
  - `pty_allocate: /dev/ptmx: No such device`: all 32 ptys are in use
    (`who` lists the sessions holding them);
  - `pty_allocate: /dev/ptmx: No such file or directory`: `/dev/ptmx` is
    gone;
  - `grantpt: /usr/lib/pt_chmod: No such file or directory`, then
    `grantpt: /usr/lib/pt_chmod failed`: `/usr/lib/pt_chmod` is gone;
  - `grantpt: /usr/lib/pt_chmod failed` alone: `pt_chmod` could not set
    the pty up, which means the `/dev/pts` nodes are gone;
  - `grantpt: Interrupted system call`: until 2026.94-8, a race (patch 10),
    most often on a 68030 right after a package upgrade; fixed in 2026.94-9.

  amix-base's `devnodes` makes a missing `/dev/ptmx` or `/dev/pts/N` again
  from its package record: as root, `sh /etc/init.d/devnodes start`.
- **Users other than root.** Amix counts login sessions against a user
  licence. The kernel kills a process that forks while it has a controlling
  terminal and holds no licence, unless it runs as root, and says
  "NOTICE: Un-licensed user attempted to fork, uid = N, pid = N
  (terminated)" on the console. Stock `login` takes a licence as root just
  before it changes to the user, and since 2026.94-9 the server does the same
  for every session: a shell with or without a pty, a command, `scp`. The
  licence passes to the session's processes, and the kernel gives it back when
  the session's shell or command exits. The limit is in the kernel's version
  record: the 1.1 kernels' is 2147483647 ("Unlimited" in `uname -a`), so the
  count only counts. A kernel with a limit would refuse the session past it,
  for every user but root, with `login`'s "This system is licensed for only
  N users". Until 2026.94-8 a user other than root got a
  shell on a pty that the kernel killed at its first fork; `ssh -T`, a
  command and `scp` (no pty, no controlling terminal) worked.
- **Root logins** are allowed by password and by key, as on the console; an
  empty password is refused. `dropbear_flags=-w` refuses root, `-g` allows root
  by key only. The server does not read `/etc/default/login` (`CONSOLE=`).
- **The boot script** follows amix-base's `rc.subr(1M)` convention:
  - `/etc/init.d/dropbear` is the file, linked as `rc2.d/S76dropbear` (after
    the network, S69) and as `K40dropbear` in `rc0.d` and `rc1.d` (before
    syslogd's K50);
  - it is on by default: the package is in the base set, so every install has
    an SSH server unless `/etc/rc.conf` says `dropbear=no`;
  - it logs its decisions with `rc_log`;
  - it does not start the server without `/dev/urandom`;
  - the server logs through `syslog(3)` (facility `auth`).
- **inetd instead:** `dropbear(8)` gives the `inetd.conf` line. With it the
  server uses no memory between connections, and each connection pays the
  program's start.

### Not here

- **An SFTP server of its own.** SFTP is served by the `sftp-server` package
  (OpenSSH's, in `/opt/amix/libexec/sftp-server`, the path the server asks
  for), which this package depends on since 2026.94-12: OpenSSH 9.0 and later
  copy with SFTP by default, and their `scp` and `sftp` then work against this
  system. `apkg upgrade` from 2026.94-11 or earlier does not pull it in;
  `apkg install sftp-server` does, and the upgrade's output says so. On a
  system without it, use `scp -O`.
- **OpenSSH-format private keys** for `dbclient`: make keys with
  `dropbearkey` instead.

## Acceptance

**Emulator, 2026-12-13, 2026.94-12: PASS.** `dropbear-2026.94-12.pkg`,
414720 bytes, md5 `1c7837d6dc8b588413e16f33340a9142`, sha256 `e1d70b93…dffa`
(three rolls identical). Kernel: the released kern30m -78 (68030), a 1.1
install with 2026.94-11, under the emulator:

- **`apkg upgrade`** to 2026.94-12: rc 0, the running server restarted, and
  `sftp-server` was not pulled in; the install's output named
  `apkg install sftp-server`, which then installed it.
- **`apkg install dropbear`** on a system with neither package: `sftp-server`
  first, then dropbear, rc 0, and no line about `sftp-server`.
- **`tests/smoke.sh` with `tests/host.sh`:** box 25 ok, host 24 ok, no FAIL;
  OpenSSH's plain `scp` (SFTP) both ways and `scp -O` both ways.
- `sftp-server`'s own acceptance (its README) ran on the same rows.

**Emulator, 2026-12-08, 2026.94-11: PASS.** `dropbear-2026.94-11.pkg`,
414208 bytes, md5 `e24bee3fcc8961c7428b920b501261f0`, sha256 `80f881ce…ee5c`
(two rolls identical). The binary is 280586+3816+9500 bytes (text+data+bss).
Kernel: the released kern30m -78 (68030), the 1.1.4 image after its first
boot; `dbclient` to the box's own server, by password:

- **Before, on 2026.94-7:** with stdin `/dev/null` or `/dev/zero`, and
  `dbclient -B` with stdin `/dev/null`, the client ended with "Error in
  select"; a pipe or a file as stdin, and `> /dev/null`, `2> /dev/null`,
  worked.
- **After `apkg upgrade` to 2026.94-11:** every case ran its command and
  ended with rc 0: stdin `/dev/null`, `/dev/zero`, a pipe, a file;
  `> /dev/null`, `2> /dev/null`, both with stdin `/dev/null`; `-B` (the
  server's banner came back); `scp` with stdin `/dev/null`. No `dbclient`
  process left.
- **`tests/smoke.sh` with `tests/host.sh`:** box 25 ok, no FAIL; host 23 ok
  and 1 FAIL: one of the three timed OpenSSH handshakes with
  mlkem768x25519-sha256 and aes128-ctr hit the client's 120 s connect
  timeout while the host ran 16 emulators (load 30); the other two took
  about 6 s each. That path is the server's, which this version does not
  change.

**Emulator, 2026-12-08, 2026.94-10: PASS.** `dropbear-2026.94-10.pkg`,
413184 bytes, md5 `790ec18ac2430fefcb45a8f9b1b94366`, sha256 `5345f520…d833`
(two rolls identical). The binary is 280430+3816+9500 bytes (text+data+bss).
Kernel: the released kern30m -78 (68030), the 1.1.4 image after its first
boot; `apkg upgrade` to 2026.94-9, then to this package:

- **A short command on a pty** (`ssh -tt host 'echo …; tty; who | wc -l'`),
  20 times as root: on 2026.94-9, 3 of 20 ended with the exit status and no
  output; on 2026.94-10, 0 of 20, and 0 of 5 as a new user.
- **`tests/smoke.sh` with `tests/host.sh`** on 2026.94-10, the server
  stopped as a fresh install has it: box 25 ok, host 23 ok, no FAIL. No
  "Un-licensed" line.

**Emulator, 2026-12-08, 2026.94-9: PASS.** `dropbear-2026.94-9.pkg`, 412672
bytes, md5 `d57b41f4304c68d16510908e217fc01a`, sha256 `22b53da6…2b53`
(two rolls identical). The binary is 280402+3816+9500 bytes (text+data+bss;
2026.94-8: 280172+3808+9500). Kernels: the released kern30m -78 (68030) and
kern46m -57 (68060), the 1.1.4 images after their first boot, with a user
other than root added; then `apkg upgrade` from a repository that is the
public 1.1 one with this package in it (amix-base, kbootset and syslog came
with it):

- **Before, on 2026.94-7:** the user's login at a terminal ended at once
  ("Un-licensed user attempted to fork" on the console); `ssh -T`, a command
  and `scp` worked. On the 68030, after the page cache was filled with large
  reads, 3 of 3 root logins had no pty ("grantpt: Interrupted system call").
- **The upgrade** ran as root in an ssh session with a pty: the postinstall
  restarted the server, the session stayed and went on working, and the next
  logins reached the new server; nothing was done by hand, no reboot.
- **After, both kernels:** root and the user at a terminal, 5 logins each,
  each with a pty and a fork; `scp` both ways as each; a command, `ssh -T`
  and a key login as the user. Page cache filled before each login: 10 of 10
  with a pty on each kernel. No new "Un-licensed" line. With `pt_chmod` or
  `/dev/ptmx` moved away, the session ran without a pty, as in 2026.94-8.
  After a reboot the same logins, also on a cold cache.
- **The postinstall's cases** (68030): a stopped server stays stopped;
  `dropbear=no` leaves a running server alone; a restart that fails says so
  and the install succeeds; a running server is restarted.
- **`tests/smoke.sh` with `tests/host.sh`**, with their new user, on a box
  after the upgrade with the server stopped, as a fresh install has it:
  68060 box 25 ok, host 23 ok; 68030 box 25 ok, host 22 ok and 1 FAIL:
  the new user's first login (by key, on a pty) ended with no output, the
  other four forked. The same loss of a first login comes on 2026.94-7
  (the first root login after a boot); it is not from this version.

**Emulator, 2026-11-03: PASS.** `tests/smoke.sh` on the box with
`tests/host.sh` on the host (OpenSSH 10.2 client and server), on two emulated
A4000s with a Z3660 (Amiberry; the emulator's timings are not the
hardware's, and only compare with each other):

| System | Kernel | Box checks | Host checks |
|---|---|---|---|
| 1.1 A4000D disk, 68060, after first boot | kern46m 68060-261101-57, random module | 23 ok | 22 ok |
| 1.1 A4000D disk, 68030, after first boot | kern30m 68030-261101-68, random-k30 | 23 ok | 22 ok |

- **Package:** `dropbear-2026.94-3.pkg`, 404480 bytes, md5
  `32a238aa98b6fd4a98cb6c495044f3be`, sha256 `6f36cd1f…bc29`. Two rolls in
  the build container (gcc14 dcfd12d) are identical, and every gate passes.
  The binary is 286324 bytes. 2026.94-3 is 2026.94-2 (md5 `18774926…c4d379f`, the same checks and the
  timings below) with the base set and the first start in the background.
- **A fresh install** (both rows, two boots on one disk copy): installed with
  apkg's pkgadd as the installer does and not started, then rebooted. At that
  boot the script made the ed25519 key in the background and the server
  listened on `*.22` 4–5 s after S76; `/etc/dropbear` held only the key (0600)
  and the pid file. OpenSSH 10.2 logged in as root with the password. Each
  machine made its own key.
- **Test vectors on the box** (both rows), each value computed by
  pyca/cryptography and the RFC ones checked against the RFC text: X25519,
  66 pairs and RFC 7748's iterated vector after 1 and 1000 steps; Ed25519, 35
  keys with sign, verify and a tampered signature refused, RFC 8032's tests
  1–3 among them; Poly1305, 53 tags, RFC 8439's among them, each whole and
  split; ChaCha20, 25 streams in SSH's 64-bit-counter layout, RFC 8439's
  among them. All pass. On the build host, the patched code against
  upstream's: 3 million field multiplies and as many squares, 2 million
  Poly1305 tags and 200 million block sums, the same results.
- **Install:** apkg's pkgadd rc 0 and `pkgchk dropbear` rc 0 on both. On
  the 68030 disk the stock `pkgadd -n` stops with "files already installed
  … used by another package", an empty list, and changes nothing, whatever
  the admin file says. Of this package's paths, `pkgchk -l` shows one
  difference there: `/opt/amix/man/1` is registered `root bin` (amix-base),
  where this package, like the others, says `root sys`.
- **Boot script:** with no host key, it made the ed25519 key (mode 0600,
  83 bytes) and started the server in the background within 3 s on both,
  logging each step to `rc.log` and leaving no `new_*` file; `stop` ended it
  and removed the pid file.
- **Algorithms:** the server offers only the kex, ciphers, MAC and host
  keys in the table above. OpenSSH can't get DH group14, ECDH P-256,
  aes256-ctr, AES-GCM, CBC, hmac-sha1 or an ECDSA host key from it.
- **The server, from OpenSSH:** key and password logins, a wrong password
  refused. A pty session has `/dev/pts/N` as its controlling tty, `who`
  shows it, and the client's window size (33×99) and modes (`intr ^C`,
  `erase DEL`) are the session's. `scp -O` both ways. Each kex and cipher
  pair: three handshakes and 1 MiB each way, byte for byte.
- **The client, `dbclient`:** key login to OpenSSH's sshd on the host with
  both ciphers, a password login to this server, and to a closed port
  "Connect failed: Broken pipe" at once. `scp` box → host → box and
  host → box, `sum -r` matching.
- **`dropbearkey`** won't write through a symbolic link.
- **Removal:** `pkgrm` rc 0, and the contents file has no dropbear line left.
- **Timings from the host**, OpenSSH, key login, per handshake and per MiB,
  each MiB with its own connection (emulated s, the mean of the two systems,
  which were within 17% of each other; the host ran up to four other
  emulators meanwhile). Before is 2026.94-1 on 2026-11-02:

| Kex + cipher | handshake | before | 1 MiB up | before | 1 MiB down | before |
|---|---:|---:|---:|---:|---:|---:|
| mlkem768x25519 + chacha20-poly1305 | 4.1 | 7.8 | 7.6 | 11.1 | 8.2 | 11.2 |
| mlkem768x25519 + aes128-ctr | 4.4 | 7.8 | 10.3 | 11.5 | 10.5 | 11.6 |
| curve25519 + chacha20-poly1305 | 4.0 | 7.6 | 6.8 | 10.9 | 7.6 | 11.2 |
| curve25519 + aes128-ctr | 3.5 | 7.6 | 8.0 | 11.0 | 8.9 | 11.8 |

**Hardware, 2026-11-02**, 2026.94-1 (before patches 06 and 07). A4000,
68060 at 80 MHz, the 1.1 system with the
random module: installed with apkg's pkgadd, the boot script
(`sh /etc/init.d/dropbear start`) made the host key and started the server,
and password logins work. From OpenSSH on the host: the banner in 0.13 s,
key exchange about 5 s (5.4 s mlkem768x25519, 5.2 s curve25519, with
chacha20-poly1305 and an ed25519 host key), login plus one command 5.6 s.

**Hardware, 2026-11-04**, 2026.94-3 (with patches 06 and 07), the same A4000
with the 68060 at 80 MHz, on a 1.1 install that carries dropbear in its base
set, over 100 Mbit Ethernet. From OpenSSH 10.2 on the host, with an ed25519
host key and chacha20-poly1305, three logins each. The key exchange is
timed from `ssh -v`'s "KEXINIT sent" to "NEWKEYS received":

| Key exchange | key exchange, s | login plus `true`, s |
|---|---|---|
| mlkem768x25519-sha256 | 1.73, 1.61, 1.90 | 2.33, 2.17, 2.60 |
| curve25519-sha256 | 1.51, 1.53, 1.51 | 2.17, 2.22, 2.18 |

That is about three times faster than 2026.94-1's 5.4 s and 5.2 s.
`scp -O` of 4 MB moved 171–175 KB/s each way (114 and 116 KB/s with -1). On
the first boot, port 22 answered 269 s after the firmware's "Booting", with
the host key made at that start.
