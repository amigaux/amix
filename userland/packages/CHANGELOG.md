# Changelog

## 2026-12-29 — ambtool: build time pinned to the published 0.1.0-1 (a3b27108)

- ambtool: SOURCE_EPOCH pinned to the published 0.1.0-1 build (1798464555), so later commits in the directory keep its bytes. A rebuild from this commit gives the published package (sha256 6f72ba5c).

## 2026-12-28 — ambtool 0.1.0-1, an Amiberry Host Tools client (new, contributed; PR 28, efc89cec..0451cbfe)

- ambtool 0.1.0-1, contributed by SonnyJim: /opt/amix/bin/ambtool, a port of Host-Tools by Dimitris Panokostas (GPL-3.0-or-later). Under Amiberry 8.6.0 or later it reads and sets emulator preferences, copies files between AMIX and the host, deletes host files, uses the host clipboard and inserts or ejects floppy images. It finds the UAE Board by its AutoConfig identity and refuses cleanly without it.
- Our commits on top: the smoke test waits for a native_code change to show and reports RES lines, with one SKIP without root or the board; the version check accepts later Amiberry versions again; delete refuses relative paths and reports an absent file; README and man page credit text, copyright lines and the delete documentation; index, conf and NOTICE lines.
- Tested in emulation on the 68030 and 68060 kernels (1.1.6): the full command set, the smoke test 20 of 20 from both native_code states, without the board, as a normal user, and removal.

## 2026-12-23 — olha 0.4.4-1: SOURCE_EPOCH pinned to the build of record (d73babdc)

No package change: the pin keeps olha-0.4.4-1.pkg at its bytes of record.

## 2026-12-23 — olha 0.4.4-1, an LHA archiver (new, contributed; b0198938, 60b8380c)

- olha 0.4.4-1, contributed by SonnyJim: an LHA archiver, /opt/amix/bin/olha, also as lha; header levels 0-2, -lh0- to -lh7-. Upstream master bb13fd2 with four patches.
- Our patches on top: it reads LArc's -lzs-, -lz5- and -lz4- (decoders rewritten; bytes equal lhasa's on its reference archives) and never writes -lzs- or -lz5-; add and delete keep the archive on an s5 file system (a short temporary name); extraction refuses members whose names would become one file on s5.
- Smoke test of 40 checks with real compression and archives made elsewhere (Amiga LhA, LArc, LHa for UNIX, UNLHA32). Tested in emulation on the 68030 kernel (UFS and s5) and the 68060 kernel (UFS).

## 2026-12-23 — openssl 3.5.10-2.s, the shared variant (3c9e70e7, c0390588)

- openssl 3.5.10-2.s, the default variant: libcrypto.so.3 and libssl.so.3 in /opt/amix/lib beside the static libraries, the openssl command linked against them; needs amixrt 1.0-5. The static variant is the published 3.5.10-2, byte for byte (7cc33cdc); the shared one rolls 564bcadc.
- README: how a recipe links the shared libraries (amix_dep_shlibs), with a note for a git port.
- Tested in emulation on the 68030 and 68060 kernels: install, upgrade from 3.5.10-2, pkgchk, smoke, TLS 1.2 and 1.3 fetches with a test wget linked against the shared libraries, removal in both orders.

## 2026-12-22 — testing page names the 1.1.5 image; NOTICE lists openssl and wget (d4d806f9)

- docs/testing.md names the 1.1.5 ready image.
- NOTICE gains the licence lines of openssl and wget.

## 2026-12-21 — gmp 6.3.0-1, new package (27fc2be2..d0285a2a)

- gmp 6.3.0-1, new package contributed by SonnyJim: the GNU MP static library and header, with gmp-test, gmp(3) and gmp-test(1); 68060-safe plain C build.
- Tested in emulation on the 68030 and 68060 kernels: install, the smoke tests, pkgchk and removal; GMP's own suite passes 176 of 178 programs (one skips itself, mpf/t-get_d stops in the test).

## 2026-12-17 — ncftp 3.2.7-3; openssl 3.5.10-2 pinned (557472c2..183dd1d9)

- ncftp 3.2.7-3: the data connection keeps the system's receive buffer instead of raising it to 64 KB, so passive downloads are as fast as active ones (a 64 KB window lost segments and cost several seconds per transfer). -B and so-bufsize still set an explicit size; on 1.1 they are best left unset. 3.2.7-2 was not published; 3.2.7-3 replaces it.
- Tested in emulation on the 68030 and 68060 kernels and on an A4000T with a 68060: passive and active downloads and uploads, upgrades from 3.2.7-1 and 3.2.7-2.
- openssl 3.5.10-2: SOURCE_EPOCH pinned to the build of record's epoch.

## 2026-12-17 — ncftp 3.2.7-2, wget 1.25.0-2 (dafd4248..28f802d0)

- ncftp 3.2.7-2: an upload reads the server's reply before it closes the data connection, so passive uploads arrive whole (on 1.1 they could lose their end while reporting success). Passive mode is the default again, as upstream; a setting saved by 3.2.7-1 is kept. Passive downloads were slow in this revision; 3.2.7-3 fixes that.
- wget 1.25.0-2: rebuilt against OpenSSL 3.5.10-2; HTTPS handshakes 9-13 % faster; ships OpenSSL's NOTICE.m68k.
- Tested in emulation on the 68030 and 68060 kernels: upgrades from the -1 packages, passive and active uploads with libsockfix 1.0-1 and 1.0-2, downloads over TLS 1.2 and 1.3.
- ncftp-3.2.7-1.pkg and wget-1.25.0-1.pkg move to release/carried-1.1.

## 2026-12-17 — openssl 3.5.10-2 (0fa87a9d..39850431)

- 68k assembly for the bignum word loops and for Poly1305 (Apache-2.0, NOTICE.m68k), and the property and name tables' FNV-1a hash in two 32-bit halves: RSA-2048 1.5-1.7 times, P-256 1.3-1.5 times and ChaCha20-Poly1305 1.5-1.8 times as fast on the 68030 and 68060; a program's first TLS context about a fifth quicker. The new code has no branches or addresses that depend on key data.
- The smoke test adds RSA signing, a P-256 signature check and the ChaCha20 and Poly1305 vectors of RFC 8439.
- Tested in emulation on the 68030 and 68060 kernels and on an A4000T with a 68060: an upgrade from 3.5.10-1 keeping an edited openssl.cnf, the smoke test, OpenSSL's own bignum, Poly1305, ChaCha, RSA and EC tests, and curl over TLS 1.2 and 1.3.
- openssl-3.5.10-1.pkg moves to release/carried-1.1.

## 2026-12-17 — libsockfix 1.0-2 (433d1022..0a3076cc)

- A connect() on a socket set non-blocking with O_NONBLOCK now works as under O_NDELAY: it returns EINPROGRESS, the socket becomes writable once connected, and a refused connection is reported. The stock library reported the socket writable at once and lost the first data written: 7 to 9 of 10 transfers lost their start.
- Upgrades 1.0-1 in place; removal restores the stock files byte for byte. libsockfx-1.0-1.pkg moves to release/carried-1.1.

## 2026-12-16 — the five packages of the second update pin their build time (6bece1ef)

- ncftp 3.2.7-1, dopewars 1.4.8-1, openssl 3.5.10-1, ca-cert 2026.11.20-1 and wget 1.25.0-1 pin SOURCE_EPOCH to the time stamps of their published packages (amix-1.1-2026-12-16-2-published.lock). A rebuild gives the published bytes: all five were rebuilt and compared.

## 2026-12-16 — wget 1.25.0-1, a new package, contributed (64d62ca9, 743bd6b7, 49522b4f..a331a5b5)

- GNU Wget 1.25.0 (GPL-3.0-or-later, with OpenSSL's Apache-2.0 and BSD-2-Clause notices; network, extra): HTTP, HTTPS and FTP downloads, linked statically against OpenSSL 3.5.10, with wget(1), wgetrc(5) and /opt/amix/etc/wgetrc as a configuration file an upgrade keeps. It needs an FPU.
- On top of the contribution: built on OpenSSL 3.5 (COMPAT nanosleep; OpenSSL's licence and libcrypto's notices in doc/wget); it depends on ca-cert, so verified HTTPS works on install; network failures in the smoke test's live checks are skips; a redundant compile flag dropped.
- Tested in emulation on the 68030 and 68060 kernels: install with ca-cert, HTTP and HTTPS against a test server with refusals of unknown and self-signed certificates, the smoke test, removal.

## 2026-12-16 — openssl 3.5.10-1, a new package, contributed (6b5b82a2, 2ceb5e09..f2626e9f)

- OpenSSL 3.5.10 (Apache-2.0 AND BSD-2-Clause; library, extra, UFS only): the `openssl` command, the static libcrypto.a and libssl.a with their headers, /opt/amix/ssl/openssl.cnf as a configuration file an upgrade keeps, and a manual page for every command. Needs an FPU (the 68LC060 kernels' software FPU will do) and the random module's /dev/urandom.
- On top of the contribution (OpenSSL 1.1.1w, no longer publicly maintained): the 3.5 long-term line; NetBSD's m68k AES and __muldi3 assembly with their notices, NetBSD's m68k bignum setting and small-footprint bignum and SHA-512 code (RSA, P-256 and AES markedly faster on the 68060); per-object `-fno-jump-tables` in place of a source attribute; `s_client` connects to a numeric address and sets its socket non-blocking; no datagram BIO (no DTLS or QUIC); no pkg-config files; an on-box smoke test.
- Tested in emulation on the 68030 and 68060 kernels and on an A4000T with a 68060: install, the smoke test, TLS 1.2 and 1.3 verification against local and public servers with refusals of bad certificates, an upgrade keeping an edited openssl.cnf, removal.

## 2026-12-16 — ca-cert 2026.11.20-1, a new package, contributed (179e85b6, 135c3336)

- ca-cert 2026.11.20 (MPL-2.0; network, extra): Mozilla's CA root certificates from certifi as /opt/amix/ssl/cert.pem, OpenSSL's default bundle.
- On top of the contribution: the MPL-2.0 text is shipped; the smoke test wants exactly the packaged 113 certificates and has OpenSSL parse them when it is installed; README notes on local CAs (certs/ and `openssl rehash`) and on updates, which come as new package versions.
- Tested with openssl 3.5.10-1 on the 68030 and 68060 kernels in emulation and on an A4000T with a 68060.

## 2026-12-16 — ncftp 3.2.7-1, a new package, contributed (fc54d006, fd67991d, 13b0a707..1c7c76f7, ee9d2760)

- NcFTP 3.2.7 (ClArtistic; network, extra): ncftp, ncftpget, ncftpput, ncftpls, ncftpbatch/ncftpspooler and ncftpbookmarks, linked statically against ncurses. The programs need an FPU.
- On top of the contribution: regular (PORT) data connections are the default on Amix, because a passive upload there can lose part of the file while the transfer still reports success (`-F` or `set passive on` still select passive mode); the shared libsocket.so instead of the static archive; a loopback transfer in the smoke test; README notes on root's home.
- Tested in emulation on the 68030 and 68060 kernels: install, the smoke test, uploads across the network, removal.

## 2026-12-16 — dopewars 1.4.8-1, a new package, contributed (7eb5d4a8, a23b8fbe, 6a40f7ef..0086028c)

- dopewars 1.4.8 (GPL-2.0-or-later; games, extra): the curses game with single-player, antique and network play, linked statically against ncurses.
- On top of the contribution: the high-score file is /var/opt/amix/dopewars.sco, made by postinstall only when missing and not a package object, so pkgchk stays clean after a game and upgrades and removal keep the scores; a smoke test in the result-line format; patch headers that state what the Amix headers lack; README notes on the version and `dopewars -n`.
- Tested in emulation on the 68030 and 68060 kernels: install, the smoke test, a game, removal.

## 2026-12-14 — packager docs for licence texts and drafts; libjpeg names its licence text (b283c610, 6393420d)

- README, CONTRIBUTING and docs/first-package.md describe `LICENSE_TEXT`, `COPYRIGHT`, draft builds and `COMPAT=bzero`.
- libjpeg names its README as its licence text. libjpeg 9f-1 is not rebuilt; its bytes are unchanged.

## 2026-12-13 — docs for licence texts, draft builds and COMPAT=bzero (867310af, a9dad659)

The README, CONTRIBUTING and docs/first-package.md describe the licence text by LICENSE_TEXT (upstream's, a payload path, or spdx with COPYRIGHT), the first build of a new directory as a draft, files/ for what the stage hook installs as is, the variables that belong in build.sh, and COMPAT=bzero. libjpeg names its README as its licence text; no byte of the package changes.

## 2026-12-13 — thttpd 2.29-1, a new package, contributed (1606a2b5, 357934b7..66dee3a4, f5530c49, 6cc24645)

thttpd 2.29 (BSD-2-Clause AND MIT; network, extra), a contributed port finished here: a small HTTP server under /opt/amix with a boot script (S78/K38) that leaves it off until /etc/rc.conf says thttpd=yes. The install script never writes /etc/rc.conf (off is the boot script's own default); it makes /etc/thttpd.conf and the document root /var/www, with a default index.html, only where none exists. None of these is package-owned, so an upgrade keeps them and removal leaves them (the README lists them). An upgrade restarts a running, enabled server. On top of the contribution: the server is off by default (thttpd=n had counted as yes) and the package leaves /etc/rc.conf as it was, also at removal; the statistics CGI and its page are an opt-in example in /opt/amix/share/examples/thttpd, with CGI off in the shipped thttpd.conf, and the CGI's doubled status line is fixed; /var is no longer re-owned (the prototype names nothing under /var); the licence text is in UTF-8 without the strerror.c text that is not compiled in; and a smoke test that fetches through the stock telnet. The server needs an FPU. Tested in emulation on the 68030 kernel: fresh install with the smoke test and host fetches, the upgrade path, and removal. NOTICE names thttpd.

## 2026-12-13 — nano 9.3-1, a new package, contributed (0d9d76eb, 7dbe2318..0f627a86)

GNU nano 9.3 (GPL-3.0-or-later; editor, extra), a contributed port finished here. It ships nano and rnano (a hard link), nano(1), rnano(1), nanorc(5), 44 syntax files in /opt/amix/share/nano (7 renamed to fit s5's 14 bytes) and a sample nanorc in /opt/amix/share/examples/nano; no /etc/nanorc is installed. It is linked statically against ncurses 6.6 and has no run-time dependency. On top of the contribution: the browser's size column (it showed 0 B), the minibar's line count, a bus error when loading the four syntax files that use #rgb colours (the stock sscanf ignores h in %hX), zlib and libmail dropped from the link, the release fetched from nano-editor.org, and a smoke test that drives nano on a pty. Syntax colours need a terminal entry with at least 16 colour pairs; the stock entries and cde's dtterm have fewer, so highlighting loads but shows no colour there. Tested in emulation on the 68030 kernel. NOTICE names watch (MIT) and nano.

## 2026-12-13 — watch 0.4.0-1, a new package, contributed (6b68589a..1c182121, 5d2efab0..4dffa9a5)

tj/watch 0.4.0 (MIT), a contributed port: it runs a command at an interval, prints its output, and clears the screen only with --clear. COMPAT supplies nanosleep, printf, strtoll and strtoull; one patch makes vasprintf's second pass use vsnprintf. On top of the contribution: the MIT licence text (files/LICENSE, headed by the copyright line of src/watch.c), tests/smoke.sh, a man page checked against --help, and the README's test result. `watch --version` prints 0.3.1, the string upstream left in its 0.4.0 source. Tested in emulation on the 68030 kernel: install with apkg, the smoke test, removal.

## 2026-12-13 — Contributor docs: smoke test, missing licence text, the first build's epoch error, Test result (c6a6ce5d)

A new package's tests/smoke.sh is required, also in a first pull request; only running it on an Amix system is optional there, and a five-line example is given. first-package.md §10 says how to ship a licence text when upstream has none (files/LICENSE). §11 opens with the commit before the first build: the "no epoch" error asks for that commit, not for SOURCE_EPOCH. A one-line Test result in the README is required and enough.

## 2026-12-13 — sftp-server 10.6p2-1 (new), dropbear 2026.94-12: SFTP for the SSH server (c4f5615f, 4449ea3e, 8cdaf6b3)

sftp-server is OpenSSH 10.6p2's sftp-server alone, built without OpenSSL, in /opt/amix/libexec/sftp-server, with its man page and OpenSSH's licence. It serves SFTP for dropbear, so OpenSSH's scp (without -O) and sftp work against Amix. dropbear 2026.94-12 depends on it. An `apkg upgrade` from 2026.94-11 does not pull it in: the upgrade says so and names `apkg install sftp-server`; scp -O works meanwhile. scp(1) and dropbear(8) are updated. Tested in emulation on the 68030 kernel: upgrade, fresh install, scp both ways, an sftp session and 9 MiB files.

## 2026-12-11 — Docs: missing libc calls, what is built again, CI on a pull request (bd4d64b7, c9903f43, 97940a20, 09d00814)

README has a section on COMPAT with the table of calls, what is found elsewhere and how to add one, and says when a dependency is built again. The porting guides send missing calls there. CONTRIBUTING says which CI failures to expect, also for a new revision of a published package, and that private network addresses are refused. cde's build.sh renames its COMPAT variable to CDE_COMPAT; the package is the same bytes.

## 2026-12-11 — docs/testing.md: testing a package without an Amiga (6967192a)

A new page: upstream Amiberry 8.5.0 or later releases, the ready-installed 68030 image from the amix-media release, amigaux.org's amigaux-a3000-030-scsi.uae, `trap '' PIPE` before starting, root's password, the copy by scp -O or tar over ssh into an emptied /tmp/pks, guest.sh over ssh, an optional apkg update/upgrade, what to paste into a pull request, troubleshooting and what is not tested. Every command was run end to end with bzip2 1.0.8-5. tools/pkg-smoke/README.md says what prepare.sh stages and what guest.sh does and prints. README.md and docs/first-package.md link the page instead of BUILDING.md.

## 2026-12-11 — Contributor docs: generated files and NOTICE are the maintainers' at merge (10bf84b4)

A pull request from outside no longer regenerates INDEX.md and conf/. The maintainers regenerate them at merge, and also add the licence to NOTICE, upload the source copy and run the package on an Amix system. Until the merge, "host tests" is red on such a pull request, and that is expected. The docs also now say that first-time CI runs wait for approval, that a new package sets no SOURCE_EPOCH, that pkgmeta check does not report upstream's man layout, that a static library goes in BUILD_DEPENDS only, how to seed configure for a function the recipe carries, and which fnmatch copies are in the tree.

## 2026-12-11 — CONTRIBUTING.md: the git steps, from a fork (989c01df)

A section for people new to git: forking and cloning, keeping the fork's master a copy of ours, one branch per piece of work, more commits after review and merging our master on a conflict, deleting the branch after the merge, and getting commits back with git reflog. The checklist has a new item: the pull request comes from a branch, not from master. docs/first-package.md links to the section.

## 2026-12-11 — x11r6.3 6.3-17, 6.3-17.s: no hang after a reset that meets a new client (6eab759c)

The X server no longer hangs when a local client connects just as the last one leaves. The reset replaced the UNIX-domain listener but left its bit in the server's select mask, and the server then slept in accept() and served nobody. That client is still refused; a second later the server takes clients again. README and Xrtg(1) describe the reset. Only the server and its man page change.

## 2026-12-11 — cde 2.5.3-5, 2.5.3-5.s: the File Manager no longer freezes at the Home icon (5393cdd5)

The File Manager no longer freezes at the second use of the Home icon (the first click after a login) or at a typed path. dtfile ignored SIGCHLD while it waited for a command, and SVR4 then waits for the last child, which never ends. Only dtfile changes; the manual pages and help volumes carry the new build date.

## 2026-12-11 — Contributor docs for GCC 14 (a6d6e00a, b75899ab, ad2a4890)

porting.md opens with what new packages use (§0) and marks the gcc 2.7.2.3 rules period-only; new docs/first-package.md walk-through; README lists every package, the 1.1 repository and twelve porting questions; CONTRIBUTING gains a pull-request checklist and the literal SOURCE_EPOCH rule.

## 2026-12-11 — prngd 0.9.29-6: says that 1.1 has /dev/random (ad6ef80e, 035d2da7)

The catalog line, the description, the README and prngd(1) say that the kernel's `random` module gives /dev/random and /dev/urandom, that nothing in 1.1 needs prngd, and what it is kept for. The programs are unchanged. `release/carried-1.1` keeps 0.9.29-5 as the carried revision.

## 2026-12-09 — python3 3.11.18-7, amix-benchmark-gcc14 1.3-12 (3be74f81, 109d3792, 78c43714)

python3 3.11.18-7 is built with gcc14-cross-amix 8f9dcdc, whose combine no longer narrows a memory compare through a post-increment address: in -6, re.search, re.sub, re.findall, re.split and re.finditer found nothing when the pattern began with two or more literal characters and the text held a character from U+0100 to U+FFFF. The box smoke test checks such a search. amix-benchmark-gcc14 1.3-12: BUILD-INFO and PROVENANCE name the compiler by its version, not the gcc14-cross-amix commit, so one revision has one set of bytes. Proven on the 1.1 k30 and k46 base images by apkg upgrade from the published -6.

## 2026-12-09 — cde: the dtksh build no longer depends on the build machine (8a315e15, d2293184)

cde's ksh93 (dtksh) build stopped with "probe runs have no answer" on a machine whose pending-signal limit differs from the recording machine's: libast's conf step wrote the host's RLIMIT_SIGPENDING into conflim.h as SIGQUEUE_MAX, which is part of a probe's key. The step now takes getconf's answers from a recorded table (patch 57, dtksh/getconf), so the key is the same everywhere. Built at limits 25884, 503863 and 4096: cde-2.5.3-4.s is byte-identical to the published package (sha256 c711007f…) in all three; no version change. A probe run that really has no answer now names the probe, its source, the keyed text and the log.

## 2026-12-08 — dropbear 2026.94-11: dbclient with stdin from /dev/null (510ca240, 5ac1cf3f, 9e808f46, 65f367f9, 921da624, a8f885cb)

dbclient runs its command with stdin /dev/null or /dev/zero (and -B) instead of ending with "Error in select": select and poll fail on those devices on Amix, so an empty pipe takes their place (patch 12, client only; 65f367f9 drops the output relay of 510ca240, which was not needed). The README and dropbear(8) say a login shell must be listed in /etc/shells. Row on k30: the three failing forms on 2026.94-7 pass on -11, scp with stdin /dev/null included.

## 2026-12-08 — dropbear 2026.94-10: a short command on a pty keeps its output (afecbb22, 36fbb416, d0569b3d)

A short command run on a pty (ssh -t host command) no longer ends with its exit status and no output: the pty master is closed only after the child's last output is read (patch 11, one condition in check_close). About one such command in four lost its output on a 68030, in 2026.94-7 to -9 alike; row on k30: 3 of 20 lost on -9, 0 of 20 on -10. release/carried-1.1 keeps 2026.94-9.

## 2026-12-08 — dropbear 2026.94-9: logins for users other than root; no pty lost to an interrupted wait (6f36d840, 4510b34b, 2cc45217)

A user other than root gets a working session with a pty: the server takes the user licence as login does, where before the kernel killed the session's first fork with "Un-licensed user attempted to fork". A session no longer loses its pty to an interrupted wait for pt_chmod, most often seen on a 68030 after a package upgrade ("PTY allocation request failed", "grantpt: Interrupted system call"). An upgrade restarts a running server, so the fixes take effect without a reboot; a stopped server is not started. The package's tests log in as a user other than root. Known, as in 2026.94-7: on a 68030 the first login after the server starts can end with no output; the next one works. Package d57b41f4.

## 2026-12-07 — dropbear 2026.94-8: a session with no pty runs without one (963e2fd6, fa4ca2f7, f8c2de05, f0d84ea3)

When no pty can be had, the session runs without one: the client reports the failed pty request and the shell or command works, where it used to fail with "shell request failed" and close. The pty failure paths close the master; the copy SVR4's grantpt returned after a failed exec of pt_chmod now exits; a pt_chmod failure is logged by name. dropbear(8) gains DIAGNOSTICS: the /var/log/security lines, the 32-pty limit, `ssh -T`, and the devnodes repair. The stop command in BOOT SCRIPT is run with sh; a sharing client (ControlMaster) keeps the old server's session until `ssh -O exit`. Package 8cbe195e.

## 2026-12-04 — README: building one package in the build container

A newcomer section, "Building one package, the easy way": from a fresh clone to one .pkg in the build container (`make tools`, `make recipes/<name>`), where it lands, how to stage it for pkg-smoke, and how to start a new package from a template. The old section is now "Building a package on your own host". Followed literally in a fresh clone: grep-2.5.1a-10.pkg came out equal to the published one, and a copied gzip recipe built after the SRCDIR and prototype edits the text names.

## 2026-11-30 — dropbear 2026.94-7: a remote command's PATH in the stock order (59e7920a, 03e95124, 84c7779c, 8ceb5568)

A command run with `ssh box command`, and the scp or rsync an ssh starts, gets a login's PATH order: stock /etc/profile's directories, /usr/amix/bin before /usr/bin, and /opt/amix/bin last. -6 put /opt/amix/bin first, so the packages' GNU tar, grep and ls won over the stock ones, and man, cc and make were wrong or missing. A server that is already running keeps the old list until `/etc/init.d/dropbear stop` and `start`, or a reboot (README, dropbear(8)). SOURCE_EPOCH is pinned to the -7 build: 408064 bytes, md5 3f568dd3. Rows on 1.1.3, k30 and k46: upgrade from -6, keys untouched, PATH and tools as a login, scp and rsync over ssh.

## 2026-11-28 — libsockfix 1.0-1 (60917820)

New package, set base: the stock libsockhost.so and libsockdns.so with _s_alloc_bufs freeing the buffer of a reused descriptor's link (55 bytes each). The stock library lost about 200 bytes per INET socket, accept or lookup and 4.4 KB per UNIX-domain socket until the program exited. postinstall re-links libsocket.so to the fixed file of its variant; removal rebuilds the stock bytes and link. Tested on both kernel lines with DNS on and off (20,000-operation soaks: no growth; CDE login; removal equal to the amix-system files). libsockfx-1.0-1.pkg md5 8da44c3da6188e59242cd03d76cdfea9.

## 2026-11-27 — libzz9k pins SOURCE_EPOCH; heirloom-tar README (68373307)

libzz9k 2.9.1-4 pins SOURCE_EPOCH to its published build's epoch (bytes unchanged, proven by rebuild), so every recipe under userland/packages now names its epoch; heirloom-tar's README says /opt/amix/bin is last on the login PATH, so a plain tar runs Heirloom tar.

## 2026-11-27 — ten more recipes pin SOURCE_EPOCH; CONTRIBUTING (eafaa881, 045f2e08)

acompat, amix-benchmark-gcc14, bzip2, gzip, less, prngd, pth, python3, rsync and zlib pin SOURCE_EPOCH to their published builds' epochs (bytes unchanged, proven by rebuild against the 1.1 catalog), so a docs-only commit can no longer move them; CONTRIBUTING.md gives the full pkgmeta index/fragments commands and the epoch rule.

## 2026-11-27 — seven published packages pin SOURCE_EPOCH (29e96a3b)

grep 2.5.1a-10, coreutils 5.2.1-6, diffutils 2.8.1-5, make 3.81-11, patch 2.5.9-9, tar 1.14-12 and vim 9.1.0000-6 pin SOURCE_EPOCH to their published builds' epochs, so a rebuild gives the published bytes again after a docs-only commit (246aad68) had moved them; no version or content change.

## 2026-11-27 — docs: /opt/amix/bin is last on the login PATH (246aad68)

/opt/amix/bin is last on the installed login PATH (firstboot's /etc/profile.d/opt-amix.sh), so names stock also has (tar, grep, diff, make, ls …) run the stock program; coexistence.md §3 and the package READMEs now say so and give the two ways to run ours: full path, or /opt/amix/bin first in the user's own PATH. No package changes.

## 2026-11-26 — x11contrib 6.0-1.s, xztop 1.1.1-3.s: shared variants; cde needs amix-base 1.0-38 (bea277de, 1cdd8cc0)

x11contrib 6.0-1.s and xztop 1.1.1-3.s are shared variants and the default; they load X11R6.3's shared libraries and need x11r6.3 6.3-15.s and amixrt 1.0-5, so installing or upgrading them over a static X11R6.3 lifts it in the same transaction. The static variants stay buildable with unchanged bytes (x11contrib e3e2bfbf, xztop a736ae57). cde 2.5.3-4.s needs amix-base 1.0-38 (dtlogin's local_uid root server line); apkg install cde lifts it. x11contrb-6.0-1.s.pkg md5 9139b006, xztop-1.1.1-3.s.pkg md5 bdeac944 (29184 bytes; static 807424).

## 2026-11-25 — x11r6.3, motif, cde: the shared variant is the default (eb8b5d65, c3d07d94, 54ff4b0c, 4f3a4abe)

x11r6.3 6.3-15.s, motif 2.3.8-3.s and cde 2.5.3-4.s are the default variant; the static one stays buildable with VARIANT=static, its bytes unchanged (x11r6.3 ed908516, motif 8932ed0c, cde cf062db0). The shared variants need amixrt 1.0-5; motif and cde also need the shared X11R6.3 (and cde the shared Motif) and regex 3.8-2, so installing CDE on a machine with the static X11R6.3 lifts it in the same transaction (apkg 0.3.14 or later). cde's build log no longer carries a shell trace.

## 2026-11-25 — cde 2.5.3-4 and 2.5.3-4.s: dtksh (4c0e3cfb, ad041a78, 7c2b0d30, 029f610a)

dtksh, the desktop Korn shell (ksh93u+m 1.0.3), ships with dterror, dtlp and dthelpgen. Its ksh93 is cross-built from probe answers recorded on Amix (dtksh/answers). Fixed in ksh93: a fault when a script starts with a file argument (52), a jump on an unknown bracket class (53), "//" paths for root (54); in dtksh: a buffer overflow at catopen (55); dtlp runs with its print options unset, quotes the banner title in its lp line and places its dialog cursor on the printer name it shows (56). The 68060 gate is clean in both variants. cde-2.5.3-4.pkg md5 cf062db0, 147689472 bytes; cde-2.5.3-4.s.pkg md5 a726c8c9, 37150720 bytes.

## 2026-11-23 — cde 2.5.3-3.s: the shared variant (0c787823, ff91ea75, 4be460a8, ee839398)

CDE's shared variant, on x11r63 6.3-15.s and motif 2.3.8-3.s: its libraries are position-independent with no text relocations. libgcc's __fixdfdi comes as a PIC copy, and libDtHelp and libDtSearch reach Amix's static libm through the program, which exports sin, cos, tan, log, log10 and sqrt (without them the runtime linker stops the program at the first call). Every program carries its own _XtInherit, and the C++ programs use the shared C++ runtime. The build refuses a library or program that breaks any of these. cde-2.5.3-3.s.pkg md5 328f1c8e, 35429376 bytes; the static cde 2.5.3-3 is unchanged (af40aab1).

## 2026-11-23 — cde 2.5.3-3: dtterm's terminal works (842d24ce, 6a53e2ee)

dtterm's pty now gets the terminal modules an SVR4 pty slave needs (ptem, ldterm), so the shell in it has a prompt, echo and output processing (patch 43). Built with gcc14-cross-amix 276ef49; the static build links the C++ runtime from its archive, and no program needs libstdc++, libjpeg or libregex at run time. The README counts 89 manual pages. cde-2.5.3-3.pkg sha256 c5c981f8.

## 2026-11-22 — x11r6.3 6.3-15, motif 2.3.8-3, regex 3.8-2: the shared variants (99a5f4e2, 2cd33e9d)

X11R6.3 and Motif build their shared variant with VARIANT=shared: x11r6.3 6.3-15.s, the client libraries (libX11, libXt, libXaw, libXmu, libXext, libSM, libICE and the rest) as plain shared libraries, each recording the libraries it calls, with libXtInherit.a, which gives every program its own _XtInherit for the stock runtime linker; and motif 2.3.8-3.s, libXm, libMrm and libUil shared, against it and regex. regex 3.8-2 adds libregex.so.1 beside the unchanged archive. The static x11r6.3 6.3-15 and motif 2.3.8-3 change only through the toolchain: gcc14 276ef49 exports environ from every program.

## 2026-11-22 — cde 2.5.3-2: App Builder, ttsnoop, a manual page for every program (b7b8fc6e)

CDE's App Builder (dtbuilder, with its code generator dtcodegen) and ToolTalk's message viewer ttsnoop are built. dtcodegen runs on the target, so the user-interface code it writes for them is replayed in the build from a recorded run on Amix, with the scripts to record it again. ttsnoop shows the session's messages in its panes and log: libtt no longer prints strings through printf's %C, and the panes run tail in the SVR4 form. Every program now has a manual page (89 in /opt/amix/man). dtdbcache starts when ToolTalk runs it with no arguments. The manual pages, help volumes and help compilers take their date from SOURCE_DATE_EPOCH, so a rebuild gives the same bytes. dtksh, dtinfo and dtdocbook are still to come.

## 2026-11-22 — x11contrib 6.0-1: xeyes and xedit (a1f7fa52)

New package: xeyes and xedit from the X11R6 contrib distribution, which X11R6.3 left out of its core tree, under /opt/amix/X11R6, statically linked with X11R6.3's libraries. xload is not included: Amix cannot give it a true load average (README).

## 2026-11-22 — x11r6.3 6.3-14: xrdb works with the stock cpp; x11perf, x11perfcomp and oclock (405b33f3)

xrdb hands the stock cpp its definitions as #define lines in the file it preprocesses, so COLOR, PLANES, CLASS and the rest reach resource files (the stock cpp dropped all but a few -D options). New: x11perf, the X server benchmark, with x11perfcomp to compare its results, and oclock; oclock's Clock-color resources are a configuration file.

## 2026-11-22 — cde 2.5.3-1 and libjpeg 9f-1: CDE built from upstream, static (80bad70a)

CDE 2.5.3 (cdesktopenv) built from the upstream release against X11R6.3 and Motif 2.3.8, its programs linked statically, for measurement and testing: dtlogin and dtsession, dtwm with the front panel, dtterm, dtfile, dtpad, dtcalc, dtcm, dtmail and the other desktop programs, ToolTalk and its types database (compiled to the bytes the box's own tt_type_comp writes), dtterm's terminfo entry (the box's own tic output), help volumes and manual pages. Under /opt/amix/dt with /usr/dt a link to it; a line "start dtlogin" in /etc/display starts the graphical login. The RPC servers rpc.ttdbserver and rpc.cmsd are off unless /etc/rc.conf turns them on (cde-rpc(1M)); dtspcd gets documented lines only. dtksh, dtinfo, dtappbuilder, ttsnoop and dtdocbook are not built yet; the README lists them as the work before CDE ships. libjpeg 9f (IJG), which CDE's help viewer links, ships its static library and libjpeg.so.9.

## 2026-11-20 — dropbear 2026.94-6, libzz9k 2.9.1-4: the gcc14 9d13dcd rebuild

The two remaining packages whose bytes change with gcc14-cross-amix 9d13dcd: dropbear (libtommath's multiplication routines and cli-runopts) and libzz9k (zz9k_host, and the zlib zz9k-test links); correct folds no longer made, nothing wrong as shipped.

## 2026-11-20 — new revisions for the gcc14 9d13dcd rebuild (b1cd8e67)

The packages whose bytes change with gcc14-cross-amix 9d13dcd, where fold-mem-offsets is off: amix-benchmark-gcc14 1.3-11, gzip 1.3.12-11, make 3.81-11, motif 2.3.8-2, python3 3.11.18-6, rsync 3.1.3-5, tar 1.14-12, vim 9.1.0000-6, x11r6.3 6.3-13, xztop 1.1.1-3, zlib 1.2.13-11. A unit-by-unit comparison with the c806d49 build found only correct folds no longer made and PR 126121's bit-operation rewrites at sites bounded to bits 0–7; no shipped code had a wrong fold.

## 2026-11-19 — motif: makestrs with X11R6.3's headers (e07ca8d6)

The build's makestrs tool takes X11R6.3's <X11/Xos.h> instead of the build host's; make dist's container has no X headers. The package is unchanged (2.3.8-1, the same bytes from the container).

## 2026-11-19 — regex 3.8-1, new (d1b71c2a)

Henry Spencer's POSIX regular expression library (alpha3.8, unaltered) under /opt/amix: libregex.a and regex.h provide regcomp, regexec, regerror and regfree, which Amix's libc lacks, with regex(3) and regex(7). Upstream's regression tests pass on both kernel lines. CDE links it.

## 2026-11-19 — motif 2.3.8-1, new (21df6e81)

The Open Group's Motif 2.3.8 under /opt/amix/X11R6, built against x11r6.3: static libXm, libMrm and libUil with headers, mwm with system.mwmrc, uil, xmbind and the manual pages. Printing (XmPrintShell through X11R6.3's libXp) is on; Xft, UTF-8, PNG and JPEG are off, as X11R6.3 has none of them. Three patches: wml without the .wmd target in all, TextF without wchar.h, the manual pages' NAME lines.

## 2026-11-19 — rebuilt with gcc14-cross-amix c806d49 (71a0ee56)

gcc14-cross-amix release-1.1 (c806d49) lists library names first in .dynstr. New revisions of the 23 packages that link programs or shared objects: acompat 0.1-10, amix-benchmark-gcc14 1.3-10, bzip2 1.0.8-5, cdfs 1.1.0-2, coreutils 5.2.1-6, diffutils 2.8.1-5, dropbear 2026.94-5, grep 2.5.1a-10, gzip 1.3.12-10, heirloom-tar 070715-2, less 704-10, libzz9k 2.9.1-3, make 3.81-10, patch 2.5.9-9, prngd 0.9.29-5, python3 3.11.18-5, rdate 1.11-3, rsync 3.1.3-4, tar 1.14-11, vim 9.1.0000-5, x11r6.3 6.3-12, xztop 1.1.1-2, zlib 1.2.13-10. ncurses and pth (static archives only) are unchanged.

## 2026-11-16 — x11r63 6.3-11: xinit catches SIGTERM (b62cc2ca)

Patch 34: a TERM to xinit runs the same shutdown as a hangup, ending the session and the server, instead of killing xinit alone. Only bin/xinit's content changes against 6.3-10.

## 2026-11-16 — x11r63 6.3-10, prngd 0.9.29-4 (ba372462..ec554da4)

x11r63 6.3-10: the RTG layer is card-neutral (rtgCardOps). The server is Xrtg; Xzz9000 and X are links to it. New options: `-card` (zz9000, va2000, auto) and `-dev` (the card's device node). Adds the MNT VA2000 driver from xrtg-amix (pin 552968e); its probe asks the kernel driver, so a ZZ9000 node is never taken for a VA2000 and nothing is mapped or written on a refused node. The X configuration files are conffiles: an upgrade keeps edited files and puts the new version beside them as `.new`. prngd 0.9.29-4: prngd.conf is a conffile. Packages: x11r63-6.3-10.pkg sha256 1e417da0…, prngd-0.9.29-4.pkg sha256 960c7c8e…; two rolls byte-identical. Run in emulation on both lines as an upgrade from 1.1 with APKG 0.3.11 and with 0.3.13: files kept, pkgchk clean, the three server names come up, 72704 drawing cases with 0 bad. Against 6.3-8 the server is 6608 bytes larger in memory and x11perf is within run-to-run noise. Not yet run on a real VA2000.

## 2026-11-07 — ftpdfix 2.1-1 (98c0777, 19c9f87)

New base package: the stock /usr/sbin/in.ftpd with 230 bytes changed so a download (RETR, LIST, NLST) no longer loses its last bytes while the server reports 226. The server half-closes the data connection with the SI_SHUTDOWN ioctl, reads non-blocking until the client's EOF (at most 60 s by time(), 20 ms naps; poll reports POLLERR after a half-close), then closes. The active path's SO_LINGER {1,60} setsockopt is skipped. The new routine sits in the unreferenced _putspent. Built from amix-system debb2e1 (STOCK_PATCHED, stock sha256 29048aef…, patched 6a7c4021…); man page ftpdfix(1M) for in.ftpd; essential; net keeps its claim on the path. Measured in emulation: PASV downloads at MSS 1360 short 13/20 stock, 0/20 fixed, on both -77 and -66; PORT 0/20 both; a client that never closes is let go after 59.8 s; throughput unchanged.

## 2026-11-06 — pth 2.0.7-3, python3 3.11.18-4 (f60a783..926b67d)

pth 2.0.7-3: on Amix, connect finishes before it returns, and a refused one gives ECONNREFUSED. recv and send no longer hit libsocket's NULL-address fault. send goes through write(2), so data that did not fit is no longer counted as sent and lost. poll no longer peeks at listening sockets, which broke accept with EINVAL.

python3 3.11.18-4: the socket, resource and unicodedata modules. Needs pth 2.0.7-3; net.py tests sockets on the box.

## 2026-11-06 — vim 9.1.0000-4 (277c90b, 6dcebe1)

When a line can't be read back, the write now stops instead of writing "???" lines; under vim -es, errors also go to stderr; the undo save refuses an impossible line length; the swap file uses 8 Kbyte pages on Amix, so it no longer reads back wrong (E317, a crash or a wrong file) on a kernel without the ufs rwip fix.

## 2026-11-06 — libcfix 2.1c-2 (4581457, 925680a)

The README says to install with `apkg`, not the stock `/usr/sbin/pkgadd`, which stops with "interaction required" over the stock library; the installer installs it with the base set; `pkgchk` is clean for both core and libcfix. The library is unchanged. docs/WHATS-NEW.md names libcfix in the base set. vim stays 9.1.0000-2 (the -3 commits are reverted).

## 2026-11-06 — libcfix 2.1c-1 (a844ad7)

New, base set, essential: the stock /usr/lib/libc.so.1 with two allocator faults fixed in place (64 bytes, sha256-gated from system/). A realloc whose heap growth failed left the live block on the free list, so later mallocs returned memory inside it (corrupted vim's file buffers; crashed stress loads). A malloc or realloc of 2 GiB or more now fails instead of shrinking the heap under live data. Removing the package keeps the fixed library (core owns the path).

## 2026-11-05 — amix-benchmark 1.3-3 and x11r63 6.3-8 (bda8d29, 9ae3885)

amix-benchmark 1.3-3: built here from src/ with the period toolchain, stripped, no build date, reproducible. Rebuilt binaries differ from the published 1.3 in `_lib_version` and the addresses it shifts. Man page and NOTICE added.

x11r63 6.3-8: fonts.dir and the xkb .dir listings sorted with LC_ALL=C, so the package no longer depends on the build's file system. Scaled requests in misc now always resolve the same way.

## 2026-11-04 — rdate 1.11-2: a polite SNTP client (deed3a9)

A silent server is asked at 0, 2 and 6 s per try instead of every 0.6 s, so 6 datagrams per silent server per run at ntpsync's defaults (49 before). A reply to any datagram of the try counts, however late, and the first good one ends the try; before, a reply 1 s late or more never set the clock. A kiss-o'-death or unsynchronised reply is not asked again. Exit status 4 under -n is documented to include no route and a closed port.

## 2026-11-04 — dropbear: tests share no connections; hardware timings (0111e3e)

tests/host.sh passes `-o ControlMaster=no -o ControlPath=none` beside `-F /dev/null`, so every login and timed handshake is a connection of its own. README: the A4000 68060 hardware row for 2026.94-3, key exchange 1.5–1.9 s (5.2–5.4 s with -1), scp 171–175 KB/s. Package unchanged.

## 2026-11-04 — rdate 1.11-1, new in the base set; dropbear 2026.94-4 (ab9d403, b4d4ca7)

rdate: openrdate's rdate as /opt/amix/sbin/rdate. It sets the clock by SNTP (-n) or RFC 868, as a step or slewed with adjtime (-a). Every try is bounded by -t (default 15 s, the name lookup included, which runs in a child killed at the bound) with -r retries (default 1); several servers are tried in order, and the exit codes name the failure. The SNTP arithmetic is fixed point, with no FPU instructions, and right across 2036. No config file; the base system's ntpsync runs it. rdate(1M).

dropbear 2026.94-4: with dropbear_rsa=yes the server starts as soon as the ed25519 host key exists, and the RSA key is made afterwards in the background at low priority, then the server restarts with both keys (before, the 900 s bound killed the RSA run on every boot and SSH never came up). /etc/dropbear/keygen.pid lets stop end the key run at any stage; a start after a dead run ends its leftover dropbearkey; the run survives the end of the login that started it. dropbear_keytime defaults to 86400 s.

## 2026-11-03 — dropbear 2026.94-3: in the base set (4f332a8)

dropbear moves into the base set, so every install has an SSH server, on unless /etc/rc.conf says dropbear=no. A first start with no host key makes it and starts the server in the background (rc_bg, bounded by dropbear_keytime=, default 900 s), so the boot is never held; keys are written under a new name and renamed when complete, and no host key is ever shipped. dropbear(8) documents the boot keys, the rc.conf switches and that root may log in by password (empty passwords refused). Proven on fresh installs on the 060 and 030 rows and by the full acceptance against OpenSSH 10.2.

## 2026-11-03 — dropbear 2026.94-2: curve25519 and Poly1305 without 64-bit multiplies (30811c1)

The curve25519/ed25519 field arithmetic (patch 06) and Poly1305 (patch 07) are built from 16×16 MULS.W/MULU.W products instead of libgcc __muldi3 calls: same outputs, constant time. In emulation X25519 and Ed25519 are about 3× faster, Poly1305 1.8×, the server's crypto per connection drops from 5.4 s to 1.9 s and an SSH handshake takes about 4 s instead of 7.8 s. Proven by differential tests, the RFC 7748/8032/8439 vectors on the 060 and 030 rows, and the full acceptance against OpenSSH 10.2 (43/43 on each row).

## 2026-11-03 — cdfs 1.1.0-1, new in set base (e274300, 7338443)

/usr/lib/fs/cdfs/mount, the mount helper for the cdfs CD filesystem, built with GCC 14 from amix-cdfs 215936f, and the mount point /cdrom, with the paths, modes and owners of the earlier hand-staged cdfs 0.1 package; mount_cdfs(1M). The filesystem itself is the cdfs-k30/cdfs-k46 kernel module. Mount, list, refused second mount and umount proven on k30 and k46 with a CD on the Z3660 SCSI.

## 2026-11-02 — dropbear: hardware timings (54140f8)

README Acceptance adds the hardware figures: on an A4000 with a 68060 at 80 MHz, key exchange takes about 5 s and login plus one command 5.6 s; package bytes are unchanged (dropbear-2026.94-1, md5 d87bc85e).

## 2026-11-02 — amix-benchmark-gcc14 1.3-9 (5b25a3e)

Built with gcc14-cross-amix dcfd12d; the programs are unchanged, and BUILD-INFO and PROVENANCE name the new toolchain. md5 679b6c1d.

## 2026-11-02 — x11r63 6.3-7: font path setup with fewer FPU instructions (bbb87b0, 17c95e6)

The X server sets up its font path with about half the floating-point instructions (a rounding cache, the dpi test in integers), with the same font list and font properties; a 68LC060 is ready in about 24 s instead of 44 s. Package md5 56193e62.

## 2026-11-02 — x11r63 6.3-6: X built with fork, not vfork (c3abeff, 443fe46)

x11r63 6.3-6 builds X with fork instead of vfork (amix.cf HasVFork NO, patch 27). xinit's vfork child rewrote the parent's libc signal table, so xinit died with a Bus Error when the server became ready; X now starts through xinit/xstart on metal (A4000D 060). Xzz9000 is unchanged; xinit dab346c0…; package md5 2ed3a8f3.

## 2026-11-02 — x11r63 6.3-5: credits for the server's parts (9c7315d, a4aa387, 7889823)

x11r63 6.3-5 credits the server's parts: LICENSE.ddx carries Antti Sokero's MIT notice for the rtg/ layer and the ZZ9000 driver (based on his xrtg-amix), one section per part, and the rtg/ sources gain provenance headers (patch 26). Xzz9000 is byte-identical to 6.3-4 (sha256 20d4c654…); package md5 0b03c5a8. man-pages.md documents MAN_REPLACES.

## 2026-11-02 — heirloom-tar: replaces.d from MAN_REPLACES (ee8fb31)

replaces.d/heirtar is written from MAN_REPLACES ("/usr/sbin/tar 1 heirloom-tar") by amix_man_replaces; pkgmeta counts /usr/sbin/tar as documented, and the package bytes are unchanged (heirtar-070715-1, md5 d27bb2c4).

## 2026-11-02 — manpages.sh writes replaces.d (7cf3775)

manpages.sh's amix_man_replaces writes replaces.d/<PKG> from MAN_REPLACES, refusing a page that is not staged.

## 2026-11-02 — pkg-smoke uses apkg's pkgadd; man directory attribute documented (59d87dc, 1a67187)

- pkg-smoke's guest.sh uses /usr/apkg/bin/pkgadd when it is installed, else the stock pkgadd.
- docs/man-pages.md: the shared man directories are 0755 root sys in every package.

## 2026-11-02 — x11r6.3 6.3-4, pth 2.0.7-2, python3 3.11.18-3 (packages, ..eb26631)

- x11r63 6.3-4: the ZZ9000 server's GC clip is bounded and keeps the client clip, pixmaps over 32767 are refused, keycodes start at 8, the switch-key filter keeps releases, key repeat has one source, the Paula bell needs -audiobell, blitter batches follow the driver's count, only the framebuffer is mapped, ZZ9K-SOFT3D and MIT-SHM are gone, the screen runs on cfb16 with the card blitter and installs its own TrueColor colormaps, Xzz9000(1) is new, and the package ships its copyright notices. Emulated 030 and 060 rows: scroll and copy about +61%, text 13-14x.
- pth 2.0.7-2: pthread_once waits on a condition (EDEADLK on recursion); errno is kept across switches.
- python3 3.11.18-3: a computing thread hands over the GIL on a CPU-time timer; the port adapters ship their MIT notice.

## 2026-11-02 — dropbear 2026.94-1 and heirloom-tar 070715-1 (e7eaf40..51ba153)

- dropbear 2026.94-1: the SSH server and client (dbclient/ssh, scp, dropbearkey) as one 285 KB binary, the lightest secure algorithm set measured on the 030 and 060 (mlkem768x25519 and curve25519 key exchange, chacha20-poly1305, ed25519 host key made at first start), boot script on rc.subr. Two SVR4 fixes: TCP connect under O_NDELAY, and ptys from /dev/ptmx with the STREAMS modules pushed in the session's child (controlling tty, window size, terminal modes). md5 d87bc85e.
- heirloom-tar 070715-1 (heirtar): Heirloom Toolchest tar replaces the 1992 /usr/sbin/tar, essential, never removed. Owner names map to local ids as stock did; absent or empty names keep the numbers instead of crashing; GNU long names and pax are read; sizes written through a correct %llo. man tar shows heirloom-tar(1) through replaces.d. md5 d27bb2c4.

## 2026-11-01 — libzz9k 2.9.1-2 (99886d9, 1ded317)

AUTO calls take only a board's success and decide any other board answer with zlib, so every stream has one answer; ZZ9K_INFLATE_BOARD keeps the board's status. AUTO runs a source shorter than ZZ9K_INFLATE_BOARD_MIN (1024 bytes, settable with zz9k_inflate_threshold) in software.

## 2026-11-01 — libzz9k 2.9.1-1 (721b61e)

libzz9k 2.9.1-1, the ZZ9000 SDK v2 host library for Amix (GPL-3.0-or-later): the SDK's host API over /dev/zz9ksvcN, a pool of the boards, and zz9k_inflate (raw deflate, zlib, gzip) on a board or with zlib, with the same result either way.

## 2026-11-01 — xztop 1.1.1-1; manpages.sh skips replaces.d (104385a, 0f89d15)

- xztop 1.1.1-1: the Z3660/ZZ9000 sensors in an X window, from the z3660rtg fork, statically linked with X11R6.3.
- manpages.sh's amix_man_whatis skips /opt/amix/man/replaces.d, amix-base's table of replaced stock binaries.

## 2026-11-01 — revisions for gcc14-cross-amix 43825b2; LICENSE.amix (fded5b3)

Every gcc14 package takes a new revision for gcc14-cross-amix 43825b2 (libamixrt; each program gains the library-constructor runner): acompat -9, amixbch14 -8, bzip2 -4, coreutils -5, diffutils -4, grep -9, tar -10, gzip -9, less -9, make -9, patch -8, prngd -3, python3 -2, rsync -3, vim -2, x11r6.3 -3, zlib -9. Packages with files of ours ship doc/<pkg>/LICENSE.amix.

Commit hashes cited in entries dated before 2026-10-13 refer to the pre-public development
history, which the maintainer keeps; they are provenance, not links into this repository's history.

## 2026-11-01 — amix-benchmark-gcc14 1.3-7 (549e7b3)

BUILD-INFO and PROVENANCE name gcc14-cross-amix feec32e; the binaries are unchanged. amixbch14-1.3-7.pkg md5 421c0a37,
130 560 B.

## 2026-11-01 — recipe scripts guard deletes; package epochs pinned (585c616, f0cdf7d)

Recipe scripts guard every rm and cp on a variable path with ${var:?}. SOURCE_EPOCH in package.sh keeps each affected
version's bytes (coreutils, ncurses, prngd, python3, rsync, tar, vim, x11r6.3): container rolls before and after are
byte-identical.

## 2026-10-31 — amix-benchmark-gcc14 1.3-6, built with gcc14-cross-amix f40055b (2642778)

The binaries are unchanged; BUILD-INFO and PROVENANCE name the new toolchain. amixbch14-1.3-6.pkg sha256 542ae027,
130 560 B.

## 2026-10-31 — x11r6.3 6.3-2: the default font path is the shipped fonts; reproducible PCF fonts (3ec3b3b, e613fc8, e841994, 7188471)

The server's default font path is the three shipped font directories (misc, 75dpi, 100dpi), so Xzz9000 starts
without -fp; the old path named Speedo and Type1, which are not shipped. bdftopcf starts from a zeroed font record,
so the PCF fonts are the same on every build host. The FPU line now reads: needs an FPU or the kernel's FP
emulation (68LC040/68LC060: emulated, slow, untested on 1.1). Recipe text names the rules directly instead of the
former repository's plan ids; the build checks' D3 label is now pwgr.

## 2026-10-31 — recipes, READMEs, docs and changelog text state facts without internal ids (c2f4c6d, 13c539e, 5d48620, 547e3ea)

package.sh headers, READMEs, docs, tool comments and x11r6.3's patch 00 comments reworded; .gitignore lists build
output only. No code changes: x11r6.3's 31 ELF files are byte-identical. The packages whose recipe directory changed
re-roll with new timestamps.

## 2026-10-31 — x11r6.3: no host X tools; a reproducible datastream (d138422, 4e57efa)

The xkb .dir listings and the fonts are made by this tree's own xkbcomp, bdftopcf and mkfontdir built for the build
host, never the host's X install; the PCF fonts carry Amix's MSB-first layout. A BDF without DEFAULT_CHAR gets no
default character (patch 13, ours: bdfReadFont left stack bytes there, a real bug in the shipped font code too).
Two container rolls are byte-identical (md5 bf1ae510).

## 2026-10-31 — x11r6.3 6.3-1 and python3 3.11.18-1 (c89f201..b7adfc5)

- x11r6.3 6.3-1 (new, PKG x11r63, set extra): X11R6.3 under /opt/amix/X11R6 (/usr/X11R6 links to it), with the
  Xzz9000 server for the ZZ9000/Z3660 RTG (isoriano's Amiga DDX), static Xlib/Xt/Xaw/Xmu/Xext/SM/ICE, xinit, xdm,
  twm, xterm, the standard clients with smproxy, iceauth and rstart, fonts, rgb.txt and XKB data;
  /etc/profile.d/x11r63.sh. Our own amix.cf platform; gcc 14 prototype patches (strict-clean); five files built
  with -fno-jump-tables so the 060 gate proves every table. Needs an FPU and a UFS root.
- python3 3.11.18-1 (new): Python 3.11 under /opt/amix with pth threads and zlib; isoriano's cpython port patch plus
  our 02-04 (Py_UNREACHABLE, a FormatEx switch, ll/z formatting via snprintf); PYTHONHASHSEED=0 fallback when
  /dev/urandom is unreadable. Needs an FPU and a UFS root. On the emulated 68030 + 68882: python3 11/11, vim PASS.

## 2026-10-31 — pth and vim use amix-decls.h; INDEX lists dhcp-client 1.0-3; python3 held (d867983..c7b9d90)

pth and vim take readv/writev and isinf from amix-decls.h (their local headers dropped); vim's jump tables are back
(scan060-g14 8bfb296 sizes them). INDEX lists dhcp-client 1.0-3. python3 is held back (its recipe is added and
reverted in this range) until the 060 gate can size its tables.

## 2026-10-31 — prngd 0.9.29-2; INDEX lists syslog (c0230bd, 4bfe915)

prngd 0.9.29-2: LICENSE names the tarball's own terms (the author's permissive notice for the whole; BSD-4-Clause-UC
only for bsd-daemon.c; BSD-3-Clause for prngd-ctl.c; sha1.c's free-use notice); payload unchanged. INDEX/cats/deps/sets
list syslog 1.0-1 (system, set base, depends on amix-base); 20 packages.

## 2026-10-31 — vim 9.1.0000-1; INDEX lists amix-base 1.0-10 (ed7e9ea, eb67143, 4687423, 11780fe)

vim 9.1.0000-1: terminal only, normal features, ncurses 6.6 static; vim with ex/view/vimdiff/rvim/rview as hard links,
xxd, the runtime in /opt/amix/share/vim/vim91, man pages, on-box smoke. UFS-only (112 runtime names over 14 bytes,
APKG_FSTYPE=ufs). Patch 01 (ours): vim_snprintf formats long long through libamixc99's snprintf, because Amix libc
printf reads ll as l. :version records no build host, user or path. vimtutor not shipped. Configured after isoriano's
port (credited). INDEX.md lists amix-base 1.0-10.

## 2026-10-31 — pth 2.0.7-1; ncurses fetches from upstream (a4b15b6, 463b9fd)

pth 2.0.7-1: static libpth.a and libpthread.a (pthread emulation) with headers and pth(3)/pthread(3), the mcsc machine
context, isoriano's three patches (errno across switches, public timespec, yielding pthread_once; credited, unchanged).
ncurses fetches from ftp.gnu.org with the amix-distfiles copy as fallback (same pin).

## 2026-10-31 — ncurses 6.6-1 (783d34b, a8b7b71)

Static libncurses/form/menu/panel with headers in /opt/amix/include/ncurses; narrow characters; reads the stock
/usr/share/lib/terminfo; no programs and no terminfo db installed. Configured after isoriano's amix-userland port
(credited); ac_cv_func_tsearch=no for AMIX's non-const twalk. Source pinned by sha256 at the amigaux/amix-distfiles
release URL, with the upstream origin in package.sh and README. The first of the X11/CDE set.

## 2026-10-31 — INDEX lists amix-base 1.0-9 (31e0ec8)

INDEX.md regenerated; it lists amix-base 1.0-9.

## 2026-10-31 — INDEX lists amix-base 1.0-8 and dhcp-client 1.0-2 (e172bf7)

INDEX.md regenerated; it lists amix-base 1.0-8 and dhcp-client 1.0-2, both now toolchain gcc14.

## 2026-10-31 — INDEX lists amix-base 1.0-6 (ab460d6)

INDEX.md regenerated; it lists amix-base 1.0-6.

## 2026-10-31 — prngd 0.9.29-1 moves in (d09d080)

prngd 0.9.29-1 moved in from amix-packages (3208937): GCC 14, STYLE=make, the two Amix patches, prngd.conf and init
script, the on-box smoke. Man pages in the amix layout: upstream prngd(1) plus a new prngd-ctl(1), whatis.d/prngd. The
binaries are byte-identical to the build tested on 2026-10-31. It needs a kernel with the freeq guard (quirk 92), which
every 1.1 kernel has; it ships in 1.1. 16 packages.

## 2026-10-31 — INDEX lists amix-base 1.0-5 (725ebc2)

INDEX.md regenerated; it lists amix-base 1.0-5.

## 2026-10-31 — INDEX and conf list dhcp-client and amix-base 1.0-3 (2bee88d)

INDEX.md and conf/{names,cats,deps,sets}.conf regenerated: they list dhcp-client 1.0-1 (dhcpc, network, set base,
depends on amix-base) and amix-base 1.0-3, from userland/base/pkg. 15 packages.

## 2026-10-31 — INDEX and conf list amix-base (92efd91)

INDEX.md and conf/{names,cats,sets}.conf regenerated with the multi-root pkgmeta; they list amix-base (amxbase, system,
set base) from userland/base/pkg. 14 packages.

## 2026-10-30 — patch names /usr/bin/patch in SYSTEM_PATHS (3799b4a)

Ready for build/pkg's SYSTEM_PATHS check; pkginfo, INDEX.md and the package are unchanged, so no revision bump.

## 2026-10-30 — pkg-smoke runs the older recipes' smoke tests (2e08db2)

pkg-smoke runs each smoke.sh where it expects to run (beside its fixtures for gzip, grep, less, make, patch and tar),
builds host fixtures with tests/mkfixture.py and brings out.tar home; tar's new host half reads the box's archive
with the host tar. All 13 current revisions install, check, smoke and remove cleanly in one run on the emulated 68030.

## 2026-10-30 — man pages in /opt/amix/man with whatis.d; 13 revisions (7feb82c..102cd9e)

Every package's pages move to /opt/amix/man/<sect>/<name> with whatis.d/<PKG> (tools/manpages.sh, docs/man-pages.md,
the contract shared with userland/base): grep -8, gzip -8, less -8, make -8, patch -7, gtar -9, zlib -8, acompat -8,
amixbch14 1.3-5, bzip2 -3, diffutil -3, rsync -2, coreutil -4. New pages tar(1), acompat(3) with nine aliases,
acompat-test(1), zlib-test(1), amix-bench-g14(1); bunzip2/bzcat/bzip2recover aliases. less -8 ships the troff
sources (-7 shipped pre-formatted pages). All 129 pages render through the stock nroff on the emulated 68030; other payload files are
unchanged. amix-benchmark-gcc14 refuses a home path or build host in its payload (abebb49); pkg-smoke installs and
checks a package without a smoke test (d41d0bb).

## 2026-10-30 — §10.9 categories as new revisions; amix-benchmark-gcc14 converted; pkg-smoke from out/pkg (12c7e08 … 6ab6a35)

gzip 1.3.12-7 and gtar 1.14-8 file under archive, zlib 1.2.13-7 and acompat 0.1-7 under library (acompat's
description names libamixcompat); payloads identical to the previous revisions except acompat's embedded version
string. amix-benchmark-gcc14 converted (1.3-4 unchanged). pkg-smoke stages from out/pkg. All built on the container
gcc14 pin; the other gcc14 packages rebuild byte-identical there and keep their revisions. Not published.

## 2026-10-30 — the recipes converted to the §10.9 shape (20c8a84 … 0be17e7)

Docs for the amix home; $COMMON paths for the amix harness. grep, gzip, less, make, zlib (STYLE=hooks), tar, patch and
acompat (directory renamed from libamixcompat so the catalog name stays acompat) take package.sh and hooks, each proven
against its recorded build: payload sha256 and modes equal, pkginfo byte-identical, pkgmap equal with the build-time
mtimes masked, .a files equal member by member. diffutils, bzip2, coreutils and rsync re-proven. amix-benchmark's
sources are in src/ (from kerntools, byte-identical, scanned); the published period amixbench 1.3 stays built outside
amix. No revision changed; nothing published.

## 2026-10-30 — moved into amix userland/packages; INDEX.md and conf fragments (5649328, d2ee2b1)

amix-packages master 5cc0e5d moved in by a filter-repo rewrite (197 commits kept, 61 pruned; map in
docs/history-map.txt); the registry, roadmap, publish records, kernel-space and held recipes stay in the old repo; the
shared harness is build/pkg/common. pkgmeta generates INDEX.md and conf/{names,cats,deps,sets}.conf from the recipes.

## 2026-10-30 — prngd 0.9.29 recipe, held on a kernel bug (cc61d24)

Built and gated; stock pkgadd/pkgchk/pkgrm rc 0. Amix AF_UNIX fix: DONT_CHMOD_SOCKET honoured (chmod on a bound
socket's FIFO makes connect fail ENOTSOCK). prngd traffic while it gathers panics the stock k30 kernel in queuerun (a
deferred STREAMS put through a garbage qi_putp); the kernel fix is routed. Not published.

## 2026-10-30 — kernel-k30-m k30.1.3.261030-56 (611ddc5, 547e801)

The k30 cut 68030-261030-56 from amix 4fc583f with kzero (quirk 90), ufs tail zeroing (quirk 91; the ufs
module from the cut's qz/ufs.exp) and the sendsig FPU gate (quirk 74). kabi k30.1.3 unchanged. Both fs modules rebuild
byte-equal. 1883136 bytes, md5 aa9714d9. dlm-src.sh builds kits from an amix commit. Not published.

## 2026-10-30 — no bench addresses in tracked files (43408a8)

Docs and tests use TEST-NET-1 (192.0.2.1); the smoke harnesses take the guest and bridge from rig-slot.sh env, with no
literal default. privacy-check --tree HEAD: 0 hits. perl smoke 53/53 and rsync pkg-smoke re-run PASS.

## 2026-10-30 — perl 5.8.9 recipe, roll held on the s5/UFS decision (5f1ac42, d07b517, eeac483, 931b691)

Configure measured on the box, GCC 14 cross build with a host perl, stock libm.a with matherr as shipped.
On the emulated 68030: perl core suite 227/231 scripts (68673 tests), smoke 53/53. amix-decls.h prototypes (socketpair, netdb
set/end*ent, munmap, isnan, _sysconf); scan060-g14 sizes mask- and entry-bounded switch tables (self-test 19/19);
pkgbuild.sh STYLE=hooks. No .pkg rolled; not published.

## 2026-10-30 — quirk 90 worked around in the landed packages (cad15e4, 97bbcf1, cbd8c25)

The stock-kernel ftruncate panic (grimoire quirk 90) reached dd seek=, sparse cp/mv/install and tar -b 1 --delete on the emulated 68030.
recipes/common/amix-ftruncate.c: a strong ftruncate that cuts block-aligned and rewrites the tail. coreutil 5.2.1-3
links it in all 86 programs; copy.c writes the trailing NUL instead of write+ftruncate (patch 08); stat sizes without a
run-time %llu (patch 09). gtar 1.14-7: gnulib's F_FREESP path cuts aligned. On the emulated 68030: coreutils smoke 102/102 (d418b45e),
gcc14-smoke PASS with the delete case (gtar 44e79c67). The published period gtar 1.14-2 keeps the hazard. Not published.

## 2026-10-30 — rsync 3.1.3; seteuid/setegid declared; pkg-smoke host side (0814dda, 3676e4a, e7ac916)

rsync 3.1.3-1 (gcc14, /opt/amix, protocol 31, bundled zlib/popt/getaddrinfo). Patch 01 works around a stock-kernel
panic (ftruncate shrinking a file past its direct blocks inside its last block, grimoire quirk 90): --inplace cuts at
the block boundary and rewrites the tail. Patch 02 parses dotted quads before gethostbyname, which AMIX's fails on.
Daemon defaults to nobody/nobody. The emulated 68030 against the host's rsync 3.4.1: smoke 44/44; pkg 192e5bbe / 685568 B.
amix-decls.h declares seteuid/setegid; pkg-smoke runs an optional per-package tests/host.sh. Not published.

## 2026-10-30 — gcc14 re-pinned to amigaux/gcc14-cross-amix b51ff39; the gcc14 set re-minted (a6b124c, d53600f)

Public pin b51ff39: cc1 unchanged (9635f67e); libgcc and libamixc99 rebuilt under -mno-strict-align (specs 45f46859
adds the default). Every package object is byte-identical to the cf461e3 build; a relink with the old runtime reproduces
the old executables, so every new byte is runtime. One name = one byte set, so all twelve take a new revision: acompat
0.1-6, zlib 1.2.13-6, gzip 1.3.12-6, patch 2.5.9-6, gtar 1.14-6, grep 2.5.1a-7, less 704-7, make 3.81-7,
amix-benchmark-gcc14 1.3-4, diffutils 2.8.1-2, bzip2 1.0.8-2, coreutils 5.2.1-2. gcc14-smoke PASS on the emulated 68030 (all checks EQUAL,
dhry 151514/s, paranoia 24/24); pkg-smoke diffutils 24/24, bzip2 23/23, coreutils 95/95. Not published.

## 2026-10-29 — coreutils 5.2.1; MAKE_CFLAGS and a NEEDED-aware undef gate (c728391, 53707ec, d512466, c62ec2f)

coreutil 5.2.1-1 (gcc14, /opt/amix): 86 programs + groups incl. md5sum/sha1sum, no libm; date -u fixed for AMIX libc
writing into the TZ string; smoke 95/95 on the emulated 68030, stock pkgadd/pkgchk/pkgrm clean; pkg 81300da8 / 3567104 B. pkgbuild.sh gains
MAKE_CFLAGS and an undef gate over every NEEDED object; amix-decls.h declares getrlimit/setrlimit; scan060-g14.py sizes
cmpa-bounded switch tables (self-test 18/18). Not published.

## 2026-10-29 — bzip2 1.0.8; the interim driver is recipes/common/pkgbuild.sh with STYLE=make (3810e35, 343a4b5, 702b57c)

bzip2 1.0.8-1 (gcc14, /opt/amix, category archive): bzip2recover's 64-bit offsets formatted by hand, Bourne-shell bzgrep
and bzdiff, the -v report out of line so compression runs no FPU instruction (FPU-less LC040/LC060). Smoke 23/23 on the emulated 68030 with
upstream's test vectors; stock pkgadd/pkgchk/pkgrm clean; pkg 65e99c40 / 221696 B. amix-decls.h declares fchmod. 343a4b5
builds only with 702b57c's STYLE=make. Not published; cats.conf needs archive and utility before a publish.

## 2026-10-29 — diffutils 2.8.1, the first package in the §10.9 shape (ac02f0f, 209d712, 61a4761)

diffutil 2.8.1-1 (gcc14, /opt/amix), built by the interim driver recipes/common/style-configure.sh with the on-box
smoke runner tools/pkg-smoke; smoke 24/24 on the emulated 68030, stock pkgadd/pkgchk/pkgrm clean; pkg 2fed5ef9 / 213504 B. scan060-g14.py
keeps no stale unsized-table verdict after a re-sync, self-test 17/17. Not published.

## 2026-10-29 — gcc14 re-pinned to the compiler rebuilt from cf461e3 (e42cb91)

AMIX_GCC14_PINS: cc1 9635f67e, libgcc.a e7efa6e6, libamixc99.a 0dd88b3a (were d4933e78, 5d814507, c73ccc17); specs
unchanged. The rebuilt compiler's generated code is byte-identical to the old one's (105/105 objects); the hashes differ
only by embedded paths, DWARF and ar timestamps. Gate 16/16. No package re-mint.

## 2026-10-29 — recipes find their inputs in the new workspace (b5f765b, a0ff4ef)

k46 cuts are read from amix-040-060-port/build/cuts, k30 cuts from amix-kerntools/build/cuts (kernel-k46, -k46-m,
-k30, -k30-u, -k30-m, kbuildid-selftest, kspace-roundtrip). z3660rtg's check-only monsw dependency points at the
retired stand-in's new name (pins aa7aace6, bf902e40 unchanged). dlm-src.sh reads dlm and modules from the amix
monorepo; pre-move commits archive to identical trees. 34/34 pins verified, round trip 253/0; no pinned bytes changed.

## 2026-10-28 — the kspace catalog of record is fff860dc (b1f564f4 + kern30m k30.1.3.261028-22, kern46m k46.1.3.261028-61, kbootset -24, loader-amix -10, paula-k30/-k46 1.0.0-1), proven in emulation (kerntools 82f7da2); b1f564f4 kept at superseded/repo-20261028-1602; round trip 253/253 with upgrades from all four superseded roots (7292a37) — not published

## 2026-10-28 — candidate kernel-space root fff860dc (b1f564f4 + the kabi 1.3 set), not promoted, not published: kern30m k30.1.3.261028-22, kern46m k46.1.3.261028-61 (/dev/paula support, bounded /dev/audio open), kbootset 1.1.0.261028-24 (box 0b9b8ec4, c 54 paula in kreg), loader-amix 1.0.261025-10 (boot1 765915a7, boot2 da260a96: DMA buffers by the partition's DosEnvec), paula-k30/-k46 1.0.0-1 added; modtools -7 kept; round trip 253/253 including upgrades from 64d37aaa, 915e09f3, 6f0c1701 and b1f564f4 (5972993)

## 2026-10-28 — paula-k30 / paula-k46 1.0.0-1 (pkginst paula30 / paula46): isoriano's /dev/paula (MIT) as a demand-class module of each line (kabi 1.3, c 54), objects amix-paula 548d258 (k30 147844b4, k46 d2c7d8f4); ships /dev/paula c 54 0 0666 and /usr/include/paula.h; kmodpkg.sh gains optional KM_FILES. paula30 fc0b4516, paula46 dd332b02; not in any catalog. The ramdisk refusal seen in emulation is apkg 0.3.2 on the box: ramdisk-k30/-k46 need APKG 0.3.3 (d14d36d, c048863)

## 2026-10-28 — the kspace catalog of record is b1f564f4 (6f0c1701 + kbootset -23 + kern46m -51), proven in emulation; 6f0c1701 kept at superseded/repo-20261028-0434, candidate 059c7c53 withdrawn; R5 runs from all three superseded roots, R6 from 6f0c1701; round trip 212/212 (3060b1f) — not published

## 2026-10-28 — kern46m k46.1.2.261028-51 from the k46 cut 68060-261028-51 (port 87b8a88: the ufs module refuses a ufs with blocks under 4 KiB at mount, EINVAL, where -50 mounted it and panicked in ufs_getapage); core 7b07bce and abi 2ab48658 unchanged; pins unix 0fda887c, kabi 03208ab3, ufs.mod 62cc5250, ufs-exp.k46 6636b27e; first k46 cut with the release notes; candidate root b1f564f4 = 059c7c53 with kern46m -50 → -51, not promoted; round trip 212/212 (dd5359e) — not published

## 2026-10-28 — the kspace catalog of record is 6f0c1701 (the candidate proven on the bench), 915e09f3 kept at superseded/repo-20261028-0319; runs from both superseded roots (4ef0aec)

## 2026-10-28 — kbootset -23 (1.1.0.261028-23) from amix-dlm e089c2a: C2-4 v15, mark-good marks a refused default bad when its bytes are damaged; box 3c18c3b5, modtools -7 kept; its DESC carries the kernel release notes (upgrade with kbootset -22 or later; s5 no longer mounts on the 68040/68060 line, S5-37); candidate root 059c7c53 = 6f0c1701 + kbootset -23 only, not promoted; round trip R6 (kbootset alone) (cfcfe78, 53fed43)

## 2026-10-28 — the kern30m/kern46m recipes carry the release notes for each line's next cut; the shipped -20 and -50 are never re-rolled (cfcfe78's text re-rolls withdrawn, never promoted); one-version guard recipes/common/onever.sh: a roll never rewrites a version a kspace root lists with other bytes (selftest 6/6) (cfcfe78, 53fed43, 371807c)

## 2026-10-28 — kern46m k46.1.2.261028-50 from the re-cut 68060-261028-50 (module core amix-dlm 7b07bce; -91's core refused its own ufs); new gates: the cut's core contains 7b07bce, and image buildid (blanks stripped) == sidecar build= == ufs build= (kbuildid-selftest 10/10); candidate kernel-space root 6f0c1701 (915e09f3 with -91 → -50), not promoted; round trip 202/202 (363e1b9) — not published

## 2026-10-27 — kbootset 1.1.0.261027-22 from amix-dlm 1308c0b (box 37e78d88; modtools -7 kept, modadmin byte-identical), and the next root promoted as the kernel-space catalog of record 915e09f3, 64d37aaa kept at superseded/repo-20261027-1948 (f9b0f08); round trip 198/198 — not published

## 2026-10-27 — kern30m k30.1.2.261027-20 and kern46m k46.1.2.261027-91: the kernel packages carry their cut's ufs (and on k30 s5) core-tier modules (amix-dlm recipe 59f1a28) (9302dc9); next root catalog 2e7ee51a, round trip 197/197 — not published

## 2026-10-27 — GCC 14 userland built -mno-strict-align: acompat 0.1-5, zlib 1.2.13-5, gzip 1.3.12-5, patch 2.5.9-5, gtar 1.14-5, grep 2.5.1a-6, less 704-6, make 3.81-6, amix-benchmark-gcc14 1.3-3 (5a4ba57, 67a5674); one flag location, the pin check refuses a build without it; 42/42 EQUAL on the 030 and the 060; next root catalog 8c6a3b4c — not published

## 2026-10-27 — a4kt710-k30 / a4kt710-k46 1.0.0-1 (pkginst a4kt71030 / a4kt71046), the A4000T onboard NCR 53C710 root-class module (a3a287e); catalog 64d37aaa, round trip 172/172 — not published

mobo:a4000t-710, rank mobo, kabi 1.2; it does nothing unless the running Kickstart's "NCR scsi.device" tag is present (C4-2 v6
§8.1); `param declared=0` in modreg.local.d disables it. Built from a git archive of amix-a4091 a74708e with kit ca8b352: objects
k46 95bebecb, k30 e65b4f7d (the sibling's working-tree objects were stale and lacked the gate). a4kt71030 ab19897d / 27648 B,
a4kt71046 77c997e3 / 30208 B. b2a0e874 kept at superseded/repo-20261027-1353. kmodpkg.sh gains an optional KM_VERSION_FILE.

## 2026-10-27 — kbootset 1.1.0.261027-21 and modtools 1.0.261027-7 from amix-dlm 4442c76; the static 1.0 kernels leave the kernel-space catalog (2b6ba70, d52fdee); catalog b2a0e874, round trip 162/162 — not published

kbootset -21: the safe set keeps the card numbers (C4-4 v6, C3-5 v13). Both built on gcc14-cross-amix cf461e3 and
checked against the pins and the return-value ABI (new recipes/common/gcc14-pin.sh, run by dlm-src.sh before any box build).
/sbin/kbootset 143cc1d8 (e8250e37 / 202240 B), /sbin/modadmin f51c98d6 (0867b623 / 59904 B). kernel-k30-u, -k46-z, -k46-zacd
leave the catalog (datastreams kept in superseded/static-1.0/); b198e9e2 kept byte-identical at superseded/repo-20261027-1344.

## 2026-10-27 — kernel-space catalog of record promoted to b198e9e2 (3028b37): the stage-4 exit set + gayle-k30/-k46 1.1.0-3; the exit root 6e60a128 kept byte-identical at superseded/repo-20261027-1329; round trip 159/159 — not published

## 2026-10-27 — GCC 14 userland re-minted on gcc14-cross-amix cf461e3: acompat 0.1-4, zlib 1.2.13-4, gzip 1.3.12-4, patch 2.5.9-4, gtar 1.14-4, grep 2.5.1a-5, less 704-5, make 3.81-5, amix-benchmark-gcc14 1.3-2 (de9d3b7..e64a8ee) — not published

cf461e3 fixes the return-value ABI: pointers in %a0 and %d0, every struct in memory through %a0 (AMIX cc, gcc 2.7, libc div()).
gcc14-env.sh pins the toolchain and checks the ABI from the compiler's own -S output on every build (gate-gcc14-selftest 14/14).
Smoke on the emulated 68030 + 68882 and 68060: 42/42 EQUAL; period-compiled callers of the GCC 14 zlib/acompat archives now get correct
pointers; a GCC 14 div()/ldiv() test passes 6/6. tar drops its sys/mkdev.h patch. The zlib/acompat hold is lifted. The -3 builds
and amixbch14 1.3 are superseded and never published.

## 2026-10-27 — gayle-k30/-k46 1.1.0-3 (124c578): interrupt I/O by default; round trip 159/159 — not published

From amix-gayle-ide b2935fc (`param intr=0` in modreg.local.d selects polled), kit c2dc7fb; objects
k30 e465bb12 / k46 5c8d7d64, rebuilt byte-identical. gayle30 5870d595 / 29696 B, gayle46 d3c55cf8 / 31232 B. The exit catalog
6e60a128 is unchanged; the next-catalog root build/kspace/next/repo (b198e9e2) differs from it only in the two gayle rows.

## 2026-10-27 — GCC 14 userland: acompat 0.1-3, zlib 1.2.13-3, gzip 1.3.12-3, patch 2.5.9-3, gtar 1.14-3, amix-benchmark-gcc14 1.3 (5c871e1..8ffb88b) — not published

TOOLCHAIN=gcc14 (-m68020-60) builds the remaining userland recipes as revision -3; the period recipes are unchanged (byte-identical
rebuilds). Smoke: 42 period-vs-gcc14 tests EQUAL on the emulated 68030 + 68882 and 68060. New amix-benchmark-gcc14 (PKG amixbch14, command
amix-bench-g14) installs beside amix-benchmark with no shared file and names its compiler. scan060-g14 sizes %fp-indexed and
memory-bounded switch tables. HOLD zlib -3 and acompat -3: GCC 14 returns pointers in %d0 only (SVR4 uses %a0 too), so their
archives hand garbage pointers to period-compiled callers — re-mint after the toolchain fix.

## 2026-10-27 — loader-amix 1.0.261025-9 from amix-dlm ea75578 (082c1cd); round trip 159/159 — not published

boot2 L11: the volume-2 prompt re-reads every 4 s when the disk-change counter does not move. boot2 28658 B, sha256 76346d9a;
boot1 unchanged (c6c380ee); still loader version 3. md5 73f362ab / 35840 B; replaces -8. Catalog 6e60a128 (the -8 root at
superseded/repo-20261027-0800).

## 2026-10-27 — kbootset 1.1.0.261027-20 (fd25bc0); round trip 159/159 — not published

From amix-dlm 1da3474 (093b2a7): gate 2 checks the sidecar's build= against the kernel's own build id (buildid on k46,
kinfo_buildid via unix.sym on k30, leading blanks ignored). /sbin/kbootset b3e7b987; md5 e18dd5f2 / 200704 B. boot1/boot2/
modadmin unchanged. Catalog 61181d33 (the -19 root at superseded/repo-20261027-0649; fd25bc0's body names 0646, a copy of the
round-trip root with the same catalog). Round trip 159/159 with two negative build= rows.

## 2026-10-27 — z3660scsi-k30/-k46 1.0.0-2 (7401d53), kern46m k46.1.2.261027-82 (d8ee54b); round trip 157/157 — not published

z3660scsi 1.0.0-2 (amix-z3660scsi 209bdd2: the module arms its data cache from cputype at _load, `param=cache:int:-1:-1:60`,
always 0 on k30 — the metal fix): objects k30 2c9e3803 / k46 21754e70 (7468 B image), now kabi 1.2; md5 51ff85c2 / 6808c875.
kbootset writes no param token, so the cputype default runs. kern46m -82 (port fcaffcd STAMP_BUILDID_CPU=60, dlm 178a47b): the
image's .data buildid " 68060-261027-82" = the sidecar's build= (build.sh checks it); unix 435f255f, arena 0x0012c500, abi 2ab48658,
103 names; md5 97bc0e8a / 2480128 B; the stamper lands as src/stamp_buildid.real.py beside the shim. Catalog 6a4b8caa.

## 2026-10-27 — kern30m k30.1.2.261027-17 (65b98db), gayle-k30/-k46 1.1.0-2 (6bc9f94); round trip 157/157 — not published

kern30m -17 (kerntools 865d357 --no-fstypes, dlm 54e04bd, port d33608d): the static cdfs gone (cdfs-k30 is the only cdfs on k30, as
on k46); the libgcc helpers linked by -u; brel 3d2e4cb6 (1637928 B), ET_REL 86590a5c, sidecar 90182cfb: kabi k30.1.2, arena
0x000f6640, abi 2ab48658, root= the three stock rows, rootfs ufs,s5; the 101 names identical to -16's; no cdfs symbols; the
copyright drops amix-cdfs/LICENSE. Pkg md5 326435f5 / 1848320 B. gayle 1.1.0-2 (d49ad04: the page-crossing note a counter):
objects k30 a237589d (11948 B), k46 3476bba0 (12732 B); md5 8405263d / 63bd269d. Catalog 92da8ce8. Round trip 157/157.

## 2026-10-27 — a4091-k30/-k46 1.0.0-5 (1238713); round trip 157/157 — not published

From amix-a4091 5044872 (a selection timeout is silent, counted in seltimeout — no more "A4091 slow" flood on the installer's bus
scan); objects k30 6a6b6b3c (4532 B), k46 8655e87a (5524 B), kit c2dc7fb; md5 9c0eae11 / e277608d. Catalog 7c886e7b (-4 root at
superseded/repo-20261027-0413). Round trip 157/157.

## 2026-10-27 — kern30m k30.1.2.261027-16 (d8742bf); round trip 157/157 — not published

kerntools f0bbd76 cut on dlm 8b35eb4 (core 0044 + the dma_forcefail self-clearing count) and port d33608d (rth1: swap none on a
RAM-disk root names /dev/fakeswap): brel 009c2a11 (1714772 B), ET_REL 3df85847, sidecar 7b3775a8: kabi k30.1.2, arena 0x00107430,
abi 2ab48658, root= the three stock rows; 101 names; the seam; "/dev/fakeswap" in the image; three checks pass. Pkg md5 e1a1f2f9 /
1936896 B. Catalog 8e99705e (-15 root at superseded/repo-20261027-0351). Round trip 157/157.

## 2026-10-27 — kern46m k46.1.2.261027-81 (746a916); round trip 157/157 — not published

Port d33608d (rth1: swap none on a RAM-disk root names /dev/fakeswap, the stock dummy disk b 19,0, so the kernel can fork and the
installer's `swap -a` finds it), dlm 178a47b: unix baf7ac43 (2443217 B), arena 0x0012c500, abi 2ab48658, 103 names; "/dev/fakeswap"
in the image; md5 c5e9d5d5 / 2480128 B. Catalog 88b88546 (-80 root at superseded/repo-20261027-0346). Round trip 157/157.

## 2026-10-27 — kern30m k30.1.2.261027-15 (1df034c); round trip 157/157 — not published

kerntools f0bbd76 cut on dlm 178a47b (core 0044; the k30 DMA test hooks dma_forcefail + the force-bounce exemption) + port 0e1f294
(rth1 bb6eaf6: AXL1's RAM-disk root selector and rootfstype). brel 3e3b1c52 (1714644 B), ET_REL 4ff85b29, sidecar 223aff5b:
kabi k30.1.2, arena 0x001073c0, abi 2ab48658, root= the three stock rows; 101 names; the seam and the RTH1 ramdisk string present;
three checks pass. Pkg md5 ec791154 / 1936384 B. Catalog f821411e (-14 root at superseded/repo-20261027-0326). Round trip 157/157.

## 2026-10-27 — kern46m k46.1.2.261027-80 (78abe7a), a4091 1.0.0-4 (077a4ce), kbootset -19 (8fdaada); round trip 157/157 — not published

kern46m -80 (port 0e1f294: rth1 bb6eaf6 = AXL1's root selector, RAM-disk root b 20,0, swap none, rootfstype from the record;
d941cd2 = the FAILEXIT print behind krnx_fail_print; dlm 178a47b core 0001–0044): unix e48ae543 (2443113 B), arena 0x0012c4c0,
abi 2ab48658, 103 names; the RTH1 ramdisk string present; md5 0b4d3927 / 2480128 B. a4091 1.0.0-4 (e35f811; the WRITE/TUR sync over
a clear line): objects 69929d09 / 3d8cc066; md5 c4c3fa8e / 41741dad. kbootset -19 (fa7a4ab: an absent depend= is gate 3's):
/sbin/kbootset f537493d; md5 1c72b446 / 199168 B; boot2/boot1/modadmin unchanged. Catalog c4e3f098. Round trip 157/157.
The RAM-disk root branch is proven on the host only; installng's rd1 medium is the boot.

## 2026-10-27 — kbootset 1.1.0.261027-18 from amix-dlm d227dbf (0ccddf5); round trip 157/157 — not published

Gate 2 checks every module's imports against the kernel's symbol block (ksym=, C3-3 v7): a module importing a name the kernel
does not export is refused at compose time with the names. /sbin/kbootset a9e4f923; md5 2df10f91 / 199168 B. boot2 and modadmin
unchanged (no loader/modtools mint). Catalog cdcbff84 (-17 root at superseded/repo-20261027-0118). Round trip 157/157: z3660rtg
without monsw is now refused at gate 2 (its monsw imports) instead of gate 3; new negative row: cdfs-k30 on kern30m -13 refused
with its 13 missing names. Wording issue for dlm: a missing depend= module gets "it needs a newer kernel cut".

## 2026-10-27 — kern30m k30.1.2.261027-14 (41e04ad), a4091-k30/-k46 1.0.0-3 (c23cfdd); round trip 156/156 — not published

kern30m -14 (kerntools d1a2e3c --no-scsi-drivers --object-absent, dlm 33ea0c7): the static A4091/A4092/A4770 and Gayle IDE
drivers dropped; brel 9a4f0792 (1713708 B), ET_REL 31db0f56, sidecar 81bc23d1: kabi k30.1.2, arena 0x001070f0, abi 2ab48658,
root= mobo:a3000-wd,zorro:0202:01,zorro:0202:03, rootfs=ufs,s5; 101 names (+13 fs names); the seam relocation present; three
checks pass. Copyright keeps amix-a4091's LICENSE/NOTICE (its four stock-file patches still apply), drops amix-gayle-ide. Pkg
md5 6d092318 / 1934848 B; needs loader-amix -8. a4091 1.0.0-3 (2151d03): k46 54405c68, k30 as -2; md5 e349031d / 0e915d89.
Catalog e8d72a59 (22 rows). Round trip 156/156: on k30 a4091 and gayle now compose as root records (safe=1 under their rootdev).

## 2026-10-27 — dlmkit -11 (f5fe10a), kern46m k46.1.2.261027-79 (047a038), a4091 1.0.0-2 (e4af9d5), cdfs-k30/-k46 1.0.0-1 (626e1a5); round trip 152/152 — not published

dlmkit -11 (c2dc7fb: modcheck -w / PAGESHIFT_OK; k30 a1de94e6, k46 7fb3de45; abi 2ab48658). kern46m -79 (port 1d1a566, dlm
33ea0c7 core 0001–0043): unix 23d4be39 (2442248 B), arena 0x0012c2e0, abi 2ab48658, 103 names; md5 df1fc408 / 2479104 B. a4091
1.0.0-2 (db230fa; C4-5 v5): objects adbc4e47 / ef8cd0dc; md5 c8896f98 / 0722bdfb. cdfs-k30/-k46 1.0.0-1 (fd6cad8; boot class,
match=always, fs=cdfs; objects 3038f6fd / 2808fcd9): md5 7f22ff7d / 860f5202, 110592 B; kmodpkg passes KM_PAGESHIFT_OK as -w.
Catalog 9027569f (22 kernel-space rows). Round trip 152/152: cdfs composes as boot on a disk root and PROMOTED (`root … safe=1`)
with --rootfs cdfs. Known: kbootset does not check a module's imports against the kernel's symbol block (cdfs-k30 composes on -13).

## 2026-10-27 — dlmkit -10, loader-amix -8, kbootset -17 from amix-dlm 33ea0c7 (bb947aa, 8e5c4d3, 14f4a65) — not published

dlmkit30 k30.1.2.261027-10 (md5 d654b658 / 4082688 B, manifest c883c4fd) and dlmkit46 (280595b9 / 4099584 B, 749b19b8; PORT_REV
12d416c): sd.h SDCARDS 4 + the four-card decode, the 13 filesystem names at minor 2, abi.txt 2ab48658 both lines, the k30 DMA
NOTICE updated; ramdisk, gayle and a4091 modules check ok (a4091 db230fa's objects differ from the 1.0.0-1 pins by its own v5
source, not the kit). loader-amix -8: boot2 28646 B 61b3feb0, boot1 unchanged, version 3; md5 8dc2c216. kbootset -17:
fs= promotion, --ramdisk defaults, gate 4; /sbin/kbootset 527b8d59; md5 63573f93 / 195072 B. modadmin unchanged (no modtools
mint). Catalog a9018242 (roots at superseded/repo-20261027-0048/-0049/-0050). Round trip 142/142 with host kbootset 33ea0c7.

## 2026-10-27 — kern46m k46.1.2.261027-78 (7be39e3); a4091-k30/-k46 1.0.0-1 (3e42e94) and gayle-k30/-k46 1.1.0-1 (f14c0e7) staged; round trip 142/142 — not published

kern46m -78: cut in build/kspace/cut-k46m from the port's recipe (port 9ead75f, dlm 4acd4a6 = C4-5 v4 dma_alloc through DTT0,
base 284154a3, no z3660 pass); equals the port's -53 but the id digits. unix abc709f5 (2441362 B), sidecar 2dd0e6cf: kabi
k46.1.2, arena 0x0012c210, 90 symbols, abi fea18182. Both sidecar checks pass. Pkg md5 abf76e6f / 2478080 B. a4091 (78cf019)
and gayle (6e3d811) objects as pinned under kits bbd20b6 and 4acd4a6; md5 a409130 50b2de4f, a409146 055a905b, gayle30
f4768c8e, gayle46 ca71699c; no device nodes. Catalog 94f5d0a1 (20 kernel-space rows). On k30 gate 3 refuses both modules while
kern30m's root= names their boards. gayle ships only after its bprobe row passes on the box (publication gate).

## 2026-10-27 — kern30m k30.1.2.261026-13, the five DMA names in the k30 kernel (6b689e0); the k46 kit's port headers pinned by archive (db9f1e5) — not published

kern30m -13 (kerntools fcbc007 on dlm bbd20b6): -12 plus dma_prepare/complete/addr/alloc/free in the 88-name symbol block
(k30 provider a placeholder); seam unchanged (one relocation against dlm_sd_close). brel 689b2c4f, ET_REL 95c6ed17, sidecar
ff957937: kabi k30.1.2, arena 0x00109550, abi fea18182. Both sidecar checks pass. Pkg md5 5688536c / 1947136 B; staged catalog
256c7544 (-12 root at superseded/repo-20261027-0017). Round trip 126/126; gates PASS. dlmkit: mkkit reads the k46 port
headers from a git archive of DK_K46_PORT_COMMIT=12d416c, so PORT_REV no longer follows the live port HEAD; the -9 rebuild
reproduces both manifests (0e4c7208, c0b64ee4). kmodpkg.sh still stamps the live port HEAD for modcheck kits (no pin involved).

## 2026-10-27 — dlmkit -9 from amix-dlm bbd20b6: the DMA names in DDI 1.2 (a7f30fb) — not published

dlmkit30 k30.1.2.261027-9 (md5 ecea42d0 / 4071936 B, manifest 0e4c7208) and dlmkit46 k46.1.2.261027-9 (a55964ac / 4088832 B,
c0b64ee4; PORT_REV 12d416c): dma_prepare/complete/addr/alloc/free at minor 2 on both lines (C4-5 v3); the k30
provider a placeholder (NOTICE). The ramdisk builds byte-identical against them. Staged catalog b82f7901 (-8 root at
superseded/repo-20261027-0013). Round trip 126/126; gates PASS. modtools and loader-amix need no re-mint at bbd20b6.

## 2026-10-26 — kern30m k30.1.2.261026-12, the k30 kernel with the sd seam restored (2fe11d2) — not published

-11 with sd.c calling the core's dlm_sd_close again (C4-1 §3; -10/-11 lost it to kerntools' pipefail defect, 44caef7): the
seam proven by `U dlm_sd_close` in sd.o and one R_68K_32 relocation in the ET_REL (-11 had none). brel 2ba846c2 (1726044 B),
ET_REL fba7cb6d, sidecar 40d23f37: kabi k30.1.2, arena 0x001094a0, abi fea18182. kabi-sidecar030 and mkident --check pass.
Pkg md5 a8f4276c / 1947136 B; staged catalog 06f12015 (-11 root at superseded/repo-20261026-2349). Round trip 126/126; gates PASS.

## 2026-10-26 — ramdisk-k30/-k46 1.0.0-1 staged; round trip on packagemanager abfaaac, 126/126 (3211350) — not published

packagemanager abfaaac accepts the `b none /dev/dsk/<node>` entries (C3-5 v8 §1.2). ramdisk30/46 (md5 edc26b2b / 9e5b1024,
kabi 1.2) staged in base/ beside zscsi30/46; names.conf ramdisk30/46 → ramdisk-k30/-k46. Staged catalog 65324000 (16
kernel-space; 5a441729 root at superseded/repo-20261026-2312). Round trip 114 → 126: dry run, -R install (contents carries
the three `b 20 0–2 0600 root root` lines, no /dev/rdsk), build, commit, check; kbootset composes `module ramdisk root 4630
… bss=816 match=always` on both lines — no safe=1 (safe = the root controller's and rootfs modules only; a RAM-disk-rooted
medium needs C4-2/C4-4 to know the ramdisk, an amix-dlm question). The box needs APKG 0.3.3 to install them.

## 2026-10-26 — kern30m k30.1.2.261026-11, the kabi 1.2 k30 kernel with the 16-aligned arena (f7f1e18) — not published

K030-U build 68030-261026-11 (kerntools bf221f3 cut on dlm 49239b1, core 0001–0041): -10 plus iodone, ramdisk_image,
vfs_register, root_defer and the arena at capacity + 16. brel 50996217 (1725952 B, bss 352904), ET_REL 53b17fae, sidecar
60314796: kabi k30.1.2, arena 0x00109450, abi fea18182, sdcards 4. kabi-sidecar030 and mkident --check pass; build.sh
refuses a non-16-aligned arena. Pkg md5 d2c4e422 / 1946112 B; staged catalog 5a441729 (-10 root at
superseded/repo-20261026-2305). Round trip 114/114; gates PASS.

## 2026-10-26 — kern46m k46.1.2.261026-77, the kabi 1.2 k46 kernel with the 16-aligned arena (fddf560); ramdisk-k30/-k46 1.0.0-1 minted, not staged (7379df6) — not published

kern46m: cut in amix-packages (build/kspace/cut-k46m, the port's recipe) from port 12d416c + dlm 49239b1 + base
284154a3, no z3660 pass; identical to the port's -75 dry build but the build-id byte (-72…-76 were taken, so -77).
unix e85d4371 (2440473 B), sidecar 0ca10470: kabi k46.1.2, arena 0x0012c050, abi fea18182, sdcards 4, root= dlm_static_root.
kabi-sidecar.py and mkident --check pass; build.sh refuses a non-16-aligned arena. Pkg md5 4c37a341 / 2477056 B; staged
catalog 8034952e (-71 root at superseded/repo-20261026-2257); round trip 114/114; gates PASS.
ramdisk30/46 1.0.0-1 (objects 5523d853 / 054467f6, md5 edc26b2b / 9e5b1024, 14336 B, /dev/dsk/ram0–2 b 20 0–2): kpkgroll
accepts `b` entries, but gen-catalog 124c329 and apkg refuse them (C3-5 v8 §1.2 support is a packagemanager change) — unstaged.

## 2026-10-26 — dlmkit -8 from amix-dlm 49239b1, the first kabi 1.2 kits (7175792) — not published

dlmkit30 k30.1.2.261026-8 (md5 06d332e8 / 4068864 B, manifest f04242ed) and dlmkit46 k46.1.2.261026-8 (e098de2e /
4086272 B, a6ce6e30; PORT_REV 12d416c): iodone, ramdisk_image, vfs_register minor 2 on both lines, root_defer minor 2 on
k30; block-only modcheck; VSECT1/phystokv on k46. The ramdisk (amix-modules dc433b6) builds against the staged kits
byte-identical (5523d853 / 054467f6). Staged catalog ef345e73 (-7 root at superseded/repo-20261026-2248). Round trip 114/114;
gates PASS. modtools and loader-amix need no re-mint (boot1/boot2/modadmin byte-identical at 49239b1). Known: the k46 kit's
PORT_REV stamps the live port HEAD, so a rebuild fails its pin whenever the port moves — pin a git archive (follow-up).

## 2026-10-26 — kbootset 1.1.0.261026-16 from amix-dlm f340556; round trip 114/114 on kern46m -71 (c1e18c0, 78fac35) — not published

kbootset -16 (kbootset code as 05f700a): composes root-class modules as root records (`module <name> root … bss= match=
safe=1`); a generation carrying one gets loader-min 3 (AX_LOADER_ROOT, gate 7); gate 3 refuses a root module for a
controller the kernel's root= already names. /sbin/kbootset 98c04c09, datastream md5 101453b3 / 194048 B, sha256 1351983f;
replaces -15. Staged catalog 51bf05f4 (-15 root at superseded/repo-20261026-2213). Round-trip fixture: k46-m stages 1–3
boot from mobo:a3000-wd as k30-m does (kern46m -71 no longer links z3660scsi); stage 4 keeps the Z3660 facts and composes
the zscsi46 root record. Host kbootset f340556; 114/114 rc 0; both gate selftests PASS.

## 2026-10-26 — kern46m k46.1.1.261026-71, the k46 root-class kernel without static z3660scsi (1c23b76) — not published

KD060-Z module kernel 68060-261026-71 (port afc8d09, amix-dlm 05f700a core 0001–0038): -69 without the z3660 pass
(`build-m.sh` skips it unless Z3660=1). root= mobo:a3000-wd,zorro:0202:01,zorro:0202:03 = dlm_static_root; the Z3660
root comes from the zscsi46 root module. unix 8d146e9e (2438117 B), sidecar aff218e1, abi= fea18182, sdcards=4,
ksymgate 12/12; package md5 353d8aa4 / 2474496 B. Catalog 6979e980 (the -69 root kept at superseded/repo-20261026-2208).
Round trip 107/114: the 7 FAILs are the script booting k46-m stages 1–3 from zorro:144b:01 before zscsi46 exists
(gate 3 rightly refuses); fixture fix (mobo boot/root for stages 1–3, as k30-m's F30) is the follow-up.

## 2026-10-26 — z3660scsi-k30/-k46 1.0.0-1, the first root-class module packages (3b12add, e9ef38b) — not published

From amix-z3660scsi 2f4183b (module form beff392), built with dlmkit -7 (amix-dlm 05f700a). PKG zscsi30/zscsi46, kabi
k30.1.1 / k46.1.1, class root, match=zorro:144b:01,mobo:z3660-window, rank=z3660, unload=never; no majors and no device
nodes (sd owns the disk majors): payload /etc/conf/mod.d/z3660scsi + modreg. Objects 14b165ad (k30), 21577308 (k46), 12988 B;
modcheck ok 6764 B. md5 841fce7b / 06f7e84f, 22528 B each. Staged catalog c17b4b8e. The round trip goes 106 → 113 with the
host kbootset at 05f700a: on kern30m -10 (its root= has no Z3660) the root record composes (`module z3660scsi root 12988 …
bss=156 match=… safe=1`) and commits as a store member; on kern46m -69 gate 3 refuses it ("which the kernel drives itself"),
as expected until the -71 kernel. Gates PASS.

## 2026-10-26 — dlmkit -7 (root-class kits) and loader-amix -7 (loader version 3) from amix-dlm 05f700a (59fbfca, 4cf39c7) — not published

dlmkit30/46 -7 (KIT_REV 05f700a, core 0001–0038): mkmod writes rank=, modcheck accepts class=root with its rules, the DDI
list gains root_defer; abi texts unchanged (fea18182); kit-test 74/74 (a root module accepted, six refusals). md5 8ca86960 /
4064256 B and d1cb76e2 / 4081664 B; replace -6. loader-amix -7: loader version 3 (banner `amix-boot 3:`), which root-class
generations need; boot2 28526 B a151a252, boot1 unchanged; ldrinfo version=3, catalog loader=3; md5 fb71911c / 35840 B;
replaces -6. Staged catalog b4865981; round trip 106/106 (loader 3 laid, the m kernels' loader-min 2 satisfied); gates PASS.

## 2026-10-26 — kern30m k30.1.1.261026-10, the k30 root-class kernel (6e5bb14) — not published

K030-U build 68030-261026-10 (kerntools 3405b11) on amix-dlm 4c1acd0 (core 0001–0035, marc_root live): -08's content plus
the root pass. brel 1c837598 (1722768 B), unix.sym 3c9c6e74, sidecar c4476f3c, abi= fea18182, sdcards=4; ksymgate 12/12.
md5 d733de8c / 1942528 B. The staged root carries -10 beside kern46m -69 (catalog 10d591cb); the -08 root at
superseded/repo-20261026-2144. Round trip 106/106; gates PASS. The cut has no top-level sidecar copy (the recipe cmp
is a no-op; the sidecar stays sha-pinned) — kerntools' cut script may restore it.

## 2026-10-26 — kern46m k46.1.1.261026-69, the k46 root-class kernel (27240b0) — not published

KD060-Z module kernel build 68060-261026-69 (port k46-module ab91c80) on amix-dlm 4c1acd0 (core 0001–0035): -65's content
plus the root pass (the arena load path, dlm_marc_root, match= at marc_root); z3660scsi 86e6cd7. unix e3a049fc (2447964 B),
sidecar 415c52ba, abi= fea18182, sdcards=4; ksymgate 12/12. md5 41a469f0 / 2485248 B. -65 stays in build/kspace/pkg; the
staged root carries -69 (catalog da231aed); the -65 root at superseded/repo-20261026-2141. Round trip 106/106 (nothing in
it exercises the root pass — that comes later); gates PASS.

## 2026-10-26 — dlmkit -6 from amix-dlm 96205b6, the first kabi 1.1 kits (b4c6eb6) — not published

dlmkit30 k30.1.1.261026-6.96205b6 and dlmkit46 k46.1.1.261026-6.96205b6 (KIT_REV 96205b6, core 0001–0035): abi.txt =
abi-k30.1.1 / abi-k46.1.1 (fea18182 both); MONSW_REV amix-modules@c0386d9; k46 records PORT_REV a0f86be; the sample module
carries kabi=k30.1.1 / k46.1.1 and passes modcheck; kit-test 64/64 with the sample loading against the 1.1 kernels of record
(k30 ET_REL 0fe57802, k46 5a7028c0). md5 9d87eb78 / 4060672 B and 07183c3c / 4078080 B; supersede -5. Staged catalog
2d52a62b; round trip 106/106 (the staged modules are still kabi 1.0 and compose on the 1.1 kernels); gates PASS. No
round-trip case yet for "a 1.1-kit module refused by a 1.0 kernel".

## 2026-10-26 — kern30m k30.1.1.261026-08, the k30 module kernel of record (6db5e5c) — not published

The first k30 kernel at kabi k30.1.1: K030-U build 68030-261026-08 (kerntools 1079741) on amix-dlm a15104e (core
0001–0032), the four-card sd layer with the dlm_sd_close seam, the dlm_halt hook, bdevsw row 20 freed. brel 9e823641
(1720256 B), unix.sym 027060cc, sidecar d009be9b, abi= fea18182 (= abi-k30.1.1.txt), sdcards=4 passed through; ksymgate
12/12. md5 6c606993 / 1939968 B. -04 stays in build/kspace/pkg (the media); the staged root carries -08 (catalog
008d58f0); the -04 root at superseded/repo-20261026-2108. Round trip 106/106 with the 1.0 modules composing; gates PASS.

## 2026-10-26 — kern46m k46.1.1.261026-65, the k46 module kernel of record (11fe968) — not published

The first kernel at kabi k46.1.1: KD060-Z module kernel build 68060-261026-65 (port k46-module aebb759) on amix-dlm a15104e
(core 0001–0032): the four-card sd layer, the halt hook, the sd seam, bdevsw row 20 freed; z3660scsi 86e6cd7. unix 5a7028c0
(2444800 B), sidecar 3a47087a, abi= fea18182 (= abi-k46.1.1.txt), sdcards=4 passed through; ksymgate 12/12. build.sh checks
abi= against the pinned kabi's reference text and the sdcards= key. md5 d3f33e75 / 2481664 B. -61 stays in build/kspace/pkg
(the media); the staged root carries -65 (catalog 1db2567a); the -61 root at superseded/repo-20261026-2052. Round trip
106/106 with the kabi-1.0 modules composing on the 1.1 kernel; gates PASS.

## 2026-10-26 — kern30m k30.1.0.261026-04, the module kernel (ddb6f14) — not published

The first stage-4 k30 cut: K030-U build 68030-261026-04 (kerntools 39fd8dd) with amix-dlm 4b7eb3d (core 0001–0028,
dlm_maximage 256 KiB), no driver change. brel c0f69e0a (1716016 B, bss 349324), unix.sym d9991e90, sidecar 21c63f07, abi=
unchanged 7a90c7d9; ksymgate 12/12. md5 8f70f34a / 1935360 B. The recipe reads the cut's layout (u/usr/sys, kabi-u) and
checks its SHA256SUMS. -01 stays in build/kspace/pkg for the stage-3 media; the staged root carries -04 (catalog 9e143d53);
the previous root kept at superseded/repo-20261026-1906 (6b003630). Round trip 106/106; gates PASS.

## 2026-10-26 — kern46m k46.1.0.261026-61, the module kernel (2834c79) — not published

The first stage-4 k46 cut: KD060-Z module kernel build 68060-261026-61 (port k46-module 13dc9f3) with amix-dlm 4b7eb3d
(core 0001–0028, dlm_maximage 256 KiB) and amix-z3660scsi 86e6cd7. unix cb2499f1 (2433820 B), sidecar 9a85b329,
abi= unchanged 7a90c7d9; ksymgate 12/12. md5 0fdca621 / 2470912 B. -58 stays in build/kspace/pkg (the stage-3 media of
record use it); the staged root carries -61 (catalog 6b003630); the -58 root kept at superseded/repo-20261026-1848
(47584f25). Round trip 106/106; gates PASS.

## 2026-10-26 — z3660eth-k30/-k46 1.0.0-5 (0a37c09) — not published

From amix-z3660net c5f7a46: every board register access in the module armed against the Z3660 address-capture race.
Objects k30 022c012b, k46 ca3a2b05 (19751 B file, 13537 B image). zeth30 md5 6c88d4f7, zeth46 4a641610, 29184 B each. The
-4 datastreams stay in build/kspace/pkg; the staged root carries -5 (catalog 47584f25); the -4 root is kept at
build/kspace/superseded/repo-20261026-1744 (086eac4d). Round trip 106/106; gates PASS.

## 2026-10-26 — z3660eth-k30/-k46 1.0.0-4 (09cdd8d) — not published

From amix-z3660net 2a15a4c: in intr=6 mode the module's RX ring resyncs past a wedged sentinel (a stall seen on the metal).
Objects k30 8d0e75f0, k46 a928fd2b (19379 B file, 13177 B image); /dev/zen0 as before. zeth30 md5 5404d3e3, zeth46
a9e30900, 28672 B each. The -3 datastreams stay in build/kspace/pkg; the staged root carries -4 (catalog 086eac4d); the -3
root is kept at build/kspace/superseded/repo-20261026-1652 (ad04c5bc). Round trip 106/106; gates PASS.

## 2026-10-26 — z3660eth-k30/-k46 1.0.0-3 (0247012) — not published

From amix-z3660net 3e6b696: the module's intr=6 interrupt self-test now works inside the IPL-4 STREAMS open. Objects k30
abf530d7, k46 9dfe0294 (18984 B file, 12945 B image); kit e84878e; /dev/zen0 c 51 0 as in -2. zeth30 md5 a8608c3e, zeth46
bff54223, 28160 B each. The -2 datastreams stay in build/kspace/pkg (upgrade-from); the staged root carries -3 (catalog
ad04c5bc); the -2 root is kept at build/kspace/superseded/repo-20261026-1507 (fde1018e). Round trip 106/106; gates PASS.

## 2026-10-26 — monsw-k30/-k46 1.0.0-2 (d059277) — not published

A package revision for the `apkg upgrade` test, from amix-modules b0f75a4: module/VERSION 1.0.0-2, README facts; objects
unchanged (k30 01a40342, k46 2c2760e9; kit c6ad5bd). monsw30 md5 d345e3d1, monsw46 b7367ae7, 14336 B each. The 1.0.0-1
datastreams stay in build/kspace/pkg; catalog v1 cannot carry two versions of one name, so the staged root carries -2
(fde1018e) and the -1 root is kept at build/kspace/superseded/repo-20261026-1426 (6bdb0969) as the upgrade row's "from"
root. Round trip 106/106; both gate selftests PASS.

## 2026-10-26 — kbootset -15, dlmkit -5 from amix-dlm 594731b (2e58723..904e209) — not published

kbootset 1.1.0.261025-15: in `media --cd`/`--floppy` gate 3 checks only the root controller (C2-4 v11 §13), `namelist`
writes /stand/unix 0644 whatever the umask; /sbin/kbootset d44f6a32 = dlm's box build; md5 4531c633 / 188416 B (supersedes
-14). dlmkit30/46 -5 (KIT_REV 594731b): modcheck warns when a demand-class module's load working set passes 160 KiB, guide
updated; MONSW_REV amix-modules@c0386d9, kit.conf sources in sh; md5 bf551763 / 4057600 B, e868d694 / 4074496 B; kit-test
64/64. Staged catalog regenerated with it (6bdb0969, three rows); round trip 106/106; both gate selftests PASS.

## 2026-10-26 — dlmkit -4, modtools -6, loader-amix -6 from amix-dlm 2233745 (bf15f58..8ac06af) — not published

dlmkit30/46 -4 (KIT_REV 2233745): kit.conf's MONSW_REV is `amix-modules@c0386d9` and sources in sh (build.sh checks both);
sys/monsw.h from a pinned archive of amix-modules c0386d9 (dlm-src.sh's amix_dlm_kit takes the commit and answers mkkit's git
questions for it); modcheck enforces C3-1 v4 (image ≤ 256 KiB, file < 256 KiB). md5 64b1657b / 4056064 B, b8e477bc /
4072960 B. modtools -6: modadmin 0518fb28 with core patches 0025 (-L prints the buffer's words first) and 0026 (-K keeps
kernel messages in putbuf); -5's inittab scripts unchanged; md5 d191106f / 59904 B. loader-amix -6: boot2 28356 B 344b8e07,
boot1 unchanged, loader version 2; md5 446410f6 / 35328 B. Superseded -3/-5/-5 moved aside; staged catalog regenerated in
the same change (ba0e1c8c, four rows changed); round trip 106/106; both gate selftests PASS.

## 2026-10-26 — loader-amix -5 (4a9d646) — not published

loader-amix 1.0.261025-5 from amix-dlm 26492cf: boot2 001b04a gives a k30 kernel at most 64 MiB of fast memory, and
Zorro III RAM is never kernel memory. boot2 28392 B, 6147ab3b; boot1 unchanged (c6c380ee, 1024 B). Loader version 2,
catalog loader=2. Datastream md5 f70310d1 / 35328 B (supersedes -4, never staged). Round trip 106/106 on packagemanager
124c329. Staged kernel-space catalog regenerated with -5 (build/kspace/repo, md5 3305d908).

## 2026-10-26 — kbootset -14, modtools -5, dlmkit -3 at c6ad5bd, monsw-k30/-k46 1.0.0-1 (38f9193..5ecf509) — not published

kbootset -14 from amix-dlm c6ad5bd: deflates on the box with its own encoder so `--spec z=deflate` works; /sbin/kbootset
9acb9add; md5 e30da9aa / 187904 B (supersedes -13, never staged). modtools -5: modadmin 7329e183 (core patch 0024,
`modadmin -L` prints the kernel's message buffer) with -4's inittab scripts unchanged; md5 c7ae85e0 / 59904 B. dlmkit30/46 -3
re-pinned to KIT_REV c6ad5bd (monsw.h from amix-modules). New monsw-k30/-k46 1.0.0-1 (monsw30/monsw46) from amix-modules
c0386d9: /etc/conf/mod.d/monsw (k30 01a40342, k46 2c2760e9), a comments-only modreg, /dev/monsw c 52 0 as a device entry;
with monsw installed z3660rtg passes gate 3 on both lines. Round trip 106/106; staged catalog md5 2cdf52ae.

## 2026-10-26 — modtools -4 (inittab scripts safe on the 1991 sh), loader-amix -4, z3660eth 1.0.0-2 with /dev/zen0, kbootset -13, dlmkit -3 (2676d36..22efd2f) — not published

modtools -3's postinstall wiped /etc/inittab on Amix 2.1: that sh's `read` keeps its input buffer across `exec <file`. In -4
the script's own shell never runs `read` — each read is in a child (a backquote or a redirected while-read) with one
redirection; no exec, no IFS change; cat and dd copy the bytes (the line goes after an initdefault line 1, else first);
preremove cuts a line-1/line-2 dlm line out with dd; a size check refuses before every mv; cat, ls, dd and expr (all on the
miniroot) are required. On core's inittab the result equals the installer's expected file (md5 7c952cc3). build.sh rejects
the forbidden constructs. modadmin unchanged (a206874d); datastream 48be0b90 / 59392 B. loader-amix -4: boot2 e36c1c55 (binds
below 0x40000000), loader=2. z3660eth-k30/-k46 1.0.0-2: /dev/zen0 c 51 0 as a pkgmap device entry, objects unchanged. kbootset
-13: e56172b6 (read-only-medium boot). dlmkit30/46 -3 at b6b4b87: sys/monsw.h; k46 PORT_REV ebe8dfd. Round trip on
packagemanager 124c329: 102/102; catalog md5 d3bca155.

## 2026-10-26 — kernel licence audit; kpkgroll device entries for module packages (96eaf7a, d5ffff2) — not published

Every kernel package's copyright carries the licence of each repository its cut links (pin.sh lists them by sha256):
kernel-k46-z adds amix-z3660scsi, amix-z3660net, amix-z3660rtg and amix-kerntools; kernel-k46-zacd those plus amix-a4091
(LICENSE + NOTICE, the NetBSD SCRIPTS notice) and amix-cdfs; kernel-k46-m amix-z3660scsi + amix-kerntools; kernel-k30-u/-m
amix-a4091's NOTICE + amix-kerntools. All seven kernel datastreams re-rolled at the same version with unchanged payloads
(kern30u -1 91b7e592, -2 e607d185, kern30m 99d2e65b, kern46z -2 ff8b110e, -3 0fe41f72, kern46zcd b7cca1a3, kern46m c4bde0b6;
superseded/kernel-licence-audit/). kpkgroll lets a module package carry `c none /dev/…` entries (C3-5 §1.2). Round trip
95/95; catalog md5 d2142883. zeth -2 waits for gen-catalog/apkg to accept device entries and for module/VERSION 1.0.0-2.

## 2026-10-26 — kspace round trip on gen-catalog fc49df7; k30 kernels ship amix-z3660scsi's licence (2c5f833, 6da5ce2) — not published

The round trip uses amix-packagemanager fc49df7 (apkg 0.3.1; gen-catalog writes the role=module rows) and requires those rows to
equal the ones it computes from .moddata (95/95; the two old checks became one; catalog byte-identical). kernel-k30-u -2 and
kernel-k30-m ship amix-z3660scsi's MIT LICENSE (the cuts link the driver); payloads unchanged, re-rolled: kern30u -2 md5
8676db46, kern30m f45c545d; catalog md5 e7ca13f4. kern30u -1 (installng's pristine) still lacks it.

## 2026-10-26 — stage-3 mint: kbootset -12, dlmkit -2, module kernels kernel-k46-m/kernel-k30-m, module packages z3660eth/z3660rtg (16cb27c..50b4ed1) — not published

kbootset -12 from amix-dlm af363be: `kbootset namelist` writes /stand/unix; unix.sym read per C2-3 v6 §2.1; /sbin/kbootset
cd02b817 (174012 B) = dlm's box build; md5 67e8916c / 179712 B. dlmkit30/46 -2 from e84878e: every kit name within 14 bytes
(no renames), PORT_REV=617c64e; manifests k30 a8ce9b9d, k46 dcc2c522. New recipes: kernel-k46-m / kern46m k46.1.0.261026-58
(ET_REL 8459eaee, sidecar verbatim; abi= = the reference, ksymgate 12/12); kernel-k30-m / kern30m k30.1.0.261026-01 (brel
3fb1aa50, bss=349324, /stand/k30/unix.sym 4012b09b = sym=); z3660eth-k30/-k46 (zeth30/46 1.0.0-1) and z3660rtg-k30/-k46
(zrtg30/46 1.1.0-1): /etc/conf/mod.d/<name> verbatim + a comment-only modreg.d file, no scripts, modcheck ok. Round trip
composes both module kernels and z3660eth on both lines: 96/96. gen-catalog 72f6a72 writes no module rows yet (the round
trip writes them); z3660rtg composes only once monsw exists.

## 2026-10-26 — modtools 1.0.261026-3: pure-sh inittab scripts for the install miniroot (a080191) — not published

Same /sbin/modadmin as -2 (a206874d). postinstall and preremove are pure Bourne sh per C3-5 v4 §1.2: builtins plus mv, with
/usr/bin/cat, chgrp and rm used only behind `test -x`; -2 failed on the miniroot ("awk: not found" → pkgadd failed, the
install stopped). Behaviour unchanged (the dlm line first, once; preremove idempotent); a rewrite is a temp file in /etc
renamed with mv (0664; group sys where chgrp exists — on the miniroot the group stays root, fixed at first boot). build.sh
refuses bare external commands and unguarded absolute ones. Round trip under the miniroot's tools only: 62/62; differential
fuzz against -2's logic: 0 mismatches. Datastream md5 065b4c34 / 56320 B.

## 2026-10-26 — kbootset -11, modtools -2, ABI kit packages dlmkit30/dlmkit46 (amix-dlm f5ce731) (0c6a4a4..c2c5d3d) — not published

kbootset -11: /sbin/kbootset 013fe25f (= dlm's box build); gate 2 needs abi= on a module kernel, gate 6 counts an ET_REL
kernel's bss. modtools -2: /sbin/modadmin a206874d with -B; postinstall makes `dlm::sysinit:/sbin/modadmin -B …` the first
sysinit entry of /etc/inittab (idempotent), preremove takes it out (C3-5 v3 §5). New recipe dlmkit: `make kit` in the pinned
export, each kit pinned by a manifest digest; dlmkit30 k30.1.0.261026-1.f5ce731 (1065 files) and dlmkit46 k46.1.0.261026-1.f5ce731
(1069 files) install under /usr/dlm/kit/<line>/ (proposed convention); five names over s5's 14 bytes renamed, listed in
S5NAMES; the kit sample builds with each kit as installed. Round trip 54/54. Datastream md5s move per roll; payloads do not.

## 2026-10-26 — kbootset -10 and modtools 1.0.261026-1 from amix-dlm 42df482 (02fa3a2, a2bec2d) — not published

kbootset -10: `kbootset media` composes the installed module packages into the medium's pristine generation; /sbin/kbootset
305345a3 (159988 B) byte-equal to dlm's box build; datastream md5 893fb434 / 165888 B; pkgmap unchanged (/var/kbootset).
modtools -1 (new userland recipe): /sbin/modadmin d94e5228 (GCC 14 static, byte-equal to dlm's box build; 68060-safe),
no catalog dependency, no kernel-space record; datastream md5 34cd0e5a / 50176 B; copyright carries kdedon's MIT and
amix-dlm's MIT. Round trip at 42df482 with a modtools row and install: 41/41.

## 2026-10-26 — kbootset -9 from amix-dlm a71a875 (449c1ef) — not published

kbootset composes module members through gates 1–3, writes module and param records, `status` shows which members are
loaded. /sbin/kbootset 8cb4c157 (158828 B), byte-equal to dlm's box build; datastream md5 7bb5cea7 / 164352 B; pkgmap as
before with /var/kbootset. Round trip at a71a875: 39/39. Note: the pkgmap's copyright/pkginfo mtimes are build-time, so a
rebuild changes the datastream md5 but not the binary (true since -8).

## 2026-10-26 — loader-amix -3 and kbootset -8 from amix-dlm 124b86c (1832319, e4fd3f4) — not published

Loader version 2: boot2 28100 B (c7bff405) checks a module kernel's AXK1 against the manifest (L14) and fills the arena's
AXA1; boot1 unchanged (c6c380ee); ldrinfo version=2 → catalog loader=2; ldramix -3 datastream 35328 B md5 f59b9e33.
kbootset -8 reads sidecar v5 and lays stores at loader version 2 by default; /sbin/kbootset 05c1d40f (= dlm's box build),
datastream 142336 B md5 52f6b90a, /var/kbootset in the pkgmap. Round trip takes the loader version from ldrinfo: 39/39.

## 2026-10-26 — kbootset -7 from amix-dlm f43fe08 (f25ccc2) — not published

C2-4 version 7: `kbootset commit` writes nothing when the built generation equals the default; `commit --again` writes it
anyway. /sbin/kbootset a2970b20 (135772 B, GCC 14 static), datastream kbootset-1.1.0.261025-7.pkg md5 c5d552f5 / 141312 B,
pkgmap as -6 (/var/kbootset included). Round trip's host kbootset now at f43fe08: 39/39. Staged, not published.

## 2026-10-26 — kern30u -2 and kern46z -3: upgrade targets with identical payloads (711ef91, 0b27fd6) — not published

kernel-k30-u 1.1.0.261026.01-2 and kernel-k46-z 1.1.0.261025.51-3 carry the same unix and kabi as the revision before them
(diff -r of the unpacked trees empty; only NAME, VERSION, PSTAMP differ); the 1.1 install disks carry -1 / -2 as their
pristine kernels, so the exit row's `apkg upgrade` needs a higher revision. The previous revisions stay staged. The round
trip installs the previous revision first and upgrades to the new one on both lines: 39/39.

## 2026-10-26 — kbootset -6 from amix-dlm fb77acd (a48aa2c) — not published

/sbin/kbootset 870d4752: the original SHA-256 round restored (the -5 restructure was slower on the 030) with the no-kinfo
fixes kept. Same pkgmap. Round trip pinned to fb77acd: 37/37. Kernel-space set: kern30u -1, kern46z -2, kern46zcd -2,
ldramix -2, kbootset -6.

## 2026-10-26 — kbootset -5 from amix-dlm 6c69125 (5c6706a) — not published

/sbin/kbootset 6b76c54c: the restructured SHA-256 round (about 2× on the 030) and the no-kinfo fixes. Same pkgmap as -4.
Round trip pinned to 6c69125: 37/37 on both lines. Kernel-space set: kern30u -1, kern46z -2, kern46zcd -2, ldramix -2,
kbootset -5.

## 2026-10-26 — kernel-k30-u 1.1.0.261026.01-1: the K030-U with kinfo (c5019ae, 06253b6) — not published

The K030-U that amix-kerntools cut with kinfo (build 68030-261026-01): /stand/k30/unix (brel dfa6a1d1) and the kernel
build's sidecar (bss=344916) copied verbatim into a pure-files package; the recipe checks the inputs (elf2brel reproduces the
brel; bss-tail = the relocator's figure). The r7 stand-in is superseded (refuses to build unless KERNEL_K30_STANDIN=1, never
catalogued). The round trip runs the 030 line beside k46 on its own root and store: 37/37, incl. gate 3 refusing a Z3660
root for K030-U. Kernel-space set: kern30u -1, kern46z -2, kern46zcd -2, ldramix -2, kbootset -4.

## 2026-10-26 — kbootset -4 from amix-dlm d64bad7 (83a0f1f, f96e552) — not published

/sbin/kbootset 9cf75c1c creates the journal's directories itself; the package also ships /var/kbootset (d none 0755 root sys),
the directory apkg's trigger points the journal at (the stage-2 exit row found it missing on a fresh box). Supersedes -3.
The round trip pins d64bad7, no longer creates /var/kbootset itself and checks the pkgmap entry and the installed
directory: 25/25. Current sets for publishing: kern46z -2, kern46zcd -2, ldramix -2, kbootset -4;
grep/less/make -4.

## 2026-10-25 (night) — kbootset -3 from amix-dlm db0ef3a (c9eb388) — not published

kbootset 1.1.0.261025-3 carries /sbin/kbootset f4a6632b (the `retry` verb, C2-4 v5), reproducible from a git archive of
db0ef3a; supersedes -2. The round trip pins kbootset to db0ef3a, 23/23. Proposed set for publishing:
kern46z -2, kern46zcd -2, ldramix -2, kbootset -3, grep/less/make -4.

## 2026-10-25 (night) — gcc14 revision -4 on -m68020-60; kernel-space packages -2 with bss= (87d6dc8..4c35db0) — not published

TOOLCHAIN=gcc14 defaults to -m68020-60; the FPU gate fails any fs*/fd* form (040/060-only, absent on a 68881/68882) in every
ELF and archive of a payload and names the symbol — it caught the toolchain's own runtime (libamixc99 amix_vsnprintf, libgcc
__floatundidf) before gcc14-cross-amix was rebuilt for 68020-60. grep, less, make re-minted as -4 on the rebuilt runtime:
20/20 EQUAL with the period builds on the emulated 68030 and 68060. Kernel-space -2 (C2-3 v4): the conversion step writes the
shipped-form sidecar with bss= (KD060-Z 283 469, ZA-CD 284 945, K030-U 344 918, measured twice); loader-amix and kbootset -2
from amix-dlm 1230e8b (boot2 27 434 B); round trip on apkg 72f6a72 + kbootset 1230e8b 23/23 incl. the bss= negative.

## 2026-10-25 (night) — kernel-space packages; gcc14 phase-2 smoke (9e54df8..a8f45d2) — minted, not published

kernel-k46-z 1.1.0.261025.51 and kernel-k46-zacd 1.1.0.261025.52: the port's KD060 kernels as brel (27 % smaller; axrel proves
both forms bind to the same image), sidecar verbatim except size=/sha256= restated for the shipped form; kernel-k30-u is a
stand-in, never catalogued. loader-amix 1.0.261025 (/stand/loader/{boot1,boot2,ldrinfo}, loader version 1) and kbootset
1.1.0.261025 (/sbin/kbootset, userland), built from amix-dlm fb9c1ce. recipes/common/kpkgroll.sh (pure-files roll),
dlm-src.sh; tools/kspace-roundtrip.sh: gen-catalog → apkg 0.3 -R → kbootset build/commit/check, 20/20, with gate-1 and
gate-2 refusals. gcc14 phase 2 (tools/gcc14-smoke/): grep and less byte-equal to the period builds on the emulated 68030 and 68060; make dies on
the 030+68882 with -mcpu=68060 FPU forms and matches with -m68020-60.

## 2026-10-25 — TOOLCHAIN=gcc14 selector and gates; grep, less, make recipes ported (414de4a, b8985c1)

A selectable GCC 14 toolchain (Antti's gcc14-cross-amix, userland only) beside the period default:
recipes/common/gcc14-env.sh with the switch items (SVR4/unix predefines, prototypes, hard-float), gates for DT_NEEDED bare
names, 68060 safety and the libc %lld printf defect (tools/gate-gcc14-selftest.sh, 10 checks). grep, less and make build with
TOOLCHAIN=gcc14 (one source patch for less). Emulator proof of the three packages and PHASE2.md still to come (the run was
stopped mid-way); nothing published.

## 2026-10-13 — initial public release (github.com/jusii/amix-packages)

Published from a fresh root: the recipes, the 68060 gate and its selftest, the registry and the docs as they
stood on 2026-10-13. LICENSE MIT; NOTICE lists the licences of the packaged programs and carries Amiga
Corporation's wording. Hashes cited above refer to the private development history.

## 2026-10-05 — 68060 re-mint of seven add-on packages, staged, not published (7942bb1..0109c8f)

A strict, permanent 68060 gate: any 64-bit MUL.L/DIV.L, MOVEP, CMP2, CHK2 or CAS2 fails the build, on every
file and archive, on the staged payload and on the rolled datastream (three scanners; selftest 10/10).
Re-minted through gcc-cross-amix 2ab2b22 as package revision -2: acompat 0.1-2, zlib 1.2.13-2, patch 2.5.9-2,
gzip 1.3.12-2, less 704-2, gtar 1.14-2, make 3.81-2; only the translation units that had sites changed.
grep 2.5.1a-2 and amix-benchmark 1.3 are clean and unchanged. tools/qemu060: old versus new site objects under
qemu-m68k as a 68020 and a 68060, 15 cases PASS. Staged at build/staging-060-20261005.

## 2026-09-26 — batch-2 PUBLISHED: grep 2.5.1a-2 (the LC060 fix), tar 1.14, make 3.81 (6139e66, d3502d3, 712e71a, 7cd0f88)

The published grep 2.5.1a carried two 64-bit MUL.L (gnulib strtoull/xstrtoumax on the -A/-B/-C/-m
path) that SIGKILL on the 68LC060; the shared D4 gate had been vacuous (0df1e71 fixed it). grep is
re-minted as 2.5.1a-2 from the D4-clean recipe (3559855), bench-proven on the emulated golden 030
including -A/-B/-C/-m, and published with tar 1.14 (PKG gtar, catalog name tar) and make 3.81 —
served catalog md5 20308547…, 41 entries; the old grep-2.5.1a.pkg stays served but decatalogued.
Registry carries the published blocks; the repo status notes say BATCH-1 client E2E done, batch-2
staged then published. Still owed: a D4 behavioural check of grep/tar/make on the LC060 itself.

## 2026-09-26 — batch-2 minted (tar 1.14, make 3.81); the D4 gate could not fire; BATCH-1 client E2E; MIT licence (02a962c, 3892a4b, 0df1e71, 3559855, dc34d0b, 9a4dd46, bc7e4bf)

amix-benchmark registry dates relabelled 2026-09-20 → 2026-09-16 (ledger clock drift). LICENSE: MIT,
copyright 2026 Jussi Alanärä, for this repo's own content only (libamixcompat BSD-2, recipe patches follow
their upstream, packaged programs keep their own). The D4 gate grepped for a mnemonic binutils 2.8.1
never prints; it now classifies MUL.L/DIV.L by opword and extension word, allows only the
vector-61-emulated #imm form, and self-tests first. tar 1.14: pwgr via recipes/common/amix-pwgr.c with
a dynamic link kept, an lstat static-header-wrapper trap caught, 7 patches. make 3.81: -D_POSIX_SOURCE
+ a config.h.in patch, jobserver on, -l stubbed. Both bench-proven (stock pkgadd, smoke, apkg client
round trip against a local staging catalog). BATCH-1 client E2E: acompat, patch, zlib, gzip, grep and
less all PASS with apkg 0.2 on the emulated golden 030 against a byte-identical mirror of the live
catalog. Traps recorded: gcc-cross libgcc lacks the 68000 SI helpers (no -m68000 escape); the wrapper
passes -include to ld; heirloom pkgremove takes 5–10 host minutes on the emulated 030 and dies to
amixrun's SIGHUP unless run under nohup; a bench disk's /var/sadm/install/contents came back garbled
after apkg install/remove runs (kept as evidence, cause open).

## 2026-09-16 — amix-benchmark: our own suite minted as `amixbench` 1.1 → 1.2 → 1.3, PUBLISHED, client E2E on the real LC060 (02938c7, 7c6d72a, d29ebde, e34b6f2, ea302fb)

New recipe `recipes/amix-benchmark` (our own suite, outside the 23-package roadmap): catalog name
`amix-benchmark`, SVR4 pkginst `amixbench` (the 9-character limit), `/opt/amix`, category utility, no deps;
the m68k binaries + `runbench.sh`, BUILD-INFO, generated PROVENANCE, man page and fieldkit README ship
VERBATIM (unstripped) from the amix-kerntools fieldkit, sha256-pinned in `pin.sh`, DT_NEEDED libc.so.1 only;
offline `tests/smoke.sh`. 1.1: packaging metal-proven on the real 68LC060 A4000D but the no-arg suite stopped
after fpu.dhry — the driver's `matrix_rows | while read` pipe was drained by the benchmark children. 1.2:
re-mint at fieldkit 1.2 (`</dev/null` on all children; binaries unchanged). 1.3: `whet` dropped — it
statically defines libm from the sysroot's `/usr/ccs/lib/libm.a` (Commodore/AT&T object code; 1.2 never
reached the catalog); smoke step 7 refuses any binary defining libm.a symbols. PUBLISHED via
the packagemanager's `publish.sh`: `extra/amixbench-1.3.pkg`, md5 8f055b9d…, 132608 B, catalog 38 → 39.
Client E2E PASS on a fresh v7.1.4 install on the real LC060: `apkg update` → `install amix-benchmark`
(catalog name ≠ pkginst, resolved) → 69,953 dhry/s → remove clean; the bounded default suite completes on
soft-FPU metal in 369 s. Date note: the registry's "2026-09-20" labels are the ledger's clock drift — the
real date is 2026-09-16 (relabelled in a follow-up commit). The licensing bar that removed `whet` was
lifted on 2026-09-23; a 1.4 with whet follows the kerntools fieldkit re-mint.

## 2026-09-15 — the four review follow-ups closed (6586963)

PORTING.md:40's RAM citation repointed to the packagemanager's current RAM notes and the
drifted `llms-full.txt` citation dropped; rsync's version record no longer claims two binding floors
(INTEROP is the hard floor, MEMORY a non-binding consideration); the x11 sizing question is
closed (no per-package byte cap exists; the ~6 MB split is a low-RAM courtesy).

## 2026-09-16 — the 16 MB RAM ceiling retracted from the porting docs and the registry (ce22af0)

PORTING.md, ROADMAP.md, the registry rationales and one source comment no longer state a 16 MB Fast-RAM
ceiling: the measured envelope is 64 MB on the stock 030 bench rig and 128 MB on real 040/060 silicon
(amix-kerntools `docs/ram-limits-reconciliation.md`); `version.chosen` untouched everywhere, INDEX.md
regenerated identically. Review follow-ups still open: PORTING.md:40's pointer into the packagemanager's
notes now lands on the wrong paragraph (RAM text moved to lines 160–196), a drifted llms-full.txt line
citation, the rsync.yaml "two floors" lead, and ROADMAP §7's deferred x11 sizing question (answer: no
per-package byte cap exists).
## 2026-09-15 — BATCH-1 published: registry, catalog-layout docs and the overtaken prefix decision (f6d2584)

Recorded, post-publish, what `../amix-packagemanager/tools/repo/publish.sh` did: six registry entries
(`acompat`, `patch`, `zlib`, `gzip`, `grep`, `less`) move `packaged` → `published`, each with a
`published:` block (date, catalog file under `pkgs/extra/`, md5, size — catalog 32 → 38). `registry/README.md`
documents the field and fixes `libamixcompat`'s `catalog_name` to `acompat`; `INDEX.md` regenerated. The
stale `/pkgs/<category>/…` wording corrected to the provenance-grouped layout (`pkgs/<set>/…`); `cats.conf`
was not staged with this publish. `COEXISTENCE.md` §7 and `ROADMAP.md` record honestly that the `/opt/amix`
prefix blessing was still open when BATCH-1 published (`patch`/`acompat` under `/usr/local`, the other four
under `/opt/amix` — now a live catalog fact). Client E2E for the six: pending on the metal. Reviewed and
landed 2026-09-16.


## 2026-09-15 — publish target moved: the LAN-only host retired, pkg.amigaux.org is canonical (c3cbbe6)

The family package repository moved off its former LAN-only host to the publicly reachable
`pkg.amigaux.org` (catalog at `/catalog`, packages under `/pkgs/<category>/…`), served plain HTTP for
the HTTP/1.0 `apkg` client. The repo's publish-target notes, `PORTING.md`'s transfer-laws entry and
`ROADMAP.md`'s publish-BATCH-1 status now point at the new host and cite
`../amix-packagemanager/tools/repo/publish.sh` (`PUBLISH_DEST` set by the maintainer,
`PUBLISH_URL=http://pkg.amigaux.org`) as the manual publish path. BATCH-1 published there 2026-09-15.


## 2026-09-14 — the graphics lane decided: X11R6.3 and Mesa 3.1 (5284e08, aed07fd)

- `isoriano1968/x11r6.3-amix` (the `Xzz9000` server) and `isoriano1968/mesa-amix` (Mesa 3.1) will
  be packaged for the catalog. `ROADMAP.md` gains a decision: the lane builds NATIVELY on the box: the
  cross wrapper has no `-shared`/`-G` path and bakes host paths into `DT_NEEDED` (only `libc.so.1`
  carries a SONAME on this target), and X11R6.3 needs imake/makedepend/bdftopcf/mkfontdir/rgb to
  *run* on the target — plus a §7 sizing the seven-package split (x11r63lib/srv/cli/f75/f1c/dev +
  mesa31, ≈26 MB estimated, ≈1.3× stock X11R4's measured 19.8 MB). A native GCC 2.7.2.3 (stock
  `cdev` ships 1.4.2) and a ZZ9000 kernel driver on the bench recorded as open prerequisites.
  `registry/` gains the seven `candidate` entries (tier 5, difficulty H); `INDEX.md` regenerated
  (23 → 30). Not before 2026-09-19.
- `PORTING.md` and `recipes/README.md` corrected: the `$CC -E` preprocessing trap was fixed in
  `gcc-cross-amix` 3c2d272 (2026-08-29); marked historical in place, `amix-cpp` kept.


## 2026-09-01 — docs currency and harness hygiene after BATCH-1 (0fd63c9..eccc7ff)

- README rewritten as a front page that describes the repo as it is (six ports, the harness, the
  registry) rather than as it was on day one; the plan documents brought up to what was actually built.
- `PORTING.md` folds in the four traps BATCH-1 paid for and brings section 8 to six ports.
- Harness resolves the sibling repos relative to the checkout, not to `$HOME`.
- The category taxonomy closed: the registry's categories are agreed, not proposed; `registry/INDEX.md` regenerated.
- Reviewed and landed 2026-09-14.


## 2026-08-30 — BATCH-1: the first four real tools ship (zlib, gzip, grep, less) (88d45df..1330aa3)

Four ports built cross, rolled to `.pkg`, and bench-proven end to end on the emulated golden 030:
stock `/usr/sbin/pkgadd` (exit 0) → exercised by absolute path → `pkgchk` 0 → gzip+grep `pkgrm`
clean, one transcript. All install under `/opt/amix`, coexisting with stock (grep never touches
`/usr/bin/grep`); all four D4-clean (no LC060 64-bit-multiply hazard).

- **zlib 1.2.13** — first library on the line; static `libz.a`; the recipe compiles the objects so
  `gzprintf` keeps the secure `vsnprintf` path (asserted via `nm`).
- **gzip 1.3.12** — the first `.gz` on the box; self-contained (no libamixcompat), `match.S`
  disabled (SGS-assembler hazard).
- **grep 2.5.1a** — `-r`/`-o`/`--color`; bundled regex forced; `strcasecmp` from libamixcompat.
- **less 704** — a 2026 pager on 1992 SVR4 via `regcmp` (libgen) + the termcap API (`-DUSE_TERMCAP`);
  self-contained.
- Corrections folded to the registry: gzip/less link zero libamixcompat symbols (`depends.build`
  → []); gzip license GPL-3.0 → GPL-2.0-or-later. All four registry entries `status: packaged`
  with the real verification block.

Publication remains out of scope here (a separate, manual step). Cross-repo: gcc-cross-amix's wrapper puts
`-I<sysroot>/usr/include` ahead of a package's own `-I./lib`, silently defeating gnulib header
replacement (bit gzip; will bite coreutils/diffutils/tar) — a fourth wrapper fix for the gcc-cross
reconciliation.

## 2026-08-30 — Wave-0/1 kickoff: coexistence policy, stock audit, first-batch pick (2467986)

- **`COEXISTENCE.md`: install under a shared `/opt/amix` prefix**
  (`--prefix=/opt/amix`, one `{bin,lib,man,share}`). `/usr/local` is reserved for the user's own
  hand-built binaries — packaged and non-packaged software stay in separate trees; never overwrite
  a stock-owned file; supersede stock by PATH `/usr/local/bin:/opt/amix/bin:/usr/bin:/bin`; port a
  tool only if it adds value over stock. `/opt` is SVR4's own location for add-on packages (cf.
  OpenCSW `/opt/csw`, Solaris freeware `/opt/sfw`).
- **Real `pkgadd` path-conflict behaviour recorded** (traced in the heirloom engine source): the
  stock admin default `conflict=ask` prompts, `nocheck` overwrites (co-owning the file), `quit`
  aborts — so `/opt/amix` (a tree no stock package owns) sidesteps the whole conflict class.
- **Stock-userland audit** for every Wave-0/1 tool, from real `amix-packagemanager` data: `core`
  ships `make`/`tar`/`grep`/`diff`/`compress`; `gzip`/`less`/`bzip2`/`rsync`/`zlib` are absent from
  `core`; `public/bin` = bash/elm/gcc/gdb; `patch` is Larry Wall 12u4. A `coexistence:` block is
  now on all 12 Wave-0/1 registry entries.
- **`BATCH-1.md`: first batch = zlib 1.2.13, then gzip 1.3.12 / grep 2.5.1a / less 704.**
- The category taxonomy resolved on the packagemanager side (`utility`/`editor` groups
  declared, `extra` set carries this repo's userland).

## 2026-08-28 — the line runs end to end: libamixcompat 0.1 and GNU patch 2.5.9 (df5b665..3ea58f1)

The first two packages built, rolled to SVR4 `.pkg` datastreams, installed with the **stock**
`pkgadd` on the emulated golden 030, exercised and removed. Publishing remains a separate
manual step, untouched here; the category taxonomy stays open — a local pkgadd from a
datastream needs no catalog. Both packages sit at `CATEGORY=development` (an existing group).

- **`acompat` 0.1** — first-party C89 shim, the blocker 17 of 23 registry entries carry.
  snprintf/vsnprintf written out (SVR4.0 printf has no `ll` modifier — `%llu` desynchronises
  varargs), float conversions delegated to libc's sprintf, `%n` deliberately unimplemented.
  5167-case host differential against glibc (0 failures) before any m68k instruction; shipped
  `acompat-test` reports 48/48 on the box.
- **`patch` 2.5.9** — fetch-pinned, cross-configured, no upstream patches. Correction landed:
  Amix is NOT patch-less — the stock `public` package ships Larry Wall patch 12u4 (1990); 2.5.9
  supersedes it.
- **Five corrections the bench forced into the plan** (none of PORTING.md's predicted-hardest
  actually was): `$CC -E` does not preprocess (autoconf silently used the host `/lib/cpp` →
  wrong `HAVE_*` — fixed by `recipes/common/amix-cpp`); the `__STDC__` gate is THREE keys, and
  `-D_POSIX_SOURCE` (which the guide warned against) is the one that works for patch; stock
  `pkgadd` corrupts a relative symlink target and reports success (targets now absolute);
  `environ` and one-argument `_abi_gettimeofday` join the library-dependent symbol set.
- Three silent `gcc-cross-amix` wrapper bugs found and routed around in `recipes/common/`
  (fixes belong upstream): `-E` unimplemented, a named archive placed before objects, and an
  explicit `-l` suppressing the implicit libc.

## 2026-08-28 — the repo opens: PORTING.md, the roadmap, and a 23-package registry (fe63c45..4c867e7)

- **Bootstrap** (fe63c45): role, edges (amix-packagemanager is the .pkg/catalog authority,
  gcc-cross-amix the toolchain), the (then LAN-only) package host as the manual publish target,
  recipes-in-git / fetch-at-build conventions.
- **PORTING.md** (6abf255): the standing constraints guide, probe-verified against the real
  cross toolchain rather than distilled from prose — the wrapper IS the compiler (`-S`
  bypasses all six fix_asm repairs), the `__STDC__` header gate proven (131 headers,
  sigaction incomplete in the ANSI view), the libc surface inventoried by nm (no
  snprintf/vsnprintf/realpath/getpagesize — and gcc 2.7 implicitly declares them anyway),
  SVR4 /proc is 37 PIOC ioctls, and corrections to the brief it was given: config.sub knows
  m68k-cbm-sysv4; the PKG name limit is 9 chars and truncates silently; stock Amix REQUIRES
  an FPU — printing a float dies SIGSYS on FPU-less parts (the family's FPE kernel is what
  makes LC060 boxes viable targets). 16 claims carry explicit UNVERIFIED tags.
- **ROADMAP.md** (ce80a86): the three-jobs framing (re-mint proven Amix builds / modernise
  ssh+TLS / port what's missing), Waves 0–4, ten standing decisions (LAN-proxy
  everything; link -lcurses; static + in-executable getpwnam; the 060 objdump mulu.l gate;
  never autoreconf — the gnulib wall is the boundary), six cross-repo dependencies.
- **registry/** (f175c48): 23 candidate packages, schema projecting into the
  packagemanager's live catalog format, mandatory cpu_lanes with the 060 gate, shared
  blocker ids (SHIM-SNPRINTF appears in 17 of 23 — libamixcompat is objectively first),
  generated INDEX.md. **recipes/** convention (4c867e7). No .pkg minting until the
  category-taxonomy decision lands with the packagemanager side.
