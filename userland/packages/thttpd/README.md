# thttpd 2.29

thttpd, a small, standalone HTTP server, for Amix (Amiga UNIX System V 2.1c): it serves static
files, makes directory listings, answers range requests, and runs CGI programs when asked to.
It starts as root to bind port 80 and then runs as `nobody`. The package adds a boot script and
an example statistics CGI. **The server is off after installation**: nothing listens on port 80
until `/etc/rc.conf` says `thttpd=yes`. Stock Amix has no web server. The port was contributed
through a pull request and finished by the maintainers.

Package: `thttpd`, category `network`, set `extra`, under `/opt/amix`. Built with GCC 14
(`-m68020-60 -mno-strict-align -O2`).

## Source

thttpd 2.29 (23 May 2018), the latest release: upstream's own tarball from its author's site,
`https://acme.com/software/thttpd/thttpd-2.29.tar.gz`, sha256
`99c09f47da326b1e7b5295c45549d2b65534dce27c44812cf7eef1441681a397`.

## Installation layout

| Path | What |
|---|---|
| `/opt/amix/sbin/thttpd` | the server |
| `/etc/init.d/thttpd` | the boot script, linked as `/etc/rc2.d/S78thttpd` and `K38thttpd` in `/etc/rc0.d` and `/etc/rc1.d` |
| `/opt/amix/share/examples/thttpd/thttpd.conf` | the default configuration |
| `/opt/amix/share/examples/thttpd/index.html` | the default page |
| `/opt/amix/share/examples/thttpd/stats.cgi`, `stats.html` | the statistics example (below) |
| `/opt/amix/man/8/thttpd`, `thttpd.init`, `stats.cgi`; `/opt/amix/man/5/thttpd.conf` | the manual pages |
| `/opt/amix/doc/thttpd/LICENSE`, `COMPAT-NOTICES` | the licences |

and, made by the install script only where none exists, so they are yours from then on:

| Path | What |
|---|---|
| `/etc/thttpd.conf` | the configuration, copied from the example when there is none |
| `/var/www` | the document root, `root`, group `nobody`, mode 0755, made only when there is no `/var/www`, with the default `index.html` in it |

The package never writes `/etc/rc.conf`, which belongs to no package: after installation it is
byte for byte what it was before (and still absent if there was none). Off is the boot script's
own default, so the server stays off until you add `thttpd=yes` there.

No path under `/var` is a package object, so the system's `/var` keeps its owner and mode
(`bin bin` on the 1.1 image).

## Installing and removing

`apkg install thttpd` installs it. Nothing starts and nothing listens on port 80. To turn the
server on:

    # add this line to /etc/rc.conf (make the file if there is none)
    thttpd=yes
    # then, or at the next boot:
    sh /etc/init.d/thttpd start

`sh /etc/init.d/thttpd stop | restart | status` do what they say; `stop` works whatever
`rc.conf` says. A value of `thttpd=` other than `yes` or `no` counts as `no`. `thttpd_flags=` in
`rc.conf` adds options for `thttpd(8)`. Starts and stops are logged in `/var/adm/rc.log`.

An **upgrade or a reinstall** keeps `/etc/thttpd.conf` and everything in `/var/www`, leaves
`/etc/rc.conf` alone, and restarts a server that is running and switched on (`thttpd=yes`), so
the next connection uses the new binary. Without `thttpd=yes` it starts nothing.

**`apkg remove thttpd`** stops the server first, then removes the package's own files. It leaves:

- `/etc/thttpd.conf`;
- `/var/www` and everything in it: the default `index.html`, your own pages, and the
  statistics example's files if you copied them there.

Remove them by hand if you want them gone. A later install finds them and uses them as they are.
Removal never touches `/etc/rc.conf`, so a `thttpd=yes` line you added yourself stays there; the
server's lines in `/var/adm/rc.log` and in the system log stay, as logs do.

## Configuration

`/etc/thttpd.conf` as installed:

    port=80
    user=nobody
    dir=/var/www
    #cgipat=/cgi-bin/*

`thttpd.conf(5)` describes these; every other option is in `thttpd(8)`. Directory listings are
made for a directory without an index file. Put your pages under `/var/www`; they must be readable
by `nobody`. A changed configuration takes effect with `sh /etc/init.d/thttpd restart`.

CGI programs are off: the `cgipat` line is a comment. With it turned on, programs in
`/var/www/cgi-bin` run as `nobody` for URLs below `/cgi-bin/`; each must be mode 755. Install
only programs you trust there.

**The log line `started as root without requesting chroot(), warning only`** is expected: thttpd
writes it to the system log at every start when it runs without `chroot`. The supplied
configuration does not use `chroot` (thttpd's `-r`), because in a chroot the document root is the
whole file system the server and its CGI programs see: the programs, linked against
`/usr/lib/libc.so.1`, and the devices in `/dev` that `syslog` writes through are outside it. The warning is left as it
is; `chroot` on Amix is untested.

## The statistics example

`stats.cgi` reports the system's state as one JSON object, and `stats.html` shows it as a page that
refreshes every 10 seconds. They are an example, not active after installation: anyone who can
reach port 80 would see the host name, the system identification (`uname -a`), the time since the
boot, the number of logged-in users, and every mounted file system with its device and sizes.
Every request also reads the whole of `/var/adm/wtmp` (also known as `/etc/wtmp`), which grows
with every login. `stats.cgi(8)` says the same.

To turn it on, as root:

    mkdir -p /var/www/cgi-bin
    cp /opt/amix/share/examples/thttpd/stats.cgi /var/www/cgi-bin/
    cp /opt/amix/share/examples/thttpd/stats.html /var/www/
    chmod 755 /var/www/cgi-bin /var/www/cgi-bin/stats.cgi
    chmod 644 /var/www/stats.html

then remove the `#` in front of `cgipat=/cgi-bin/*` in `/etc/thttpd.conf` and run
`sh /etc/init.d/thttpd restart`. The page is `http://<host>/stats.html`, the report
`http://<host>/cgi-bin/stats.cgi`. To turn it off, remove the two files, or put the `#` back and
restart.

`stats.cgi` writes a plain CGI header block (`Content-Type: application/json`); thttpd adds the
status line. It is built from `files/stats.c` in the `stage()` hook with the target compiler.

## Patches

The patches are the contributor's, applied in name order. Four of them (01, 04, 05, 06) build up
`amix_compat.h`, a header of declarations that 01 creates and includes in `fdwatch.c`,
`libhttpd.c`, `mmc.c`, `thttpd.c` and `timers.c`.

| Patch | What |
|---|---|
| `01-amix-syslog-abi.patch` | `amix_compat.h`: `syslog`, `openlog` and `closelog` declared and bound to the libc's `_abi_syslog`, `_abi_openlog` and `_abi_closelog`; `shutdown` declared |
| `02-amix-thttpd-prototypes.patch` | `thttpd.c`: the `writev` prototype the system headers lack |
| `03-amix-waitpid.patch` | `thttpd.c`: `waitpid()` in place of the `wait3()` fallback |
| `04-amix-accept-prototype.patch` | `amix_compat.h`: `socklen_t` and the `accept` prototype |
| `05-amix-getsockname-prototype.patch` | `amix_compat.h`: the `getsockname` prototype |
| `06-amix-socket-crypt-headers.patch` | `amix_compat.h`: `<sys/utsname.h>`, `<crypt.h>`, and the `socket`, `setsockopt`, `bind` and `listen` prototypes |
| `07-amix-uname-hostname.patch` | `libhttpd.c`: the host name from `uname()` instead of `gethostname()` |
| `08-amix-fd-limit-sysconf.patch` | `fdwatch.c`: the descriptor limit from `sysconf(_SC_OPEN_MAX)` instead of `getdtablesize()` and `getrlimit()` |
| `09-amix-syslog-stats-format.patch` | `mmc.c`, `thttpd.c`: `%ld` for the statistics the server logs, as the system's `syslog` reads `%lld` as `%ld` |
| `10-amix-offt-printf-format.patch` | `libhttpd.c`: `%ld` for the 32-bit `off_t` values in `Content-Range`, `Content-Length`, directory listings and the access log |

## Build notes

- `post_configure` adds configure's `DEFS` and `INCLS` from the Makefile to `MAKE_CFLAGS`, which
  replace the Makefile's own `CFLAGS` on the compile lines.
- `make_args` sets `SUBDIRS=`: upstream's `cgi-src` and `extras` (htpasswd, makeweb, ssi and the
  rest) are not built.
- `COMPAT="printf"`: thttpd prints with `fprintf`, which then prints 64-bit values right.
- Amix's `off_t` and `time_t` are 32-bit `long`s, hence the `%ld` formats of patches 09 and 10;
  the HTTP headers go through `my_snprintf()`, which is libamixc99's `vsnprintf`
  (`HAVE_VSNPRINTF`).
- `stats.cgi` is compiled in `stage()` from `files/stats.c`, with the same flags, and linked
  `-lsocket -lnsl`. It prints its 64-bit byte counts digit by digit, without a `%llu` format.

## Hardware

`thttpd` has 27 FPU instructions (the hourly statistics it logs use floating point) and needs an
FPU: a 68881/68882, or the 68040's or 68060's own. `stats.cgi` has none.

## Licence

thttpd is BSD-2-Clause, copyright Jef Poskanzer; every source file compiled into the binary has
the same text, which `files/LICENSE` carries. Upstream's `strerror.c`, under an older Berkeley
licence, is not compiled in (configure finds `strerror` in the system's libc), so its text is not
shipped. The package's own files (the example `stats.cgi` and its page, the default page, the boot
and install scripts, the three manual pages of our own and the smoke test) are covered by the
repository's MIT licence, whose text `files/LICENSE` also carries. Hence `LICENSE="BSD-2-Clause AND
MIT"` in `package.sh`.

## Gates

Built with `make recipes/thttpd` in the build container, every gate passing: no implicit
declarations, `-mno-strict-align` on every compile line, the m68k SVR4 ELF and undefined-symbol
checks for `thttpd` and `stats.cgi`, the 68060 D4 gate (no 64-bit multiply or divide, `movep`,
`cmp2`, `chk2` or `cas2`), the LLPRINTF gate, the FPU count above, every basename within 14
bytes, and the prototype equal to the staged tree (33 paths). Two rolls are byte-identical.

## Test result

`tests/smoke.sh` runs on the box as root after the package is installed. It checks that the
package is off (no `thttpd=` line in `rc.conf`, the init script starts nothing, nothing listens
on port 80), adds `thttpd=yes` to `rc.conf` and starts the server with the init script, checks
that it runs as `nobody`, and fetches from the box itself, with the stock `telnet` as the HTTP client: `/` (200,
the right `Content-Length`), a range request (206, `Content-Range: bytes 10-19/<size>`) and a
missing page (404). It then turns the statistics example on by the steps above: `stats.cgi`
answers with one status line, `Content-Type: application/json` and a JSON object with its ten keys,
and `stats.html` is served. It stops the server, takes the `thttpd=yes` line out again, checks
that nothing listens, and puts back what it changed, `rc.conf` byte for byte. It ends with
`RES smoke PASS`.

Run in Amiberry on an emulated 68030 machine with the amix 1.1 k30 base image, three rows:

- **Fresh install** with `apkg` from a local repository: `/etc/rc.conf` byte-identical to before
  (same md5), `pkgchk` clean, nothing on port 80, `/var` still `bin bin` 0755, `tests/smoke.sh`
  printed `RES smoke PASS`. With `thttpd=yes` added and the example switched on, `curl` on the
  host fetched `/` (200) and `/cgi-bin/stats.cgi` (200, one status line, a body that Python's
  `json.loads` reads).
- **Upgrade path**: with the server on and running, the site owner's own `index.html` and an
  edited `/etc/thttpd.conf`, the package reinstalled over itself (`pkgadd -n`, as `apkg` runs
  it): both files and `rc.conf` unchanged, the server restarted with a new pid, and `curl` on
  the host got the owner's page. With no `thttpd=` line in `rc.conf`, a reinstall started
  nothing and `rc.conf` stayed byte-identical.
- **Removal** (`apkg remove`) of a running server with the example switched on: the server
  stopped, nothing on port 80, every path of the package gone, `/var` unchanged, no line of the
  contents database naming the package (only `pkgrm`'s header comment does), and left exactly
  what the list above names: `/etc/thttpd.conf` and `/var/www` with `index.html`, `stats.html`
  and `cgi-bin/stats.cgi`. `rc.conf` was byte-identical across the removal, the user's
  `thttpd=yes` line still in it.

On that image `stats.cgi` reported `"uptime": "unavailable"`; the other values were the box's.
