# build.sh -- dopewars hooks for build/pkg/pkgbuild.sh.

configure_args() {
    echo --enable-networking
}

pre_configure() {
    NC=$(dep_tree ncurses)
    export CPPFLAGS="-I$NC/dest$PREFIX/include/ncurses -I$NC/dest$PREFIX/include -DDATADIR=\\\"/var/opt/amix\\\""
    export LDFLAGS="-L$NC/dest$PREFIX/lib"
    export LIBS="-lsocket -lnsl"
    export ac_cv_sizeof_long_long=8
    export ac_cv_func_setvbuf_reversed=no
}

stage() {
    install -d "$DEST$PREFIX/bin" \
        "$DEST$PREFIX/doc/dopewars" \
        "$DEST$PREFIX/man/man6"

    install -m 0755 dopewars "$DEST$PREFIX/bin/dopewars"

    # The high-score file, /var/opt/amix/dopewars.sco, is made by
    # postinstall, not shipped: it is the players' data.

    for f in README COPYING LICENCE AUTHORS NEWS TODO example-cfg; do
        [ ! -f "$f" ] || install -m 0644 "$f" \
            "$DEST$PREFIX/doc/dopewars/$f"
    done

    install -m 0644 "$HERE/man/dopewars.6" \
        "$DEST$PREFIX/man/man6/dopewars.6"

    . "$HERE/../tools/manpages.sh"
    amix_man_relayout
    amix_man_whatis
}
