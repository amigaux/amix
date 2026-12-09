#!/bin/bash
# engstep.sh - the copy of the package database around the engine step.
# An older engine lays APKGENG; a cut there can zero the contents file and
# break the engine.  apkg keeps a settled copy of the contents file and of
# var/sadm/pkg/APKGENG with a marker, and the next apkg upgrade (or apkg
# recover) puts the copy back and lays APKGENG again.  apkg is cut at each
# point of the sequence (APKG_TEST_DIE_AT, the host build only) and in the
# engine; after one plain `apkg upgrade` the state must be whole: APKGENG
# 1.12.12, the contents file the copy with APKGENG's lines new, no marker,
# no copy, no journal.  And without a marker a leftover copy is only removed.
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
    else fail=$((fail + 1)); echo "  FAIL $what"; echo "$OUT" | sed 's/^/       | /'; fi
}

R=$WORK/root
LOG=$WORK/calls.log
MODE=$WORK/mode
STOCKMODE=$WORK/stockmode
SP=$R/var/sadm/pkg
C=$R/var/sadm/install/contents
CD=$R/var/sadm/install
SAVE=$R/var/apkg/engsave
mkdir -p "$WORK/repo/pkgs" "$WORK/bin" "$R/etc" "$R/var/apkg" \
         "$R/var/sadm/install" "$SP" "$R/usr/sbin"
printf 'fake datastream apkgeng-1.12.12\n' > "$WORK/repo/pkgs/apkgeng-1.12.12.pkg"
md5of() { md5sum "$1" | cut -d' ' -f1; }
sizeof() { wc -c < "$1" | tr -d ' '; }
P=$WORK/repo/pkgs
cat > "$WORK/repo/catalog" <<EOF
#apkg-catalog 1
apkgeng|1.12.12|APKGENG|apkgeng-1.12.12.pkg|$(md5of $P/apkgeng-1.12.12.pkg)|$(sizeof $P/apkgeng-1.12.12.pkg)|none|base|the package engine
EOF
md5sum "$WORK/repo/catalog" > "$WORK/repo/catalog.md5"

# the state before the step: other packages' lines, APKGENG 1.12.10's lines
# (size field 10), its records with a save/ subdirectory
before() {
    rm -rf "${SP:?}/"* "$R/var/apkg/txn"* "${SAVE:?}" "$R/var/apkg/log" "$R/var/apkg/engrec"
    { for i in $(seq 1 400); do
          printf '/usr/lib/other/f%04d f none 0644 root bin 2%03d 7 7 OTHER\n' $i $((i % 1000))
      done
      for b in installf pkgadd pkgchk pkginfo pkgrm; do
          printf '/usr/apkg/bin/%s f none 0755 root bin 10 1 1 APKGENG\n' $b
      done; } | sort > "$C"
    mkdir -p "$SP/APKGENG/save" "$SP/OTHER"
    printf 'PKG=APKGENG\nVERSION=1.12.10\n' > "$SP/APKGENG/pkginfo"
    printf 'pspool of 1.12.10\n' > "$SP/APKGENG/save/pspool"
    printf 'PKG=OTHER\nVERSION=1\n' > "$SP/OTHER/pkginfo"
    cp "$C" "$WORK/contents.before"
    sed 's/ 10 1 1 APKGENG$/ 12 1 1 APKGENG/' "$C" > "$WORK/contents.after"
    echo ok > "$MODE"; echo ok > "$STOCKMODE"
    : > "$LOG"
}

# lay 1.12.12 the way an engine does: APKGENG's lines, its records
cat > "$WORK/lay" <<EOF
#!/bin/sh
p=\$1
sed 's/ 10 1 1 APKGENG\$/ 12 1 1 APKGENG/' "$C" > "$C.t" && mv "$C.t" "$C"
rm -rf "$SP/\$p" "$SP/.save.\$p"; mkdir -p "$SP/\$p/save"
printf 'PKG=%s\nVERSION=1.12.12\n' "\$p" > "$SP/\$p/pkginfo"
printf 'pspool of 1.12.12\n' > "$SP/\$p/save/pspool"
EOF
# the installed engine (it starts an empty contents file when there is
# none, as vcfile() does): ok lays it; cutmv stops after mv_pkgdirs (the
# old record in .save.<pkginst>, ckpkgdirs' empty one in place); cutsw in
# its contents swap (t.contents part written, s.contents linked); cutend
# after it laid everything and removed its lock, before quit() removed
# .save.<pkginst>; these three leave the engine working; cut zeroes the contents file (its size
# kept), moves the old record to .save.<pkginst> and leaves a cut-short
# instance (an overwrite of another version), breaks the engine (crash
# from now on) and cuts the power (kills apkg and itself); crash: a bus
# error
cat > "$WORK/bin/pkgadd" <<EOF
#!/bin/sh
for a; do p=\$a; done
m=\$(cat $MODE)
echo "engine-\$m \$p" >> $LOG
[ -f "$C" ] || : > "$C"
case \$m in
ok)    sh $WORK/lay "\$p" ;;
cutmv) mv "$SP/\$p" "$SP/.save.\$p"; mkdir -p "$SP/\$p/install" "$SP/\$p/save"
       echo ok > $MODE; kill -KILL \$PPID \$\$ ;;
cutsw) sed 's/ 10 1 1 APKGENG\$/ 12 1 1 APKGENG/' "$C" | head -c 300 > "$CD/t.contents"
       rm -f "$CD/s.contents"; ln "$C" "$CD/s.contents"
       echo ok > $MODE; kill -KILL \$PPID \$\$ ;;
cutend) cp -r "$SP/\$p" "$SP/.save.\$p"; sh $WORK/lay "\$p"; mkdir -p "$SP/.save.\$p"
       echo ok > $MODE; kill -KILL \$PPID \$\$ ;;
cut)   n=\$(wc -c < "$C"); head -c \$n /dev/zero > "$C"
       mv "$SP/\$p" "$SP/.save.\$p"; mkdir -p "$SP/\$p"; : > "$SP/\$p/!I-Lock!"
       echo crash > $MODE
       kill -KILL \$PPID \$\$ ;;
crash) kill -BUS \$\$ ;;
esac
EOF
# the stock pkgadd: refuses a cut-short instance (and removes it), a
# contents file it cannot read and a whole instance of another version,
# as the 2.1c one does; lays it otherwise
cat > "$WORK/stock-pkgadd" <<EOF
#!/bin/sh
for a; do p=\$a; done
echo "stock \$p" >> $LOG
[ -f "$C" ] || { : > "$C"; echo "## Software contents file initialized"; }
if [ -f "$SP/\$p/!I-Lock!" ]; then
    rm -rf "$SP/\$p"
    echo "The installation of this package was previously terminated"; exit 4
fi
if [ "\$(cat $STOCKMODE)" = cutsw ]; then
    echo ok > $STOCKMODE
    sed 's/ 10 1 1 APKGENG\$/ 12 1 1 APKGENG/' "$C" > "$CD/t.contents"
    mv "$C" "$CD/s.contents"
    kill -KILL \$PPID \$\$
fi
if [ "\$(cat $STOCKMODE)" = cut ]; then
    echo ok > $STOCKMODE
    mkdir -p "$SP/\$p"; : > "$SP/\$p/!I-Lock!"
    kill -KILL \$PPID \$\$
fi
if tr -d '\\000' < "$C" | cmp -s - "$C"; then :; else
    echo "The following files are already installed on the system and are being"
    echo "used by another package:"; exit 4
fi
if [ -f "$SP/\$p/pkginfo" ] && ! grep -q '^VERSION=1.12.12\$' "$SP/\$p/pkginfo"; then
    echo "Unable to determine whether to overwrite an existing package"
    echo "instance, or add a new instance."; exit 5
fi
sh $WORK/lay "\$p"
echo ok > $MODE
EOF
cat > "$WORK/bin/pkgrm" <<EOF
#!/bin/sh
exit 0
EOF
chmod +x "$WORK/bin/"* "$WORK/stock-pkgadd" "$WORK/lay"
cp "$WORK/stock-pkgadd" "$R/usr/sbin/pkgadd"
cat > "$R/etc/apkg.conf" <<EOF
repo=file://$WORK/repo
cachedir=$R/var/apkg/cache
keepcache=1
pkgadd=$WORK/bin/pkgadd
pkgrm=$WORK/bin/pkgrm
admin=$R/var/apkg/admin
EOF
export APKG_ROOT=$R
"$APKG" update > /dev/null 2>&1 || { echo "apkg update failed"; exit 1; }

# whole: 1.12.12 laid, the contents the copy with APKGENG's lines new
whole() {
    grep -q '^VERSION=1.12.12$' "$SP/APKGENG/pkginfo" &&
    [ ! -f "$SP/APKGENG/!I-Lock!" ] &&
    grep -q '1.12.12' "$SP/APKGENG/save/pspool" &&
    cmp -s "$C" "$WORK/contents.after" &&
    [ -f "$SP/OTHER/pkginfo" ] &&
    [ ! -e "$SAVE" ] && [ ! -e "$R/var/apkg/txn" ] && [ ! -e "$R/var/apkg/engrec" ] &&
    [ ! -e "$SP/APKGENG.apkgold" ] && [ ! -e "$SP/APKGENG.apkgnew" ] &&
    [ ! -e "$SP/.save.APKGENG" ]
}
plain() { OUT=$("$APKG" upgrade 2>&1); rc=$?; }

echo "== engine step: the copy =="
# 0. no cut: the copy is made and gone, the step is whole
before; plain
check "no cut: rc 0" [ $rc -eq 0 ]
check "no cut: whole, no copy left" whole
check "no cut: the engine laid it once" [ "$(grep -c '^engine-ok' "$LOG")" -eq 1 ]

# 1. apkg cut at each point of its own sequence; then one plain upgrade
for pt in copy premarker preengine postengine settle postsettle postmarker; do
    before
    OUT=$(APKG_TEST_DIE_AT=$pt "$APKG" upgrade 2>&1); rc=$?
    check "$pt: apkg cut there (rc 99)" [ $rc -eq 99 ]
    case $pt in
    copy|premarker)
        check "$pt: no marker yet" [ ! -f "$SAVE/STEP" ] ;;
    preengine)
        check "$pt: marker, the copy is the state before" \
            eval 'cmp -s "$SAVE/contents" "$WORK/contents.before" && [ -f "$SAVE/STEP" ]' ;;
    settle|postsettle)
        check "$pt: marker set, the contents file newer and whole" \
            eval '[ -f "$SAVE/STEP" ] && cmp -s "$C" "$WORK/contents.after"' ;;
    postmarker)
        check "$pt: marker gone, the copy still there" \
            eval '[ ! -f "$SAVE/STEP" ] && [ -d "$SAVE" ]' ;;
    esac
    : > "$LOG"; plain
    check "$pt: the plain upgrade after it, rc 0" [ $rc -eq 0 ]
    check "$pt: whole after it" whole
    case $pt in
    preengine|postengine|settle|postsettle)
        check "$pt: the copy put back, said in one line" \
            grep -q '^apkg: the engine step was cut; restored the contents file and the APKGENG records from before it (copy of ' <<< "$OUT"
        check "$pt: ... and in var/apkg/log" grep -q 'the engine step was cut; restored' "$R/var/apkg/log"
        check "$pt: APKGENG laid again (the new engine installed)" grep -q '^engine-ok APKGENG' "$LOG" ;;
    *)  check "$pt: nothing restored" eval '! grep -q "restored the contents" <<< "$OUT"' ;;
    esac
done

# 2. the cut in the engine: the contents zeroed, the engine broken
before; echo cut > "$MODE"
OUT=$("$APKG" upgrade 2>&1); rc=$?
check "engine cut: apkg killed, marker and journal stay" \
    eval '[ -f "$SAVE/STEP" ] && [ -f "$R/var/apkg/txn" ]'
check "engine cut: the contents file zeroed" eval '! tr -d "\\000" < "$C" | cmp -s - "$C"'
: > "$LOG"; plain
check "engine cut: plain upgrade rc 0" [ $rc -eq 0 ]
check "engine cut: the copy put back, said in one line" grep -q '^apkg: the engine step was cut; restored' <<< "$OUT"
check "engine cut: the broken engine crashed, the stock pkgadd laid it" \
    eval 'grep -q "^engine-crash APKGENG" "$LOG" && grep -q "^stock APKGENG" "$LOG"'
check "engine cut: the stock pkgadd refused nothing (ran once)" [ "$(grep -c '^stock' "$LOG")" -eq 1 ]
check "engine cut: whole" whole
plain
check "engine cut: a second plain upgrade rc 0, still whole" eval '[ $rc -eq 0 ] && whole'

# 3. cut during the restore, then again in the re-lay: the copy is the
#    first one throughout
before; echo cut > "$MODE"
"$APKG" upgrade > /dev/null 2>&1 &
wait $! 2>/dev/null
cp "$SAVE/contents" "$WORK/copy.first"
OUT=$(APKG_TEST_DIE_AT=restore "$APKG" upgrade 2>&1); rc=$?
check "restore cut: rc 99, marker stays" eval '[ $rc -eq 99 ] && [ -f "$SAVE/STEP" ]'
echo cut > "$MODE"
OUT=$("$APKG" upgrade 2>&1); rc=$?
check "re-lay cut: the marker and the first copy stay" \
    eval '[ -f "$SAVE/STEP" ] && cmp -s "$SAVE/contents" "$WORK/copy.first"'
echo ok > "$MODE"
: > "$LOG"; plain
check "after both: plain upgrade rc 0" [ $rc -eq 0 ]
check "after both: whole" whole

# 3b. the stock pkgadd's run: the restored 1.12.10 records are set aside
#     (var/apkg/engrec) for it.  A cut after the move, in the stock pkgadd,
#     and after it laid APKGENG before the set-aside goes; each time one
#     plain upgrade ends whole with nothing left aside
for pt in aside stockcut stocklaid; do
    before; echo cut > "$MODE"
    "$APKG" upgrade > /dev/null 2>&1 &
    wait $! 2>/dev/null
    case $pt in
    stockcut) echo cut > "$STOCKMODE"
              OUT=$("$APKG" upgrade 2>&1) ;;
    *)        OUT=$(APKG_TEST_DIE_AT=$pt "$APKG" upgrade 2>&1) ;;
    esac
    case $pt in
    aside)     check "$pt: cut with the records aside, none in place" \
                   eval '[ -d "$R/var/apkg/engrec" ] && [ ! -e "$SP/APKGENG" ] && [ -f "$SAVE/STEP" ]' ;;
    stockcut)  check "$pt: cut in the stock pkgadd, the records aside" \
                   eval '[ -d "$R/var/apkg/engrec" ] && [ -f "$SP/APKGENG/!I-Lock!" ] && [ -f "$SAVE/STEP" ]' ;;
    stocklaid) check "$pt: cut with 1.12.12 laid, the old records still aside" \
                   eval '[ -d "$R/var/apkg/engrec" ] && grep -q "^VERSION=1.12.12\$" "$SP/APKGENG/pkginfo" && [ -f "$SAVE/STEP" ]' ;;
    esac
    : > "$LOG"; plain
    check "$pt: the plain upgrade after it, rc 0" [ $rc -eq 0 ]
    check "$pt: whole, nothing left aside" whole
done

# 3d. the old engine's own cut-short states, in its order, and the stock
#     pkgadd's swap with no contents file at all: each time one plain
#     upgrade puts the copy back before any engine runs and ends whole
for st in cutmv cutsw cutend stockswap; do
    before
    case $st in
    stockswap) echo cut > "$MODE"
               "$APKG" upgrade > /dev/null 2>&1 &
               wait $! 2>/dev/null
               echo cutsw > "$STOCKMODE" ;;
    *)         echo $st > "$MODE" ;;
    esac
    "$APKG" upgrade > /dev/null 2>&1 &
    wait $! 2>/dev/null
    case $st in
    cutmv)     check "$st: the old record in .save.APKGENG, an empty one in place" \
                   eval '[ -f "$SP/.save.APKGENG/pkginfo" ] && [ ! -f "$SP/APKGENG/pkginfo" ] && [ -f "$SAVE/STEP" ]' ;;
    cutsw)     check "$st: t.contents and s.contents left, the marker set" \
                   eval '[ -f "$CD/t.contents" ] && [ -f "$CD/s.contents" ] && [ -f "$SAVE/STEP" ]' ;;
    cutend)    check "$st: 1.12.12 laid, .save.APKGENG left, the marker set" \
                   eval 'grep -q "^VERSION=1.12.12\$" "$SP/APKGENG/pkginfo" && [ -d "$SP/.save.APKGENG" ] && [ -f "$SAVE/STEP" ]' ;;
    stockswap) check "$st: no contents file, s.contents and t.contents, the marker set" \
                   eval '[ ! -e "$C" ] && [ -f "$CD/s.contents" ] && [ -f "$CD/t.contents" ] && [ -f "$SAVE/STEP" ]' ;;
    esac
    : > "$LOG"; plain
    check "$st: the plain upgrade after it, rc 0" [ $rc -eq 0 ]
    check "$st: the copy put back" grep -q '^apkg: the engine step was cut; restored' <<< "$OUT"
    check "$st: whole" whole
    check "$st: no contents file initialized empty" eval '! grep -q "contents file initialized" <<< "$OUT"'
    rm -f "$CD/t.contents" "$CD/s.contents"
done

# 3c. without a marker, records a cut left aside and a whole record in
#     place: the set-aside goes, nothing else changes
before; plain
mkdir -p "$R/var/apkg/engrec"; printf 'PKG=APKGENG\nVERSION=1.12.10\n' > "$R/var/apkg/engrec/pkginfo"
: > "$LOG"; plain
check "set aside, no marker: rc 0, whole, the set-aside gone" eval '[ $rc -eq 0 ] && whole'
check "set aside, no marker: no engine run" [ ! -s "$LOG" ]

# 4. no marker, a leftover copy, the contents file whole and newer (the
#    step finished, something else installed since): the copy is removed,
#    nothing restored
before; plain
printf '/usr/lib/later/x f none 0644 root bin 5 1 1 LATER\n' >> "$C"
sort -o "$C" "$C"; cp "$C" "$WORK/contents.later"
mkdir -p "$SAVE/APKGENG"; cp "$WORK/contents.before" "$SAVE/contents"
OUT=$("$APKG" upgrade 2>&1); rc=$?
check "leftover copy: rc 0" [ $rc -eq 0 ]
check "leftover copy: removed" [ ! -e "$SAVE" ]
check "leftover copy: the newer contents kept" cmp -s "$C" "$WORK/contents.later"
check "leftover copy: nothing restored" eval '! grep -q "restored" <<< "$OUT"'

# 5. apkg -f recover discards the copy with the journal
before; echo cut > "$MODE"
"$APKG" upgrade > /dev/null 2>&1
cp "$SAVE/contents" "$WORK/copy.first"
echo ok > "$MODE"
OUT=$("$APKG" -f recover 2>&1); rc=$?
check "-f recover: the copy discarded, said" grep -q "^discarding the copy of the package database" <<< "$OUT"
check "-f recover: the journal discarded, said" grep -q "^discarding the journal (-f)" <<< "$OUT"
check "-f recover: nothing restored" eval '! grep -q "restored the contents" <<< "$OUT"'
check "-f recover: the first copy is not kept" eval '! cmp -s "$SAVE/contents" "$WORK/copy.first" 2>/dev/null'
# (-f is the user giving the step up: what is left is theirs to repair)

echo "== engine step: $pass passed, $fail failed =="
[ $fail -eq 0 ]
