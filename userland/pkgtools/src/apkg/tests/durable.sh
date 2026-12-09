#!/bin/bash
# durable.sh - apkg puts a downloaded package on the disk before it commits
# it.  On the Amix ufs fsync leaves a file's indirect block a delayed write,
# so a file past its 12 direct blocks has its last block freed and written
# again with O_SYNC (sync_stream), and one past the single indirect block
# is written O_SYNC from the start when its size is known (osync_big) or
# copied through O_SYNC after it (no Content-Length).  On a host without
# F_FREESP the free is ftruncate and every file system counts, so the steps
# show under strace here: small / mid / big packages over http with
# Content-Length and over http without it; the cached bytes stay the
# repository's.  (file:// installs from the repository's own file.)  A
# directory apkg makes (the cache) is fsynced after its mkdir, and the
# directory a file is renamed into after the rename.
#
# Copyright (c) 2026 Jussi Alanärä.  MIT license - see ../LICENSE.
#
# Needs strace and python3; prints SKIP without them.  Exit 0 all pass,
# 1 any failure.

SRC=$(cd "$(dirname "$0")/.." && pwd)
for t in strace python3; do
    command -v $t > /dev/null || { echo "== apkg durable: SKIP (no $t) =="; exit 0; }
done
make -C "$SRC" host >/dev/null || { echo "host build failed"; exit 1; }
APKG=$SRC/apkg

WORK=$(mktemp -d)
PIDS=
cleanup() { [ -n "$PIDS" ] && kill $PIDS 2>/dev/null; [ -n "${KEEP:-}" ] || rm -rf "${WORK:?}"; }
trap cleanup EXIT
[ -n "${KEEP:-}" ] && echo "work: $WORK"
pass=0; fail=0
check() {
    local what="$1"; shift
    if "$@"; then pass=$((pass + 1)); echo "  ok   $what"
    else fail=$((fail + 1)); echo "  FAIL $what"; fi
}

R=$WORK/root
P=$WORK/repo/pkgs
mkdir -p "$P" "$WORK/bin" "$R/etc" "$R/var/apkg" "$R/var/sadm/install" "$R/var/sadm/pkg"
: > "$R/var/sadm/install/contents"
# host blocks are 4096: 12 direct = 48 KB, single indirect to 4.2 MB
head -c 1000 /dev/urandom > "$P/small-1.0.pkg"
head -c 200000 /dev/urandom > "$P/mid-1.0.pkg"
head -c 5000000 /dev/urandom > "$P/big-1.0.pkg"
{
    echo "#apkg-catalog 1"
    for p in small mid big; do
        f=$P/$p-1.0.pkg
        echo "$p|1.0|$(echo $p | tr a-z A-Z)|$p-1.0.pkg|$(md5sum "$f" | cut -d' ' -f1)|$(wc -c < "$f" | tr -d ' ')|none|base|a package"
    done
} > "$WORK/repo/catalog"
md5sum "$WORK/repo/catalog" > "$WORK/repo/catalog.md5"
cat > "$WORK/bin/pkgadd" <<EOF
#!/bin/sh
for a; do p=\$a; done
mkdir -p "$R/var/sadm/pkg/\$p" && printf 'PKG=%s\nVERSION=1.0\n' "\$p" > "$R/var/sadm/pkg/\$p/pkginfo"
EOF
printf '#!/bin/sh\nexit 0\n' > "$WORK/bin/pkgrm"
chmod +x "$WORK/bin/"*

freeport() { python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])'; }
P1=$(freeport); P2=$(freeport)
( cd "$WORK/repo" && exec python3 -m http.server "$P1" --bind 127.0.0.1 ) > /dev/null 2>&1 &
PIDS="$PIDS $!"
# the same files with no Content-Length (HTTP/1.0, the end is the close)
python3 - "$P2" "$WORK/repo" > /dev/null 2>&1 <<'PY' &
import http.server, os, sys
root = sys.argv[2]
class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.0"
    def do_GET(self):
        p = os.path.join(root, self.path.lstrip("/").split("?")[0])
        if not os.path.isfile(p):
            self.send_error(404); return
        self.send_response(200); self.send_header("Content-Type", "application/octet-stream"); self.end_headers()
        with open(p, "rb") as f: self.wfile.write(f.read())
    def log_message(self, *a): pass
http.server.HTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
PY
PIDS="$PIDS $!"
for i in 1 2 3 4 5 6 7 8 9 10; do
    python3 -c "import socket,sys; [socket.create_connection(('127.0.0.1',p),1).close() for p in ($P1,$P2)]" 2>/dev/null && break
    sleep 0.3
done

export APKG_ROOT=$R
run() {    # NAME REPO: install the three from REPO under strace into $WORK/NAME.st
    rm -rf "$R/var/apkg/cache" "$R/var/sadm/pkg/"* "$R/var/apkg/catalog"*
    cat > "$R/etc/apkg.conf" <<EOF
repo=$2
cachedir=$R/var/apkg/cache
pkgadd=$WORK/bin/pkgadd
pkgrm=$WORK/bin/pkgrm
admin=$R/var/apkg/admin
keepcache=1
EOF
    "$APKG" update > "$WORK/$1.out" 2>&1 &&
    strace -f -y -qq -o "$WORK/$1.st" -e trace=fsync,fcntl,ftruncate,rename,mkdir,mkdirat \
        "$APKG" install small mid big >> "$WORK/$1.out" 2>&1
}
# the lines of one cache file (the .part, a copy-through ~, the name)
st() { grep -E "<[^>]*/cache/[^>]*$2[^>]*>|\"[^\"]*/cache/[^\"]*$2[^\"]*\"" "$WORK/$1.st"; }
settled() {    # NAME PKG: freed, then O_SYNC, then renamed into the cache
    local tl ol rl
    tl=$(st $1 $2 | grep -n 'ftruncate(' | head -1 | cut -d: -f1)
    ol=$(st $1 $2 | grep -n 'F_SETFL, [^)]*O_SYNC' | head -1 | cut -d: -f1)
    rl=$(st $1 $2 | grep -n 'rename(' | tail -1 | cut -d: -f1)
    [ -n "$tl" ] && [ -n "$ol" ] && [ -n "$rl" ] && [ "$tl" -lt "$ol" ] && [ "$ol" -lt "$rl" ]
}
osync_first() {    # NAME PKG: O_SYNC, no free
    st $1 $2 | grep -q 'F_SETFL, [^)]*O_SYNC' && ! st $1 $2 | grep -q 'ftruncate('
}
fsync_only() { st $1 $2 | grep -q 'fsync(' && ! st $1 $2 | grep -q 'ftruncate(\|O_SYNC'; }
copied_through() { st $1 $2 | grep -q "rename(\"[^\"]*$2[^\"]*~\""; }
same() {
    local p
    for p in small mid big; do
        cmp -s "$P/$p-1.0.pkg" "$R/var/apkg/cache/$p-1.0.pkg" || return 1
    done
}

echo "== apkg durable =="
for n in http nolen; do
    case $n in
    http)  repo=http://127.0.0.1:$P1 ;;
    nolen) repo=http://127.0.0.1:$P2 ;;
    esac
    run $n "$repo"; rc=$?
    check "$n: install rc 0" [ $rc -eq 0 ]
    check "$n: the cache directory made, then fsynced" eval \
        'ml=$(grep -n "mkdir.*/var/apkg/cache\"" "$WORK/$n.st" | head -1 | cut -d: -f1); fl=$(grep -n "fsync([0-9]*<[^>]*/var/apkg/cache>)" "$WORK/$n.st" | head -1 | cut -d: -f1); [ -n "$ml" ] && [ -n "$fl" ] && [ "$fl" -gt "$ml" ]'
    check "$n: the cached bytes are the repository's" same
    check "$n: small: fsync only" fsync_only $n small-1.0
    check "$n: mid: last block freed, rewritten O_SYNC, then renamed" settled $n mid-1.0
    check "$n: big: its directory fsynced after it is renamed into the cache" eval \
        'rl=$(grep -n "rename(.*/var/apkg/cache/big-1.0.pkg\")" "$WORK/$n.st" | tail -1 | cut -d: -f1); fl=$(grep -n "fsync([0-9]*<[^>]*/var/apkg/cache>)" "$WORK/$n.st" | tail -1 | cut -d: -f1); [ -n "$rl" ] && [ -n "$fl" ] && [ "$fl" -gt "$rl" ]'
    if [ $n = nolen ]; then
        check "$n: big: copied through O_SYNC" copied_through $n big-1.0
    else
        check "$n: big: O_SYNC from the start, not freed" osync_first $n big-1.0
    fi
done
[ $fail -ne 0 ] && { echo "work kept: KEEP=1 to inspect"; }
echo "== apkg durable: $pass passed, $fail failed =="
[ $fail -eq 0 ]
