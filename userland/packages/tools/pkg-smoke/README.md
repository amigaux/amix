# pkg-smoke

Runs a package's smoke test on an Amix machine: install, check, test, remove. Two scripts:
`prepare.sh` runs on the build host and stages the files; `guest.sh` runs on the machine as root.
How to get a machine in an emulator, copy the stage to it and fetch the results:
[`docs/testing.md`](../../docs/testing.md).

## prepare.sh, on the build host

Build the package first. From the top of amix, after `make recipes/<name>`:

```
AMIX_BUILD_ROOT=out/build/userland sh userland/packages/tools/pkg-smoke/prepare.sh userland/packages/<name>
```

`AMIX_BUILD_ROOT` says where the build left its output; `make recipes/<name>` uses
`out/build/userland`. Without it, `prepare.sh` reads `out/pkg`, where a direct
`sh build/pkg/pkgbuild.sh` writes. Several package directories may be named at once.

It empties and fills `out/pkg-smoke/stage/` (or the directory in `PKS_STAGE`):

| File | What |
|---|---|
| `<PKG>-<VERSION>-<PKGREV>.pkg` | each package's datastream |
| `<name>/tests/` | each package's `tests/`; the source-tree files a `tests/fixtures` list names are copied in beside them, and a `tests/mkfixture.py` makes `tests/fixture.tar` |
| `PKGLIST` | one line per package: `<PKG> <datastream> <name> <pkg or tests>`, the last saying where its `smoke.sh` runs from |
| `admin` | the admin file that lets `pkgadd` and `pkgrm` run without questions ([`docs/porting.md`](../../docs/porting.md) §7) |
| `guest.sh` | the script below |
| `MANIFEST.sum` | `sum -r` checksum and size of every file above, for the copy check |

It prints one `staged <datastream> (<md5>) + <name>/tests` line per package (`, no smoke test`
when the package has none) and `stage: <directory> (<n> files)`. A package not built yet stops it
with `[FAIL] <path> not built`.

It uses GNU `stat`, `md5sum` and `sum -r`, and `python3` for a `mkfixture.py`: Linux as written.

## guest.sh, on the machine

Copy the stage directory to the machine's `/tmp/pks`, then, as root:

```sh
sh /tmp/pks/guest.sh /tmp/pks
```

It is written for the machine's 1992 Bourne shell. In order:

1. prints `== guest: ` and the machine's `uname -a`;
2. checks every file against `MANIFEST.sum`: `RES push all files match MANIFEST.sum`, or a
   `PUSH-MISMATCH <file> host=… guest=…` line for each file that differs;
3. picks the `pkgadd` to use, `/usr/apkg/bin/pkgadd` when the package manager is installed, else
   the stock one: `RES pkgadd is <path>`;
4. for each package in `PKGLIST`:
   - `pkgadd` with the admin file: `RES pkgadd <PKG> rc=<n>`, then the `PKGINST`, `VERSION` and
     `STATUS` lines of `pkginfo -l`;
   - `pkgchk`: `RES pkgchk <PKG> rc=<n>`, and `RES files <PKG> <n>`, the files the contents
     database lists for it;
   - its `tests/smoke.sh`: `RES smoke-rc <PKG> <n>` and the script's own `RES` lines, ending in
     `RES smoke PASS` or `RES smoke FAIL <n>`. An older script's `ok`/`FAIL`/`SKIP` lines are
     counted instead. A package without a smoke test prints `RES smoke <PKG> none`;
   - stock `pkgrm` with the admin file: `RES pkgrm <PKG> rc=<n>`, then `RES after-rm <PKG> gone`
     (or `still installed`) and `RES after-rm <PKG> contents-lines <n>`, the lines the contents
     database still has for it, each printed;
5. writes `out.tar` with the logs it kept in `/tmp/pks`: `add.<PKG>`, `chk.<PKG>`, `smoke.<PKG>`,
   `rm.<PKG>`, and any `tests/out.tar` a smoke test left;
6. prints `RES guest done`.

A package passed when `pkgadd`, `pkgchk` and `pkgrm` end in `rc=0`, the smoke test prints
`RES smoke PASS`, and after the removal it is `gone` with `contents-lines 0`.

Remove `/tmp/pks` on the machine before copying a new stage: a second recursive copy lands in a
subdirectory, and `guest.sh` would test the old package again.
