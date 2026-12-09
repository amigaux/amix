#!/bin/sh
# kmem.sh -- memory (C2-4 section 27): an allocation that fails is the
# outcome line, "not enough swap for WHAT (N bytes): add swap (swap -a) ...",
# whatever the failure looked like where it was met, and nothing is
# committed; a commit takes no buffer of a member's size beside the
# members.  KS_ALLOC_FAIL=N (host builds only) fails each allocation of N
# bytes or more, with EAGAIN, as the box's brk does when swap is short.
# Run from the repository root after `make tools` and store-roundtrip.sh
# (its build/rt files are reused).
#
# MIT licence, see LICENSE in kernel/dlm.
set -e
TP=$(dirname "$0")/../../toolchain.pin
KPIN=gcc-$(awk '$1 == "gcc" {print $2}' "$TP")-$(awk '$1 == "commit" {print $2}' "$TP")
B=${B:-build}
T=$B/kmem
rm -rf "${T:?}" && mkdir -p $T
FACTS="--line 46 --bootdev zorro:0202:54 --rootdev zorro:0202:54 --rootfs ufs --mem 16777216"
REC='sd id=02025400 base=00000000 unit=6 slice=1'
sha() { sha256sum "$1" | cut -c1-64; }
size() { wc -c < "$1" | tr -d ' '; }
fail() { echo "kmem: $1" >&2; cat $T/out >&2; exit 1; }
# rc N CMD...: CMD exits N, its output in $T/out
rc() { want=$1; shift; set +e; "$@" > $T/out 2>&1; got=$?; set -e; [ $got = $want ] || fail "$* exited $got, not $want"; }
# nomem BYTES CMD: the outcome line names the failed allocation and the command to run again
nomem() {
	grep -q "^kbootset: not enough swap for .* ($1 bytes): add swap (swap -a) or free memory, then run kbootset $2 again\$" $T/out ||
		fail "no memory line for $1 bytes and kbootset $2"
	! grep -q "errno" $T/out || fail "the swap line carries an errno"
}
S=$T/s; R=$S/root
mkdir -p $R/stand/k46 $R/stand/loader $R/var/apkg/kpkg
head -c $((8388608 + 65536)) /dev/zero > $S/disk.img
KB="$B/kbootset -R $R --image $S/disk.img --offset 65536"
$KB create 8388608 $B/rt/boot2.bin > /dev/null
# kernel BYTES: a new random kernel in the package's place
kernel() {
	head -c $1 /dev/urandom > $R/stand/k46/unix
	cat > $R/stand/k46/kabi <<EOF
kabi=k46.1.4
family=KD060-A
line=k46
pin=$KPIN
build=68060-260928-52
size=$(size $R/stand/k46/unix)
sha256=$(sha $R/stand/k46/unix)
loader-min=1
root=zorro:0202:54
rootfs=ufs
EOF
	cat > $R/var/apkg/kpkg/kernel-kd060a <<EOF
name kernel-kd060a
version 1.1.0
role kernel
line k46
kabi k46.1.4
pin $KPIN
sha256 0000000000000000000000000000000000000000000000000000000000000000
source /mnt/cdrom
installed 1761400000
verified no
file /stand/k46/unix $(size $R/stand/k46/unix) $(sha $R/stand/k46/unix)
file /stand/k46/kabi $(size $R/stand/k46/kabi) $(sha $R/stand/k46/kabi)
EOF
}
kernel 300000
$KB build $FACTS --root "$REC" > $T/out 2>&1 || fail "build of generation 1"
$KB commit > $T/out 2>&1 || fail "commit of generation 1"
$KB status > $T/st1

# 1. build: the kernel's read fails; said as memory, nothing written
kernel 900000
KS_ALLOC_FAIL=800000 rc 1 $KB build $FACTS --root "$REC"
nomem 900000 build
grep -q "/stand/k46/unix (900000 bytes" $T/out || fail "the line names the kernel file"
! grep -q "cannot be read" $T/out || fail "the read's own failure is said instead"
$KB status > $T/st; cmp -s $T/st $T/st1 || fail "a failed build changed the store"
echo "kmem: build: a failed allocation is the outcome line (what, bytes, swap -a, run build again) ok"

# 1b. a root given with a trailing slash names the path with one slash
KS_ALLOC_FAIL=800000 rc 1 $B/kbootset -R $R/ --image $S/disk.img --offset 65536 build $FACTS --root "$REC"
nomem 900000 build
grep -q "for $R/stand/k46/unix (900000 bytes" $T/out || fail "the path under a root ending in /"
! grep -q "//stand" $T/out || fail "a doubled slash in the path"
echo "kmem: a root ending in / and /stand make one slash in the line ok"

# 2. commit: the same, before the journal; the store as it was
$KB build $FACTS --root "$REC" > $T/out 2>&1 || fail "build of generation 2"
KS_ALLOC_FAIL=800000 rc 1 $KB commit
nomem 900000 commit
! grep -q "read-back failed" $T/out || fail "said as a read-back failure"
$KB status > $T/st; cmp -s $T/st $T/st1 || fail "a failed commit changed the store"
echo "kmem: commit: a failed allocation is the outcome line and nothing is committed ok"

# 3. no allocation larger than the kernel: the commit fits under kernel+1
KS_ALLOC_FAIL=900001 rc 0 $KB commit
$KB status > $T/out; grep -q "^  generation 2  trial" $T/out || fail "generation 2 is not the trial"
echo "kmem: a commit's largest allocation is the kernel itself (no read-back or bounce buffer of its size) ok"

# 4. reading a member back from the store: check names it
KS_ALLOC_FAIL=800000 rc 1 $KB check
nomem 900000 check
grep -q "^  generation 2 kernel unix: out of memory\$" $T/out || fail "check: the member's line"
grep -q "^  /stand/k46/unix: not read: not enough memory\$" $T/out || fail "check: the installed kernel's line"
! grep -q "not installed" $T/out || fail "check: the kernel said not installed"
rc 0 $KB check
! grep -q "^kbootset: $" $T/out || fail "check: an empty kbootset line with nothing to say"
echo "kmem: check: what cannot be read into memory is said as memory, not as missing ok"
