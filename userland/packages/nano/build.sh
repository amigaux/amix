
# build.sh -- GNU nano 9.3 hooks for build/pkg/pkgbuild.sh.

configure_args() {
	# the system nanorc nano reads first: /etc/nanorc (none is installed)
	echo --disable-threads --sysconfdir=/etc
}

pre_configure() {
    export SHELL=/bin/sh
    export gl_cv_cc_wallow=none
    export gl_cv_func_fnmatch_posix=yes

    NC="$AMIX_BUILD_ROOT/ncurses/dest$PREFIX"

    [ -f "$NC/include/ncurses/ncurses.h" ] || {
        echo "[FAIL] ncurses headers missing from $NC" >&2
        exit 1
    }
    [ -f "$NC/lib/libncurses.a" ] || {
        echo "[FAIL] libncurses.a missing from $NC" >&2
        exit 1
    }

    echo "  Regenerating configure"
    autoconf -f || {
        echo "[FAIL] autoconf failed" >&2
        exit 1
    }

    if grep -q 'PKG_CHECK_MODULES(NCURSESW' configure; then
        echo "[FAIL] NCURSESW pkg-config macro remains unexpanded" >&2
        exit 1
    fi

    export CPPFLAGS="-I$NC/include/ncurses -I$NC/include"
    export LDFLAGS="-L$NC/lib"
    export LIBS="-lnsl -lgen"
}

post_configure() {
	echo "  Configure completed for AMIX using ncurses"
	echo "  Threads disabled"
}

post_build() {
	[ -f src/nano ] || {
		echo "[FAIL] nano binary not built" >&2
		exit 1
	}

	echo "  nano: $(file src/nano)"

	# the smoke test's pty driver: built here, left in the tree
	# (tests/fixtures), not shipped
	echo "$CC $AMIX_CFLAGS -include $AMIX_GCC14_DECLS -o ptyrun $HERE/tests/ptyrun.c" >> "$BUILD/make.log"
	$CC $AMIX_CFLAGS -include "$AMIX_GCC14_DECLS" -o ptyrun "$HERE/tests/ptyrun.c" >> "$BUILD/make.log" 2>&1 || {
		echo "[FAIL] tests/ptyrun.c did not build; see $BUILD/make.log" >&2
		exit 1
	}
	echo "  box test helper built: ptyrun"
}

# syntax files whose names s5's 14 bytes cannot hold, and the names they
# get (nano includes them by a *.nanorc pattern)
SHORT_SYNTAX="autoconf:autoc changelog:chlog javascript:js makefile:make markdown:mdown nanohelp:nhelp nftables:nft"

stage() {
	b="$DEST$PREFIX"
	mkdir -p \
		"$b/bin" \
		"$b/man/man1" \
		"$b/man/man5" \
		"$b/share/nano/extra" \
		"$b/share/examples/nano" \
		"$b/doc/nano"

	cp src/nano "$b/bin/nano"
	# rnano is nano in restricted mode (argv[0]); a hard link, as the stock
	# pkgadd mangles a relative symlink target
	ln "$b/bin/nano" "$b/bin/rnano"
	cp doc/nano.1 doc/rnano.1 "$b/man/man1/"
	cp doc/nanorc.5 "$b/man/man5/"

	cp syntax/*.nanorc "$b/share/nano/"
	cp syntax/extra/*.nanorc "$b/share/nano/extra/"
	for m in $SHORT_SYNTAX; do
		mv "$b/share/nano/${m%%:*}.nanorc" "$b/share/nano/${m#*:}.nanorc"
	done
	# sample.nanorc as configure wrote it: includes under /opt/amix/share/nano
	cp doc/sample.nanorc "$b/share/examples/nano/sample.nanorc"

	for f in COPYING NEWS README AUTHORS; do
		[ ! -f "$f" ] || cp "$f" "$b/doc/nano/"
	done

	chmod 0755 "$b/bin/nano"
	chmod 0644 "$b/man/man1"/* "$b/man/man5"/* "$b/share/nano"/*.nanorc \
		"$b/share/nano/extra"/* "$b/share/examples/nano"/* "$b/doc/nano"/*

	. "$HERE/../tools/manpages.sh"
	amix_man_relayout
	amix_man_whatis
}
