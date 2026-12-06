#!/bin/sh
# test-devnodes.sh -- host tests of the devnodes boot step against a scratch
# contents database, a fake ls (the nodes "there"), a fake kbootset and a
# fake mknod.
#
#   sh userland/base/rc/test-devnodes.sh [shell]     (default sh)
#
# MIT licence, see LICENSE at the top of the repository.
set -u
here=$(cd "$(dirname "$0")" && pwd)
SH=${1:-sh}
T=$(mktemp -d "${TMPDIR:-/tmp}/test-devnodes.XXXXXX")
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

R=$T/root
mkdir -p "$T/bin" "$R/dev"
# kbootset as C2-4 section 15 gives it
cat > "$T/bin/kbootset" <<'EOF'
#!/bin/sh
[ "$1" = major ] || exit 2
case "$2" in
z3660eth) echo "c 51" ;;
monsw) echo "c 52" ;;
ramdisk) echo "b 20" ;;
*) echo "kbootset: no major is registered to $2" >&2; exit 1 ;;
esac
EOF
# mkdir as the stock one: -p on a directory already there exits 2
printf '#!/bin/sh\nif [ "$1" = -p ]; then for d; do [ "$d" != -p ] && [ -d "$d" ] && { echo "mkdir: $d: File exists" >&2; exit 2; }; done; fi\nexec %s "$@"\n' "$(command -v mkdir)" > "$T/bin/mkdir"
chmod +x "$T/bin/mkdir"
# mknod: record the call, make a plain file (a real node needs root)
printf '#!/bin/sh\necho "$*" >> "%s/mknod.log"\n: > "$1"\n' "$T" > "$T/bin/mknod"
# ls -ld <path> ...: the nodes "there" are the lines of $T/nodes
# ("<path> <type> <major> <minor>"); any other path under the root is absent,
# and one outside it (the database) is the real ls's
cat > "$T/bin/ls" <<EOF
#!/bin/sh
o=\$1
shift
for p
do
	case "\$p" in
	"$R"/*) ;;
	*) $(command -v ls) "\$o" "\$p"; continue ;;
	esac
	l=\`grep "^\$p " "$T/nodes"\`
	if [ -n "\$l" ]
	then
		set -- \$l
		echo "\${2}rw-rw-rw-   1 root     sys       \$3,  \$4 Oct 31 12:00 \$1"
	else
		echo "\$p: No such file or directory" >&2
	fi
done
EOF
chmod +x "$T/bin/"*

db() { cat > "$T/contents"; }
there() { cat > "$T/nodes"; }
run() { # run <kbootset> [<script>]: the step (by hand, unless rc2's link is
	# given), its log in rc.log
	: > "$T/rc.log"
	: > "$T/mknod.log"
	env RC_SUBR="$here/rc.subr" RC_LOG="$T/rc.log" RC_KBOOTSET="$1" \
	    DEVNODES_DB="$T/contents" DEVNODES_ROOT="$R" DEVNODES_STAMP="$T/stamp" \
	    PATH="$T/bin:$PATH" $SH "${2:-$here/devnodes}" start 2>&1
}
K=$T/bin/kbootset

# the stock system's records and a driver package's, all there and right
db <<'EOF'
/dev d none 0755 root sys core
/dev/null c none 2 2 0666 root sys core
/dev/dsk/c6d0s0 b none 0 48 0600 root sys core
/dev/zen0 c z3660eth 51 0 0600 root sys zethdrv
/dev/console=/dev/syscon l none core
/etc/inittab f none 0664 root sys 1444 54673 690829200 core
/dev/ram0 b ramdisk 20 0 0600 root sys ramdisk
EOF
there <<EOF
$R/dev/null c 2 2
$R/dev/dsk/c6d0s0 b 0 48
$R/dev/zen0 c 51 0
$R/dev/ram0 b 20 0
EOF
o=$(run "$K")
same "all there: no output" "" "$o"
same "all there: nothing made" "" "$(cat "$T/mknod.log")"
same "all there: only the end logged" "devnodes: all recorded nodes as recorded" "$(sed 's/^[^ ]* [^ ]* //' "$T/rc.log")"

# a stock node missing: its record's major, minor and mode; its directory made
there <<EOF
$R/dev/null c 2 2
$R/dev/zen0 c 51 0
$R/dev/ram0 b 20 0
EOF
run "$K" > /dev/null
same "stock missing: made from the record" "$R/dev/dsk/c6d0s0 b 0 48" "$(cat "$T/mknod.log")"
[ -d "$R/dev/dsk" ] && ok || bad "the node's directory was not made"
expect "stock missing: logged" "mknod: made $R/dev/dsk/c6d0s0 b 0 48" "$(cat "$T/rc.log")"
expect "stock missing: counted" "devnodes: 1 node(s) made, 0 failed" "$(cat "$T/rc.log")"
same "stock missing: the record's mode" "600" "$(stat -c %a "$R/dev/dsk/c6d0s0")"
# again, the directory there now (the stock mkdir -p fails on it)
rm -f "${R:?}/dev/dsk/c6d0s0"
o=$(run "$K")
same "directory there: made again" "$R/dev/dsk/c6d0s0 b 0 48" "$(cat "$T/mknod.log")"
expect "directory there: none failed" "devnodes: 1 node(s) made, 0 failed" "$(cat "$T/rc.log")"
case "$o" in *"File exists"*) bad "directory there: mkdir error [$o]" ;; *) ok ;; esac

# a module's node missing: the registry's major, here equal to the record's
there <<EOF
$R/dev/null c 2 2
$R/dev/dsk/c6d0s0 b 0 48
$R/dev/ram0 b 20 0
EOF
run "$K" > /dev/null
same "module missing: made at the registry's major" "$R/dev/zen0 c 51 0" "$(cat "$T/mknod.log")"

# the record disagrees with the registry: the registry wins, said as an error
db <<'EOF'
/dev/monsw c monsw 50 0 0666 root sys monsw
EOF
there < /dev/null
o=$(run "$K")
same "registry wins" "$R/dev/monsw c 52 0" "$(cat "$T/mknod.log")"
expect "registry wins: packaging error logged" "packaging error: $R/dev/monsw: given major 50" "$(cat "$T/rc.log")"
expect "registry wins: on the console too" "registry says 52" "$o"

# a module's node there at another major: made again at the registry's
db <<'EOF'
/dev/zen0 c z3660eth 51 0 0600 root sys zethdrv
EOF
there <<EOF
$R/dev/zen0 c 49 0
EOF
run "$K" > /dev/null
same "module node wrong: made again" "$R/dev/zen0 c 51 0" "$(cat "$T/mknod.log")"

# a stock node there but different: left, and logged
db <<'EOF'
/dev/null c none 2 2 0666 root sys core
EOF
there <<EOF
$R/dev/null c 2 3
EOF
run "$K" > /dev/null
same "stock differs: left" "" "$(cat "$T/mknod.log")"
expect "stock differs: logged" "devnodes: /dev/null is not c 2 2 as recorded; left" "$(cat "$T/rc.log")"

# a module the registry does not know: the record's major
db <<'EOF'
/dev/zz0 c z3660rtg 49 0 0600 root sys rtg
EOF
there < /dev/null
run "$K" > /dev/null
same "unknown module: the record's major" "$R/dev/zz0 c 49 0" "$(cat "$T/mknod.log")"

# a driver built into the kernel, in its own class (the base package's
# /dev/audio): the registry does not list it, so the record's major and mode
db <<'EOF'
/dev/audio c audio 46 0 0660 root audio amxbase
EOF
there < /dev/null
run "$K" > /dev/null
same "built-in driver: the record's major" "$R/dev/audio c 46 0" "$(cat "$T/mknod.log")"
same "built-in driver: the record's mode" "660" "$(stat -c %a "$R/dev/audio")"
echo "$R/dev/audio c 46 0" | there
run "$K" > /dev/null
same "built-in driver there at its major: left" "" "$(cat "$T/mknod.log" 2>/dev/null)"

# a block node of a module
db <<'EOF'
/dev/ram0 b ramdisk 20 0 0600 root sys ramdisk
EOF
run "$K" > /dev/null
same "block node from the registry" "$R/dev/ram0 b 20 0" "$(cat "$T/mknod.log")"

# several missing at once, in record order
db <<'EOF'
/dev/null c none 2 2 0666 root sys core
/dev/zen0 c z3660eth 51 0 0600 root sys zethdrv
/dev/zen1 c z3660eth 51 1 0600 root sys zethdrv
EOF
run "$K" > /dev/null
same "several" "$R/dev/null c 2 2
$R/dev/zen0 c 51 0
$R/dev/zen1 c 51 1" "$(cat "$T/mknod.log")"
expect "several: counted" "3 node(s) made, 0 failed" "$(cat "$T/rc.log")"

# stock pkgadd records a number 0 as "?" (zen0's minor): "?" is 0, both to
# compare with the node there and to make a missing one; a "?" mode is 0600
db <<'EOF'
/dev/zen0 c z3660eth 51 ? 0600 root sys zeth30
/dev/q0 c none ? 1 ? root sys q
EOF
there <<EOF
$R/dev/zen0 c 51 0
$R/dev/q0 c 0 1
EOF
run "$K" > /dev/null
same "?: matches 0, nothing made" "devnodes: all recorded nodes as recorded" "$(cat "$T/mknod.log")$(sed 's/^[^ ]* [^ ]* //' "$T/rc.log")"
there < /dev/null
run "$K" > /dev/null
same "?: missing ones made with 0" "$R/dev/zen0 c 51 0
$R/dev/q0 c 0 1" "$(cat "$T/mknod.log")"
same "?: a ? mode is 0600" "600" "$(stat -c %a "$R/dev/q0")"
there <<EOF
$R/dev/zen0 c 51 3
EOF
db <<'EOF'
/dev/zen0 c z3660eth 51 ? 0600 root sys zeth30
EOF
run "$K" > /dev/null
same "?: a node at another minor is made again at 0" "$R/dev/zen0 c 51 0" "$(cat "$T/mknod.log")"

# no database, no records: nothing at all
rm -f "${T:?}/contents"
o=$(run "$K")
same "no database" "" "$o$(cat "$T/mknod.log")$(cat "$T/rc.log")"
db <<'EOF'
/etc/inittab f none 0664 root sys 1444 54673 690829200 core
EOF
o=$(run "$K")
same "no device records" "" "$o$(cat "$T/mknod.log")$(cat "$T/rc.log")"

# the listing failing: /dev/zero and the console are there (links to the
# host's own devices, which [ -c ] sees), the listing says nothing of them.
# The step changes nothing and says so; a listing cut short leaves a node
# that is there
db <<'EOF'
/dev/zero c none 3 3 0666 root sys core
/dev/syscon c none 0 0 0622 root sys core
/dev/zen0 c z3660eth 51 0 0600 root sys zethdrv
EOF
there <<EOF
$R/dev/zero c 3 3
$R/dev/syscon c 0 0
$R/dev/zen0 c 51 0
EOF
rm -f "${R:?}/dev/zero" "${R:?}/dev/syscon"
ln -s /dev/zero "$R/dev/zero"
ln -s /dev/null "$R/dev/syscon"
mkdir -p "$T/bad"
broken() { # broken: the step with ls or xargs replaced, its status last
	: > "$T/rc.log"
	: > "$T/mknod.log"
	env RC_SUBR="$here/rc.subr" RC_LOG="$T/rc.log" RC_KBOOTSET="$K" \
	    DEVNODES_DB="$T/contents" DEVNODES_ROOT="$R" DEVNODES_STAMP="$T/stamp" \
	    PATH="$T/bad:$T/bin:$PATH" \
	    $SH "$here/devnodes" start 2>&1
	echo "status $?"
}
untouched() { # untouched <case>: no node made, removed or made again
	same "$1: nothing made" "" "$(cat "$T/mknod.log")"
	[ -h "$R/dev/zero" ] && [ -c "$R/dev/zero" ] && ok || bad "$1: /dev/zero touched"
	[ -h "$R/dev/syscon" ] && [ -c "$R/dev/syscon" ] && ok || bad "$1: the console touched"
}
printf '#!/bin/sh\nshift\nfor p; do echo "$p: cannot access" >&2; done\nexit 2\n' > "$T/bad/ls"
chmod +x "$T/bad/ls"
o=$(broken)
expect "ls fails: said" "no recorded node could be listed, yet /dev/zero is there; nothing changed" "$o"
expect "ls fails: status 1" "status 1" "$o"
expect "ls fails: logged" "(ls or xargs failed), yet /dev/zero is there; nothing changed" "$(cat "$T/rc.log")"
untouched "ls fails"
printf '#!/bin/sh\nexit 0\n' > "$T/bad/ls"
o=$(broken)
expect "ls prints nothing: said" "nothing changed" "$o"
untouched "ls prints nothing"
rm -f "${T:?}/bad/ls"
printf '#!/bin/sh\necho "xargs: 0 < max-cmd-line-size <= 470: -s" >&2\nexit 1\n' > "$T/bad/xargs"
chmod +x "$T/bad/xargs"
o=$(broken)
expect "xargs over its limit: said" "nothing changed" "$o"
untouched "xargs over its limit"
rm -f "${T:?}/bad/xargs"
# cut short: the listing has zen0 only; zero and syscon are left, not made
there <<EOF
$R/dev/zen0 c 51 0
EOF
o=$(broken)
expect "cut short: zero left" "devnodes: /dev/zero is there but was not listed; left" "$(cat "$T/rc.log")"
expect "cut short: console left" "devnodes: /dev/syscon is there but was not listed; left" "$(cat "$T/rc.log")"
expect "cut short: counted" "0 node(s) made, 2 failed" "$(cat "$T/rc.log")"
untouched "cut short"
# all of them truly missing (nothing there, nothing listed): made, as before
rm -f "${R:?}/dev/zero" "${R:?}/dev/syscon"
there < /dev/null
run "$K" > /dev/null
same "none there: all made" "$R/dev/zero c 3 3
$R/dev/syscon c 0 0
$R/dev/zen0 c 51 0" "$(cat "$T/mknod.log")"

# the stamp: a full pass with nothing failed writes the database's inode and
# size
# and the module records; at boot (run as rc2's S20devnodes) while that line
# holds, only the module records are looked at
mkdir -p "$T/rc2.d"
cp "$here/devnodes" "$T/rc2.d/S20devnodes"
ident() { set -- $(ls -li "$T/contents"); echo "$1 $6"; }
B=$T/rc2.d/S20devnodes
rm -f "${T:?}/stamp"
db <<'EOF'
/dev/null c none 2 2 0666 root sys core
/dev/zen0 c z3660eth 51 0 0600 root sys zethdrv
/dev/ram0 b ramdisk 20 0 0600 root sys ramdisk
EOF
there <<EOF
$R/dev/null c 2 2
$R/dev/zen0 c 51 0
$R/dev/ram0 b 20 0
EOF
run "$K" "$B" > /dev/null
same "stamp: written by the boot's full pass" "$(ident)
/dev/zen0 c z3660eth 51 0 0600 root sys
/dev/ram0 b ramdisk 20 0 0600 root sys" "$(cat "$T/stamp")"
expect "stamp: the full pass said" "devnodes: all recorded nodes as recorded" "$(cat "$T/rc.log")"
# the next boot, the database unchanged: a stock node gone is not looked at,
# a module node gone is made
there <<EOF
$R/dev/ram0 b 20 0
EOF
run "$K" "$B" > /dev/null
same "quick: only the module node made" "$R/dev/zen0 c 51 0" "$(cat "$T/mknod.log")"
expect "quick: counted" "devnodes: 1 node(s) made, 0 failed" "$(cat "$T/rc.log")"
there <<EOF
$R/dev/zen0 c 51 0
$R/dev/ram0 b 20 0
EOF
run "$K" "$B" > /dev/null
same "quick: nothing to do, said" "devnodes: module nodes as recorded; the database as at the last full pass" "$(grep ' devnodes: ' "$T/rc.log" | sed 's/^[^ ]* [^ ]* //')"
same "quick: nothing made" "" "$(cat "$T/mknod.log")"
# by hand: always the full pass, so the stock node is made
run "$K" > /dev/null
same "by hand: the full pass makes the stock node" "$R/dev/null c 2 2" "$(cat "$T/mknod.log")"
# a package change rewrites the database: the next boot's pass is full again
there <<EOF
$R/dev/zen0 c 51 0
$R/dev/ram0 b 20 0
EOF
echo "/etc/added f none 0644 root sys 1 1 1 added" >> "$T/contents"
run "$K" "$B" > /dev/null
same "database changed: full pass" "$R/dev/null c 2 2" "$(cat "$T/mknod.log")"
same "database changed: stamp renewed" "$(ident)" "$(sed -n 1p "$T/stamp")"
# its time moved (the clock set back or forward), the same file: still short
there <<EOF
$R/dev/zen0 c 51 0
$R/dev/ram0 b 20 0
EOF
touch -t 202001010000 "$T/contents"
run "$K" "$B" > /dev/null
same "time moved: still the short pass" "" "$(cat "$T/mknod.log")"
# renamed into place, the same size (as pkgadd writes it): the full pass
cp "$T/contents" "$T/contents.new"
mv "$T/contents.new" "$T/contents"
run "$K" "$B" > /dev/null
same "a new file, the same size: full pass" "$R/dev/null c 2 2" "$(cat "$T/mknod.log")"
# a full pass with a failure leaves no stamp, so the next boot is full
there <<EOF
$R/dev/zen0 c 51 0
$R/dev/ram0 b 20 0
EOF
printf '#!/bin/sh\necho "$*" >> "%s/mknod.log"\nexit 1\n' "$T" > "$T/bad/mknod"
chmod +x "$T/bad/mknod"
o=$(broken)
expect "failed: counted" "0 node(s) made, 1 failed" "$(cat "$T/rc.log")"
[ -f "$T/stamp" ] && bad "failed: the stamp is left" || ok
rm -f "${T:?}/bad/mknod"
# no module records: the quick pass has nothing to look at, and says so
db <<'EOF'
/dev/null c none 2 2 0666 root sys core
EOF
there <<EOF
$R/dev/null c 2 2
EOF
run "$K" "$B" > /dev/null
same "stock only: the stamp is the line alone" "$(ident)" "$(cat "$T/stamp")"
run "$K" "$B" > /dev/null
same "stock only: quick, said" "devnodes: database as at the last full pass, no module nodes" "$(grep ' devnodes: ' "$T/rc.log" | sed 's/^[^ ]* [^ ]* //')"

# stop does nothing; anything else is a usage error
same "stop" "0" "$(env RC_SUBR="$here/rc.subr" $SH "$here/devnodes" stop; echo $?)"
same "usage" "1" "$(env RC_SUBR="$here/rc.subr" $SH "$here/devnodes" 2>/dev/null; echo $?)"

echo "test-devnodes: $pass passed, $fail failed ($SH)"
[ "$fail" -eq 0 ]
