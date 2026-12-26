#!/bin/sh
# test-initfix.sh -- host tests of initfix and of the amix-base install
# scripts that run it (postinstall, preremove), on a root of their own.
#
#   sh userland/base/rc/test-initfix.sh [shell]      (default sh)
#
# The scripts run under [shell] against a model initfix. initfix itself is
# built with the host's cc and tried on files of its own; with
# INITFIX_STOCK=<a copy of the stock 2.1c /sbin/init> it is also tried on
# that file, and the install scripts are run with it (the stock file is
# Commodore's and is not in this repository).
#
# MIT licence, see LICENSE at the top of the repository.
set -u
here=$(cd "$(dirname "$0")" && pwd)
pkg=$here/../pkg/amix-base
SH=${1:-sh}
T=$(mktemp -d "${TMPDIR:-/tmp}/test-initfix.XXXXXX")
trap 'rm -rf "${T:?}"' EXIT
pass=0 fail=0 skip=0

ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }
same() { # same <name> <want> <got>
	[ "$2" = "$3" ] && ok || bad "$1: want [$2] got [$3]"
}
expect() { # expect <name> <want-substring> <got>
	case "$3" in *"$2"*) ok ;; *) bad "$1: want [$2] got [$3]" ;; esac
}
sha() { sha256sum "$1" | cut -c1-64; }
STOCK=9dcea83c74d8bf2994f17804dfd040639dd83c4c35fc2e6f0940037ba6bfb11b
FIXED=27d8d8ed78250e122a0d73303106d5ad4a59e5fd412d125ec5ddd8d7eeee1737
OLD=cda97b97181f9aacb9d3d8cfc8f66c92f32435b70689f9862660c852ef38a250
old() { # old <stock copy>: the earlier 8-byte correction, made in place
	printf '\056\210' | dd of="$1" bs=1 seek=17430 conv=notrunc 2> /dev/null
	printf '\057\027\116\161\116\161' | dd of="$1" bs=1 seek=17462 conv=notrunc 2> /dev/null
}

# --- initfix, host build ---------------------------------------------------
F=$T/initfix
${CC:-cc} -O1 -Wall -Wextra -Werror -o "$F" "$here/initfix.c" || { echo "FAIL: build"; exit 1; }
ok
"$F" > /dev/null 2>&1; same "no command" 2 $?
"$F" -f "$T/none" status > /dev/null 2>&1; same "missing file" 2 $?
printf 'not an init\n' > "$T/small"
"$F" -f "$T/small" apply > /dev/null 2>&1; same "small file: rc" 1 $?
same "small file: unchanged" "not an init" "$(cat "$T/small")"
[ -e "$T/small.stock" ] && bad "small file: .stock made" || ok
head -c 31480 /dev/zero > "$T/zeros"
"$F" -f "$T/zeros" apply > /dev/null 2>&1; same "stock length, other bytes: rc" 1 $?
"$F" -f "$T/zeros" status > /dev/null 2>&1; same "status of another file" 1 $?
"$F" -f "$T/zeros" revert > /dev/null 2>&1; same "revert of another file" 1 $?

if [ -n "${INITFIX_STOCK:-}" ] && [ "$(sha "$INITFIX_STOCK")" = $STOCK ]; then
	mkdir "$T/s"
	cp "$INITFIX_STOCK" "$T/s/init"
	chmod 0750 "$T/s/init"
	out=$("$F" -f "$T/s/init" status); same "status: rc" 0 $?
	expect "status: stock" "stock 2.1c init, not corrected" "$out"
	out=$("$F" -f "$T/s/init" apply); same "apply: rc" 0 $?
	expect "apply: line" "corrected (sha256 $FIXED); in use from the next boot" "$out"
	same "apply: result" $FIXED "$(sha "$T/s/init")"
	same "apply: kept" $STOCK "$(sha "$T/s/init.stock")"
	same "apply: mode" 750 "$(stat -c %a "$T/s/init")"
	same "apply: length" 31480 "$(stat -c %s "$T/s/init")"
	[ -e "$T/s/init.new" ] && bad "apply: init.new left" || ok
	out=$("$F" -f "$T/s/init" status); expect "status: corrected" "stock 2.1c init, corrected" "$out"
	out=$("$F" -f "$T/s/init" apply); same "apply again: rc" 0 $?
	expect "apply again" "already corrected" "$out"
	out=$("$F" -f "$T/s/init" revert); same "revert: rc" 0 $?
	same "revert: result" $STOCK "$(sha "$T/s/init")"
	out=$("$F" -f "$T/s/init" revert); expect "revert again" "already the stock init" "$out"
	cp "$T/s/init" "$T/s/plus"; printf x >> "$T/s/plus"
	"$F" -f "$T/s/plus" apply > /dev/null 2>&1; same "stock plus a byte: rc" 1 $?
	same "stock plus a byte: unchanged" 31481 "$(stat -c %s "$T/s/plus")"
	# the earlier 8-byte correction: replaced
	mkdir "$T/o"
	cp "$INITFIX_STOCK" "$T/o/init"; old "$T/o/init"
	same "old form: made" $OLD "$(sha "$T/o/init")"
	out=$("$F" -f "$T/o/init" status); same "old form: status rc" 0 $?
	expect "old form: status" "stock 2.1c init, earlier 8-byte correction (to be replaced)" "$out"
	out=$("$F" -f "$T/o/init" apply); same "old form, no .stock: rc" 0 $?
	expect "old form, no .stock: line" "corrected (sha256 $FIXED); in use from the next boot" "$out"
	same "old form, no .stock: result" $FIXED "$(sha "$T/o/init")"
	same "old form, no .stock: stock kept" $STOCK "$(sha "$T/o/init.stock")"
	cp "$INITFIX_STOCK" "$T/o/init"; old "$T/o/init"
	out=$("$F" -f "$T/o/init" apply); same "old form, with .stock: rc" 0 $?
	same "old form, with .stock: result" $FIXED "$(sha "$T/o/init")"
	cp "$INITFIX_STOCK" "$T/o/init"; old "$T/o/init"; printf 'other\n' > "$T/o/init.stock"
	out=$("$F" -f "$T/o/init" apply); same "old form, other .stock: rc" 0 $?
	same "old form, other .stock: result" $FIXED "$(sha "$T/o/init")"
	same "old form, other .stock: not overwritten" other "$(cat "$T/o/init.stock")"
	cp "$INITFIX_STOCK" "$T/o/init"; old "$T/o/init"
	out=$("$F" -f "$T/o/init" revert); same "old form, revert: rc" 0 $?
	same "old form, revert: result" $STOCK "$(sha "$T/o/init")"
	stock=yes
else
	echo "skipped: initfix on the stock init (INITFIX_STOCK not set)"
	skip=$((skip + 1))
	stock=
fi

# --- postinstall and preremove against a model initfix ------------------
# the model: what it was asked goes to $T/calls; it answers as $T/act says
model() { # model <root>
	mkdir -p "$1/usr/sbin" "$1/sbin" "$1/etc"
	cat > "$1/usr/sbin/initfix" <<EOF
#!/bin/sh
echo "\$*" >> "$T/calls"
if [ "\$3" = status ]; then
	case \`cat "\$2"\` in
	STOCK) echo "\$2: stock 2.1c init, not corrected"; exit 0 ;;
	FIXED) echo "\$2: stock 2.1c init, corrected"; exit 0 ;;
	OLD) echo "\$2: stock 2.1c init, earlier 8-byte correction (to be replaced)"; exit 0 ;;
	*) echo "\$2: not the stock 2.1c init"; exit 1 ;;
	esac
fi
case \`cat "$T/act"\` in
fixed) echo "\$2: corrected (sha256 x); in use from the next boot"; exit 0 ;;
already) echo "\$2: already corrected"; exit 0 ;;
stocked) echo "\$2: the stock init again (sha256 x); in use from the next boot"; exit 0 ;;
foreign) echo "initfix: \$2 is not the stock 2.1c init (1 bytes, sha256 -): not changed" >&2; exit 1 ;;
error) echo "initfix: \$2.new: No space left on device: not changed" >&2; exit 2 ;;
esac
EOF
	chmod 0755 "$1/usr/sbin/initfix"
	: > "$1/sbin/init"
}
run() { # run <script> <root> <act>: its output, its rc in $T/rc
	echo "$3" > "$T/act"
	: > "$T/calls"
	PKG_INSTALL_ROOT=$2 PKG=amxbase VERSION=1.0-60 $SH "$pkg/$1" > "$T/out" 2>&1
	echo $? > "$T/rc"
	cat "$T/out"
}
R=$T/root
model "$R"
M=$R/etc/amix/initfix.applied

out=$(run postinstall "$R" fixed)
same "fixed: rc" 0 "$(cat "$T/rc")"
same "fixed: asked" "-f $R/sbin/init status
-f $R/sbin/init apply" "$(cat "$T/calls")"
same "fixed: line" "amix-base: /sbin/init corrected, in use from the next boot (initfix(1M))" "$out"
same "fixed: marker" "amxbase 1.0-60" "$(cat "$M" 2>/dev/null)"
[ -e "$R/etc/amix/initfix.out" ] && bad "fixed: initfix.out left" || ok

rm -f "$M"
echo OLD > "$R/sbin/init"
out=$(run postinstall "$R" fixed)
same "replaced: rc" 0 "$(cat "$T/rc")"
same "replaced: line" "amix-base: /sbin/init correction replaced, in use from the next boot (initfix(1M))" "$out"
same "replaced: marker" "amxbase 1.0-60" "$(cat "$M" 2>/dev/null)"
: > "$R/sbin/init"

rm -f "$M"
out=$(run postinstall "$R" already)
same "already: rc" 0 "$(cat "$T/rc")"
same "already: nothing said" "" "$out"
[ -e "$M" ] && bad "already: marker made" || ok

out=$(run postinstall "$R" foreign)
same "foreign: rc" 0 "$(cat "$T/rc")"
same "foreign: line" "amix-base: /sbin/init is not the stock init: left as it is (initfix(1M))" "$out"
[ -e "$M" ] && bad "foreign: marker made" || ok

out=$(run postinstall "$R" error)
same "error: rc" 0 "$(cat "$T/rc")"
expect "error: line" "amix-base: /sbin/init not corrected: initfix: $R/sbin/init.new: No space left on device: not changed; initfix apply can be run by hand" "$out"
[ -e "$M" ] && bad "error: marker made" || ok

R2=$T/bare
mkdir -p "$R2/etc"
out=$(run postinstall "$R2" fixed)
same "no initfix: rc" 0 "$(cat "$T/rc")"
same "no initfix: nothing said" "" "$out"
same "no initfix: not asked" "" "$(cat "$T/calls")"

rm -f "$M"
out=$(run preremove "$R" stocked)
same "remove, no marker: rc" 0 "$(cat "$T/rc")"
same "remove, no marker: not asked" "" "$(cat "$T/calls")"
same "remove, no marker: nothing said" "" "$out"

ino() { ls -i "$1" | awk '{ print $1 }'; }
# the stock link: /usr/sbin/init still the stock init, so /sbin/init is linked to it again
echo "amxbase 1.0-60" > "$M"; echo FIXED > "$R/sbin/init"; echo STOCK > "$R/usr/sbin/init"
out=$(run preremove "$R" stocked)
same "remove: rc" 0 "$(cat "$T/rc")"
same "remove: line" "amix-base: /sbin/init is the stock init again from the next boot (initfix(1M))" "$out"
same "remove: linked to /usr/sbin/init again" "$(ino "$R/usr/sbin/init")" "$(ino "$R/sbin/init")"
same "remove: no revert asked" "" "$(command grep revert "$T/calls")"
[ -e "$R/sbin/init.lnk" ] && bad "remove: init.lnk left" || ok
echo "amxbase 1.0-60" > "$M"; rm -f "$R/sbin/init"; echo FIXED > "$R/sbin/init"; echo OTHERCOPY > "$R/sbin/init.stock"
run preremove "$R" stocked > /dev/null
same "remove: a stock copy that differs is kept" OTHERCOPY "$(cat "$R/sbin/init.stock" 2>/dev/null)"
echo STOCK > "$R/sbin/init.stock"; echo "amxbase 1.0-60" > "$M"; rm -f "$R/sbin/init" "$R/usr/sbin/init"; echo STOCK > "$R/usr/sbin/init"; echo FIXED > "$R/sbin/init"
run preremove "$R" stocked > /dev/null
[ -e "$R/sbin/init.stock" ] && bad "remove: the same stock copy kept" || ok
[ -e "$M" ] && bad "remove: marker kept" || ok

# the earlier 8-byte correction left (a failed upgrade): linked again too
echo "amxbase 1.0-60" > "$M"; rm -f "$R/sbin/init"; echo OLD > "$R/sbin/init"
out=$(run preremove "$R" stocked)
same "remove, old form: line" "amix-base: /sbin/init is the stock init again from the next boot (initfix(1M))" "$out"
same "remove, old form: linked again" "$(ino "$R/usr/sbin/init")" "$(ino "$R/sbin/init")"

# /usr/sbin/init not the stock one (gone): initfix revert
echo "amxbase 1.0-60" > "$M"; rm -f "$R/sbin/init" "$R/usr/sbin/init"; echo FIXED > "$R/sbin/init"
out=$(run preremove "$R" stocked)
same "remove, no stock link: line" "amix-base: /sbin/init is the stock init again from the next boot (initfix(1M))" "$out"
expect "remove, no stock link: revert asked" "-f $R/sbin/init revert" "$(cat "$T/calls")"
[ -e "$M" ] && bad "remove, no stock link: marker kept" || ok

# /sbin/init changed since: left
echo "amxbase 1.0-60" > "$M"; echo OTHER > "$R/sbin/init"; echo STOCK > "$R/usr/sbin/init"
out=$(run preremove "$R" stocked)
same "remove, init changed since: rc" 0 "$(cat "$T/rc")"
same "remove, init changed since: line" "amix-base: /sbin/init left as it is (initfix(1M))" "$out"
same "remove, init changed since: unchanged" OTHER "$(cat "$R/sbin/init")"
same "remove, init changed since: nothing but status asked" "" "$(command grep -v status "$T/calls")"
[ -e "$M" ] && bad "remove, init changed since: marker kept" || ok

# --- the install scripts with initfix itself on the stock init -----------
if [ -n "$stock" ]; then
	R3=$T/real
	mkdir -p "$R3/usr/sbin" "$R3/sbin" "$R3/etc"
	cp "$F" "$R3/usr/sbin/initfix"
	cp "$INITFIX_STOCK" "$R3/usr/sbin/init"
	chmod 0555 "$R3/usr/sbin/init"
	ln "$R3/usr/sbin/init" "$R3/sbin/init"
	PKG_INSTALL_ROOT=$R3 PKG=amxbase VERSION=1.0-60 $SH "$pkg/postinstall" > /dev/null 2>&1
	same "real install: corrected" $FIXED "$(sha "$R3/sbin/init")"
	same "real install: /usr/sbin/init untouched" $STOCK "$(sha "$R3/usr/sbin/init")"
	same "real install: kept" $STOCK "$(sha "$R3/sbin/init.stock")"
	same "real install: mode kept" 555 "$(stat -c %a "$R3/sbin/init")"
	[ -f "$R3/etc/amix/initfix.applied" ] && ok || bad "real install: no marker"
	PKG_INSTALL_ROOT=$R3 PKG=amxbase VERSION=1.0-60 $SH "$pkg/preremove" < /dev/null > /dev/null 2>&1
	same "real removal: stock again" $STOCK "$(sha "$R3/sbin/init")"
	same "real removal: the stock link again" "$(ino "$R3/usr/sbin/init")" "$(ino "$R3/sbin/init")"
	[ -e "$R3/sbin/init.stock" ] && bad "real removal: init.stock left" || ok
	[ -e "$R3/etc/amix/initfix.applied" ] && bad "real removal: marker kept" || ok
	# an upgrade over a 1.0-59 install: the earlier correction replaced
	rm -f "$R3/sbin/init"; cp "$INITFIX_STOCK" "$R3/sbin/init.stock"
	cp "$INITFIX_STOCK" "$R3/sbin/init"; old "$R3/sbin/init"; chmod 0555 "$R3/sbin/init"
	echo "amxbase 1.0-59" > "$R3/etc/amix/initfix.applied"
	out=$(PKG_INSTALL_ROOT=$R3 PKG=amxbase VERSION=1.0-60 $SH "$pkg/postinstall" 2>&1)
	expect "real upgrade: line" "/sbin/init correction replaced" "$out"
	same "real upgrade: corrected" $FIXED "$(sha "$R3/sbin/init")"
	same "real upgrade: kept" $STOCK "$(sha "$R3/sbin/init.stock")"
	same "real upgrade: marker" "amxbase 1.0-60" "$(cat "$R3/etc/amix/initfix.applied")"
	out=$(PKG_INSTALL_ROOT=$R3 PKG=amxbase VERSION=1.0-60 $SH "$pkg/postinstall" 2>&1)
	same "real upgrade again: nothing said" "" "$out"
	same "real upgrade again: unchanged" $FIXED "$(sha "$R3/sbin/init")"
fi

echo "test-initfix ($SH): $pass passed, $fail failed, $skip skipped"
[ $fail = 0 ]
