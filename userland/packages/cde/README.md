# cde — the Common Desktop Environment 2.5.3 for Amix

CDE 2.5.3 (cdesktopenv), built from the upstream release against X11R6.3 and Motif 2.3.8:
- `dtlogin`, the graphical login, and `dtsession`, the session manager;
- `dtwm`, the window manager, with the front panel and workspaces;
- `dtterm`, `dtfile`, `dtpad`, `dtcalc`, `dtcm` (calendar, with `rpc.cmsd`), `dtmail`, `dticon`,
  `dtstyle`, `dthelpview`, `dtprintinfo`, `dtscreen` and the other desktop programs;
- ToolTalk (`ttsession`, `rpc.ttdbserver`, the `tt*` commands, `tt_type_comp`, the message
  viewer `ttsnoop`) and its types database;
- the App Builder, `dtbuilder`, with its code generator `dtcodegen`;
- `dtksh`, the desktop Korn shell (ksh93 with the Xt, Motif and Dt commands), and the desktop's
  scripts that run under it: `dterror`, `dtlp`, `dthelpgen`, `dthelpprint`;
- the action and data-type databases, the app-defaults, the C locale's message catalogues, the
  backdrops, palettes and icons.

    VARIANT=shared sh build/pkg/pkgbuild.sh userland/packages/cde     # the default variant
    VARIANT=static sh build/pkg/pkgbuild.sh userland/packages/cde
    # in the build container: VARIANT=shared make -C build recipes/cde (or VARIANT=static)

Package: `cde`, category `x11`, set `extra`. It depends on `x11r6.3` (the server, its fonts and
`lib/X11`); it builds against x11r6.3, motif, libjpeg and regex (`BUILD_DEPENDS`). Built with GCC 14
(`-m68020-60 -mno-strict-align -O2`).

**Licence.** CDE is LGPL, version 2 or any later version, and its media files (images, icons,
documentation) are CC BY-SA 3.0, attributed to The Open Group (`COPYING`). The programs are linked
statically, so they also contain X11R6.3's libraries (X Consortium licence), Motif (LGPL), libjpeg
(IJG), regex (Henry Spencer's licence) and this recipe's compatibility library (MIT, `compat/`):
`dtksh` also contains ksh93's libraries (EPL-2.0):
`LGPL-2.0-or-later AND CC-BY-SA-3.0 AND X11 AND IJG AND Spencer-94 AND MIT AND EPL-2.0`. CDE's own
licence is `/usr/dt/COPYING`; the texts of the libraries linked in are in `/opt/amix/dt/doc`, one
directory each (`x11r6.3`, `motif`, `libjpeg`, `regex`, `compat`, `ksh93`). That is the static
variant; the shared one takes X11R6.3, Motif, libjpeg and regex from their packages at run time and
ships the same texts.

**Two variants.** The default is the shared variant, version `2.5.3-<PKGREV>.s`, with CDE's
libraries shared (*The shared variant* below); `VARIANT=static` builds the static one,
`2.5.3-<PKGREV>`. A machine has one or the other.

## Layout

- Everything CDE installs is under **`/opt/amix/dt`**, and **`/usr/dt` is a link to it**: CDE
  compiles `/usr/dt` into its programs and files (its installation top), and keeps doing so.
- Configuration under **`/etc/dt`**, CDE's configuration top, as on every CDE system; logs under
  `/var/dt`.
- **Manual pages.** The commands' pages, sections 1 and 1m (89 pages: `dtterm`, `dtwm`,
  `ttsession`, `rpc.ttdbserver` and the rest), are in `/opt/amix/man` with `whatis.d/cde`, as every
  package's, so `man dtterm` and `man -k` find them. The reference sections stay whole in CDE's own
  tree under upstream's names, as Motif's section 3 does: section 3 (419 pages of the Dt and
  ToolTalk interfaces), 4 (file formats, the action and data-type databases) and 5 (the widgets,
  fonts, actions and headers), in `/usr/dt/share/man/man3`, `man4` and `man5`; `/usr/dt/man` is
  CDE's own link to that directory, the one its `dtsearchpath` names in a desktop session. Many of
  their names are longer than s5's 14 bytes (`DtActionInvoke`, `dtsessionaction`), the limit of the
  shared tree. Read one with `/usr/ucb/nroff -man /usr/dt/man/man3/DtActionLink.3 | more`.
- **Help volumes**, in `/usr/dt/appconfig/help/C` (8.6 MB with their graphics), are **not
  compressed**: compressed, the help compiler runs each topic through the build host's `compress`,
  a tool whose output the box would read. The 17 volumes take 5.1 MB as they are; compressed they
  would take about 1 to 1.5 MB. The help viewer reads them directly.
- **dtterm's terminfo entry**, `/usr/share/lib/terminfo/d/dtterm`, so curses programs run in
  `dtterm` (`TERM=dtterm`). Its bytes are in the recipe, `terminfo/d/dtterm` (1593 bytes): the
  output of the stock `tic` (package core) on AMIX 2.1c, run on the emulator over the `dtterm.ti`
  this build makes (sha256 `0417dea6…a224f`, `DTTERM_TI_SHA256` in `build.sh`). No build-host
  `tic` writes the same bytes: ncurses' `tic` leaves out the capabilities an entry does not set,
  where the stock one writes every slot. The build fails if `dtterm.ti` changes. To make the
  entry again, install the package's `dtterm.ti` (`/usr/dt/config/dtterm.ti`) on a box and run
  `TERMINFO=/tmp/ti /usr/bin/tic /usr/dt/config/dtterm.ti`; `/tmp/ti/d/dtterm` is the new
  `terminfo/d/dtterm`, and its source's sha256 the new `DTTERM_TI_SHA256`. The smoke test compiles
  it on the box and compares.
- **Network services are off as installed.** CDE's two RPC servers, `rpc.ttdbserver` (ToolTalk's
  database server) and `rpc.cmsd` (the calendar server, which `dtcm` needs), are started by
  `/etc/init.d/cde-rpc` (`rc2.d/S78cde-rpc`, `K38cde-rpc` in rc0 and rc1) only when
  `/etc/rc.conf` says `ttdbserver=yes` or `cmsd=yes`; see cde-rpc(1M). `dtspcd`, the subprocess
  control daemon for running actions from other machines, gets no inetd line: cde-rpc(1M) gives the
  two lines to add by hand. No stock file (`inetd.conf`, `services`, `rpc`) is changed.
- **The login.** CDE ships no boot script. A line `start dtlogin` in `/etc/display` (amix-base,
  display(4)) makes the boot start `dtlogin` on the card's X server; without it the box keeps its
  text logins, and a user can still start a session with `xinit /usr/dt/bin/Xsession`.

## Not built yet: the 1.1.3 to-do list

This revision builds CDE for measurement and testing. If CDE ships in 1.1.3, every part below is
built first: the release gate is that no CDE component is left out.

| Part | Why it is not built yet | To do |
|---|---|---|
| `dtinfo` (the information library browser), with `DtMmdb` | needs LMDB, whose 0.9 locking needs process-shared POSIX mutexes or semaphores, which Amix lacks | LMDB 0.9 with upstream's System V semaphore locking backported |
| `dtdocbook` (`instant`, `dtdocbook2sdl`, `dtdocbook2man`) and the information library tools | they need Tcl and OpenSP on the box | Tcl and OpenSP ported as Amix packages |

The manual pages, help volumes and catalogues of the parts not built are left out with them
(patch 29).

## Known limits

- **Single-byte characters only.** Amix has no wide-character library; `compat/` gives CDE the
  calls it needs (`wcslen`, `wcwidth`, `fgetwc` and the rest) for single-byte locales. Multibyte
  locales do not work.
- **iconv converts nothing.** Amix has no iconv; `compat/iconv.h` provides one that passes text
  through unchanged, which is right for the C locale only.
- **Nine long texts are not in the catalogues.** A System V catalogue message holds at most 1024
  bytes, and nine of CDE's usage and help texts are longer (dtpad's, dtfile's and tt_type_comp's
  usage, dtlogin's two help screens, two of DtSearch's). The C catalogues leave them out, and the
  programs print their built-in text, the same English. A translation could not carry them while
  the limit stands; only the C locale is built.
- **dtksh's arithmetic is double precision.** Amix's `long double` is its `double` (`float.h`:
  53-bit mantissa) and its printf has no `%L`, so ksh93 computes in `double`: integers are exact
  up to 2^53 (9007199254740992); larger ones are rounded, and 2^63-1 is out of reach
  (`integer i=9223372036854775807` gives -9223372036854775808). `typeset -i` is 32 bits, as
  everywhere; `typeset -li` (`integer`) is 64.
- **dtksh's arithmetic functions are those of Amix's libm.** ksh offers the functions its probe
  finds in the C library: C89's and System V's (`sqrt`, `pow`, `fmod`, `hypot`, `rint`, `lgamma`,
  `j0` ...), not C99's (`round`, `trunc`, `tgamma`, `exp2`, `log2`, `fmin`, `isinf` ...). Libm
  reports a domain error on standard error (`sqrt: DOMAIN error`) and returns 0, not NaN.
- **ToolTalk types on the box need the C development set.** `tt_type_comp` runs the types source
  through `/usr/ccs/lib/cpp`, which comes with Cdev; without it, it warns and reads the source
  as it is, without `#include` and `#define`.

## Patches

| Patch | What |
|---|---|
| `01-xinerama-optional` | configure: X11R6.3 predates Xinerama; build without it, one screen |
| `02-dtinfo-dtdocbook-optional` | `--disable-dtinfo`, `--disable-dtdocbook`; LMDB and Tcl checked only for them; their catalogues, app-defaults, actions and ToolTalk types only with them |
| `03-build-time-tools-fail` | the localized and tttypes rules went on after their tool failed; now they stop the build |
| `04-svr4-host` | configure chose the build machine's system branch; now the target's, with an SVR4 branch (`-DSVR4`) |
| `05-dtksh-dtappbuilder-optional` | `--disable-dtksh`, `--disable-dtappbuilder` (with ttsnoop); this build uses neither |
| `06-tooltalk-svr4` | ToolTalk's SVR4 options: TLI, sysinfo, the SVR4 mount table; signal handler types; vsyslog |
| `07-tt-type-comp-no-cpp` | tt_type_comp says so when cpp is missing |
| `08-dtsvc-svr4` | DtSvc's headers on SVR4 (dirent.h, MAXNAMELEN) |
| `09-sundthelp-not-svr4` | DtSvc's dlopen fallback for libDtHelp is left out on SVR4 |
| `10-dtsearch-svr4` | DtSearch: no `-D_POSIX_SOURCE` on SVR4; LONG is int where int is 32 bits |
| `11-dtwidget-dtterm-svr4` | dtterm's STREAMS ptys and utmpx on SVR4 |
| `12-calendar-svr4` | csa's XDR time_t; SVR4's svcudp_create |
| `13-dtmail-svr4` | dtmail's signal handler types, SVR4 mailx's mailrc |
| `14-dtprintinfo-svr4` | dtprintinfo's SVR4 print-service parser, and its spool path buffers fixed |
| `15-dtlogin-no-anonymous-mmap` | dtlogin's shared page from /dev/zero |
| `16-dthelp-parser-svr4` | the HelpTag parsers' diagnostics buffer |
| `17-dtsearchpath-svr4-manpath` | dtsearchpath's default MANPATH on SVR4 |
| `18-dttypes-posix-regex` | dttypes uses POSIX regex on SVR4 |
| `19-fontaliases-x11r63` | the font alias directory made with X11R6.3's tools; test program under `make check` |
| `20-merge-reads-gencat-m` | the app-defaults merger reads its scratch catalogues itself |
| `21-dtimsstart-help-two-messages` | one over-long help message in two, same output |
| `22`–`26` `*-msg-long-message(s)` | the nine texts over the catalogue limit left out (above) |
| `27-install-hooks-destdir` | the install hooks' owners, set-id modes and tic run only for a direct install; under DESTDIR the package sets them |
| `28-ksh-for-build` | the scripts the build runs on the build machine take `KSH_FOR_BUILD`, not the box's `/usr/bin/ksh` |
| `29-docs-follow-switches` | the documentation follows the configure switches: no pages, help or guides for the parts not built |
| `30-man-name-lines` | the manual pages' NAME lines in the form `man -k` and whatis read |
| `31-dtlogin-waitpid-any-child` | dtlogin waits for any child: SVR4's `waitpid(0)` sees only its own process group |
| `32-amix-config-files` | Amix branches in the files the build preprocesses (dtlogin's Xsetup, Xsession, Xservers, Xconfig, Xfailsafe): Amix's paths and server |
| `33-dtlogin-svr4-shadow` | dtlogin reads the password from the shadow file on SVR4, as on Linux |
| `34-tooltalk-tli-negotiate-reply` | ToolTalk takes TLI's answer to `T_NEGOTIATE` as a success (no "t_optmgmt: No Error" per connection) |
| `35-dtlogin-close-unopened-catalog` | the greeter closes its message catalogue only when it opened one (a null descriptor read address 0) |
| `36-dtdbcache-no-arguments` | dtdbcache looks at `argv[1]` only when there is one (ToolTalk starts it with no arguments, and it read through the null pointer that ends `argv`) |
| `37-libabil-parser-prefix` | the App Builder's BIL parser under the prefix `abil_yy`: dtbuilder also links Motif's UIL compiler, another yacc parser, and statically both defined `yyparse`, `yylval`, `yychar`, `yynerrs` |
| `38-ttsnoop-own-sigset-static` | ttsnoop's own copy of libtt's `_tt_sigset` is static, so the static link with libtt has one definition (also an input of the App Builder's code: the record was made from the patched file) |
| `39-dtbuilder-man-name-line` | dtbuilder(1)'s NAME line in the form whatis reads, as patch 30 gives the other pages |
| `40-dates-from-source-date-epoch` | instant (docbook-to-man) and the help compilers' generator eltdef take their date from `SOURCE_DATE_EPOCH` (UTC) when it is set, not from the clock: the manual pages, help volumes and help compilers no longer carry the time of the build, so a rebuild gives the same bytes |
| `41-libtt-print-without-wide-printf` | libtt prints a message's strings (tt_message_print, the ToolTalk trace, ttsnoop's log) with each character's own bytes: it used printf's `%C`, a wide character, which the C library here does not know, and printed a C for every character but the last few |
| `42-ttsnoop-svr4-tail` | ttsnoop's panes run `tail +1f file`, the form the SVR4 tail takes (it opened `+0` from `tail -n +0 -f` and said "cannot open input"), and a log named with `-o` or `-O` is made first, since tail opens it before ttsnoop writes it (also an input of the App Builder's code: the record was made from the patched file) |
| `43-dtterm-svr4-pty-modules` | DtTerm (dtterm, and ttsnoop's panes) pushes `ptem` and `ldterm` on its pty slave, each unless `I_FIND` finds it: configure builds the `-pts` variant everywhere but Solaris, whose setup does nothing, and an SVR4 pty slave is a bare stream until its opener pushes them, so dtterm's shell found no terminal (no prompt, no echo) and output lines were not returned to the left margin |
| `44-ksh93-iffe-native-header` | dtksh's ksh93: AST's iffe finds the system's header behind GCC 14's `#include_next` wrapper of the same name; its filter for the `sys/` header of that name works |
| `45-ksh93-svr4-feature-macros` | libast defines no feature-test macros on Amix, whose System V headers hide what it needs under `_POSIX_SOURCE` and `_XOPEN_SOURCE` |
| `46-ksh93-probes-without-printf-ll` | the probes format 64-bit values themselves: Amix's printf has no `%ll`, and libast had taken `int` as its widest integer and `LLONG_MAX` as 4294967295 |
| `47-ksh93-libast-declarations` | libast declares `settimeofday`, its own `mbrtowc`, `wcrtomb` and `setenv`, and gives `error_info.write` a function of its own type, where Amix's headers do not |
| `48-ksh93-no-native-wctype` | without a native `<wctype.h>`, `iswalpha` and `iswgraph` are the C library's 8-bit classes (ksh's `isalpha`, which is `iswalpha`, looped back to a missing function) |
| `49-ksh93-libraries-probes` | AST finds that ksh needs `-lsocket -lnsl` and `-ldl` (libsocket needs libnsl after it; Amix resolves `dlopen` without libdl, but not `dlsym`) |
| `50-ksh93-shell-declarations` | ksh declares `remainder`, `ptsname`, `grantpt` and `unlockpt`, and has POSIX's example `rand_r`, which Amix's libc lacks |
| `51-dtksh-wide-prototypes` | dtksh calls `XmTextSetEditable` and `XmTextSetAddMode` through a pointer of their own type: `int` where X is built with wide prototypes, as X11R6.3 is |
| `52-ksh93-fixargs-stack-top` | a script without `#!`, which ksh runs itself, no longer clears a byte past its argument strings: on Amix they can end at the top of the stack, and ksh died with a memory fault |
| `53-ksh93-unknown-class` | an unknown `[:class:]` in a pattern is no class: without the C library's `wctype`, libast returned the entry past the end of its class table as the class's function, and ksh jumped to a data address |
| `54-ksh93-getcwd-root-home` | libast's own `getcwd` (Amix has no such system call) no longer puts root's HOME, `/`, in front of the path it walked: `$PWD` and script paths began `//` |
| `55-dtksh-number-buffers` | dtksh's number buffers hold any `long`: `catopen` printed a catalogue's heap address, ten digits, into 10 bytes, and dtksh jumped to a broken return address (dtlp died at start) |
| `56-dtlp-unset-options` | dtlp runs under `set -u` with its environment options (`LPDEST`, `DTPRINTSILENT` and the rest) unset, as the print actions leave them: it tested them with `${#VAR}`, which ksh93 refuses on an unset variable; `SINGLE_QUOTE`, which quotes the banner title in the `lp` line dtlp evaluates, is set; and its dialog puts the cursor after the printer name (`${#printer}`, not the unset `${#PRINTER}`) |
| `57-ksh93-conf-getconf-answers` | dtksh's ksh93: libast's `conf.sh` asks the `getconf` a cross build names in `CONF_getconf_ask` (`host/probes/getconf`, README: dtksh), not the build machine's, whose answers include its own kernel and resource limits; the library still names the `getconf` path found (`/usr/bin/getconf`) |
| `58-dtfile-pclose-sigchld` | dtfile has SIGCHLD at its default while it runs `echo` or `pwd` through `popen` and `pclose`, as it does for `mkdir` and the like: it ignores the signal otherwise, and an SVR4 `wait()` then returns only when the last child is gone, which the folder reader never is. The File Manager froze at the second click on the front panel's home folder, and at a path typed into a folder window or the Find dialog |

Each patch has a header that says what and why.

## dtksh

`dtksh` is ksh93 (ksh 93u+m 1.0.3, in CDE's tree as `programs/dtksh/ksh93`) with CDE's commands
added. ksh93 is built by AST's own build, `bin/package`, which decides how to build by compiling
and **running** feature probes on the build machine: 128 programs that print what they find
(type sizes, limits, which calls work and how, the pty and terminal setup). A cross build cannot
run them, so their answers are kept here, from runs on Amix:

- `build.sh` (`build_ksh93`) runs `host/probes/ksh93.sh`: AST is built for the build machine
  first, for the tools the build runs (`mamake`, `iffe`), then for Amix with `host/probes/pcc` as
  the compiler, with dtksh's own ksh options (`KSH93_SHOPTS`), into the flat view that
  `programs/dtksh`'s make links `dtksh` from (`lib/libshell.a` and the rest). ksh93 is built as
  the release it is: AST makes a development build, with the commit compiled in, when its source
  is in a git checkout, so git is kept from finding the repository the build tree lies in.
- `pcc` compiles as GCC 14 does, with the house declarations (`amix-decls.h`). A probe program
  (every one is named `*.exe`) is linked for Amix, and in its place goes a stub that gives back
  what that probe printed, on its standard output and error, and its exit status, when it ran on
  Amix: its answer in **`dtksh/answers`**.
- An answer is found by the probe's **key**: the sha256 of its C source as the compiler sees it
  (preprocessed with the same flags, so every header it includes is in it, AST's generated
  feature headers among them), the `-l` libraries it links, and its run's arguments. A changed
  probe, header, flag or toolchain header is a new key with no answer: the build stops and names
  it. Nothing is reused that was not asked in the same words.
- When it stops, each run with no answer is listed with its key and arguments (a JSON list), the
  probe's name, its source as written and the preprocessed text its key was made from
  (`ksh93-probes/src/KEY` and `KEY.i` in the build directory), and the recorded probe nearest it.
  One with the same source as written means a header it includes or its flags differ: compare
  `KEY.i` with the same probe's text from a green build.
- `dtksh/answers` is text, for review: a comment that names the toolchain it was recorded with,
  then each probe, its source as iffe wrote it and where the build asked it, and each run of it:
  arguments, exit status, standard output and error (lines after `| `; other bytes as `\xNN`).
- libast's table of limits (`comp/conf.sh`) takes each limit Amix's headers do not define from
  `getconf` on the build machine, into `conflim.h` and `conftab.c`, and so into what dtksh's
  `getconf` builtin reports and into a probe's key. Some of those answers are the build machine's
  own resource limits: `SIGQUEUE_MAX` is its pending-signal limit, which moves with its memory and
  its kernel, and `ARG_MAX` a quarter of its stack limit. So the build asks `host/probes/getconf`
  (patch 57), which answers each question as **`dtksh/getconf`** recorded it, from the build
  container's `getconf` with the values the published packages were built with (`SIGQUEUE_MAX`
  503862, `ARG_MAX` 2097152). They are Linux's values, not Amix's, kept as published. A question
  with no answer stops the build and is named. With `GETCONF_MODE=record`, `host/probes/ksh93.sh`
  asks the image's `getconf` for each missing answer and adds it to `GETCONF_ANSWERS`; an answer
  that is a limit of the machine (resources, memory, processors) is to be set to a fixed value
  before it is committed.
- **To record**, on a build directory whose `ksh93-src` is the patched ksh93 source as `build.sh`
  keeps it (`out/build/userland/cde`), with a box on the network: in the toolchain image, with
  `AMIX_HOST` and `AMIX_PASS` (root's) set and `build/pkg/common/gcc14-env.sh` read, `sh host/probes/ksh93-record.sh record <build dir> dtksh/answers` builds ksh93 again in a
  copy and runs each probe with no answer on the box (`host/probes/prund.py`: one telnet session
  and one FTP connection, active, for the whole build; each probe is copied to `/var/pr`, run,
  and its output read back through `od -b`, checked against the box's byte counts). A new file is a
  whole recording. **After a toolchain change**, `verify` runs every probe on the box again into
  a new file and lists each answer that differs from `dtksh/answers`; review the difference before
  committing a new recording.

## The App Builder's code

The user interfaces of `dtbuilder` and `ttsnoop` are C that `dtcodegen` writes at build time from
their `.bil` files, and `dtcodegen` is a program for the target, built in the same tree. The build
cannot run it, so its output is kept here, in `dtcodegen/`, from a run on Amix:

- `dtcodegen/ab` (dtbuilder) and `dtcodegen/tt` (ttsnoop) hold one record per dtcodegen run, in the
  order make runs them (36 and 11): its arguments, what it created (`after/`), what it rewrote with
  other contents (`diffs/`, unified diffs: the callbacks files and the message file it merges into),
  and in `before.sha256` the sums of the run's `.bip` and `.bil` and of the earlier contents of
  every file it rewrote.
- In the build, make's `DTCODEGEN` is `dtcodegen/replay.sh`. Each time make runs dtcodegen, replay
  finds the record with the same arguments, checks that the directory is as it was on Amix (the
  sums, and that no file the run created is there already), and writes what the run wrote. make's
  own steps around dtcodegen (copying the callbacks templates, ttsnoop's `sed` edits) run as
  upstream wrote them. Any change of input or order stops the build.
- **To make the record again** (a new CDE release, or a patch to a `.bil` file): build CDE, which
  installs `dtcodegen` and its catalogue; write the box scripts from make's dry run with
  `dtcodegen/regen/mkgen.py` (`make -n` in `programs/dtappbuilder/src/ab` and `programs/ttsnoop` of
  the configured tree, so the directories are as patched); on Amix, put `dtcodegen`, `dtcodegen.cat`, `regen/gen-lib.sh`,
  `regen/run.sh`, the two scripts and copies of the two directories under `/var/pk` as `run.sh`
  describes, and run `sh run.sh`; then `regen/collect.py out.tar <the two directories> dtcodegen`
  writes the records. Review the difference before committing it.
- dtcodegen's own log, `.dtcodegen.log` (times of day; only dtcodegen reads it), is not kept.

## Build notes

- **libjpeg, regex and the C++ runtime are linked from their archives**: both packages also
  ship a shared library, and GCC 14 has `libstdc++.so.6` since gcc14-cross-amix 276ef49, so the
  build puts a directory holding only `libjpeg.a`, `libregex.a` and `libstdc++.a` first on the
  link path, and fails if any program NEEDs a shared `libjpeg`, `libregex` or `libstdc++`.
  `-lstdc++` ends every link: ToolTalk's `libtt` is C++, and libtool records no runtime for the
  static library now that its C++ probe finds the shared one.
- **dtbuilder links Motif's `libMrm`** after `libUil`, which calls it: the link line's
  `$(MRESOURCELIB)`, which configure never sets, is given as `-lMrm`.
- **Manual pages for every program**: upstream's `dtbuilder.1` and ToolTalk's `ttauth.man`, which
  make install leaves out, and ours in `man/` for the programs upstream has none for (`Xsession`,
  `dtdbcache`, `dtdspmsg`, `dterror.ds`, `dtlpsetup`, `dtopen` with its four names, `dtprintegrate`,
  `dtsrclean`, `dtsrdelete`, `dtcodegen`, `ttsnoop`). Upstream's `ttsnoop.6` is left out: it is the
  page of the TeleUse ttsnoop this one replaced, with options this ttsnoop does not have. `dthelpgen.dtsh`, `dthelpprint.sh` and
  `rpc.ttdbserver` get alias pages to upstream's `dthelpgen`, `dthelpprint` and `ttdbserver`.
- **The build machine's tools are built from this tree**: `tradcpp`, `lineToData`,
  `mk_fonts_alias`, `merge`, `mkcatdefs`, the dthelp parsers' generators, and ToolTalk's
  `tt_type_comp` (with the build container's TI-RPC; `host/mp_desktop_nox.C` stands in for the one
  ToolTalk file that needs Xlib, which the build container does not have). The types database is
  compiled with the host `tt_type_comp`, through `amix-xcpp`, which has the box cpp's predefines.
- **Message catalogues** are written by our `gencat` in its one-file format (`gencat -m`), the
  format Amix's `catgets` reads.
- **`compat/`**: prototyped copies of Amix's K&R headers (RPC, TLI, sockets, netdb, the X11R6.3
  headers that lack prototypes) and the calls Amix's libc lacks (`mkstemp`, `strtok_r`, the
  wide-character calls, `vasprintf`, `posix_openpt`, `getdomainname`, `madvise`, `fnmatch`,
  `strnlen`, `round`), in `libamixcompat-cde.a`, linked into every program. `mkstemp`, `wcslen`
  and `fnmatch` are members of their own: dtksh links libast's, which comes first, and takes
  compat's other calls without them.
- **dtksh's `sh_exec` and `test_binop` are compiled without jump tables** (`-fno-jump-tables`):
  the 68060 gate cannot bound one dispatch in each (no bound check it knows; a two-level table).
  After ksh93's build, `build.sh` compiles the two objects again by the commands that build
  logged and puts them in `libshell.a`, as it does with `rpc.cmsd`'s lexer.
- configure is answered for what a cross build cannot test (the static X and Motif libraries) and
  given the box's paths: `/usr/ccs/lib/cpp` for tt_type_comp, `/usr/bin/ksh` for the scripts.

## The shared variant

`VARIANT=shared` builds CDE with its libraries shared, version `2.5.3-<PKGREV>.s`
(`SHARED_PKGREV`), from `prototype.shared` in the build tree `cde-shared`, against the shared
variants of X11R6.3 and Motif (their build trees `x11r6.3-shared` and `motif-shared`) and the
shared `libjpeg` and `regex`. **It is the default variant.** `VARIANT=static` builds the static
one, from `prototype`, its bytes as before. It is the same package (`cde`, the same paths and
configuration files), so a machine has one variant or the other, with the shared X11R6.3 and
Motif. The hooks take the variant from `$VARIANT`.

The shared variant needs `amixrt` 1.0-5 or later (`amixrt>=1.0-5`): ten functions that `libtt`,
`libDtTerm`, `libcsa`, `libDtSvc` and `libDtMrm` take from it (`syslog`, `openlog`, `getmntent`,
`siglongjmp`, `vfork`, the four `utmpx` calls and `sysinfo`) are new in 1.0-5; an older one lacks
them. Its programs load the shared X11R6.3 and Motif libraries and `libregex.so.1`, so it needs
`x11r6.3>=6.3-15.s`, `motif>=2.3.8-3.s` and `regex>=3.8-2`: installing it on a machine with the
static X11R6.3 (1.1 and 1.1.1 have 6.3-8) lifts that to the shared one in the same transaction.
It also needs `amix-base>=1.0-38`: that is the first whose `xstart -dtlogin` gives `dtlogin` the
server line `:0 local_uid root <line>`; with 1.0-36 or 1.0-37 (1.1.1, 1.1.2) `dtlogin` runs the X
server as `nobody`, which cannot open the card's node, and no greeter comes up.

- **CDE's ten libraries** in `/opt/amix/dt/lib` in place of the archives, each the file its
  soname names (`libDtSvc.so.2` and the rest) with a `lib*.so` link beside it, and the programs
  linked against them with `DT_RPATH /opt/amix/dt/lib:/opt/amix/X11R6/lib:/opt/amix/lib`. The
  build links through one directory of links to the shared X11R6.3, Motif, libjpeg and regex
  libraries (`shlib`), so nothing static of theirs is linked in.
- **Each library records the libraries it calls** (`DT_NEEDED`): upstream's `LIBADD`s name almost
  none, as static programs link everything anyway, and the hooks give each library its own.
- **The C++ runtime is shared** (`libstdc++.so.6`, package `cxxrt`): ToolTalk's `libtt` and part
  of `libDtSvc` are C++. Every library linked with `libDtSvc` links the runtime too, or the
  linker would copy the unwinder `libDtSvc` calls from GCC's static, non-PIC `libgcc.a` into it.
  libtool keeps no `-lstdc++` among a library's own libraries, so the build names the runtime
  `libcxxrt.so`, a link to `libstdc++.so.6`; `NEEDED` names its soname.
- libtool's answers as in Motif's shared variant (`pass_all`, no `-lc`). Compat's `basename` comes
  ahead of `libgen`'s non-PIC one, compat has a `sysinfo` (`sysinfo.S`) for the libraries, as
  `libc.so.1` does not export it, and a position-independent `__fixdfdi` (`fixdfdi.c`) ahead of
  `libgcc.a`'s, whose absolute call to `__fixunsdfdi` would be a text relocation in `libDtSvc` and
  `libDtMrm`; it goes when the toolchain's `libgcc` is position-independent.
- `_XtInherit` from X11R6.3's shared variant's `libXtInherit.a` is linked into every program (its
  README, *The shared variant*), and into no library: a library's copy would be found first, the
  program would take none, and the class records in a program's own data (`dtwm`, `dtfile`,
  `dtcm`, `dtprintinfo`) would hold an address libXt does not know, so Xt stops with
  "Unresolved inheritance operation". The build refuses a library that defines it and a program
  that refers to it without its own.
- **C++ programs link with `g++ -shared-libgcc`**, so ToolTalk's programs (`ttsession`,
  `rpc.ttdbserver`, `tttrace` and the rest) use `libstdc++.so.6`, the runtime `libtt` uses, and
  carry no static copy, which `libstdc++.so.6` refuses at start-up. They are linked in the library
  pass and linked again with the programs' flags. The build refuses a program with a runtime of its
  own.
- **No text relocations**: the build refuses any, naming its source (`textrel-report.py`).
- **Amix's `libm` comes from the program.** Amix has `libm` only static and not
  position-independent, so no shared library can link it. `libDtHelp` (`sin`, `cos`, `tan`, in its
  image rotation and JPEG code) and `libDtSearch` (`log`, `log10`, `sqrt`, in search ranking) call
  them through weak references (`compat/libm-weak.h`). Every program is linked with the six from
  the stock `libm` and exports them (`-Wl,-u,sin -Wl,--export-dynamic-symbol=sin`, and so on for
  each, then `-lm`), and the runtime linker binds the libraries' calls to the program's copies;
  `matherr` and `errno` are the program's, as SVR4 has them. The libraries are linked before those
  flags are given, so none of them takes a copy. This costs each program about 6 KB of text of its
  own (the functions and their helpers).
- **A program from outside CDE that links `libDtHelp` or `libDtSearch`** (or a library that needs
  one of them, such as `libDtPrint`, `libDtTerm` or `libDtMrm`) must be linked the same way:
  ```
  cc ... -Wl,-u,sin -Wl,--export-dynamic-symbol=sin   (likewise cos tan log log10 sqrt) ... -lm
  ```
  Without them, the runtime linker stops the program ("symbol not found") the first time it
  rotates an image, decodes a JPEG in a help topic or ranks a search. The build refuses any of CDE's own
  programs that reaches these libraries and does not export all six.
- **Gates**: `check-got-addend.py` on the PIC objects and compat, and `check-dynstr-order.py` on
  every library and program.
