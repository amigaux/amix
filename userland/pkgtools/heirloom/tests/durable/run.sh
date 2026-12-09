#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Jussi Alanärä <jussi@alanara.fi>
#
# run.sh - the engine puts what it writes on the disk before it commits it.
# On Amix ufs a rename reaches the disk at once and file data up to 60 s
# later, so a power cut after an install could leave laid files and the
# contents file with their new names and sizes and unwritten blocks.
# fsync alone is not enough there: it leaves the indirect block of a file
# over 12 blocks a delayed write, so such a file's last block is freed and
# written again with O_SYNC (pkg_settle), and a file past the single
# indirect block is written O_SYNC from the start (pkg_osync_big).
# Builds a toy package in two versions, installs version 1, then version 2
# over it (so cppath writes a temporary and renames it), and removes it,
# all under strace into an alternate root, and checks that
#   - every laid file's temporary is fsynced before its rename,
#   - a laid file past 12 blocks has its last block freed and written
#     again with O_SYNC before the rename, one past the single indirect
#     block is O_SYNC from the start; the bytes stay the same,
#   - a laid file's times are set on the temporary and fsynced with it
#     before the rename (a cut between the two kept the write's time),
#   - t.contents (past 12 blocks here) is settled the same way,
#   - t.contents is fsynced before it is renamed over contents,
#   - the installed pkginfo is fsynced,
#   - every directory the install makes (the package's d entry, the
#     /var/sadm/pkg/<inst> directory) is fsynced after its mkdir (a new
#     directory's inode reaches the disk without its size otherwise),
#   - a directory that got entries is fsynced once after its last entry
#     and before the contents file is renamed (its growth is delayed too),
#     and a symlink (which fsync cannot reach) makes a sync() and a wait
#     in the same place,
#   - a file a class action script laid (cp) is fsynced after the script,
#     a large one settled with its times put back (pkgchk clean).
# Needs strace and fakeroot; prints SKIP without them.  Called from
# build-host.sh.
set -eu
TOP="$(cd "$(dirname "$0")/../.." && pwd)"
BIN="$TOP/build-host/bin"
V="$TOP/build-host/var/sadm"
for t in strace fakeroot; do
	command -v $t > /dev/null || { echo "durable writes:    SKIP (no $t)"; exit 0; }
done

# a short root: libadm builds <root><vsadm>/pkg/<inst>/!I-Lock! in 256 bytes
R="$(mktemp -d /tmp/dur.XXXXXX)"
[ -n "${KEEP:-}" ] && echo "work: $R" || trap 'rm -rf "${R:?}"' EXIT
mkdir -p "$R/etc" "$R$V/install" "$R$V/pkg" "$R/var"
ln -s "$R$V" "$R/var/sadm"
printf 'root:x:0:0::/:/bin/sh\nbin:x:2:2::/:\nsys:x:3:3::/:\n' > "$R/etc/passwd"
printf 'root::0:root\nbin::2:root,bin\nsys::3:root,bin,sys\n' > "$R/etc/group"
# a contents file past 12 blocks: records of a package that is not there
i=0; while [ $i -lt 3000 ]; do printf '/zz/d%05d d none 0755 root sys NOTHERE\n' $i; i=$((i + 1)); done \
	> "$R$V/install/contents"
printf 'mail=\ninstance=overwrite\npartial=nocheck\nrunlevel=nocheck\nidepend=nocheck\nrdepend=nocheck\nspace=nocheck\nsetuid=nocheck\nconflict=nocheck\naction=nocheck\nbasedir=default\n' > "$R/admin"

fail() { echo "durable writes: FAIL - $*"; exit 1; }
for v in 1 2; do	# version 2 changes the file's bytes and size
	mkdir -p "$R/src$v/usr/lib/durtoy" "$R/spool$v"
	printf 'durable toy %s\n' "$(printf "%0${v}0d" 0)" > "$R/src$v/usr/lib/durtoy/data.txt"
	printf 'class toy %s\n' $v > "$R/src$v/usr/lib/durtoy/cls.txt"
	head -c $((120000 + v)) /dev/urandom > "$R/src$v/usr/lib/durtoy/big.bin"
	head -c $((4500000 + v)) /dev/urandom > "$R/src$v/usr/lib/durtoy/huge.bin"
	head -c $((110000 + v)) /dev/urandom > "$R/src$v/usr/lib/durtoy/clsbig.bin"
	printf 'PKG=DURTOY\nNAME=durable writes test\nARCH=m68k\nVERSION=%s\nCATEGORY=application\nCLASSES=none durcls\n' $v > "$R/pkginfo$v"
	printf 'while read s d; do cp "$s" "$d" || exit 2; done\nexit 0\n' > "$R/i.durcls"
	printf 'i pkginfo=%s\ni i.durcls=%s\nd none /usr/lib/durtoy 0755 root sys\nf none /usr/lib/durtoy/data.txt 0644 root sys\nf durcls /usr/lib/durtoy/cls.txt 0644 root sys\nf none /usr/lib/durtoy/big.bin 0644 root sys\nf none /usr/lib/durtoy/huge.bin 0644 root sys\nf durcls /usr/lib/durtoy/clsbig.bin 0644 root sys\ns none /usr/lib/durtoy/link.txt=data.txt\n' \
		"$R/pkginfo$v" "$R/i.durcls" > "$R/prototype$v"
	"$BIN/pkgmk" -o -r "$R/src$v" -f "$R/prototype$v" -d "$R/spool$v" DURTOY > /dev/null 2>&1 ||
		fail "pkgmk version $v"
done
run() {	# LOG CMD...: the command under strace, fsync/rename/open with fd paths
	local log=$1; shift
	fakeroot strace -f -y -qq -s 512 -o "$R/$log" \
		-e trace=fsync,fdatasync,rename,renameat,renameat2,sync,execve,fcntl,ftruncate,utime,utimes,utimensat,mkdir,mkdirat,symlink,symlinkat,nanosleep,clock_nanosleep "$@" \
		< /dev/null > "$R/$log.out" 2>&1 || { cat "$R/$log.out"; fail "$* rc=$?"; }
}
run add1 "$BIN/pkgadd" -R "$R" -n -a "$R/admin" -d "$R/spool1" DURTOY
run add2 "$BIN/pkgadd" -R "$R" -n -a "$R/admin" -d "$R/spool2" DURTOY
fakeroot "$BIN/pkgchk" -c -R "$R" DURTOY > "$R/chk.out" 2>&1 || { cat "$R/chk.out"; fail "pkgchk after add2"; }
for f in data.txt big.bin huge.bin clsbig.bin; do
	cmp -s "$R/src2/usr/lib/durtoy/$f" "$R/usr/lib/durtoy/$f" || fail "add2: $f not the same bytes"
done
run rm "$BIN/pkgrm" -R "$R" -n -a "$R/admin" DURTOY

# the overwrite: data.txt laid through a temporary in its own directory
grep -q 'rename.*"[^"]*/usr/lib/durtoy/[^"]*", "[^"]*/usr/lib/durtoy/data.txt"' "$R/add2" ||
	fail "add2: no temporary renamed over data.txt"
tmp="$(sed -n 's/.*rename[^"]*"\([^"]*\/usr\/lib\/durtoy\/[^"]*\)", "[^"]*\/usr\/lib\/durtoy\/data.txt".*/\1/p' "$R/add2" | head -1)"
grep -n "fsync([0-9]*<$tmp>" "$R/add2" > /dev/null || fail "add2: $tmp renamed without fsync"
fl="$(grep -n "fsync([0-9]*<$tmp>" "$R/add2" | head -1 | cut -d: -f1)"
rl="$(grep -n "rename.*\"$tmp\"" "$R/add2" | head -1 | cut -d: -f1)"
[ "$fl" -lt "$rl" ] || fail "add2: fsync of $tmp after its rename"

tmpof() {	# FILE: the temporary renamed over /usr/lib/durtoy/FILE in add2
	sed -n "s/.*rename[^\"]*\"\([^\"]*\/usr\/lib\/durtoy\/[^\"]*\)\", \"[^\"]*\/usr\/lib\/durtoy\/$1\".*/\1/p" "$R/add2" | head -1
}
# settled: after the fsync, ftruncate (F_FREESP on Amix) at the last block, O_SYNC, then the rename
tmp="$(tmpof big.bin)"; [ -n "$tmp" ] || fail "add2: no temporary renamed over big.bin"
tl="$(grep -n "ftruncate([0-9]*<$tmp>, 118784)" "$R/add2" | head -1 | cut -d: -f1)"
ol="$(grep -n "fcntl([0-9]*<$tmp>, F_SETFL, [^)]*O_SYNC" "$R/add2" | head -1 | cut -d: -f1)"
rl="$(grep -n "rename.*\"$tmp\"" "$R/add2" | head -1 | cut -d: -f1)"
[ -n "$tl" ] || fail "add2: big.bin's last block not freed"
[ -n "$ol" ] && [ "$tl" -lt "$ol" ] && [ "$ol" -lt "$rl" ] || fail "add2: big.bin not rewritten O_SYNC before its rename"
# its times: set on the temporary, then an fsync, then the rename
ul="$(grep -n "utim[a-z]*(.*\"$tmp\"" "$R/add2" | head -1 | cut -d: -f1)"
[ -n "$ul" ] && [ "$ul" -lt "$rl" ] || fail "add2: big.bin's times not set before its rename"
fl="$(grep -n "fsync([0-9]*<$tmp>" "$R/add2" | tail -1 | cut -d: -f1)"
[ "$fl" -gt "$ul" ] && [ "$fl" -lt "$rl" ] || fail "add2: big.bin's inode not fsynced after its times"
# past the single indirect block: O_SYNC before any of it is settled, no free
tmp="$(tmpof huge.bin)"; [ -n "$tmp" ] || fail "add2: no temporary renamed over huge.bin"
grep -q "fcntl([0-9]*<$tmp>, F_SETFL, [^)]*O_SYNC" "$R/add2" || fail "add2: huge.bin not O_SYNC"
! grep -q "ftruncate([0-9]*<$tmp>" "$R/add2" || fail "add2: huge.bin freed"

for log in add1 add2 rm; do
	grep -q 'fsync([0-9]*<[^>]*/install/t\.contents>' "$R/$log" ||
		fail "$log: t.contents not fsynced"
	fl="$(grep -n 'fsync([0-9]*<[^>]*/install/t\.contents>' "$R/$log" | tail -1 | cut -d: -f1)"
	rl="$(grep -n 'rename.*/install/t\.contents", "[^"]*/install/contents"' "$R/$log" | tail -1 | cut -d: -f1)"
	[ -n "$rl" ] || fail "$log: no rename of t.contents"
	[ "$fl" -lt "$rl" ] || fail "$log: t.contents renamed before its fsync"
	tl="$(grep -n 'ftruncate([0-9]*<[^>]*/install/t\.contents>' "$R/$log" | tail -1 | cut -d: -f1)"
	[ -n "$tl" ] && [ "$tl" -lt "$rl" ] || fail "$log: t.contents not settled before its rename"
done
grep -q 'fsync([0-9]*<[^>]*/pkginfo>' "$R/add1" || fail "add1: the installed pkginfo not fsynced"
# the package directory: its last entry (the symlink or a rename), then its
# fsync, a sync() and a wait (the symlink), then the contents rename
ll="$(grep -n "symlink[a-z]*(.*/usr/lib/durtoy/link.txt\"" "$R/add1" | tail -1 | cut -d: -f1)"
[ -n "$ll" ] || fail "add1: no symlink made"
after() {	# PATTERN: the first line matching it after the symlink
	grep -n "$1" "$R/add1" | awk -F: -v l="$ll" '$1 > l {print $1; exit}'
}
fl="$(after 'fsync([0-9]*<[^>]*/usr/lib/durtoy>)')"
sl="$(after '^[0-9]* *sync()')"
wl="$(after 'nanosleep(')"
rl="$(after 'rename.*/install/t\.contents", "[^"]*/install/contents"')"
[ -n "$fl" ] && [ "$fl" -gt "$ll" ] && [ "$fl" -lt "$rl" ] || fail "add1: /usr/lib/durtoy not fsynced between its last entry and the contents rename"
[ -n "$sl" ] && [ -n "$wl" ] && [ "$sl" -gt "$ll" ] && [ "$sl" -lt "$wl" ] && [ "$wl" -lt "$rl" ] ||
	fail "add1: no sync() and wait after the symlink, before the contents rename"
for d in /usr/lib/durtoy /var/sadm/pkg/DURTOY; do	# made in add1, fsynced after
	ml="$(grep -n "mkdir[a-z]*(.*\"[^\"]*$d\"" "$R/add1" | head -1 | cut -d: -f1)"
	[ -n "$ml" ] || fail "add1: no mkdir of $d"
	fl="$(grep -n "fsync([0-9]*<[^>]*$d>" "$R/add1" | head -1 | cut -d: -f1)"
	[ -n "$fl" ] && [ "$fl" -gt "$ml" ] || fail "add1: $d not fsynced after its mkdir"
done

# the class action script's file: fsynced after the script ran, a sync first
sl="$(grep -n 'execve([^)]*i\.durcls' "$R/add2" | head -1 | cut -d: -f1)"
[ -n "$sl" ] || fail "add2: i.durcls not run"
fl="$(grep -n 'fsync([0-9]*<[^>]*/usr/lib/durtoy/cls\.txt>' "$R/add2" | tail -1 | cut -d: -f1)"
[ -n "$fl" ] || fail "add2: cls.txt (laid by i.durcls) not fsynced"
[ "$fl" -gt "$sl" ] || fail "add2: cls.txt fsynced before i.durcls ran"
grep -q '^[0-9]* *sync()' "$R/add2" || fail "add2: no sync after the class action script"
tl="$(grep -n 'ftruncate([0-9]*<[^>]*/usr/lib/durtoy/clsbig\.bin>' "$R/add2" | tail -1 | cut -d: -f1)"
[ -n "$tl" ] && [ "$tl" -gt "$sl" ] || fail "add2: clsbig.bin (laid by i.durcls) not settled after the script"
# a work directory pkgadd/pkginstall removes (rrmdir): sync() after it, so a cut
# does not leave its freed inodes allocated and nameless (lost+found)
xl="$(grep -n 'execve([^)]*"rm", "-rf", "[^"]*/install[^"]*/"' "$R/add1" | tail -1 | cut -d: -f1)"
[ -n "$xl" ] || fail "add1: pkginstall's work directory not removed"
yl="$(grep -n '^[0-9]* *sync()' "$R/add1" | awk -F: -v l="$xl" '$1 > l {print $1; exit}')"
[ -n "$yl" ] || fail "add1: no sync() after the work directory is removed"
n="$(grep -c 'fsync(' "$R/add2")"
echo "durable writes:    OK (laid files small/settled/O_SYNC, class-script files, t.contents and pkginfo on the disk before commit; $n fsync in a re-install)"
