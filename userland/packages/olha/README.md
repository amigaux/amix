# olha 0.4.4 for AMIX

`olha` is an LHA archiver and extractor. This AMIX port installs the
upstream Unix command-line program as `/opt/amix/bin/olha`, with `lha`
as a second name for it. It creates, lists, tests, updates, deletes and
extracts LHA archives (`.lha`, `.lzh`) on AMIX.

Maintainer: SonnyJim.

## Version and source

Upstream: https://codeberg.org/MastaTabs/olha

Version: 0.4.4.

Pinned source commit: `bb13fd2c0659a5ec4ce18932ffbf8c27f387dc4d`
(2026-07-13). Upstream has no `v0.4.4` tag: the pin is its master
branch five commits after the commit that released 0.4.4 (`4f97051`),
which keeps the released program and adds upstream's later fixes.
`olha --version` prints `olha 0.4.4`.

Source archive:

`https://codeberg.org/MastaTabs/olha/archive/bb13fd2c0659a5ec4ce18932ffbf8c27f387dc4d.tar.gz`

Source archive SHA256:

`7f3404e03effa739062bd19ff7c1eb994b9a6d7456f8442fc708ab00d4f6cf42`

The source is fetched from the pinned archive and verified against its
SHA256 before it is unpacked. Upstream source is not vendored in this
repository.

## Patches

Applied in order to `src/` of the pinned source; each modified file
carries a dated note at its top.

- `0001-amix-port-correctness.patch`: the uncompressed fallback writes
  through a new temporary stream instead of truncating with
  `ftruncate()`, which AMIX's `<unistd.h>` does not declare; a member
  copy checks its seek; a deletion stops when a member cannot be
  copied, so a partial archive never replaces the original.
- `0002-lzs-lz5-larc-formats.patch`: reads LArc's `-lzs-`, `-lz5-` and
  `-lz4-` (stored) as LArc and LHarc wrote them; olha's own decoders
  followed neither format. Writing `-lzs-` and `-lz5-` is refused.
- `0003-short-temporary-name.patch`: `a` and `d` write the new archive
  under a 12-byte name beside it (`olha<5 digits><letter>.t`, created
  exclusively) and rename it over the archive only when every write
  succeeded. Upstream's `<archive>.tmp.<pid>` is the archive itself
  on s5 once the archive's name has 14 bytes or more, so the archive
  was emptied.
- `0004-extract-name-clash.patch`: on extraction, each part of a
  member's path is cut to the directory's `pathconf(_PC_NAME_MAX)`;
  a member that would land on the file an earlier member was written
  to is refused with both names, and olha exits 1. A cut name is
  shown as `name (as cut-name)`.

## Methods

| method | read | write | checked against |
|---|---|---|---|
| `-lh0-` | yes | yes | lhasa, 7-Zip |
| `-lh1-` | yes | yes | lhasa; Amiga LhA 1.22 archive |
| `-lh2-`, `-lh3-` | yes | yes | reading: UNLHA32 archives; writing: olha's own decoder only |
| `-lh4-` | yes | yes | lhasa, 7-Zip; Amiga LhA 1.22 archive |
| `-lh5-` (default) | yes | yes | lhasa, 7-Zip; Amiga LhA 1.22 archive |
| `-lh6-` | yes | yes | lhasa, 7-Zip; Amiga LhA 2.12 archive |
| `-lh7-` | yes | yes | lhasa, 7-Zip; LHa for UNIX archive |
| `-lzs-`, `-lz5-` | yes | refused | LArc 3.33, LHarc 3.13a and generated archives |
| `-lz4-` | yes | no | LArc 3.33 archive |

No other program at hand reads `-lh2-` or `-lh3-` (lhasa 0.5.0 and
7-Zip have no decoder for them), so olha's output in those methods is
checked only by reading it back with olha. Archives in other formats
(PMarc `-pm?-`, `-lhx-`, OS-9 headers, self-extracting executables)
are not read.

## Names on s5

An s5 filesystem keeps the first 14 bytes of each name. The test
archive's long member names show what happens:

- `x` writes `LongProgramName` as `LongProgramNam` and says so;
- `LongProgramName.info` would be the same file, so it is refused with
  both names and the exit status is 1; nothing is overwritten;
- an archive of such names extracts whole on a UFS filesystem.

Our tar packages cut long names on s5 without a word; olha refuses
instead, since overwriting one member with another loses data.

## Build notes

- Build the Unix command-line target only. The AmigaOS Hunk executable
  and SFX stub are not built.
- The package has one variant; it does not provide a shared-library
  variant.
- GCC 14 uses its default `gnu17` language mode. The recipe does not
  force strict C99 or ANSI mode, which would hide normal POSIX
  declarations.
- Compilation uses `-Wall -Wextra -Werror`.
- The package uses the AMIX GCC 14 cross-toolchain and its normal
  alignment flags. No imported `.s` or `.S` assembly sources are
  present in the pinned checkout.
- No `COMPAT` implementations are required.

## Linkage and installed files

The executable has no external library or runtime package dependencies.

The package installs:

- `/opt/amix/bin/olha` — main executable.
- `/opt/amix/bin/lha` — absolute symbolic link to `olha`.
- `/opt/amix/man/1/olha` — main manual page.
- `/opt/amix/man/1/lha` — manual-page alias containing an absolute
  `.so` redirect to the `olha(1)` page.
- `/opt/amix/man/whatis.d/olha` — entries for both command names.
- `/opt/amix/doc/olha/LICENSE` — upstream licence text.
- `/opt/amix/doc/olha/README.md` — upstream README.

`lha` takes olha's syntax, not that of other `lha` programs: `lha x`
works, `lha -x` and `lha xw=dir` do not. The upstream licence is
GPL-2.0-or-later. The package metadata declares that licence and ships
its text with the installed documentation.

## Known limitations

Archive positions use `long` and standard `fseek()`. On 32-bit AMIX
this limits seekable archive positions to the signed 32-bit range.
Large-file support is not claimed.

## Tests

`tests/smoke.sh` runs on the box after the package is installed. It
checks the installed commands, man-page alias and `whatis` lines, then:

- every method olha writes on the GPL text and the olha executable, so
  members are encoded and not stored: `l`, `t`, `x` and a byte
  comparison;
- thirteen archives made by other programs (`tests/refs`, see its
  README) and upstream's own Amiga release archive, each tested and
  extracted, the contents checked by `sum`;
- `c` and `a` with `-lzs` and `-lz5` refused, with no archive written
  and an existing one unchanged;
- `a` and `d` on `project-backup.lha`, with no temporary file left;
- paths, flat extraction and replacing a member;
- the long-name archive: refused clashes on s5, all four files on UFS.

Set `OLHA_TMPDIR` to run it in another directory, such as an s5 mount.

Results for `olha-0.4.4-1.pkg`:

- Two builds of one commit in the dist container are byte-identical;
  every build gate passes.
- Amiberry, the 1.1 base images (UFS root) with an empty s5 disk on
  SCSI unit 5, installed with `apkg install olha` from a local
  repository; `pkgchk` passes and `apkg remove olha` leaves no file
  and the same contents file on both lines.
- 68030 kernel (68030-261115-78): 39 passed, 1 skipped on UFS (the
  s5-only checks); 40 passed on the s5 disk.
- 68060 kernel (68060-261120-68): 39 passed, 1 skipped on UFS, in two
  rows. The s5 checks did not run: this kernel's `mount -F s5`
  refuses the s5 disk, also one `mkfs -F s5` made on the box itself.
- On the host, under an s5 name simulator, the 14-byte archive name
  and the long-name clash behave as on the 68030 box.
