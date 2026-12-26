#!/bin/sh
# test-mountfsys.sh -- host tests of the mount step's guard against a scratch
# vfstab, a fake kbootset (its cards in a file), a fake devnm (the root's
# name in a file) and a fake mountall (it keeps the table it was given).
#
#   sh userland/base/rc/test-mountfsys.sh [shell]     (default sh)
#
# MIT licence, see LICENSE at the top of the repository.
set -u
here=$(cd "$(dirname "$0")" && pwd)
SH=${1:-sh}
T=$(mktemp -d "${TMPDIR:-/tmp}/test-mountfsys.XXXXXX")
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

mkdir -p "$T/bin" "$T/etc"
# kbootset cards: $T/cur, as the box prints it; no $T/cur = no kinfo (1)
cat > "$T/bin/kbootset" <<EOF
#!/bin/sh
[ "\$1" = cards ] || exit 2
[ -f $T/cur ] || { echo "kbootset: no kinfo record at /dev/kinfo: the kernel's sd cards are unknown" >&2; exit 1; }
cat $T/cur
EOF
# devnm /: $T/root, as the box prints it; no $T/root = not found (1)
cat > "$T/bin/devnm" <<EOF
#!/bin/sh
[ -f $T/root ] || exit 1
echo "\$(cat $T/root) \$1"
EOF
# mountall [-l] [table]: its arguments in $T/calls, the table in $T/read
cat > "$T/bin/mountall" <<EOF
#!/bin/sh
echo "mountall \$*" >> $T/calls
for a; do t=\$a; done
case "\$t" in -l) t=$T/etc/vfstab ;; esac
cp "\$t" $T/read
EOF
chmod +x "$T/bin/"*

D=$T/etc/amix
vfstab() { cat > "$T/etc/vfstab"; }
run() { # run [accept]: the step, its output
	: > "$T/calls"
	: > "$T/rc.log"
	rm -f "${T:?}/read"
	env RC_SUBR="$here/rc.subr" RC_LOG="$T/rc.log" RC_CONF="$T/rc.conf" RC_RUN="$T" \
	    MG_VFSTAB="$T/etc/vfstab" MG_DIR="$D" MG_USR="$T" KBOOTSET="$T/bin/kbootset" \
	    MOUNTALL="$T/bin/mountall" MG_DEVNM="$T/bin/devnm" $SH "$here/mountfsys" "$@" 2>&1
}
# the file's time put back an hour, so an edit after it is newer
older() { touch -t "$(date -d '1 hour ago' +%Y%m%d%H%M.%S 2>/dev/null || date -v-1H +%Y%m%d%H%M.%S)" "$@"; }

GAYLE='card 0: c0-c7 mobo:gayle'
# an A4091 fitted: it takes card 0, the IDE moves to card 1
FITTED='card 0: c0-c7 zorro:0202:54 base 0x40000000
card 1: c8-cf mobo:gayle'
HOME='/dev/dsk/c6d0s4	/dev/rdsk/c6d0s4	/home	ufs	2	yes	-'
STOCK='#device         device          mount   FS      fsck    mount   mount
#to mount       to fsck         point   type    pass    at boot options
/dev/dsk/c6d0s1	/dev/rdsk/c6d0s1	/	ufs	1	no	-
/dev/dsk/c6d0s2	-	-	swap	-	no	-
'"$HOME"

# the first boot: no record; it is written, nothing held, mountall reads
# the whole vfstab through the step's table
echo "$GAYLE" > "$T/cur"
printf '%s\n' "$STOCK" | vfstab
o=$(run start)
same "first: recorded" "$GAYLE" "$(cat "$D/cards" 2>/dev/null)"
same "first: mountall" "mountall -l $D/vfstab.boot" "$(cat "$T/calls")"
same "first: the whole table" "$(cat "$T/etc/vfstab")" "$(cat "$T/read")"
same "first: nothing said" "" "$o"
refuse "first: nothing held" "x" "$(test -f "$D/cards.held" && echo x)"
expect "first: logged" "mount: the controller cards recorded" "$(cat "$T/rc.log")"

# the same cards: everything mounted, nothing said
o=$(run start)
same "same: the whole table" "$(cat "$T/etc/vfstab")" "$(cat "$T/read")"
same "same: nothing said" "" "$o"

# an A4091 fitted: the root disk is ced0 now, vfstab's c6d0s4 names card 0
# unit 6, the A4091's: /home held, its new name said, the rest mounted
echo "$FITTED" > "$T/cur"
o=$(run start)
same "fitted: /home left out" "$(printf '%s\n' "$STOCK" | grep -v /home)" "$(cat "$T/read")"
expect "fitted: said" "mount: /home: not mounted: vfstab still names /dev/dsk/c6d0s4; this disk is now /dev/dsk/ced0s4; write the new name (the controller cards changed since the last boot: card 0 was mobo:gayle, now zorro:0202:54 base 0x40000000)" "$o"
expect "fitted: counted" "mount: 1 vfstab line(s) not mounted: the controller cards changed since the last boot" "$o"
expect "fitted: logged" "mount: /home: not mounted: vfstab still names /dev/dsk/c6d0s4" "$(cat "$T/rc.log")"
same "fitted: held" "$HOME" "$(cat "$D/cards.held")"
same "fitted: the record kept" "$GAYLE" "$(cat "$D/cards")"
same "fitted: vfstab not written" "$(printf '%s\n' "$STOCK")" "$(cat "$T/etc/vfstab")"

# the next boot, nothing edited: held again; its file not written anew
older "$D/cards.held" "$T/etc/vfstab"
cp -p "$D/cards.held" "$T/held.before"
o=$(run start)
expect "again: held" "mount: /home: not mounted: vfstab still names /dev/dsk/c6d0s4" "$o"
refuse "again: not newer" "x" "$(find "$D/cards.held" -newer "$T/held.before" | sed 's/.*/x/')"

# vfstab edited after the guard spoke (the new name): mounted, the new
# numbering recorded, nothing held
older "$D/cards.held"
printf '%s\n' "$STOCK" | sed 's:^/dev/dsk/c6d0s4	/dev/rdsk/c6d0s4:/dev/dsk/ced0s4	/dev/rdsk/ced0s4:' | vfstab
o=$(run start)
expect "edited: /home mounted" "/dev/dsk/ced0s4	/dev/rdsk/ced0s4	/home" "$(cat "$T/read")"
expect "edited: said" "mount: /etc/vfstab was edited after lines were held: the cards as they are now are recorded" "$o"
same "edited: recorded" "$FITTED" "$(cat "$D/cards")"
refuse "edited: nothing held" "x" "$(test -f "$D/cards.held" && echo x)"
o=$(run start)
same "edited, next boot: quiet" "" "$o"
same "edited, next boot: all" "$(cat "$T/etc/vfstab")" "$(cat "$T/read")"

# the clock hours ahead when the lines were held (before the boot's time
# sync): an edit made after it, at the right time, is older than the held
# file and still taken; a vfstab only touched is not an edit
echo "$GAYLE" > "$T/cur"
echo "$GAYLE" > "$D/cards"
printf '%s\n' "$STOCK" | vfstab
run start > /dev/null
echo "$FITTED" > "$T/cur"
o=$(run start)
expect "skew: held" "mount: /home: not mounted: vfstab still names /dev/dsk/c6d0s4" "$o"
same "skew: vfstab as held" "$(cat "$T/etc/vfstab")" "$(cat "$D/cards.vfstab")"
touch -t "$(date -d '7 hours' +%Y%m%d%H%M.%S 2>/dev/null || date -v+7H +%Y%m%d%H%M.%S)" "$D/cards.held" "$D/cards.seen" "$D/cards.vfstab"
touch "$T/etc/vfstab"
o=$(run start)
expect "touched: held again" "mount: /home: not mounted: vfstab still names /dev/dsk/c6d0s4" "$o"
same "touched: record kept" "$GAYLE" "$(cat "$D/cards")"
printf '%s\n' "$STOCK" | sed 's:c6d0s4:ced0s4:g' | vfstab
o=$(run start)
expect "skew: edit taken" "mount: /etc/vfstab was edited after lines were held" "$o"
expect "skew: /home mounted" "/dev/dsk/ced0s4	/dev/rdsk/ced0s4	/home" "$(cat "$T/read")"
same "skew: recorded" "$FITTED" "$(cat "$D/cards")"
refuse "skew: nothing kept" "x" "$(test -f "$D/cards.held" || test -f "$D/cards.vfstab" && echo x)"

# two stale lines, one edited: the edited one mounted, the other held word
# for word until it is changed or removed
echo "$GAYLE" > "$T/cur"
echo "$GAYLE" > "$D/cards"
DATA='/dev/dsk/c5d0s1	/dev/rdsk/c5d0s1	/data	ufs	2	yes	-'
printf '%s\n%s\n' "$STOCK" "$DATA" | vfstab
run start > /dev/null
echo "$FITTED" > "$T/cur"
o=$(run start)
expect "two: /home held" "mount: /home: not mounted" "$o"
expect "two: /data held" "mount: /data: not mounted: vfstab still names /dev/dsk/c5d0s1; this disk is now /dev/dsk/cdd0s1" "$o"
older "$D/cards.held"
printf '%s\n%s\n' "$STOCK" "$DATA" | sed 's:c6d0s4:ced0s4:g' | vfstab
o=$(run start)
expect "one edited: /home mounted" "/home" "$(cat "$T/read")"
refuse "one edited: /data not read" "/data" "$(cat "$T/read")"
expect "one edited: /data still held" "mount: /data: not mounted: vfstab names /dev/dsk/c5d0s1, held since the controller cards changed; write the disk's name as the cards are now (kbootset cards), or remove the line" "$o"
same "one edited: recorded" "$FITTED" "$(cat "$D/cards")"
same "one edited: held" "$DATA" "$(cat "$D/cards.held")"
o=$(run start)
expect "one edited, next boot: /data held" "mount: /data: not mounted" "$o"
printf '%s\n' "$STOCK" | sed 's:c6d0s4:ced0s4:g' | vfstab
o=$(run start)
same "removed: quiet" "" "$o"
refuse "removed: nothing held" "x" "$(test -f "$D/cards.held" && echo x)"

# an unrelated vfstab edit made before the change accepts nothing: no line
# was held when it was made
echo "$GAYLE" > "$T/cur"
echo "$GAYLE" > "$D/cards"
printf '%s\n' "$STOCK" | vfstab
older "$D/cards"
printf '%s\n/dev/dsk/c6d0s5\t/dev/rdsk/c6d0s5\t/tmp\tufs\t2\tyes\t-\n' "$STOCK" | vfstab
echo "$FITTED" > "$T/cur"
o=$(run start)
expect "edit before: /home held" "mount: /home: not mounted" "$o"
expect "edit before: /tmp held" "mount: /tmp: not mounted" "$o"
same "edit before: record kept" "$GAYLE" "$(cat "$D/cards")"

# a line held under one change, an edit, then the cards change again: the
# edit does not accept the second numbering
older "$D/cards.held"
printf '%s\n' "$STOCK" | vfstab
echo 'card 0: c0-c7 zorro:0202:54 base 0x40000000
card 1: c8-cf zorro:0202:54 base 0x40100000
card 2: c10-c17 mobo:gayle' > "$T/cur"
o=$(run start)
expect "second change: held" "mount: /home: not mounted: vfstab still names /dev/dsk/c6d0s4; this disk is now /dev/dsk/c16d0s4" "$o"
same "second change: record kept" "$GAYLE" "$(cat "$D/cards")"

# by hand: accept lets every held line go
o=$(run accept)
expect "accept: said" "mount: the controller cards as they are now are recorded; no line is held" "$o"
refuse "accept: nothing held" "x" "$(test -f "$D/cards.held" && echo x)"
same "accept: no mountall" "" "$(cat "$T/calls")"
o=$(run start)
same "accepted: quiet" "" "$o"
expect "accepted: /home read" "/home" "$(cat "$T/read")"

# the cards change with no mount line on a changed card (a board added
# after the root's): recorded, said once
echo "$GAYLE" > "$T/cur"
echo "$GAYLE" > "$D/cards"
printf '%s\n' "$STOCK" | vfstab
printf '%s\ncard 1: c8-cf zorro:0202:54 base 0x40000000\n' "$GAYLE" > "$T/cur"
o=$(run start)
expect "added after: said" "mount: the controller cards changed; no mount line is on a changed card: the new numbering is recorded" "$o"
same "added after: all read" "$(cat "$T/etc/vfstab")" "$(cat "$T/read")"
same "added after: recorded" "$(cat "$T/cur")" "$(cat "$D/cards")"

# the same controller kind at another base: a changed card; two of a kind
# now and the old one not among them: no new name, the way to fix said
printf 'card 0: c0-c7 zorro:0202:54 base 0x40000000\n' > "$D/cards"
printf 'card 0: c0-c7 zorro:0202:54 base 0x40100000\ncard 1: c8-cf zorro:0202:54 base 0x40200000\n' > "$T/cur"
o=$(run start)
expect "other base: held, no name" "mount: /home: not mounted: vfstab names /dev/dsk/c6d0s4; the controller cards changed since the last boot: card 0 was zorro:0202:54 base 0x40000000, now zorro:0202:54 base 0x40100000; write the disk's name as the cards are now (kbootset cards), or run \"sh /etc/init.d/MOUNTFSYS accept\" if the line is right as it stands" "$o"
run accept > /dev/null

# a card gone (the board removed): the line is held, "no card"
printf '%s\n' "$FITTED" > "$D/cards"
printf '%s\n' "$STOCK" | sed 's:c6d0s4:ced0s4:g' | vfstab
echo "$GAYLE" > "$T/cur"
o=$(run start)
expect "removed board: held" "mount: /home: not mounted: vfstab still names /dev/dsk/ced0s4; this disk is now /dev/dsk/c6d0s4; write the new name (the controller cards changed since the last boot: card 1 was mobo:gayle, now no card)" "$o"
run accept > /dev/null

# the lines the guard does not touch: comments, root, swap, not at boot,
# not a disk (nfs, proc), all passed as written whatever the cards
echo "$GAYLE" > "$D/cards"
cat > "$T/etc/vfstab" <<'EOF'
# a comment
/dev/dsk/c6d0s1	/dev/rdsk/c6d0s1	/	ufs	1	no	-
/dev/dsk/c6d0s2	-	-	swap	-	no	-
/dev/dsk/c6d0s5	/dev/rdsk/c6d0s5	/spare	ufs	2	no	-
host:/export	-	/net	nfs	-	yes	-
proc	-	/proc	proc	-	no	-
EOF
echo "$FITTED" > "$T/cur"
o=$(run start)
same "untouched: all read" "$(cat "$T/etc/vfstab")" "$(cat "$T/read")"
refuse "untouched: none held" "not mounted" "$o"
run accept > /dev/null

# no kinfo record: kbootset fails; mounted as stock, said
rm -f "$T/cur"
printf '%s\n' "$STOCK" | vfstab
o=$(run start)
same "no kinfo: stock mountall" "mountall -l" "$(cat "$T/calls")"
expect "no kinfo: said" "mount: the controller cards are not known (kbootset cards failed); vfstab's lines are mounted as they stand" "$o"
# no kbootset at all
o=$(env RC_SUBR="$here/rc.subr" RC_LOG="$T/rc.log" RC_RUN="$T" MG_VFSTAB="$T/etc/vfstab" MG_DIR="$D" \
    MG_USR="$T" KBOOTSET="$T/none" MOUNTALL="$T/bin/mountall" $SH "$here/mountfsys" start 2>&1)
expect "no kbootset: said" "mount: the controller cards are not known (no $T/none)" "$o"
# /usr/sbin missing: the stock check's line (init S not run: the path is
# the test's, and /etc/init is the box's)
echo "$GAYLE" > "$T/cur"
echo "$GAYLE" > "$D/cards"
o=$(env RC_SUBR="$here/rc.subr" RC_LOG="$T/rc.log" RC_RUN="$T" MG_VFSTAB="$T/etc/vfstab" MG_DIR="$D" \
    MG_USR="$T/nousr" KBOOTSET="$T/bin/kbootset" MOUNTALL="$T/bin/mountall" PATH="$T/bin:$PATH" \
    $SH -c "sed 's|/etc/init S|: init S|' '$here/mountfsys' > '$T/mf'; $SH '$T/mf' start" 2>&1)
expect "no /usr: stock line" "/usr sub-tree is not present - changing to single user mode" "$o"
# the step's own files only: the record and the table mountall read
same "own files" "cards
vfstab.boot" "$(ls "$D")"

# The lines on the root disk as devnm names it are never held. The Z3660's
# Zorro III base moved (another board layout): card 0 changed; the root
# disk's /home is mounted, a second disk's /data on that card held as before
SCSI='card 0: c0-c7 zorro:0202:54 base 0x40000000'
MOVED='card 0: c0-c7 zorro:0202:54 base 0x48000000'
DATA4='/dev/dsk/c4d0s1	/dev/rdsk/c4d0s1	/data	ufs	2	yes	-'
fresh() { # fresh <record> <now> <vfstab lines...>: a clean start
	rm -rf "${D:?}"
	mkdir -p "$D"
	echo "$1" > "$D/cards"
	echo "$2" > "$T/cur"
	shift 2
	printf '%s\n' "$@" | vfstab
}
fresh "$SCSI" "$MOVED" "$STOCK" "$DATA4"
echo /dev/dsk/c6d0s1 > "$T/root"
o=$(run start)
expect "root disk: /home mounted" "$HOME" "$(cat "$T/read")"
refuse "root disk: /home not held" "/home: not mounted" "$o"
expect "root disk: /data held" "mount: /data: not mounted: vfstab names /dev/dsk/c4d0s1; the controller cards changed since the last boot: card 0 was zorro:0202:54 base 0x40000000, now zorro:0202:54 base 0x48000000" "$o"
expect "root disk: counted" "mount: 1 vfstab line(s) not mounted" "$o"
same "root disk: held" "$DATA4" "$(cat "$D/cards.held")"
same "root disk: record kept" "$SCSI" "$(cat "$D/cards")"
same "root disk: vfstab not written" "$(printf '%s\n' "$STOCK" "$DATA4")" "$(cat "$T/etc/vfstab")"
# the next boot: /home again, /data still held
older "$D/cards.held" "$T/etc/vfstab"
o=$(run start)
expect "root disk, again: /home mounted" "$HOME" "$(cat "$T/read")"
expect "root disk, again: /data held" "mount: /data: not mounted" "$o"
refuse "root disk, again: /home not held" "/home: not mounted" "$o"

# only the root disk on the changed card: nothing held, the new base
# recorded, said once; the next boot is quiet
fresh "$SCSI" "$MOVED" "$STOCK"
o=$(run start)
same "root only: all read" "$(cat "$T/etc/vfstab")" "$(cat "$T/read")"
expect "root only: recorded" "mount: the controller cards changed; no mount line is on a changed card: the new numbering is recorded" "$o"
same "root only: record" "$MOVED" "$(cat "$D/cards")"
o=$(run start)
same "root only, again: quiet" "" "$o"

# held by an earlier revision (the root disk's /home in cards.held, vfstab
# not edited since): let go, the new base recorded, nothing kept held
fresh "$SCSI" "$MOVED" "$STOCK"
echo "$HOME" > "$D/cards.held"
echo "$MOVED" > "$D/cards.seen"
cp "$T/etc/vfstab" "$D/cards.vfstab"
o=$(run start)
refuse "held before: /home not held" "/home: not mounted" "$o"
expect "held before: /home mounted" "$HOME" "$(cat "$T/read")"
same "held before: record" "$MOVED" "$(cat "$D/cards")"
same "held before: own files" "cards
vfstab.boot" "$(ls "$D")"
# the cards as recorded and the line still in cards.held: mounted
fresh "$SCSI" "$SCSI" "$STOCK"
echo "$HOME" > "$D/cards.held"
o=$(run start)
refuse "held, same cards: /home not held" "/home: not mounted" "$o"
expect "held, same cards: /home mounted" "$HOME" "$(cat "$T/read")"

# devnm's other form (dsk/... without /dev/): the same
fresh "$SCSI" "$MOVED" "$STOCK" "$DATA4"
echo dsk/c6d0s1 > "$T/root"
o=$(run start)
refuse "dsk form: /home not held" "/home: not mounted" "$o"
expect "dsk form: /data held" "mount: /data: not mounted" "$o"

# renumbered (an A4091 fitted beside the IDE root): the root is ced0 now,
# vfstab's c6d0s4 names the A4091's unit 6: held as before
fresh "$GAYLE" "$FITTED" "$STOCK"
echo /dev/dsk/ced0s1 > "$T/root"
o=$(run start)
expect "renumbered: /home held" "mount: /home: not mounted: vfstab still names /dev/dsk/c6d0s4; this disk is now /dev/dsk/ced0s4" "$o"
# vfstab written with the new names: the root disk's lines mounted
fresh "$GAYLE" "$FITTED" "$(printf '%s\n' "$STOCK" | sed 's:c6d0:ced0:g')"
o=$(run start)
refuse "renamed by hand: /home not held" "/home: not mounted" "$o"
same "renamed by hand: record" "$FITTED" "$(cat "$D/cards")"

# no answer from devnm, or a root that is not a disk slice (a RAM disk):
# the root disk's lines held as any other
for r in none /dev/ram/0
do
	fresh "$SCSI" "$MOVED" "$STOCK"
	if [ $r = none ]
	then
		rm -f "${T:?}/root"
	else
		echo $r > "$T/root"
	fi
	o=$(run start)
	expect "root $r: /home held" "mount: /home: not mounted: vfstab names /dev/dsk/c6d0s4" "$o"
done
rm -f "${T:?}/root"

echo "test-mountfsys: $pass passed, $fail failed ($SH)"
[ $fail -eq 0 ]
