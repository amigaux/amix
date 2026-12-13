# build.sh -- thttpd hooks for build/pkg/pkgbuild.sh.

# The HTTP Content-Length/Content-Range %lld formats use my_snprintf(),
# configured with HAVE_VSNPRINTF; vsnprintf is supplied by libamixc99.
# Directory-listing sizes use libamixc99 snprintf before libc fprintf.
# Statistics syslog formats use %ld because AMIX off_t/time_t are 32-bit.

post_configure() {
    THHTTPD_DEFS=$(sed -n 's/^DEFS[[:space:]]*=[[:space:]]*//p' Makefile)
    THHTTPD_INCLS=$(sed -n 's/^INCLS[[:space:]]*=[[:space:]]*//p' Makefile)
    MAKE_CFLAGS="$MAKE_CFLAGS $THHTTPD_DEFS $THHTTPD_INCLS"
}

make_args() {
    echo 'SUBDIRS='
}

stage() {
    EX="$DEST$PREFIX/share/examples/thttpd"
    mkdir -p "$DEST$PREFIX/sbin" "$DEST$PREFIX/man/man8" "$EX"
    mkdir -p "$DEST/etc/init.d" "$DEST/etc/rc0.d"
    mkdir -p "$DEST/etc/rc1.d" "$DEST/etc/rc2.d"

    cp thttpd "$DEST$PREFIX/sbin/thttpd"
    cp thttpd.8 "$DEST$PREFIX/man/man8/thttpd.8"
    cp "$HERE/files/thttpd.init" "$DEST/etc/init.d/thttpd"
    # postinstall copies thttpd.conf and index.html (into a new /var/www)
    # only where none exists; stats.cgi and stats.html are an example
    # the administrator turns on by hand (README.md)
    cp "$HERE/files/thttpd.conf" "$HERE/files/index.html" \
        "$HERE/files/stats.html" "$EX/"

    mkdir -p "$DEST$PREFIX/doc/thttpd"
    cp "$HERE/files/LICENSE" "$DEST$PREFIX/doc/thttpd/LICENSE"
    chmod 0644 "$DEST$PREFIX/doc/thttpd/LICENSE"
    chmod 0755 "$DEST$PREFIX/sbin/thttpd"
    chmod 0644 "$DEST$PREFIX/man/man8/thttpd.8"
    chmod 0755 "$DEST/etc/init.d/thttpd"

    # Install upstream and package-authored manual pages in the AMIX layout.
    . "$HERE/../tools/manpages.sh"
    amix_man_relayout
    amix_man "$HERE/man/thttpd.conf.5" 5
    amix_man "$HERE/man/stats.cgi.8" 8
    amix_man "$HERE/man/thttpd.init.8" 8
    amix_man_whatis
    chmod 0644 "$EX/thttpd.conf" "$EX/index.html" "$EX/stats.html"

    ln -sf /etc/init.d/thttpd "$DEST/etc/rc0.d/K38thttpd"
    ln -sf /etc/init.d/thttpd "$DEST/etc/rc1.d/K38thttpd"
    ln -sf /etc/init.d/thttpd "$DEST/etc/rc2.d/S78thttpd"

    if [ -z "$CC" ]; then
        echo "thttpd: CC is not set; cannot cross-compile stats.cgi" >&2
        return 1
    fi
    $CC $AMIX_CFLAGS $EXTRA_CFLAGS $MAKE_CFLAGS \
        -o "$EX/stats.cgi" "$HERE/files/stats.c" -lsocket -lnsl || return 1
    chmod 0755 "$EX/stats.cgi"

    echo "  thttpd staged: $DEST$PREFIX/sbin/thttpd"
}
