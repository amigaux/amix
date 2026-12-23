#!/bin/sh
# dist.sh: the steps of make dist.
#
# MIT licence, see LICENSE at the top of the repository.
#
#     make dist SYSTEM=<amix-system checkout>     (the top Makefile, or make -C build)
#     sh build/dist.sh <step>...
#
# Steps, in make dist's order, provider before consumer:
#
#   kit          kernel/dlm's ABI kits, k30 and k46, with the port at
#                kernel/port/port.pin: out/kit/{k30,k46,kit.digests}
#   kernel-k30   the 68030 cut of record (kernel/k30/cuts/CURRENT), by k30's
#                hook kernel/k30/cuts/build.sh, into kernel/k30/build/cuts/<id>/
#                (where kern30m reads it); its sums in out/kernels/k30.list
#   kernel-k46   the 68040/68060 cut of record (kernel/port/cuts/CURRENT), by
#                the port's hook kernel/port/cuts/build.sh, into
#                kernel/port/build/cuts/<id>/ (where kern46m reads it); its sums
#                in out/kernels/k46.list
#   modules      kernel/modules/*/module on both lines: out/modules/<line>/<name>
#                (the module directories that hold files git tracks)
#   drivers      every driver module on both lines, on the kit:
#                kernel/drivers/{a4091,z3660scsi,z3660eth,xsurf,zz9knet}/module
#                and the forks at their pins (cdfs, gayle-ide, paula, va2000,
#                z3660rtg):
#                out/modules/<line>/<name>
#   kspace       the kernel-space packages: each kernel/<dir>/pkg/build.sh,
#                provider before consumer (dlm, k30, port, the modules, the
#                drivers: the directories that hold files git tracks), into
#                out/kspace/pkgs, one version per name; a directory without
#                one yet is named, and the step exits 3. With
#                HANDIN_STORE=<dir>, the objects make dist does not build
#                come from that store first (build/pkg/handin)
#   userland     every package.sh of userland/packages and userland/base/pkg,
#                each after the packages its BUILD_DEPENDS names:
#                out/userland/pkgs/*.pkg, one version per name
#   apkg         APKG and APKGENG, by pkgtools' make dist: out/apkg/*.pkg
#   catalogs     both catalogs, by pkgtools' gen-catalog.py over
#                out/{kspace,userland}/pkgs with their conf layers:
#                out/{kspace,userland}/{catalog,catalog.md5}
#   release      the 1.1 repository tree, by pkgtools' assemble-release.py
#                over out/{userland,kspace,apkg}, the stock packages and the
#                published tree (RELEASE_PREVIOUS=<dir>, if any), checked by
#                tools/release-check with ROM_MANIFEST=<file> and
#                PRIVACY_PATTERNS=<file>: out/release/1.1/. The stock packages
#                are what stock-1.1.lock names, from STOCK=<dir>, else fetched
#                into out/cache from the release assets system/stock-1.1.assets
#                names (STOCK_URL=<base> names others); the sha256 decides.
#                RELEASE_PUBLIC=1 runs without the two files, on the content
#                check's public tests. Then pkgtools' older-apkg-check.sh: the
#                apkg of every earlier release of the series (its tags) must
#                read the tree, a refused row fails the step. A stock package
#                not to be had, neither file without RELEASE_PUBLIC, or no git,
#                tag or cc for the check, exits 3
#   media        CD, netinstall, floppies: media/build.sh in the media image
#                (toolchain/Containerfile.media), into out/media/; MEDIA_TEST,
#                when set, reaches media/build.sh (its label for test media).
#                It exits 3 while there is no media/build.sh or no media image.
#                With HANDIN_STORE=<dir>, the input images media/inputs/*.handin
#                pin come from that store first, as for kspace
#   lock         out/lock, every input and output (release/README.md); with
#                LOCK=<file>, refuses a build that is not that lock
#
# and `dist` (all of them: a step that exits 3 is a gap, named at the end, and
# the others still run, the lock too; one that fails stops it), `tools` (the
# build containers: the published ones toolchain/image.ref names, pulled and
# checked by toolchain/image-pull, else built here by container-build.sh,
# extract-g14.sh --check and container-media.sh; TOOLS_FROM_SOURCE=1 builds
# them here and compares them with the published ones),
# `recipes/<name>` (one userland package, after its BUILD_DEPENDS) and
# `drivers/<name>`.
#
# recipes/<name> always builds <name>. A package it depends on is built too,
# unless its last build in this output tree still holds: depstamp compares
# every input, the build tree and the package, and the line says "reused" with
# the stamp, or why not. REBUILD=1 builds them all. Built or reused, each one's
# file replaces the earlier versions of its package in out/userland/pkgs.
# `dist` and `userland` start from an empty tree and reuse nothing.
#
# VARIANT=shared (the default) or static picks the userland variant of the
# whole build: each recipe that has a prototype.shared is rolled as that
# variant (build/pkg/pkgbuild.sh), in BUILD_DEPENDS order of that variant,
# and the userland catalog takes its dependencies from the same values
# (userland/packages/conf for shared, the static fragments for static); the
# recipes without one are rolled as they are. Only the userland,
# recipes/<name> and catalogs steps see it.
#
# Every step but `tools` runs in the build container: outside it, dist.sh
# runs itself there (CONTAINER, docker or podman): in AMIX_IMAGE (the media
# step AMIX_MEDIA_IMAGE) when set, else in the image toolchain/image.ref names
# by digest (toolchain/image-pull --use pulls and checks it when it is not
# here, and tags nothing), else, without image.ref or with
# TOOLS_FROM_SOURCE=1, in amix-toolchain:dist (amix-toolchain:media),
# as the calling user, with the checkout at /src (a fixed path, for the period
# compiler, which cannot remap one), its git directory where git expects it,
# and SYSTEM read-only at /system. A step gets only its own inputs: STOCK,
# STOCK_URL, RELEASE_PREVIOUS, ROM_MANIFEST, PRIVACY_PATTERNS and RELEASE_PUBLIC
# reach the release step (the last three the media step too, with
# SOURCE_DATE_EPOCH, the media's dates), LOCK the lock step, so a name a kernel's recipe reads for itself is never set by accident.
# DIST_HOST=1 runs the steps on this host instead, for development; a release
# is built in the container. A relative path in any of these names is from the
# top of the checkout, wherever dist.sh is run.
#
# Before any step: SYSTEM (or AMIX_SYSTEM; default the amix-system checkout
# beside the main working tree) must match system/MANIFEST.sha256, and the
# checkout must not be shallow, since a package's epoch is its directory's
# last commit; `dist` also needs ROM_MANIFEST and PRIVACY_PATTERNS, or
# RELEASE_PUBLIC=1, so it does not gap at release and media after the rest. Exit 0 done, 1 failed, 2 usage, 3 a gap: an input or a step that
# is not there yet. (`make` itself reports any failure of its recipe as 2.)
set -eu

here=$(cd "$(dirname "$0")" && pwd)
top=$(dirname "$here")
out=$top/out

usage() {
	sed -n '/^# Steps,/,/^# and `dist`/p' "$0" | sed 's/^# \{0,1\}//' >&2
	exit 2
}
[ $# -gt 0 ] || usage
for s; do
	case $s in
	dist|tools|kit|kernel-k30|kernel-k46|modules|drivers|drivers/?*|kspace|userland|apkg|recipes/?*|catalogs|release|media|lock) ;;
	*) echo "[FAIL] unknown step: $s" >&2; usage ;;
	esac
done

case ${VARIANT:=shared} in
static|shared) ;;
*) echo "[FAIL] make dist: VARIANT=$VARIANT: static or shared" >&2; exit 2 ;;
esac
export VARIANT

# a relative path is from the top of the checkout, as the top Makefile is
# called there (make runs this in build/): SYSTEM=../amix-system is beside it
for v in SYSTEM AMIX_SYSTEM LOCK STOCK RELEASE_PREVIOUS ROM_MANIFEST PRIVACY_PATTERNS AMIX_DISTFILES; do
	eval "p=\${$v:-}"
	case $p in
	''|/*) ;;
	*) eval "$v=\$top/\$p"; export "${v:?}" ;;
	esac
done

# DIST_OUT=<directory>: the output tree in place of out/ (a relative path is
# from the top of the checkout), so that two builds, static and shared or a
# roll and its repeat, run at once, each in its own tree with its own cache.
# The container sees it as /src/out, so every path a build can write into
# what it makes is the default's. It needs the container (not DIST_HOST),
# and may not be, or hold, the checkout. DIST_NETWORK=<network> runs each
# step's container on it: with none, a build that would fetch (a pin its
# caches lack) fails instead.
if [ -z "${AMIX_IN_CONTAINER:-}" ] && [ -n "${DIST_OUT:-}" ]; then
	case $DIST_OUT in
	*:*) echo "[FAIL] make dist: DIST_OUT=$DIST_OUT: a path with ':' cannot be mounted" >&2; exit 2 ;;
	/*) ;;
	*) DIST_OUT=$top/$DIST_OUT ;;
	esac
	[ -z "${DIST_HOST:-}" ] || {
		echo "[FAIL] make dist: DIST_OUT needs the build container; DIST_HOST builds in out/" >&2; exit 2; }
	mkdir -p "$DIST_OUT" "$top/out"
	DIST_OUT=$(cd "$DIST_OUT" && pwd)
	case $top/ in
	"$DIST_OUT"/*) echo "[FAIL] make dist: DIST_OUT=$DIST_OUT is or holds the checkout" >&2; exit 2 ;;
	esac
	export DIST_OUT
	out=$DIST_OUT
fi

# more than one step: each its own process, so each gets only its own inputs
if [ $# -gt 1 ]; then
	for s; do
		sh "$0" "$s" || exit
	done
	exit 0
fi

# say: one line on the terminal in one write, so lines stay whole when
# something else writes there too; took <start>: the time since, for a person
say() { printf '%s\n' "$*"; }
took() {
	_tk=$(( $(date +%s) - $1 ))
	if [ "$_tk" -lt 60 ]; then echo "$_tk s"; else echo "$((_tk / 60)) min $((_tk % 60)) s"; fi
}

missing() {	# missing <step>
	echo "[MISSING] $1: not in make dist yet" >&2
	exit 3
}

# dist: every step, each its own process (set -e holds inside it, and the media
# step has its own image). A step's exit 3 is a gap: the rest still run, the
# lock last, and the gaps are named at the end, exit 3.
dist_loop() {
	gaps= _di=0
	for s in kit kernel-k30 kernel-k46 modules drivers kspace userland apkg catalogs release media lock; do
		_di=$((_di + 1)) _ds=$(date +%s)
		say "=== make dist: $s ($_di of 12)"
		rc=0
		sh "$0" "$s" || rc=$?
		case $rc in
		0) say "=== make dist: $s done in $(took "$_ds")" ;;
		3) gaps="$gaps $s" ;;
		*) echo "make dist: stopped at $s" >&2; exit "$rc" ;;
		esac
	done
	if [ -n "$gaps" ]; then
		echo "make dist: done but for:$gaps (their [MISSING] lines above); out/lock has no lines for them" >&2
		exit 3
	fi
	echo "make dist: done; out/"
}

# what make tools says last, when the images are there: the commands that use them
tools_next() {
	_tn=${SYSTEM:-../amix-system}
	echo "make tools: done; the build images are ready. Next, from the top of this checkout:"
	echo "  make dist SYSTEM=$_tn RELEASE_PUBLIC=1    the whole release (docs/BUILDING.md)"
	echo "  make recipes/<name> SYSTEM=$_tn           one package, e.g. make recipes/grep"
	echo "  tools/amix-cc hello.c -o hello            a C program of your own"
}

# --- outside the container: preconditions, then run there --------------------
if [ "${1:-}" = tools ]; then
	# docker (CONTAINER) there, answering, and yours to use, before anything
	# else: a missing docker is not a failed pull (tools/host-setup)
	sh "$top/tools/host-setup" --need container || exit 1
	img=${AMIX_IMAGE:-amix-toolchain:dist} mimg=${AMIX_MEDIA_IMAGE:-amix-toolchain:media}
	# the published images, by digest (toolchain/image.ref), unless
	# TOOLS_FROM_SOURCE=1; any failure there builds them here instead
	refs=$top/toolchain/image.ref
	if [ "${TOOLS_FROM_SOURCE:-}" = 1 ]; then
		echo "make tools: building the images from source (TOOLS_FROM_SOURCE=1)"
	elif [ ! -f "$refs" ]; then
		echo "make tools: building the images from source (no toolchain/image.ref)"
	else
		rc=0
		"$top/toolchain/image-pull" "$refs" "$img" "$mimg" || rc=$?
		case $rc in
		0)	echo "make tools: $img and $mimg are the published images (toolchain/image.ref)"
			tools_next
			exit 0 ;;
		4)	exit 1 ;;	# not the pull: this machine (its [FAIL] line above)
		esac
		echo "make tools: [WARN] the published images were not taken (above); building them from source" >&2
	fi
	sys=${SYSTEM:-${AMIX_SYSTEM:-}}
	[ -n "$sys" ] || { AMIX_TOP=$top; . "$here/pkg/layout.sh"; sys=$AMIX_SYSTEM; }
	_ts=$(date +%s)
	say "make tools: 1 of 3: the build container $img from source (about 20 minutes on 32 threads; docker shows each stage) ..."
	"$top/toolchain/container-build.sh" "$sys" "$img"
	say "make tools: 1 of 3 done in $(took "$_ts")"
	# its gcc14 against toolchain/gcc14-cross-amix.tree, as CI checks it: the
	# sysroot holds amix-system's usr, so a system pin moves that digest too
	say "make tools: 2 of 3: its gcc14 against toolchain/gcc14-cross-amix.tree ..."
	"$top/toolchain/extract-g14.sh" --check "$img"
	_ts=$(date +%s)
	say "make tools: 3 of 3: the media image $mimg ..."
	"$top/toolchain/container-media.sh" "$img" "$mimg"
	say "make tools: 3 of 3 done in $(took "$_ts")"
	# TOOLS_FROM_SOURCE=1 is also the check of the published images
	if [ "${TOOLS_FROM_SOURCE:-}" = 1 ] && [ -f "$refs" ]; then
		"$top/toolchain/image-pull" --compare "$refs" "$img" "$mimg" || {
			echo "[FAIL] make tools: the images built here are not the published ones, or those could not be pulled" >&2
			exit 1
		}
	fi
	echo "make tools: $img and $mimg built from source"
	tools_next
	exit 0
fi
# make dist without the content check's two lists and without RELEASE_PUBLIC=1
# would build for an hour and then gap at release and media: it stops before
# the first step instead, naming the command (a lone release or media step
# still gaps, as it did). A list named but not there stops it too.
dist_lists() {
	[ "$1" = dist ] || return 0
	for v in ROM_MANIFEST PRIVACY_PATTERNS; do
		eval "p=\${$v:-}"
		[ -z "$p" ] || [ -f "$p" ] || { echo "[FAIL] make dist: $v=$p is not a file" >&2; exit 1; }
	done
	[ -z "${RELEASE_PUBLIC:-}" ] || return 0
	[ -n "${ROM_MANIFEST:-}" ] && [ -n "${PRIVACY_PATTERNS:-}" ] && return 0
	echo "[FAIL] make dist: the release and media steps' content check needs the maintainers' ROM_MANIFEST=<file>" >&2
	echo "       and PRIVACY_PATTERNS=<file>, or RELEASE_PUBLIC=1 for its public tests (docs/BUILDING.md); a public rebuild:" >&2
	echo "       make dist${SYSTEM:+ SYSTEM=$SYSTEM} RELEASE_PUBLIC=1" >&2
	exit 1
}
if [ -z "${AMIX_IN_CONTAINER:-}" ]; then
	# git, and docker unless the step runs on this host (DIST_HOST), first
	need=container
	[ -z "${DIST_HOST:-}" ] || need=
	sh "$top/tools/host-setup" --need git $need || exit 1
	[ "$1" != dist ] || [ -n "${RELEASE_PUBLIC:-}" ] || [ -n "${ROM_MANIFEST:-}" ] || dist_public_hint=" RELEASE_PUBLIC=1"
	sys=${SYSTEM:-${AMIX_SYSTEM:-}}
	[ -n "$sys" ] || { AMIX_TOP=$top; . "$here/pkg/layout.sh"; sys=${AMIX_SYSTEM:-}; }
	[ -n "$sys" ] && [ -d "$sys" ] || {
		echo "[FAIL] make $1: no amix-system checkout${sys:+ at $sys} and no SYSTEM=<checkout>; from the top of this checkout:" >&2
		echo "       system/fetch-amix-system ../amix-system" >&2
		echo "       make $1 SYSTEM=../amix-system${dist_public_hint:-}" >&2
		exit 1
	}
	dist_lists "$1"
	sys=$(cd "$sys" && pwd)
	"$top/system/check-amix-system" "$sys" || exit 1
	[ "$(git -C "$top" rev-parse --is-shallow-repository 2>/dev/null)" = false ] || {
		echo "[FAIL] make dist: $top is a shallow clone, or not a git checkout; a package's epoch" >&2
		echo "       is its directory's last commit, so make dist needs the history" >&2
		exit 1
	}
	# HANDIN_STORE=<dir>: the kspace and media steps take the objects the pins
	# name under out/handin/ from that store (build/pkg/handin get, on this
	# host); one it lacks is a [MISSING] line naming the directory that hands it
	# in, and the recipe's (media/build.sh's) own gap. Without it, out/handin/
	# is as it was left
	if { [ "$1" = kspace ] || [ "$1" = media ]; } && [ -n "${HANDIN_STORE:-}" ]; then
		case $HANDIN_STORE in /*) ;; *) HANDIN_STORE=$top/$HANDIN_STORE ;; esac
		hrc=0
		python3 -I "$here/pkg/handin" --store "$HANDIN_STORE" --top "$top" --out "$out" get || hrc=$?
		case $hrc in 0|3) ;; *) echo "[FAIL] make dist: $1: the hand-in store (above)" >&2; exit 1 ;; esac
	fi
	if [ -n "${DIST_HOST:-}" ]; then
		AMIX_SYSTEM=$sys AMIX_IN_CONTAINER=host exec sh "$0" "$@"
	fi
	[ "$1" != dist ] || { dist_loop; exit 0; }
	step=$1
	gitdir=$(git -C "$top" rev-parse --path-format=absolute --git-common-dir)
	tool=${CONTAINER:-docker}
	if [ "$1" = media ]; then
		[ -f "$top/media/build.sh" ] || missing media
		name=media image=${AMIX_MEDIA_IMAGE:-} tag=amix-toolchain:media
	else
		name=dist image=${AMIX_IMAGE:-} tag=amix-toolchain:dist
	fi
	# the step's image: AMIX_IMAGE (the media step's AMIX_MEDIA_IMAGE) when
	# set; else the one toolchain/image.ref names, by digest, so each line
	# runs its own images whatever is tagged here (image-pull --use pulls and
	# checks it when it is not here, and tags nothing); the local tag only
	# without image.ref, or with TOOLS_FROM_SOURCE=1 (make tools built them)
	refs=$top/toolchain/image.ref
	if [ -n "$image" ]; then
		:
	elif [ -f "$refs" ] && [ "${TOOLS_FROM_SOURCE:-}" != 1 ]; then
		image=$(CONTAINER=$tool "$top/toolchain/image-pull" --use "$name" "$refs") || {
			echo "[FAIL] make dist: $step: the $name image toolchain/image.ref names was not taken (above)" >&2
			exit 1
		}
		echo "make dist: $step in $image (toolchain/image.ref)"
	else
		image=$tag
	fi
	if [ "$1" = media ]; then
		"$tool" image inspect "$image" > /dev/null 2>&1 || {
			echo "[MISSING] media: no image $image (make tools builds it)" >&2
			exit 3
		}
	fi
	# the calling user's uid and gid need names in the image (the host
	# pkgtools' smoke tests ask id(1); a CI runner's uid is not the image's
	# 1000): the image's passwd and group, plus the caller where absent
	ids=$out/.ids
	mkdir -p "$ids"
	"$tool" run --rm "$image" cat /etc/passwd > "$ids/passwd"
	"$tool" run --rm "$image" cat /etc/group > "$ids/group"
	awk -F: -v u="$(id -u)" '$3 == u { f = 1 } END { exit !f }' "$ids/passwd" ||
		echo "builder:x:$(id -u):$(id -g)::/tmp:/bin/sh" >> "$ids/passwd"
	awk -F: -v g="$(id -g)" '$3 == g { f = 1 } END { exit !f }' "$ids/group" ||
		echo "builder:x:$(id -g):" >> "$ids/group"
	# AMIX_DISTFILES, a local directory of distfiles, read-only at /distfiles
	set -- -w /src -v "$ids/passwd:/etc/passwd:ro" -v "$ids/group:/etc/group:ro" "$image" sh build/dist.sh "$@"
	if [ -n "${AMIX_DISTFILES:-}" ]; then
		set -- -e AMIX_DISTFILES=/distfiles -v "$(cd "$AMIX_DISTFILES" && pwd):/distfiles:ro" "$@"
	fi
	# a step's inputs from outside the checkout, read-only under /release-in:
	# STOCK and RELEASE_PREVIOUS (directories), ROM_MANIFEST and PRIVACY_PATTERNS
	# (files, never in this repository), LOCK; its settings by name
	inputs= settings=
	case $step in
	release) inputs="STOCK RELEASE_PREVIOUS ROM_MANIFEST PRIVACY_PATTERNS"; settings="STOCK_URL RELEASE_PUBLIC" ;;
	media) inputs="ROM_MANIFEST PRIVACY_PATTERNS"; settings="RELEASE_PUBLIC SOURCE_DATE_EPOCH MEDIA_TEST" ;;
	lock) inputs=LOCK ;;
	userland|catalogs) settings=VARIANT ;;
	recipes/*)
		# the image's id, as a tag may move: an input of depstamp's
		settings="VARIANT REBUILD AMIX_IMAGE_ID"
		AMIX_IMAGE_ID=$("$tool" image inspect --format '{{.Id}}' "$image" 2>/dev/null) || AMIX_IMAGE_ID=$image ;;
	esac
	for v in $inputs; do
		eval "p=\${$v:-}"
		[ -n "$p" ] || continue
		[ -e "$p" ] || { echo "[FAIL] make dist: $v=$p does not exist" >&2; exit 1; }
		p=$(cd "$(dirname "$p")" && pwd)/$(basename "$p")
		set -- -e "$v=/release-in/$v" -v "$p:/release-in/$v:ro" "$@"
	done
	for v in $settings; do
		eval "p=\${$v:-}"
		[ -z "$p" ] || set -- -e "$v=$p" "$@"
	done
	# DIST_OUT over the checkout's out/
	[ -z "${DIST_OUT:-}" ] || set -- -v "$out:/src/out" "$@"
	# DIST_NETWORK, the container's network (none: every input from the caches)
	[ -z "${DIST_NETWORK:-}" ] || set -- --network "$DIST_NETWORK" "$@"
	# the calling user's ids, so what the build writes is yours; rootless
	# podman maps them itself (with --user its container user owns nothing
	# of the mounted checkout)
	case ${tool##*/} in
	podman) who=--userns=keep-id ;;
	*) who=--user=$(id -u):$(id -g) ;;
	esac
	# label=disable: under SELinux (Fedora) a container may not read the mounted
	# checkout unless its files are relabelled; this leaves the host's labels alone
	exec "$tool" run --rm --security-opt label=disable "$who" -e HOME=/tmp -e AMIX_IN_CONTAINER=1 \
		-e AMIX_SYSTEM=/system -v "$top:/src" -v "$gitdir:$gitdir:ro" -v "$sys:/system:ro" "$@"
fi
if [ "$AMIX_IN_CONTAINER" = 1 ]; then
	git config --global --add safe.directory /src
	# the image is built from this checkout's toolchain pins, or nothing runs
	sh "$top/toolchain/check-image" || exit 1
fi

# --- the steps -------------------------------------------------------------------
# a step sees only its own inputs, on this host too (DIST_HOST)
case $1 in
dist) ;;
release) unset LOCK 2>/dev/null || : ;;
media) unset LOCK STOCK STOCK_URL RELEASE_PREVIOUS 2>/dev/null || : ;;
lock) unset STOCK STOCK_URL RELEASE_PREVIOUS ROM_MANIFEST PRIVACY_PATTERNS RELEASE_PUBLIC 2>/dev/null || : ;;
*) unset LOCK STOCK STOCK_URL RELEASE_PREVIOUS ROM_MANIFEST PRIVACY_PATTERNS RELEASE_PUBLIC 2>/dev/null || : ;;
esac
case $1 in
dist|userland|recipes/*|catalogs) ;;
*) unset VARIANT ;;
esac
AMIX_TOP=$top
. "$here/pkg/layout.sh"
: "${GCA:?dist.sh: GCA is not set (the build container sets it)}"

full_hash() {	# full_hash <pin> <commit>: git fetches a commit by its full hash only
	echo "$2" | grep -Eqx '[0-9a-f]{40}' || {
		echo "[FAIL] $1: '$2' is not a full 40-digit commit hash; git cannot fetch a short one" >&2
		exit 1
	}
}

port_at_pin() {	# the port at kernel/port/port.pin, in out/cache/port
	read -r url commit < "$top/kernel/port/port.pin"
	full_hash kernel/port/port.pin "$commit"
	p=$out/cache/port
	if [ "$(git -C "$p" rev-parse HEAD 2>/dev/null)" != "$commit" ]; then
		rm -rf "${p:?}"
		git init -q "$p"
		git -C "$p" fetch -q --depth 1 "${PORT_REPO:-$url}" "$commit"
		git -C "$p" -c advice.detachedHead=false checkout -q "$commit"
	fi
	echo "$p"
}

step_kit() {
	port=$(port_at_pin)
	say "kit: the dlm kit for k30 and k46 (kernel/dlm, make kit) ..."
	( . "$GCA/env.sh"; make -C "$top/kernel/dlm" kit GCA="$GCA" PORT="$port" )
	rm -rf "${out:?}/kit"
	mkdir -p "$out/kit"
	cp -R "$top/kernel/dlm/build/kit/k30" "$top/kernel/dlm/build/kit/k46" "$out/kit/"
	cp "$top/kernel/dlm/build/kit.digests" "$out/kit/kit.digests"
	echo "kit: out/kit"
	cat "$out/kit/kit.digests"
}

# tracked_names <dir> [<sub>]: each <name> whose <dir>/<name>[/<sub>] holds a
# file git tracks, in C order; a leftover untracked directory (a removed
# driver's gitignored build output) is not a recipe
tracked_names() {
	_tn=$(git -C "$top" ls-files -- "$1") || {
		echo "[FAIL] git ls-files $1 failed in $top" >&2; return 1; }
	printf '%s\n' "$_tn" | sed -n "s|^$1/\([^/]*\)/${2:+$2/}.*|\1|p" | LC_ALL=C sort -u
}

step_modules() {
	[ -f "$top/kernel/dlm/build/kit.digests" ] || step_kit
	mods=$(tracked_names kernel/modules module) || exit 1
	( . "$GCA/env.sh"; _mi=0 _mn=$(echo $mods | wc -w); for m in $mods; do
		_mi=$((_mi + 1)) _ms=$(date +%s)
		say "modules: $m ($_mi of $_mn) ..."
		make -C "$top/kernel/modules/$m/module" clean; make -C "$top/kernel/modules/$m/module"
		say "modules: $m done in $(took "$_ms")"; done )
	rm -rf "${out:?}/modules"
	for m in $mods; do
		for obj in "$top/kernel/modules/$m"/build/*/mod.d/*; do
			[ -f "$obj" ] || continue
			line=$(basename "$(dirname "$(dirname "$obj")")")
			mkdir -p "$out/modules/$line"
			cp "$obj" "$out/modules/$line/"
			echo "module $line $(basename "$obj") $(sha256sum < "$obj" | cut -c1-64)"
		done
	done
}

# the drivers: ours in kernel/drivers, and the forks at their pins
DRIVERS="a4091 z3660scsi z3660eth xsurf zz9knet cdfs gayle-ide paula va2000 z3660rtg"

fork_at_pin() {	# fork_at_pin <name>: the fork at kernel/drivers/<name>/<name>.pin, in out/cache/forks
	read -r url commit < "$top/kernel/drivers/$1/$1.pin"
	full_hash "kernel/drivers/$1/$1.pin" "$commit"
	f=$out/cache/forks/$1
	if [ "$(git -C "$f" rev-parse HEAD 2>/dev/null)" != "$commit" ]; then
		rm -rf "${f:?}"
		git init -q "$f"
		git -C "$f" fetch -q --depth 1 "$url" "$commit"
		git -C "$f" -c advice.detachedHead=false checkout -q "$commit"
	fi
	rm -rf "${f:?}/build"
	echo "$f"
}

build_driver() {	# build_driver <name>: its module on both lines, built against this checkout's kit
	dlm=$top/kernel/dlm
	case $1 in
	a4091|z3660scsi|z3660eth|xsurf|zz9knet)
		# a4091's module/ builds a4kt710 (the A4000T's onboard 53C710) too;
		# clean first, so no object of an earlier kit survives
		make -C "$top/kernel/drivers/$1/module" DLM="$dlm" clean
		make -C "$top/kernel/drivers/$1/module" DLM="$dlm"
		;;
	cdfs)
		f=$(fork_at_pin cdfs)
		make -C "$f/platform/amix-kernel/module" DLM="$dlm"
		;;
	gayle-ide|paula|va2000)
		f=$(fork_at_pin "$1")
		make -C "$f/module" DLM="$dlm"
		;;
	z3660rtg)
		# depend= names monsw: the real monsw module of each line (out/modules)
		f=$(fork_at_pin z3660rtg)
		for line in k30 k46; do
			make -C "$f/module" KIT="$dlm/build/kit/$line" \
				MONSWMOD="$out/modules/$line/monsw" \
				LOCALIZE_OBJCOPY="$G14/prefix/bin/m68k-elf-objcopy"
		done
		;;
	*) echo "[FAIL] drivers: no driver $1 (known: $DRIVERS)" >&2; exit 1 ;;
	esac
}

driver_objects() {	# the module objects a driver's build leaves
	case $1 in
	a4091) set -- "$top/kernel/drivers/a4091" ;;
	z3660scsi|z3660eth|xsurf|zz9knet) set -- "$top/kernel/drivers/$1" ;;
	*) set -- "$out/cache/forks/$1" ;;
	esac
	find "$1" -path '*/build/*' -path '*/mod.d/*' -type f | LC_ALL=C sort
}

step_drivers() {	# step_drivers [<name>...]
	[ -f "$top/kernel/dlm/build/kit.digests" ] || sh "$0" kit
	[ -f "$out/modules/k30/monsw" ] && [ -f "$out/modules/k46/monsw" ] || sh "$0" modules
	[ $# -gt 0 ] || set -- $DRIVERS
	_dn=$# _dn_i=0
	for d; do
		_dn_i=$((_dn_i + 1)) _dss=$(date +%s)
		say "drivers: $d ($_dn_i of $_dn) ...; log out/build/driver-$d.log"
		( . "$GCA/env.sh"; build_driver "$d" ) > "$out/build/driver-$d.log" 2>&1 || {
			tail -20 "$out/build/driver-$d.log" >&2
			echo "[FAIL] drivers: $d did not build; log out/build/driver-$d.log" >&2
			exit 1
		}
		n=0
		for obj in $(driver_objects "$d"); do
			line=$(basename "$(dirname "$(dirname "$obj")")")
			case $line in k30|k46) ;; *) continue ;; esac
			mkdir -p "$out/modules/$line"
			cp "$obj" "$out/modules/$line/"
			echo "module $line $(basename "$obj") $(sha256sum < "$obj" | cut -c1-64)"
			n=$((n + 1))
		done
		[ "$n" -gt 0 ] || { echo "[FAIL] drivers: $d built no module object" >&2; exit 1; }
		say "drivers: $d done in $(took "$_dss")"
	done
}

# step_catalogs: pkgtools' gen-catalog.py (userland/pkgtools/tools/repo),
# called as it is, over each space's packages. Its two conf layers: the
# staging root's, tools/repo's deps/names/cats/descs.conf copied into each
# pkgs/ (the stock, kernel-space and pkgtools packages, and the category
# vocabulary), and the space's own: userland/packages/conf, or kernel/conf
# for kernel space, whose names.conf gives each kernel package its catalog
# name (zeth46: z3660eth-k46). A kernel-space catalog with packages and no
# such names is refused, and so is one kernel-space row (#kpkg) whose
# package has no line there: boxes, kbootset and installng ask for the names.
step_catalogs() {
	gencat=$top/userland/pkgtools/tools/repo/gen-catalog.py
	for space in kspace userland; do
		[ -d "$out/$space/pkgs" ] || {
			echo "[FAIL] catalogs: no out/$space/pkgs; make $space first" >&2; exit 1; }
		case $space in
		userland)
			# one file a package, and no draft (pkgbuild.sh: a package
			# directory with no commit) from a recipes/<name> run
			python3 -I "$here/pkg/pkgmeta" guard "$out/userland/pkgs" >/dev/null ||
				{ echo "[FAIL] catalogs: out/userland/pkgs is not a build of record" >&2; exit 1; }
			conf=$top/userland/packages/conf
			# conf/ holds the shared variant's fragments; the static
			# variant's dependencies are its own fragments
			if [ "$VARIANT" = static ]; then
				conf=$out/build/conf-static
				rm -rf "${conf:?}"
				python3 -I "$here/pkg/pkgmeta" fragments --variant static $(userland_roots) \
					-o "$conf" >/dev/null
			fi
			;;
		kspace)
			conf=$top/kernel/conf
			if [ ! -f "$conf/names.conf" ]; then
				ls "$out/kspace/pkgs/"*.pkg >/dev/null 2>&1 && {
					echo "[FAIL] catalogs: kernel-space packages but no kernel/conf/names.conf; their" >&2
					echo "       catalog names (zeth46: z3660eth-k46) would be bare instances" >&2
					exit 1
				}
				conf=none
			fi
			;;
		esac
		for c in deps names cats descs; do
			cp "$top/userland/pkgtools/tools/repo/$c.conf" "$out/$space/pkgs/$c.conf"
		done
		python3 -I -B "$gencat" --packages-conf "$conf" -o "$out/$space" "$out/$space/pkgs"
		# every kernel-space row (#kpkg) by the name kernel/conf gives it,
		# never its bare instance: a package with no names.conf line fails
		if [ "$space" = kspace ] && [ "$conf" != none ]; then
			python3 -I -c '
import sys
named = set()
for l in open(sys.argv[1]):
    l = l.split("#", 1)[0]
    if ":" in l:
        named.add(l.split(":", 1)[0].strip())
bad = 0
for l in open(sys.argv[2]):
    f = l.split()
    if not f or f[0] != "#kpkg":
        continue
    kv = dict(x.split("=", 1) for x in f[3:] if "=" in x)
    inst = kv.get("pkginst", f[1])
    if inst not in named:
        bad = 1
        print("[FAIL] catalogs: %s: kernel-space package %s has no line in kernel/conf/names.conf,"
              " so the catalog names it by its bare instance; add `%s: <catalog name>`"
              " (zeth46: z3660eth-k46)" % (inst, kv.get("file", inst), inst), file=sys.stderr)
sys.exit(bad)
' "$conf/names.conf" "$out/kspace/catalog" || {
				rm -f "$out/kspace/catalog" "$out/kspace/catalog.md5"
				exit 1
			}
		fi
		echo "catalog $space $(cut -c1-32 "$out/$space/catalog.md5") $(grep -c '^[^#]' "$out/$space/catalog" || :) row(s)"
	done
}

# step_kernel <line> <dir>: the line's hook, <dir>/cuts/build.sh (k30's
# kernel/k30, the port's kernel/port), rebuilds the cut of record and refuses
# sums other than the record's; it prints `kernel <line> <path> <sha256>` per
# file, which the lock takes verbatim. Its exit status is passed through (3:
# an input is absent).
step_kernel() {
	mkdir -p "$out/kernels" "$out/build"
	export GCA G14 AMIX_SYSTEM
	rc=0 _ks=$(date +%s)
	say "kernel-$1: $2/cuts/build.sh ...; log out/build/kernel-$1.log (follow with tail -f)"
	sh "$top/$2/cuts/build.sh" > "$out/build/kernel-$1.log" 2>&1 || rc=$?
	grep "^kernel $1 " "$out/build/kernel-$1.log" > "$out/kernels/$1.list.new" || :
	if [ "$rc" -ne 0 ]; then
		tail -20 "$out/build/kernel-$1.log" >&2
		rm -f "$out/kernels/$1.list.new"
		echo "[FAIL] kernel-$1: $2/cuts/build.sh exited $rc; log out/build/kernel-$1.log" >&2
		exit "$rc"
	fi
	[ -s "$out/kernels/$1.list.new" ] || {
		echo "[FAIL] kernel-$1: the hook printed no kernel $1 lines" >&2; exit 1; }
	mv "$out/kernels/$1.list.new" "$out/kernels/$1.list"
	cat "$out/kernels/$1.list"
	say "kernel-$1: done in $(took "$_ks")"
}

# build_order [<name>...]: the userland recipe directories in BUILD_DEPENDS
# order (pkgmeta build-order): each after the packages it builds against, or
# with names only those and what they need; a name that is no package, or a
# cycle, is refused. Under VARIANT=shared a <dir>#static entry is the static
# build of a recipe with a prototype.shared that a static build links
# against: it is built for its tree only, and its package is kept out of the
# catalog (out/build/userland/pkg-dep)
userland_roots() {	# the userland package directories there are
	for _ur_d in "$top/userland/packages" "$top/userland/base/pkg"; do
		[ -d "$_ur_d" ] && echo "$_ur_d"
	done
	return 0
}

build_order() {
	_bo_r=$(userland_roots)
	if [ -z "$_bo_r" ]; then
		[ $# -eq 0 ] || { echo "[FAIL] userland: no userland package $1" >&2; exit 1; }
		return 0
	fi
	_bo=$(python3 -I "$here/pkg/pkgmeta" build-order --variant "$VARIANT" $_bo_r \
		$(for n; do printf ' --for %s' "$n"; done) 2>&1) || {
		echo "$_bo" | sed 's/^pkgmeta: /[FAIL] userland: /' >&2; exit 1; }
	echo "$_bo"
}

pkg_instance() {	# pkg_instance <file.pkg>: the package its datastream header names
	dd if="$1" bs=512 count=1 2>/dev/null | tr -d '\0' | LC_ALL=C sed -n '2s/ .*//p'
}

# replace_older <file name>: out/userland/pkgs keeps this file alone of its
# package, for recipes/<name> in an out/ that holds an earlier version: the
# catalogs step takes one file a package. By the package the files name, not by
# how they are called
replace_older() {
	_ro_p=$(pkg_instance "$out/userland/pkgs/$1") _ro_gone=
	[ -n "$_ro_p" ] || { echo "[FAIL] userland: $1 names no package in its header" >&2; exit 1; }
	for p in "$out/userland/pkgs/"*.pkg; do
		[ "${p##*/}" != "$1" ] && [ "$(pkg_instance "$p")" = "$_ro_p" ] || continue
		rm -f "${p:?}"
		_ro_gone="$_ro_gone ${p##*/}"
	done
	[ -z "$_ro_gone" ] || say "userland: removed from out/userland/pkgs:$_ro_gone ($1 replaces it)"
}

KEEP_FOR=	# recipes/<name>: that name, whose dependencies may be reused
depstamp() {	# depstamp check|begin|write <package dir>: of the variant roll_recipe builds
	python3 -I "$here/depstamp" "$1" --top "$top" --out "$out" --variant "${_rv:-$VARIANT}" "$2"
}

# userland_pkg <tree name>: the package that build tree's BUILD.txt names, into
# out/userland/pkgs: that file only, as out/build/userland/pkg keeps the earlier
# versions too. For recipes/<name>, whether built now or reused, it replaces
# the other files of its package there
userland_pkg() {
	mkdir -p "$out/userland/pkgs"
	_up=$(sed -n 's/^pkg .*\/\([^/]*\.pkg\) md5 .*/\1/p' "$out/build/userland/$1/BUILD.txt")
	[ -n "$_up" ] || { echo "[FAIL] userland: $1: its BUILD.txt names no package" >&2; exit 1; }
	cmp -s "$out/build/userland/pkg/$_up" "$out/userland/pkgs/$_up" 2>/dev/null ||
		cp "$out/build/userland/pkg/$_up" "$out/userland/pkgs/"
	[ -z "$KEEP_FOR" ] || replace_older "$_up"
}

roll_recipe() {	# roll_recipe <package dir>[#static] <i> <n>: a line as it starts, and as it ends
	_rv=$VARIANT _rp=$out/build/userland/pkg _rn=
	case $1 in
	*#static)
		# a static tree for static builds that link it; not for the catalog
		_rv=static _rp=$out/build/userland/pkg-dep _rn=" (static, for its static consumers; its package is not in the catalog)"
		set -- "${1%#static}" "$2" "$3" ;;
	esac
	_rr=$(basename "$1") _rs=$(date +%s)
	# the shared variant builds in <name>-shared (pkgbuild.sh)
	[ "$_rv" = static ] || [ ! -f "$1/prototype.shared" ] || _rr=$_rr-shared
	# a dependency of recipes/<name> whose last build still holds (depstamp)
	if [ -n "$KEEP_FOR" ] && [ "$KEEP_FOR" != "${1##*/}" ]; then
		if [ "${REBUILD:-0}" != 0 ]; then
			_rk="REBUILD is set"
		elif _rk=$(depstamp check "$1" 2> /dev/null); then
			say "userland: $_rr ($2 of $3) reused ($_rk)$_rn"
			[ -n "$_rn" ] || userland_pkg "$_rr"
			echo "$_rr" >> "$AMIX_DEP_TREES"
			return 0
		fi
		say "userland: $_rr is built again: ${_rk:-its stamp cannot be read}"
	fi
	depstamp begin "$1" > /dev/null 2>&1 || :
	say "userland: $_rr ($2 of $3) ...; log out/build/userland/$_rr.log$_rn"
	# a package directory with no commit builds as a draft for recipes/<name>
	# only; userland is a build of record
	_rd=1; [ -z "$KEEP_FOR" ] || _rd=
	AMIX_BUILD_ROOT=$out/build/userland AMIX_GCC14_BUILD_ROOT=$out/build/userland AMIX_NO_DRAFT=$_rd \
		VARIANT=$_rv AMIX_PKGOUT=$_rp \
		sh "$here/pkg/pkgbuild.sh" "$1" > "$out/build/userland/$_rr.log" 2>&1 || {
		tail -20 "$out/build/userland/$_rr.log" >&2
		echo "[FAIL] userland: $_rr did not build; log out/build/userland/$_rr.log" >&2
		exit 1
	}
	# a <dir>#static tree's package stays in pkg-dep, out of out/userland/pkgs
	[ -n "$_rn" ] || userland_pkg "$_rr"
	echo "$_rr" >> "$AMIX_DEP_TREES"
	if grep -qx 'draft no-commit' "$out/build/userland/$_rr/BUILD.txt"; then
		# never reused: a build after the commit is a build of record
		say "userland: $_rr is a DRAFT (its directory has no commit): commit it and build again for a build of record"
	else
		# without a stamp it is built again next time; its log says why
		_rk=$(depstamp write "$1" 2>&1) ||
			echo "depstamp: no stamp: $_rk" >> "$out/build/userland/$_rr.log"
	fi
	grep '^pkg ' "$out/build/userland/$_rr/BUILD.txt" | sed "s|$out/||"
	say "userland: $_rr done in $(took "$_rs")"
}

roll_all() {	# roll_all <package dir>[#static]...: each, in this order
	_ra_n=$# _ra_i=0
	# the trees this run built or kept: a build fails on any other (pkgbuild.sh dep_tree)
	AMIX_DEP_TREES=$out/build/userland/run-trees
	: > "$AMIX_DEP_TREES"
	export AMIX_DEP_TREES
	say "userland: $_ra_n package(s); each one's build log is out/build/userland/<name>.log; follow the newest with:"
	say "  tail -f \"\$(ls -t out/build/userland/*.log | head -1)\""
	for _ra_d; do
		_ra_i=$((_ra_i + 1))
		roll_recipe "$_ra_d" "$_ra_i" "$_ra_n"
	done
}

pkgtools_files() {	# the files of userland/pkgtools, what its builds leave not among them
	( cd "$top/userland/pkgtools" && git ls-files -co --exclude-standard | LC_ALL=C sort )
}
# pkgtools_copy <dir>: userland/pkgtools' files in a new <dir>/pkgtools. Every
# pkgtools build of make dist runs in such a copy: built in the checkout, the
# container's engine and apkg would replace the ones built there on the host,
# and name /src/..., a path the host lacks
pkgtools_copy() {
	rm -rf "${1:?}"
	mkdir -p "$1/pkgtools"
	_pc_files=$(pkgtools_files)
	( cd "$top/userland/pkgtools" && echo "$_pc_files" | tr '\n' '\0' |
		tar --null -T - -cf - ) | tar -x -C "$1/pkgtools"
}

# host_pkgtools: the host pkgmk and pkgtrans every roll uses, make dist's
# own: pkgtools' heirloom/build-host.sh run in a pkgtools_copy (build-host.sh
# reads ../research), out/build/pkgtools-host/. build-host.sh
# compiles its absolute directory into the tools (BINDIR, where pkgtrans finds
# its cpio), so tools built in the checkout on the host name a path the
# container lacks. A stamp of the copied files' digest skips a rebuild of the
# same sources, unless the tools were built for another directory (the same
# out/ in the container and on the host, DIST_HOST).
host_pkgtools() {
	_hp=$out/build/pkgtools-host
	_hp_files=$(pkgtools_files)
	_hp_sum=$(cd "$top/userland/pkgtools" && echo "$_hp_files" | while read -r f; do
		sha256sum "$f"; done | sha256sum | cut -c1-64)
	AMIX_PKGMK=$_hp/pkgtools/heirloom/build-host/bin/pkgmk AMIX_PKGTRANS=$_hp/pkgtools/heirloom/build-host/bin/pkgtrans
	export AMIX_PKGMK AMIX_PKGTRANS
	. "$top/build/pkg/common/pkgtools-host.sh"
	if [ "$(cat "$_hp/stamp" 2>/dev/null)" = "$_hp_sum" ] && [ -x "$AMIX_PKGMK" ] && [ -x "$AMIX_PKGTRANS" ]; then
		_hp_was=$(amix_pkgtools_builtfor "$AMIX_PKGMK") && return 0
		echo "host pkgtools: out/build/pkgtools-host's tools were built for $_hp_was: building them again"
	fi
	echo "--- host pkgtools: userland/pkgtools/heirloom/build-host.sh, in out/build/pkgtools-host"
	pkgtools_copy "$_hp"
	( cd "$_hp/pkgtools/heirloom" && ./build-host.sh ) > "$out/build/pkgtools-host.log" 2>&1 || {
		tail -20 "$out/build/pkgtools-host.log" >&2
		echo "[FAIL] host pkgtools did not build; log out/build/pkgtools-host.log" >&2
		exit 1
	}
	[ -x "$AMIX_PKGMK" ] && [ -x "$AMIX_PKGTRANS" ] || {
		echo "[FAIL] build-host.sh left no $AMIX_PKGMK" >&2; exit 1; }
	echo "$_hp_sum" > "$_hp/stamp"
}

# step_kspace: every kernel directory's recipes, kernel/<dir>/pkg/build.sh.
# Each rolls all its recipes, writes its .pkg files to
# $AMIX_BUILD_ROOT/kspace/pkg/ and prints a `pkg <file> <sha256>` line for
# each; exit 0, 3 when an input outside the recipe is absent (with a
# [MISSING] line naming the input), or another code for a
# failure. Run in provider order; the directories that have none yet, or
# exit 3, are named, the others still run, and the step then exits 3.
kspace_dirs() {
	for d in kernel/dlm kernel/k30 kernel/port; do
		[ -d "$top/$d" ] && echo "$d"
	done
	_kd_m=$(tracked_names kernel/modules module) || return 1
	_kd_d=$(tracked_names kernel/drivers) || return 1
	for d in $_kd_m; do echo "kernel/modules/$d"; done
	for d in $_kd_d; do echo "kernel/drivers/$d"; done
	return 0
}

# what a directory's recipes leave beside their packages for the media: when
# all of them rolled (exit 0), a file of its list that is not there fails the
# step, rather than the media and the lock going without it
kspace_beside() {
	case $1 in
	kernel/dlm) echo amix-cdboot ;;
	esac
}

step_kspace() {
	host_pkgtools
	# every shared directory alike in every kernel-space prototype
	python3 -I "$here/pkg/pkgmeta" dirs "$top/kernel" >/dev/null
	rm -rf "${out:?}/kspace" "${out:?}/build/kspace"
	mkdir -p "$out/build/kspace/kspace/pkg" "$out/kspace/pkgs"
	# the port's headers at each recipe's own pinned commit (dlm-src.sh):
	# a cache repository that fetches a commit it lacks by hash
	read -r AMIX_PORT_URL _pc < "$top/kernel/port/port.pin"
	full_hash kernel/port/port.pin "$_pc"
	AMIX_PORT_REPO=$out/cache/port-repo
	[ -d "$AMIX_PORT_REPO/.git" ] || git init -q "$AMIX_PORT_REPO"
	AMIX_PORT_URL=${PORT_REPO:-$AMIX_PORT_URL}
	# port.pin's commit, by its full hash, so a recipe pinned to it finds it
	# under either spelling; a recipe with an older pin fetches its own
	git -C "$AMIX_PORT_REPO" cat-file -e "$_pc^{commit}" 2>/dev/null ||
		git -C "$AMIX_PORT_REPO" fetch -q --depth 1 "$AMIX_PORT_URL" "$_pc"
	# amix-paula likewise, for the kernel recipes, which fetch a commit it
	# lacks by hash from paula.pin's URL: under out/cache, so it outlives
	# this step's own out/build/kspace and is fetched once
	AMIX_PAULA_REPO=$out/cache/paula-repo
	[ -d "$AMIX_PAULA_REPO/.git" ] || git init -q "$AMIX_PAULA_REPO"
	# a pinned amix commit the checkout lacks (another line's, in a clone of
	# one branch) is fetched by its hash into a cache of its own, never into
	# the checkout (dlm-src.sh amix_commit_repo)
	AMIX_FETCH_REPO=$out/cache/amix-repo
	export AMIX_PORT_URL AMIX_PORT_REPO AMIX_PAULA_REPO AMIX_FETCH_REPO
	missing= waiting=
	kdirs=$(kspace_dirs) || exit 1
	_kn=$(echo $kdirs | wc -w) _ki=0
	for d in $kdirs; do
		_ki=$((_ki + 1))
		if [ ! -f "$top/$d/pkg/build.sh" ]; then
			missing="$missing $d"
			continue
		fi
		_kss=$(date +%s)
		say "kspace: $d ($_ki of $_kn) ..."
		# exit 3: an input outside the recipe is absent (a cut's output); the
		# hook has printed its [MISSING] line, and the rest still run
		rc=0
		AMIX_BUILD_ROOT=$out/build/kspace sh "$top/$d/pkg/build.sh" || rc=$?
		case $rc in
		0)
			for f in $(kspace_beside "$d"); do
				_kb=$out/build/kspace/kspace/beside/$f
				if [ -L "$_kb" ] || [ ! -f "$_kb" ]; then
					echo "[FAIL] kspace: $d's recipes rolled, but left no file beside/$f" >&2
					exit 1
				fi
			done
			say "kspace: $d done in $(took "$_kss")"
			;;
		3) waiting="$waiting $d" ;;
		*) echo "[FAIL] kspace: $d/pkg/build.sh failed (exit $rc)" >&2; exit 1 ;;
		esac
	done
	for p in "$out/build/kspace/kspace/pkg/"*.pkg; do
		[ -f "$p" ] && cp "$p" "$out/kspace/pkgs/"
	done
	# what a recipe builds beside its package, for the media; the lock names it
	for p in "$out/build/kspace/kspace/beside/"*; do
		[ -f "$p" ] || continue
		mkdir -p "$out/kspace/beside"
		cp "$p" "$out/kspace/beside/"
	done
	if [ -n "$(ls "$out/kspace/pkgs")" ]; then
		python3 -I "$here/pkg/pkgmeta" guard "$out/kspace/pkgs"
	fi
	for d in $missing; do
		echo "[MISSING] kspace: $d has no pkg/build.sh yet" >&2
	done
	for d in $waiting; do
		echo "[MISSING] kspace: $d/pkg/build.sh is waiting for an input (its [MISSING] line above)" >&2
	done
	[ -z "$missing$waiting" ] || exit 3
}

step_apkg() {
	rm -rf "${out:?}/apkg"
	mkdir -p "$out/build"
	_ap=$out/build/pkgtools-apkg
	pkgtools_copy "$_ap"
	# the roll's 68060 gate unpacks with AMIX_PKGTRANS: the copy's engine,
	# which this make builds, not the checkout's that layout.sh names
	AMIX_PKGMK=$_ap/pkgtools/heirloom/build-host/bin/pkgmk \
		AMIX_PKGTRANS=$_ap/pkgtools/heirloom/build-host/bin/pkgtrans \
		make -C "$_ap/pkgtools" dist OUT="$out/apkg" STAGE="$out/build/pkgtools" GCA="$GCA" \
		> "$out/build/apkg.log" 2>&1 || {
		tail -20 "$out/build/apkg.log" >&2
		echo "[FAIL] apkg: pkgtools' make dist failed; log out/build/apkg.log" >&2
		exit 1
	}
	# pkgtools' make dist leaves its catalog layer beside the datastreams
	rm -f "${out:?}/apkg/"*.conf
	(cd "$out/apkg" && md5sum APKG-*.pkg APKGENG-*.pkg)
}

# the stock packages stock-$release.lock names, into out/cache/stock-$release:
# from AMIX_DISTFILES or the release assets at STOCK_URL, else at the URL in
# system/stock-$release.assets. Prints the directory; none named: prints nothing.
# What each fetch said is in out/build/stock-fetch.log; a failure prints its end.
stock_fetch() {
	_lk=$top/userland/pkgtools/tools/repo/stock-$release.lock
	_base=${STOCK_URL:-}
	if [ -z "$_base" ] && [ -f "$top/system/stock-$release.assets" ]; then
		read -r _base < "$top/system/stock-$release.assets"
	fi
	[ -n "$_base" ] && [ -f "$_lk" ] || return 0
	_d=$out/cache/stock-$release
	mkdir -p "$_d"
	_log=$out/build/stock-fetch.log
	: > "$_log"
	. "$here/pkg/common/fetch.sh"
	grep -v '^#' "$_lk" | while read -r _n _sz _md5 _sha; do
		[ -n "$_n" ] || continue
		( amix_fetch "$_base/$_n" "$_sha" "$_d/$_n" ) >> "$_log" 2>&1 || {
			tail -6 "$_log" >&2
			echo "[MISSING] release: stock package $_n: not to be had at $_base with its pinned sha256" >&2
			exit 3
		}
	done || exit
	echo "$_d"
}

release=1.1
step_release() {
	rm -rf "${out:?}/release/$release" "${out:?}/build/release-previous"
	for d in userland kspace; do
		[ -f "$out/$d/catalog" ] || missing_input "out/$d/catalog: make $d catalogs first"
	done
	ls "$out/apkg/"APKG-*.pkg >/dev/null 2>&1 || missing_input "out/apkg: make apkg first"
	host_pkgtools		# AMIX_PKGTRANS, for the tool's scan060
	# scan060-g14 takes the stock members' tables in .text as data by their
	# sha256 in the GCC 14 sysroot (libcrypt's DES tables, which dropbear
	# links), as the D4 gate does when the package is rolled
	AMIX_SYSROOT=$("${G14:?release: G14 is not set (the build container sets it)}/prefix/bin/m68k-elf-gcc" -print-sysroot) &&
		[ -d "$AMIX_SYSROOT/usr/lib" ] || {
		echo "[FAIL] release: no GCC 14 sysroot from $G14/prefix/bin/m68k-elf-gcc" >&2; exit 1; }
	export AMIX_SYSROOT
	mkdir -p "$out/build"
	if [ -z "${STOCK:-}" ]; then
		STOCK=$(stock_fetch) || exit
	fi
	# the published tree this one is built on: its catalog's digest, for the lock
	if [ -n "${RELEASE_PREVIOUS:-}" ] && [ -f "$RELEASE_PREVIOUS/catalog" ]; then
		sha256sum "$RELEASE_PREVIOUS/catalog" | cut -c1-64 > "$out/build/release-previous"
	fi
	# a public rebuild has no ROM register and no private list: empty ones, so
	# the check's public tests run. The tree is the same bytes.
	if [ -n "${RELEASE_PUBLIC:-}" ]; then
		: > "$out/build/release-public-empty"
		ROM_MANIFEST=${ROM_MANIFEST:-$out/build/release-public-empty}
		PRIVACY_PATTERNS=${PRIVACY_PATTERNS:-$out/build/release-public-empty}
		export ROM_MANIFEST PRIVACY_PATTERNS
		echo "release: public rebuild: no ROM register or private list; the content check's public tests only"
	fi
	pkgtools_copy "$out/build/apkg-host"
	make -C "$out/build/apkg-host/pkgtools/src/apkg" apkg > "$out/build/apkg-host.log" 2>&1 || {
		tail -20 "$out/build/apkg-host.log" >&2
		echo "[FAIL] release: the host apkg did not build; log out/build/apkg-host.log" >&2
		exit 1
	}
	rc=0
	python3 -I "$top/userland/pkgtools/tools/repo/assemble-release.py" \
		--userland "$out/userland" --kspace "$out/kspace" --apkg "$out/apkg" \
		${STOCK:+--stock "$STOCK"} ${RELEASE_PREVIOUS:+--previous "$RELEASE_PREVIOUS"} \
		--release "$release" --out "$out/release/$release" \
		--release-check "$top/tools/release-check" \
		--apkg-bin "$out/build/apkg-host/pkgtools/src/apkg/apkg" || rc=$?
	# the apkg of every earlier release of the series (its tags) must read the
	# written tree: a row the installed base refuses is found here, not on a box.
	# Exit 3 (no git, tag or cc to check with) stays a missing input
	if [ $rc = 0 ]; then
		sh "$top/userland/pkgtools/tools/repo/older-apkg-check.sh" "$out/release/$release" || {
			rc=$?; [ $rc = 3 ] || rc=1
			echo "[FAIL] release: an earlier release's apkg does not read out/release/$release (older-apkg-check, above)" >&2
		}
	fi
	# packages that must ship together (release/together-<release>)
	if [ $rc = 0 ] && [ -f "$top/release/together-$release" ]; then
		python3 -I "$here/release-together" "$top/release/together-$release" \
			"$out/release/$release/catalog" || rc=1
	fi
	exit $rc
}

missing_input() {	# missing_input <what>
	echo "[MISSING] release: $1" >&2
	exit 3
}

# media: media/build.sh, into out/media/. The hook exits 3 for an input it lacks;
# what the image holds goes to out/build/media-tools, and the media's epoch (every
# date on them: SOURCE_DATE_EPOCH, else this commit's time) to
# out/build/media-epoch, for the lock
step_media() {
	rm -rf "${out:?}/media" "${out:?}/build/media-tools" "${out:?}/build/media-epoch"
	[ -f "$top/media/build.sh" ] || missing media
	mkdir -p "$out/media" "$out/build"
	[ ! -f /opt/amix-media/TOOLS ] || cp /opt/amix-media/TOOLS "$out/build/media-tools"
	SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH:-$(git -C "$top" log -1 --format=%ct)}
	echo "$SOURCE_DATE_EPOCH" | grep -Eqx '[0-9]+' || {
		echo "[FAIL] media: SOURCE_DATE_EPOCH '$SOURCE_DATE_EPOCH' is not seconds since 1970" >&2
		exit 1
	}
	echo "$SOURCE_DATE_EPOCH" > "$out/build/media-epoch"
	export SOURCE_DATE_EPOCH
	AMIX_TOP=$top sh "$top/media/build.sh"
}

step_userland() {
	host_pkgtools
	python3 -I "$here/pkg/pkgmeta" check "$top/userland/packages" "$top/userland/base/pkg" >/dev/null
	rm -rf "${out:?}/userland" "${out:?}/build/userland"
	mkdir -p "$out/build/userland" "$out/userland/pkgs"
	order=$(build_order) || exit 1
	roll_all $order
	python3 -I "$here/pkg/pkgmeta" guard "$out/userland/pkgs"
}

run() {
	case $1 in
	kit) step_kit ;;
	kernel-k30) step_kernel k30 kernel/k30 ;;
	kernel-k46) step_kernel k46 kernel/port ;;
	modules) step_modules ;;
	drivers) mkdir -p "$out/build"; step_drivers ;;
	drivers/*) mkdir -p "$out/build"; step_drivers "${1#drivers/}" ;;
	kspace) step_kspace ;;
	userland) step_userland ;;
	apkg) step_apkg ;;
	release) step_release ;;
	recipes/*)
		order=$(build_order "${1#recipes/}") || exit 1
		host_pkgtools
		mkdir -p "$out/build/userland"
		KEEP_FOR=${1#recipes/}
		roll_all $order
		;;
	catalogs) step_catalogs ;;
	media) step_media ;;
	lock)
		# LOCK=<lock of record>: refuse a build that differs from it
		python3 -I "$here/mklock" "$top" "$out" ${LOCK:+--check "$LOCK"}
		;;
	dist) dist_loop ;;
	*) echo "[FAIL] unknown step: $1" >&2; usage ;;
	esac
}

run "$1"
