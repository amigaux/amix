# Changelog

## 2026-12-26 — amix-base 1.0-61: the DNS switch at boot renames files over, never unlinks (dec4b760)

- The DNS switch ifup makes at boot no longer leaves a moment without `/usr/lib/libsocket.so` (the stock `ln -f` removes the name before linking) or with an empty `/etc/netconfig`: each is made under a name of its own and renamed over. An inetd that sac started in that moment, at the end of a first boot, failed for the whole boot (no telnet or ftp). resolv.conf and hosts are replaced the same way, owner and mode kept.
- 1.0-60 was not published. Only ifup.subr and the ifup man page differ from it.
- Tested in emulation on both kernels: with the step widened to 40 s, 1.0-60 lost inetd on 8 of 9 boots and 1.0-61 on none; first boots with and without a name server, upgrades from 1.0-58 and 1.0-60, removal, 18 shutdowns with the corrected init. Package sha256 883cff6b.

## 2026-12-26 — amix-base 1.0-60: the shutdown stall of init corrected; initwatch; the root disk's lines never held (361f8ff0, a0040bdc, 6e856137, 69c5fdd9, 9a32e2bc, bb199800, 1c77d789, d125d1d5, 99c9d7b7, d1b51021)

- initfix(1M), new: at installation amix-base corrects the stock 2.1c `/sbin/init`, which can stop at a run level change before the shutdown scripts run. The correction holds SIGCLD while init's `/etc/initpipe` handler reads and releases it at the end (28 bytes; sum 35937 62). The original is kept as `/sbin/init.stock`; `initfix revert` or removing amix-base puts it back. The corrected init is in use from the next start. The rename breaks the stock hard link with `/usr/sbin/init`, which keeps the original and which nothing starts; `pkgchk` reports that link.
- initwatch(1M), new: a second net. When init has not gone on 20 seconds after a run level request, it wakes init once (SIGALRM) and says so on the console and in rc.log; 20 seconds later a second line names `sync; sync; /sbin/haltsys`.
- The mount step never holds the root disk's own vfstab lines after a controller change. `/etc/amigaux-release` says amigaux 1.1.6.
- 1.0-57 to 1.0-59 were steps on the way and were not published; 1.0-59 carried an earlier 8-byte form of the correction, which could crash init on a 68060 and is replaced at installation.
- Tested in emulation on both kernels: upgrades from 1.0-56 and 1.0-58, forced stalls, 92 plain shutdowns. On a real A4000 with a Z3660, after an upgrade by the package manager: 11 shutdowns with the 68060 and 11 in its 68030 mode, all clean. Package sha256 711dd871.

## 2026-12-23 — dhcp-client 1.0-11, amix-base 1.0-56: a lease file from the last boot no longer counts as held (9ea7a721)

- dhcp-client 1.0-11: `dhcpc -q` counts only a lease the running daemon bound; a new daemon reads the last boot's lease file for its INIT-REBOOT address and removes it. A boot whose DHCP server does not answer within ifup_dhcpwait now gets the interface's static fallback instead of no network, and the lease is applied over it when it comes. With 1.0-10 (1.1.4 and 1.1.5) such a boot could stay without an address until a server answered.
- amix-base 1.0-56: ifup(1M) and rc.conf(4) document ifup_bound.
- Host test test-held.sh (13 checks); emulator rows on both kernels: upgrade from 1.1.5, normal boot, server 60 s late, no server.

## 2026-12-22 — amix-base 1.0-55: the 1.1.5 release (5c7e8de0)

amix-base 1.0-55: /etc/amigaux-release says amigaux 1.1.5; amigaux-release(4) and the README name 1.1.5. Nothing else changes. Tested in emulation on both kernel lines: the upgrade from 1.0-54 and fresh installs.

## 2026-12-15 — amix-base 1.0-54: what the boot starts gets a login's file size limit (433ec9a1, 9cb32eef, 81b1f3e6)

What the boot starts (rc, cron, inetd's rsh and rexec, dropbear's ssh sessions, the display manager's sessions) gets the file size limit of a login, ULIMIT in /etc/default/login (4194303 blocks, 2 GiB, soft and hard), in place of the kernel's 256 MiB. /etc/inittab runs ten entries through the new /sbin/initlimit (initlimit(1M)); the console getty runs as shipped and the console login is as before. With no file, no ULIMIT line or a bad value nothing is changed and the command still runs. An edited /etc/inittab is kept: the new one is /etc/inittab.new and the update says so. In effect from the next boot. A client that the CDE session starts gets the soft limit; its hard limit stays unlimited. default(4) and inittab(4) updated. SOURCE_EPOCH is pinned (md5 65ff7a58908848d4aab8ba82d013ebc3). Rows on k30 and k46: the update from 1.0-49, ssh, cron, rsh, dtlogin and xdm sessions, an edited inittab, a missing or bad /etc/default/login, a fresh 1.1.4 netinstall then upgrade.

## 2026-12-09 — amix-base 1.0-49 on 1.1: vfstab lines held after a controller change; the root's swap kept; the page size from the kernel (63ed58c5, 2d8add24, e43a7333, c6d21d75, 4aa00c10)

The mount step (S01MOUNTFSYS, new page mountfsys(1M)) keeps the controller cards as `kbootset cards` lists them in /etc/amix/cards, written at install and when a new numbering is accepted. At a start where the cards differ, a mount line of /etc/vfstab whose disk name is on a card that changed is not mounted: the console and rc.log name the line, the disk's new name when its card can be told, and what to edit; every other line is mounted as before. /etc/vfstab is never written. The next start after vfstab is edited, or `sh /etc/init.d/MOUNTFSYS accept`, takes the new numbering. Before, the old name was checked and mounted wherever it now pointed, another disk included. The swap step adds the root disk's swap slice under its new name when vfstab still has the old one, and says so, and it takes the page size from the kernel (no change on 1.1's kernels). SOURCE_EPOCH is pinned (md5 5641caede34d1bbd4e21b519072f6ad0). The update from 1.0-44 passes on k30 and k46 with the conffiles and vfstab untouched; with an A4091 fitted, the old /data name that mounted the A4091's disk under 1.0-44 is held and named, and is mounted after the edit. Rolled again in the build image of the gcc14 re-pin: the same bytes.

## 2026-12-07 — syslog 1.0-3 on 1.1: the pid file checked by ps (fa227b1c)

init.d/syslogd takes /etc/syslog.pid as the daemon's only when `ps -p` names that pid syslogd. The file outlives the boot: on the first boot after the 1.1.4 update to the published tree, another process held its pid when the script checked, and syslogd was not started (k30 and k46). Stop also sent that process TERM. A file naming anything else is now removed and said in rc.log; start then starts the daemon, stop signals nothing. The same package as next's 1.0-3 (md5 f06271d7; SOURCE_EPOCH pinned to its build).

## 2026-12-06 — amix-base 1.0-44: boot swap only on the root disk (c8b27682, 160ca41c, 76b2c251)

The boot swap step adds a swap slice only when it is on the root disk as `/etc/devnm /` names it at that boot, or when its /etc/vfstab line has `otherdisk` in its mount options. After a controller's driver or board is added or removed, the card numbers in disk names can move. A vfstab swap name that then opens no disk, or another disk, is left alone, with one console line and one rc.log line naming it and the reason; before, its slice was added as swap and overwritten. Swap files need no mark. bootswap(1M) says how to mark and correct a line. SOURCE_EPOCH is pinned to the build of record (md5 134535cf143af4dbc7c1a2f234ea4268). The update from the 2026-12-06 tree passes on k30 and k46 with the conffiles and vfstab untouched. Tests: test-swap's mock sed no longer races.

## 2026-12-06 — amix-base 1.0-42: devnodes safety and short boot pass, ntpsync -i, bootswap recipe (11243da1, 2d1dc60b, 87017a7c, 431761e7, 146cb52d, 620ec65c, 6e2e4030, f61c45b0, 56639056)

devnodes no longer removes and re-makes every device node when its listing fails (ls or xargs; this xargs takes 470 bytes a line at most). With no node listed while one is there, it changes nothing, says so and exits 1; a node that a cut-short listing leaves out is left and reported. At boot, while the package database is unchanged since the last full pass (/var/adm/devnodes.stamp holds its inode and size), devnodes lists only the driver modules' nodes, not the 850 nodes of a 1.1 system; a package change or a run by hand makes the full pass. A pass with nothing to do logs one line. ntpsync -i, the boot's crontab check, no longer reads the four ntp settings it does not use. bootswap(1M): add a new swap file in 32 MiB areas (64 MiB on a 68040/68060 kernel); the one-area form printed before is refused straight after the write by a 68030 kernel on a 16 MB machine. SOURCE_EPOCH is pinned to the build of record (md5 e445524b19c5d991e268f863f8d2183a). Upgrades over 1.0-41 with apkg on k30 and k46 with the conffiles untouched. Tests: test-ntp no longer fails when the clock reads :55; test-display gives the same answer whichever shell runs it.
## 2026-12-03 — syslog 1.0-3: the pid file checked by ps (86f0e802)

init.d/syslogd takes /etc/syslog.pid as the daemon's only when `ps -p` names that pid syslogd. The file outlives the boot; when a later boot gave its pid to another process, start left syslogd unstarted without a word and stop sent that process TERM. A file naming anything else is now removed and said in rc.log; start then starts the daemon, stop signals nothing. syslog 1.0-3.

## 2026-12-02 — the display test gives the same result whichever shell runs it (9a8a708a)

test-display.sh's stand-in xstart for the boot cases was written with echo, whose backslashes dash and bash treat differently, so the harness run by bash failed one case. It is a quoted here-document now, and the header says the shell under test is the argument, not the one running the file. 219/219 in all nine harness and shell combinations. Tests only; goes into 1.0-42.

## 2026-12-01 — amix-base 1.0-41: xstart says when X needs root (36088af5, cd1ebd2e, 1ea51c75)

With an RTG card present and a user other than root, xstart now stops with the reason: X on the card starts only as root; log in as root and run xstart, and for CDE, as root, xstart -dtlogin or "start dtlogin" in /etc/display. Before, it silently started the native server, whose screen is behind the console. xstart -n says the same and exits 1. A native start now says its screen is behind the console (left Alt-Esc). S95display's log line is fixed: with "start dtlogin" the stock sh printed three errors at every boot and logged nothing; test-lint flags that nested-quote form in every shipped script. xstart(1) covers leaving the login screen. SOURCE_EPOCH is pinned to the build of record (md5 b5e189ec87711506aa0f82568102111d). Tested in emulation on k46 with a ZZ9000.
## 2026-11-30 — test-ntp no longer fails at second :55 (0c7d7c61)

net/test-ntp.sh no longer fails when the host clock reads :55, where ntpsync's wait for the next minute before setclk is "sleep 5". It counts the boot waits before rdate, and a fake clock covers seconds :20, :00 and :55. Tests only, no package change.

## 2026-11-30 — amix-base 1.0-40: /etc/amigaux-release (22e27ad3, 9aee7249)

/etc/amigaux-release names the installed release on one line ("amigaux 1.1.4"), written at package time from media/VERSION, with page amigaux-release(4). Not a conffile, so every release and point release brings a new amix-base revision. interfaces(4) names zzn0, the MNT ZZ9000's Ethernet. SOURCE_EPOCH is pinned to the build of record (md5 460dc011fb9d612a30b14b830ebca50a). An upgrade from 1.0-38 passes on k30 and k46 with the conffiles untouched; the other four base packages keep their published bytes.

## 2026-11-27 — five published base packages pin SOURCE_EPOCH (1e57613e)

amix-base 1.0-38, amixrt 1.0-5, cxxrt 1.0-1, dhcp-client 1.0-10 and syslog 1.0-2 pin SOURCE_EPOCH to their published builds (bytes unchanged, proven by rebuild against the 1.1 catalog), so a later docs commit leaves their bytes unchanged.

## 2026-11-22 — cxxrt 1.0-1 (new) (8e1ab748)

/usr/lib/libstdc++.so.6 from gcc14-cross-amix 276ef49 (62530457, 1796012 bytes), the shared C++ runtime for programs linked with g++ -shared-libgcc or against a g++ -shared library, so exceptions cross between them. Set base, needs amixrt. Proven on k30 and k46 with an exception thrown in a shared library and caught in the program.

## 2026-11-22 — amixrt 1.0-5 (cf538e64)

libamixrt.so.1 from gcc14-cross-amix 276ef49 (216fdce0, 30948 bytes). More of libc for shared libraries: fpsetround/fpsetsticky, getmntent/getmntany, the getutx* utmpx functions, siglongjmp, sysinfo, syslog (openlog, vsyslog, setlogmask, closelog), vfork. A failing call stores errno through the GOT (1.0-4 and earlier left _cerror's address in errno on the first failure).

## 2026-11-20 — dhcp-client 1.0-10: the gcc14 9d13dcd rebuild (2075df7b, bdea30cc)

dhcpc rebuilt with gcc14-cross-amix 9d13dcd (fold-mem-offsets off by default): dhcpparse, dlopen_if, dlsend and udpsend lose correct offset folds. No fold the patched pass refuses and no bset/bclr rewrite; the shipped 1.0-9 had the same code, so 1.1.x was not exposed.

## 2026-11-20 — amixrt 1.0-4 (3789a135, 5b46eba4)

libamixrt.so.1 from gcc14-cross-amix 9d13dcd (release-1.1: fold-mem-offsets off by default, the PR 126121 fixes); sha256 0ae586a7 → f18b7635, 22728 bytes; only __cxa_finalize's code changes.

## 2026-11-20 — amix-base 1.0-38: dtlogin's local_uid line, man with a MANPATH list (1dcdce9d, 8c2d5deb, 6d757272, ca9c2212, 086d5dfa)

`xstart -dtlogin` gives dtlogin CDE's extended server line `:N local_uid root <line>`; without it dtlogin runs the X server as nobody, which cannot open /dev/zz9000 (xdm keeps `local`). `man` reads a colon-separated MANPATH (a CDE session's /usr/dt/man:/usr/share/man) one tree at a time, chosen by each tree's whatis; unset or one directory as before. plan.md lists cde's S78cde-rpc/K38cde-rpc and its rc.conf keys. The CDE greeter comes up through S95display on the emulator.

## 2026-11-19 — amixrt 1.0-3 (65e98c3b)

libamixrt.so.1 from gcc14-cross-amix c806d49 (release-1.1), relinked with library names first in .dynstr; 22728 bytes, sha256 0ae586a7. Only the library, pkginfo and pkgmap differ from 1.0-2.

## 2026-11-17 — amix-base 1.0-37: /etc/amigaux-release, xstart ends its own server (3330bf7b, d88e5d16, fa0e7031, 2152a5df)

xstart no longer gives the X server -terminate by default, so a client that comes and goes during start-up no longer ends the server; at a normal end the session wrapper sends the server TERM while xinit holds its connection, so it ends at once and hands the display back. "once yes" in /etc/display or once=yes still asks for the card's once option. Card limits are only raised. A missing restore command is said once, and xstart -n warns about a card with no restore line. The default session starts its xterm at +0+0, so twm holds no placement grab. New: /etc/amigaux-release ("amigaux 1.1.2"), written at package time from media/VERSION, not a conffile; each release brings a new amix-base revision; amigaux-release(4). display(4), display.d(4) and xstart(1) updated. Package of record from 2152a5df: sha256 c869d52a…, 220672 bytes. Emulator rows on both lines: upgrade from 1.0-34 keeps five edited conffiles, pkgchk clean; normal end with the server gone in 0 s, the LC060 included.

## 2026-11-16 — amix-base 1.0-36: xstart ends a server xinit left (01cbd0d1, fa48c0ae, f7f32676, c363c481)

- xstart ends a server xinit left running: when xinit is killed it does not stop the server, and xstart used to say the server had ended on its own and run the card's restore command with X still on the display. The server now always runs through a wrapper that records its pid. When xinit returns with that pid still running the card's server on this display (checked in ps -ef before each signal), xstart says so in one line, sends TERM, then KILL after XSTART_KILLWAIT seconds (10), and only then runs restore and switches the monitor back.
- Without the end-of-session mark, xstart says "the server ended on its own" only when xinit exited 0; otherwise it says xinit ended the session, with its status (xinit exits 1 when it stops the session on a signal it catches).
- man shutdown shows initwait(1M), which says what changed and that the system's page is /usr/bin/man shutdown (MAN_REPLACES, replaces.d/amxbase).
- Known limit, documented in initwait(1M): init can also stall after taking the new run level, before rc0 starts; initwait does not see it, and a second request does not end it.

## 2026-11-16 — amix-base 1.0-35: initwait, the display.d probe key (a436b58a, f8ad577b, cf1af5ae, ccdd456b, 62801d1d)

shutdown sees its request to init through: after heavy file writing on a small machine, stock init may act on a run-level request only much later, with shutdown already back at the prompt. The new /usr/sbin/initwait <level> sends the request and waits up to 30 s for the run level `who -r` shows to change; if it has not, it asks once more and prints one line, and after another 30 s says the system has not changed state and exits 1. It never halts the machine itself. /usr/sbin/shutdown (and its stock link /sbin/shutdown) is the stock script, sha256-checked, with its last line made the initwait request. Known: init can also stall after taking the new level, before rc0 starts; initwait does not cover that yet. Page initwait(1M).

display.d: a card file may name a probe (`probe <path> [args]`) that tells whether its board is there and may give node, modes and depths; xstart's auto choice runs it before the node test; %p in args and env is the node in use. Unknown keys are only warned about, and `xstart -n` exits 1 only for a mistake in /etc/display or the card in use. display.d(4) documents the contract for driver authors; its example no longer passes -ac.

interfaces(4) names the interfaces the system has (zen0, aen0, xsf0/xsf1, lo0) and points to link.d(4).

## 2026-11-06 — amix-base 1.0-34: /dev/audio (9681e6f, 711166f)

The package ships the sound device's node as `c audio /dev/audio 46 0 0660 root audio`; 46 is the stock audio driver's major on both lines, and mode and group are as for /dev/paula. The node is in its driver's class, audio, which pkgadd lays after the conffile class, so on a fresh system the audio group exists when the node is made (in class none it was made 0:0 and pkgadd exited 2). S20devnodes makes the node again when it is missing, at the record's major. devnodes(1M) and group(4) name it. test-devnodes 33/0.

## 2026-11-06 — dhcp-client 1.0-9 (d41bf6c)

dhcpc times a lease (T1, T2, its end, every wait) on times()'s clock, not the wall clock. The time step at boot comes after the lease it needs is bound; before this, a clock set back delayed the renew by the size of the step, and a clock set forward ended the lease at once. dhcpc -q trusts a running daemon's lease file. test-keep.sh tests the bound states, with the clock set both ways. dhcpc(1M) says so.

## 2026-11-06 — amix-base 1.0-33 (234f707, f6a2b00, f2cef53)

The swap boot step adds the whole swap slice by default (swap_add all), stepping down when the kernel refuses an area for want of memory. On a 68030 kernel whose guard has the eighth rule (cut 68030-261106-72 on, symbol swg_keep), the step-down's limit is maxmem/32 MiB. A kernel without the ENOMEM guard, told by its marker swg_magic read with adb, gets 30 MiB a slice whatever swap_add says, and the console says so. Swap files are added after the slices. bootswap(1M) explains /SWAPFILE for more swap than one area takes, and that swap -a lasts until reboot; rc.conf(4)'s example follows.

## 2026-11-06 — amix-base 1.0-32 (35360e7, 843a66b, aef12e4)

bootswap(1M) names swap(1M) again. xstart writes its clean marker with echo, and test-lint refuses ': > file' in shipped scripts, as the stock sh empties a file that way only the first time the command runs.

## 2026-11-06 — amix-base 1.0-31: the swap step says what it added (f396615, 6463ad4)

The swap boot step steps down when the kernel refuses an area for want of memory, for files as for slices. It tries the largest smaller size of swap_add or the kernel's limit, else half in whole MiB, not under 8 MiB, at most 8 tries an area. An area added smaller than asked, or not at all, is one line on the console and in rc.log, naming the limit on 68040/68060 kernels (maxmem/8 MiB, read with adb). bootswap(1M) gives each kernel's limit, says swap -s counts 2 KiB pages, and no longer names the missing swap(1M).

## 2026-11-04 — a compiled Python file out of the tree; tapdhcpd's MAC (ea6dc35, 7c92258)

A compiled Python file tracked by mistake is removed from the tree, and userland/base/.gitignore keeps them out. tapdhcpd's default server MAC comes from its address, so two responders on one bridge no longer take each other's traffic.

## 2026-11-04 — amix-base 1.0-30: names resolve when ntpsync is told the network is up (5f8da50)

ifup writes /var/inet/ifup.primary after the DNS step: that file ends ntpsync's boot wait, and a sync started in the gap found no name. ntpsync says what to do when names cannot be looked up (a dns line in /etc/inet/interfaces, or addresses in ntp_servers), in the log, on a run by hand and in ntpsync -n.

## 2026-11-04 — time sync at boot and hourly; amix-base 1.0-29, dhcp-client 1.0-8 (075b143, a2c2222, b1e256b)

ntpsync and /etc/init.d/ntp (S77ntp) set the clock through rdate (SNTP) at boot, in the background, and hourly from root's crontab. The servers are the DHCP option 42 time servers of the leases dhcpc holds, then rc.conf's ntp_servers (default the pool), each bounded by ntp_timeout and ntp_retries. Each outcome is one rc.log line; the hourly run slews and logs only changes. After a sync the battery clock is set with the corrected setclk -s, never the stock one, whose -s writes the wrong year. dhcpc requests option 42 and records it as DHCP_NTP. rc_bg ignores SIGHUP, so a boot script run by hand from a login keeps its background run. xstart's failing exits returned 0 under the stock sh, which exits with an EXIT trap's last status; xstart now ends in finish <status>, and test-lint.sh flags an EXIT trap in any shipped script. ntpsync(1M).

## 2026-11-03 — amix-base 1.0-28; mkdir -p lint (4dcf3f6, fd63efb)

ifup no longer expands a "*" row key as a file name pattern (ifup -n printed a file name as the row); amix-base 1.0-28. test-lint.sh checks that every mkdir -p in the scripts base installs stands behind [ -d <dir> ] || for the same directory (the stock mkdir -p exits 2 on a directory already there); "# lint: mkdir-p" marks an intended exception. The ifup, devnodes, syslogd and rc_bg tests run under a mkdir that refuses an existing directory and make each directory twice. The four shipped sites were already guarded.

## 2026-11-02 — amixrt 1.0-2 (721fd88)

libamixrt.so.1 stripped (38456 → 22728 bytes); allocated sections and .dynsym unchanged. Package md5 408850aa.

## 2026-11-02 — xstart ends the server with the session; amix-base 1.0-27 (45fe98a)

- A session's server now gets the card's display.d `once` option (X11R6's -terminate, the system server's -once, or none), so it exits when the session ends instead of resetting first.
- On a 68LC060 that reset took up to 30 s, and xinit killed the server after 10 s without its hand-back to the Amiga video.
- xstart now waits up to XSTART_WAIT (60 s) for an X server still on the display and then refuses, instead of starting a second server that fails with "Cannot establish any listening sockets".
- amxbase-1.0-27 md5 2580dd91.

## 2026-11-02 — dhcpc lives on when -b stopped waiting; dhcp-client 1.0-7 (2c058ba)

The daemon told the foreground dhcpc -b of its first lease only after the BOUND hook. When -b had already returned (a hook longer than the wait, or a lease that came late), that write raised SIGPIPE and ended the daemon without a log line, so the lease was never renewed. tell() now ignores SIGPIPE for that write. test-tell.sh tests it on the host. dhcpc-1.0-7 md5 878d3d2a.

## 2026-11-02 — ifup: the kernel's domain, a lease still being applied; amix-base 1.0-26 (8e185fd, 064ae88, 960e8fd)

- With DNS on, the kernel's domain was rpcdomain after every boot: the stock sysinit's `domainname` does nothing with an empty /etc/domain, and the resolver appended the kernel's default to lookups. ifup's DNS step now clears the kernel's domain whenever it is set.
- When the BOUND hook outlasted ifup_dhcpwait (21 s against 20 on a 16 MB 68030), ifup applied the line's static fallback over the lease just applied. ifup now asks `dhcpc -q` first, and a held lease counts.
- ifup(1M) says DNS is never turned off, that /etc/resolv.conf must then stay, and how to go back (libsocket.so linked to libsockhost.so, resolv.so taken out of /etc/netconfig).
- amxbase-1.0-26 md5 d39399eb.

## 2026-11-02 — the man directories are root sys; amix-base 1.0-25, dhcp-client 1.0-6 (6e83c56)

The shared /opt/amix/man directories (man, the section directories, whatis.d, replaces.d) are 0755 root sys, the same as in every other package. Stock pkgadd stops on a d entry whose attributes differ from the registry. man.md rule 4 now states the attribute. On a disk that already has these packages, apkg's install of the new amix-base rewrites the directories' registry entries. amxbase-1.0-25 md5 5c827fc6, dhcpc-1.0-6 md5 2369ad74.

## 2026-11-01 — amix-base 1.0-24 (7c25608)

man shows a package's own page for a stock program the package has replaced. The package lists the program in /opt/amix/man/replaces.d/<pkginst>, one line per program: "<binary path> <section> <page name>". When the program PATH runs is listed there and the page exists, that page is shown and cached under the page's own name; -a then adds the stock page. The table is keyed by the binary's path, so another package's page for the same name still serves its own binary. amxbase-1.0-24 md5 69bb46c9.

## 2026-11-01 — amix-base 1.0-22 and 1.0-23 (017ed49, 370d66b)

- 1.0-22: rc_bg no longer leaves its timer behind. When the command ended it killed only the watcher subshell, so the sleep ran out the whole bound: S69inet left a `sleep 120` for two minutes after every boot. The timer's sleep now records its own pid and is killed as soon as the command ends. The swap step logs the kernel's refusal text again (stock sed dropped the unterminated line tr left; it now joins with awk).
- 1.0-23: six stock services are installed but run only when /etc/rc.conf turns them on: rpc.rwalld, rpc.rusersd, rpc.sprayd, mthreads, smtpd, and lpsched (which starts lpNet); keys rwalld, rusersd, sprayd, mthreads, smtpd and lpsched, default no, documented in rc.conf(4). Each stock script is built from amix-system, sha256-checked, behind a gate; the stock text below the gate is intact and the stock stop scripts run unchanged. Local mail through /bin/mail needs no smtpd. About 2.4 MiB more free memory and 9 fewer processes at boot on both lines. amxbase-1.0-23 md5 743cb37e.

## 2026-11-01 — amix-base 1.0-21 (734b458, fa6a35c)

The swap step reads a 68040/68060 kernel's boot area at its real length. swap -l counts 2 KiB pages, so on those 4 KiB-page kernels it lists half of each area, and the tail the step added past the boot area overlapped it and failed at every boot. The step now doubles the listed length when uname -a's build id starts 68040- or 68060-; a kernel without a CPU in its build id is read as before. bootswap(1M) says so, and gives the 68040/68060 kernel's limits: 256 MiB added on a 64 MB machine, 512 MiB on a 16 MB one. amxbase-1.0-21 md5 19f6f658.

## 2026-11-01 — amixrt 1.0-1; amix-base 1.0-20, dhcp-client 1.0-5 (e758ca8, 974f485)

- amixrt 1.0-1: /usr/lib/libamixrt.so.1 (set base, essential) for GCC 14 shared libraries, with libamixc99's MIT licence and GCC's runtime exception under /opt/amix/doc/amixrt.
- amix-base 1.0-20 and dhcp-client 1.0-5 rebuilt with gcc14-cross-amix 43825b2: every program they link gains the constructor runner; both still link only libc.so.1 (and libnsl for dhcpc). No source change.

## 2026-11-01 — every delete guarded; the swap step reads both streams; amix-base 1.0-19 (0ba9739, 65d1322, 9759ed0)

Every delete on a variable path, in the shipped scripts and the tests, takes ${var:?}, so an empty variable stops
the command instead. The swap step recognises a refused area by swap's "Not enough space" on either output stream (a
guarded kernel prints "SC_ADD failed", then "swap: Not enough space", exit 2, a status other failures share).
bootswap(1M) gives the measured limits: an area of about 50 MiB fits on a 64 MB 68030 machine, about 248 MiB on 16 MB.

## 2026-11-01 — the swap step-down; licences shipped; amix-base 1.0-18, dhcp-client 1.0-4, syslog 1.0-2 (5ab5e60, 5cf092b, 0601ab0)

The swap step reads `swap_add` from /etc/rc.conf: the sizes to try for a swap slice, each `all` or MiB counted from
the slice's start, tried in order, stepping down only when the kernel refuses with ENOMEM, each size at most once;
the size used goes to rc.log. With no line, 30 MiB, which fits any kernel. New page bootswap(1M). All three packages
ship /opt/amix/doc/<name>/LICENSE (MIT), and the shipped scripts name it. The plan lists the run-level numbers in use.

## 2026-11-01 — /etc/group is a base conffile with the audio group; amix-base 1.0-17 (5dd8050)

The stock file with `audio::20:` added after `daemon`, the group of the sound device's node (0660 root audio); a
package that lays a node owned by a group needs the group present when pkgadd installs it. Built from the stock
bytes (etc/mkgroup.sh, sha256-checked). New page group(4): the format, adding a login (`usermod -G audio <login>`,
naming its other groups too), and `groupadd -g 20 audio` for a system whose kept file lacks the group.

## 2026-10-31 — display.d(4): the Z3660 example drops -fp; amix-base 1.0-16 (8d05ace)

X11R6.3 from 6.3-2 on finds its fonts by its own default path, so the example's args are `-mode %m -ac -kb`.

## 2026-10-31 — display.d(4): the Z3660 example lists only the modes the card takes; amix-base 1.0-15 (a865427)

The modes line is 1024x768 (default) 640x480 800x600 1280x720 1280x800 1280x1024 1920x1080; 1920x800 is gone.

## 2026-10-31 — xstart keeps a card's env to its server and runs restore after a crash; amix-base 1.0-14 (5a70fe4)

On the xinit path too, a card's `env` reaches the server alone (a wrapper that exists only while the session runs).
The optional card key `restore` runs after a session whose server ended on its own (e.g. a keyboard hand-back).
display.d(4) gives the exact card-file contract, with the Z3660 RTG card file as its worked example.

## 2026-10-31 — syslog builds with TOOLCHAIN=none (6b43224)

syslog compiles nothing, so it sets up no cross toolchain and no longer depends on a compiler checkout. Payload
unchanged; syslog 1.0-1 re-rolls with a new PSTAMP and timestamp.

## 2026-10-31 — docs, comments and recipe headers state facts without internal ids; amix-base 1.0-13 (b64aa88)

C objects unchanged (comments only). amix-base 1.0-13 because /etc/profile's comment line and devnodes' header
changed; dhcp-client re-rolls with a new timestamp at the same version.

## 2026-10-31 — /etc/display can start CDE's dtlogin; amix-base 1.0-12 (cabcec9)

/etc/display takes `start dtlogin`: S95display runs `xstart -dtlogin`, which starts dtlogin with `-server` and the
card's server line, as for xdm; no Xservers file is written. When dtlogin isn't installed it is logged and the box
stays at text logins. CDE ships no boot script of its own. display(4), xstart(1). amix-base 1.0-12.

## 2026-10-31 — /etc/default/login sets ULIMIT=4194303; amix-base 1.0-11 (e89b9cf)

/etc/default/login sets ULIMIT=4194303, the ufs per-file ceiling, so a login can write files over the kernel's default
256 MiB. Built from the stock bytes (etc/mklogin.sh: exactly `#ULIMIT=4096` replaced), still a conffile; new page
default(4). amix-base 1.0-11. On the emulator: a fresh login's ulimit is 4194303.

## 2026-10-31 — dhcpc checks an address with ARP before binding (88954e7)

dhcpc: two RFC 5227 probes after the DHCPACK, from INIT or INIT-REBOOT; when another station claims or probes the
address it sends DHCPDECLINE (option 50 and the server id) and starts again after 10 s. The check is skipped and logged
if the ARP stream can't open. tapdhcpd gains a conflict mode. dhcp-client 1.0-3. Passes on the emulator, conflict and normal rounds.

## 2026-10-31 — the syslog package; display.d(4) native best effort (54167d9, bcfeda3)

The syslog package (syslog 1.0-1, set base): init.d/syslogd (S70/K50) on rc.subr, on unless rc.conf says syslogd=no;
it makes each log file syslog.conf names before the daemon starts and says when m4 is missing. The stock syslog.conf as
a conffile, /var/log, /dev/conslog. The daemon itself stays the installer's 2.1c copy for now. display.d(4) says the
native card is a best effort. test-syslogd 15/0; passes over two boots on the emulator.

## 2026-10-31 — the display set-up: /etc/display, display.d, xstart, S95display (9bbbfbb)

The display set-up: /etc/display (display(4)) and /etc/display.d/<card> (display.d(4)), the xstart launcher
(xstart(1)) with the shared display.subr and a default xsession, and S95display for the graphical login.
display.d/native for the chipset display and the stock X11R4 server (best effort). xstart -n is a dry run naming every
mistake; -xdm runs X11R6's xdm with its -server line. amix-base 1.0-10. Host test-display 38/0; on the emulator the stock
server comes up through xstart.

## 2026-10-31 — the swap step; devnodes reads ? as 0 (96c0923, d1cf84c)

The swap step: /etc/init.d/swap = rc2.d/S90swap (K05swap), replacing the stock script in its shape and folding the
installer's S89rootswap. Each vfstab swap slice gets its length from the disk's RDB: the whole slice when the kernel
lists no area, the tail past a block-0 boot area when 2048+ blocks are left; swap files as before. amix-base 1.0-9.
devnodes: a `?` major or minor (stock pkgadd's record of 0) is 0, and a `?` mode is 0600. Host tests swap 20/0,
devnodes 27/0; passes over two boots on a fresh 68030 1.1 install.

## 2026-10-31 — dhcpc and dlpi-mac built with GCC 14; inittab(4) (5520414, 63812ca)

dhcpc and dlpi-mac are built with GCC 14 (gcc14-cross-amix b51ff39, -m68020-60 -mno-strict-align) against the stock
libraries only: NEEDED libnsl.so and /usr/lib/libc.so.1, no RPATH, nothing from /opt/amix. dhcp-client 1.0-2,
amix-base 1.0-7. inittab(4): our page for the inittab amix-base ships (the format, the shipped entries, why the dlm line
comes first); amix-base 1.0-8. On the emulator, over two boots: the DHCP protocol checks and the boot path with the
GCC 14 binaries.

## 2026-10-31 — devnodes, the boot step that re-creates nodes; link.d's major column optional (41f4274, 35aab99)

devnodes (/etc/init.d/devnodes = rc2.d/S20devnodes, devnodes(1M)) re-creates a missing /dev node from its c/b record in
the installed-objects DB: at the registry's major (`kbootset major <class>`) when the record's class names its module,
else at the record's; a stock node that differs from its record is logged and left. amxbase 1.0-6. link.d's major
column is optional, needed only for drivers the registry doesn't name (aen keeps 18); rc_mknod takes - for no major.
Host tests devnodes 27/0, rc 51/0, ifup 70/0; on the emulator, over two boots, three removed stock nodes re-created.

## 2026-10-31 — amxbase 1.0-4/1.0-5: inetinit as core records it, /etc/inittab with the dlm line; ifup's dhcp mode (fe3e116, 1866d0f, 66ad365)

amxbase 1.0-4: the network start script is recorded as stock core records it (S69inet the file, inetinit and K69inet
links to it); stock pkgadd ignored the other shape and kept the stock script. docs/package-split.md: the installer's
steps, measured on the emulator. amxbase 1.0-5: /etc/inittab is stock plus C3-5 §5's dlm line as the first sysinit
entry (etc/mkinittab.sh, test-inittab.sh 8/0); still a conffile, no longer STOCK_ETC. ifup's dhcp mode
end to end on the emulator with amxbase and dhcp-client installed by stock pkgadd (boot-time DHCP, ifdown release,
INIT-REBOOT).

## 2026-10-31 — dhcpc 1.0 and the dhcp-client package; profile(4), profile.d(4), nodename(4) (6199cc3, 22e309d, 8a0bddf)

dhcpc 1.0 (/usr/sbin/dhcpc, dhcpc(1M)): DLPI for INIT, INIT-REBOOT and after a lease ends; from BOUND a UDP socket on
port 68 renews at T1 by unicast and rebinds at T2 by broadcast; every change goes through dhcpc-hook; no option 61; CLI
and files as the hook contract fixes them. The dhcp-client package (dhcpc 1.0-1: SET=base, DEPENDS amix-base, not essential). One-hour
soak on the 2.1c bench image: 112 renewals, 4 rebinds, no ICMP. Pages profile(4), profile.d(4) and nodename(4);
amxbase 1.0-3. tapdhcpd.py gains a control file (silent / norenew / nak), --dns and --hostname.

## 2026-10-31 — our own /etc/profile; amxbase 1.0-2 (720849d)

amix-base ships its own /etc/profile: the stock 2.1p2a file plus the guarded line that sources /etc/profile.d/*.sh
built at package time from amix-system's etc/profile (sha256-checked against system/MANIFEST.sha256) and
etc/profile.add; no Commodore bytes in amix. The other six base config files stay STOCK_ETC. amxbase 1.0-2, 87552 B.
test-profile.sh 8/0 (dash, bash); passes on the emulator under the 1991 sh and ksh.

## 2026-10-31 — ifup/ifdown, dhcpc-hook, the new inetinit; the amix-base package (5d31cb3, 17a7587, 382c5e0)

ifup and ifdown (/usr/sbin, ifup(1M)): one apply step in ifup.subr serves a static line and a DHCP lease (address,
default route — the first interface to set one keeps it — host name, this host's hosts line, the five DNS parts), each
only when it changes; drivers from /etc/inet/link.d, units probed by dlpi-mac; DHCP bounded by ifup_dhcpwait with a
static fallback; `ifup -n` dry run. /usr/lib/inet/dhcpc-hook (BOUND/RENEW/REBIND/EXPIRE/RELEASE) to the hook contract.
The new /etc/init.d/inetinit (S69inet/K69inet) runs `ifup -a` through rc_bg. amix-base (amxbase 1.0-1): SET=base,
ESSENTIAL=yes, the seven base config files from stock, nine conffiles; md5 9b90dc1686357983962186b611003b5e, 87040 B. Host
tests 64/0 (dash, bash × three awks); passes on the emulator under the 1991 sh on the live aen0.

## 2026-10-30 — rc.subr, the interfaces parser, dlpi-mac; man follows PATH (e86d073, 5365158, eb8622d, 17fb7d5)

rc.subr (/usr/lib/amix/rc.subr): rc_log, rc_enabled and rc_conf (read /etc/rc.conf, never source it), rc_bg (a
time-bounded background run, output in /var/adm/rclog/<svc>) and rc_mknod (major from `kbootset major`, the caller's
as fallback); pages rc.subr(1M) and rc.conf(4). The /etc/inet/interfaces parser in ifup.subr, with interfaces(4).
dlpi-mac (/usr/sbin) prints any DLPI Ethernet interface's address, with dlpi-mac(1M). man shows a command's page
(1, 1m, 8) for the binary PATH runs; other sections stay add-on first; -a shows both. Host tests 53/0, 46/0, 58/0
(four awks); every run passes on the emulated stock 2.1c.

## 2026-10-30 — the DLPI probe, the skeleton and man (243a729, 258e67d, d179358)

dhcprobe (gcc-cross-amix, stock libc/libnsl/libsocket only) and tapdhcpd.py, a one-client test DHCP responder, prove
the client's DLPI rules 1–4, 6 and 8 on aen0 under Amiberry (docs/dhcp-probe.md): Style 1, ATTACH dropped, MAC in BIND_ACK,
stale bound slots, frames 14 bytes longer than their datagram, and a renew needing a UDP socket bound to 68. The
directory gets its README, MIT LICENSE, plan and the amix-base / dhcp-client package split. man, installed as
/usr/amix/bin/man, shows the add-on pages in /opt/amix/man first and passes the rest to the stock man, with its own
cache in /var/opt/amix/catman; host tests 27/0, passes on the emulator with /usr/catman untouched.
