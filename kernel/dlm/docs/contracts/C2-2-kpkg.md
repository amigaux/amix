# C2-2 — kernel-space catalog entries and apkg's install record, version 9

- **Status:** agreed 2026-10-25; version 2 (2026-10-26): the optional `pkginst=` and `offset=` keys (§1); version 3 (2026-10-26): the keys required per role, and the loader's (§1.1); version 4 (2026-10-26): the record is named by the pkginst (§2); version 5 (2026-10-26): one kernel package per line, and how an install replaces the other (§2.1); version 6 (2026-11-01): `kbootset=`, the oldest kbootset a kernel can be composed with (§1.2); version 7 (2026-11-15): `kbootset=` on a module row too, and apkg acts on it at install as at upgrade (§1.1, §1.2); corrected the same day to what gen-catalog implements: a major of 1.1 asks for no floor; version 8 (2026-11-17): the module-floor base, at or below which a module row carries no `kbootset=` (§1.2); version 9 (2026-11-30): `#kdesc`, an entry's description on a line of its own (§1.3). Other repositories build against this text; a change from here is a contract change with a version bump.
- **Implements:** `docs/spec/60-signing-and-publishing.md` §3–§4 (as changed for 1.1: SHA-256, no signature, the hook), `40-generations-and-composer.md` §3.1 gate 1 and §6
- **Written by:** amix-packagemanager (`gen-catalog.py` writes the block; apkg 0.3 writes the records)
- **Read by:** apkg 0.3, `kbootset` gate 1, the installer

## 1. The catalog block

It follows the catalog's ordinary entries. Every line starts with `#` in
column 0 and is under 2048 bytes, so a deployed apkg skips the block
whole.

```
#ext kpkg 1
#kpkg <name> <version> role=<kernel|module> line=<k30|k46> kabi=<tag> pin=<compiler pin> size=<bytes> sha256=<64 hex> file=<datastream>
#kpkg <name> <version> role=loader line=any loader=<n> size=<bytes> sha256=<64 hex> file=<datastream>
#kdesc <name> <text>
#ksig <key-id> <file>
#end kpkg
```

- After the name and the version, the attributes are `key=value` in any
  order.
- An unknown key is ignored; an unknown key starting with `!` refuses the
  entry.
- `sha256=` and `size=` are of the package datastream as served (`file=`).
- Two optional keys (version 2):
  - `pkginst=<name>`: the datastream's package instance name, when it
    differs from `<name>`. Names like `kernel-k46` exceed the 9-character
    pkginst limit.
  - `offset=<bytes>`: where the datastream starts on a raw medium (a tape
    or a raw source disk).
- `#ksig` is optional and absent in 1.1. A 1.1 client records it and does
  not act on it (60 §4).

### 1.1 The keys each role requires (version 3)

| Role | Required | Absent |
|---|---|---|
| `kernel` | `line=k30\|k46`, `kabi=`, `pin=`, `size=`, `sha256=`, `file=` | — |
| `module` | `line=k30\|k46`, `kabi=`, `pin=`, `size=`, `sha256=`, `file=` | — (`kbootset=` allowed from version 7) |
| `loader` | `line=any`, `loader=<n>`, `size=`, `sha256=`, `file=` | `kabi=`, `pin=`, `kbootset=` (version 6) |

- An entry that lacks a key its role requires is refused, as is an entry
  that carries a key its role excludes.
- `loader=` is the loader version (C2-3 §3, `ldrinfo` `version=`). It is
  what a kernel's `loader-min` is compared with (gate 7).
- The loader carries no `kabi=` or `pin=`: boot1 and boot2 serve both
  lines and no kernel interface binds them.
- The kbootset package is userland (C2-3 §4). It goes in the catalog's
  ordinary entries, not in this block.
- Module packages are published from stage 3 on; until then
  `gen-catalog.py` may skip them.
- **Where the values come from** (the stage-3 mint's conventions, version
  5):
  - a `kernel` row's `line=`, `kabi=` and `pin=` come from the kernel's
    sidecar (C2-3 §2). The row carries only what apkg's pre-flight needs.
    Everything else kbootset reads from the installed sidecar itself:
    `abi=`, `loader-min=`, `bss=`, `sym=`, `ident=`, `arena=`;
  - a `module` row's `kabi=` and `pin=` come from the object's
    `.moddata` `kabi=` and `cc=` (C3-1), and `line=` from the kabi family.
    A row has no `depend=` key: apkg does not check module dependencies at
    install, kbootset's gate 3 does at build (C3-5 §2);
  - `file=` is a path under the repository's `base/`, as for the
    ordinary entries.

### 1.2 The kbootset floor (version 6)

A `kernel` row may carry `kbootset=<version>`: the oldest kbootset
package version that can compose a generation with this kernel. From
version 7 a `module` row may carry it too: the oldest kbootset that can
compose a generation with this module. A `loader` row that carries it is
refused (§1.1). Without the key the package sets no floor.

```
#kpkg kernel-k46-m k46.1.4.261101-58 role=kernel line=k46 ... kbootset=1.1.0.261101-34 file=...
```

- **Why:** a kernel's module core can depend on what kbootset writes into
  the manifest. From core patch 0051 the core takes a module's majors
  from the manifest's major records, which kbootset writes from
  1.1.0.261101-34 on. A generation from an older kbootset has none, so
  every module major is refused (the box still boots).
- **Why a module row** (version 7): `kbootset build` gate 3 refuses a
  module whose major is not in kbootset's own registry (C3-5 §2), and the
  refusal is of the whole build: `gate 3 (closure): module va2000: major
  c:68 is not in the registry`. The default generation stays, but every
  later build is refused while the module is installed, a kernel's
  included. A new major needs a new kbootset, never a new kernel (C3-5
  §3), so the need is the module's, and a kernel row cannot state it: a
  module installed alone has no kernel row in its transaction.
- **The value** is a kbootset package version as published (C2-3 §4),
  compared with apkg's version order.
- **apkg** (0.3.5 on), before it fetches anything: when neither the
  installed kbootset nor the one in the transaction is at least the
  floor, it adds kbootset to the transaction (`apkg upgrade` of a kernel
  installs kbootset first and the kernel last) or refuses with a message
  that names the version. An older apkg ignores the key on a kernel row
  (§1).
- **apkg** (0.3.12 on, version 7), for `install` and `upgrade` alike:
  - every kernel-space row in the transaction, kernel or module, is
    compared; the highest floor among them is the one applied;
  - when it is above the installed kbootset and no kbootset in the
    transaction meets it, kbootset is added from the catalog, first in
    the transaction; when the catalog has none new enough, the
    pre-flight refuses, naming the version;
  - a transaction that upgrades kbootset on a box with kernel-space
    records runs the trigger (C2-4 §3: build and commit; with
    `bootset=manual` it prints the commands). So a box whose module was
    installed under an older kbootset and refused at gate 3 gets the
    generation with it from the one upgrade that brings the kbootset;
  - floors of rows already installed are not re-checked.
- **apkg 0.3.5 to 0.3.11** refuse a module row that carries the key, the
  entry only (§1.1 as version 6 had it): the catalog loads, the entry is
  listed as refused, `apkg install` of it exits 3, and a no-name
  `apkg upgrade` leaves it out and names it. Such a box upgrades apkg
  first (a no-name upgrade takes it) and sees the row on the next call.
  1.1 and 1.1.1 ship apkg 0.3.11 and read one catalog for the series, so
  the module-floor base below decides which floors such a box is shown.
- **kbootset** does not read the floor. The binary does not carry its
  own package version, and a check in it could only cover floors above
  the kbootset that reads it.
- **Where a kernel row's value comes from** (`gen-catalog.py`), in this order:
  1. the kernel's sidecar `kbootset-min=` (C2-3 §2), copied like `line=`,
     `kabi=` and `pin=`;
  2. for a kernel whose sidecar predates the key: a line of
     `kbootset.conf` in the packages-conf layer (amix `kernel/conf`, the
     layer `names.conf` comes from), one published version per line:

     ```
     kernel-k30-m k30.1.4.261101-68: 1.1.0.261101-34
     ```

     The sidecar is one of a cut's recorded sums and `pkginfo` is part of
     the datastream, so neither changes after the fact; the conf line sits
     outside both. It lists only cuts made before C2-3 version 10;
  3. otherwise no key.

  When a sidecar key and a conf line for the same version differ,
  `gen-catalog.py` refuses the row.
- **Where a module row's value comes from** (`gen-catalog.py`, version 7),
  in this order:
  1. the package's `pkginfo` parameter `APKG_KBOOTSET=<version>`, which
     the module package's build sets;
  2. for a version published without it: a line of `kbootset.conf` in
     the same form, `<catalog name> <version>: <kbootset version>`;
  3. otherwise no key.

  When the parameter and a conf line differ, `gen-catalog.py` refuses the
  row. A module row whose floor is at or below the module-floor base
  (below) is written without the key. It also refuses a module package whose floor is below the
  version `kernel/dlm/abi/registry/kbootset` gives any major the module
  owns (its `.moddata` `majors=`), or whose major has `-` there: one line
  per row of the major registry, `<c|b> <major> <version>`, the oldest
  kbootset whose registry has the row, `-` until a published kbootset
  carries it. A major at the table's lowest version (the rows of 1.1,
  1.1.0.261101-34, which every kbootset of 1.1 meets) asks for no floor,
  so a 1.1 module's row stays without the key that apkg 0.3.5 to 0.3.11
  refuse; a row the table does not list is refused. A module with no
  majors (a boot-class or filesystem module) needs a value only when some other kbootset change is its
  need, as the buddha module's `mobo:buddha` stand-in needs
  1.1.0.261113-44 (C4-2 §8.2).

  ```
  #kpkg xsurf-k46 1.0.0-4 role=module line=k46 ... kbootset=1.1.0.261114-45 file=...
  ```

- **The module-floor base** (version 8): one optional line of
  `kbootset.conf`, `module-floor-base: <kbootset version>`, the key in
  column 0 and the version in the form of §1.2's value. It is the
  kbootset at or below which the release takes gate 3's fallback for a
  box that installs a module before it has that kbootset (the default
  generation stays and boots, and builds are refused until the
  kbootset comes) rather than a key that apkg 0.3.5 to 0.3.11 refuse:
  - a module row whose floor, from either source above, is at or below
    the base is written without `kbootset=`;
  - the version at which a major asks for no floor is the higher of the
    table's lowest version and the base, so a module owning a major
    whose table version is at or below the base needs no floor either;
  - a major above the base still needs its floor, and its row keeps the
    key;
  - kernel rows keep their key whatever the base (apkg 0.3.5 on honours
    it);
  - without the line the base is the table's lowest version, which is
    version 7's rule;
  - `gen-catalog.py` refuses a second line, a version not in the form,
    and a base below the table's lowest version.

  The base of the 1.1 series is 1.1.0.261114-45, the kbootset 1.1.1
  ships: a 1.1.1 box takes the xsurf row in its first no-name upgrade
  under 0.3.11, and the same run lays the newer kbootset first and
  builds once at the end. A 1.1 box (kbootset 1.1.0.261101-34 to -44)
  that installs xsurf before its first upgrade gets gate 3's refusal of
  every build, its default generation still booting, until an upgrade
  brings the kbootset; 0.3.11 then runs no trigger, so it is
  `kbootset build` and `kbootset commit` by hand. The base is a
  catalog choice: the package bytes do not change with it.

  ```
  #kpkg xsurf-k46 1.0.0-4 role=module line=k46 ... file=...
  ```

### 1.3 The description line (version 9)

An entry's description is a line of its own, right after its `#kpkg`
line:

```
#kpkg zz9knet-k46 1.0.0-1 role=module line=k46 ... file=...
#kdesc zz9knet-k46 MNT ZZ9000 ethernet (zzn0, STREAMS/DLPI) as a boot-class kernel module ...
```

- **The text** runs from after the name to the end of the line, blanks
  around it trimmed. It is what an ordinary entry's description field
  would carry for the same package: the catalog's override
  (`descs.conf`), else pkginfo `APKG_DESC`, else `NAME`. It may change
  without new package bytes, as an ordinary description may.
- **Why a line, not a key:** values on a `#kpkg` line are split at blanks,
  and a word without `=` refuses the entry, so a text in a key would make
  every apkg up to 0.3.17 refuse the entry. Those versions skip any other
  `#` line inside the block, so they read a catalog with `#kdesc` lines
  as they read it without.
- **Who writes it:** `gen-catalog.py` writes one for each `module` row.
  A `kernel` or `loader` row may carry one by the same rule; none does
  yet.
- **apkg** (0.3.18 on): `info`, `list` and `search` show and match the
  text in place of the description made up from the row ("kernel-space
  module, line k46, kabi k46.1.2"), which stays for an entry without
  one. The line is text to show: one that names no entry read before
  it, a second one for an entry, or one without a text is skipped,
  never a refusal of the entry or the catalog.
- **A published row** keeps its bytes and its `#kpkg` line. When it was
  published without a `#kdesc` line, the next release tree carries the
  one its build writes; a published `#kdesc` line stays as published. A
  row that moves to the release tree's block of older versions takes
  its `#kdesc` line with it.
- Nothing on the box but apkg reads it: `kbootset` reads the install
  record (§2), and the installer reads `#kpkg` lines only.

## 2. The install record `/var/apkg/kpkg/<pkginst>`

apkg 0.3 writes it once the package is installed.
- The file is named by the package's pkginst: its `pkginst=` (C2-2 §1),
  else its name. A pkginst is at most 9 characters, so the record and
  apkg's `<pkginst>.new` stay distinct on an s5 root, which keeps 14
  characters of a name. `kernel-k46-zacd` and `kernel-k46-zacd.new` would
  not.
- The `name` line inside carries the full name.
- kbootset reads every file in the directory except `*.new` and goes by
  the `file` lines, so the file name does not matter to it.

The record is one `key value` per line:

```
name <name>
version <version>
role <kernel|loader|module>
line <k30|k46|any>
kabi <tag>                      kernel and module only
pin <compiler pin>              kernel and module only
loader <n>                      loader only
sha256 <64 hex>                 the datastream, as verified after download
source <catalog URL or medium id>
installed <seconds since 1970>
verified no                     the signature hook: always "no" in 1.1
file <path> <size> <64 hex>     one line per installed file: SHA-256 of the file
```

A module package's record has one `file` line per plain file it installs,
the object in `/etc/conf/mod.d` and its file in `/etc/conf/modreg.d` alike.
Its device node (C3-5 §1.2) gets none: `pkgadd` makes it, and the contents
database holds it.

`kbootset` gate 1 compares each generation member, which is a file such as
`/stand/k46/unix`, against the `file` line that names it. The gate refuses:
- a member that no record names (placed by hand or by a bare `pkgadd`);
- a member whose SHA-256 differs from its record.

A later policy `require-signature` would refuse `verified no` (60 §4).

### 2.1 One kernel package per line (version 5)

Every kernel package of a line installs the same paths
(`/stand/<line>/unix`, `kabi`, on k30 `unix.sym`): a static family's and
the module kernel's (C2-3 §1.1) alike. Two kernel records of one line
would name one path twice, which gate 1 refuses. So when a transaction
installs a `role=kernel` package and a `role=kernel` record of the same
line exists under another pkginst (**the other kernel package**), apkg
replaces it in the same journaled transaction:

1. **Plan:** the transaction's plan (and `-n`, the dry run) says
   `kernel-k46-m replaces kernel-k46-z (KERN46Z): one kernel package per
   line`.
2. **Pre-flight** (§1.1) checks the transaction and every installed
   module record against the new kernel. A module that does not fit
   refuses the transaction before anything changes, naming it:
   `zeth46: built for kabi k46.1.0, the new kernel kernel-k46-z is
   static: remove the module packages first`. So going back from the
   module kernel to a static family needs the module packages removed
   first.
3. **`pkgrm` the other kernel package,** then remove its record (prints
   `removed KERN46Z`). The new package's `pkgadd` comes after, not before,
   because both ship `/stand/<line>/unix`: a `pkgadd` over another
   package's file is a conflict, and a `pkgrm` after it would leave the
   path shared in the contents database.
4. **`pkgadd` the new package,** then write its record (the ordinary
   `installed kernel-k46-m-<version>` line).
5. **The trigger** (C2-4 §3) runs once, at the end, as for any
   kernel-space transaction.

The bracketed name in the plan line and in `removed …` is the pkgrm'd
instance. A cut between steps 3 and 4 leaves the line without a kernel
package. `apkg recover` finishes the install from the journal (`apkg -f
recover` prints and discards the journal, as always, and warns when that
leaves a line without a kernel); until then the box still boots: the boot
store's generations hold their own copies of the kernel.

Refused, with nothing changed:
- two or more kernel records of one line already present (a box damaged
  by hand), for a kernel install and for a module install of that line
  alike (pre-flight against "the installed kernel" has no meaning then):
  `two kernel records for line k46 (KERN46M, KERN46Z): remove one`, the
  record names sorted;
- two kernel packages of one line in one transaction.

A package of the same pkginst is an upgrade, as before. apkg 0.3.1
(amix-packagemanager 06b77c4) implements this section.

## 3. Settled at agreement

- The field names are as above.
- A `file` line carries the SHA-256 of the installed file, computed by
  apkg at install.
- For a medium, `source` is the mount path or the raw device as apkg saw
  it.
- `/var/apkg/kpkg/` is apkg's alone; `kbootset` only reads it.
- Version 6 (2026-11-01): the floor is the kbootset package version, not
  a separate interface number, since apkg already orders package
  versions. It sits on the kernel row only: a module needs its kernel,
  and the kernel carries the core. Its source is the sidecar for new
  cuts and `kbootset.conf` for the cuts before the key (§1.2).
  `gen-catalog.py` reads only staging roots and conf layers, never a
  package recipe.
- Version 8 (2026-11-17): a published module row may lose its key over
  the same bytes, as the `kbootset.conf` lines of version 7 add one: apkg
  acts on the row's version and verifies the same `sha256=` and `size=`,
  and nothing on the box reads `APKG_KBOOTSET`.
- Version 9 (2026-11-30): the description is a line of its own, not a
  key, so that the apkg on every released system reads the catalog as
  before; the text follows the ordinary entries' rule, so a module
  package states its description once, in its pkginfo.
