#!/bin/bash
# pkgrm-override.sh - apkg passes -E to pkgrm only where it removes a
# package the engine's guards keep (--force-remove-essential; kernel space
# is tested in run-tests.sh), and only to a pkgrm that takes it: the
# default engine when the APKGENG installed beside it (the client's root,
# not a -R target) is 1.12.13 or newer, a pkgrm set in apkg.conf always,
# the stock /usr/sbin/pkgrm never.
#
# Copyright (c) 2026 Jussi Alanärä.  MIT license - see ../LICENSE.
#
# Fakes only (no engine needed).  Exit 0 all pass, 1 any failure.

SRC=$(cd "$(dirname "$0")/.." && pwd)
make -C "$SRC" host >/dev/null || { echo "host build failed"; exit 1; }
APKG=$SRC/apkg

WORK=$(mktemp -d)
[ -n "${KEEP:-}" ] && echo "work: $WORK" || trap 'rm -rf "${WORK:?}"' EXIT
pass=0; fail=0
check() {
    local what="$1"; shift
    if "$@"; then pass=$((pass + 1)); echo "  ok   $what"
    else fail=$((fail + 1)); echo "  FAIL $what"; echo "$OUT" | sed 's/^/       | /'
         sed 's/^/       log | /' "$LOG"; fi
}

R=$WORK/root
LOG=$WORK/calls.log
mkdir -p "$WORK/repo/pkgs" "$R/etc" "$R/var/apkg" "$R/var/sadm/install" \
         "$R/var/sadm/pkg" "$R/usr/sbin" "$R/usr/apkg/bin"
: > "$R/var/sadm/install/contents"
printf '#apkg-catalog 1\n' > "$WORK/repo/catalog"
md5sum "$WORK/repo/catalog" > "$WORK/repo/catalog.md5"
shim() { printf '#!/bin/sh\necho "%s $*" >> %s\nexit 0\n' "$1" "$LOG" > "$2"; chmod +x "$2"; }
shim engine "$R/usr/apkg/bin/pkgrm"
shim stock "$R/usr/sbin/pkgrm"
shim custom "$WORK/custom-pkgrm"

conf() {    # conf [pkgrm=...]
    {
        printf 'repo=file://%s/repo\ncachedir=%s/var/apkg/cache\n' "$WORK" "$R"
        printf 'admin=%s/var/apkg/admin\n' "$R"
        [ -n "${1:-}" ] && printf '%s\n' "$1"
    } > "$R/etc/apkg.conf"
}
inst() {    # inst <sadm pkg dir> <PKG> [extra pkginfo line]
    mkdir -p "$1/$2"
    printf 'PKG=%s\nNAME=%s\nVERSION=1.0\n' "$2" "$2" > "$1/$2/pkginfo"
    [ -n "${3:-}" ] && printf '%s\n' "$3" >> "$1/$2/pkginfo"
}
eng() {     # eng <version or "">: the APKGENG installed beside the engine
    rm -rf "$R/var/sadm/pkg/APKGENG"
    if [ -n "$1" ]; then
        mkdir -p "$R/var/sadm/pkg/APKGENG"
        printf 'PKG=APKGENG\nNAME=APKGENG\nVERSION=%s\n' "$1" > "$R/var/sadm/pkg/APKGENG/pkginfo"
    fi
    : > "$LOG"
}
export APKG_ROOT=$R
inst "$R/var/sadm/pkg" ESS APKG_ESSENTIAL=yes
inst "$R/var/sadm/pkg" FOO
A=$R/var/apkg/admin

echo "== pkgrm -E =="
conf
eng ""
OUT=$("$APKG" --force-remove-essential remove ESS 2>&1)
check "no APKGENG beside the default engine: no -E" grep -qx "engine -n -a $A ESS" "$LOG"
eng 1.12.12
OUT=$("$APKG" --force-remove-essential remove ESS 2>&1)
check "APKGENG 1.12.12 (no guards): no -E" grep -qx "engine -n -a $A ESS" "$LOG"
eng 1.12.13
OUT=$("$APKG" --force-remove-essential remove ESS 2>&1); rc=$?
check "APKGENG 1.12.13: --force-remove-essential passes -E, rc 0" \
    eval '[ $rc -eq 0 ] && grep -qx "engine -n -E -a $A ESS" "$LOG"'
eng 1.12.20
OUT=$("$APKG" --force-remove-essential remove ESS 2>&1)
check "APKGENG 1.12.20: -E" grep -qx "engine -n -E -a $A ESS" "$LOG"
eng 1.12.13
OUT=$("$APKG" remove FOO 2>&1)
check "an ordinary package: no -E" grep -qx "engine -n -a $A FOO" "$LOG"
eng 1.12.13
OUT=$("$APKG" --force-remove-essential remove ESS FOO 2>&1); rc=$?
check "several names, one transaction: -E for the essential one only" \
    eval '[ $rc -eq 0 ] && [ "$(cat "$LOG")" = "engine -n -E -a $A ESS
engine -n -a $A FOO" ]'
inst "$R/var/sadm/pkg" ESS APKG_ESSENTIAL=yes
inst "$R/var/sadm/pkg" FOO
eng 1.12.13
OUT=$("$APKG" remove ESS 2>&1); rc=$?
check "essential without the option: refused by apkg, rc 5, no pkgrm" \
    eval '[ $rc -eq 5 ] && [ ! -s "$LOG" ]'

# the default engine missing: the stock fallback never gets -E
mv "$R/usr/apkg/bin/pkgrm" "$WORK/engine.aside"
eng 1.12.13
OUT=$("$APKG" --force-remove-essential remove ESS 2>&1)
check "stock /usr/sbin/pkgrm (the fallback): no -E" grep -qx "stock -n -a $A ESS" "$LOG"
mv "$WORK/engine.aside" "$R/usr/apkg/bin/pkgrm"

# a pkgrm set in apkg.conf takes -E whatever is installed
conf "pkgrm=$WORK/custom-pkgrm"
eng ""
OUT=$("$APKG" --force-remove-essential remove ESS 2>&1)
check "pkgrm set in apkg.conf: -E" grep -qx "custom -n -E -a $A ESS" "$LOG"
conf "pkgrm=$R/usr/sbin/pkgrm"
eng 1.12.13
OUT=$("$APKG" --force-remove-essential remove ESS 2>&1)
check "pkgrm=/usr/sbin/pkgrm set in apkg.conf: still the stock one, no -E" \
    grep -qx "stock -n -a $A ESS" "$LOG"

# -R: the engine is the client's, so is the APKGENG that counts
conf
T=/tgt
mkdir -p "$R$T/var/sadm/pkg" "$R$T/var/sadm/install"; : > "$R$T/var/sadm/install/contents"
inst "$R$T/var/sadm/pkg" ESS APKG_ESSENTIAL=yes
inst "$R$T/var/sadm/pkg" APKGENG && sed -i 's/^VERSION=.*/VERSION=1.12.13/' "$R$T/var/sadm/pkg/APKGENG/pkginfo"   # the target's
eng 1.12.12
OUT=$("$APKG" -R "$T" --force-remove-essential remove ESS 2>&1)
check "-R: the target's APKGENG 1.12.13 does not count, the client's 1.12.12 does: no -E" \
    grep -qx "engine -R $T -n -a $A ESS" "$LOG"
eng 1.12.13
OUT=$("$APKG" -R "$T" --force-remove-essential remove ESS 2>&1)
check "-R: the client's 1.12.13: -E" grep -qx "engine -R $T -n -E -a $A ESS" "$LOG"

echo
echo "== pkgrm -E: $pass passed, $fail failed =="
[ "$fail" -eq 0 ]
