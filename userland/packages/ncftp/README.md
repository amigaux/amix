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
4. `04-amix-port-mode-default.patch` makes regular (PORT) data connections
   the default on Amix, and says so in the manual pages (below).

## Data connections: PORT by default

On Amix, a data connection that the client opens itself (passive mode,
`PASV`) can lose part of an upload, while the transfer still reports
success. A data connection the server opens (PORT mode) arrives whole.
So on Amix all the NcFTP programs use PORT mode by default, where
upstream tries passive first.

Where only passive mode works, for example behind a firewall that refuses
incoming connections, ask for it: `-F` on `ncftpget`, `ncftpput` and
`ncftpls`, or `set passive on` in `ncftp`. Check the size of what you
uploaded that way.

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
