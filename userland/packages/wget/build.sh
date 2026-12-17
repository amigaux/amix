# build.sh -- Wget 1.25.0 configure hooks.

AMIX_LL_PRINTF_REVIEWED="HSTS 64-bit output uses COMPAT fprintf/vfprintf and gnulib rpl_vsnprintf; HSTS input uses gnulib rpl_strtoll. HSTS 64-bit fields do not use native vsprintf. The static libcrypto's %lld and %ju conversions use BIO_printf/BIO_vprintf and its internal _dopr formatter."

MAKE_CFLAGS="-include config.h -include $AMIX_GCC14_DECLS"


make_args() {
    echo V=1
}

pre_configure() {
    export gl_cv_have_unlimited_file_name_length=yes
    # Wget uses POSIX matching and FNM_CASEFOLD; AMIX COMPAT fnmatch
    # implements those flags. Wget does not use FNM_EXTMATCH.
    export gl_cv_func_fnmatch_posix=yes
    export gl_cv_func_fnmatch_gnu=yes

    # Make the native AMIX resolver visible to configure's function probes.
    export LIBS="${LIBS:+$LIBS }-lsocket -lnsl"
    OPENSSL=$(dep_tree openssl)
    OPENSSL_PREFIX="$OPENSSL/dest$PREFIX"

    [ -f "$OPENSSL_PREFIX/include/openssl/ssl.h" ] || {
        echo "[FAIL] OpenSSL headers missing from $OPENSSL_PREFIX" >&2
        exit 1
    }

    [ -f "$OPENSSL_PREFIX/lib/libssl.a" ] || {
        echo "[FAIL] libssl.a missing from $OPENSSL_PREFIX" >&2
        exit 1
    }

    [ -f "$OPENSSL_PREFIX/lib/libcrypto.a" ] || {
        echo "[FAIL] libcrypto.a missing from $OPENSSL_PREFIX" >&2
        exit 1
    }

    # In place of pkg-config.  configure defines HAVE_LIBSSL in config.h
    # itself; its CFLAGS do not reach make's compile lines, CPPFLAGS do.
    export OPENSSL_CFLAGS="-I$OPENSSL_PREFIX/include"
    export OPENSSL_LIBS="-L$OPENSSL_PREFIX/lib -lssl -lcrypto -lsocket -lnsl"

    # Make OpenSSL headers available to every compilation.
    export CPPFLAGS="$CPPFLAGS -I$OPENSSL_PREFIX/include"

    # Make OpenSSL libraries available to configure's link probes.
    export LDFLAGS="$LDFLAGS -L$OPENSSL_PREFIX/lib"
}

configure_args() {
    echo \
        --with-ssl=openssl \
        --without-libpsl \
        --without-zlib \
        --disable-pcre2 \
        --disable-pcre \
        --disable-threads
}

stage() {
    b="$DEST$PREFIX/bin"
    e="$DEST$PREFIX/etc"
    d="$DEST$PREFIX/doc/wget"

    [ -x src/wget ] || {
        echo "[FAIL] src/wget missing" >&2
        exit 1
    }
    [ -f doc/wget.1 ] || {
        echo "[FAIL] generated doc/wget.1 missing" >&2
        exit 1
    }
    [ -f doc/sample.wgetrc ] || {
        echo "[FAIL] doc/sample.wgetrc missing" >&2
        exit 1
    }

    mkdir -p "$b" "$e" "$d" || exit 1
    cp src/wget "$b/wget" || exit 1
    cp doc/sample.wgetrc "$e/wgetrc" || exit 1
    cp COPYING NEWS README "$d/" || exit 1

    # OpenSSL is linked in: its licence, the notices of the BSD code in
    # libcrypto.a (NetBSD __muldi3, the m68k AES routines) and of its m68k
    # bignum and Poly1305 routines.
    o="$(dep_tree openssl)/dest$PREFIX/doc/openssl"
    cp "$o/LICENSE" "$d/LICENSE.openssl" || exit 1
    cp "$o/NOTICE.aes" "$o/NOTICE.m68k" "$o/NOTICE.muldi3" "$d/" || exit 1

    chmod 0755 "$b/wget" || exit 1
    chmod 0644 "$e/wgetrc" "$d"/* || exit 1

    . "$HERE/../tools/manpages.sh"
    amix_man doc/wget.1 1 || exit 1
    amix_man "$HERE/man/wgetrc.5" 5 || exit 1
    amix_man_whatis || exit 1
}
