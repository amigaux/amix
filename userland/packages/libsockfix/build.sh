# build.sh -- libsockfix hooks: nothing is compiled.  The stage hook takes the
# stock /usr/lib/libsockhost.so and /usr/lib/libsockdns.so from amix-system,
# checks each against system/MANIFEST.sha256, and rewrites two ranges in each:
# the 60 bytes of the heap fix and the 122 bytes of the connect fix.  It checks
# the stock bytes of each range first, reads the new ones back and checks the
# result's sha256.  It also stages the stock bytes of both ranges as data (the
# removal puts them back), the libsockfix command, its page and the README.
# The reasons are in README.md.

build() {
	:
}

# the two libraries: the stock and the fixed sha256; for each range its offset
# (hex), its stock and its fixed bytes.  The heap fix (_s_alloc_bufs):
HOST_STOCK=29975421b4e4cb0066c9877b13b44dcbce0eb9bc41599c3dc79691d92516a67d
HOST_FIXED=e33e965d1816aed269748635bb6c55881d228467392ca6d918608c533dcbf088
HOST_OFF=b2ee
HOST_OLD=4bfb01700000376c246e0008206e000c7030d0a800082400d4a8000458822f024878000161ffffff9d602548001066000014720c2875017000000010
HOST_NEW=4bfa376c246e00082f2a001061009da0206e000c7030d0a800082400d4a8000458822f024878000161ffffff9d5c2548001066000010720c286d0010
DNS_STOCK=607477a5385db153450d717a02ba7c013ae2fb660768f6a3e5a7988be6bdc816
DNS_FIXED=ee02bb9daeba570879c5d374ca838a4cac15c1cd3e6b8b3477e1838439442503
DNS_OFF=e37e
DNS_OLD=4bfb017000003af4246e0008206e000c7030d0a800082400d4a8000458822f024878000161ffffff80bc2548001066000014720c2875017000000010
DNS_NEW=4bfa3af4246e00082f2a0010610080fc206e000c7030d0a800082400d4a8000458822f024878000161ffffff80b82548001066000010720c286d0010
# the connect fix (_connect2): from its first O_NDELAY test to the end of its
# second; each "btst #2,%d3" (0803 0002) becomes "andi.b #0x84,%d3" (0203 0084)
HOST_COFF=8808
HOST_COLD=08030002670000147203b2aa00286700000a72ff2244234100104a2a002f6d00001c42a742a742a742a72f0a61ffffffc65edefc00144a806d000036487800024878001628750170000002cc47ec00004e9324082f042f0a61ffffffc722defc00104a806c0000102f02487800164e9370ff6000009608030002
HOST_CNEW=02030084670000147203b2aa00286700000a72ff2244234100104a2a002f6d00001c42a742a742a742a72f0a61ffffffc65edefc00144a806d000036487800024878001628750170000002cc47ec00004e9324082f042f0a61ffffffc722defc00104a806c0000102f02487800164e9370ff6000009602030084
DNS_COFF=b898
DNS_COLD=08030002670000147203b2aa00286700000a72ff2244234100104a2a002f6d00001c42a742a742a742a72f0a61ffffffa9cedefc00144a806d000036487800024878001628750170000003dc47ec00004e9324082f042f0a61ffffffaa7edefc00104a806c0000102f02487800164e9370ff6000009608030002
DNS_CNEW=02030084670000147203b2aa00286700000a72ff2244234100104a2a002f6d00001c42a742a742a742a72f0a61ffffffa9cedefc00144a806d000036487800024878001628750170000003dc47ec00004e9324082f042f0a61ffffffaa7edefc00104a806c0000102f02487800164e9370ff6000009602030084

# ls_at FILE OFFSET-HEX HEX: the file's bytes at OFFSET are HEX, or stop
ls_at() {
	got=$(od -An -tx1 -j $((0x$2)) -N $((${#3} / 2)) "$1" | tr -d ' \n')
	[ "$got" = "$3" ] || { echo "[FAIL] $(basename "$1") at 0x$2: $got, not $3" >&2; exit 1; }
}

# ls_bytes HEX OUT: write the bytes HEX to the file OUT
ls_bytes() {
	h=$1; : > "$2"
	while [ -n "$h" ]; do
		printf "\\$(printf '%03o' "0x$(echo "$h" | cut -c1-2)")" >> "$2"
		h=${h#??}
	done
	[ "$(wc -c < "$2")" -eq $((${#1} / 2)) ] || { echo "[FAIL] ls_bytes $2: byte count" >&2; exit 1; }
}

# ls_range FILE OFF OLD NEW OUT: check the stock bytes OLD at OFF, keep them
# as OUT, write NEW and read it back
ls_range() {
	ls_at "$1" "$2" "$3"
	ls_bytes "$3" "$5"
	ls_bytes "$4" "$5.new"
	dd if="$5.new" of="$1" bs=1 seek=$((0x$2)) conv=notrunc 2>/dev/null || exit 1
	rm -f -- "${5:?}.new"
	ls_at "$1" "$2" "$4"
}

# ls_fix NAME STOCK FIXED OFF OLD NEW COFF COLD CNEW: check, patch and check
# one library; the stock bytes of the ranges go to $BUILD/NAME.stock and
# $BUILD/NAME.cstock
ls_fix() {
	src="${AMIX_SYSTEM:-}/usr/lib/$1"
	[ -n "${AMIX_SYSTEM:-}" ] && [ -f "$src" ] && [ ! -L "$src" ] || {
		echo "[FAIL] no stock $1 at $src: AMIX_SYSTEM names an amix-system checkout" >&2; exit 1; }
	want=$(awk -v p="usr/lib/$1" 'substr($0, 67) == p { print substr($0, 1, 64) }' "$AMIX_REPO_ROOT/system/MANIFEST.sha256")
	got=$(sha256sum < "$src" | cut -c1-64)
	[ "$got" = "$want" ] && [ "$got" = "$2" ] || {
		echo "[FAIL] $src is $got; system/MANIFEST.sha256 says ${want:-<none>}, this recipe patches $2" >&2; exit 1; }
	f=$BUILD/$1
	cp "$src" "$f" && chmod u+w "$f" || exit 1
	ls_range "$f" "$4" "$5" "$6" "$BUILD/$1.stock"
	ls_range "$f" "$7" "$8" "$9" "$BUILD/$1.cstock"
	got=$(sha256sum < "$f" | cut -c1-64)
	[ "$got" = "$3" ] || { echo "[FAIL] the patched $1 is $got, not $3" >&2; exit 1; }
	echo "  $1: stock $2, patched $3 ($((${#5} / 2)) bytes at 0x$4, $((${#8} / 2)) at 0x$7)"
}

stage() {
	ls_fix libsockhost.so $HOST_STOCK $HOST_FIXED $HOST_OFF $HOST_OLD $HOST_NEW $HOST_COFF $HOST_COLD $HOST_CNEW
	ls_fix libsockdns.so $DNS_STOCK $DNS_FIXED $DNS_OFF $DNS_OLD $DNS_NEW $DNS_COFF $DNS_COLD $DNS_CNEW
	mkdir -p "$DEST/usr/lib" "$DEST$PREFIX/lib/libsockfix" "$DEST$PREFIX/sbin" "$DEST$PREFIX/doc/libsockfix"
	for n in libsockhost.so libsockdns.so; do
		cp "$BUILD/$n" "$DEST/usr/lib/$n"
		chmod 0444 "$DEST/usr/lib/$n"
	done
	# the stock bytes of each range, which the removal writes back
	cp "$BUILD/libsockhost.so.stock" "$DEST$PREFIX/lib/libsockfix/host.stock"
	cp "$BUILD/libsockdns.so.stock" "$DEST$PREFIX/lib/libsockfix/dns.stock"
	cp "$BUILD/libsockhost.so.cstock" "$DEST$PREFIX/lib/libsockfix/hostconn.stock"
	cp "$BUILD/libsockdns.so.cstock" "$DEST$PREFIX/lib/libsockfix/dnsconn.stock"
	chmod 0444 "$DEST$PREFIX/lib/libsockfix"/*.stock
	cp "$HERE/scripts/libsockfix" "$DEST$PREFIX/sbin/libsockfix"
	chmod 0555 "$DEST$PREFIX/sbin/libsockfix"
	cp "$HERE/README.md" "$DEST$PREFIX/doc/libsockfix/README.md"
	cp "$HERE/../LICENSE" "$DEST$PREFIX/doc/libsockfix/LICENSE.amix"	# the patch bytes and this recipe: MIT
	chmod 0644 "$DEST$PREFIX/doc/libsockfix/README.md" "$DEST$PREFIX/doc/libsockfix/LICENSE.amix"
	. "$HERE/../tools/manpages.sh"
	amix_man "$HERE/man/libsockfix.1m" 1m
	amix_man_whatis
}
