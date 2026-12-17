# build.sh -- GMP hooks for build/pkg/pkgbuild.sh.
ASM_REVIEWED="--disable-assembly selects the generic C implementation; architecture-specific assembler sources are unused"

# AMIX GCC 14 declarations.
MAKE_CFLAGS="-include $AMIX_GCC14_DECLS"

pre_configure() {
	# GMP needs a native compiler for its build-time helper programs.
	CC_FOR_BUILD=cc
	export CC_FOR_BUILD
}

configure_args() {
	# Explicit build triplet for cross-compilation.
	build_triplet=$(./config.guess) || {
		echo "[FAIL] GMP config.guess failed" >&2
		return 1
	}
	echo "--build=$build_triplet"

	# Generic C implementation; no architecture-specific assembly.
	echo "--disable-assembly"

	# Static C library only.
	echo "--disable-shared"
	echo "--enable-static"
	echo "--disable-cxx"
}

stage() {
	b="$DEST$PREFIX"

	# Install the static library and generated architecture-specific header.
	make DESTDIR="$DEST" install-exec-am \
		> "$BUILD/install.log" 2>&1 || {
			tail -40 "$BUILD/install.log" >&2
			echo "[FAIL] GMP library installation failed" >&2
			return 1
		}

	# Remove the libtool metadata wrapper; retain libgmp.a.
	rm -f "$b/lib/libgmp.la" || return 1

	# Upstream documentation and both available licence texts.
	mkdir -p "$b/doc/gmp" || return 1
	cp COPYING.LESSERv3 "$b/doc/gmp/COPYING" || return 1
	cp COPYINGv2 "$b/doc/gmp/COPYING2" || return 1
	cp README NEWS "$b/doc/gmp/" || return 1

	# Verify the required payload.
	for f in \
		"$b/include/gmp.h" \
		"$b/lib/libgmp.a" \
		"$b/doc/gmp/COPYING" \
		"$b/doc/gmp/COPYING2"
	do
		[ -f "$f" ] || {
			echo "[FAIL] GMP staged file missing: $f" >&2
			return 1
		}
	done

	chmod 0644 \
		"$b/include/gmp.h" \
		"$b/lib/libgmp.a" \
		"$b/doc/gmp/"* || return 1
}
