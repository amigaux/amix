#!/usr/bin/env bash
# run-tests.sh -- host-side tests for gen-catalog.py and publish.sh.
#
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Jussi Alanärä <jussi@alanara.fi>
#
# Fixtures: real Heirloom-pkgtools-produced SVR4 datastreams --
#   TESTpkg.pkg  odc  (070707) cpio, BASEDIR=/, reloc payload
#   TSTpkg.pkg   odc  (070707) cpio, variant field order
#   toy.pkg      newc (070701) cpio, VERSION with spaces, root payload
# plus a synthetic datastream built here with GNU cpio (independent
# producer) to exercise APKG_DEPS / APKG_DESC.
#
# Never contacts the network: publish.sh is only exercised with --dry-run
# against a scratch PUBLISH_DEST, which exits before the HTTP verify.

set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
# The kit's compiler pin as kernel-space packages carry it, gcc-<gcc>-<commit>,
# read from kernel/dlm/toolchain.pin (AMIX_TOOLCHAIN_PIN names another file),
# so a toolchain repin needs no edit here; outside the monorepo, a neutral one.
KITPIN=$(awk '$1 == "gcc" { g = $2 } $1 == "commit" { c = $2 }
    END { if (g != "" && c != "") print "gcc-" g "-" c }' \
    "${AMIX_TOOLCHAIN_PIN:-$HERE/../../../../../kernel/dlm/toolchain.pin}" 2>/dev/null)
KITPIN=${KITPIN:-gcc-2.7.2.3-0000000}
GEN="$HERE/../gen-catalog.py"
PUB="$HERE/../publish.sh"
FIX="$HERE/fixtures"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/apkg-repo-tests.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT

PASS=0
FAIL=0

ok()   { PASS=$((PASS+1)); echo "  ok  - $1"; }
bad()  { FAIL=$((FAIL+1)); echo "  FAIL- $1"; }
check() { # check <description> <command...>
    local desc="$1"; shift
    if "$@" >/dev/null 2>&1; then ok "$desc"; else bad "$desc"; fi
}

field() { # field <catalog> <name> <n>  -> print field n of entry <name>
    awk -F'|' -v n="$2" -v f="$3" '$1 == n { print $f }' "$1"
}

# ---------------------------------------------------------------- T1 ----
echo "T1: basic catalog generation (odc + newc fixtures)"
S1="$WORK/t1"; mkdir -p "$S1"
cp "$FIX/TESTpkg.pkg" "$FIX/TSTpkg.pkg" "$FIX/toy.pkg" "$S1/"
python3 "$GEN" "$S1" >"$WORK/t1.out" 2>"$WORK/t1.err"
check "exit status 0" test $? -eq 0
check "catalog written" test -f "$S1/catalog"
check "catalog.md5 written" test -f "$S1/catalog.md5"
check "header line" grep -qx '#apkg-catalog 1' "$S1/catalog"
check "three entries" test "$(grep -vc '^#' "$S1/catalog")" = 3

check "PKG extraction: testpkg pkginst" \
    test "$(field "$S1/catalog" testpkg 3)" = "TESTpkg"
check "PKG extraction: jutoy (newc) pkginst" \
    test "$(field "$S1/catalog" jutoy 3)" = "JUTOY"
check "NAME extraction -> description" \
    test "$(field "$S1/catalog" testpkg 9)" = "Test Package"
check "VERSION extraction" \
    test "$(field "$S1/catalog" testpkg 2)" = "1.0"
check "CATEGORY extraction" \
    test "$(field "$S1/catalog" jutoy 8)" = "system"
check "deps default none" \
    test "$(field "$S1/catalog" testpkg 7)" = "none"
check "filename field" \
    test "$(field "$S1/catalog" testpkg 4)" = "TESTpkg.pkg"

# line shape: 9 pipe-separated fields on every entry
check "every entry has 9 fields" \
    test -z "$(grep -v '^#' "$S1/catalog" | awk -F'|' 'NF != 9')"
# sorted by name
SORTED="$(grep -v '^#' "$S1/catalog" | cut -d'|' -f1)"
check "entries sorted by name" \
    test "$SORTED" = "$(printf '%s\n' "$SORTED" | sort)"

MD5="$(md5sum "$S1/TESTpkg.pkg" | cut -d' ' -f1)"
SIZE="$(stat -c %s "$S1/TESTpkg.pkg")"
check "md5 of served file" test "$(field "$S1/catalog" testpkg 5)" = "$MD5"
check "size of served file" test "$(field "$S1/catalog" testpkg 6)" = "$SIZE"
check "catalog.md5 is md5sum-compatible" \
    bash -c "cd '$S1' && md5sum -c catalog.md5"

# deterministic re-run: identical bytes
cp "$S1/catalog" "$WORK/t1.catalog.first"
python3 "$GEN" "$S1" >/dev/null 2>&1
check "re-run is byte-identical" cmp -s "$S1/catalog" "$WORK/t1.catalog.first"

# ---------------------------------------------------------------- T2 ----
echo "T2: deps.conf override"
S2="$WORK/t2"; mkdir -p "$S2"
cp "$FIX/TESTpkg.pkg" "$FIX/toy.pkg" "$S2/"
printf '# test override\ntestpkg: jutoy, extra\n' > "$S2/deps.conf"
python3 "$GEN" "$S2" >/dev/null 2>&1
check "deps.conf wins" \
    test "$(field "$S2/catalog" testpkg 7)" = "jutoy,extra"
check "other entries untouched" \
    test "$(field "$S2/catalog" jutoy 7)" = "none"

# ---------------------------------------------------------------- T3 ----
echo "T3: names.conf mapping"
S3="$WORK/t3"; mkdir -p "$S3"
cp "$FIX/TESTpkg.pkg" "$S3/"
printf 'TESTpkg: amixtest\n' > "$S3/names.conf"
printf 'amixtest: jutoy\n' > "$S3/deps.conf"
python3 "$GEN" "$S3" >/dev/null 2>&1
check "mapped name used" test -n "$(field "$S3/catalog" amixtest 3)"
check "pkginst stays PKG" \
    test "$(field "$S3/catalog" amixtest 3)" = "TESTpkg"
check "deps.conf keyed by mapped name" \
    test "$(field "$S3/catalog" amixtest 7)" = "jutoy"

# ---------------------------------------------------------------- T4 ----
echo "T4: .Z handling"
S4="$WORK/t4"; mkdir -p "$S4"
if command -v compress >/dev/null 2>&1; then
    compress -c "$FIX/TESTpkg.pkg" > "$S4/TESTpkg.pkg.Z"
    echo "  (using real LZW compress)"
else
    # gzip output under a .Z name still exercises the .Z code path, since
    # the decompressor chain (uncompress -c / zcat / gzip -dc) reads both.
    gzip -c "$FIX/TESTpkg.pkg" > "$S4/TESTpkg.pkg.Z"
    echo "  (compress(1) not on host; substituting gzip stream)"
fi
python3 "$GEN" "$S4" >/dev/null 2>&1
check "exit 0 on .Z staging" test $? -eq 0
check ".Z entry present" test -n "$(field "$S4/catalog" testpkg 2)"
check ".Z filename served as-is" \
    test "$(field "$S4/catalog" testpkg 4)" = "TESTpkg.pkg.Z"
ZMD5="$(md5sum "$S4/TESTpkg.pkg.Z" | cut -d' ' -f1)"
ZSIZE="$(stat -c %s "$S4/TESTpkg.pkg.Z")"
check ".Z md5 is of the compressed file" \
    test "$(field "$S4/catalog" testpkg 5)" = "$ZMD5"
check ".Z size is of the compressed file" \
    test "$(field "$S4/catalog" testpkg 6)" = "$ZSIZE"
check ".Z pkginfo parsed from decompressed stream" \
    test "$(field "$S4/catalog" testpkg 2)" = "1.0"

# ---------------------------------------------------------------- T5 ----
echo "T5: a malformed file is named, and no catalog is written without it"
S5="$WORK/t5"; mkdir -p "$S5"
cp "$FIX/toy.pkg" "$S5/"
head -c 1000 /dev/urandom > "$S5/garbage.pkg"
head -c 300 "$FIX/TESTpkg.pkg" > "$S5/truncated.pkg"
python3 "$GEN" "$S5" >"$WORK/t5.out" 2>"$WORK/t5.err"
check "exit 1: a catalog that leaves one out reads as a good one" test $? -eq 1
check "no partial catalog" test ! -e "$S5/catalog"
check "the refusal counts them" grep -q 'catalog NOT written (2 of 3 package file(s) refused' "$WORK/t5.err"
check "garbage.pkg reported on stderr" \
    grep -q 'SKIP garbage.pkg' "$WORK/t5.err"
check "truncated.pkg reported on stderr" \
    grep -q 'SKIP truncated.pkg' "$WORK/t5.err"

# all-malformed staging refuses to write a catalog
S5b="$WORK/t5b"; mkdir -p "$S5b"
head -c 700 /dev/urandom > "$S5b/junk.pkg"
python3 "$GEN" "$S5b" >/dev/null 2>&1
check "all-malformed staging exits nonzero" test $? -ne 0
check "all-malformed staging writes no catalog" test ! -f "$S5b/catalog"

# ---------------------------------------------------------------- T6 ----
echo "T6: APKG_DEPS / APKG_DESC from pkginfo (GNU-cpio-built datastream)"
S6="$WORK/t6"; mkdir -p "$S6/build/SYNpkg"
cat > "$S6/build/SYNpkg/pkginfo" <<'EOF'
PKG=SYNpkg
NAME=Synthetic package
ARCH=Amiga
VERSION=2.3-1
CATEGORY=application
APKG_DEPS=jutoy,testpkg
APKG_DESC=A synthetic test package with authored deps
CLASSES=none
EOF
printf ': 1 1\n1 i pkginfo 200 12345 1234567890\n' > "$S6/build/SYNpkg/pkgmap"
{
    printf '# PaCkAgE DaTaStReAm\nSYNpkg 1 1\n# end of header\n'
    head -c 512 /dev/zero
} | head -c 512 > "$S6/build/hdr"
( cd "$S6/build" && printf 'SYNpkg/pkginfo\nSYNpkg/pkgmap\n' \
    | cpio -o -H odc --quiet > arch1 )
cat "$S6/build/hdr" "$S6/build/arch1" > "$S6/SYNpkg.pkg"
rm -rf "${S6:?}/build"
python3 "$GEN" "$S6" >/dev/null 2>&1
check "synthetic datastream parses" \
    test "$(field "$S6/catalog" synpkg 3)" = "SYNpkg"
check "APKG_DEPS honored" \
    test "$(field "$S6/catalog" synpkg 7)" = "jutoy,testpkg"
check "APKG_DESC honored" \
    test "$(field "$S6/catalog" synpkg 9)" = "A synthetic test package with authored deps"

# ---------------------------------------------------------------- T7 ----
echo "T7: a duplicate catalog name is named, and no catalog is written"
S7="$WORK/t7"; mkdir -p "$S7"
cp "$FIX/TESTpkg.pkg" "$S7/"
cp "$FIX/TESTpkg.pkg" "$S7/TESTpkg-copy.pkg"
python3 "$GEN" "$S7" >/dev/null 2>"$WORK/t7.err"
check "exit 1, no catalog" bash -c "test $? -eq 1 && test ! -e '$S7/catalog'"
check "duplicate reported" grep -q 'duplicate catalog name' "$WORK/t7.err"

# ---------------------------------------------------------------- T8 ----
# Past its first refusals publish.sh runs the licence gate, which needs the host
# pkgtrans and refuses without it: a check that gets that far skips when the
# engine is not built.  PKGTOOLS_REQUIRE=engine makes such a skip a failure.
PUBPT="$HERE/../../../heirloom/build-host/bin/pkgtrans"
echo "T8: publish.sh --dry-run against scratch PUBLISH_DEST"
S8="$WORK/t8"; mkdir -p "$S8"
cp "$FIX/TESTpkg.pkg" "$FIX/toy.pkg" "$S8/"
python3 "$GEN" "$S8" >/dev/null 2>&1
if [ -x "$PUBPT" ]; then
    DEST8="$WORK/t8-dest"; mkdir -p "$DEST8"
    PUBLISH_DEST="$DEST8" bash "$PUB" --dry-run 1.1 "$S8" >"$WORK/t8.out" 2>&1
    check "dry-run exit 0" test $? -eq 0
    check "dry-run announces itself" grep -q 'DRY RUN' "$WORK/t8.out"
    check "dry-run lists packages" grep -q 'TESTpkg.pkg' "$WORK/t8.out"
    check "dry-run lists catalog" grep -q 'catalog' "$WORK/t8.out"
    check "dry-run skips HTTP verify" \
        grep -q 'skipping HTTP verify' "$WORK/t8.out"
    check "destination untouched" \
        test -z "$(find "$DEST8" -mindepth 1 -print -quit)"
else
    echo "  skip- publish.sh --dry-run (host pkgmk/pkgtrans missing: heirloom/build-host.sh)"
fi

# ---------------------------------------------------------------- T9 ----
echo "T9: publish.sh refuses bad staging"
S9="$WORK/t9"; mkdir -p "$S9"
PUBLISH_DEST="$WORK/t9-dest" bash "$PUB" --dry-run 1.1 "$S9" >/dev/null 2>&1
check "missing catalog -> nonzero exit" test $? -ne 0
cp "$FIX/TESTpkg.pkg" "$S9/"
python3 "$GEN" "$S9" >/dev/null 2>&1
echo "tampered" >> "$S9/catalog"
PUBLISH_DEST="$WORK/t9-dest" bash "$PUB" --dry-run 1.1 "$S9" >/dev/null 2>&1
check "catalog/catalog.md5 mismatch -> nonzero exit" test $? -ne 0
python3 "$GEN" "$S9" >/dev/null 2>&1
env -u PUBLISH_DEST bash "$PUB" --dry-run 1.1 "$S9" >"$WORK/t9-nodest.out" 2>&1
check "no PUBLISH_DEST -> nonzero exit (no default host)" test $? -ne 0
check "no PUBLISH_DEST -> says to set it" grep -q 'PUBLISH_DEST' "$WORK/t9-nodest.out"

# --------------------------------------------------------------- T10 ----
echo "T10: recursive scan of categorized subdirectories"
S10="$WORK/t10"; mkdir -p "$S10/stock" "$S10/base/deep"
cp "$FIX/TESTpkg.pkg" "$S10/stock/"
cp "$FIX/toy.pkg" "$S10/base/deep/"
cp "$FIX/TSTpkg.pkg" "$S10/"                    # root-level still works
printf 'testpkg: jutoy\n' > "$S10/deps.conf"    # root-level conf applies
python3 "$GEN" "$S10" >"$WORK/t10.out" 2>"$WORK/t10.err"
check "exit status 0" test $? -eq 0
check "three entries found recursively" \
    test "$(grep -vc '^#' "$S10/catalog")" = 3
check "subdir filename is relative path" \
    test "$(field "$S10/catalog" testpkg 4)" = "stock/TESTpkg.pkg"
check "nested subdir filename is relative path" \
    test "$(field "$S10/catalog" jutoy 4)" = "base/deep/toy.pkg"
check "root-level filename has no slash" \
    test "$(field "$S10/catalog" tstpkg 4)" = "TSTpkg.pkg"
M10="$(md5sum "$S10/stock/TESTpkg.pkg" | cut -d' ' -f1)"
check "md5 of subdir file" test "$(field "$S10/catalog" testpkg 5)" = "$M10"
check "root deps.conf applies to subdir package" \
    test "$(field "$S10/catalog" testpkg 7)" = "jutoy"
# duplicate catalog names are detected across subdirectories too
S10b="$WORK/t10b"; mkdir -p "$S10b/stock" "$S10b/base"
cp "$FIX/TESTpkg.pkg" "$S10b/stock/"
cp "$FIX/TESTpkg.pkg" "$S10b/base/"
python3 "$GEN" "$S10b" >/dev/null 2>"$WORK/t10b.err"
check "cross-subdir duplicate: exit 1, no catalog" \
    bash -c "test $? -eq 1 && test ! -e '$S10b/catalog'"
check "cross-subdir duplicate reported" \
    grep -q 'duplicate catalog name' "$WORK/t10b.err"

# --------------------------------------------------------------- T11 ----
echo "T11: publish.sh --dry-run preserves subdirectory structure"
if [ -x "$PUBPT" ]; then
    DEST11="$WORK/t11-dest"; mkdir -p "$DEST11"
    PUBLISH_DEST="$DEST11" bash "$PUB" --dry-run 1.1 "$S10" >"$WORK/t11.out" 2>&1
    check "dry-run exit 0" test $? -eq 0
    check "dry-run lists subdir package with its path" \
        grep -q 'stock/TESTpkg.pkg' "$WORK/t11.out"
    check "dry-run lists nested subdir package with its path" \
        grep -q 'base/deep/toy.pkg' "$WORK/t11.out"
    check "dry-run lists root-level package" \
        grep -q 'TSTpkg.pkg' "$WORK/t11.out"
    check "dry-run does not sync deps.conf" \
        bash -c "! grep -q 'deps.conf' <(grep -v '^publish:' '$WORK/t11.out')"
    check "destination untouched" \
        test -z "$(find "$DEST11" -mindepth 1 -print -quit)"
    check "dry-run syncs packages into the release tree" \
        grep -qF "publish: syncing packages -> $DEST11/1.1/pkgs/" "$WORK/t11.out"
    check "dry-run syncs the catalog into the release tree" \
        grep -qF "publish: syncing catalog -> $DEST11/1.1/" "$WORK/t11.out"
else
    echo "  skip- publish.sh --dry-run with subdirectories (host pkgmk/pkgtrans missing: heirloom/build-host.sh)"
fi

# --------------------------------------------------------------- T11b ---
# One tree per release: publish.sh takes the release as a required argument,
# writes only <dest>/<release>/{catalog,catalog.md5,pkgs/}, prunes only
# there, and never writes at the docroot itself.
echo "T11b: publish.sh per-release trees"
D11b="$WORK/t11b-dest"; mkdir -p "$D11b/1.0/pkgs/base"
echo old > "$D11b/1.0/catalog"; echo old > "$D11b/1.0/pkgs/base/OLD-1.0.pkg"
chmod 755 "$D11b"
PUBLISH_DEST="$D11b" bash "$PUB" --dry-run "$S10" >"$WORK/t11b-norel.out" 2>&1
check "no release -> nonzero exit" test $? -ne 0
check "no release -> says both are required" \
    grep -q 'a release and a staging directory are both required' "$WORK/t11b-norel.out"
for bad in 1 1.1.1 v1.1 ../1.1 1.1/x .. 1.x; do
    PUBLISH_DEST="$D11b" bash "$PUB" --dry-run "$bad" "$S10" >"$WORK/t11b-bad.out" 2>&1
    check "release '$bad' refused" bash -c "[ $? -ne 0 ] && grep -q 'is not <major>.<minor>' '$WORK/t11b-bad.out'"
done
check "a refused release wrote nothing" \
    test "$(cd "$D11b" && find . | sort | tr '\n' ' ')" = ". ./1.0 ./1.0/catalog ./1.0/pkgs ./1.0/pkgs/base ./1.0/pkgs/base/OLD-1.0.pkg "
# a real publish into the temp docroot, verified through file:// (curl)
if [ -x "$PUBPT" ]; then
    mkdir -p "$D11b/1.1/pkgs"; echo stale > "$D11b/1.1/pkgs/STALE-0.pkg"
    PUBLISH_DEST="$D11b" PUBLISH_URL="file://$D11b" bash "$PUB" 1.1 "$S10" >"$WORK/t11b.out" 2>&1
    check "publish 1.1 exit 0" test $? -eq 0
    check "1.1/catalog and catalog.md5 published" \
        bash -c "cmp -s '$S10/catalog' '$D11b/1.1/catalog' && cmp -s '$S10/catalog.md5' '$D11b/1.1/catalog.md5'"
    check "packages under 1.1/pkgs/ with their subdirectories" \
        bash -c "test -f '$D11b/1.1/pkgs/stock/TESTpkg.pkg' && test -f '$D11b/1.1/pkgs/base/deep/toy.pkg' && test -f '$D11b/1.1/pkgs/TSTpkg.pkg'"
    check "nothing at the docroot's own catalog or pkgs/" \
        bash -c "test ! -e '$D11b/catalog' && test ! -e '$D11b/catalog.md5' && test ! -e '$D11b/pkgs'"
    check "a stale 1.1 package is pruned" test ! -e "$D11b/1.1/pkgs/STALE-0.pkg"
    check "the 1.0 tree is untouched" \
        bash -c "test \"\$(cat '$D11b/1.0/catalog')\" = old && test -f '$D11b/1.0/pkgs/base/OLD-1.0.pkg'"
    check "the docroot keeps its mode" test "$(stat -c %a "$D11b")" = 755
    check "verify fetched <url>/1.1/catalog" \
        grep -qF "publish: OK -- served catalog matches staging" "$WORK/t11b.out"
else
    echo "  skip- a real publish into a temp docroot (host pkgmk/pkgtrans missing: heirloom/build-host.sh)"
fi

# --------------------------------------------------------------- T11d ---
# A staging with pkgs/ below the catalog (assemble-release's layout, T34 runs
# the real one): the packages land in <tree>/pkgs/, not <tree>/pkgs/pkgs/, and
# a second publish replaces a changed package and prunes a removed one.
echo "T11d: publish.sh with pkgs/ below the catalog"
if [ -x "$PUBPT" ]; then
    S11d="$WORK/t11d-tree"; D11d="$WORK/t11d-dest"; mkdir -p "$S11d/pkgs" "$D11d"
    cp -R "$S10/stock" "$S10/base" "$S10/TSTpkg.pkg" "$S11d/pkgs/"
    cp "$S10/catalog" "$S10/catalog.md5" "$S11d/"
    PUBLISH_DEST="$D11d" bash "$PUB" --dry-run 1.1 "$S11d" >"$WORK/t11d-dry.out" 2>&1
    check "dry-run: exit 0" test $? -eq 0
    check "dry-run: lists the package below pkgs/ without the pkgs/ prefix" \
        bash -c "grep -qx 'stock/TESTpkg.pkg' '$WORK/t11d-dry.out' && ! grep -q '^pkgs/stock/' '$WORK/t11d-dry.out'"
    check "dry-run: writes nothing" test -z "$(find "$D11d" -mindepth 1 -print -quit)"
    PUBLISH_DEST="$D11d" PUBLISH_URL="file://$D11d" bash "$PUB" 1.1 "$S11d" >"$WORK/t11d.out" 2>&1
    check "publish: exit 0" test $? -eq 0
    check "publish: the served tree is the staged tree" diff -r "$S11d" "$D11d/1.1"
    check "publish: no pkgs/pkgs" test ! -e "$D11d/1.1/pkgs/pkgs"
    cp "$FIX/toy.pkg" "$S11d/pkgs/TSTpkg.pkg"; rm -f "${S11d:?}/pkgs/stock/TESTpkg.pkg" "${S11d:?}/pkgs/base/deep/toy.pkg"
    python3 "$GEN" --packages-conf none -o "$S11d" "$S11d/pkgs" >/dev/null 2>&1
    PUBLISH_DEST="$D11d" PUBLISH_URL="file://$D11d" bash "$PUB" 1.1 "$S11d" >"$WORK/t11d-2.out" 2>&1
    check "re-publish: exit 0" test $? -eq 0
    check "re-publish: a changed package is replaced" cmp -s "$FIX/toy.pkg" "$D11d/1.1/pkgs/TSTpkg.pkg"
    check "re-publish: a removed package is pruned" test ! -e "$D11d/1.1/pkgs/stock/TESTpkg.pkg"
else
    echo "  skip- publish.sh with pkgs/ below the catalog (host pkgmk/pkgtrans missing: heirloom/build-host.sh)"
fi

# --------------------------------------------------------------- T11c ---
# move-1.0-tree.sh, the one-time move of the 1.0 tree from the docroot into
# <docroot>/1.0/, on a temp docroot: plan writes nothing, --apply copies and
# verifies, --remove-root removes only the root's three entries.
echo "T11c: move-1.0-tree.sh on a temp docroot"
MV="$HERE/../move-1.0-tree.sh"
D11c="$WORK/t11c-docroot"; mkdir -p "$D11c/pkgs" "$D11c/1.1"
cp -R "$S10/stock" "$S10/base" "$S10/TSTpkg.pkg" "$D11c/pkgs/"
cp "$S10/catalog" "$S10/catalog.md5" "$D11c/"
echo index > "$D11c/index.html"; echo keep > "$D11c/1.1/catalog"
snap() { (cd "$D11c" && find . -type f -exec md5sum {} + | sort -k2); }
snap > "$WORK/t11c.before"
bash "$MV" "$D11c" > "$WORK/t11c-plan.out" 2>&1
check "plan: exit 0" test $? -eq 0
check "plan: lists the packages it would copy" grep -q 'stock/TESTpkg.pkg' "$WORK/t11c-plan.out"
snap > "$WORK/t11c.after"
check "plan: writes nothing" cmp -s "$WORK/t11c.before" "$WORK/t11c.after"
bash "$MV" --apply "$D11c" > "$WORK/t11c-apply.out" 2>&1
check "--apply: exit 0" test $? -eq 0
check "--apply: the 1.0 tree has the catalog and every package" \
    bash -c "cmp -s '$D11c/catalog' '$D11c/1.0/catalog' && test -f '$D11c/1.0/pkgs/stock/TESTpkg.pkg' && test -f '$D11c/1.0/pkgs/base/deep/toy.pkg'"
check "--apply: the copy verifies, 0 bad" grep -q '1.0: catalog.md5 OK, 3 package(s) checked, 0 bad' "$WORK/t11c-apply.out"
check "--apply: the root tree stays" bash -c "test -f '$D11c/catalog' && test -f '$D11c/pkgs/TSTpkg.pkg'"
bash "$MV" --apply "$D11c" > "$WORK/t11c-apply2.out" 2>&1
check "--apply again: exit 0, still verifies" test $? -eq 0
echo corrupt >> "$D11c/1.0/pkgs/TSTpkg.pkg"
bash "$MV" --remove-root "$D11c" > "$WORK/t11c-rm-bad.out" 2>&1
check "--remove-root refuses while the copy does not verify" \
    bash -c "[ $? -ne 0 ] && test -f '$D11c/catalog' && test -d '$D11c/pkgs'"
cp "$D11c/pkgs/TSTpkg.pkg" "$D11c/1.0/pkgs/TSTpkg.pkg"
bash "$MV" --remove-root "$D11c" > "$WORK/t11c-rm.out" 2>&1
check "--remove-root: exit 0" test $? -eq 0
check "--remove-root: the root's catalog, catalog.md5 and pkgs/ are gone" \
    bash -c "test ! -e '$D11c/catalog' && test ! -e '$D11c/catalog.md5' && test ! -e '$D11c/pkgs'"
check "--remove-root: 1.0, 1.1 and the index page stay" \
    bash -c "test -f '$D11c/1.0/catalog' && test \"\$(cat '$D11c/1.1/catalog')\" = keep && test -f '$D11c/index.html'"
bash "$MV" "$D11c" > "$WORK/t11c-again.out" 2>&1
check "plan after the move: nothing to move, nonzero" test $? -ne 0
D11d="$WORK/t11d-docroot"; mkdir -p "$D11d/pkgs" "$D11d/1.0"
cp "$S10/catalog" "$S10/catalog.md5" "$D11d/"; cp -R "$S10/stock" "$S10/base" "$S10/TSTpkg.pkg" "$D11d/pkgs/"
echo other > "$D11d/1.0/catalog"
bash "$MV" --apply "$D11d" > "$WORK/t11d.out" 2>&1
check "--apply refuses a different 1.0/catalog already there" \
    bash -c "[ $? -ne 0 ] && grep -q 'exists and differs' '$WORK/t11d.out' && test \"\$(cat '$D11d/1.0/catalog')\" = other"

# --------------------------------------------------------------- T12 ----
echo "T12: --raw offset catalog + raw.img (self-describing slice)"
S12="$WORK/t12"; mkdir -p "$S12/stock"
cp "$FIX/TESTpkg.pkg" "$FIX/toy.pkg" "$S12/stock/"
python3 "$GEN" --raw "$S12" >"$WORK/t12.out" 2>"$WORK/t12.err"
check "exit status 0" test $? -eq 0
check "raw catalog written" test -f "$S12/catalog"
check "raw.img written" test -f "$S12/raw.img"
check "every raw entry has 10 fields (offset column present)" \
    test -z "$(grep -v '^#' "$S12/catalog" | awk -F'|' 'NF != 10')"
check "first package offset is RAW_DATA_OFF (65536)" \
    test "$(grep -v '^#' "$S12/catalog" | head -1 | cut -d'|' -f10)" = 65536
check "raw catalog.md5 matches raw catalog" \
    bash -c "cd '$S12' && md5sum -c catalog.md5"
# a plain (non-raw) run of the same staging stays 9-field and writes no image
S12b="$WORK/t12b"; mkdir -p "$S12b/stock"
cp "$FIX/TESTpkg.pkg" "$S12b/stock/"
python3 "$GEN" "$S12b" >/dev/null 2>&1
check "plain mode stays 9-field" \
    test -z "$(grep -v '^#' "$S12b/catalog" | awk -F'|' 'NF != 9')"
check "plain mode writes no raw.img" test ! -f "$S12b/raw.img"
# image layout: catalog@0, catalog.md5@32768, each package's served bytes
# at its 512-aligned offset, md5-consistent with the catalog
python3 - "$S12" >"$WORK/t12.img.out" 2>&1 <<'PY'
import sys, os, hashlib
s = sys.argv[1]
img = open(os.path.join(s, "raw.img"), "rb").read()
cat = open(os.path.join(s, "catalog"), "rb").read()
md5 = open(os.path.join(s, "catalog.md5"), "rb").read()
assert img[:len(cat)] == cat, "catalog not at image offset 0"
assert img[32768:32768 + len(md5)] == md5, "catalog.md5 not at offset 32768"
for line in cat.decode().splitlines():
    if line.startswith("#"):
        continue
    f = line.split("|")
    fn, want, size, off = f[3], f[4], int(f[5]), int(f[9])
    assert off % 512 == 0 and off >= 65536, "bad offset for " + fn
    seg = img[off:off + size]
    assert hashlib.md5(seg).hexdigest() == want, "image md5 != catalog for " + fn
    assert seg == open(os.path.join(s, fn), "rb").read(), "image != source " + fn
print("RAWIMG-OK")
PY
check "raw.img layout verified (catalog@0, md5@32768, pkgs at offsets)" \
    grep -q RAWIMG-OK "$WORK/t12.img.out"

# --------------------------------------------------------------- T13 ----
# Licensing gate, RE-KEYED to OUR kernel packages: a package
# is PRIVATE-only when its pkginfo carries the kernel-package markers
# (KSUM_R / BOOT2_SHA) that build-packages.sh mints onto KERNBENCH/KERNZ3660 --
# NOT when its pkgmap merely installs /stand/unix or /stand/boot2.boot.  That
# re-key is the whole point: STOCK `core` ships those /stand members as ORIGINAL
# Amix content and must catalog + publish normally.  We synthesize two tiny
# datastreams -- one carrying the markers (a mock kernel package, refused) and
# one that installs the very same /stand paths in its pkgmap but carries NO
# markers (a mock stock-core package, passed) -- so the gate is proven to key
# on the marker, not the pathname.  Both use a valid <=9-char PKG so the
# refusal is unmistakably about private CONTENT, not the name-length gate.
echo "T13: kernel-marker packages refused; stock /stand content passes (re-key)"

mk_kernel_pkg() { # mk_kernel_pkg <destdir>  -> writes KERNMOCK.pkg (marked)
    local dest="$1" b="$1/.build/KERNMOCK"
    mkdir -p "$b"
    # pkginfo carries the kernel-package markers KSUM_R + BOOT2_SHA (plus the
    # ROOTDEV/CONFIG/KMIX a real mint adds) -- this is what the gate keys on.
    cat > "$b/pkginfo" <<'EOF'
PKG=KERNMOCK
NAME=Mock private kernel package
ARCH=Amiga
VERSION=45473-2026.07.23
CATEGORY=system
CLASSES=none
ROOTDEV=0x00480016
CONFIG=c6s1unix
KMIX=a4091,cdfs
KSUM_R=45473
BOOT2_SHA=f287ff3a759d6f80304fa35bb53e1479fc98056836b44a16824bd3e3f8fdba78
EOF
    # pkgmap installs the same /stand payload a real kernel package does; the
    # gate no longer reads it, so keeping it faithful proves the gate ignores
    # the pathname in favor of the pkginfo markers.
    printf ': 1 1\n1 d none /stand 0755 root root\n1 f none /stand/unix 0644 root root 100 1 1\n1 f none /stand/boot2.boot 0644 root root 8192 1 1\n1 i pkginfo 200 1 1\n' > "$b/pkgmap"
    { printf '# PaCkAgE DaTaStReAm\nKERNMOCK 1 1\n# end of header\n'
      head -c 512 /dev/zero; } | head -c 512 > "$1/.build/hdr"
    ( cd "$1/.build" && printf 'KERNMOCK/pkginfo\nKERNMOCK/pkgmap\n' \
        | cpio -o -H odc --quiet > arch1 )
    cat "$1/.build/hdr" "$1/.build/arch1" > "$dest/KERNMOCK.pkg"
    rm -rf "${1:?}/.build"
}

mk_stock_stand_pkg() { # mk_stock_stand_pkg <destdir> -> writes COREMOCK.pkg
    # Mimics stock `core`: installs /stand/unix + /stand/boot2.boot as original
    # content, but carries NO kernel markers -- must catalog + publish normally.
    local dest="$1" b="$1/.build/COREMOCK"
    mkdir -p "$b"
    cat > "$b/pkginfo" <<'EOF'
PKG=COREMOCK
NAME=Mock stock core (ships /stand, no markers)
ARCH=Amiga
VERSION=2.1
CATEGORY=system
CLASSES=none
EOF
    printf ': 1 1\n1 d none /stand 0755 root root\n1 f none /stand/unix 0644 root root 100 1 1\n1 f none /stand/boot2.boot 0644 root root 8192 1 1\n1 i pkginfo 200 1 1\n' > "$b/pkgmap"
    { printf '# PaCkAgE DaTaStReAm\nCOREMOCK 1 1\n# end of header\n'
      head -c 512 /dev/zero; } | head -c 512 > "$1/.build/hdr"
    ( cd "$1/.build" && printf 'COREMOCK/pkginfo\nCOREMOCK/pkgmap\n' \
        | cpio -o -H odc --quiet > arch1 )
    cat "$1/.build/hdr" "$1/.build/arch1" > "$dest/COREMOCK.pkg"
    rm -rf "${1:?}/.build"
}

# T13a: gen-catalog NORMAL mode refuses a kernel-marker package (rc 3), no catalog
S13="$WORK/t13"; mkdir -p "$S13"
mk_kernel_pkg "$S13"
python3 "$GEN" "$S13" >"$WORK/t13.out" 2>"$WORK/t13.err"; RC=$?
check "normal catalog build exits rc 3 on kernel-marker package" test "$RC" -eq 3
check "no catalog written for kernel-marker package" test ! -f "$S13/catalog"
check "refusal names a kernel marker (KSUM_R/BOOT2_SHA)" \
    grep -Eq 'KSUM_R|BOOT2_SHA' "$WORK/t13.err"
check "refusal cites the licensing gate / PRIVATE" \
    grep -qi 'PRIVATE\|licensing gate' "$WORK/t13.err"

# T13b: --scan-private reports the offender and exits rc 3
python3 "$GEN" --scan-private "$S13" >/dev/null 2>"$WORK/t13b.err"; RC=$?
check "scan-private exits rc 3 on kernel-marker package" test "$RC" -eq 3
check "scan-private names the offending package" \
    grep -q 'PRIVATE CONTENT KERNMOCK.pkg' "$WORK/t13b.err"
check "scan-private reports it as a kernel package" \
    grep -q 'kernel package' "$WORK/t13b.err"
check "scan-private states no --force" grep -q 'no --force' "$WORK/t13b.err"

# T13c: --scan-private passes clean (redistributable) staging
S13c="$WORK/t13c"; mkdir -p "$S13c"
cp "$FIX/toy.pkg" "$FIX/TESTpkg.pkg" "$S13c/"
python3 "$GEN" --scan-private "$S13c" >"$WORK/t13c.out" 2>&1; RC=$?
check "scan-private exits 0 on clean staging" test "$RC" -eq 0
check "scan-private announces OK on clean staging" \
    grep -q 'scan-private: OK' "$WORK/t13c.out"

# T13d: RE-KEY PROOF -- a stock-core-like package that installs /stand/unix +
# /stand/boot2.boot but carries NO markers CATALOGS normally (this is exactly
# the false-positive the pathname gate caused; the marker re-key removes it).
S13d="$WORK/t13d"; mkdir -p "$S13d"
mk_stock_stand_pkg "$S13d"
python3 "$GEN" "$S13d" >"$WORK/t13d.out" 2>"$WORK/t13d.err"; RC=$?
check "stock /stand package catalogs (rc 0)" test "$RC" -eq 0
check "stock /stand package catalog written" test -f "$S13d/catalog"
check "stock /stand package present in catalog" \
    test "$(field "$S13d/catalog" coremock 3)" = "COREMOCK"
python3 "$GEN" --scan-private "$S13d" >"$WORK/t13d.scan" 2>&1; RC=$?
check "scan-private passes stock /stand package (rc 0)" test "$RC" -eq 0

# T13e: a MIXED staging (stock-clean + kernel-marker) still refuses (no partial
# catalog that blesses the clean package while omitting the kernel one)
S13e="$WORK/t13e"; mkdir -p "$S13e"
cp "$FIX/toy.pkg" "$S13e/"
mk_stock_stand_pkg "$S13e"          # a legit /stand package present too
mk_kernel_pkg "$S13e"
python3 "$GEN" "$S13e" >/dev/null 2>&1
check "mixed staging (clean+kernel) writes no catalog" test ! -f "$S13e/catalog"

# T13f: publish.sh REFUSES a staging carrying a kernel-marker package even when
# a valid catalog is present (the load-bearing gate: publish rsyncs every
# *.pkg, so a stale-catalog/hand-added kernel package must be caught).
S13f="$WORK/t13f"; mkdir -p "$S13f"
cp "$FIX/toy.pkg" "$S13f/"
python3 "$GEN" "$S13f" >/dev/null 2>&1            # valid catalog for the toy
mk_kernel_pkg "$S13f"                             # add kernel pkg AFTER
DEST13="$WORK/t13f-dest"; mkdir -p "$DEST13"
PUBLISH_DEST="$DEST13" bash "$PUB" --dry-run 1.1 "$S13f" >"$WORK/t13f.out" 2>&1; RC=$?
check "publish refuses staging with a kernel-marker package (rc 4)" test "$RC" -eq 4
check "publish refusal names private/proprietary content" \
    grep -qi 'proprietary\|PRIVATE' "$WORK/t13f.out"
check "publish refusal offers no --force escape" \
    grep -q 'no --force' "$WORK/t13f.out"
check "publish wrote nothing to the destination" \
    test -z "$(find "$DEST13" -mindepth 1 -print -quit)"

# T13g: publish.sh PASSES a staging whose only /stand-shipping package is the
# stock-core-like one (no markers) -- the NAS-publish path must NOT refuse
# stock content.  (dry-run, so it exits before the HTTP verify.)
if [ -x "$PUBPT" ]; then
    # (a whole datastream: the licence gate unpacks it, and the hand-made one
    # above has no payload behind its pkgmap)
    S13g="$WORK/t13g"; B13g="$WORK/t13g-b"; mkdir -p "$S13g" "$B13g/spool"
    cp "$FIX/toy.pkg" "$S13g/"
    printf 'PKG=COREMOCK\nNAME=Mock stock core\nARCH=Amiga\nVERSION=2.1\nCATEGORY=system\nCLASSES=none\n' > "$B13g/pkginfo"
    echo unix > "$B13g/unix"; echo boot > "$B13g/boot"
    printf 'i pkginfo=%s\nd none /stand 0755 root root\nf none /stand/unix=%s 0644 root root\nf none /stand/boot2.boot=%s 0644 root root\n' \
        "$B13g/pkginfo" "$B13g/unix" "$B13g/boot" > "$B13g/proto"
    "$(dirname "$PUBPT")/pkgmk" -o -d "$B13g/spool" -f "$B13g/proto" >/dev/null 2>&1 &&
        "$PUBPT" -s "$B13g/spool" "$S13g/COREMOCK.pkg" COREMOCK >/dev/null 2>&1
    python3 "$GEN" "$S13g" >/dev/null 2>&1            # valid catalog incl. the stock pkg
    DEST13g="$WORK/t13g-dest"; mkdir -p "$DEST13g"
    PUBLISH_DEST="$DEST13g" bash "$PUB" --dry-run 1.1 "$S13g" >"$WORK/t13g.out" 2>&1; RC=$?
    check "publish passes stock /stand staging (dry-run rc 0)" test "$RC" -eq 0
    check "publish scan announces OK on stock /stand staging" \
        grep -q 'scan-private: OK' "$WORK/t13g.out"
else
    echo "  skip- publish.sh on a stock /stand staging (host pkgmk/pkgtrans missing: heirloom/build-host.sh)"
fi

# --------------------------------------------------------------- T14 ----
# Installed-size extension block (--isize).  The load-bearing property is
# NON-BREAKAGE: apkg's C parser accepts 9 fields (or 10 with the RAW offset)
# and rejects anything else, so the sizes ride as catalog COMMENT lines and
# the flag is opt-in.  Every check below is about proving that the entry
# lines -- what every existing consumer reads -- do not move.
echo "T14: installed-size block (--isize)"

# T14a: exact arithmetic against a hand-built pkgmap (independent oracle:
# the expected total is known by construction, not recomputed by the tool).
# Sized ftypes are f/v/e/i; d/s/l/c/b/p carry no size and must contribute 0.
S14="$WORK/t14"; mkdir -p "$S14/build/SZpkg"
cat > "$S14/build/SZpkg/pkginfo" <<'EOF'
PKG=SZpkg
NAME=Sized package
ARCH=Amiga
VERSION=1.0
CATEGORY=system
CLASSES=none
EOF
# 1000 + 2000 + 30 (v) + 7 (e) + 200 (i, pkginfo) = 3237; the directory,
# symlink, hard link, char/block devices and pipe must add nothing.
cat > "$S14/build/SZpkg/pkgmap" <<'EOF'
: 1 4
1 d none /usr 0755 bin bin
1 f none /usr/bin/one 0555 bin bin 1000 111 690829200
1 f none /usr/bin/two 0555 bin bin 2000 222 690829200
1 v none /var/log/vol 0644 root sys 30 333 690829200
1 e none /etc/edit 0644 root sys 7 444 690829200
1 s none /usr/bin/link=/usr/bin/one
1 l none /usr/bin/hard=/usr/bin/two
1 c none /dev/tty0 22 0 0666 root sys
1 b none /dev/dsk0 12 1 0640 root sys
1 p none /usr/pipe 0666 root sys
1 i pkginfo 200 555 690829200
EOF
{ printf '# PaCkAgE DaTaStReAm\nSZpkg 1 1\n# end of header\n'
  head -c 512 /dev/zero; } | head -c 512 > "$S14/build/hdr"
( cd "$S14/build" && printf 'SZpkg/pkginfo\nSZpkg/pkgmap\n' \
    | cpio -o -H odc --quiet > arch1 )
cat "$S14/build/hdr" "$S14/build/arch1" > "$S14/SZpkg.pkg"
rm -rf "${S14:?}/build"
python3 "$GEN" --isize "$S14" >/dev/null 2>&1
check "sized ftypes summed exactly (f+v+e+i, no d/s/l/c/b/p)" \
    grep -qx '#isize szpkg 3237' "$S14/catalog"

# T14b: opt-in.  Without --isize nothing is appended at all.
python3 "$GEN" "$S14" >/dev/null 2>&1
check "no --isize => no #ext line" \
    bash -c "! grep -q '^#ext ' '$S14/catalog'"
check "no --isize => no #isize line" \
    bash -c "! grep -q '^#isize ' '$S14/catalog'"

# T14c: the entry lines are byte-identical with and without the flag --
# this is the whole no-breakage claim, checked on bytes rather than asserted.
S14b="$WORK/t14b"; mkdir -p "$S14b/stock"
cp "$FIX/TESTpkg.pkg" "$FIX/TSTpkg.pkg" "$S14b/stock/"
cp "$FIX/toy.pkg" "$S14b/"
python3 "$GEN" "$S14b" >/dev/null 2>&1
grep -v '^#' "$S14b/catalog" > "$WORK/t14.plain"
python3 "$GEN" --isize "$S14b" >/dev/null 2>&1
grep -v '^#' "$S14b/catalog" > "$WORK/t14.isize"
check "entry lines byte-identical with and without --isize" \
    cmp -s "$WORK/t14.plain" "$WORK/t14.isize"
check "--isize catalog still 9-field on every entry" \
    test -z "$(grep -v '^#' "$S14b/catalog" | awk -F'|' 'NF != 9')"
check "--isize catalog.md5 still matches its catalog" \
    bash -c "cd '$S14b' && md5sum -c catalog.md5"
check "one #ext isize line, version 1" \
    test "$(grep -c '^#ext isize 1$' "$S14b/catalog")" = 1
check "one #isize line per catalog entry" \
    test "$(grep -c '^#isize ' "$S14b/catalog")" = \
         "$(grep -vc '^#' "$S14b/catalog")"
check "#isize block follows the entries (block is a trailer)" \
    bash -c "test \$(grep -n '^#ext isize 1\$' '$S14b/catalog' | cut -d: -f1) \
             -gt \$(grep -vn '^#' '$S14b/catalog' | tail -1 | cut -d: -f1)"
# names in the block match the entry names, in the same order
check "#isize names match the entry names, in order" \
    bash -c "diff <(grep -v '^#' '$S14b/catalog' | cut -d'|' -f1) \
                  <(sed -n 's/^#isize \([^ ]*\) .*/\1/p' '$S14b/catalog')"
check "#isize values are decimal and positive" \
    test -z "$(sed -n 's/^#isize [^ ]* //p' "$S14b/catalog" \
               | grep -v '^[1-9][0-9]*$')"

# T14d: independent recomputation.  Pull the pkgmap out of the datastream
# with cpio and sum it with awk -- a different extractor and a different
# language from the generator's own python.
mkdir -p "$WORK/t14x"
dd if="$FIX/TESTpkg.pkg" bs=512 skip=1 2>/dev/null \
    | ( cd "$WORK/t14x" && cpio -idu --quiet 2>/dev/null )
AWKSUM="$(awk '$2=="f"||$2=="v"||$2=="e"||$2=="i" { s += $(NF-2) } \
               END { print s+0 }' "$WORK/t14x/TESTpkg/pkgmap")"
check "awk re-sum of the extracted pkgmap agrees with the catalog block" \
    test "$(sed -n 's/^#isize testpkg //p' "$S14b/catalog")" = "$AWKSUM"
check "the independent sum is non-trivial (> 0)" test "$AWKSUM" -gt 0

# T14e: a package with no pkgmap still catalogs; it just gets no #isize
# line (absence, not a fabricated 0 -- a free-space gate must see the gap).
S14c="$WORK/t14c"; mkdir -p "$S14c/build/NOMAP"
cat > "$S14c/build/NOMAP/pkginfo" <<'EOF'
PKG=NOMAP
NAME=Package without a pkgmap
ARCH=Amiga
VERSION=1.0
CATEGORY=system
CLASSES=none
EOF
{ printf '# PaCkAgE DaTaStReAm\nNOMAP 1 1\n# end of header\n'
  head -c 512 /dev/zero; } | head -c 512 > "$S14c/build/hdr"
( cd "$S14c/build" && printf 'NOMAP/pkginfo\n' | cpio -o -H odc --quiet > a1 )
cat "$S14c/build/hdr" "$S14c/build/a1" > "$S14c/NOMAP.pkg"
rm -rf "${S14c:?}/build"
cp "$FIX/toy.pkg" "$S14c/"
python3 "$GEN" --isize "$S14c" >/dev/null 2>"$WORK/t14c.err"
check "pkgmap-less package still catalogs" \
    test "$(field "$S14c/catalog" nomap 3)" = "NOMAP"
check "pkgmap-less package gets no #isize line" \
    bash -c "! grep -q '^#isize nomap ' '$S14c/catalog'"
check "pkgmap-less package warned about on stderr" \
    grep -q 'no usable pkgmap' "$WORK/t14c.err"
check "its neighbour still gets one" grep -q '^#isize jutoy ' "$S14c/catalog"

# T14f: --raw and --isize compose (10-field entries + the trailing block),
# and the combined catalog still fits the RAW metadata region.
S14d="$WORK/t14d"; mkdir -p "$S14d/stock"
cp "$FIX/TESTpkg.pkg" "$FIX/toy.pkg" "$S14d/stock/"
python3 "$GEN" --raw --isize "$S14d" >/dev/null 2>&1
check "--raw --isize: entries keep the 10th offset field" \
    test -z "$(grep -v '^#' "$S14d/catalog" | awk -F'|' 'NF != 10')"
check "--raw --isize: block present" grep -q '^#isize testpkg ' "$S14d/catalog"
check "--raw --isize: raw.img still written" test -f "$S14d/raw.img"
check "--raw --isize: catalog fits the 32768-byte RAW metadata region" \
    test "$(stat -c %s "$S14d/catalog")" -lt 32768
check "--raw --isize: catalog.md5 matches" \
    bash -c "cd '$S14d' && md5sum -c catalog.md5"

# --------------------------------------------------------------- T15 ----
# cats.conf -- catalog-level taxonomy override.  The point is re-categorising
# WITHOUT re-minting: the served bytes (and therefore every .pkg md5 the
# digest gates depend on) must not move, only the catalog's category field.
echo "T15: cats.conf category override"
S15="$WORK/t15"; mkdir -p "$S15"
cp "$FIX/TESTpkg.pkg" "$FIX/toy.pkg" "$S15/"
python3 "$GEN" "$S15" >/dev/null 2>&1
PRE_CAT="$(field "$S15/catalog" jutoy 8)"
PRE_MD5="$(md5sum "$S15/toy.pkg" | cut -d' ' -f1)"
PRE_LINE="$(grep '^jutoy|' "$S15/catalog")"
printf '# taxonomy\njutoy: games\n' > "$S15/cats.conf"
python3 "$GEN" "$S15" >/dev/null 2>&1
check "cats.conf wins over pkginfo CATEGORY" \
    test "$(field "$S15/catalog" jutoy 8)" = "games"
check "the pkginfo CATEGORY it replaced was different" \
    test "$PRE_CAT" != "games"
check "package absent from cats.conf keeps its pkginfo CATEGORY" \
    test "$(field "$S15/catalog" testpkg 8)" = "application"
check "the .pkg file itself is untouched (md5 unmoved)" \
    test "$(md5sum "$S15/toy.pkg" | cut -d' ' -f1)" = "$PRE_MD5"
check "only the category field moved on the entry line" \
    test "$(grep '^jutoy|' "$S15/catalog" | awk -F'|' '{$8="X"; print}')" = \
         "$(printf '%s' "$PRE_LINE" | awk -F'|' '{$8="X"; print}')"

# keyed by the catalog name post names.conf mapping, with pkginst fallback
S15b="$WORK/t15b"; mkdir -p "$S15b"
cp "$FIX/TESTpkg.pkg" "$FIX/toy.pkg" "$S15b/"
printf 'TESTpkg: amixtest\n' > "$S15b/names.conf"
printf 'amixtest: development\nJUTOY: x11\n' > "$S15b/cats.conf"
python3 "$GEN" "$S15b" >/dev/null 2>&1
check "cats.conf keyed by the mapped catalog name" \
    test "$(field "$S15b/catalog" amixtest 8)" = "development"
check "cats.conf pkginst key works as a fallback" \
    test "$(field "$S15b/catalog" jutoy 8)" = "x11"

# an override apkg could not parse is refused per-package, never emitted:
# a category holding a space makes apkg reject the WHOLE catalog.
S15c="$WORK/t15c"; mkdir -p "$S15c"
cp "$FIX/TESTpkg.pkg" "$FIX/toy.pkg" "$S15c/"
printf 'jutoy: open look\n' > "$S15c/cats.conf"
python3 "$GEN" "$S15c" >/dev/null 2>"$WORK/t15c.err"
check "spacey category is refused, not emitted" \
    bash -c "! grep -q 'open look' '$S15c/catalog'"
check "spacey category reported as a SKIP" \
    grep -q 'SKIP toy.pkg' "$WORK/t15c.err"
check "spacey category names cats.conf in the message" \
    grep -q 'cats.conf: bad category' "$WORK/t15c.err"
check "and no catalog is written without that package" test ! -e "$S15c/catalog"

# a DECLARED vocabulary is a CLOSED set.  '@group' lines say which categories
# the repo is willing to emit; an override outside them is a typo or an
# unagreed group, and either way it lands in the installer as a heading
# nobody chose -- so it is refused per-package, exactly like a spacey one.
S15d="$WORK/t15d"; mkdir -p "$S15d"
cp "$FIX/TESTpkg.pkg" "$FIX/toy.pkg" "$S15d/"
printf '@group games: games\n@group x11: the X stack\njutoy: games\n' \
    > "$S15d/cats.conf"
python3 "$GEN" "$S15d" >/dev/null 2>"$WORK/t15d.err"
check "an override naming a DECLARED group is applied" \
    test "$(field "$S15d/catalog" jutoy 8)" = "games"
printf '@group games: games\njutoy: utility\n' > "$S15d/cats.conf"
rm -f "${S15d:?}/catalog"
python3 "$GEN" "$S15d" >/dev/null 2>"$WORK/t15d2.err"
check "an override naming an UNDECLARED group is refused, no catalog" \
    bash -c "test $? -eq 1 && test ! -e '$S15d/catalog'"
check "the refusal names the undeclared category" \
    grep -q 'undeclared category' "$WORK/t15d2.err"
# the pkginfo fallback stays permissive (it is upstream metadata, not
# hand-authored here) but says so, because that is the path by which a
# sibling repo's un-agreed CATEGORY would reach the catalog unnoticed
check "a pkginfo CATEGORY outside a declared vocabulary warns" \
    grep -q 'not a declared cats.conf group' "$WORK/t15d2.err"

# '@group' grammar errors are fatal, not silently-ignored lines
G15="$WORK/t15g"; mkdir -p "$G15"
cp "$FIX/toy.pkg" "$G15/"
printf '@group games: a\n@group games: b\n' > "$G15/cats.conf"
python3 "$GEN" "$G15" >/dev/null 2>"$WORK/t15g1.err"
check "a duplicate @group declaration is an error" test $? -ne 0
check "the duplicate group is named" grep -q 'declared twice' "$WORK/t15g1.err"
printf '@group open look: the toolkit\n' > "$G15/cats.conf"
python3 "$GEN" "$G15" >/dev/null 2>"$WORK/t15g2.err"
check "a spacey @group token is an error" test $? -ne 0
check "the bad group token is reported" \
    grep -q 'bad group token' "$WORK/t15g2.err"
printf '@nosuch thing: value\n' > "$G15/cats.conf"
python3 "$GEN" "$G15" >/dev/null 2>"$WORK/t15g3.err"
check "an unknown @ statement is an error" test $? -ne 0
check "the unknown statement is reported" \
    grep -q 'unknown statement' "$WORK/t15g3.err"

# the REPO's authored taxonomy: well-formed, one token per category, every
# assigned category declared, and covering exactly the packages the install
# sets name (drift guard vs sets.conf).
CATS="$HERE/../cats.conf"
check "tools/repo/cats.conf exists" test -f "$CATS"
# cats.conf carries TWO statement types, so split them once and assert over
# each rather than grepping ':' and hoping.
grep -v '^[[:space:]]*#' "$CATS" | grep ':' | grep -v '^[[:space:]]*@' \
    > "$WORK/cats.assign"
sed 's/^[^:]*:[[:space:]]*//' "$WORK/cats.assign" > "$WORK/cats.values"
sed 's/:.*//; s/[[:space:]]//g' "$WORK/cats.assign" | sort > "$WORK/cats.keys"
grep '^[[:space:]]*@group[[:space:]]' "$CATS" \
    | sed 's/^[[:space:]]*@group[[:space:]]*//; s/[[:space:]]*:.*//' \
    | sort > "$WORK/cats.groups"
check "every cats.conf value is a single token" \
    bash -c "test -z \"\$(grep -v '^[A-Za-z0-9][A-Za-z0-9+.-]*\$' \
                          '$WORK/cats.values')\""
check "every @group token is a single token" \
    bash -c "test -z \"\$(grep -v '^[A-Za-z0-9][A-Za-z0-9+.-]*\$' \
                          '$WORK/cats.groups')\""
# The vocabulary is LOCKED, the way the set memberships are: it is the
# contract the recipes' CATEGORY is checked against (build/pkg/pkgmeta's
# closed list).  Fifteen groups since 2026-10-30: archive, library,
# shell, language and multimedia added, emacs folded into editor and
# openlook into x11.  Groups with no package yet must not be pruned.
check "cats.conf declares exactly the fifteen agreed groups" \
    bash -c "diff '$WORK/cats.groups' <(printf '%s\n' archive development \
        documentation editor games language library multimedia network \
        shell source system text utility x11)"
check "every assigned category is a declared group" \
    bash -c "test -z \"\$(comm -23 <(sort -u '$WORK/cats.values') \
                                   '$WORK/cats.groups')\""
# the packages layer (amix's userland/packages/conf, generated from the
# recipes) assigns the userland packages; together the two layers cover
# exactly the packages the install sets name
PKGCONF="$HERE/../../../../packages/conf"
if [ -f "$PKGCONF/cats.conf" ]; then
    grep -v '^[[:space:]]*#' "$PKGCONF/cats.conf" | grep ':' \
        > "$WORK/pcats.assign"
    sed 's/^[^:]*:[[:space:]]*//' "$WORK/pcats.assign" > "$WORK/pcats.values"
    sed 's/:.*//; s/[[:space:]]//g' "$WORK/pcats.assign" | sort \
        > "$WORK/pcats.keys"
    check "the packages layer declares no @group" \
        bash -c "! grep -q '^[[:space:]]*@' '$PKGCONF/cats.conf'"
    check "every packages-layer category is a declared group" \
        bash -c "test -z \"\$(comm -23 <(sort -u '$WORK/pcats.values') \
                                       '$WORK/cats.groups')\""
    check "the two layers assign no package twice" \
        bash -c "test -z \"\$(comm -12 '$WORK/cats.keys' '$WORK/pcats.keys')\""
    check "the two layers cover exactly the packages the install sets name" \
        bash -c "diff <(sort -u '$WORK/cats.keys' '$WORK/pcats.keys') \
                      <(python3 '$HERE/../sets.py' --all | awk '{print \$2}' \
                        | sort -u)"
else
    echo "  skip- packages-layer cats checks (no $PKGCONF/cats.conf)"
fi
PKGMETA="$HERE/../../../../../build/pkg/pkgmeta"
if [ -f "$PKGMETA" ]; then
    check "pkgmeta's closed category list is this vocabulary" \
        bash -c "diff '$WORK/cats.groups' <(python3 -c '
import ast, sys
for node in ast.parse(open(sys.argv[1]).read()).body:
    if isinstance(node, ast.Assign) and node.targets[0].id == \"CATEGORIES\":
        print(\"\\n\".join(sorted(ast.literal_eval(node.value))))
' '$PKGMETA')"
else
    echo "  skip- pkgmeta vocabulary check (no $PKGMETA)"
fi

# --------------------------------------------------------------- T20 ----
# names.conf -- the catalog-name override.  Its failure mode is SILENT: with
# no mapping a package whose name cannot be its pkginst (the 9-char SVR4
# ceiling) comes out under the short instance name, no error, no warning, a
# well-formed but WRONG catalog.  So the checks below are about the file
# existing, being staged, and actually doing the work.
echo "T20: names.conf catalog-name override"
NAMES="$HERE/../names.conf"
check "tools/repo/names.conf exists" test -f "$NAMES"
grep -v '^[[:space:]]*#' "$NAMES" | grep ':' > "$WORK/names.assign"
sed 's/:.*//; s/[[:space:]]//g' "$WORK/names.assign" | sort > "$WORK/names.keys"
sed 's/^[^:]*:[[:space:]]*//' "$WORK/names.assign" > "$WORK/names.values"
check "every names.conf key is a valid PKG instance" \
    bash -c "test -z \"\$(grep -vE '^[A-Za-z0-9][A-Za-z0-9+.-]*\$' \
                          '$WORK/names.keys')\""
# the whole point of the file: the KEY is the thing that must fit in 9 chars
check "every names.conf key obeys the 9-char SVR4 PKG limit" \
    bash -c "test -z \"\$(awk 'length(\$0) > 9' '$WORK/names.keys')\""
check "every names.conf value is a valid catalog name" \
    bash -c "test -z \"\$(grep -vE '^[A-Za-z0-9][A-Za-z0-9+.-]*\$' \
                          '$WORK/names.values')\""
check "no names.conf value contains the field separator" \
    bash -c "! grep -q '|' '$WORK/names.values'"

# PINNED membership.  A catalog-name mapping is a RENAME as far as every
# deployed box is concerned -- `apkg install <name>` stops resolving under the
# old one -- so adding a second mapping must be a deliberate edit of this
# test, never drift.  Here: none, every one comes from a recipe and is in the
# packages layer (gtar -> tar, diffutil -> diffutils, coreutil -> coreutils,
# amixbench -> amix-benchmark, amixbch14 -> amix-benchmark-gcc14).
check "names.conf maps nothing of its own" test ! -s "$WORK/names.keys"
if [ -f "$PKGCONF/names.conf" ]; then
    grep -v '^[[:space:]]*#' "$PKGCONF/names.conf" | grep ':' \
        | sed 's/:.*//; s/[[:space:]]//g' | sort > "$WORK/pnames.keys"
    check "the two layers map no PKG twice" \
        bash -c "test -z \"\$(comm -12 '$WORK/names.keys' '$WORK/pnames.keys')\""
    check "gtar maps to the batch-2 catalog name (packages layer)" \
        grep -q '^gtar:[[:space:]]*tar$' "$PKGCONF/names.conf"
    check "diffutil maps to diffutils (packages layer)" \
        grep -q '^diffutil:[[:space:]]*diffutils$' "$PKGCONF/names.conf"
    check "coreutil maps to coreutils (packages layer)" \
        grep -q '^coreutil:[[:space:]]*coreutils$' "$PKGCONF/names.conf"
else
    echo "  skip- packages-layer names checks (no $PKGCONF/names.conf)"
fi

# drift guard: staged on every mint, or the authored file is one nobody reads
check "build-packages.sh stages names.conf into the staging root" \
    grep -q 'cp "\$REPO/tools/repo/names.conf" "\$STAGING/names.conf"' \
        "$HERE/../build-packages.sh"

# ★ NON-VACUOUS PAIR: the same fixture, generated with and without the file.
# Without this pair, every check above could pass while names.conf did
# nothing at all.  toy.pkg has PKG=JUTOY, so its default catalog name is
# `jutoy`; a mapping must move it, and removing the mapping must move it back.
S20="$WORK/t20"; mkdir -p "$S20"
cp "$FIX/toy.pkg" "$S20/"
python3 "$GEN" "$S20" >/dev/null 2>&1
check "without names.conf the name defaults to the lowercased pkginst" \
    test "$(field "$S20/catalog" jutoy 1)" = jutoy
printf 'JUTOY: toy-with-a-long-name\n' > "$S20/names.conf"
python3 "$GEN" "$S20" >/dev/null 2>&1
check "with names.conf the mapped name is what lands in the catalog" \
    test "$(field "$S20/catalog" toy-with-a-long-name 1)" = toy-with-a-long-name
check "the pkginst column still carries the SVR4 instance" \
    test "$(field "$S20/catalog" toy-with-a-long-name 3)" = JUTOY
check "the old default name is gone from the catalog" \
    bash -c "! grep -q '^jutoy|' '$S20/catalog'"
# the key is the pkginst EXACTLY as pkginfo spells it -- a lowercased key is
# a silent no-op, which is the trap this file is most likely to be edited into
printf 'jutoy: wrong-case-key\n' > "$S20/names.conf"
python3 "$GEN" "$S20" >/dev/null 2>&1
check "a wrong-case key does NOT match (keys are the literal PKG)" \
    test "$(field "$S20/catalog" jutoy 1)" = jutoy

# and the real authored file must survive the real generator
S20B="$WORK/t20b"; mkdir -p "$S20B"
cp "$FIX/toy.pkg" "$S20B/"
cp "$NAMES" "$S20B/names.conf"
python3 "$GEN" "$S20B" >/dev/null 2>"$WORK/t20b.err"
check "the authored names.conf parses without error" test $? -eq 0
check "it leaves an unlisted package alone" \
    test "$(field "$S20B/catalog" jutoy 1)" = jutoy

# --------------------------------------------------------------- T29 ----
# conf layers -- the staging root's confs plus --packages-conf DIR (amix's
# userland/packages/conf by default).  Neither outranks the other: a package
# the two give different values is a conflict, every one is named, and no
# catalog is written (rc 4).  Equal values are no conflict.
echo "T29: conf layers (staging root + packages conf)"
S21="$WORK/t21"; P21="$WORK/t21pkgs"; mkdir -p "$S21" "$P21"
cp "$FIX/TESTpkg.pkg" "$FIX/toy.pkg" "$S21/"
printf '@group games: games\n@group x11: x11\n@group development: dev\n' \
    > "$S21/cats.conf"
printf 'JUTOY: toy\n' > "$P21/names.conf"
printf 'toy: games\n' > "$P21/cats.conf"
printf 'toy: testpkg\n' > "$P21/deps.conf"
python3 "$GEN" --packages-conf "$P21" "$S21" >/dev/null 2>"$WORK/t21a.err"
check "the packages layer is applied (rc 0)" test $? -eq 0
check "... its names.conf maps the package" \
    test "$(field "$S21/catalog" toy 3)" = JUTOY
check "... its cats.conf, keyed by the mapped name, sets the category" \
    test "$(field "$S21/catalog" toy 8)" = games
check "... its deps.conf sets the deps" \
    test "$(field "$S21/catalog" toy 7)" = testpkg
printf 'toy: games\n' >> "$S21/cats.conf"
python3 "$GEN" --packages-conf "$P21" "$S21" >/dev/null 2>&1
check "equal values in both layers are no conflict" \
    test "$(field "$S21/catalog" toy 8)" = games
# a conflict: same key, different values
printf 'toy: x11\n' >> "$S21/cats.conf"
rm -f "${S21:?}/catalog" "${S21:?}/catalog.md5"
python3 "$GEN" --packages-conf "$P21" "$S21" >/dev/null 2>"$WORK/t21b.err"
check "a conflicting value stops the catalog (rc 4)" test $? -eq 4
check "... no catalog is written" test ! -e "$S21/catalog"
check "... the package is named as a CONFLICT" \
    grep -q '^gen-catalog: CONFLICT toy.pkg: cats.conf' "$WORK/t21b.err"
check "... both values are quoted" \
    bash -c "grep -q 'staging/cats.conf says toy: x11' '$WORK/t21b.err' &&
             grep -q 'packages/cats.conf says toy: games' '$WORK/t21b.err'"
# a conflict across keys: catalog name in one layer, pkginst in the other
printf '@group games: games\n@group x11: x11\n@group development: dev\nJUTOY: x11\n' \
    > "$S21/cats.conf"
python3 "$GEN" --packages-conf "$P21" "$S21" >/dev/null 2>"$WORK/t21c.err"
check "name in one layer vs pkginst in the other is a conflict too" \
    test $? -eq 4
# names.conf: a PKG mapped to two names
printf 'JUTOY: other\n' > "$S21/names.conf"
printf '@group games: games\n' > "$S21/cats.conf"
python3 "$GEN" --packages-conf "$P21" "$S21" >/dev/null 2>"$WORK/t21d.err"
check "a PKG mapped to different names is a conflict" test $? -eq 4
check "... named as names.conf" \
    grep -q 'CONFLICT toy.pkg: names.conf' "$WORK/t21d.err"
rm -f "${S21:?}/names.conf"
# every conflicting package is named, not just the first
printf 'TESTpkg: other\nJUTOY: other\n' > "$S21/names.conf"
printf 'TESTpkg: testpkg\nJUTOY: toy\n' > "$P21/names.conf"
python3 "$GEN" --packages-conf "$P21" "$S21" >/dev/null 2>"$WORK/t21e.err"
check "every conflicting package is named" \
    test "$(grep -c '^gen-catalog: CONFLICT' "$WORK/t21e.err")" = 2
rm -f "${S21:?}/names.conf"
printf 'JUTOY: toy\n' > "$P21/names.conf"
# the vocabulary is declared in the staging root only
printf '@group games: games\n' > "$P21/cats.conf"
python3 "$GEN" --packages-conf "$P21" "$S21" >/dev/null 2>"$WORK/t21f.err"
check "an @group line in the packages layer is refused" test $? -ne 0
check "... saying where the vocabulary lives" \
    grep -q 'declared only in' "$WORK/t21f.err"
printf 'toy: games\n' > "$P21/cats.conf"
# off, and absent
python3 "$GEN" --packages-conf none "$S21" >/dev/null 2>&1
check "--packages-conf none reads the staging root only" \
    test "$(field "$S21/catalog" jutoy 3)" = JUTOY
python3 "$GEN" --packages-conf "$WORK/t21-nosuch" "$S21" >/dev/null \
    2>"$WORK/t21g.err"
check "a missing packages conf still catalogs (rc 0)" test $? -eq 0
check "... and warns, never silent" \
    grep -q 'no packages conf at' "$WORK/t21g.err"
check "the default is amix's userland/packages/conf" \
    python3 -c 'import importlib.util, os, sys
spec = importlib.util.spec_from_file_location("g", sys.argv[1])
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
sys.exit(m.PACKAGES_CONF != os.path.realpath(sys.argv[2]))' \
        "$GEN" "$HERE/../../../../packages/conf"
# the real layers agree: the authored confs staged beside the real packages
# conf give no conflict on a fixture staging
if [ -d "$PKGCONF" ]; then
    S21R="$WORK/t21r"; mkdir -p "$S21R"
    cp "$FIX/toy.pkg" "$S21R/"
    cp "$HERE/../deps.conf" "$HERE/../names.conf" "$HERE/../cats.conf" \
       "$HERE/../descs.conf" "$S21R/"
    python3 "$GEN" "$S21R" >/dev/null 2>&1
    check "tools/repo's confs and the packages conf load together (rc 0)" \
        test $? -eq 0
fi

# --------------------------------------------------------------- T19 ----
# payload-licence-gate.py -- a Kickstart ROM never leaves; embedded stock
# Amix object code (libm) is recorded, not refused (since 2026-10-30).
# A gate that inspects nothing prints the same thing as a gate that inspects
# everything and finds nothing, so every check here is paired: it must FIRE on
# the known positive as well as pass the negatives.
echo "T19: payload licence gate"
PLG="$HERE/../payload-licence-gate.py"
check "tools/repo/payload-licence-gate.py exists" test -f "$PLG"
check "its own self-test passes" python3 "$PLG" --self-test

# the libm detector, exercised directly on signatures (no package needed).
# Since 2026-10-30 (ports link the stock libm.a statically; the
# permission covers all of Amix) embedded libm is RECORDED, never refused.
plg_verdict() {
    python3 - "$PLG" "$@" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("g", sys.argv[1])
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
r = m.libm_record(sys.argv[2:])
print("stock" if r and r.startswith("embeds stock Amix object code: libm")
      else ("libm" if r else "clean"))
PY
}
check "RECORDS the real whet signature as stock Amix libm" \
    test "$(plg_verdict atan.c exp.c log.c matherr.c reduce.c sin.c sqrt.c)" \
       = stock
check "a distinctive marker alone is enough to record" \
    test "$(plg_verdict matherr.c)" = stock
check "three co-occurring libm names are recorded, origin unnamed" \
    test "$(plg_verdict sin.c sqrt.c exp.c)" = libm
# the false record that would make the record worthless
check "an honest project's own log.c is NOT recorded" \
    test "$(plg_verdict log.c main.c util.c)" = clean
check "a clean binary is clean" test "$(plg_verdict dhry.c main.c)" = clean

# a real ELF carrying the matherr.c/reduce.c STT_FILE markers PASSES and is
# recorded -- loose and inside a datastream.  Host cc builds it: readelf
# needs a real section table; the gate never looks at the architecture.
T19W="$WORK/t19"; mkdir -p "$T19W/libm" "$T19W/libmsrc"
T19HB="$HERE/../../../heirloom/build-host/bin"
if command -v cc >/dev/null 2>&1; then
    printf 'int main(void){return 0;}\n' > "$T19W/libmsrc/whetstone.c"
    printf 'int matherr_(void){return 1;}\n' > "$T19W/libmsrc/matherr.c"
    printf 'int reduce_(void){return 2;}\n' > "$T19W/libmsrc/reduce.c"
    printf 'int sqrt_(void){return 3;}\n' > "$T19W/libmsrc/sqrt.c"
    ( cd "$T19W/libmsrc" && cc -o "$T19W/libm/whet" whetstone.c matherr.c reduce.c sqrt.c ) \
        >/dev/null 2>&1
    python3 "$PLG" "$T19W/libm" >"$WORK/t19libm.out" 2>&1
    check "an ELF with the matherr.c/reduce.c markers passes (rc 0)" test $? -eq 0
    check "... and is recorded as embedding stock Amix libm" \
        grep -q '^  embeds  whet: embeds stock Amix object code: libm (matherr.c reduce.c sqrt.c; SVR4 marker matherr.c reduce.c)' \
        "$WORK/t19libm.out"
    check "... and the OK line counts the record" \
        grep -q 'OK libm (1 ELF(s) inspected; nothing refused; 1 embed libm objects' "$WORK/t19libm.out"
    if [ -x "$T19HB/pkgmk" ] && [ -x "$T19HB/pkgtrans" ]; then
        mkdir -p "$T19W/libmpkg/spool" "$T19W/libmstg"
        printf 'PKG=LIBMTEST\nNAME=libm fixture\nVERSION=1.0\nARCH=m68k\nCATEGORY=application\nCLASSES=none\nBASEDIR=/\n' \
            > "$T19W/libmpkg/pkginfo"
        printf 'i pkginfo=%s\nd none /opt/libmtest 0755 root sys\nf none /opt/libmtest/whet=%s 0755 root sys\n' \
            "$T19W/libmpkg/pkginfo" "$T19W/libm/whet" > "$T19W/libmpkg/prototype"
        ( cd "$T19W/libmpkg" && "$T19HB/pkgmk" -o -d "$T19W/libmpkg/spool" -f prototype && \
          "$T19HB/pkgtrans" -s "$T19W/libmpkg/spool" "$T19W/libmstg/LIBMTEST-1.0.pkg" LIBMTEST ) \
            >"$WORK/t19libm.mk" 2>&1
        python3 "$PLG" "$T19W/libmstg" >"$WORK/t19libmpkg.out" 2>&1
        check "a .pkg whose payload embeds stock libm passes (rc 0)" test $? -eq 0
        check "... recorded by its path inside the package" \
            grep -q 'LIBMTEST-1.0.pkg!.*whet: embeds stock Amix object code: libm' "$WORK/t19libmpkg.out"
    else
        echo "  skip- stock libm in a datastream (host pkgmk/pkgtrans missing)"
    fi
else
    echo "  skip- stock libm ELF checks (no host cc)"
fi

# anti-vacuity: an empty path must not pass, a binary-free package must
mkdir -p "$T19W/empty" "$T19W/nobin"
cp "$HERE/fixtures/toy.pkg" "$T19W/nobin/"
python3 "$PLG" "$T19W/empty" >/dev/null 2>&1
check "an empty path is NOT a pass" test $? -ne 0
if [ -x "$PUBPT" ]; then
    python3 "$PLG" "$T19W/nobin" >/dev/null 2>&1
    check "a binary-free package IS a pass" test $? -eq 0
else
    echo "  skip- the licence gate on a binary-free package (host pkgmk/pkgtrans missing: heirloom/build-host.sh)"
fi
check "it says nothing was inspected rather than OK" \
    bash -c "python3 '$PLG' '$T19W/empty' 2>&1 | grep -q 'NOTHING INSPECTED'"

# scope: vendor content is skipped, and the skip is announced, not silent
mkdir -p "$T19W/scoped/stock"
cp "$HERE/fixtures/toy.pkg" "$T19W/scoped/stock/"
check "vendor stock/ is skipped by provenance path" \
    bash -c "python3 '$PLG' '$T19W/scoped' 2>&1 | grep -q 'skipping 1 vendor package'"
check "the skip is visible in the output, never silent" \
    bash -c "python3 '$PLG' '$T19W/scoped' 2>&1 | grep -q 'include-stock'"

# a Kickstart ROM image refuses, loose or inside a real datastream.  The image
# is synthetic: the reset header of a 512K Kickstart and zeros, no ROM bytes.
mkdir -p "$T19W/rom" "$T19W/rompkg/spool" "$T19W/romswap"
python3 -c 'import sys; open(sys.argv[1],"wb").write(b"\x11\x14\x4e\xf9\x00\xf8\x00\xd2"+bytes(524280))' \
    "$T19W/rom/kick.bin"
python3 -c 'import sys; open(sys.argv[1],"wb").write(b"\x14\x11\xf9\x4e"+bytes(262140))' \
    "$T19W/romswap/kick.bin"
python3 "$PLG" "$T19W/rom" >"$WORK/t19rom.out" 2>&1
check "a loose Kickstart ROM image refuses (rc 2)" test $? -eq 2
check "... and says why" grep -q 'Kickstart ROM image' "$WORK/t19rom.out"
python3 "$PLG" "$T19W/romswap" >/dev/null 2>&1
check "a byte-swapped Kickstart ROM image refuses (rc 2)" test $? -eq 2
if [ -x "$T19HB/pkgmk" ] && [ -x "$T19HB/pkgtrans" ]; then
    printf 'PKG=ROMTEST\nNAME=rom fixture\nVERSION=1.0\nARCH=m68k\nCATEGORY=application\nCLASSES=none\nBASEDIR=/\n' \
        > "$T19W/rompkg/pkginfo"
    printf 'i pkginfo=%s\nd none /opt/romtest 0755 root sys\nf none /opt/romtest/kick.rom=%s 0644 root sys\n' \
        "$T19W/rompkg/pkginfo" "$T19W/rom/kick.bin" > "$T19W/rompkg/prototype"
    mkdir -p "$T19W/romstg"
    ( cd "$T19W/rompkg" && "$T19HB/pkgmk" -o -d "$T19W/rompkg/spool" -f prototype && \
      "$T19HB/pkgtrans" -s "$T19W/rompkg/spool" "$T19W/romstg/ROMTEST-1.0.pkg" ROMTEST ) \
        >"$WORK/t19rom.mk" 2>&1
    python3 "$PLG" "$T19W/romstg" >"$WORK/t19rompkg.out" 2>&1
    check "a Kickstart ROM inside a .pkg payload refuses (rc 2)" test $? -eq 2
    check "... named by its path inside the package" \
        grep -q 'ROMTEST-1.0.pkg!.*kick.rom.*Kickstart ROM image' "$WORK/t19rompkg.out"
else
    echo "  skip- Kickstart ROM in a datastream (host pkgmk/pkgtrans missing)"
fi

# publish.sh must actually call it -- a gate nobody runs is not a gate
check "publish.sh invokes the payload licence gate" \
    grep -q 'payload-licence-gate.py' "$HERE/../publish.sh"
check "publish.sh treats a payload refusal as fatal" \
    grep -q 'exit 5' "$HERE/../publish.sh"
check "publish.sh offers no --force for it" \
    bash -c "! grep -A6 'payload licence gate' '$HERE/../publish.sh' | grep -q ' --force'"

# --------------------------------------------------------------- T16 ----
# sets.conf -- the five named install sets.  These memberships are LOCKED
# (installer-UX rework plan section 8.4); the assertions below are the lock.
echo "T16: sets.conf named install sets"
SETS="$HERE/../sets.py"
SETSCONF="$HERE/../sets.conf"
check "tools/repo/sets.conf exists" test -f "$SETSCONF"
check "tools/repo/sets.py resolves it without error" \
    python3 "$SETS" --all

setis() { # setis <set> <space-separated expected membership>
    check "$1 resolves to exactly its locked membership" \
        test "$(python3 "$SETS" "$1" | tr '\n' ' ')" = "$2 "
}
setis minimal "apkg apkgeng bsd cdfs core net sysadm text"
setis standard "apkg apkgeng bsd cdev cdfs core lp man net olcore public \
sysadm terminfo text uucp xbasic xcore"
setis full "amigasrc apkg apkgeng bsd cdev cdfs conf core emacs emacsrc \
games gnusrc gnusrc2 lp man net olcore oldev public pubsrc sysadm terminfo \
text uucp x11r5src xbasic xcore xdev xsource xtras"
setis developer "apkg apkgeng bsd cdev cdfs core lp man net olcore oldev \
public sysadm terminfo text uucp xbasic xcore xdev"
setis x11 "apkg apkgeng bsd cdev cdfs core lp man net olcore public sysadm \
terminfo text uucp xbasic xcore xtras"

check "minimal is the proven base-8 (8 packages)" \
    test "$(python3 "$SETS" minimal | wc -l)" = 8
check "full is the 30 packages we ship" \
    test "$(python3 "$SETS" full | wc -l)" = 30
check "standard is the 14 non-opt stock packages + our 3" \
    test "$(python3 "$SETS" standard | wc -l)" = 17
check "conf is in full" \
    bash -c "python3 '$SETS' full | grep -qx conf"
check "conf is EXCLUDED from developer (locked user decision)" \
    bash -c "! python3 '$SETS' developer | grep -qx conf"
check "developer = standard + xdev + oldev, nothing else" \
    bash -c "diff <(python3 '$SETS' developer) \
                  <( { python3 '$SETS' standard; echo xdev; echo oldev; } | sort)"
check "x11 = standard + xtras, nothing else" \
    bash -c "diff <(python3 '$SETS' x11) \
                  <( { python3 '$SETS' standard; echo xtras; } | sort)"
check "minimal is a subset of standard" \
    bash -c "test -z \"\$(comm -23 <(python3 '$SETS' minimal) \
                                   <(python3 '$SETS' standard))\""
check "standard is a subset of full" \
    bash -c "test -z \"\$(comm -23 <(python3 '$SETS' standard) \
                                   <(python3 '$SETS' full))\""
# The PRIVATE kernel packages are off-catalog by the KSUM_R/BOOT2_SHA marker
# gates (T13).  A set naming one would invite pressure to weaken those gates,
# so no set may ever name one.
check "no set names a KERN* private kernel package" \
    bash -c "! python3 '$SETS' --all | grep -qi 'kern'"
check "no set names a test fixture (amixdemo/demolib)" \
    bash -c "! python3 '$SETS' --all | grep -Eq ' (amixdemo|demolib)\$'"

# `extra` -- the add-on userland from the sibling amix-packages repo.  It is
# OFF the composition chain, and it must never leak into the five locked
# memberships: `full` is "the Amix 2.1 distribution + our three", not "every
# package in the catalog", and the metal installer's regression identity is
# built on that.  Populated 2026-09-16 with BATCH-1 (published 2026-09-15,
# catalog 32 -> 38), amix-benchmark (published 2026-09-16, catalog 38 -> 39)
# and batch-2's make + tar (staged 2026-09-26, catalog -> 41), then the GCC 14
# batch and more recipes from the packages layer.  The members grow with
# every new recipe, so what is checked is the rule, not the list: the nine
# add-ons the 1.0 catalog published stay in it, and it shares nothing with
# the locked sets.
check "the add-on set 'extra' is declared" bash -c "python3 '$SETS' extra"
# Since 2026-10-30 the recipe-built members come from the packages layer
# (rsync and amix-benchmark-gcc14 joined there); this file names
# amix-benchmark alone.
if [ -f "$PKGCONF/sets.conf" ]; then
    python3 "$SETS" extra > "$WORK/t16-extra"
    for p in acompat amix-benchmark grep gzip less make patch tar zlib; do
        check "extra keeps $p, published in 1.0" grep -qx "$p" "$WORK/t16-extra"
    done
else
    echo "  skip- extra's 1.0 members (no $PKGCONF/sets.conf)"
fi
for s in minimal standard developer x11; do
    check "extra and $s are disjoint" \
        bash -c "test -z \"\$(comm -12 <(python3 '$SETS' extra | sort) \
                                       <(python3 '$SETS' $s | sort))\""
done
check "this directory's sets.conf names amix-benchmark alone in extra" \
    test "$(python3 "$SETS" -f "$SETSCONF" extra | tr '\n' ' ')" = \
         "amix-benchmark "
check "extra and full are disjoint" \
    bash -c "test -z \"\$(comm -12 <(python3 '$SETS' extra) \
                                   <(python3 '$SETS' full))\""
check "no locked installer set includes +extra" \
    bash -c "! grep -Eq '^(minimal|standard|full|developer|x11):.*\+extra' \
             '$SETSCONF'"

# grammar: multi-line accumulation, '+' includes, cycles, unknown sets
G16="$WORK/t16"; mkdir -p "$G16"
printf 'a: one,two\na: three\nb: +a,four\n' > "$G16/sets.conf"
check "a set declared on several lines accumulates" \
    test "$(python3 "$SETS" -f "$G16/sets.conf" a | tr '\n' ' ')" = "one three two "
check "'+set' includes are expanded" \
    test "$(python3 "$SETS" -f "$G16/sets.conf" b | tr '\n' ' ')" = "four one three two "
printf 'a: +b\nb: +a\n' > "$G16/cycle.conf"
python3 "$SETS" -f "$G16/cycle.conf" a >/dev/null 2>"$WORK/t16.cyc"
check "an include cycle is an error, not a hang" test $? -ne 0
check "the cycle is named in the message" grep -q 'include cycle' "$WORK/t16.cyc"
python3 "$SETS" -f "$G16/sets.conf" nosuchset >/dev/null 2>"$WORK/t16.uns"
check "an unknown set exits nonzero" test $? -ne 0
check "an unknown set says so" grep -q 'no such set' "$WORK/t16.uns"
printf 'a one two\n' > "$G16/bad.conf"
python3 "$SETS" -f "$G16/bad.conf" >/dev/null 2>&1
check "a line without ':' is a parse error" test $? -ne 0
printf '# only a comment\n\n' > "$G16/empty.conf"
check "comments and blank lines are ignored" \
    python3 "$SETS" -f "$G16/empty.conf"

# The miniroot resolves sets in 1991 pre-POSIX Bourne sh, not python, so the
# grammar's real claim is "two independent implementations agree".  This is
# that second implementation: sed + tr + while-read, no arrays, no
# functions-with-local, no $( ) -- and it must reproduce sets.py exactly.
cat > "$WORK/shsets.sh" <<'SHEOF'
# usage: sh shsets.sh <sets.conf> <setname>   -- prints members, one per line
conf=$1
pending=$2
seen=
out=
while [ -n "$pending" ]; do
    set -- $pending
    cur=$1
    shift
    pending="$*"
    case " $seen " in *" $cur "*) continue ;; esac
    seen="$seen $cur"
    members=`sed -n "s/^$cur:[ 	]*//p" "$conf" | tr ',' ' '`
    for m in $members; do
        case "$m" in
            +*) pending="$pending `echo $m | cut -c2-`" ;;
            *)  out="$out $m" ;;
        esac
    done
done
echo $out | tr ' ' '\n' | grep -v '^$' | sort -u
SHEOF
# the two layers concatenated are one sets.conf to the sh loop
cat "$SETSCONF" > "$WORK/sets.both"
[ -f "$PKGCONF/sets.conf" ] && cat "$PKGCONF/sets.conf" >> "$WORK/sets.both"
for s in minimal standard full developer x11 extra; do
    check "pre-POSIX sh filter loop agrees with sets.py on '$s'" \
        bash -c "diff <(sh '$WORK/shsets.sh' '$WORK/sets.both' $s) \
                      <(python3 '$SETS' $s)"
done

# the packages layer: adds to sets off the chain, never to the chain
printf 'a: one\nb: +a,two\nextra: three\n' > "$G16/base.conf"
printf 'extra: four,three\nnew: five\n' > "$G16/pkgs.conf"
check "the packages layer adds members to an off-chain set" \
    test "$(python3 "$SETS" -f "$G16/base.conf" extra | tr '\n' ' ')" = "three " -a \
         "$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import sets
print(" ".join(sets.resolve(sets.read_layered(sys.argv[2], sys.argv[3]), "extra")))' \
            "$HERE/.." "$G16/base.conf" "$G16/pkgs.conf")" = "four three"
check "-p names the packages layer on the command line" \
    test "$(python3 "$SETS" -p "$G16/pkgs.conf" new 2>/dev/null)" = "five"
printf 'b: six\n' > "$G16/chain.conf"
python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import sets
sets.read_layered(sys.argv[2], sys.argv[3])' "$HERE/.." "$G16/base.conf" \
    "$G16/chain.conf" >/dev/null 2>"$WORK/t16.chain"
check "the packages layer may not touch a chained set" test $? -ne 0
check "... and the refusal names the chain" \
    grep -q 'installer chain' "$WORK/t16.chain"
printf 'extra: +a\n' > "$G16/plus.conf"
python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import sets
sets.read_layered(sys.argv[2], sys.argv[3])' "$HERE/.." "$G16/base.conf" \
    "$G16/plus.conf" >/dev/null 2>"$WORK/t16.plus"
check "the packages layer may not use '+' includes" test $? -ne 0

# --------------------------------------------------------------- T17 ----
# s5-collision-scan.py -- the 14-character (s5) name-collision scanner.
#
# The fixtures below are synthetic datastreams whose pkgmaps are hand-written
# to contain, in one small set, every shape that decides the answer:
#
#   * the same aliasing pair in TWO directories (WORK/ and ZAPHOD/) -- the
#     shape the installer scan's basename-only key MERGED into one row;
#   * two DIFFERENT over-long basenames sharing a 14-character prefix but
#     living in different directories -- the shape that same key INVENTS a
#     collision for;
#   * an exactly-14 basename aliased by a longer one -- a real collision that
#     a key restricted to over-long names cannot see at all;
#   * a symlink (ftype s) colliding with a regular file, so the group is not
#     even type-homogeneous;
#   * a device node and a pipe (excluded from the truncation universe), an
#     `i` line (never an installed object) and a directory declared by BOTH
#     packages (de-duplicated to one object).
#
# Expected, by hand: 16 objects, 14 in the truncation universe, 9 basenames
# over 14 characters and 10 at 14 or over, 3 real collision groups -- and 2
# by the basename-only key, which is wrong in three separate ways at once.
echo "T17: s5-collision-scan.py (14-character name collisions)"
SCAN="$HERE/../s5-collision-scan.py"
S17="$WORK/t17"; mkdir -p "$S17"

mkpkg() { # mkpkg <staging-dir> <PKG> <pkgmap-file>
    _d="$1"; _p="$2"; _m="$3"
    mkdir -p "$_d/build/$_p"
    cat > "$_d/build/$_p/pkginfo" <<EOF
PKG=$_p
NAME=$_p s5 collision fixture
ARCH=m68k
VERSION=1.0
CATEGORY=application
EOF
    cp "$_m" "$_d/build/$_p/pkgmap"
    {   printf '# PaCkAgE DaTaStReAm\n%s 1 1\n# end of header\n' "$_p"
        head -c 512 /dev/zero
    } | head -c 512 > "$_d/build/hdr"
    ( cd "$_d/build" && printf '%s/pkginfo\n%s/pkgmap\n' "$_p" "$_p" \
        | cpio -o -H odc --quiet > arch1 )
    cat "$_d/build/hdr" "$_d/build/arch1" > "$_d/$_p.pkg"
    rm -rf "${_d:?}/build"
}

cat > "$WORK/t17-a.pkgmap" <<'EOF'
: 1 100
1 i pkginfo 200 12345 1234567890
1 d none /opt/coll 0755 root sys
1 d none /opt/coll/WORK 0755 root sys
1 d none /opt/coll/ZAPHOD 0755 root sys
1 f none /opt/coll/WORK/amixInitExtDMI.c 0644 root sys 100 1 1
1 f none /opt/coll/WORK/amixInitExtDMI.o 0644 root sys 100 1 1
1 s none /opt/coll/ZAPHOD/amixInitExtDMI.c=../mi/miinitext.c
1 f none /opt/coll/ZAPHOD/amixInitExtDMI.o 0644 root sys 100 1 1
1 f none /opt/coll/uniquelongname1.c 0644 root sys 100 1 1
1 c none /dev/collzero 47 0 0644 root sys
1 p none /opt/coll/fifo 0644 root sys
EOF
cat > "$WORK/t17-b.pkgmap" <<'EOF'
: 1 100
1 i pkginfo 200 12345 1234567890
1 d none /opt/coll 0755 root sys
1 d none /opt/other 0755 root sys
1 f none /opt/other/uniquelongname1.c 0644 root sys 100 1 1
1 f none /opt/coll/exactly14chars 0644 root sys 100 1 1
1 f none /opt/coll/exactly14charsPLUS 0644 root sys 100 1 1
1 f none /opt/coll/verylongfilename.a 0644 root sys 100 1 1
1 f none /opt/other/verylongfilename.b 0644 root sys 100 1 1
EOF
mkpkg "$S17" COLLA "$WORK/t17-a.pkgmap"
mkpkg "$S17" COLLB "$WORK/t17-b.pkgmap"

python3 "$SCAN" "$S17" >"$WORK/t17.out" 2>"$WORK/t17.err"
check "scan exits 0" test $? -eq 0

count() { # count <label prefix> -> the trailing number of that report line
    awk -v k="$1" 'index($0, k) == 1 { print $NF }' "$WORK/t17.out"
}
is() { # is <description> <label prefix> <expected>
    check "$1" test "$(count "$2")" = "$3"
}
is "object universe de-duplicates the shared directory (16)" \
    "object universe" 16
is "truncation universe excludes the device node and the pipe (14)" \
    "truncation universe" 14
is "basenames over 14 characters (9)" "basenames > 14" 9
is "basenames at 14 or over (10)" "basenames >= 14" 10
is "3 real collision groups, keyed per directory" \
    "collision groups (dir," 3
is "the basename-only key would say 2" \
    "collision groups, basename-only" 2

# WORK/ and ZAPHOD/ must be reported SEPARATELY -- this is the basename-only defect.
check "WORK and ZAPHOD are two distinct groups, not one" \
    test "$(grep -c 'amixInitExtDMI$' "$WORK/t17.out")" = 2
check "the ZAPHOD group is reported" \
    grep -q '/opt/coll/ZAPHOD/  ->  amixInitExtDMI' "$WORK/t17.out"
check "the symlink member is reported with ftype s" \
    grep -qE 'amixInitExtDMI\.c +s +COLLA' "$WORK/t17.out"
check "the exactly-14 basename collides with the longer one" \
    grep -q '/opt/coll/  ->  exactly14chars' "$WORK/t17.out"
check "same over-long name in two directories is NOT a collision" \
    bash -c "! grep -q 'uniquelongname' '$WORK/t17.out'"
check "two over-long names in DIFFERENT directories are NOT a collision" \
    bash -c "! grep -q 'verylongfilename' '$WORK/t17.out'"
check "the i (pkginfo) line is not an installed object" \
    bash -c "! grep -q ' pkginfo' '$WORK/t17.out'"
check "--fail-on-collision exits non-zero when a group exists" \
    bash -c "! python3 '$SCAN' --fail-on-collision '$S17' >/dev/null 2>&1"

# A clean set must scan clean and gate green.
S17C="$WORK/t17c"; mkdir -p "$S17C"
sed -i -e '/verylongfilename/d' -e '/exactly14charsPLUS/d' \
    "$WORK/t17-b.pkgmap"
mkpkg "$S17C" COLLB "$WORK/t17-b.pkgmap"
check "a set with no aliasing pair passes --fail-on-collision" \
    python3 "$SCAN" --fail-on-collision "$S17C"

# The pinned regression constants, against a local mirror of the published
# tree when one is present.  These are the numbers docs/s5-14char-collisions.md
# is written from; --check re-derives all seven from the .pkg files themselves.
# The published tree lives at http://pkg.amigaux.org/ since 2026-09-15, so this
# needs a local copy: set PUBLISHED to a mirror of it (e.g. the mirror the
# first publish was made from).  Unset, the check is skipped.
PUBLISHED="${PUBLISHED:-}"
if [ -n "$PUBLISHED" ] && [ -f "$PUBLISHED/catalog" ]; then
    check "pinned constants for the published 'full' set all match" \
        python3 "$SCAN" --check -s full -q "$PUBLISHED"
else
    echo "  skip- pinned constants (no published tree at '${PUBLISHED:-<PUBLISHED unset>}')"
fi

# --------------------------------------------------------------- T18 ----
# descs.conf -- catalog-level DESCRIPTION override.  Same contract as
# cats.conf one field over: the ninth column is rewritten WITHOUT
# re-minting, so the served bytes and every .pkg md5 the digest gates
# depend on must not move.
echo "T18: descs.conf description override"
S18="$WORK/t18"; mkdir -p "$S18"
cp "$FIX/TESTpkg.pkg" "$FIX/toy.pkg" "$S18/"
python3 "$GEN" "$S18" >/dev/null 2>&1
PRE_DESC="$(field "$S18/catalog" jutoy 9)"
PRE_MD5="$(md5sum "$S18/toy.pkg" | cut -d' ' -f1)"
PRE_LINE="$(grep '^jutoy|' "$S18/catalog")"
# a colon in the TEXT must survive: only the first colon separates
printf '# prose\njutoy: A toy: do NOT run it (see NOTES)\n' > "$S18/descs.conf"
python3 "$GEN" "$S18" >/dev/null 2>&1
check "descs.conf wins over the pkginfo description" \
    test "$(field "$S18/catalog" jutoy 9)" = "A toy: do NOT run it (see NOTES)"
check "the pkginfo description it replaced was different" \
    test "$PRE_DESC" != "A toy: do NOT run it (see NOTES)"
check "package absent from descs.conf keeps its pkginfo description" \
    test "$(field "$S18/catalog" testpkg 9)" = "Test Package"
check "the .pkg file itself is untouched (md5 unmoved)" \
    test "$(md5sum "$S18/toy.pkg" | cut -d' ' -f1)" = "$PRE_MD5"
check "only the description field moved on the entry line" \
    test "$(grep '^jutoy|' "$S18/catalog" | awk -F'|' '{$9="X"; print}')" = \
         "$(printf '%s' "$PRE_LINE" | awk -F'|' '{$9="X"; print}')"

# keyed by the catalog name post names.conf mapping, with pkginst fallback
S18B="$WORK/t18b"; mkdir -p "$S18B"
cp "$FIX/TESTpkg.pkg" "$FIX/toy.pkg" "$S18B/"
printf 'TESTpkg: amixtest\n' > "$S18B/names.conf"
printf 'amixtest: Mapped by catalog name\nJUTOY: Mapped by pkginst\n' \
    > "$S18B/descs.conf"
python3 "$GEN" "$S18B" >/dev/null 2>&1
check "descs.conf keyed by the mapped catalog name" \
    test "$(field "$S18B/catalog" amixtest 9)" = "Mapped by catalog name"
check "descs.conf pkginst key works as a fallback" \
    test "$(field "$S18B/catalog" jutoy 9)" = "Mapped by pkginst"

# a '|' would be the FIELD SEPARATOR.  clean_field() would silently rewrite
# it to '/', which quietly rewrites an operator's authored sentence -- so
# the line is refused per-package instead, exactly like a spacey category.
S18C="$WORK/t18c"; mkdir -p "$S18C"
cp "$FIX/TESTpkg.pkg" "$FIX/toy.pkg" "$S18C/"
printf 'jutoy: pipe | inside\n' > "$S18C/descs.conf"
python3 "$GEN" "$S18C" >/dev/null 2>"$WORK/t18c.err"
check "a description holding '|' is refused, not silently rewritten" \
    bash -c "! grep -q '^jutoy|' '$S18C/catalog'"
check "the refusal names descs.conf" \
    grep -q "descs.conf: description for jutoy contains" "$WORK/t18c.err"
check "the refusal never emitted the rewritten form" \
    bash -c "! grep -q 'pipe / inside' '$S18C/catalog'"
check "and no catalog is written without that package" test ! -e "$S18C/catalog"

# an EMPTY override is a truncated line, not an instruction to blank a
# description the pkginfo did supply
printf 'jutoy:\n' > "$S18C/descs.conf"
python3 "$GEN" "$S18C" >/dev/null 2>"$WORK/t18c2.err"
check "an empty description override is refused" \
    bash -c "! grep -q '^jutoy|' '$S18C/catalog'"
check "the empty-override refusal says how to fall back" \
    grep -q "descs.conf: empty description for jutoy" "$WORK/t18c2.err"

# Gate 8: a line apkg's fgets() buffer cannot read rejects the WHOLE
# catalog in the CLIENT, so the generator fails closed rather than writing
# one -- the Gate 7 posture, for the one free-text column.
S18D="$WORK/t18d"; mkdir -p "$S18D"
cp "$FIX/TESTpkg.pkg" "$FIX/toy.pkg" "$S18D/"
python3 "$GEN" "$S18D" >/dev/null 2>&1
check "baseline catalog written before the long-line case" \
    test -f "$S18D/catalog"
BASE_MD5="$(md5sum "$S18D/catalog" | cut -d' ' -f1)"
python3 -c "print('jutoy: ' + 'x' * 2100)" > "$S18D/descs.conf"
python3 "$GEN" "$S18D" >/dev/null 2>"$WORK/t18d.err"
check "an over-long entry line is FATAL (rc=2)" test $? -eq 2
check "the over-long line names Gate 8" \
    grep -q 'Gate 8: entry line too long' "$WORK/t18d.err"
check "the message points at the description as the cause" \
    grep -q 'shorten the description' "$WORK/t18d.err"
check "no catalog was written over the good one" \
    test "$(md5sum "$S18D/catalog" | cut -d' ' -f1)" = "$BASE_MD5"
# and the largest line that DOES fit is still written: the bound is a real
# edge, not a round-down
python3 - "$S18D" "$GEN" <<'PYEOF'
import subprocess, sys
staging, gen = sys.argv[1], sys.argv[2]
# no search needed: measure the line the generator writes for a 1-char
# description, then pad the description out to land exactly on the limit
open(staging + "/descs.conf", "w").write("jutoy: x\n")
subprocess.run(["python3", gen, staging], capture_output=True)
line = [l for l in open(staging + "/catalog") if l.startswith("jutoy|")][0]
fixed = len(line.rstrip("\n")) - 1          # everything but the 1-char desc
open(staging + "/descs.conf", "w").write("jutoy: " + "x" * (2046 - fixed) + "\n")
PYEOF
python3 "$GEN" "$S18D" >/dev/null 2>"$WORK/t18d2.err"
check "a line exactly at the 2046-byte limit is accepted" test $? -eq 0
check "that limit line really is 2046 bytes" \
    test "$(grep '^jutoy|' "$S18D/catalog" | wc -c)" = 2047

# the REPO's authored descriptions: well-formed, ours only, and readable
# by the client that has to parse them.
DESCS="$HERE/../descs.conf"
check "tools/repo/descs.conf exists" test -f "$DESCS"
grep -v '^[[:space:]]*#' "$DESCS" | grep ':' > "$WORK/descs.assign"
sed 's/:.*//; s/[[:space:]]//g' "$WORK/descs.assign" | sort \
    > "$WORK/descs.keys"
check "every descs.conf line is 'name: text'" \
    bash -c "test -z \"\$(grep -v '^[A-Za-z0-9][A-Za-z0-9+.-]*:' \
                          '$WORK/descs.assign')\""
check "no descs.conf description contains the field separator" \
    bash -c "! grep -q '|' '$WORK/descs.assign'"
# OURS ONLY.  descs.conf is staged on every mint (build-packages.sh copies
# it beside deps.conf), and that is only safe while it names packages WE
# mint: a key naming a stock package would move a published stock line the
# moment anyone re-generates the catalog.
check "descs.conf names only packages this repo mints" \
    bash -c "test -z \"\$(comm -23 '$WORK/descs.keys' \
        <(printf '%s\n' apkg apkgeng cdfs amixdemo demolib | sort))\""
check "the apkg entry carries the 0.1 upgrade warning" \
    grep -q "^apkg:.*do NOT run 'apkg upgrade apkg'" "$DESCS"
check "the apkg entry keeps the plain one-liner in front of it" \
    grep -q '^apkg: Remote package client: update/list/search/install over HTTP\.' \
        "$DESCS"
# drift guard: build-packages.sh must actually stage it, or the authored
# file is a file nobody reads
check "build-packages.sh stages descs.conf into the staging root" \
    grep -q 'cp "\$REPO/tools/repo/descs.conf" "\$STAGING/descs.conf"' \
        "$HERE/../build-packages.sh"
# and the real file must survive the real generator, on a real package
S18E="$WORK/t18e"; mkdir -p "$S18E"
cp "$FIX/toy.pkg" "$S18E/"
cp "$DESCS" "$S18E/descs.conf"
python3 "$GEN" "$S18E" >/dev/null 2>"$WORK/t18e.err"
check "the authored descs.conf parses without error" test $? -eq 0
check "it leaves an unlisted package alone" \
    test "$(field "$S18E/catalog" jutoy 9)" = "$PRE_DESC"

# --------------------------------------------------------------- T21 ----
# cats.conf is STAGED (consolidation review decision, 2026-09-26): the taxonomy goes live
# at the next publish.  Until then build-packages.sh deliberately left it out,
# so a catalog generated from its staging kept every stock line at the
# factory CATEGORY=system.  The checks run the REAL build-packages.sh into a
# scratch staging root (--demo: two tiny packages, host pkgmk/pkgtrans only),
# drop in stock-shaped packages beside them, and assert on the CATALOG that
# staging produces -- not on the conf file, whose own shape T15 already pins.
echo "T21: cats.conf is staged, and the staged catalog carries the taxonomy"
BP="$HERE/../build-packages.sh"
check "build-packages.sh stages cats.conf into the staging root" \
    grep -q 'cp "\$REPO/tools/repo/cats.conf" "\$STAGING/cats.conf"' "$BP"

# mkstock <dir> <PKG> <CATEGORY> <NAME>: a minimal GNU-cpio datastream with
# the factory pkginfo shape (independent producer, as in T6).
mkstock() {
    local d="$1" p="$2" c="$3" n="$4" b="$1/build.$2"
    mkdir -p "$b/$p"
    printf 'PKG=%s\nNAME=%s\nARCH=Amiga\nVERSION=2.1\nCATEGORY=%s\nCLASSES=none\n' \
        "$p" "$n" "$c" > "$b/$p/pkginfo"
    printf ': 1 1\n1 i pkginfo 90 1234 1234567890\n' > "$b/$p/pkgmap"
    { printf '# PaCkAgE DaTaStReAm\n%s 1 1\n# end of header\n' "$p"
      head -c 512 /dev/zero; } | head -c 512 > "$b/hdr"
    ( cd "$b" && printf '%s/pkginfo\n%s/pkgmap\n' "$p" "$p" \
        | cpio -o -H odc --quiet > arch1 )
    cat "$b/hdr" "$b/arch1" > "$d/$p-2.1.pkg"
    rm -rf "${b:?}"
}

S21="$WORK/t21"
if [ -x "$HERE/../../../heirloom/build-host/bin/pkgmk" ]; then
    bash "$BP" --demo "$S21" >"$WORK/t21.build" 2>&1
    check "build-packages.sh --demo mints into a scratch staging root" \
        test $? -eq 0
    check "the staged cats.conf is the authored file, byte for byte" \
        cmp -s "$HERE/../cats.conf" "$S21/cats.conf"
    mkdir -p "$S21/stock"
    mkstock "$S21/stock" net      system "Networking commands and daemons"
    mkstock "$S21/stock" Xcore    system "X Window System essential components"
    mkstock "$S21/stock" gnusrc2  system "Other GNU source code, part 2"
    mkstock "$S21/stock" core     system "Amiga Unix essential components"
    python3 "$GEN" "$S21" >/dev/null 2>"$WORK/t21.err"
    check "the staged catalog generates cleanly" test $? -eq 0
    check "no cats.conf refusal on the staged catalog" \
        bash -c "! grep -q 'SKIP' '$WORK/t21.err'"
    check "stock net (factory CATEGORY=system) is cataloged as network" \
        test "$(field "$S21/catalog" net 8)" = network
    check "stock Xcore is cataloged as x11 (key = lowercased catalog name)" \
        test "$(field "$S21/catalog" xcore 8)" = x11
    check "stock gnusrc2 is cataloged as source" \
        test "$(field "$S21/catalog" gnusrc2 8)" = source
    check "stock core stays system (the base OS is system on purpose)" \
        test "$(field "$S21/catalog" core 8)" = system
    check "the demo fixtures keep their pkginfo CATEGORY=test" \
        test "$(field "$S21/catalog" demolib 8)" = test
    # ★ NON-VACUOUS: the same staging WITHOUT the staged file must fall back
    # to the factory category -- otherwise every check above could pass with
    # cats.conf doing nothing (e.g. a fixture that already said network).
    mv "${S21:?}/cats.conf" "${WORK:?}/t21.cats"
    python3 "$GEN" "$S21" >/dev/null 2>&1
    check "without the staged cats.conf, stock net falls back to system" \
        test "$(field "$S21/catalog" net 8)" = system
    mv "${WORK:?}/t21.cats" "${S21:?}/cats.conf"
else
    echo "  skip- staged-catalog checks (host pkgmk missing: heirloom/build-host.sh)"
fi

# --------------------------------------------------------------- T22 ----
echo "T22: scan060.py (68060-unimplemented integer instructions)"
SCAN060="$HERE/../scan060.py"
if command -v m68k-linux-gnu-objdump >/dev/null 2>&1 &&
   command -v m68k-linux-gnu-as >/dev/null 2>&1; then
    check "self-test fires on the installf trap encoding and not on the 32-bit forms" \
        python3 "$SCAN060" --self-test
    S22="$WORK/t22"; mkdir -p "$S22"
    # the exact faulting instruction from installf HASH(), 2026-10-05
    printf '\t.text\nf:\t.short 0x4c6e,0x1c02,0x0010\n\trts\n' > "$S22/hit.s"
    printf '\t.text\nf:\tdivsll %%fp@(16),%%d2:%%d1\n\tmulsl #10,%%d0\n\trts\n' > "$S22/ok.s"
    # a gcc switch table whose entries decode as movep when read as code
    printf '\t.text\nf:\tjmp %%pc@(2,%%d0:w)\n\t.short 6,0x010a,0x0108\n\tnop\n\trts\n' > "$S22/tab.s"
    for s in hit ok tab; do m68k-linux-gnu-as -m68020 -o "$S22/$s.o" "$S22/$s.s"; done
    python3 "$SCAN060" "$S22/hit.o" >"$WORK/t22.hit" 2>&1
    check "64-bit DIVS.L (4c6e 1c02) is a hit, rc 2" test $? -eq 2
    check "  ... and is named as a 64-bit dividend" grep -q '64-bit dividend' "$WORK/t22.hit"
    python3 "$SCAN060" "$S22/ok.o" >/dev/null 2>&1
    check "32-bit remainder divide and 32-bit multiply are clean, rc 0" test $? -eq 0
    python3 "$SCAN060" "$S22/tab.o" >"$WORK/t22.tab" 2>&1
    check "a switch table that decodes as movep is skipped, rc 0" test $? -eq 0
    check "  ... and the skip is reported" grep -q '1 switch tables skipped' "$WORK/t22.tab"
    # a sized data object in .text (values-Xa.o's _lib_version) in a program
    # stripped to that one symbol: objdump -d would print the rest of .text
    # as its hex dump.  Its bytes are the trap encoding; dhit has the real
    # trap in the code after it.
    for v in hit ok; do
        { printf '\t.text\n\t.globl _start\n_start:\tnop\n\trts\n\t.type d,@object\n\t.size d,8\n'
          printf 'd:\t.short 0x4c6e,0x1c02,0x0010,0x4e71\n'
          [ $v = hit ] && printf '\t.short 0x4c6e,0x1c02,0x0010\n'
          printf '\tmulsl #10,%%d0\n\trts\n'; } > "$S22/d$v.s"
        m68k-linux-gnu-as -m68020 -o "$S22/d$v.o" "$S22/d$v.s" &&
            m68k-linux-gnu-ld -e _start -o "$S22/d$v" "$S22/d$v.o" &&
            m68k-linux-gnu-strip --keep-symbol=d "$S22/d$v"
    done
    python3 "$SCAN060" "$S22/dok" >"$WORK/t22.dok" 2>&1
    check "a data object in .text whose bytes are the trap is skipped, rc 0" test $? -eq 0
    check "  ... and reported as a data object" grep -q '1 data objects' "$WORK/t22.dok"
    python3 "$SCAN060" "$S22/dhit" >"$WORK/t22.dhit" 2>&1
    check "the code after a data object is still decoded: its trap is a hit, rc 2" test $? -eq 2
    check "  ... the one hit is the instruction after it, not the object" \
        bash -c "grep -q '<d+0x8> divsl' '$WORK/t22.dhit' && grep -q 'HITS 1 ' '$WORK/t22.dhit'"
    # an unstripped shared library: .text sits at a low VMA, and .debug_*
    # (non-alloc, VMA 0) overlaps its address range with trap-encoding
    # bytes.  An address range alone selects that section too; -j does not.
    for v in clean hit; do
        { printf '\t.text\n\t.globl f\nf:\t'
          [ $v = hit ] && printf '.short 0x4c6e,0x1c02,0x0010\n\t'
          printf 'mulsl #10,%%d0\n\trts\n\t.section .debug_loclists,"",@progbits\n'
          printf '\t.rept 400\n\t.short 0x4c6e,0x1c02,0x0010,0x4e71\n\t.endr\n'; } > "$S22/so$v.s"
        m68k-linux-gnu-as -m68020 -o "$S22/so$v.o" "$S22/so$v.s" &&
            m68k-linux-gnu-ld -shared -o "$S22/libso$v.so" "$S22/so$v.o"
    done
    TX=$(m68k-linux-gnu-objdump -h "$S22/libsoclean.so" | awk '$2 == ".text" {print $4, $3}')
    TLO=$((0x${TX% *})); THI=$((TLO + 0x${TX#* }))
    m68k-linux-gnu-objdump -D -m m68k:68020 --start-address=$TLO --stop-address=$THI \
        "$S22/libsoclean.so" > "$WORK/t22.noj" 2>&1
    check "control: without -j, .text's address range decodes .debug_loclists as code" \
        bash -c "grep -q '<.debug_loclists' '$WORK/t22.noj' && grep -q divsl '$WORK/t22.noj'"
    python3 "$SCAN060" "$S22/libsoclean.so" >"$WORK/t22.so" 2>&1
    check "an unstripped shared library whose .debug_* overlaps .text is clean, rc 0" test $? -eq 0
    python3 "$SCAN060" "$S22/libsohit.so" >"$WORK/t22.sohit" 2>&1
    check "  ... and a trap in its .text is still one hit, in .text, rc 2" \
        bash -c "test $? -eq 2 && grep -q 'HITS 1 ' '$WORK/t22.sohit' && grep -q '<f>' '$WORK/t22.sohit' && ! grep -q debug '$WORK/t22.sohit'"
    # a section BFD names "": the k30 kernel's .shstrtab starts with ".text"
    # (no leading NUL) and its code section's name offset is 0, so objdump
    # prints "Disassembly of section :" and `-j .text` matches nothing
    cat > "$S22/shname0.py" <<'EOF'
import struct, sys
d = bytearray(open(sys.argv[1], "rb").read())
shoff = struct.unpack(">I", d[32:36])[0]
ent, num, stx = struct.unpack(">HHH", d[46:52])
hd = lambda i: list(struct.unpack(">IIIIII", d[shoff + i * ent:shoff + i * ent + 24]))
st = hd(stx)
old = bytes(d[st[4]:st[4] + st[5]])
new = b".text\0.shstrtab\0"
d[st[4]:st[4] + st[5]] = new + b"\0" * (len(old) - len(new))
for i in range(num):
    h = hd(i)
    h[0] = {b"": 0, b".text": 0, b".shstrtab": 6}[old[h[0]:old.index(b"\0", h[0])]]
    d[shoff + i * ent:shoff + i * ent + 24] = struct.pack(">IIIIII", *h)
open(sys.argv[2], "wb").write(d)
EOF
    for v in clean hit; do
        { printf '\t.text\n\t.globl _start\n_start:\t'
          [ $v = hit ] && printf '.short 0x4c6e,0x1c02,0x0010\n\t'
          printf 'mulsl #10,%%d0\n\trts\n'; } > "$S22/n$v.s"
        m68k-linux-gnu-as -m68020 -o "$S22/n$v.o" "$S22/n$v.s" &&
            m68k-linux-gnu-ld -e _start -o "$S22/n$v" "$S22/n$v.o" &&
            m68k-linux-gnu-strip "$S22/n$v" &&
            python3 "$S22/shname0.py" "$S22/n$v" "$S22/n0$v"
    done
    check "fixture: objdump names the code section \"\"" \
        bash -c "m68k-linux-gnu-objdump -h '$S22/n0clean' | grep -Eq '^ +0 +[0-9a-f]{8} '"
    python3 "$SCAN060" "$S22/n0clean" >"$WORK/t22.n0" 2>&1
    check "a code section BFD names \"\" is decoded, not refused: clean, rc 0" test $? -eq 0
    python3 "$SCAN060" "$S22/n0hit" >"$WORK/t22.n0hit" 2>&1
    check "  ... and its trap is one hit, rc 2" \
        bash -c "test $? -eq 2 && grep -q 'HITS 1 ' '$WORK/t22.n0hit'"
    mkdir -p "$S22/tree/sub"; cp "$S22/hit.o" "$S22/tree/sub/"
    python3 "$SCAN060" "$S22/tree" >/dev/null 2>&1
    check "a directory walk finds the hit too, rc 2" test $? -eq 2
    : > "$S22/empty"
    python3 "$SCAN060" "$S22/empty" >/dev/null 2>&1
    check "inspecting nothing is not a pass, rc 2" test $? -eq 2
    # AMIX_PKGTRANS names the pkgtrans that unpacks a datastream (as in
    # build/pkg/layout.sh); unset, the tree's heirloom/build-host one
    printf '#!/bin/sh\necho "$@" >> %s\n' "$S22/pt.log" > "$S22/pkgtrans-shim"
    chmod +x "$S22/pkgtrans-shim"
    AMIX_PKGTRANS="$S22/pkgtrans-shim" python3 "$SCAN060" "$FIX/TESTpkg.pkg" >"$WORK/t22.env" 2>&1
    check "AMIX_PKGTRANS is the pkgtrans a datastream goes through" \
        grep -q "^-o $FIX/TESTpkg.pkg .* TESTpkg\$" "$S22/pt.log"
    check "  ... (the shim unpacks nothing, and that is reported)" \
        grep -q 'pkgtrans unpacked nothing' "$WORK/t22.env"
    AMIX_PKGTRANS="$S22/no-such-pkgtrans" python3 "$SCAN060" "$FIX/TESTpkg.pkg" >"$WORK/t22.bad" 2>&1
    check "an AMIX_PKGTRANS that is not there: rc 1, named" \
        bash -c "test $? -eq 1 && grep -q 'AMIX_PKGTRANS=$S22/no-such-pkgtrans is not an executable' '$WORK/t22.bad'"
    if [ -x "$HERE/../../../heirloom/build-host/bin/pkgtrans" ]; then
        rm -f "${S22:?}/pt.log"
        AMIX_PKGTRANS= python3 "$SCAN060" "$FIX/TESTpkg.pkg" >"$WORK/t22.def" 2>&1
        check "unset: the tree's pkgtrans unpacks it (no ELF in it: rc 2)" \
            bash -c "test $? -eq 2 && grep -q 'NOTHING INSPECTED' '$WORK/t22.def' && test ! -e '$S22/pt.log'"
    fi
else
    echo "  skip- scan060 checks (no m68k-linux-gnu-objdump/as on PATH)"
fi

# --------------------------------------------------------------- T23 ----
# /etc/apkg.conf survives an install or upgrade of APKG (2026-10-06), and a
# plain pkgchk agrees with what the class action script left (APKGENG 1.12.3:
# pkginstall records the on-disk size/cksum/mtime for an e/v object a class
# action script installed).  The REAL build-packages.sh --apkg mints into a
# scratch root; the host heirloom pkgadd/pkgchk install it with -R under
# fakeroot.  The host pkgchk's stat() is not faked, so each root's
# /etc/passwd and /etc/group name root and sys as the invoking user: pkgadd
# then owns the objects as that user and a PLAIN pkgchk (attributes and
# contents) can run unprivileged.  One fakeroot state per root: a state
# shared across roots can hold a stale entry for a reused inode and report a
# regular file as a directory.  The host engine keeps its DB under
# <root>/<repo>/heirloom/build-host/var/sadm (VSADMDIR is relocated under
# -R), which is why the DB is found, not named.
echo "T23: /etc/apkg.conf and /var/apkg/admin are conffiles (class conffile)"
HB="$HERE/../../../heirloom/build-host/bin"
A22="$HERE/../../../build/repo-staging-apkg022/base/APKG-0.2.2.pkg"
if [ -x "$HB/pkgmk" ] && command -v fakeroot >/dev/null 2>&1 &&
   [ -f "$HERE/../../../src/apkg/apkg.amix" ] &&
   [ -f "$HERE/../../../src/contents-fsck/contents-fsck.amix" ]; then
    S23="$WORK/t23"; mkdir -p "$S23"
    bash "$BP" --apkg "$S23/stg" >"$WORK/t23.build" 2>&1
    check "build-packages.sh --apkg mints into a scratch staging root" test $? -eq 0
    P23="$(ls "$S23"/stg/base/APKG-*.pkg 2>/dev/null | head -1)"
    printf 'mail=\ninstance=overwrite\npartial=nocheck\nrunlevel=nocheck\nidepend=nocheck\nrdepend=nocheck\nspace=nocheck\nsetuid=nocheck\nconflict=nocheck\naction=nocheck\nbasedir=default\n' \
        > "$S23/admin"
    fr() { local fs="$S23/fakeroot.$CUR"; touch "$fs"; fakeroot -i "$fs" -s "$fs" "$@"; }
    newroot() { CUR="$(basename "$1")"; rm -rf "${1:?}"
        mkdir -p "$1/usr/bin" "$1/etc" "$1/var/sadm/install"
        printf 'root:x:%s:%s::/:/bin/sh\n' "$(id -u)" "$(id -g)" > "$1/etc/passwd"
        printf 'root::%s:\nsys::%s:\n' "$(id -g)" "$(id -g)" > "$1/etc/group"; }
    add() { fr "$HB/pkgadd" -R "$1" -n -a "$S23/admin" -d "$2" APKG >>"$WORK/t23.add" 2>&1; }
    # plain pkgchk: attributes, and contents of every f/e/v object
    chk() { fr "$HB/pkgchk" -R "$1" APKG >"$WORK/t23.chk" 2>&1; }
    # the SVR4 post-install check: -n skips editable (e) and volatile files
    chkn() { fr "$HB/pkgchk" -R "$1" -n APKG >"$WORK/t23.chkn" 2>&1; }
    # a plain pkgchk flags the conf and NOTHING else
    onlyconf() { chk "$1"; test $? -ne 0 &&
        test "$(grep -c '^ERROR' "$WORK/t23.chk")" = 1 &&
        grep -q "^ERROR: $1/etc/apkg.conf\$" "$WORK/t23.chk"; }
    mode644() { test "$(stat -c %a "$1")" = 644; }
    cdb() { find "$1" -path '*/var/sadm/install/contents' -newer "$S23/admin" | head -1; }
    # the DB record carries the bytes on disk: size and sum(1) checksum
    ondisk() { grep -q "^/etc/apkg.conf e conffile 0644 root sys $(stat -c %s "$1/etc/apkg.conf") $(sum -s "$1/etc/apkg.conf" | cut -d' ' -f1) " "$(cdb "$1")"; }
    EDIT='repo=http://example.invalid/edited-by-hand'

    pend() { cat "$1/var/sadm/conffiles/PENDING" 2>/dev/null; }
    check "the minted pkgmap delivers /etc/apkg.conf as e conffile" \
        grep -aq '^1 e conffile /etc/apkg.conf 0644 root sys' "$P23"
    check "  ... and /var/apkg/admin as e conffile" \
        grep -aq '^1 e conffile /var/apkg/admin 0644 root sys' "$P23"
    check "  ... with i.conffile and r.conffile in install/" \
        bash -c "grep -aq '^1 i i.conffile ' '$P23' && grep -aq '^1 i r.conffile ' '$P23'"
    check "  ... no i.apkgconf any more" bash -c "! grep -aq '^1 i i.apkgconf ' '$P23'"
    check "  ... and pkginfo CLASSES names the class" \
        grep -aq '^CLASSES=none conffile$' "$P23"

    # 1. fresh install: the default lands, and equals the reference copy
    R1="$S23/r1"; newroot "$R1"
    add "$R1" "$P23"
    check "fresh install: pkgadd rc 0" test $? -eq 0
    check "fresh install: /etc/apkg.conf is the shipped default" \
        cmp -s "$R1/etc/apkg.conf" "$R1/usr/apkg/lib/apkg.conf"
    check "fresh install: the default names the 1.1 tree" \
        grep -qx 'repo=http://pkg.amigaux.org/1.1' "$R1/usr/apkg/lib/apkg.conf"
    chk "$R1"; check "fresh install: plain pkgchk APKG clean" test $? -eq 0
    check "fresh install: conf is mode 0644" mode644 "$R1/etc/apkg.conf"

    # 2. edit, then re-add over the installed instance: the edit stays and
    #    the DB follows it
    printf '%s\n' "$EDIT" > "$R1/etc/apkg.conf"
    chkn "$R1"; check "an edit after install: pkgchk -n APKG clean" test $? -eq 0
    check "  ... a plain pkgchk flags the edited conf and nothing else" onlyconf "$R1"
    add "$R1" "$P23"
    check "re-add over an edited conf: pkgadd rc 0" test $? -eq 0
    check "re-add over an edited conf: the edit is kept" \
        test "$(cat "$R1/etc/apkg.conf")" = "$EDIT"
    # the same version again: the default did not change, so nothing pends
    check "  ... silently: the default did not change, no .new, nothing pending" \
        bash -c "test ! -e '$R1/etc/apkg.conf.new' && test -z \"\$(cat '$R1/var/sadm/conffiles/PENDING' 2>/dev/null)\""
    chk "$R1"; check "re-add over an edited conf: plain pkgchk APKG clean" test $? -eq 0
    chkn "$R1"; check "re-add over an edited conf: pkgchk -n APKG clean" test $? -eq 0
    check "re-add over an edited conf: conf is mode 0644" mode644 "$R1/etc/apkg.conf"
    check "  ... the contents DB records the kept file's size and cksum" ondisk "$R1"

    # 2b. an edited admin file survives the re-add (it was `e none`
    #     and reset by every `apkg upgrade apkg`)
    printf 'mail=\ninstance=overwrite\n' > "$R1/var/apkg/admin"
    add "$R1" "$P23"
    check "re-add over an edited admin file: pkgadd rc 0" test $? -eq 0
    check "re-add over an edited admin file: the edit is kept" \
        test "$(head -2 "$R1/var/apkg/admin" | tr '\n' ' ')" = "mail= instance=overwrite "
    check "  ... silently, nothing pending" \
        bash -c "test ! -e '$R1/var/apkg/admin.new' && test -z \"\$(cat '$R1/var/sadm/conffiles/PENDING' 2>/dev/null)\""
    chk "$R1"; check "  ... plain pkgchk APKG clean" test $? -eq 0
    # pkgrm keeps both edits and their baselines, drops the .new files
    # (-E: APKG is essential, and the engine keeps it without -E, T42)
    fr "$HB/pkgrm" -R "$R1" -n -E -a "$S23/admin" APKG >"$WORK/t23.rm" 2>&1
    check "pkgrm APKG with both files edited: rc 0" test $? -eq 0
    check "  ... both edited files are kept" \
        bash -c "test \"\$(cat '$R1/etc/apkg.conf')\" = '$EDIT' && test -f '$R1/var/apkg/admin'"
    check "  ... no .new files, PENDING is empty" \
        bash -c "test ! -e '$R1/etc/apkg.conf.new' && test ! -e '$R1/var/apkg/admin.new' && test -z \"\$(cat '$R1/var/sadm/conffiles/PENDING')\""
    check "  ... their baselines stay" \
        test -f "$R1/var/sadm/conffiles/APKG/etc/apkg.conf"
    add "$R1" "$P23"
    check "re-install after pkgrm: rc 0, the edit still kept" \
        test "$(cat "$R1/etc/apkg.conf")" = "$EDIT"

    # 3. a conf written BEFORE the first install (installer shape) is kept
    R2="$S23/r2"; newroot "$R2"
    fr sh -c "umask 022; printf '# installer\nrepo=http://pkg.amigaux.org/1.1\ncachedir=/var/apkg/cache\nadmin=/var/apkg/admin\n' > '$R2/etc/apkg.conf'"
    cp "$R2/etc/apkg.conf" "$S23/pre.conf"
    add "$R2" "$P23"
    check "pre-written conf: pkgadd rc 0" test $? -eq 0
    check "pre-written conf: kept byte for byte" cmp -s "$R2/etc/apkg.conf" "$S23/pre.conf"
    check "  ... the default is beside it as apkg.conf.new, PENDING names it" \
        bash -c "test -f '$R2/etc/apkg.conf.new' && grep -q '^APKG /etc/apkg.conf\$' '$R2/var/sadm/conffiles/PENDING'"
    chk "$R2"; check "pre-written conf: plain pkgchk APKG clean" test $? -eq 0
    chkn "$R2"; check "pre-written conf: pkgchk -n APKG clean" test $? -eq 0
    check "  ... the contents DB records the kept file's size and cksum" ondisk "$R2"
    # non-vacuous: a corrupted plain `f` object is still reported
    printf 'X' >> "$R2/usr/apkg/man/man1/apkg.1"
    chk "$R2"; check "a corrupted f object: plain pkgchk fails" test $? -ne 0
    check "  ... and names that file and nothing else" \
        bash -c "test \"\$(grep -c '^ERROR' '$WORK/t23.chk')\" = 1 && grep -q '^ERROR: $R2/usr/apkg/man/man1/apkg.1\$' '$WORK/t23.chk'"

    # 4. the published 0.2.2 (`e none`) -> this mint, when the artefact is here
    if [ -f "$A22" ]; then
        # an UNEDITED 0.2.2 conf upgrades with a clean plain pkgchk: the
        # default's bytes did not move (only its class did)
        R4="$S23/r4"; newroot "$R4"
        add "$R4" "$A22"; add "$R4" "$P23"
        check "unedited 0.2.2 -> this mint: the conf is the new default" \
            cmp -s "$R4/etc/apkg.conf" "$R4/usr/apkg/lib/apkg.conf"
        chk "$R4"; check "unedited 0.2.2 -> this mint: plain pkgchk APKG clean" test $? -eq 0
        R3="$S23/r3"; newroot "$R3"
        add "$R3" "$A22"
        printf '%s\n' "$EDIT" > "$R3/etc/apkg.conf"
        # non-vacuous: 0.2.2 over itself LOSES the edit -- the defect
        add "$R3" "$A22"
        check "0.2.2 over an edited conf resets it (the defect this fixes)" \
            bash -c "! grep -q 'edited-by-hand' '$R3/etc/apkg.conf'"
        printf '%s\n' "$EDIT" > "$R3/etc/apkg.conf"
        add "$R3" "$P23"
        check "0.2.2 -> this mint: pkgadd rc 0" test $? -eq 0
        check "0.2.2 -> this mint: the edit is kept" \
            test "$(cat "$R3/etc/apkg.conf")" = "$EDIT"
        chk "$R3"; check "0.2.2 -> this mint: plain pkgchk APKG clean" test $? -eq 0
        chkn "$R3"; check "0.2.2 -> this mint: pkgchk -n APKG clean" test $? -eq 0
        check "0.2.2 -> this mint: conf is mode 0644" mode644 "$R3/etc/apkg.conf"
        check "  ... the contents DB records the kept file's size and cksum" ondisk "$R3"
    else
        echo "  skip- 0.2.2 upgrade checks (build/repo-staging-apkg022 not here)"
    fi
else
    echo "  skip- apkg.conf class checks (host pkgmk, fakeroot or the .amix binaries missing)"
fi

# --------------------------------------------------------------- T24 ----
# installf refuses a pathname with white space (APKGENG 1.12.3): contents(4)
# has no quoting, so such a record is unreadable to every stock tool (the
# factory ".../MacFS/TrueType Fonts" line).  Before 1.12.3 installf wrote it
# and its own `installf -f` then failed on the DB.  Reuses T23's root r1.
echo "T24: installf refuses a pathname with white space"
if [ -n "${R1:-}" ] && [ -d "$R1/usr/apkg" ]; then
    mkdir -p "$R1/opt"; echo hi > "$R1/opt/a b"; echo hi > "$R1/opt/ab"
    CUR=r1
    fr "$HB/installf" -R "$R1" APKG "/opt/a b" f 0644 root sys >"$WORK/t24.out" 2>&1
    check "installf of a spaced pathname fails" test $? -ne 0
    check "  ... with the white-space message" grep -q 'contains white space' "$WORK/t24.out"
    fr "$HB/installf" -R "$R1" APKG /opt/ab f 0644 root sys >>"$WORK/t24.out" 2>&1
    check "installf of a plain pathname still works" test $? -eq 0
    fr "$HB/installf" -R "$R1" -f APKG >>"$WORK/t24.out" 2>&1
    check "  ... and installf -f completes" test $? -eq 0
    check "the DB carries no record with a space in its pathname" \
        bash -c "! grep -q '^/opt/a b ' '$(cdb "$R1")'"
    chk "$R1"; check "plain pkgchk APKG clean after installf" test $? -eq 0
else
    echo "  skip- installf white-space checks (T23 did not run)"
fi

# T25: the kernel-space block (kernel/dlm C2-2 v2, C2-3).  A kernel package
# never becomes an ordinary entry; its #kpkg line takes line=, kabi= and pin=
# from the package's OWN sidecar /stand/<line>/kabi, byte for byte, because
# kbootset gate 2 compares apkg's record (the catalog's values) with that
# sidecar.  The sidecar below has the shape of kernel/dlm tests/host/kbuild.sh.
echo "T25: kernel-space block from the package's own sidecar"
MKDS="$HERE/../../../src/apkg/tests/mkds.py"
S25="$WORK/t25"; mkdir -p "$S25/src/stand/k46" "$S25/stg/kernel"
head -c 70000 /dev/urandom > "$S25/src/stand/k46/unix"
sidecar25() {   # sidecar25 <out> [line] [sha256] [pin-line]
    cat > "$1" <<EOF
kabi=static
family=KD060-A
line=${2:-k46}
${4-pin=$KITPIN}
build=68060-260928-52
size=$(wc -c < "$S25/src/stand/k46/unix" | tr -d ' ')
sha256=${3:-$(sha256sum "$S25/src/stand/k46/unix" | cut -c1-64)}
loader-min=1
root=zorro:0202:54,zorro:144b:01
rootfs=ufs
EOF
}
sidecar25 "$S25/src/stand/k46/kabi"
HB="$HERE/../../../heirloom/build-host/bin"
K25="$S25/stg/kernel/KERNKD60-1.1.0.pkg"
if [ -x "$HB/pkgmk" ] && [ -x "$HB/pkgtrans" ]; then
    # a real datastream, minted by the host heirloom engine
    mkdir -p "$S25/spool"
    printf 'PKG=KERNKD60\nNAME=KD060-A kernel\nVERSION=1.1.0\nARCH=m68k\nCATEGORY=system\nCLASSES=none\nBASEDIR=/\n' > "$S25/pkginfo"
    printf 'i pkginfo=%s\nd none /stand/k46 0755 root sys\nf none /stand/k46/unix=%s 0644 root sys\nf none /stand/k46/kabi=%s 0644 root sys\n' \
        "$S25/pkginfo" "$S25/src/stand/k46/unix" "$S25/src/stand/k46/kabi" > "$S25/prototype"
    ( cd "$S25" && "$HB/pkgmk" -o -d "$S25/spool" -f prototype && \
      "$HB/pkgtrans" -s "$S25/spool" "$K25" KERNKD60 ) >"$WORK/t25.mk" 2>&1
    check "a real kernel datastream minted by the host pkgmk/pkgtrans" test -s "$K25"
else
    printf 'DIR /stand\nDIR /stand/k46\nCOPY /stand/k46/unix %s\nCOPY /stand/k46/kabi %s\n' \
        "$S25/src/stand/k46/unix" "$S25/src/stand/k46/kabi" | python3 "$MKDS" "$K25" KERNKD60 1.1.0
    echo "  skip- host pkgmk absent: the kernel datastream comes from mkds.py"
fi
# the loader package (C2-3 v2 section 3): boot1, boot2, and ldrinfo with one
# key=value per line; its entry takes line=any and loader= from ldrinfo
mkdir -p "$S25/src/stand/loader"
head -c 1024 /dev/urandom > "$S25/src/stand/loader/boot1"
head -c 30000 /dev/urandom > "$S25/src/stand/loader/boot2"
ldrinfo25() {   # ldrinfo25 <out> [line] [boot2-sha256] [version-line]
    cat > "$1" <<EOF
${4-version=3}
line=${2:-any}
boot1-sha256=$(sha256sum "$S25/src/stand/loader/boot1" | cut -c1-64)
boot2-size=$(wc -c < "$S25/src/stand/loader/boot2" | tr -d ' ')
boot2-sha256=${3:-$(sha256sum "$S25/src/stand/loader/boot2" | cut -c1-64)}
EOF
}
ldrinfo25 "$S25/src/stand/loader/ldrinfo"
L25="$S25/stg/kernel/LOADER-3.pkg"
if [ -x "$HB/pkgmk" ] && [ -x "$HB/pkgtrans" ]; then
    mkdir -p "$S25/lspool"
    printf 'PKG=LOADER\nNAME=amix-dlm boot loader\nVERSION=3\nARCH=m68k\nCATEGORY=system\nCLASSES=none\nBASEDIR=/\n' > "$S25/lpkginfo"
    printf 'i pkginfo=%s\nd none /stand/loader 0755 root sys\nf none /stand/loader/boot1=%s 0644 root sys\nf none /stand/loader/boot2=%s 0644 root sys\nf none /stand/loader/ldrinfo=%s 0644 root sys\n' \
        "$S25/lpkginfo" "$S25/src/stand/loader/boot1" "$S25/src/stand/loader/boot2" "$S25/src/stand/loader/ldrinfo" > "$S25/lprototype"
    ( cd "$S25" && "$HB/pkgmk" -o -d "$S25/lspool" -f lprototype && \
      "$HB/pkgtrans" -s "$S25/lspool" "$L25" LOADER ) >"$WORK/t25.lmk" 2>&1
    check "a real loader datastream (boot1, boot2, ldrinfo) minted by pkgmk/pkgtrans" test -s "$L25"
else
    printf 'DIR /stand\nDIR /stand/loader\nCOPY /stand/loader/boot1 %s\nCOPY /stand/loader/boot2 %s\nCOPY /stand/loader/ldrinfo %s\n' \
        "$S25/src/stand/loader/boot1" "$S25/src/stand/loader/boot2" "$S25/src/stand/loader/ldrinfo" \
        | python3 "$MKDS" "$L25" LOADER 3
fi
# the kbootset package is userland (C2-3 v2 section 4): an ordinary entry
printf 'DIR /sbin\nFILE /sbin/kbootset static-binary\n' | python3 "$MKDS" "$S25/stg/KBOOTSET-1.0.pkg" KBOOTSET 1.0
cp "$FIX/TESTpkg.pkg" "$S25/stg/"
printf 'KERNKD60: kernel-kd060a\nLOADER: loader\n' > "$S25/stg/names.conf"
mkdir -p "$S25/plain"; cp "$FIX/TESTpkg.pkg" "$S25/stg/KBOOTSET-1.0.pkg" "$S25/stg/names.conf" "$S25/plain/"
python3 "$GEN" "$S25/plain" >/dev/null 2>&1
python3 "$GEN" "$S25/stg" >"$WORK/t25.out" 2>"$WORK/t25.err"
check "gen-catalog takes a staging root with a kernel package (rc 0)" test $? -eq 0
KL="#kpkg kernel-kd060a 1.1.0 role=kernel line=k46 kabi=static pin=$KITPIN size=$(wc -c < "$K25" | tr -d ' ') sha256=$(sha256sum "$K25" | cut -c1-64) file=kernel/KERNKD60-1.1.0.pkg pkginst=KERNKD60"
LL="#kpkg loader 3 role=loader line=any loader=3 size=$(wc -c < "$L25" | tr -d ' ') sha256=$(sha256sum "$L25" | cut -c1-64) file=kernel/LOADER-3.pkg pkginst=LOADER"
check "the block is exactly: #ext kpkg 1, the kernel's and the loader's #kpkg lines, #end kpkg" \
    test "$(sed -n '/^#ext kpkg 1$/,/^#end kpkg$/p' "$S25/stg/catalog")" = "#ext kpkg 1
$KL
$LL
#end kpkg"
check "the loader's line has line=any and loader= from ldrinfo, no kabi= or pin= (C2-2 v3)" \
    bash -c "grep '^#kpkg loader ' '$S25/stg/catalog' | grep -q ' line=any loader=3 ' && ! grep '^#kpkg loader ' '$S25/stg/catalog' | grep -q 'kabi=\\|pin='"
check "the kbootset package is an ordinary entry, not kernel space (C2-3 v2 section 4)" \
    bash -c "grep -q '^kbootset|1.0|KBOOTSET|KBOOTSET-1.0.pkg|' '$S25/stg/catalog' && ! grep -q '^#kpkg kbootset' '$S25/stg/catalog'"
SKABI=$(sed -n 's/^kabi=//p' "$S25/src/stand/k46/kabi")
SPIN=$(sed -n 's/^pin=//p' "$S25/src/stand/k46/kabi")
check "kabi= and pin= are the sidecar's bytes" \
    grep -q " kabi=$SKABI pin=$SPIN " "$S25/stg/catalog"
check "the kernel package is no ordinary entry (a 0.2.x client never sees it)" \
    bash -c "! grep -v '^#' '$S25/stg/catalog' | grep -q KERNKD60"
check "without the block the catalog is byte-for-byte the plain one" \
    test "$(grep -v -e '^#ext kpkg' -e '^#kpkg ' -e '^#end kpkg' "$S25/stg/catalog")" = "$(cat "$S25/plain/catalog")"
check "every block line is under 2048 bytes" \
    test "$(awk 'length($0) >= 2047' "$S25/stg/catalog" | wc -l)" = 0
mkdir -p "$S25/rawout"; python3 "$GEN" --raw -o "$S25/rawout" "$S25/stg" >/dev/null 2>&1
ROFF=$(sed -n 's/^#kpkg kernel-kd060a .* offset=\([0-9]*\)$/\1/p' "$S25/rawout/catalog")
check "--raw gives the #kpkg line an offset= and packs the bytes there" \
    bash -c "[ -n '$ROFF' ] && cmp -s '$K25' <(tail -c +\$(($ROFF + 1)) '$S25/rawout/raw.img' | head -c $(wc -c < "$K25"))"

# refusals: a SKIP naming why, never a #kpkg line
t25bad() {   # t25bad <desc> <stderr text> <directives...>  (mkds.py fixture)
    local d="$S25/bad"; rm -rf "${d:?}"; mkdir -p "$d"
    desc=$1; want=$2; shift 2
    printf '%s\n' "$@" | python3 "$MKDS" "$d/KBAD-1.0.pkg" KBAD 1.0
    python3 "$GEN" "$d" >"$WORK/t25b.out" 2>"$WORK/t25b.err"
    check "$desc" bash -c "grep -q 'SKIP KBAD-1.0.pkg: .*$want' '$WORK/t25b.err' && ! grep -q '^#kpkg' '$d/catalog' 2>/dev/null"
}
sidecar25 "$S25/sc-line" k30
t25bad "a sidecar whose line= is not its path's is refused" "sidecar says line=k30" \
    "COPY /stand/k46/unix $S25/src/stand/k46/unix" "COPY /stand/k46/kabi $S25/sc-line"
sidecar25 "$S25/sc-sha" k46 0000000000000000000000000000000000000000000000000000000000000000
t25bad "a sidecar whose sha256= is not the packaged unix's is refused" "sidecar sha256= is not" \
    "COPY /stand/k46/unix $S25/src/stand/k46/unix" "COPY /stand/k46/kabi $S25/sc-sha"
sidecar25 "$S25/sc-nopin" k46 "" ""
t25bad "a sidecar without pin= is refused" "no usable pin=" \
    "COPY /stand/k46/unix $S25/src/stand/k46/unix" "COPY /stand/k46/kabi $S25/sc-nopin"
t25bad "a kernel package that is not pure files is refused" "not pure files.*type e" \
    "COPY /stand/k46/unix $S25/src/stand/k46/unix" "COPY /stand/k46/kabi $S25/src/stand/k46/kabi" \
    "PKGMAP 1 e none /etc/kmod.conf 0644 root sys 1 1 1"
ldrinfo25 "$S25/li-line" k46
t25bad "an ldrinfo whose line= is not any is refused" "ldrinfo says line=k46" \
    "COPY /stand/loader/boot2 $S25/src/stand/loader/boot2" "COPY /stand/loader/ldrinfo $S25/li-line"
ldrinfo25 "$S25/li-sha" any 0000000000000000000000000000000000000000000000000000000000000000
t25bad "an ldrinfo whose boot2-sha256= is not the packaged boot2's is refused" "boot2-sha256= is not" \
    "COPY /stand/loader/boot2 $S25/src/stand/loader/boot2" "COPY /stand/loader/ldrinfo $S25/li-sha"
ldrinfo25 "$S25/li-nov" any "" ""
t25bad "an ldrinfo without version= is refused" "no numeric version=" \
    "COPY /stand/loader/boot2 $S25/src/stand/loader/boot2" "COPY /stand/loader/ldrinfo $S25/li-nov"

# the round trip through the client: update, info, download (sha256), and an
# install plan that runs apkg's own pure-files check on this datastream
APKG25="$HERE/../../../src/apkg/apkg"
if make -C "$HERE/../../../src/apkg" host >/dev/null 2>&1 && [ -x "$APKG25" ]; then
    mkdir -p "$S25/repo" "$S25/root"; cp "$S25/stg/catalog" "$S25/repo/"
    ln -s "$S25/stg" "$S25/repo/pkgs"
    printf 'repo=file://%s/repo\ncachedir=%s/root/var/apkg/cache\nadmin=%s/admin\npkgadd=/bin/true\nkbootset=/bin/true\n' \
        "$S25" "$S25" "$S25" > "$S25/apkg.conf"
    A25() { APKG_ROOT="$S25/root" "$APKG25" -c "$S25/apkg.conf" "$@"; }
    check "apkg update reads the generated block (2 kernel-space)" \
        bash -c "APKG_ROOT='$S25/root' '$APKG25' -c '$S25/apkg.conf' update | grep -q '2 packages, 2 kernel-space'"
    OUT25=$(A25 info loader 2>&1)
    check "apkg info loader: line any, loader 3, no kabi/pin, not refused" \
        bash -c "echo \"\$0\" | grep -qx 'Kernel-space: loader, line any' && echo \"\$0\" | grep -qx 'Loader:      3' && ! echo \"\$0\" | grep -q '^Kabi\\|^Pin\\|^Refused'" "$OUT25"
    OUT25=$(A25 -n install loader 2>&1); rc25=$?
    check "apkg -n install loader: the real loader datastream passes sha256 and pure files (rc 0)" \
        bash -c "[ $rc25 -eq 0 ] && ! echo \"\$0\" | grep -q 'not a pure-file'" "$OUT25"
    OUT25=$(A25 info kernel-kd060a 2>&1)
    check "apkg info: kabi and pin are the sidecar's" \
        bash -c "echo \"\$0\" | grep -qx 'Kabi:        $SKABI' && echo \"\$0\" | grep -qx 'Pin:         $SPIN'" "$OUT25"
    A25 download kernel-kd060a >/dev/null 2>&1
    check "apkg download verifies the datastream by sha256 (rc 0)" test $? -eq 0
    OUT25=$(A25 -n install kernel-kd060a 2>&1); rc25=$?
    check "apkg -n install: the datastream passes the pure-files check (rc 0)" \
        bash -c "[ $rc25 -eq 0 ] && ! echo \"\$0\" | grep -q 'not a pure-file'" "$OUT25"
else
    bad "T25: the host apkg did not build for the round trip"
fi

# --------------------------------------------------------------- T26 ----
# T26: module packages (stage 3; C3-5 section 1.2, C2-2 section 1.1).  The
# row is role=module with line=/kabi=/pin= from the module object's own
# .moddata (C3-1: the one section of type 13, word 0, "MD2\0", key=value
# strings; keys kabi= and cc=), catalog name and version as for any package
# (names.conf, pkginfo VERSION), and no depend= key (kbootset gate 3).
echo "T26: module packages, kabi= and pin= from the object's .moddata"
MKOBJ="$HERE/mkmodobj.py"
S26="$WORK/t26"; mkdir -p "$S26/src" "$S26/stg/base"
MPIN=$KITPIN
python3 "$MKOBJ" "$S26/src/zeth" name=zeth kabi=k46.1.0 cc=$MPIN cpu=68030 \
    class=boot match=zorro:144b:01 majors=c:51 depend=zbus \
    param=mtu:int:1500 param=promisc:bool:0 "desc=test module"
printf '# defaults\n' > "$S26/src/zeth.reg"
M26="$S26/stg/base/zeth46-1.0.0-1.pkg"
if [ -x "$HB/pkgmk" ] && [ -x "$HB/pkgtrans" ]; then
    mkdir -p "$S26/spool"
    printf 'PKG=zeth46\nNAME=z3660eth-k46 test module\nVERSION=1.0.0-1\nARCH=Amiga\nCATEGORY=system\nCLASSES=none\nBASEDIR=/\n' > "$S26/pkginfo"
    printf 'i pkginfo=%s\nd none /etc 0755 root root\nd none /etc/conf 0755 root sys\nd none /etc/conf/mod.d 0755 root sys\nf none /etc/conf/mod.d/zeth=%s 0644 root sys\nd none /etc/conf/modreg.d 0755 root sys\nf none /etc/conf/modreg.d/zeth=%s 0644 root sys\nd none /dev 0755 bin bin\nc none /dev/zen0 51 0 0644 root root\n' \
        "$S26/pkginfo" "$S26/src/zeth" "$S26/src/zeth.reg" > "$S26/prototype"
    ( cd "$S26" && "$HB/pkgmk" -o -d "$S26/spool" -f prototype && \
      "$HB/pkgtrans" -s "$S26/spool" "$M26" zeth46 ) >"$WORK/t26.mk" 2>&1
    check "a real module datastream (C3-5 section 1.2 layout) minted by pkgmk/pkgtrans" test -s "$M26"
else
    printf 'DIR /etc\nDIR /etc/conf\nDIR /etc/conf/mod.d\nCOPY /etc/conf/mod.d/zeth %s\nDIR /etc/conf/modreg.d\nCOPY /etc/conf/modreg.d/zeth %s\nDIR /dev\nCDEV /dev/zen0 51 0\n' \
        "$S26/src/zeth" "$S26/src/zeth.reg" | python3 "$MKDS" "$M26" zeth46 1.0.0-1
    echo "  skip- host pkgmk absent: the module datastream comes from mkds.py"
fi
# C3-5 v4 section 1.2: the driver's device node rides in the pkgmap
check "the module datastream carries /dev/zen0 as a pkgmap c entry (C3-5 v4 section 1.2)" \
    grep -aq '^1 c none /dev/zen0 51 0 0644 root root$' "$M26"
cp "$FIX/TESTpkg.pkg" "$S26/stg/"
printf 'zeth46: z3660eth-k46\n' > "$S26/stg/names.conf"
printf 'z3660eth-k46: TESTpkg\n' > "$S26/stg/deps.conf"     # the row's !deps= (C2-2 §1.5)
python3 "$GEN" "$S26/stg" >"$WORK/t26.out" 2>"$WORK/t26.err"
check "gen-catalog takes a staging root with a module package (rc 0, nothing skipped)" \
    bash -c "[ $? -eq 0 ] && ! grep -q SKIP '$WORK/t26.err'"
ML="#kpkg z3660eth-k46 1.0.0-1 role=module line=k46 kabi=k46.1.0 pin=$MPIN !deps=TESTpkg size=$(wc -c < "$M26" | tr -d ' ') sha256=$(sha256sum "$M26" | cut -c1-64) file=base/zeth46-1.0.0-1.pkg pkginst=zeth46"
check "the block is exactly the module's C2-2 row and its #kdesc line (C2-2 v9; NAME, no APKG_DESC)" \
    test "$(sed -n '/^#ext kpkg 1$/,/^#end kpkg$/p' "$S26/stg/catalog")" = "#ext kpkg 1
$ML
#kdesc z3660eth-k46 z3660eth-k46 test module
#end kpkg"
check "no depend= key on the row, though the object names a dependency" \
    bash -c "! grep '^#kpkg z3660eth-k46 ' '$S26/stg/catalog' | grep -q 'depend'"
check "the module package is no ordinary entry" \
    bash -c "! grep -v '^#' '$S26/stg/catalog' | grep -q zeth46"

# refusals: a SKIP naming why, never a #kpkg line
t26bad() {   # t26bad <desc> <stderr text> <directives...>  (mkds.py fixture)
    local d="$S26/bad"; rm -rf "${d:?}"; mkdir -p "$d"
    desc=$1; want=$2; shift 2
    printf '%s\n' "$@" | python3 "$MKDS" "$d/zbad46-1.0.pkg" zbad46 1.0
    python3 "$GEN" "$d" >"$WORK/t26b.out" 2>"$WORK/t26b.err"
    check "$desc" bash -c "grep -q 'SKIP zbad46-1.0.pkg: .*$want' '$WORK/t26b.err' && ! grep -q '^#kpkg' '$d/catalog' 2>/dev/null"
}
mo() { python3 "$MKOBJ" "$S26/src/$1" "${@:2}"; }
mo noelf.o; echo "not an object" > "$S26/src/noelf.o"
t26bad "an object that is not ELF is refused" "not an ELF32 big-endian object" \
    "COPY /etc/conf/mod.d/zbad $S26/src/noelf.o"
mo exec.o --type 2 name=zbad kabi=k46.1.0 cc=$MPIN
t26bad "an object that is not ET_REL is refused" "is not ET_REL EM_68K" \
    "COPY /etc/conf/mod.d/zbad $S26/src/exec.o"
mo nosec.o --nsec 0 name=zbad kabi=k46.1.0 cc=$MPIN
t26bad "an object without a type-13 section is refused" "has 0 sections of type 13" \
    "COPY /etc/conf/mod.d/zbad $S26/src/nosec.o"
mo twosec.o --nsec 2 name=zbad kabi=k46.1.0 cc=$MPIN
t26bad "an object with two type-13 sections is refused" "has 2 sections of type 13" \
    "COPY /etc/conf/mod.d/zbad $S26/src/twosec.o"
mo md1.o --magic MD1 name=zbad kabi=k46.1.0 cc=$MPIN
t26bad "a .moddata without MD2 is refused (a version-1 object)" "has no MD2 marker" \
    "COPY /etc/conf/mod.d/zbad $S26/src/md1.o"
mo nocc.o name=zbad kabi=k46.1.0
t26bad "a .moddata without cc= is refused" "has no usable cc=" \
    "COPY /etc/conf/mod.d/zbad $S26/src/nocc.o"
mo badkabi.o name=zbad kabi=k46.1 cc=$MPIN
t26bad "a kabi= that is not k30|k46.<major>.<minor> is refused" "kabi=k46.1 is not" \
    "COPY /etc/conf/mod.d/zbad $S26/src/badkabi.o"
mo twokabi.o name=zbad kabi=k46.1.0 kabi=k46.1.1 cc=$MPIN
t26bad "a key twice (param aside) is refused" "has kabi= twice" \
    "COPY /etc/conf/mod.d/zbad $S26/src/twokabi.o"
mo wrongname.o name=other kabi=k46.1.0 cc=$MPIN
t26bad "a name= other than the file name is refused" "name=other, the object is /etc/conf/mod.d/zbad" \
    "COPY /etc/conf/mod.d/zbad $S26/src/wrongname.o"
mo good.o name=zbad kabi=k46.1.0 cc=$MPIN
t26bad "two module objects in one package are refused" "2 objects under /etc/conf/mod.d/" \
    "COPY /etc/conf/mod.d/zbad $S26/src/good.o" "COPY /etc/conf/mod.d/zbad2 $S26/src/good.o"
t26bad "a module package that is not pure files is refused" "not pure files.*postinstall" \
    "COPY /etc/conf/mod.d/zbad $S26/src/good.o" "PKGMAP 1 i postinstall 20 1 1"
# device entries (C3-5 v4 section 1.2): a module's c none /dev/<node> passes
# (above), and (C3-5 v8 section 1.2) a block driver's b none /dev/dsk/<node>
# (the ramdisk: /dev/dsk/ram0-2 b 20 0-2, 0600 root root); a b node outside
# /dev/dsk/, a p, s or l entry, a c node outside /dev/, a c or b line short
# of its fields or in another class does not, and a kernel package takes none
t26good() {  # t26good <desc> <directives...>  (mkds.py fixture)
    local d="$S26/good"; rm -rf "${d:?}"; mkdir -p "$d"
    desc=$1; shift
    printf '%s\n' "$@" | python3 "$MKDS" "$d/zbad46-1.0.pkg" zbad46 1.0
    python3 "$GEN" "$d" >"$WORK/t26g.out" 2>"$WORK/t26g.err"
    check "$desc" bash -c "[ $? -eq 0 ] && ! grep -q SKIP '$WORK/t26g.err' && grep -q '^#kpkg zbad46 1.0 role=module ' '$d/catalog'"
}
t26good "a module package with block nodes in /dev/dsk/ is accepted (C3-5 v8 section 1.2)" \
    "COPY /etc/conf/mod.d/zbad $S26/src/good.o" "DIR /dev" "DIR /dev/dsk" \
    "PKGMAP 1 b none /dev/dsk/ram0 20 0 0600 root root" \
    "PKGMAP 1 b none /dev/dsk/ram1 20 1 0600 root root" \
    "PKGMAP 1 b none /dev/dsk/ram2 20 2 0600 root root"
t26good "a module package with a c node in /dev/rdsk/ and a b node in /dev/dsk/ is accepted" \
    "COPY /etc/conf/mod.d/zbad $S26/src/good.o" "DIR /dev" \
    "PKGMAP 1 b none /dev/dsk/zb0 52 0 0600 root root" \
    "PKGMAP 1 c none /dev/rdsk/zb0 52 0 0600 root root"
# C3-5 v18 section 1.2: a node's class may be its module's name (zbad) when
# pkginfo's CLASSES lists it; unlisted, another class, or a file in it is not
t26good "a module's c node in its module's class, listed in CLASSES, is accepted (C3-5 v18)" \
    "COPY /etc/conf/mod.d/zbad $S26/src/good.o" "PKGINFO CLASSES=none zbad" "DIR /dev" \
    "CDEV /dev/zb0 52 0 zbad"
t26good "a module's b node in its module's class, listed in CLASSES, is accepted" \
    "COPY /etc/conf/mod.d/zbad $S26/src/good.o" "PKGINFO CLASSES=none zbad" "DIR /dev" \
    "DIR /dev/dsk" "BDEV /dev/dsk/zb0 52 0 zbad"
t26bad "a node in its module's class that CLASSES does not list is refused" \
    "not pure files.*an object in class zbad, which pkginfo.s CLASSES does not list" \
    "COPY /etc/conf/mod.d/zbad $S26/src/good.o" "DIR /dev" "CDEV /dev/zb0 52 0 zbad"
t26bad "a node in a listed class other than its module's is refused" \
    "not pure files.*an object in class kcls" \
    "COPY /etc/conf/mod.d/zbad $S26/src/good.o" "PKGINFO CLASSES=none kcls" "DIR /dev" \
    "CDEV /dev/zb0 52 0 kcls"
t26bad "a file in the module's class is refused (files stay class none)" \
    "not pure files.*an object in class zbad" \
    "COPY /etc/conf/mod.d/zbad $S26/src/good.o" "PKGINFO CLASSES=none zbad" \
    "PKGMAP 1 f zbad /etc/zbad.conf 0644 root sys 1 1 1"
t26bad "a module's block node outside /dev/dsk/ is refused" "not pure files.*a block device node outside /dev/dsk/: /dev/zbd0" \
    "COPY /etc/conf/mod.d/zbad $S26/src/good.o" "PKGMAP 1 b none /dev/zbd0 52 0 0644 root root"
t26bad "a module's block node in /dev/rdsk/ is refused" "not pure files.*a block device node outside /dev/dsk/: /dev/rdsk/ram0" \
    "COPY /etc/conf/mod.d/zbad $S26/src/good.o" "PKGMAP 1 b none /dev/rdsk/ram0 20 0 0600 root root"
t26bad "a module's b entry without a minor is refused" "not pure files.*a device entry not of the form .*: /dev/dsk/ram0" \
    "COPY /etc/conf/mod.d/zbad $S26/src/good.o" "PKGMAP 1 b none /dev/dsk/ram0 20 0600 root root"
t26bad "a module's b entry in another class is refused" "not pure files.*an object in class kcls" \
    "COPY /etc/conf/mod.d/zbad $S26/src/good.o" "PKGMAP 1 b kcls /dev/dsk/ram0 20 0 0600 root root"
t26bad "a named-pipe entry in a module package is refused" "not pure files.*an object of type p at /dev/zp" \
    "COPY /etc/conf/mod.d/zbad $S26/src/good.o" "PKGMAP 1 p none /dev/zp 0644 root root"
t26bad "a symlink entry in a module package is refused" "not pure files.*an object of type s at /dev/zs=/dev/dsk/ram0" \
    "COPY /etc/conf/mod.d/zbad $S26/src/good.o" "PKGMAP 1 s none /dev/zs=/dev/dsk/ram0"
t26bad "a hard-link entry in a module package is refused" "not pure files.*an object of type l at /dev/zl=/dev/dsk/ram0" \
    "COPY /etc/conf/mod.d/zbad $S26/src/good.o" "PKGMAP 1 l none /dev/zl=/dev/dsk/ram0"
t26bad "a module's device node outside /dev/ is refused" "not pure files.*a device node outside /dev/: /etc/zen0" \
    "COPY /etc/conf/mod.d/zbad $S26/src/good.o" "PKGMAP 1 c none /etc/zen0 51 0 0644 root root"
t26bad "a module's c entry without a minor is refused" "not pure files.*a device entry not of the form .*: /dev/zen0" \
    "COPY /etc/conf/mod.d/zbad $S26/src/good.o" "PKGMAP 1 c none /dev/zen0 51 0644 root root"
t26bad "a module's c entry in another class is refused" "not pure files.*an object in class kcls" \
    "COPY /etc/conf/mod.d/zbad $S26/src/good.o" "PKGMAP 1 c kcls /dev/zen0 51 0 0644 root root"
t26bad "the same /dev/zen0 entry in a kernel package is refused" "not pure files.*an object of type c at /dev/zen0" \
    "DIR /stand" "DIR /stand/k46" "FILE /stand/k46/unix u" "FILE /stand/k46/kabi k" \
    "DIR /dev" "CDEV /dev/zen0 51 0"
t26bad "a /dev/dsk/ram0 b entry in a kernel package is refused" "not pure files.*an object of type b at /dev/dsk/ram0" \
    "DIR /stand" "DIR /stand/k46" "FILE /stand/k46/unix u" "FILE /stand/k46/kabi k" \
    "DIR /dev" "DIR /dev/dsk" "BDEV /dev/dsk/ram0 20 0"

# a module's #kdesc line (C2-2 v9 section 1.3): the text an ordinary row's
# description would carry -- descs.conf, else APKG_DESC, else NAME -- right
# after its #kpkg line; the #kpkg line is as before; a kernel row gets none
t26kd() {   # t26kd <dir> <directives...>: a staging of one module (zbad46)
    rm -rf "${1:?}"; mkdir -p "$1"; local d=$1; shift
    printf '%s\n' "COPY /etc/conf/mod.d/zbad $S26/src/good.o" "$@" | python3 "$MKDS" "$d/zbad46-1.0.pkg" zbad46 1.0
}
t26kd "$S26/kd1" "PKGINFO APKG_DESC=Zbad  ethernet|driver module, k46 line"
python3 "$GEN" "$S26/kd1" >/dev/null 2>"$WORK/t26kd.err"
check "#kdesc carries APKG_DESC over NAME, cleaned as a description field is" \
    bash -c "[ $? -eq 0 ] && grep -A1 '^#kpkg zbad46 1.0 role=module ' '$S26/kd1/catalog' | tail -1 | grep -qx '#kdesc zbad46 Zbad ethernet/driver module, k46 line'"
check "  ... and the #kpkg line holds no description" \
    bash -c "! grep '^#kpkg zbad46 ' '$S26/kd1/catalog' | grep -qi 'ethernet'"
printf 'zbad46: Overridden in descs.conf\n' > "$S26/kd1/descs.conf"
python3 "$GEN" "$S26/kd1" >/dev/null 2>&1
check "descs.conf (by pkginst) wins over APKG_DESC on #kdesc" \
    grep -qx '#kdesc zbad46 Overridden in descs.conf' "$S26/kd1/catalog"
printf 'zbad46: a | in it\n' > "$S26/kd1/descs.conf"; rm -f "${S26:?}/kd1/catalog"
python3 "$GEN" "$S26/kd1" >/dev/null 2>"$WORK/t26kd.err"
check "a descs.conf text with '|' is refused for a module too (SKIP)" \
    grep -qF "SKIP zbad46-1.0.pkg: descs.conf: description for zbad46 contains '|'" "$WORK/t26kd.err"
check "  ... and no catalog is written" test ! -e "$S26/kd1/catalog"
t26kd "$S26/kd2" "PKGINFO APKG_DESC=$(printf 'x%.0s' $(seq 1 2040))"
python3 "$GEN" "$S26/kd2" >/dev/null 2>"$WORK/t26kd.err"
check "a #kdesc line over the 2046-byte bound: FATAL, no catalog written (Gate 8)" \
    bash -c "[ $? -eq 2 ] && grep -q 'FATAL zbad46-1.0.pkg: #kdesc line is' '$WORK/t26kd.err' && [ ! -e '$S26/kd2/catalog' ]"
check "a kernel and a loader row get no #kdesc line (T25's staging)" \
    bash -c "grep -q '^#kpkg kernel-kd060a ' '$S25/stg/catalog' && ! grep -q '^#kdesc' '$S25/stg/catalog'"

# the round trip through the client: update counts it, info shows the
# .moddata's kabi and pin, download verifies its sha256
if [ -x "$APKG25" ]; then
    mkdir -p "$S26/repo" "$S26/root"; cp "$S26/stg/catalog" "$S26/repo/"
    ln -s "$S26/stg" "$S26/repo/pkgs"
    printf 'repo=file://%s/repo\ncachedir=%s/root/var/apkg/cache\nadmin=%s/admin\npkgadd=/bin/true\nkbootset=/bin/true\n' \
        "$S26" "$S26" "$S26" > "$S26/apkg.conf"
    A26() { APKG_ROOT="$S26/root" "$APKG25" -c "$S26/apkg.conf" "$@"; }
    check "apkg update reads the module row (1 kernel-space)" \
        bash -c "APKG_ROOT='$S26/root' '$APKG25' -c '$S26/apkg.conf' update | grep -q '1 package, 1 kernel-space'"
    OUT26=$(A26 info z3660eth-k46 2>&1)
    check "apkg info z3660eth-k46: a module, kabi and pin from .moddata, not refused" \
        bash -c "echo \"\$0\" | grep -qx 'Kernel-space: module, line k46' && echo \"\$0\" | grep -qx 'Kabi:        k46.1.0' && echo \"\$0\" | grep -qx 'Pin:         $MPIN' && ! echo \"\$0\" | grep -q '^Refused'" "$OUT26"
    check "apkg info z3660eth-k46: the description is the #kdesc text" \
        bash -c "echo \"\$0\" | grep -qx 'Description: z3660eth-k46 test module'" "$OUT26"
    A26 download z3660eth-k46 >/dev/null 2>&1
    check "apkg download verifies the module datastream by sha256 (rc 0)" test $? -eq 0
else
    bad "T26: no host apkg for the round trip"
fi

# against amix-packages' stage-3 mint, when that tree is there (read only,
# copied; $AMIX_PACKAGES, default the standalone clone beside the amix
# checkout): every #kpkg row must be the one its round trip wrote with the
# same files (build/kspace/rt/repo: catalog and pkgs/; build/kspace/repo's
# catalog is of an earlier mint), and each module row is followed by its
# #kdesc line (C2-2 v9), a kernel or loader row by none
REF26="${AMIX_PACKAGES:-$HERE/../../../../../../amix-packages}/build/kspace"
if [ -f "$REF26/rt/repo/catalog" ] && [ -d "$REF26/rt/repo/pkgs" ]; then
    cp -r "$REF26/rt/repo/pkgs" "$S26/ref"; mkdir -p "$S26/refout"
    python3 "$GEN" -o "$S26/refout" "$S26/ref" >/dev/null 2>&1
    check "amix-packages' stage-3 mint: the generated #kpkg rows equal its round trip's catalog ($(grep -c '^#kpkg .* role=module ' "$REF26/rt/repo/catalog") module rows)" \
        test "$(grep '^#kpkg ' "$S26/refout/catalog" 2>/dev/null)" = "$(grep '^#kpkg ' "$REF26/rt/repo/catalog")"
    check "  ... each module row followed by its #kdesc line, no other #kdesc line" \
        test "$(awk '$1 == "#kpkg" && / role=module / { n = $2; next } $1 == "#kdesc" { if ($2 != n) print "stray " $2; k++ } { n = "" } END { print k + 0 }' "$S26/refout/catalog" 2>/dev/null)" = "$(grep -c '^#kpkg .* role=module ' "$REF26/rt/repo/catalog")"
else
    echo "  skip- amix-packages build/kspace absent: no comparison with its mint"
fi

# --------------------------------------------------------------- T27 ----
# m4: the stock /usr/ccs/bin/m4 alone, carved out of the factory Cdev package
# (build-packages.sh --m4), so syslogd works without the C development set.
# Both packages deliver /usr/ccs/bin/m4.  The claim is that an IDENTICAL
# pkgmap row is a shared file, not a conflict: either install order is clean
# even with conflict=quit, plain pkgchk passes for both, and removing one
# leaves the file to the other.  A variant with a different mode must be
# refused under the same admin, or the "clean" result proves nothing.
echo "T27: m4 package shares /usr/ccs/bin/m4 with Cdev"
TAPE27="$HERE/../../../hdf/tape21"
CDEV27="$HERE/../../../build/repo-staging/stock/Cdev-2.1.pkg"
if [ -x "$HB/pkgmk" ] && command -v fakeroot >/dev/null 2>&1 &&
   [ -f "$TAPE27/x00/List" ] && [ -f "$TAPE27/04" ] && [ -f "$CDEV27" ]; then
    S27="$WORK/t27"; mkdir -p "$S27"
    ROW27='1 f none /usr/ccs/bin/m4 0755 bin bin 23004 51597 690829200'
    python3 "$HERE/../repackage-stock.py" --member Cdev:usr/ccs/bin/nosuch \
        --out "$S27/nosuch" >/dev/null 2>&1
    check "--member: a member the tape lacks fails, and leaves no file" \
        bash -c "test $? -ne 0 && test ! -e '$S27/nosuch'"
    bash "$BP" --m4 "$S27/stg" >"$WORK/t27.build" 2>&1
    check "build-packages.sh --m4 mints into a scratch staging root" test $? -eq 0
    P27="$S27/stg/stock/m4-2.1.pkg"
    check "  ... as stock/m4-2.1.pkg, beside the stock set" test -f "$P27"
    check "  ... and stages deps.conf with it" test -f "$S27/stg/deps.conf"
    check "the m4 pkgmap row is the factory one" grep -aqx "$ROW27" "$P27"
    check "  ... field for field the row Cdev carries" grep -aqx "$ROW27" "$CDEV27"
    mkdir -p "$S27/x"; "$HB/pkgtrans" "$P27" "$S27/x" m4 >/dev/null 2>&1
    X27="$S27/x/m4"
    check "pkginfo: PKG=m4 VERSION=2.1 CATEGORY=system" \
        bash -c "grep -qx 'PKG=m4' '$X27/pkginfo' && grep -qx 'VERSION=2.1' '$X27/pkginfo' && grep -qx 'CATEGORY=system' '$X27/pkginfo'"
    check "pkginfo: provenance in APKG_DESC" \
        grep -q '^APKG_DESC=.*(Amix 2.1 stock, Cdev tape member)$' "$X27/pkginfo"
    check "exactly four objects: /usr, /usr/ccs, /usr/ccs/bin and m4" \
        test "$(grep -v -e '^:' -e '^1 i ' "$X27/pkgmap" | tr '\n' ';')" = \
             "1 d none /usr 0755 bin bin;1 d none /usr/ccs 0755 bin bin;1 d none /usr/ccs/bin 0755 bin bin;$ROW27;"
    check "the payload is the tape's bytes (md5 93945b5c...)" \
        test "$(md5sum < "$S27/x/m4/root/usr/ccs/bin/m4" | cut -c1-32)" = 93945b5c306cf5286204a003b330df50

    printf 'mail=\ninstance=quit\npartial=nocheck\nrunlevel=nocheck\nidepend=nocheck\nrdepend=nocheck\nspace=nocheck\nsetuid=nocheck\nconflict=quit\naction=nocheck\nbasedir=default\n' \
        > "$S27/strict"
    fr27() { local fs="$S27/fakeroot.$CUR"; touch "$fs"; fakeroot -i "$fs" -s "$fs" "$@"; }
    newroot27() { CUR="$(basename "$1")"; rm -rf "${1:?}"
        mkdir -p "$1/etc" "$1/var/sadm/install"
        printf 'root:x:%s:%s::/:/bin/sh\nbin:x:%s:%s::/:\namiga:x:%s:%s::/:\n' \
            "$(id -u)" "$(id -g)" "$(id -u)" "$(id -g)" "$(id -u)" "$(id -g)" > "$1/etc/passwd"
        printf 'root::%s:\nsys::%s:\nbin::%s:\namiga::%s:\n' \
            "$(id -g)" "$(id -g)" "$(id -g)" "$(id -g)" > "$1/etc/group"; }
    add27() { fr27 "$HB/pkgadd" -R "$1" -n -a "$S27/strict" -d "$2" "$3" >"$WORK/t27.add" 2>&1; }
    rm27()  { fr27 "$HB/pkgrm" -R "$1" -n -a "$S27/strict" "$2" >"$WORK/t27.rm" 2>&1; }
    chk27() { fr27 "$HB/pkgchk" -R "$1" "$2" >"$WORK/t27.chk" 2>&1; }
    cdb27() { find "$1" -path '*/var/sadm/install/contents' | head -1; }
    rowis() { grep -qx "/usr/ccs/bin/m4 f none 0755 bin bin 23004 51597 690829200 $2" "$(cdb27 "$1")"; }
    ondisk27() { test "$(md5sum < "$1/usr/ccs/bin/m4" | cut -c1-32)" = 93945b5c306cf5286204a003b330df50; }

    # order A: m4, then Cdev
    A27="$S27/a"; newroot27 "$A27"
    add27 "$A27" "$P27" m4;      check "A: m4 into an empty root, conflict=quit: rc 0" test $? -eq 0
    add27 "$A27" "$CDEV27" Cdev; check "A: then Cdev, conflict=quit: rc 0" test $? -eq 0
    check "A: no conflict was listed" bash -c "! grep -q 'already installed on the system' '$WORK/t27.add'"
    check "A: one contents row, both packages on it" rowis "$A27" "m4 Cdev"
    chk27 "$A27" m4;   check "A: plain pkgchk m4 clean" test $? -eq 0
    chk27 "$A27" Cdev; check "A: plain pkgchk Cdev clean" test $? -eq 0
    rm27 "$A27" Cdev;  check "A: pkgrm Cdev rc 0" test $? -eq 0
    check "A: the file stays, the tape's bytes" ondisk27 "$A27"
    check "A: the row now names m4 alone" rowis "$A27" "m4"
    chk27 "$A27" m4;   check "A: plain pkgchk m4 still clean" test $? -eq 0
    rm27 "$A27" m4
    check "A: pkgrm of the last owner removes the file" test ! -e "$A27/usr/ccs/bin/m4"

    # order B: Cdev, then m4
    B27="$S27/b"; newroot27 "$B27"
    add27 "$B27" "$CDEV27" Cdev; check "B: Cdev into an empty root: rc 0" test $? -eq 0
    add27 "$B27" "$P27" m4;      check "B: then m4, conflict=quit: rc 0" test $? -eq 0
    check "B: no conflict was listed" bash -c "! grep -q 'already installed on the system' '$WORK/t27.add'"
    check "B: one contents row, both packages on it" rowis "$B27" "Cdev m4"
    chk27 "$B27" Cdev; check "B: plain pkgchk Cdev clean" test $? -eq 0
    chk27 "$B27" m4;   check "B: plain pkgchk m4 clean" test $? -eq 0
    rm27 "$B27" m4;    check "B: pkgrm m4 rc 0" test $? -eq 0
    check "B: the file stays, the tape's bytes" ondisk27 "$B27"
    check "B: the row now names Cdev alone" rowis "$B27" "Cdev"
    chk27 "$B27" Cdev; check "B: plain pkgchk Cdev still clean" test $? -eq 0

    # negative control: the same file at mode 0775 IS a conflict
    N27="$S27/neg"; mkdir -p "$N27/spool"
    cp "$S27/x/m4/root/usr/ccs/bin/m4" "$N27/m4"
    printf 'PKG=m4\nNAME=m4 variant\nARCH=Amiga\nVERSION=2.1\nCATEGORY=system\nCLASSES=none\n' > "$N27/pkginfo"
    printf 'i pkginfo\nd none /usr/ccs 0755 bin bin\nd none /usr/ccs/bin 0755 bin bin\nf none /usr/ccs/bin/m4=%s 0775 bin bin\n' \
        "$N27/m4" > "$N27/prototype"
    ( cd "$N27" && "$HB/pkgmk" -o -d "$N27/spool" -f prototype ) >/dev/null 2>&1
    "$HB/pkgtrans" -s "$N27/spool" "$N27/m4-var.pkg" m4 >/dev/null 2>&1
    C27="$S27/c"; newroot27 "$C27"
    add27 "$C27" "$CDEV27" Cdev
    add27 "$C27" "$N27/m4-var.pkg" m4
    check "control: a different mode under conflict=quit is refused (rc 4)" test $? -eq 4
    check "control: ... and listed as a conflict" \
        grep -q 'already installed on the system' "$WORK/t27.add"

    # the catalog row: deps core (deps.conf), category system (pkginfo)
    python3 "$GEN" "$S27/stg" >/dev/null 2>&1
    check "catalog: m4|2.1|m4|stock/m4-2.1.pkg, deps core, category system" \
        test "$(cut -d'|' -f1-4,7,8 "$S27/stg/catalog" | grep '^m4|')" = "m4|2.1|m4|stock/m4-2.1.pkg|core|system"
else
    echo "  skip- m4 checks (host engine, fakeroot, hdf/tape21 or the staged Cdev-2.1.pkg missing)"
fi

# --------------------------------------------------------------- T28 ----
# The UFS-only mark (2026-10-30; docs/design.md section 2b):
# pkginfo APKG_FSTYPE=ufs on a package with a name over 14 bytes.  The
# real host engine mints a perl-shaped package (BASEDIR=/, /opt/amix,
# long names and a 14-byte collision); gen-catalog lists it in the
# '#ext fstype 1' trailer, the host heirloom pkgadd installs it as any
# other (the parameter is invisible to pkgadd), apkg reads the catalog,
# and s5-collision-scan reports the package and exempts its collision.
echo "T28: APKG_FSTYPE, the UFS-only mark"
S28="$WORK/t28"; mkdir -p "$S28/stg" "$S28/src/opt/amix/lib/perl5" "$S28/src/opt/amix/bin"
HB="$HERE/../../../heirloom/build-host/bin"
echo perl > "$S28/src/opt/amix/bin/perl"
echo pm > "$S28/src/opt/amix/lib/perl5/ExtUtils-Constant.pm"
echo pm2 > "$S28/src/opt/amix/lib/perl5/ExtUtils-Constant-Base.pm"
mint28() {  # mint28 <PKG> <out> [pkginfo line]: a real datastream
    printf 'PKG=%s\nNAME=%s\nVERSION=1.0\nARCH=Amiga\nCATEGORY=development\nCLASSES=none\nBASEDIR=/\n%s\n' \
        "$1" "$1" "${3:-}" > "$S28/pkginfo.$1"
    printf 'i pkginfo=%s\nd none /opt 0755 root sys\nd none /opt/amix 0755 root sys\nd none /opt/amix/bin 0755 root sys\nd none /opt/amix/lib 0755 root sys\nd none /opt/amix/lib/perl5 0755 root sys\nf none /opt/amix/bin/perl=%s 0755 root sys\nf none /opt/amix/lib/perl5/ExtUtils-Constant.pm=%s 0444 root sys\nf none /opt/amix/lib/perl5/ExtUtils-Constant-Base.pm=%s 0444 root sys\n' \
        "$S28/pkginfo.$1" "$S28/src/opt/amix/bin/perl" \
        "$S28/src/opt/amix/lib/perl5/ExtUtils-Constant.pm" \
        "$S28/src/opt/amix/lib/perl5/ExtUtils-Constant-Base.pm" > "$S28/prototype.$1"
    rm -rf "${S28:?}/spool.${1:?}"; mkdir -p "$S28/spool.$1" "$(dirname "$2")"
    ( cd "$S28" && "$HB/pkgmk" -o -d "$S28/spool.$1" -f "prototype.$1" && \
      "$HB/pkgtrans" -s "$S28/spool.$1" "$2" "$1" ) >>"$WORK/t28.mk" 2>&1
}
if [ -x "$HB/pkgmk" ] && [ -x "$HB/pkgtrans" ]; then
    mint28 UFSPERL "$S28/stg/extra/UFSPERL-1.0.pkg" "APKG_FSTYPE=ufs"
    check "a marked datastream minted by the host pkgmk/pkgtrans" \
        test -s "$S28/stg/extra/UFSPERL-1.0.pkg"
    cp "$FIX/TESTpkg.pkg" "$S28/stg/"
    python3 "$GEN" --isize "$S28/stg" >"$WORK/t28.out" 2>"$WORK/t28.err"
    check "gen-catalog rc 0 with a marked package" test $? -eq 0
    check "the entry line is an ordinary 9-field line" \
        test "$(grep '^ufsperl|' "$S28/stg/catalog" | awk -F'|' '{print NF}')" = 9
    check "the trailer: '#ext fstype 1' then '#fstype ufsperl ufs'" \
        test "$(grep -A1 -x '#ext fstype 1' "$S28/stg/catalog" | tail -1)" = "#fstype ufsperl ufs"
    check "only the marked package is listed" \
        test "$(grep -c '^#fstype ' "$S28/stg/catalog")" = 1
    check "the fstype trailer follows the isize trailer" \
        test "$(grep -n -x '#ext fstype 1' "$S28/stg/catalog" | cut -d: -f1)" -gt \
             "$(grep -n -x '#ext isize 1' "$S28/stg/catalog" | cut -d: -f1)"
    check "the summary names it: 1 UFS-only (ufsperl=ufs)" \
        grep -q '1 UFS-only (ufsperl=ufs)' "$WORK/t28.out"

    # the same staging without the mark: no trailer, entries unchanged
    S28B="$WORK/t28b"; mkdir -p "$S28B/extra"
    mint28 UFSPERL "$S28B/extra/UFSPERL-1.0.pkg"
    cp "$FIX/TESTpkg.pkg" "$S28B/"
    python3 "$GEN" "$S28B" >"$WORK/t28b.out" 2>&1
    check "unmarked: no fstype trailer at all" \
        bash -c "! grep -q '^#ext fstype\|^#fstype' '$S28B/catalog'"
    check "unmarked: no UFS-only in the summary" \
        bash -c "! grep -q 'UFS-only' '$WORK/t28b.out'"
    check "the testpkg entry is byte-identical with and without a marked neighbour" \
        test "$(grep '^testpkg|' "$S28B/catalog")" = "$(grep '^testpkg|' "$S28/stg/catalog")"

    # a malformed mark: a SKIP naming it, and no catalog
    S28C="$WORK/t28c"; mkdir -p "$S28C"
    mint28 BADFS "$S28C/BADFS-1.0.pkg" "APKG_FSTYPE=UFS"
    cp "$FIX/TESTpkg.pkg" "$S28C/"
    python3 "$GEN" "$S28C" >/dev/null 2>"$WORK/t28c.err"
    check "malformed APKG_FSTYPE: the package SKIPped, naming it" \
        grep -q "SKIP BADFS-1.0.pkg: APKG_FSTYPE='UFS' is not a list of filesystem types" "$WORK/t28c.err"
    check "  ... and no catalog" test ! -e "$S28C/catalog"

    # pkgadd ignores the parameter: the host heirloom engine installs the
    # marked package, long names intact (the host filesystem has them)
    if command -v fakeroot >/dev/null 2>&1; then
        R28="$S28/root"; mkdir -p "$R28/etc" "$R28/var/sadm/install"
        printf 'root:x:%s:%s::/:/bin/sh\n' "$(id -u)" "$(id -g)" > "$R28/etc/passwd"
        printf 'root::%s:\nsys::%s:\n' "$(id -g)" "$(id -g)" > "$R28/etc/group"
        printf 'mail=\ninstance=overwrite\npartial=nocheck\nrunlevel=nocheck\nidepend=nocheck\nrdepend=nocheck\nspace=nocheck\nsetuid=nocheck\nconflict=nocheck\naction=nocheck\nbasedir=default\n' \
            > "$S28/admin"
        fakeroot "$HB/pkgadd" -R "$R28" -n -a "$S28/admin" \
            -d "$S28/stg/extra/UFSPERL-1.0.pkg" UFSPERL >"$WORK/t28.add" 2>&1
        check "heirloom pkgadd installs the marked package (rc 0)" test $? -eq 0
        check "  ... the long names land whole" \
            test -f "$R28/opt/amix/lib/perl5/ExtUtils-Constant-Base.pm"
        check "  ... and the installed pkginfo keeps APKG_FSTYPE=ufs" \
            bash -c "grep -rqx 'APKG_FSTYPE=ufs' '$R28' --include=pkginfo"
    else
        echo "  skip- heirloom pkgadd of the marked package (no fakeroot)"
    fi

    # this apkg reads gen-catalog's catalog, trailer and all
    APKG28="$HERE/../../../src/apkg/apkg"
    if [ -x "$APKG28" ]; then
        mkdir -p "$S28/aroot/etc" "$S28/aroot/var/apkg" "$S28/aroot/var/sadm/pkg"
        mkdir -p "$S28/repo/pkgs"; cp -r "$S28/stg/." "$S28/repo/pkgs/"
        cp "$S28/stg/catalog" "$S28/stg/catalog.md5" "$S28/repo/"
        printf 'repo=file://%s\ncachedir=%s/var/apkg/cache\n' "$S28/repo" "$S28/aroot" > "$S28/aconf"
        APKG_ROOT="$S28/aroot" "$APKG28" -c "$S28/aconf" update >"$WORK/t28.apkg" 2>&1
        check "apkg update reads the catalog (rc 0, 2 packages)" \
            grep -q 'catalog updated: 2 packages' "$WORK/t28.apkg"
    else
        echo "  skip- apkg reading the catalog (src/apkg/apkg not built)"
    fi

    # s5-collision-scan: the marked package is named, its collision exempt
    python3 "$HERE/../s5-collision-scan.py" --fail-on-collision \
        "$S28/stg/extra/UFSPERL-1.0.pkg" >"$WORK/t28.scan" 2>&1
    check "scan: a collision only inside a UFS-only package passes --fail-on-collision" \
        test $? -eq 0
    check "scan: the collision is still counted (1 group)" \
        grep -qE '^collision groups \(dir, base\[:14\]\) +1$' "$WORK/t28.scan"
    check "scan: the package is named UFS-only" \
        grep -qE '^UFS-only packages \(APKG_FSTYPE\) +1 +UFSPERL=ufs$' "$WORK/t28.scan"
    check "scan: its group is exempt" \
        grep -qE '^collision groups of those only +1 ' "$WORK/t28.scan"
    python3 "$HERE/../s5-collision-scan.py" --fail-on-collision \
        "$S28B/extra/UFSPERL-1.0.pkg" >"$WORK/t28b.scan" 2>&1
    check "scan: the same collision unmarked still fails --fail-on-collision" \
        test $? -eq 1
    check "scan: no UFS-only line when nothing is marked" \
        bash -c "! grep -q 'UFS-only' '$WORK/t28b.scan'"
else
    echo "  skip- APKG_FSTYPE checks (host pkgmk/pkgtrans missing: heirloom/build-host.sh)"
fi

# --------------------------------------------------------------- T30 ----
# The essential mark (docs/design.md section 2c): APKG_ESSENTIAL=yes or no
# catalogues as any package; any other value SKIPs it, because apkg would
# count it as yes.
echo "T30: APKG_ESSENTIAL, the essential mark"
if [ -x "$HB/pkgmk" ] && [ -x "$HB/pkgtrans" ]; then
    S30="$WORK/t30"; mkdir -p "$S30"
    mint28 ESSYES "$S30/ESSYES-1.0.pkg" "APKG_ESSENTIAL=yes"
    mint28 ESSNO "$S30/ESSNO-1.0.pkg" "APKG_ESSENTIAL=no"
    mint28 ESSQ "$S30/ESSQ-1.0.pkg" 'APKG_ESSENTIAL="yes"'
    S30b="$WORK/t30b"; mkdir -p "$S30b"
    mint28 ESSBAD "$S30b/ESSBAD-1.0.pkg" "APKG_ESSENTIAL=Yes"
    python3 "$GEN" "$S30b" >/dev/null 2>"$WORK/t30.err"
    check "a value other than yes or no is SKIPped, naming it, no catalog" \
        bash -c "grep -q \"SKIP ESSBAD-1.0.pkg: APKG_ESSENTIAL='Yes' is not yes or no\" '$WORK/t30.err' && test ! -e '$S30b/catalog'"
    python3 "$GEN" "$S30" >/dev/null 2>"$WORK/t30.err"
    check "gen-catalog rc 0 with marked packages" test $? -eq 0
    check "yes, no and a quoted yes catalogue" \
        bash -c "grep -q '^essyes|' '$S30/catalog' && grep -q '^essno|' '$S30/catalog' && grep -q '^essq|' '$S30/catalog'"
    check "the mark adds no catalog line or trailer" \
        bash -c "! grep -qi 'essential' '$S30/catalog'"
else
    echo "  skip- APKG_ESSENTIAL checks (host pkgmk/pkgtrans missing: heirloom/build-host.sh)"
fi

# --------------------------------------------------------------- T31 ----
# APKG and APKGENG are essential (docs/design.md section 2c), as dpkg marks
# itself: without them the box cannot manage its packages.  The real
# build-packages.sh mints the mark; the host engine installs T23's APKG
# under -R and the host apkg then refuses to remove it.
echo "T31: APKG and APKGENG carry APKG_ESSENTIAL=yes"
APKGH="$HERE/../../../src/apkg/apkg"
if [ -n "${P23:-}" ] && [ -f "$P23" ] && [ -x "$APKGH" ]; then
    check "the minted APKG carries its MIT notice" \
        bash -c "grep -aq 'i copyright' '$P23' && grep -aq 'Permission is hereby granted, free of charge' '$P23'"
    check "the minted APKG pkginfo says APKG_ESSENTIAL=yes" \
        grep -aqx 'APKG_ESSENTIAL=yes' "$P23"
    VS31="$(cd "$HB/.." && pwd)/var/sadm"
    R5="$S23/r5"; newroot "$R5"
    rm -rf "${R5:?}/var/sadm/install"; mkdir -p "$R5$VS31/pkg" "$R5$VS31/install"
    ln -s "$R5$VS31/pkg" "$R5/var/sadm/pkg"; ln -s "$R5$VS31/install" "$R5/var/sadm/install"
    add "$R5" "$P23"
    check "the host engine installs it" test -f "$R5/var/sadm/pkg/APKG/pkginfo"
    check "  ... keeping the mark in the installed pkginfo" \
        grep -qx 'APKG_ESSENTIAL=yes' "$R5/var/sadm/pkg/APKG/pkginfo"
    C31="$S23/client"; mkdir -p "$C31/var/apkg/cache"
    printf 'repo=%s\ncachedir=%s\nadmin=%s\npkgadd=%s\npkgrm=%s\n' "$S23/stg" \
        "$C31/var/apkg/cache" "$S23/admin" "$HB/pkgadd" "$HB/pkgrm" > "$C31/apkg.conf"
    python3 "$GEN" --packages-conf none "$S23/stg" >"$WORK/t31.gen" 2>&1
    ap31() { fr "$APKGH" -c "$C31/apkg.conf" -R "$R5" "$@" </dev/null >"$WORK/t31.out" 2>&1; }
    ap31 update; check "apkg update from the minted staging root" test $? -eq 0
    ap31 list installed
    check "apkg lists itself essential" grep -q '^apkg .*\[installed .*, essential\]' "$WORK/t31.out"
    ap31 remove apkg; check "apkg remove apkg: rc 5" test $? -eq 5
    check "  ... naming the mark" grep -q 'apkg (pkginst APKG) is essential (APKG_ESSENTIAL=yes)' "$WORK/t31.out"
    ap31 purge apkg; check "apkg purge apkg: rc 5" test $? -eq 5
    check "  ... apkg is still installed, its conf in place" \
        bash -c "test -f '$R5/var/sadm/pkg/APKG/pkginfo' && test -f '$R5/etc/apkg.conf' && test -f '$R5/usr/apkg/bin/apkg'"
    ap31 --force-remove-essential remove apkg
    check "--force-remove-essential removes it: rc 0" test $? -eq 0
    check "  ... and it is gone" test ! -e "$R5/var/sadm/pkg/APKG"
else
    echo "  skip- APKG self-removal checks (T23 did not run or no host apkg)"
fi
# build-packages.sh --eng gates the roll with scan060.py, which needs an m68k objdump
if [ -x "$HB/pkgmk" ] && [ -f "$HERE/../../../heirloom/build-amix/bin/pkgadd" ] &&
   { command -v m68k-linux-gnu-objdump || command -v m68k-elf-objdump ||
     command -v m68k-cbm-sysv4-objdump; } >/dev/null 2>&1; then
    S31="$WORK/t31"; mkdir -p "$S31"
    bash "$BP" --eng "$S31/stg" >"$WORK/t31.eng" 2>&1
    check "build-packages.sh --eng mints into a scratch staging root" test $? -eq 0
    check "the minted APKGENG says where its source is, as a file and as its notice" \
        bash -c "f=\$(ls '$S31'/stg/*/APKGENG-*.pkg | head -1); grep -aq '/usr/apkg/doc/SOURCE' \"\$f\" && grep -aq '1 i copyright' \"\$f\" && grep -aq 'github.com/amigaux/amix' \"\$f\""
    check "the minted APKGENG pkginfo says APKG_ESSENTIAL=yes" \
        grep -aqx 'APKG_ESSENTIAL=yes' "$(ls "$S31"/stg/*/APKGENG-*.pkg 2>/dev/null | head -1)"
else
    echo "  skip- APKGENG mark check (host pkgmk, heirloom/build-amix or an m68k objdump missing)"
fi

# --------------------------------------------------------------- T32 ----
# BASEDIR in pkginfo: the stock /usr/sbin/pkgadd refuses such a package
# (rc 5, "requires a base directory") with the admin files apkg gives it
# (emulated, 2026-10-31 and 2026-12-11), so gen-catalog warns and says whether
# the package needs it.  The entry is catalogued either way.
echo "T32: a package with BASEDIR draws a warning"
if [ -x "$HB/pkgmk" ] && [ -x "$HB/pkgtrans" ]; then
    S32="$WORK/t32"; mkdir -p "$S32/stg" "$S32/src"
    echo hi > "$S32/src/hello"
    mint32() {  # mint32 <PKG> <basedir|-> <object path>
        { printf 'PKG=%s\nNAME=%s\nVERSION=1.0\nARCH=Amiga\nCATEGORY=application\nCLASSES=none\n' "$1" "$1"
          [ "$2" != - ] && echo "BASEDIR=$2"; } > "$S32/pkginfo.$1"
        printf 'i pkginfo=%s\nf none %s=%s 0644 root bin\n' "$S32/pkginfo.$1" "$3" "$S32/src/hello" \
            > "$S32/prototype.$1"
        rm -rf "${S32:?}/spool.${1:?}"; mkdir -p "$S32/spool.$1"
        ( cd "$S32" && "$HB/pkgmk" -o -d "$S32/spool.$1" -f "prototype.$1" && \
          "$HB/pkgtrans" -s "$S32/spool.$1" "$S32/stg/$1-1.0.pkg" "$1" ) >>"$WORK/t32.mk" 2>&1
    }
    mint32 BDABS / /opt/bdabs/hello
    mint32 BDREL /opt bdrel/hello
    mint32 BDNONE - /opt/bdnone/hello
    python3 "$GEN" "$S32/stg" >/dev/null 2>"$WORK/t32.err"
    check "gen-catalog rc 0" test $? -eq 0
    check "BASEDIR with absolute paths: warned, drop it" \
        grep -q "warning: BDABS-1.0.pkg: pkginfo BASEDIR='/': the stock /usr/sbin/pkgadd refuses .*every object path is absolute: drop BASEDIR" "$WORK/t32.err"
    check "BASEDIR with a relative path: warned, it needs it" \
        grep -q "warning: BDREL-1.0.pkg: pkginfo BASEDIR='/opt': .*it has relative paths, which need it" "$WORK/t32.err"
    check "no BASEDIR: no warning" bash -c "! grep -q BDNONE '$WORK/t32.err'"
    check "all three are catalogued" \
        test "$(grep -c '^bd' "$S32/stg/catalog")" = 3
else
    echo "  skip- BASEDIR warning checks (host pkgmk/pkgtrans missing: heirloom/build-host.sh)"
fi

# ---------------------------------------------------------------- T33 ----
# A kernel row's kbootset= (C2-2 v6 section 1.2): the lowest kbootset version
# that composes a generation with it, from the sidecar's kbootset-min= (C2-3
# v10), else from a kbootset.conf line for that name and version (either conf
# layer); the two differing refuse the package; neither, no key.
echo "T33: a kernel row's kbootset= from the sidecar or kbootset.conf"
S33="$WORK/t33"; mkdir -p "$S33"
kpkg33() {   # kpkg33 <dir> <sidecar extra line or ""> : a staging root with the T25 kernel
    mkdir -p "$1/src/stand/k46" "$1/stg/kernel"
    cp "$S25/src/stand/k46/unix" "$1/src/stand/k46/unix"
    sidecar25 "$1/src/stand/k46/kabi"
    [ -z "$2" ] || printf '%s\n' "$2" >> "$1/src/stand/k46/kabi"
    printf 'DIR /stand\nDIR /stand/k46\nCOPY /stand/k46/unix %s\nCOPY /stand/k46/kabi %s\n' \
        "$1/src/stand/k46/unix" "$1/src/stand/k46/kabi" |
        python3 "$MKDS" "$1/stg/kernel/KERNKD60-1.1.0.pkg" KERNKD60 1.1.0
    printf 'KERNKD60: kernel-kd060a\n' > "$1/stg/names.conf"
}
krow33() { grep '^#kpkg kernel-kd060a ' "$1/stg/catalog"; }
KBV=1.1.0.261101-34
kpkg33 "$S33/a" "kbootset-min=$KBV"
python3 "$GEN" "$S33/a/stg" >/dev/null 2>&1
check "sidecar kbootset-min=: the row says kbootset= after pin=" \
    bash -c "grep -q '^#kpkg kernel-kd060a 1.1.0 role=kernel line=k46 kabi=static pin=$KITPIN kbootset=$KBV size=' '$S33/a/stg/catalog'"
kpkg33 "$S33/b" ""
printf '# a comment\nkernel-kd060a   1.1.0: %s\nkernel-kd060a 1.0.9: 9.9\n' "$KBV" > "$S33/b/stg/kbootset.conf"
python3 "$GEN" "$S33/b/stg" >/dev/null 2>&1
check "no sidecar key: the staging root's kbootset.conf line for that version (spacing normalised)" \
    bash -c "krow() { grep '^#kpkg kernel-kd060a ' '$S33/b/stg/catalog'; }; krow | grep -q ' kbootset=$KBV '"
kpkg33 "$S33/c" ""
mkdir -p "$S33/c/conf"; printf 'kernel-kd060a 1.1.0: %s\n' "$KBV" > "$S33/c/conf/kbootset.conf"
python3 "$GEN" --packages-conf "$S33/c/conf" "$S33/c/stg" >/dev/null 2>&1
check "the packages-conf layer's kbootset.conf counts the same" \
    bash -c "grep '^#kpkg kernel-kd060a ' '$S33/c/stg/catalog' | grep -q ' kbootset=$KBV '"
kpkg33 "$S33/d" "kbootset-min=$KBV"
printf 'kernel-kd060a 1.1.0: 1.1.0.261031-33\n' > "$S33/d/stg/kbootset.conf"
python3 "$GEN" "$S33/d/stg" >/dev/null 2>"$WORK/t33d.err"
check "sidecar and kbootset.conf differ: the kernel package is refused" \
    bash -c "! grep -q '^#kpkg kernel-kd060a ' '$S33/d/stg/catalog'"
check "... and the refusal names both values" \
    grep -q "sidecar kbootset-min=$KBV, kbootset.conf says 1.1.0.261031-33" "$WORK/t33d.err"
kpkg33 "$S33/e" "kbootset-min=$KBV"
printf 'kernel-kd060a 1.1.0: %s\n' "$KBV" > "$S33/e/stg/kbootset.conf"
python3 "$GEN" "$S33/e/stg" >/dev/null 2>&1
check "sidecar and kbootset.conf agree: one kbootset= key" \
    test "$(grep '^#kpkg kernel-kd060a ' "$S33/e/stg/catalog" | grep -o 'kbootset=' | wc -l)" = 1
kpkg33 "$S33/f" ""
printf 'kernel-kd060a 1.0.9: %s\nother 1.1.0: %s\n' "$KBV" "$KBV" > "$S33/f/stg/kbootset.conf"
python3 "$GEN" "$S33/f/stg" >/dev/null 2>&1
check "neither (a conf line for another version or name): no kbootset= key" \
    bash -c "grep -q '^#kpkg kernel-kd060a ' '$S33/f/stg/catalog' && ! grep '^#kpkg kernel-kd060a ' '$S33/f/stg/catalog' | grep -q kbootset="
kpkg33 "$S33/g" "kbootset-min="
python3 "$GEN" "$S33/g/stg" >/dev/null 2>"$WORK/t33g.err"
check "an empty sidecar kbootset-min= refuses the package" \
    bash -c "! grep -q '^#kpkg kernel-kd060a ' '$S33/g/stg/catalog' && grep -q 'unusable kbootset-min=' '$WORK/t33g.err'"
check "the shipped kernel/conf/kbootset.conf is gen-catalog's format" \
    python3 -c "
import sys, re
base = 0
for n, l in enumerate(open(sys.argv[1]), 1):
    l = l.strip()
    if not l or l.startswith('#'): continue
    k, v = l.split(':', 1)
    if k.strip() == 'module-floor-base':
        base += 1
        assert re.match(r'^\d+\.\d+\.\d+\.\d{6}-\d+$', v.strip()), (n, l)
        continue
    assert len(k.split()) == 2 and len(v.split()) == 1, (n, l)
assert base <= 1, 'more than one module-floor-base line'
" "$HERE/../../../../../kernel/conf/kbootset.conf"
kpkg33 "$S33/h" "kbootset-min=$KBV"
printf 'module-floor-base: 1.1.0.261114-45\n' > "$S33/h/stg/kbootset.conf"
python3 "$GEN" --kbootset-table none "$S33/h/stg" >/dev/null 2>&1
check "module-floor-base: a kernel row keeps its kbootset= even at or below it" \
    bash -c "grep '^#kpkg kernel-kd060a ' '$S33/h/stg/catalog' | grep -q ' kbootset=$KBV '"

# ---------------------------------------------------------------- T33l ---
# A kernel row's loader keys (C2-2): from the sidecar's loader-min=, memcap=
# and idmap=, !loader-min=<n> (mandatory) and loader-gain=<n> (plain), each
# written only above --loader-base (default 4).
echo "T33l: a kernel row's !loader-min= and loader-gain= from the sidecar"
lrow() {   # lrow <name> <sidecar extra lines> [gen-catalog options]: the row's keys after pin=
    kpkg33 "$S33/$1" "$2"
    python3 "$GEN" ${3-} "$S33/$1/stg" >/dev/null 2>"$WORK/t33l-$1.err"
    krow33 "$S33/$1" | sed -e 's/^.* pin=[^ ]*//' -e 's/ size=.*$//'
}
check "no memcap= or idmap=: the row as before" \
    test "$(lrow l0 '')" = ""
check "memcap= at 1 GiB with idmap=0x80000000: loader-gain=5 only (the floor, 4, is the base)" \
    test "$(lrow l1 "$(printf 'memcap=0x20000000\nidmap=0x80000000')")" = " loader-gain=5"
check "memcap= above 1 GiB: !loader-min=5, and no loader-gain= at the floor" \
    test "$(lrow l2 "$(printf 'memcap=0x60000000\nidmap=0x80000000')")" = " !loader-min=5"
check "--loader-base 3: memcap= alone gives !loader-min=4" \
    test "$(lrow l3 'memcap=0x20000000' '--loader-base 3')" = " !loader-min=4"
check "--loader-base 3 with idmap=0x80000000: !loader-min=4 loader-gain=5" \
    test "$(lrow l4 "$(printf 'memcap=0x20000000\nidmap=0x80000000')" '--loader-base 3')" = " !loader-min=4 loader-gain=5"
check "the keys follow kbootset=" \
    test "$(lrow l5 "$(printf 'kbootset-min=%s\nmemcap=0x60000000' "$KBV")")" = " kbootset=$KBV !loader-min=5"
lrow l6 'memcap=1G' >/dev/null
check "an unusable memcap= refuses the package" \
    bash -c "! grep -q '^#kpkg kernel-kd060a ' '$S33/l6/stg/catalog' && grep -q 'unusable memcap=' '$WORK/t33l-l6.err'"

# ---------------------------------------------------------------- T33c ---
# cpu= (C3-3 section 3.4): a list naming a CPU outside the line's own needs
# loader 6 (an older loader boots a k30 generation on a 68030 only), so the
# row's !loader-min= is at least 6; a list within the line's own, a shorter
# one included, raises nothing; the higher of it and memcap='s wins; a list
# kbootset's gate 2 refuses SKIPs the kernel.
echo "T33c: a kernel row's !loader-min= from the sidecar's cpu="
lrow30() { # lrow30 <name> <sidecar extra lines>: the same for a k30 kernel
    mkdir -p "$S33/$1/src/stand/k30" "$S33/$1/stg/kernel"
    cp "$S25/src/stand/k46/unix" "$S33/$1/src/stand/k30/unix"
    sidecar25 "$S33/$1/src/stand/k30/kabi"
    sed -i -e 's/^line=k46$/line=k30/' -e "s/^loader-min=1\$/loader-min=${LMIN:-1}/" \
        "$S33/$1/src/stand/k30/kabi"
    [ -z "$2" ] || printf '%s\n' "$2" >> "$S33/$1/src/stand/k30/kabi"
    printf 'DIR /stand\nDIR /stand/k30\nCOPY /stand/k30/unix %s\nCOPY /stand/k30/kabi %s\n' \
        "$S33/$1/src/stand/k30/unix" "$S33/$1/src/stand/k30/kabi" |
        python3 "$MKDS" "$S33/$1/stg/kernel/KERNKD30-1.1.0.pkg" KERNKD30 1.1.0
    printf 'KERNKD30: kernel-kd030a\n' > "$S33/$1/stg/names.conf"
    python3 "$GEN" "$S33/$1/stg" >/dev/null 2>"$WORK/t33c-$1.err"
    grep '^#kpkg kernel-kd030a ' "$S33/$1/stg/catalog" |
        sed -e 's/^.* pin=[^ ]*//' -e 's/ size=.*$//'
}
check "k30 without cpu=: the row as before" test "$(lrow30 c0 '')" = ""
check "k30 row says line=k30" \
    bash -c "grep -q '^#kpkg kernel-kd030a 1.1.0 role=kernel line=k30 ' '$S33/c0/stg/catalog'"
check "k30 cpu=68030 (the line's own): nothing" test "$(lrow30 c1 'cpu=68030')" = ""
check "k30 cpu=68030 68040 68060: !loader-min=6" \
    test "$(lrow30 c2 'cpu=68030 68040 68060')" = " !loader-min=6"
check "k30 cpu=68040 (none of the line's own): !loader-min=6" \
    test "$(lrow30 c3 'cpu=68040')" = " !loader-min=6"
check "k30 cpu= outside with memcap= above 1 GiB (5): 6 wins" \
    test "$(lrow30 c4 "$(printf 'memcap=0x60000000\ncpu=68030 68040 68060')")" = " !loader-min=6"
check "k30 cpu= outside with loader-min=7 (the sidecar's own): 7 wins" \
    test "$(LMIN=7 lrow30 c5 'cpu=68030 68060')" = " !loader-min=7"
check "k30 cpu= of the line with memcap= above 1 GiB: memcap's 5" \
    test "$(lrow30 c6 "$(printf 'memcap=0x60000000\ncpu=68030')")" = " !loader-min=5"
check "k30 cpu= outside with idmap=0x80000000: no loader-gain= at or below 6" \
    test "$(lrow30 c7 "$(printf 'memcap=0x20000000\nidmap=0x80000000\ncpu=68030 68040')")" = " !loader-min=6"
check "k46 cpu=68040 68060 (the line's own): nothing" \
    test "$(lrow c8 'cpu=68040 68060')" = ""
check "k46 cpu=68040 (a shorter list): nothing" test "$(lrow c9 'cpu=68040')" = ""
check "k46 cpu=68030 68040 68060: !loader-min=6" \
    test "$(lrow c10 'cpu=68030 68040 68060')" = " !loader-min=6"
check "k46 cpu= outside with memcap= at 1 GiB (4): 6 wins" \
    test "$(lrow c11 "$(printf 'memcap=0x40000000\ncpu=68030 68040 68060')")" = " !loader-min=6"
for c in "c12 " "c13 68030  68040" "c14 68040 68030" "c15 68030 68030" "c16 68020" "c17 68030,68040"; do
    n=${c%% *} v=${c#* }
    lrow30 "$n" "cpu=$v" >/dev/null
    check "k30 cpu='$v' is refused, the package SKIPped" \
        bash -c "! grep -q '^#kpkg kernel-kd030a ' '$S33/$n/stg/catalog' 2>/dev/null && grep -q 'unusable cpu=' '$WORK/t33c-$n.err'"
done

# ---------------------------------------------------------------- T33k ---
# A kernel row's kabi-min= (C2-2): copied from the sidecar as it is, on a
# module kernel's row only when the sidecar has it; anything but a tag of
# the kernel's own family and major at or below its kabi SKIPs the kernel.
echo "T33k: a kernel row's kabi-min= from the sidecar"
krowk() {  # krowk <name> <kabi> <sidecar extra or "">: the row's keys after pin=
    kpkg33 "$S33/$1" ""
    sed -i "s/^kabi=static\$/kabi=$2/" "$S33/$1/src/stand/k46/kabi"
    [ -z "$3" ] || printf '%s\n' "$3" >> "$S33/$1/src/stand/k46/kabi"
    printf 'DIR /stand\nDIR /stand/k46\nCOPY /stand/k46/unix %s\nCOPY /stand/k46/kabi %s\n' \
        "$S33/$1/src/stand/k46/unix" "$S33/$1/src/stand/k46/kabi" |
        python3 "$MKDS" "$S33/$1/stg/kernel/KERNKD60-1.1.0.pkg" KERNKD60 1.1.0
    python3 "$GEN" "$S33/$1/stg" >/dev/null 2>"$WORK/t33k-$1.err"
    krow33 "$S33/$1" | sed -e 's/^.* pin=[^ ]*//' -e 's/ size=.*$//'
}
check "a module kernel without kabi-min=: the row as before" test "$(krowk k0 k46.1.2 '')" = ""
check "kabi-min=k46.1.1 under kabi k46.1.2: written after the other keys" \
    test "$(krowk k1 k46.1.2 'kabi-min=k46.1.1')" = " kabi-min=k46.1.1"
check "kabi-min= equal to the kabi" test "$(krowk k2 k46.1.2 'kabi-min=k46.1.2')" = " kabi-min=k46.1.2"
for c in "k3 k46.1.3" "k4 k46.2.0" "k5 k30.1.1" "k6 k46.1"; do
    set -- $c
    krowk $1 k46.1.2 "kabi-min=$2" >/dev/null
    check "kabi-min=$2 under kabi k46.1.2 SKIPs the kernel, in kbootset's words" \
        bash -c "! grep -q '^#kpkg kernel-kd060a ' '$S33/$1/stg/catalog' 2>/dev/null && grep -q \"the kernel's sidecar says kabi-min=$2, not a tag of its kabi k46.1.2 at or below it\" '$WORK/t33k-$1.err'"
done
krowk k7 k46.1.2 "$(printf 'kabi-min=k46.1.0\nkabi-min=k46.1.2')" >/dev/null
check "the first kabi-min= line wins, as for every sidecar key" \
    bash -c "grep '^#kpkg kernel-kd060a ' '$S33/k7/stg/catalog' | grep -q ' kabi-min=k46.1.0 '"

# ---------------------------------------------------------------- T33p ---
# A kernel-space row's !deps= (C2-2 §1.5): from the package's own pkginfo
# APKG_DEPS, else deps.conf for a package without one; the two disagreeing,
# a malformed floor or a package needing itself SKIPs it; gen-catalog says
# which source it used.  Rows without either are as before.
echo "T33p: a kernel-space row's !deps= from APKG_DEPS or deps.conf"
kdeps() {  # kdeps <name> <APKG_DEPS or ""> <deps.conf line or "">: the row's keys after pin=
    kpkg33 "$S33/$1" ""
    { printf 'DIR /stand\nDIR /stand/k46\nCOPY /stand/k46/unix %s\nCOPY /stand/k46/kabi %s\n' \
        "$S33/$1/src/stand/k46/unix" "$S33/$1/src/stand/k46/kabi"
      [ -z "$2" ] || printf 'PKGINFO APKG_DEPS=%s\n' "$2"; } |
        python3 "$MKDS" "$S33/$1/stg/kernel/KERNKD60-1.1.0.pkg" KERNKD60 1.1.0
    [ -z "$3" ] || printf '%s\n' "$3" > "$S33/$1/stg/deps.conf"
    python3 "$GEN" "$S33/$1/stg" >"$WORK/t33p-$1.out" 2>"$WORK/t33p-$1.err"
    krow33 "$S33/$1" 2>/dev/null | sed -e 's/^.* pin=[^ ]*//' -e 's/ size=.*$//'
}
check "neither: the row as before" test "$(kdeps p0 '' '')" = ""
check "pkginfo APKG_DEPS=amix-base>=1.0-46: !deps= after the other keys" \
    test "$(kdeps p1 'amix-base>=1.0-46' '')" = " !deps=amix-base>=1.0-46"
check "  ... and gen-catalog names the source" \
    grep -qx "gen-catalog: kernel-kd060a 1.1.0: !deps=amix-base>=1.0-46, from its pkginfo APKG_DEPS" "$WORK/t33p-p1.out"
check "deps.conf alone (catalog name): the row takes it" \
    test "$(kdeps p2 '' 'kernel-kd060a: amix-base>=1.0-46')" = " !deps=amix-base>=1.0-46"
check "  ... and says so" grep -q "!deps=amix-base>=1.0-46, from its deps.conf$" "$WORK/t33p-p2.out"
check "both, the same (spacing normalised): taken" \
    test "$(kdeps p3 'amix-base>=1.0-46' 'KERNKD60: amix-base>=1.0-46 ')" = " !deps=amix-base>=1.0-46"
kdeps p4 'amix-base>=1.0-46' 'kernel-kd060a: amix-base>=1.0-45' >/dev/null
check "both, differing: the kernel is SKIPped, both named" \
    bash -c "! grep -q '^#kpkg kernel-kd060a ' '$S33/p4/stg/catalog' 2>/dev/null && grep -q 'pkginfo APKG_DEPS=amix-base>=1.0-46, deps.conf says amix-base>=1.0-45' '$WORK/t33p-p4.err'"
kdeps p5 'amix-base>1.0-46' '' >/dev/null
check "a malformed floor SKIPs it" \
    bash -c "! grep -q '^#kpkg kernel-kd060a ' '$S33/p5/stg/catalog' 2>/dev/null && grep -q \"a floor is written 'name>=version'\" '$WORK/t33p-p5.err'"
kdeps p6 'kernel-kd060a' '' >/dev/null
check "a package needing itself SKIPs it" \
    bash -c "! grep -q '^#kpkg kernel-kd060a ' '$S33/p6/stg/catalog' 2>/dev/null && grep -q 'depends on itself' '$WORK/t33p-p6.err'"
check "APKG_DEPS=none: no key" test "$(kdeps p7 'none' '')" = ""

# ---------------------------------------------------------------- T34 ----
# assemble-release.py: one release tree from make dist's userland and kspace
# outputs, APKG/APKGENG and the stock datastreams its lock names; every
# published version stays (older rows in a block every apkg skips).  Toy
# datastreams by the host pkgmk; the scanners and release-check are
# stand-ins (scan060 has its own block, T22); apkg itself reads every tree.
echo "T34: assemble-release.py writes one release tree"
AR="$HERE/../assemble-release.py"
S34="$WORK/t34"
if [ -x "$HB/pkgmk" ] && [ -x "$HB/pkgtrans" ] && [ -x "$APKGH" ] &&
   command -v m68k-linux-gnu-as >/dev/null 2>&1 && command -v m68k-linux-gnu-ld >/dev/null 2>&1; then
    mkdir -p "$S34/src" "$S34/ul/pkgs" "$S34/ks/pkgs" "$S34/ap" "$S34/st" "$S34/bin"
    toy34() {   # toy34 <PKG> <VERSION> <out.pkg> [payload word] [ELF to ship as /opt/<PKG>.elf] [pkginfo line]
        printf 'PKG=%s\nNAME=%s toy\nVERSION=%s\nARCH=Amiga\nCATEGORY=system\n%s\n' "$1" "$1" "$2" "${6:-}" > "$S34/pkginfo"
        echo "${4:-$1-$2}" > "$S34/src/f"
        printf 'i pkginfo=%s\nd none /opt 0755 root sys\nf none /opt/%s=%s 0644 root sys\n' \
            "$S34/pkginfo" "$1" "$S34/src/f" > "$S34/proto"
        [ -z "${5:-}" ] || printf 'f none /opt/%s.elf=%s 0755 root sys\n' "$1" "$5" >> "$S34/proto"
        rm -rf "${S34:?}/spool"; mkdir -p "$S34/spool"
        "$HB/pkgmk" -o -d "$S34/spool" -f "$S34/proto" >/dev/null 2>&1 &&
            "$HB/pkgtrans" -s "$S34/spool" "$3" "$1" >/dev/null 2>&1
    }
    cpconf34() { for c in deps names cats descs; do cp "$HERE/../$c.conf" "$1/"; done; }
    # two m68k ELFs: a period one, and one whose .comment names GCC 14
    printf '\t.text\n\t.globl _start\n_start:\tmulsl #10,%%d0\n\trts\n' > "$S34/p.s"
    { cat "$S34/p.s"; printf '\t.section .comment\n\t.string "GCC: (GNU) 14.2.0"\n'; } > "$S34/g.s"
    for e in p g; do
        m68k-linux-gnu-as -m68020 -o "$S34/$e.o" "$S34/$e.s" && m68k-linux-gnu-ld -e _start -o "$S34/$e.elf" "$S34/$e.o"
    done
    # userland: make dist's catalogs step (gen-catalog with the conf layers)
    toy34 zlibt 1.0 "$S34/ul/pkgs/zlibt-1.0.pkg" "" "$S34/p.elf"
    toy34 ufst 1.0 "$S34/ul/pkgs/ufst-1.0.pkg" "" "" "APKG_FSTYPE=ufs"   # gen-catalog's #ext fstype block
    cpconf34 "$S34/ul/pkgs"
    python3 "$GEN" --packages-conf none -o "$S34/ul" "$S34/ul/pkgs" >/dev/null 2>&1
    # kspace: an ordinary row and a #kpkg line
    toy34 ktool 1.0 "$S34/ks/pkgs/ktool-1.0.pkg" "" "$S34/g.elf"
    toy34 kmod46 1.0 "$S34/ks/pkgs/kmod46-1.0.pkg"
    {   echo "#apkg-catalog 1"
        echo "ktool|1.0|ktool|ktool-1.0.pkg|$(md5sum < "$S34/ks/pkgs/ktool-1.0.pkg" | cut -c1-32)|$(wc -c < "$S34/ks/pkgs/ktool-1.0.pkg")|none|system|toy"
        echo "#ext kpkg 1"
        echo "#kpkg kmod-k46 1.0 role=module line=k46 kabi=k46.1.0 pin=gcc-x size=$(wc -c < "$S34/ks/pkgs/kmod46-1.0.pkg") sha256=$(sha256sum < "$S34/ks/pkgs/kmod46-1.0.pkg" | cut -c1-64) file=kmod46-1.0.pkg pkginst=kmod46"
        echo "#end kpkg"; } > "$S34/ks/catalog"
    printf '%s  catalog\n' "$(md5sum < "$S34/ks/catalog" | cut -c1-32)" > "$S34/ks/catalog.md5"
    toy34 APKG 0.3.36 "$S34/ap/APKG-0.3.36.pkg"
    toy34 APKGENG 1.12.6 "$S34/ap/APKGENG-1.12.6.pkg"
    md5sum < "$S34/ap/APKG-0.3.36.pkg" | cut -c1-32 > "$S34/ap/APKG-0.3.36.pkg.md5"
    toy34 core 2.1 "$S34/st/core-2.1.pkg" "" "$S34/p.elf"
    f="$S34/st/core-2.1.pkg"
    printf '# toy lock\ncore-2.1.pkg %s %s %s\n' "$(wc -c < "$f")" "$(md5sum < "$f" | cut -c1-32)" \
        "$(sha256sum < "$f" | cut -c1-64)" > "$S34/stock.lock"
    # the scanners run as `python3 -I <path>`: the stand-ins are Python.
    # scan060: a hit (exit 2) on an ELF whose path holds $SCAN_HIT;
    # scan060-g14: exit $G14_RC for a verdict, $G14X_RC for --explain
    printf 'import os, sys\nopen("%s/scan.log", "a").write(" ".join(sys.argv[1:]) + "\\n")\nh = os.environ.get("SCAN_HIT")\nsys.exit(2 if h and any(h in x for x in sys.argv[1:]) else 0)\n' \
        "$S34" > "$S34/bin/scan060"
    printf 'import os, sys\nopen("%s/g14.log", "a").write("AMIX_SYSROOT=" + os.environ.get("AMIX_SYSROOT", "") + " " + " ".join(sys.argv[1:]) + "\\n")\nsys.exit(int(os.environ.get("G14X_RC" if "--explain" in sys.argv else "G14_RC", "0")))\n' \
        "$S34" > "$S34/bin/scan060-g14"
    mkdir -p "$S34/sysroot/usr/lib" "$S34/nolib"
    printf '#!/bin/sh\necho "$@" >> %s/rc.log\nexit ${RC_RC:-0}\n' "$S34" > "$S34/bin/release-check"
    chmod +x "$S34/bin/scan060" "$S34/bin/release-check"
    : > "$S34/rom"; : > "$S34/pat"
    ar34() {    # ar34 <out> [extra flags]: assemble with the toy inputs
        local o="$1"; shift
        python3 "$AR" --userland "$S34/ul" --kspace "$S34/ks" --apkg "$S34/ap" \
            --stock "$S34/st" --stock-lock "$S34/stock.lock" --release 1.1 --out "$o" \
            --scan060 "$S34/bin/scan060" --scan060-g14 "$S34/bin/scan060-g14" --sysroot "$S34/sysroot" \
            --release-check "$S34/bin/release-check" \
            --rom-register "$S34/rom" --private-patterns "$S34/pat" --apkg-bin "$APKGH" "$@"
    }
    ar34 "$S34/out/1.1" >"$WORK/t34.a" 2>&1
    check "a clean assembly: rc 0" test $? -eq 0
    C34="$S34/out/1.1/catalog"
    check "  ... one catalog: userland, kspace, base/ and stock/ rows, the kpkg line" \
        bash -c "grep -q '^zlibt|1.0|' '$C34' && grep -q '^ktool|' '$C34' && grep -q '^apkg|0.3.36|APKG|base/APKG-0.3.36.pkg|' '$C34' && grep -q '^apkgeng|1.12.6|' '$C34' && grep -q '|stock/core-2.1.pkg|' '$C34' && grep -q '^#kpkg kmod-k46 1.0 ' '$C34'"
    check "  ... every file at pkgs/<filename>, byte for byte" \
        bash -c "cmp -s '$S34/ap/APKG-0.3.36.pkg' '$S34/out/1.1/pkgs/base/APKG-0.3.36.pkg' && cmp -s '$S34/st/core-2.1.pkg' '$S34/out/1.1/pkgs/stock/core-2.1.pkg' && cmp -s '$S34/ks/pkgs/kmod46-1.0.pkg' '$S34/out/1.1/pkgs/kmod46-1.0.pkg' && test ! -e '$S34/out/1.1/pkgs/deps.conf'"
    check "  ... the userland catalog's fstype block is carried, after the rows and before the kpkg block" \
        bash -c "grep -A1 -x '#ext fstype 1' '$C34' | grep -qx '#fstype ufst ufs' && test \$(grep -n -x '#ext fstype 1' '$C34' | cut -d: -f1) -gt \$(grep -n '^zlibt|' '$C34' | cut -d: -f1) && test \$(grep -n -x '#ext fstype 1' '$C34' | cut -d: -f1) -lt \$(grep -n -x '#ext kpkg 1' '$C34' | cut -d: -f1)"
    # the installed sizes: gen-catalog --isize's, the install CD's way
    mkdir -p "$S34/gi"; python3 "$GEN" --isize --packages-conf none -o "$S34/gi" "$S34/ul/pkgs" >/dev/null 2>&1
    check "  ... an #isize line for every live ordinary row, none for the #kpkg entry" \
        bash -c "test \$(grep -c '^[^#]' '$C34') = \$(grep -c '^#isize ' '$C34') && ! grep -q '^#isize kmod-k46 ' '$C34' && grep -q '^#isize core [0-9]' '$C34' && grep -q '^#isize apkg [0-9]' '$C34'"
    check "  ... each one what gen-catalog --isize writes for the same datastream" \
        bash -c "for n in zlibt ufst; do grep -qx \"\$(grep \"^#isize \$n \" '$S34/gi/catalog')\" '$C34' || exit 1; done"
    check "  ... in gen-catalog's order: entries, isize, fstype, kpkg" \
        bash -c "a=\$(grep -n -x '#ext isize 1' '$C34' | cut -d: -f1); b=\$(grep -n -x '#ext fstype 1' '$C34' | cut -d: -f1); test -n \"\$a\" && test \"\$a\" -lt \"\$b\""
    check "  ... catalog.md5 is the catalog's" \
        test "$(cut -c1-32 "$S34/out/1.1/catalog.md5")" = "$(md5sum < "$C34" | cut -c1-32)"
    check "  ... apkg reads it as one repository" \
        grep -q "apkg reads the tree: catalog updated: 6 packages, 1 kernel-space" "$WORK/t34.a"
    check "  ... the period ELF went to scan060.py, the GCC 14 one to scan060-g14.py (and scan060.py)" \
        bash -c "grep -q 'zlibt.elf' '$S34/scan.log' && grep -q 'ktool.elf' '$S34/g14.log' && grep -q 'ktool.elf' '$S34/scan.log' && ! grep -q 'zlibt.elf' '$S34/g14.log' && ! grep -q -- '--explain' '$S34/g14.log'"
    check "  ... scan060-g14.py ran with the given sysroot as AMIX_SYSROOT" \
        bash -c "grep 'ktool.elf' '$S34/g14.log' | grep -q '^AMIX_SYSROOT=$S34/sysroot '"
    check "  ... no stock/ ELF and no #kpkg file was scanned" \
        bash -c "! grep -q 'core.elf\|kmod46' '$S34/scan.log' '$S34/g14.log'"
    check "  ... a package with no ELF (APKG here) is no failure" \
        grep -q "68060 scan: 5 package(s), 1 period ELF(s), 1 GCC 14 ELF(s): clean" "$WORK/t34.a"
    : > "$S34/g14.log"
    SCAN_HIT=ktool.elf ar34 "$S34/outx/1.1" >"$WORK/t34.x" 2>&1
    check "scan060.py hits on a GCC 14 ELF that scan060-g14.py explains: rc 0" \
        bash -c "test $? -eq 0 && grep -q -- '--explain .*ktool.elf.scan060 .*ktool.elf' '$S34/g14.log'"
    check "  ... release-check got the register, the patterns and the tree" \
        grep -q -- "--rom-register $S34/rom --private-patterns $S34/pat $S34/out/1.1.tmp" "$S34/rc.log"
    (umask 077; TZ=Pacific/Kiritimati ar34 "$S34/out2/1.1" >/dev/null 2>&1)
    check "reproducible: another umask and TZ write the same tree, modes too" \
        bash -c "diff -r '$S34/out/1.1' '$S34/out2/1.1' >/dev/null && diff <(cd '$S34/out/1.1' && find . -printf '%m %p\n' | sort) <(cd '$S34/out2/1.1' && find . -printf '%m %p\n' | sort) >/dev/null"
    ar34 "$S34/out/1.1" >/dev/null 2>&1
    check "an existing tree this run writes again: rc 0" test $? -eq 0
    printf 'x' >> "$S34/out2/1.1/catalog"
    ar34 "$S34/out2/1.1" >"$WORK/t34.ex" 2>&1
    check "an existing tree that differs: refused, rc 1" \
        bash -c "test $? -eq 1 && grep -q 'is not what this run writes' '$WORK/t34.ex'"

    t34no() {   # t34no <rc> <description> <stderr text> [ar34 flags]: refused, nothing written
        local want="$1" desc="$2" text="$3"; shift 3
        rm -rf "${S34:?}/no"
        ar34 "$S34/no/1.1" "$@" >"$WORK/t34.no" 2>&1
        local rc=$?
        if [ "$rc" -eq "$want" ] && grep -q -- "$text" "$WORK/t34.no" && [ ! -e "$S34/no/1.1" ] && [ ! -e "$S34/no/1.1.tmp" ]; then
            ok "$desc"
        else
            bad "$desc (rc $rc)"; sed 's/^/        /' "$WORK/t34.no" | tail -4
        fi
    }
    cp "$S34/ks/catalog.md5" "$S34/ks.md5"; echo "00000000000000000000000000000000  catalog" > "$S34/ks/catalog.md5"
    t34no 1 "an input whose catalog.md5 differs: refused" "kspace: catalog md5"
    cp "$S34/ks.md5" "$S34/ks/catalog.md5"
    cp "$S34/ks/pkgs/kmod46-1.0.pkg" "$S34/kmod.save"; echo tampered > "$S34/ks/pkgs/kmod46-1.0.pkg"
    t34no 1 "a #kpkg file whose bytes differ: refused" "kmod-k46 1.0: kmod46-1.0.pkg is"
    cp "$S34/kmod.save" "$S34/ks/pkgs/kmod46-1.0.pkg"
    cp "$S34/ul/pkgs/zlibt-1.0.pkg" "$S34/zl.save"; printf 'x' >> "$S34/ul/pkgs/zlibt-1.0.pkg"
    t34no 1 "a row whose file differs: refused" "zlibt 1.0: zlibt-1.0.pkg is"
    cp "$S34/zl.save" "$S34/ul/pkgs/zlibt-1.0.pkg"
    echo "deadbeefdeadbeefdeadbeefdeadbeef" > "$S34/ap/APKG-0.3.36.pkg.md5"
    t34no 1 "an --apkg file its .md5 sidecar disagrees with: refused" "APKG-0.3.36.pkg.md5 says"
    md5sum < "$S34/ap/APKG-0.3.36.pkg" | cut -c1-32 > "$S34/ap/APKG-0.3.36.pkg.md5"
    mkdir -p "$S34/ul2/pkgs"; cp -r "$S34/ul/pkgs/." "$S34/ul2/pkgs/"; toy34 ktool 2.0 "$S34/ul2/pkgs/ktool-2.0.pkg"
    python3 "$GEN" --packages-conf none -o "$S34/ul2" "$S34/ul2/pkgs" >/dev/null 2>&1
    t34no 1 "one name in two inputs, another version: refused, naming both" \
        "name ktool is in two inputs: ktool 2.0 (userland) and ktool 1.0 (kspace)" --userland "$S34/ul2"
    printf 'zlibt: nosuch\n' > "$S34/ul2/pkgs/deps.conf"; rm -f "${S34:?}/ul2/pkgs/ktool-2.0.pkg"
    python3 "$GEN" --packages-conf none -o "$S34/ul2" "$S34/ul2/pkgs" >/dev/null 2>&1
    t34no 1 "a dependency no live row names: refused" "zlibt 1.0 (userland) depends on nosuch" --userland "$S34/ul2"
    printf 'zlibt: ktool>=2.0\n' > "$S34/ul2/pkgs/deps.conf"
    python3 "$GEN" --packages-conf none -o "$S34/ul2" "$S34/ul2/pkgs" >/dev/null 2>&1
    t34no 1 "a dependency floor above the live row: refused" \
        "zlibt 1.0 (userland) needs ktool 2.0 or newer; the live row is ktool 1.0 (kspace)" --userland "$S34/ul2"
    printf 'zlibt: ktool>=1.0\n' > "$S34/ul2/pkgs/deps.conf"
    python3 "$GEN" --packages-conf none -o "$S34/ul2" "$S34/ul2/pkgs" >/dev/null 2>&1
    ar34 "$S34/out40/1.1" --userland "$S34/ul2" >"$WORK/t34.fl" 2>&1
    check "a floor the live row meets: rc 0, the row keeps 'ktool>=1.0'" \
        bash -c "test $? -eq 0 && grep -q '^zlibt|1.0|.*|ktool>=1.0|' '$S34/out40/1.1/catalog'"
    SCAN_HIT=zlibt.elf t34no 1 "scan060.py finding a hit in a period ELF: refused" "scan060 refused the tree"
    G14_RC=1 t34no 1 "scan060-g14.py finding a hit in a GCC 14 ELF: refused" "scan060-g14 refused the tree"
    G14_RC=3 t34no 1 "scan060-g14.py unable to size a table: refused" "scan060-g14 refused the tree (exit 3)"
    SCAN_HIT=ktool.elf G14X_RC=1 t34no 1 "a scan060.py hit scan060-g14.py cannot explain: refused" \
        "scan060-g14 --explain refused the tree"
    RC_RC=1 t34no 1 "release-check refusing: refused" "release-check refused the tree"
    cp "$S34/ks/catalog" "$S34/ks.cat"
    kmd5() { printf '%s  catalog\n' "$(md5sum < "$S34/ks/catalog" | cut -c1-32)" > "$S34/ks/catalog.md5"; }
    { cat "$S34/ks.cat"; printf '#ext bogus 1\n#bogus ktool 1\n'; } > "$S34/ks/catalog"; kmd5
    t34no 1 "an #ext block of a kind the tool does not know: refused" "a line this tool does not know: #ext bogus 1"
    { cat "$S34/ks.cat"; printf '#ext fstype 1\n#fstype zlibt ufs\n'; } > "$S34/ks/catalog"; kmd5
    t34no 1 "a #fstype line naming a package its catalog does not carry: refused" "#fstype names zlibt, which is not in this catalog"
    { cat "$S34/ks.cat"; printf '#ext fstype 1\n#fstype ktool ufs\n#fstype ktool s5\n'; } > "$S34/ks/catalog"; kmd5
    t34no 1 "two #fstype lines for one package: refused" "a second #fstype line for ktool"
    { cat "$S34/ks.cat"; printf '#ext isize 1\n#isize ktool 1\n'; } > "$S34/ks/catalog"; kmd5
    t34no 1 "an input #isize the datastream does not sum to: refused" "ktool 1.0 (kspace): its catalog says '#isize ktool 1'"
    cp "$S34/ks.cat" "$S34/ks/catalog"; cp "$S34/ks.md5" "$S34/ks/catalog.md5"
    # no sysroot: scan060-g14.py would scan the stock data in .text as code
    AMIX_SYSROOT= t34no 3 "no sysroot (AMIX_SYSROOT unset, no --sysroot): [MISSING], rc 3, naming how to set it" \
        'AMIX_SYSROOT is not set): set AMIX_SYSROOT=$(m68k-elf-gcc -print-sysroot), or pass --sysroot DIR' --sysroot ""
    t34no 3 "a sysroot without usr/lib: [MISSING], rc 3" "AMIX_SYSROOT=$S34/nolib has no usr/lib" --sysroot "$S34/nolib"
    t34no 3 "no release-check: [MISSING], rc 3" "\[MISSING\] assemble-release: release-check" --release-check "$S34/nosuch"
    t34no 3 "no private patterns: [MISSING], rc 3" "\[MISSING\] assemble-release: private patterns" --private-patterns "$S34/nosuch"
    mv "${S34:?}/st/core-2.1.pkg" "${S34:?}/core.save"
    t34no 3 "a stock file the lock names, not there: [MISSING], rc 3" "core-2.1.pkg is not in"
    mv "${S34:?}/core.save" "${S34:?}/st/core-2.1.pkg"
    t34no 3 "no --userland directory: [MISSING], rc 3" "\[MISSING\] assemble-release: --userland" --userland "$S34/nosuch"
    # an empty input and a scan that looked at nothing stop; each of these
    # assembled a tree and printed a clean scan before
    mkdir -p "$S34/e0/pkgs"; echo "#apkg-catalog 1" > "$S34/e0/catalog"
    printf '%s  catalog\n' "$(md5sum < "$S34/e0/catalog" | cut -c1-32)" > "$S34/e0/catalog.md5"
    t34no 1 "an input catalog with no entry: refused" "--kspace: .*catalog has no entry" --kspace "$S34/e0"
    t34no 3 "a release with no stock lock: [MISSING], rc 3" "no stock lock" --stock-lock "$S34/nosuch"
    echo "# nothing" > "$S34/lock0"
    t34no 1 "a stock lock that names nothing: refused" "names no stock package" --stock-lock "$S34/lock0"
    k34() {     # k34 <dir> <PKG>: a catalog of one #kpkg line
        mkdir -p "$1/pkgs"; toy34 "$2" 1.0 "$1/pkgs/$2-1.0.pkg"
        {   echo "#apkg-catalog 1"; echo "#ext kpkg 1"
            echo "#kpkg $2-k46 1.0 role=module line=k46 kabi=k46.1.0 pin=gcc-x size=$(wc -c < "$1/pkgs/$2-1.0.pkg") sha256=$(sha256sum < "$1/pkgs/$2-1.0.pkg" | cut -c1-64) file=$2-1.0.pkg pkginst=$2"
            echo "#end kpkg"; } > "$1/catalog"
        printf '%s  catalog\n' "$(md5sum < "$1/catalog" | cut -c1-32)" > "$1/catalog.md5"
    }
    k34 "$S34/ka" kmoda; k34 "$S34/kb" kmodb
    t34no 1 "no live row outside stock/: the 68060 scan stops" "68060 scan: NOTHING INSPECTED: no live row outside stock/" \
        --userland "$S34/ka" --kspace "$S34/kb" --apkg ""
    mkdir -p "$S34/ul0/pkgs"; toy34 ufst 1.0 "$S34/ul0/pkgs/ufst-1.0.pkg"; cpconf34 "$S34/ul0/pkgs"
    python3 "$GEN" --packages-conf none -o "$S34/ul0" "$S34/ul0/pkgs" >/dev/null 2>&1
    t34no 1 "live rows and not one ELF in them: the 68060 scan stops" "68060 scan: NOTHING INSPECTED: 3 package(s) and not one m68k ELF" \
        --userland "$S34/ul0" --kspace "$S34/kb"
    printf '#!/bin/sh\nexit 0\n' > "$S34/bin/pt0"; chmod +x "$S34/bin/pt0"
    AMIX_PKGTRANS="$S34/bin/pt0" t34no 1 "a row that unpacks to nothing: the 68060 scan stops" "pkgtrans unpacked nothing"
    printf '\177ELF\002\001\001\000\000\000\000\000\000\000\000\000\002\000\076\000' > "$S34/x86.elf"
    mkdir -p "$S34/ulx/pkgs"; cp "$S34/ul/pkgs/zlibt-1.0.pkg" "$S34/ulx/pkgs/"; toy34 xelf 1.0 "$S34/ulx/pkgs/xelf-1.0.pkg" "" "$S34/x86.elf"; cpconf34 "$S34/ulx/pkgs"
    python3 "$GEN" --packages-conf none -o "$S34/ulx" "$S34/ulx/pkgs" >/dev/null 2>&1
    ar34 "$S34/outx2/1.1" --userland "$S34/ulx" >"$WORK/t34.xe" 2>&1
    check "an ELF for another machine in a live row (a kit's host tool): rc 0, named as not scanned" \
        bash -c "test $? -eq 0 && grep -q 'not scanned, an ELF for another machine: xelf-1.0.pkg!.*opt/xelf.elf' '$WORK/t34.xe'"

    # the next release: the published tree is an input, and stays
    rm -f "${S34:?}/ap/APKG-0.3.36.pkg" "${S34:?}/ap/APKG-0.3.36.pkg.md5"; toy34 APKG 0.3.100 "$S34/ap/APKG-0.3.100.pkg"
    ar34 "$S34/out3/1.1" --previous "$S34/out/1.1" >"$WORK/t34.p" 2>&1
    check "with --previous and a newer APKG: rc 0" test $? -eq 0
    C3="$S34/out3/1.1/catalog"
    check "  ... the live row is the newer one (0.3.100 after 0.3.36, as apkg compares)" \
        bash -c "grep -q '^apkg|0.3.100|APKG|base/APKG-0.3.100.pkg|' '$C3' && test \$(grep -c '^apkg|' '$C3') = 1"
    check "  ... the published row is kept verbatim in the older block" \
        bash -c "grep -qx \"#old \$(grep '^apkg|' '$C34')\" '$C3' && grep -qx '#ext older 1' '$C3' && grep -qx '#end older' '$C3'"
    check "  ... the published file stays, byte for byte, and every other row is as published" \
        bash -c "cmp -s '$S34/out/1.1/pkgs/base/APKG-0.3.36.pkg' '$S34/out3/1.1/pkgs/base/APKG-0.3.36.pkg' && diff <(grep -v '^apkg|\|^#isize apkg ' '$C34') <(grep -v '^apkg|\|^#isize apkg \|^#ext older\|^#old \|^#end older' '$C3') >/dev/null"
    check "  ... apkg reads one row per name (the older block is skipped)" \
        grep -q "apkg reads the tree: catalog updated: 6 packages, 1 kernel-space" "$WORK/t34.p"
    # make dist's catalogs have no #isize lines and a tree's has: not a note.
    # A real difference is one, naming what differs.
    check "  ... a republished row with the same text: no note" \
        bash -c "! grep -q 'published row' '$WORK/t34.p'"
    check "  ... the one note is the row that moved" \
        bash -c "test \$(grep -c '^note: ' '$WORK/t34.p') = 1 && grep -q '^note: apkg 0.3.100 (apkg/stock) replaces apkg 0.3.36' '$WORK/t34.p'"
    mkdir -p "$S34/uld/pkgs"; cp -r "$S34/ul/pkgs/." "$S34/uld/pkgs/"; printf 'zlibt: another description\n' >> "$S34/uld/pkgs/descs.conf"
    python3 "$GEN" --packages-conf none -o "$S34/uld" "$S34/uld/pkgs" >/dev/null 2>&1
    printf '#ext isize 1\n#isize ufst 1\n' >> "$S34/uld/catalog"
    printf '%s  catalog\n' "$(md5sum < "$S34/uld/catalog" | cut -c1-32)" > "$S34/uld/catalog.md5"
    ar34 "$S34/outd/1.1" --previous "$S34/out3/1.1" --userland "$S34/uld" >"$WORK/t34.d" 2>&1
    check "a description that differs from the published row: a note naming it, the published row kept" \
        bash -c "test $? -eq 0 && grep -q '^note: zlibt 1.0 (userland) differs from the published row in: description; ' '$WORK/t34.d' && cmp -s '$C3' '$S34/outd/1.1/catalog'"
    check "  ... an #isize that disagrees with the published one: a note naming it" \
        grep -q '^note: ufst 1.0 (userland) differs from the published row in: the #isize line; ' "$WORK/t34.d"
    check "  ... and those two are the only such notes" \
        test "$(grep -c 'differs from the published row' "$WORK/t34.d")" = 2
    # a point after a build number sorts after it, as apkg_vercmp has it
    check "assemble-release orders -62.1 after -62 and before -63" \
        env PYTHONDONTWRITEBYTECODE=1 python3 -c "import importlib.util as u
s = u.spec_from_file_location('ar', '$AR'); m = u.module_from_spec(s); s.loader.exec_module(m)
v = m.vercmp; b = 'k46.1.4.261103-'
raise SystemExit(0 if v(b + '62.1', b + '62') == 1 and v(b + '62', b + '62.1') == -1 and v(b + '62.1', b + '63') == -1 else 1)"
    # publish.sh takes an assembled tree as it is, and the follow-on release
    # over it keeps the older versions served
    D34="$WORK/t34-docroot"; mkdir -p "$D34"
    PUBLISH_DEST="$D34" PUBLISH_URL="file://$D34" bash "$PUB" 1.1 "$S34/out/1.1" >"$WORK/t34.pub" 2>&1
    check "publish.sh takes an assembled tree: rc 0, served as assembled" \
        bash -c "test $? -eq 0 && diff -r '$S34/out/1.1' '$D34/1.1' >/dev/null && test ! -e '$D34/1.1/pkgs/pkgs'"
    PUBLISH_DEST="$D34" PUBLISH_URL="file://$D34" bash "$PUB" 1.1 "$S34/out3/1.1" >"$WORK/t34.pub3" 2>&1
    check "  ... and the follow-on over it: rc 0, served as assembled, the older APKG still there" \
        bash -c "test $? -eq 0 && diff -r '$S34/out3/1.1' '$D34/1.1' >/dev/null && cmp -s '$S34/out/1.1/pkgs/base/APKG-0.3.36.pkg' '$D34/1.1/pkgs/base/APKG-0.3.36.pkg'"
    ar34 "$S34/out4/1.1" --previous "$S34/out3/1.1" >/dev/null 2>&1
    check "a third assembly over that tree keeps the older block: rc 0, same catalog" \
        bash -c "test $? -eq 0 && cmp -s '$C3' '$S34/out4/1.1/catalog'"
    # a newer UFS-only package: the published row moves with its #fstype line
    mkdir -p "$S34/ul3/pkgs"; cp -r "$S34/ul/pkgs/." "$S34/ul3/pkgs/"; rm -f "${S34:?}/ul3/pkgs/ufst-1.0.pkg"
    toy34 ufst 2.0 "$S34/ul3/pkgs/ufst-2.0.pkg" "" "" "APKG_FSTYPE=ufs"
    python3 "$GEN" --packages-conf none -o "$S34/ul3" "$S34/ul3/pkgs" >/dev/null 2>&1
    ar34 "$S34/out5/1.1" --previous "$S34/out3/1.1" --userland "$S34/ul3" >"$WORK/t34.5" 2>&1
    C5="$S34/out5/1.1/catalog"
    check "a newer UFS-only package: live 2.0 with its #fstype, the older row followed by its own" \
        bash -c "test $? -eq 0 && grep -q '^ufst|2.0|' '$C5' && grep -qx '#fstype ufst ufs' '$C5' && grep -A2 '^#old ufst|1.0|' '$C5' | grep -qx '#old #fstype ufst ufs' && grep -A1 '^#old ufst|1.0|' '$C5' | grep -q '^#old #isize ufst [0-9]'"
    ar34 "$S34/out6/1.1" --previous "$S34/out5/1.1" --userland "$S34/ul3" >/dev/null 2>&1
    check "  ... and an assembly over that tree reads the #old #fstype line back: same catalog" \
        bash -c "test $? -eq 0 && cmp -s '$C5' '$S34/out6/1.1/catalog'"
    # a published catalog older than the mark: the row stays, the mark is carried
    rm -rf "${S34:?}/nofs"; mkdir -p "$S34/nofs"; cp -r "$S34/out3/1.1" "$S34/nofs/1.1"
    sed -i '/^#ext fstype 1$/d; /^#fstype /d' "$S34/nofs/1.1/catalog"
    printf '%s  catalog\n' "$(md5sum < "$S34/nofs/1.1/catalog" | cut -c1-32)" > "$S34/nofs/1.1/catalog.md5"
    ar34 "$S34/out7/1.1" --previous "$S34/nofs/1.1" >"$WORK/t34.7" 2>&1
    C7="$S34/out7/1.1/catalog"
    check "a published row with no #fstype: this build's is carried, and said" \
        bash -c "test $? -eq 0 && grep -A1 -x '#ext fstype 1' '$C7' | grep -qx '#fstype ufst ufs' && grep -q 'the published row has no #fstype line; this build.s is carried' '$WORK/t34.7'"
    check "  ... no 'differs' note about it, and the row itself is the published one" \
        bash -c "! grep -q 'differs from the published row.*#fstype' '$WORK/t34.7' && test \"\$(grep '^ufst|' '$C7')\" = \"\$(grep '^ufst|' '$S34/nofs/1.1/catalog')\""
    ar34 "$S34/out7b/1.1" --previous "$S34/out7/1.1" >"$WORK/t34.7b" 2>&1
    check "  ... the next assembly over that tree changes nothing and carries nothing" \
        bash -c "test $? -eq 0 && cmp -s '$C7' '$S34/out7b/1.1/catalog' && ! grep -q 'no #fstype line' '$WORK/t34.7b'"
    # a published mark that disagrees is still only noted: the published row stands
    rm -rf "${S34:?}/difs"; mkdir -p "$S34/difs"; cp -r "$S34/out3/1.1" "$S34/difs/1.1"
    sed -i 's/^#fstype ufst ufs$/#fstype ufst s5/' "$S34/difs/1.1/catalog"
    printf '%s  catalog\n' "$(md5sum < "$S34/difs/1.1/catalog" | cut -c1-32)" > "$S34/difs/1.1/catalog.md5"
    ar34 "$S34/out8/1.1" --previous "$S34/difs/1.1" >"$WORK/t34.8" 2>&1
    check "a published #fstype that disagrees: kept, and noted as a difference" \
        bash -c "test $? -eq 0 && grep -qx '#fstype ufst s5' '$S34/out8/1.1/catalog' && grep -q 'differs from the published row in: the #fstype line' '$WORK/t34.8'"
    # a published module line with kbootset= that this build writes without
    # it (module-floor-base, C2-2 v8): the build's line is taken
    flr34() {   # flr34 <dir> <sed expression on the kmod-k46 line>: out3's tree, edited
        rm -rf "${S34:?}/$1"; mkdir -p "$S34/$1"; cp -r "$S34/out3/1.1" "$S34/$1/1.1"
        sed -i "/^#kpkg kmod-k46 /$2" "$S34/$1/1.1/catalog"
        printf '%s  catalog\n' "$(md5sum < "$S34/$1/1.1/catalog" | cut -c1-32)" > "$S34/$1/1.1/catalog.md5"
    }
    flr34 flra 's/ pin=gcc-x / pin=gcc-x kbootset=1.1.0.261114-45 /'
    ar34 "$S34/out9/1.1" --previous "$S34/flra/1.1" >"$WORK/t34.9" 2>&1
    check "a published module line with kbootset= the build leaves out: the build's line" \
        bash -c "test $? -eq 0 && grep '^#kpkg kmod-k46 1.0 ' '$S34/out9/1.1/catalog' | grep -vq kbootset= && grep -q 'kmod-k46 1.0 (kspace): the published line loses its kbootset=' '$WORK/t34.9'"
    check "  ... every other line as published" \
        bash -c "diff <(grep -v '^#kpkg kmod-k46 ' '$S34/flra/1.1/catalog') <(grep -v '^#kpkg kmod-k46 ' '$S34/out9/1.1/catalog') >/dev/null"
    flr34 flrb 's/ pin=gcc-x / pin=gcc-x kbootset=1.1.0.261114-45 /; s/ kabi=k46.1.0 / kabi=k46.1.1 /'
    ar34 "$S34/outa/1.1" --previous "$S34/flrb/1.1" >"$WORK/t34.a2" 2>&1
    check "a published module line that differs in more than its kbootset=: kept" \
        bash -c "test $? -eq 0 && grep '^#kpkg kmod-k46 1.0 ' '$S34/outa/1.1/catalog' | grep -q ' kabi=k46.1.1 .*kbootset=1.1.0.261114-45 ' && grep -q 'differs from the published row in: the #kpkg line; the published row is kept' '$WORK/t34.a2'"
    flr34 flrc 's/ role=module / role=kernel /; s/ pin=gcc-x / pin=gcc-x kbootset=1.1.0.261114-45 /'
    sed -i 's/^#kpkg kmod-k46 1.0 role=module /#kpkg kmod-k46 1.0 role=kernel /' "$S34/ks/catalog"; kmd5
    ar34 "$S34/outb/1.1" --previous "$S34/flrc/1.1" >"$WORK/t34.b" 2>&1
    check "a published kernel line with kbootset= the build leaves out: kept" \
        bash -c "test $? -eq 0 && grep '^#kpkg kmod-k46 1.0 ' '$S34/outb/1.1/catalog' | grep -q ' kbootset=1.1.0.261114-45 '"
    cp "$S34/ks.cat" "$S34/ks/catalog"; cp "$S34/ks.md5" "$S34/ks/catalog.md5"
    # a module's #kdesc line (C2-2 v9): it goes with its #kpkg line, and a
    # published module line without one takes the build's
    kd34() {    # kd34 <#kdesc line(s) after the kmod-k46 line, printf form>
        awk -v a="$1" '{ print } /^#kpkg kmod-k46 / { printf a }' "$S34/ks.cat" > "$S34/ks/catalog"; kmd5
    }
    kd34 '#kdesc kmod-k46 Quux ethernet module, k46 line\n'
    ar34 "$S34/outk1/1.1" --previous "$S34/out3/1.1" >"$WORK/t34.k1" 2>&1
    CK1="$S34/outk1/1.1/catalog"
    check "a published module line without #kdesc: this build's follows it, and said" \
        bash -c "test $? -eq 0 && grep -A1 '^#kpkg kmod-k46 1.0 ' '$CK1' | tail -1 | grep -qx '#kdesc kmod-k46 Quux ethernet module, k46 line' && grep -q 'kmod-k46 1.0 (kspace): the published line has no #kdesc line; this build.s is carried' '$WORK/t34.k1'"
    check "  ... no 'differs' note, the #kpkg line and every other line as published" \
        bash -c "! grep -q 'differs from the published row' '$WORK/t34.k1' && diff <(grep -v '^#kdesc ' '$CK1') '$S34/out3/1.1/catalog' >/dev/null"
    check "  ... apkg reads the tree with the same counts" \
        grep -q "apkg reads the tree: catalog updated: 6 packages, 1 kernel-space" "$WORK/t34.k1"
    ar34 "$S34/outk2/1.1" --previous "$S34/outk1/1.1" >"$WORK/t34.k2" 2>&1
    check "  ... the next assembly over that tree: the same catalog, nothing carried" \
        bash -c "test $? -eq 0 && cmp -s '$CK1' '$S34/outk2/1.1/catalog' && ! grep -q 'no #kdesc line' '$WORK/t34.k2'"
    kd34 '#kdesc kmod-k46 Another text\n'
    ar34 "$S34/outk3/1.1" --previous "$S34/outk1/1.1" >"$WORK/t34.k3" 2>&1
    check "a published #kdesc that the build words otherwise: kept, and noted as a difference" \
        bash -c "test $? -eq 0 && cmp -s '$CK1' '$S34/outk3/1.1/catalog' && grep -q 'kmod-k46 1.0 (kspace) differs from the published row in: the #kdesc line' '$WORK/t34.k3'"
    rm -rf "${S34:?}/ks2"; mkdir -p "$S34/ks2/pkgs"; toy34 kmod46 2.0 "$S34/ks2/pkgs/kmod46-2.0.pkg"
    cp "$S34/ks/pkgs/ktool-1.0.pkg" "$S34/ks2/pkgs/"
    {   grep -v '^#kpkg \|^#kdesc ' "$S34/ks.cat" | grep -v '^#end kpkg$'
        echo "#kpkg kmod-k46 2.0 role=module line=k46 kabi=k46.1.0 pin=gcc-x size=$(wc -c < "$S34/ks2/pkgs/kmod46-2.0.pkg") sha256=$(sha256sum < "$S34/ks2/pkgs/kmod46-2.0.pkg" | cut -c1-64) file=kmod46-2.0.pkg pkginst=kmod46"
        echo "#kdesc kmod-k46 Quux ethernet module 2.0, k46 line"
        echo "#end kpkg"; } > "$S34/ks2/catalog"
    printf '%s  catalog\n' "$(md5sum < "$S34/ks2/catalog" | cut -c1-32)" > "$S34/ks2/catalog.md5"
    ar34 "$S34/outk4/1.1" --previous "$S34/outk1/1.1" --kspace "$S34/ks2" >"$WORK/t34.k4" 2>&1
    CK4="$S34/outk4/1.1/catalog"
    check "a newer module: live 2.0 with its #kdesc, the older line followed by its own" \
        bash -c "test $? -eq 0 && grep -A1 '^#kpkg kmod-k46 2.0 ' '$CK4' | tail -1 | grep -qx '#kdesc kmod-k46 Quux ethernet module 2.0, k46 line' && grep -A1 '^#old #kpkg kmod-k46 1.0 ' '$CK4' | tail -1 | grep -qx '#old #kdesc kmod-k46 Quux ethernet module, k46 line'"
    ar34 "$S34/outk5/1.1" --previous "$S34/outk4/1.1" --kspace "$S34/ks2" >/dev/null 2>&1
    check "  ... and an assembly over that tree reads the #old #kdesc line back: same catalog" \
        bash -c "test $? -eq 0 && cmp -s '$CK4' '$S34/outk5/1.1/catalog'"
    kd34 '#kdesc ktool Not a kernel-space line\n'
    t34no 1 "a #kdesc naming another entry: refused" "#kdesc does not follow its own #kpkg line"
    kd34 '#kdesc kmod-k46 One\n#kdesc kmod-k46 Two\n'
    t34no 1 "a second #kdesc for a module: refused" "#kdesc does not follow its own #kpkg line"
    kd34 '#kdesc kmod-k46\n'
    t34no 1 "a #kdesc without a text: refused" "a #kdesc line without a text"
    { sed -n '1,/^#ext kpkg 1$/p' "$S34/ks.cat"; echo "#kdesc kmod-k46 Before its line"; sed -n '/^#ext kpkg 1$/,$p' "$S34/ks.cat" | sed 1d; } > "$S34/ks/catalog"; kmd5
    t34no 1 "a #kdesc before its #kpkg line: refused" "#kdesc does not follow its own #kpkg line"
    cp "$S34/ks.cat" "$S34/ks/catalog"; cp "$S34/ks.md5" "$S34/ks/catalog.md5"
    toy34 zlibt 1.0 "$S34/ul2/pkgs/zlibt-1.0.pkg" "other bytes"; rm -f "${S34:?}/ul2/pkgs/deps.conf"; cp "$HERE/../deps.conf" "$S34/ul2/pkgs/"
    python3 "$GEN" --packages-conf none -o "$S34/ul2" "$S34/ul2/pkgs" >/dev/null 2>&1
    t34no 1 "a published version with other bytes: refused" "is published with other bytes" \
        --previous "$S34/out/1.1" --userland "$S34/ul2"
    rm -f "${S34:?}/ap/APKG-0.3.100.pkg"; toy34 APKG 0.3.5 "$S34/ap/APKG-0.3.5.pkg"
    t34no 1 "a version older than the published one: refused" "older than the published apkg 0.3.36" \
        --previous "$S34/out/1.1"
else
    echo "  skip- assemble-release checks (no host pkgmk/pkgtrans, no host apkg or no m68k-linux-gnu-as/ld)"
fi

# --------------------------------------------------------------- T35 ----
# A check that looked at nothing stops.  Every case here passed before.
echo "T35: the tools stop rather than pass without having looked"
S35="$WORK/t35"; mkdir -p "$S35"
cat35() { printf '%s  catalog\n' "$(md5sum < "$1/catalog" | cut -c1-32)" > "$1/catalog.md5"; }

# gen-catalog
mkdir -p "$S35/gc0"; echo keep > "$S35/gc0/catalog"
python3 "$GEN" "$S35/gc0" >/dev/null 2>"$WORK/t35.gc0"
check "gen-catalog on no package: rc 1, naming it" \
    bash -c "test $? -eq 1 && grep -q 'no \*.pkg / \*.pkg.Z in .*catalog NOT written' '$WORK/t35.gc0'"
check "  ... an existing catalog is left as it was" test "$(cat "$S35/gc0/catalog")" = keep
python3 "$GEN" --scan-private "$S35/gc0" >/dev/null 2>"$WORK/t35.sp0"
check "--scan-private on no package: rc 1, not OK" \
    bash -c "test $? -eq 1 && grep -q 'NOTHING PROVEN: 0 package' '$WORK/t35.sp0'"
mkdir -p "$S35/gcg"; cp "$FIX/toy.pkg" "$S35/gcg/"; head -c 700 /dev/urandom > "$S35/gcg/junk.pkg"
python3 "$GEN" --scan-private "$S35/gcg" >"$WORK/t35.spg" 2>&1
check "--scan-private with an unparseable package: rc 1, not OK" \
    bash -c "test $? -eq 1 && grep -q 'NOTHING PROVEN: 2 package(s), 1 of them unparseable' '$WORK/t35.spg' && ! grep -q 'scan-private: OK' '$WORK/t35.spg'"
mkdir -p "$S35/nomap/b/NOMAP"
printf 'PKG=NOMAP\nNAME=no map\nARCH=Amiga\nVERSION=1.0\nCATEGORY=system\n' > "$S35/nomap/b/NOMAP/pkginfo"
{ printf '# PaCkAgE DaTaStReAm\nNOMAP 1 1\n# end of header\n'; head -c 512 /dev/zero; } | head -c 512 > "$S35/nomap/NOMAP.pkg"
( cd "$S35/nomap/b" && printf 'NOMAP/pkginfo\n' | cpio -o -H odc --quiet >> ../NOMAP.pkg )
rm -rf "${S35:?}/nomap/b"
python3 "$GEN" --isize "$S35/nomap" >/dev/null 2>"$WORK/t35.is"
check "--isize when no package could be sized: rc 1, no catalog" \
    bash -c "test $? -eq 1 && grep -q 'none of 1 package(s) could be sized' '$WORK/t35.is' && test ! -e '$S35/nomap/catalog'"

# gen-catalog --check-tree, the catalog against the tree
ct35() {    # ct35 <desc> <stderr text>: <S35/ct> refused
    python3 "$GEN" --check-tree "$S35/ct" >"$WORK/t35.ct" 2>"$WORK/t35.cte"
    local rc=$?
    if [ "$rc" -eq 1 ] && grep -q -- "$2" "$WORK/t35.cte" && [ ! -s "$WORK/t35.ct" ]; then ok "$1"
    else bad "$1 (rc $rc)"; sed 's/^/        /' "$WORK/t35.cte" | tail -3; fi
}
mkct35() {
    rm -rf "${S35:?}/ct"; mkdir -p "$S35/ct/pkgs/base"
    cp "$FIX/toy.pkg" "$S35/ct/pkgs/base/"; cp "$FIX/TESTpkg.pkg" "$S35/ct/pkgs/"
    python3 "$GEN" --packages-conf none -o "$S35/ct" "$S35/ct/pkgs" >/dev/null 2>&1
}
mkct35
python3 "$GEN" --check-tree "$S35/ct" >"$WORK/t35.ct" 2>"$WORK/t35.cte"
check "--check-tree: a good tree, rc 0, every file with its size" \
    bash -c "test $? -eq 0 && grep -qx \"$(wc -c < "$FIX/toy.pkg") base/toy.pkg\" '$WORK/t35.ct' && test \$(wc -l < '$WORK/t35.ct') = 2 && grep -q 'OK (2 file' '$WORK/t35.cte'"
rm -f "${S35:?}/ct/pkgs/base/toy.pkg";            ct35 "--check-tree: a row with no file" "base/toy.pkg: the catalog names it, the tree does not hold it"
mkct35; printf 'x' >> "$S35/ct/pkgs/base/toy.pkg"; ct35 "--check-tree: a file of another size" "base/toy.pkg: .* B, the catalog says"
mkct35; python3 -c "import sys; p=sys.argv[1]; b=bytearray(open(p,'rb').read()); b[-1]^=1; open(p,'wb').write(b)" "$S35/ct/pkgs/base/toy.pkg"
ct35 "--check-tree: a file of another digest" "base/toy.pkg: md5 "
mkct35; cp "$FIX/toy.pkg" "$S35/ct/pkgs/stray.pkg"; ct35 "--check-tree: a package no row names" "stray.pkg: a package no catalog row names"
mkct35; { grep -v '^[^#]' "$S35/ct/catalog"; echo '#ext older 1'; echo '#old gone|1|GONE|gone.pkg|0|1|none|system|gone'; echo '#end older'; grep '^[^#]' "$S35/ct/catalog"; } > "$S35/ct/c"; mv "${S35:?}/ct/c" "${S35:?}/ct/catalog"
ct35 "--check-tree: an older row with no file" "gone.pkg: the catalog names it"
mkct35; { cat "$S35/ct/catalog"; echo '#ext kpkg 1'; echo "#kpkg k 1 role=module line=k46 kabi=x pin=y size=$(wc -c < "$FIX/toy.pkg") sha256=00 file=base/k.pkg pkginst=k"; echo '#end kpkg'; } > "$S35/ct/c"; mv "${S35:?}/ct/c" "${S35:?}/ct/catalog"; cp "$FIX/toy.pkg" "$S35/ct/pkgs/base/k.pkg"
ct35 "--check-tree: a #kpkg file of another sha256" "base/k.pkg: sha256 "
mkct35; printf '#apkg-catalog 1\n' > "$S35/ct/catalog"; rm -rf "${S35:?}/ct/pkgs"; mkdir "$S35/ct/pkgs"
ct35 "--check-tree: a catalog with no row" "NOTHING INSPECTED"

# publish.sh
if [ -x "$PUBPT" ]; then
    pub35() {   # pub35 <rc> <desc> <text> <staging> [env]: refused, destination untouched
        local want="$1" desc="$2" text="$3" st="$4"; shift 4
        rm -rf "${S35:?}/dest"; mkdir -p "$S35/dest"
        env PUBLISH_DEST="$S35/dest" PUBLISH_URL="file://$S35/dest" "$@" bash "${PUB35:-$PUB}" 1.1 "$st" >"$WORK/t35.pub" 2>&1
        local rc=$?
        if [ "$rc" -eq "$want" ] && grep -q -- "$text" "$WORK/t35.pub" && [ -z "$(find "$S35/dest" -mindepth 1 -print -quit)" ]; then ok "$desc"
        else bad "$desc (rc $rc)"; sed 's/^/        /' "$WORK/t35.pub" | tail -4; fi
    }
    mkct35; rm -f "${S35:?}/ct/pkgs/base/toy.pkg"
    pub35 6 "publish: a row with no file: rc 6, nothing synced" "the catalog names it, the tree does not hold it" "$S35/ct"
    mkct35; printf '#apkg-catalog 1\n' > "$S35/ct/catalog"; cat35 "$S35/ct"
    pub35 6 "publish: packages and a catalog with no row (the sync would prune to it): rc 6" "a package no catalog row names" "$S35/ct"
    rm -rf "${S35:?}/ct/pkgs"; mkdir "$S35/ct/pkgs"
    pub35 4 "publish: no package at all: rc 4" "NOTHING PROVEN" "$S35/ct"
    mkct35; head -c 700 /dev/urandom > "$S35/ct/pkgs/junk.pkg"
    pub35 4 "publish: a package the private scan cannot read: rc 4" "NOTHING PROVEN" "$S35/ct"
    mkct35; mkdir -p "$S35/nogate"; cp "$PUB" "$GEN" "$S35/nogate/"
    PUB35="$S35/nogate/publish.sh" pub35 5 "publish: the licence gate missing: rc 5, no warning and on" "payload would not be screened" "$S35/ct"
    # what is served: the catalog alone is not the repository
    mkct35; rm -rf "${S35:?}/srv"; mkdir -p "$S35/srv/1.1" "$S35/dest2"
    cp "$S35/ct/catalog" "$S35/srv/1.1/"
    PUBLISH_DEST="$S35/dest2" PUBLISH_URL="file://$S35/srv" bash "$PUB" 1.1 "$S35/ct" >"$WORK/t35.srv" 2>&1
    check "publish: the catalog served and a package not: rc 3, naming it" \
        bash -c "test $? -eq 3 && grep -q 'pkgs/base/toy.pkg: served size' '$WORK/t35.srv' && grep -q '2 of 2 catalogued files are not served' '$WORK/t35.srv'"
    rm -rf "${S35:?}/dest3"; mkdir -p "$S35/dest3"
    PUBLISH_DEST="$S35/dest3" PUBLISH_URL="file://$S35/dest3" bash "$PUB" 1.1 "$S35/ct" >"$WORK/t35.ok" 2>&1
    check "publish: everything served: rc 0, says so" \
        bash -c "test $? -eq 0 && grep -q 'OK -- 2 catalogued file(s) served at their sizes' '$WORK/t35.ok'"
    # the licence gate: a package whose pkgmap promises what is not there
    mkdir -p "$S35/trunc"; mk_stock_stand_pkg "$S35/trunc"
    python3 "$HERE/../payload-licence-gate.py" "$S35/trunc/COREMOCK.pkg" >/dev/null 2>"$WORK/t35.tr"
    check "licence gate: pkgtrans cannot unpack it whole: rc 1, not OK" \
        bash -c "test $? -eq 1 && grep -q 'pkgtrans exit [1-9]' '$WORK/t35.tr'"
    if [ "$(id -u)" != 0 ]; then
        mkdir -p "$S35/unread"; echo x > "$S35/unread/a"; echo y > "$S35/unread/b"; chmod 000 "$S35/unread/b"
        python3 "$HERE/../payload-licence-gate.py" --strict "$S35/unread" >"$WORK/t35.ur" 2>&1
        check "licence gate: a file it cannot read is UNKNOWN, not passed over" \
            bash -c "test $? -eq 2 && grep -q 'UNKNOWN b: could not be read' '$WORK/t35.ur'"
        chmod 644 "$S35/unread/b"
    fi
else
    echo "  skip- publish.sh and the licence gate looking (host pkgmk/pkgtrans missing: heirloom/build-host.sh)"
fi

# scan060 on an ELF with no code, and a pkgtrans that fails
if command -v m68k-linux-gnu-objdump >/dev/null 2>&1 && command -v m68k-linux-gnu-as >/dev/null 2>&1; then
    printf '\t.data\n\t.long 1\n' > "$S35/nc.s"
    m68k-linux-gnu-as -m68020 -o "$S35/nc.o" "$S35/nc.s"
    python3 "$HERE/../scan060.py" "$S35/nc.o" >"$WORK/t35.nc" 2>&1
    check "scan060: a data-only object (a font, unix.sym) is read: rc 0, named NO CODE, not CLEAN" \
        bash -c "test $? -eq 0 && grep -q 'NO CODE .*nc.o' '$WORK/t35.nc' && ! grep -q CLEAN '$WORK/t35.nc'"
    printf '\t.text\n\t.globl _start\n_start:\trts\n' > "$S35/co.s"
    m68k-linux-gnu-as -m68020 -o "$S35/co.o" "$S35/co.s"
    mkdir -p "$S35/fakeobj"
    printf '#!/bin/sh\nexit 0\n' > "$S35/fakeobj/m68k-linux-gnu-objdump"; chmod +x "$S35/fakeobj/m68k-linux-gnu-objdump"
    PATH="$S35/fakeobj:$PATH" python3 "$HERE/../scan060.py" "$S35/co.o" >"$WORK/t35.fo" 2>&1
    check "scan060: code and an objdump that decodes none of it: rc 2, not CLEAN" \
        bash -c "test $? -eq 2 && grep -q 'NOTHING .*co.o: not one instruction decoded' '$WORK/t35.fo' && ! grep -q CLEAN '$WORK/t35.fo'"
    m68k-linux-gnu-ld -e _start -o "$S35/co.x" "$S35/co.o"
    python3 -c "import sys; d=bytearray(open(sys.argv[1],'rb').read()); d[32:36]=b'\0\0\0\0'; d[48:52]=b'\0\0\0\0'; open(sys.argv[2],'wb').write(d)" "$S35/co.x" "$S35/nosh.x"
    python3 "$HERE/../scan060.py" "$S35/nosh.x" >"$WORK/t35.ns" 2>&1
    check "scan060: an ELF with no section table: stops, not CLEAN" \
        bash -c "test $? -ne 0 && ! grep -q CLEAN '$WORK/t35.ns' && ! grep -q 'NO CODE' '$WORK/t35.ns'"
    printf '#!/bin/sh\necho partial > "$3/partial"\nexit 1\n' > "$S35/pt-fail"; chmod +x "$S35/pt-fail"
    AMIX_PKGTRANS="$S35/pt-fail" python3 "$HERE/../scan060.py" "$FIX/TESTpkg.pkg" >"$WORK/t35.ptf" 2>&1
    check "scan060: a pkgtrans that fails, leaving a part: stops, naming it" \
        bash -c "test $? -ne 0 && grep -q 'pkgtrans failed (exit 1)' '$WORK/t35.ptf'"
else
    echo "  skip- scan060 looking (no m68k-linux-gnu-objdump/as on PATH)"
fi

# the link gate, the attest, the s5 scan, the 1.0 move
: > "$S35/map0"
python3 "$HERE/../pkgmap-symlink-gate.py" "$S35/map0" >/dev/null 2>"$WORK/t35.lg"
check "link gate: a file with no pkgmap entry: rc 1, not OK" \
    bash -c "test $? -eq 1 && grep -q 'NOTHING INSPECTED' '$WORK/t35.lg'"
printf ': 1 1\n1 i pkginfo 200 12345 1234567890\n' > "$S35/map1"
python3 "$HERE/../pkgmap-symlink-gate.py" "$S35/map1" >/dev/null 2>&1
check "link gate: a pkgmap of install files only is a pkgmap: rc 0" test $? -eq 0
: > "$S35/contents"; printf 'root:x:0:0::/:/bin/sh\n' > "$S35/passwd"; printf 'root::0:\n' > "$S35/group"
python3 "$HERE/../altroot_attest.py" --contents "$S35/contents" --passwd "$S35/passwd" --group "$S35/group" >"$WORK/t35.at" 2>&1
check "attest: an empty contents file: rc 3, no digest" \
    bash -c "test $? -eq 3 && grep -q 'NOTHING INSPECTED' '$WORK/t35.at' && ! grep -q '^DIGEST' '$WORK/t35.at'"
mkdir -p "$S35/s5"; printf ': 1 1\n' > "$S35/s5.map"; mkpkg "$S35/s5" S5NONE "$S35/s5.map"
python3 "$HERE/../s5-collision-scan.py" --fail-on-collision "$S35/s5" >/dev/null 2>"$WORK/t35.s5"
check "s5 scan: packages without one object: rc 2, not zero collisions" \
    bash -c "test $? -eq 2 && grep -q 'NOTHING INSPECTED' '$WORK/t35.s5'"
D35="$S35/mv"; mkdir -p "$D35/pkgs" "$D35/1.0/pkgs"
printf '#apkg-catalog 1\n' > "$D35/catalog"; cat35 "$D35"; cp "$D35/catalog" "$D35/catalog.md5" "$D35/1.0/"
bash "$HERE/../move-1.0-tree.sh" --remove-root "$D35" >"$WORK/t35.mv" 2>&1
check "move-1.0 --remove-root over a 1.0 tree with no package: refuses, the root stays" \
    bash -c "test $? -ne 0 && grep -q 'NOTHING INSPECTED' '$WORK/t35.mv' && test -f '$D35/catalog' && test -d '$D35/pkgs'"

# the box gates, with stand-ins for the engine
E35="$S35/eng"; mkdir -p "$E35"
printf '#!/bin/sh\nprintf "%%b" "$PKGCHK_OUT"\nexit ${PKGCHK_RC:-0}\n' > "$E35/pkgchk"
printf '#!/bin/sh\ncase " $* " in *" -q $PKGINFO_MISS "*) exit 1 ;; esac\nexit 0\n' > "$E35/pkginfo"
printf '#!/bin/sh\nexit 0\n' > "$E35/pkgadd"; cp "$E35/pkgadd" "$E35/contents-fsck"; cp "$E35/pkgadd" "$E35/apkg"
chmod +x "$E35"/*
cg35() { PKGCHK="$E35/pkgchk" PKGCHK_OUT="$1" PKGCHK_RC="$2" sh "$HERE/../content-gate.sh" "$S35" pk >"$WORK/t35.cg" 2>&1; }
cg35 "" 0;                                           check "content gate: clean: rc 0" test $? -eq 0
cg35 "ERROR: /a\n    modtime <x> expected <y> actual\n" 1; check "content gate: modtime alone: rc 0" test $? -eq 0
cg35 "ERROR: /a\n    file cksum <x> expected <y> actual\n" 1; check "content gate: a cksum: rc 1" test $? -eq 1
cg35 "ERROR: /a\n    modtime <x> expected <y> actual\nERROR: /b\n    pathname does not exist\n" 1
check "content gate: a missing file beside a modtime drift: rc 1, not tolerated" \
    bash -c "test $? -eq 1 && grep -q 'not only modtime' '$WORK/t35.cg'"
cg35 "ERROR: no pathnames were associated with <pk>\n" 1; check "content gate: nothing compared: rc 1" test $? -eq 1
R35="$S35/r"; mkdir -p "$R35/etc" "$R35/var/sadm/install" "$S35/pd" "$S35/sc"
printf 'root:x:0:0::/:/bin/sh\n' > "$R35/etc/passwd"; printf 'root::0:\n' > "$R35/etc/group"; : > "$R35/var/sadm/install/contents"
: > "$S35/pd/core-2.1.pkg"; : > "$S35/pd/bsd-2.1.pkg"; : > "$S35/admin"
aa35() { env ENGINE="$E35" ROOT="$R35" PKGDIR="$S35/pd" ADMIN="$S35/admin" SCRATCH="$S35/sc" PKGS="core bsd" GATEDIR="$HERE/.." "$@" sh "$HERE/../altroot-acceptance.sh" >"$WORK/t35.aa" 2>&1; }
aa35;                     check "altroot acceptance with the stand-ins: rc 0" test $? -eq 0
aa35 PKGINFO_MISS=bsd
check "altroot acceptance: pkginfo does not list a package: fails, naming it" \
    bash -c "test $? -eq 1 && grep -q 'ACCEPTANCE-FAIL: pkginfo -R does not list bsd' '$WORK/t35.aa'"
mv "${R35:?}/etc/group" "${R35:?}/etc/group.save"
env ENGINE="$E35" ROOT="$R35" PKGDIR="$S35/pd" ADMIN="$S35/admin" SCRATCH="$S35/sc" PKGS="core" GATEDIR="$HERE/.." sh "$HERE/../altroot-acceptance.sh" >"$WORK/t35.aa" 2>&1
check "altroot acceptance: what it emits for the digest cannot be copied: fails" \
    bash -c "test $? -eq 1 && grep -q 'ACCEPTANCE-FAIL: emit group' '$WORK/t35.aa'"
mv "${R35:?}/etc/group.save" "${R35:?}/etc/group"
sa35() { env APKG="$E35/apkg" CONF="$S35/admin" ROOT="$S35/sr" ADMIN="$S35/admin" SCRATCH="$S35/sc" ENGINE="$E35" PKGS="core bsd" GATEDIR="$HERE/.." "$@" sh "$HERE/../source-acceptance.sh" >"$WORK/t35.sa" 2>&1; }
# the stand-in apkg lays down the contents file a real install would
printf '#!/bin/sh\ncase " $* " in *" install "*) : > "%s/sr/var/sadm/install/contents" ;; esac\nexit 0\n' "$S35" > "$E35/apkg"
sa35;                     check "source acceptance with the stand-ins: rc 0" test $? -eq 0
sa35 PKGINFO_MISS=core
check "source acceptance: pkginfo does not list a package: fails, naming it" \
    bash -c "test $? -eq 1 && grep -q 'ACCEPTANCE-FAIL: pkginfo -R does not list core' '$WORK/t35.sa'"

# the cdfs arm of build-packages.sh: a lineage it cannot read is not asserted
if [ -x "$PUBPT" ]; then
    mkdir -p "$S35/cdfs/build/amix"; : > "$S35/cdfs/build/amix/mount"
    CDFS_REPO="$S35/cdfs" GIT_CEILING_DIRECTORIES="$S35" bash "$HERE/../build-packages.sh" --cdfs "$S35/cdfs-out" >"$WORK/t35.cd" 2>&1
    check "build-packages --cdfs: a lineage it cannot read: rc 1, no package" \
        bash -c "test $? -eq 1 && grep -q 'FATAL cdfs Gate 3: cannot read' '$WORK/t35.cd' && test -z \"\$(find '$S35/cdfs-out' -name '*.pkg' -print -quit)\""
else
    echo "  skip- the cdfs lineage gate (host pkgmk/pkgtrans missing: heirloom/build-host.sh)"
fi

# --------------------------------------------------------------- T36 ----
# A login's end during an install: an ignored SIGHUP stays ignored in the engine
# and in what it starts, so nohup works; one that is not ignored still interrupts,
# and the next install puts the package right.
echo "T36: the engine and a hangup"
S36="$WORK/t36"; mkdir -p "$S36/src/opt/hupt"
if [ -x "$HB/pkgadd" ] && [ -x "$HB/pkgmk" ] && command -v fakeroot >/dev/null 2>&1; then
    echo data > "$S36/src/opt/hupt/data"
    # each script says what it inherited, marks its start and takes a moment
    hold36() { printf '#!/bin/sh\ngrep SigIgn /proc/$$/status > %s/sigign\n: > %s/mark\nsleep 2\n: > %s/done\nexit 0\n' "$S36" "$S36" "$S36"; }
    hold36 > "$S36/postinstall"; hold36 > "$S36/preremove"
    printf 'PKG=HUPT\nNAME=hupt\nVERSION=1.0\nARCH=Amiga\nCATEGORY=application\nCLASSES=none\nBASEDIR=/\n' > "$S36/pkginfo"
    printf 'i pkginfo=%s/pkginfo\ni postinstall=%s/postinstall\ni preremove=%s/preremove\nd none /opt 0755 root sys\nd none /opt/hupt 0755 root sys\nf none /opt/hupt/data=%s/src/opt/hupt/data 0644 root sys\n' \
        "$S36" "$S36" "$S36" "$S36" > "$S36/prototype"
    mkdir -p "$S36/spool"
    ( cd "$S36" && "$HB/pkgmk" -o -d "$S36/spool" -f prototype && "$HB/pkgtrans" -s "$S36/spool" "$S36/HUPT.pkg" HUPT ) >"$WORK/t36.mk" 2>&1
    printf 'mail=\ninstance=overwrite\npartial=nocheck\nrunlevel=nocheck\nidepend=nocheck\nrdepend=nocheck\nspace=nocheck\nsetuid=nocheck\nconflict=nocheck\naction=nocheck\nbasedir=default\n' > "$S36/admin"
    R36="$S36/root"; mkdir -p "$R36/etc" "$R36/var/sadm/install"
    printf 'root:x:%s:%s::/:/bin/sh\n' "$(id -u)" "$(id -g)" > "$R36/etc/passwd"
    printf 'root::%s:\nsys::%s:\n' "$(id -g)" "$(id -g)" > "$R36/etc/group"
    SAVE36="$WORK/t36-fake"
    clr36() { rm -f "${S36:?}/mark" "${S36:?}/done" "${S36:?}/sigign"; }
    run36() { # run36 <ignore|default> <engine command> <args>: the hangup at the script's start
        local m="$1" c="$2"; shift 2; clr36
        fakeroot -i "$SAVE36" -s "$SAVE36" python3 -I -B "$HERE/hup-run.py" "$m" "$S36/mark" "$HB/$c" -R "$R36" -n -a "$S36/admin" "$@" >"$WORK/t36.out" 2>&1
    }
    add36() { run36 "$1" pkgadd -d "$S36/HUPT.pkg" HUPT; }
    rm36()  { run36 "$1" pkgrm HUPT; }
    q36()   { fakeroot -i "$SAVE36" -s "$SAVE36" "$HB/pkginfo" -R "$R36" "$@" >/dev/null 2>&1; }
    : > "$SAVE36"
    add36 ignore
    check "SIGHUP ignored, hung up during an install: pkgadd rc 0" test $? -eq 0
    check "  ... the install script ran to its end" test -e "$S36/done"
    check "  ... and inherited SIGHUP ignored" \
        bash -c "m=\$(awk '{print \$2}' '$S36/sigign'); test \$((0x\$m & 1)) -eq 1"
    check "  ... the package is whole" bash -c "! grep -q partial <<<\"\$(fakeroot -i '$SAVE36' -s '$SAVE36' '$HB/pkginfo' -R '$R36' -l HUPT)\" && test -f '$R36/opt/hupt/data'"
    rm36 ignore
    check "SIGHUP ignored, hung up during a removal: pkgrm rc 0, the package gone" \
        bash -c "test $? -eq 0 && test -e '$S36/done' && test ! -e '$R36/opt/hupt/data'"
    add36 default
    check "SIGHUP at its default, hung up during an install: pkgadd rc 3, interrupted" test $? -eq 3
    check "  ... the install script did not finish" test ! -e "$S36/done"
    check "  ... the package is left marked partial" q36 -p HUPT
    clr36; touch "$S36/mark"
    fakeroot -i "$SAVE36" -s "$SAVE36" "$HB/pkgadd" -R "$R36" -n -a "$S36/admin" -d "$S36/HUPT.pkg" HUPT >"$WORK/t36.re" 2>&1
    check "  ... the next pkgadd puts it right: rc 0, no longer partial" \
        bash -c "test $? -eq 0 && ! fakeroot -i '$SAVE36' -s '$SAVE36' '$HB/pkginfo' -R '$R36' -p HUPT >/dev/null 2>&1 && test -e '$S36/done'"
    rm36 default
    check "SIGHUP at its default, hung up during a removal: pkgrm rc 3, interrupted" test $? -eq 3
else
    echo "  skip- the engine and a hangup (no host engine or fakeroot: heirloom/build-host.sh)"
fi

# --------------------------------------------------------------- T37 ----
# A pkgadd -n that quits never reads its caller's stdin: an installed package
# under instance=quit ends rc 4 at once with stdin open and silent, as a telnet
# login's is, and so do the other quits a batch meets.
echo "T37: a quitting engine command and an open stdin"
S37="$WORK/t37"; mkdir -p "$S37/src/opt/qt"
if [ -x "$HB/pkgadd" ] && [ -x "$HB/pkgmk" ] && command -v fakeroot >/dev/null 2>&1 && command -v timeout >/dev/null 2>&1; then
    echo data > "$S37/src/opt/qt/data"
    printf 'PKG=QT\nNAME=qt\nVERSION=1.0\nARCH=Amiga\nCATEGORY=application\nCLASSES=none\nBASEDIR=/\n' > "$S37/pkginfo"
    printf 'i pkginfo=%s/pkginfo\nd none /opt 0755 root sys\nd none /opt/qt 0755 root sys\nf none /opt/qt/data=%s/src/opt/qt/data 0644 root sys\n' \
        "$S37" "$S37" > "$S37/prototype"
    mkdir -p "$S37/spool"
    ( cd "$S37" && "$HB/pkgmk" -o -d "$S37/spool" -f prototype && "$HB/pkgtrans" -s "$S37/spool" "$S37/QT.pkg" QT ) >"$WORK/t37.mk" 2>&1
    for i in overwrite quit; do
        printf 'mail=\ninstance=%s\npartial=nocheck\nrunlevel=nocheck\nidepend=nocheck\nrdepend=nocheck\nspace=nocheck\nsetuid=nocheck\nconflict=nocheck\naction=nocheck\nbasedir=default\n' "$i" > "$S37/admin.$i"
    done
    R37="$S37/root"; mkdir -p "$R37/etc" "$R37/var/sadm/install"
    printf 'root:x:%s:%s::/:/bin/sh\n' "$(id -u)" "$(id -g)" > "$R37/etc/passwd"
    printf 'root::%s:\nsys::%s:\n' "$(id -g)" "$(id -g)" > "$R37/etc/group"
    SAVE37="$WORK/t37-fake"; : > "$SAVE37"
    mkfifo "$S37/in"
    held37() { # held37 <engine command> <args>: stdin open and silent, 20 s at most
        local c="$1" r; shift
        sleep 120 > "$S37/in" & local w=$!
        timeout -k 2 20 fakeroot -i "$SAVE37" -s "$SAVE37" "$HB/$c" -R "$R37" -n "$@" < "$S37/in" >"$WORK/t37.out" 2>&1
        r=$?; kill "$w" 2>/dev/null; wait "$w" 2>/dev/null; return "$r"
    }
    null37() { local c="$1"; shift; fakeroot -i "$SAVE37" -s "$SAVE37" "$HB/$c" -R "$R37" -n "$@" < /dev/null >"$WORK/t37.out" 2>&1; }
    null37 pkgadd -a "$S37/admin.overwrite" -d "$S37/QT.pkg" QT
    check "the package installs: rc 0" test $? -eq 0
    held37 pkgadd -a "$S37/admin.quit" -d "$S37/QT.pkg" QT
    check "installed, instance=quit, stdin open: pkgadd ends rc 4, not held" test $? -eq 4
    check "  ... says so and reads no stream" bash -c "grep -q 'already installed' '$WORK/t37.out' && ! grep -q -E 'cpio|datastream failed' '$WORK/t37.out'"
    null37 pkgadd -a "$S37/admin.quit" -d "$S37/QT.pkg" QT
    check "installed, instance=quit, stdin /dev/null: rc 4, no cpio error" bash -c "test $? -eq 4 && ! grep -q -E 'cpio|datastream failed' '$WORK/t37.out'"
    held37 pkgadd -a "$S37/admin.overwrite" -d "$S37/QT.pkg" QT
    check "installed, instance=overwrite, stdin open: rc 0" test $? -eq 0
    held37 pkgadd -a "$S37/admin.quit" -d "$S37/QT.pkg" NOSUCH
    check "a package the stream lacks, stdin open: ends, not held" bash -c "test $? -ne 0 && test $? -ne 124"
    held37 pkgadd -a "$S37/admin.quit" -d "$S37/spool" QT
    check "installed, from a directory, instance=quit, stdin open: rc 4" test $? -eq 4
    held37 pkgrm -a "$S37/admin.quit" NOSUCH
    check "pkgrm of a package not installed, stdin open: ends, not held" bash -c "r=$?; test \$r -ne 0 && test \$r -ne 124"
    held37 pkgrm -a "$S37/admin.quit" QT
    check "pkgrm, stdin open: rc 0, the package gone" bash -c "test $? -eq 0 && test ! -e '$R37/opt/qt/data'"
else
    echo "  skip- a quitting engine command and an open stdin (no host engine, fakeroot or timeout)"
fi

# ---------------------------------------------------------------- T38 ----
# A module row's kbootset= (C2-2 v7): from the package's pkginfo
# APKG_KBOOTSET, else from a kbootset.conf line for that name and version;
# both and different refuse it.  Its .moddata majors= against kernel/dlm's
# abi/registry/kbootset (--kbootset-table): a major the table lists as "-"
# or not at all refuses the package, so does a floor below a major's need;
# a need no higher than the table's lowest version asks for no floor.
echo "T38: a module row's kbootset= and the registry table"
S38="$WORK/t38"; mkdir -p "$S38"
printf '# test table\nc 48 1.1.0.261101-34\nc 54 1.1.0.261101-34\nc 56 1.1.0.261114-45\nc 68 1.1.0.261115-46\nc 70 -\n' > "$S38/table"
# mod38 <dir> <majors> [pkginfo line]: a staging root with one module package
mod38() {
    local d="$1" maj="$2" extra="$3"
    mkdir -p "$d/src" "$d/stg"
    python3 "$MKOBJ" "$d/src/xsf" name=xsf kabi=k46.1.0 cc=$MPIN cpu=68030 \
        class=boot match=zorro:4754:17 ${maj:+majors=$maj}
    { printf 'DIR /etc\nDIR /etc/conf\nDIR /etc/conf/mod.d\nCOPY /etc/conf/mod.d/xsf %s\n' "$d/src/xsf"
      [ -n "$extra" ] && printf 'PKGINFO %s\n' "$extra"; } |
        python3 "$MKDS" "$d/stg/xsf46-1.0.0-3.pkg" xsf46 1.0.0-3 >/dev/null 2>&1
    printf 'xsf46: xsurf-k46\n' > "$d/stg/names.conf"
}
gen38() { python3 "$GEN" --packages-conf none --kbootset-table "$S38/table" "$1/stg" >/dev/null 2>"$1/err"; }

mod38 "$S38/a" c:56 "APKG_KBOOTSET=1.1.0.261114-45"
gen38 "$S38/a"
check "pkginfo APKG_KBOOTSET: the module row says kbootset= after pin=" \
    bash -c "krow38() { grep '^#kpkg xsurf-k46 ' '$S38/a/stg/catalog'; }; krow38 | grep -q ' pin=$MPIN kbootset=1.1.0.261114-45 size='"
mod38 "$S38/b" c:56 ""
printf 'xsurf-k46 1.0.0-3: 1.1.0.261114-45\n' > "$S38/b/stg/kbootset.conf"
gen38 "$S38/b"
check "no parameter: the kbootset.conf line for that name and version" \
    bash -c "grep '^#kpkg xsurf-k46 ' '$S38/b/stg/catalog' | grep -q ' kbootset=1.1.0.261114-45 '"
mod38 "$S38/c" c:56 "APKG_KBOOTSET=1.1.0.261114-45"
printf 'xsurf-k46 1.0.0-3: 1.1.0.261115-46\n' > "$S38/c/stg/kbootset.conf"
gen38 "$S38/c"
check "parameter and conf line differ: refused, both named" \
    bash -c "! grep -q '^#kpkg xsurf-k46 ' '$S38/c/stg/catalog' && grep -q 'APKG_KBOOTSET=1.1.0.261114-45, kbootset.conf says 1.1.0.261115-46' '$S38/c/err'"
mod38 "$S38/d" c:56 ""
gen38 "$S38/d"
check "a major newer than the base and no floor: refused, naming the remedy" \
    bash -c "! grep -q '^#kpkg xsurf-k46 ' '$S38/d/stg/catalog' && grep -q 'xsurf-k46 1.0.0-3: owns c 56, which needs kbootset 1.1.0.261114-45 (abi/registry/kbootset): set APKG_KBOOTSET or add a kbootset.conf line' '$S38/d/err'"
mod38 "$S38/e" c:68 "APKG_KBOOTSET=1.1.0.261114-45"
gen38 "$S38/e"
check "a floor below the major's need: refused" \
    bash -c "! grep -q '^#kpkg xsurf-k46 ' '$S38/e/stg/catalog' && grep -q 'owns c 68, which needs kbootset 1.1.0.261115-46' '$S38/e/err'"
mod38 "$S38/f" c:70 "APKG_KBOOTSET=1.1.0.261115-46"
gen38 "$S38/f"
check "a major no published kbootset knows (-): refused" \
    bash -c "! grep -q '^#kpkg xsurf-k46 ' '$S38/f/stg/catalog' && grep -q 'owns c 70, which no published kbootset knows yet' '$S38/f/err'"
mod38 "$S38/g" c:99 "APKG_KBOOTSET=1.1.0.261115-46"
gen38 "$S38/g"
check "a major the table does not list: refused" \
    bash -c "! grep -q '^#kpkg xsurf-k46 ' '$S38/g/stg/catalog' && grep -q 'owns c 99, which abi/registry/kbootset does not list' '$S38/g/err'"
mod38 "$S38/h" c:54 ""
gen38 "$S38/h"
check "a 1.1 major (need = the table's lowest) and no floor: the row as before, no kbootset=" \
    bash -c "grep -q '^#kpkg xsurf-k46 ' '$S38/h/stg/catalog' && ! grep '^#kpkg xsurf-k46 ' '$S38/h/stg/catalog' | grep -q kbootset="
mod38 "$S38/i" "" ""
gen38 "$S38/i"
check "no majors and no floor: the row as before" \
    bash -c "grep -q '^#kpkg xsurf-k46 ' '$S38/i/stg/catalog' && ! grep '^#kpkg xsurf-k46 ' '$S38/i/stg/catalog' | grep -q kbootset="
mod38 "$S38/j" "" "APKG_KBOOTSET=1.1.0.261113-44"
gen38 "$S38/j"
check "no majors, a floor for another need (buddha's stand-in): kept" \
    bash -c "grep '^#kpkg xsurf-k46 ' '$S38/j/stg/catalog' | grep -q ' kbootset=1.1.0.261113-44 '"
mod38 "$S38/k" c:56 ""
python3 "$GEN" --packages-conf none --kbootset-table none "$S38/k/stg" >/dev/null 2>"$S38/k/err"
check "--kbootset-table none: no table check (the row, no kbootset=)" \
    bash -c "grep -q '^#kpkg xsurf-k46 ' '$S38/k/stg/catalog' && ! grep '^#kpkg xsurf-k46 ' '$S38/k/stg/catalog' | grep -q kbootset="

# kbootset.conf's module-floor-base (C2-2 v8): a module floor at or below it
# is not written, and a need no higher than it asks for no floor
BASE38=1.1.0.261114-45
base38() { printf 'module-floor-base: %s\n' "${2:-$BASE38}" >> "$1/stg/kbootset.conf"; }
mod38 "$S38/l" c:56 "APKG_KBOOTSET=1.1.0.261114-45"; base38 "$S38/l"
gen38 "$S38/l"
check "base: a floor equal to the base (xsurf, -45): the row without kbootset=" \
    bash -c "grep -q '^#kpkg xsurf-k46 1.0.0-3 role=module line=k46 kabi=k46.1.0 pin=$MPIN size=' '$S38/l/stg/catalog'"
mod38 "$S38/m" c:68 "APKG_KBOOTSET=1.1.0.261115-46"; base38 "$S38/m"
gen38 "$S38/m"
check "base: a floor above the base (va2000, -46): kept" \
    bash -c "grep '^#kpkg xsurf-k46 ' '$S38/m/stg/catalog' | grep -q ' kbootset=1.1.0.261115-46 '"
mod38 "$S38/n" c:56 ""; base38 "$S38/n"
gen38 "$S38/n"
check "base: a major whose need is the base, no floor: accepted, no kbootset=" \
    bash -c "grep -q '^#kpkg xsurf-k46 ' '$S38/n/stg/catalog' && ! grep '^#kpkg xsurf-k46 ' '$S38/n/stg/catalog' | grep -q kbootset="
mod38 "$S38/o" c:68 ""; base38 "$S38/o"
gen38 "$S38/o"
check "base: a major whose need is above the base, no floor: still refused" \
    bash -c "! grep -q '^#kpkg xsurf-k46 ' '$S38/o/stg/catalog' && grep -q 'owns c 68, which needs kbootset 1.1.0.261115-46' '$S38/o/err'"
mod38 "$S38/p" c:56 "APKG_KBOOTSET=1.1.0.261101-34"; base38 "$S38/p"
gen38 "$S38/p"
check "base: a floor below a major's need is refused before the base drops it" \
    bash -c "! grep -q '^#kpkg xsurf-k46 ' '$S38/p/stg/catalog' && grep -q 'owns c 56, which needs kbootset 1.1.0.261114-45' '$S38/p/err'"
mod38 "$S38/q" "" "APKG_KBOOTSET=1.1.0.261113-44"; base38 "$S38/q"
gen38 "$S38/q"
check "base: no majors, a floor below the base (buddha's -44): no kbootset=" \
    bash -c "grep -q '^#kpkg xsurf-k46 ' '$S38/q/stg/catalog' && ! grep '^#kpkg xsurf-k46 ' '$S38/q/stg/catalog' | grep -q kbootset="
mkdir -p "$S38/r/conf"
mod38 "$S38/r" c:56 "APKG_KBOOTSET=1.1.0.261114-45"
printf 'module-floor-base: %s\n' "$BASE38" > "$S38/r/conf/kbootset.conf"
python3 "$GEN" --packages-conf "$S38/r/conf" --kbootset-table "$S38/table" "$S38/r/stg" >/dev/null 2>"$S38/r/err"
check "base: from the packages-conf layer (kernel/conf) the same" \
    bash -c "grep -q '^#kpkg xsurf-k46 ' '$S38/r/stg/catalog' && ! grep '^#kpkg xsurf-k46 ' '$S38/r/stg/catalog' | grep -q kbootset="
# no38 <dir> <desc> <stderr text>: rc 1 and no catalog written
no38() {
    rm -f "$1/stg/catalog"
    python3 "$GEN" --packages-conf "${4:-none}" --kbootset-table "$S38/table" "$1/stg" >/dev/null 2>"$1/err"
    local rc=$?
    if [ "$rc" -eq 1 ] && grep -q -- "$3" "$1/err" && [ ! -e "$1/stg/catalog" ]; then ok "$2"
    else bad "$2 (rc $rc)"; sed 's/^/        /' "$1/err" | tail -3; fi
}
mod38 "$S38/s" c:56 ""; base38 "$S38/s"; base38 "$S38/s" 1.1.0.261115-46
no38 "$S38/s" "base: two lines in one file: refused, rc 1" "more than one module-floor-base line"
mod38 "$S38/t" c:56 ""; base38 "$S38/t" 1.1.0-45
no38 "$S38/t" "base: not a kbootset version: refused, rc 1" "module-floor-base: '1.1.0-45' is not a kbootset package version"
mod38 "$S38/u" c:56 ""; base38 "$S38/u" 1.1.0.261031-33
no38 "$S38/u" "base: below the table's lowest version: refused, rc 1" "module-floor-base 1.1.0.261031-33 is below the registry table's lowest version 1.1.0.261101-34"
mkdir -p "$S38/v/conf"; mod38 "$S38/v" c:56 ""; base38 "$S38/v"
printf 'module-floor-base: 1.1.0.261115-46\n' > "$S38/v/conf/kbootset.conf"
no38 "$S38/v" "base: two layers that disagree: refused, rc 1, both named" "staging/kbootset.conf says module-floor-base: $BASE38; packages/kbootset.conf says module-floor-base: 1.1.0.261115-46" "$S38/v/conf"

# ---------------------------------------------------------------- T39 ----
# older-apkg-check.sh: the apkg of every earlier release reads a new tree;
# a module line refused for a kbootset= above module-floor-base waits.
echo "T39: older-apkg-check.sh, the earlier releases' apkg against a new tree"
OAC="$HERE/../older-apkg-check.sh"
S39="$WORK/t39"; mkdir -p "$S39/tree/1.1" "$S39/bin"
SHA39=$(printf '%064d' 0)
{   echo "#apkg-catalog 1"
    echo "toy|1.0|toy|toy-1.0.pkg|00000000000000000000000000000000|512|none|system|toy"
    echo "#ext kpkg 1"
    echo "#kpkg kern-k46 k46.1 role=kernel line=k46 kabi=k46.1.0 pin=gcc-x kbootset=1.1.0.261101-34 size=512 sha256=$SHA39 file=kern.pkg"
    echo "#kpkg low-k46 1.0 role=module line=k46 kabi=k46.1.0 pin=gcc-x kbootset=1.1.0.261114-45 size=512 sha256=$SHA39 file=low.pkg"
    echo "#kpkg high-k46 1.0 role=module line=k46 kabi=k46.1.0 pin=gcc-x kbootset=1.1.0.261115-46 size=512 sha256=$SHA39 file=high.pkg"
    echo "#end kpkg"; } > "$S39/tree/1.1/catalog"
printf '%s  catalog\n' "$(md5sum < "$S39/tree/1.1/catalog" | cut -c1-32)" > "$S39/tree/1.1/catalog.md5"
# a stand-in apkg: what it reads ($F39_ROWS, $F39_K) and refuses ($F39_REF)
cat > "$S39/bin/apkg" <<'EOS'
#!/bin/sh
[ "$1" = version ] && { echo "apkg 0.3.9"; exit 0; }
case $3 in
update) s=s; [ "${F39_ROWS:-1}" = 1 ] && s=
    echo "catalog updated: ${F39_ROWS:-1} package$s, ${F39_K:-3} kernel-space" ;;
list) for n in ${F39_REF:-}; do echo "$n 1.0 [refused] module x"; done; echo "toy 1.0 - system toy" ;;
info) echo "Refused:     ${F39_WHY:-only a kernel entry may carry kbootset=}" ;;
esac
EOS
chmod +x "$S39/bin/apkg"
oac39() { TMPDIR="$S39" sh "$OAC" --apkg-bin "$S39/bin/apkg" "$@" "$S39/tree/1.1" > "$S39/out" 2>&1; }
oac39 --floor-base 1.1.0.261114-45
check "every line read, none refused: rc 0, ok" \
    bash -c "test $? -eq 0 && grep -q '^ok   apkg 0.3.9 .*: reads 1 rows and 3 kernel-space lines$' '$S39/out'"
F39_K=2 oac39 --floor-base 1.1.0.261114-45
check "a line apkg does not read (the counts differ): rc 1, FAIL" \
    bash -c "test $? -eq 1 && grep -q '^FAIL apkg 0.3.9 .*does not read every line' '$S39/out'"
F39_REF=high-k46 oac39 --floor-base 1.1.0.261114-45
check "a module refused for a floor above the base: WAIT, rc 0" \
    bash -c "test $? -eq 0 && grep -q '^WAIT apkg 0.3.9 .*: high-k46: only a kernel entry may carry kbootset= (kbootset=1.1.0.261115-46 is above module-floor-base 1.1.0.261114-45' '$S39/out' && grep -q ', 1 waiting$' '$S39/out'"
F39_REF=low-k46 oac39 --floor-base 1.1.0.261114-45
check "a module refused for a floor at the base: FAIL, rc 1" \
    bash -c "test $? -eq 1 && grep -q '^FAIL apkg 0.3.9 .*: low-k46 is refused' '$S39/out'"
F39_REF=kern-k46 oac39 --floor-base 1.1.0.261114-45
check "a kernel line refused: FAIL, rc 1" \
    bash -c "test $? -eq 1 && grep -q '^FAIL apkg 0.3.9 .*: kern-k46 is refused' '$S39/out'"
printf 'x 1.0: 1.1.0.261114-45\nmodule-floor-base: 1.1.0.261114-45\n' > "$S39/kbconf"
F39_REF=high-k46 oac39 --kbootset-conf "$S39/kbconf"
check "the base from a kbootset.conf: the same WAIT" \
    bash -c "test $? -eq 0 && grep -q '^WAIT .*high-k46' '$S39/out'"
F39_REF=high-k46 oac39 --kbootset-conf "$S39/nosuch"
check "no base at all: a refused module fails" \
    bash -c "test $? -eq 1 && grep -q '^FAIL .*high-k46 is refused' '$S39/out'"
TMPDIR="$S39" sh "$OAC" --apkg-bin "$S39/bin/apkg" "$S39/nosuch" > "$S39/out" 2>&1
check "no tree: rc 2" test $? -eq 2
# a dependency floor (apkg 0.3.14): an older apkg waits; the tree's own apkg
# must know floors
cp "$S39/tree/1.1/catalog" "$S39/cat.save"
sed -i '/^toy|/s/|none|/|apkg>=0.3.14|/' "$S39/tree/1.1/catalog"
sed -i '/^toy|/a apkg|0.3.14|APKG|base/APKG-0.3.14.pkg|00000000000000000000000000000000|1|none|admin|apkg' "$S39/tree/1.1/catalog"
F39_ROWS=2 oac39 --floor-base 1.1.0.261114-45
check "a floored row, the tree's apkg 0.3.14: WAIT for apkg 0.3.9, rc 0" \
    bash -c "test $? -eq 0 && grep -q '^WAIT apkg 0.3.9 .*: toy: a dependency floor (apkg>=0.3.14)' '$S39/out' && grep -q ', 1 waiting$' '$S39/out'"
sed -i 's/^apkg|0.3.14|APKG|base\/APKG-0.3.14.pkg|/apkg|0.3.13|APKG|base\/APKG-0.3.13.pkg|/' "$S39/tree/1.1/catalog"
F39_ROWS=2 oac39 --floor-base 1.1.0.261114-45
check "  ... the tree's apkg 0.3.13: FAIL, rc 1" \
    bash -c "test $? -eq 1 && grep -q '^FAIL toy: its dependency floor (apkg>=0.3.14) needs apkg 0.3.14 or newer; the tree.s apkg is 0.3.13' '$S39/out'"
cp "$S39/cat.save" "$S39/tree/1.1/catalog"
# a mandatory key an older apkg predates (!deps= from 0.3.26): the row waits
# when the tree's apkg knows the key and the row is new since that release
k39() {     # k39 <keys on kern-k46> <tree apkg version or "">: the tree
    cp "$S39/cat.save" "$S39/tree/1.1/catalog"
    sed -i "/^#kpkg kern-k46 /s/ size=/ $1 size=/" "$S39/tree/1.1/catalog"
    [ -z "$2" ] || sed -i "/^toy|/a apkg|$2|APKG|base/APKG-$2.pkg|00000000000000000000000000000000|1|none|admin|apkg" "$S39/tree/1.1/catalog"
}
WHY39="unknown mandatory key !deps (this apkg is too old for it)"
k39 '!deps=amix-base>=1.0-46' 0.3.26
F39_ROWS=2 F39_REF=kern-k46 F39_WHY="$WHY39" oac39 --floor-base 1.1.0.261114-45
check "a kernel row's !deps= new in the tree, the tree's apkg 0.3.26: WAIT, rc 0" \
    bash -c "test $? -eq 0 && grep -q '^WAIT apkg 0.3.9 .*: kern-k46: $WHY39 (!deps= needs apkg 0.3.26; new since that release' '$S39/out' && grep -q ', 1 waiting$' '$S39/out'"
printf 'pkg kspace kern.pkg 512 %s\n' "$SHA39" > "$S39/lock"
F39_ROWS=2 F39_REF=kern-k46 F39_WHY="$WHY39" oac39 --floor-base 1.1.0.261114-45 --published-lock "$S39/lock"
check "  ... the same bytes in the release's published lock (a package of that release): FAIL, rc 1" \
    bash -c "test $? -eq 1 && grep -q '^FAIL apkg 0.3.9 .*: kern-k46 is refused: .*(a package of that release (its bytes are in lock)' '$S39/out'"
printf 'pkg kspace other.pkg 512 %064d\n' 1 > "$S39/lock"
F39_ROWS=2 F39_REF=kern-k46 F39_WHY="$WHY39" oac39 --floor-base 1.1.0.261114-45 --published-lock "$S39/lock"
check "  ... a lock without them: WAIT, rc 0" bash -c "test $? -eq 0 && grep -q '^WAIT .*kern-k46' '$S39/out'"
F39_ROWS=2 F39_REF=kern-k46 F39_WHY="$WHY39" oac39 --floor-base 1.1.0.261114-45 --published-lock "$S39/nosuch"
check "  ... a named lock that is not there: FAIL, rc 1" bash -c "test $? -eq 1 && grep -q '^FAIL .*no published lock' '$S39/out'"
k39 '!deps=amix-base>=1.0-46' 0.3.25
F39_ROWS=2 F39_REF=kern-k46 F39_WHY="$WHY39" oac39 --floor-base 1.1.0.261114-45
check "  ... the tree's apkg 0.3.25 does not know !deps=: FAIL, rc 1 (no apkg of the tree installs it)" \
    bash -c "test $? -eq 1 && grep -q '^FAIL .*kern-k46 is refused: .*(!deps= needs apkg 0.3.26; the tree.s apkg is 0.3.25)' '$S39/out'"
k39 '!deps=amix-base>=1.0-46' ""
F39_REF=kern-k46 F39_WHY="$WHY39" oac39 --floor-base 1.1.0.261114-45
check "  ... no apkg row (the old apkg cannot upgrade itself): FAIL, rc 1" \
    bash -c "test $? -eq 1 && grep -q '^FAIL .*the tree.s apkg is missing' '$S39/out'"
k39 '!frob=1' 0.3.26
F39_ROWS=2 F39_REF=kern-k46 F39_WHY="unknown mandatory key !frob" oac39 --floor-base 1.1.0.261114-45
check "an unknown mandatory key: FAIL, rc 1" bash -c "test $? -eq 1 && grep -q '^FAIL .*(!frob is a key no apkg knows)' '$S39/out'"
k39 '!apkg=0.3.20' 0.3.26
F39_ROWS=2 F39_REF=kern-k46 F39_WHY="it needs apkg 0.3.20" oac39 --floor-base 1.1.0.261114-45
check "!apkg=0.3.20, the tree's apkg 0.3.26: WAIT, rc 0" bash -c "test $? -eq 0 && grep -q '^WAIT .*(!apkg= needs apkg 0.3.20' '$S39/out'"
k39 '!apkg=0.3.30' 0.3.26
F39_ROWS=2 F39_REF=kern-k46 F39_WHY="it needs apkg 0.3.30" oac39 --floor-base 1.1.0.261114-45
check "  ... !apkg=0.3.30: FAIL, rc 1" bash -c "test $? -eq 1 && grep -q '^FAIL .*(!apkg= needs apkg 0.3.30; the tree.s apkg is 0.3.26)' '$S39/out'"
k39 '!deps=amix-base>=1.0-46' 0.3.26
F39_ROWS=2 F39_REF=toy F39_WHY="$WHY39" oac39 --floor-base 1.1.0.261114-45
check "an ordinary row refused (no mandatory key to wait on): FAIL, rc 1" bash -c "test $? -eq 1 && grep -q '^FAIL apkg 0.3.9 .*: toy is refused' '$S39/out'"
cp "$S39/cat.save" "$S39/tree/1.1/catalog"
# the real thing: apkg 0.3.11 from the release tag 1.1.1, when the clone has it
if git -C "$HERE" rev-parse -q --verify "refs/tags/1.1.1^{}" >/dev/null 2>&1; then
    TMPDIR="$S39" sh "$OAC" --ref 1.1.1 --floor-base 1.1.0.261114-45 "$S39/tree/1.1" > "$S39/real" 2>&1
    check "apkg 0.3.11 (tag 1.1.1): the -45 module line fails, the -46 one waits, rc 1" \
        bash -c "test $? -eq 1 && grep -q '^FAIL apkg 0.3.11 (1.1.1): low-k46 is refused: only a kernel entry may carry kbootset=' '$S39/real' && grep -q '^WAIT apkg 0.3.11 (1.1.1): high-k46' '$S39/real'"
    sed -i '/^#kpkg low-k46 /s/ kbootset=1.1.0.261114-45//' "$S39/tree/1.1/catalog"
    printf '%s  catalog\n' "$(md5sum < "$S39/tree/1.1/catalog" | cut -c1-32)" > "$S39/tree/1.1/catalog.md5"
    TMPDIR="$S39" sh "$OAC" --ref 1.1.1 --floor-base 1.1.0.261114-45 "$S39/tree/1.1" > "$S39/real" 2>&1
    check "  ... without that key: apkg 0.3.11 reads it, rc 0" \
        bash -c "test $? -eq 0 && grep -q '^ok   apkg 0.3.11 (1.1.1): reads 1 rows and 3 kernel-space lines, 1 waiting$' '$S39/real'"
else
    echo "  skip- older-apkg-check against apkg 0.3.11 (no tag 1.1.1 in this clone)"
fi

# --------------------------------------------------------------- T40 ----
# a dependency's floor, "name>=version" (apkg 0.3.14), from APKG_DEPS or
# deps.conf, into the deps field as written; any other operator SKIPs
echo "T40: dependency floors in gen-catalog"
S40="$WORK/t40"
syn40() {   # syn40 <dir> <PKG> <VERSION> <APKG_DEPS>: a synthetic datastream (T6's way)
    mkdir -p "$1/b/$2"
    printf 'PKG=%s\nNAME=%s\nARCH=Amiga\nVERSION=%s\nCATEGORY=application\nAPKG_DEPS=%s\nCLASSES=none\n' \
        "$2" "$2" "$3" "$4" > "$1/b/$2/pkginfo"
    printf ': 1 1\n1 i pkginfo 200 12345 1234567890\n' > "$1/b/$2/pkgmap"
    { printf '# PaCkAgE DaTaStReAm\n%s 1 1\n# end of header\n' "$2"; head -c 512 /dev/zero; } |
        head -c 512 > "$1/b/hdr"
    ( cd "$1/b" && printf '%s/pkginfo\n%s/pkgmap\n' "$2" "$2" | cpio -o -H odc --quiet > arch1 )
    cat "$1/b/hdr" "$1/b/arch1" > "$1/$2.pkg"
    rm -rf "${1:?}/b"
}
mkdir -p "$S40/a" "$S40/c" "$S40/d"
syn40 "$S40/a" FLAPP 2.0 'FLLIB>=1.0-5,other'
syn40 "$S40/a" FLLIB 1.0-2 ''
python3 "$GEN" --packages-conf none "$S40/a" >"$S40/out" 2>"$S40/err"
check "a floor from APKG_DEPS goes into the deps field as written" \
    test "$(field "$S40/a/catalog" flapp 7)" = "FLLIB>=1.0-5,other"
syn40 "$S40/c" FLBAD 1.0 'fllib>1.0'
python3 "$GEN" --packages-conf none "$S40/c" >"$S40/out" 2>"$S40/err"
check "'name>version' SKIPs the package, naming the form; no catalog" \
    bash -c "test ! -e '$S40/c/catalog' && grep -q \"SKIP FLBAD.pkg: dependency 'fllib>1.0': a floor is written 'name>=version'\" '$S40/err'"
syn40 "$S40/d" FLBAD2 1.0 'fllib>=1 0'
python3 "$GEN" --packages-conf none "$S40/d" >"$S40/out" 2>"$S40/err"
check "a floor with a space SKIPs the package" \
    bash -c "test ! -e '$S40/d/catalog' && grep -q 'SKIP FLBAD2.pkg' '$S40/err'"
mkdir -p "$S40/b"
syn40 "$S40/b" FLAPP 2.0 ''
syn40 "$S40/b" FLLIB 1.0-2 ''
printf 'flapp: fllib>=1.0-5\n' > "$S40/b/deps.conf"
python3 "$GEN" --packages-conf none "$S40/b" >"$S40/out" 2>"$S40/err"
check "a floor from deps.conf" test "$(field "$S40/b/catalog" flapp 7)" = "fllib>=1.0-5"
check "  ... above the version this catalog has: a warning, the catalog written" \
    bash -c "grep -q 'warning: flapp needs fllib 1.0-5 or newer; this catalog has fllib 1.0-2' '$S40/err' && test -s '$S40/b/catalog'"
if [ -x "$APKGH" ]; then
    mkdir -p "$S40/root/var/apkg/cache"
    printf 'repo=file://%s\ncachedir=%s/var/apkg/cache\nadmin=%s/admin\n' "$S40/b" "$S40/root" "$S40/root" > "$S40/root/apkg.conf"
    APKG_ROOT="$S40/root" "$APKGH" -c "$S40/root/apkg.conf" update >/dev/null 2>&1
    APKG_ROOT="$S40/root" "$APKGH" -c "$S40/root/apkg.conf" info flapp >"$S40/info" 2>&1
    check "  ... and this apkg reads it: 'fllib (1.0-5 or newer)'" grep -q '^Depends: *fllib (1.0-5 or newer)$' "$S40/info"
fi

# ---------------------------------------------------------------- T41 ----
# pkgrm copies a contents line that does not name the package as it is,
# without parsing it: removing TA keeps every other line byte for byte, takes
# TA off a shared line, and leaves TAB (whose name holds "TA") and a TZ path
# holding "TA" alone.
echo "T41: pkgrm and the contents lines of other packages"
S41="$WORK/t41"; mkdir -p "$S41"
if [ -x "$HB/pkgadd" ] && [ -x "$HB/pkgrm" ] && [ -x "$HB/pkgmk" ] && command -v fakeroot >/dev/null 2>&1; then
    mk41() { # mk41 <pkg> <path>...: a package of those files under /opt
        local p="$1" d="$S41/$1" f; shift; mkdir -p "$d/src" "$d/spool"
        printf 'PKG=%s\nNAME=%s\nVERSION=1.0\nARCH=Amiga\nCATEGORY=application\nCLASSES=none\nBASEDIR=/\n' "$p" "$p" > "$d/pkginfo"
        printf 'i pkginfo=%s/pkginfo\nd none /opt 0755 root sys\n' "$d" > "$d/prototype"
        for f in "$@"; do
            printf 'd none %s 0755 root sys\n' "$(dirname "$f")" >> "$d/prototype"
            echo "$p" > "$d/src/$(basename "$f")"
            printf 'f none %s=%s/src/%s 0644 root sys\n' "$f" "$d" "$(basename "$f")" >> "$d/prototype"
        done
        ( cd "$d" && "$HB/pkgmk" -o -d "$d/spool" -f prototype && "$HB/pkgtrans" -s "$d/spool" "$d/$p.pkg" "$p" ) >"$WORK/t41.mk" 2>&1
    }
    mk41 TA /opt/ta/f1 /opt/shared/s
    mk41 TAB /opt/tab/g /opt/shared/s
    mk41 TZ /opt/tz/z /opt/tz/TAx
    printf 'mail=\ninstance=overwrite\npartial=nocheck\nrunlevel=nocheck\nidepend=nocheck\nrdepend=nocheck\nspace=nocheck\nsetuid=nocheck\nconflict=nocheck\naction=nocheck\nbasedir=default\n' > "$S41/admin"
    R41="$S41/root"; mkdir -p "$R41/etc" "$R41/var/sadm/install"
    printf 'root:x:%s:%s::/:/bin/sh\n' "$(id -u)" "$(id -g)" > "$R41/etc/passwd"
    printf 'root::%s:\nsys::%s:\n' "$(id -g)" "$(id -g)" > "$R41/etc/group"
    SAVE41="$WORK/t41-fake"; : > "$SAVE41"
    e41() { local c="$1"; shift; fakeroot -i "$SAVE41" -s "$SAVE41" "$HB/$c" -R "$R41" -n -a "$S41/admin" "$@" < /dev/null >>"$WORK/t41.out" 2>&1; }
    r41=0; for p in TA TAB TZ; do e41 pkgadd -d "$S41/$p/$p.pkg" "$p" || r41=1; done
    check "TA, TAB and TZ install" test "$r41" -eq 0
    C41=$(find "$R41" -path '*/var/sadm/install/contents' | head -1)
    grep -v '^#' "$C41" > "$S41/before"
    e41 pkgrm TA
    check "pkgrm TA: rc 0" test $? -eq 0
    grep -v '^#' "$C41" > "$S41/after"
    check "  ... the lines without \"TA\" are the same bytes" bash -c "diff <(grep -v TA '$S41/before') <(grep -v TA '$S41/after')"
    check "  ... no line names the package TA" bash -c "! grep -E ' [-+*~!%]?TA( |:|\\\\|\$)' '$S41/after'"
    check "  ... TA's own paths are gone" bash -c "! grep -E '^/opt/ta[ /]' '$S41/after' && test ! -e '$R41/opt/ta/f1'"
    check "  ... the shared file stays, TAB's alone" bash -c "grep -E '^/opt/shared/s ' '$S41/after' | grep -q ' TAB\$' && test -e '$R41/opt/shared/s'"
    check "  ... TAB's and TZ's lines are as they were" bash -c "diff <(grep -E '^/opt/(tab|tz)' '$S41/before') <(grep -E '^/opt/(tab|tz)' '$S41/after')"
    check "  ... one line fewer for each of TA's own paths" test "$(( $(wc -l < "$S41/before") - $(wc -l < "$S41/after") ))" -eq 2
else
    echo "  skip- pkgrm and the contents lines of other packages (no host engine or fakeroot)"
fi

# ---------------------------------------------------------------- T42 ----
# The engine's pkgrm keeps what apkg removes: a package whose installed
# pkginfo says APKG_ESSENTIAL=yes, and a package with a kernel-space record
# <root>/var/apkg/kpkg/<pkginst> (an instance <pkginst>.<n> by its
# <pkginst>'s record).  Each refusal is rc 1, one line naming apkg, and
# nothing removed; -E removes either as before; APKG_ESSENTIAL=no and a
# package without a record are not touched by the guards.
echo "T42: pkgrm guards: essential packages and kernel-space records"
S42="$WORK/t42"; mkdir -p "$S42"
if [ -x "$HB/pkgadd" ] && [ -x "$HB/pkgrm" ] && [ -x "$HB/pkgmk" ] && command -v fakeroot >/dev/null 2>&1; then
    mk42() { # mk42 <pkg> <extra pkginfo line or ""> [version [dir]]: one file /opt/<pkg>/f
        local p="$1" d="$S42/${4:-$1}"; mkdir -p "$d/src" "$d/spool"
        printf 'PKG=%s\nNAME=%s\nVERSION=%s\nARCH=Amiga\nCATEGORY=application\nCLASSES=none\nBASEDIR=/\n' "$p" "$p" "${3:-1.0}" > "$d/pkginfo"
        [ -n "$2" ] && printf '%s\n' "$2" >> "$d/pkginfo"
        echo "$p" > "$d/src/f"
        printf 'i pkginfo=%s/pkginfo\nd none /opt 0755 root sys\nd none /opt/%s 0755 root sys\nf none /opt/%s/f=%s/src/f 0644 root sys\n' \
            "$d" "$p" "$p" "$d" > "$d/prototype"
        ( cd "$d" && "$HB/pkgmk" -o -d "$d/spool" -f prototype && "$HB/pkgtrans" -s "$d/spool" "$d/$p.pkg" "$p" ) >"$WORK/t42.mk" 2>&1
    }
    mk42 ESS 'APKG_ESSENTIAL=yes'
    mk42 ESSB 'APKG_ESSENTIAL= yes '
    mk42 NOTESS 'APKG_ESSENTIAL=no'
    mk42 KMOD 'MAXINST=2'
    mk42 PLAIN ''
    mk42 KMOD 'MAXINST=2' 2.0 KMOD2
    printf 'mail=\ninstance=unique\npartial=nocheck\nrunlevel=nocheck\nidepend=nocheck\nrdepend=nocheck\nspace=nocheck\nsetuid=nocheck\nconflict=nocheck\naction=nocheck\nbasedir=default\n' > "$S42/admin"
    R42="$S42/root"; mkdir -p "$R42/etc" "$R42/var/sadm/install" "$R42/var/apkg/kpkg"
    printf 'root:x:%s:%s::/:/bin/sh\n' "$(id -u)" "$(id -g)" > "$R42/etc/passwd"
    printf 'root::%s:\nsys::%s:\n' "$(id -g)" "$(id -g)" > "$R42/etc/group"
    SAVE42="$WORK/t42-fake"; : > "$SAVE42"
    # the record first: fakeroot's saved database keeps the mode of files
    # removed under it by inode, and a record written later may get such
    # an inode back and look like a directory inside fakeroot
    printf 'name kmod\nversion 1.0\nrole module\n' > "$R42/var/apkg/kpkg/KMOD"
    e42() { local c="$1"; shift; fakeroot -i "$SAVE42" -s "$SAVE42" "$HB/$c" -R "$R42" -n -a "$S42/admin" "$@" < /dev/null >"$WORK/t42.out" 2>&1; }
    r42=0; for p in ESS ESSB NOTESS KMOD PLAIN; do e42 pkgadd -d "$S42/$p/$p.pkg" "$p" >>"$WORK/t42.log" 2>&1 || r42=1; cat "$WORK/t42.out" >> "$WORK/t42.log"; done
    e42 pkgadd -d "$S42/KMOD2/KMOD.pkg" KMOD; cat "$WORK/t42.out" >> "$WORK/t42.log"     # 2.0 under instance=unique: KMOD.2
    # the host engine's sadm tree is under its compiled prefix, inside the root
    C42=$(find "$R42" -path '*/var/sadm/install/contents' | head -1); SP42=$(dirname "$(dirname "$C42")")/pkg
    check "ESS, ESSB, NOTESS, KMOD, KMOD.2 and PLAIN install" bash -c "test $r42 -eq 0 && test -d '$SP42/KMOD.2' && test -d '$SP42/PLAIN'"
    check "  ... fakeroot's database has no entry for the record's inode" \
        bash -c "! grep -q \",ino=\$(stat -c %i '$R42/var/apkg/kpkg/KMOD'),\" '$SAVE42'"
    e42 pkgrm ESS; rc=$?
    check "pkgrm ESS (APKG_ESSENTIAL=yes): rc 1" test "$rc" -eq 1
    check "  ... one line that names apkg and the override" \
        grep -qx 'pkgrm: ERROR: <ESS> is an essential package (APKG_ESSENTIAL=yes): the system may not boot without it; not removed (apkg --force-remove-essential remove, or pkgrm -E, overrides)' "$WORK/t42.out"
    check "  ... nothing removed" bash -c "test -f '$R42/opt/ESS/f' && test -d '$SP42/ESS' && grep -q '^/opt/ESS/f .* ESS\$' '$C42'"
    e42 pkgrm ESSB; rc=$?
    check "pkgrm ESSB (APKG_ESSENTIAL= yes , blanks): rc 1, kept" bash -c "test $rc -eq 1 && test -f '$R42/opt/ESSB/f'"
    e42 pkgrm NOTESS
    check "pkgrm NOTESS (APKG_ESSENTIAL=no): rc 0, removed" bash -c "test $? -eq 0 && test ! -e '$R42/opt/NOTESS/f' && test ! -d '$SP42/NOTESS'"
    e42 pkgrm KMOD; rc=$?
    check "pkgrm KMOD (record var/apkg/kpkg/KMOD): rc 1" test "$rc" -eq 1
    check "  ... says kernel-space and apkg remove" \
        grep -qx "pkgrm: ERROR: <KMOD> is a kernel-space package (record $R42/var/apkg/kpkg/KMOD): not removed; remove it with apkg remove, which also updates the boot generation" "$WORK/t42.out"
    check "  ... nothing removed, the record stays" bash -c "test -f '$R42/opt/KMOD/f' && test -d '$SP42/KMOD' && test -f '$R42/var/apkg/kpkg/KMOD'"
    e42 pkgrm KMOD.2; rc=$?
    check "pkgrm KMOD.2 (an instance of KMOD, by KMOD's record): rc 1, kept" bash -c "test $rc -eq 1 && test -d '$SP42/KMOD.2'"
    e42 pkgrm -E ESS
    check "pkgrm -E ESS: rc 0, removed" bash -c "test $? -eq 0 && test ! -e '$R42/opt/ESS/f' && test ! -d '$SP42/ESS' && ! grep -q ' ESS\$' '$C42'"
    e42 pkgrm -E KMOD.2
    check "pkgrm -E KMOD.2: rc 0, removed; the record is not pkgrm's" bash -c "test $? -eq 0 && test ! -d '$SP42/KMOD.2' && test -f '$R42/var/apkg/kpkg/KMOD'"
    e42 pkgrm -E KMOD
    check "pkgrm -E KMOD: rc 0, removed" bash -c "test $? -eq 0 && test ! -e '$R42/opt/KMOD/f' && test ! -d '$SP42/KMOD'"
    e42 pkgrm ESSB PLAIN; rc=$?
    check "pkgrm -n ESSB PLAIN: rc not 0, ESSB kept, and PLAIN too (-n stops after a failure, as ever)" \
        bash -c "test $rc -ne 0 && test -f '$R42/opt/ESSB/f' && test -f '$R42/opt/PLAIN/f'"
    e42 pkgrm PLAIN
    check "pkgrm PLAIN (neither): rc 0, removed" bash -c "test $? -eq 0 && test ! -e '$R42/opt/PLAIN/f'"
else
    echo "  skip- pkgrm guards (no host engine or fakeroot)"
fi

# -------------------------------------------------------------- done ----
echo
echo "repo tools: $PASS passed, $FAIL failed"
test "$FAIL" -eq 0
