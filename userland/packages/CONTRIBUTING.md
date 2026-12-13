# Contributing to userland/packages

This directory turns upstream GNU/BSD sources into SVR4 `.pkg` datastreams for Amiga UNIX (Amix).
The technical guide every recipe inherits is [`docs/porting.md`](docs/porting.md); read its §0 before
porting anything. A new package, step by step: [`docs/first-package.md`](docs/first-package.md). What it takes to build at all (the toolchains, the sysroot, the host pkgtools) is
in [`build/pkg/README.md`](../../build/pkg/README.md).

## Layout

- **One directory per package**, `<name>/`, named for its catalog name. The full shape and every
  `package.sh` key are in [`build/pkg/README.md`](../../build/pkg/README.md#the-package-directory):
  - `package.sh`: the metadata, `KEY=value` assignments only — name, instance, version and
    revision, summary, category, set, licence, the source URL and its sha256, the build style;
  - `build.sh`: the build hooks (configure arguments, configure seeds, asserts, staging); required,
    as it holds the `stage` hook;
  - `src/`: our own source, when there is no upstream tarball;
  - `prototype`: the SVR4 payload, written by hand, with an `i pkginfo` line (the pkginfo file it
    names is generated from `package.sh`);
  - `postinstall`, `preremove` (and `preinstall`, `postremove`): install scripts of the package's own, for what a prototype line cannot say; each is named in `package.sh`'s `INSTALL_SCRIPTS` and on an `i <name>` line of the prototype (see build/pkg/README.md);
  - `patches/*.patch`: unified diffs applied in name order, each with its reason in its header;
  - `files/`: files of our own that the `stage` hook copies, such as an init script, or a licence
    text the build cannot write (rule 2);
  - `tests/smoke.sh`: the on-box acceptance check;
  - `README.md`: what the port needed, and why.
- **The shared harness** (the build environment, the fetcher, the gates, the roll, `amix-cpp`,
  the libc calls `COMPAT` takes) is in `build/pkg/common/`, and the driver is
  `build/pkg/pkgbuild.sh`. Both belong to the build framework; a change there is a change to
  `build/`, not to a package.
- **The generated files**, `INDEX.md` and the catalog fragments in `conf/`, are made from every
  `package.sh`. The maintainers regenerate them when they merge a pull request, so a pull request
  from outside leaves them alone: they are the one thing that conflicts between open pull
  requests. The two commands are under
  [The generated files](#the-generated-files-for-maintainers-and-to-check-locally).
- **Everything a build produces** goes under the ignored `out/`: `out/build/userland/` for
  `make recipes/<name>`, `out/pkg/` for `build/pkg/pkgbuild.sh` run by hand. Work trees, fetched
  source tarballs, `.pkg` datastreams, staging roots and logs. Git tracks recipes, tools and docs
  only.

## Rules every recipe follows

1. **Never vendor upstream source.** Fetch at build time from one URL, check it against one
   sha256, and verify the digest *before* extracting (`build/pkg/common/fetch.sh`).
2. **Every package ships its upstream licence text** under `<prefix>/doc/<tool>/`, listed in the
   `prototype`, and names its licence as an SPDX identifier or expression in `package.sh`
   (`LICENSE`). When upstream ships no licence file, set `LICENSE_TEXT=spdx` and `COPYRIGHT`
   (upstream's copyright line from the source headers or the README), and the build writes the
   text; for a licence it has no text for, write `files/LICENSE` yourself. The steps are in
   [`docs/first-package.md` §10](docs/first-package.md#10-licence).
3. **Nothing SVR4-derived is committed here.** That covers stock Amix headers, libraries, objects
   and binaries. The toolchain's sysroot provides them at build time.
4. **The gates must pass.** Among them: no implicit declarations, the m68k SVR4 ELF check, every
   undefined symbol resolved by a library the binary loads, the no-imported-assembly check, the
   68060 **D4** gate (no 64-bit multiply/divide, `movep`, `cmp2`, `chk2` or `cas2` in any file,
   archive or rolled datastream), the FPU and 64-bit `printf` gates, and the prototype equal to the
   staged payload. Every message and what to change is in
   [`build/pkg/README.md`](../../build/pkg/README.md#gates-what-fails-a-build-and-what-to-change);
   `build/pkg/tests/` holds the gates' self-tests.
5. **Scripts that run on the box are pre-POSIX Bourne shell** (`docs/porting.md` §3.6). Install
   scripts are named in `INSTALL_SCRIPTS` (`dropbear` and `libsockfix` ship them); use one only
   for what a prototype line cannot say.
6. **`PKG` names are at most 9 characters** and `ARCH=Amiga`. Stock `pkgadd` silently drops a
   longer name. When the catalog name differs from the instance (`tar` for `gtar`,
   `amix-benchmark` for `amixbench`), `pkgmeta fragments` writes the `names.conf` line.
7. **Prefix:** new packages install under `/opt/amix` ([`docs/coexistence.md`](docs/coexistence.md)).
   `/usr/local` is left to the box's user. The two oldest packages (`acompat`, `patch`) predate
   this and still use `/usr/local`.
8. **One version, one set of bytes.** A changed package takes a new `PKGREV`; a version that has
   been rolled into a catalog is never rolled again with other bytes. The build epoch is
   `package.sh`'s `SOURCE_EPOCH`, else the time of the package directory's last commit, so any
   commit there (a README, a prototype comment) moves it. Before changing anything in a published
   package's directory without bumping `PKGREV`, make sure its `package.sh` sets `SOURCE_EPOCH`; if
   it does not, add it in the same commit as a literal number: the time of the commit that set the
   version, which
   `git log -1 --format=%ct -E -G '^(VERSION|PKGREV)=' -- <dir>/package.sh` prints (and
   `make -C build check-packages` names); a rebuild's md5 must match the published package. A
   `SOURCE_EPOCH=$(git log …)` line pins nothing: it is evaluated on every build and follows every
   new commit ([`docs/first-package.md`](docs/first-package.md#11-the-epoch-the-first-build-is-a-draft)).

## Format, catalog and publishing

The `.pkg` datastream format, the catalog format and the provenance sets are defined by
[`userland/pkgtools`](../pkgtools/) (its `NOTES.md` is the authority). This directory's userland
names its set (`SET`: `extra` for added userland, `base` for what every install carries) and its
category in `package.sh`; both are catalog fields, not directories. A release's repository has one
flat `pkgs/` directory: `http://pkg.amigaux.org/1.1/pkgs/` for 1.1.

Publishing to `http://pkg.amigaux.org/1.1` is a manual step done by the maintainer with pkgtools'
`tools/repo/publish.sh`. The host and docroot are set in `PUBLISH_DEST` at publish time and are not
recorded here. Pull requests never publish anything. A rebuilt package gets a new package revision
(`-2`, `-3`, …) so that `apkg upgrade` sees it.

## Pull-request checklist

A pull request for a package touches only that package's directory:

- [ ] `userland/packages/<name>/`: `package.sh`, `build.sh`, `prototype`, `patches/`, `tests/`,
      `README.md`, and nothing else in the tree. Not `INDEX.md`, `conf/` or `NOTICE` either: the
      maintainers change those when they merge ([below](#what-the-maintainers-do-when-they-merge)).
      A change to `build/pkg` or another directory is a pull request of its own.
- [ ] `package.sh` names the licence in `LICENSE`, and the package ships the licence text:
      upstream's, or when upstream has none `LICENSE_TEXT=spdx` with `COPYRIGHT`, or
      `files/LICENSE` (rule 2).
- [ ] A changed published package has a new `PKGREV`, or a literal `SOURCE_EPOCH` (rule 8). A new
      package sets no `SOURCE_EPOCH`: its first builds are drafts until it is committed, and
      `no epoch` from `make userland` asks for a commit, not a `SOURCE_EPOCH` line
      ([`docs/first-package.md`](docs/first-package.md#11-the-epoch-the-first-build-is-a-draft)).
- [ ] `python3 -I build/pkg/pkgmeta check userland/packages/<name>` and `make -C build test` pass on
      your machine (a new revision of a published package: see
      [CI on a pull request](#ci-on-a-pull-request)). `make -C build check-packages` passes only with
      the generated files regenerated; to run it anyway, see
      [The generated files](#the-generated-files-for-maintainers-and-to-check-locally).
- [ ] `make recipes/<name> SYSTEM=…` builds the package with every gate passing.
- [ ] `tests/smoke.sh` is required in every new package, also in a first pull request; only
      running it on an Amix system is optional there, as the maintainers run it when they merge.
      A five-line example is in [`docs/first-package.md` §9](docs/first-package.md#9-man-pages-the-smoke-test-and-the-readme).
- [ ] The README has a **Test result** section. It is required, and one line is enough, for
      example: "Built with `make recipes/foo`; not run on an Amix system yet."
- [ ] The pull request comes from a branch of your fork, not from its `master`
      ([the git steps](#the-git-steps-from-a-fork)).

### What the maintainers do when they merge

- regenerate `INDEX.md` and `conf/` with the two commands below, and commit them;
- for a new revision of a published package, add the old one's line to `release/carried-*`;
- add the package's licence to [`NOTICE`](NOTICE);
- upload the copy of a new source (`URL` and `SHA256`) to `amigaux/amix-distfiles`, which the CI
  job "source copies of changed pins" checks;
- build the package and run it on an Amix system.

### CI on a pull request

- **A first-time contributor's CI runs wait for a maintainer's approval** on GitHub. Until a
  maintainer approves them, the checks show as waiting for approval; that is normal.
- **CI does not build packages.** Its jobs are "privacy check (public classes)", "source copies
  of changed pins", "host tests" and "kit build (container)"
  ([`docs/ci.md`](../../docs/ci.md)). Building the package is yours to do.
- **"host tests" is red until the merge** on a pull request that adds a package or changes a
  `package.sh`. Its last step, "userland packages check (packages, base/pkg)", runs
  `make -C build check-packages`, which fails because `INDEX.md` and `conf/` are not regenerated
  in the pull request. That is expected and nothing for you to fix when its last message says that
  `INDEX.md` or `conf/` is out of date: they are checked last, so everything before them passed.
  Any other message is about your change.
- **A new revision of a published package also fails `make -C build test`**, on your machine and in
  the step "build/pkg host tests", with `[FAIL] carried: …`. The published revision needs a line in
  `release/carried-*`, which a maintainer adds at the merge. The job stops at that step, so run
  `make -C build check-packages` yourself: it should get as far as the same message.
- **"privacy check (public classes)" refuses private network addresses** (10.x, 172.16–31.x,
  192.168.x) in any line a commit adds. Use 192.0.2.x or 127.0.0.1 in tests and examples. Run it
  before you push: `tools/privacy-check --range upstream/master..HEAD`. A later commit that takes
  the line out does not help: amend the commit that added it.
- **"source copies of changed pins" is red for a new source** until a maintainer uploads its copy.
- CI is not yet required for a merge.

### The generated files: for maintainers, and to check locally

From the top of amix (the base package's recipe in `userland/base/pkg` is part of both):

```sh
python3 -I build/pkg/pkgmeta index userland/packages userland/base/pkg -o userland/packages/INDEX.md
python3 -I build/pkg/pkgmeta fragments userland/packages userland/base/pkg -o userland/packages/conf
```

On a tree where nothing changed they change nothing. To run `make -C build check-packages` on your
own pull request, run them, then the check, then put the files back before you commit:

```sh
make -C build check-packages
git checkout -- userland/packages/INDEX.md userland/packages/conf
```

### The git steps, from a fork

If you are new to git, these are the steps from start to finish. Do each piece of work on a branch
of its own, and keep your fork's `master` a copy of ours. A pull request opened from your `master`
is closed by GitHub when that branch is synced or reset to ours with "Discard commits": the branch
then holds no commits of yours, and GitHub no longer shows them. And pull requests are merged
without squashing, so a `master` that carries merges of your own drifts apart from ours.

1. Fork `amigaux/amix` on GitHub and clone your fork. Clone it in full, with no `--depth`: the build
   takes its dates from the history
   ([`docs/BUILDING.md`](../../docs/BUILDING.md#what-you-need)). Then add ours as a second remote:

   ```sh
   git clone https://github.com/<you>/amix.git
   cd amix
   git remote add upstream https://github.com/amigaux/amix.git
   ```

2. Keep your fork's `master` a mirror of ours: never commit to it, and never merge your work into
   it. To bring it up to date:

   ```sh
   git fetch upstream
   git checkout master
   git merge --ff-only upstream/master
   git push origin master
   ```

   GitHub's "Sync fork" button does the same for the fork on GitHub, but not for your clone. If
   `git merge --ff-only` refuses, your `master` holds commits of its own: see the end of this
   section.

3. Start one branch per piece of work, cut from the updated `master`, and name it for the work:

   ```sh
   git checkout -b add-nano master
   ```

4. Commit on the branch (the message: [Commit messages](#commit-messages)) and push the branch to
   your fork:

   ```sh
   git add userland/packages/nano
   git commit
   git push -u origin add-nano
   ```

   Then open the pull request on GitHub, from that branch against our `master`.

5. If the review asks for changes, make more commits on the same branch and push again
   (`git push`): the pull request updates by itself. No force push is needed. If our `master` has
   moved and the pull request shows a conflict, merge ours into your branch:

   ```sh
   git checkout add-nano
   git fetch upstream
   git merge upstream/master
   ```

   Git stops at each conflict and names the files. Edit them, then `git add <file>`, `git commit`
   and `git push`.

6. After we merge it, update your `master` as in step 2 (your commits arrive that way), and delete
   the branch:

   ```sh
   git branch -d add-nano
   git push origin --delete add-nano
   ```

If you did commit on `master`, or a pull request from it was closed that way, the commits are
usually still in your clone: find the last one of yours with `git reflog`, put it on a new branch,
set your `master` back to ours, and open a new pull request from the branch:

```sh
git reflog
git branch add-nano <hash>
git fetch upstream
git checkout master
git reset --hard upstream/master
git push -u origin add-nano
```

## Commit messages

Use an imperative subject of at most 72 characters that says what changed. The body is optional
and short: why, plus the hashes, checksums or measured numbers a reader cannot get from the diff.
Put analysis in the recipe's README or in `docs/porting.md`, not in the commit message.
