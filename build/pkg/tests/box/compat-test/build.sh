# build.sh -- compat-test hooks: one program a test, named as the call it
# tests, each linked with the package's COMPAT archive.

AMIX_LL_PRINTF_REVIEWED="the 64-bit formats of these tests go through snprintf, asprintf or COMPAT's printf; check.h's own printf has %s and %d only"

build() {
	cp "$COMMON"/compat/tests/* . || exit 1
	for t in *.c; do
		for l in "$CC $AMIX_CFLAGS -Wall -Werror -include $AMIX_GCC14_DECLS $AMIX_COMPAT_CPPFLAGS -c $t" \
			"$CC -o ${t%.c} ${t%.c}.o $AMIX_COMPAT_LIB"; do
			echo "$l" >> "$BUILD/make.log"
			$l >> "$BUILD/make.log" 2>&1 || { tail -20 "$BUILD/make.log" >&2; exit 1; }
		done
	done
}

stage() {
	d=$DEST/opt/amix/lib/compat-test
	mkdir -p "$d" "$DEST/opt/amix/bin"
	for t in *.c; do
		cp "${t%.c}" "$d/${t%.c}"
		echo "${t%.c}"
	done > "$d/LIST"
	cp compat-test.sh "$DEST/opt/amix/bin/compat-test"
	# the prototype names each test; a call added later shows here
	for t in $(cat "$d/LIST"); do
		grep -x "f none /opt/amix/lib/compat-test/$t 0755 root bin" "$HERE/prototype" > /dev/null || {
			echo "[FAIL] compat-test: the prototype has no line for $t" >&2; exit 1; }
	done
}
