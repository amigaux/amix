# build/pkg/tests

`test-pkgmeta` is the host test of `pkgmeta` and `check-packages`;
`test-pkgbuild` is the host test of the driver and `layout.sh`;
`test-deplibs` is the host test of `common/deplibs.sh`, a recipe's link
directory of a `BUILD_DEPENDS` package's staged shared libraries: with the
host's compiler, a consumer linked through it records the library as
`NEEDED`, one that takes the static archive instead is refused by the gate,
and a tree with no shared library refuses the call;
`test-compat` is the host test of `compatmeta` and of the shared sources of
missing libc calls in `common/compat/` (`COMPAT`): the directory is sound,
every member compiles with the host's compiler and passes its own test there
(`common/compat/tests/<call>.c`, with `compat-host/` standing in for what only
Amix has), the recipe `compat-test` lists every call, and one refusal per
check;
`test-gatemsg` is the host test of what the payload gates say when they
refuse: the LLPRINTF gate names `build.sh`, and the roll's last line names
the gates that failed;
`test-s5mark` is the host test of `pkgroll.sh`'s GATE 3, the s5 rule and
the UFS mark (`APKG_FSTYPE=ufs`); `test-conffile` the host test of its
`CONFFILES` step, with stand-ins for userland/pkgtools' class action
scripts; `test-dsnorm` the host test of `common/dsnorm.py`, the spool and
datastream normalising of the reproducible roll, on datastreams it makes
itself; `test-classes` the host test of the roll's class gates (every class
in pkginfo's CLASSES, a PSTAMP, a module's device nodes in its module's
class, C3-5 v18); `test-arnorm` the host test of `common/arnorm.py`, which
gives a payload's static libraries the member headers `ar D` writes;
`test-dlmsrc` the host test of `common/dlm-src.sh`'s inputs (the period
toolchain from `AMIX_CROSS_ENV`, the port from `AMIX_PORT_REPO`, a pinned
port commit fetched by hash, a pinned amix commit a clone of one branch
lacks fetched from its origin or `AMIX_URL` into `AMIX_FETCH_REPO`, or
refused with the command that gets it), with stand-ins for the checkout and
the toolchain; `test-amixpins` the host test of `check-amix-pins` (a pin on
another branch a note, one in no branch of origin a failure); `test-fetch` the host test of `common/fetch.sh` (a source from
`AMIX_DISTFILES` when it is the pinned bytes, else from the URL);
`test-kfsmod` the host test of the kernel-space helpers' period toolchain
(`AMIX_CROSS_ENV`, never the checkout's siblings); `test-kmroot` the host
test of `common/kmodpkg.sh`'s `KM_ROOT`, the base of a module recipe's input
paths, its `@PKG@` (the line's instance in the prototype and `KM_FILES`) and
a recipe's `depend` file; `test-pkgtoolshost` the host test of
`common/pkgtools-host.sh` (host pkgtools built for another directory, such
as the build container's `/src`, are built again where they are);
`test-handin` the host test of `handin`, the store of the objects make dist
does not build (put, get and check against stand-in pins; a missing object
names the directory that hands it in; a damaged store is refused);
`test-kdrv` the host test of `common/kdrv.sh`;
`test-manpages` the host test of userland/packages/tools/manpages.sh's
`amix_man_whatis` (pages and aliases listed, `whatis.d` and `replaces.d`
skipped); `test-ramdisks` the host test of `check-ramdisks` (a module pin
moved without new installer RAM disks fails, naming both sums; a netinstall
image's /install stage that is not the tree's fails, naming the first
difference; images named in `ramdisks-other-line` print both NOT CHECKED
instead, and a bad entry fails; the images' readers are media's, and they and
git are replaced by stand-ins here).
Run them with
`make -C build test` from the top of the repository. They need Python 3,
`/bin/sh`, git, make, tar and a C compiler.

`test-pkgbuild` copies the driver into a throwaway amix tree and builds small
packages against a stub harness that records the environment it is given.
That covers both harness layouts, the three styles, sources from a tarball,
from `src/` and from `SRCPKG`, `INSTALL_SCRIPTS` (the scripts beside pkginfo
in the roll directory), argument hooks that fail (`configure_args`,
`make_args`), and one refusal per check.

The fixtures are the reference the framework has to match:

- `recipes/{diffutils,bzip2,coreutils}/package.sh`: the three recipes'
  `package.sh` files as they are in amix-packages at `d53600f`, unchanged.
- `expect/<name>.pkginfo`: the pkginfo amix-packages' interim driver
  (`recipes/common/pkgbuild.sh`) wrote for each of them (`pkgwork/pkginfo` of
  the builds at `d53600f`; the same bytes as the pkginfo inside each rolled
  package).
- `expect/catalog`: what amix-packagemanager's `tools/repo/gen-catalog.py`
  wrote over the three rolled packages, with that repository's `names.conf`,
  `cats.conf`, `deps.conf` and `descs.conf`. The md5 and size fields are of
  those packages; the test passes them to `pkgmeta catalog` and compares the
  whole line.

The harness selftests (`run-selftests`, `make -C build selftests`) prove the
gates of `build/pkg/common` can fail: `gate060-selftest.sh` (the 68060
gate), `gate-gcc14-selftest.sh` (the gcc14 gates and the toolchain pin) and
`compat-selftest.sh` (`COMPAT` through the real driver and compiler: the
symbols file against the pinned toolchain, every member strict and PIC, the
headers from C and from C++ (`common/compat/tests/include.c`), the tests that
need no kernel run as m68k code with Amix's `libc.a` under `qemu-m68k` where
the host has it (`compat-qemu/harness.c` is their start-up and system calls),
a recipe that lists two, and what must be refused),
`onever-selftest.sh` (the one-version guard, against the kernel-space
catalog of record in an amix-packages checkout, `AMIX_KSPACE_REPO`; without
one it exits 77, a SKIP), and `repro-selftest.sh` (the reproducible roll:
one gcc14 recipe, with a conffile and a postinstall and a preremove of its
own at mode 0755 in one copy and 0644 in the other, built and rolled from two
copies of `build/` at different paths, seconds apart, under other umasks and
on another filesystem, must give byte-identical `.pkg` files, which the
heirloom reader unpacks, scripts and all; another
`SOURCE_DATE_EPOCH` must give other bytes). They need both cross toolchains and the host
pkgtools, which `run-selftests` builds when missing or built for another
directory; CI runs them in the build container. Their temporary files go in
one directory under `TMPDIR` that `run-selftests` removes on exit
(`REPRO_KEEP` keeps it).

`box/compat-test` is a package of its own, never published: every COMPAT
call's test as an Amix program, and `compat-test`, which runs them all on the
machine. Some calls differ only there (the page size, what `inet_addr`
accepts), so install and run it after a change to `common/compat`:

```sh
sh build/pkg/pkgbuild.sh build/pkg/tests/box/compat-test   # out/pkg/pkg/cpttest-1-1.pkg
```

When one of the three recipes changes in amix-packages, copy its
`package.sh` and its new references here in the same commit.
