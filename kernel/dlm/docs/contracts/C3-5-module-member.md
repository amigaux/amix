# C3-5 — the module package and the per-module manifest record, version 31

- **Status:** agreed 2026-10-26, version 1; version 2
  (2026-10-26): what `kbootset` accepts and writes for a parameter value
  (§2); version 3 (2026-10-26): `marc_post` runs from the first sysinit
  entry, `modadmin -B` (§5, U15); version 4 (2026-10-26, from the
  installer's dry run): the package's names and version (§1.1), and its scripts run
  on the installer's miniroot, so pure `sh` (§1.3); the package's contents (§1.2); version 5
  (2026-10-26, from the installer's media of record): init's process ids are not
  stable, so no rc script trusts a pid from an earlier boot (§1.3); version 6
  (2026-10-26, C4-4 version 2): a root record carries `bss=`, the size of
  the module's NOBITS and COMMON, which boot2 reserves behind its file (§3); version 7
  (2026-10-26, C4-4 version 3): `safe=1` marks the root records of the safe-mode
  set (§3); version 8 (2026-10-26, amix-modules' ramdisk): its short name
  (§1.1), and a block driver's nodes in `/dev/dsk` (§1.2); version 9
  (2026-10-27, for the amix-gayle-ide module): gayle's short name (§1.1);
  version 10 (2026-10-27): z3660scsi's (as amix-packages minted it) and
  a4091's (§1.1); version 11 (2026-10-27, C4-4 version 5): a root record
  for the root filesystem's boot-class module (§3); version 12
  (2026-10-27, amix-cdfs): cdfs's short name (§1.1); version 13
  (2026-10-27, C4-4 version 6): `safe=1` on every controller module
  ranked at or before the root's (§3); version 14 (2026-10-27):
  a4kt710's short name (§1.1); version 15 (2026-10-27, C4-4 version 7):
  `safe=1` on a boot record the administrator marked (§1, §3); version 16
  (2026-10-28, amix-paula): paula's short name (§1.1), and a driver's own
  interface header in its module package (§1.2); version 17 (2026-10-31):
  amix-base's `/etc/inittab` carries the `dlm` line, and
  modtools has no package scripts (§1.3, §5); version 18 (2026-10-31):
  a device node's pkgmap class is its module's name (§1.2);
  version 19 (2026-10-31): random's short name (§1.1); version 20
  (2026-10-31): a demand-class record may carry `fs=` instead of
  `majors=`, and `marc_post` gives that type a stub row (§2, §3, §5);
  version 21 (2026-11-01): zz9ksvc's and zz9kbus's short names, and the
  class of a module that loads only as a dependency (§1.1); version 22
  (2026-11-01): a module kernel's manifest carries the major table, one
  `major` record per registry row, which the core reads (core patch 0051;
  §3); version 23 (2026-11-02): the gayle row serves the A1200 IDE too
  (§1.1); version 24 (2026-11-14): short names for buddha and xsurf
  (§1.1); version 25 (2026-11-15): va2000's short name (§1.1); version 26
  (2026-11-15): the package's kbootset floor, `APKG_KBOOTSET=` (§1.2, C2-2
  version 7); version 27 (2026-11-28): zz9knet's short name and floor
  (§1.1, §1.2); version 30 (2026-12-08): `kbootset check` compares the
  major table row by row, and a table an older registry gave is a note
  (§3; versions 28 and 29 belong to a later kernel line, not to 1.1);
  version 31 (2026-12-21): a `param` record only for a value other than
  the declared default, the Z3660 window's shared setting
  `modreg.local.d/z3660-window`, and which parser holds the 32-record
  limit (§1, §2, §4; kbootset 1.1.0.261221-52).
  Every consumer
  is in kernel/dlm: `kbootset` writes the records, boot2 and the module core
  read them. A change from here is a contract change with a version bump.
- **Implements:** `docs/spec/40-generations-and-composer.md` §2.2, §3.1;
  `10-boot-loader.md` §5.1; `30-module-core.md` §2 patches 16 and 17, §3
- **Produced by:** the module packages (amix-packages) from the
  driver repositories' modules (C3-1); `kbootset build`
- **Read by:**
  - apkg: the catalog entry, C2-2 as it stands;
  - `kbootset`: the package files, and the manifest for `check` and `status`;
  - the module core: the records (manifest-only loading, core patch 0009;
    `marc_post`, core patch 0010);
  - boot2: root-class records only (stage 4).

## 1. The module package (role `module`)

| Path | Content |
|---|---|
| `/etc/conf/mod.d/<name>` | the module object (C3-1); the file name is its `.moddata` `name=` |
| `/etc/conf/modreg.d/<name>` | the package's defaults, one `key value` per line, `#` comments: `param <pname>=<value>` (a default other than the module's own), `disable` (shipped but off) |

`/etc/conf/modreg.local.d/<name>` belongs to the administrator: the same
keys, owned by no package, read after `modreg.d`, and a later line wins.
One key is the administrator's alone (version 15): `safe` on a boot-class
module, so it loads in safe mode too (C4-4 version 7 §2).

`/etc/conf/modreg.local.d/z3660-window` (version 31) is the
administrator's too: one setting for the Z3660's fixed window, which
several modules may probe (§2).

The catalog entry and the install record are C2-2's (`role=module` with
`line=`, `kabi=`, `pin=`, `size=`, `sha256=`, `file=`), and from C2-2
version 7 the optional `kbootset=` (§1.2).

### 1.1 Names and version

A module object is built for one line (its kabi family), so **one package
per line**:

| | Form | z3660eth on k46 |
|---|---|---|
| catalog name | `<name>-<line>` | `z3660eth-k46` |
| pkginst (C2-2 `pkginst=`, at most 9 bytes) | `<short><line digits>`, the short name at most 7 bytes | `zeth46` |
| version | the module's own release, `<major>.<minor>.<patch>[-<rev>]`, the same on both lines | `1.0.0-1` |

- The kabi is not in the version: it is the catalog's `kabi=` (C2-2),
  which apkg's pre-flight checks against the installed kernel.
- **Where the version lives:** the module's repository records it in
  `module/VERSION`, one line `x.y.z-rev`, the same for both lines.
  amix-packages reads it when it makes `<name>-<line>`. It is not a
  `.moddata` key: that would change the module's bytes and need a C3-1
  version. z3660eth is 1.0.0-1, z3660rtg 1.1.0-1.
- The short names, assigned here, one per module, unique:

| Module | Short name | pkginst k30 / k46 |
|---|---|---|
| z3660eth | `zeth` | `zeth30` / `zeth46` |
| z3660rtg | `zrtg` | `zrtg30` / `zrtg46` |
| monsw | `monsw` | `monsw30` / `monsw46` |
| z3660scsi | `zscsi` | `zscsi30` / `zscsi46` |
| a4091 | `a4091` | `a409130` / `a409146` |
| ramdisk | `ramdisk` | `ramdisk30` / `ramdisk46` |
| gayle | `gayle` | `gayle30` / `gayle46`: one module and one package for the A4000/A4000T IDE and (version 23) the A1200 IDE; its gate tells the machines apart (C4-2 §8) |
| cdfs | `cdfs` | `cdfs30` / `cdfs46` |
| a4kt710 | `a4kt710` | `a4kt71030` / `a4kt71046` |
| paula | `paula` | `paula30` / `paula46` |
| random | `random` | `random30` / `random46` |
| zz9ksvc | `zz9ksvc` | `zz9ksvc30` / `zz9ksvc46` |
| zz9kbus | `zz9kbus` | `zz9kbus30` / `zz9kbus46` |
| buddha | `buddha` | `buddha30` / `buddha46`: the Buddha and Catweasel Z-II IDE (C4-2 §8.2) (version 24) |
| xsurf | `xsurf` | `xsurf30` / `xsurf46`: the X-Surf and X-Surf-100 ethernet, character major 56 (version 24) |
| va2000 | `va2000` | `va200030` / `va200046`: the MNT VA2000 graphics card, character major 68 (version 25) |
| zz9knet | `zz9knet` | `zz9knet30` / `zz9knet46`: the MNT ZZ9000 ethernet, character major 57 (version 27) |

  A new module gets its row in a version bump of this contract.

- **A module that loads only as a dependency** (version 21), named in
  other modules' `depend=` and owning no major and no filesystem type
  (zz9kbus), is boot class with `match=` naming the boards of the
  modules that depend on it, not `always`, so it is resident only on a
  box with one of them. Demand class does not fit: a demand record
  needs `majors=` or `fs=` (§2, gate 3). `match=` is read only by
  `marc_post`'s boot pass; a dependency load does not read it, so a
  demand module that depends on it (zz9ksvc) still loads it at its
  first open where the boot pass passed it over.

### 1.2 The package's contents (the stage-3 mint's conventions)

- `CATEGORY` is `system`.
- Files: `/etc/conf/mod.d/<name>`, `/etc/conf/modreg.d/<name>`, and the
  driver's own interface headers (below). When
  the package sets no parameter other than the module's own defaults, the
  modreg file is comments only, pointing at the format and at
  `modreg.local.d` for the administrator's overrides.
- Directories: `/etc/conf`, `/etc/conf/mod.d` and `/etc/conf/modreg.d`
  0755 root sys; `/etc` 0755 root root, as the core packages have it.
- `/etc/conf/modreg.local.d` is the administrator's and is never shipped
  (§1).
- **A driver's own interface header** (version 16) may ship in its module
  package, so a program on the box can use the driver's ioctls and
  structures: plain files under `/usr/include` (0644 bin bin, `/usr` and
  `/usr/include` declared with the core's attributes, 0755 bin bin), the
  same bytes in the package of each line, named for the driver and owned
  by no other package: paula ships `/usr/include/paula.h`. Nothing else
  rides along (no libraries, no programs, nothing under `/etc/conf`,
  `/dev` or `/stand` beyond the rows above); those are a package of their
  own. Not a separate headers package: the header changes with the
  driver's interface, so it travels with the module that implements it,
  and apkg, the catalog and `kbootset` take the extra file as it is
  (of a module package `kbootset` reads only `mod.d` and `modreg.d`). The ABI kit's interface
  headers (`include/sys/monsw.h`) are a different thing: those are for
  building a module against another module, on the host.
- **Device nodes:** the package ships the nodes of the majors its driver
  owns as pkgmap device entries, no script: z3660eth `/dev/zen0` c 51 0.
- **A node's class is its module's name** (version 18): the
  module's file name in `/etc/conf/mod.d`, which is the registry's owner
  of the major (`abi/registry/majors`), for example
  `c z3660eth /dev/zen0 51 0 0600 root root` in the prototype.
  - The class has no class action script, so stock `pkgadd` lays the node
    and `pkgrm` removes it as it does a `none` object.
  - `pkginfo`'s `CLASSES` lists it. Stock `pkgadd` installs only the
    classes `CLASSES` lists (pkginfo(4)) and skips the rest without a
    word, so the packaging gate (build/pkg) refuses a `c` or `b` object
    whose class is missing from `CLASSES`.
  - The major written is the registry's. The class is what links the
    node to its module in `/var/sadm/install/contents`: amix-base's boot
    step re-creates a missing node with the major `kbootset major <class>`
    gives (C2-4 §15), and with the recorded one when the registry does not
    know the class.
  - Module names are short enough for a class (the longest,
    `z3660scsi`, is 9 characters).
  - A package minted before version 18 has its nodes in class `none`; the
    boot step re-creates such a node from its record as installed. Each
    module package moves to its module's class at its next mint.
  A block driver's nodes (`b`) are in `/dev/dsk`, and its character
  (raw) nodes in `/dev/rdsk` only when the driver has a character row:
  the ramdisk, block only, ships `/dev/dsk/ram0`–`ram2`, b 20 0–2, 0600
  root root, and no `/dev/rdsk` node. Network plumbing (`slink`, `ifconfig`) is not the package's
  beyond its `link.d` line: `ifup` does it (C3-6 §1.8; earlier, the
  installer's `S99zen`).
- The catalog row (C2-2 §1.1) takes `kabi=` and `pin=` from the object's
  `.moddata`.
- **The kbootset floor** (version 26): a module that needs a newer
  kbootset than 1.1's sets `APKG_KBOOTSET=<version>` in `pkginfo`, and
  `gen-catalog.py` puts it on the row as `kbootset=` (C2-2 §1.2), so
  installing the module alone brings that kbootset into the transaction
  instead of ending at gate 3. A module owning a major newer than 1.1's
  rows sets at least the version `abi/registry/kbootset` gives that
  major: xsurf 1.1.0.261114-45 (c 56), va2000 1.1.0.261115-46 (c 68),
  zz9knet 1.1.0.261128-47 (c 57). A module whose majors are all 1.1's
  sets none.
- **apkg does not check dependencies** between module
  packages at install: a module whose `depend=` names a module that is not
  installed (or is disabled) is refused by `kbootset build`, gate 3 (§2).

### 1.3 Package scripts

A module package's scripts (and `modtools`') run where `pkgadd` runs: on a
box, and on the installer's miniroot, which has no `awk`, `cmp`, `grep` or
`sed`, under a fixed `PATH`. The rule, which amix-packages' build gate
enforces:
- **Commands:** the sh builtins, plus `mv`, `cat`, `ls`, `dd` and `expr`
  (all in the miniroot's `/bin`). Each external runs only after `test -x`
  finds it, and a script that lacks a command it needs refuses, never
  carries on without it.
- **`read`:** never in the script's own shell. Each `read` runs in a child,
  a backquote or a redirected `while read … done < file`, with one
  redirection of its own. The 1991 sh's `read` keeps buffered input across
  redirections, so a second `exec <file` continues where the first read
  stopped. modtools -3's postinstall re-read `/etc/inittab` that way and
  left only the `dlm` line.
- **Forbidden:** `exec` redirection, `IFS`, `set -f`, `$(…)`, `${…#…}`
  and the other pattern expansions, `printf`, and flags to `read` or
  `echo`.
- **Files:** `cat` or `dd` copy the bytes, and a size check comes before
  every `mv` that replaces a file. A `while read l; … done < file` loop is
  never a byte-exact copy: on the default IFS the 1991 sh strips a line's
  trailing blanks.
- **What the 2.1 sh does** (installng's probe on the miniroot's `/bin/sh`):
  `exec <f` at top level, `read l <f`, a redirected while-read and
  `exec 4>f` behave; `for …; do exec <f; read l; done` continues at line 2
  on the second pass; `IFS` and `set -f` make no difference to that.

- **Process ids are not stable across boots** (version 5). What the
  base system adds to init (an `inittab` sysinit line such as
  `modadmin -B`, an early `rc2.d` script such as `S01kbnamelist`) shifts
  every later process's id. So an rc script never trusts a pid an earlier
  boot saved without checking the process's name (`ps -p <pid>`, and that
  the command is the expected one). The stock `/etc/init.d/syslogd` does
  trust `/etc/syslog.pid` (`kill -0` alone). On the media of record that
  pid margin was zero (stale 87, and this boot's syslogd got 87), so
  syslogd never started. amix-installng's unit checks with `ps -p`. Kernel
  messages after boot then reach no log (`conslogging 0`).

Scripts are proven on the 2.1 sh (the installer miniroot), not only on a
host shell. modtools' postinstall, which put the `modadmin -B` line first
among the sysinit entries, followed the rule from modtools -4 to -7; since
version 17 modtools has no scripts (§5).

## 2. What `kbootset build` composes, and what it refuses

Every installed module package of the kernel's line goes into the
generation, unless a `modreg` file says `disable`. Each object is copied
byte for byte to `/stand/gen/<id>/mod/<name>`. `build` refuses, naming
the gate, when:

| Gate | Refusal |
|---|---|
| 1 | an object's SHA-256 differs from its install record |
| 2 | a kabi family or major other than the kernel's, a minor above it, a `cc=` other than the kernel's pin, a `tier=core` module whose `build=` is not the kernel's (C3-1 §3) |
| 2 | a parameter value outside its declared type or range, or a parameter the module does not declare |
| 3 | a `depend=` naming a module not in the generation; a **boot-class module without `match=`** (one that needs no board says `match=always`); a **demand-class module without `majors=` or `fs=`, with both, or whose majors are not registered to it** (the registry, `abi/registry/majors`, as core patch 0006 checks at load); a **demand-class module with `fs=` on a kernel below kabi minor 4** (version 20); **two modules with one `fs=`** |
| 3 | stage 4: a root-class set that does not cover the boot and root controllers and the root filesystem |
| 4 | stage 4: the root-class set over the arena's capacity |
| — | over the manifest parser's limits (`loader/common/manifest.h`): more than 32 module records, more than 32 `param` records, or a record longer than 255 bytes (§4 says which reader holds each) |

**Parameters:** each parameter the module declares (`param`, C3-1) takes
its default, then `modreg.d`'s value, then `modreg.local.d`'s.
`kbootset` writes the value in C3-1 §3's form only, and writes a `param`
record only for a parameter whose value differs from its declared default
(version 31): a module applies its own default to a name its parameter
string lacks (C3-6 §1.1), so the two say the same, and a stock compose
writes no `param` record at all. A generation that also records values at
their declared defaults (one a kbootset before 1.1.0.261221-52 composed)
is the same generation for the unchanged-generation comparison (C2-4
§10).

**The Z3660 window's shared setting** (version 31). For a module whose
`match=` lists `mobo:z3660-window` and which declares a parameter `fixed`,
`kbootset` reads `/etc/conf/modreg.local.d/z3660-window` between the
module's `modreg.d` file and its own `modreg.local.d` file. The file holds
`param fixed=<value>` lines (and `#` comments) only; anything else is
refused at gate 2, naming the file. So one line, `param fixed=1`, sets
every such module, and a module's own `modreg.local.d` file still wins
for that module. In 1.1 the modules it applies to are z3660scsi and
z3660eth (`fixed`: 0 auto, 1 force, -1 never; C3-6 §2); zz9kbus lists the
key but declares no parameter, and z3660rtg, whose `fixed` means its own
RTG window, is demand class with no `match=`. On input
(`modreg.d`, `modreg.local.d`) it accepts for a `bool` `0`/`1`,
`yes`/`no`, `true`/`false` and `on`/`off` (lowercase), and writes `1` or
`0`; for an `int` or `hex`, the number in either form, written in the
declared one. Anything else is refused at gate 2, naming the module, the
parameter and the value.

## 3. The manifest records

**The major table** (version 22). A module kernel's manifest (one with
`arena` and `ident`) carries, right after `ident`, one record per row of
the major registry (`abi/registry/majors`), in the registry's order:

```
major <c|b> <n> <name>
```

- The core reads the owner of a module's majors there (core patch 0051),
  not from a table built into the kernel, so a new major needs a new
  `kbootset` and a new kit, never a new kernel.
- Every row is written, not only the members': a development-load test
  module with a registered major loads too.
- The core refuses every major of a manifest without the table (one an
  older `kbootset` composed: a kernel with patch 0051 needs `kbootset`
  -34 or later), and the whole table when a record is malformed, is past
  the switch (70 character, 32 block rows) or names a number another
  record names. Without a booted manifest no module loads, and the table
  built into the kernel answers.
- `kbootset` gate 3 refuses a registry row past the switch, and a member
  whose major is a row the kernel's own drivers fill (M-REG1 on the
  kernels of record: character 0–6, 8–37, 40–41, 46, 50, 53; block
  16–19). `kbootset check` compares each module-kernel generation's table
  with its registry row by row (version 30): a row the registry does not
  hold, or holds with another number or name, is a problem; a table whose
  every row the registry holds, only the rows added since missing (one an
  older `kbootset` composed, such as a 1.1 generation's before c 57), is
  a note that names them, since a module with one of those majors does
  not load while that generation boots; no table is a note too. A
  pristine generation is never composed again, so its note stays.
- boot2 ignores the record (an unknown, non-critical one), and a kernel
  without patch 0051 reads only `module` and `param` records, so the two
  combine both ways.

After the kernel's record, one record per module: root class first, then
boot class in `depend` order, then demand class; then the `param`
records.

```
module <name> boot <size> path=/stand/gen/<id>/mod/<name> sha256=<64 hex> match=<keys> [depend=<names>] [tier=core build=<id>]
module <name> demand <size> path=/stand/gen/<id>/mod/<name> sha256=<64 hex> majors=<c:N,...> | fs=<type> [depend=<names>] [tier=core build=<id>]
module <name> root <size> at=<off> [stored=<n> z=deflate] bss=<n> crc32=<8 hex> sha256=<64 hex> match=<keys> [safe=1] ...   (stage 4)
param <name>.<pname>=<value>
```

A root record names a root-class module, or (C4-4 §1.3, version 11) the
boot-class module whose `fs=` is the generation's `rootfs`, which
`kbootset` composes as root there.

| Key | Written from | Read by |
|---|---|---|
| `<size>` | the object's size | `kbootset check` |
| `bss=` | root class: the bytes the module's NOBITS sections and COMMON symbols need, laid out from 0 by the core's rules (C4-4 §4: each section aligned to max(its alignment, 4), then each common to its own; any alignment above 16 refused), rounded up to 4; written even when 0. Every COMMON is counted, so it is an upper bound when the core resolves one against the kernel or a dependency instead (`kbootset/kmod.c` `km_tail`) | boot2: the zeroed tail it reserves behind the file and counts against the capacity (C4-4 §1.2); the core: the tail it lays them into, refusing a layout larger than this |
| `path=` | the generation directory | the core: where the bytes come from (patch 0009) |
| `sha256=` | the object | the core: what they must hash to (patch 0009); `kbootset check` |
| `match=` | **copied verbatim** from `.moddata`; required on boot and root class | `marc_post`: a boot-class record loads only if a key names a board in this box (the platform's matcher; `always` always matches); `marc_root` the same for a root-class record (C4-4 version 3 §4). boot2 does not read it |
| `safe=1` | root class (version 7): on the records of the safe-mode set, written by `kbootset`: the root controller's module (from `kinfo`'s card table, C2-1), the root filesystem's module (the manifest's `rootfs`), the root-class modules those two depend on, and (version 13) every controller module ranked at or before the root's class (C4-4 version 6 §2); on a boot record (version 15), the administrator's `safe` mark from `modreg.local.d` and the boot modules it depends on (C4-4 version 7 §2); absent on every other record | boot2: in safe mode it places only these, and it sets flag 0x4 on their directory entries in every boot (C4-4 version 3 §2) |
| `majors=` | **copied verbatim**; on demand class, `majors=` or `fs=` | `marc_post`: registers each character major for the module (block majors: stage 4) |
| `fs=` | **copied verbatim** from `.moddata`, on a demand-class record of a filesystem module (version 20) | `marc_post`: a stub row for the type in a spare `vfssw` row, so the first mount of the type loads the module (C4-6 §5, core patch 0048) |
| `depend=` | **copied verbatim** | `kbootset` gate 3, and the record order |
| `tier=`, `build=` | **copied verbatim** when `tier=core` | `kbootset status`; the core decides from the object's own `.moddata` (patch 0003) |
| `param` | §2 | the core: passed to the module's `_load` as its first argument, one string `"<pname>=<value> ..."`, valid during the call |

`.moddata`'s `class`, `cpu`, `kabi`, `cc` and `name` are not copied. The
record's class word and the gates already carry them, and the core reads
the object.

## 4. The manifest format does not change

Every key above is an attribute of a `module` record or a `param`
record. The format stays GMF1, and no `loader-min` follows:
- **boot2 and kbootset's parser** (`loader/common/manifest.c`) keep the
  attributes they know (`at`, `stored`, `bss`, `z`, `crc32`, `sha256`,
  `match`, `path`, `file`) and skip any other on a member record. They
  ignore an unknown record unless its key starts with `!`, which they
  refuse (10 §5.1). A loader of version 1 therefore reads a stage-3
  manifest correctly.
- **`param` records:** boot2 (the `AX_LOADER` build of that parser)
  does not read them; they take its unknown-record path, and the manifest
  reaches the core unchanged. kbootset's build of the parser keeps them
  and refuses a manifest with more than 32 (`AXM_MAXPARAM`); every
  kbootset since 1.1.0 reads the generations in the store with it, so a
  generation stays within 32 for all of them to read it. `kbootset build`
  refuses a composition over that number, counting only the records it
  writes (§2).
- **The core** reads only the records and keys it needs (`module` with
  `path=`, `sha256=`, `match=`, `majors=`; `param`) and skips the rest.

A later change that an older reader would misread must use a `!` key or
a new record, with `loader-min` raised. This contract adds none.

## 5. Order, safe mode, and what is reported

- **When:** `marc_post` runs from the first `sysinit` entry of
  `/etc/inittab`, before every other one:
  `dlm::sysinit:/sbin/modadmin -B </dev/console >/dev/console 2>&1`
  (`modadmin -B`, the modadm command `MOD_C_POST`, root only, once a boot:
  a second is `EBUSY`). The kernel's own hook after
  `vfs_mountroot` loads nothing: it runs with interrupts masked, where
  reading a module file faults (U15, core patch 0017), and prints
  `dlm: boot-class modules load from the first sysinit entry (modadmin -B)`.
- **Who puts the line there** (version 17): amix-base.
  Its `/etc/inittab` is a conffile built from the stock file (amix-system
  `etc/inittab`, sha256-checked) with this one line inserted after line 1,
  `is:2:initdefault:`, so it is the first sysinit entry; amix-base's test
  checks the line against this section, which stays the text of record.
  modtools has no package scripts, so stock `pkgadd -n` installs it without
  a question, and it is `ESSENTIAL`: every 1.1 kernel is a module kernel.
  The installer does not edit `inittab`; it checks the file against
  amix-base's default.
  - Until version 17, modtools' postinstall inserted the line and its
    preremove took it out (modtools through -7). `apkg upgrade` is one
    `pkgadd` over the installed instance, so -7's preremove never runs on
    the way to a modtools without scripts, and the line stays.
  - A box without `/sbin/modadmin` would print one error for this entry
    at every boot; no supported install lacks it.
- **Order:** `marc_post` first registers the demand-class majors and
  filesystem types, then
  loads the boot-class records in manifest order. A module's
  dependencies load before it in any case.
- **Console:** one line per record:
  - `dlm: boot module <name> loaded`;
  - `dlm: boot module <name> not loaded: no board matches <keys>`;
  - `dlm: boot module <name> not loaded: error <n>`;
  - `dlm: demand module <name>: major <n> not registered (error <n>)`.
  In safe mode it prints one line,
  `dlm: safe mode: no boot- or demand-class module loads this boot`, and
  loads nothing; every other load, a first open or a `modload`, is
  refused too (patch 0010).
- **kinfo** (C2-1, no change):
  - the module list at offset 576 (C2-1 version 3; 536 in version 2) holds the modules actually loaded
    (name, address, size), filled from the core's list;
  - flag 0x4 is safe mode.
  So `kbootset status` lists the manifest's boot-class members, each
  marked loaded or not loaded from kinfo's list. The reason for a member
  that did not load is on the console. `mark-good` does not depend on
  it, because whether a generation is good is a full run level 2, not a
  module count.

## 6. Settled at agreement

- The package files, and the `disable` and `param` keys.
- The record keys and the four copied verbatim (`match=`, `majors=`,
  `depend=`, `tier=`/`build=`); the refusals of §2.
- No change to GMF1 or `loader-min` (§4).
- The order, the console lines and kinfo's role (§5).
