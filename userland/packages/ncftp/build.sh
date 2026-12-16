# build.sh -- NcFTP 3.2.7 hooks for build/pkg/pkgbuild.sh.

# GCC 14's missing AMIX declarations belong on make's compile lines, not
# configure probes; Autoconf declaration tests can conflict with them.
MAKE_CFLAGS="-include $AMIX_GCC14_DECLS"

# libsocket.so references syslog, which the link takes from the static
# syslog.o in AMIX libc.so; it implements vsyslog with vsprintf, which is
# why the final binaries import vsprintf. NcFTP's active 64-bit formats use COMPAT's printf family or
# libamixc99 snprintf/vsnprintf; HAVE_VSNPRINTF is asserted after configure.
AMIX_LL_PRINTF_REVIEWED="the vsprintf import comes from the static syslog.o (vsyslog) in AMIX libc.so, pulled in by libsocket.so syslog references; active long-long formats use COMPAT printf-family functions or libamixc99 snprintf/vsnprintf"

configure_args() {
    echo --with-ncurses
}

pre_configure() {
    NC=$(dep_tree ncurses)

    [ -f "$NC/dest$PREFIX/include/ncurses/ncurses.h" ] || {
        echo "[FAIL] ncurses headers missing from $NC/dest$PREFIX" >&2
        exit 1
    }

    [ -f "$NC/dest$PREFIX/lib/libncurses.a" ] || {
        echo "[FAIL] libncurses.a missing from $NC/dest$PREFIX" >&2
        exit 1
    }

    # Configure probes need the ncurses headers, but not the forced AMIX
    # declarations; MAKE_CFLAGS supplies those to the actual compilation.
    export CPPFLAGS="$CPPFLAGS -I$NC/dest$PREFIX/include/ncurses -I$NC/dest$PREFIX/include"

    # NcFTP's custom curses probe invokes CPP directly, without CPPFLAGS.
    AMIX_CPP="$AMIX_CPP -I$NC/dest$PREFIX/include/ncurses -I$NC/dest$PREFIX/include"
    export AMIX_CPP
    export LDFLAGS="-L$NC/dest$PREFIX/lib"

    # AMIX socket and networking libraries, shared, so the programs use the
    # box's libsocket.so and its fixes.
    export LIBS="-lsocket -lnsl -lresolv"

    # Report the AMIX target identity to NcFTP's configure script.
    NCFTP_UNAME_DIR="$BUILD/uname"
    mkdir -p "$NCFTP_UNAME_DIR"

    cat > "$NCFTP_UNAME_DIR/uname" <<'UNAME_EOF'
#!/bin/sh

case "$1" in
    -s) printf '%s\n' 'UNIX_System_V' ;;
    -n) printf '%s\n' 'amix' ;;
    -r) printf '%s\n' '4.0' ;;
    -v) printf '%s\n' '2.1c 0800430' ;;
    -m) printf '%s\n' 'Amiga (Unlimited)' ;;
    -p) printf '%s\n' 'm68k' ;;
    -a) printf '%s\n' 'UNIX_System_V amix 4.0 2.1c 0800430 Amiga (Unlimited) m68k unknown Unix System V' ;;
    *)  exec /usr/bin/uname "$@" ;;
esac
UNAME_EOF

    chmod 755 "$NCFTP_UNAME_DIR/uname"
    export PATH="$NCFTP_UNAME_DIR:$PATH"

    echo "  NcFTP target uname: $(uname -a)"
}

post_configure() {
    grep -E '^CURSESLIBS=-lncurses([[:space:]]|$)' vis/Makefile >/dev/null || {
        echo "[FAIL] vis/Makefile does not configure ncurses" >&2
        grep -E '^(CURSESLIBS|LIBS|LDFLAGS)=' vis/Makefile >&2
        exit 1
    }

    grep -E '^#define HAVE_SNPRINTF 1$' config.h >/dev/null || {
        echo "[FAIL] configure did not find snprintf" >&2
        exit 1
    }

    grep -E '^#define HAVE_VSNPRINTF 1$' config.h >/dev/null || {
        echo "[FAIL] configure did not find vsnprintf" >&2
        exit 1
    }

    echo "  NcFTP configured with ncurses, snprintf/vsnprintf and AMIX networking libraries"
}

post_build() {
    [ -f bin/ncftp ] || {
        echo "[FAIL] ncftp executable was not built" >&2
        exit 1
    }

    echo "  ncftp: $(file bin/ncftp)"
}

stage() {
    mkdir -p "$DEST$PREFIX/doc/ncftp" || return 1

    make install prefix="$DEST$PREFIX" exec_prefix="$DEST$PREFIX" || return 1

    cp doc/LICENSE.txt "$DEST$PREFIX/doc/ncftp/LICENSE.txt" || return 1
    chmod 755 "$DEST$PREFIX/doc/ncftp" || return 1
    chmod 644 "$DEST$PREFIX/doc/ncftp/LICENSE.txt" || return 1

    # Put upstream pages in the AMIX man layout, add the page upstream lacks,
    # then generate this package's whatis index.
    . "$HERE/../tools/manpages.sh" || return 1
    amix_man_relayout || return 1
    amix_man "$HERE/man/ncftpbookmarks.1" 1 || return 1
    amix_man_whatis || return 1
}
