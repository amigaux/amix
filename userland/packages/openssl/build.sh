# build.sh -- OpenSSL 3.5.10 hooks for build/pkg/pkgbuild.sh.
AMIX_LL_PRINTF_REVIEWED="OpenSSL %lld and %ju conversions use BIO_printf/BIO_vprintf and its internal _dopr formatter. The vsprintf import comes from native syslog: OpenSSL syslog call sites use ordinary %s, %.*s, %ld and %d formats or preformatted vsnprintf strings; the inspected libsocket format strings use %s, %d and %x."
ASM_REVIEWED="OpenSSL is configured no-asm, so none of its own assembly is built. Two NetBSD m68k files are (patch 06, files/): aes-m68k.S and muldi3.S; and two of ours (patches 09, 10): bn-m68k.S and poly1305-m68k.S, written by files/gen-poly.py. All four are 68020 code without the 64-bit mulu.l and divu.l the 68060 lacks; the 68060 gate scans the result."

# Preserve the same build settings for installation targets.
OPENSSL_CFLAGS=
OPENSSL_EX_LIBS=

openssl_make() {
    make CC="$CC" AR="$AR" RANLIB="$RANLIB" \
        CFLAGS="$OPENSSL_CFLAGS" \
        EX_LIBS="$OPENSSL_EX_LIBS" \
        "$@"
}

# Run a Make target with a separate diagnostic log.
openssl_logged_make() {
    _openssl_log=$1
    shift

    if openssl_make "$@" > "$BUILD/$_openssl_log" 2>&1; then
        return 0
    fi

    echo "[FAIL] OpenSSL make target failed: $*" >&2
    echo "       See $BUILD/$_openssl_log" >&2
    tail -35 "$BUILD/$_openssl_log" >&2
    return 1
}

build() {
    # NetBSD's m68k AES and __muldi3 (patch 06 names them), and the
    # Configure target with 32-bit bignum words.
    cp "$HERE/files/aes-m68k.S" crypto/aes/aes-m68k.S || return 1
    cp "$HERE/files/muldi3.S" crypto/muldi3.S || return 1
    mkdir -p crypto/amix/machine || return 1
    cp "$HERE/files/asm.h" crypto/amix/machine/asm.h || return 1
    cp "$HERE/files/99-amix.conf" Configurations/99-amix.conf || return 1

    # Our bignum word routines and poly1305_blocks (patches 09 and 10).
    cp "$HERE/files/bn-m68k.S" crypto/bn/bn-m68k.S || return 1
    python3 "$HERE/files/gen-poly.py" crypto/poly1305/poly1305-m68k.S || return 1

    # OpenSSL uses its own Perl Configure script, not Autoconf.
    # no-dgram: the datagram BIO needs sockaddr_storage, which Amix lacks
    # (it takes DTLS and QUIC with it).
    CC="$CC" AR="$AR" RANLIB="$RANLIB" \
        ./Configure amix-m68k \
        --prefix="$PREFIX" \
        --openssldir="$PREFIX/ssl" \
        --libdir=lib \
        -lsocket \
        -lnsl \
        no-shared \
        no-asm \
        no-threads \
        no-dso \
        no-engine \
        no-dgram \
        > "$BUILD/configure.log" 2>&1 || {
            echo "[FAIL] OpenSSL Configure failed; see $BUILD/configure.log" >&2
            tail -25 "$BUILD/configure.log" >&2
            return 1
        }

    grep -q 'THIRTY_TWO_BIT' configdata.pm && ! grep -q '"BN_LLONG"' configdata.pm || {
        echo "[FAIL] Configure did not take amix-m68k's bn_ops THIRTY_TWO_BIT" >&2
        return 1
    }

    echo "  OpenSSL configured: amix-m68k, no-shared, no-asm, no-threads, no-dgram"

    # AMIX compiler and package flags; -fno-reorder-blocks is NetBSD's m68k
    # flag (smaller code, the same speed).
    OPENSSL_CFLAGS="$AMIX_CFLAGS -fno-reorder-blocks $EXTRA_CFLAGS $MAKE_CFLAGS"

    # GCC14 compatibility declarations.
    OPENSSL_CFLAGS="$OPENSSL_CFLAGS -include $AMIX_GCC14_DECLS"

    # Common/package compatibility headers.
    OPENSSL_CFLAGS="$OPENSSL_CFLAGS${AMIX_COMPAT_CPPFLAGS:+ $AMIX_COMPAT_CPPFLAGS}"

    # Per-object flags.
    {
        # The 68060 gate cannot size these switch tables, or decodes across
        # the end of one (s_client.c).
        echo 'ssl/libssl-lib-bio_ssl.o: override CFLAGS += -fno-jump-tables'
        echo 'crypto/x509/libcrypto-lib-v3_timespec.o: override CFLAGS += -fno-jump-tables'
        echo 'apps/openssl-bin-s_client.o: override CFLAGS += -fno-jump-tables'
        # Loops in place of the unrolled bignum and SHA-512 code: faster
        # here (the 68020-68060 caches are small) and smaller.
        echo 'crypto/bn/libcrypto-lib-%.o: override CFLAGS += -DOPENSSL_SMALL_FOOTPRINT'
        echo 'crypto/sha/libcrypto-lib-sha512.o: override CFLAGS += -DOPENSSL_SMALL_FOOTPRINT'
        # The assembly: the CPU flags alone, no C declarations.
        echo "crypto/aes/libcrypto-lib-aes-m68k.o crypto/libcrypto-lib-muldi3.o: override CFLAGS = $AMIX_ARCH_FLAGS"
        echo "crypto/bn/libcrypto-lib-bn-m68k.o crypto/poly1305/libcrypto-lib-poly1305-m68k.o: override CFLAGS = $AMIX_ARCH_FLAGS"
    } >> Makefile

    # Capture the normal OpenSSL link libraries from Configure.
    OPENSSL_EX_LIBS=$(sed -n 's/^EX_LIBS[[:space:]]*=[[:space:]]*//p' Makefile)

    [ -n "$OPENSSL_EX_LIBS" ] || {
        echo "[FAIL] Could not read EX_LIBS from generated Makefile" >&2
        return 1
    }

    if [ -n "$AMIX_COMPAT_LIB" ]; then
        OPENSSL_EX_LIBS="$OPENSSL_EX_LIBS $AMIX_COMPAT_LIB"
    fi

    echo "  OpenSSL link libraries: $OPENSSL_EX_LIBS"

    # Build only the static libraries and OpenSSL command.
    # Do not use build_programs or the general install target:
    # those pull in unwanted fuzz-program builds.
    openssl_logged_make make.log build_libs apps/openssl || return 1
}

post_build() {
    [ -s libcrypto.a ] || {
        echo "[FAIL] libcrypto.a not built" >&2
        return 1
    }

    [ -s libssl.a ] || {
        echo "[FAIL] libssl.a not built" >&2
        return 1
    }

    [ -s apps/openssl ] || {
        echo "[FAIL] apps/openssl not built" >&2
        return 1
    }

    # NetBSD's AES in place of aes_core.c, and its __muldi3; our bignum
    # word routines and poly1305_blocks.
    _openssl_members=$($AR t libcrypto.a)
    for _openssl_m in libcrypto-lib-aes-m68k.o libcrypto-lib-muldi3.o \
        libcrypto-lib-bn-m68k.o libcrypto-lib-poly1305-m68k.o; do
        echo "$_openssl_members" | grep -qx "$_openssl_m" || {
            echo "[FAIL] libcrypto.a has no $_openssl_m" >&2
            return 1
        }
    done
    if echo "$_openssl_members" | grep -q 'aes_core'; then
        echo "[FAIL] libcrypto.a still holds aes_core.o" >&2
        return 1
    fi

    # One definition of each: the assembly's, not bn_asm.c's or poly1305.c's.
    for _openssl_s in bn_mul_add_words bn_mul_words bn_sqr_words \
        bn_add_words bn_sub_words poly1305_blocks_m68k; do
        _openssl_n=$($NM libcrypto.a | grep -c " T $_openssl_s\$")
        [ "$_openssl_n" = 1 ] || {
            echo "[FAIL] libcrypto.a defines $_openssl_s $_openssl_n times" >&2
            return 1
        }
    done

    echo "  libcrypto.a (with NetBSD aes-m68k.o, muldi3.o; bn-m68k.o, poly1305-m68k.o), libssl.a and apps/openssl built"
}

# openssl_page POD SECT NAME -- install one upstream page as NAME: its
# NAME entry names NAME, and its links follow the renames listed in
# OPENSSL_PAGE_MAP ("upstream installed,...").
openssl_page() {
    perl -e '
        my ($map, $name) = @ARGV;
        my %to = map { split / / } split /,/, $map;
        local $/; $_ = <STDIN>;
        s/(=head1 NAME\s+)([^\n]*?) - /$1$name - /;
        s/L<((?:[^|>]*\|)?)([\w.-]+)\((\d)\)/"L<$1" . ($to{$2} || $2) . "($3)"/ge;
        print;
    ' "$OPENSSL_PAGE_MAP" "$3" < "$1" > "$BUILD/man/$3.pod" || return 1
    _openssl_up=$(echo "$3" | tr 'a-z' 'A-Z')
    pod2man --name="$_openssl_up" --section="$2" --center=OpenSSL \
        --date="$OPENSSL_RELEASE_DATE" --release="$VERSION" \
        "$BUILD/man/$3.pod" > "$BUILD/man/$3.$2" || return 1
    grep -q 'Copyright' "$BUILD/man/$3.$2" || {
        echo "[FAIL] $3($2): no Copyright section" >&2
        return 1
    }
    amix_man "$BUILD/man/$3.$2" "$2" "$3" || return 1
}

stage() {
    # Install development files for dependent packages.
    # This does not invoke OpenSSL's full runtime-program build.
    openssl_logged_make install-dev.log \
        install_dev DESTDIR="$DEST" || return 1

    # install_ssldirs copies OpenSSL's auxiliary Perl scripts into ssl/misc,
    # which is removed below: generate them first.
    openssl_logged_make ssl-scripts.log apps/CA.pl apps/tsget.pl || return 1

    # Install OpenSSL's normal runtime configuration and directories.
    openssl_logged_make install-ssldirs.log \
        install_ssldirs DESTDIR="$DEST" || return 1

    # Not packaged: the pkg-config and CMake files (nothing on Amix reads
    # them), the Perl scripts in misc (no Perl on Amix), the .dist copies
    # (openssl.cnf is a conffile: an upgrade keeps an edited one and puts
    # the new default beside it as .new) and ct_log_list.cnf (an empty
    # template, its name over s5's 14 bytes; README.md).
    rm -rf -- "${DEST:?}$PREFIX/lib/pkgconfig" "${DEST:?}$PREFIX/lib/cmake" \
        "${DEST:?}$PREFIX/ssl/misc" || return 1
    rm -f -- "${DEST:?}$PREFIX/ssl/openssl.cnf.dist" \
        "${DEST:?}$PREFIX/ssl/ct_log_list.cnf" \
        "${DEST:?}$PREFIX/ssl/ct_log_list.cnf.dist" || return 1

    [ -s apps/openssl ] || {
        echo "[FAIL] apps/openssl missing" >&2
        return 1
    }

    # Runtime executable.
    mkdir -p "$DEST$PREFIX/bin" || return 1
    cp apps/openssl "$DEST$PREFIX/bin/openssl" || return 1
    chmod 0755 "$DEST$PREFIX/bin/openssl" || return 1

    # Private key directory permissions.
    chmod 0700 "$DEST$PREFIX/ssl/private" || return 1

    # Manual pages: openssl(1), a page for each command this build has, the
    # option pages they share, and the configuration file. Upstream's
    # openssl-<command> names are over 14 bytes or could meet a stock page
    # (passwd), so they are installed as ossl-<command>; config(5) is
    # openssl.cnf(5), the file it describes.
    . "$HERE/../tools/manpages.sh" || return 1

    command -v pod2man >/dev/null 2>&1 || {
        echo "[FAIL] pod2man is required to generate OpenSSL manuals" >&2
        return 1
    }

    OPENSSL_RELEASE_DATE=$(sed -n 's/^RELEASE_DATE=//p' Makefile)
    [ -n "$OPENSSL_RELEASE_DATE" ] || {
        echo "[FAIL] Could not read RELEASE_DATE from generated Makefile" >&2
        return 1
    }

    _openssl_cmds=$(sed -n 's/^ *{FT_general, "\([a-z0-9_]*\)",.*/\1/p' apps/progs.c)
    [ -n "$_openssl_cmds" ] || {
        echo "[FAIL] no commands in apps/progs.c" >&2
        return 1
    }

    OPENSSL_PAGE_MAP="config openssl.cnf"
    OPENSSL_PAGE_MAP="$OPENSSL_PAGE_MAP,openssl-format-options ossl-formatopt"
    OPENSSL_PAGE_MAP="$OPENSSL_PAGE_MAP,openssl-namedisplay-options ossl-nameopt"
    OPENSSL_PAGE_MAP="$OPENSSL_PAGE_MAP,openssl-passphrase-options ossl-passopt"
    OPENSSL_PAGE_MAP="$OPENSSL_PAGE_MAP,openssl-verification-options ossl-verifyopt"
    _openssl_pages=
    for _openssl_c in $_openssl_cmds; do
        case $_openssl_c in
        help) continue ;;                           # openssl(1) describes it
        fipsinstall) _openssl_n=ossl-fipsinst ;;    # ossl-fipsinstall is 16 bytes
        *) _openssl_n=ossl-$_openssl_c ;;
        esac
        _openssl_pod=doc/man1/openssl-$_openssl_c.pod
        if [ ! -f "$_openssl_pod" ] && [ -f "$_openssl_pod.in" ]; then
            openssl_logged_make docs.log "$_openssl_pod" || return 1
        fi
        [ -f "$_openssl_pod" ] || {
            echo "[FAIL] the command $_openssl_c has no page $_openssl_pod" >&2
            return 1
        }
        OPENSSL_PAGE_MAP="$OPENSSL_PAGE_MAP,openssl-$_openssl_c $_openssl_n"
        _openssl_pages="$_openssl_pages $_openssl_pod:$_openssl_n"
    done

    mkdir -p "$BUILD/man" || return 1
    for _openssl_p in $_openssl_pages \
        doc/man1/openssl-format-options.pod:ossl-formatopt \
        doc/man1/openssl-namedisplay-options.pod:ossl-nameopt \
        doc/man1/openssl-passphrase-options.pod:ossl-passopt \
        doc/man1/openssl-verification-options.pod:ossl-verifyopt \
        doc/man1/openssl.pod:openssl
    do
        openssl_page "${_openssl_p%%:*}" 1 "${_openssl_p#*:}" || return 1
    done
    openssl_page doc/man5/config.pod 5 openssl.cnf || return 1
    openssl_page doc/man5/x509v3_config.pod 5 x509v3_config || return 1

    amix_man_whatis || return 1

    # Package documentation.
    mkdir -p "$DEST$PREFIX/doc/openssl" || return 1

    # Verify the upstream OpenSSL 3.5 licence (Apache-2.0) is complete.
    [ -s LICENSE.txt ] || {
        echo "[FAIL] OpenSSL LICENSE.txt is missing or empty" >&2
        return 1
    }

    for notice in \
        "Apache License" \
        "Version 2.0, January 2004" \
        "TERMS AND CONDITIONS FOR USE" \
        "END OF TERMS AND CONDITIONS"
    do
        grep -qi "$notice" LICENSE.txt || {
            echo "[FAIL] OpenSSL LICENSE.txt is missing required notice: $notice" >&2
            return 1
        }
    done

    cp LICENSE.txt "$DEST$PREFIX/doc/openssl/LICENSE" || return 1
    chmod 0644 "$DEST$PREFIX/doc/openssl/LICENSE" || return 1

    # The BSD-2-Clause notices of the two NetBSD files, which their second
    # condition asks a binary distribution to carry; and ours for the
    # bignum and Poly1305 assembly.
    for _openssl_n in NOTICE.aes NOTICE.muldi3 NOTICE.m68k; do
        cp "$HERE/files/$_openssl_n" "$DEST$PREFIX/doc/openssl/$_openssl_n" || return 1
        chmod 0644 "$DEST$PREFIX/doc/openssl/$_openssl_n" || return 1
    done
}
