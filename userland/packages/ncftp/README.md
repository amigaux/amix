# NcFTP 3.2.7 for AMIX

NcFTP installs an interactive FTP client and companion command-line transfer,
batch and bookmark utilities under `/opt/amix`. It adds these tools to the
AMIX userland without replacing stock system utilities.

## Version and source

This port uses the upstream NcFTP 3.2.7 release. The source archive is pinned
by SHA256:

- Source: https://www.ncftp.com/public_ftp/ncftp/older_versions/ncftp-3.2.7-src.tar.gz
- SHA256: `dbde0d3b4d28ba3a445621e10deaee57a6ba3ced277cc9dbce4052bcddf6cb2a`
- Licence: Clarified Artistic License (`ClArtistic`); the upstream licence text
  is installed as `/opt/amix/doc/ncftp/LICENSE.txt`.

The package installs `ncftp`, `ncftpget`, `ncftpput`, `ncftpls`,
`ncftpbatch` and `ncftpbookmarks`. `ncftpspooler` is a hard link to
`ncftpbatch`, which provides the system-wide spooler invocation.

## Patches

The patches are applied in numeric order:

1. `01-amix-socket-prototypes.patch` adds AMIX-only declarations for socket
   and resolver APIs that the target headers do not expose, and supplies
   `sys/select.h` where `fd_set` is needed.
2. `02-amix-bounded-formatting.patch` replaces unbounded `sprintf()` calls
   with `snprintf()` when writing progress, display and metadata buffers.
3. `03-amix-safe-long-long-parsing.patch` replaces AMIX uses of the broken
   `sscanf()` long-long conversion with a checked decimal parser. It covers
   FTP SIZE responses, Unix directory listings, MLST size facts and both
   `ncftpbatch -O` argument paths. It rejects invalid and overflowing values
   while retaining 64-bit `longest_int` transfer sizes and offsets.
4. `04-amix-upload-reply-before-close.patch` makes an upload read the
   server's reply before it closes the data connection (below).
5. `05-amix-data-socket-receive-buffer.patch` leaves the data socket's
   receive buffer at the system's size instead of raising it to 64 KB,
   and says in `ncftp(1)` and `ncftpget(1)` why `so-bufsize` and `-B`
   are best left unset (below).

## Uploads: the reply before the close

On Amix the stock close does not linger: closing a socket drops
whatever the other end has not yet acknowledged. NcFTP ends an upload
by shutting down its sending side and waiting for the server to close
the data connection, and only then closes it. On Amix that wait, a `select()` on the data socket, returns
at once, so the close could come before the server had the whole file.
Up to 3.2.7-1 a passive (`PASV`) upload could lose its tail while still
reporting success, and 3.2.7-1 used PORT mode by default for that
reason.

From 3.2.7-2 an upload reads the server's reply before it closes the
data connection. The server sends that reply only once it has read the
whole file, so nothing is left to drop. Downloads and failed uploads
keep upstream's order: a server that is still sending would not reply
until the data connection closed.

Passive mode is the default again, as upstream: passive first, and
PORT if the passive connection fails. `-E` on `ncftpget`, `ncftpput`
and `ncftpls`, or `set passive off` in `ncftp`, selects PORT mode.

`ncftp` writes all its settings to `~/.ncftp/prefs_v3` the first time
a user runs it. A user who ran `ncftp` 3.2.7-1 therefore has
`passive=off` there, written as that version's default, and keeps PORT
mode in `ncftp` after the upgrade; `set passive optional` in `ncftp`
restores the default. `ncftpget`, `ncftpput` and `ncftpls` do not read
that file.

## Downloads: the system's receive buffer

Upstream NcFTP raises the data socket's receive and send buffers to
64 KB before every transfer. On Amix the receive buffer sets the TCP
window the system offers, and a 64 KB window lets the server send
bursts that Amix's TCP input cannot take. It drops part of each burst
without counting it, and every segment lost costs a retransmission
timeout. In 3.2.7-1 and 3.2.7-2 a passive download of 700 KB therefore
took 4-6 s against 0.5-0.8 s with PORT under Amiberry, and 5.7-6.5 s
against 3.7-4.0 s on a real A4000T. A PORT download was not affected
because the socket the server connects to keeps the system's size.

From 3.2.7-3 the data socket keeps the system's receive buffer (4096
bytes) and passive downloads are as fast as PORT ones. The send buffer
is still raised; uploads did not lose segments with it. On 1.1 leave
`so-bufsize` in `ncftp` and `-B` on `ncftpget` unset: a larger receive
buffer brings the dropped bursts back.

## Configure and build notes

- The package uses the GCC 14 `configure` build style and configures with
  `--with-ncurses`.
- `ncurses` is a build dependency because its static library is linked into
  the executables; it is not a runtime package dependency.
- The ncurses include directories are supplied to configure. The shared
  AMIX GCC 14 declarations are added through `MAKE_CFLAGS`, so they reach
  compilation but do not interfere with configure's declaration probes.
- A small `uname` wrapper reports the AMIX System V target identity to
  NcFTP's configure script.
- The socket library is linked as the shared `libsocket.so`, like the
  other packages, so the programs get its fixes and the box's choice of
  resolver library.

## Linkage and compatibility

`COMPAT="printf mkstemp"` supplies the compatibility calls required by
NcFTP. GCC 14 automatically links `libamixc99`, which supplies
`snprintf()` and `vsnprintf()`.

The LLPRINTF review in `build.sh` records the origin of the `vsprintf`
import seen by the gate: `libsocket.so` references `syslog()`, which the
link takes from the static `syslog.o` in AMIX `libc.so`; it implements
`vsyslog()` using `vsprintf()`. The NcFTP long-long formatting paths use COMPAT's
`printf`/`fprintf` family or `libamixc99`'s `snprintf`/`vsnprintf`;
the import is not an NcFTP long-long formatting call.

## Limits

The current AMIX build detects a four-byte `stat.st_size` field. The
64-bit parsing fix preserves remote file sizes and FTP restart offsets,
but does not enable or establish support for local files larger than the
signed 32-bit file-size range. Full large-file filesystem support remains
a separate porting task.

The generated utilities contain 68881-compatible floating-point
instructions. An 68881/68882 FPU, an 040/060 FPU, or suitable FPU
emulation is required.

Root's home directory on Amix is `/`, and NcFTP keeps no `~/.ncftp`
there. As root, bookmarks, preferences, history and the `ncftpbatch`
spool are not kept, and `ncftpbatch -l` says `/spool: No such file or
directory`. Use them from a normal user account.

`ncftpbookmarks` is a full-screen utility and requires a usable terminal.
Upstream does not provide a manual page for it, so this package supplies
`ncftpbookmarks(1)`.

## Gates

The package build is checked by the GCC 14 compiler, ABI, prototype,
ELF, dependency, instruction, FPU, printf and prototype/payload gates.
The package-specific LLPRINTF review is documented in `build.sh`.

The repository host test suite also checks the package metadata, build
framework, compatibility handling, package normalisation and related
build tooling.

## Test result

### 3.2.7-2

Tested under Amiberry on the 1.1 images (68030 kernel and 68060 kernel),
each with `libsockfix` 1.0-1 and with 1.0-2, against a test FTP server
that sends its reply to an upload only after the end of the file:

- `ncftpput` with the default (now passive) and with `-F`: 13 of 13
  uploads of a 716,800-byte file arrived whole in each of the four
  setups; with `-E` (PORT), 3 of 3. On 3.2.7-1, 1 of 39 passive uploads
  arrived whole; the short ones exited with status 0, except one that
  hung for 135 s and failed.
- `ncftpget` passive and PORT, `ncftpls -l` passive and PORT: the same
  bytes, lines and times as 3.2.7-1.
- `apkg upgrade ncftp` from 3.2.7-1: `pkgchk` clean, `tests/smoke.sh`
  passed. A user's `passive=on` and the `passive=off` that 3.2.7-1
  wrote were kept; interactive `ncftp` puts used PASV, PORT and, for a
  user without preferences, PASV, all whole.

### 3.2.7-1

Built successfully with `make recipes/ncftp SYSTEM=../amix-system/`
using GCC 14. All package build and packaging gates passed.
`python3 -I build/pkg/pkgmeta check userland/packages/ncftp` passed,
and `make -C build test` passed all test suites.

The installed package passed `tests/smoke.sh` on AMIX. Given a login
for the box's own FTP server in `NCFTP_SMOKE_USER` and `NCFTP_SMOKE_PASS`,
the smoke test also sends a file to `127.0.0.1` and back. An interrupted
820,524,785-byte FTP download from `ftp.gnu.org` was also resumed
successfully: NcFTP recognised the remote size, offered resumption and
displayed a transfer ETA.
