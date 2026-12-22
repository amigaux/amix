#!/bin/sh
# kbootset-consumer.sh - apkg's install record against its consumer.
#
# Copyright (c) 2026 Jussi Alanärä.  MIT license - see ../LICENSE.
#
# run-tests.sh proves the record apkg writes is C2-2 §2 to the byte and
# that the trigger speaks C2-4 to a mock.  This script closes the loop
# with the REAL reader: it builds kbootset from the dlm kit (amix's
# kernel/dlm) with its own Makefile (build dir redirected into tests/work,
# so the kit tree is only read), lays an empty boot store in
# an image, has tools/repo/gen-catalog.py describe a kernel package from its
# own sidecar, and lets apkg install it and call that
# kbootset through a wrapper that adds what a host build needs (--image,
# the box facts).  kbootset's gate 1 then compares every member with the
# `file` line apkg wrote; gate 2 compares the record's kabi with the
# kernel's sidecar.  Last, a module kernel with two module packages, the
# second's .moddata depend= naming the first: the compose check refuses to
# remove the first by the real kbootset's gate 3 on its shadow root, and
# the way out of a tree where it is gone is checked.  The objects are the 1.1
# repository's monsw and z3660rtg (k46) when AMIX_K46_MODS names a
# directory holding them, else stand-ins from tests/mkmod.py.
#
# Not part of the run-tests.sh count: it needs the dlm kit, a host cc and
# zlib.  The kit is the first argument, else $AMIX_DLM, else kernel/dlm
# of the amix checkout this directory is in.  Without the kit it
# says SKIP, names AMIX_DLM, and exits 77 (the automake skip code), so a
# missing kit is never a silent pass; with it, a kbootset that does not
# build fails the script.
#
# Usage: sh tests/kbootset-consumer.sh [path-to-amix/kernel/dlm]

set -u
SRC=$(cd "$(dirname "$0")/.." && pwd)
DLM=${1:-${AMIX_DLM:-$SRC/../../../../kernel/dlm}}
WORK=$SRC/tests/work/kconsumer
PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); echo "PASS: $1"; }
bad() { FAIL=$((FAIL + 1)); echo "FAIL: $1"; [ -n "${2:-}" ] && { \
        echo "----- output -----"; echo "$2"; echo "------------------"; }; }

if [ ! -f "$DLM/Makefile" ] || [ ! -d "$DLM/kbootset" ]; then
    echo "SKIP: kbootset consumer NOT RUN - no dlm kit (Makefile +" \
         "kbootset/) at $DLM" >&2
    echo "SKIP: set AMIX_DLM=<path to amix/kernel/dlm> (or pass it as" \
         "the first argument)" >&2
    exit 77
fi
DLM=$(cd "$DLM" && pwd)
make -C "$SRC" host >/dev/null || { echo "host build failed"; exit 1; }
APKG=$SRC/apkg
rm -rf "${WORK:?}"; mkdir -p "$WORK/bin" "$WORK/cache"

# kbootset is built by the dlm kit's own Makefile, so a source file it
# gains is picked up here too.  B= points its build directory into
# tests/work: nothing is written inside the kit tree.  Once the tree is
# there, a build that fails is a FAIL, never a SKIP.
make -C "$DLM" B="$WORK/dlm" "$WORK/dlm/kbootset" > "$WORK/kb.err" 2>&1 \
    && [ -x "$WORK/dlm/kbootset" ] \
    && ok "kbootset built by the dlm kit's Makefile at $(git -C "$DLM" log -1 --format=%h 2>/dev/null)" \
    || { bad "kbootset did not build from $DLM" "$(tail -20 "$WORK/kb.err")"
         echo "== kbootset consumer: $PASS passed, $FAIL failed =="; exit 1; }
cp "$WORK/dlm/kbootset" "$WORK/kbootset"
KB=$WORK/kbootset
IMG=$WORK/disk.img
T=$WORK/root                      # the -R target
mkdir -p "$T/var/kbootset" "$T/var/sadm/install" "$T/var/sadm/pkg"
head -c 8454144 /dev/zero > "$IMG"
head -c 20000 /dev/urandom > "$WORK/boot2.bin"
"$KB" --image "$IMG" --offset 65536 create 8388608 "$WORK/boot2.bin" >/dev/null \
    && ok "an empty boot store laid in the image" || bad "store create failed"

# --- a kernel package: /stand/k46/unix + its C2-3 sidecar ---
sha()  { sha256sum "$1" | cut -c1-64; }
size() { wc -c < "$1" | tr -d ' '; }
# The kit's compiler pin as kernel-space packages carry it, gcc-<gcc>-<commit>,
# read from kernel/dlm/toolchain.pin (AMIX_TOOLCHAIN_PIN names another file),
# so a toolchain repin needs no edit here; outside the monorepo, a neutral one.
PIN=$(awk '$1 == "gcc" { g = $2 } $1 == "commit" { c = $2 }
    END { if (g != "" && c != "") print "gcc-" g "-" c }' \
    "${AMIX_TOOLCHAIN_PIN:-$SRC/../../../../kernel/dlm/toolchain.pin}" 2>/dev/null)
PIN=${PIN:-gcc-2.7.2.3-0000000}
mkkernel() {   # mkkernel <dir> <sidecar kabi>
    mkdir -p "$1"
    head -c 700000 /dev/urandom > "$1/unix"
    cat > "$1/kabi" <<EOF
kabi=$2
family=KD060-A
line=k46
pin=$PIN
build=68060-260928-52
size=$(size "$1/unix")
sha256=$(sha "$1/unix")
loader-min=1
root=zorro:0202:54
rootfs=ufs
EOF
}
mkds() {       # mkds <out> <pkginst> <version> <payload dir>   (tests/mkds.py)
    mkdir -p "$(dirname "$1")"
    printf 'DIR /stand\nDIR /stand/k46\nCOPY /stand/k46/unix %s/unix\nCOPY /stand/k46/kabi %s/kabi\n' "$4" "$4" \
        | python3 "$SRC/tests/mkds.py" "$1" "$2" "$3"
}
# one staging root per version; the catalog of the good versions comes from
# tools/repo/gen-catalog.py, which takes kabi=/pin= from the sidecar inside
# the package (C2-3) -- the round trip gate 2 checks byte for byte
GEN=$SRC/../../tools/repo/gen-catalog.py
for v in 1.1.0 1.1.1 1.1.2; do
    mkdir -p "$WORK/st/$v"; echo "KERNKD60: kernel-kd060a" > "$WORK/st/$v/names.conf"
done
mkkernel "$WORK/k1" static
mkds "$WORK/st/1.1.0/kernel/kernel-kd060a-1.1.0.pkg" KERNKD60 1.1.0 "$WORK/k1"
mkkernel "$WORK/k2" k46.1.0           # sidecar disagrees with the catalog
mkds "$WORK/st/1.1.1/kernel/kernel-kd060a-1.1.1.pkg" KERNKD60 1.1.1 "$WORK/k2"
mkkernel "$WORK/k3" static
mkds "$WORK/st/1.1.2/kernel/kernel-kd060a-1.1.2.pkg" KERNKD60 1.1.2 "$WORK/k3"
rm -rf "${WORK:?}/repo"; mkdir -p "$WORK/repo"
mkcat() {      # mkcat <version>: gen-catalog's catalog for that staging root
    ln -sfn "$WORK/st/$1" "$WORK/repo/pkgs"
    python3 "$GEN" -o "$WORK/repo" "$WORK/st/$1" > "$WORK/gen.out" 2>&1
}
# what a catalog NOT made from the sidecar would say (the defect fix 3 of
# 2026-10-25 closes): kabi=static for a kernel whose sidecar says k46.1.0
badcat() {
    f=kernel/kernel-kd060a-$1.pkg; ln -sfn "$WORK/st/$1" "$WORK/repo/pkgs"
    rm -f "${WORK:?}/repo/catalog.md5"
    rm -f "${WORK:?}/repo/catalog.md5"
    printf '#apkg-catalog 1\n#ext kpkg 1\n#kpkg kernel-kd060a %s role=kernel line=k46 kabi=static pin=%s size=%s sha256=%s file=%s pkginst=KERNKD60\n#end kpkg\n' \
        "$1" $PIN "$(size "$WORK/st/$1/$f")" "$(sha "$WORK/st/$1/$f")" "$f" > "$WORK/repo/catalog"
}

# the pkgadd stand-in: copies the payload into the target and writes the
# SVR4 contents lines a real pkgadd -R writes (paths as the target sees them)
cat > "$WORK/bin/pkgadd" <<'EOF'
#!/bin/sh
T=; F=; I=
while [ $# -gt 0 ]; do
    case "$1" in -R) T=$2; shift 2 ;; -d) F=$2; shift 2 ;; -a) shift 2 ;;
    -n) shift ;; *) I=$1; shift ;; esac
done
C=$T/var/sadm/install/contents; touch $C
grep -v " $I\$" $C > $C.t; mv "${C:?}.t" "${C:?}"
mkdir -p $T/var/sadm/pkg/$I; echo "PKG=$I" > $T/var/sadm/pkg/$I/pkginfo
echo "/stand d none 0755 root sys $I" >> $C
echo "/stand/k46 d none 0755 root sys $I" >> $C
sed -n 's/^COPY //p' $F | while read p h; do
    mkdir -p $(dirname $T$p); cp $h $T$p
    echo "$p f none 0644 root sys $(wc -c < $T$p) 1 1 $I" >> $C; done
EOF
# kbootset as the box would see it, plus the host-build facts: apkg calls
# "<this> -R <t> --journal <j> build|commit", and for the compose check
# (0.3.19) "<this> --has build-check", then "<this> -R <shadow> --journal
# <j> build [--check]"
cat > "$WORK/bin/kbootset" <<EOF
#!/bin/sh
echo "kbootset \$*" >> $WORK/kb.log
[ "\$1" = --has ] && exec $KB "\$@"
opts=; cmd=; rest=
for a; do
    if [ -z "\$cmd" ]; then
        case "\$a" in build|commit|status|check|collect) cmd=\$a ;; *) opts="\$opts \$a" ;; esac
    else rest="\$rest \$a"; fi
done
if [ "\$cmd" = build ]; then
    exec $KB \$opts --image $IMG --offset 65536 build \$rest --line 46 \
        --bootdev zorro:0202:54 --rootdev zorro:0202:54 --rootfs ufs --mem 16777216 \
        --root "sd id=02025400 base=00000000 unit=6 slice=1"
fi
exec $KB \$opts --image $IMG --offset 65536 \$cmd \$rest
EOF
# the pkgrm stand-in: deletes the instance's files and its contents lines
cat > "$WORK/bin/pkgrm" <<'EOF'
#!/bin/sh
T=; I=
while [ $# -gt 0 ]; do
    case "$1" in -R) T=$2; shift 2 ;; -a) shift 2 ;; -n|-E) shift ;;
    *) I=$1; shift ;; esac
done
C=$T/var/sadm/install/contents
awk -v i="$I" '$2 == "f" && $NF == i { print $1 }' $C | while read p; do rm -f "$T$p"; done
grep -v " $I\$" $C > $C.t; mv "${C:?}.t" "${C:?}"
rm -rf "${T:?}/var/sadm/pkg/${I:?}"
EOF
chmod +x "$WORK/bin/pkgadd" "$WORK/bin/pkgrm" "$WORK/bin/kbootset"
cat > "$WORK/apkg.conf" <<EOF
repo=file://$WORK/repo
cachedir=$WORK/cache
pkgadd=$WORK/bin/pkgadd
pkgrm=$WORK/bin/pkgrm
admin=$WORK/admin
kbootset=$WORK/bin/kbootset
EOF
unset APKG_ROOT
A() { "$APKG" -c "$WORK/apkg.conf" -R "$T" "$@"; }

mkcat 1.1.0
grep -q "^#kpkg kernel-kd060a 1.1.0 role=kernel line=k46 kabi=static pin=$PIN " "$WORK/repo/catalog" \
    && ok "gen-catalog wrote the #kpkg line with the sidecar's kabi and pin" \
    || bad "gen-catalog output" "$(cat "$WORK/gen.out" "$WORK/repo/catalog")"
A update >/dev/null 2>&1
OUT=$(A install kernel-kd060a 2>&1); rc=$?
[ $rc -eq 0 ] && ok "apkg installs the kernel and the real kbootset builds + commits (rc 0)" \
    || bad "first install through the real kbootset (rc=$rc)" "$OUT"
echo "$OUT" | grep -q "^apkg: generation 1 .*" \
    && ok "apkg repeats kbootset's last line: $(echo "$OUT" | grep '^apkg: generation')" \
    || bad "no generation line repeated" "$OUT"
grep -q "^file /stand/k46/unix $(size "$T/stand/k46/unix") $(sha "$T/stand/k46/unix")$" \
    "$T/var/apkg/kpkg/KERNKD60" && ok "the record gate 1 accepted (file KERNKD60, the pkginst: C2-2 v4) names /stand/k46/unix by size and sha256" \
    || bad "record content" "$(cat "$T/var/apkg/kpkg/KERNKD60")"
"$KB" --image "$IMG" --offset 65536 status > "$WORK/st1" 2>&1
grep -q "generation 1 " "$WORK/st1" && ok "the store holds generation 1" \
    || bad "store after the first install" "$(cat "$WORK/st1")"

grep -q "^kabi $(sed -n 's/^kabi=//p' "$T/stand/k46/kabi")$" "$T/var/apkg/kpkg/KERNKD60" && \
grep -q "^pin $(sed -n 's/^pin=//p' "$T/stand/k46/kabi")$" "$T/var/apkg/kpkg/KERNKD60" \
    && ok "sidecar -> gen-catalog -> apkg record: kabi and pin arrive byte for byte" \
    || bad "record kabi/pin differ from the sidecar" "$(cat "$T/var/apkg/kpkg/KERNKD60")"

# gate 2: a catalog NOT made from the sidecar (kabi=static) against a
# sidecar that says k46.1.0 -> status 4.  Since apkg 0.3.19 the compose
# check meets it first, on a shadow root: apkg exit 7, the gate's line on,
# and nothing installed -- the target tree byte-identical before and after
badcat 1.1.1; A update >/dev/null 2>&1
manifest() { ( cd "$T" && find . -type f | LC_ALL=C sort | xargs sha256sum ); }
manifest > "$WORK/man.before"
: > "$WORK/kb.log"
OUT=$(A upgrade kernel-kd060a 2>&1); rc=$?
[ $rc -eq 7 ] && echo "$OUT" | grep -q "^kbootset: .*gate 2" && \
echo "$OUT" | grep -q "the compose check refused this set (kbootset build.*, status 4): nothing was installed" \
    && ok "a real gate 2 refusal, met by the compose check: apkg exit 7, the gate's line on" \
    || bad "gate-2 compose refusal (rc=$rc)" "$OUT"
grep -q "^kbootset -R $T/var/apkg/shadow\.[0-9]* --journal $T/var/apkg/shadow\.[0-9]*/var/kbootset/journal build" "$WORK/kb.log" && \
! grep -q "^kbootset -R $T --journal" "$WORK/kb.log" \
    && ok "the real kbootset built on the shadow root, and the trigger never ran: $(grep -c . "$WORK/kb.log") calls" \
    || bad "kbootset calls" "$(cat "$WORK/kb.log")"
if "$KB" --has build-check >/dev/null 2>&1; then
    grep -q " build --check\$" "$WORK/kb.log" && ok "this kbootset has build --check, and apkg asked for it" \
        || bad "build --check not used" "$(cat "$WORK/kb.log")"
else
    grep -q " build\$" "$WORK/kb.log" && ok "this kbootset has no build --check: apkg fell back to a plain build" \
        || bad "plain build not used" "$(cat "$WORK/kb.log")"
fi
manifest > "$WORK/man.after"
cmp -s "$WORK/man.before" "$WORK/man.after" \
    && ok "the refused set left the installed tree byte-identical ($(grep -c . "$WORK/man.after") files)" \
    || bad "the target tree changed" "$(diff "$WORK/man.before" "$WORK/man.after")"
ls -d "$T"/var/apkg/shadow.* >/dev/null 2>&1 && bad "a shadow root was left" "$(ls -d "$T"/var/apkg/shadow.*)" \
    || ok "no shadow root left"
"$KB" --image "$IMG" --offset 65536 status > "$WORK/st2" 2>&1
cmp -s "$WORK/st1" "$WORK/st2" && ok "the refused build left the store as it was" \
    || bad "store changed after a refusal" "$(diff "$WORK/st1" "$WORK/st2")"

# gate 1: a member changed by hand after apkg recorded it
mkcat 1.1.2; A update >/dev/null 2>&1
OUT=$(A upgrade kernel-kd060a 2>&1); rc=$?
[ $rc -eq 0 ] && ok "the next good upgrade commits again (rc 0)" || bad "upgrade (rc=$rc)" "$OUT"
# (complement the byte: the kernel is random, so a constant written over it
# is the same byte one time in 256)
v=$(od -An -tu1 -j 1000 -N 1 "$T/stand/k46/unix" | tr -d ' ')
printf "\\$(printf %03o $((255 - v)))" \
    | dd of="$T/stand/k46/unix" bs=1 seek=1000 conv=notrunc 2>/dev/null
[ "$(cmp -l "$WORK/k3/unix" "$T/stand/k46/unix" | wc -l)" -eq 1 ] \
    || bad "the hand change did not change exactly one byte"
OUT=$("$WORK/bin/kbootset" -R "$T" --journal "$T/var/kbootset/journal" build 2>&1); rc=$?
[ $rc -eq 4 ] && echo "$OUT" | grep -q "gate 1" \
    && ok "kbootset gate 1 refuses a member that no longer matches apkg's record" \
    || bad "gate 1 against a hand-changed member (rc=$rc)" "$OUT"

# gate 5, store space, a refusal only commit makes: a kernel bigger than
# the 8 MiB store.  A kbootset with build --check refuses it before the
# install; one without builds it, so the set installs and commit refuses:
# the pending note says so, and every command shows it until a commit works
mkdir -p "$WORK/st/1.1.3"; echo "KERNKD60: kernel-kd060a" > "$WORK/st/1.1.3/names.conf"
mkkernel "$WORK/k4" static
head -c 7500000 /dev/urandom > "$WORK/k4/unix"
sed -i -e "s/^size=.*/size=$(size "$WORK/k4/unix")/" -e "s/^sha256=.*/sha256=$(sha "$WORK/k4/unix")/" "$WORK/k4/kabi"
mkds "$WORK/st/1.1.3/kernel/kernel-kd060a-1.1.3.pkg" KERNKD60 1.1.3 "$WORK/k4"
mkcat 1.1.3; A update >/dev/null 2>&1
manifest > "$WORK/man.before"
OUT=$(A upgrade kernel-kd060a 2>&1); rc=$?
if "$KB" --has build-check >/dev/null 2>&1; then
    manifest > "$WORK/man.after"
    [ $rc -eq 7 ] && echo "$OUT" | grep -q "^kbootset: .*gate 5" && \
    echo "$OUT" | grep -q "(kbootset build --check, status 4): nothing was installed" && \
    cmp -s "$WORK/man.before" "$WORK/man.after" && [ ! -f "$T/var/apkg/kspace.pending" ] \
        && ok "gate 5 (commit's own) refused by build --check before the install; the tree byte-identical" \
        || bad "gate 5 under build --check (rc=$rc)" "$OUT"
else
    [ $rc -eq 7 ] && echo "$OUT" | grep -q "refused at a gate (status 4): .*gate 5" && \
    grep -q "^gate .*gate 5" "$T/var/apkg/kspace.pending" 2>/dev/null && \
    echo "$OUT" | grep -q "kernel space: a package is installed that no boot generation holds" && \
    echo "$OUT" | grep -q "the generations committed before still boot: the next boot tries generation 2 (on trial), and generation 1 is the default" \
        && ok "gate 5 is commit's: a plain build cannot see it, the set installs and the pending note says so" \
        || bad "gate 5 after the install (rc=$rc)" "$OUT $(cat "$T/var/apkg/kspace.pending" 2>&1)"
    OUT=$(A list 2>&1)
    echo "$OUT" | grep -q "no boot generation holds" && ok "... the next command shows the note" \
        || bad "note not shown" "$OUT"
    OUT=$(A recover 2>&1); rc=$?
    [ $rc -eq 7 ] && [ -f "$T/var/apkg/kspace.pending" ] \
        && ok "... apkg recover tries again, is refused again, and the note stays" \
        || bad "recover with the note (rc=$rc)" "$OUT"
fi

# --- depend=: a remove the real gate 3 refuses in the compose check ----
# a module kernel (kabi k46.1.2), then LO and HI, HI's depend= naming LO
MODS=${AMIX_K46_MODS:-}
if [ -n "$MODS" ] && [ -f "$MODS/monsw" ] && [ -f "$MODS/z3660rtg" ]; then
    LO=monsw; HI=z3660rtg; cp "$MODS/monsw" "$MODS/z3660rtg" "$WORK/"
else
    LO=mbase; HI=mtop
    python3 "$SRC/tests/mkmod.py" "$WORK/mbase" name=mbase kabi=k46.1.2 \
        cc=$PIN cpu=68040 class=boot match=always
    python3 "$SRC/tests/mkmod.py" "$WORK/mtop" name=mtop kabi=k46.1.2 \
        cc=$PIN cpu=68040 class=boot match=always depend=mbase
fi
mkkernel "$WORK/k5" k46.1.2
mkdir -p "$WORK/st/1.1.4"
printf 'KERNKD60: kernel-kd060a\nMODLO: %s-k46\nMODHI: %s-k46\n' $LO $HI > "$WORK/st/1.1.4/names.conf"
mkds "$WORK/st/1.1.4/kernel/kernel-kd060a-1.1.4.pkg" KERNKD60 1.1.4 "$WORK/k5"
for m in "$LO MODLO" "$HI MODHI"; do set -- $m
    printf 'DIR /etc\nDIR /etc/conf\nDIR /etc/conf/mod.d\nCOPY /etc/conf/mod.d/%s %s\n' $1 "$WORK/$1" \
        | python3 "$SRC/tests/mkds.py" "$WORK/st/1.1.4/kernel/$1-1.0.pkg" $2 1.0
done
mkcat 1.1.4; A update >/dev/null 2>&1
OUT=$(A upgrade kernel-kd060a 2>&1 && A install $LO-k46 $HI-k46 2>&1); rc=$?
[ $rc -eq 0 ] && ok "the real kbootset commits a module kernel with $LO and $HI ($HI depend=$LO)" \
    || bad "module generation (rc=$rc)" "$OUT"
"$KB" --image "$IMG" --offset 65536 status > "$WORK/st3" 2>&1
cp "$T/var/sadm/install/contents" "$WORK/c3"
nochange() {
    "$KB" --image "$IMG" --offset 65536 status > "$WORK/st4" 2>&1
    cmp -s "$WORK/st3" "$WORK/st4" && cmp -s "$WORK/c3" "$T/var/sadm/install/contents" \
        && [ -f "$T/etc/conf/mod.d/$LO" ] && [ -f "$T/var/apkg/kpkg/MODLO" ] && [ ! -f "$T/var/apkg/txn" ]
}
for how in "remove $LO-k46" "remove MODLO" "--force-remove-essential remove $LO-k46" "purge $LO-k46"; do
    OUT=$(A $how 2>&1); rc=$?
    [ $rc -eq 7 ] && echo "$OUT" | grep -q "gate 3.*$HI depends on $LO" \
        && echo "$OUT" | grep -q "the compose check refused this set (kbootset build.*status 4): nothing was removed" \
        && ok "apkg $how: the compose check's gate 3 refuses it (exit 7): $HI depends on $LO" \
        || bad "apkg $how (rc=$rc)" "$OUT"
    nochange && ok "... nothing changed: store, contents, object, record; no journal" \
        || bad "apkg $how changed something" "$(diff "$WORK/st3" "$WORK/st4")"
done
# a disable line takes the dependent out of the generation for both
mkdir -p "$T/etc/conf/modreg.local.d"
printf 'disable  # off\n' > "$T/etc/conf/modreg.local.d/$HI"
OUT=$(A remove $LO-k46 2>&1); rc=$?
[ $rc -eq 0 ] && ok "with $HI disabled, apkg removes $LO-k46 and the real kbootset commits" \
    || bad "remove with the dependent disabled (rc=$rc)" "$OUT"
rm -f "$T/etc/conf/modreg.local.d/$HI"
# what an older apkg or a hand pkgrm leaves: LO gone under HI
OUT=$("$WORK/bin/kbootset" -R "$T" --journal "$T/var/kbootset/journal" build 2>&1); rc=$?
[ $rc -eq 4 ] && echo "$OUT" | grep -q "gate 3.*$HI depends on $LO" \
    && ok "without $LO the real kbootset refuses at gate 3 (status 4)" \
    || bad "gate 3 without $LO (rc=$rc)" "$OUT"
OUT=$(A install $LO-k46 2>&1); rc=$?
[ $rc -eq 0 ] && echo "$OUT" | grep -q "^apkg: generation .* committed" \
    && ok "$LO-k46 installed again: built and committed (the way out of the trap)" \
    || bad "install of $LO again (rc=$rc)" "$OUT"
OUT=$(A remove $HI-k46 2>&1 && A remove $LO-k46 2>&1); rc=$?
[ $rc -eq 0 ] && [ "$(echo "$OUT" | grep -c '^apkg: generation .* committed')" -eq 2 ] \
    && ok "the dependent first, then the module: two removes, a generation each" \
    || bad "dependent-first removes (rc=$rc)" "$OUT"
OUT=$(A install $LO-k46 $HI-k46 2>&1 && A remove $LO-k46 $HI-k46 2>&1); rc=$?
[ $rc -eq 0 ] && [ ! -f "$T/var/apkg/kpkg/MODLO" ] && [ ! -f "$T/var/apkg/kpkg/MODHI" ] \
    && [ "$(echo "$OUT" | grep -c '^apkg: generation .* committed')" -eq 2 ] \
    && ok "both in one remove: the compose check passes, one generation" \
    || bad "remove of both in one call (rc=$rc)" "$OUT"

echo
echo "== kbootset consumer: $PASS passed, $FAIL failed =="
[ "$FAIL" -eq 0 ]
