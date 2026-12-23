#!/bin/sh
#
#  olha 0.4.4 on-box acceptance smoke test for AMIX.
#     sh tests/smoke.sh
#
#  Run from the package's test directory after pkgadd (pkg-smoke). Keep to
#  the pre-POSIX Bourne shell of AMIX: no $(...), no ${x%...}, no grep -q,
#  and no counters set inside a redirected loop (it runs in a subshell).
#  Every name the test writes is 14 bytes or less, except on purpose.

OLHA=/opt/amix/bin/olha
LHA=/opt/amix/bin/lha
MAN_ALIAS=/opt/amix/man/1/lha
WHATIS=/opt/amix/man/whatis.d/olha
HERE=`pwd`
REFS=$HERE/tests/refs
UPSTREAM=$HERE/tests/olha-0.4.4-amiga.lha
# OLHA_TMPDIR: where the test works, /tmp by default (an s5 mount, say)
TMP=${OLHA_TMPDIR:-/tmp}/olhasm.$$
PASS=0
FAIL=0
SKIP=0

ok() {
    echo "RES ok $1"
    PASS=`expr "$PASS" + 1`
}

bad() {
    echo "RES FAIL $1"
    FAIL=`expr "$FAIL" + 1`
}

skip() {
    echo "RES SKIP $1"
    SKIP=`expr "$SKIP" + 1`
}

cleanup() {
    cd /
    if [ "$FAIL" -eq 0 ]; then
        rm -rf "$TMP"
    else
        echo "RES logs $TMP"
    fi
}

# sumof FILE: the System V checksum and block count of FILE ("34111 36")
sumof() {
    sum "$1" 2>/dev/null | awk '{ print $1 " " $2 }'
}

if [ ! -x "$OLHA" ]; then
    bad "installed executable missing or not executable: $OLHA"
    echo "RES smoke FAIL $FAIL"
    exit 1
fi

if mkdir "$TMP"; then
    :
else
    bad "cannot create temporary directory: $TMP"
    echo "RES smoke FAIL $FAIL"
    exit 1
fi

trap 'cleanup' 0

# --- Installed commands and documentation --------------------------------
"$OLHA" --version > "$TMP/version.log" 2>&1
RC=$?
if [ "$RC" -eq 0 ] && grep '^olha 0\.4\.4$' "$TMP/version.log" > /dev/null 2>&1; then
    ok "olha --version reports 0.4.4"
else
    bad "olha --version failed or did not report 0.4.4 (rc=$RC)"
fi

if [ -x "$LHA" ] && "$LHA" --version 2>&1 | grep '^olha 0\.4\.4$' > /dev/null 2>&1; then
    ok "lha runs the olha 0.4.4 executable"
else
    bad "lha is missing or does not run olha 0.4.4"
fi

echo ".so /opt/amix/man/1/olha" > "$TMP/manalias.exp"
if [ -r "$MAN_ALIAS" ] && cmp -s "$TMP/manalias.exp" "$MAN_ALIAS"; then
    ok "man lha redirects to /opt/amix/man/1/olha"
else
    bad "the lha man page is missing or is not the .so redirect"
fi

if [ -r "$WHATIS" ] && grep '^olha(1)' "$WHATIS" > /dev/null 2>&1 && \
   grep '^lha(1)' "$WHATIS" > /dev/null 2>&1; then
    ok "whatis fragment has olha(1) and lha(1)"
else
    bad "whatis fragment lacks olha(1) or lha(1)"
fi

if [ -r /opt/amix/doc/olha/LICENSE ]; then
    ok "upstream licence text is installed"
else
    bad "upstream licence text is missing: /opt/amix/doc/olha/LICENSE"
fi

# --- Does this filesystem cut names to 14 bytes? -------------------------
# The directory entry itself shows it: s5 stores the first 14 bytes only.
mkdir "$TMP/probe"
: > "$TMP/probe/abcdefghijklmnop"
if ls "$TMP/probe" | grep '^abcdefghijklmn$' > /dev/null 2>&1; then
    S5=yes
    echo "RES note $TMP cuts names to 14 bytes (s5)"
else
    S5=no
    echo "RES note $TMP keeps long names"
fi
rm -rf "$TMP/probe"

# --- Real compression, every method olha writes ---------------------------
# The GPL text and the olha executable are large enough to compress, so the
# members are encoded and not stored (a member that does not shrink is
# stored as -lh0-).
mkdir "$TMP/in"
cp /opt/amix/doc/olha/LICENSE "$TMP/in/text"
cp "$OLHA" "$TMP/in/prog"
# -lh2- and -lh3- are checked against olha's own decoder only: no other
# program at hand reads them.
for m in lh0 lh1 lh4 lh5 lh6 lh7 lh2 lh3; do
    (cd "$TMP/in" && "$OLHA" c -$m "../m-$m.lha" text prog) > "$TMP/c-$m.log" 2>&1
    RC=$?
    "$OLHA" l "$TMP/m-$m.lha" > "$TMP/l-$m.log" 2>&1
    N=`egrep -c "[-]$m[-] .* (text|prog)\$" "$TMP/l-$m.log"`
    if [ "$RC" -ne 0 ]; then
        bad "c -$m failed (rc=$RC; see c-$m.log)"
        continue
    fi
    if [ "$N" -ne 2 ]; then
        bad "c -$m: l does not show both members as -$m- (see l-$m.log)"
        continue
    fi
    "$OLHA" t "$TMP/m-$m.lha" > "$TMP/t-$m.log" 2>&1
    TRC=$?
    mkdir "$TMP/o-$m"
    (cd "$TMP/o-$m" && "$OLHA" x "../m-$m.lha") > "$TMP/x-$m.log" 2>&1
    XRC=$?
    if [ "$TRC" -eq 0 ] && [ "$XRC" -eq 0 ] && \
       cmp -s "$TMP/in/text" "$TMP/o-$m/text" && cmp -s "$TMP/in/prog" "$TMP/o-$m/prog"; then
        ok "-$m: 2 members encoded, t passes, x gives the same bytes"
    else
        bad "-$m: t rc=$TRC, x rc=$XRC or contents differ (see t-$m.log, x-$m.log)"
    fi
done

(cd "$TMP/in" && "$OLHA" c ../dflt.lha text) > "$TMP/c-dflt.log" 2>&1
if "$OLHA" l "$TMP/dflt.lha" 2>&1 | grep '[-]lh5[-] .* text$' > /dev/null 2>&1; then
    ok "the default method is -lh5-"
else
    bad "c without a method did not write -lh5- (see c-dflt.log)"
fi

# --- Archives made by other programs --------------------------------------
# archive:member:sum:blocks  (sum as printed by sum(1))
GPL=34111:36
n=0
for e in a122lh1.lzh:gpl-2:$GPL a122lh4.lzh:gpl-2:$GPL a122lh5.lzh:gpl-2:$GPL \
         a212lh6.lzh:gpl-2:$GPL unix-lh7.lzh:gpl-2:$GPL \
         a122lvl1.lzh:subdir/subdir2/hello.txt:1126:1 \
         a122lvl2.lzh:subdir/subdir2/hello.txt:1126:1 \
         larc-lz5.lzs:GPL-2:$GPL larc-lz4.lzs:GPL-2.GZ:15617:14 \
         larc-init.lzs:initial.bin:46624:9 gen-lzs.lzs:GPL-2:$GPL \
         u32-lh2.lzh:LICENSE.MIT:31507:6 u32-lh3.lzh:LICENSE.MIT:31507:6; do
    OIFS=$IFS
    IFS=:
    set $e
    IFS=$OIFS
    A=$1
    F=$2
    WANT="$3 $4"
    n=`expr $n + 1`
    "$OLHA" t "$REFS/$A" > "$TMP/t$n.log" 2>&1
    TRC=$?
    mkdir "$TMP/r$n"
    (cd "$TMP/r$n" && "$OLHA" x "$REFS/$A") > "$TMP/x$n.log" 2>&1
    XRC=$?
    GOT=`sumof "$TMP/r$n/$F"`
    if [ "$TRC" -eq 0 ] && [ "$XRC" -eq 0 ] && [ "$GOT" = "$WANT" ]; then
        ok "$A: t passes, x gives $F (sum $WANT)"
    else
        bad "$A: t rc=$TRC, x rc=$XRC, $F sum '$GOT', want '$WANT' (see t$n.log, x$n.log)"
    fi
done

# olha's own release archive, written by upstream on an Amiga: six -lh5-
# members under a 16-byte directory name.
if [ -r "$UPSTREAM" ]; then
    "$OLHA" t "$UPSTREAM" > "$TMP/t-up.log" 2>&1
    TRC=$?
    mkdir "$TMP/up"
    (cd "$TMP/up" && "$OLHA" x "$UPSTREAM" README) > "$TMP/x-up.log" 2>&1
    XRC=$?
    GOT=`sumof "$TMP/up/olha-0.4.4-amiga/README"`
    if [ "$TRC" -eq 0 ] && [ "$XRC" -eq 0 ] && [ "$GOT" = "28075 9" ]; then
        ok "upstream's Amiga archive: t passes, x README gives sum 28075 9"
    else
        bad "upstream's Amiga archive: t rc=$TRC, x rc=$XRC, README sum '$GOT'"
    fi
else
    bad "fixture missing: $UPSTREAM"
fi

# --- -lzs and -lz5 are read, never written --------------------------------
for m in lzs lz5; do
    (cd "$TMP/in" && "$OLHA" c -$m "../w-$m.lha" text) > "$TMP/w-$m.log" 2>&1
    RC=$?
    if [ "$RC" -ne 0 ] && [ ! -f "$TMP/w-$m.lha" ] && \
       grep 'can be read but not written' "$TMP/w-$m.log" > /dev/null 2>&1; then
        ok "c -$m is refused and writes no archive"
    else
        bad "c -$m: rc=$RC, or an archive was written, or no message (see w-$m.log)"
    fi
done
cp "$TMP/m-lh5.lha" "$TMP/keep.lha"
(cd "$TMP/in" && "$OLHA" a -lz5 ../keep.lha text) > "$TMP/a-lz5.log" 2>&1
RC=$?
if [ "$RC" -ne 0 ] && cmp -s "$TMP/m-lh5.lha" "$TMP/keep.lha"; then
    ok "a -lz5 is refused and leaves the archive as it was"
else
    bad "a -lz5: rc=$RC, or the archive changed (see a-lz5.log)"
fi

# --- a and d on an archive whose name is longer than 14 bytes --------------
mkdir "$TMP/ab"
echo "first member" > "$TMP/ab/f1"
echo "second member" > "$TMP/ab/f2"
echo "third member" > "$TMP/ab/f3"
(cd "$TMP/ab" && "$OLHA" c project-backup.lha f1 f2) > "$TMP/ab-c.log" 2>&1
(cd "$TMP/ab" && "$OLHA" a project-backup.lha f3) > "$TMP/ab-a.log" 2>&1
RC=$?
"$OLHA" l "$TMP/ab/project-backup.lha" > "$TMP/ab-l1.log" 2>&1
N=`grep -c ' f[123]$' "$TMP/ab-l1.log"`
if [ "$RC" -eq 0 ] && [ "$N" -eq 3 ]; then
    ok "a on project-backup.lha keeps f1 and f2 and adds f3"
else
    bad "a on project-backup.lha: rc=$RC, $N of 3 members listed (see ab-l1.log)"
fi
(cd "$TMP/ab" && "$OLHA" d project-backup.lha f2) > "$TMP/ab-d.log" 2>&1
RC=$?
"$OLHA" l "$TMP/ab/project-backup.lha" > "$TMP/ab-l2.log" 2>&1
if [ "$RC" -eq 0 ] && grep ' f1$' "$TMP/ab-l2.log" > /dev/null 2>&1 && \
   grep ' f3$' "$TMP/ab-l2.log" > /dev/null 2>&1 && \
   grep ' f2$' "$TMP/ab-l2.log" > /dev/null 2>&1; then
    bad "d on project-backup.lha left f2 in the archive"
elif [ "$RC" -eq 0 ] && grep ' f1$' "$TMP/ab-l2.log" > /dev/null 2>&1 && \
     grep ' f3$' "$TMP/ab-l2.log" > /dev/null 2>&1; then
    ok "d on project-backup.lha removes f2 and keeps f1 and f3"
else
    bad "d on project-backup.lha: rc=$RC or members lost (see ab-l2.log)"
fi
mkdir "$TMP/ab/out"
(cd "$TMP/ab/out" && "$OLHA" x ../project-backup.lha) > "$TMP/ab-x.log" 2>&1
RC=$?
if [ "$RC" -eq 0 ] && cmp -s "$TMP/ab/f1" "$TMP/ab/out/f1" && cmp -s "$TMP/ab/f3" "$TMP/ab/out/f3"; then
    ok "x of project-backup.lha gives f1 and f3 unchanged"
else
    bad "x of project-backup.lha: rc=$RC or contents differ (see ab-x.log)"
fi
if ls "$TMP/ab" | grep '^olha.*\.t$' > /dev/null 2>&1; then
    bad "a temporary olha*.t file was left beside the archive"
else
    ok "no temporary file is left beside the archive"
fi

# --- Paths, flat extraction and replacing a member -------------------------
mkdir "$TMP/src" "$TMP/src/nested"
echo "a nested member" > "$TMP/src/nested/a space.txt"
echo "a top member" > "$TMP/src/top.txt"
(cd "$TMP/src" && "$OLHA" c ../rt.lha "nested/a space.txt" top.txt) > "$TMP/rt-c.log" 2>&1
mkdir "$TMP/full" "$TMP/flat"
(cd "$TMP/full" && "$OLHA" x ../rt.lha) > "$TMP/rt-x.log" 2>&1
XRC=$?
(cd "$TMP/flat" && "$OLHA" e ../rt.lha) > "$TMP/rt-e.log" 2>&1
ERC=$?
if [ "$XRC" -eq 0 ] && cmp -s "$TMP/src/nested/a space.txt" "$TMP/full/nested/a space.txt" && \
   cmp -s "$TMP/src/top.txt" "$TMP/full/top.txt"; then
    ok "x keeps the directory path and the contents"
else
    bad "x of rt.lha: rc=$XRC or contents differ (see rt-x.log)"
fi
if [ "$ERC" -eq 0 ] && cmp -s "$TMP/src/nested/a space.txt" "$TMP/flat/a space.txt"; then
    ok "e extracts without the directory path"
else
    bad "e of rt.lha: rc=$ERC or contents differ (see rt-e.log)"
fi
echo "a replaced member" > "$TMP/src/nested/a space.txt"
(cd "$TMP/src" && "$OLHA" a ../rt.lha "nested/a space.txt") > "$TMP/rt-a.log" 2>&1
RC=$?
mkdir "$TMP/repl"
(cd "$TMP/repl" && "$OLHA" x ../rt.lha) > "$TMP/rt-x2.log" 2>&1
N=`"$OLHA" l "$TMP/rt.lha" 2>&1 | grep -c 'a space.txt$'`
if [ "$RC" -eq 0 ] && [ "$N" -eq 1 ] && \
   cmp -s "$TMP/src/nested/a space.txt" "$TMP/repl/nested/a space.txt"; then
    ok "a replaces a member of the same name"
else
    bad "a did not replace the member (rc=$RC, $N copies; see rt-a.log)"
fi

# --- Member names that are one file where names are cut to 14 bytes -------
mkdir "$TMP/cl"
(cd "$TMP/cl" && "$OLHA" x "$REFS/clash.lha") > "$TMP/cl.out" 2> "$TMP/cl.err"
RC=$?
P1=`cat "$TMP/cl/LongProgramName" 2>/dev/null`
P2=`cat "$TMP/cl/LongProgramName.info" 2>/dev/null`
D1=`cat "$TMP/cl/LongDrawerName1/f" 2>/dev/null`
D2=`cat "$TMP/cl/LongDrawerName2/f" 2>/dev/null`
if [ "$S5" = yes ]; then
    if [ "$RC" -eq 1 ] && \
       grep 'LongProgramName.info not extracted: .* LongProgramName ' "$TMP/cl.err" > /dev/null 2>&1 && \
       grep 'LongDrawerName2/f not extracted: .* LongDrawerName1/f ' "$TMP/cl.err" > /dev/null 2>&1 && \
       [ "$P1" = program ] && [ "$D1" = first ]; then
        ok "s5: clashing long names are refused, named, and nothing is overwritten"
    else
        bad "s5: clash.lha rc=$RC, or a message is missing, or a file was overwritten (see cl.err)"
    fi
    if grep 'LongProgramName (as .*LongProgramNam)' "$TMP/cl.out" > /dev/null 2>&1; then
        ok "s5: x shows the cut name of a long member"
    else
        bad "s5: x does not show the cut name (see cl.out)"
    fi
else
    if [ "$RC" -eq 0 ] && [ "$P1" = program ] && [ "$P2" = icon ] && \
       [ "$D1" = first ] && [ "$D2" = second ]; then
        ok "long names: all four members extracted"
    else
        bad "long names: clash.lha rc=$RC or contents differ (see cl.err)"
    fi
    skip "the s5 name checks (this filesystem keeps long names)"
fi

echo "RES smoke summary pass=$PASS fail=$FAIL skip=$SKIP"
if [ "$FAIL" -eq 0 ]; then
    echo "RES smoke PASS"
    exit 0
fi

echo "RES smoke FAIL $FAIL"
exit 1
