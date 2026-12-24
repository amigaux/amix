# build.sh -- mshare hooks for build/pkg/pkgbuild.sh (STYLE=hooks).
# Hooks only; the reasons are in README.md.  The tree is a copy of src/.

build() {
	# mount.c alone, system headers only; compile and link apart so the
	# gates see the compile (as cdfs's helper)
	{
		set -x
		$CC $AMIX_CFLAGS -c mount.c -o mount.o
		$CC $AMIX_CFLAGS -o mount mount.o
	} >> "$BUILD/make.log" 2>&1 || { tail -20 "$BUILD/make.log" >&2; echo "[FAIL] mount did not build" >&2; exit 1; }
}

post_build() {
	! grep 'warning:' "$BUILD/make.log" >/dev/null || {
		echo "[FAIL] mount compiled with warnings" >&2; grep 'warning:' "$BUILD/make.log" >&2; exit 1; }
	echo "  mount warning-clean"
}

stage() {
	mkdir -p "$DEST/usr/lib/fs/mshare" "$DEST$PREFIX/doc/mshare"
	cp mount "$DEST/usr/lib/fs/mshare/mount"
	chmod 0755 "$DEST/usr/lib/fs/mshare" "$DEST/usr/lib/fs/mshare/mount"
	cp "$HERE/LICENSE" "$DEST$PREFIX/doc/mshare/LICENSE"
	chmod 0644 "$DEST$PREFIX/doc/mshare/LICENSE"
	# man page: /opt/amix/man/1m/mount_mshare and whatis.d (docs/man-pages.md)
	. "$HERE/../tools/manpages.sh"
	amix_man "$HERE/man/mount_mshare.1m" 1m
	amix_man_whatis
}
