MAKE_CFLAGS='-Ideps $(AMIX_COMPAT_LIB)'

post_build() {
	[ -x watch ] || {
		echo "[FAIL] watch binary not built" >&2
		exit 1
	}
}

stage() {
	b=$DEST$PREFIX
	mkdir -p "$b/bin" "$b/doc/watch"
	cp watch "$b/bin/watch"
	cp Readme.md "$b/doc/watch/Readme.md"
	# upstream ships no licence file: files/LICENSE (see README.md)
	cp "$HERE/files/LICENSE" "$b/doc/watch/LICENSE"

	# Install the package's man page and generate its whatis entry.
	. "$HERE/../tools/manpages.sh"
	for m in "$HERE"/man/*.[0-9]; do
		amix_man "$m" "${m##*.}"
	done
	amix_man_whatis
}
