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
	# Explicit build triplet for cross-compilation: the plain one, not
	# config.guess's, which names the build host's CPU.  The tarball holds
	# configfsf.guess without its execute bit.
	build_triplet=$(sh ./configfsf.guess) || {
		echo "[FAIL] GMP configfsf.guess failed" >&2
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

post_build() {
	# the on-box check, linked as a program that uses the package links
	echo "$CC $AMIX_CFLAGS -I. -o gmp-test $HERE/tests/gmp-test.c .libs/libgmp.a" >> "$BUILD/make.log"
	$CC $AMIX_CFLAGS -I. -o gmp-test "$HERE/tests/gmp-test.c" .libs/libgmp.a >> "$BUILD/make.log" 2>&1 || {
		tail -20 "$BUILD/make.log" >&2
		echo "[FAIL] gmp-test did not link" >&2
		return 1
	}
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

	# Upstream documentation and the licence texts.  The LGPLv3 is a set of
	# permissions added to the GPLv3, so both go in; COPYING.LESSERv3 is
	# 16 bytes, over the s5 limit of 14.
	mkdir -p "$b/doc/gmp" || return 1
	cp COPYING.LESSERv3 "$b/doc/gmp/COPYING.LGPLv3" || return 1
	cp COPYINGv2 COPYINGv3 "$b/doc/gmp/" || return 1
	cp README NEWS "$b/doc/gmp/" || return 1

	cp "$HERE/../LICENSE" "$b/doc/gmp/LICENSE.amix" || return 1	# our files in this package: MIT

	# The on-box check.
	mkdir -p "$b/bin" || return 1
	cp gmp-test "$b/bin/gmp-test" || return 1
	chmod 0755 "$b/bin/gmp-test" || return 1

	# Verify the required payload.
	for f in \
		"$b/include/gmp.h" \
		"$b/lib/libgmp.a" \
		"$b/doc/gmp/COPYING.LGPLv3" \
		"$b/doc/gmp/COPYINGv2" \
		"$b/doc/gmp/COPYINGv3"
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

	# man pages: upstream has only a Texinfo manual
	. "$HERE/../tools/manpages.sh"
	amix_man "$HERE/man/gmp.3" 3
	amix_man "$HERE/man/gmp-test.1" 1
	amix_man_whatis
}
