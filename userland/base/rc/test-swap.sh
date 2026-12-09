#!/bin/sh
# test-swap.sh -- host tests of the swap boot step against a scratch vfstab,
# a fake swap (its areas in a file) and a fake rdb.
#
#   sh userland/base/rc/test-swap.sh [shell]     (default sh)
#
# MIT licence, see LICENSE at the top of the repository.
set -u
here=$(cd "$(dirname "$0")" && pwd)
SH=${1:-sh}
T=$(mktemp -d "${TMPDIR:-/tmp}/test-swap.XXXXXX")
trap 'rm -rf "${T:?}"' EXIT
pass=0 fail=0

ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }
same() { # same <name> <want> <got>
	[ "$2" = "$3" ] && ok || bad "$1: want [$2] got [$3]"
}
expect() { # expect <name> <want-substring> <got>
	case "$3" in *"$2"*) ok ;; *) bad "$1: want [$2] got [$3]" ;; esac
}
refuse() { # refuse <name> <unwanted-substring> <got>
	case "$3" in *"$2"*) bad "$1: did not want [$2] in [$3]" ;; *) ok ;; esac
}

mkdir -p "$T/bin"
# swap -l | -a <path> <lo> <n> | -d <path> <lo>; the areas are $T/areas,
# "<path> <lo> <n>" a line; an overlap on the same path is refused. As the
# stock swap, -l counts 2 KiB pages: with $T/k46 (4 KiB pages) half of each
cat > "$T/bin/swap" <<EOF
#!/bin/sh
A=$T/areas
touch \$A
case "\$1" in
-l)
	h=1; [ -f $T/k46 ] && h=2
	echo "path                 dev  swaplo blocks   free"
	awk -v h=\$h '{ printf "%-20s 18,38 %6d %6d %6d\\n", \$1, \$2, \$3 / h, \$3 / h }' \$A
	;;
-a)
	echo "-a \$2 \$3 \$4" >> $T/calls
	# a kernel with the guard: an area over \$T/max blocks is refused (ENOMEM)
	if [ -f $T/max ] && [ "\$4" -gt "\`cat $T/max\`" ]; then
		echo "SC_ADD failed"; echo "swap: Not enough space" >&2; exit 2; fi
	awk -v p="\$2" -v lo="\$3" -v n="\$4" '\$1 == p && lo < \$2 + \$3 && \$2 < lo + n { bad = 1 } END { exit bad }' \$A || {
		echo "/usr/sbin/swap: File exists" >&2; exit 2; }
	echo "\$2 \$3 \$4" >> \$A
	;;
-d)
	echo "-d \$2 \$3" >> $T/calls
	awk -v p="\$2" -v lo="\$3" '!(\$1 == p && \$2 == lo)' \$A > \$A.n && mv "\${A:?}.n" "\${A:?}"
	;;
esac
EOF
# rdb <raw s0>: the partitions of disk c6d0 (s1 root, s2 swap, s3 home; the
# same disk as ced0 after a renumbering), and
# of c7d0, whose s2 is 8 GiB
cat > "$T/bin/rdb" <<'EOF'
#!/bin/sh
case "$1" in
/dev/rdsk/c6d0s0|/dev/rdsk/ced0s0) printf 'root 2 204800\nswap 204802 102400\nhome 307202 40000\n' ;;
/dev/rdsk/c7d0s0) printf 'root 2 204800\nswap 204802 16777216\n' ;;
*) exit 1 ;;
esac
EOF
# devnm /: the root's node, "<name> /", the name from $T/root (default
# dsk/c6d0s1, as the stock devnm prints it, under /dev)
cat > "$T/bin/devnm" <<EOF
#!/bin/sh
[ "\$1" = / ] || exit 1
if [ -f $T/root ]; then r=\`cat $T/root\`; else r=dsk/c6d0s1; fi
[ -n "\$r" ] && echo "\$r /"
exit 0
EOF
# adb -k <namelist> <kmem>: "<sym>/D" lines in, "<sym>:  <value>" out, the
# values from $T/adb.<sym>
cat > "$T/bin/adb" <<EOF
#!/bin/sh
[ "\$1" = -k ] || exit 1
while read q
do
	s=\`echo \$q | sed 's:/[DX]\$::'\`
	[ -f $T/adb.\$s ] && echo "\$s:        \`cat $T/adb.\$s\`"
done
EOF
: > "$T/unix"
# sed as the box's: a last line without a newline is dropped, whole (in a
# pipe; a file operand goes to the real sed as it is)
REALSED=$(command -v sed)
cat > "$T/bin/sed" <<EOF
#!/bin/sh
for a; do l=\$a; done
[ -f "\$l" ] && exec $REALSED "\$@"
# each call its own input file: two seds in one pipeline run at once
i=$T/sed.in.\$\$
cat > "\$i"
[ -n "\`tail -c 1 "\$i"\`" ] && { $REALSED '\$d' "\$i" > "\$i.cut"; mv "\$i.cut" "\$i"; }
$REALSED "\$@" "\$i"; s=\$?
rm -f "\$i"
exit \$s
EOF
# uname -a: the kernel's build id names its CPU; $T/uname, else a 68030's
cat > "$T/bin/uname" <<EOF
#!/bin/sh
[ -f $T/uname ] && exec cat $T/uname
echo "UNIX_System_V box 4.0 2.1c 0800430 Amiga (Unlimited) 68030-261101-67 m68k"
EOF
chmod +x "$T/bin/"*

vfstab() { cat > "$T/vfstab"; }
areas() { cat > "$T/areas"; }
run() { # run start|stop: the step, its output; the calls in calls
	: > "$T/calls"
	: > "$T/rc.log"
	env RC_SUBR="$here/rc.subr" RC_LOG="$T/rc.log" RC_CONF="$T/rc.conf" RC_RUN="$T" \
	    SWAP="$T/bin/swap" RDB="$T/bin/rdb" DEVNM="$T/bin/devnm" SWAP_ADB="${ADB:-$T/bin/adb}" SWAP_UNIX="$T/unix" SWAP_KMEM=/dev/null \
	    SWAP_VFSTAB="$T/vfstab" SWAP_FILES="$T/SWAPFILE $T/SRCSWAP" PATH="$T/bin:$PATH" \
	    $SH "$here/swap" "$@" 2>&1
}

STOCK='#device         device          mount   FS      fsck    mount   mount
#to mount       to fsck         point   type    pass    at boot options
/dev/dsk/c6d0s1	/dev/rdsk/c6d0s1	/	ufs	1	yes	-
/dev/dsk/c6d0s2	-	-	swap	-	no	-'

# the slice's end: the cases below, before the size list; the kernel has
# the guard (its marker read with adb) unless a case says otherwise
echo "swap_add=all" > "$T/rc.conf"
echo 53574721 > "$T/adb.swg_magic"

# the bench kernel: the whole slice already its area -- nothing to add
echo "$STOCK" | vfstab
echo "/dev/dsk/c6d0s2 0 102400" | areas
o=$(run start)
same "whole slice in use: nothing added" "" "$(cat "$T/calls")"
same "whole slice in use: nothing said" "" "$o"

# the 030 kernel: its 20476-block boot area -- the tail from 20480
echo "/dev/dsk/c6d0s2 0 20476" | areas
o=$(run start)
same "boot area: the tail added" "-a /dev/dsk/c6d0s2 20480 81920" "$(cat "$T/calls")"
expect "boot area: said" "Added swap slice tail /dev/dsk/c6d0s2, 81920 blocks at 20480 (swap_add all)." "$o"
expect "boot area: logged" "swap: added /dev/dsk/c6d0s2 20480 81920 (slice tail, swap_add all)" "$(cat "$T/rc.log")"
# run again: two areas now -- left alone
o=$(run start)
same "again: nothing more" "" "$(cat "$T/calls")"

# a 68060 kernel: swap -l lists half of each area (2 KiB pages counted,
# 4 KiB used), so its whole-slice area reads 51200 -- nothing to add
touch "$T/k46"
echo "UNIX_System_V box 4.0 2.1c 0800430 Amiga (Unlimited) 68060-261031-94 m68k" > "$T/uname"
echo "/dev/dsk/c6d0s2 0 102400" | areas
o=$(run start)
same "68060, whole slice in use: nothing added" "" "$(cat "$T/calls")"
same "68060, whole slice in use: nothing said" "" "$o"
# its 40960-block area (listed 20480): the tail from 40960
echo "/dev/dsk/c6d0s2 0 40960" | areas
run start > /dev/null
same "68060 boot area: the tail past its real length" "-a /dev/dsk/c6d0s2 40960 61440" "$(cat "$T/calls")"
# a 68040 kernel the same
echo "UNIX_System_V box 4.0 2.1c 0800430 Amiga (Unlimited) 68040-261031-94 m68k" > "$T/uname"
echo "/dev/dsk/c6d0s2 0 40960" | areas
run start > /dev/null
same "68040 boot area: the tail past its real length" "-a /dev/dsk/c6d0s2 40960 61440" "$(cat "$T/calls")"
# the stock kernel names no CPU: 2 KiB pages, as listed
rm -f "${T:?}/k46"
echo "UNIX_System_V box 4.0 2.1c 0800430 Amiga (Unlimited) m68k" > "$T/uname"
echo "/dev/dsk/c6d0s2 0 20476" | areas
run start > /dev/null
same "stock kernel: the tail as listed" "-a /dev/dsk/c6d0s2 20480 81920" "$(cat "$T/calls")"
rm -f "${T:?}/uname"

# no area listed: the whole slice
: | areas
o=$(run start)
same "no area: the whole slice" "-a /dev/dsk/c6d0s2 0 102400" "$(cat "$T/calls")"

# a boot area that leaves under 2048 blocks: nothing
echo "/dev/dsk/c6d0s2 0 100400" | areas
run start > /dev/null
same "small tail: nothing" "" "$(cat "$T/calls")"
# 2048 exactly: added
echo "/dev/dsk/c6d0s2 0 100352" | areas
run start > /dev/null
same "2048 left: added" "-a /dev/dsk/c6d0s2 100352 2048" "$(cat "$T/calls")"

# an area not from block 0: left alone
echo "/dev/dsk/c6d0s2 4096 20000" | areas
run start > /dev/null
same "not from 0: left" "" "$(cat "$T/calls")"

# the slice is the RDB's line: s3 is "home", 40000 blocks
printf '%s\n/dev/dsk/c6d0s3\t-\t-\tswap\t-\tno\t-\n' "$STOCK" | vfstab
: | areas
run start > /dev/null
same "two slices: each its own length" "-a /dev/dsk/c6d0s2 0 102400
-a /dev/dsk/c6d0s3 0 40000" "$(cat "$T/calls")"

# a disk the RDB tool cannot read, marked as meant: left, and said
printf '/dev/dsk/c5d0s2\t-\t-\tswap\t-\tno\totherdisk\n' | vfstab
run start > /dev/null
same "no RDB: nothing" "" "$(cat "$T/calls")"
expect "no RDB: logged" "swap: /dev/dsk/c5d0s2: no length in the RDB of c5d0; left" "$(cat "$T/rc.log")"

# a swap slice not on the root disk (the running kernel's name for it): a
# name a card renumbering left behind is not added, whether it opens no
# disk or another one, and said on the console and in rc.log
printf '/dev/dsk/c5d0s2\t-\t-\tswap\t-\tno\t-\n' | vfstab
: | areas
o=$(run start)
same "stale name, no disk: nothing" "" "$(cat "$T/calls")"
expect "stale name, no disk: said" "swap: /dev/dsk/c5d0s2: not added: not on the root disk, c6d0; if the cards were renumbered, write the slice's new name in /etc/vfstab (a slice meant for swap on another disk has otherdisk in its options)" "$o"
expect "stale name, no disk: logged" "swap: /dev/dsk/c5d0s2: not added: not on the root disk, c6d0" "$(cat "$T/rc.log")"
# the root now c8d0 (the cards renumbered): vfstab's c6d0s2 opens another
# disk, which is left alone; vfstab's root line is not consulted
echo dsk/c8d0s1 > "$T/root"
printf '%s\n' "$STOCK" | vfstab
: | areas
o=$(run start)
same "stale name, another disk: nothing" "" "$(cat "$T/calls")"
expect "stale name, another disk: said" "swap: /dev/dsk/c6d0s2: not added: not on the root disk, c8d0" "$o"
# the root's own swap under its old name: the root now ced0, the kernel's
# boot area on ced0s2, vfstab's c6d0s2: the tail goes on ced0s2, said with
# the name to write; c6d0s2 is not touched
echo dsk/ced0s1 > "$T/root"
echo "/dev/dsk/ced0s2 0 20476" | areas
o=$(run start)
same "root's swap renamed: tail on the new name" "-a /dev/dsk/ced0s2 20480 81920" "$(cat "$T/calls")"
expect "root's swap renamed: said" "swap: /dev/dsk/ced0s2: vfstab still names /dev/dsk/c6d0s2; this disk is now ced0, the root disk, whose s2 the kernel swaps on; write the new name" "$o"
expect "root's swap renamed: logged" "swap: /dev/dsk/ced0s2: vfstab still names /dev/dsk/c6d0s2" "$(cat "$T/rc.log")"
refuse "root's swap renamed: no refusal" "not added" "$o"
# the stale line and the new one both in vfstab: one slice, added once
printf '%s\n/dev/dsk/ced0s2\t-\t-\tswap\t-\tno\t-\n' "$STOCK" | vfstab
echo "/dev/dsk/ced0s2 0 20476" | areas
run start > /dev/null
same "both names: once" "-a /dev/dsk/ced0s2 20480 81920" "$(cat "$T/calls")"
# vfstab already naming ced0s2: added once, nothing said about a name
printf '/dev/dsk/ced0s2\t-\t-\tswap\t-\tno\t-\n' | vfstab
echo "/dev/dsk/ced0s2 0 20476" | areas
o=$(run start)
same "new name written: once" "-a /dev/dsk/ced0s2 20480 81920" "$(cat "$T/calls")"
refuse "new name written: nothing said" "still names" "$o"
# no swap line in vfstab: nothing added (the administrator's choice)
printf '/dev/dsk/c6d0s1\t/dev/rdsk/c6d0s1\t/\tufs\t1\tno\t-\n' | vfstab
echo "/dev/dsk/ced0s2 0 20476" | areas
run start > /dev/null
same "no swap line: nothing" "" "$(cat "$T/calls")"
# a stale line for another slice number than the boot area's: not taken
printf '/dev/dsk/c6d0s3\t-\t-\tswap\t-\tno\t-\n' | vfstab
echo "/dev/dsk/ced0s2 0 20476" | areas
o=$(run start)
same "other slice: nothing" "" "$(cat "$T/calls")"
expect "other slice: said" "swap: /dev/dsk/c6d0s3: not added: not on the root disk, ced0" "$o"
# the boot area not on the root disk: not taken
printf '%s\n' "$STOCK" | vfstab
echo "/dev/dsk/c8d0s2 0 20476" | areas
o=$(run start)
same "area off the root disk: nothing" "" "$(cat "$T/calls")"
expect "area off the root disk: said" "swap: /dev/dsk/c6d0s2: not added: not on the root disk, ced0" "$o"
# a 68040/68060 kernel whose boot area fills the slice: nothing to add, the
# name still said
echo dsk/ced0s1 > "$T/root"
echo "UNIX_System_V box 4.0 2.1c 0800430 Amiga (Unlimited) 68060-261101-56 m68k" > "$T/uname"
touch "$T/k46"
echo "/dev/dsk/ced0s2 0 102400" | areas
o=$(run start)
same "k46 full slice: nothing" "" "$(cat "$T/calls")"
expect "k46 full slice: said" "swap: /dev/dsk/ced0s2: vfstab still names /dev/dsk/c6d0s2" "$o"
rm -f "${T:?}/uname" "${T:?}/k46"
echo dsk/c8d0s1 > "$T/root"
: | areas
# marked otherdisk (one option of several): added
printf '/dev/dsk/c6d0s2\t-\t-\tswap\t-\tno\tro,otherdisk\n' | vfstab
o=$(run start)
same "otherdisk: added" "-a /dev/dsk/c6d0s2 0 102400" "$(cat "$T/calls")"
refuse "otherdisk: no refusal" "not added" "$o"
# a word like it is not the mark
printf '/dev/dsk/c6d0s2\t-\t-\tswap\t-\tno\totherdisks\n' | vfstab
: | areas
run start > /dev/null
same "otherdisks: not the mark" "" "$(cat "$T/calls")"
# the root disk not known (devnm names nothing): no slice without the mark
: > "$T/root"
printf '%s\n' "$STOCK" | vfstab
o=$(run start)
same "root unknown: nothing" "" "$(cat "$T/calls")"
expect "root unknown: said" "swap: /dev/dsk/c6d0s2: not added: the root disk is not known" "$o"
# a file needs no mark, wherever it is
dd if=/dev/zero of="$T/more" bs=512 count=32 2> /dev/null
printf '%s/more\t-\t-\tswap\t-\tno\t-\n' "$T" | vfstab
run start > /dev/null
same "root unknown, a file: added" "-a $T/more 0 32" "$(cat "$T/calls")"
rm -f "${T:?}/root" "${T:?}/more"

# swap files: the stock two when present, and a vfstab file line; the
# slices first, so that the partition has the kernel's memory first
dd if=/dev/zero of="$T/SWAPFILE" bs=512 count=64 2> /dev/null
dd if=/dev/zero of="$T/more" bs=512 count=32 2> /dev/null
printf '%s/SWAPFILE\t-\t-\tswap\t-\tno\t-\n%s/more\t-\t-\tswap\t-\tno\t-\n%s\n' "$T" "$T" "$STOCK" | vfstab
: | areas
o=$(run start)
same "files: each once, after the slice" "-a /dev/dsk/c6d0s2 0 102400
-a $T/more 0 32
-a $T/SWAPFILE 0 64" "$(cat "$T/calls")"
expect "files: said" "Added swap file $T/more, 32 blocks at 0." "$o"
# a vfstab line naming nothing
printf '/nowhere/swapfile\t-\t-\tswap\t-\tno\t-\n' | vfstab
rm -f "${T:?}/SWAPFILE"
run start > /dev/null
expect "missing: logged" "swap: /nowhere/swapfile: no such file or slice; left" "$(cat "$T/rc.log")"

# commented and other lines are not swap
printf '#/dev/dsk/c6d0s2\t-\t-\tswap\t-\tno\t-\n/dev/dsk/c6d0s1\t/dev/rdsk/c6d0s1\t/\tufs\t1\tyes\t-\n' | vfstab
run start > /dev/null
same "comments and ufs: nothing" "" "$(cat "$T/calls")"

# the size list (rc.conf swap_add): the 50 MiB slice c6d0s2, the 030
# kernel's 20476-block area from 0
printf '%s\n' "$STOCK" | vfstab
: > "$T/rc.conf"
# no swap_add, a 68030 kernel with the guard: all
echo "/dev/dsk/c6d0s2 0 20476" | areas
o=$(run start)
same "no swap_add, guard: the slice's end" "-a /dev/dsk/c6d0s2 20480 81920" "$(cat "$T/calls")"
expect "no swap_add, guard: the size logged" "swap: added /dev/dsk/c6d0s2 20480 81920 (slice tail, swap_add all)" "$(cat "$T/rc.log")"
refuse "no swap_add, guard: no line" "no guard" "$o"
# no guard (no marker, or not its value: another kernel's namelist): 30
echo 12345678 > "$T/adb.swg_magic"
echo "/dev/dsk/c6d0s2 0 20476" | areas
o=$(run start)
same "no swap_add, no guard: 30 MiB in all" "-a /dev/dsk/c6d0s2 20480 40960" "$(cat "$T/calls")"
expect "no swap_add, no guard: said" "swap: the kernel has no guard against a swap area too large for its memory: 30 MiB a slice in all" "$o"
expect "no swap_add, no guard: logged" "swap: the kernel has no guard against a swap area too large for its memory" "$(cat "$T/rc.log")"
rm -f "${T:?}/adb.swg_magic"
echo "/dev/dsk/c6d0s2 0 20476" | areas
run start > /dev/null
same "no swap_add, no marker: 30" "-a /dev/dsk/c6d0s2 20480 40960" "$(cat "$T/calls")"
echo "/dev/dsk/c6d0s2 0 20476" | areas
ADB="$T/noadb" run start > /dev/null
same "no swap_add, no adb: 30" "-a /dev/dsk/c6d0s2 20480 40960" "$(cat "$T/calls")"
# a list on a kernel with no guard: 30 still (a fallback kernel, the list
# set for another)
echo "swap_add=384" > "$T/rc.conf"
echo "/dev/dsk/c6d0s2 0 20476" | areas
o=$(run start)
same "swap_add 384, no guard: 30" "-a /dev/dsk/c6d0s2 20480 40960" "$(cat "$T/calls")"
expect "swap_add 384, no guard: said" "swap: the kernel has no guard" "$o"
: > "$T/rc.conf"
# a 68060 kernel the same: the guard, all; without (cuts before
# 68060-261101-56), 30 in all, which its 30 MiB boot area already is
echo "UNIX_System_V box 4.0 2.1c 0800430 Amiga (Unlimited) 68060-261106-64 m68k" > "$T/uname"
touch "$T/k46"
echo 53574721 > "$T/adb.swg_magic"
echo "/dev/dsk/c6d0s2 0 40960" | areas
o=$(run start)
same "no swap_add, 68060 guard: all" "-a /dev/dsk/c6d0s2 40960 61440" "$(cat "$T/calls")"
refuse "no swap_add, 68060 guard: no line" "no guard" "$o"
rm -f "${T:?}/adb.swg_magic"
echo "/dev/dsk/c6d0s2 0 40960" | areas
o=$(run start)
same "no swap_add, 68060 no guard: 30" "-a /dev/dsk/c6d0s2 40960 20480" "$(cat "$T/calls")"
expect "no swap_add, 68060 no guard: said" "swap: the kernel has no guard" "$o"
rm -f "${T:?}/uname" "${T:?}/k46"
echo 53574721 > "$T/adb.swg_magic"
echo "swap_add=30" > "$T/rc.conf"
echo "/dev/dsk/c6d0s2 0 20476" | areas
run start > /dev/null
same "30: 61440 blocks in all" "-a /dev/dsk/c6d0s2 20480 40960" "$(cat "$T/calls")"
# no area listed: 30 MiB from block 0
: | areas
run start > /dev/null
same "30, no area: from 0" "-a /dev/dsk/c6d0s2 0 61440" "$(cat "$T/calls")"
# a size past the slice's end is the end
echo "swap_add=200" > "$T/rc.conf"
echo "/dev/dsk/c6d0s2 0 20476" | areas
run start > /dev/null
same "200 MiB: the slice's end" "-a /dev/dsk/c6d0s2 20480 81920" "$(cat "$T/calls")"
# a size inside the kernel's area adds nothing, and the next is tried
echo "swap_add=10 30" > "$T/rc.conf"
echo "/dev/dsk/c6d0s2 0 20476" | areas
run start > /dev/null
same "10 inside the area: 30 next" "-a /dev/dsk/c6d0s2 20480 40960" "$(cat "$T/calls")"
# the guard: all refused, 48 refused, 30 taken; each said in rc.log
echo "swap_add=all 48 30" > "$T/rc.conf"
echo 50000 > "$T/max"
echo "/dev/dsk/c6d0s2 0 20476" | areas
o=$(run start)
same "all 48 30: stepped down" "-a /dev/dsk/c6d0s2 20480 81920
-a /dev/dsk/c6d0s2 20480 77824
-a /dev/dsk/c6d0s2 20480 40960" "$(cat "$T/calls")"
expect "all 48 30: the refusal logged" "swap: swap -a /dev/dsk/c6d0s2 20480 81920 failed: SC_ADD failed swap: Not enough space" "$(cat "$T/rc.log")"
expect "all 48 30: the size used logged" "swap: added /dev/dsk/c6d0s2 20480 40960 (slice tail, swap_add 30)" "$(cat "$T/rc.log")"
expect "all 48 30: the refusal said" "failed: SC_ADD failed swap: Not enough space" "$o"
expect "all 48 30: less than asked said" "swap: /dev/dsk/c6d0s2: 20 of 40 MiB added; the kernel refused more for want of memory" "$o"
expect "all 48 30: less than asked logged" "swap: /dev/dsk/c6d0s2: 20 of 40 MiB added; the kernel refused more for want of memory" "$(cat "$T/rc.log")"
refuse "68030: no figure" "at most" "$o"
# the refusal's text on standard output alone still steps down
cp "$T/bin/swap" "$T/swap.real"
printf '#!/bin/sh\ncase "$1" in -a) if [ "$4" -gt 50000 ]; then echo "-a $2 $3 $4" >> %s/calls; echo "swap: Not enough space"; exit 2; fi ;; esac\nexec %s/swap.real "$@"\n' "$T" "$T" > "$T/bin/swap"
rm -f "${T:?}/max"
echo "/dev/dsk/c6d0s2 0 20476" | areas
run start > /dev/null
same "stdout text: stepped down" "-a /dev/dsk/c6d0s2 20480 81920
-a /dev/dsk/c6d0s2 20480 77824
-a /dev/dsk/c6d0s2 20480 40960" "$(cat "$T/calls")"
cp "$T/swap.real" "$T/bin/swap"

# all fits: one try
rm -f "${T:?}/max"
echo "/dev/dsk/c6d0s2 0 20476" | areas
run start > /dev/null
same "all fits: one try" "-a /dev/dsk/c6d0s2 20480 81920" "$(cat "$T/calls")"
# every size refused: each tried once, then halves of the last down to 8 MiB
echo 1000 > "$T/max"
echo "swap_add=all 48 30 30 all" > "$T/rc.conf"
echo "/dev/dsk/c6d0s2 0 20476" | areas
o=$(run start)
same "all refused: each size once, then halves" "-a /dev/dsk/c6d0s2 20480 81920
-a /dev/dsk/c6d0s2 20480 77824
-a /dev/dsk/c6d0s2 20480 40960
-a /dev/dsk/c6d0s2 20480 20480" "$(cat "$T/calls")"
same "all refused: nothing added" "/dev/dsk/c6d0s2 0 20476" "$(cat "$T/areas")"
expect "all refused: said" "swap: /dev/dsk/c6d0s2: 0 of 40 MiB added; the kernel refused more for want of memory" "$o"
expect "all refused: logged" "swap: /dev/dsk/c6d0s2: 0 of 40 MiB added" "$(cat "$T/rc.log")"
# no list below the refused size: halves, whole MiB
echo 50000 > "$T/max"
echo "swap_add=all" > "$T/rc.conf"
echo "/dev/dsk/c6d0s2 0 20476" | areas
o=$(run start)
same "halved: the half taken" "-a /dev/dsk/c6d0s2 20480 81920
-a /dev/dsk/c6d0s2 20480 40960" "$(cat "$T/calls")"
expect "halved: said how" "Added swap slice tail /dev/dsk/c6d0s2, 40960 blocks at 20480 (stepped down)." "$o"
expect "halved: less said" "swap: /dev/dsk/c6d0s2: 20 of 40 MiB added" "$o"
# a size not below the last refused is not tried
echo "swap_add=48 all 30" > "$T/rc.conf"
echo "/dev/dsk/c6d0s2 0 20476" | areas
run start > /dev/null
same "larger after a refusal: skipped" "-a /dev/dsk/c6d0s2 20480 77824
-a /dev/dsk/c6d0s2 20480 40960" "$(cat "$T/calls")"
# the tries are bounded: 8 at most (an 8 GiB slice, nothing taken)
echo dsk/c7d0s1 > "$T/root"
printf '/dev/dsk/c7d0s2\t-\t-\tswap\t-\tno\t-\n' | vfstab
echo "swap_add=all" > "$T/rc.conf"
echo "/dev/dsk/c7d0s2 0 20476" | areas
echo 1 > "$T/max"
o=$(run start)
same "bounded: 8 tries, halving" "-a /dev/dsk/c7d0s2 20480 16756736
-a /dev/dsk/c7d0s2 20480 8378368
-a /dev/dsk/c7d0s2 20480 4188160
-a /dev/dsk/c7d0s2 20480 2093056
-a /dev/dsk/c7d0s2 20480 1046528
-a /dev/dsk/c7d0s2 20480 522240
-a /dev/dsk/c7d0s2 20480 260096
-a /dev/dsk/c7d0s2 20480 129024" "$(cat "$T/calls")"
expect "bounded: said" "swap: /dev/dsk/c7d0s2: 0 of 8182 MiB added" "$o"
# a 68030 kernel whose guard has the eighth rule (its symbol swg_keep, from
# cut -72): its limit read with adb (maxmem/32 MiB, maxmem in 2 KiB pages)
# is the next try, and the line says it
echo "UNIX_System_V box 4.0 2.1c 0800430 Amiga (Unlimited) 68030-261106-72 m68k" > "$T/uname"
echo 15021 > "$T/adb.maxmem"; echo 16384 > "$T/adb.physmem"; echo 0 > "$T/adb.swg_keep"
echo 53574721 > "$T/adb.swg_magic"
echo 1000000 > "$T/max"
echo "/dev/dsk/c7d0s2 0 20476" | areas
o=$(run start)
same "68030 -72 limit: tried next" "-a /dev/dsk/c7d0s2 20480 16756736
-a /dev/dsk/c7d0s2 20480 960512" "$(cat "$T/calls")"
expect "68030 -72 limit: added as" "Added swap slice tail /dev/dsk/c7d0s2, 960512 blocks at 20480 (the kernel's limit)." "$o"
expect "68030 -72 limit: said" "swap: /dev/dsk/c7d0s2: 469 of 8182 MiB added; the kernel refused more for want of memory (it takes at most 469 MiB per area with 29 MiB of pageable memory)" "$o"
expect "68030 -72 limit: logged" "(it takes at most 469 MiB per area with 29 MiB of pageable memory)" "$(cat "$T/rc.log")"
# 16 MiB (maxmem 7104): 222 MiB
echo 7104 > "$T/adb.maxmem"; echo 8192 > "$T/adb.physmem"
echo "/dev/dsk/c7d0s2 0 20476" | areas
o=$(run start)
same "68030 -72 at 16 MiB: 222" "-a /dev/dsk/c7d0s2 20480 16756736
-a /dev/dsk/c7d0s2 20480 454656" "$(cat "$T/calls")"
expect "68030 -72 at 16 MiB: said" "(it takes at most 222 MiB per area with 13 MiB of pageable memory)" "$o"
# the build number does not tell: a trial build without the symbol
echo "UNIX_System_V box 4.0 2.1c 0800430 Amiga (Unlimited) 68030-261105-98 m68k" > "$T/uname"
rm -f "${T:?}/adb.swg_keep"
echo "/dev/dsk/c7d0s2 0 20476" | areas
o=$(run start)
refuse "68030 without swg_keep: no figure" "at most" "$o"
# cut -71: the guard without the eighth rule: no figure, halves
echo "UNIX_System_V box 4.0 2.1c 0800430 Amiga (Unlimited) 68030-261103-71 m68k" > "$T/uname"
echo "/dev/dsk/c7d0s2 0 20476" | areas
o=$(run start)
same "68030 -71: halves" "-a /dev/dsk/c7d0s2 20480 16756736
-a /dev/dsk/c7d0s2 20480 8378368
-a /dev/dsk/c7d0s2 20480 4188160
-a /dev/dsk/c7d0s2 20480 2093056
-a /dev/dsk/c7d0s2 20480 1046528
-a /dev/dsk/c7d0s2 20480 522240" "$(cat "$T/calls")"
refuse "68030 -71: no figure" "at most" "$o"
# -72 with a namelist adb cannot read (maxmem over physmem): no figure
echo "UNIX_System_V box 4.0 2.1c 0800430 Amiga (Unlimited) 68030-261106-72 m68k" > "$T/uname"
echo 0 > "$T/adb.swg_keep"
echo 99999 > "$T/adb.maxmem"
echo "/dev/dsk/c7d0s2 0 20476" | areas
o=$(run start)
refuse "68030 -72 nonsense: no figure" "at most" "$o"
expect "68030 -72 nonsense: still said" "swap: /dev/dsk/c7d0s2: 255 of 8182 MiB added" "$o"
# swg_keep with no marker (another kernel's namelist): no guard, 30
rm -f "${T:?}/adb.swg_magic"
echo 15021 > "$T/adb.maxmem"
echo "/dev/dsk/c7d0s2 0 20476" | areas
o=$(run start)
same "68030 swg_keep, no marker: 30" "-a /dev/dsk/c7d0s2 20480 40960" "$(cat "$T/calls")"
refuse "68030 swg_keep, no marker: no figure" "at most" "$o"
rm -f "${T:?}/uname" "${T:?}/adb.swg_keep"
echo 53574721 > "$T/adb.swg_magic"
# a 68060 kernel: its limit read with adb (maxmem/8 MiB) is the next try,
# and the line says it, with the pageable memory (maxmem 4 KiB pages)
touch "$T/k46"
echo "UNIX_System_V box 4.0 2.1c 0800430 Amiga (Unlimited) 68060-261031-94 m68k" > "$T/uname"
echo 3562 > "$T/adb.maxmem"; echo 4096 > "$T/adb.physmem"
echo 1000000 > "$T/max"
echo "/dev/dsk/c7d0s2 0 40960" | areas
o=$(run start)
same "68060 limit: tried next" "-a /dev/dsk/c7d0s2 40960 16736256
-a /dev/dsk/c7d0s2 40960 911360" "$(cat "$T/calls")"
expect "68060 limit: added as" "Added swap slice tail /dev/dsk/c7d0s2, 911360 blocks at 40960 (the kernel's limit)." "$o"
expect "68060 limit: said" "swap: /dev/dsk/c7d0s2: 445 of 8172 MiB added; the kernel refused more for want of memory (it takes at most 445 MiB per area with 13 MiB of pageable memory)" "$o"
expect "68060 limit: logged" "swap: /dev/dsk/c7d0s2: 445 of 8172 MiB added; the kernel refused more for want of memory (it takes at most 445 MiB per area with 13 MiB of pageable memory)" "$(cat "$T/rc.log")"
# the limit refused too (another limit bit first): halves of it
echo 500000 > "$T/max"
echo "/dev/dsk/c7d0s2 0 40960" | areas
run start > /dev/null
same "68060 limit refused: its half" "-a /dev/dsk/c7d0s2 40960 16736256
-a /dev/dsk/c7d0s2 40960 911360
-a /dev/dsk/c7d0s2 40960 454656" "$(cat "$T/calls")"
# adb gives nonsense (maxmem over physmem: no symbol table): no figure
echo 999999 > "$T/adb.maxmem"
echo 9000000 > "$T/max"
echo "/dev/dsk/c7d0s2 0 40960" | areas
o=$(run start)
expect "nonsense maxmem: still said" "swap: /dev/dsk/c7d0s2: 4086 of 8172 MiB added; the kernel refused more for want of memory" "$o"
refuse "nonsense maxmem: no figure" "at most" "$o"
# no adb: the guard unseen, so 30 (the limit is not read either)
echo 3562 > "$T/adb.maxmem"
echo "/dev/dsk/c7d0s2 0 40960" | areas
o=$(ADB="$T/noadb" run start)
same "no adb: 30" "-a /dev/dsk/c7d0s2 40960 20480" "$(cat "$T/calls")"
refuse "no adb: no figure" "at most" "$o"
# what fits whole: no line
rm -f "${T:?}/max"
echo "/dev/dsk/c7d0s2 0 40960" | areas
o=$(run start)
refuse "fits: no line" "MiB added" "$o"
rm -f "${T:?}/k46" "${T:?}/uname" "${T:?}/adb.maxmem" "${T:?}/adb.physmem"
# a file refused: halves of it
dd if=/dev/zero of="$T/SWAPFILE" bs=512 count=1 seek=65535 2> /dev/null
: > "$T/vfstab"
: | areas
echo 40000 > "$T/max"
o=$(run start)
same "file refused: halves" "-a $T/SWAPFILE 0 65536
-a $T/SWAPFILE 0 32768" "$(cat "$T/calls")"
expect "file refused: said" "swap: $T/SWAPFILE: 16 of 32 MiB added" "$o"
rm -f "${T:?}/max" "${T:?}/SWAPFILE"
rm -f "${T:?}/root"
printf '%s\n' "$STOCK" | vfstab
# a 48 that ends where all does (a 40 MiB slice) is not tried again
printf '/dev/dsk/c6d0s3\t-\t-\tswap\t-\tno\t-\n' | vfstab
echo 1000 > "$T/max"
echo "swap_add=all 48 10" > "$T/rc.conf"
: | areas
run start > /dev/null
same "48 = all: not again" "-a /dev/dsk/c6d0s3 0 40000
-a /dev/dsk/c6d0s3 0 20480" "$(cat "$T/calls")"
rm -f "${T:?}/max"
# another failure ends it: no step down
printf '%s\n' "$STOCK" | vfstab
echo "swap_add=all 30" > "$T/rc.conf"
printf '/dev/dsk/c6d0s2 0 20476\n/dev/dsk/c6d0s2 30000 100\n' | areas
run start > /dev/null
same "two areas: left" "" "$(cat "$T/calls")"
echo "/dev/dsk/c6d0s2 0 20476" | areas
cp "$T/bin/swap" "$T/swap.real"
printf '#!/bin/sh\ncase "$1" in -a) echo "-a $2 $3 $4" >> %s/calls; echo "/usr/sbin/swap: Invalid argument" >&2; exit 1 ;; esac\nexec %s/swap.real "$@"\n' "$T" "$T" > "$T/bin/swap"
o=$(run start)
same "EINVAL: no step down" "-a /dev/dsk/c6d0s2 20480 81920" "$(cat "$T/calls")"
expect "EINVAL: said" "swap: /dev/dsk/c6d0s2: 40 MiB at block 20480 not added: /usr/sbin/swap: Invalid argument" "$o"
expect "EINVAL: logged" "swap: /dev/dsk/c6d0s2: 40 MiB at block 20480 not added: /usr/sbin/swap: Invalid argument" "$(cat "$T/rc.log")"
refuse "EINVAL: no page size" "page size" "$o"
cp "$T/swap.real" "$T/bin/swap"
# a bad entry is said and skipped
echo "swap_add=lots 30" > "$T/rc.conf"
echo "/dev/dsk/c6d0s2 0 20476" | areas
run start > /dev/null
same "bad entry: skipped" "-a /dev/dsk/c6d0s2 20480 40960" "$(cat "$T/calls")"
expect "bad entry: logged" "swap: swap_add: lots is neither all nor a size in MiB; skipped" "$(cat "$T/rc.log")"
ls "$T"/swap.[0-9]* > /dev/null 2>&1 && bad "an error file was left" || ok

# the page size: the kernel's amix_pagesize, read with the guard's marker,
# else the CPU in the build id. $T/k46 makes the fake swap -l list half, as
# the stock one does on a kernel with 4 KiB pages
echo "swap_add=all" > "$T/rc.conf"
U30="UNIX_System_V box 4.0 2.1c 0800430 Amiga (Unlimited) 68030-261202-1 m68k"
U60="UNIX_System_V box 4.0 2.1c 0800430 Amiga (Unlimited) 68060-261202-1 m68k"
# a 68030 kernel with the symbol, 2 KiB pages: as by its CPU
echo "$U30" > "$T/uname"
echo 2048 > "$T/adb.amix_pagesize"
echo "/dev/dsk/c6d0s2 0 20476" | areas
run start > /dev/null
same "68030, amix_pagesize 2048: the tail as listed" "-a /dev/dsk/c6d0s2 20480 81920" "$(cat "$T/calls")"
# a 68060 kernel with the symbol, 4 KiB pages: as by its CPU
echo "$U60" > "$T/uname"
echo 4096 > "$T/adb.amix_pagesize"
touch "$T/k46"
echo "/dev/dsk/c6d0s2 0 40960" | areas
run start > /dev/null
same "68060, amix_pagesize 4096: the tail past its real length" "-a /dev/dsk/c6d0s2 40960 61440" "$(cat "$T/calls")"
# a 68030 kernel with 4 KiB pages: its 40960-block area listed 20480; the
# symbol doubles it as on a 68060
echo "$U30" > "$T/uname"
echo "/dev/dsk/c6d0s2 0 40960" | areas
o=$(run start)
same "68030 4 KiB: the tail past its real length" "-a /dev/dsk/c6d0s2 40960 61440" "$(cat "$T/calls")"
expect "68030 4 KiB: said" "Added swap slice tail /dev/dsk/c6d0s2, 61440 blocks at 40960 (swap_add all)." "$o"
refuse "68030 4 KiB: nothing more said" "not added" "$o"
# the same kernel read by its CPU alone (no symbol): the tail asked inside
# the boot area, refused as one the kernel has (EEXIST): said with the page
# size used, not stepped down
rm -f "${T:?}/adb.amix_pagesize"
echo "/dev/dsk/c6d0s2 0 40960" | areas
o=$(run start)
same "68030 4 KiB by CPU: one try" "-a /dev/dsk/c6d0s2 20480 81920" "$(cat "$T/calls")"
expect "68030 4 KiB by CPU: the refusal said" "swap -a /dev/dsk/c6d0s2 20480 81920 failed: /usr/sbin/swap: File exists" "$o"
expect "68030 4 KiB by CPU: the line" "swap: /dev/dsk/c6d0s2: 40 MiB at block 20480 not added: /usr/sbin/swap: File exists; it overlaps an area the kernel has (page size 2048, from uname)" "$o"
expect "68030 4 KiB by CPU: logged" "it overlaps an area the kernel has (page size 2048, from uname)" "$(cat "$T/rc.log")"
refuse "68030 4 KiB by CPU: not for want of memory" "want of memory" "$o"
same "68030 4 KiB by CPU: nothing added" "/dev/dsk/c6d0s2 0 40960" "$(cat "$T/areas")"
# the symbol without the guard's marker (another kernel's namelist): not
# believed; no guard either, so 30 MiB in all, from the listed length
echo 4096 > "$T/adb.amix_pagesize"
rm -f "${T:?}/adb.swg_magic" "${T:?}/k46"
echo "/dev/dsk/c6d0s2 0 20476" | areas
run start > /dev/null
same "amix_pagesize, no marker: by CPU" "-a /dev/dsk/c6d0s2 20480 40960" "$(cat "$T/calls")"
echo 53574721 > "$T/adb.swg_magic"
# a value that is no page size: by CPU
echo 1234 > "$T/adb.amix_pagesize"
echo "/dev/dsk/c6d0s2 0 20476" | areas
run start > /dev/null
same "amix_pagesize 1234: by CPU" "-a /dev/dsk/c6d0s2 20480 81920" "$(cat "$T/calls")"
# the limit on a 68030 kernel with 4 KiB pages and the eighth rule: maxmem
# in 4 KiB pages, maxmem/8 MiB (a 32 MB machine: maxmem 7510, 938 MiB with
# 29 MiB of pageable memory)
echo 4096 > "$T/adb.amix_pagesize"
touch "$T/k46"
echo 0 > "$T/adb.swg_keep"
echo 7510 > "$T/adb.maxmem"; echo 8192 > "$T/adb.physmem"
echo 2000000 > "$T/max"
echo dsk/c7d0s1 > "$T/root"
printf '/dev/dsk/c7d0s2\t-\t-\tswap\t-\tno\t-\n' | vfstab
echo "/dev/dsk/c7d0s2 0 40960" | areas
o=$(run start)
same "68030 4 KiB limit: tried next" "-a /dev/dsk/c7d0s2 40960 16736256
-a /dev/dsk/c7d0s2 40960 1921024" "$(cat "$T/calls")"
expect "68030 4 KiB limit: said" "swap: /dev/dsk/c7d0s2: 938 of 8172 MiB added; the kernel refused more for want of memory (it takes at most 938 MiB per area with 29 MiB of pageable memory)" "$o"
# the same machine's kernel with 2 KiB pages (maxmem 15021): 469, as before
echo 2048 > "$T/adb.amix_pagesize"
rm -f "${T:?}/k46"
echo 15021 > "$T/adb.maxmem"; echo 16384 > "$T/adb.physmem"
echo "/dev/dsk/c7d0s2 0 20476" | areas
o=$(run start)
expect "68030 2 KiB limit: as before" "(it takes at most 469 MiB per area with 29 MiB of pageable memory)" "$o"
rm -f "${T:?}/root" "${T:?}/max" "${T:?}/uname" "${T:?}/adb.amix_pagesize" "${T:?}/adb.swg_keep" "${T:?}/adb.maxmem" "${T:?}/adb.physmem"
printf '%s\n' "$STOCK" | vfstab

# stop: the files go, then every area after the first
printf '/dev/dsk/c6d0s2 0 20476\n/dev/dsk/c6d0s2 20480 81920\n%s/more 0 32\n' "$T" | areas
run stop > /dev/null
same "stop: the file, then the tail" "-d $T/more 0
-d /dev/dsk/c6d0s2 20480" "$(cat "$T/calls")"
same "stop: the boot area stays" "/dev/dsk/c6d0s2 0 20476" "$(cat "$T/areas")"

same "usage" "1" "$(env RC_SUBR="$here/rc.subr" $SH "$here/swap" 2>/dev/null; echo $?)"

echo "test-swap: $pass passed, $fail failed ($SH)"
[ "$fail" -eq 0 ]
