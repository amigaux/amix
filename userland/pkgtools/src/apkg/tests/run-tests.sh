#!/bin/sh
# run-tests.sh - host-side functional tests for apkg.
#
# Copyright (c) 2026 Jussi Alanärä.  MIT license - see ../LICENSE.
#
# Strictly localhost: a fixture repo served by python3 -m http.server
# on 127.0.0.1, pkgadd/pkgrm replaced by shim scripts that log their
# argv, and the /var/sadm + /var/apkg + /etc/apkg.conf tree faked
# under a scratch root selected with the APKG_ROOT environment
# variable (a compiled-in prefix override, added precisely for this).
#
# Usage: sh tests/run-tests.sh   (or: make test)

set -u

SRC=$(cd "$(dirname "$0")/.." && pwd)
TESTS=$SRC/tests
WORK=$TESTS/work
APKG=$SRC/apkg

PASS=0
FAIL=0

ok() {
    PASS=$((PASS + 1))
    echo "PASS: $1"
}

bad() {
    FAIL=$((FAIL + 1))
    echo "FAIL: $1"
    if [ -n "${2:-}" ]; then
        echo "----- output -----"
        echo "$2"
        echo "------------------"
    fi
}

# run <expected-rc> <desc> <cmd...>; captures combined output in $OUT
run() {
    want=$1; desc=$2; shift 2
    OUT=$("$@" 2>&1)
    rc=$?
    if [ "$rc" -eq "$want" ]; then
        ok "$desc"
    else
        bad "$desc (rc=$rc, wanted $want)" "$OUT"
    fi
}

# st NAME CMD...: CMD under strace (fsync, rename) into $WORK/NAME.st when
# the host has strace, else CMD alone; synced NAME FILE: in that trace FILE.n
# is fsynced, then renamed to FILE, then FILE's directory fsynced (0.3.29)
st() {
    n=$1; shift
    rm -f "$WORK/$n.st"
    if command -v strace >/dev/null 2>&1; then
        strace -f -y -qq -o "$WORK/$n.st" -e trace=fsync,rename "$@"
    else
        "$@"
    fi
}
synced() {
    python3 -I - "$WORK/$1.st" "$2" <<'EOS'
import re, sys, os
lines = open(sys.argv[1]).read().splitlines()
f = sys.argv[2]; d = os.path.dirname(f)
def at(pat, start):
    for i in range(start, len(lines)):
        if re.search(pat, lines[i]):
            return i
    return -1
a = at(r'fsync\(\d+<' + re.escape(f + '.n') + r'>\) = 0', 0)
b = at(r'rename\("' + re.escape(f + '.n') + r'", "' + re.escape(f) + r'"\) = 0', a + 1) if a >= 0 else -1
c = at(r'fsync\(\d+<' + re.escape(d) + r'>\) = 0', b + 1) if b >= 0 else -1
sys.exit(0 if c >= 0 else 1)
EOS
}

# ---------------------------------------------------------------- setup

command -v python3 >/dev/null || { echo "python3 required"; exit 1; }
command -v md5sum  >/dev/null || { echo "md5sum required"; exit 1; }

echo "== building host apkg =="
make -C "$SRC" host >/dev/null || { echo "host build failed"; exit 1; }

rm -rf "${WORK:?}"
mkdir -p "$WORK/repo/pkgs" "$WORK/badrepo" "$WORK/badmd5repo" \
         "$WORK/bin" "$WORK/root/etc" "$WORK/root/var/apkg" \
         "$WORK/root/var/sadm/install" \
         "$WORK/root/var/sadm/pkg/SAMEPKG" \
         "$WORK/root/var/sadm/pkg/OLDPKG" \
         "$WORK/root/var/sadm/pkg/UNVER" \
         "$WORK/root/var/sadm/pkg/FDEP" \
         "$WORK/root/var/sadm/pkg/FTOP"

ROOT=$WORK/root
SHIMLOG=$WORK/shim.log
: > "$SHIMLOG"

# --- fake packages (content only needs to be stable bytes) ---
mkpkg() {
    printf 'fake SVR4 datastream for %s\n' "$1" > "$WORK/repo/pkgs/$1"
    dd if=/dev/urandom of="$WORK/repo/pkgs/$1.pad" bs=256 count=1 2>/dev/null
    cat "$WORK/repo/pkgs/$1.pad" >> "$WORK/repo/pkgs/$1"
    rm -f "${WORK:?}/repo/pkgs/${1:?}.pad"
}
for f in foo-1.0.pkg bar-2.0.pkg baz-1.1.pkg oldpkg-2.0.pkg \
         samepkg-1.0.pkg unver-1.5.pkg corrupt-1.0.pkg \
         fdep-1.0.pkg ftop-1.0.pkg dtop-1.0.pkg; do
    mkpkg "$f"
done
# categorized-subdirectory package: the catalog filename carries a '/'
# (repo layout pkgs/stock/, pkgs/base/, ...); the cache uses the basename
mkdir -p "$WORK/repo/pkgs/stock"
mkpkg "stock/net-2.1.pkg"
# compressed package: gzip's zcat reads it regardless of suffix
printf 'fake SVR4 datastream for zpkg-1.0.pkg\n' > "$WORK/zpkg-plain"
gzip -c "$WORK/zpkg-plain" > "$WORK/repo/pkgs/zpkg-1.0.pkg.Z"

md5of() { md5sum "$1" | cut -d' ' -f1; }
sizeof() { wc -c < "$1" | tr -d ' '; }

P=$WORK/repo/pkgs
cat > "$WORK/repo/catalog" <<EOF
#apkg-catalog 1
# fixture catalog for apkg tests
foo|1.0|FOO|foo-1.0.pkg|$(md5of $P/foo-1.0.pkg)|$(sizeof $P/foo-1.0.pkg)|none|system|Foo base library
bar|2.0|BAR|bar-2.0.pkg|$(md5of $P/bar-2.0.pkg)|$(sizeof $P/bar-2.0.pkg)|foo|system|Bar tool that depends on foo
baz|1.1|BAZ|baz-1.1.pkg|$(md5of $P/baz-1.1.pkg)|$(sizeof $P/baz-1.1.pkg)|bar|system|Baz application that depends on bar
oldpkg|2.0|OLDPKG|oldpkg-2.0.pkg|$(md5of $P/oldpkg-2.0.pkg)|$(sizeof $P/oldpkg-2.0.pkg)|none|system|Upgradable package fixture
samepkg|1.0|SAMEPKG|samepkg-1.0.pkg|$(md5of $P/samepkg-1.0.pkg)|$(sizeof $P/samepkg-1.0.pkg)|none|system|Already installed package
unver|1.5|UNVER|unver-1.5.pkg|$(md5of $P/unver-1.5.pkg)|$(sizeof $P/unver-1.5.pkg)|none|system|Installed but VERSION-less package
misdep|1.0|MISDEP|misdep-1.0.pkg|00000000000000000000000000000000|1|nosuchpkg|system|Package with a missing dependency
cyca|1.0|CYCA|cyca-1.0.pkg|00000000000000000000000000000000|1|cycb|system|Dependency cycle half A
cycb|1.0|CYCB|cycb-1.0.pkg|00000000000000000000000000000000|1|cyca|system|Dependency cycle half B
corrupt|1.0|CORRUPT|corrupt-1.0.pkg|ffffffffffffffffffffffffffffffff|$(sizeof $P/corrupt-1.0.pkg)|none|system|Catalog md5 never matches this file
zpkg|1.0|ZPKG|zpkg-1.0.pkg.Z|$(md5of $P/zpkg-1.0.pkg.Z)|$(sizeof $P/zpkg-1.0.pkg.Z)|none|system|Compressed dot-Z package
net|2.1|NETPKG|stock/net-2.1.pkg|$(md5of $P/stock/net-2.1.pkg)|$(sizeof $P/stock/net-2.1.pkg)|none|system|Package living in a repo subdirectory
fdep|1.0|FDEP|fdep-1.0.pkg|$(md5of $P/fdep-1.0.pkg)|$(sizeof $P/fdep-1.0.pkg)|none|system|Installed dependency, same version as the catalog
ftop|1.0|FTOP|ftop-1.0.pkg|$(md5of $P/ftop-1.0.pkg)|$(sizeof $P/ftop-1.0.pkg)|fdep|system|Installed package whose dep fdep is also installed
dtop|1.0|DTOP|dtop-1.0.pkg|$(md5of $P/dtop-1.0.pkg)|$(sizeof $P/dtop-1.0.pkg)|oldpkg|system|Not installed; depends on the upgradable oldpkg
EOF
md5sum "$WORK/repo/catalog" > "$WORK/repo/catalog.md5"

# bad-header repo: valid-looking lines, no magic first line
cat > "$WORK/badrepo/catalog" <<EOF
foo|1.0|FOO|foo-1.0.pkg|00000000000000000000000000000000|1|none|system|No header here
EOF

# bad-md5 repo: fine catalog, lying catalog.md5
cp "$WORK/repo/catalog" "$WORK/badmd5repo/catalog"
echo "deadbeefdeadbeefdeadbeefdeadbeef  catalog" > "$WORK/badmd5repo/catalog.md5"

# --- pkgadd/pkgrm shims (log argv; the real engine's lock is fixed, so
#     apkg no longer clears any lock and the shims model none) ---
cat > "$WORK/bin/pkgadd-shim" <<EOF
#!/bin/sh
echo "pkgadd \$*" >> $SHIMLOG
exit 0
EOF
cat > "$WORK/bin/pkgrm-shim" <<EOF
#!/bin/sh
echo "pkgrm \$*" >> $SHIMLOG
exit 0
EOF
cat > "$WORK/bin/pkgadd-fail" <<EOF
#!/bin/sh
echo "pkgadd-fail \$*" >> $SHIMLOG
exit 1
EOF
# pkgadd-prompt: models the stock 1991 pkgadd that PROMPTS (conflict /
# "Do you want to continue") even under -n on some error paths -- it reads a
# line from stdin.  A batch/installer run feeds no stdin, so on EOF (apkg
# redirects the child to /dev/null -- the fail-fast fix) it ABORTS non-zero, like
# the real engine.  On a NEVER-EOF stdin (the pre-fix inherited-console
# case) the read would BLOCK FOREVER -- which is exactly the metal wedge.
cat > "$WORK/bin/pkgadd-prompt" <<EOF
#!/bin/sh
echo "pkgadd-prompt \$*" >> $SHIMLOG
printf 'Do you want to continue with the installation [y,n,?] '
if read answer; then
    [ "\$answer" = y ] && exit 0
    echo "aborted at user request"; exit 3
else
    echo; echo "No changes were made to the system."; exit 3
fi
EOF
chmod +x "$WORK/bin/pkgadd-shim" "$WORK/bin/pkgrm-shim" \
         "$WORK/bin/pkgadd-fail" "$WORK/bin/pkgadd-prompt"

# --- fake installed state (/var/sadm/pkg/<PKGINST>/pkginfo) ---
cat > "$ROOT/var/sadm/pkg/SAMEPKG/pkginfo" <<EOF
PKG=SAMEPKG
NAME=Already installed package
VERSION=1.0
CATEGORY=system
EOF
cat > "$ROOT/var/sadm/pkg/OLDPKG/pkginfo" <<EOF
PKG=OLDPKG
NAME=Upgradable package fixture
VERSION=1.0
CATEGORY=system
EOF
cat > "$ROOT/var/sadm/pkg/UNVER/pkginfo" <<EOF
PKG=UNVER
NAME=Installed but VERSION-less package
CATEGORY=system
EOF
# force-scope fixtures: a named package AND its dependency both installed
# at exactly the catalog version, so -f has something to over-reach into
cat > "$ROOT/var/sadm/pkg/FDEP/pkginfo" <<EOF
PKG=FDEP
NAME=Installed dependency
VERSION=1.0
CATEGORY=system
EOF
cat > "$ROOT/var/sadm/pkg/FTOP/pkginfo" <<EOF
PKG=FTOP
NAME=Installed package with an installed dep
VERSION=1.0
CATEGORY=system
EOF

# admin file (content irrelevant to the shims; presence mirrors reality).
# The comment line is a MARKER: conf_adminfile() derives <admin>.overwrite
# from this file, so seeing the marker there proves the operator's own keys
# were carried across rather than a stock body being dropped on top.
mkadmin() {
    cat > "$ROOT/var/apkg/admin" <<EOF
# apkg-test-admin-marker
instance=quit
action=nocheck
mail=
EOF
}
mkadmin

# --- servers ---
freeport() {
    python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()'
}
wait_port() {
    n=0
    while [ $n -lt 50 ]; do
        if python3 -c "import socket
s=socket.socket(); s.settimeout(0.2)
s.connect(('127.0.0.1', $1)); s.close()" 2>/dev/null; then
            return 0
        fi
        n=$((n + 1))
        sleep 0.1
    done
    return 1
}

PORT=$(freeport)
( cd "$WORK" && exec python3 -m http.server "$PORT" --bind 127.0.0.1 ) \
    >/dev/null 2>&1 &
SRV_PID=$!

RPORT=$(freeport)
python3 "$TESTS/redirect-server.py" "$RPORT" "$WORK" >/dev/null 2>&1 &
RSRV_PID=$!

# slow/stall server for the inactivity-timeout tests: 64 KB per write,
# 0.5 s between writes, and a 256-byte prefix before going silent.
SPORT=$(freeport)
python3 "$TESTS/slow-server.py" "$SPORT" "$WORK" 65536 0.5 256 \
    >/dev/null 2>&1 &
SSRV_PID=$!

DEADPORT=$(freeport)   # nothing listens here: the network-down case

cleanup() {
    kill "$SRV_PID" "$RSRV_PID" "$SSRV_PID" 2>/dev/null
    wait "$SRV_PID" "$RSRV_PID" "$SSRV_PID" 2>/dev/null
}
trap cleanup EXIT INT TERM

wait_port "$PORT"  || { echo "http.server did not come up"; exit 1; }
wait_port "$RPORT" || { echo "redirect server did not come up"; exit 1; }
wait_port "$SPORT" || { echo "slow server did not come up"; exit 1; }

# --- config files ---
mkconf() {
    cat > "$1" <<EOF
# apkg test configuration
repo=$2
cachedir=$ROOT/var/apkg/cache
keepcache=1
pkgadd=$3
pkgrm=$WORK/bin/pkgrm-shim
admin=$ROOT/var/apkg/admin
timeout=${4:-10}
retries=0
retry_delay=0
EOF
}
CONF=$ROOT/etc/apkg.conf     # default location under APKG_ROOT
mkconf "$CONF"                "http://127.0.0.1:$PORT/repo"      "$WORK/bin/pkgadd-shim"
mkconf "$WORK/conf-fail"      "http://127.0.0.1:$PORT/repo"      "$WORK/bin/pkgadd-fail"
mkconf "$WORK/conf-prompt"    "http://127.0.0.1:$PORT/repo"      "$WORK/bin/pkgadd-prompt"
mkconf "$WORK/conf-badhdr"    "http://127.0.0.1:$PORT/badrepo"   "$WORK/bin/pkgadd-shim"
mkconf "$WORK/conf-badmd5"    "http://127.0.0.1:$PORT/badmd5repo" "$WORK/bin/pkgadd-shim"
mkconf "$WORK/conf-redirect"  "http://127.0.0.1:$RPORT/r"        "$WORK/bin/pkgadd-shim"
mkconf "$WORK/conf-down"      "http://127.0.0.1:$DEADPORT/repo"  "$WORK/bin/pkgadd-shim"

APKG_ROOT=$ROOT
export APKG_ROOT

CACHE=$ROOT/var/apkg/cache
CATFILE=$ROOT/var/apkg/catalog

echo "== running tests =="

# ------------------------------------------------ update
# (uses the default $APKG_ROOT/etc/apkg.conf - also covers APKG_ROOT
#  config discovery)
run 0 "update fetches and installs the catalog" "$APKG" update
[ -f "$CATFILE" ] && ok "catalog file exists at \$APKG_ROOT/var/apkg/catalog" \
                  || bad "catalog file missing at $CATFILE"
if cmp -s "$CATFILE" "$WORK/repo/catalog"; then
    ok "catalog content matches the repo copy"
else
    bad "catalog content differs from repo copy"
fi
echo "$OUT" | grep -q "catalog updated: 15 packages" \
    && ok "update reports 15 packages" \
    || bad "update output unexpected" "$OUT"
# catalog.md5 was present, so verbose update must verify it
OUT=$("$APKG" -v update 2>&1); rc=$?
if [ $rc -eq 0 ] && echo "$OUT" | grep -q "catalog md5 verified"; then
    ok "update verifies catalog.md5 when present"
else
    bad "update did not verify catalog.md5 (rc=$rc)" "$OUT"
fi

# ------------------------------------------------ update failure modes
run 3 "update rejects catalog without header (exit 3)" \
    "$APKG" -c "$WORK/conf-badhdr" update
run 3 "update rejects catalog.md5 mismatch (exit 3)" \
    "$APKG" -c "$WORK/conf-badmd5" update
run 2 "update with server down fails with exit 2" \
    "$APKG" -c "$WORK/conf-down" update

# ------------------------------------------------ 302 redirect
rm -f "${CATFILE:?}"
run 0 "update follows one 302 redirect" "$APKG" -c "$WORK/conf-redirect" update
cmp -s "$CATFILE" "$WORK/repo/catalog" \
    && ok "redirected update stored the right catalog" \
    || bad "redirected update stored wrong catalog bytes"

# ------------------------------------------------ a release's tree
# One tree per release on the host: the base URL carries the release as a
# path (http://pkg.amigaux.org/1.1); catalog and packages are fetched below
# it over HTTP/1.0, and one trailing slash is ignored.
ln -s repo "$WORK/1.1"
mkconf "$WORK/conf-rel"       "http://127.0.0.1:$PORT/1.1"       "$WORK/bin/pkgadd-shim"
mkconf "$WORK/conf-relslash"  "http://127.0.0.1:$PORT/1.1/"      "$WORK/bin/pkgadd-shim"
for c in conf-rel conf-relslash; do
    rm -f "${CATFILE:?}"
    run 0 "update from a release tree ($c)" "$APKG" -c "$WORK/$c" update
    cmp -s "$CATFILE" "$WORK/repo/catalog" \
        && ok "the release tree's catalog stored ($c)" \
        || bad "release-tree update stored wrong catalog bytes ($c)"
    rm -rf "${ROOT:?}/var/apkg/cache"
    run 0 "download from a release tree's pkgs/ ($c)" "$APKG" -c "$WORK/$c" download foo
done

# ------------------------------------------------ list
OUT=$("$APKG" list 2>&1); rc=$?
if [ $rc -eq 0 ] && echo "$OUT" | grep -q "^foo " && \
   echo "$OUT" | grep "^samepkg" | grep -q "installed 1.0"; then
    ok "list shows catalog with installed markers"
else
    bad "list output unexpected (rc=$rc)" "$OUT"
fi
echo "$OUT" | grep "^unver" | grep -q "installed (none)" \
    && ok "list shows (none) for VERSION-less installed package" \
    || bad "list marker for VERSION-less package wrong" "$OUT"
OUT=$("$APKG" list installed 2>&1); rc=$?
if [ $rc -eq 0 ] && echo "$OUT" | grep -q "^samepkg" && \
   ! echo "$OUT" | grep -q "^foo "; then
    ok "list installed filters to installed packages"
else
    bad "list installed output unexpected (rc=$rc)" "$OUT"
fi
run 0 "list all works" "$APKG" list all
run 1 "list rejects unknown filter word" "$APKG" list bananas

# ------------------------------------------------ search
OUT=$("$APKG" search upgradable 2>&1); rc=$?
if [ $rc -eq 0 ] && echo "$OUT" | grep -q "^oldpkg"; then
    ok "search matches description case-insensitively"
else
    bad "search output unexpected (rc=$rc)" "$OUT"
fi
OUT=$("$APKG" search zzz-no-such 2>&1); rc=$?
[ $rc -eq 0 ] && [ -z "$OUT" ] && ok "search with no hits prints nothing, exit 0" \
    || bad "search no-hit behaviour wrong (rc=$rc)" "$OUT"

# ------------------------------------------------ info
OUT=$("$APKG" info bar 2>&1); rc=$?
if [ $rc -eq 0 ] && echo "$OUT" | grep -q "Depends:     foo" && \
   echo "$OUT" | grep -q "Installed:   no"; then
    ok "info shows full entry and installed state"
else
    bad "info output unexpected (rc=$rc)" "$OUT"
fi
run 1 "info on unknown package fails with exit 1" "$APKG" info nosuch

# ------------------------------------------------ download
run 0 "download fetches and verifies foo" "$APKG" download foo
cmp -s "$CACHE/foo-1.0.pkg" "$P/foo-1.0.pkg" \
    && ok "downloaded file matches repo bytes" \
    || bad "downloaded foo differs from repo copy"
run 3 "download with corrupted md5 fails with exit 3" "$APKG" download corrupt
echo "$OUT" | grep -Eq "md5 mismatch \(got [0-9a-f]{32}, catalog f{32}\)" \
    && ok "a mismatch names the hash it got" \
    || bad "mismatch message wrong" "$OUT"
[ ! -f "$CACHE/corrupt-1.0.pkg" ] \
    && ok "corrupt download was removed from cache" \
    || bad "corrupt file left in cache"

# ------------------------------------------------ install with dep chain
: > "$SHIMLOG"
run 0 "install baz resolves dep chain" "$APKG" install baz
CHAIN=$(grep '^pkgadd ' "$SHIMLOG" | sed 's/.* //')
if [ "$CHAIN" = "FOO
BAR
BAZ" ]; then
    ok "pkgadd ran in dependency order (FOO BAR BAZ)"
else
    bad "pkgadd order wrong" "$(cat $SHIMLOG)"
fi
grep -q "pkgadd -n -S -a $ROOT/var/apkg/admin -d $CACHE/foo-1.0.pkg FOO" "$SHIMLOG" \
    && ok "pkgadd argv is -n -S -a <admin> -d <cachefile> <pkginst>" \
    || bad "pkgadd argv unexpected" "$(cat $SHIMLOG)"

# ------------------------------------------------ already-installed skip + -f
: > "$SHIMLOG"
OUT=$("$APKG" install samepkg 2>&1); rc=$?
if [ $rc -eq 0 ] && echo "$OUT" | grep -q "already installed" && \
   ! grep -q SAMEPKG "$SHIMLOG"; then
    ok "install skips already-installed same version"
else
    bad "already-installed skip broken (rc=$rc)" "$OUT"
fi
: > "$SHIMLOG"
OUT=$("$APKG" -f install samepkg 2>&1); rc=$?
if [ $rc -eq 0 ] && grep -q "pkgadd .* SAMEPKG" "$SHIMLOG"; then
    ok "-f forces reinstall of same version"
else
    bad "-f reinstall broken (rc=$rc)" "$OUT $(cat $SHIMLOG)"
fi
# under instance=quit the engine quits on any installed instance before its
# same-version path, so a reinstall needs the overwrite admin file (0.3.6;
# the real engine's half is the "-f against the real engine" block)
grep -q "pkgadd -n -S -a $ROOT/var/apkg/admin.overwrite -d .* SAMEPKG" "$SHIMLOG" \
    && ok "-f on the same version passes admin.overwrite" \
    || bad "-f same-version admin file" "$(cat $SHIMLOG)"

# ------------------------------------------------ dry run
: > "$SHIMLOG"
OUT=$("$APKG" -n -f install samepkg 2>&1); rc=$?
if [ $rc -eq 0 ] && echo "$OUT" | grep -q "would run:" && \
   [ ! -s "$SHIMLOG" ]; then
    ok "-n dry-run prints plan and touches nothing"
else
    bad "dry-run behaviour wrong (rc=$rc)" "$OUT $(cat $SHIMLOG)"
fi

# ------------------------------------------------ -f scope: NAMED packages only
# METAL 2026-09-16: `apkg -f install apkg` re-pkgadd'ed the whole dependency
# closure, including the 2.3 MB APKGENG engine -- >4 minutes on a 68LC060
# before it reached the package the operator had actually named.  -f means
# "reinstall what I asked for", not "reinstall everything it rests on".
: > "$SHIMLOG"
OUT=$("$APKG" -f install ftop 2>&1); rc=$?
if [ $rc -eq 0 ] && grep -q "pkgadd .* FTOP" "$SHIMLOG" && \
   ! grep -q "pkgadd .* FDEP" "$SHIMLOG"; then
    ok "-f re-installs the NAMED package only, not its installed deps"
else
    bad "-f scope wrong (rc=$rc)" "$OUT $(cat $SHIMLOG)"
fi
# ... but a MISSING dependency is still installed under -f: the closure is
# what makes install work at all.
mv "${ROOT:?}/var/sadm/pkg/FDEP" "${ROOT:?}/var/sadm/pkg/FDEP.off"
: > "$SHIMLOG"
OUT=$("$APKG" -f install ftop 2>&1); rc=$?
if [ $rc -eq 0 ] && grep -q "pkgadd .* FDEP" "$SHIMLOG" && \
   grep -q "pkgadd .* FTOP" "$SHIMLOG"; then
    ok "-f still installs a MISSING dependency"
else
    bad "-f missing-dep handling wrong (rc=$rc)" "$OUT $(cat $SHIMLOG)"
fi
mv "${ROOT:?}/var/sadm/pkg/FDEP.off" "${ROOT:?}/var/sadm/pkg/FDEP"

# ------------------------------------------------ installed, catalog is NEWER
# METAL 2026-09-16: `apkg install apkg` said "already installed" and skipped,
# even though the catalog held a newer version -- so the operator had no way
# to discover that an upgrade existed.  Worse, letting it fall through to
# pkgadd hits instance=quit and stops with "Unable to determine whether to
# overwrite an existing package instance".  Named -> refuse, name the version
# gap, and point at the upgrade verb.
: > "$SHIMLOG"
OUT=$("$APKG" install oldpkg 2>&1); rc=$?
if [ $rc -eq 1 ] && echo "$OUT" | grep -q "apkg upgrade oldpkg" && \
   echo "$OUT" | grep -q "catalog has 2.0" && [ ! -s "$SHIMLOG" ]; then
    ok "install of an out-of-date package points at 'apkg upgrade' (exit 1)"
else
    bad "out-of-date install handling wrong (rc=$rc)" "$OUT $(cat $SHIMLOG)"
fi
# as a DEPENDENCY the same situation is not an error: the dep is satisfied,
# it is reported, and it is NOT silently upgraded behind the operator's back
: > "$SHIMLOG"
OUT=$("$APKG" install dtop 2>&1); rc=$?
if [ $rc -eq 0 ] && grep -q "pkgadd .* DTOP" "$SHIMLOG" && \
   ! grep -q "pkgadd .* OLDPKG" "$SHIMLOG" && \
   echo "$OUT" | grep -q "apkg upgrade oldpkg"; then
    ok "an out-of-date DEPENDENCY is reported, satisfied, and not upgraded"
else
    bad "out-of-date dependency handling wrong (rc=$rc)" "$OUT $(cat $SHIMLOG)"
fi

# ------------------------------------------------ dependency floors (0.3.14)
# "name>=version" in the deps field: the lowest version of that dependency
# the package works with.  Its own repository and installed records, the
# main catalog put back at the end.
FR=$WORK/floorrepo
mkdir -p "$FR/pkgs"
for f in flib-2.0.pkg fapp-1.0.pkg fsat-2.0.pkg fok-1.0.pkg fmd-1.0.pkg \
         fmis-1.0.pkg fbig-1.0.pkg fuapp-2.0.pkg ftool-2.0.pkg fchain-1.0.pkg \
         fnone-1.0.pkg; do
    printf 'fake SVR4 datastream for %s\n' "$f" > "$FR/pkgs/$f"
done
fr() {  # fr <name> <version> <pkginst> <deps>: a catalog row of floorrepo
    printf '%s|%s|%s|%s-%s.pkg|%s|%s|%s|system|floor fixture %s\n' "$1" "$2" "$3" \
        "$1" "$2" "$(md5of "$FR/pkgs/$1-$2.pkg")" "$(sizeof "$FR/pkgs/$1-$2.pkg")" "$4" "$1"
}
{
    echo "#apkg-catalog 1"
    fr fuapp 2.0 FUAPP 'flib>=2.0'      # listed before its dependency
    fr fchain 1.0 FCHAIN 'ftool>=2.0'
    fr ftool 2.0 FTOOL 'flib>=2.0'
    fr flib 2.0 FLIB none
    fr fapp 1.0 FAPP 'flib>=2.0'
    fr fsat 2.0 FSAT none
    fr fok 1.0 FOK 'fsat>=1.5'
    fr fmd 1.0 FMD none
    fr fmis 1.0 FMIS 'fmd>=1.0'
    fr fbig 1.0 FBIG 'flib>=3.0,fmd'
    fr fnone 1.0 FNONE 'flib'
} > "$FR/catalog"
md5sum "$FR/catalog" > "$FR/catalog.md5"
mkconf "$WORK/conf-floor" "http://127.0.0.1:$PORT/floorrepo" "$WORK/bin/pkgadd-shim"
fin() {  # fin <PKGINST> <version>: an installed record
    mkdir -p "$ROOT/var/sadm/pkg/$1"
    printf 'PKG=%s\nNAME=floor fixture\nVERSION=%s\nCATEGORY=system\n' "$1" "$2" \
        > "$ROOT/var/sadm/pkg/$1/pkginfo"
}
fin FLIB 1.0            # below every floor on it
fin FSAT 1.5            # at its floor; the catalog has newer
fin FUAPP 1.0
fin FTOOL 1.0
FC="$APKG -c $WORK/conf-floor"
run 0 "a catalog with floors is read" $FC update
echo "$OUT" | grep -q "catalog updated: 11 packages" \
    && ok "... every row of it" || bad "floor catalog rows" "$OUT"
run 0 "info shows a floor" $FC info fapp
echo "$OUT" | grep -q "^Depends: *flib (2.0 or newer)$" \
    && ok "... as 'flib (2.0 or newer)'" || bad "info floor" "$OUT"
# 1. the dependency is missing: installed with the package, dependency first
: > "$SHIMLOG"
run 0 "floor, dependency missing: install" $FC install fmis
grep -n 'pkgadd' "$SHIMLOG" | sed -n '1p' | grep -q ' FMD$' && \
grep -n 'pkgadd' "$SHIMLOG" | sed -n '2p' | grep -q ' FMIS$' && \
! grep -q 'admin.overwrite' "$SHIMLOG" \
    && ok "... fmd, then fmis, both fresh" || bad "floor missing dep" "$OUT $(cat "$SHIMLOG")"
# 2. installed and new enough: left alone, reported as today
: > "$SHIMLOG"
run 0 "floor, dependency installed at the floor: install" $FC install fok
grep -q ' FOK$' "$SHIMLOG" && ! grep -q ' FSAT$' "$SHIMLOG" && \
echo "$OUT" | grep -q "fsat 1.5 installed, catalog has 2.0 (dependency satisfied" \
    && ok "... fsat 1.5 is left alone, the newer one reported" || bad "floor met" "$OUT $(cat "$SHIMLOG")"
# 3. installed and too old: upgraded first, in the same transaction
: > "$SHIMLOG"
run 0 "floor, dependency installed below it: install" $FC install fapp
echo "$OUT" | grep -q "upgrading flib 1.0 -> 2.0 (fapp 1.0 needs 2.0 or newer)" && \
grep -n 'pkgadd' "$SHIMLOG" | sed -n '1p' | grep -q "admin.overwrite -d .*/flib-2.0.pkg FLIB$" && \
grep -n 'pkgadd' "$SHIMLOG" | sed -n '2p' | grep -q "admin -d .*/fapp-1.0.pkg FAPP$" && \
[ "$(grep -c pkgadd "$SHIMLOG")" = 2 ] \
    && ok "... flib 1.0 -> 2.0 over its instance, then fapp" || bad "floor upgrade" "$OUT $(cat "$SHIMLOG")"
# the same without a floor: as before, reported and not upgraded
: > "$SHIMLOG"
run 0 "no floor, dependency installed older: install" $FC install fnone
grep -q ' FNONE$' "$SHIMLOG" && ! grep -q ' FLIB$' "$SHIMLOG" && \
echo "$OUT" | grep -q "apkg upgrade flib" \
    && ok "... flib is reported and left alone" || bad "no floor" "$OUT $(cat "$SHIMLOG")"
# 4. the floor is not in the repository: refused, nothing fetched or laid
: > "$SHIMLOG"
rm -f "${CACHE:?}"/f*-*.pkg
run 5 "floor above the catalog's version: refused with exit 5" $FC install fbig
echo "$OUT" | grep -q "fbig 1.0 needs flib 3.0 or newer; the catalog has flib 2.0" && \
echo "$OUT" | grep -q "nothing was changed" && [ ! -s "$SHIMLOG" ] && \
[ -z "$(ls "$CACHE" | grep '^f.*-.*\.pkg$')" ] \
    && ok "... it says why; nothing is fetched or installed (not fmd either)" \
    || bad "floor unavailable" "$OUT $(cat "$SHIMLOG") $(ls "$CACHE")"
# upgrade: an installed dependency below the floor joins, and goes first
: > "$SHIMLOG"
run 0 "upgrade: a floor below the installed dependency" $FC upgrade fuapp
echo "$OUT" | grep -q "upgrading flib 1.0 -> 2.0 (fuapp 2.0 needs 2.0 or newer)" && \
grep -n 'pkgadd' "$SHIMLOG" | sed -n '1p' | grep -q ' FLIB$' && \
grep -n 'pkgadd' "$SHIMLOG" | sed -n '2p' | grep -q ' FUAPP$' \
    && ok "... flib, then fuapp" || bad "upgrade floor" "$OUT $(cat "$SHIMLOG")"
# a chain of floors through a dependency that is not itself upgraded by name
: > "$SHIMLOG"
fin FCHAIN 0.9
run 0 "upgrade: floors in a chain" $FC upgrade fchain
grep -n 'pkgadd' "$SHIMLOG" | sed -n '1p' | grep -q ' FLIB$' && \
grep -n 'pkgadd' "$SHIMLOG" | sed -n '2p' | grep -q ' FTOOL$' && \
grep -n 'pkgadd' "$SHIMLOG" | sed -n '3p' | grep -q ' FCHAIN$' \
    && ok "... flib, ftool, fchain" || bad "floor chain" "$OUT $(cat "$SHIMLOG")"
# no names: catalog order puts fuapp first; the dependency still goes first
: > "$SHIMLOG"
run 0 "upgrade, no names: dependencies first" $FC upgrade
a=$(grep -n ' FLIB$' "$SHIMLOG" | cut -d: -f1); b=$(grep -n ' FUAPP$' "$SHIMLOG" | cut -d: -f1)
[ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ] \
    && ok "... flib before fuapp" || bad "upgrade order" "$OUT $(cat "$SHIMLOG")"
# the floor out of reach in an upgrade
sed -i 's/|flib>=2.0|system|floor fixture fuapp$/|flib>=9|system|floor fixture fuapp/' "$FR/catalog"
md5sum "$FR/catalog" > "$FR/catalog.md5"
$FC update >/dev/null 2>&1
: > "$SHIMLOG"
run 5 "upgrade: a floor the catalog cannot meet" $FC upgrade fuapp
echo "$OUT" | grep -q "fuapp 2.0 needs flib 9 or newer; the catalog has flib 2.0" && \
echo "$OUT" | grep -q "nothing was upgraded" && [ ! -s "$SHIMLOG" ] \
    && ok "... refused, nothing laid" || bad "upgrade floor out of reach" "$OUT $(cat "$SHIMLOG")"
# a malformed floor rejects the catalog, as any malformed deps field does
sed -i 's/|flib>=9|/|flib>=|/' "$FR/catalog"
md5sum "$FR/catalog" > "$FR/catalog.md5"
run 3 "a malformed floor (flib>=) rejects the catalog" $FC update
echo "$OUT" | grep -q "bad deps field 'flib>='" && ok "... naming the field" || bad "bad floor" "$OUT"
for p in FLIB FSAT FUAPP FTOOL FCHAIN; do rm -rf "${ROOT:?}/var/sadm/pkg/${p:?}"; done
rm -f "${CACHE:?}"/f*-*.pkg
"$APKG" update >/dev/null 2>&1 || bad "the main catalog is not back"

# ------------------------------------------------ dependencies an upgrade adds (0.3.31)
# The new version of an installed package names a dependency the system
# does not have: it is installed in the same transaction, first.  One the
# catalog cannot supply leaves that package out; the rest goes on.
ND=$WORK/ndrepo
mkdir -p "$ND/pkgs"
for f in ndapp-2.0 ndlib-1.0 ndtop-2.0 ndmid-1.0 ndbot-1.0 ndbad-2.0 ndhalf-1.0 \
         ndtwo-2.0 ndsame-2.0 ndca-1.0 ndcb-1.0 ndcyc-2.0 ndfl-2.0 ndflib-2.0; do
    printf 'fake SVR4 datastream for %s\n' "$f" > "$ND/pkgs/$f.pkg"
done
nd() {  # nd <name> <version> <pkginst> <deps>: a catalog row of ndrepo
    printf '%s|%s|%s|%s-%s.pkg|%s|%s|%s|system|newdep fixture %s\n' "$1" "$2" "$3" \
        "$1" "$2" "$(md5of "$ND/pkgs/$1-$2.pkg")" "$(sizeof "$ND/pkgs/$1-$2.pkg")" "$4" "$1"
}
{
    echo "#apkg-catalog 1"
    nd ndapp 2.0 NDAPP 'amix-base,ndlib'    # amix-base: never pulled in
    nd ndlib 1.0 NDLIB none
    nd ndtop 2.0 NDTOP ndmid
    nd ndmid 1.0 NDMID ndbot
    nd ndbot 1.0 NDBOT none
    nd ndbad 2.0 NDBAD ndgone
    nd ndtwo 2.0 NDTWO ndhalf
    nd ndhalf 1.0 NDHALF ndgone
    nd ndsame 2.0 NDSAME ndlib
    nd ndcyc 2.0 NDCYC ndca
    nd ndca 1.0 NDCA ndcb
    nd ndcb 1.0 NDCB ndca
    nd ndfl 2.0 NDFL 'ndflib>=2.0'
    nd ndflib 2.0 NDFLIB ndgone
} > "$ND/catalog"
md5sum "$ND/catalog" > "$ND/catalog.md5"
mkconf "$WORK/conf-nd" "http://127.0.0.1:$PORT/ndrepo" "$WORK/bin/pkgadd-shim"
NDC="$APKG -c $WORK/conf-nd"
ndreset() {
    for p in NDAPP NDLIB NDTOP NDMID NDBOT NDBAD NDTWO NDHALF NDSAME NDCYC NDCA NDCB NDFL NDFLIB; do
        rm -rf "${ROOT:?}/var/sadm/pkg/${p:?}"
    done
    rm -f "${CACHE:?}"/nd*-*.pkg; : > "$SHIMLOG"
}
nth() { grep 'pkgadd' "$SHIMLOG" | sed -n "$1p"; }
run 0 "the newdep catalog is read" $NDC update
# 1. one added dependency: installed first, fresh; the package over its instance
ndreset; fin NDAPP 1.0
run 0 "upgrade: a dependency the new version adds is installed" $NDC upgrade ndapp
[ "$(echo "$OUT" | grep -v '^downloading ')" = "upgrading ndapp 1.0 -> 2.0
installing ndlib 1.0 (new, needed by ndapp 2.0)
installed ndlib-1.0 (new, needed by ndapp)
upgraded ndapp to 2.0
summary: 2 of 2 packages upgraded
  ndlib 1.0 (new, needed by ndapp)
  ndapp 1.0 -> 2.0" ] && \
nth 1 | grep -q "admin -d .*/ndlib-1.0.pkg NDLIB$" && \
nth 2 | grep -q "admin.overwrite -d .*/ndapp-2.0.pkg NDAPP$" && [ "$(grep -c pkgadd "$SHIMLOG")" = 2 ] \
    && ok "... ndlib fresh, then ndapp; the plan and the summary say new, needed by ndapp" \
    || bad "added dependency" "$OUT $(cat "$SHIMLOG")"
# -n: the same plan, nothing run
ndreset; fin NDAPP 1.0
run 0 "-n upgrade: the same plan" $NDC -n upgrade ndapp
echo "$OUT" | sed -n 2p | grep -qx "installing ndlib 1.0 (new, needed by ndapp 2.0)" && \
echo "$OUT" | grep "would run:" | sed -n 1p | grep -q " NDLIB$" && \
echo "$OUT" | grep "would run:" | sed -n 2p | grep -q " NDAPP$" && [ ! -s "$SHIMLOG" ] \
    && ok "... ndlib, then ndapp, nothing laid" || bad "-n added dependency" "$OUT $(cat "$SHIMLOG")"
# 2. a chain of two: ndtop 2.0 needs ndmid, which needs ndbot
ndreset; fin NDTOP 1.0
run 0 "upgrade: a chain of two new dependencies" $NDC upgrade ndtop
echo "$OUT" | grep -qx "installing ndbot 1.0 (new, needed by ndmid 1.0)" && \
echo "$OUT" | grep -qx "installing ndmid 1.0 (new, needed by ndtop 2.0)" && \
nth 1 | grep -q ' NDBOT$' && nth 2 | grep -q ' NDMID$' && nth 3 | grep -q ' NDTOP$' \
    && ok "... ndbot, ndmid, ndtop" || bad "chain of new dependencies" "$OUT $(cat "$SHIMLOG")"
# a dependency already installed is not laid again
ndreset; fin NDTOP 1.0; fin NDBOT 1.0
run 0 "... the part of the chain the system has stays" $NDC upgrade ndtop
[ "$(grep -c pkgadd "$SHIMLOG")" = 2 ] && nth 1 | grep -q ' NDMID$' && ! grep -q NDBOT "$SHIMLOG" \
    && ok "... ndmid, ndtop; ndbot untouched" || bad "chain, part installed" "$OUT $(cat "$SHIMLOG")"
# 3. a dependency the catalog does not have: that package only is refused
ndreset; fin NDBAD 1.0; fin NDAPP 1.0
run 5 "upgrade: a missing dependency refuses that package only (exit 5)" $NDC upgrade ndbad ndapp
echo "$OUT" | grep -qx "apkg: ndbad 2.0 needs ndgone, which the catalog does not have" && \
echo "$OUT" | grep -qx "apkg: ndbad is not upgraded" && \
! grep -q NDBAD "$SHIMLOG" && nth 1 | grep -q ' NDLIB$' && nth 2 | grep -q ' NDAPP$' && \
[ ! -e "$CACHE/ndbad-2.0.pkg" ] \
    && ok "... ndbad left out, not fetched; ndlib and ndapp go on" || bad "missing dependency" "$OUT $(cat "$SHIMLOG")"
ndreset; fin NDBAD 1.0
run 5 "... alone: nothing upgraded" $NDC upgrade ndbad
echo "$OUT" | grep -qx "apkg: nothing was upgraded" && [ ! -s "$SHIMLOG" ] \
    && ok "... nothing laid" || bad "missing dependency, alone" "$OUT $(cat "$SHIMLOG")"
ndreset; fin NDTWO 1.0; fin NDSAME 1.0; fin NDLIB 1.0
run 5 "... two levels down, with no names" $NDC upgrade
echo "$OUT" | grep -qx "apkg: ndtwo 2.0: its new dependency ndhalf needs ndgone, which the catalog does not have" && \
! grep -q -e NDTWO -e NDHALF "$SHIMLOG" && grep -q ' NDSAME$' "$SHIMLOG" \
    && ok "... ndtwo and ndhalf left out; ndsame goes on" || bad "missing dependency, deep" "$OUT $(cat "$SHIMLOG")"
# a cycle among the new dependencies: refused as install refuses one
ndreset; fin NDCYC 1.0
run 5 "... a cycle among the new ones" $NDC upgrade ndcyc
echo "$OUT" | grep -q "^apkg: ndcyc 2.0: its new dependency ndcb needs ndca, and the new dependencies need each other (a cycle)$" && \
[ ! -s "$SHIMLOG" ] && ok "... refused, nothing laid" || bad "cycle" "$OUT $(cat "$SHIMLOG")"
# a package a floor brings, whose new version cannot have its dependency:
# the whole call is refused, as for a floor the catalog cannot meet
ndreset; fin NDFL 1.0; fin NDFLIB 1.0
run 5 "... in a package a floor brought: the whole call" $NDC upgrade ndfl
echo "$OUT" | grep -qx "apkg: ndflib 2.0 needs ndgone, which the catalog does not have" && \
echo "$OUT" | grep -qx "apkg: nothing was upgraded" && [ ! -s "$SHIMLOG" ] \
    && ok "... refused, nothing laid" || bad "floor-brought missing dependency" "$OUT $(cat "$SHIMLOG")"
# 4. nothing added: the plan is what it was
ndreset; fin NDSAME 1.0; fin NDLIB 1.0
run 0 "upgrade with no added dependency: as before" $NDC upgrade ndsame
[ "$(echo "$OUT" | grep -v '^downloading ')" = "upgrading ndsame 1.0 -> 2.0
upgraded ndsame to 2.0" ] && [ "$(grep -c pkgadd "$SHIMLOG")" = 1 ] \
    && ok "... the same lines, one pkgadd" || bad "no added dependency" "$OUT $(cat "$SHIMLOG")"
ndreset
"$APKG" update >/dev/null 2>&1 || bad "the main catalog is not back"

# ------------------------------------------------ not a 1.1 install (0.3.16)
# amix-base is laid by the 1.1 installer, never by apkg: on a system that
# has none, an install whose plan would lay it is refused before anything
# is fetched; an upgrade against a tree that carries it says so once.
AB=$WORK/abrepo
mkdir -p "$AB/pkgs"
for f in amix-base-1.0-38.pkg abapp-1.0.pkg abmid-1.0.pkg abtool-2.0.pkg; do
    printf 'fake SVR4 datastream for %s\n' "$f" > "$AB/pkgs/$f"
done
ab() {  # ab <name> <version> <pkginst> <deps>: a catalog row of abrepo
    printf '%s|%s|%s|%s-%s.pkg|%s|%s|%s|system|base fixture %s\n' "$1" "$2" "$3" \
        "$1" "$2" "$(md5of "$AB/pkgs/$1-$2.pkg")" "$(sizeof "$AB/pkgs/$1-$2.pkg")" "$4" "$1"
}
{
    echo "#apkg-catalog 1"
    ab abmid 1.0 ABMID abapp
    ab abapp 1.0 ABAPP 'amix-base>=1.0-38,abtool'
    ab abtool 2.0 ABTOOL none
    ab amix-base 1.0-38 amxbase none
} > "$AB/catalog"
md5sum "$AB/catalog" > "$AB/catalog.md5"
mkconf "$WORK/conf-ab" "http://127.0.0.1:$PORT/abrepo" "$WORK/bin/pkgadd-shim"
ABC="$APKG -c $WORK/conf-ab"
fin ABTOOL 1.0
run 0 "a catalog with amix-base is read" $ABC update
NOTE="apkg: this system has no amix-base: it is not an amigaux 1.1 install, and what needs amix-base needs one: https://amigaux.org/install/from-1.0/"
abnone() {  # abnone: nothing fetched, nothing laid
    [ ! -s "$SHIMLOG" ] && [ -z "$(ls "$CACHE" | grep -e '^ab' -e '^amix-base')" ]
}
: > "$SHIMLOG"
run 5 "no amix-base: install of a package that needs it is refused (exit 5)" $ABC install abapp
echo "$OUT" | grep -qx "apkg: abapp needs amix-base, and this system has none: it is not an amigaux 1.1 install" && \
echo "$OUT" | grep -qx "apkg: what needs amix-base needs a 1.1 system, which is a clean install: https://amigaux.org/install/from-1.0/" && \
echo "$OUT" | grep -qx "apkg: a 1.0 system takes its packages from repo=http://pkg.amigaux.org" && \
echo "$OUT" | grep -qx "apkg: nothing was changed" && [ "$(echo "$OUT" | wc -l)" = 4 ] && abnone \
    && ok "... it says what the system is and where 1.1 is described; nothing fetched or laid" \
    || bad "amix-base refusal" "$OUT $(cat "$SHIMLOG") $(ls "$CACHE")"
: > "$SHIMLOG"
run 5 "... through a dependency of a dependency too" $ABC install abmid
echo "$OUT" | grep -qx "apkg: abapp needs amix-base, and this system has none: it is not an amigaux 1.1 install" && abnone \
    && ok "... naming the package that needs it" || bad "amix-base refusal, transitive" "$OUT $(cat "$SHIMLOG")"
: > "$SHIMLOG"
run 5 "... and amix-base named itself" $ABC install amix-base
echo "$OUT" | grep -qx "apkg: amix-base is laid by the amigaux 1.1 installer, and this system has none: it is not an amigaux 1.1 install" && abnone \
    && ok "... it says the installer lays it" || bad "amix-base named" "$OUT $(cat "$SHIMLOG")"
: > "$SHIMLOG"
run 5 "... and with -n" $ABC -n install abapp
abnone && ok "... -n fetches nothing either" || bad "amix-base refusal -n" "$OUT"
: > "$SHIMLOG"
run 0 "no amix-base: install of a package that does not need it goes on" $ABC -f install abtool
[ "$(grep -c pkgadd "$SHIMLOG")" = 1 ] && grep -q ' ABTOOL$' "$SHIMLOG" && ! echo "$OUT" | grep -q 'amix-base' \
    && ok "... with no word about amix-base" || bad "unrelated install" "$OUT $(cat "$SHIMLOG")"
fin ABTOOL 1.0
: > "$SHIMLOG"
run 0 "no amix-base: a plain upgrade says it once and goes on" $ABC upgrade
[ "$(echo "$OUT" | grep -cxF "$NOTE")" = 1 ] && grep -q ' ABTOOL$' "$SHIMLOG" && \
echo "$OUT" | grep -qx "upgraded abtool to 2.0" \
    && ok "... abtool upgraded, the line once" || bad "upgrade note" "$OUT $(cat "$SHIMLOG")"
fin ABTOOL 1.0
: > "$SHIMLOG"
run 0 "... and an upgrade by name the same" $ABC upgrade abtool
[ "$(echo "$OUT" | grep -cxF "$NOTE")" = 1 ] && grep -q ' ABTOOL$' "$SHIMLOG" \
    && ok "... the line once" || bad "named upgrade note" "$OUT $(cat "$SHIMLOG")"
# a partially installed amix-base is one the system has: as before
fin amxbase 1.0-38; : > "$ROOT/var/sadm/pkg/amxbase/!I-Lock!"
: > "$SHIMLOG"
run 0 "a partial amix-base: install goes on as before" $ABC install abapp
grep -q ' amxbase$' "$SHIMLOG" && grep -q ' ABAPP$' "$SHIMLOG" && ! echo "$OUT" | grep -q 'not an amigaux 1.1' \
    && ok "... amix-base laid again, then abapp" || bad "partial amix-base" "$OUT $(cat "$SHIMLOG")"
rm -rf "${ROOT:?}/var/sadm/pkg/amxbase" "${ROOT:?}/var/sadm/pkg/ABAPP"
# a 1.1 system (and the installer's apkg -R into a target that has it)
fin amxbase 1.0-38
fin ABTOOL 1.0
: > "$SHIMLOG"
run 0 "amix-base installed: install goes on" $ABC install abapp
grep -q ' ABAPP$' "$SHIMLOG" && ! grep -q ' amxbase$' "$SHIMLOG" && ! echo "$OUT" | grep -q 'not an amigaux 1.1' \
    && ok "... abapp laid, no word" || bad "1.1 install" "$OUT $(cat "$SHIMLOG")"
: > "$SHIMLOG"
run 0 "amix-base installed: upgrade without the line" $ABC upgrade abtool
! echo "$OUT" | grep -qF "$NOTE" && ok "... no line" || bad "1.1 upgrade" "$OUT"
# the target composes under the client's root (APKG_ROOT): <root><target>/var/sadm/pkg
TGT=$ROOT/abtarget
mkdir -p "$TGT/var/sadm/pkg"
rm -f "${CACHE:?}"/ab*-*.pkg "${CACHE:?}"/amix-base-*.pkg
: > "$SHIMLOG"
run 5 "-R into a target without amix-base: refused" $ABC -R /abtarget install abapp
abnone && ok "... the target decides, not the client's root" || bad "-R refusal" "$OUT $(cat "$SHIMLOG")"
mkdir -p "$TGT/var/sadm/pkg/amxbase"
printf 'PKG=amxbase\nNAME=base\nVERSION=1.0-38\nCATEGORY=system\n' > "$TGT/var/sadm/pkg/amxbase/pkginfo"
: > "$SHIMLOG"
run 0 "-R into a target that has amix-base (the 1.1 installer's case): goes on" $ABC -R /abtarget install abapp
grep -q ' ABAPP$' "$SHIMLOG" && ok "... abapp laid into the target" || bad "-R target with amix-base" "$OUT $(cat "$SHIMLOG")"
for p in amxbase ABTOOL ABAPP ABMID; do rm -rf "${ROOT:?}/var/sadm/pkg/${p:?}"; done
rm -rf "${TGT:?}"
rm -f "${CACHE:?}"/ab*-*.pkg "${CACHE:?}"/amix-base-*.pkg
"$APKG" update >/dev/null 2>&1 || bad "the main catalog is not back"

# ------------------------------------------------ a repository on a medium (0.3.17)
# pkgadd cannot set the attributes of a directory a medium is mounted on:
# cdfs ships /cdrom, and an upgrade of cdfs from a CD on /cdrom stopped
# there part-way.  A file:// repository on a mount point that a package in
# the plan ships is refused before anything is staged.  The host build
# takes the mount points from APKG_TEST_MOUNTPOINT.  A medium without a
# catalog says so, not an HTTP status.
MD=$ROOT/cdrom
mkdir -p "$MD/pkgs" "$MD/amix/pkgs"
for f in mcdfs-1.1.pkg mapp-2.0.pkg; do
    printf 'fake SVR4 datastream for %s\n' "$f" > "$MD/pkgs/$f"
done
md() {  # md <name> <version> <pkginst>: a catalog row of the medium
    printf '%s|%s|%s|%s-%s.pkg|%s|%s|none|system|medium fixture %s\n' "$1" "$2" "$3" \
        "$1" "$2" "$(md5of "$MD/pkgs/$1-$2.pkg")" "$(sizeof "$MD/pkgs/$1-$2.pkg")" "$1"
}
{ echo "#apkg-catalog 1"; md mcdfs 1.1 MCDFS; md mapp 2.0 MAPP; } > "$MD/catalog"
cp -p "$MD/catalog" "$MD/amix/catalog"; cp -p "$MD/pkgs/"* "$MD/amix/pkgs/"
mkconf "$WORK/conf-md" "file://$MD" "$WORK/bin/pkgadd-shim"
mkconf "$WORK/conf-mdsub" "file://$MD/amix/" "$WORK/bin/pkgadd-shim"
MDC="$APKG -c $WORK/conf-md"
CONTENTS=$ROOT/var/sadm/install/contents
[ -f "$CONTENTS" ] && cp -p "$CONTENTS" "$WORK/contents.md-saved"
printf '/cdrom d none 0755 bin bin MCDFS\n/cdrom/x f none 0644 bin bin 1 2 3 MCDFS\n' >> "$CONTENTS"
fin MCDFS 1.0
fin MAPP 1.0
mdrun() {   # mdrun <rc> <desc> <APKG_TEST_MOUNTPOINT> <apkg args...>
    _w=$1; _d=$2; _m=$3; shift 3
    : > "$SHIMLOG"
    run "$_w" "$_d" env APKG_TEST_MOUNTPOINT="$_m" "$@"
}
REF1="apkg: the repository file://$MD is on a medium mounted on $MD, a directory mcdfs ships: pkgadd cannot set its attributes while the medium is mounted there"
REF2="apkg: mount the medium elsewhere, e.g. on /cd (mkdir /cd), and set repo=file:///cd"
run 0 "a medium's catalog is read" $MDC update
mdrun 5 "CD on /cdrom, a plain upgrade that holds the package shipping /cdrom: refused (exit 5)" "$MD" $MDC upgrade
echo "$OUT" | grep -qxF "$REF1" && echo "$OUT" | grep -qxF "$REF2" && \
[ "$(echo "$OUT" | grep -c 'nothing was changed')" = 1 ] && ! echo "$OUT" | grep -q "can go by name" && [ ! -s "$SHIMLOG" ] \
    && ok "... it names the mount point and the package, says where to mount it; nothing laid" \
    || bad "medium refusal" "$OUT $(cat "$SHIMLOG")"
echo "$OUT" | grep -q '^staged\|^upgraded' && bad "the refused upgrade staged or laid something" "$OUT" \
    || ok "... before anything was staged"
mdrun 5 "... by name too" "$MD" $MDC upgrade mcdfs
echo "$OUT" | grep -qxF "$REF1" && echo "$OUT" | grep -qx "apkg: nothing was changed" && [ ! -s "$SHIMLOG" ] \
    && ok "... the same words" || bad "named medium refusal" "$OUT"
mdrun 5 "... and with -n" "$MD" $MDC -n upgrade
echo "$OUT" | grep -qxF "$REF1" && ! echo "$OUT" | grep -q "would stage" \
    && ok "... -n says it as well" || bad "-n medium refusal" "$OUT"
rm -rf "${ROOT:?}/var/sadm/pkg/MAPP"
mdrun 5 "an install whose plan holds it: refused" "$MD" $MDC -f install mcdfs
echo "$OUT" | grep -qxF "$REF1" && echo "$OUT" | grep -qx "apkg: nothing was changed" && [ ! -s "$SHIMLOG" ] \
    && ok "... install says the same" || bad "install medium refusal" "$OUT"
mdrun 0 "an install that does not hold it goes on from the same CD" "$MD" $MDC install mapp
grep -q ' MAPP$' "$SHIMLOG" && ! echo "$OUT" | grep -q "mounted on" \
    && ok "... mapp laid, no word" || bad "unrelated install from the medium" "$OUT $(cat "$SHIMLOG")"
fin MAPP 1.0
mdrun 0 "an upgrade by name of another package goes on" "$MD" $MDC upgrade mapp
grep -q ' MAPP$' "$SHIMLOG" && ok "... mapp upgraded" || bad "unrelated upgrade" "$OUT $(cat "$SHIMLOG")"
fin MAPP 1.0
mdrun 0 "the repository not on a mount point: as before" "" $MDC upgrade
grep -q ' MCDFS$' "$SHIMLOG" && grep -q ' MAPP$' "$SHIMLOG" && ! echo "$OUT" | grep -q "mounted on" \
    && ok "... both upgraded" || bad "unmounted medium" "$OUT $(cat "$SHIMLOG")"
fin MCDFS 1.0; fin MAPP 1.0
mdrun 0 "mounted elsewhere (a parent is a mount point that no package in the plan ships)" "$ROOT" $MDC upgrade
grep -q ' MCDFS$' "$SHIMLOG" && ! echo "$OUT" | grep -q "mounted on" \
    && ok "... goes on" || bad "other mount point" "$OUT $(cat "$SHIMLOG")"
fin MCDFS 1.0
mdrun 5 "a repository below the mount point: the mount point decides" "$MD/" $APKG -c "$WORK/conf-mdsub" upgrade mcdfs
echo "$OUT" | grep -qxF "apkg: the repository file://$MD/amix is on a medium mounted on $MD, a directory mcdfs ships: pkgadd cannot set its attributes while the medium is mounted there" && \
echo "$OUT" | grep -qxF "apkg: mount the medium elsewhere, e.g. on /cd (mkdir /cd), and set repo=file:///cd/amix" \
    && ok "... and the advice keeps the path below it" || bad "repository below the mount point" "$OUT"
mdrun 5 "-R: the target's contents decide, under the client's root" "$MD" $MDC -R / upgrade mcdfs
echo "$OUT" | grep -qxF "$REF1" && ok "... refused for the target as well" || bad "-R medium" "$OUT"
sed -i 's| MCDFS$| OTHER|' "$CONTENTS"
mdrun 0 "the mount point shipped by a package not in the plan: goes on" "$MD" $MDC upgrade mcdfs
grep -q ' MCDFS$' "$SHIMLOG" && ok "... mcdfs upgraded" || bad "owner not in plan" "$OUT $(cat "$SHIMLOG")"
# a medium without a catalog: not an HTTP status
mkdir -p "$WORK/nocat" "$WORK/isocat"
printf '#apkg-catalog 1\n' > "$WORK/isocat/CATALOG."
mkconf "$WORK/conf-nocat" "file://$WORK/nocat" "$WORK/bin/pkgadd-shim"
mkconf "$WORK/conf-isocat" "$WORK/isocat" "$WORK/bin/pkgadd-shim"
dd if=/dev/zero of="$WORK/zero.img" bs=1024 count=64 2>/dev/null
mkconf "$WORK/conf-rawnocat" "raw:$WORK/zero.img" "$WORK/bin/pkgadd-shim"
run 2 "file:// without a catalog: exit 2, as before" "$APKG" -c "$WORK/conf-nocat" update
[ "$OUT" = "apkg: no catalog at $WORK/nocat/catalog" ] \
    && ok "... 'no catalog at <path>/catalog', no HTTP status" || bad "missing file catalog" "$OUT"
run 2 "a path whose medium has only CATALOG.: exit 2" "$APKG" -c "$WORK/conf-isocat" update
[ "$OUT" = "apkg: no catalog at $WORK/isocat/catalog
apkg: $WORK/isocat holds CATALOG.: the medium was written without Rock Ridge or Joliet names; write it with -R -J (mkisofs, genisoimage, xorriso -as mkisofs)" ] \
    && ok "... it says the medium lacks Rock Ridge and Joliet names, and how to write one" || bad "8.3 catalog" "$OUT"
run 2 "a raw device without a catalog: exit 2" "$APKG" -c "$WORK/conf-rawnocat" update
[ "$OUT" = "apkg: no catalog at $WORK/zero.img" ] && ok "... 'no catalog at <device>'" || bad "raw no catalog" "$OUT"
rm -f "${CONTENTS:?}"
[ -f "$WORK/contents.md-saved" ] && mv "$WORK/contents.md-saved" "$CONTENTS"
for p in MCDFS MAPP; do rm -rf "${ROOT:?}/var/sadm/pkg/${p:?}"; done
rm -rf "${MD:?}"
rm -f "${CACHE:?}"/mcdfs-*.pkg "${CACHE:?}"/mapp-*.pkg
"$APKG" update >/dev/null 2>&1 || bad "the main catalog is not back"

# ------------------------------------------------ missing dep / cycle / unknown
run 5 "install with missing dep fails with exit 5" "$APKG" install misdep
run 5 "install with dependency cycle fails with exit 5" "$APKG" install cyca
run 5 "install of name not in catalog fails with exit 5" "$APKG" install nosuch

# ------------------------------------------------ pkgadd failure -> exit 4
: > "$SHIMLOG"
rm -f "${CACHE:?}/foo-1.0.pkg"
run 4 "pkgadd failure stops install with exit 4" \
    "$APKG" -c "$WORK/conf-fail" install foo

# ------------------------------------------------ no-hang: a PROMPTING pkgadd
# the fail-fast fix.  A pkgadd that prompts (conflict/continue) with no stdin used
# to HANG apkg forever: the child inherited apkg's stdin, blocked on the
# prompt, and waitpid() never returned -> apkg never propagated a failure and
# the console wedged (on metal, "No changes were made to the system." for 60s+).
# Fixed by redirecting the child's stdin to /dev/null, so the prompt reads EOF
# and pkgadd aborts non-zero.  This test would HANG (time out) against the old
# code and fast-fails with exit 4 against the fix.  We give apkg a never-EOF
# stdin (a FIFO held open by a non-writing sleeper) precisely so the old bug
# would manifest -- proving the child's stdin, not apkg's, is what got closed.
if command -v timeout >/dev/null 2>&1 && command -v mkfifo >/dev/null 2>&1; then
    : > "$SHIMLOG"
    rm -f "${CACHE:?}/foo-1.0.pkg"
    FIFO=$WORK/hangstdin.fifo
    rm -f "${FIFO:?}"; mkfifo "${FIFO:?}"
    sleep 30 > "$FIFO" &          # hold the write end open, never write
    HOLDER=$!
    OUT=$(timeout 10 "$APKG" -c "$WORK/conf-prompt" install foo < "$FIFO" 2>&1)
    rc=$?
    kill "$HOLDER" 2>/dev/null; wait "$HOLDER" 2>/dev/null
    rm -f "${FIFO:?}"
    if [ "$rc" -eq 124 ]; then
        bad "prompting pkgadd HUNG the install (timed out; child stdin not redirected)" "$OUT"
    elif [ "$rc" -eq 4 ]; then
        ok "prompting pkgadd fast-fails with exit 4 (prompt got EOF, no hang)"
    else
        bad "prompting pkgadd: unexpected rc=$rc (wanted 4)" "$OUT"
    fi
    echo "$OUT" | grep -q "pkgadd failed for foo" \
        && ok "fast-fail names the failed package (foo)" \
        || bad "fast-fail did not name the failed package" "$OUT"
else
    echo "SKIP: timeout(1)/mkfifo(1) unavailable - skipping the no-hang test"
fi

# ------------------------------------------------ upgrade
#
# THE BRICK, AND ITS TWO FIXES (metal, A4000D/68LC060,
# 2026-09-16).  `apkg upgrade apkg` used to be pkgrm-then-pkgadd.  On the
# box the pkgrm SUCCEEDED -- and took /var/apkg/admin with it, because the
# APKG package OWNS that file as an `e` entry -- so the follow-on pkgadd
# died with "unable to open admin file </var/apkg/admin>" and the box was
# left with NO apkg and no way to fetch one.  Reproduced host-side with
# the real heirloom engine: after `pkgrm -R <root> APKG`, /var/apkg/admin
# and the whole /var/apkg directory were gone.
#
# Fix 1: there is no pkgrm in the upgrade path any more -- one pkgadd over
#        the installed instance, so no failure path can uninstall anything.
# Fix 2: the admin file is materialised before every engine call (below).
rm -f "${ROOT:?}/var/apkg/admin.overwrite"
: > "$SHIMLOG"
OUT=$("$APKG" upgrade oldpkg 2>&1); rc=$?
if [ $rc -eq 0 ] && \
   grep -q "pkgadd -n -S -a $ROOT/var/apkg/admin.overwrite -d $CACHE/oldpkg-2.0.pkg OLDPKG" "$SHIMLOG"; then
    ok "upgrade argv is exactly: pkgadd -n -S -a <admin.overwrite> -d <file> <pkginst>"
else
    bad "upgrade pkgadd argv wrong (rc=$rc)" "$OUT $(cat $SHIMLOG)"
fi
if ! grep -q '^pkgrm ' "$SHIMLOG"; then
    ok "upgrade never runs pkgrm (nothing is removed before its replacement)"
else
    bad "upgrade still runs pkgrm -- the brick path is back" "$(cat $SHIMLOG)"
fi
# the derived admin file: instance=overwrite, exactly once, and the
# operator's own keys carried across verbatim
AOW=$ROOT/var/apkg/admin.overwrite
NINST=$(grep -c '^instance=' "$AOW" 2>/dev/null || echo 0)
if [ -f "$AOW" ] && grep -q '^instance=overwrite$' "$AOW" && \
   [ "$NINST" = 1 ] && grep -q 'apkg-test-admin-marker' "$AOW" && \
   grep -q '^action=nocheck$' "$AOW"; then
    ok "admin.overwrite has one instance=overwrite and keeps the operator's keys"
else
    bad "derived admin file wrong" "$(cat "$AOW" 2>&1)"
fi
# 0.3.30: the stock pkginstall stops reading at the first key without a
# value, so such keys are the last lines of every admin file apkg writes
[ "$(tail -1 "$AOW")" = "mail=" ] && [ "$(grep -c '=[[:space:]]*$' "$AOW")" = 1 ] \
    && ok "admin.overwrite: the empty mail= is the last line" \
    || bad "admin.overwrite: mail= is not last" "$(cat "$AOW")"

# A pkgadd that FAILS must leave the installed package alone -- and, with
# no pkgrm in the path, it now provably does: nothing ran but the pkgadd.
: > "$SHIMLOG"
rm -f "${CACHE:?}/oldpkg-2.0.pkg"
OUT=$("$APKG" -c "$WORK/conf-fail" upgrade oldpkg 2>&1); rc=$?
if [ $rc -eq 4 ] && ! grep -q '^pkgrm ' "$SHIMLOG" && \
   echo "$OUT" | grep -q "is untouched"; then
    ok "a failed upgrade removes nothing and says the old package is untouched"
else
    bad "failed-upgrade behaviour wrong (rc=$rc)" "$OUT $(cat $SHIMLOG)"
fi

# A pkgadd that stops PART-WAY (a class action script that could not
# fork, say) leaves the engine's !I-Lock! and a failure: the old instance
# is not intact, so apkg must not call it untouched.  It says the package
# is partially installed and names the command that lays it again.
cat > "$WORK/bin/pkgadd-partial" <<EOF
#!/bin/sh
echo "pkgadd-partial \$*" >> $SHIMLOG
for a; do p=\$a; done
mkdir -p "$ROOT/var/sadm/pkg/\$p" && : > "$ROOT/var/sadm/pkg/\$p/!I-Lock!"
echo "Installation of <\$p> failed (internal error) - package partially"
echo "installed."
exit 1
EOF
chmod +x "$WORK/bin/pkgadd-partial"
sed "s|^pkgadd=.*|pkgadd=$WORK/bin/pkgadd-partial|" "$WORK/conf-fail" > "$WORK/conf-partial"
: > "$SHIMLOG"
rm -f "${CACHE:?}/oldpkg-2.0.pkg"
OUT=$("$APKG" -c "$WORK/conf-partial" upgrade oldpkg 2>&1); rc=$?
if [ $rc -eq 4 ] && echo "$OUT" | grep -q "pkgadd of oldpkg 2.0 stopped part-way: oldpkg is partially installed" && \
   echo "$OUT" | grep -q "once the cause above is fixed, 'apkg upgrade oldpkg' lays it again" && \
   ! echo "$OUT" | grep -q "untouched"; then
    ok "an upgrade pkgadd stopped part-way says partially installed and how to lay it again"
else
    bad "partial upgrade message wrong (rc=$rc)" "$OUT"
fi
OUT=$("$APKG" -c "$WORK/conf-partial" upgrade oldpkg 2>&1)
echo "$OUT" | grep -q "oldpkg is partially installed (an install was cut short); installing 2.0 again" \
    && ok "the next upgrade lays the partial package again, as the message says" \
    || bad "partial package not laid again by upgrade" "$OUT"
rm -f "$ROOT/var/sadm/pkg/OLDPKG/!I-Lock!"
: > "$SHIMLOG"
rm -f "${CACHE:?}/foo-1.0.pkg" "${CACHE:?}/bar-2.0.pkg"
OUT=$("$APKG" -c "$WORK/conf-partial" install bar 2>&1); rc=$?
if [ $rc -eq 4 ] && echo "$OUT" | grep -q "pkgadd of foo 1.0 stopped part-way: foo is partially installed" && \
   echo "$OUT" | grep -q "once the cause above is fixed, 'apkg install foo' lays it again" && \
   echo "$OUT" | grep -q "^  foo 1.0: partially installed$" && echo "$OUT" | grep -q "^  bar 2.0: not done$"; then
    ok "an install stopped part-way: the message and the summary say partially installed"
else
    bad "partial install message or summary wrong (rc=$rc)" "$OUT"
fi
rm -rf "${ROOT:?}/var/sadm/pkg/FOO"

# THE ADMIN FILE IS MATERIALISED, NEVER ASSUMED.  This is the exact metal
# failure generalised: with /var/apkg/admin absent, the old client handed
# pkgadd a -a path that did not exist and pkgadd refused to run.
rm -f "${ROOT:?}/var/apkg/admin" "${ROOT:?}/var/apkg/admin.overwrite"
: > "$SHIMLOG"
rm -f "${CACHE:?}/oldpkg-2.0.pkg"
OUT=$("$APKG" upgrade oldpkg 2>&1); rc=$?
if [ $rc -eq 0 ] && [ -f "$ROOT/var/apkg/admin.overwrite" ] && \
   grep -q '^instance=overwrite$' "$ROOT/var/apkg/admin.overwrite" && \
   grep -q "pkgadd .* OLDPKG" "$SHIMLOG"; then
    ok "upgrade re-creates a MISSING admin file instead of failing on it"
else
    bad "missing-admin recovery broken (rc=$rc)" "$OUT $(cat $SHIMLOG)"
fi
rm -f "${ROOT:?}/var/apkg/admin"
: > "$SHIMLOG"
rm -f "${CACHE:?}/foo-1.0.pkg"
OUT=$("$APKG" install foo 2>&1); rc=$?
if [ $rc -eq 0 ] && [ -f "$ROOT/var/apkg/admin" ] && \
   grep -q '^instance=quit$' "$ROOT/var/apkg/admin" && \
   grep -q "pkgadd -n -S -a $ROOT/var/apkg/admin -d $CACHE/foo-1.0.pkg FOO" "$SHIMLOG"; then
    ok "install re-creates a MISSING admin file (instance=quit) and uses it"
else
    bad "missing-admin recovery on install broken (rc=$rc)" "$OUT $(cat $SHIMLOG)"
fi
# the file it creates is byte for byte the one the package ships
sed -n '/cat > "\$A\/admin" <<EOF/,/^EOF/p' "$SRC"/../../tools/repo/build-packages.sh | sed '1d;$d' > "$WORK/admin.shipped"
[ -s "$WORK/admin.shipped" ] && cmp -s "$WORK/admin.shipped" "$ROOT/var/apkg/admin" \
    && ok "the created admin file is the packaged one" \
    || bad "created and packaged admin files differ" "$(diff "$WORK/admin.shipped" "$ROOT/var/apkg/admin")"

# an operator's file with empty keys above set ones (what 0.3.29 and
# earlier shipped): left alone.  The stock engine gets the lines in an order
# it reads to the end, without basedir=default (it takes that for an empty
# base); any other engine gets the file itself, which may be on a CD
printf '# mine\nmail=\ninstance=unique\nspace=quit\n rscriptalt = ""\nbasedir = default\naction=nocheck' > "$ROOT/var/apkg/admin"
cp "$ROOT/var/apkg/admin" "$WORK/admin.mine"
rm -f "${CACHE:?}/foo-1.0.pkg"; : > "$SHIMLOG"
OUT=$("$APKG" install foo 2>&1); rc=$?
[ $rc -eq 0 ] && grep -q "pkgadd -n -S -a $ROOT/var/apkg/admin -d $CACHE/foo-1.0.pkg FOO" "$SHIMLOG" && \
    [ ! -e "$ROOT/var/apkg/admin.engine" ] \
    && ok "mail= above other keys, not the stock engine: the file itself" \
    || bad "an admin copy for an engine that needs none (rc=$rc)" "$OUT $(cat "$SHIMLOG")"
mkdir -p "$ROOT/usr/sbin"
for t in pkgadd pkgrm; do
    [ -e "$ROOT/usr/sbin/$t" ] && bad "fixture: $ROOT/usr/sbin/$t is there already"
    printf '#!/bin/sh\necho "stock-%s $*" >> %s\nexit 0\n' $t "$SHIMLOG" > "$ROOT/usr/sbin/$t"; chmod +x "$ROOT/usr/sbin/$t"
done
sed -e "s|^pkgadd=.*|pkgadd=$ROOT/usr/sbin/pkgadd|" -e "s|^pkgrm=.*|pkgrm=$ROOT/usr/sbin/pkgrm|" "$WORK/conf-fail" > "$WORK/conf-stock"
stock() { rm -f "${CACHE:?}/foo-1.0.pkg" "${ROOT:?}/var/apkg/admin.engine"; : > "$SHIMLOG"; APKG_ROOT=$ROOT "$APKG" -c "$WORK/conf-stock" "$@" 2>&1; }
OUT=$(stock install foo); rc=$?
printf '# mine\ninstance=unique\nspace=quit\naction=nocheck\nmail=\n rscriptalt = ""\n' > "$WORK/admin.want"
[ $rc -eq 0 ] && grep -q "^stock-pkgadd -n -a $ROOT/var/apkg/admin.engine -d $CACHE/foo-1.0.pkg FOO" "$SHIMLOG" && \
    cmp -s "$WORK/admin.want" "$ROOT/var/apkg/admin.engine" \
    && ok "the stock pkgadd gets admin.engine: the empty keys last, no basedir=default" \
    || bad "admin.engine wrong (rc=$rc)" "$OUT $(cat "$SHIMLOG" "$ROOT/var/apkg/admin.engine" 2>&1)"
rm -f "${CACHE:?}/oldpkg-2.0.pkg"
OUT=$(stock upgrade oldpkg); rc=$?
printf '# mine\nspace=quit\naction=nocheck\ninstance=overwrite\nmail=\n rscriptalt = ""\n' > "$WORK/admin.want"
[ $rc -eq 0 ] && cmp -s "$WORK/admin.want" "$AOW" \
    && ok "upgrade: admin.overwrite from that file: instance=overwrite above the empty keys" \
    || bad "admin.overwrite from a mail=-first file wrong (rc=$rc)" "$OUT $(diff "$WORK/admin.want" "$AOW")"
OUT=$(stock remove samepkg)
grep -q "^stock-pkgrm -n -a $ROOT/var/apkg/admin.engine SAMEPKG" "$SHIMLOG" \
    && ok "the stock pkgrm gets admin.engine" || bad "stock pkgrm admin file" "$OUT $(cat "$SHIMLOG")"
cmp -s "$WORK/admin.mine" "$ROOT/var/apkg/admin" \
    && ok "the operator's own admin file is not touched" || bad "the operator's admin file was rewritten" "$(cat "$ROOT/var/apkg/admin")"
OUT=$(stock -n install foo)
echo "$OUT" | grep -q -- "-a $ROOT/var/apkg/admin.engine " && [ ! -e "$ROOT/var/apkg/admin.engine" ] \
    && ok "-n names admin.engine and does not write it" || bad "-n with a mail=-first admin file" "$OUT"
printf 'instance=quit\nbasedir=default\nmail=\n' > "$ROOT/var/apkg/admin"
OUT=$(stock install foo)
[ "$(cat "$ROOT/var/apkg/admin.engine" 2>&1)" = "$(printf 'instance=quit\nmail=')" ] \
    && ok "basedir=default alone: a copy without it" || bad "admin.engine for basedir=default" "$OUT"
printf 'basedir=/opt/x\nmail=\n' > "$ROOT/var/apkg/admin"
OUT=$(stock install foo)
grep -q -- "-a $ROOT/var/apkg/admin -d" "$SHIMLOG" && ok "a basedir= of the operator's own is handed over as it is" || bad "basedir=/opt/x" "$OUT $(cat "$SHIMLOG")"
rm -f "${ROOT:?}/usr/sbin/pkgadd" "${ROOT:?}/usr/sbin/pkgrm" "${ROOT:?}/var/apkg/admin.engine"
mkadmin   # restore the marker-carrying fixture for the tests below

: > "$SHIMLOG"
OUT=$("$APKG" upgrade samepkg 2>&1); rc=$?
if [ $rc -eq 0 ] && echo "$OUT" | grep -q "up to date" && [ ! -s "$SHIMLOG" ]; then
    ok "upgrade equal version: says so, exit 0, nothing run"
else
    bad "upgrade equal-version behaviour wrong (rc=$rc)" "$OUT"
fi
: > "$SHIMLOG"
OUT=$("$APKG" upgrade unver 2>&1); rc=$?
if [ $rc -eq 0 ] && grep -q "pkgadd .* UNVER" "$SHIMLOG"; then
    ok "upgrade treats VERSION-less installed package as older"
else
    bad "upgrade of VERSION-less package broken (rc=$rc)" "$OUT $(cat $SHIMLOG)"
fi
run 1 "upgrade of not-installed package fails with exit 1" "$APKG" upgrade foo

# ------------------------------------------------ remove
: > "$SHIMLOG"
OUT=$("$APKG" remove samepkg 2>&1); rc=$?
if [ $rc -eq 0 ] && grep -qx "pkgrm -n -a $ROOT/var/apkg/admin SAMEPKG" "$SHIMLOG"; then
    ok "remove maps name to pkginst and runs pkgrm (no -E for an ordinary package)"
else
    bad "remove broken (rc=$rc)" "$OUT $(cat $SHIMLOG)"
fi
run 1 "remove of not-installed package fails with exit 1" "$APKG" remove foo

# ------------------------------------------------ essential packages
# APKG_ESSENTIAL=yes in the installed pkginfo (docs/design.md 2c): remove
# and purge refuse it, exit 5, before the journal or pkgrm; only
# --force-remove-essential overrides.  fdep stands in for the base package.
cp "$ROOT/var/sadm/pkg/FDEP/pkginfo" "$WORK/fdep.pkginfo.save"
setess() {
    cp "$WORK/fdep.pkginfo.save" "$ROOT/var/sadm/pkg/FDEP/pkginfo"
    [ -n "$1" ] && echo "$1" >> "$ROOT/var/sadm/pkg/FDEP/pkginfo"
    : > "$SHIMLOG"
}
setess "APKG_ESSENTIAL=yes"
OUT=$("$APKG" list installed 2>&1)
echo "$OUT" | grep -q "^fdep .*\[installed 1.0, essential\]" \
    && echo "$OUT" | grep -q "^ftop .*\[installed 1.0\] " \
    && ok "list marks the essential package, and only it" \
    || bad "list essential marker" "$OUT"
OUT=$("$APKG" info fdep 2>&1)
echo "$OUT" | grep -qx "Essential:   yes (APKG_ESSENTIAL=yes; remove and purge refuse it)" \
    && ok "info says Essential: yes" || bad "info essential line" "$OUT"
OUT=$("$APKG" info ftop 2>&1)
echo "$OUT" | grep -q "^Essential:" && bad "info marks a plain package" "$OUT" \
    || ok "info of a plain package has no Essential line"
# ftop depends on fdep (the catalog says so): set aside here, so what
# these runs meet is the mark alone, not an installed package needing fdep
mv "$ROOT/var/sadm/pkg/FTOP" "$WORK/FTOP.aside"
run 5 "remove of an essential package is refused (exit 5)" "$APKG" remove fdep
echo "$OUT" | grep -qx "apkg: fdep (pkginst FDEP) is essential (APKG_ESSENTIAL=yes): the system may not boot without it; not removed (--force-remove-essential overrides)" \
    && ok "... naming the package, the mark and the override" || bad "refusal text" "$OUT"
[ ! -s "$SHIMLOG" ] && [ ! -f "$ROOT/var/apkg/txn" ] \
    && [ -f "$ROOT/var/sadm/pkg/FDEP/pkginfo" ] \
    && ok "... before pkgrm or the journal" || bad "refusal ran something" "$(cat "$SHIMLOG")"
run 5 "remove by the pkginst is refused too" "$APKG" remove FDEP
run 5 "-n remove predicts the refusal" "$APKG" -n remove fdep
run 5 "purge of an essential package is refused" "$APKG" purge fdep
run 5 "remove --purge of an essential package is refused" "$APKG" remove --purge fdep
run 5 "-f does not override the mark" "$APKG" -f remove fdep
[ ! -s "$SHIMLOG" ] && ok "none of them ran pkgrm" || bad "pkgrm ran" "$(cat "$SHIMLOG")"
setess "APKG_ESSENTIAL=\"yes\""
run 5 "a quoted \"yes\" is essential" "$APKG" remove fdep
setess "APKG_ESSENTIAL=Yes"
run 5 "an unknown value counts as yes" "$APKG" remove fdep
echo "$OUT" | grep -q "is essential (APKG_ESSENTIAL=Yes)" \
    && ok "... and the refusal shows the value" || bad "unknown value text" "$OUT"
setess "APKG_ESSENTIAL=no"
run 0 "APKG_ESSENTIAL=no is not essential" "$APKG" remove fdep
grep -q "^pkgrm .* FDEP$" "$SHIMLOG" && ok "... pkgrm ran" || bad "no pkgrm" "$(cat "$SHIMLOG")"
setess "APKG_ESSENTIAL= no "
run 0 "blanks around no are tolerated" "$APKG" remove fdep
setess "APKG_ESSENTIAL=yes "
run 5 "blanks around yes are tolerated" "$APKG" remove fdep
echo "$OUT" | grep -q "is essential (APKG_ESSENTIAL=yes):" \
    && ok "... and the refusal shows the trimmed value" || bad "trimmed value" "$OUT"
setess "APKG_ESSENTIALX=yes"
run 0 "a longer parameter name is not the mark" "$APKG" remove fdep
setess "APKG_ESSENTIAL=yes"
run 1 "--force-remove-essential after the verb is a usage error" \
    "$APKG" remove --force-remove-essential fdep
run 0 "--force-remove-essential removes it" "$APKG" --force-remove-essential remove fdep
echo "$OUT" | grep -qx "apkg: fdep (pkginst FDEP) is essential (APKG_ESSENTIAL=yes); removing it (--force-remove-essential)" \
    && grep -q "^pkgrm .* FDEP$" "$SHIMLOG" \
    && ok "... with a warning, and pkgrm ran" || bad "forced remove" "$OUT $(cat "$SHIMLOG")"
setess ""
mv "$WORK/FTOP.aside" "$ROOT/var/sadm/pkg/FTOP"

# ------------------------------------------------ installed packages that depend on it (0.3.34)
# remove and purge refuse a package an installed userland package depends
# on, name the dependants, remove nothing (exit 5); removing it with all
# of them in one call goes through; --force-depends removes it anyway and
# names what is left without it.  What an installed package depends on:
# its deps record (var/apkg/deps/<pkginst>, written after each pkgadd) at
# the installed version, else the local catalog's entry, else a record of
# another version, else nothing.  An upgrade is not affected.
DEPS=$ROOT/var/apkg/deps
nopkgrm() { [ ! -s "$SHIMLOG" ] && [ ! -f "$ROOT/var/apkg/txn" ]; }
mkinst() {   # mkinst <PKGINST> <version>: an installed package (pkginfo)
    mkdir -p "$ROOT/var/sadm/pkg/$1"
    printf 'PKG=%s\nNAME=%s\nVERSION=%s\nCATEGORY=system\n' "${1%%.*}" "$1" "$2" \
        > "$ROOT/var/sadm/pkg/$1/pkginfo"
}
mkrec() {    # mkrec <PKGINST> <name> <version> <deps>: its deps record
    mkdir -p "$DEPS"
    printf 'name %s\nversion %s\ndeps %s\n' "$2" "$3" "$4" > "$DEPS/$1"
}
rm -f "$DEPS/FTOP" "$DEPS/FDEP"
: > "$SHIMLOG"
run 5 "remove of a package an installed one depends on is refused (exit 5)" \
    "$APKG" remove fdep
echo "$OUT" | grep -qx "apkg: ftop 1.0 (installed) needs fdep: fdep stays" \
    && echo "$OUT" | grep -qx "apkg: fdep (pkginst FDEP) is needed by the installed package(s) above: remove them in the same call, or --force-depends removes it anyway" \
    && echo "$OUT" | grep -qx "apkg: nothing was removed" \
    && ok "... naming the dependant, the way out, and that nothing was removed" \
    || bad "dependants refusal text" "$OUT"
nopkgrm && ok "... before pkgrm or the journal" || bad "refusal ran something" "$(cat "$SHIMLOG")"
[ ! -e "$DEPS/FTOP" ] && ok "... read from the local catalog (ftop has no deps record)" \
    || bad "a record was there" "$(ls "$DEPS")"
run 5 "remove by the pkginst is refused too" "$APKG" remove FDEP
run 5 "-n remove predicts the refusal" "$APKG" -n remove fdep
run 5 "purge is refused too" "$APKG" purge fdep
run 5 "remove --purge is refused too" "$APKG" remove --purge fdep
run 5 "-f does not override it" "$APKG" -f remove fdep
nopkgrm && ok "none of them ran pkgrm" || bad "pkgrm ran" "$(cat "$SHIMLOG")"
run 0 "remove of it with its dependant in one call goes through" "$APKG" remove fdep ftop
grep -q "^pkgrm .* FDEP$" "$SHIMLOG" && grep -q "^pkgrm .* FTOP$" "$SHIMLOG" \
    && ok "... and pkgrm ran for both" || bad "both pkgrm" "$(cat "$SHIMLOG")"
: > "$SHIMLOG"
run 0 "the other order too" "$APKG" remove ftop fdep
: > "$SHIMLOG"
run 0 "remove of the dependant alone goes through" "$APKG" remove ftop
: > "$SHIMLOG"
run 0 "--force-depends removes it anyway" "$APKG" --force-depends remove fdep
echo "$OUT" | grep -qx "apkg: ftop 1.0 (installed) needs fdep; fdep is removed anyway (--force-depends), and ftop is left without it" \
    && grep -q "^pkgrm .* FDEP$" "$SHIMLOG" \
    && ok "... saying what is left without it, and pkgrm ran" \
    || bad "forced remove of a needed package" "$OUT $(cat "$SHIMLOG")"
: > "$SHIMLOG"
run 0 "--force-depends with purge" "$APKG" --force-depends purge fdep
run 1 "--force-depends after the verb is a usage error" "$APKG" remove --force-depends fdep

# the record: a package the catalog does not know, a floor with a variant
mkinst SLIB 1.2-2.s
mkinst SAPP 1.0-2.s
mkrec SLIB slib 1.2-2.s -
mkrec SAPP sapp 1.0-2.s 'amixrt>=1.0-5,slib>=1.2-2.s'
: > "$SHIMLOG"
run 5 "a deps record: remove of what it names (a floor, a variant) is refused" \
    "$APKG" remove SLIB
echo "$OUT" | grep -qx "apkg: sapp 1.0-2.s (installed) needs slib>=1.2-2.s: SLIB stays" \
    && ok "... the dependant named with its floor" || bad "record refusal text" "$OUT"
mv "$ROOT/var/apkg/catalog" "$WORK/catalog.aside"
run 5 "offline (no catalog): the record still refuses it" "$APKG" remove SLIB
run 0 "offline: remove of both in one call goes through" "$APKG" remove SLIB SAPP
nopkgrm && bad "offline both: no pkgrm" "$(cat "$SHIMLOG")" \
    || ok "... and pkgrm ran"
mv "$WORK/catalog.aside" "$ROOT/var/apkg/catalog"
[ ! -e "$DEPS/SLIB" ] && [ ! -e "$DEPS/SAPP" ] \
    && ok "a removed package's deps record goes with it" || bad "records left" "$(ls "$DEPS")"
mkrec SLIB slib 1.2-2.s -
mkrec SAPP sapp 1.0-2.s 'slib>=1.2-2.s'
mkinst SLIB.2 1.2-2.s
: > "$SHIMLOG"
run 0 "another instance that stays still provides it" "$APKG" remove SLIB
mkinst SLIB 1.2-2.s
mkrec SLIB slib 1.2-2.s -
run 0 "... and that instance may go while the first stays" "$APKG" remove SLIB.2
rm -rf "$ROOT/var/sadm/pkg/SLIB.2"
# the installed version's record wins over the catalog; another version's
# does not
mkrec FTOP ftop 1.0 -
: > "$SHIMLOG"
run 0 "the record at the installed version wins over the catalog (ftop needs nothing)" \
    "$APKG" remove fdep
mkrec FTOP ftop 0.9 -
run 5 "a record of another version: the catalog's entry is read" "$APKG" remove fdep
rm -f "$DEPS/FTOP"
mv "$ROOT/var/apkg/catalog" "$WORK/catalog.aside"
run 0 "offline with neither a record nor a catalog: nothing is known, it goes" \
    "$APKG" remove FDEP
mv "$WORK/catalog.aside" "$ROOT/var/apkg/catalog"
mkrec FTOP ftop 0.9 fdep
mv "$ROOT/var/apkg/catalog" "$WORK/catalog.aside"
run 5 "offline, a record of another version is still read" "$APKG" remove FDEP
mv "$WORK/catalog.aside" "$ROOT/var/apkg/catalog"
rm -f "$DEPS/FTOP"
# the installed pkginfo's APKG_DEPS: after the catalog's entry at the
# installed version, before one of another version
cp "$ROOT/var/sadm/pkg/FTOP/pkginfo" "$WORK/ftop.pkginfo.save"
sed 's/^VERSION=.*/VERSION=0.8/' "$WORK/ftop.pkginfo.save" > "$ROOT/var/sadm/pkg/FTOP/pkginfo"
run 5 "the catalog's entry of another version is read when nothing else is known" \
    "$APKG" remove fdep
echo "$OUT" | grep -qx "apkg: ftop 0.8 (installed) needs fdep: fdep stays" \
    && ok "... naming the installed version" || bad "other-version text" "$OUT"
echo 'APKG_DEPS=none' >> "$ROOT/var/sadm/pkg/FTOP/pkginfo"
run 0 "APKG_DEPS=none in the installed pkginfo wins over an entry of another version" \
    "$APKG" remove fdep
sed 's/^APKG_DEPS=.*/APKG_DEPS=" amixrt , fdep >= 1.0 "/' "$ROOT/var/sadm/pkg/FTOP/pkginfo" > "$WORK/p" \
    && mv "$WORK/p" "$ROOT/var/sadm/pkg/FTOP/pkginfo"
mv "$ROOT/var/apkg/catalog" "$WORK/catalog.aside"
run 5 "offline: the installed pkginfo's APKG_DEPS refuses it (blanks, a floor)" \
    "$APKG" remove FDEP
echo "$OUT" | grep -qx "apkg: FTOP 0.8 (installed) needs fdep>=1.0: FDEP stays" \
    && ok "... named by its pkginst, with the floor" || bad "APKG_DEPS text" "$OUT"
mv "$WORK/catalog.aside" "$ROOT/var/apkg/catalog"
cp "$WORK/ftop.pkginfo.save" "$ROOT/var/sadm/pkg/FTOP/pkginfo"
echo 'APKG_DEPS=none' >> "$ROOT/var/sadm/pkg/FTOP/pkginfo"
run 5 "the catalog's entry at the installed version wins over APKG_DEPS" "$APKG" remove fdep
cp "$WORK/ftop.pkginfo.save" "$ROOT/var/sadm/pkg/FTOP/pkginfo"
# an installed kernel-space package (its record is named by its pkginst)
# is kspace_holds', by its record, not read here by its APKG_DEPS
mkinst KMODX 1.0
echo 'APKG_DEPS=fdep' >> "$ROOT/var/sadm/pkg/KMODX/pkginfo"
mkdir -p "$ROOT/var/apkg/kpkg"
printf 'name kmodx\nversion 1.0\n' > "$ROOT/var/apkg/kpkg/KMODX"
mv "$ROOT/var/apkg/catalog" "$WORK/catalog.aside"
: > "$SHIMLOG"
run 0 "an installed kernel-space package's APKG_DEPS is not read as a userland one's" \
    "$APKG" -n remove FDEP
echo "$OUT" | grep -q "KMODX\|kmodx" && bad "... named it" "$OUT" || ok "... and it is not named"
mv "$WORK/catalog.aside" "$ROOT/var/apkg/catalog"
rm -rf "$ROOT/var/sadm/pkg/KMODX"
rm -f "$ROOT/var/apkg/kpkg/KMODX"
rm -rf "$ROOT/var/sadm/pkg/SLIB" "$ROOT/var/sadm/pkg/SAPP"
rm -f "$DEPS/SLIB" "$DEPS/SAPP"

# pkgadd writes the record; an upgrade under a dependant is not blocked
rm -rf "$DEPS"
: > "$SHIMLOG"
run 0 "-f install ftop: pkgadd" "$APKG" -f install ftop
[ "$(cat "$DEPS/FTOP" 2>/dev/null)" = "$(printf 'name ftop\nversion 1.0\ndeps fdep')" ] \
    && ok "... writes var/apkg/deps/FTOP: name, version, deps" \
    || bad "the deps record" "$(cat "$DEPS/FTOP" 2>&1)"
run 0 "-n install writes no record" "$APKG" -n -f install fdep
[ ! -e "$DEPS/FDEP" ] && ok "... (none for fdep)" || bad "-n wrote a record" "$(cat "$DEPS/FDEP")"
mkinst DTOP 1.0
: > "$SHIMLOG"
run 0 "upgrade of a package an installed one depends on goes through" "$APKG" upgrade oldpkg
grep -q "^pkgadd .* OLDPKG$" "$SHIMLOG" && ! grep -q "^pkgrm" "$SHIMLOG" \
    && ok "... pkgadd over it, no pkgrm" || bad "upgrade under a dependant" "$(cat "$SHIMLOG")"
[ "$(sed -n 's/^version //p' "$DEPS/OLDPKG" 2>/dev/null)" = 2.0 ] \
    && ok "... and its record says the new version" || bad "upgrade record" "$(cat "$DEPS/OLDPKG" 2>&1)"
rm -rf "$ROOT/var/sadm/pkg/DTOP"
cat > "$ROOT/var/sadm/pkg/OLDPKG/pkginfo" <<EOF
PKG=OLDPKG
NAME=Upgradable package fixture
VERSION=1.0
CATEGORY=system
EOF
rm -rf "$DEPS"
: > "$SHIMLOG"

# ------------------------------------------------ .Z transparency
: > "$SHIMLOG"
run 0 ".Z package is zcat-decompressed before pkgadd" "$APKG" install zpkg
if grep -q "pkgadd -n -S -a $ROOT/var/apkg/admin -d $CACHE/zpkg-1.0.pkg ZPKG" "$SHIMLOG" && \
   cmp -s "$CACHE/zpkg-1.0.pkg" "$WORK/zpkg-plain"; then
    ok "pkgadd got the decompressed datastream"
else
    bad ".Z handling wrong" "$(cat $SHIMLOG)"
fi

# ------------------------------------------------ subdirectory filenames
# catalog filename with a '/': URL keeps the relative path, cache file
# is the basename
: > "$SHIMLOG"
run 0 "install of subdir-filename package works" "$APKG" install net
if grep -q "pkgadd -n -S -a $ROOT/var/apkg/admin -d $CACHE/net-2.1.pkg NETPKG" "$SHIMLOG"; then
    ok "subdir package cached and passed to pkgadd by basename"
else
    bad "subdir cache/pkgadd path wrong" "$(cat $SHIMLOG)"
fi
cmp -s "$CACHE/net-2.1.pkg" "$P/stock/net-2.1.pkg" \
    && ok "subdir package bytes match repo copy" \
    || bad "subdir package bytes differ from repo copy"
OUT=$("$APKG" info net 2>&1); rc=$?
if [ $rc -eq 0 ] && echo "$OUT" | grep -q "Filename:    stock/net-2.1.pkg"; then
    ok "info shows the relative filename verbatim"
else
    bad "info filename field wrong (rc=$rc)" "$OUT"
fi

# rejection cases: a catalog whose filename field could escape pkgs/
# or the cache must be rejected whole (exit 3)
mkbadcat() {
    cat > "$CATFILE" <<EOF
#apkg-catalog 1
bad|1.0|BAD|$1|00000000000000000000000000000000|1|none|system|Bad filename fixture
EOF
}
mkbadcat "/etc/absolute.pkg"
run 3 "catalog filename with leading / rejected (exit 3)" "$APKG" list
mkbadcat "stock/../../evil.pkg"
run 3 "catalog filename with .. component rejected (exit 3)" "$APKG" list
mkbadcat "stock//net-2.1.pkg"
run 3 "catalog filename with // rejected (exit 3)" "$APKG" list
mkbadcat "stock/net-2.1.pkg/"
run 3 "catalog filename with trailing / rejected (exit 3)" "$APKG" list
mkbadcat "stock/.."
run 3 "catalog filename ending in .. component rejected (exit 3)" "$APKG" list
run 0 "catalog restored after rejection fixtures" "$APKG" update

# ------------------------------------------------ FILE source (mounted media)
# a mounted tree (e.g. /cdrom): file:// scheme, or a bare absolute /path.
mkconf "$WORK/conf-file"    "file://$WORK/repo" "$WORK/bin/pkgadd-shim"
mkconf "$WORK/conf-fileabs" "$WORK/repo"        "$WORK/bin/pkgadd-shim"
rm -f "${CATFILE:?}"
run 0 "update from a file:// source copies the catalog" \
    "$APKG" -c "$WORK/conf-file" update
cmp -s "$CATFILE" "$WORK/repo/catalog" \
    && ok "file:// update stored the catalog" \
    || bad "file:// catalog content wrong"
run 0 "update from a bare absolute /path source (installer /cdrom)" \
    "$APKG" -c "$WORK/conf-fileabs" update
: > "$SHIMLOG"
run 0 "install foo from file:// source" "$APKG" -c "$WORK/conf-file" install foo
grep -q "pkgadd -n -S -a $ROOT/var/apkg/admin -d $WORK/repo/pkgs/foo-1.0.pkg FOO" "$SHIMLOG" \
    && ok "file:// plain .pkg handed to pkgadd IN PLACE (no cache copy)" \
    || bad "file:// in-place staging wrong" "$(cat $SHIMLOG)"
: > "$SHIMLOG"
run 0 "install .Z from file:// source decompresses to cache" \
    "$APKG" -c "$WORK/conf-file" install zpkg
if grep -q "pkgadd -n -S -a $ROOT/var/apkg/admin -d $CACHE/zpkg-1.0.pkg ZPKG" "$SHIMLOG" && \
   cmp -s "$CACHE/zpkg-1.0.pkg" "$WORK/zpkg-plain"; then
    ok "file:// .Z verified in place, decompressed to cache"
else
    bad "file:// .Z handling wrong" "$(cat $SHIMLOG)"
fi
# a package that cannot be read is said to be unreadable, with the
# reason, never a hash mismatch with an unset hash (0.3.24)
if [ "$(id -u)" -ne 0 ]; then
    chmod 000 "$WORK/repo/pkgs/foo-1.0.pkg"
    run 3 "file:// unreadable package fails with exit 3" \
        "$APKG" -c "$WORK/conf-file" install foo
    chmod 644 "$WORK/repo/pkgs/foo-1.0.pkg"
    if echo "$OUT" | grep -q "foo-1.0.pkg: cannot read it (Permission denied)" &&
       ! echo "$OUT" | grep -q "mismatch"; then
        ok "an unreadable package is reported as unreadable"
    else
        bad "unreadable package message wrong" "$OUT"
    fi
fi
# a pkgadd failure on the FILE arm propagates too (shared install loop)
mkconf "$WORK/conf-file-fail" "file://$WORK/repo" "$WORK/bin/pkgadd-fail"
: > "$SHIMLOG"
run 4 "file:// pkgadd failure propagates (exit 4)" \
    "$APKG" -c "$WORK/conf-file-fail" install foo

# ------------------------------------------------ RAW source (byte-offset slice)
# a self-describing raw slice: catalog at offset 0, catalog.md5 at 32768,
# packages at the offsets the catalog's 10th column records - built here
# to exactly the source.c layout constants.
python3 - "$WORK" "$P" <<'PY'
import hashlib, os, sys
work, P = sys.argv[1], sys.argv[2]
CAT_OFF, MD5_OFF, DATA_OFF = 0, 32768, 65536
def build(img_path, with_offset):
    data = open(os.path.join(P, "foo-1.0.pkg"), "rb").read()
    fields = ["foo", "1.0", "FOO", "stock/foo-1.0.pkg",
              hashlib.md5(data).hexdigest(), str(len(data)),
              "none", "system", "Foo via RAW"]
    if with_offset:
        fields.append(str(DATA_OFF))
    cat = ("#apkg-catalog 1\n" + "|".join(fields) + "\n").encode()
    md5 = (hashlib.md5(cat).hexdigest() + "  catalog\n").encode()
    end = DATA_OFF + ((len(data) + 511) // 512) * 512
    img = bytearray(end)
    img[CAT_OFF:CAT_OFF + len(cat)] = cat
    img[MD5_OFF:MD5_OFF + len(md5)] = md5
    img[DATA_OFF:DATA_OFF + len(data)] = data
    open(img_path, "wb").write(img)
build(os.path.join(work, "raw.img"), True)
build(os.path.join(work, "raw-noff.img"), False)
PY
mkconf "$WORK/conf-raw"     "raw:$WORK/raw.img"      "$WORK/bin/pkgadd-shim"
mkconf "$WORK/conf-rawnoff" "raw:$WORK/raw-noff.img" "$WORK/bin/pkgadd-shim"
rm -f "${CATFILE:?}"
OUT=$("$APKG" -c "$WORK/conf-raw" update 2>&1); rc=$?
if [ $rc -eq 0 ] && echo "$OUT" | grep -q "catalog updated: 1 package"; then
    ok "update from raw: reads + parses the offset catalog at offset 0"
else
    bad "raw update wrong (rc=$rc)" "$OUT"
fi
: > "$SHIMLOG"
run 0 "install from raw: dd's the package by its catalog offset" \
    "$APKG" -c "$WORK/conf-raw" install foo
grep -q "pkgadd -n -S -a $ROOT/var/apkg/admin -d $CACHE/foo-1.0.pkg FOO" "$SHIMLOG" \
    && ok "raw package extracted to cache and pkgadd'd by basename" \
    || bad "raw staging wrong" "$(cat $SHIMLOG)"
cmp -s "$CACHE/foo-1.0.pkg" "$P/foo-1.0.pkg" \
    && ok "raw-extracted bytes match the original package" \
    || bad "raw-extracted bytes differ from original"
# a pkgadd failure on the RAW arm propagates too (the metal path was RAW)
mkconf "$WORK/conf-raw-fail" "raw:$WORK/raw.img" "$WORK/bin/pkgadd-fail"
"$APKG" -c "$WORK/conf-raw-fail" update >/dev/null 2>&1
: > "$SHIMLOG"
rm -f "${CACHE:?}/foo-1.0.pkg"
run 4 "raw: pkgadd failure propagates (exit 4)" \
    "$APKG" -c "$WORK/conf-raw-fail" install foo
rm -f "${CATFILE:?}"
run 0 "update from a raw: source whose catalog has no offset column" \
    "$APKG" -c "$WORK/conf-rawnoff" update
run 3 "raw install refuses an entry with no offset (fail closed, exit 3)" \
    "$APKG" -c "$WORK/conf-rawnoff" install foo

# multi-chunk raw_extract: the foo package above is tiny (ONE read), so it
# never exercises the read loop's iteration or its over-read-to-512 tail
# discard.  This fixture is > 3x the 65536 read buffer with a size that is
# deliberately NOT a 512 multiple, and the image is padded PAST the package
# with a 0xAA sentinel so the final read returns a full over-read the loop
# must discard down to the exact size.  verify_file (md5) + cmp (exact bytes,
# exact length) together catch a mis-sized write, a dropped tail, or spill.
python3 - "$WORK" <<'PY'
import hashlib, os, sys
work = sys.argv[1]
CAT_OFF, MD5_OFF, DATA_OFF = 0, 32768, 65536
n = 200000                                    # 3*65536 + 3392 (tail not /512)
data = bytes((i * 2654435761) & 0xff for i in range(n))
open(os.path.join(work, "big-1.0.pkg"), "wb").write(data)
fields = ["big", "1.0", "BIG", "big-1.0.pkg",
          hashlib.md5(data).hexdigest(), str(n),
          "none", "system", "Big multi-chunk package", str(DATA_OFF)]
cat = ("#apkg-catalog 1\n" + "|".join(fields) + "\n").encode()
md5 = (hashlib.md5(cat).hexdigest() + "  catalog\n").encode()
end = DATA_OFF + n + 4096
img = bytearray(end)                           # NUL: catalog/md5 stay NUL-padded
img[CAT_OFF:CAT_OFF + len(cat)] = cat
img[MD5_OFF:MD5_OFF + len(md5)] = md5
img[DATA_OFF:DATA_OFF + n] = data
# 0xAA sentinel ONLY in the over-read zone right after the package, so a
# tail that is wrongly written spills a detectable byte (cmp catches it)
img[DATA_OFF + n:end] = b"\xaa" * (end - (DATA_OFF + n))
open(os.path.join(work, "raw-big.img"), "wb").write(img)
PY
mkconf "$WORK/conf-rawbig" "raw:$WORK/raw-big.img" "$WORK/bin/pkgadd-shim"
rm -f "${CATFILE:?}"
run 0 "update from raw: big multi-chunk offset catalog" \
    "$APKG" -c "$WORK/conf-rawbig" update
: > "$SHIMLOG"
run 0 "install from raw: multi-chunk package staged + md5-verified" \
    "$APKG" -c "$WORK/conf-rawbig" install big
cmp -s "$CACHE/big-1.0.pkg" "$WORK/big-1.0.pkg" \
    && ok "multi-chunk raw_extract: staged bytes exact (loop + tail discard)" \
    || bad "multi-chunk raw staging corrupt or wrong length"

# ------------------------------------------------ unclassifiable source
mkconf "$WORK/conf-badsrc" "ftp://nope/x" "$WORK/bin/pkgadd-shim"
run 1 "an unclassifiable source (ftp://) is a hard error (exit 1)" \
    "$APKG" -c "$WORK/conf-badsrc" update

# ------------------------------------------------ -R target root (pkgadd -R)
# -R adds "-R <root>" to the engine argv but does NOT move the engine,
# admin, config or cache (the compiled-in defaults still answer to
# APKG_ROOT only); the two are independent and composable.
"$APKG" -c "$CONF" update >/dev/null 2>&1   # restore the full catalog
TGT=$WORK/target
mkdir -p "$TGT/var/sadm/pkg"
: > "$SHIMLOG"
run 0 "install -R passes -R <root> to pkgadd" \
    "$APKG" -c "$CONF" -R "$TGT" install foo
grep -q "pkgadd -R $TGT -n -S -a $ROOT/var/apkg/admin -d $CACHE/foo-1.0.pkg FOO" "$SHIMLOG" \
    && ok "pkgadd argv grows -R <target>; engine + admin unmoved" \
    || bad "-R argv wrong" "$(cat $SHIMLOG)"
: > "$SHIMLOG"
run 0 "install without -R stays byte-identical (no -R in argv)" \
    "$APKG" -c "$CONF" -f install foo
grep -q "pkgadd -n -S -a $ROOT/var/apkg/admin -d $CACHE/foo-1.0.pkg FOO" "$SHIMLOG" \
    && ok "no -R: argv is exactly the form before -R existed" \
    || bad "non-R argv drifted" "$(cat $SHIMLOG)"

# ------------------------------------------------ verbose install smoke
OUT=$("$APKG" -c "$CONF" -v -f install samepkg 2>&1); rc=$?
[ $rc -eq 0 ] && ok "verbose forced reinstall works (rc 0)" \
    || bad "verbose reinstall broken (rc=$rc)" "$OUT"

# ------------------------------------ catalog installed-size block (--isize)
# gen-catalog.py --isize appends an extension block of catalog v1 COMMENT
# lines after the entries:
#     #ext isize 1
#     #isize <name> <bytes>
# The block exists because this parser's field grammar is full (9 fields, or
# 10 with the RAW offset, and NOTHING else -- see catalog.c NFIELDS_MIN/MAX),
# so an extra column would brick every already-deployed apkg on every box.
# This test is the proof that the chosen encoding is inert HERE: the same
# catalog, plus the block, must parse identically -- same package count, and
# byte-for-byte the same `list` output.
ISREPO=$WORK/isizerepo
mkdir -p "$ISREPO"
cp "$WORK/repo/catalog" "$ISREPO/catalog"
{
    echo "#ext isize 1"
    grep -v '^#' "$WORK/repo/catalog" | cut -d'|' -f1 | \
    while read n; do echo "#isize $n 123456"; done
} >> "$ISREPO/catalog"
md5sum "$ISREPO/catalog" > "$ISREPO/catalog.md5"
mkdir -p "$ISREPO/pkgs"
cp -r "$WORK/repo/pkgs/." "$ISREPO/pkgs/"
mkconf "$WORK/conf-isize" "file://$ISREPO" "$WORK/bin/pkgadd-shim"

OUT=$("$APKG" list 2>&1)            # baseline: catalog without the block
echo "$OUT" > "$WORK/list.noisize"
run 0 "update accepts a catalog carrying the #isize block" \
    "$APKG" -c "$WORK/conf-isize" update
echo "$OUT" | grep -q "catalog updated: 15 packages" \
    && ok "the block is not counted as a package (still 15)" \
    || bad "isize block perturbed the package count" "$OUT"
OUT=$("$APKG" -c "$WORK/conf-isize" list 2>&1); rc=$?
echo "$OUT" > "$WORK/list.isize"
[ $rc -eq 0 ] && ok "list works against a catalog with the block" \
    || bad "list failed on a catalog with the block (rc=$rc)" "$OUT"
cmp -s "$WORK/list.noisize" "$WORK/list.isize" \
    && ok "list output byte-identical with and without the block" \
    || bad "the isize block changed apkg's view of the catalog" \
           "$(diff "$WORK/list.noisize" "$WORK/list.isize")"
run 0 "install still resolves through a block-carrying catalog" \
    "$APKG" -c "$WORK/conf-isize" -n install baz
# and an unknown future extension block is equally inert (forward compat)
printf '#ext somethingnew 7\n#somethingnew foo whatever\n' >> "$ISREPO/catalog"
md5sum "$ISREPO/catalog" > "$ISREPO/catalog.md5"
run 0 "an UNKNOWN extension block is ignored too (forward compatible)" \
    "$APKG" -c "$WORK/conf-isize" update

# restore the plain catalog for anything downstream
"$APKG" update >/dev/null 2>&1

# ======================================= the fetch path: every knob, from apkg.conf
#
# 2026-09-16, real A4000D: `apkg install Xcore` died with "timeout after
# 60 s" on an 8.2 MB package over Z3660 ethernet while 118 KB and 2.2 MB
# packages fetched fine.  That path runs ~37 KB/s, so the package needs
# ~220 s of continuous, perfectly healthy transfer -- the 60 s WHOLE-
# transfer cap was the defect, not the link.  The fix makes the timer
# measure SILENCE, and makes every other constant on the fetch path a
# config key too (user, 2026-09-16: "all relevant things need to be
# configurable").  Three things therefore need testing: the keys parse,
# the defaults are what we say they are, and the inactivity semantics
# are real -- the last of which a merely-passing fetch cannot prove,
# hence the trickling server.

# --- the compiled-in DEFAULT repo ---
#
# A box whose /etc/apkg.conf names no repo= talks to DEF_REPO (conf.c) and
# nothing else, so that one string decides whether a fresh install reaches a
# live repository or a dead host.  It has been wrong once already: until
# 2026-09-14 (dcece20) it named the retired LAN-only NAS, and nothing in the
# suite would have noticed -- every other test supplies its own repo= pointing
# at the fixture server, which is exactly why the default was invisible here.
#
# The assertion is behavioural, not a grep of conf.c: it reads the repo the
# BINARY resolved off the -v config line.  No packet leaves the machine --
# `list` reads the cached catalog and the repo URL is only ever used by fetch.
CANON_REPO=http://pkg.amigaux.org/1.1
cat > "$WORK/conf-norepo" <<EOF
cachedir=$ROOT/var/apkg/cache
pkgadd=$WORK/bin/pkgadd-shim
pkgrm=$WORK/bin/pkgrm-shim
admin=$ROOT/var/apkg/admin
EOF
OUT=$("$APKG" -v -c "$WORK/conf-norepo" list 2>&1)
echo "$OUT" | grep -qF "config: repo=$CANON_REPO cachedir=" \
    && ok "a config naming no repo gets the canonical repository as its default" \
    || bad "the compiled-in default repo is not $CANON_REPO" "$OUT"
DEFREPO=$(echo "$OUT" | sed -n 's/^.*config: repo=\([^ ]*\) cachedir=.*$/\1/p' | head -1)

# --- the defaults, on one grep-able -v line ---
cat > "$WORK/conf-nofetch" <<EOF
repo=http://127.0.0.1:$PORT/repo
cachedir=$ROOT/var/apkg/cache
pkgadd=$WORK/bin/pkgadd-shim
pkgrm=$WORK/bin/pkgrm-shim
admin=$ROOT/var/apkg/admin
EOF
DEFLINE="timeout=300s connect_timeout=30s retries=2 retry_delay=5s progress=262144 bufsize=8192 redirects=1 rcvbuf=0 sndbuf=0"
OUT=$("$APKG" -v -c "$WORK/conf-nofetch" list 2>&1)
echo "$OUT" | grep -q "fetch: $DEFLINE" \
    && ok "a config naming no fetch key gets every documented default" \
    || bad "the built-in fetch defaults are not what apkg.1 documents" "$OUT"

# --- drift guard: the /etc/apkg.conf template SHIPPED in the APKG package
#     (minted by tools/repo/build-packages.sh) must name every fetch key
#     and must agree with the binary about what each one defaults to.  A
#     template that quietly disagrees would hand every fresh install a
#     different fetch path from the documented one. ---
TMPL=$WORK/shipped-apkg.conf
sed -n '/apkg.conf" <<EOF/,/^EOF$/p' \
    "$SRC/../../tools/repo/build-packages.sh" | sed '1d;$d' > "$TMPL"
if [ -s "$TMPL" ]; then
    # The template's repo= is what a fresh install actually reads; DEF_REPO is
    # the fallback under it.  Both must name the canonical host, and they must
    # name the SAME one -- a template that drifts from the binary hands the two
    # halves of one box two different repositories.
    # The repository goes by name: the shipped conf names no address.
    if grep -Eq '(^|[^0-9.])[0-9]{1,3}(\.[0-9]{1,3}){3}([^0-9.]|$)' "$TMPL"; then
        bad "the shipped apkg.conf names an address"
    else
        ok "the shipped apkg.conf names no address"
    fi
    # One version, in every place that states it.
    VH=$(sed -n 's/^#define APKG_VERSION "\(.*\)"$/\1/p' "$SRC/apkg.h")
    VB=$(sed -n 's/^VER_APKG="\(.*\)"$/\1/p' "$SRC/../../tools/repo/build-packages.sh")
    [ -n "$VH" ] && [ "$VH" = "$VB" ] && grep -q "\"apkg $VH\" \"Amix User Commands\"" "$SRC/apkg.1" \
        && ok "apkg.h, build-packages.sh and apkg.1 state one version ($VH)" \
        || bad "the version differs: apkg.h $VH, build-packages.sh $VB"
    # What ships stays on the box: no internal document, no test history.
    if grep -Eq 'C[0-9]-[0-9]|bench-proven|on metal|contract' "$TMPL" "$SRC/apkg.1"; then
        bad "the shipped apkg.conf or apkg.1 cites an internal document or test" \
            "$(grep -En 'C[0-9]-[0-9]|bench-proven|on metal|contract' "$TMPL" "$SRC/apkg.1")"
    else
        ok "the shipped apkg.conf and apkg.1 cite no internal document or test"
    fi
    if strings "$APKG" | grep -Eq 'C[0-9]-[0-9] (v|version)'; then
        bad "a message of apkg cites an internal document" "$(strings "$APKG" | grep -E 'C[0-9]-[0-9] (v|version)')"
    else
        ok "apkg's messages cite no internal document"
    fi
    TMPLREPO=$(sed -n 's/^repo=//p' "$TMPL" | head -1)
    [ "$TMPLREPO" = "$CANON_REPO" ] \
        && ok "the shipped apkg.conf template names the canonical repository" \
        || bad "shipped apkg.conf template repo=$TMPLREPO, wanted $CANON_REPO"
    [ -n "$DEFREPO" ] && [ "$TMPLREPO" = "$DEFREPO" ] \
        && ok "the shipped template's repo is the binary's own default" \
        || bad "template repo=$TMPLREPO but the binary defaults to ${DEFREPO:-<unread>}"
    MISSING=
    for k in timeout connect_timeout retries retry_delay progress \
             bufsize redirects rcvbuf sndbuf; do
        grep -q "^$k=" "$TMPL" || MISSING="$MISSING $k"
    done
    [ -z "$MISSING" ] \
        && ok "the shipped apkg.conf template names every fetch key" \
        || bad "shipped apkg.conf template is missing:$MISSING"
    OUT=$("$APKG" -v -c "$TMPL" list 2>&1)
    echo "$OUT" | grep -q "fetch: $DEFLINE" \
        && ok "the shipped template's values are the binary's own defaults" \
        || bad "shipped apkg.conf template has drifted from the defaults" "$OUT"
    # The template lives inside an UNQUOTED bash heredoc, so a backtick or
    # a '$' in it is command/variable substitution AT MINT TIME -- it runs
    # the text and silently swallows the result into the shipped file.
    # This actually happened once while writing the fetch-key comments.
    if grep -q '[`$]' "$TMPL"; then
        bad "shipped template contains a backtick or \$ (heredoc expands it at mint time)" \
            "$(grep -n '[`$]' "$TMPL")"
    else
        ok "shipped template is free of heredoc-expanding characters"
    fi
else
    bad "could not extract the apkg.conf template from build-packages.sh"
fi

# --- each key overrides, and each is reported back ---
setfetch() {
    cat > "$WORK/conf-fetch" <<EOF
repo=http://127.0.0.1:$PORT/repo
cachedir=$ROOT/var/apkg/cache
pkgadd=$WORK/bin/pkgadd-shim
pkgrm=$WORK/bin/pkgrm-shim
admin=$ROOT/var/apkg/admin
$1
EOF
    "$APKG" -v -c "$WORK/conf-fetch" list 2>&1
}
for pair in "timeout=7:timeout=7s" \
            "connect_timeout=3:connect_timeout=3s" \
            "retries=5:retries=5" \
            "retry_delay=0:retry_delay=0s" \
            "progress=0:progress=0" \
            "bufsize=4096:bufsize=4096" \
            "redirects=0:redirects=0" \
            "rcvbuf=32768:rcvbuf=32768" \
            "rcvbuf=4096:rcvbuf=4096" \
            "sndbuf=8192:sndbuf=8192"; do
    line=${pair%%:*}
    want=${pair#*:}
    OUT=$(setfetch "$line")
    echo "$OUT" | grep -q "fetch: .*$want" \
        && ok "apkg.conf '$line' is honoured" \
        || bad "apkg.conf '$line' was not honoured" "$OUT"
done

# --- a nonsense value is REFUSED and the default kept (never silently 0) ---
for pair in "timeout=abc:timeout=300s" \
            "timeout=0:timeout=300s" \
            "timeout=-5:timeout=300s" \
            "connect_timeout=x:connect_timeout=30s" \
            "retries=abc:retries=2" \
            "retries=-1:retries=2" \
            "retry_delay=zz:retry_delay=5s" \
            "progress=-9:progress=262144" \
            "bufsize=0:bufsize=8192" \
            "redirects=nope:redirects=1" \
            "rcvbuf=huge:rcvbuf=0" \
            "rcvbuf=-1:rcvbuf=0" \
            "sndbuf=99999999:sndbuf=0"; do
    line=${pair%%:*}
    want=${pair#*:}
    key=${line%%=*}
    bogus=${line#*=}
    OUT=$(setfetch "$line")
    if echo "$OUT" | grep -q "bad $key '$bogus'" &&
       echo "$OUT" | grep -q "fetch: .*$want"; then
        ok "apkg.conf '$line' is refused and the default kept"
    else
        bad "apkg.conf '$line' was not refused cleanly" "$OUT"
    fi
done

# --- bufsize is clamped, loudly, rather than trusted ---
OUT=$(setfetch "bufsize=16")
if echo "$OUT" | grep -q "bufsize 16 clamped to 512" &&
   echo "$OUT" | grep -q "fetch: .*bufsize=512"; then
    ok "an absurdly small bufsize is clamped to 512 and says so"
else
    bad "bufsize=16 was not clamped" "$OUT"
fi
OUT=$(setfetch "bufsize=99999999")
if echo "$OUT" | grep -q "clamped to 262144" &&
   echo "$OUT" | grep -q "fetch: .*bufsize=262144"; then
    ok "an absurdly large bufsize is clamped to 262144 and says so"
else
    bad "bufsize=99999999 was not clamped" "$OUT"
fi

# --- an unknown key still warns (the vocabulary stays closed) ---
OUT=$(setfetch "tiemout=9")
echo "$OUT" | grep -q "unknown key 'tiemout'" \
    && ok "a misspelled fetch key is reported, not silently ignored" \
    || bad "unknown key not reported" "$OUT"

# --- rcvbuf reaches the SOCKET LAYER: apkg asks, then reads back with
#     getsockopt and reports both.  Note the wording the test pins: on
#     the stock Amix stack sockmod may answer from its own cached value
#     while the tcp module keeps its 4096 hiwat, so this proves the
#     request is issued and reported -- NOT that TCP honoured it.  Only
#     a wire capture settles that, and it is still pending. ---
mkconf "$WORK/conf-rcv" "http://127.0.0.1:$PORT/repo" "$WORK/bin/pkgadd-shim"
echo "rcvbuf=65536" >> "$WORK/conf-rcv"
echo "sndbuf=32768" >> "$WORK/conf-rcv"
OUT=$("$APKG" -v -c "$WORK/conf-rcv" update 2>&1)
echo "$OUT" | grep -qE "SO_RCVBUF: asked 65536, socket layer reports [1-9][0-9]*" \
    && ok "SO_RCVBUF is requested before connect and the readback reported" \
    || bad "SO_RCVBUF was not requested/reported" "$OUT"
echo "$OUT" | grep -q "not proof TCP honoured it" \
    && ok "the readback is labelled as not proof TCP honoured it" \
    || bad "the readback overclaims what it proves" "$OUT"
echo "$OUT" | grep -qE "SO_SNDBUF: asked 32768, socket layer reports [1-9][0-9]*" \
    && ok "SO_SNDBUF is requested before connect and the readback reported" \
    || bad "SO_SNDBUF was not requested/reported" "$OUT"
# rcvbuf=0 must leave the stack alone but still report its default, so
# an operator can see what raising it would be raising FROM
mkconf "$WORK/conf-rcv0" "http://127.0.0.1:$PORT/repo" "$WORK/bin/pkgadd-shim"
echo "rcvbuf=0" >> "$WORK/conf-rcv0"
OUT=$("$APKG" -v -c "$WORK/conf-rcv0" update 2>&1)
echo "$OUT" | grep -qE "SO_RCVBUF: asked 0, socket layer reports [1-9][0-9]*" \
    && ok "rcvbuf=0 leaves the default alone and still reports it" \
    || bad "rcvbuf=0 did not report the stack default" "$OUT"

# --- rcvbuf's SECOND mechanism: the STREAMS INITQPARMS ioctl ----------
#
# The wire capture of 2026-09-14 settled that SO_RCVBUF alone never
# reaches the stock Amix tcp module (the box advertised win 4096 after
# asking for 64 KB), so rcvbuf ALSO drives INITQPARMS (IQP_RQ|IQP_HIWAT)
# on the tcp module.  The round-2 capture of 2026-09-15 then settled
# that raising the window makes this driver SLOWER (RX loss past ~8
# segments in flight), so the DEFAULT IS 0 and the ioctl is an explicit
# operator knob.  The tests below therefore split in two: "off unless
# asked" is the contract that protects every ordinary run, and the
# argument/ordering checks cover the knob when it IS asked for.
#
# The HOST BUILD CANNOT ISSUE THE IOCTL -- there is no STREAMS here,
# and the suite does not run as root -- so what these prove is exactly:
# the path is compiled in, it is off by default, it is reached at the
# right two moments when enabled, it is given the right arguments, and
# it NEVER fails silently.  The behaviour on the wire is a box result,
# and it is already in; see NOTES.md.

OUT=$("$APKG" -v -c "$WORK/conf-rcv" update 2>&1)

# both attempts happen, and each names the queue+parameter it asks for
echo "$OUT" | grep -q "INITQPARMS(template): IQP_RQ|IQP_HIWAT <- 65535" \
    && ok "INITQPARMS is attempted on the module template, with IQP_RQ|IQP_HIWAT" \
    || bad "no INITQPARMS template attempt" "$OUT"
echo "$OUT" | grep -q "INITQPARMS(stream): IQP_RQ|IQP_HIWAT <- 65535" \
    && ok "INITQPARMS is also attempted on the fetch stream (belt)" \
    || bad "no INITQPARMS stream attempt" "$OUT"

# ORDERING IS THE LOAD-BEARING PART: initqparms() rewrites the tcp
# module's module_info template, and STREAMS copies that template into
# q_hiwat when a stream is OPENED -- so the template attempt must come
# before the fetch socket exists.  SO_RCVBUF is set on that socket, so
# its first line is a proxy for "the socket now exists".
T_LINE=$(echo "$OUT" | grep -n "INITQPARMS(template)" | head -1 | cut -d: -f1)
S_LINE=$(echo "$OUT" | grep -n "SO_RCVBUF: asked" | head -1 | cut -d: -f1)
if [ -n "$T_LINE" ] && [ -n "$S_LINE" ] && [ "$T_LINE" -lt "$S_LINE" ]; then
    ok "the template INITQPARMS precedes the fetch socket (open-time semantics)"
else
    bad "INITQPARMS template attempt did not precede the fetch socket" "$OUT"
fi

# it is issued once per process, not once per fetch: 'update' fetches
# one URL, but the template line must never appear twice in a run
N=$(echo "$OUT" | grep -c "INITQPARMS(template)")
[ "$N" = 1 ] \
    && ok "the template INITQPARMS is issued once per process" \
    || bad "template INITQPARMS appeared $N times, expected 1" "$OUT"

# never silent: when it is not attempted (no STREAMS on the host, or
# not root) the -v line says WHICH gate stopped it.  A build that
# quietly skipped the ioctl would look identical to one that worked.
echo "$OUT" | grep -qE "INITQPARMS\(template\): .* (accepted by the tcp module|refused \(.+\)|not attempted \(.+\))" \
    && ok "the INITQPARMS outcome is always stated (accepted/refused/why not)" \
    || bad "INITQPARMS outcome was not stated" "$OUT"

# 65535 is not a style choice: iqp_value is an unsigned short.  The
# conf above asks for 65536, so the clamp must fire, and say so once.
echo "$OUT" | grep -q "INITQPARMS: rcvbuf 65536 clamped to 65535 (iqp_value is 16-bit)" \
    && ok "rcvbuf above 65535 is clamped for the ioctl, and says so" \
    || bad "the 16-bit iqp_value clamp did not fire" "$OUT"
N=$(echo "$OUT" | grep -c "clamped to 65535")
[ "$N" = 1 ] \
    && ok "the clamp is reported once, not once per attempt" \
    || bad "clamp reported $N times, expected 1" "$OUT"

# rcvbuf=0 means "leave the stack alone" -- and that has to include the
# ioctl, which is box-wide, outlives the process and cannot be undone
# by apkg.  No INITQPARMS at all.
OUT=$("$APKG" -v -c "$WORK/conf-rcv0" update 2>&1)
echo "$OUT" | grep -q "INITQPARMS" \
    && bad "rcvbuf=0 still issued INITQPARMS (it is box-wide, until reboot)" "$OUT" \
    || ok "rcvbuf=0 issues no INITQPARMS at all"

# --- OFF BY DEFAULT.  This is the load-bearing one.  The round-2 metal
#     capture showed a raised window is SLOWER on z3660eth (4096 ~54
#     KB/s, 8192 ~32, 16384 ~36-40; RX loss past ~8 segments in
#     flight), and the ioctl changes the whole box until reboot.  A
#     config that names no rcvbuf must therefore touch nothing. ---
mkconf "$WORK/conf-iqp" "http://127.0.0.1:$PORT/repo" "$WORK/bin/pkgadd-shim"
OUT=$("$APKG" -v -c "$WORK/conf-iqp" update 2>&1)
echo "$OUT" | grep -q "INITQPARMS" \
    && bad "a config naming no rcvbuf still touched the box-wide tcp window" "$OUT" \
    || ok "the default (rcvbuf=0) issues no INITQPARMS -- the window is left alone"
echo "$OUT" | grep -q "SO_RCVBUF: asked 0" \
    && ok "the default asks the socket layer for nothing either" \
    || bad "the default did not leave SO_RCVBUF alone" "$OUT"

# an explicitly configured window IS honoured, unclamped, and is what
# the ioctl asks for -- the knob still works when an operator wants it
mkconf "$WORK/conf-iqp16" "http://127.0.0.1:$PORT/repo" "$WORK/bin/pkgadd-shim"
echo "rcvbuf=16384" >> "$WORK/conf-iqp16"
OUT=$("$APKG" -v -c "$WORK/conf-iqp16" update 2>&1)
echo "$OUT" | grep -q "INITQPARMS(template): IQP_RQ|IQP_HIWAT <- 16384" \
    && ok "an explicit rcvbuf=16384 is what INITQPARMS asks for" \
    || bad "INITQPARMS did not use the configured rcvbuf" "$OUT"
echo "$OUT" | grep -q "clamped" \
    && bad "rcvbuf=16384 was clamped; it is well under the 16-bit cap" "$OUT" \
    || ok "a 16384 window needs no clamping"

# --- drift guard on the restated <net/strioc.h> constants.  They are
#     retyped in http.c rather than included (the header is proprietary
#     and not in this repo), so a typo here would produce an ioctl the
#     tcp module silently ignores -- the worst possible failure mode.
#     Build with -DAPKG_CHECK_STRIOC against a real Amix sysroot to have
#     the compiler check them; this grep is the host-side backstop. ---
for pair in "APKG_IQP_RQ       0x00" \
            "APKG_IQP_HIWAT    0x20" \
            "APKG_INITQPARMS   (('Q' << 8) | 0x01)" \
            "APKG_IQP_MAX      65535L"; do
    grep -qF "#define $pair" "$SRC/http.c" \
        && ok "http.c restates $(echo "$pair" | awk '{print $1}') as <net/strioc.h> has it" \
        || bad "http.c's $(echo "$pair" | awk '{print $1}') has drifted from <net/strioc.h>"
done

# --- the box-wide change must be announced at WARNING level, not only
#     under -v.  The host build can never reach that branch (the ioctl
#     cannot succeed here), so this is a source guard: if someone
#     demotes it to note(), an operator could silently leave a box with
#     a changed tcp window and no way to know.  It must also name the
#     way back, because apkg cannot undo it. ---
if grep -q 'warnx2("tcp receive window set to %ld box-wide until reboot' "$SRC/http.c"; then
    ok "a successful INITQPARMS warns at warning level, not merely under -v"
else
    bad "the box-wide INITQPARMS warning is missing or demoted below warnx2"
fi
grep -q 'restore with "$' "$SRC/http.c" && grep -q 'rcvbuf=4096 as root, or reboot' "$SRC/http.c" \
    && ok "the warning names how to put the window back (apkg cannot)" \
    || bad "the box-wide warning does not name the revert path"
grep -q 'a window above 4096 is SLOWER' "$SRC/http.c" \
    && ok "the warning states the measured slowdown, so nobody reads it as a speed fix" \
    || bad "the warning does not carry the measured slowdown"
#
# Source guards, and deliberately not `strings "$APKG"`: in a build
# without STREAMS tcp_hiwat() can only return 0, so gcc proves the
# rc > 0 branch unreachable and deletes it -- literals and all.  A
# binary grep here would fail on a perfectly correct host build, which
# is a broken detector, not a finding.  The compiled-in check that DOES
# mean something is the cross build (-DAPKG_CHECK_STRIOC), which is not
# runnable from this suite.

# --- bufsize actually reaches the socket loop: a 512-byte buffer must
#     still fetch byte-exact (many more recv() rounds, same bytes) ---
mkconf "$WORK/conf-buf" "http://127.0.0.1:$PORT/repo" "$WORK/bin/pkgadd-shim"
echo "bufsize=512" >> "$WORK/conf-buf"
rm -f "${CACHE:?}/foo-1.0.pkg"
run 0 "install with bufsize=512 (tiny reads) still works" \
    "$APKG" -c "$WORK/conf-buf" -f install foo
cmp -s "$CACHE/foo-1.0.pkg" "$WORK/repo/pkgs/foo-1.0.pkg" \
    && ok "a 512-byte read buffer delivers byte-exact bytes" \
    || bad "bufsize=512 corrupted the transfer"

# --- redirects=0 must refuse the hop the default follows ---
mkconf "$WORK/conf-noredir" "http://127.0.0.1:$RPORT/r" "$WORK/bin/pkgadd-shim"
echo "redirects=0" >> "$WORK/conf-noredir"
run 0 "baseline: redirects=1 (default) follows the hop" \
    "$APKG" -c "$WORK/conf-redirect" update
run 2 "redirects=0 refuses to follow the hop" \
    "$APKG" -c "$WORK/conf-noredir" update

# --- retries: a dead port must be re-attempted exactly as configured ---
cat > "$WORK/conf-retry" <<EOF
repo=http://127.0.0.1:$DEADPORT/repo
cachedir=$ROOT/var/apkg/cache
pkgadd=$WORK/bin/pkgadd-shim
pkgrm=$WORK/bin/pkgrm-shim
admin=$ROOT/var/apkg/admin
timeout=5
connect_timeout=3
retries=2
retry_delay=0
EOF
OUT=$("$APKG" -c "$WORK/conf-retry" update 2>&1); rc=$?
NRETRY=$(echo "$OUT" | grep -c "^apkg: retrying ")
[ $rc -eq 2 ] && ok "a dead repo still fails with exit 2 after its retries" \
    || bad "dead repo did not fail with exit 2 (rc=$rc)" "$OUT"
[ "$NRETRY" -eq 2 ] \
    && ok "retries=2 produced exactly 2 retry attempts" \
    || bad "retries=2 produced $NRETRY retry lines" "$OUT"
echo "$OUT" | grep -q "attempt 2 of 3" \
    && ok "the retry line counts attempts against the configured total" \
    || bad "retry line does not report attempt N of M" "$OUT"
sed 's/^retries=2$/retries=0/' "$WORK/conf-retry" > "$WORK/conf-noretry"
OUT=$("$APKG" -c "$WORK/conf-noretry" update 2>&1)
echo "$OUT" | grep -q "^apkg: retrying " \
    && bad "retries=0 still retried" "$OUT" \
    || ok "retries=0 makes exactly one attempt"

# --- a non-200 is an ANSWER, not a network failure: never retried ---
cat > "$WORK/conf-404" <<EOF
repo=http://127.0.0.1:$PORT/nosuchrepo
cachedir=$ROOT/var/apkg/cache
pkgadd=$WORK/bin/pkgadd-shim
pkgrm=$WORK/bin/pkgrm-shim
admin=$ROOT/var/apkg/admin
retries=3
retry_delay=0
EOF
OUT=$("$APKG" -c "$WORK/conf-404" update 2>&1)
echo "$OUT" | grep -q "^apkg: retrying " \
    && bad "a 404 was retried (it is an answer, not a failure)" "$OUT" \
    || ok "a 404 is not retried however high retries= is set"

# --- the fixture repo the slow server hands out ---
SLOWREPO=$WORK/slowrepo
mkdir -p "$SLOWREPO/pkgs"
# 586 KB: ten 64 KB writes from the server => nine 0.5 s gaps => ~4.5 s on
# the wire, comfortably MORE than the 2 s timeout configured below in total
# and comfortably LESS than it per gap.  It is also >2x the default
# progress interval, so the progress output has something to say.
dd if=/dev/urandom of="$SLOWREPO/pkgs/slow-1.0.pkg" bs=1024 count=586 2>/dev/null
dd if=/dev/urandom of="$SLOWREPO/pkgs/stall-1.0.pkg" bs=1024 count=64 2>/dev/null
cat > "$SLOWREPO/catalog" <<EOF
#apkg-catalog 1
slow|1.0|SLOWPKG|slow-1.0.pkg|$(md5of $SLOWREPO/pkgs/slow-1.0.pkg)|$(sizeof $SLOWREPO/pkgs/slow-1.0.pkg)|none|system|Package the server trickles out
stall|1.0|STALLPKG|stall-1.0.pkg|$(md5of $SLOWREPO/pkgs/stall-1.0.pkg)|$(sizeof $SLOWREPO/pkgs/stall-1.0.pkg)|none|system|Package the server abandons mid-body
EOF
md5sum "$SLOWREPO/catalog" > "$SLOWREPO/catalog.md5"

mkconf "$WORK/conf-slow"  "http://127.0.0.1:$SPORT/trickle/slowrepo" \
       "$WORK/bin/pkgadd-shim" 2
mkconf "$WORK/conf-stall" "http://127.0.0.1:$SPORT/stall/slowrepo" \
       "$WORK/bin/pkgadd-shim" 2

run 0 "update against the trickling server" "$APKG" -c "$WORK/conf-slow" update

# --- THE regression test: a slow but FLOWING transfer must survive a
#     timeout far shorter than the transfer itself.  This is the A4000D
#     failure; it fails against a whole-transfer cap and passes against
#     an inactivity timer. ---
rm -f "${CACHE:?}/slow-1.0.pkg"
T0=$(date +%s)
OUT=$("$APKG" -c "$WORK/conf-slow" install slow 2>&1); rc=$?
T1=$(date +%s)
ELAPSED=$((T1 - T0))
if [ $rc -eq 0 ]; then
    ok "a slow but flowing 586 KB fetch completes under timeout=2"
else
    bad "trickled fetch failed (rc=$rc) - timeout is still a whole-transfer cap" "$OUT"
fi
if [ "$ELAPSED" -gt 2 ]; then
    ok "...and it really did outlive the 2 s timeout (${ELAPSED}s on the wire)"
else
    bad "the transfer took only ${ELAPSED}s - too fast to prove inactivity semantics" "$OUT"
fi
cmp -s "$CACHE/slow-1.0.pkg" "$SLOWREPO/pkgs/slow-1.0.pkg" \
    && ok "the trickled package arrived byte-exact" \
    || bad "trickled package differs from the origin"

# --- progress output: visible without -v, finer with it, off when asked ---
NPROG=$(echo "$OUT" | grep -c '^apkg: \.\.\. [0-9/]* bytes$')
[ "$NPROG" -eq 2 ] \
    && ok "progress prints at the 256 KB default step (2 lines for 586 KB)" \
    || bad "expected 2 progress lines for 586 KB, got $NPROG" "$OUT"
rm -f "${CACHE:?}/slow-1.0.pkg"
OUT=$("$APKG" -v -c "$WORK/conf-slow" install slow 2>&1)
NPROGV=$(echo "$OUT" | grep -c '^apkg: \.\.\. [0-9/]* bytes$')
[ "$NPROGV" -gt "$NPROG" ] \
    && ok "-v quarters the progress interval ($NPROGV lines vs $NPROG)" \
    || bad "-v did not tighten the progress interval ($NPROGV vs $NPROG)" "$OUT"
cp "$WORK/conf-slow" "$WORK/conf-slowquiet"
echo "progress=0" >> "$WORK/conf-slowquiet"
rm -f "${CACHE:?}/slow-1.0.pkg"
OUT=$("$APKG" -c "$WORK/conf-slowquiet" install slow 2>&1)
echo "$OUT" | grep -q '^apkg: \.\.\. [0-9/]* bytes$' \
    && bad "progress=0 still printed progress" "$OUT" \
    || ok "progress=0 silences the progress lines"

# --- a connection that goes SILENT must still be killed, promptly ---
rm -f "${CACHE:?}/stall-1.0.pkg" "${CACHE:?}/stall-1.0.pkg.part"
T0=$(date +%s)
OUT=$("$APKG" -c "$WORK/conf-stall" install stall 2>&1); rc=$?
T1=$(date +%s)
ELAPSED=$((T1 - T0))
[ $rc -eq 2 ] \
    && ok "a silent connection still fails, with exit 2" \
    || bad "stalled fetch did not fail with exit 2 (rc=$rc)" "$OUT"
[ "$ELAPSED" -lt 30 ] \
    && ok "the inactivity timeout fired promptly (${ELAPSED}s; server silent for 120)" \
    || bad "stalled fetch took ${ELAPSED}s - the timer did not fire" "$OUT"
echo "$OUT" | grep -q "no data for 2 s" \
    && ok "the timeout message names the inactivity window, not a duration" \
    || bad "timeout message does not report an inactivity window" "$OUT"
echo "$OUT" | grep -q "(256 bytes received)" \
    && ok "the timeout message reports the bytes that did arrive" \
    || bad "timeout message does not report bytes received" "$OUT"
[ -f "$CACHE/stall-1.0.pkg.part" ] \
    && bad "the aborted transfer left a .part file behind" \
    || ok "the aborted transfer left no .part file"

# --- the SECOND timeout, i.e. the retry path.  Everything above runs at
#     retries=0 and therefore only ever takes the FIRST timeout -- which
#     is exactly how a real defect stayed invisible until 2026-09-16: a
#     longjmp out of the SIGALRM handler never performs the return that
#     unblocks SIGALRM, so the retry armed alarm() again and nothing
#     could deliver it.  First stall: timed out correctly.  Second:
#     hung forever, with the shipped default retries=2.  The client's
#     own stall message is the oracle -- it must appear TWICE, and the
#     run must end. ---
cp "$WORK/conf-stall" "$WORK/conf-stall-retry"
sed -i 's/^retries=0$/retries=1/' "$WORK/conf-stall-retry"
sed -i 's/^retry_delay=0$/retry_delay=0/' "$WORK/conf-stall-retry"
rm -f "${CACHE:?}/stall-1.0.pkg" "${CACHE:?}/stall-1.0.pkg.part"
T0=$(date +%s)
OUT=$("$APKG" -c "$WORK/conf-stall-retry" install stall 2>&1); rc=$?
T1=$(date +%s)
ELAPSED=$((T1 - T0))
[ $rc -eq 2 ] \
    && ok "a stall that is RETRIED still ends, with exit 2" \
    || bad "retried stall did not fail with exit 2 (rc=$rc)" "$OUT"
[ "$ELAPSED" -lt 30 ] \
    && ok "the SECOND inactivity timeout fired too (${ELAPSED}s for 2 stalls)" \
    || bad "the second stall hung: ${ELAPSED}s - SIGALRM stayed blocked" "$OUT"
[ "$(echo "$OUT" | grep -c 'timeout: no data for 2 s')" = 2 ] \
    && ok "both attempts timed out (2 timeout messages, retries=1)" \
    || bad "only one attempt timed out - the retry's alarm never fired" "$OUT"

# restore the plain catalog for anything downstream
"$APKG" update >/dev/null 2>&1

# ------------------------------------------------ the stub resolver (dns.c)
#
# Stock Amix has no resolver: gethostbyname() reads /etc/inet/hosts and
# nothing else, so a box that has not been hand-edited cannot turn
# pkg.amigaux.org into an address at all.  dns.c closes that for apkg's
# own lookups.  Order is literal -> host database -> nameservers.
#
# TWO VEHICLES, and the split is not cosmetic.  Step (b) is reached only
# when the HOST DATABASE said nothing, and on a test machine that is
# whatever NSS says -- unscriptable from here.  The bench host this was
# written on has a WILDCARD upstream that answers every name, reserved
# .invalid ones included, so a test assuming "an invalid name does not
# resolve" would have exercised nothing while passing.  So the resolver
# itself is driven by tests/dns-driver.c (-D: nameservers only, no host
# database in the way), and the ORDERING is proved end-to-end through
# apkg with names every machine agrees about (127.0.0.1, localhost).
echo "== building the dns driver =="
DNSDRV=$WORK/dns-driver
gcc -std=gnu89 -O2 -Wall -Wextra -o "$DNSDRV" \
    "$TESTS/dns-driver.c" "$SRC/dns.c" "$SRC/util.c" 2>"$WORK/dnsdrv.err" \
    && ok "the dns driver builds clean (-Wall -Wextra)" \
    || bad "dns driver build failed" "$(cat "$WORK/dnsdrv.err")"
[ -s "$WORK/dnsdrv.err" ] \
    && bad "dns.c compiled with warnings" "$(cat "$WORK/dnsdrv.err")" \
    || ok "dns.c compiles without a single warning"

freeudp() {
    python3 -c 'import socket
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()'
}
# a UDP listener cannot be connect()ed to, so probe by trying to BIND its
# port: while the server holds it, our bind fails
wait_udp() {
    n=0
    while [ $n -lt 200 ]; do    # up to 20 s: python starts slowly on a loaded host
        python3 -c "import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
try:
    s.bind(('127.0.0.1', $1)); s.close(); sys.exit(1)
except OSError:
    sys.exit(0)" 2>/dev/null && return 0
        n=$((n + 1))
        sleep 0.1
    done
    return 1
}

DNSPIDS=
DNSPORT=
# startdns <mode>: starts a server and leaves its port in $DNSPORT.
# It must NOT hand the port back by echoing it: $(startdns ...) would run
# the whole function in a SUBSHELL, so the "$!" appended to DNSPIDS would
# die with that subshell and every run would leak seven python processes
# straight past the cleanup trap.  (It did, until this was turned round.)
startdns() {
    DNSPORT=$(freeudp)
    python3 "$TESTS/fake-dns.py" "$DNSPORT" "$1" >/dev/null 2>&1 &
    DNSPIDS="$DNSPIDS $!"
    wait_udp "$DNSPORT" || { echo "fake-dns $1 did not come up" >&2; exit 1; }
}

startdns ok;      D_OK=$DNSPORT
startdns cname;   D_CNAME=$DNSPORT
startdns garbage; D_GARBAGE=$DNSPORT
startdns short;   D_SHORT=$DNSPORT
startdns wrongid; D_WRONGID=$DNSPORT
startdns nx;      D_NX=$DNSPORT
startdns quiet;   D_QUIET=$DNSPORT

# replace the server cleanup so the nameservers go down too (the trap
# names the function, so a later definition is the one that runs)
cleanup() {
    kill "$SRV_PID" "$RSRV_PID" "$SSRV_PID" $DNSPIDS 2>/dev/null
    wait "$SRV_PID" "$RSRV_PID" "$SSRV_PID" $DNSPIDS 2>/dev/null
}

# --- a correct answer ---
OUT=$("$DNSDRV" -v -D -t 2 -r 0 -s "127.0.0.1:$D_OK" dnsok.apkg.invalid 2>&1)
rc=$?
[ $rc -eq 0 ] && echo "$OUT" | grep -q '^resolved dnsok.apkg.invalid 127.0.0.1$' \
    && ok "a correct A answer resolves" \
    || bad "a correct A answer did not resolve (rc=$rc)" "$OUT"
echo "$OUT" | grep -q "resolve: dnsok.apkg.invalid -> 127.0.0.1 (dns 127.0.0.1:$D_OK)" \
    && ok "-v reports what was resolved and by which nameserver" \
    || bad "-v does not report the resolution and its source" "$OUT"
echo "$OUT" | grep -q "dns: asked 127.0.0.1:$D_OK for A dnsok.apkg.invalid" \
    && ok "-v reports the query that was sent" \
    || bad "-v does not report the query" "$OUT"

# --- a CNAME chain, with compression pointers, A record emitted FIRST ---
OUT=$("$DNSDRV" -v -D -t 2 -r 0 -s "127.0.0.1:$D_CNAME" dnsc.apkg.invalid 2>&1)
rc=$?
[ $rc -eq 0 ] && echo "$OUT" | grep -q '^resolved dnsc.apkg.invalid 127.0.0.1$' \
    && ok "a CNAME chain is followed to its A record" \
    || bad "the CNAME chain did not resolve (rc=$rc)" "$OUT"
echo "$OUT" | grep -q 'dns: dnsc.apkg.invalid is a CNAME for alias.apkg.invalid' \
    && ok "-v names the CNAME it followed (and the pointer decoded)" \
    || bad "-v does not report the CNAME hop" "$OUT"

# --- malformed replies are discarded, never half-believed ---
for pair in "$D_GARBAGE garbage" "$D_SHORT truncated" "$D_WRONGID wrong-id"; do
    set -- $pair
    OUT=$("$DNSDRV" -v -D -t 2 -r 0 -s "127.0.0.1:$1" dnsx.apkg.invalid 2>&1)
    rc=$?
    [ $rc -ne 0 ] \
        && ok "a $2 reply does not resolve" \
        || bad "a $2 reply was accepted" "$OUT"
    echo "$OUT" | grep -q 'is malformed or answers a different question' \
        && ok "a $2 reply is reported as malformed and discarded" \
        || bad "a $2 reply was not reported as malformed" "$OUT"
    echo "$OUT" | grep -q '^resolved ' \
        && bad "a $2 reply produced an address anyway" "$OUT" \
        || ok "a $2 reply produced no address at all"
done

# --- a well-formed "no such name" is an ANSWER: not retried ---
OUT=$("$DNSDRV" -v -D -t 2 -r 2 -s "127.0.0.1:$D_NX" dnsn.apkg.invalid 2>&1)
rc=$?
[ $rc -ne 0 ] \
    && ok "rcode 3 does not resolve" \
    || bad "rcode 3 produced an address" "$OUT"
echo "$OUT" | grep -q 'dns: server answered rcode 3' \
    && ok "the rcode is reported" \
    || bad "the rcode is not reported" "$OUT"
[ "$(echo "$OUT" | grep -c 'dns: asked ')" = 1 ] \
    && ok "an answered query is not retried (1 query, retries=2)" \
    || bad "rcode 3 was retried -- it is an answer, not a failure" "$OUT"

# --- a silent nameserver: the per-attempt timeout is the only way out ---
T0=$(date +%s)
OUT=$("$DNSDRV" -v -D -t 1 -r 0 -s "127.0.0.1:$D_QUIET" dnsq.apkg.invalid 2>&1)
rc=$?
T1=$(date +%s)
ELAPSED=$((T1 - T0))
[ $rc -ne 0 ] \
    && ok "a silent nameserver fails rather than hanging" \
    || bad "a silent nameserver produced an address" "$OUT"
[ "$ELAPSED" -lt 10 ] \
    && ok "the DNS timeout fired promptly (${ELAPSED}s at dns_timeout=1)" \
    || bad "the DNS timeout did not fire (${ELAPSED}s)" "$OUT"
echo "$OUT" | grep -q 'dns: no reply from .* within 1 s' \
    && ok "the timeout message names the window it waited" \
    || bad "the timeout message does not name the window" "$OUT"
OUT=$("$DNSDRV" -v -D -t 1 -r 2 -s "127.0.0.1:$D_QUIET" dnsq.apkg.invalid 2>&1)
[ "$(echo "$OUT" | grep -c 'dns: asked ')" = 3 ] \
    && ok "dns_retries=2 sends three queries to the same nameserver" \
    || bad "dns_retries did not produce 3 attempts" "$OUT"

# --- fall back to the NEXT nameserver, in configured order ---
OUT=$("$DNSDRV" -v -D -t 1 -r 0 -s "127.0.0.1:$D_GARBAGE" \
      -s "127.0.0.1:$D_OK" dnsf.apkg.invalid 2>&1)
rc=$?
[ $rc -eq 0 ] && echo "$OUT" | grep -q "(dns 127.0.0.1:$D_OK)" \
    && ok "a broken first nameserver falls through to the second" \
    || bad "no fallback to the second nameserver (rc=$rc)" "$OUT"
OUT=$("$DNSDRV" -v -D -t 1 -r 0 -s "127.0.0.1:$D_QUIET" \
      -s "127.0.0.1:$D_OK" dnsf.apkg.invalid 2>&1)
[ $? -eq 0 ] \
    && ok "a SILENT first nameserver falls through to the second" \
    || bad "no fallback past a silent nameserver" "$OUT"
# order matters: the first one that answers wins
OUT=$("$DNSDRV" -v -D -t 1 -r 0 -s "127.0.0.1:$D_OK" \
      -s "127.0.0.1:$D_GARBAGE" dnsf.apkg.invalid 2>&1)
echo "$OUT" | grep -q "127.0.0.1:$D_GARBAGE" \
    && bad "the second nameserver was asked even though the first answered" "$OUT" \
    || ok "nameservers are tried in order and stop at the first answer"

# --- a nameserver spec that is not an address is skipped, not fatal ---
OUT=$("$DNSDRV" -v -D -t 1 -r 0 -s "not-an-ip" -s "127.0.0.1:$D_OK" \
      dnsb.apkg.invalid 2>&1)
rc=$?
[ $rc -eq 0 ] \
    && ok "an unparseable nameserver is skipped, the next one is used" \
    || bad "an unparseable nameserver was fatal (rc=$rc)" "$OUT"
echo "$OUT" | grep -q "nameserver 'not-an-ip' is not an IPv4 address" \
    && ok "the unparseable nameserver is named in a warning" \
    || bad "no warning for the unparseable nameserver" "$OUT"
OUT=$("$DNSDRV" -D -t 1 -r 0 -s "127.0.0.1:99999" dnsb.apkg.invalid 2>&1)
echo "$OUT" | grep -q "is not an IPv4 address" \
    && ok "an out-of-range port in a nameserver spec is refused" \
    || bad "a bad port was not refused" "$OUT"

# --- ORDER, end to end through apkg, with names every machine agrees on ---
# (1) an address literal never reaches the resolver
mkconf "$WORK/conf-lit" "http://127.0.0.1:$PORT/repo" "$WORK/bin/pkgadd-shim"
echo "nameserver=127.0.0.1:$D_GARBAGE" >> "$WORK/conf-lit"
OUT=$("$APKG" -v -c "$WORK/conf-lit" update 2>&1)
rc=$?
[ $rc -eq 0 ] \
    && ok "an IP-literal repo works with a broken nameserver configured" \
    || bad "an IP-literal repo failed (rc=$rc)" "$OUT"
echo "$OUT" | grep -q 'resolve: 127.0.0.1 is an address literal' \
    && ok "-v says the literal was used as-is" \
    || bad "-v does not report the literal path" "$OUT"
# (2) the HOST DATABASE wins over DNS: localhost is in every hosts file,
#     and the only nameserver configured is a broken one
mkconf "$WORK/conf-hosts" "http://localhost:$PORT/repo" "$WORK/bin/pkgadd-shim"
echo "nameserver=127.0.0.1:$D_GARBAGE" >> "$WORK/conf-hosts"
OUT=$("$APKG" -v -c "$WORK/conf-hosts" update 2>&1)
rc=$?
[ $rc -eq 0 ] \
    && ok "a hosts-file name resolves even with a broken nameserver" \
    || bad "the hosts file did not win over DNS (rc=$rc)" "$OUT"
echo "$OUT" | grep -q 'resolve: localhost -> 127.0.0.1 (hosts file)' \
    && ok "-v says the hosts file answered" \
    || bad "-v does not report the hosts-file path" "$OUT"
echo "$OUT" | grep -q 'dns: asked ' \
    && bad "DNS was consulted although the hosts file answered" "$OUT" \
    || ok "DNS is not consulted when the hosts file answers"
# (2b) the same with a broken nameserver only in resolv.conf
mkconf "$WORK/conf-hrc" "http://localhost:$PORT/repo" "$WORK/bin/pkgadd-shim"
printf 'nameserver 127.0.0.1:%s\n' "$D_GARBAGE" > "$ROOT/etc/resolv.conf"
OUT=$("$APKG" -v -c "$WORK/conf-hrc" update 2>&1)
rc=$?
[ $rc -eq 0 ] && echo "$OUT" | grep -q 'resolve: localhost -> 127.0.0.1 (hosts file)' \
    && ! echo "$OUT" | grep -q 'etc/resolv.conf$\|dns: asked ' \
    && ok "a hosts line wins over resolv.conf, which is not consulted" \
    || bad "resolv.conf was consulted although the hosts file answered (rc=$rc)" "$OUT"
rm -f "${ROOT:?}/etc/resolv.conf"
# resolv.conf, by the driver: -F is step (b) with no host database in the way
RC=$WORK/resolv.conf
rcfile() { printf "$@" > "$RC"; }
drv() { "$DNSDRV" -v -F -t 1 -r 0 "$@" dnsok.apkg.invalid 2>&1; }
rcfile 'nameserver 127.0.0.1:%s\n' "$D_OK"
OUT=$(drv -f "$RC"); rc=$?
[ $rc -eq 0 ] && echo "$OUT" | grep -q '^resolved dnsok.apkg.invalid 127.0.0.1$' \
    && echo "$OUT" | grep -q "asking 1 nameserver(s) from $RC" \
    && ok "resolv.conf only: its nameserver answers" \
    || bad "resolv.conf only (rc=$rc)" "$OUT"
# nameserver= is the override: the file names a broken server...
rcfile 'nameserver 127.0.0.1:%s\n' "$D_GARBAGE"
OUT=$(drv -f "$RC" -s "127.0.0.1:$D_OK"); rc=$?
[ $rc -eq 0 ] && echo "$OUT" | grep -q "(dns 127.0.0.1:$D_OK)" \
    && ! echo "$OUT" | grep -q "from $RC" \
    && ok "nameserver= wins over resolv.conf, which is not read" \
    || bad "nameserver= did not win over resolv.conf (rc=$rc)" "$OUT"
# ...and a dead nameserver= does not fall through to a good file
rcfile 'nameserver 127.0.0.1:%s\n' "$D_OK"
OUT=$(drv -f "$RC" -s "127.0.0.1:$D_NX"); rc=$?
[ $rc -ne 0 ] \
    && ok "a nameserver= that says no does not fall through to resolv.conf" \
    || bad "nameserver= fell through to resolv.conf" "$OUT"
# none: no file, then a file that names nobody
OUT=$(drv -f "$WORK/no-such-resolv.conf"); rc=$?
[ $rc -ne 0 ] && echo "$OUT" | grep -q "no nameserver= is configured and $WORK/no-such-resolv.conf names no nameserver" \
    && ok "no nameserver=, no resolv.conf: not resolved, and the message says what is missing" \
    || bad "the no-file message (rc=$rc)" "$OUT"
rcfile '# nothing\n\ndomain example.invalid\nsearch example.invalid\nnameserver\nnameserverX 127.0.0.1:%s\n' "$D_OK"
OUT=$(drv -f "$RC"); rc=$?
[ $rc -ne 0 ] && echo "$OUT" | grep -q "names no nameserver" \
    && ok "a resolv.conf with no usable nameserver line is the same as none" \
    || bad "a nameserver-less resolv.conf (rc=$rc)" "$OUT"
# what real files hold, ifup's among them
rcfile '; comment\n# comment\ndomain example.invalid\n  \tnameserver\t  127.0.0.1:%s  # why\nsearch x\n' "$D_OK"
OUT=$(drv -f "$RC"); rc=$?
[ $rc -eq 0 ] \
    && ok "resolv.conf: comments, other keywords, leading blanks, tabs, a trailing word" \
    || bad "resolv.conf parsing (rc=$rc)" "$OUT"
rcfile 'nameserver 127.0.0.1:%s' "$D_OK"
OUT=$(drv -f "$RC"); rc=$?
[ $rc -eq 0 ] && ok "resolv.conf: a last line with no newline" || bad "no final newline (rc=$rc)" "$OUT"
rcfile 'nameserver 127.0.0.1:%s\r\n' "$D_OK"
OUT=$(drv -f "$RC"); rc=$?
[ $rc -eq 0 ] && ok "resolv.conf: a CRLF line" || bad "CRLF (rc=$rc)" "$OUT"
rcfile 'nameserver 2001:db8::1\nnameserver 127.0.0.1:%s\n' "$D_OK"
OUT=$(drv -f "$RC"); rc=$?
[ $rc -eq 0 ] && echo "$OUT" | grep -q 'skipping nameserver 2001:db8::1' \
    && ! echo "$OUT" | grep -q "is not an IPv4 address (optionally" \
    && ok "resolv.conf: an IPv6 line is skipped quietly, the next one is asked" \
    || bad "the IPv6 line (rc=$rc)" "$OUT"
rcfile 'nameserver 127.0.0.1:%s\nnameserver 127.0.0.1:%s\n' "$D_GARBAGE" "$D_OK"
OUT=$(drv -f "$RC"); rc=$?
[ $rc -eq 0 ] && echo "$OUT" | grep -q "(dns 127.0.0.1:$D_OK)" \
    && ok "resolv.conf: a broken first server falls through to the second, in file order" \
    || bad "resolv.conf order (rc=$rc)" "$OUT"
# longer than the reader's line buffer: the tail is not a line of its own
{ printf '# '; python3 -c "print('x' * 300, end='')"; printf ' nameserver 127.0.0.1:%s\n' "$D_OK"; } > "$RC"
OUT=$(drv -f "$RC"); rc=$?
[ $rc -ne 0 ] \
    && ok "resolv.conf: the tail of an overlong comment is not read as a line" \
    || bad "the tail of an overlong line was read" "$OUT"
{ python3 -c "print('# ' + 'x' * 300)"; printf 'nameserver 127.0.0.1:%s\n' "$D_OK"; } > "$RC"
OUT=$(drv -f "$RC"); rc=$?
[ $rc -eq 0 ] && ok "resolv.conf: the line after an overlong one is read" || bad "after an overlong line (rc=$rc)" "$OUT"
{ i=0; while [ $i -lt 12 ]; do printf 'nameserver 127.0.0.1:%s\n' "$D_NX"; i=$((i + 1)); done; } > "$RC"
OUT=$(drv -f "$RC"); rc=$?
[ $rc -ne 0 ] && echo "$OUT" | grep -q "more than 8 nameservers, using the first 8" \
    && echo "$OUT" | grep -q "(8 configured)" \
    && ok "resolv.conf: at most 8 servers are asked" \
    || bad "the cap on resolv.conf servers (rc=$rc)" "$OUT"
rm -f "${RC:?}"
# (3)+(4) the full path: a repo host the HOST DATABASE does not know and
#     only the nameserver does.  Staging that needs a name this machine's
#     gethostbyname() genuinely fails on -- and that cannot be assumed.
#     The bench host here has a WILDCARD upstream that answers every name,
#     .invalid included, but refuses the same name written ABSOLUTE (with
#     a trailing dot); another machine will be the other way round.  So
#     probe the candidates with the very call apkg's step (a) makes, and
#     use the first one that really does fail.  If none fails, the case
#     cannot be staged here at all and is reported as a SKIP rather than
#     quietly passing on a name the resolver never saw.
E2EHOST=
for cand in dnse2e.apkg.invalid dnse2e.apkg.invalid. ; do
    python3 -c "import socket, sys
try:
    socket.gethostbyname('$cand'); sys.exit(0)
except Exception:
    sys.exit(1)" 2>/dev/null || { E2EHOST=$cand; break; }
done
if [ -n "$E2EHOST" ]; then
    # (3) no nameserver configured: the old behaviour, and a message that
    #     says which of the two things is missing
    OUT=$("$DNSDRV" -v "$E2EHOST" 2>&1)
    echo "$OUT" | grep -q 'not in the hosts file, no nameserver= is configured and /etc/resolv.conf names no nameserver' \
        && ok "with no nameserver configured the message says what is missing" \
        || bad "the no-nameserver message does not say what is missing" "$OUT"
    # (4) with one configured, the same name resolves and the fetch runs
    mkconf "$WORK/conf-dns" "http://$E2EHOST:$PORT/repo" "$WORK/bin/pkgadd-shim"
    echo "nameserver=127.0.0.1:$D_OK" >> "$WORK/conf-dns"
    OUT=$("$APKG" -v -c "$WORK/conf-dns" update 2>&1)
    rc=$?
    [ $rc -eq 0 ] \
        && ok "a repo host only DNS knows is fetched end to end ($E2EHOST)" \
        || bad "the DNS-only repo host did not fetch (rc=$rc)" "$OUT"
    echo "$OUT" | grep -q "resolve: $E2EHOST -> 127.0.0.1 (dns " \
        && ok "-v says DNS answered for the repo host" \
        || bad "-v does not report the DNS path for the repo host" "$OUT"
    echo "$OUT" | grep -q "is not in the hosts file; asking 1 nameserver" \
        && ok "-v says the hosts file was tried first and said nothing" \
        || bad "-v does not show the hosts-then-dns order" "$OUT"
    [ -s "$CATFILE" ] \
        && ok "the catalog fetched over the DNS-resolved host is on disk" \
        || bad "no catalog after the DNS-resolved fetch" "$OUT"
    # (5) the same name, no nameserver=, the server only in resolv.conf
    #     (the client's, under APKG_ROOT): what a box with DNS on has
    mkconf "$WORK/conf-rc" "http://$E2EHOST:$PORT/repo" "$WORK/bin/pkgadd-shim"
    printf 'nameserver 127.0.0.1:%s\n' "$D_OK" > "$ROOT/etc/resolv.conf"
    OUT=$("$APKG" -v -c "$WORK/conf-rc" update 2>&1)
    rc=$?
    [ $rc -eq 0 ] && echo "$OUT" | grep -q "asking 1 nameserver(s) from $ROOT/etc/resolv.conf" \
        && echo "$OUT" | grep -q "resolve: $E2EHOST -> 127.0.0.1 (dns 127.0.0.1:$D_OK)" \
        && ok "resolv.conf only: a repo host only DNS knows is fetched end to end" \
        || bad "the resolv.conf-only fetch failed (rc=$rc)" "$OUT"
    # (6) no hosts line, no nameserver=, no resolv.conf: the clear message
    rm -f "${ROOT:?}/etc/resolv.conf"
    OUT=$("$APKG" -c "$WORK/conf-rc" update 2>&1)
    rc=$?
    [ $rc -ne 0 ] && echo "$OUT" | grep -q "not in the hosts file, no nameserver= is configured and $ROOT/etc/resolv.conf names no nameserver" \
        && ok "none of the three: apkg fails with a message naming all of them" \
        || bad "the none-of-the-three message (rc=$rc)" "$OUT"
else
    echo "SKIP: end-to-end DNS fetch - this host's resolver answers EVERY"
    echo "SKIP: candidate name, so a DNS-only host name cannot be staged."
    echo "SKIP: The resolver itself is covered by the driver above; the"
    echo "SKIP: literal and hosts-file orderings are covered by (1) and (2)."
fi
"$APKG" update >/dev/null 2>&1   # restore the plain catalog (default conf)

# --- the config keys ---
DNSDEF="dns: nameserver=(none, those of $ROOT/etc/resolv.conf) dns_timeout=5s dns_retries=2"
OUT=$("$APKG" -v -c "$WORK/conf-nofetch" list 2>&1)
echo "$OUT" | grep -q "$DNSDEF" \
    && ok "a config naming no resolver key gets the documented defaults" \
    || bad "the built-in resolver defaults are not what apkg.1 documents" "$OUT"

dnsconf() {
    cat > "$WORK/conf-dnskeys" <<EOF
repo=http://127.0.0.1:$PORT/repo
cachedir=$ROOT/var/apkg/cache
pkgadd=$WORK/bin/pkgadd-shim
pkgrm=$WORK/bin/pkgrm-shim
admin=$ROOT/var/apkg/admin
$1
EOF
    "$APKG" -v -c "$WORK/conf-dnskeys" list 2>&1
}
OUT=$(dnsconf "nameserver=192.0.2.1
nameserver=192.0.2.2:5353
dns_timeout=9
dns_retries=0")
echo "$OUT" | grep -q "dns: nameserver=192.0.2.1,192.0.2.2:5353 dns_timeout=9s dns_retries=0" \
    && ok "nameserver is repeatable and order-preserving; both knobs apply" \
    || bad "the resolver keys did not parse as documented" "$OUT"
OUT=$(dnsconf "nameserver=192.0.2.1
nameserver=")
echo "$OUT" | grep -q "dns: nameserver=(none, those of " \
    && ok "an empty nameserver= clears the list" \
    || bad "an empty nameserver= did not clear the list" "$OUT"
OUT=$(dnsconf "dns_timeout=banana")
echo "$OUT" | grep -q "bad dns_timeout 'banana', keeping 5" \
    && ok "a bad dns_timeout warns and keeps the default" \
    || bad "a bad dns_timeout was not refused" "$OUT"
OUT=$(dnsconf "dns_retries=-1")
echo "$OUT" | grep -q "bad dns_retries '-1', keeping 2" \
    && ok "a negative dns_retries warns and keeps the default" \
    || bad "a negative dns_retries was not refused" "$OUT"
OUT=$(dnsconf "nameserver=192.0.2.1
nameserver=192.0.2.2
nameserver=192.0.2.3
nameserver=192.0.2.4
nameserver=192.0.2.5
nameserver=192.0.2.6
nameserver=192.0.2.7
nameserver=192.0.2.8
nameserver=192.0.2.9")
echo "$OUT" | grep -q "more than 8 nameserver lines, '192.0.2.9' ignored" \
    && ok "the nameserver list is bounded, and says which line it dropped" \
    || bad "the nameserver list is unbounded" "$OUT"

# --- drift guard: the SHIPPED /etc/apkg.conf template must name the
#     resolver keys too, and agree with the binary about their defaults ---
if [ -s "$TMPL" ]; then
    MISSING=
    for k in nameserver dns_timeout dns_retries; do
        grep -q "^$k=" "$TMPL" || MISSING="$MISSING $k"
    done
    [ -z "$MISSING" ] \
        && ok "the shipped apkg.conf template names every resolver key" \
        || bad "shipped apkg.conf template is missing:$MISSING"
    grep -q '^nameserver=$' "$TMPL" \
        && ok "the shipped template's nameserver default is EMPTY" \
        || bad "the shipped template configures a nameserver by default" \
               "$(grep '^nameserver' "$TMPL")"
    OUT=$("$APKG" -v -c "$TMPL" list 2>&1)
    echo "$OUT" | grep -q "$DNSDEF" \
        && ok "the shipped template's resolver values are the binary's defaults" \
        || bad "shipped apkg.conf template has drifted from the resolver defaults" \
               "$OUT"
else
    bad "could not extract the apkg.conf template for the resolver keys"
fi

# ======================================= kernel space (apkg 0.3)
#
# kernel/dlm contracts, version 2 (2026-10-26): C2-2 (the #ext kpkg block and
# the install record /var/apkg/kpkg/<name>) and C2-4 (kbootset as a called
# program).  Integrity in 1.1 is SHA-256 + size per kernel-space package,
# no signature; the hook records "unverified".  kbootset does not
# exist on a box yet, so a mock stands in for it here: it logs its argv and
# answers with the status the test asks for (C2-4 §1: 0 done, 1 I/O,
# 2 usage, 3 rule, 4 gate).  tests/kbootset-consumer.sh runs the record
# apkg writes through the REAL kbootset build (kernel/dlm), separately.

# --- SHA-256: FIPS 180-4 vectors and agreement with sha256sum ---
echo "== building the sha256 driver =="
SHADRV=$WORK/sha256-driver
( cd "$SRC" && gcc -std=gnu89 -O2 -Wall -Wextra -o "$SHADRV" \
    tests/sha256-driver.c util.c conf.c vercmp.c catalog.c md5.c http.c \
    dns.c install.c source.c kspace.c txn.c sha256.c fsreq.c conffile.c compose.c engstep.c ) 2>"$WORK/shadrv.err" \
    && [ ! -s "$WORK/shadrv.err" ] \
    && ok "the sha256 driver builds clean (-Wall -Wextra)" \
    || bad "sha256 driver build failed or warned" "$(cat "$WORK/shadrv.err")"
SV=$WORK/shavec
mkdir -p "$SV"
: > "$SV/empty"
printf abc > "$SV/abc"
printf 'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq' > "$SV/two-block"
python3 -c 'import sys; sys.stdout.write("a" * 1000000)' > "$SV/million-a"
shav() { "$SHADRV" "$1" | cut -c1-64; }
[ "$(shav "$SV/empty")" = e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855 ] \
    && ok "sha256 of the empty message (FIPS 180-4)" \
    || bad "sha256 empty-message vector wrong" "$(shav "$SV/empty")"
[ "$(shav "$SV/abc")" = ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad ] \
    && ok "sha256 of 'abc' (FIPS 180-4)" \
    || bad "sha256 'abc' vector wrong" "$(shav "$SV/abc")"
[ "$(shav "$SV/two-block")" = 248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1 ] \
    && ok "sha256 of the 448-bit two-block message (FIPS 180-4)" \
    || bad "sha256 two-block vector wrong" "$(shav "$SV/two-block")"
[ "$(shav "$SV/million-a")" = cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0 ] \
    && ok "sha256 of one million 'a' (FIPS 180-4)" \
    || bad "sha256 million-a vector wrong" "$(shav "$SV/million-a")"
# every length around the 64-byte block and the 8 KB read buffer, plus odd
# sizes, against the system's sha256sum
for n in 55 56 63 64 65 119 120 127 128 8191 8192 8193 16385 100003; do
    head -c $n /dev/urandom > "$SV/r$n"
done
GOT=$(cd "$SV" && "$SHADRV" r*); WANT=$(cd "$SV" && sha256sum r*)
[ "$GOT" = "$WANT" ] \
    && ok "sha256_file agrees with sha256sum at 14 lengths around block/buffer edges" \
    || bad "sha256_file disagrees with sha256sum" "$GOT
--- sha256sum:
$WANT"

# --- fixtures: kernel-space datastreams, shims, the kbootset mock ---
KR=$WORK/krepo
KLOG=$WORK/kbootset.log; KCHK=$WORK/kcheck.log; KSTAT=$WORK/kstatus.log
mkdir -p "$KR/pkgs/kernel"
cp -r "$WORK/repo/pkgs/." "$KR/pkgs/"
# a fake datastream: a real SVR4 header and a real first cpio archive
# (pkginfo + pkgmap, tests/mkds.py) followed by the shim's directives: it
# installs the FILE lines, records DIR lines as directories, SHARED lines as
# a file two packages own (status- and class-decorated token in the contents
# DB).  apkg reads the header and the pkgmap (pure files).
mkds() {    # mkds <out> <pkginst> <version> <payload-word> [extra pkgmap line]
    {
        printf 'DIR /stand\nDIR /stand/k46\n'
        printf 'FILE /stand/k46/%s %s-%s\n' "$4" "$4" "$3"
        printf 'FILE /stand/k46/%s.kabi kabi-of-%s\n' "$4" "$4"
        printf 'SHARED /stand/k46/README.%s readme\n' "$2"
        [ -n "${5:-}" ] && printf 'PKGMAP %s\n' "$5"
    } | python3 "$TESTS/mkds.py" "$1" "$2" "$3"
}
mkds "$KR/pkgs/kernel/kernel-k46-1.1.0.pkg" KERNK46  1.1.0 unix
mkds "$KR/pkgs/kernel/z3660scsi-k46-1.0.pkg" Z3660SCS 1.0 z3660scsi
mkds "$KR/pkgs/kernel/modbad-1.0.pkg"  MODBAD  1.0 modbad
mkds "$KR/pkgs/kernel/modpin-1.0.pkg"  MODPIN  1.0 modpin
mkds "$KR/pkgs/kernel/modk30-1.0.pkg"  MODK30  1.0 modk30
mkds "$KR/pkgs/kernel/liar-1.0.pkg"    LIARPKG 1.0 liar
mkds "$KR/pkgs/kernel/badsha-1.0.pkg"  BADSHA  1.0 badsha
mkds "$KR/pkgs/kernel/kernel-k46-1.1.1.pkg" KERNK46 1.1.1 unix
mkds "$KR/pkgs/kernel/kernel-k46-2.0.pkg"   KERNK46 2.0   unix
# not pure files: each must be refused before anything installs
mkds "$KR/pkgs/kernel/impure-e-1.0.pkg"   IMPUREE 1.0 impe "1 e none /etc/kmod.conf 0644 root sys 1 1 1"
mkds "$KR/pkgs/kernel/impure-c-1.0.pkg"   IMPUREC 1.0 impc "1 f kcls /stand/k46/impc.x 0644 root sys 1 1 1"
mkds "$KR/pkgs/kernel/impure-s-1.0.pkg"   IMPURES 1.0 imps "1 i postinstall 20 1 1"
mkds "$KR/pkgs/kernel/impure-l-1.0.pkg"   IMPUREL 1.0 impl "1 s none /stand/k46/impl.lnk=/stand/k46/impl"
sha() { sha256sum "$1" | cut -c1-64; }
# The kit's compiler pin as kernel-space packages carry it, gcc-<gcc>-<commit>,
# read from kernel/dlm/toolchain.pin (AMIX_TOOLCHAIN_PIN names another file),
# so a toolchain repin needs no edit here; outside the monorepo, a neutral one.
PIN=$(awk '$1 == "gcc" { g = $2 } $1 == "commit" { c = $2 }
    END { if (g != "" && c != "") print "gcc-" g "-" c }' \
    "${AMIX_TOOLCHAIN_PIN:-$SRC/../../../../kernel/dlm/toolchain.pin}" 2>/dev/null)
PIN=${PIN:-gcc-2.7.2.3-0000000}
kline() {   # kline <name> <version> <role> <line> <kabi> <pin> <file> [extra]
    printf '#kpkg %s %s role=%s line=%s kabi=%s pin=%s size=%s sha256=%s file=%s%s\n' \
        "$1" "$2" "$3" "$4" "$5" "$6" "$(sizeof "$KR/pkgs/$7")" \
        "$(sha "$KR/pkgs/$7")" "$7" "${8:+ $8}"
}
# the loader package (C2-3 v2 §3): boot1, boot2 and ldrinfo, one key=value
# per line; its entry (C2-2 v3 §1.1) has line=any and loader=, no kabi/pin
printf 'DIR /stand\nDIR /stand/loader\nFILE /stand/loader/boot1 b1bytes\nFILE /stand/loader/boot2 b2\nFILE /stand/loader/ldrinfo version=3\n' \
    | python3 "$TESTS/mkds.py" "$KR/pkgs/kernel/loader-3.pkg" LOADER 3
lline() {   # lline <name> <version> <role keys> [extra]
    printf '#kpkg %s %s role=loader %s size=%s sha256=%s file=kernel/loader-3.pkg%s\n' \
        "$1" "$2" "$3" "$(sizeof "$KR/pkgs/kernel/loader-3.pkg")" \
        "$(sha "$KR/pkgs/kernel/loader-3.pkg")" "${4:+ $4}"
}
mkkcat() {  # mkkcat <dest-catalog> <kernel-line> <extra-lines...>
    {
        cat "$WORK/repo/catalog"
        echo "#ext kpkg 1"
        echo "# a comment inside the block is ignored"
        echo "$2"
        kline z3660scsi-k46 1.0 module k46 k46.1.0 $PIN kernel/z3660scsi-k46-1.0.pkg "zz-future-key=1"
        kline modbad 1.0 module k46 k46.1.4 $PIN kernel/modbad-1.0.pkg
        kline modpin 1.0 module k46 k46.1.0 gcc-14.2-x kernel/modpin-1.0.pkg
        kline modk30 1.0 module k30 k30.1.0 $PIN kernel/modk30-1.0.pkg
        kline liar 1.0 module k46 k46.1.0 $PIN kernel/liar-1.0.pkg pkginst=NOTLIAR
        printf '#kpkg badsha 1.0 role=module line=k46 kabi=k46.1.0 pin=%s size=%s sha256=%s file=kernel/badsha-1.0.pkg\n' \
            $PIN "$(sizeof "$KR/pkgs/kernel/badsha-1.0.pkg")" \
            0000000000000000000000000000000000000000000000000000000000000000
        kline future 1.0 module k46 k46.1.0 $PIN kernel/modbad-1.0.pkg "!needs-signature=ed25519"
        echo "#kpkg nosha 1.0 role=kernel line=k46 kabi=k46.1.0 pin=$PIN size=1 file=kernel/x.pkg"
        lline loader 3 "line=any loader=3" "pkginst=LOADER"
        lline loaderkabi 3 "line=any loader=3 kabi=k46.1.0"
        lline loaderk46 3 "line=k46 loader=3"
        lline loadernov 3 "line=any"
        printf '#kpkg kernnopin 1.0 role=kernel line=k46 kabi=k46.1.0 size=%s sha256=%s file=kernel/kernel-k46-1.1.0.pkg\n' \
            "$(sizeof "$KR/pkgs/kernel/kernel-k46-1.1.0.pkg")" "$(sha "$KR/pkgs/kernel/kernel-k46-1.1.0.pkg")"
        for i in e c s l; do
            kline impure-$i 1.0 module k46 k46.1.0 $PIN kernel/impure-$i-1.0.pkg
        done
        echo "#ksig key-2026a catalog.sig"
        echo "#end kpkg"
    } > "$1"
}
KCAT_K110=$(kline kernel-k46 1.1.0 kernel k46 k46.1.0 $PIN kernel/kernel-k46-1.1.0.pkg)
mkkcat "$KR/catalog" "$KCAT_K110"

cat > "$WORK/bin/kpkgadd-shim" <<EOF
#!/bin/sh
# models pkgadd for the kernel-space tests: installs the fake datastream's
# FILE lines under \$APKG_ROOT<-R target> and writes SVR4 contents lines
echo "pkgadd \$*" >> $SHIMLOG
T=; F=; I=
while [ \$# -gt 0 ]; do
    case "\$1" in
    -R) T=\$2; shift 2 ;;
    -d) F=\$2; shift 2 ;;
    -a) shift 2 ;;
    -n) shift ;;
    *)  I=\$1; shift ;;
    esac
done
if [ -f $WORK/kshim.die ] && grep -qx "\$I" $WORK/kshim.die; then
    kill -9 \$PPID; sleep 1; exit 9      # a power cut, as apkg sees it
fi
R=\$APKG_ROOT\$T
C=\$R/var/sadm/install/contents
mkdir -p \$R/var/sadm/install \$R/var/sadm/pkg/\$I
touch \$C
awk -v i="\$I" '{ keep = 1
    for (k = 2; k <= NF; k++) { t = \$k; sub(/^[^A-Za-z0-9]+/, "", t)
        sub(/[\\\\:].*/, "", t); if (t == i) keep = 0 }
    if (keep) print }' \$C > \$C.t && mv \${C:?}.t \${C:?}
# a pkgadd over another package's file is a conflict (why C2-2 v5 §2.1
# removes the other kernel package of a line first)
sed -n 's/^FILE //p' \$F | while read p c; do
    if awk -v p="\$p" '\$1 == p { f = 1 } END { exit !f }' \$C; then
        echo "pkgadd: conflict: \$p belongs to another package" >&2; exit 1
    fi
done || exit 1
printf 'PKG=%s\nVERSION=%s\n' "\$I" "\$(sed -n 's/^VERSION //p' \$F)" \
    > \$R/var/sadm/pkg/\$I/pkginfo
sed -n 's/^DIR //p' \$F | while read d; do
    mkdir -p \$R\$d; echo "\$d d none 0755 root sys \$I" >> \$C; done
sed -n 's/^FILE //p' \$F | while read p c; do
    mkdir -p \$(dirname \$R\$p); echo "\$c" > \$R\$p
    echo "\$p f none 0644 root sys \$(wc -c < \$R\$p) 1 1700000000 \$I" >> \$C; done
# a module's device node (C3-5 v4 §1.2): pkgadd makes it (mknod, or a
# stand-in file when the tests do not run as root) and records it as a
# c line in the contents DB, as heirloom's pkginstall does
sed -n 's/^CDEV //p' \$F | while read p mj mn cl; do
    mkdir -p \$(dirname \$R\$p)
    mknod \$R\$p c \$mj \$mn 2>/dev/null || : > \$R\$p
    echo "\$p c \${cl:-none} \$mj \$mn 0644 root root \$I" >> \$C; done
sed -n 's/^BDEV //p' \$F | while read p mj mn cl; do
    mkdir -p \$(dirname \$R\$p)
    mknod \$R\$p b \$mj \$mn 2>/dev/null || : > \$R\$p
    echo "\$p b \${cl:-none} \$mj \$mn 0600 root root \$I" >> \$C; done
sed -n 's/^SHARED //p' \$F | while read p c; do
    mkdir -p \$(dirname \$R\$p); echo "\$c" > \$R\$p
    printf '%s f none 0644 root sys %s 1 1 OTHERPKG +%s\\\\:kcls\n' \
        "\$p" "\$(wc -c < \$R\$p)" "\$I" >> \$C; done
exit 0
EOF
cat > "$WORK/bin/kpkgrm-shim" <<EOF
#!/bin/sh
echo "pkgrm \$*" >> $SHIMLOG
T=; I=
while [ \$# -gt 0 ]; do
    case "\$1" in -R) T=\$2; shift 2 ;; -a) shift 2 ;; -n) shift ;;
    *) I=\$1; shift ;; esac
done
R=\$APKG_ROOT\$T
C=\$R/var/sadm/install/contents
awk -v i="\$I" '{ keep = 1
    for (k = 2; k <= NF; k++) { t = \$k; sub(/^[^A-Za-z0-9]+/, "", t)
        sub(/[\\\\:].*/, "", t); if (t == i) keep = 0 }
    if (keep) print }' \$C > \$C.t && mv \${C:?}.t \${C:?}
rm -rf \${R:?}/var/sadm/pkg/\${I:?}
exit 0
EOF
# the kbootset mock (C2-4): the mode file says which call answers what.
# The compose check's calls (0.3.19) -- the probe, and a build on a shadow
# root -- go to KCHK with their own modes: kc.has (yes = it has build
# --check) and kc.mode (build=N, check=N, check=hang); status (the pending
# note's default generation) goes to KSTAT.  The trigger's calls stay in
# KLOG as before.
cat > "$WORK/bin/kbootset-mock" <<EOF
#!/bin/sh
case "\$1 \$*" in
--has*)
    echo "kbootset \$*" >> $KCHK
    if [ "\$(cat $WORK/kc.has 2>/dev/null)" = yes ]; then echo build-check; exit 0; fi
    echo "usage: kbootset [options] command" >&2; exit 2 ;;
*/var/apkg/shadow.*)
    echo "kbootset \$*" >> $KCHK
    S=\$2
    ls "\$S/var/apkg/kpkg" > $WORK/kc.records 2>/dev/null
    (cd "\$S" && find . -type f | sort) > $WORK/kc.files
    cp "\$S/etc/vfstab" $WORK/kc.vfstab 2>/dev/null
    k=build; for a; do [ "\$a" = --check ] && k=check; done
    mode=\$(cat $WORK/kc.mode 2>/dev/null)
    case "\$mode" in
    "\$k"=hang) echo \$\$ > $WORK/kc.pid; exec sleep 30 ;;
    "\$k"=*) st=\${mode#*=}
        if [ -f $WORK/kc.line ]; then cat $WORK/kc.line; exit \$st; fi
        case \$st in
        3) echo "kbootset: refused: the boot store is read-only" ;;
        4) echo "kbootset: gate 0 refused: 33 module parameter records, at most 32" ;;
        *) echo "kbootset: \$k failed" ;;
        esac
        exit \$st ;;
    esac
    mkdir -p "\$S/stand/gen/8"; echo built > "\$S/stand/gen/8/build"
    [ -f $WORK/kc.pre ] && cat $WORK/kc.pre
    if [ \$k = check ]; then echo "kbootset: check: generation 8 would commit (4096 bytes, 65536 free)"
    else echo "kbootset: generation 8 built in /stand/gen/8"; fi
    [ -f $WORK/kc.warn ] && cat $WORK/kc.warn
    exit 0 ;;
esac
for cmd; do :; done
if [ "\$cmd" = status ]; then
    echo "kbootset \$*" >> $KSTAT
    echo "control seq 4: default 5, trial 0, next boot 5, last id 7"; exit 0
fi
echo "kbootset \$*" >> $KLOG
mode=\$(cat $WORK/kb.mode 2>/dev/null)
case "\$mode" in
"\$cmd"=*) st=\${mode#*=}
    case \$st in
    3) echo "kbootset: refused: the boot store is read-only" ;;
    4) echo "kbootset: gate 1 refused: /stand/k46/unix differs from its record" ;;
    *) echo "kbootset: \$cmd failed" ;;
    esac
    exit \$st ;;
esac
case "\$cmd" in
build)  echo "kbootset: generation 7 built in /stand/gen/7"
        [ -f $WORK/kbb.warn ] && cat $WORK/kbb.warn ;;
commit) echo "kbootset: step 1 journal" >&2
        echo "kbootset: generation 7 committed; power-cycle to boot it"
        [ -f $WORK/kb.warn ] && cat $WORK/kb.warn ;;
*)      exit 2 ;;
esac
exit 0
EOF
chmod +x "$WORK/bin/kpkgadd-shim" "$WORK/bin/kpkgrm-shim" "$WORK/bin/kbootset-mock"

mkkconf() {  # mkkconf <file> <repo> [extra key=value lines]
    mkconf "$1" "$2" "$WORK/bin/kpkgadd-shim"
    sed -i "s|^pkgrm=.*|pkgrm=$WORK/bin/kpkgrm-shim|" "$1"
    echo "kbootset=$WORK/bin/kbootset-mock" >> "$1"
    [ -n "${3:-}" ] && printf '%s\n' "$3" >> "$1"
    return 0
}
KCONF=$WORK/conf-kspace
mkkconf "$KCONF" "file://$KR"
REC=$ROOT/var/apkg/kpkg
TXN=$ROOT/var/apkg/txn
kreset() { : > "${SHIMLOG:?}"; : > "${KLOG:?}"; : > "${KCHK:?}"; : > "${KSTAT:?}"
    rm -f "${WORK:?}/kb.mode" "${WORK:?}/kshim.die" "${WORK:?}/kc.mode" "${WORK:?}/kc.has" \
        "${WORK:?}/kc.line" "${WORK:?}/kc.pre" "${WORK:?}/kc.warn" "${WORK:?}/kb.warn" "${WORK:?}/kc.vfstab" "${WORK:?}/kbb.warn"; }
kreset

# --- the parser ---
"$APKG" -c "$KCONF" update > "$WORK/kupd.out" 2>&1; rc=$?
OUT=$(cat "$WORK/kupd.out")
[ $rc -eq 0 ] && echo "$OUT" | grep -q "catalog updated: 15 packages, 18 kernel-space" \
    && ok "update counts 15 ordinary + 18 kernel-space entries" \
    || bad "kernel-space catalog not accepted as expected (rc=$rc)" "$OUT"
echo "$OUT" | grep -q "unverified: no signature check" \
    && ok "update says the kernel-space block is unverified (verification hook)" \
    || bad "the verification hook's verdict is not reported" "$OUT"
OUT=$("$APKG" -c "$KCONF" list 2>&1)
echo "$OUT" | grep -q "^kernel-k46 .*kernel .*kernel-space kernel, line k46, kabi k46\." \
    && ok "list shows a kernel-space entry with its role, line and kabi" \
    || bad "kernel-space entry missing from list" "$OUT"
echo "$OUT" | grep "^future " | grep -q "\[refused\]" \
    && ok "list marks an entry with a '!' key as refused" \
    || bad "the '!' entry is not marked refused" "$OUT"
OUT=$("$APKG" -c "$KCONF" info kernel-k46 2>&1)
echo "$OUT" | grep -q "SHA256:      $(sha "$KR/pkgs/kernel/kernel-k46-1.1.0.pkg")" && \
echo "$OUT" | grep -q "Pin:         $PIN" && \
echo "$OUT" | grep -q "Signature:   unverified" && \
echo "$OUT" | grep -q "Pkginst:     kernel-k46 (from the datastream)" \
    && ok "info shows sha256, pin, the unverified hook and the pkginst source" \
    || bad "kernel-space info wrong" "$OUT"
OUT=$("$APKG" -c "$KCONF" info future 2>&1)
echo "$OUT" | grep -q "Refused:     unknown mandatory key !needs-signature" \
    && ok "an unknown '!' key refuses the entry, not the catalog" \
    || bad "'!' key handling wrong" "$OUT"
OUT=$("$APKG" -c "$KCONF" info nosha 2>&1)
echo "$OUT" | grep -q "Refused:     .*missing key sha256=" \
    && ok "an entry without sha256= is refused" \
    || bad "a sha256-less entry was not refused" "$OUT"
OUT=$("$APKG" -c "$KCONF" info z3660scsi-k46 2>&1)
echo "$OUT" | grep -q "Refused" \
    && bad "an unknown plain key refused the entry (must be ignored)" "$OUT" \
    || ok "an unknown plain key is ignored"

# --- #kdesc, a kernel-space entry's description (C2-2 v9 §1.3) ---
KD=$WORK/kdescrepo; mkdir -p "$KD"
mkkconf "$WORK/conf-kdesc" "file://$KD"
{
    cat "$WORK/repo/catalog"
    echo "#ext kpkg 1"
    echo "#kdesc modk30 Read before its entry, so skipped"
    kline modbad 1.0 module k46 k46.1.4 $PIN kernel/modbad-1.0.pkg
    printf '#kdesc modbad  Quuxnet Ethernet driver module, k46 line  \t\n'
    echo "#kdesc modbad A second one, skipped"
    kline modk30 1.0 module k30 k30.1.0 $PIN kernel/modk30-1.0.pkg
    kline modpin 1.0 module k46 k46.1.0 $PIN kernel/modpin-1.0.pkg
    echo "#kdesc modpin"
    echo "#kdesc foo Not a kernel-space entry, skipped"
    echo "#kdesc nosuch No such entry, skipped"
    echo "#end kpkg"
} > "$KD/catalog"
"$APKG" -c "$WORK/conf-kdesc" update > "$WORK/kd.out" 2>&1; rc=$?
[ $rc -eq 0 ] && grep -q "catalog updated: 15 packages, 3 kernel-space" "$WORK/kd.out" \
    && ok "#kdesc lines leave the entry counts as they are" \
    || bad "a catalog with #kdesc lines not read as expected (rc=$rc)" "$(cat "$WORK/kd.out")"
OUT=$("$APKG" -c "$WORK/conf-kdesc" info modbad 2>&1)
echo "$OUT" | grep -q "^Description: Quuxnet Ethernet driver module, k46 line$" && \
echo "$OUT" | grep -q "^Kernel-space: module, line k46$" && \
echo "$OUT" | grep -q "^Kabi:        k46.1.4$" \
    && ok "info shows the #kdesc text, trimmed, beside role, line and kabi" \
    || bad "info does not show the #kdesc text" "$OUT"
OUT=$("$APKG" -c "$WORK/conf-kdesc" info modk30 2>&1)
echo "$OUT" | grep -q "^Description: kernel-space module, line k30, kabi k30.1.0$" \
    && ok "a #kdesc read before its entry is skipped: the made-up text stays" \
    || bad "a #kdesc before its #kpkg line was used" "$OUT"
OUT=$("$APKG" -c "$WORK/conf-kdesc" info modpin 2>&1)
echo "$OUT" | grep -q "^Description: kernel-space module, line k46, kabi k46.1.0$" \
    && ok "a #kdesc without a text is skipped" \
    || bad "an empty #kdesc changed the description" "$OUT"
OUT=$("$APKG" -c "$WORK/conf-kdesc" info foo 2>&1)
echo "$OUT" | grep -q "^Description: Foo base library$" \
    && ok "a #kdesc naming an ordinary entry is skipped" \
    || bad "a #kdesc changed an ordinary entry's description" "$OUT"
OUT=$("$APKG" -c "$WORK/conf-kdesc" list 2>&1)
echo "$OUT" | grep -q "^modbad .*module .*Quuxnet Ethernet driver" && \
echo "$OUT" | grep -q "^modk30 .*module .*kernel-space module, line k30" \
    && ok "list shows the #kdesc text, and the made-up text without one" \
    || bad "list does not show kernel-space descriptions as expected" "$OUT"
OUT=$("$APKG" -c "$WORK/conf-kdesc" search ethernet 2>&1)
[ "$(echo "$OUT" | grep -c .)" = 1 ] && echo "$OUT" | grep -q "^modbad " \
    && ok "search matches the #kdesc text, case-insensitively" \
    || bad "search ethernet did not find exactly the module" "$OUT"
OUT=$("$APKG" -c "$WORK/conf-kdesc" search skipped 2>&1)
[ -z "$OUT" ] \
    && ok "a skipped #kdesc text is not searched" \
    || bad "a skipped #kdesc text was matched" "$OUT"

# structural errors refuse the whole catalog, as an unsafe filename does
KBAD=$WORK/kbadrepo; mkdir -p "$KBAD"
mkkconf "$WORK/conf-kbad" "file://$KBAD"
kbadcat() { cat "$WORK/repo/catalog" > "$KBAD/catalog"; printf "$1" >> "$KBAD/catalog"; }
kbadcat '#ext kpkg 1\n#kpkg k 1 role=kernel\n'
run 3 "an unterminated kernel-space block rejects the catalog (exit 3)" \
    "$APKG" -c "$WORK/conf-kbad" update
kbadcat '#ext kpkg 1\nfoo2|1.0|FOO2|foo-1.0.pkg|00000000000000000000000000000000|1|none|system|x\n#end kpkg\n'
run 3 "an ordinary entry inside the block rejects the catalog (exit 3)" \
    "$APKG" -c "$WORK/conf-kbad" update
kbadcat '#ext kpkg 1\n#kpkg foo 1 role=kernel\n#end kpkg\n'
run 3 "a kernel-space name equal to an ordinary one rejects the catalog" \
    "$APKG" -c "$WORK/conf-kbad" update
kbadcat '#ext kpkg 1\n#end kpkg\n#ext kpkg 1\n#end kpkg\n'
run 3 "a second kernel-space block rejects the catalog" \
    "$APKG" -c "$WORK/conf-kbad" update
kbadcat '#ext kpkg 1\n#kpkg ../evil 1 role=kernel\n#end kpkg\n'
run 3 "a #kpkg name that is no safe record name rejects the catalog" \
    "$APKG" -c "$WORK/conf-kbad" update
kbadcat '#ext kpkg 2\n#kpkg newfmt 1 whatever\n#knew a line of a future format\n#end kpkg\n'
"$APKG" -c "$WORK/conf-kbad" update > "$WORK/kv2.out" 2>&1; rc=$?
[ $rc -eq 0 ] && grep -q "catalog updated: 15 packages$" "$WORK/kv2.out" \
    && ok "a block of another version is skipped whole (forward compatible)" \
    || bad "a kpkg version-2 block was not skipped (rc=$rc)" "$(cat "$WORK/kv2.out")"
# the 2048-byte line bound: a block line of 2047 bytes (with its newline)
# passes, one of 2048 is refused -- the same bound 0.2.x applies to every
# line, so the new reader can never accept what would brick an old one
padline() { python3 -c 'import sys; p = "#kpkg longk 1 role=kernel x="
print(p + "y" * (int(sys.argv[1]) - 1 - len(p)))' "$1"; }
PAD2047=$(padline 2047)
PAD2048=$(padline 2048)
kbadcat "#ext kpkg 1\n$PAD2047\n#end kpkg\n"
[ "$(sed -n '/^#kpkg longk/p' "$KBAD/catalog" | wc -c)" -eq 2047 ] || bad "fixture: 2047-byte line is not 2047 bytes"
run 0 "a 2047-byte block line (newline included) is accepted" \
    "$APKG" -c "$WORK/conf-kbad" update
kbadcat "#ext kpkg 1\n$PAD2048\n#end kpkg\n"
run 3 "a 2048-byte block line is refused (C2-2: every line under 2048 B)" \
    "$APKG" -c "$WORK/conf-kbad" update

# --- the OLD client skips the block unharmed (built from 0.2.3's source) ---
# cc02d52 predates the move into amix (its paths are at the root), so it is
# archived from the git toplevel: a pathspec given from userland/pkgtools
# would be read relative to it and match nothing.
OLDC=cc02d52                       # amix-packagemanager: APKG 0.2.3 source
OLDDIR=$WORK/old-apkg
GITTOP=$(git -C "$SRC" rev-parse --show-toplevel 2>/dev/null)
if [ -n "$GITTOP" ] && \
   git -C "$GITTOP" cat-file -e "$OLDC:src/apkg/catalog.c" 2>/dev/null; then
    rm -rf "${OLDDIR:?}"; mkdir -p "${OLDDIR:?}"
    git -C "$GITTOP" archive "$OLDC" src/apkg | tar -x -C "$OLDDIR"
    make -C "$OLDDIR/src/apkg" host >/dev/null 2>&1
    OLDAPKG=$OLDDIR/src/apkg/apkg
    [ "$("$OLDAPKG" version 2>&1)" = "apkg 0.2.3" ] \
        && ok "the 0.2.3 client builds from $OLDC" \
        || bad "could not build the 0.2.3 client from $OLDC"
    "$OLDAPKG" -c "$CONF" update >/dev/null 2>&1
    "$OLDAPKG" -c "$CONF" list > "$WORK/old.list.plain" 2>/dev/null
    OUT=$("$OLDAPKG" -c "$KCONF" update 2>&1); rc=$?
    [ $rc -eq 0 ] && echo "$OUT" | grep -q "^catalog updated: 15 packages$" \
        && ok "0.2.3 accepts the kernel-space catalog and counts 15 packages" \
        || bad "0.2.3 choked on the kernel-space block (rc=$rc)" "$OUT"
    "$OLDAPKG" -c "$KCONF" list > "$WORK/old.list.k" 2>/dev/null
    cmp -s "$WORK/old.list.plain" "$WORK/old.list.k" \
        && ok "0.2.3's list is byte-identical with and without the block" \
        || bad "the block changed 0.2.3's view" \
               "$(diff "$WORK/old.list.plain" "$WORK/old.list.k")"
    run 5 "0.2.3 never sees kernel space (kernel-k46 is not in its catalog)" \
        "$OLDAPKG" -c "$KCONF" -n install kernel-k46
    run 0 "0.2.3 still installs through a block-carrying catalog" \
        "$OLDAPKG" -c "$KCONF" -n install baz
    kbadcat "#ext kpkg 1\n$PAD2047\n#end kpkg\n"
    run 0 "0.2.3 takes the 2047-byte block line" "$OLDAPKG" -c "$WORK/conf-kbad" update
    kbadcat "#ext kpkg 1\n$PAD2048\n#end kpkg\n"
    run 3 "0.2.3 refuses a 2048-byte line: the bound the contract keeps" \
        "$OLDAPKG" -c "$WORK/conf-kbad" update
    "$APKG" -c "$KCONF" update >/dev/null 2>&1
else
    echo "SKIP: the 0.2.3 client (commit $OLDC) - no git history here"
    "$APKG" -c "$KCONF" update >/dev/null 2>&1
fi

# --- install a kernel: SHA-256 verify, pkgadd, the record, the trigger ---
kreset
"$APKG" -c "$KCONF" install kernel-k46 > "$WORK/kinst.out" 2>&1; rc=$?
OUT=$(cat "$WORK/kinst.out")
[ $rc -eq 0 ] && ok "install kernel-k46 (rc 0)" || bad "kernel install failed (rc=$rc)" "$OUT"
echo "$OUT" | grep -q "kernel space: 1 package in this transaction; a generation build (kbootset) follows, and its last line says whether a power cycle is needed" \
    && ok "the transaction announces kernel space before it starts" \
    || bad "no kernel-space announcement" "$OUT"
grep -q "^pkgadd -n -S -a $ROOT/var/apkg/admin -d $KR/pkgs/kernel/kernel-k46-1.1.0.pkg KERNK46$" "$SHIMLOG" \
    && ok "pkgadd got the verified medium file and the pkginst from the datastream header" \
    || bad "kernel pkgadd argv wrong" "$(cat "$SHIMLOG")"
KREC=$REC/kernel-k46
U=$ROOT/stand/k46/unix
K=$ROOT/stand/k46/unix.kabi
S=$ROOT/stand/k46/README.KERNK46
cat > "$WORK/krec.want" <<EOF
name kernel-k46
version 1.1.0
role kernel
line k46
kabi k46.1.0
pin $PIN
sha256 $(sha "$KR/pkgs/kernel/kernel-k46-1.1.0.pkg")
source $KR
installed X
verified no
file /stand/k46/unix $(sizeof "$U") $(sha "$U")
file /stand/k46/unix.kabi $(sizeof "$K") $(sha "$K")
file /stand/k46/README.KERNK46 $(sizeof "$S") $(sha "$S")
EOF
sed 's/^installed [0-9][0-9]*$/installed X/' "$KREC" > "$WORK/krec.got" 2>/dev/null
cmp -s "$WORK/krec.want" "$WORK/krec.got" \
    && ok "the record is exactly C2-2 §2: fields in order, verified no, one file line per object" \
    || bad "the install record differs from C2-2 §2" "$(diff "$WORK/krec.want" "$WORK/krec.got" 2>&1)"
grep -q "^installed [0-9][0-9]*$" "$KREC" \
    && ok "the record's installed field is seconds since 1970" \
    || bad "installed field malformed" "$(cat "$KREC")"
grep -q " d " "$KREC" && bad "a directory reached the record" || \
    ok "directories are not recorded (plain files only; the shared one is)"
printf 'kbootset --journal /var/kbootset/journal build\nkbootset --journal /var/kbootset/journal commit\n' > "$WORK/kb.want"
cmp -s "$WORK/kb.want" "$KLOG" \
    && ok "kbootset ran as two calls: build, then commit (C2-4 §5)" \
    || bad "kbootset calls wrong" "$(cat "$KLOG")"
echo "$OUT" | grep -q "^apkg: generation 7 committed; power-cycle to boot it$" \
    && ok "on status 0 apkg repeats kbootset's last line" \
    || bad "the commit line was not repeated" "$OUT"
[ ! -f "$TXN" ] && ok "the journal is gone after a finished transaction" \
    || bad "journal left behind" "$(cat "$TXN")"
OUT=$("$APKG" -c "$KCONF" list installed 2>&1)
echo "$OUT" | grep -q "^kernel-k46 .*\[installed 1.1.0\]" \
    && ok "an installed kernel-space package is known by its record" \
    || bad "list installed does not show the kernel" "$OUT"
kreset
OUT=$("$APKG" -c "$KCONF" install kernel-k46 2>&1); rc=$?
[ $rc -eq 0 ] && echo "$OUT" | grep -q "already installed" && [ ! -s "$KLOG" ] \
    && ok "an installed kernel is skipped and nothing is triggered" \
    || bad "re-install of an installed kernel misbehaved (rc=$rc)" "$OUT"

# --- pre-flight: kabi family/major/minor, compiler pin, line ---
kreset
run 0 "a module whose kabi and pin match the installed kernel installs" \
    "$APKG" -c "$KCONF" install z3660scsi-k46
grep -q "^role module$" "$REC/z3660scsi-k46" 2>/dev/null \
    && ok "the module's record is written" || bad "no module record"
[ "$(grep -c . "$KLOG")" -eq 2 ] && ok "the module install triggered build + commit" \
    || bad "module install trigger wrong" "$(cat "$KLOG")"
kreset
run 5 "a module needing a newer kabi minor is refused (exit 5)" \
    "$APKG" -c "$KCONF" install modbad
OUT2=$OUT
run 5 "a module built with another compiler pin is refused (exit 5)" \
    "$APKG" -c "$KCONF" install modpin
echo "$OUT" | grep -q "compiler pin gcc-14.2-x differs" \
    && ok "the pin refusal names both pins" || bad "pin refusal message" "$OUT"
run 5 "a module of a line with no kernel is refused (exit 5)" \
    "$APKG" -c "$KCONF" install modk30
[ ! -s "$SHIMLOG" ] && [ ! -s "$KLOG" ] && [ ! -f "$TXN" ] \
    && ok "a pre-flight refusal stages, installs and journals nothing" \
    || bad "pre-flight refusal touched something" "$(cat "$SHIMLOG" "$KLOG")"
echo "$OUT2" | grep -q "needs a newer kernel" && ok "the minor refusal says why" \
    || bad "minor refusal message" "$OUT2"
run 3 "a refused catalog entry cannot be installed (exit 3)" \
    "$APKG" -c "$KCONF" install future
run 3 "a datastream whose sha256 differs from the catalog is refused (exit 3)" \
    "$APKG" -c "$KCONF" install badsha
run 3 "a datastream whose header contradicts pkginst= is refused (exit 3)" \
    "$APKG" -c "$KCONF" install liar
for i in e c s l; do
    case $i in
    e) why="an object of type e at /etc/kmod.conf" ;;
    c) why="an object in class kcls" ;;
    s) why="it carries an install script: postinstall" ;;
    l) why="an object of type s at /stand/k46/impl.lnk=/stand/k46/impl" ;;
    esac
    run 3 "a kernel-space datastream with $why is refused (exit 3)" \
        "$APKG" -c "$KCONF" install impure-$i
    echo "$OUT" | grep -qF "impure-$i: not a pure-file kernel-space package: $why" \
        && ok "the pure-files refusal says why ($why)" \
        || bad "pure-files refusal message for impure-$i" "$OUT"
done
[ ! -s "$SHIMLOG" ] && [ ! -f "$TXN" ] && ok "no pkgadd ran and nothing was journaled for any refused package" \
    || bad "pkgadd ran for a refused package" "$(cat "$SHIMLOG")"

# a new kernel whose kabi major moves strands the installed module: refused
KR2=$WORK/krepo2; mkdir -p "$KR2"; ln -sfn "$KR/pkgs" "$KR2/pkgs"
mkkcat "$KR2/catalog" "$(kline kernel-k46 2.0 kernel k46 k46.2.0 $PIN kernel/kernel-k46-2.0.pkg)"
mkkconf "$WORK/conf-k2" "file://$KR2"
"$APKG" -c "$WORK/conf-k2" update >/dev/null 2>&1
kreset
run 5 "upgrading the kernel to kabi k46.2.0 under a k46.1.0 module is refused" \
    "$APKG" -c "$WORK/conf-k2" upgrade kernel-k46
echo "$OUT" | grep -q "the installed module z3660scsi-k46 must be upgraded or removed with the kernel kernel-k46" \
    && ok "the refusal names the module that would be stranded" \
    || bad "stranded-module message" "$OUT"

# --- upgrade (same kabi): instance=overwrite, the record follows ---
mkkcat "$KR2/catalog" "$(kline kernel-k46 1.1.1 kernel k46 k46.1.0 $PIN kernel/kernel-k46-1.1.1.pkg)"
"$APKG" -c "$WORK/conf-k2" update >/dev/null 2>&1
kreset
run 0 "upgrade kernel-k46 1.1.0 -> 1.1.1" "$APKG" -c "$WORK/conf-k2" upgrade kernel-k46
grep -q "^pkgadd -n -S -a $ROOT/var/apkg/admin.overwrite -d $KR2/pkgs/kernel/kernel-k46-1.1.1.pkg KERNK46$" "$SHIMLOG" \
    && ok "the kernel upgrade is one pkgadd with instance=overwrite" \
    || bad "kernel upgrade argv" "$(cat "$SHIMLOG")"
grep -q "^version 1.1.1$" "$KREC" && grep -q "^file /stand/k46/unix $(sizeof "$U") $(sha "$U")$" "$KREC" \
    && ok "the record carries the new version and the new file's sha256" \
    || bad "record not updated by the upgrade" "$(cat "$KREC")"
[ "$(grep -c . "$KLOG")" -eq 2 ] && ok "the upgrade triggered build + commit" \
    || bad "upgrade trigger" "$(cat "$KLOG")"
"$APKG" -c "$KCONF" update >/dev/null 2>&1

# --- the five kbootset statuses, mapped (C2-4 §1) ---
kreset; echo build=4 > "$WORK/kb.mode"
run 7 "a gate refusal at build exits 7" "$APKG" -c "$KCONF" -f install z3660scsi-k46
echo "$OUT" | grep -q "refused at a gate (status 4): gate 1 refused: /stand/k46/unix differs" && \
echo "$OUT" | grep -q "the committed generation is unchanged" \
    && ok "status 4: the kbootset line is passed on, 'the committed generation is unchanged'" \
    || bad "status 4 message" "$OUT"
[ "$(cat "$KLOG")" = "kbootset --journal /var/kbootset/journal build" ] \
    && ok "after a refused build, commit is not called" || bad "commit ran after a refused build" "$(cat "$KLOG")"
[ ! -f "$TXN" ] && ok "a refusal is an answer: no journal is kept" || bad "journal kept after a refusal"
kreset; echo build=3 > "$WORK/kb.mode"
run 7 "a rule refusal (status 3) exits 7" "$APKG" -c "$KCONF" -f install z3660scsi-k46
echo "$OUT" | grep -q "refused by a rule (status 3): refused: the boot store is read-only" \
    && ok "status 3 passes the kbootset line on" || bad "status 3 message" "$OUT"
kreset; echo build=2 > "$WORK/kb.mode"
run 6 "status 2 (usage) exits 6" "$APKG" -c "$KCONF" -f install z3660scsi-k46
echo "$OUT" | grep -q "a kbootset this apkg can drive" && ok "status 2 asks whether kbootset speaks C2-4" \
    || bad "status 2 message" "$OUT"
"$APKG" -c "$KCONF" -f recover >/dev/null 2>&1
kreset; echo build=1 > "$WORK/kb.mode"
run 6 "status 1 at build exits 6" "$APKG" -c "$KCONF" -f install z3660scsi-k46
grep -q "^state installed$" "$TXN" 2>/dev/null \
    && ok "after status 1 the journal is kept (state installed: the trigger is owed)" \
    || bad "no journal after status 1" "$(cat "$TXN" 2>&1)"
run 1 "a pending journal blocks the next transaction" "$APKG" -c "$KCONF" install foo
echo "$OUT" | grep -q "run 'apkg recover'" && ok "the block says to run apkg recover" \
    || bad "pending-journal message" "$OUT"
kreset
run 0 "apkg recover re-runs the trigger and finishes" "$APKG" -c "$KCONF" recover
[ "$(grep -c . "$KLOG")" -eq 2 ] && [ ! -f "$TXN" ] && ! grep -q pkgadd "$SHIMLOG" \
    && ok "recover ran build + commit only (nothing re-installed) and cleared the journal" \
    || bad "recover of a pending trigger" "$(cat "$KLOG" "$SHIMLOG")"
kreset; echo commit=1 > "$WORK/kb.mode"
run 6 "build succeeds, commit fails: exit 6" "$APKG" -c "$KCONF" -f install z3660scsi-k46
echo "$OUT" | grep -q "built but not committed: the next boot is unchanged" \
    && ok "a failure between build and commit is reported, next generation uncommitted" \
    || bad "build-ok/commit-fail message" "$OUT"
grep -q "^state built$" "$TXN" 2>/dev/null && ok "the journal says the build was done" \
    || bad "journal state after build" "$(cat "$TXN" 2>&1)"
kreset
run 0 "recover after a failed commit builds and commits again" "$APKG" -c "$KCONF" recover
[ ! -f "$TXN" ] && ok "journal cleared by recover" || bad "journal left"

# --- the compose check (0.3.19): kbootset composes the set in a shadow
# root before the first pkgadd; a refusal there installs nothing ---
PEND=$ROOT/var/apkg/kspace.pending
noshadow() { ! ls -d "$ROOT"/var/apkg/shadow.* >/dev/null 2>&1; }
manifest() { ( cd "$ROOT" && find . -path ./var/apkg/cache -prune -o -type f -print \
    | LC_ALL=C sort | xargs sha256sum ); }
mkdir -p "$ROOT/etc/conf/modreg.d" "$ROOT/etc/conf/modreg.local.d"
echo "param n=1" > "$ROOT/etc/conf/modreg.d/z3660scsi"
echo "param n=2" > "$ROOT/etc/conf/modreg.local.d/z3660scsi"
kreset; echo build=4 > "$WORK/kc.mode"
manifest > "$WORK/man.before"
run 7 "the compose check refuses the set: exit 7" "$APKG" -c "$KCONF" -f install z3660scsi-k46
echo "$OUT" | grep -qx "kbootset: gate 0 refused: 33 module parameter records, at most 32" && \
echo "$OUT" | grep -q "the compose check refused this set (kbootset build, status 4): nothing was installed" \
    && ok "... with kbootset's own line, and 'nothing was installed'" || bad "compose refusal message" "$OUT"
[ ! -s "$SHIMLOG" ] && [ ! -s "$KLOG" ] && [ ! -f "$TXN" ] && [ ! -f "$PEND" ] \
    && ok "... no pkgadd, no trigger, no journal, no pending note" \
    || bad "a refused compose check ran something" "$(cat "$SHIMLOG" "$KLOG"; ls "$ROOT/var/apkg")"
manifest > "$WORK/man.after"
cmp -s "$WORK/man.before" "$WORK/man.after" && ok "... the installed tree is byte-identical (a manifest before and after)" \
    || bad "the tree changed under a refused check" "$(diff "$WORK/man.before" "$WORK/man.after")"
noshadow && ok "... and the shadow root is gone" || bad "shadow left" "$(ls -d "$ROOT"/var/apkg/shadow.*)"
sed -n 1p "$KCHK" | grep -qx "kbootset --has build-check" && \
sed -n 2p "$KCHK" | grep -qx "kbootset -R $ROOT/var/apkg/shadow\.[0-9]* --journal $ROOT/var/apkg/shadow\.[0-9]*/var/kbootset/journal build" \
    && ok "the probe first, then a plain build on the shadow (no build-check)" || bad "check calls" "$(cat "$KCHK")"
grep -qx "./stand/k46/z3660scsi" "$WORK/kc.files" && grep -qx "./stand/k46/z3660scsi.kabi" "$WORK/kc.files" && \
grep -qx "./etc/conf/modreg.d/z3660scsi" "$WORK/kc.files" && grep -qx "./etc/conf/modreg.local.d/z3660scsi" "$WORK/kc.files" && \
grep -qx "./var/apkg/kpkg/z3660scsi-k46" "$WORK/kc.files" \
    && ok "the shadow held the payload, its record and both parameter directories" \
    || bad "shadow content" "$(cat "$WORK/kc.files")"
kreset; echo yes > "$WORK/kc.has"; echo check=3 > "$WORK/kc.mode"
run 7 "a kbootset with build --check: the check is asked for, and refuses" "$APKG" -c "$KCONF" -f install z3660scsi-k46
grep -q "^kbootset -R .*/shadow\.[0-9]* --journal .* build --check$" "$KCHK" && \
echo "$OUT" | grep -q "(kbootset build --check, status 3): nothing was installed" && [ ! -s "$SHIMLOG" ] \
    && ok "... 'build --check' on the shadow, status 3 refused, nothing installed" || bad "build --check" "$(cat "$KCHK"; echo "$OUT")"
kreset; echo yes > "$WORK/kc.has"
run 0 "the check passes: the set installs as before" "$APKG" -c "$KCONF" -f install z3660scsi-k46
grep -q "build --check$" "$KCHK" && grep -q '^pkgadd' "$SHIMLOG" && [ "$(grep -c . "$KLOG")" -eq 2 ] && noshadow \
    && ok "... check, pkgadd, then the trigger's build and commit; no shadow left" \
    || bad "passing check" "$(cat "$KCHK" "$SHIMLOG" "$KLOG")"
kreset
run 0 "-v with a kbootset that has no build --check" "$APKG" -v -c "$KCONF" -f install z3660scsi-k46
! echo "$OUT" | grep -q "usage: kbootset" && echo "$OUT" | grep -q "^apkg: compose check: .* build$" && \
echo "$OUT" | grep -q "^apkg: compose check: status 0 in [0-9]* s; the shadow held [0-9]* bytes of its own and [0-9]* files linked" \
    && ok "... the probe's usage text is not shown; -v names the call, its time and the shadow's size" \
    || bad "-v compose lines" "$OUT"
kreset; echo build=1 > "$WORK/kc.mode"
run 0 "the check cannot run (status 1): one line, and the transaction goes on" "$APKG" -c "$KCONF" -f install z3660scsi-k46
echo "$OUT" | grep -q "the compose check could not run (kbootset status 1: build failed); the transaction goes on without it" && \
grep -q '^pkgadd' "$SHIMLOG" && [ "$(grep -c . "$KLOG")" -eq 2 ] \
    && ok "... said in one line, then pkgadd and the trigger" || bad "check status 1" "$OUT"
# a shadow whose apkg is gone (SIGKILL, a power cut) goes with the next check
mkdir -p "$ROOT/var/apkg/shadow.4000000/stand/k46"; echo x > "$ROOT/var/apkg/shadow.4000000/stand/k46/unix"
kreset
run 0 "a stale shadow of a dead apkg" "$APKG" -c "$KCONF" -f install z3660scsi-k46
noshadow && ok "... is removed by the next check" || bad "stale shadow kept" "$(ls -d "$ROOT"/var/apkg/shadow.*)"
# a signal during the check: the kbootset child is stopped, the shadow removed
kreset; echo build=hang > "$WORK/kc.mode"; rm -f "$WORK/kc.pid"
"$APKG" -c "$KCONF" -f install z3660scsi-k46 > "$WORK/sig.out" 2>&1 &
AP=$!
n=0; while [ ! -s "$WORK/kc.pid" ] && [ $n -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
kill -TERM $AP 2>/dev/null; wait $AP; rc=$?
KP=$(cat "$WORK/kc.pid" 2>/dev/null)
[ $rc -eq 143 ] && noshadow && [ ! -s "$SHIMLOG" ] && [ ! -f "$TXN" ] && \
{ [ -z "$KP" ] || ! kill -0 "$KP" 2>/dev/null; } \
    && ok "SIGTERM during the check: apkg dies by it, the shadow is gone, kbootset stopped, nothing installed" \
    || bad "signal during the check (rc=$rc, kbootset $KP)" "$(cat "$WORK/sig.out"; ls -d "$ROOT"/var/apkg/shadow.* 2>&1)"
rm -f "$WORK/kc.mode"

# --- the pending note: refused after the install (gate 5 at commit, say) ---
kreset; echo commit=4 > "$WORK/kb.mode"
run 7 "the trigger's commit refused after the install: exit 7" st pend "$APKG" -c "$KCONF" -f install z3660scsi-k46
[ -f "$PEND" ] && grep -q "^gate gate 1 refused: /stand/k46/unix differs from its record$" "$PEND" && \
grep -q "^pkg z3660scsi-k46 1.0$" "$PEND" \
    && ok "... the pending note records kbootset's line and the set" || bad "pending note" "$(cat "$PEND" 2>&1)"
if [ -f "$WORK/pend.st" ]; then
    synced pend "$PEND" && ok "... the note is fsynced, renamed into place, its directory fsynced" \
        || bad "pending note not synced" "$(grep 'pending' "$WORK/pend.st")"
else
    echo "SKIP: the pending note's fsync (no strace)"
fi
echo "$OUT" | grep -q "kernel space: a package is installed that no boot generation holds" && \
echo "$OUT" | grep -q "the set: z3660scsi-k46 1.0" && \
echo "$OUT" | grep -q "kbootset refused it: gate 1 refused: /stand/k46/unix differs from its record" && \
echo "$OUT" | grep -q "the generation committed before still boots: generation 5" && \
echo "$OUT" | grep -q "next: remove or replace what kbootset's line names" \
    && ok "... and says it in plain words: the set, the line, generation 5 still boots, the next step" \
    || bad "pending note words" "$OUT"
grep -q " status$" "$KSTAT" && ok "... the default generation read from 'kbootset status'" || bad "status call" "$(cat "$KSTAT")"
: > "$KSTAT"
run 0 "every command shows the note: apkg list" "$APKG" -c "$KCONF" list
echo "$OUT" | grep -q "no boot generation holds" && echo "$OUT" | grep -q "still boots: generation 5" && [ ! -s "$KSTAT" ] \
    && ok "... it does, from the note alone (no kbootset status run again)" || bad "note not shown by list" "$OUT $(cat "$KSTAT")"
kreset; echo commit=4 > "$WORK/kb.mode"
run 7 "apkg recover with the note, refused again" "$APKG" -c "$KCONF" recover
[ -f "$PEND" ] && grep -q "^pkg z3660scsi-k46 1.0$" "$PEND" && [ ! -s "$SHIMLOG" ] \
    && ok "... the note stays, with its set; nothing installed again" || bad "recover refused" "$(cat "$PEND" 2>&1)"
kreset
run 0 "apkg recover composes the installed set again" "$APKG" -c "$KCONF" recover
[ ! -f "$PEND" ] && [ "$(cat "$KLOG")" = "kbootset --journal /var/kbootset/journal build
kbootset --journal /var/kbootset/journal commit" ] && echo "$OUT" | grep -q "the pending kernel-space note is cleared" \
    && ok "... build and commit, and the note is cleared" || bad "recover with the note" "$OUT $(cat "$KLOG")"
run 0 "after that, apkg list says nothing of it" "$APKG" -c "$KCONF" list
echo "$OUT" | grep -q "no boot generation holds" && bad "note still shown" "$OUT" || ok "... the note is gone"
rm -rf "${ROOT:?}/etc/conf/modreg.d" "${ROOT:?}/etc/conf/modreg.local.d"

# kbootset not there (today's boxes) / bootset=manual / -n / -R / --journal
mkkconf "$WORK/conf-nokb" "file://$KR"
sed -i "s|^kbootset=.*|kbootset=$WORK/no/such/kbootset|" "$WORK/conf-nokb"
kreset
run 6 "kbootset missing: the packages install, exit 6" \
    "$APKG" -c "$WORK/conf-nokb" -f install z3660scsi-k46
echo "$OUT" | grep -q "kbootset not found at $WORK/no/such/kbootset" \
    && ok "a missing kbootset is named" || bad "missing-kbootset message" "$OUT"
run 0 "apkg -f recover discards the journal" "$APKG" -c "$KCONF" -f recover
[ ! -f "$TXN" ] && echo "$OUT" | grep -q "discarding the journal" \
    && ok "-f recover reports the transaction and discards it" || bad "-f recover" "$OUT"
kreset
mkdir -p "$ROOT/etc/default"; echo "bootset=manual" > "$ROOT/etc/default/bootset"
run 0 "bootset=manual: install succeeds without running kbootset" \
    "$APKG" -c "$KCONF" -f install z3660scsi-k46
[ ! -s "$KLOG" ] && echo "$OUT" | grep -q "bootset=manual; compose the next generation with: $WORK/bin/kbootset-mock --journal /var/kbootset/journal build" \
    && ok "bootset=manual prints the commands instead" || bad "manual mode" "$OUT $(cat "$KLOG")"
rm -f "${ROOT:?}/etc/default/bootset"
kreset
run 0 "-n on a kernel-space install" "$APKG" -c "$KCONF" -n -f install z3660scsi-k46
[ ! -s "$KLOG" ] && [ ! -s "$SHIMLOG" ] && [ ! -f "$TXN" ] && \
echo "$OUT" | grep -q "would write the record $REC/z3660scsi-k46" && \
echo "$OUT" | grep -q "would run: $WORK/bin/kbootset-mock --journal /var/kbootset/journal commit" \
    && ok "-n prints the pkgadd, the record and both kbootset calls, runs nothing" \
    || bad "-n kernel-space plan" "$OUT"
KT=$WORK/ktgt
kreset
run 0 "-R <target>: kernel-space install into a target" \
    "$APKG" -c "$KCONF" -R "$KT" install kernel-k46
printf 'kbootset -R %s --journal %s/var/kbootset/journal build\nkbootset -R %s --journal %s/var/kbootset/journal commit\n' \
    "$KT" "$KT" "$KT" "$KT" > "$WORK/kb.want"
cmp -s "$WORK/kb.want" "$KLOG" && ok "kbootset is told -R <target> and the target's journal" \
    || bad "-R kbootset argv" "$(cat "$KLOG")"
[ -f "$ROOT$KT/var/apkg/kpkg/kernel-k46" ] && grep -q "^file /stand/k46/unix " "$ROOT$KT/var/apkg/kpkg/kernel-k46" \
    && ok "the target's record lives under the target, paths as the target sees them" \
    || bad "target record" "$(ls -R "$ROOT$KT/var/apkg" 2>&1)"
mkkconf "$WORK/conf-kj" "file://$KR" "kbootset_journal=/var/tmp/kbj"
kreset
run 0 "kbootset_journal= is honoured" "$APKG" -c "$WORK/conf-kj" -f install z3660scsi-k46
grep -q "^kbootset --journal /var/tmp/kbj build$" "$KLOG" \
    && ok "--journal carries the configured path" || bad "--journal" "$(cat "$KLOG")"

# --- an interrupted transaction (power cut during the 2nd pkgadd) ---
"$APKG" -c "$KCONF" remove z3660scsi-k46 >/dev/null 2>&1
"$APKG" -c "$KCONF" remove kernel-k46 >/dev/null 2>&1
kreset; echo Z3660SCS > "$WORK/kshim.die"
"$APKG" -c "$KCONF" install kernel-k46 z3660scsi-k46 > "$WORK/kcut.out" 2>&1; rc=$?
[ $rc -eq 137 ] && ok "apkg was killed mid-transaction (the cut)" \
    || bad "the cut did not happen (rc=$rc)" "$(cat "$WORK/kcut.out")"
grep -q "^pkg 1 0 1 .* kernel-k46 " "$TXN" 2>/dev/null && grep -q "^pkg 0 0 1 .* z3660scsi-k46 " "$TXN" \
    && ok "the journal has the kernel done and the module pending" \
    || bad "journal after the cut" "$(cat "$TXN" 2>&1)"
[ -f "$REC/kernel-k46" ] && [ ! -f "$REC/z3660scsi-k46" ] && [ ! -s "$KLOG" ] \
    && ok "after the cut: kernel recorded, module not, kbootset never ran" \
    || bad "state after the cut" "$(ls "$REC"; cat "$KLOG")"
kreset
run 0 "apkg recover finishes the interrupted transaction" "$APKG" -c "$KCONF" recover
grep -q "^pkgadd -n -S -a $ROOT/var/apkg/admin.overwrite -d $KR/pkgs/kernel/z3660scsi-k46-1.0.pkg Z3660SCS$" "$SHIMLOG" && \
! grep -q KERNK46 "$SHIMLOG" \
    && ok "recover re-adds only the pending package, with instance=overwrite" \
    || bad "recover pkgadd" "$(cat "$SHIMLOG")"
[ -f "$REC/z3660scsi-k46" ] && [ "$(grep -c . "$KLOG")" -eq 2 ] && [ ! -f "$TXN" ] \
    && ok "recover wrote the record, ran the trigger once and cleared the journal" \
    || bad "recover end state" "$(cat "$KLOG"; cat "$TXN" 2>&1)"
echo "$OUT" | grep -q "1 of 2 packages done" && ok "recover reports what it found" \
    || bad "recover report" "$OUT"
run 0 "recover with no journal is a no-op" "$APKG" -c "$KCONF" recover
echo "$OUT" | grep -q "no unfinished transaction" && ok "and says so" || bad "no-journal message" "$OUT"

# --- a pkgadd failure inside a kernel-space transaction keeps the journal ---
"$APKG" -c "$KCONF" remove z3660scsi-k46 >/dev/null 2>&1
mkkconf "$WORK/conf-kfail" "file://$KR"
sed -i "s|^pkgadd=.*|pkgadd=$WORK/bin/pkgadd-fail|" "$WORK/conf-kfail"
kreset
run 4 "a failed kernel-space pkgadd exits 4" "$APKG" -c "$WORK/conf-kfail" install z3660scsi-k46
[ -f "$TXN" ] && [ ! -s "$KLOG" ] && echo "$OUT" | grep -q "the boot store is untouched" \
    && ok "the journal is kept, the trigger never ran, the store is untouched" \
    || bad "kernel-space pkgadd failure" "$OUT"
"$APKG" -c "$KCONF" -f recover >/dev/null 2>&1

# --- remove: pkgrm of the pkginst owning the recorded files, record, trigger ---
"$APKG" -c "$KCONF" install z3660scsi-k46 >/dev/null 2>&1
kreset
run 0 "remove a kernel-space package" "$APKG" -c "$KCONF" remove z3660scsi-k46
grep -q "^pkgrm -n -E -a $ROOT/var/apkg/admin Z3660SCS$" "$SHIMLOG" && [ ! -f "$REC/z3660scsi-k46" ] \
    && ok "remove runs pkgrm on the owning pkginst and deletes the record" \
    || bad "kernel-space remove" "$(cat "$SHIMLOG"; ls "$REC")"
[ "$(grep -c . "$KLOG")" -eq 2 ] && ok "the remove triggered build + commit" \
    || bad "remove trigger" "$(cat "$KLOG")"

# --- the loader role (C2-2 v3 §1.1, C2-3 v2 §3) ---
OUT=$("$APKG" -c "$KCONF" info loader 2>&1)
echo "$OUT" | grep -q "^Kernel-space: loader, line any$" && echo "$OUT" | grep -q "^Loader:      3$" && \
! echo "$OUT" | grep -q "^Kabi:\|^Pin:\|^Refused" \
    && ok "a loader entry: line any, loader 3, no kabi or pin, not refused" \
    || bad "loader entry info" "$OUT"
OUT=$("$APKG" -c "$KCONF" info loaderkabi 2>&1)
echo "$OUT" | grep -q "^Refused:     a loader entry may not carry kabi=$" \
    && ok "a loader entry carrying kabi= is refused (C2-2 v3)" || bad "loader+kabi" "$OUT"
OUT=$("$APKG" -c "$KCONF" info loaderk46 2>&1)
echo "$OUT" | grep -q "^Refused:     a loader needs line=any, not k46$" \
    && ok "a loader entry with line=k46 is refused" || bad "loader line" "$OUT"
OUT=$("$APKG" -c "$KCONF" info loadernov 2>&1)
echo "$OUT" | grep -q "^Refused:     missing key loader=$" \
    && ok "a loader entry without loader= is refused" || bad "loader without loader=" "$OUT"
OUT=$("$APKG" -c "$KCONF" info kernnopin 2>&1)
echo "$OUT" | grep -q "^Refused:     missing key pin=$" \
    && ok "a kernel entry missing pin= is refused (C2-2 v3)" || bad "kernel without pin" "$OUT"
run 3 "a refused loader entry cannot be installed (exit 3)" "$APKG" -c "$KCONF" install loaderkabi
kreset
run 0 "install the loader package" "$APKG" -c "$KCONF" install loader
LB=$ROOT/stand/loader
cat > "$WORK/lrec.want" <<EOF
name loader
version 3
role loader
line any
loader 3
sha256 $(sha "$KR/pkgs/kernel/loader-3.pkg")
source $KR
installed X
verified no
file /stand/loader/boot1 $(sizeof "$LB/boot1") $(sha "$LB/boot1")
file /stand/loader/boot2 $(sizeof "$LB/boot2") $(sha "$LB/boot2")
file /stand/loader/ldrinfo $(sizeof "$LB/ldrinfo") $(sha "$LB/ldrinfo")
EOF
sed 's/^installed [0-9][0-9]*$/installed X/' "$REC/LOADER" > "$WORK/lrec.got" 2>/dev/null
cmp -s "$WORK/lrec.want" "$WORK/lrec.got" \
    && ok "the loader's record /var/apkg/kpkg/LOADER (pkginst=, C2-2 v4): line any, a loader line, no kabi or pin" \
    || bad "loader record" "$(diff "$WORK/lrec.want" "$WORK/lrec.got" 2>&1)"
grep -q "^pkgadd .* LOADER$" "$SHIMLOG" && [ "$(grep -c . "$KLOG")" -eq 2 ] \
    && ok "the loader installs as LOADER and triggers build + commit" \
    || bad "loader install" "$(cat "$SHIMLOG" "$KLOG")"
kreset
run 0 "remove the loader package" "$APKG" -c "$KCONF" remove loader
[ ! -f "$REC/LOADER" ] && ok "the loader's record is gone" \
    || bad "loader record left" "$(ls "$REC")"

# --- C2-2 v4: the record file is the pkginst, not the name.  An s5 root
#     keeps 14 characters of a file name, so "kernel-k46-zacd" (15) and
#     its ".new" would collapse into one name; "KERNZACD.new" stays apart.
mkds "$KR/pkgs/kernel/kernel-k46-zacd-1.0.pkg" KERNZACD 1.0 zacd
mkkcat "$KR/catalog" "$KCAT_K110
$(kline kernel-k46-zacd 1.0 kernel k46 k46.1.0 $PIN kernel/kernel-k46-zacd-1.0.pkg pkginst=KERNZACD)"
"$APKG" -c "$KCONF" update >/dev/null 2>&1
kreset
run 0 "install kernel-k46-zacd (a 15-character name, pkginst KERNZACD)" \
    "$APKG" -c "$KCONF" install kernel-k46-zacd
[ -f "$REC/KERNZACD" ] && [ ! -e "$REC/kernel-k46-zacd" ] && [ -z "$(ls "$REC" | grep -v '^KERNZACD$\|^kernel-k46$')" ] \
    && ok "its record file is the 8-character pkginst, KERNZACD (C2-2 v4 §2)" \
    || bad "record file name for a long name" "$(ls "$REC")"
grep -qx "name kernel-k46-zacd" "$REC/KERNZACD" 2>/dev/null \
    && ok "the full 15-character name stays in the record's name line" \
    || bad "record name line" "$(cat "$REC/KERNZACD" 2>&1)"
[ "$(printf '%s' KERNZACD.new | wc -c)" -le 14 ] \
    && ok "KERNZACD.new fits the s5 14-character limit (distinct from the record)" \
    || bad "KERNZACD.new too long for s5"
OUT=$("$APKG" -c "$KCONF" list installed 2>&1)
echo "$OUT" | grep -q "^kernel-k46-zacd .*\[installed 1.0\]" \
    && ok "list installed finds it through its pkginst-named record" \
    || bad "list installed for the long name" "$OUT"
run 0 "install of it again is a skip (installed state read by pkginst)" \
    "$APKG" -c "$KCONF" install kernel-k46-zacd
echo "$OUT" | grep -q "already installed" && ok "and says already installed" || bad "re-install skip" "$OUT"
kreset
run 0 "remove kernel-k46-zacd by its name" "$APKG" -c "$KCONF" remove kernel-k46-zacd
grep -q "^pkgrm .* KERNZACD$" "$SHIMLOG" && [ ! -f "$REC/KERNZACD" ] \
    && ok "remove found the record by its name line, ran pkgrm KERNZACD, deleted KERNZACD" \
    || bad "remove of the long name" "$(cat "$SHIMLOG"; ls "$REC")"
"$APKG" -c "$KCONF" install kernel-k46-zacd >/dev/null 2>&1
run 0 "remove by the pkginst works too" "$APKG" -c "$KCONF" remove KERNZACD
[ ! -f "$REC/KERNZACD" ] && ok "the record is gone" || bad "record left after remove KERNZACD"
# an interrupted install of it: the journal carries the record's file name
kreset; echo KERNZACD > "$WORK/kshim.die"
"$APKG" -c "$KCONF" install kernel-k46-zacd > /dev/null 2>&1
grep -q " KERNZACD$" "$TXN" 2>/dev/null \
    && ok "the journal records the record's file name (apkg-txn 3)" \
    || bad "journal reckey" "$(cat "$TXN" 2>&1)"
kreset
run 0 "recover finishes it" "$APKG" -c "$KCONF" recover
[ -f "$REC/KERNZACD" ] && grep -qx "name kernel-k46-zacd" "$REC/KERNZACD" \
    && ok "recover wrote the record under the pkginst" || bad "recover record" "$(ls "$REC")"
"$APKG" -c "$KCONF" remove kernel-k46-zacd >/dev/null 2>&1
mkkcat "$KR/catalog" "$KCAT_K110"
"$APKG" -c "$KCONF" update >/dev/null 2>&1
# kernel-k46-zacd is a kernel of line k46 too, so its first install above
# replaced kernel-k46 (C2-2 v5 §2.1, tested below); put kernel-k46 back
"$APKG" -c "$KCONF" install kernel-k46 >/dev/null 2>&1

# --- a module's device nodes (C3-5 v4 §1.2, apkg 0.3.2) ----------------
# A module package ships the nodes of its driver's majors as pkgmap c
# entries, no script (z3660eth: /dev/zen0 c 51 0).  pkgadd makes the node
# and records it in the contents DB; the install record keeps `file` lines
# for plain files only (a node has no bytes to hash).  C3-5 v8 §1.2 adds
# a block driver's b nodes under /dev/dsk/ (the ramdisk: /dev/dsk/ram0-2
# b 20 0-2).  A c or b entry in a kernel package, a b node outside
# /dev/dsk/, a p, s or l entry, a c node outside /dev/, a short c or b
# line and one of another class are refused before anything installs.
modds() {   # modds <out> <pkginst> <object name> [directives...]
    o=$1; i=$2; m=$3; shift 3
    { printf 'DIR /etc\nDIR /etc/conf\nDIR /etc/conf/mod.d\nFILE /etc/conf/mod.d/%s %s-obj\n' "$m" "$m"
      [ $# -gt 0 ] && printf '%s\n' "$@"; } | python3 "$TESTS/mkds.py" "$o" "$i" 1.0.0-1
}
modds "$KR/pkgs/kernel/zeth46-1.0.0-1.pkg" zeth46 zeth "DIR /dev" "CDEV /dev/zen0 51 0"
modds "$KR/pkgs/kernel/ram46-1.0.0-1.pkg" ram46 ramdisk "DIR /dev" "DIR /dev/dsk" \
    "BDEV /dev/dsk/ram0 20 0" "BDEV /dev/dsk/ram1 20 1" "BDEV /dev/dsk/ram2 20 2"
modds "$KR/pkgs/kernel/zdevb-1.0.pkg" ZDEVB zdevb "DIR /dev" "PKGMAP 1 b none /dev/zbd0 52 0 0644 root root"
modds "$KR/pkgs/kernel/zdevbm-1.0.pkg" ZDEVBM zdevbm "DIR /dev" "PKGMAP 1 b none /dev/dsk/ram0 20 0600 root root"
modds "$KR/pkgs/kernel/zdevbk-1.0.pkg" ZDEVBK zdevbk "DIR /dev" "PKGMAP 1 b kcls /dev/dsk/ram0 20 0 0600 root root"
modds "$KR/pkgs/kernel/zdevs-1.0.pkg" ZDEVS zdevs "DIR /dev" "PKGMAP 1 s none /dev/zsl=/dev/zen0"
modds "$KR/pkgs/kernel/zdevl-1.0.pkg" ZDEVL zdevl "DIR /dev" "PKGMAP 1 l none /dev/zln=/dev/zen0"
modds "$KR/pkgs/kernel/zdevp-1.0.pkg" ZDEVP zdevp "DIR /dev" "PKGMAP 1 p none /dev/zpipe 0644 root root"
modds "$KR/pkgs/kernel/zdevx-1.0.pkg" ZDEVX zdevx "PKGMAP 1 c none /etc/zen0 51 0 0644 root root"
modds "$KR/pkgs/kernel/zdevm-1.0.pkg" ZDEVM zdevm "DIR /dev" "PKGMAP 1 c none /dev/zen0 51 0644 root root"
modds "$KR/pkgs/kernel/zdevk-1.0.pkg" ZDEVK zdevk "DIR /dev" "PKGMAP 1 c kcls /dev/zen0 51 0 0644 root root"
# C3-5 v18 §1.2: a node's class is its module's name, listed in CLASSES
modds "$KR/pkgs/kernel/zdevc-1.0.pkg" ZDEVC zdevc "DIR /dev" "PKGINFO CLASSES=none zdevc" \
    "CDEV /dev/zc0 53 0 zdevc"
modds "$KR/pkgs/kernel/zdevbc-1.0.pkg" ZDEVBC zdevbc "DIR /dev" "DIR /dev/dsk" \
    "PKGINFO CLASSES=none zdevbc" "BDEV /dev/dsk/zbc0 54 0 zdevbc"
modds "$KR/pkgs/kernel/zdevu-1.0.pkg" ZDEVU zdevu "DIR /dev" "CDEV /dev/zu0 53 0 zdevu"
modds "$KR/pkgs/kernel/zdevo-1.0.pkg" ZDEVO zdevo "DIR /dev" "PKGINFO CLASSES=none kcls" \
    "CDEV /dev/zo0 53 0 kcls"
modds "$KR/pkgs/kernel/zdevf-1.0.pkg" ZDEVF zdevf "PKGINFO CLASSES=none zdevf" \
    "PKGMAP 1 f zdevf /etc/zdevf.conf 0644 root sys 1 1 1"
printf 'DIR /stand\nDIR /stand/k46\nFILE /stand/k46/kdev kdev\nDIR /dev\nCDEV /dev/zen0 51 0\n' \
    | python3 "$TESTS/mkds.py" "$KR/pkgs/kernel/kerndev-1.0.pkg" KERNDEV 1.0
printf 'DIR /stand\nDIR /stand/k46\nFILE /stand/k46/kbdev kbdev\nDIR /dev\nDIR /dev/dsk\nBDEV /dev/dsk/ram0 20 0\n' \
    | python3 "$TESTS/mkds.py" "$KR/pkgs/kernel/kernbdev-1.0.pkg" KERNBDEV 1.0
mkkcat "$KR/catalog" "$KCAT_K110
$(kline z3660eth-k46 1.0.0-1 module k46 k46.1.0 $PIN kernel/zeth46-1.0.0-1.pkg pkginst=zeth46)
$(kline ramdisk-k46 1.0.0-1 module k46 k46.1.0 $PIN kernel/ram46-1.0.0-1.pkg pkginst=ram46)
$(kline kerndev 1.0 kernel k46 k46.1.0 $PIN kernel/kerndev-1.0.pkg)
$(kline kernbdev 1.0 kernel k46 k46.1.0 $PIN kernel/kernbdev-1.0.pkg)
$(for i in b bm bk p s l x m k c bc u o f; do kline zdev$i 1.0 module k46 k46.1.0 $PIN kernel/zdev$i-1.0.pkg; done)"
"$APKG" -c "$KCONF" update >/dev/null 2>&1
KD=$WORK/ktgt-dev
"$APKG" -c "$KCONF" -R "$KD" install kernel-k46 >/dev/null 2>&1
kreset
run 0 "install -R <target> of a module package with a device entry (/dev/zen0 c 51 0)" \
    "$APKG" -c "$KCONF" -R "$KD" install z3660eth-k46
grep -qx "pkgadd -R $KD -n -S -a $ROOT/var/apkg/admin -d $KR/pkgs/kernel/zeth46-1.0.0-1.pkg zeth46" "$SHIMLOG" \
    && ok "pkgadd -R got the module datastream (zeth46)" \
    || bad "module pkgadd argv" "$(cat "$SHIMLOG")"
KDC=$ROOT$KD/var/sadm/install/contents
grep -qx "/dev/zen0 c none 51 0 0644 root root zeth46" "$KDC" && [ -e "$ROOT$KD/dev/zen0" ] \
    && ok "the pkgadd shim laid /dev/zen0 and the contents DB records it as c none 51 0" \
    || bad "device node not laid or not recorded" "$(cat "$KDC"; ls -l "$ROOT$KD/dev" 2>&1)"
ZO=$ROOT$KD/etc/conf/mod.d/zeth
cat > "$WORK/zrec.want" <<EOF
name z3660eth-k46
version 1.0.0-1
role module
line k46
kabi k46.1.0
pin $PIN
sha256 $(sha "$KR/pkgs/kernel/zeth46-1.0.0-1.pkg")
source $KR
installed X
verified no
file /etc/conf/mod.d/zeth $(sizeof "$ZO") $(sha "$ZO")
EOF
sed 's/^installed [0-9][0-9]*$/installed X/' "$ROOT$KD/var/apkg/kpkg/zeth46" > "$WORK/zrec.got" 2>/dev/null
cmp -s "$WORK/zrec.want" "$WORK/zrec.got" \
    && ok "the module's record /var/apkg/kpkg/zeth46: one file line (the object), none for the node" \
    || bad "module record with a device entry" "$(diff "$WORK/zrec.want" "$WORK/zrec.got" 2>&1)"
[ "$(grep -c . "$KLOG")" -eq 2 ] && ok "the module install triggered build + commit" \
    || bad "module+node trigger" "$(cat "$KLOG")"
kreset
run 0 "remove -R of the module package" "$APKG" -c "$KCONF" -R "$KD" remove z3660eth-k46
grep -qx "pkgrm -R $KD -n -E -a $ROOT/var/apkg/admin zeth46" "$SHIMLOG" && \
! grep -q "^/dev/zen0 " "$KDC" && [ ! -f "$ROOT$KD/var/apkg/kpkg/zeth46" ] \
    && ok "pkgrm zeth46 takes the node out of the contents DB; the record is gone" \
    || bad "module remove with a device entry" "$(cat "$SHIMLOG" "$KDC"; ls "$ROOT$KD/var/apkg/kpkg")"
kreset
# a block driver's nodes (C3-5 v8 §1.2): the ramdisk's three b nodes
run 0 "install -R <target> of a module package with block nodes (/dev/dsk/ram0-2 b 20 0-2)" \
    "$APKG" -c "$KCONF" -R "$KD" install ramdisk-k46
grep -qx "pkgadd -R $KD -n -S -a $ROOT/var/apkg/admin -d $KR/pkgs/kernel/ram46-1.0.0-1.pkg ram46" "$SHIMLOG" \
    && grep -qx "/dev/dsk/ram0 b none 20 0 0600 root root ram46" "$KDC" \
    && grep -qx "/dev/dsk/ram2 b none 20 2 0600 root root ram46" "$KDC" \
    && [ -e "$ROOT$KD/dev/dsk/ram1" ] \
    && ok "pkgadd -R got ram46; the contents DB records /dev/dsk/ram0-2 as b none 20 0-2" \
    || bad "block nodes not laid or not recorded" "$(cat "$SHIMLOG" "$KDC"; ls -l "$ROOT$KD/dev/dsk" 2>&1)"
[ "$(grep -c '^file ' "$ROOT$KD/var/apkg/kpkg/ram46" 2>/dev/null)" -eq 1 ] \
    && grep -q '^file /etc/conf/mod.d/ramdisk ' "$ROOT$KD/var/apkg/kpkg/ram46" \
    && ok "the ramdisk's record: one file line (the object), none for the b nodes" \
    || bad "ramdisk record" "$(cat "$ROOT$KD/var/apkg/kpkg/ram46" 2>&1)"
kreset
run 0 "remove -R of the ramdisk module package" "$APKG" -c "$KCONF" -R "$KD" remove ramdisk-k46
! grep -q "^/dev/dsk/ram" "$KDC" && [ ! -f "$ROOT$KD/var/apkg/kpkg/ram46" ] \
    && ok "pkgrm ram46 takes the b nodes out of the contents DB; the record is gone" \
    || bad "ramdisk remove" "$(cat "$SHIMLOG" "$KDC")"
kreset
# C3-5 v18 §1.2: nodes in their module's class, which CLASSES lists
for i in zdevc zdevbc; do
    case $i in
    zdevc) nrec="/dev/zc0 c zdevc 53 0 0644 root root ZDEVC" ;;
    zdevbc) nrec="/dev/dsk/zbc0 b zdevbc 54 0 0600 root root ZDEVBC" ;;
    esac
    run 0 "install -R of $i, its node in the module's class $i" \
        "$APKG" -c "$KCONF" -R "$KD" install $i
    grep -qx "$nrec" "$KDC" \
        && ok "the contents DB records the node in class $i" \
        || bad "$i node record" "$(cat "$SHIMLOG" "$KDC")"
    kreset
    run 0 "remove -R of $i" "$APKG" -c "$KCONF" -R "$KD" remove $i
    kreset
done
for i in kerndev kernbdev zdevb zdevbm zdevbk zdevp zdevs zdevl zdevx zdevm zdevk zdevu zdevo zdevf; do
    case $i in
    kerndev) why="an object of type c at /dev/zen0" ;;
    kernbdev) why="an object of type b at /dev/dsk/ram0" ;;
    zdevb) why="a block device node outside /dev/dsk/: /dev/zbd0" ;;
    zdevbm) why="a device entry not of the form <major> <minor> <mode> <owner> <group>: /dev/dsk/ram0" ;;
    zdevbk) why="an object in class kcls" ;;
    zdevs) why="an object of type s at /dev/zsl=/dev/zen0" ;;
    zdevl) why="an object of type l at /dev/zln=/dev/zen0" ;;
    zdevp) why="an object of type p at /dev/zpipe" ;;
    zdevx) why="a device node outside /dev/: /etc/zen0" ;;
    zdevm) why="a device entry not of the form <major> <minor> <mode> <owner> <group>: /dev/zen0" ;;
    zdevk) why="an object in class kcls" ;;
    zdevu) why="an object in class zdevu, which pkginfo's CLASSES does not list" ;;
    zdevo) why="an object in class kcls" ;;
    zdevf) why="an object in class zdevf" ;;
    esac
    run 3 "$i: $why is refused (exit 3)" "$APKG" -c "$KCONF" install $i
    echo "$OUT" | grep -qF "$i: not a pure-file kernel-space package: $why" \
        && ok "the refusal of $i says why" \
        || bad "device-entry refusal message for $i" "$OUT"
done
[ ! -s "$SHIMLOG" ] && [ ! -s "$KLOG" ] && [ ! -f "$TXN" ] \
    && ok "no pkgadd, no trigger, no journal for any refused device entry" \
    || bad "a refused device entry touched something" "$(cat "$SHIMLOG" "$KLOG")"
grep -qx "name kernel-k46" "$REC/kernel-k46" 2>/dev/null \
    && ok "the installed kernel-k46 is untouched by the refused kerndev" \
    || bad "kernel-k46 record after kerndev" "$(ls "$REC")"
mkkcat "$KR/catalog" "$KCAT_K110"
"$APKG" -c "$KCONF" update >/dev/null 2>&1

# --- upgrade with several names: ONE transaction, ONE trigger ---------
# kernel/dlm's stage-2 exit test upgrades a kernel, the loader and
# kbootset together; with one name per call that was one generation per
# package.  Here: kernel-k46 1.1.0 -> 1.1.1, loader 3 -> 4, and the userland
# oldpkg 1.0 -> 2.0, in one call.
printf 'DIR /stand\nDIR /stand/loader\nFILE /stand/loader/boot1 b1v4\nFILE /stand/loader/boot2 b2v4\nFILE /stand/loader/ldrinfo version=4\n' \
    | python3 "$TESTS/mkds.py" "$KR/pkgs/kernel/loader-4.pkg" LOADER 4
KR3=$WORK/krepo3; mkdir -p "$KR3"; ln -sfn "$KR/pkgs" "$KR3/pkgs"
mkkcat "$KR3/catalog" "$(kline kernel-k46 1.1.1 kernel k46 k46.1.0 $PIN kernel/kernel-k46-1.1.1.pkg)"
sed -i "s|^#kpkg loader 3 role=loader line=any loader=3 size=[0-9]* sha256=[0-9a-f]* file=kernel/loader-3.pkg|#kpkg loader 4 role=loader line=any loader=4 size=$(sizeof "$KR/pkgs/kernel/loader-4.pkg") sha256=$(sha "$KR/pkgs/kernel/loader-4.pkg") file=kernel/loader-4.pkg|" "$KR3/catalog"
mkkconf "$WORK/conf-k3" "file://$KR3"
"$APKG" -c "$KCONF" install loader >/dev/null 2>&1
"$APKG" -c "$WORK/conf-k3" update >/dev/null 2>&1
cp "$ROOT/var/sadm/pkg/OLDPKG/pkginfo" "$WORK/oldpkg.pkginfo.save"
kreset
run 0 "upgrade kernel-k46 loader oldpkg: one call" \
    "$APKG" -c "$WORK/conf-k3" upgrade kernel-k46 loader oldpkg
[ "$(grep -c '^pkgadd .*admin.overwrite' "$SHIMLOG")" = 3 ] && \
grep -q " KERNK46$" "$SHIMLOG" && grep -q " LOADER$" "$SHIMLOG" && grep -q " OLDPKG$" "$SHIMLOG" \
    && ok "three pkgadds, each with instance=overwrite" \
    || bad "multi-upgrade pkgadds" "$(cat "$SHIMLOG")"
[ "$(cat "$KLOG")" = "kbootset --journal /var/kbootset/journal build
kbootset --journal /var/kbootset/journal commit" ] \
    && ok "ONE kbootset build + commit for the whole transaction" \
    || bad "multi-upgrade trigger" "$(cat "$KLOG")"
grep -qx "version 1.1.1" "$REC/kernel-k46" && grep -qx "loader 4" "$REC/LOADER" && [ ! -f "$TXN" ] \
    && ok "both records carry the new versions; the journal is gone" \
    || bad "records after the multi-upgrade" "$(cat "$REC/kernel-k46" "$REC/LOADER" 2>&1)"
echo "$OUT" | grep -q "kernel space: 2 packages in this transaction" \
    && ok "the transaction announces its two kernel-space packages once" \
    || bad "multi-upgrade announcement" "$OUT"
cp "$WORK/oldpkg.pkginfo.save" "$ROOT/var/sadm/pkg/OLDPKG/pkginfo"
kreset
run 0 "an up-to-date name is reported and left out, the rest upgrade" \
    "$APKG" -c "$WORK/conf-k3" upgrade samepkg oldpkg
echo "$OUT" | grep -q "samepkg is up to date" && [ "$(grep -c '^pkgadd' "$SHIMLOG")" = 1 ] \
    && grep -q " OLDPKG$" "$SHIMLOG" && [ ! -s "$KLOG" ] \
    && ok "samepkg skipped, oldpkg upgraded, no trigger for userland" \
    || bad "partial up-to-date multi-upgrade" "$OUT $(cat "$SHIMLOG" "$KLOG")"
cp "$WORK/oldpkg.pkginfo.save" "$ROOT/var/sadm/pkg/OLDPKG/pkginfo"
kreset
run 1 "a name that is not installed refuses the whole call (exit 1)" \
    "$APKG" -c "$WORK/conf-k3" upgrade oldpkg foo
[ ! -s "$SHIMLOG" ] && echo "$OUT" | grep -q "nothing was upgraded" \
    && ok "nothing was upgraded, and it says so" || bad "refusal touched something" "$OUT"
run 5 "a name not in the catalog refuses the whole call (exit 5)" \
    "$APKG" -c "$WORK/conf-k3" upgrade oldpkg nosuch
[ ! -s "$SHIMLOG" ] && ok "nothing ran" || bad "pkgadd ran after a refusal" "$(cat "$SHIMLOG")"
run 0 "everything already current: nothing to do" \
    "$APKG" -c "$WORK/conf-k3" upgrade kernel-k46 loader
[ ! -s "$SHIMLOG" ] && [ ! -s "$KLOG" ] && ok "no pkgadd and no trigger when nothing is newer" \
    || bad "an up-to-date upgrade ran something" "$(cat "$SHIMLOG" "$KLOG")"
"$APKG" -c "$KCONF" remove loader >/dev/null 2>&1
"$APKG" -c "$KCONF" update >/dev/null 2>&1

# --- one kernel package per line (C2-2 v5 §2.1, apkg 0.3.1) -----------
# A static family (kernel-k46-z, KERN46Z) and the module kernel
# (kernel-k46-m, KERN46M) both install /stand/k46/unix.  Installing one
# replaces the other in the same journaled transaction: plan line,
# pre-flight against the new kernel, pkgrm + record removal of the other,
# then the new pkgadd + record, one trigger.  The pkgadd shim refuses a
# file another package owns, as pkgadd does, so the order is load-bearing.
"$APKG" -c "$KCONF" remove kernel-k46 >/dev/null 2>&1
mkds "$KR/pkgs/kernel/kernel-k46-z-1.0.pkg" KERN46Z 1.0 unix
mkds "$KR/pkgs/kernel/kernel-k46-m-1.0.pkg" KERN46M 1.0 unix
mkds "$KR/pkgs/kernel/kernel-k46-n-1.1.pkg" KERN46N 1.1 unix
mkds "$KR/pkgs/kernel/zeth46-1.0.pkg"       ZETH46  1.0 zeth46
KR4=$WORK/krepo4; mkdir -p "$KR4"; ln -sfn "$KR/pkgs" "$KR4/pkgs"
mkkcat "$KR4/catalog" "$KCAT_K110
$(kline kernel-k46-z 1.0 kernel k46 static $PIN kernel/kernel-k46-z-1.0.pkg pkginst=KERN46Z)
$(kline kernel-k46-m 1.0 kernel k46 k46.1.0 $PIN kernel/kernel-k46-m-1.0.pkg pkginst=KERN46M)
$(kline kernel-k46-n 1.1 kernel k46 k46.1.1 $PIN kernel/kernel-k46-n-1.1.pkg pkginst=KERN46N)
$(kline zeth46 1.0 module k46 k46.1.0 $PIN kernel/zeth46-1.0.pkg pkginst=ZETH46)"
K4=$WORK/conf-k4
mkkconf "$K4" "file://$KR4"
"$APKG" -c "$K4" update >/dev/null 2>&1
owners() {  # the pkginsts owning <path> in the contents DB
    awk -v p="$1" '$1 == p { for (k = 10; k <= NF; k++) print $k }' \
        "$ROOT/var/sadm/install/contents" | tr '\n' ' '
}
kreset
run 0 "install the static kernel-k46-z on an empty line" "$APKG" -c "$K4" install kernel-k46-z
! echo "$OUT" | grep -q "replaces" && [ -f "$REC/KERN46Z" ] && ! grep -q '^pkgrm' "$SHIMLOG" \
    && ok "an empty line: no replacement, no pkgrm, the record KERN46Z" \
    || bad "static kernel on an empty line" "$OUT $(cat "$SHIMLOG")"
kreset
OUT=$("$APKG" -c "$K4" -f install kernel-k46-z 2>&1); rc=$?
[ $rc -eq 0 ] && ! echo "$OUT" | grep -q "replaces" && ! grep -q '^pkgrm' "$SHIMLOG" \
    && [ "$(grep -c '^pkgadd' "$SHIMLOG")" = 1 ] \
    && ok "the same pkginst is a reinstall/upgrade as before: one pkgadd, no pkgrm" \
    || bad "same-pkginst reinstall (rc=$rc)" "$OUT $(cat "$SHIMLOG")"
# the shim models the conflict the ordering avoids
"$WORK/bin/kpkgadd-shim" -n -a x -d "$KR/pkgs/kernel/kernel-k46-m-1.0.pkg" KERN46M >/dev/null 2>"$WORK/conflict.err"; rc=$?
[ $rc -ne 0 ] && grep -q "conflict: /stand/k46/unix" "$WORK/conflict.err" && [ "$(owners /stand/k46/unix)" = "KERN46Z " ] \
    && ok "(fixture) a pkgadd over another package's /stand/k46/unix is a conflict" \
    || bad "the pkgadd shim does not model the conflict (rc=$rc)" "$(cat "$WORK/conflict.err")"
rm -rf "${ROOT:?}/var/sadm/pkg/KERN46M"

# step 1 under -n: the plan line, then the pkgrm before the pkgadd; nothing runs
kreset
run 0 "-n install kernel-k46-m over kernel-k46-z" "$APKG" -c "$K4" -n install kernel-k46-m
echo "$OUT" | grep -qx "kernel-k46-m replaces kernel-k46-z (KERN46Z): one kernel package per line" \
    && ok "the dry run prints the C2-2 v5 §2.1 plan line" || bad "dry-run plan line" "$OUT"
RMN=$(echo "$OUT" | grep -n "would run: $WORK/bin/kpkgrm-shim -n -E -a $ROOT/var/apkg/admin KERN46Z$" | cut -d: -f1)
ADN=$(echo "$OUT" | grep -n "would run: $WORK/bin/kpkgadd-shim -n -S -a $ROOT/var/apkg/admin -d $KR4/pkgs/kernel/kernel-k46-m-1.0.pkg KERN46M$" | cut -d: -f1)
[ -n "$RMN" ] && [ -n "$ADN" ] && [ "$RMN" -lt "$ADN" ] \
    && echo "$OUT" | grep -q "would remove the record $REC/KERN46Z" \
    && echo "$OUT" | grep -q "would write the record $REC/KERN46M" \
    && ok "the dry run shows pkgrm KERN46Z and its record removal before pkgadd KERN46M" \
    || bad "dry-run order" "$OUT"
[ ! -s "$SHIMLOG" ] && [ ! -s "$KLOG" ] && [ ! -f "$TXN" ] && [ -f "$REC/KERN46Z" ] && [ ! -f "$REC/KERN46M" ] \
    && ok "the dry run changes nothing" || bad "the dry run changed something" "$(cat "$SHIMLOG" "$KLOG"; ls "$REC")"

# static -> module: steps 1-5
kreset
run 0 "install kernel-k46-m replaces the static kernel-k46-z" "$APKG" -c "$K4" install kernel-k46-m
echo "$OUT" | grep -qx "kernel-k46-m replaces kernel-k46-z (KERN46Z): one kernel package per line" \
    && ok "step 1: the plan line" || bad "plan line" "$OUT"
[ "$(sed -n 1p "$SHIMLOG")" = "pkgrm -n -E -a $ROOT/var/apkg/admin KERN46Z" ] && \
[ "$(sed -n 2p "$SHIMLOG")" = "pkgadd -n -S -a $ROOT/var/apkg/admin -d $KR4/pkgs/kernel/kernel-k46-m-1.0.pkg KERN46M" ] && \
[ "$(grep -c . "$SHIMLOG")" = 2 ] \
    && ok "steps 3-4: pkgrm KERN46Z first, then pkgadd KERN46M (plain admin: a new instance)" \
    || bad "replace order" "$(cat "$SHIMLOG")"
echo "$OUT" | grep -qx "removed KERN46Z" && echo "$OUT" | grep -q "^installed kernel-k46-m" \
    && ok "it prints 'removed KERN46Z', then 'installed kernel-k46-m...'" || bad "replace messages" "$OUT"
[ ! -f "$REC/KERN46Z" ] && grep -qx "name kernel-k46-m" "$REC/KERN46M" 2>/dev/null \
    && grep -q "^file /stand/k46/unix " "$REC/KERN46M" && [ ! -d "$ROOT/var/sadm/pkg/KERN46Z" ] \
    && ok "the other record and instance are gone; KERN46M's record names /stand/k46/unix" \
    || bad "records after the replace" "$(ls "$REC"; ls "$ROOT/var/sadm/pkg")"
[ "$(owners /stand/k46/unix)" = "KERN46M " ] \
    && ok "the contents DB names /stand/k46/unix once, owned by KERN46M" \
    || bad "contents after the replace" "$(owners /stand/k46/unix)"
[ "$(cat "$KLOG")" = "kbootset --journal /var/kbootset/journal build
kbootset --journal /var/kbootset/journal commit" ] && [ ! -f "$TXN" ] \
    && ok "step 5: ONE kbootset build + commit at the end; no journal left" \
    || bad "replace trigger" "$(cat "$KLOG"; cat "$TXN" 2>&1)"

# a module that fits the module kernel installs; then going back to the
# static family is refused while it is installed
kreset
run 0 "zeth46 (kabi k46.1.0) installs on the module kernel" "$APKG" -c "$K4" install zeth46
[ -f "$REC/ZETH46" ] && ok "the module record ZETH46" || bad "no ZETH46 record" "$(ls "$REC")"
kreset
run 5 "module -> static with zeth46 installed is refused (exit 5)" "$APKG" -c "$K4" install kernel-k46-z
echo "$OUT" | grep -qx "apkg: zeth46: built for kabi k46.1.0, the new kernel kernel-k46-z is static: remove the module packages first" \
    && ok "step 2: the refusal names the module, as C2-2 v5 §2.1 words it" || bad "static refusal message" "$OUT"
[ ! -s "$SHIMLOG" ] && [ ! -s "$KLOG" ] && [ ! -f "$TXN" ] && [ -f "$REC/KERN46M" ] && [ -f "$REC/ZETH46" ] \
    && [ "$(owners /stand/k46/unix)" = "KERN46M " ] \
    && ok "the refusal comes before any change: nothing staged, run, journaled or removed" \
    || bad "the static refusal changed something" "$(cat "$SHIMLOG" "$KLOG"; ls "$REC")"
run 5 "the same refusal under -n" "$APKG" -c "$K4" -n install kernel-k46-z
echo "$OUT" | grep -q "zeth46: built for kabi k46.1.0" && ok "-n refuses too" || bad "-n static refusal" "$OUT"

# module -> another module kernel (kabi k46.1.1): the installed zeth46 fits
kreset
run 0 "kernel-k46-n replaces kernel-k46-m; zeth46 (k46.1.0) fits k46.1.1" "$APKG" -c "$K4" install kernel-k46-n
echo "$OUT" | grep -qx "kernel-k46-n replaces kernel-k46-m (KERN46M): one kernel package per line" \
    && [ "$(sed -n 1p "$SHIMLOG")" = "pkgrm -n -E -a $ROOT/var/apkg/admin KERN46M" ] \
    && grep -q "^pkgadd .* KERN46N$" "$SHIMLOG" && [ -f "$REC/KERN46N" ] && [ ! -f "$REC/KERN46M" ] \
    && [ -f "$REC/ZETH46" ] && ! grep -q ZETH46 "$SHIMLOG" \
    && ok "a fitting module record passes pre-flight and stays untouched" \
    || bad "module -> module replace" "$OUT $(cat "$SHIMLOG"; ls "$REC")"

# two kernels of one line in one transaction / two kernel records of a line
kreset
run 5 "two kernel packages of one line in one transaction are refused" \
    "$APKG" -c "$K4" install kernel-k46-m kernel-k46-z
echo "$OUT" | grep -qx "apkg: two kernel packages for line k46 in this transaction (kernel-k46-m, kernel-k46-z): install one" \
    && [ ! -s "$SHIMLOG" ] && ok "and say which" || bad "two-in-one message" "$OUT"
sed 's/^name .*/name kernel-k46-m/' "$REC/KERN46N" > "$REC/KERN46M"     # damage by hand
kreset
run 5 "two kernel records of line k46 refuse a kernel install" "$APKG" -c "$K4" install kernel-k46-z
echo "$OUT" | grep -qx "apkg: two kernel records for line k46 (KERN46M, KERN46N): remove one" \
    && ok "the refusal is C2-2 v5 §2.1's 'two kernel records for line k46 (...): remove one'" \
    || bad "two-records message" "$OUT"
run 5 "... and a module install of that line" "$APKG" -c "$K4" -f install zeth46
run 5 "... and a forced reinstall of the installed kernel" "$APKG" -c "$K4" -f install kernel-k46-n
[ ! -s "$SHIMLOG" ] && [ ! -s "$KLOG" ] && [ ! -f "$TXN" ] \
    && ok "the two-records refusals run and journal nothing" || bad "two-records refusal ran something" "$(cat "$SHIMLOG")"
rm -f "${REC:?}/KERN46M"

# a record of the same name under another file name (0.3.26): one apkg did
# not write (an image build's, a hand install's).  Refused before anything
# runs, kernels too (before the one-kernel-per-line plan would take it for
# the installed kernel), naming the record and the step that retires it;
# the printed step, run as printed, lets the install through.
cp "$REC/ZETH46" "$REC/ZETH46H"
kreset
run 5 "a zeth46 record under another file name refuses zeth46 (exit 5)" "$APKG" -c "$K4" -f install zeth46
echo "$OUT" | grep -qxF "apkg: zeth46 already has a kernel-space record that apkg did not write: $REC/ZETH46H (version 1.0); this catalog installs it as ZETH46.  An image build or a hand install leaves such records.  Retire it, then try again:" \
    && echo "$OUT" | grep -qxF "    mv $REC/ZETH46H $REC/.ZETH46H.retired" && ! echo "$OUT" | grep -q pkgrm \
    && ok "the refusal names the record, the catalog's pkginst and the mv that retires it" \
    || bad "foreign record message" "$OUT"
[ ! -s "$SHIMLOG" ] && [ ! -s "$KLOG" ] && [ ! -f "$TXN" ] && [ -f "$REC/ZETH46H" ] && [ -f "$REC/ZETH46" ] \
    && ok "nothing ran, nothing journaled, both records left as they were" \
    || bad "the foreign-record refusal changed something" "$(cat "$SHIMLOG" "$KLOG"; ls -a "$REC")"
run 5 "... the same under -n" "$APKG" -c "$K4" -n -f install zeth46
echo "$OUT" | grep -q "record that apkg did not write: $REC/ZETH46H" && ok "-n refuses too" || bad "-n foreign record" "$OUT"
run 5 "... and a kernel upgrade that brings zeth46 along" "$APKG" -c "$K4" -f install kernel-k46-n zeth46
mkdir -p "$ROOT/var/sadm/pkg/ZETH46H"; printf 'PKG=ZETH46H\nVERSION=0.0.0\n' > "$ROOT/var/sadm/pkg/ZETH46H/pkginfo"
run 5 "a registered package of the record's name: the pkgrm step first" "$APKG" -c "$K4" -f install zeth46
echo "$OUT" | grep -qxF "    pkgrm ZETH46H" && [ "$(echo "$OUT" | grep -n '^    pkgrm' | cut -d: -f1)" -lt "$(echo "$OUT" | grep -n '^    mv' | cut -d: -f1)" ] \
    && ok "  ... 'pkgrm ZETH46H' before the mv" || bad "pkgrm step" "$OUT"
rm -rf "${ROOT:?}/var/sadm/pkg/ZETH46H"
sed 's/^name .*/name kernel-k46-n/' "$REC/KERN46N" > "$REC/KERNH"
kreset
run 5 "a foreign record of the installed kernel's name refuses its reinstall" "$APKG" -c "$K4" -f install kernel-k46-n
echo "$OUT" | grep -qF "apkg: kernel-k46-n already has a kernel-space record that apkg did not write: $REC/KERNH" \
    && ! echo "$OUT" | grep -q "replaces\|two kernel records" \
    && ok "  ... with this refusal, not a replace plan or the two-records one" || bad "foreign kernel record" "$OUT"
rm -f "${REC:?}/KERNH"
kreset
run 5 "(the step, from a fresh refusal)" "$APKG" -c "$K4" -f install zeth46
STEP=$(echo "$OUT" | sed -n 's/^    \(mv .*\)/\1/p'); [ -n "$STEP" ] && eval "$STEP"
kreset
run 0 "after the printed mv: zeth46 installs" "$APKG" -c "$K4" -f install zeth46
[ -f "$REC/.ZETH46H.retired" ] && [ ! -f "$REC/ZETH46H" ] && [ -f "$REC/ZETH46" ] \
    && ok "the retired record is kept under its dot-name; the package's own record stays" \
    || bad "after the retire" "$(ls -a "$REC")"
rm -f "${REC:?}/.ZETH46H.retired"

# back to the static family once the module is removed
"$APKG" -c "$K4" remove zeth46 >/dev/null 2>&1
kreset
run 0 "module -> static after the module package is removed" "$APKG" -c "$K4" install kernel-k46-z
echo "$OUT" | grep -qx "kernel-k46-z replaces kernel-k46-n (KERN46N): one kernel package per line" \
    && echo "$OUT" | grep -qx "removed KERN46N" && [ -f "$REC/KERN46Z" ] && [ ! -f "$REC/KERN46N" ] \
    && [ "$(owners /stand/k46/unix)" = "KERN46Z " ] \
    && ok "kernel-k46-z replaced kernel-k46-n" || bad "module -> static" "$OUT $(ls "$REC")"

# a cut between step 3 (removed) and step 4 (installed): recover finishes
kreset; echo KERN46M > "$WORK/kshim.die"
"$APKG" -c "$K4" install kernel-k46-m > "$WORK/kcut2.out" 2>&1; rc=$?
[ $rc -eq 137 ] && grep -q "^pkgrm .* KERN46Z$" "$SHIMLOG" && grep -q "^pkgadd .* KERN46M$" "$SHIMLOG" \
    && ok "the cut: apkg killed in the new pkgadd, after pkgrm KERN46Z" \
    || bad "the cut did not happen where wanted (rc=$rc)" "$(cat "$WORK/kcut2.out")"
grep -q "^pkg 1 0 1 -1 kernel-k46-z - KERN46Z - - kernel k46 - - - - - KERN46Z$" "$TXN" 2>/dev/null \
    && grep -q "^pkg 0 0 1 [0-9]* kernel-k46-m 1.0 KERN46M " "$TXN" \
    && ok "the journal: the removal of KERN46Z done, kernel-k46-m pending" \
    || bad "journal after the replace cut" "$(cat "$TXN" 2>&1)"
[ ! -f "$REC/KERN46Z" ] && [ ! -f "$REC/KERN46M" ] && [ ! -s "$KLOG" ] \
    && ok "the line has no kernel package; kbootset never ran (the store still boots)" \
    || bad "state after the replace cut" "$(ls "$REC"; cat "$KLOG")"
run 1 "the pending journal blocks a new transaction" "$APKG" -c "$K4" install kernel-k46-z
kreset
run 0 "apkg recover finishes the replace" "$APKG" -c "$K4" recover
echo "$OUT" | grep -q "1 of 2 packages done" \
    && echo "$OUT" | grep -q "done    kernel-k46-z (removed first: one kernel package per line)" \
    && ok "recover reports the removal done and the install pending" || bad "recover report" "$OUT"
[ "$(cat "$SHIMLOG")" = "pkgadd -n -S -a $ROOT/var/apkg/admin.overwrite -d $KR4/pkgs/kernel/kernel-k46-m-1.0.pkg KERN46M" ] \
    && ok "recover runs only the pending pkgadd (no second pkgrm)" || bad "recover engine calls" "$(cat "$SHIMLOG")"
grep -qx "name kernel-k46-m" "$REC/KERN46M" 2>/dev/null && [ ! -f "$REC/KERN46Z" ] && [ "$(grep -c . "$KLOG")" -eq 2 ] \
    && [ ! -f "$TXN" ] && [ "$(owners /stand/k46/unix)" = "KERN46M " ] \
    && ok "recover wrote KERN46M's record, ran the trigger once, cleared the journal" \
    || bad "recover end state" "$(ls "$REC"; cat "$KLOG"; cat "$TXN" 2>&1)"

# the same cut, discarded with -f: it says the line is left without a kernel
kreset; echo KERN46Z > "$WORK/kshim.die"
"$APKG" -c "$K4" install kernel-k46-z >/dev/null 2>&1
kreset
run 0 "apkg -f recover discards a cut replace" "$APKG" -c "$K4" -f recover
echo "$OUT" | grep -q "line k46 has no kernel package now: kernel-k46-m was removed and kernel-k46-z is not installed" \
    && [ ! -f "$TXN" ] && [ ! -s "$SHIMLOG" ] \
    && ok "-f recover discards it and says line k46 has no kernel package" || bad "-f recover of a cut replace" "$OUT"
run 0 "a plain install then finishes the job" "$APKG" -c "$K4" install kernel-k46-z
! echo "$OUT" | grep -q replaces && [ -f "$REC/KERN46Z" ] \
    && ok "with no other record left it is a plain install" || bad "install after -f recover" "$OUT"
"$APKG" -c "$K4" remove kernel-k46-z >/dev/null 2>&1
"$APKG" -c "$KCONF" update >/dev/null 2>&1

# --- userland through the new client: no trigger, no journal left ---
kreset
run 0 "a userland install through the kernel-space catalog" \
    "$APKG" -c "$KCONF" -f install foo
[ ! -s "$KLOG" ] && [ ! -f "$TXN" ] \
    && ok "userland: no kbootset call, no journal left" || bad "userland touched kspace" "$(cat "$KLOG")"
rm -rf "${REC:?}" "${ROOT:?}${KT:?}" "${ROOT:?}/stand" "${ROOT:?}/var/sadm/install/contents" \
       "${ROOT:?}/var/sadm/pkg/KERNK46" "${ROOT:?}/var/sadm/pkg/Z3660SCS" \
       "${ROOT:?}/var/sadm/pkg/KERN46Z" "${ROOT:?}/var/sadm/pkg/KERN46M" \
       "${ROOT:?}/var/sadm/pkg/KERN46N" "${ROOT:?}/var/sadm/pkg/ZETH46"
"$APKG" update >/dev/null 2>&1    # the plain catalog for what follows

# ======================================= UFS-only packages (APKG_FSTYPE)
#
# Since 2026-10-30 a package with file names over 14 bytes says
# APKG_FSTYPE=ufs in its pkginfo; apkg refuses it on any other filesystem,
# after staging and before the first pkgadd of the transaction (fsreq.c,
# docs/design.md section 2b).  The box reads statvfs f_basetype; the host
# has none, so the host build takes the type from APKG_TEST_FSTYPE
# ("<dir>=<type>,...", the longest matching existing directory wins;
# "unknown" otherwise).  Every test above ran with it unset: an unmarked
# package is untouched by the check.
FR=$WORK/fsrepo
mkdir -p "$FR/pkgs"
fsds() {    # fsds <file> <PKG> <directive>...  (one directive per argument)
    _f=$1; _p=$2; shift 2
    printf '%s\n' "$@" | python3 "$TESTS/mkds.py" "$FR/pkgs/$_f" "$_p" 1.0
}
fsds ufsonly-1.0.pkg UFSONLY "PKGINFO APKG_FSTYPE=ufs" \
    "DIR /opt/amix/bin" "DIR /opt/amix/lib/perl5" "FILE /opt/amix/bin/perl p" \
    "FILE /opt/amix/lib/perl5/ExtUtils-Constant.pm c"
fsds longplain-1.0.pkg LONGPLN "DIR /opt/amix/lib" \
    "FILE /opt/amix/lib/averyverylongname.h h"
fsds needsufs-1.0.pkg NEEDSUFS "FILE /opt/amix/bin/needsufs n"
fsds multi-1.0.pkg MULTI "PKGINFO APKG_FSTYPE=nfs,ufs" \
    "FILE /opt/amix/share/averyverylongname.txt t"
fsds quoted-1.0.pkg QUOTED 'PKGINFO   APKG_FSTYPE = "ufs"' \
    "FILE /opt/amix/share/anotherlongname.txt t"
fsds badmark-1.0.pkg BADMARK "PKGINFO APKG_FSTYPE=UFS;rm" \
    "FILE /opt/amix/share/badmarklongname.txt t"
fsds reloc-1.0.pkg RELOC "PKGINFO APKG_FSTYPE=ufs" "PKGINFO BASEDIR=/opt/amix" \
    "PKGMAP 1 d none lib/perl5 0755 root sys" \
    "PKGMAP 1 f none lib/perl5/relocatedlongname.pm 0644 root sys 1 1 1"
fsds shortmk-1.0.pkg SHORTMK "PKGINFO APKG_FSTYPE=ufs" "PKGINFO BASEDIR=/opt/amix" \
    "PKGMAP 1 f none bin/short 0644 root sys 1 1 1"
fsds rootlong-1.0.pkg ROOTLONG "PKGINFO APKG_FSTYPE=ufs" \
    "FILE /averyverylongtopname f"
# not a datastream at all: no pkginfo to read, so pkgadd judges it, as before
printf 'fake SVR4 datastream for opaque\n' > "$FR/pkgs/opaque-1.0.pkg"
fsline() {  # fsline <name> <PKG> [deps]
    printf '%s|1.0|%s|%s-1.0.pkg|%s|%s|%s|system|APKG_FSTYPE fixture\n' \
        "$1" "$2" "$1" "$(md5of "$FR/pkgs/$1-1.0.pkg")" \
        "$(sizeof "$FR/pkgs/$1-1.0.pkg")" "${3:-none}"
}
{
    echo "#apkg-catalog 1"
    fsline badmark BADMARK
    fsline longplain LONGPLN
    fsline multi MULTI
    fsline needsufs NEEDSUFS longplain,ufsonly
    fsline opaque OPAQUE
    fsline quoted QUOTED
    fsline reloc RELOC
    fsline rootlong ROOTLONG
    fsline shortmk SHORTMK
    fsline ufsonly UFSONLY
    # the trailer gen-catalog.py writes for marked packages: '#' lines,
    # comments to every catalog v1 reader (apkg 0.1-0.3 skip them)
    echo "#ext fstype 1"
    for n in badmark multi quoted reloc rootlong shortmk ufsonly; do
        echo "#fstype $n ufs"
    done
} > "$FR/catalog"
FSCONF=$WORK/conf-fs
mkconf "$FSCONF" "file://$FR" "$WORK/bin/pkgadd-shim"
run 0 "a catalog carrying the #ext fstype trailer loads" \
    "$APKG" -c "$FSCONF" update
echo "$OUT" | grep -q "catalog updated: 10 packages" \
    && ok "the fstype trailer adds no entry and refuses none" \
    || bad "the fstype trailer changed the catalog's entries" "$OUT"

FT=$WORK/fstgt              # an -R target; the check sees $ROOT$FT/...
mkdir -p "$ROOT$FT/var/apkg" "$ROOT$FT/var/sadm/pkg"
fsrun() {   # fsrun <rc> <desc> <APKG_TEST_FSTYPE> <apkg args...>
    _w=$1; _d=$2; _t=$3; shift 3
    : > "$SHIMLOG"
    run "$_w" "$_d" env APKG_TEST_FSTYPE="$_t" "$APKG" -c "$FSCONF" "$@"
}

fsrun 5 "a UFS-only package is refused on s5 (exit 5)" "$ROOT=s5" \
    install ufsonly
[ "$OUT" = "apkg: ufsonly: refused: it installs only on ufs, and $ROOT/opt/amix/lib/perl5 is on s5, which cuts file names at 14 bytes" ] \
    && ok "one line naming the package, the directory and its filesystem" \
    || bad "the s5 refusal message" "$OUT"
[ ! -s "$SHIMLOG" ] && ok "refused before pkgadd ran" \
    || bad "pkgadd ran for a refused package" "$(cat "$SHIMLOG")"
fsrun 0 "the same package installs on ufs" "$ROOT=ufs" install ufsonly
grep -q "^pkgadd .* -d $FR/pkgs/ufsonly-1.0.pkg UFSONLY$" "$SHIMLOG" \
    && ok "on ufs it reaches pkgadd unchanged" \
    || bad "no pkgadd on ufs" "$(cat "$SHIMLOG")"
fsrun 0 "an unmarked package with long names installs on s5, as before" \
    "$ROOT=s5" install longplain
grep -q "^pkgadd .* LONGPLN$" "$SHIMLOG" \
    && ok "the unmarked package reached pkgadd" || bad "unmarked package" "$(cat "$SHIMLOG")"
fsrun 0 "an unreadable datastream is left to pkgadd, as before" \
    "$ROOT=s5" install opaque
grep -q "^pkgadd .* OPAQUE$" "$SHIMLOG" \
    && ok "the opaque file reached pkgadd" || bad "opaque file" "$(cat "$SHIMLOG")"

# the transaction: a dependency closure with one UFS-only member installs
# nothing at all on s5, not even the members that would fit
fsrun 5 "a closure holding a UFS-only package is refused on s5" "$ROOT=s5" \
    install needsufs
[ ! -s "$SHIMLOG" ] \
    && ok "nothing of the closure was installed (longplain staged, never added)" \
    || bad "part of the closure was installed" "$(cat "$SHIMLOG")"
fsrun 0 "the closure installs on ufs" "$ROOT=ufs" install needsufs
[ "$(grep -c '^pkgadd ' "$SHIMLOG")" -eq 3 ] \
    && ok "all three packages added on ufs" || bad "closure on ufs" "$(cat "$SHIMLOG")"

# -R: the check looks under the target; the nearest existing directory
# decides, so a ufs slice mounted on /opt of an s5 root is enough
mkdir -p "$ROOT$FT/opt"
fsrun 0 "-R: an s5 root with a ufs /opt takes the UFS-only package" \
    "$ROOT$FT=s5,$ROOT$FT/opt=ufs" -R "$FT" install ufsonly
grep -q "^pkgadd -R $FT .* UFSONLY$" "$SHIMLOG" \
    && ok "-R reaches pkgadd with the target" || bad "-R pkgadd" "$(cat "$SHIMLOG")"
rmdir "$ROOT$FT/opt"
fsrun 5 "-R: without the /opt mount the s5 root refuses it" \
    "$ROOT$FT=s5,$ROOT$FT/opt=ufs" -R "$FT" install ufsonly
echo "$OUT" | grep -q "and $ROOT$FT/opt/amix/lib/perl5 is on s5" \
    && ok "-R: the refusal names the directory under the target" \
    || bad "-R refusal message" "$OUT"

# the parameter's forms
fsrun 5 "a list: refused on a filesystem it does not name" "$ROOT=s5" \
    install multi
echo "$OUT" | grep -q "installs only on nfs,ufs, and" \
    && ok "the refusal quotes the whole list" || bad "list refusal" "$OUT"
fsrun 0 "a list: any filesystem it names is accepted" "$ROOT=nfs" install multi
fsrun 5 "quoted and spaced (APKG_FSTYPE = \"ufs\") is read" "$ROOT=s5" \
    install quoted
fsrun 0 "... and passes on ufs" "$ROOT=ufs" install quoted
fsrun 3 "a malformed APKG_FSTYPE refuses the package (exit 3)" "$ROOT=ufs" \
    install badmark
echo "$OUT" | grep -q "badmark: refused: APKG_FSTYPE=UFS;rm is not a list of filesystem types" \
    && [ ! -s "$SHIMLOG" ] \
    && ok "it says why, and nothing was added" || bad "malformed mark" "$OUT"
fsrun 5 "unknown filesystem type (no f_basetype): refused" "" install ufsonly
echo "$OUT" | grep -q "is on unknown$" \
    && ok "... naming it unknown" || bad "unknown type message" "$OUT"

# which directory decides: a relative pkgmap path under BASEDIR; the base
# itself only when no name is over 14 bytes; a long name in /
mkdir -p "$ROOT/opt"
fsrun 0 "BASEDIR=/opt/amix, relative path: /opt on ufs passes" \
    "$ROOT=s5,$ROOT/opt=ufs" -v install reloc
echo "$OUT" | grep -q "reloc: $ROOT/opt/amix/lib/perl5 is on ufs (APKG_FSTYPE=ufs)" \
    && ok "the relative path is checked at BASEDIR/lib/perl5" || bad "relative path" "$OUT"
rmdir "$ROOT/opt"
fsrun 5 "a marked package with no long name: its install base decides" \
    "$ROOT=s5" install shortmk
echo "$OUT" | grep -q "and $ROOT/opt/amix is on s5" \
    && ok "... and the refusal names BASEDIR" || bad "base check" "$OUT"
fsrun 5 "a long name in / is checked at /" "$ROOT=s5" install rootlong
echo "$OUT" | grep -q "and $ROOT is on s5" \
    && ok "... naming the root" || bad "root long name" "$OUT"

# -n with a medium in place: the dry run already says no
fsrun 5 "-n predicts the refusal from the medium" "$ROOT=s5" -n install ufsonly
[ ! -s "$SHIMLOG" ] && ok "-n ran nothing" || bad "-n ran pkgadd" "$(cat "$SHIMLOG")"

# upgrade: the installed version stays when the new one is refused
mkdir -p "$ROOT/var/sadm/pkg/UFSONLY"
printf 'PKG=UFSONLY\nVERSION=0.9\n' > "$ROOT/var/sadm/pkg/UFSONLY/pkginfo"
fsrun 5 "upgrade to a UFS-only version on s5 is refused" "$ROOT=s5" \
    upgrade ufsonly
echo "$OUT" | grep -q "the installed ufsonly 0.9 is untouched" && [ ! -s "$SHIMLOG" ] \
    && ok "the installed 0.9 is untouched, nothing ran" || bad "upgrade refusal" "$OUT"
fsrun 0 "upgrade on ufs proceeds" "$ROOT=ufs" upgrade ufsonly
grep -q "^pkgadd .*admin.overwrite -d $FR/pkgs/ufsonly-1.0.pkg UFSONLY$" "$SHIMLOG" \
    && ok "upgrade reached pkgadd with instance=overwrite" || bad "upgrade on ufs" "$(cat "$SHIMLOG")"
rm -rf "${ROOT:?}/var/sadm/pkg/UFSONLY" "${ROOT:?}${FT:?}"
"$APKG" update >/dev/null 2>&1    # the plain catalog for what follows

# --- a kernel brings its set (apkg 0.3.5) -------------------------------
# kbootset's gate 2 refuses a generation while an installed module was built
# with another compiler pin than the kernel, so a new cut moves the kernel,
# kbootset and every installed module of its line in ONE call, kbootset
# first and the kernel last, the generation built once.  A fresh root on the
# old era (kernel kset-k 1.0, modules ma..md, loader 3, kbootset -33), then
# the new era's catalogs.
XS=$WORK/kset; XR=$XS/root; XP=$XS/pkgs
mkdir -p "$XP/kernel" "$XR/var/apkg" "$XR/var/sadm/install" "$XR/etc"
cp "$ROOT/var/apkg/admin" "$XR/var/apkg/admin"
NEWPIN=gcc-2.7.2.3-fffffff
KB33=1.1.0.261031-33; KB34=1.1.0.261101-34; KB35=1.1.0.261102-35
xds() {     # xds <out> <pkginst> <version> <payload-word>
    printf 'DIR /stand\nDIR /stand/k46\nFILE /stand/k46/%s %s-%s\n' "$4" "$4" "$3" \
        | python3 "$TESTS/mkds.py" "$XP/$1" "$2" "$3"
}
xds kernel/ksetk-1.0.pkg KSETK 1.0 ksetunix
xds kernel/ksetk-2.0.pkg KSETK 2.0 ksetunix
for m in a b c d; do
    xds kernel/m$m-1.0.pkg MOD$(echo $m | tr a-d A-D) 1.0 mod$m
    xds kernel/m$m-2.0.pkg MOD$(echo $m | tr a-d A-D) 2.0 mod$m
done
for v in 3 4; do
    printf 'DIR /stand\nDIR /stand/loader\nFILE /stand/loader/ldrinfo version=%s\n' $v \
        | python3 "$TESTS/mkds.py" "$XP/kernel/xloader-$v.pkg" LOADER $v
done
for v in $KB33 $KB34 $KB35; do
    printf 'DIR /sbin\nFILE /sbin/kbootset kb-%s\n' $v \
        | python3 "$TESTS/mkds.py" "$XP/kbootset-$v.pkg" kbootset $v
done
xk() {      # xk <name> <version> <role> <kabi> <pin> <file> [extra]: a #kpkg line
    printf '#kpkg %s %s role=%s line=k46 kabi=%s pin=%s size=%s sha256=%s file=%s%s\n' \
        "$1" "$2" "$3" "$4" "$5" "$(sizeof "$XP/$6")" "$(sha "$XP/$6")" "$6" "${7:+ $7}"
}
xcat() {    # xcat <repo dir> <kbootset version> <kernel line> <module lines> <loader version>
    mkdir -p "$1"; ln -sfn "$XP" "$1/pkgs"
    {
        echo "#apkg-catalog 1"
        echo "kbootset|$2|kbootset|kbootset-$2.pkg|$(md5of "$XP/kbootset-$2.pkg")|$(sizeof "$XP/kbootset-$2.pkg")|none|system|the generation composer"
        echo "#ext kpkg 1"
        echo "$3"
        printf '%s\n' "$4"
        printf '#kpkg loader %s role=loader line=any loader=%s size=%s sha256=%s file=kernel/xloader-%s.pkg pkginst=LOADER\n' \
            "$5" "$5" "$(sizeof "$XP/kernel/xloader-$5.pkg")" "$(sha "$XP/kernel/xloader-$5.pkg")" "$5"
        echo "#end kpkg"
    } > "$1/catalog"
}
xmods() {   # xmods <version> <kabi> <pin> <letters>
    for m in $4; do xk m$m "$1" module "$2" "$3" kernel/m$m-$1.pkg; done
}
xcat "$XS/repoA" $KB33 "$(xk kset-k 1.0 kernel k46.1.0 $PIN kernel/ksetk-1.0.pkg)" \
    "$(xmods 1.0 k46.1.0 $PIN 'a b c d')" 3
KNEW=$(xk kset-k 2.0 kernel k46.2.0 $NEWPIN kernel/ksetk-2.0.pkg kbootset=$KB34)
xcat "$XS/repoB" $KB35 "$KNEW" "$(xmods 2.0 k46.2.0 $NEWPIN 'a b c d')" 4
xcat "$XS/repoL" $KB35 "$KNEW" "$(xmods 2.0 k46.2.0 $NEWPIN 'a b'; xmods 1.0 k46.1.0 $PIN 'c d')" 4
xcat "$XS/repoK" $KB33 "$KNEW" "$(xmods 2.0 k46.2.0 $NEWPIN 'a b c d')" 4
for r in A B L K; do
    mkkconf "$XS/conf$r" "file://$XS/repo$r"
    sed -i -e "s|^cachedir=.*|cachedir=$XR/var/apkg/cache|" -e "s|^admin=.*|admin=$XR/var/apkg/admin|" "$XS/conf$r"
done
xa() { APKG_ROOT=$XR "$APKG" "$@"; }
xreset() { kreset; rm -rf "${XR:?}"/var/apkg/kpkg "${XR:?}"/var/sadm/pkg "${XR:?}"/stand "${XR:?}"/sbin
    : > "$XR/var/sadm/install/contents"
    xa -c "$XS/confA" update >/dev/null 2>&1
    xa -c "$XS/confA" install kset-k ma mb mc md loader kbootset >/dev/null 2>&1
    kreset; }
xreset
grep -qx "version 1.0" "$XR/var/apkg/kpkg/md" && grep -q "^VERSION=$KB33" "$XR/var/sadm/pkg/kbootset/pkginfo" \
    && ok "the old era is installed: kset-k 1.0, ma..md 1.0, loader 3, kbootset -33" \
    || bad "old-era install" "$(ls -R "$XR/var/apkg/kpkg" 2>&1)"

# every misfit module is named before anything is fetched
xa -c "$XS/confL" update >/dev/null 2>&1
run 5 "upgrade kset-k with mc, md left at the old pin: refused (exit 5)" \
    xa -c "$XS/confL" upgrade kset-k
echo "$OUT" | grep -q "the installed module mc must be upgraded or removed with the kernel kset-k" && \
echo "$OUT" | grep -q "the installed module md must be upgraded or removed with the kernel kset-k" && \
echo "$OUT" | grep "2 installed modules would be left behind:" | grep -q " mc" && \
echo "$OUT" | grep "2 installed modules would be left behind:" | grep -q " md" && \
echo "$OUT" | grep -qx "apkg: the catalog has no kabi k46.2.0 version of: mc md" && \
echo "$OUT" | grep -qx "apkg: upgrade when the repository has them, or remove them: apkg remove mc md" && \
! echo "$OUT" | grep -q "'apkg upgrade' with no names" \
    && ok "the refusal names mc and md, then says the catalog has no kabi k46.2.0 version of them" \
    || bad "misfit listing" "$OUT"
echo "$OUT" | grep -qx "apkg: mc: kabi k46.1.0 does not match the kernel kset-k (kabi k46.2.0)" \
    && ok "... each with why (the kabi major)" || bad "misfit why" "$OUT"
[ ! -s "$SHIMLOG" ] && [ ! -s "$KLOG" ] && grep -qx "version 1.0" "$XR/var/apkg/kpkg/kset-k" \
    && ok "... and nothing ran: no pkgadd, no kbootset, kset-k still 1.0" \
    || bad "a refused set ran something" "$(cat "$SHIMLOG" "$KLOG")"

# the kernel's kbootset floor (C2-2 v6): the catalog's kbootset is not new enough
kreset
xa -c "$XS/confK" update >/dev/null 2>&1
run 5 "a kernel with kbootset=-34 and only -33 anywhere: refused (exit 5)" \
    xa -c "$XS/confK" upgrade kset-k
echo "$OUT" | grep -q "kset-k needs kbootset $KB34 or newer; $KB33 is installed and the catalog has none newer" \
    && [ ! -s "$SHIMLOG" ] && ok "it names the floor and the installed -33 (so -33 < -34), nothing ran" \
    || bad "kbootset floor refusal" "$OUT"

# -n: the set, and nothing runs
kreset
xa -c "$XS/confB" update >/dev/null 2>&1
run 0 "-n upgrade kset-k shows the whole set" xa -n -c "$XS/confB" upgrade kset-k
for m in ma mb mc md; do
    echo "$OUT" | grep -qx "with the kernel kset-k: upgrading $m 1.0 -> 2.0" || bad "-n set lacks $m" "$OUT"
done
echo "$OUT" | grep -qx "with the new kernel: upgrading loader 3 -> 4" && \
echo "$OUT" | grep -qx "with the new kernel: upgrading kbootset $KB33 -> $KB35" && [ ! -s "$SHIMLOG" ] \
    && ok "... the four modules, the loader and kbootset; no pkgadd" || bad "-n set" "$OUT $(cat "$SHIMLOG")"

# the set in one call: kbootset first, the loader, the modules, the kernel last
kreset
run 0 "upgrade kset-k brings its set and takes it (rc 0)" xa -c "$XS/confB" upgrade kset-k
ORDER=$(sed -n 's/^pkgadd .* \([A-Za-z]*\)$/\1/p' "$SHIMLOG" | tr '\n' ' ')
case "$ORDER" in
"kbootset LOADER MOD"?" MOD"?" MOD"?" MOD"?" KSETK ") ok "pkgadd order: kbootset, LOADER, the four modules, KSETK last" ;;
*) bad "set order" "$ORDER" ;;
esac
[ "$(cat "$KLOG")" = "kbootset --journal /var/kbootset/journal build
kbootset --journal /var/kbootset/journal commit" ] \
    && ok "ONE kbootset build + commit, after the last pkgadd" || bad "set trigger" "$(cat "$KLOG")"
grep -qx "version 2.0" "$XR/var/apkg/kpkg/kset-k" && grep -qx "version 2.0" "$XR/var/apkg/kpkg/md" && \
grep -qx "loader 4" "$XR/var/apkg/kpkg/LOADER" && grep -q "^VERSION=$KB35" "$XR/var/sadm/pkg/kbootset/pkginfo" \
    && ok "the records and kbootset say the new era ($KB35 meets the -34 floor)" \
    || bad "records after the set" "$(cat "$XR/var/apkg/kpkg/kset-k")"

# the floor at its boundary, on the installed path: a kernel of a later kabi
# major with kbootset=-49, the catalog's kbootset no newer than the installed
# one, so no kbootset joins the call; -48 installed is refused, -49 is enough
KB48=1.1.0.261201-48; KB49=1.1.0.261201-49
for v in $KB48 $KB49; do
    printf 'DIR /sbin\nFILE /sbin/kbootset kb-%s\n' $v \
        | python3 "$TESTS/mkds.py" "$XP/kbootset-$v.pkg" kbootset $v
done
K49=$(xk kset-k 2.0 kernel k46.2.0 $NEWPIN kernel/ksetk-2.0.pkg kbootset=$KB49)
for v in 48 49; do
    eval "kb=\$KB$v"
    xcat "$XS/repo$v" "$kb" "$K49" "$(xmods 2.0 k46.2.0 $NEWPIN 'a b c d')" 4
    mkkconf "$XS/conf$v" "file://$XS/repo$v"
    sed -i -e "s|^cachedir=.*|cachedir=$XR/var/apkg/cache|" -e "s|^admin=.*|admin=$XR/var/apkg/admin|" "$XS/conf$v"
done
xreset
xa -c "$XS/conf48" update >/dev/null 2>&1
xa -c "$XS/conf48" upgrade kbootset >/dev/null 2>&1
kreset
run 5 "a kernel with kbootset=-49, -48 installed and none newer: refused (exit 5)" \
    xa -c "$XS/conf48" upgrade kset-k
echo "$OUT" | grep -q "kset-k needs kbootset $KB49 or newer; $KB48 is installed and the catalog has none newer" \
    && [ ! -s "$SHIMLOG" ] && [ ! -s "$KLOG" ] && grep -qx "version 1.0" "$XR/var/apkg/kpkg/kset-k" \
    && ok "it names the floor -49 and the installed -48, nothing ran" \
    || bad "kbootset floor -49 against -48" "$OUT"
xa -c "$XS/conf49" update >/dev/null 2>&1
xa -c "$XS/conf49" upgrade kbootset >/dev/null 2>&1
grep -q "^VERSION=$KB49" "$XR/var/sadm/pkg/kbootset/pkginfo" || bad "kbootset -49 installed" \
    "$(cat "$XR/var/sadm/pkg/kbootset/pkginfo")"
kreset
run 0 "a kernel with kbootset=-49, exactly -49 installed: accepted (rc 0)" \
    xa -c "$XS/conf49" upgrade kset-k
! grep -q '^pkgadd .* kbootset$' "$SHIMLOG" && \
sed -n 's/^pkgadd .* \([A-Za-z]*\)$/\1/p' "$SHIMLOG" | tail -1 | grep -qx KSETK && \
grep -qx "version 2.0" "$XR/var/apkg/kpkg/kset-k" && grep -q "^VERSION=$KB49" "$XR/var/sadm/pkg/kbootset/pkginfo" \
    && ok "installed == floor is enough: no kbootset in the call, kset-k 2.0 taken" \
    || bad "kbootset floor -49 against -49" "$OUT $(cat "$SHIMLOG")"

# the compose check runs the kbootset that will compose: here the set's own
# (it joins the call, being newer), not the installed or configured one
KBOWN=1.1.0.261202-50
{
    echo '#!/bin/sh'
    echo "echo \"own \$*\" >> $KCHK"
    echo '[ "$1" = --has ] && exit 2'
    echo "echo \"kbootset: gate 0 refused: the set's own kbootset says no\""
    echo 'exit 4'
} > "$WORK/own-kb.sh"
printf 'DIR /sbin\nCOPY /sbin/kbootset %s\n' "$WORK/own-kb.sh" \
    | python3 "$TESTS/mkds.py" "$XP/kbootset-$KBOWN.pkg" kbootset $KBOWN
xcat "$XS/repoO" "$KBOWN" "$K49" "$(xmods 2.0 k46.2.0 $NEWPIN 'a b c d')" 4
mkkconf "$XS/confO" "file://$XS/repoO"
sed -i -e "s|^cachedir=.*|cachedir=$XR/var/apkg/cache|" -e "s|^admin=.*|admin=$XR/var/apkg/admin|" "$XS/confO"
xreset
xa -c "$XS/confO" update >/dev/null 2>&1
kreset
run 7 "kbootset in the set: its own binary runs the check, and refuses" xa -c "$XS/confO" upgrade kset-k
grep -qx "own --has build-check" "$KCHK" && grep -q "^own -R $XR/var/apkg/shadow\.[0-9]* --journal .* build$" "$KCHK" && \
! grep -q "^kbootset " "$KCHK" && echo "$OUT" | grep -q "the set's own kbootset says no" && \
[ ! -s "$SHIMLOG" ] && grep -qx "version 1.0" "$XR/var/apkg/kpkg/kset-k" \
    && ok "... the set's kbootset $KBOWN was asked (not the installed one); nothing installed" \
    || bad "own kbootset check" "$(cat "$KCHK"; echo "$OUT")"

# no names: every newer package, one transaction; then nothing to do
xreset
xa -c "$XS/confB" update >/dev/null 2>&1
kreset
run 0 "'apkg upgrade' with no names (rc 0)" xa -c "$XS/confB" upgrade
[ "$(grep -c '^pkgadd' "$SHIMLOG")" = 7 ] && [ "$(grep -c build "$KLOG")" = 1 ] && \
sed -n 's/^pkgadd .* \([A-Za-z]*\)$/\1/p' "$SHIMLOG" | head -1 | grep -qx kbootset && \
sed -n 's/^pkgadd .* \([A-Za-z]*\)$/\1/p' "$SHIMLOG" | tail -1 | grep -qx KSETK \
    && ok "seven pkgadds (kbootset first, KSETK last), one generation build" \
    || bad "no-name upgrade" "$OUT $(cat "$SHIMLOG")"
kreset
run 0 "'apkg upgrade' again: nothing newer" xa -c "$XS/confB" upgrade
echo "$OUT" | grep -qx "every installed package is up to date" && [ ! -s "$SHIMLOG" ] && [ ! -s "$KLOG" ] \
    && ok "it says so and runs nothing" || bad "no-name up to date" "$OUT"

# a misfit already installed (not in the call) refuses a kernel-space call
xreset
sed -i "s/^pin .*/pin gcc-other/" "$XR/var/apkg/kpkg/md"
xcat "$XS/repoM" $KB33 "$(xk kset-k 1.0 kernel k46.1.0 $PIN kernel/ksetk-1.0.pkg)" \
    "$(xmods 2.0 k46.1.0 $PIN 'a'; xmods 1.0 k46.1.0 $PIN 'b c d')" 3
mkkconf "$XS/confM" "file://$XS/repoM"
sed -i -e "s|^cachedir=.*|cachedir=$XR/var/apkg/cache|" -e "s|^admin=.*|admin=$XR/var/apkg/admin|" "$XS/confM"
xa -c "$XS/confM" update >/dev/null 2>&1
kreset
run 5 "upgrade ma while md's record has another pin: refused (exit 5)" xa -c "$XS/confM" upgrade ma
echo "$OUT" | grep -q "the installed module md does not fit the installed kernel kset-k" && \
echo "$OUT" | grep -q "1 installed module would be left behind: md" && [ ! -s "$SHIMLOG" ] \
    && ok "the installed misfit is named, nothing ran" || bad "installed misfit" "$OUT"

# a gate refusal: the old generation still boots, and apkg says what to fix
kreset
echo "build=4" > "$WORK/kb.mode"
run 7 "kbootset refuses at a gate on remove (exit 7)" xa -c "$XS/confM" remove ma
echo "$OUT" | grep -q "the installed module md does not fit the kernel kset-k: compiler pin gcc-other differs" && \
echo "$OUT" | grep -q "the generation committed before still boots" \
    && ok "the diagnosis names md and says the old generation still boots" || bad "gate diagnosis" "$OUT"
sed -i "s/^pin .*/pin $PIN/" "$XR/var/apkg/kpkg/md"
kreset
echo "build=4" > "$WORK/kb.mode"
run 7 "a gate refusal with every module fitting (exit 7)" xa -c "$XS/confM" install ma
echo "$OUT" | grep -q "every installed module fits its kernel by kabi and pin; kbootset's line above names the gate" \
    && ok "... says no module misfits and points at kbootset's line" || bad "gate diagnosis, no misfit" "$OUT"
kreset

# the catalog: kbootset= on a kernel or module row (C2-2 v7), never a loader's
xreset
xcat "$XS/repoX" $KB35 "$(xk kset-k 1.0 kernel k46.1.0 $PIN kernel/ksetk-1.0.pkg)" \
    "$(xk ma 2.0 module k46.1.0 $PIN kernel/ma-2.0.pkg kbootset=$KB34)" 3
mkkconf "$XS/confX" "file://$XS/repoX"
sed -i -e "s|^cachedir=.*|cachedir=$XR/var/apkg/cache|" -e "s|^admin=.*|admin=$XR/var/apkg/admin|" "$XS/confX"
xa -c "$XS/confX" update >/dev/null 2>&1
run 0 "info on a module row carrying kbootset=" xa -c "$XS/confX" info ma
echo "$OUT" | grep -q "Refused" && bad "kbootset= on a module refused" "$OUT" \
    || ok "a module row with kbootset= is accepted (C2-2 v7)"
kreset
run 0 "upgrade ma (kbootset=-34; -33 installed, -35 in the catalog): rc 0" \
    xa -c "$XS/confX" upgrade ma
ORDER=$(sed -n 's/^pkgadd .* \([A-Za-z]*\)$/\1/p' "$SHIMLOG" | tr '\n' ' ')
echo "$OUT" | grep -qx "with kbootset $KB34 or newer needed: upgrading kbootset $KB33 -> $KB35 first" && \
[ "$ORDER" = "kbootset MODA " ] && [ "$(grep -c build "$KLOG")" = 1 ] \
    && ok "... kbootset comes first, said so; one build" || bad "module floor brings kbootset" "$OUT $ORDER"
xreset
xcat "$XS/repoY" $KB33 "$(xk kset-k 1.0 kernel k46.1.0 $PIN kernel/ksetk-1.0.pkg)" \
    "$(xk ma 2.0 module k46.1.0 $PIN kernel/ma-2.0.pkg kbootset=$KB34)" 3
mkkconf "$XS/confY" "file://$XS/repoY"
sed -i -e "s|^cachedir=.*|cachedir=$XR/var/apkg/cache|" -e "s|^admin=.*|admin=$XR/var/apkg/admin|" "$XS/confY"
xa -c "$XS/confY" update >/dev/null 2>&1
kreset
run 5 "the same with only -33 anywhere: refused (exit 5)" xa -c "$XS/confY" upgrade ma
echo "$OUT" | grep -q "ma needs kbootset $KB34 or newer; $KB33 is installed and the catalog has none newer" && \
echo "$OUT" | grep -q "ma waits for that kbootset" && [ ! -s "$SHIMLOG" ] \
    && ok "... it names the floor; nothing ran" || bad "module floor refusal" "$OUT"
xreset
xa -c "$XS/confX" update >/dev/null 2>&1
kreset
run 0 "-f install ma takes the floor the same way (rc 0)" xa -f -c "$XS/confX" install ma
ORDER=$(sed -n 's/^pkgadd .* \([A-Za-z]*\)$/\1/p' "$SHIMLOG" | tr '\n' ' ')
[ "$ORDER" = "kbootset MODA " ] && ok "... kbootset first in an install too" || bad "install floor order" "$OUT $ORDER"
xcat "$XS/repoZ" $KB33 "$(xk kset-k 1.0 kernel k46.1.0 $PIN kernel/ksetk-1.0.pkg)" "" 3
sed -i "s|^\(#kpkg loader .*\)$|\1 kbootset=$KB34|" "$XS/repoZ/catalog"
mkkconf "$XS/confZ" "file://$XS/repoZ"
xa -c "$XS/confZ" update >/dev/null 2>&1
run 0 "info on a loader row carrying kbootset=" xa -c "$XS/confZ" info loader
echo "$OUT" | grep -q "Refused:     only a kernel or module entry may carry kbootset=" \
    && ok "a loader row with kbootset= is refused" || bad "kbootset= on a loader" "$OUT"

# an entry this apkg is too old for: !apkg=<v> on a kernel-space row, or an
# unknown mandatory key; the refusal names the remedy when the catalog has
# a newer apkg
AV=$("$APKG" version | sed 's/^apkg //')
xtoonew() {     # xtoonew <repo> <extra key> <apkg row version or ->
    xcat "$1" $KB33 "$(xk kset-k 1.0 kernel k46.1.0 $PIN kernel/ksetk-1.0.pkg)" \
        "$(xk ma 2.0 module k46.1.0 $PIN kernel/ma-2.0.pkg "$2")" 3
    [ "$3" != - ] && sed -i "2i apkg|$3|APKG|APKG-$3.pkg|00000000000000000000000000000000|1|none|application|the client" "$1/catalog"
    mkkconf "$1.conf" "file://$1"
    sed -i -e "s|^cachedir=.*|cachedir=$XR/var/apkg/cache|" -e "s|^admin=.*|admin=$XR/var/apkg/admin|" "$1.conf"
    xa -c "$1.conf" update >/dev/null 2>&1
}
xreset
xtoonew "$XS/repoN1" '!apkg=99.0' 99.0
run 0 "info on a row with !apkg=99.0" xa -c "$XS/repoN1.conf" info ma
echo "$OUT" | grep -q "Refused:     it needs apkg 99.0 (this apkg is too old for it)" \
    && ok "... refused: it needs apkg 99.0, this apkg too old" || bad "!apkg= refusal" "$OUT"
kreset
run 3 "upgrade ma with !apkg=99.0 (exit 3)" xa -c "$XS/repoN1.conf" upgrade ma
echo "$OUT" | grep -q "this apkg ($AV) is too old for ma; the catalog has apkg 99.0: run 'apkg upgrade apkg', then try again" && \
[ ! -s "$SHIMLOG" ] && ok "... names the remedy, the catalog's apkg 99.0; nothing ran" || bad "!apkg= hint" "$OUT"
kreset
run 0 "a no-name upgrade leaves it out" xa -c "$XS/repoN1.conf" upgrade
echo "$OUT" | grep -q "ma 2.0 is left out: the catalog entry is refused: it needs apkg 99.0" && \
echo "$OUT" | grep -q "run 'apkg upgrade apkg', then try again" \
    && ok "... named, with the remedy" || bad "!apkg= left out" "$OUT"
xtoonew "$XS/repoN2" '!apkg=0.0.1' -
run 0 "info on a row with !apkg=0.0.1" xa -c "$XS/repoN2.conf" info ma
echo "$OUT" | grep -q "Refused" && bad "an older !apkg= refused" "$OUT" || ok "... an older !apkg= is met"
xtoonew "$XS/repoN3" '!frobnicate=1' 99.0
kreset
run 3 "an unknown mandatory key (exit 3)" xa -c "$XS/repoN3.conf" upgrade ma
echo "$OUT" | grep -q "the catalog entry is refused: unknown mandatory key !frobnicate" && \
echo "$OUT" | grep -q "the catalog has apkg 99.0: run 'apkg upgrade apkg'" \
    && ok "... refused, and the remedy named" || bad "unknown key hint" "$OUT"
xtoonew "$XS/repoN4" '!frobnicate=1' -
kreset
run 3 "the same with no newer apkg in the catalog (exit 3)" xa -c "$XS/repoN4.conf" upgrade ma
echo "$OUT" | grep -q "this apkg ($AV) is too old for ma, and the catalog has no newer apkg" \
    && ok "... says the catalog has no newer apkg" || bad "unknown key, no newer apkg" "$OUT"

# a transaction that changes kbootset composes the generation again
xreset
xcat "$XS/repoW" $KB35 "$(xk kset-k 1.0 kernel k46.1.0 $PIN kernel/ksetk-1.0.pkg)" \
    "$(xmods 1.0 k46.1.0 $PIN 'a b c d')" 3
mkkconf "$XS/confW" "file://$XS/repoW"
sed -i -e "s|^cachedir=.*|cachedir=$XR/var/apkg/cache|" -e "s|^admin=.*|admin=$XR/var/apkg/admin|" "$XS/confW"
xa -c "$XS/confW" update >/dev/null 2>&1
kreset
run 0 "upgrade kbootset alone, kernel-space records present (rc 0)" xa -c "$XS/confW" upgrade kbootset
echo "$OUT" | grep -qx "kbootset $KB35 is installed; composing the generation with it" && \
[ "$(cat "$KLOG")" = "kbootset --journal /var/kbootset/journal build
kbootset --journal /var/kbootset/journal commit" ] \
    && ok "... one build and commit with the new kbootset" || bad "kbootset upgrade trigger" "$OUT $(cat "$KLOG")"
xreset
xa -c "$XS/confW" update >/dev/null 2>&1
mkdir -p "$XR/etc/default"; echo "bootset=manual" > "$XR/etc/default/bootset"
kreset
run 0 "the same under bootset=manual (rc 0)" xa -c "$XS/confW" upgrade kbootset
echo "$OUT" | grep -q "bootset=manual; compose the next generation" && [ ! -s "$KLOG" ] \
    && ok "... prints the commands, runs none" || bad "kbootset upgrade, manual" "$OUT $(cat "$KLOG")"
rm -f "$XR/etc/default/bootset"
run 0 "info on the kernel row with kbootset=" xa -c "$XS/confB" info kset-k
echo "$OUT" | grep -q "Refused" && bad "a kernel row with kbootset= refused" "$OUT" \
    || ok "a kernel row with kbootset= is accepted"

# --- -f against the real engine (apkg 0.3.6) ----------------------------
# The shims above log argv and succeed whatever the admin file says, so
# they hid that a same-version `-f install` handed pkgadd instance=quit,
# on which the engine quits before its same-version path ("Current
# administration does not allow ... existing instances to be
# overwritten", exit 4).  Here the host heirloom engine installs a toy
# kernel package under -R; a file of it is changed, and apkg must lay it
# again and write a record that matches it: once with -f over a record
# of the same version, once with no record at all (files a bare pkgadd
# laid).  The engine keeps its database under its own build-host var
# path relocated under -R, so <target>/var/sadm links to it.
HB=$SRC/../../heirloom/build-host/bin
if [ ! -x "$HB/pkgadd" ] || [ ! -x "$HB/pkgmk" ] || [ ! -x "$HB/pkgtrans" ]; then
    bad "the real-engine block needs the host engine: cd heirloom && ./build-host.sh"
else
    # The target root is a short temporary directory, not under $WORK: the
    # engine relocates its build-host var path under -R, and heirloom's
    # libadm/pkginfo.c builds "<pkgdir>/<pkginst>/!I-Lock!" in a 256-byte
    # buffer (rdconfig), which a deep checkout plus a deep target overruns
    # ("buffer overflow detected" in a fresh clone under a long path).
    RE=$WORK/reng; RV="$(cd "$HB/.." && pwd -P)/var/sadm"
    RT=$(mktemp -d "${TMPDIR:-/tmp}/apkg-reng.XXXXXX")
    mkdir -p "$RE/src" "$RE/spool" "$RE/repo/pkgs/kernel" "$RE/cache/c" \
        "$RT$RV/pkg" "$RT$RV/install" "$RT/var/sadm" "$RT/var/apkg"
    ln -s "$RT$RV/pkg" "$RT/var/sadm/pkg"; ln -s "$RT$RV/install" "$RT/var/sadm/install"
    echo "unix-1.0" > "$RE/src/unix"
    printf 'PKG=TOYK\nNAME=toy kernel\nARCH=m68k\nVERSION=1.0\nCATEGORY=system\n' > "$RE/pkginfo"
    RU=$(id -un); RG=$(id -gn)
    printf 'i pkginfo=%s\nd none /stand 0755 %s %s\nd none /stand/k46 0755 %s %s\nf none /stand/k46/unix=%s 0644 %s %s\n' \
        "$RE/pkginfo" "$RU" "$RG" "$RU" "$RG" "$RE/src/unix" "$RU" "$RG" > "$RE/prototype"
    RF=$RE/repo/pkgs/kernel/toyk-1.0.pkg
    "$HB/pkgmk" -o -d "$RE/spool" -f "$RE/prototype" > "$RE/pkgmk.out" 2>&1
    "$HB/pkgtrans" -s "$RE/spool" "$RF" TOYK > "$RE/pkgtrans.out" 2>&1
    printf '#apkg-catalog 1\n#ext kpkg 1\n#kpkg toyk 1.0 role=kernel line=k46 kabi=k46.1.0 pin=%s size=%s sha256=%s file=kernel/toyk-1.0.pkg\n#end kpkg\n' \
        "$PIN" "$(sizeof "$RF")" "$(sha "$RF")" > "$RE/repo/catalog"
    printf 'repo=file://%s\ncachedir=%s\npkgadd=%s\npkgrm=%s\nadmin=%s\nkbootset=%s\n' \
        "$RE/repo" "$RE/cache/c" "$HB/pkgadd" "$HB/pkgrm" "$RE/admin" \
        "$WORK/bin/kbootset-mock" > "$RE/conf"
    ra() { env -u APKG_ROOT "$APKG" -c "$RE/conf" -R "$RT" "$@"; }
    recok() {   # the record's file line is the file on disk
        grep -qx "file /stand/k46/unix $(sizeof "$RT/stand/k46/unix") $(sha "$RT/stand/k46/unix")" \
            "$RT/var/apkg/kpkg/toyk" 2>/dev/null
    }
    kreset
    ra update > /dev/null 2>&1
    run 0 "the real engine installs the toy kernel package" ra install toyk
    [ "$(cat "$RT/stand/k46/unix" 2>/dev/null)" = "unix-1.0" ] && recok \
        && ok "... its record names the installed file" \
        || bad "real-engine install" "$OUT"
    kreset
    echo changed > "$RT/stand/k46/unix"
    run 0 "-f install over a changed file of the same version (real engine)" ra -f install toyk
    [ "$(cat "$RT/stand/k46/unix")" = "unix-1.0" ] && recok \
        && ! echo "$OUT" | grep -q "does not allow" \
        && ok "... the file is laid again and the record matches it" \
        || bad "real-engine -f reinstall" "$OUT"
    kreset
    rm -f "${RT:?}/var/apkg/kpkg/toyk"
    echo changed > "$RT/stand/k46/unix"
    run 0 "install over files a bare pkgadd laid, no record (real engine)" ra install toyk
    [ "$(cat "$RT/stand/k46/unix")" = "unix-1.0" ] && recok \
        && ok "... the file is laid again and a record written" \
        || bad "real-engine install with no record" "$OUT"
    kreset
    # a real package with a notice: apkg prints none, the engine saves it
    printf 'PKG=ZNOTE\nNAME=noticed\nARCH=m68k\nVERSION=1.0\nCATEGORY=system\n' > "$RE/nt.pkginfo"
    printf 'first line of the notice\n\nlast line of the notice\n' > "$RE/nt.copyright"
    printf 'i pkginfo=%s\ni copyright=%s\nd none /znote 0755 %s %s\nf none /znote/f=%s 0644 %s %s\n' \
        "$RE/nt.pkginfo" "$RE/nt.copyright" "$RU" "$RG" "$RE/src/unix" "$RU" "$RG" > "$RE/nt.proto"
    rm -rf "${RE:?}/spool"; mkdir -p "$RE/spool"
    "$HB/pkgmk" -o -d "$RE/spool" -f "$RE/nt.proto" > "$RE/nt.out" 2>&1
    "$HB/pkgtrans" -s "$RE/spool" "$RE/repo/pkgs/znote-1.0.pkg" ZNOTE >> "$RE/nt.out" 2>&1
    { sed -n 1p "$RE/repo/catalog"
      printf 'znote|1.0|ZNOTE|znote-1.0.pkg|%s|%s|none|system|noticed\n' \
          "$(md5sum < "$RE/repo/pkgs/znote-1.0.pkg" | cut -c1-32)" "$(sizeof "$RE/repo/pkgs/znote-1.0.pkg")"
      sed 1d "$RE/repo/catalog"; } > "$RE/cat.new"
    cp "$RE/cat.new" "$RE/repo/catalog"
    ra update > /dev/null 2>&1
    run 0 "install a package with a notice (real engine, -v)" ra -v install znote
    ! echo "$OUT" | grep -q "line of the notice" && echo "$OUT" | grep -q "successful" \
        && ok "... its notice is not printed, the engine's own lines are" || bad "real-engine notice" "$OUT"
    [ -n "$(find "$RT" -path '*/ZNOTE/install/copyright' 2>/dev/null)" ] \
        && ok "... and the engine has saved it" || bad "the saved notice" "$(find "$RT" -path '*ZNOTE*' | head)"
    # by hand, with no -S: the engine's own default
    env -u APKG_ROOT "$HB/pkgrm" -n -a "$RE/admin" -R "$RT" ZNOTE > /dev/null 2>&1
    OUT=$(env -u APKG_ROOT "$HB/pkgadd" -n -a "$RE/admin" -R "$RT" -d "$RE/repo/pkgs/znote-1.0.pkg" ZNOTE 2>&1); rc=$?
    [ $rc -eq 0 ] && ! echo "$OUT" | grep -q "line of the notice" \
        && [ -n "$(find "$RT" -path '*/ZNOTE/install/copyright' 2>/dev/null)" ] \
        && [ -n "$(find "$RT" -path '*/pspool/ZNOTE/install/copyright' 2>/dev/null)" ] \
        && ok "a plain pkgadd by hand prints no notice, and saves it twice" || bad "plain pkgadd" "$OUT"
    env -u APKG_ROOT "$HB/pkgrm" -n -a "$RE/admin" -R "$RT" ZNOTE > /dev/null 2>&1
    OUT=$(env -u APKG_ROOT "$HB/pkgadd" -S -n -a "$RE/admin" -R "$RT" -d "$RE/repo/pkgs/znote-1.0.pkg" ZNOTE 2>&1); rc=$?
    [ $rc -eq 0 ] && ! echo "$OUT" | grep -q "line of the notice" \
        && ok "pkgadd -S is still accepted" || bad "pkgadd -S" "$OUT"
    rm -rf "${RT:?}"
fi

# ------------------------------------------------ -S, and the engine without it
# Any engine gets -S but the stock pkgadd, which has none: with the default
# engine gone, apkg falls back to it and leaves -S out.
EN=$WORK/en
mkdir -p "$EN/usr/apkg/bin" "$EN/usr/sbin" "$EN/etc" "$EN/var/sadm/pkg" "$EN/var/sadm/install" "$EN/var/apkg"
: > "$EN/var/sadm/install/contents"
printf 'repo=http://127.0.0.1:%s/repo\ncachedir=%s/var/apkg/cache\nadmin=%s/var/apkg/admin\nretries=0\n' \
    "$PORT" "$EN" "$EN" > "$EN/etc/apkg.conf"
EA() { APKG_ROOT=$EN "$APKG" "$@"; }
for e in usr/apkg/bin/pkgadd usr/sbin/pkgadd; do
    cat > "$EN/$e" <<EOF
#!/bin/sh
echo "$e \$*" >> $SHIMLOG
case " \$* " in *" -S "*) [ "$e" = usr/sbin/pkgadd ] && exit 1 ;; esac
exit 0
EOF
    chmod +x "$EN/$e"
done
EA update > /dev/null 2>&1
: > "$SHIMLOG"
run 0 "the engine apkg ships" EA install foo
grep -q "^usr/apkg/bin/pkgadd -n -S -a " "$SHIMLOG" && ok "... gets -S" || bad "-S" "$(cat "$SHIMLOG")"
rm -f "${EN:?}/usr/apkg/bin/pkgadd" "${EN:?}/var/apkg/cache/foo-1.0.pkg"; : > "$SHIMLOG"
run 0 "the fallback to the stock pkgadd, which refuses -S" EA install foo
grep -q "^usr/sbin/pkgadd -n -a " "$SHIMLOG" && ok "... does not get it" || bad "stock -S" "$OUT $(cat "$SHIMLOG")"
rm -rf "${EN:?}"
# ------------------------------------------------ the cache after a transaction
# in a root of their own: nothing is installed there, and the shims keep it so
CR=$WORK/cr
CC=$CR/var/apkg/cache
CCAT=$CR/var/apkg/catalog
mkdir -p "$CR/var/sadm/pkg" "$CR/var/sadm/install" "$CR/var/apkg"
: > "$CR/var/sadm/install/contents"
crconf() {  # crconf <file> <repo> <pkgadd>: as mkconf, in that root, keepcache at its default
    mkconf "$1" "$2" "$3"
    sed -i -e '/^keepcache=/d' -e "s|$ROOT/|$CR/|g" "$1"
}
crconf "$WORK/conf-nokeep" "http://127.0.0.1:$PORT/repo" "$WORK/bin/pkgadd-shim"
crconf "$WORK/conf-nokeepfail" "http://127.0.0.1:$PORT/repo" "$WORK/bin/pkgadd-fail"
crconf "$WORK/conf-medium" "file://$WORK/repo" "$WORK/bin/pkgadd-shim"
sed 's/^cachedir=.*/&\nkeepcache=1/' "$WORK/conf-nokeep" > "$WORK/conf-keep"
sed 's/^cachedir=.*/&\nkeepcache=2/' "$WORK/conf-nokeep" > "$WORK/conf-badkeep"
AC() { APKG_ROOT=$CR "$APKG" "$@"; }
CA() { AC -c "$WORK/conf-nokeep" "$@"; }
cacheempty() { [ -z "$(ls "$CC" 2>/dev/null)" ]; }
CA update >/dev/null 2>&1

rm -rf "${CC:?}"; : > "$SHIMLOG"
run 0 "install baz with the default cache policy" CA install baz
[ "$(grep -c '^pkgadd' "$SHIMLOG")" = 3 ] && cacheempty && [ -f "$CCAT" ] \
    && ok "three pkgadds, the fetched packages gone, the catalog stays" \
    || bad "cache after a good install" "$OUT $(ls "$CC")"
echo "$OUT" | grep -qx "summary: 3 of 3 packages installed" && echo "$OUT" | grep -qx "  foo 1.0" \
    && ok "several packages end in a summary" || bad "summary" "$OUT"
run 0 "install one package" CA install foo
! echo "$OUT" | grep -q "^summary:" && cacheempty \
    && ok "one package: no summary, the cache empty" || bad "single install" "$OUT"
run 0 "download keeps its file" CA download foo
[ -f "$CC/foo-1.0.pkg" ] && ok "... until an install uses it" || bad "download" "$OUT"
run 0 "-n install leaves the cache" CA -n install foo
[ -f "$CC/foo-1.0.pkg" ] && ok "... a dry run removes nothing" || bad "dry run" "$OUT"
run 0 "install after download" CA install foo
! echo "$OUT" | grep -q "^downloading" && cacheempty \
    && ok "... it uses the cached file and removes it" || bad "download then install" "$OUT"
rm -rf "${CC:?}"
run 0 "keepcache=1 install" AC -c "$WORK/conf-keep" install foo
[ -f "$CC/foo-1.0.pkg" ] && ok "keepcache=1 keeps the package" || bad "keepcache=1" "$OUT"
run 0 "a bad keepcache is not fatal" AC -c "$WORK/conf-badkeep" install foo
echo "$OUT" | grep -q "bad keepcache '2', keeping 0" && ok "... and says so" || bad "bad keepcache" "$OUT"

rm -rf "${CC:?}"
run 4 "a failed install exits 4" AC -c "$WORK/conf-nokeepfail" install baz
[ -f "$CC/foo-1.0.pkg" ] && [ -f "$CC/baz-1.1.pkg" ] \
    && ok "a failed transaction keeps what it fetched" || bad "cache after a failure" "$OUT"
echo "$OUT" | grep -qx "summary: 0 of 3 packages installed" && echo "$OUT" | grep -qx "  foo 1.0: not done" \
    && ok "... and its summary says what was not done" || bad "failure summary" "$OUT"
run 0 "the next try" CA install baz
! echo "$OUT" | grep -q "^downloading" && cacheempty \
    && ok "... uses them, then removes them" || bad "retry" "$OUT"

rm -rf "${CC:?}"
run 0 "a .Z package" CA install zpkg
cacheempty && ok "... leaves neither the .Z nor the decompressed file" || bad ".Z in the cache" "$(ls "$CC")"
AC -c "$WORK/conf-medium" update >/dev/null 2>&1
run 0 "a plain package on a medium" AC -c "$WORK/conf-medium" install foo
[ -f "$WORK/repo/pkgs/foo-1.0.pkg" ] && cacheempty && ok "... stays on the medium" || bad "medium" "$OUT"
run 0 "a .Z on a medium" AC -c "$WORK/conf-medium" install zpkg
[ -f "$WORK/repo/pkgs/zpkg-1.0.pkg.Z" ] && cacheempty \
    && ok "... stays there, its decompressed copy does not" || bad "medium .Z" "$OUT $(ls "$CC")"
CA update >/dev/null 2>&1

# recover needs the staged file while the journal stands, and not after
mkkconf "$WORK/conf-kh" "http://127.0.0.1:$PORT/krepo"
mkkconf "$WORK/conf-khfail" "http://127.0.0.1:$PORT/krepo"
sed -i '/^keepcache=/d' "$WORK/conf-kh" "$WORK/conf-khfail"
sed -i "s|^pkgadd=.*|pkgadd=$WORK/bin/pkgadd-fail|" "$WORK/conf-khfail"
"$APKG" -c "$WORK/conf-kh" update >/dev/null 2>&1
"$APKG" -c "$KCONF" remove loader >/dev/null 2>&1
rm -rf "${CACHE:?}"; kreset
run 4 "a failed kernel-space install" "$APKG" -c "$WORK/conf-khfail" install loader
[ -f "$TXN" ] && [ -n "$(ls "$CACHE" 2>/dev/null)" ] && ok "... keeps its journal and its package" || bad "kspace failure" "$OUT"
run 1 "clean refuses while a journal stands" "$APKG" -c "$WORK/conf-kh" clean
[ -n "$(ls "$CACHE" 2>/dev/null)" ] && echo "$OUT" | grep -q "apkg recover" && ok "... and leaves the package" || bad "clean with a journal" "$OUT"
run 0 "recover finishes it" "$APKG" -c "$WORK/conf-kh" recover
echo "$OUT" | grep -q "transaction finished" && [ ! -f "$TXN" ] && [ -z "$(ls "$CACHE" 2>/dev/null)" ] \
    && ok "... and then removes the package" || bad "recover and the cache" "$OUT $(ls "$CACHE")"
"$APKG" -c "$KCONF" remove loader >/dev/null 2>&1
"$APKG" -c "$KCONF" update >/dev/null 2>&1

# what apkg says stays in order with what pkgadd says, also in a log
cat > "$WORK/bin/pkgadd-say" <<EOF
#!/bin/sh
echo "PKGADD-OUTPUT"
exit 0
EOF
chmod +x "$WORK/bin/pkgadd-say"
crconf "$WORK/conf-say" "http://127.0.0.1:$PORT/repo" "$WORK/bin/pkgadd-say"
rm -rf "${CC:?}"
AC -c "$WORK/conf-say" install bar > "$WORK/say.log" 2>&1
awk '/^downloading foo/ { d = NR } /^PKGADD-OUTPUT/ && !p { p = NR } /^installed foo/ { i = NR }
     END { exit !(d && p && i && d < p && p < i) }' "$WORK/say.log" \
    && ok "redirected output keeps its order: the plan, pkgadd, the result" \
    || bad "output order" "$(cat "$WORK/say.log")"

# ------------------------------------------------ apkg clean
mkdir -p "$CC/d.pkg"
printf 12345 > "$CC/a.pkg"; printf 123 > "$CC/b.pkg.Z"; printf 12 > "$CC/c.pkg.part"
echo keep > "$CC/keep.txt"
run 0 "clean -n" CA -n clean
echo "$OUT" | grep -qx "would remove 3 package files, 10 bytes" && echo "$OUT" | grep -q "would remove $CC/a.pkg (5 bytes)" \
    && [ -f "$CC/a.pkg" ] && ok "... says what it would free and removes nothing" || bad "clean -n" "$OUT"
run 0 "clean" CA clean
echo "$OUT" | grep -qx "removed 3 package files, 10 bytes" && [ ! -e "$CC/a.pkg" ] && [ ! -e "$CC/b.pkg.Z" ] && \
[ ! -e "$CC/c.pkg.part" ] && ok "... takes the package files and says how much" || bad "clean" "$OUT"
[ -f "$CC/keep.txt" ] && [ -d "$CC/d.pkg" ] && [ -f "$CCAT" ] \
    && ok "... and nothing else: another file, a directory, the catalog" || bad "clean took too much" "$(ls "$CC")"
run 0 "clean again" CA clean
echo "$OUT" | grep -qx "the cache holds no package files" && ok "... says the cache holds none" || bad "clean again" "$OUT"
rm -rf "${CC:?}"
run 0 "clean with no cache directory" CA clean

# ------------------------------------------------ apkg licence
SADM=$CR/var/sadm/pkg
mkdir -p "$SADM/LICX/install" "$SADM/LICY" "$SADM/FOO/install"
printf 'PKG=LICX\nVERSION=1.0\n' > "$SADM/LICX/pkginfo"
printf 'PKG=LICY\nVERSION=1.0\n' > "$SADM/LICY/pkginfo"
printf 'PKG=FOO\nVERSION=1.0\n' > "$SADM/FOO/pkginfo"
echo "the notice of licx" > "$SADM/LICX/install/copyright"
echo "the notice of foo" > "$SADM/FOO/install/copyright"
cat >> "$CR/var/sadm/install/contents" <<EOF
/opt/doc/licx/LICENSE f none 0644 root sys 1 2 3 LICX
/opt/doc/licx/LICENSE.other f none 0644 root sys 1 2 3 LICX2
/opt/doc/licx/README f none 0644 root sys 1 2 3 LICX
/opt/doc/shared/COPYING f none 0644 root sys 1 2 3 OTHER LICX
EOF
run 0 "licence prints the saved notice" CA licence LICX
echo "$OUT" | grep -qx "the notice of licx" && echo "$OUT" | grep -qx "licence file: /opt/doc/licx/LICENSE" \
    && echo "$OUT" | grep -qx "licence file: /opt/doc/shared/COPYING" \
    && ! echo "$OUT" | grep -q "LICENSE.other\|README" \
    && ok "... and names this package's licence files, no other's" || bad "licence" "$OUT"
run 0 "licence takes a catalog name" CA licence foo
echo "$OUT" | grep -qx "the notice of foo" && ok "... through its pkginst" || bad "licence by name" "$OUT"
run 0 "the other spelling" CA license LICX
mkdir -p "$SADM/FOO/install"; printf 'PKG=FOO\nVERSION=1.0\n' > "$SADM/FOO/pkginfo"; echo n > "$SADM/FOO/install/copyright"
run 0 "one package with a notice" CA -f install foo
echo "$OUT" | grep -qx "licence notice: apkg licence foo" && ok "... says how to read it" || bad "single notice line" "$OUT"
run 0 "a package with neither" CA licence LICY
echo "$OUT" | grep -qx "LICY carries no licence notice and lists no licence file" && ok "... says so" || bad "no notice" "$OUT"
run 1 "licence of a package not installed" CA licence nosuchpkg
run 1 "licence without a name" CA licence

# a summary names the notices when a package left one (FOO is installed here)
run 0 "a summary with a notice" CA -f install foo bar
echo "$OUT" | grep -qx "licence notices: apkg licence <name>" && ok "... says how to read it" || bad "notice hint" "$OUT"
echo "$OUT" | grep -qx "  foo 1.0 -> 1.0" && ok "... and what it replaced" || bad "summary from" "$OUT"
rm -rf "${SADM:?}/LICX" "${SADM:?}/LICY" "${SADM:?}/FOO"

# versions: a point after a build number sorts after it and before the next
cc -I"$SRC" -o "$WORK/vercmp-driver" "$TESTS/vercmp-driver.c" "$SRC/vercmp.c" 2>/dev/null
for t in "k46.1.4.261103-62.1 k46.1.4.261103-62 1" "k46.1.4.261103-62 k46.1.4.261103-62.1 -1" \
         "k46.1.4.261103-62.1 k46.1.4.261103-63 -1" "0.3.10 0.3.9 1" "1.2 1.2.0 0"; do
    set -- $t
    [ "$("$WORK/vercmp-driver" "$1" "$2")" = "$3" ] && ok "vercmp $1 $2 is $3" \
        || bad "vercmp $1 $2" "$("$WORK/vercmp-driver" "$1" "$2")"
done

# ------------------------------------------------ a refused upgrade says what it did
xreset
xa -c "$XS/confL" update >/dev/null 2>&1
run 5 "no names, a misfit in the set: refused" xa -c "$XS/confL" upgrade
[ "$(echo "$OUT" | grep -c 'nothing was changed')" = 1 ] && [ ! -s "$SHIMLOG" ] \
    && ok "... 'nothing was changed', once, and no pkgadd" || bad "no-name refusal" "$OUT"
echo "$OUT" | grep -qx "apkg: these have no part in that and can go by name: apkg upgrade kbootset loader" \
    && ok "... and what can go by name is named, the loader too" || bad "by-name hint" "$OUT"
echo "$OUT" | grep -qx "apkg: left out: the kernel set refused above: ma mb kset-k" \
    && ok "... and the kernel and its fitting modules are named as left out" || bad "left-out line" "$OUT"
echo "$OUT" | grep -qx "apkg: the catalog has no kabi k46.2.0 version of: mc md" && \
! echo "$OUT" | grep -q "'apkg upgrade' with no names" \
    && ok "... no-name upgrade: the missing versions are named, and it is not told to run itself" \
    || bad "no-name misfit advice" "$OUT"
run 5 "the same by name" xa -c "$XS/confL" upgrade kset-k
echo "$OUT" | grep -q "nothing was changed" && ! echo "$OUT" | grep -q "can go by name" \
    && ok "... says the same, without the hint" || bad "named refusal" "$OUT"
kreset
xcat "$XS/repoN" $KB33 "$(xk kset-k 1.0 kernel k46.1.0 $PIN kernel/ksetk-1.0.pkg)" \
    "$(xmods 2.0 k46.2.0 $NEWPIN 'a'; xmods 1.0 k46.1.0 $PIN 'b c d')" 3
xcat "$XS/repoR" $KB35 "$(xk kset-k 1.0 kernel k46.1.0 $PIN kernel/ksetk-1.0.pkg)" \
    "$(xk ma 2.0 module k46.1.0 $PIN kernel/ma-2.0.pkg !future=1; xmods 1.0 k46.1.0 $PIN 'b c d')" 3
xcat "$XS/repoS" $KB33 "$(xk kset-k 1.0 kernel k46.1.0 $PIN kernel/ksetk-1.0.pkg)" \
    "$(xk ma 2.0 module k46.1.0 $PIN kernel/ma-2.0.pkg !future=1; xmods 1.0 k46.1.0 $PIN 'b c d')" 3
for r in N R S; do
    mkkconf "$XS/conf$r" "file://$XS/repo$r"
    sed -i -e "s|^cachedir=.*|cachedir=$XR/var/apkg/cache|" -e "s|^admin=.*|admin=$XR/var/apkg/admin|" "$XS/conf$r"
done
xa -c "$XS/confN" update >/dev/null 2>&1
run 5 "a module newer than its kernel, no names: refused" xa -c "$XS/confN" upgrade
echo "$OUT" | grep -q "does not match the kernel" && echo "$OUT" | grep -q "nothing was changed" \
    && ! echo "$OUT" | grep -q "can go by name" && [ ! -s "$SHIMLOG" ] \
    && ok "... 'nothing was changed', and no hint with no userland in it" || bad "module refusal" "$OUT"
xa -c "$XS/confR" update >/dev/null 2>&1
kreset
run 0 "a refused entry and a good one, no names" xa -c "$XS/confR" upgrade
echo "$OUT" | grep -q "apkg: ma 2.0 is left out: the catalog entry is refused:" && \
grep -q '^pkgadd .* kbootset$' "$SHIMLOG" && ! grep -q 'MODA' "$SHIMLOG" \
    && ok "... the refused one is named and left out, the other goes" || bad "left out" "$OUT $(cat "$SHIMLOG")"
xa -c "$XS/confS" update >/dev/null 2>&1
xreset
xa -c "$XS/confS" update >/dev/null 2>&1
kreset
run 0 "only a refused entry is newer" xa -c "$XS/confS" upgrade
echo "$OUT" | grep -qx "no other installed package has a newer version" && [ ! -s "$SHIMLOG" ] \
    && ok "... it does not say everything is up to date" || bad "only refused" "$OUT"

# ------------------------------------------------ a module the catalog has, not named (0.3.20)
# install of another kernel package of the line does not bring the
# modules: the ones the catalog has a fitting version of keep the old
# advice, the ones it has none of are named with the kabi
xds kernel/ksetj-2.0.pkg KSETJ 2.0 ksetjunix
xcat "$XS/repoJ" $KB35 "$(xk kset-j 2.0 kernel k46.2.0 $NEWPIN kernel/ksetj-2.0.pkg)" \
    "$(xmods 2.0 k46.2.0 $NEWPIN 'a b'; xmods 1.0 k46.1.0 $PIN 'c d')" 4
mkkconf "$XS/confJ" "file://$XS/repoJ"
sed -i -e "s|^cachedir=.*|cachedir=$XR/var/apkg/cache|" -e "s|^admin=.*|admin=$XR/var/apkg/admin|" "$XS/confJ"
xreset
xa -c "$XS/confJ" update >/dev/null 2>&1
kreset
run 5 "install another kernel of the line over four old modules: refused" xa -c "$XS/confJ" install kset-j
echo "$OUT" | grep -Eqx "apkg: the catalog has no kabi k46.2.0 version of: (mc md|md mc)" && \
echo "$OUT" | grep -Eqx "apkg: upgrade when the repository has them, or remove them: apkg remove (mc md|md mc)" \
    && ok "... the modules with no fitting version are named with the kabi" || bad "no-fit advice" "$OUT"
echo "$OUT" | grep -Eqx "apkg: upgrade them in the same call when the catalog has a version that fits \('apkg upgrade' with no names takes every newer package\), or 'apkg remove' them: (ma mb|mb ma)" \
    && ok "... the ones it has a fitting version of keep the advice to name them" || bad "fit advice" "$OUT"
[ ! -s "$SHIMLOG" ] && [ ! -s "$KLOG" ] && ok "... and nothing ran" || bad "install refusal ran" "$(cat "$SHIMLOG" "$KLOG")"

# ------------------------------------------------ remove: several names, one transaction (0.3.20)
xreset
run 0 "remove three modules in one call" xa -c "$XS/confA" remove ma mb mc
[ "$(grep -c '^pkgrm' "$SHIMLOG")" = 3 ] && [ "$(grep -c . "$KLOG")" = 2 ] && \
sed -n 1p "$KLOG" | grep -q " build$" && sed -n 2p "$KLOG" | grep -q " commit$" \
    && ok "... three pkgrm, then ONE kbootset build + commit" || bad "multi remove calls" "$(cat "$SHIMLOG" "$KLOG")"
[ "$(grep -c '^pkgrm .*-n -E -a ' "$SHIMLOG")" = 3 ] \
    && ok "... each kernel-space pkgrm gets -E (0.3.32)" || bad "multi remove -E" "$(cat "$SHIMLOG")"
echo "$OUT" | grep -q "kernel space: 3 packages in this transaction" && \
[ "$(echo "$OUT" | grep -c '^removed MOD[ABC]$')" = 3 ] && \
[ "$(echo "$OUT" | grep -c '^apkg: generation 7 committed')" = 1 ] \
    && ok "... it says three packages, removes each, and one generation" || bad "multi remove output" "$OUT"
[ ! -f "$XR/var/apkg/kpkg/ma" ] && [ ! -f "$XR/var/apkg/kpkg/mb" ] && [ ! -f "$XR/var/apkg/kpkg/mc" ] && \
[ -f "$XR/var/apkg/kpkg/md" ] && [ ! -f "$XR/var/apkg/txn" ] \
    && ok "... the three records are gone, md stays, the journal is cleared" \
    || bad "multi remove records" "$(ls "$XR/var/apkg/kpkg" "$XR/var/apkg")"
xreset
run 1 "remove with one name not installed: refused" xa -c "$XS/confA" remove ma nosuch mb
echo "$OUT" | grep -qx "apkg: nosuch (pkginst nosuch) is not installed" && \
echo "$OUT" | grep -qx "apkg: nothing was removed" && [ ! -s "$SHIMLOG" ] && [ ! -s "$KLOG" ] && \
[ ! -s "$KCHK" ] && [ -f "$XR/var/apkg/kpkg/ma" ] && [ -f "$XR/var/apkg/kpkg/mb" ] && [ ! -f "$XR/var/apkg/txn" ] \
    && ok "... it names the name, says nothing was removed, and nothing ran" \
    || bad "refused name" "$OUT $(cat "$SHIMLOG" "$KLOG")"
echo "APKG_ESSENTIAL=yes" >> "$XR/var/sadm/pkg/MODB/pkginfo"
run 5 "remove with an essential package among the names: refused" xa -c "$XS/confA" remove ma mb mc
echo "$OUT" | grep -q "mb (pkginst MODB) is essential" && echo "$OUT" | grep -qx "apkg: nothing was removed" && \
[ ! -s "$SHIMLOG" ] && [ ! -s "$KLOG" ] && [ -f "$XR/var/apkg/kpkg/ma" ] \
    && ok "... nothing is removed, the others neither" || bad "essential among names" "$OUT"
run 1 "every refused name is named, before anything" xa -c "$XS/confA" remove nosuch mb
echo "$OUT" | grep -q "nosuch (pkginst nosuch) is not installed" && echo "$OUT" | grep -q "mb (pkginst MODB) is essential" \
    && ok "... both refusals are said (the first one's exit code)" || bad "two refusals" "$OUT"
xreset
echo "build=4" > "$WORK/kc.mode"
echo "kbootset: gate 3 refused: the root-class set has no module for the root disk's controller zorro:0202:54 (card 0)" > "$WORK/kc.line"
run 7 "remove the root controller's module with two others: the compose check refuses" \
    xa -c "$XS/confA" remove ma mb mc
echo "$OUT" | grep -qx "kbootset: gate 3 refused: the root-class set has no module for the root disk's controller zorro:0202:54 (card 0)" && \
echo "$OUT" | grep -q "the compose check refused this set (kbootset build, status 4): nothing was removed" && \
[ ! -s "$SHIMLOG" ] && [ ! -s "$KLOG" ] && [ -f "$XR/var/apkg/kpkg/ma" ] && [ -f "$XR/var/apkg/kpkg/mc" ] && \
[ ! -f "$XR/var/apkg/txn" ] \
    && ok "... kbootset's line, 'nothing was removed', no pkgrm, records kept" \
    || bad "root module removal" "$OUT $(cat "$SHIMLOG" "$KLOG")"
grep -c . "$WORK/kc.records" | grep -qx 3 && ! grep -qx "ma\|mb\|mc" "$WORK/kc.records" \
    && ok "... the check composed the set without all three" || bad "shadow records" "$(cat "$WORK/kc.records")"
xreset
run 0 "remove --purge with two names" xa -c "$XS/confA" remove --purge ma mb
[ "$(grep -c '^pkgrm' "$SHIMLOG")" = 2 ] && [ "$(grep -c . "$KLOG")" = 2 ] && \
echo "$OUT" | grep -qx "removed MODA" && echo "$OUT" | grep -qx "removed MODB" && \
! echo "$OUT" | grep -q "^purged" && [ ! -f "$XR/var/apkg/kpkg/ma" ] \
    && ok "... one transaction; kernel space has no config files to purge" || bad "purge two" "$OUT"

# ------------------------------------------------ the compose check's warnings reach the user (0.3.20)
# kbootset build --check at status 0 may say more than its outcome line
# (C2-4 §22: a root record that names another card): every such line is
# shown whole, before anything is removed or installed; the outcome line
# is not
xreset
echo yes > "$WORK/kc.has"
echo "kbootset: warning: before the outcome, the root record names card 1" > "$WORK/kc.pre"
LONG="kbootset: warning: the root record \"zorro:0202:54 c0d6s0\" names card 0, but the mounted root c8d0s0 is on card 1 (mobo:a3000-wd): $(printf 'x%.0s' $(seq 1 1400)) end"
printf '%s\n' "$LONG" > "$WORK/kc.warn"
run 0 "remove with a kbootset that warns at status 0" xa -c "$XS/confA" remove md
echo "$OUT" | grep -qxF "$LONG" && \
echo "$OUT" | grep -qx "kbootset: warning: before the outcome, the root record names card 1" \
    && ok "... both warning lines are shown, the long one whole ($(printf '%s' "$LONG" | wc -c) bytes)" \
    || bad "warnings not shown" "$OUT"
! echo "$OUT" | grep -q "would commit" \
    && ok "... the outcome line is not" || bad "outcome shown" "$OUT"
w=$(echo "$OUT" | grep -n "end$" | cut -d: -f1); r=$(echo "$OUT" | grep -n "^removed MODD" | cut -d: -f1)
[ -n "$w" ] && [ -n "$r" ] && [ "$w" -lt "$r" ] \
    && ok "... before the package is removed" || bad "warning order" "$OUT"
OUT=$(xa -v -c "$XS/confA" remove mc 2>&1)
[ "$(echo "$OUT" | grep -c "before the outcome")" = 1 ] \
    && ok "... with -v it is passed through once, not twice" || bad "-v warning twice" "$OUT"
xreset
xa -c "$XS/confM" update >/dev/null 2>&1
kreset
echo "kbootset: warning: the default generation is on trial" > "$WORK/kc.warn"
run 0 "upgrade with a kbootset that warns at status 0 (plain build)" xa -c "$XS/confM" upgrade ma
w=$(echo "$OUT" | grep -n "^kbootset: warning: the default generation is on trial$" | cut -d: -f1)
c=$(echo "$OUT" | grep -n "^apkg: generation 7 committed" | cut -d: -f1)
[ -n "$w" ] && [ -n "$c" ] && [ "$w" -lt "$c" ] && ! echo "$OUT" | grep -q "generation 8 built" \
    && ok "... the warning is shown before the commit, the outcome line is not" || bad "upgrade warning" "$OUT"
kreset

# ------------------------------------------------ the commit's warnings are not its outcome (C2-4 §21, §23)
# kbootset -52 prints card-numbers lines (and §22's root-record warning)
# AFTER the commit's outcome line: they are shown, and apkg still repeats
# the outcome, not the last line
xreset
CARD="kbootset: card numbers change: /etc/vfstab /home /dev/dsk/ced0s4: mobo:a3000-wd unit 6 now, nothing with this generation; mobo:a3000-wd unit 6 is /dev/dsk/c6d0s4 then (a4091 leaves: zorro:0202:54 no longer driven)"
{ echo "$CARD"; echo "kbootset: warning: the root record names card 1"; } > "$WORK/kb.warn"
cp "$WORK/kb.warn" "$WORK/kc.warn"
run 0 "remove with a kbootset that prints card-numbers lines at build check and commit" xa -c "$XS/confA" remove md
echo "$OUT" | grep -qx "apkg: generation 7 committed; power-cycle to boot it" && \
! echo "$OUT" | grep -q "^apkg: card numbers\|^apkg: warning" \
    && ok "... apkg repeats the commit's outcome line, not the warning after it" || bad "outcome after warnings" "$OUT"
[ "$(echo "$OUT" | grep -cxF "$CARD")" = 1 ] && \
[ "$(echo "$OUT" | grep -cx "kbootset: warning: the root record names card 1")" = 2 ] \
    && ok "... the card-numbers line is shown once (the commit's equals the check's), the other warning twice" \
    || bad "card line" "$OUT"
kreset

# ------------------------------------------------ a card line is shown once (0.3.23)
# the trigger's build and commit hold back a card-numbers line only when the
# very same line, byte for byte, came from this transaction's check; with -v
# every line is passed through as it comes
C1="kbootset: card numbers change: /etc/vfstab / /dev/dsk/ced0s1: mobo:a3000-wd unit 6 now, nothing with this generation; mobo:a3000-wd unit 6 is /dev/dsk/c6d0s1 then (a4091 leaves: zorro:0202:54 no longer driven)"
C2="kbootset: card numbers change: /etc/vfstab /home /dev/rdsk/ced0s4: mobo:a3000-wd unit 6 now, nothing with this generation; mobo:a3000-wd unit 6 is /dev/rdsk/c6d0s4 then (a4091 leaves: zorro:0202:54 no longer driven; $(printf 'y%.0s' $(seq 1 1300)) end)"
C2X="kbootset: card numbers change: /etc/vfstab /home /dev/rdsk/ced0s4: mobo:a3000-wd unit 6 now, nothing with this generation; mobo:a3000-wd unit 6 is /dev/rdsk/c6d0s4 then (a4091 leaves: zorro:0202:54 no longer driven; $(printf 'y%.0s' $(seq 1 1300)) end) "
xreset
printf '%s\n%s\n' "$C1" "$C2" > "$WORK/kc.warn"; cp "$WORK/kc.warn" "$WORK/kbb.warn"; cp "$WORK/kc.warn" "$WORK/kb.warn"
run 0 "check, build and commit print the same card lines" xa -c "$XS/confA" remove md
c=$(echo "$OUT" | grep -n "^apkg: generation 7 committed" | cut -d: -f1)
w=$(echo "$OUT" | grep -nxF "$C2" | cut -d: -f1); r=$(echo "$OUT" | grep -n "^removed MODD" | cut -d: -f1)
[ "$(echo "$OUT" | grep -cxF "$C1")" = 1 ] && [ "$(echo "$OUT" | grep -cxF "$C2")" = 1 ] && \
[ -n "$w" ] && [ -n "$r" ] && [ "$w" -lt "$r" ] && [ -n "$c" ] \
    && ok "... each is shown once, from the check, the long one ($(printf '%s' "$C2" | wc -c) bytes) whole" \
    || bad "card lines once" "$OUT"
[ "$(echo "$OUT" | grep '^apkg: ' | tail -1)" = "apkg: generation 7 committed; power-cycle to boot it" ] \
    && ok "... and apkg's own last line is the commit's outcome" || bad "outcome" "$OUT"
xreset
printf '%s\n%s\n' "$C1" "$C2" > "$WORK/kc.warn"; cp "$WORK/kc.warn" "$WORK/kbb.warn"
printf '%s\n%s\n' "$C1" "$C2X" > "$WORK/kb.warn"
run 0 "the commit prints one card line that differs by a byte" xa -c "$XS/confA" remove md
[ "$(echo "$OUT" | grep -cxF "$C1")" = 1 ] && [ "$(echo "$OUT" | grep -cxF "$C2")" = 1 ] && \
[ "$(echo "$OUT" | grep -cxF "$C2X")" = 1 ] \
    && ok "... the differing line is shown at the commit, the equal ones are not shown again" \
    || bad "differing card line" "$OUT"
c=$(echo "$OUT" | grep -n "^kbootset: generation 7 committed" | cut -d: -f1)
w=$(echo "$OUT" | grep -nxF "$C2X" | cut -d: -f1)
[ -n "$c" ] && [ -n "$w" ] && [ "$c" -lt "$w" ] && ok "... after the commit's outcome line" || bad "differing order" "$OUT"
xreset
printf '%s\n%s\n' "$C1" "$C2" > "$WORK/kc.warn"; cp "$WORK/kc.warn" "$WORK/kbb.warn"; cp "$WORK/kc.warn" "$WORK/kb.warn"
OUT=$(xa -v -c "$XS/confA" remove md 2>&1)
[ "$(echo "$OUT" | grep -cxF "$C1")" = 3 ] && [ "$(echo "$OUT" | grep -cxF "$C2")" = 3 ] \
    && ok "... with -v each is passed through as it comes: check, build and commit" || bad "-v card lines" "$OUT"
xreset
echo build=1 > "$WORK/kb.mode"
xa -c "$XS/confA" remove md >/dev/null 2>&1
grep -q "^state installed$" "$XR/var/apkg/txn" 2>/dev/null \
    && ok "a failed build leaves the trigger owed" || bad "no journal" "$(ls "$XR/var/apkg")"
kreset
echo "$C1" > "$WORK/kbb.warn"; echo "$C1" > "$WORK/kb.warn"
run 0 "apkg recover: the trigger runs with no check before it" xa -c "$XS/confA" recover
b=$(echo "$OUT" | grep -n "^kbootset: generation 7 built" | cut -d: -f1)
w=$(echo "$OUT" | grep -nxF "$C1" | head -1 | cut -d: -f1)
[ "$(echo "$OUT" | grep -cxF "$C1")" = 2 ] && [ ! -s "$KCHK" ] && [ -n "$b" ] && [ -n "$w" ] && [ "$b" -lt "$w" ] \
    && ok "... the card line is shown from the build (and the commit): nothing to hold it back" \
    || bad "no check" "$OUT $(cat "$KCHK")"
kreset

# ------------------------------------------------ the shadow carries /etc/vfstab (0.3.22)
# kbootset's card numbers check (C2-4 v38 §23) reads <root>/etc/vfstab:
# without it in the shadow, the check saw no names and said nothing
xreset
printf '/dev/dsk/ced0s1\t/dev/rdsk/ced0s1\t/\tufs\t1\tno\t-\n' > "$XR/etc/vfstab"
run 0 "a remove with /etc/vfstab on the target" xa -c "$XS/confA" remove md
grep -qx "./etc/vfstab" "$WORK/kc.files" && cmp -s "$XR/etc/vfstab" "$WORK/kc.vfstab" \
    && ok "... the compose check's shadow holds a copy of /etc/vfstab" || bad "shadow vfstab" "$(cat "$WORK/kc.files")"
rm -f "$XR/etc/vfstab"
kreset

# ------------------------------------------------ a kernel's kabi-min= (0.3.26)
# C2-2: the lowest module kabi minor a kernel takes, kbootset gate 2's
# floor.  On the old era (kset-k 1.0 and ma..md 1.0 at k46.1.0): kset-k
# 1.5 at k46.1.1 with kabi-min=k46.1.1.  A k46.1.0 module fits it by kabi
# alone, so only the floor refuses one -- before anything is laid.
xds kernel/ksetk-1.5f.pkg KSETK 1.5 ksetunix
for m in a b c d; do xds kernel/m$m-1.5.pkg MOD$(echo $m | tr a-d A-D) 1.5 mod$m; done
KFLOOR=$(xk kset-k 1.5 kernel k46.1.1 $PIN kernel/ksetk-1.5f.pkg kabi-min=k46.1.1)
KNOFL=$(xk kset-k 1.5 kernel k46.1.1 $PIN kernel/ksetk-1.5f.pkg)
xcat "$XS/repoF1" $KB33 "$KFLOOR" "$(xmods 1.5 k46.1.1 $PIN 'a b c d')" 3
xcat "$XS/repoF2" $KB33 "$KFLOOR" "$(xmods 1.5 k46.1.1 $PIN 'a b'; xmods 1.0 k46.1.0 $PIN 'c d')" 3
xcat "$XS/repoF3" $KB33 "$KNOFL" "$(xmods 1.5 k46.1.1 $PIN 'a b'; xmods 1.0 k46.1.0 $PIN 'c d')" 3
xcat "$XS/repoF4" $KB33 "$(xk kset-k 1.5 kernel k46.1.1 $PIN kernel/ksetk-1.5f.pkg kabi-min=k46.1.2)
$(xk kset-j 1.5 kernel k46.1.1 $PIN kernel/ksetk-1.5f.pkg kabi-min=k30.1.1)
$(xk kset-i 1.5 kernel k46.1.1 $PIN kernel/ksetk-1.5f.pkg "kabi-min=k46.1.0 kabi-min=k46.1.0")" \
    "$(xk ma 1.5 module k46.1.1 $PIN kernel/ma-1.5.pkg kabi-min=k46.1.1)" 3
for r in F1 F2 F3 F4; do
    mkkconf "$XS/conf$r" "file://$XS/repo$r"
    sed -i -e "s|^cachedir=.*|cachedir=$XR/var/apkg/cache|" -e "s|^admin=.*|admin=$XR/var/apkg/admin|" "$XS/conf$r"
done
xa -c "$XS/confF4" update >/dev/null 2>&1
OUT=$(for n in kset-k ma kset-j kset-i; do xa -c "$XS/confF4" info $n 2>&1; done)
echo "$OUT" | grep -q "Refused:     kabi-min is not a tag of the entry's kabi at or below it k46.1.2" \
    && echo "$OUT" | grep -q "Refused:     kabi-min is not a tag of the entry's kabi at or below it k30.1.1" \
    && echo "$OUT" | grep -q "Refused:     only a kernel entry may carry kabi-min=" \
    && echo "$OUT" | grep -q "Refused:     duplicate key kabi-min" \
    && ok "kabi-min above the kabi, of another family, twice, or on a module row refuses the entry" \
    || bad "kabi-min parser" "$OUT"

xreset; xa -c "$XS/confF1" update >/dev/null 2>&1
run 0 "-n upgrade kset-k (kabi-min=k46.1.1): ma..md 1.5 come along" xa -c "$XS/confF1" -n upgrade kset-k
n=0; for m in A B C D; do echo "$OUT" | grep -q "would run: .*m$(echo $m | tr A-D a-d)-1.5.pkg MOD$m$" && n=$((n+1)); done
echo "$OUT" | grep -q "would run: .*ksetk-1.5f.pkg KSETK$" && [ $n = 4 ] && ! echo "$OUT" | grep -q floor \
    && ok "  ... the kernel and its four modules in one plan" || bad "floor with fitting modules" "$OUT"

xreset; xa -c "$XS/confF2" update >/dev/null 2>&1
run 5 "upgrade kset-k: mc, md have no version at the floor (exit 5)" xa -c "$XS/confF2" upgrade kset-k
echo "$OUT" | grep -qx "apkg: mc: built for kabi k46.1.0, below the kernel kset-k's floor kabi-min k46.1.1: upgrade its package" \
    && echo "$OUT" | grep -qx "apkg: md: built for kabi k46.1.0, below the kernel kset-k's floor kabi-min k46.1.1: upgrade its package" \
    && ok "  ... each named in kbootset gate 2's words" || bad "floor refusal text" "$OUT"
[ ! -s "$SHIMLOG" ] && [ ! -s "$KLOG" ] && [ ! -f "$XR/var/apkg/txn" ] && grep -qx "version 1.0" "$XR/var/apkg/kpkg/kset-k" \
    && ok "  ... before anything is laid: no pkgadd, no build, no journal, kset-k 1.0 stays" \
    || bad "floor refusal laid something" "$(cat "$SHIMLOG" "$KLOG")"
run 5 "  ... -n says the same" xa -c "$XS/confF2" -n upgrade kset-k
xa -c "$XS/confF3" update >/dev/null 2>&1
run 0 "the same catalog without kabi-min: mc, md (k46.1.0) fit k46.1.1" xa -c "$XS/confF3" -n upgrade kset-k

xreset; xa -c "$XS/confF1" update >/dev/null 2>&1
xa -c "$XS/confF1" upgrade kset-k >/dev/null 2>&1
grep -qx "version 1.5" "$XR/var/apkg/kpkg/kset-k" && grep -qx "version 1.5" "$XR/var/apkg/kpkg/mc" \
    && ok "kset-k 1.5 and its modules installed" || bad "F1 upgrade" "$(cat "$XR/var/apkg/kpkg/kset-k")"
xa -c "$XS/confF2" update >/dev/null 2>&1; kreset
run 5 "the installed kernel's floor refuses a k46.1.0 module laid over it" xa -c "$XS/confF2" -f install mc
echo "$OUT" | grep -qx "apkg: mc: built for kabi k46.1.0, below the kernel kset-k's floor kabi-min k46.1.1: upgrade its package" \
    && [ ! -s "$SHIMLOG" ] && ok "  ... from the catalog entry of the installed version" || bad "installed floor" "$OUT"
xreset

# ------------------------------------------------ a kernel-space row's !deps= (0.3.26)
# C2-2 §1.5: a #kpkg row names the ordinary packages it needs, with floors,
# in the deps field's form.  An installed one below a floor joins the
# transaction before kernel space (said, and in the -n plan); a floor the
# catalog cannot meet refuses it before anything is laid; the record keeps
# the floors (its deps line), so removing the package, or laying it below
# one, is refused naming the kernel.  Old era plus amix-base 1.0-43.
for v in 1.0-43 1.0-45 1.0-46; do
    printf 'DIR /etc\nFILE /etc/amigaux-base base-%s\n' $v | python3 "$TESTS/mkds.py" "$XP/amixbase-$v.pkg" AMXBASE $v
done
zcat() {    # zcat <name> <amix-base version> <kernel lines>: repo and conf $XS/repo<name>, $XS/conf<name>
    xcat "$XS/repo$1" $KB33 "$3" "$(xmods 1.0 k46.1.0 $PIN 'a b c d')" 3
    { head -n 2 "$XS/repo$1/catalog"
      echo "amix-base|$2|AMXBASE|amixbase-$2.pkg|$(md5of "$XP/amixbase-$2.pkg")|$(sizeof "$XP/amixbase-$2.pkg")|none|system|the base system"
      tail -n +3 "$XS/repo$1/catalog"; } > "$XS/repo$1/catalog.new"
    mv "$XS/repo$1/catalog.new" "$XS/repo$1/catalog"
    mkkconf "$XS/conf$1" "file://$XS/repo$1"
    sed -i -e "s|^cachedir=.*|cachedir=$XR/var/apkg/cache|" -e "s|^admin=.*|admin=$XR/var/apkg/admin|" "$XS/conf$1"
}
KDEPS=$(xk kset-k 1.5 kernel k46.1.0 $PIN kernel/ksetk-1.5f.pkg '!deps=amix-base>=1.0-46')
zcat Z43 1.0-43 "$(xk kset-k 1.0 kernel k46.1.0 $PIN kernel/ksetk-1.0.pkg)"
zcat Z45 1.0-45 "$KDEPS"
zcat Z46 1.0-46 "$KDEPS"
zcat ZP 1.0-46 "$(xk kset-k 1.5 kernel k46.1.0 $PIN kernel/ksetk-1.5f.pkg '!deps=amix-base>=')
$(xk kset-j 1.5 kernel k46.1.0 $PIN kernel/ksetk-1.5f.pkg '!deps=amix-base !deps=amix-base')
$(xk kset-i 1.5 kernel k46.1.0 $PIN kernel/ksetk-1.5f.pkg '!deps=amix-base>=1.0-46,kbootset')"
xa -c "$XS/confZP" update >/dev/null 2>&1
OUT=$(for n in kset-k kset-j kset-i; do xa -c "$XS/confZP" info $n 2>&1; done)
echo "$OUT" | grep -q "^Refused:     bad !deps amix-base>=$" \
    && echo "$OUT" | grep -q "^Refused:     duplicate key !deps$" \
    && echo "$OUT" | grep -q "^Depends:     amix-base (1.0-46 or newer), kbootset$" \
    && ok "!deps=: a malformed floor or a second key refuses the entry; info shows the floors" \
    || bad "!deps parser" "$OUT"

xinit43() {  # the old era with amix-base 1.0-43, which the installer lays (never apkg)
    xreset; xa -c "$XS/confZ43" update >/dev/null 2>&1
    mkdir -p "$XR/var/sadm/pkg/AMXBASE"
    printf 'PKG=AMXBASE\nNAME=the base system\nVERSION=1.0-43\nCATEGORY=system\n' > "$XR/var/sadm/pkg/AMXBASE/pkginfo"
    kreset; }
xinit43
grep -q "^VERSION=1.0-43" "$XR/var/sadm/pkg/AMXBASE/pkginfo" && ok "amix-base 1.0-43 on the old era" \
    || bad "amix-base 1.0-43" "$(ls "$XR/var/sadm/pkg")"
xa -c "$XS/confZ45" update >/dev/null 2>&1
run 5 "upgrade kset-k (!deps=amix-base>=1.0-46), the catalog has 1.0-45: refused" xa -c "$XS/confZ45" upgrade kset-k
echo "$OUT" | grep -qx "apkg: kset-k 1.5 needs amix-base 1.0-46 or newer; the catalog has amix-base 1.0-45" \
    && [ ! -s "$SHIMLOG" ] && [ ! -s "$KLOG" ] && grep -qx "version 1.0" "$XR/var/apkg/kpkg/kset-k" \
    && ok "  ... in the agreed words, before anything is laid" || bad "unmet floor" "$OUT"
run 5 "  ... -n says the same" xa -c "$XS/confZ45" -n upgrade kset-k

xa -c "$XS/confZ46" update >/dev/null 2>&1
run 0 "-n upgrade kset-k: amix-base 1.0-43 is brought to 1.0-46 first" xa -c "$XS/confZ46" -n upgrade kset-k
B=$(echo "$OUT" | grep -n "would run: .*amixbase-1.0-46.pkg AMXBASE$" | cut -d: -f1)
K=$(echo "$OUT" | grep -n "would run: .*ksetk-1.5f.pkg KSETK$" | cut -d: -f1)
echo "$OUT" | grep -qx "upgrading amix-base 1.0-43 -> 1.0-46 (kset-k 1.5 needs 1.0-46 or newer)" \
    && [ -n "$B" ] && [ -n "$K" ] && [ "$B" -lt "$K" ] \
    && ok "  ... said, and in the plan before the kernel" || bad "-n floor plan" "$OUT"
xa -c "$XS/confZ46" -n upgrade kset-k > "$XS/plan.out" 2>&1
U=$(grep -n "^upgrading amix-base 1.0-43 -> 1.0-46 " "$XS/plan.out" | cut -d: -f1)
B=$(grep -n "would run: .*amixbase-1.0-46.pkg AMXBASE$" "$XS/plan.out" | cut -d: -f1)
[ -n "$U" ] && [ -n "$B" ] && [ "$U" -lt "$B" ] \
    && ok "  ... into a file: the upgrading line before the would-run lines" || bad "file order" "$(cat "$XS/plan.out")"
run 0 "upgrade kset-k" xa -c "$XS/confZ46" upgrade kset-k
B=$(grep -n "AMXBASE$" "$SHIMLOG" | head -1 | cut -d: -f1); K=$(grep -n "KSETK$" "$SHIMLOG" | head -1 | cut -d: -f1)
grep -q "^VERSION=1.0-46" "$XR/var/sadm/pkg/AMXBASE/pkginfo" && [ -n "$B" ] && [ -n "$K" ] && [ "$B" -lt "$K" ] \
    && grep -qx "version 1.5" "$XR/var/apkg/kpkg/kset-k" && grep -qx "deps amix-base>=1.0-46" "$XR/var/apkg/kpkg/kset-k" \
    && ok "  ... amix-base 1.0-46 laid first; the record keeps deps amix-base>=1.0-46" \
    || bad "floor upgrade" "$(cat "$SHIMLOG" "$XR/var/apkg/kpkg/kset-k")"
kreset
run 5 "remove amix-base under the kernel that needs it: refused" xa -c "$XS/confZ46" remove amix-base
echo "$OUT" | grep -qx "apkg: kset-k 1.5 (installed) needs amix-base 1.0-46 or newer: amix-base stays" \
    && [ ! -s "$SHIMLOG" ] && ok "  ... naming the kernel" || bad "remove under a floor" "$OUT"
run 5 "  ... -n and purge say the same" xa -c "$XS/confZ46" -n purge amix-base
xa -c "$XS/confZ45" update >/dev/null 2>&1
run 5 "-f install amix-base 1.0-45 below the kernel's floor: refused" xa -c "$XS/confZ45" -f install amix-base
echo "$OUT" | grep -qx "apkg: kset-k 1.5 (installed) needs amix-base 1.0-46 or newer; this would lay amix-base 1.0-45" \
    && [ ! -s "$SHIMLOG" ] && grep -q "^VERSION=1.0-46" "$XR/var/sadm/pkg/AMXBASE/pkginfo" \
    && ok "  ... naming the kernel; amix-base 1.0-46 stays" || bad "downgrade under a floor" "$OUT"
xa -c "$XS/confZ46" update >/dev/null 2>&1
run 0 "-f install amix-base 1.0-46 (at the floor) passes" xa -c "$XS/confZ46" -n -f install amix-base

# the journal carries the floors (apkg-txn 4) and recover writes them
xinit43; xa -c "$XS/confZ46" update >/dev/null 2>&1; echo KSETK > "$WORK/kshim.die"
xa -c "$XS/confZ46" upgrade kset-k > /dev/null 2>&1
head -1 "$XR/var/apkg/txn" 2>/dev/null | grep -qx "apkg-txn 4" && grep -q "^pkg .* kset-k 1.5 KSETK .* kset-k amix-base>=1.0-46$" "$XR/var/apkg/txn" \
    && grep -q "^pkg .* amix-base 1.0-46 AMXBASE .* - -$" "$XR/var/apkg/txn" \
    && ok "an interrupted upgrade: journal version 4, the kernel's line ends in its !deps=" \
    || bad "journal v4" "$(cat "$XR/var/apkg/txn" 2>&1)"
kreset
run 0 "recover finishes it" xa -c "$XS/confZ46" recover
grep -qx "deps amix-base>=1.0-46" "$XR/var/apkg/kpkg/kset-k" && ok "  ... and the record has the deps line" \
    || bad "recover deps" "$(cat "$XR/var/apkg/kpkg/kset-k")"
xreset
head -1 "$XR/var/apkg/txn" 2>/dev/null | grep -q . && bad "journal left after xreset" || true
echo KSETK > "$WORK/kshim.die"; xa -c "$XS/confA" -f install kset-k > /dev/null 2>&1
head -1 "$XR/var/apkg/txn" 2>/dev/null | grep -qx "apkg-txn 3" && ok "a transaction without !deps= writes journal version 3, as before" \
    || bad "journal v3" "$(cat "$XR/var/apkg/txn" 2>&1)"
kreset; xa -c "$XS/confA" -f recover >/dev/null 2>&1; rm -f "$XR/var/apkg/txn"
xreset

# ------------------------------------------------ the loader on the boot store (0.3.25)
# A kernel row's !loader-min= (the build needs that loader) and loader-gain=
# (the kernel makes more of the machine with it), C2-2.  Its own kbootset
# mock keeps a store: the primary and secondary loader versions, a trial, the
# primary's bytes; status prints the C2-4 lines, loader-install
# writes the primary on trial, build's gate 7 needs ld/need (the
# --assume-loader version counts in the check).
LD=$WORK/ld; LDLOG=$WORK/ld.log
ldreset() { rm -rf "${LD:?}"; mkdir -p "$LD"; : > "$LDLOG"
    echo 4 > "$LD/primary"; echo 3 > "$LD/secondary"; echo none > "$LD/trial"
    echo b2-v4 > "$LD/pfile"; echo 0 > "$LD/need"; echo "build-check assume-loader" > "$LD/has"; }
cat > "$WORK/bin/kbootset-ldr" <<EOF
#!/bin/sh
L=$LD; T=; A=; C=; V=; F=; cmd=
while [ \$# -gt 0 ]; do
    case "\$1" in
    -R) T=\$2; shift 2 ;;
    --journal) shift 2 ;;
    --has) for w in \$(cat \$L/has); do [ "\$w" = "\$2" ] && { echo "\$w"; exit 0; }; done; exit 1 ;;
    --check) C=1; shift ;;
    --assume-loader) A=\$2; shift 2 ;;
    --version) V=\$2; shift 2 ;;
    status|build|commit|loader-install) cmd=\$1; shift ;;
    *) F=\$1; shift ;;
    esac
done
case "\$T" in */shadow.*) : ;; *) T=\$APKG_ROOT\$T ;; esac
echo "\$cmd\${C:+ --check}\${A:+ --assume-loader \$A}\${V:+ \$F --version \$V}" >> $LDLOG
case \$cmd in
status)
    echo "control seq 4: default 5, trial 0, next boot 5, last id 7"
    echo "loader primary: version \$(cat \$L/primary), 9000 bytes"
    echo "loader secondary: version \$(cat \$L/secondary), 9000 bytes"
    case \$(cat \$L/trial) in
    new) echo "loader trial: version \$(cat \$L/primary), not started: power-cycle to boot it" ;;
    failed) echo "loader trial: version \$(cat \$L/primary), did not complete a boot: run kbootset loader-install again" ;;
    esac
    if [ ! -f "\$T/stand/loader/boot2" ]; then echo "loader file: none"
    elif cmp -s "\$T/stand/loader/boot2" \$L/pfile; then echo "loader file: the same as the primary"
    else echo "loader file: differs from the primary"; fi
    exit 0 ;;
loader-install)
    [ -f \$L/fail ] && { echo "kbootset: refused: the boot store is read-only"; exit 3; }
    [ "\$(cat \$L/trial)" = none ] && cp \$L/primary \$L/secondary
    echo "\$V" > \$L/primary; cp "\$F" \$L/pfile; echo new > \$L/trial
    echo "kbootset: loader version \$V installed on trial; power-cycle to boot it"; exit 0 ;;
build)
    have=\${A:-\$(cat \$L/primary)}
    if [ "\$have" -lt "\$(cat \$L/need)" ]; then
        echo "kbootset: gate 7 (loader): the installed loader is version \$have, the kernel needs \$(cat \$L/need): run kbootset loader-install first"; exit 4
    fi
    if [ -n "\$C" ]; then echo "kbootset: check: generation 8 would commit (4096 bytes, 65536 free)"
    else echo "kbootset: generation 8 built in /stand/gen/8"; fi
    exit 0 ;;
commit) echo "kbootset: generation 8 committed; power-cycle to boot it"; exit 0 ;;
esac
exit 2
EOF
chmod 755 "$WORK/bin/kbootset-ldr"
xds kernel/ksetk-1.5.pkg KSETK 1.5 ksetunix
for v in 4 5; do
    printf 'DIR /stand\nDIR /stand/loader\nFILE /stand/loader/boot2 b2-v%s\nFILE /stand/loader/ldrinfo version=%s\n' $v $v \
        | python3 "$TESTS/mkds.py" "$XP/kernel/yloader-$v.pkg" LOADER $v
done
ycat() {    # ycat <name> <kernel keys> <loader version>: repo and conf $XS/repo<name>, $XS/conf<name>
    xcat "$XS/repo$1" $KB33 "$(xk kset-k 1.5 kernel k46.1.0 $PIN kernel/ksetk-1.5.pkg "$2")" \
        "$(xmods 1.0 k46.1.0 $PIN 'a b c d')" 3
    if [ -n "$3" ]; then
        sed -i -e '/^#end kpkg/d' -e '/^#kpkg loader /d' "$XS/repo$1/catalog"
        printf '#kpkg loader %s role=loader line=any loader=%s size=%s sha256=%s file=kernel/yloader-%s.pkg pkginst=LOADER\n#end kpkg\n' \
            "$3" "$3" "$(sizeof "$XP/kernel/yloader-$3.pkg")" "$(sha "$XP/kernel/yloader-$3.pkg")" "$3" >> "$XS/repo$1/catalog"
    fi
    mkkconf "$XS/conf$1" "file://$XS/repo$1"
    sed -i -e "s|^cachedir=.*|cachedir=$XR/var/apkg/cache|" -e "s|^admin=.*|admin=$XR/var/apkg/admin|" \
        -e "s|^kbootset=.*|kbootset=$WORK/bin/kbootset-ldr|" "$XS/conf$1"
}
ycat Need '!loader-min=5' 5
ycat Gain 'loader-gain=5' 5
ycat NoLdr '!loader-min=5' ""
yreset() { rm -f "$XR/var/apkg/txn" "$XR/var/apkg/kspace.pending" "$XR/var/apkg/loader.plan"
    xreset; ldreset; xa -c "$XS/conf$1" update >/dev/null 2>&1; }

yreset Need; echo 5 > "$LD/need"
run 0 "a kernel row with !loader-min=5 on a loader-4 store: one transaction (rc 0)" xa -c "$XS/confNeed" upgrade kset-k
echo "$OUT" | grep -qx "with loader version 5 needed (the boot store runs version 4): the loader is written before the build" && \
echo "$OUT" | grep -qx "kbootset: loader version 5 installed on trial; power-cycle to boot it" && \
echo "$OUT" | grep -qx "apkg: generation 8 committed; power-cycle to boot it" \
    && ok "... it says why, kbootset writes the loader on trial, the generation is committed" || bad "need transaction" "$OUT"
[ "$(cat "$LDLOG")" = "status
build --check --assume-loader 5
status
loader-install $XR/stand/loader/boot2 --version 5
build
commit" ] && ok "... the check assumes loader 5; then loader-install, build, commit: one power-cycle" \
    || bad "need call order" "$(cat "$LDLOG")"
[ "$(cat "$LD/primary")" = 5 ] && [ "$(cat "$LD/secondary")" = 4 ] && [ "$(cat "$LD/pfile")" = b2-v5 ] && \
[ ! -f "$XR/var/apkg/loader.plan" ] && [ ! -f "$XR/var/apkg/txn" ] \
    && ok "... the store: loader 5 on trial over 4; no plan or journal left" || bad "need store" "$(cat "$LD"/*)"

yreset Need; echo 5 > "$LD/need"; echo 5 > "$LD/primary"; echo b2-v5 > "$LD/pfile"
run 0 "the store already runs loader 5: no loader step" xa -c "$XS/confNeed" upgrade kset-k
! grep -q loader-install "$LDLOG" && ! echo "$OUT" | grep -q "the loader is written" \
    && ok "... no loader-install, nothing said about the loader" || bad "store at 5" "$OUT $(cat "$LDLOG")"

yreset Need; echo 5 > "$LD/need"; echo b2-v5 > "$LD/pfile"
run 6 "the store's primary is already the file but recorded as 4: no loader-install (exit 6)" xa -c "$XS/confNeed" upgrade kset-k
echo "$OUT" | grep -q "was not written to the boot store (the boot store's loader is already /stand/loader/boot2, recorded as version 4)" && \
! grep -q loader-install "$LDLOG" && ! grep -qx build "$LDLOG" \
    && ok "... loader-install would only arm the trial again: not run, and no build" || bad "same file" "$OUT $(cat "$LDLOG")"

yreset Gain
run 0 "a kernel row with loader-gain=5 on a loader-4 store (rc 0)" xa -c "$XS/confGain" upgrade kset-k
echo "$OUT" | grep -qx "kset-k makes more of the machine with loader version 5 (the boot store runs version 4): the loader is written before the build" && \
grep -qx "loader-install $XR/stand/loader/boot2 --version 5" "$LDLOG" && [ "$(cat "$LD/primary")" = 5 ] \
    && ok "... the gain is said, and the loader is written before the build" || bad "gain" "$OUT $(cat "$LDLOG")"

yreset Gain; touch "$LD/fail"
run 0 "loader-gain=5 and a store that refuses the write: the kernel is still set up (rc 0)" xa -c "$XS/confGain" upgrade kset-k
echo "$OUT" | grep -q "apkg: the loader was not written to the boot store (kbootset loader-install, status 3: refused: the boot store is read-only); kset-k is set up with the loader there, version 4" && \
grep -qx build "$LDLOG" && grep -qx commit "$LDLOG" && grep -qx "version 1.5" "$XR/var/apkg/kpkg/kset-k" && \
[ ! -f "$XR/var/apkg/loader.plan" ] \
    && ok "... it says the loader was not written and why; build and commit ran" || bad "gain fail" "$OUT $(cat "$LDLOG")"

yreset Need; echo 5 > "$LD/need"; touch "$LD/fail"
run 6 "!loader-min=5 and a store that refuses the write: no build (exit 6)" st ldr env APKG_ROOT="$XR" "$APKG" -c "$XS/confNeed" upgrade kset-k
echo "$OUT" | grep -q "apkg: the loader version 5 kset-k needs was not written to the boot store (kbootset loader-install, status 3: refused: the boot store is read-only)" && \
! grep -qx build "$LDLOG" && [ -f "$XR/var/apkg/loader.plan" ] && [ -f "$XR/var/apkg/txn" ] \
    && ok "... it says so; no build; the plan and the journal are kept" || bad "need fail" "$OUT $(cat "$LDLOG")"
if [ -f "$WORK/ldr.st" ]; then
    synced ldr "$XR/var/apkg/loader.plan" && ok "... the plan is fsynced, renamed into place, its directory fsynced" \
        || bad "loader plan not synced" "$(grep 'loader' "$WORK/ldr.st")"
else
    echo "SKIP: the loader plan's fsync (no strace)"
fi
rm -f "$LD/fail"; : > "$LDLOG"
run 0 "apkg recover then writes the loader and composes (rc 0)" xa -c "$XS/confNeed" recover
[ "$(grep -v '^status$' "$LDLOG")" = "loader-install $XR/stand/loader/boot2 --version 5
build
commit" ] && [ ! -f "$XR/var/apkg/loader.plan" ] \
    && ok "... loader-install, build, commit; the plan is gone" || bad "recover need" "$OUT $(cat "$LDLOG")"

yreset Need; echo 5 > "$LD/need"; echo build-check > "$LD/has"
run 7 "a kbootset without --assume-loader and a needed loader: refused (exit 7)" xa -c "$XS/confNeed" upgrade kset-k
echo "$OUT" | grep -q "apkg: kset-k needs loader version 5 on the boot store, and the kbootset of this set cannot compose for a loader it has not written yet" && \
echo "$OUT" | grep -q "run 'kbootset loader-install /stand/loader/boot2 --version 5', power-cycle, then run this again" && \
[ ! -s "$SHIMLOG" ] && ! grep -q loader-install "$LDLOG" \
    && ok "... nothing installed; it names the two steps" || bad "no assume" "$OUT $(cat "$SHIMLOG")"

yreset NoLdr; echo 5 > "$LD/need"
run 5 "!loader-min=5 and no loader package of 5 anywhere: refused (exit 5)" xa -c "$XS/confNoLdr" upgrade kset-k
echo "$OUT" | grep -q "apkg: kset-k needs loader version 5 on the boot store, which runs version 4, and no loader package of version 5 or newer is installed or in the catalog" && \
[ ! -s "$SHIMLOG" ] && ok "... nothing installed" || bad "no loader pkg" "$OUT"

yreset Need; echo 5 > "$LD/need"
run 0 "-n with a needed loader shows the three commands" xa -n -c "$XS/confNeed" upgrade kset-k
echo "$OUT" | grep -qx "would run: $WORK/bin/kbootset-ldr --journal /var/kbootset/journal loader-install $XR/stand/loader/boot2 --version 5" && \
echo "$OUT" | grep -qx "would run: $WORK/bin/kbootset-ldr --journal /var/kbootset/journal build" && \
! grep -q loader-install "$LDLOG" && [ ! -f "$XR/var/apkg/loader.plan" ] \
    && ok "... loader-install before build; nothing written" || bad "-n need" "$OUT"

yreset Need; echo 5 > "$LD/need"; mkdir -p "$XR/etc/default"; echo bootset=manual > "$XR/etc/default/bootset"
run 0 "bootset=manual with a needed loader prints the three commands" xa -c "$XS/confNeed" upgrade kset-k
echo "$OUT" | grep -qx "apkg: bootset=manual; write the loader to the boot store with: $WORK/bin/kbootset-ldr --journal /var/kbootset/journal loader-install $XR/stand/loader/boot2 --version 5" && \
echo "$OUT" | grep -q "^apkg: bootset=manual; compose the next generation with:" && \
! grep -q loader-install "$LDLOG" && [ ! -f "$XR/var/apkg/loader.plan" ] \
    && ok "... the loader line first; kbootset not run" || bad "manual need" "$OUT"
rm -f "$XR/etc/default/bootset"

# a failed boot of the new loader: the store's trial did not complete a boot
yreset Need; echo 5 > "$LD/need"
xa -c "$XS/confNeed" upgrade kset-k >/dev/null 2>&1
echo failed > "$LD/trial"; : > "$LDLOG"
run 0 "after a failed boot of the new loader, apkg recover writes it again and composes (rc 0)" xa -c "$XS/confNeed" recover
[ "$(grep -v '^status$' "$LDLOG")" = "loader-install $XR/stand/loader/boot2 --version 5
build
commit" ] && ok "... loader-install, build, commit" || bad "recover failed trial" "$OUT $(cat "$LDLOG")"
: > "$LDLOG"
run 0 "apkg recover with the loader accepted: nothing to do" xa -c "$XS/confNeed" recover
echo "$OUT" | grep -qx "no unfinished transaction" && ! grep -q loader-install "$LDLOG" \
    && ok "... it says so" || bad "recover nothing" "$OUT"
kreset

# ------------------------------------------------ exit-code sanity extras
run 1 "unknown verb fails with exit 1" "$APKG" frobnicate
run 1 "missing -c file fails with exit 1" "$APKG" -c /nonexistent-conf list
run 0 "version verb works" "$APKG" version

# ------------------------------------------------ summary
echo
echo "== $PASS passed, $FAIL failed =="
[ "$FAIL" -eq 0 ] || exit 1
exit 0
