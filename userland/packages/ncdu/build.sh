# build.sh -- ncdu 1.19 hooks for build/pkg/pkgbuild.sh.

configure_args() {
    echo --with-ncurses
}

pre_configure() {
    NC=$(dep_tree ncurses)

    [ -x ./configure ] || {
        echo "[FAIL] generated configure script is missing" >&2
        exit 1
    }

    [ -f "$NC/dest$PREFIX/include/ncurses/ncurses.h" ] || {
        echo "[FAIL] ncurses headers missing from $NC/dest$PREFIX" >&2
        exit 1
    }

    [ -f "$NC/dest$PREFIX/lib/libncurses.a" ] || {
        echo "[FAIL] libncurses.a missing from $NC/dest$PREFIX" >&2
        exit 1
    }

    export CPPFLAGS="-I$NC/dest$PREFIX/include/ncurses -I$NC/dest$PREFIX/include"
    export LDFLAGS="-L$NC/dest$PREFIX/lib"
}

post_configure() {
    grep -E '^LIBS[[:space:]]*=.*-lncurses([[:space:]]|$)' Makefile >/dev/null || {
        echo "[FAIL] configured Makefile does not link against -lncurses" >&2
        grep -E '^(LIBS|LDFLAGS)[[:space:]]*=' Makefile >&2
        exit 1
    }

    echo "  ncdu configured with narrow ncurses"
}

post_build() {
    [ -f ncdu ] || {
        echo "[FAIL] ncdu executable was not built" >&2
        exit 1
    }

    [ -f ncdu.1 ] || {
        echo "[FAIL] ncdu.1 manual page is missing" >&2
        exit 1
    }

    echo "  ncdu: $(file ncdu)"
}

stage() {
    mkdir -p \
        "$DEST$PREFIX/bin" \
        "$DEST$PREFIX/man/man1" \
        "$DEST$PREFIX/doc/ncdu"

    install -m 0755 ncdu "$DEST$PREFIX/bin/ncdu"
    install -m 0644 ncdu.1 "$DEST$PREFIX/man/man1/ncdu.1"
    install -m 0644 COPYING "$DEST$PREFIX/doc/ncdu/COPYING"
}
