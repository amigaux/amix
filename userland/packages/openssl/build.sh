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

# The variant: static (amix-m68k, no-shared) or shared (amix-m68k-shared:
# libcrypto.so.3 and libssl.so.3 beside the .a files, which are then built
# position-independent too, and the openssl command linked to the .so files).
OPENSSL_TARGET=amix-m68k OPENSSL_LIBKIND=no-shared
if [ "$VARIANT" = shared ]; then
    OPENSSL_TARGET=amix-m68k-shared
    OPENSSL_LIBKIND="shared -Wl,-rpath,$PREFIX/lib"
fi
# the toolchain's shared-library checks (check-got-addend, check-dynstr-order)
G14TOOLS=${AMIX_GCC14_PREFIX:+$AMIX_GCC14_PREFIX/../../tools}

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
        ./Configure $OPENSSL_TARGET \
        --prefix="$PREFIX" \
        --openssldir="$PREFIX/ssl" \
        --libdir=lib \
        -lsocket \
        -lnsl \
        $OPENSSL_LIBKIND \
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

    echo "  OpenSSL configured: $OPENSSL_TARGET, ${OPENSSL_LIBKIND%% *}, no-asm, no-threads, no-dgram"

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
        echo 'ssl/libssl-lib-bio_ssl.o ssl/libssl-shlib-bio_ssl.o: override CFLAGS += -fno-jump-tables'
        echo 'crypto/x509/libcrypto-lib-v3_timespec.o crypto/x509/libcrypto-shlib-v3_timespec.o: override CFLAGS += -fno-jump-tables'
        echo 'apps/openssl-bin-s_client.o: override CFLAGS += -fno-jump-tables'
        # The shared variant's position-independent file_ctrl: two tables
        # the gate cannot size.
        echo 'crypto/bio/libcrypto-shlib-bss_file.o: override CFLAGS += -fno-jump-tables'
        # Loops in place of the unrolled bignum and SHA-512 code: faster
        # here (the 68020-68060 caches are small) and smaller.
        echo 'crypto/bn/libcrypto-lib-%.o crypto/bn/libcrypto-shlib-%.o: override CFLAGS += -DOPENSSL_SMALL_FOOTPRINT'
        echo 'crypto/sha/libcrypto-lib-sha512.o crypto/sha/libcrypto-shlib-sha512.o: override CFLAGS += -DOPENSSL_SMALL_FOOTPRINT'
        # The assembly: the CPU flags alone, no C declarations.
        echo "crypto/aes/libcrypto-lib-aes-m68k.o crypto/libcrypto-lib-muldi3.o crypto/aes/libcrypto-shlib-aes-m68k.o crypto/libcrypto-shlib-muldi3.o: override CFLAGS = $AMIX_ARCH_FLAGS"
        echo "crypto/bn/libcrypto-lib-bn-m68k.o crypto/poly1305/libcrypto-lib-poly1305-m68k.o crypto/bn/libcrypto-shlib-bn-m68k.o crypto/poly1305/libcrypto-shlib-poly1305-m68k.o: override CFLAGS = $AMIX_ARCH_FLAGS"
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

    # The shared variant: libgcc.a's __fixdfdi is not position-independent
    # (an absolute jsr to __fixunsdfdi, a text relocation; crypto/params.c
    # converts a double to int64), so a PIC copy links ahead of it, as in CDE.
    if [ "$VARIANT" = shared ]; then
        $CC $AMIX_CFLAGS -fPIC -fvisibility=hidden -c -o "$BUILD/fixdfdi.o" "$HERE/files/fixdfdi.c" || return 1
        rm -f -- "$BUILD/libfixdfdi.a"
        $AR rc "$BUILD/libfixdfdi.a" "$BUILD/fixdfdi.o" || return 1
        OPENSSL_EX_LIBS="$OPENSSL_EX_LIBS $BUILD/libfixdfdi.a"
    fi

    echo "  OpenSSL link libraries: $OPENSSL_EX_LIBS"

    # The shared variant: OpenSSL's export lists, kept, as one anonymous
    # version node. Its own scripts name versions (OPENSSL_3.0.0 ...), which
    # Amix's runtime linker does not know; local: * keeps the rest hidden.
    if [ "$VARIANT" = shared ]; then
        openssl_logged_make ld.log libcrypto.ld libssl.ld || return 1
        for _openssl_v in libcrypto.ld libssl.ld; do
            perl -ne 'push @g, $1 if /^\s+([A-Za-z_][A-Za-z0-9_]*);$/;
                END { print "{\n    global:\n"; print "        $_;\n" for @g; print "    local: *;\n};\n" }' \
                $_openssl_v > $_openssl_v.anon || return 1
            mv -- $_openssl_v.anon $_openssl_v || return 1
        done
        echo "  version scripts: $(grep -c ';$' libcrypto.ld) and $(grep -c ';$' libssl.ld) lines, anonymous"
    fi

    # Build only the libraries and the OpenSSL command.
    # Do not use build_programs or the general install target:
    # those pull in unwanted fuzz-program builds.
    openssl_logged_make make.log build_libs apps/openssl || return 1
}

# openssl_needed FILE: its NEEDED entries, one line, in order
openssl_needed() {
    "$READELF" -dW "$1" | sed -n 's/.*(NEEDED).*\[\(.*\)\]$/\1/p' | tr '\n' ' ' | sed 's/ $//'
}

# The shared variant's gates: what each file needs and names, no symbol
# versions (Amix's runtime linker ignores them; the harness's UNDEF gate
# reads name@VERSION as another name), no text relocations, and the
# toolchain's two checks.
openssl_shared_gates() {
    [ -x "$READELF" ] || { echo "[FAIL] no readelf: READELF=$READELF" >&2; return 1; }
    for _openssl_g in \
        "libcrypto.so.3|libcrypto.so.3|libsocket.so libnsl.so libamixrt.so.1" \
        "libssl.so.3|libssl.so.3|libcrypto.so.3 libsocket.so libnsl.so libamixrt.so.1" \
        "apps/openssl||libssl.so.3 libcrypto.so.3 libsocket.so libnsl.so"; do
        _openssl_f=${_openssl_g%%|*}
        _openssl_r=${_openssl_g#*|}
        _openssl_so=${_openssl_r%%|*}
        _openssl_want=${_openssl_r#*|}
        [ -s "$_openssl_f" ] || { echo "[FAIL] $_openssl_f not built" >&2; return 1; }
        _openssl_dyn=$("$READELF" -dW "$_openssl_f") || return 1
        _openssl_got=$(openssl_needed "$_openssl_f")
        [ "$_openssl_got" = "$_openssl_want" ] || {
            echo "[FAIL] $_openssl_f needs: $_openssl_got" >&2
            echo "       expected: $_openssl_want" >&2
            return 1
        }
        if [ -n "$_openssl_so" ]; then
            echo "$_openssl_dyn" | grep -q "(SONAME).*\[$_openssl_so\]\$" || {
                echo "[FAIL] $_openssl_f: soname is not $_openssl_so" >&2; return 1; }
        fi
        echo "$_openssl_dyn" | grep -q "(RPATH).*\[$PREFIX/lib\]\$" || {
            echo "[FAIL] $_openssl_f: rpath is not $PREFIX/lib" >&2; return 1; }
        if echo "$_openssl_dyn" | grep -q -e TEXTREL -e '(VERSYM)' -e '(VERDEF' -e '(VERNEED'; then
            echo "[FAIL] $_openssl_f has text relocations or symbol versions:" >&2
            echo "$_openssl_dyn" | grep -e TEXTREL -e '(VER' >&2
            return 1
        fi
        if $NM -D "$_openssl_f" | grep -q '@'; then
            echo "[FAIL] $_openssl_f: versioned symbols:" >&2
            $NM -D "$_openssl_f" | grep '@' | head -5 >&2
            return 1
        fi
    done
    _openssl_po=$(find crypto ssl providers -name '*-shlib-*.o' | LC_ALL=C sort)
    python3 -I "$G14TOOLS/check-got-addend.py" $_openssl_po > "$BUILD/got-addend.log" 2>&1 || {
        tail -20 "$BUILD/got-addend.log" >&2; echo "[FAIL] check-got-addend" >&2; return 1; }
    python3 -I "$G14TOOLS/check-dynstr-order.py" libcrypto.so.3 libssl.so.3 apps/openssl > "$BUILD/dynstr.log" 2>&1 || {
        tail -20 "$BUILD/dynstr.log" >&2; echo "[FAIL] check-dynstr-order" >&2; return 1; }
    echo "  shared: NEEDED, sonames and rpath as expected; no symbol versions, no TEXTREL;" \
        "$(echo "$_openssl_po" | wc -l) PIC objects got-addend clean, dynstr-order clean"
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

    [ "$VARIANT" = static ] || openssl_shared_gates || return 1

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

    if [ "$VARIANT" = shared ]; then
        # The lib*.so links name their absolute targets (the stock pkgadd).
        for _openssl_l in libcrypto libssl; do
            rm -f -- "${DEST:?}$PREFIX/lib/$_openssl_l.so"
            ln -s "$PREFIX/lib/$_openssl_l.so.3" "$DEST$PREFIX/lib/$_openssl_l.so" || return 1
        done
    fi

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

    # The shared variant: openssl(1) also says where its libraries are and
    # how a program links them.
    _openssl_main=doc/man1/openssl.pod
    if [ "$VARIANT" = shared ]; then
        _openssl_main=$BUILD/man/openssl-main.pod
        perl -pe 'print <<"EOT" if /^=head1 SEE ALSO/;
=head1 SHARED LIBRARIES

On Amix this package installs the shared libraries
F</opt/amix/lib/libcrypto.so.3> and F</opt/amix/lib/libssl.so.3>, with the
static F<libcrypto.a> and F<libssl.a> beside them; this B<openssl> uses the
shared ones. A program links them with
B<-L/opt/amix/lib -Wl,-rpath,/opt/amix/lib -lssl -lcrypto -lsocket -lnsl>,
the headers under F</opt/amix/include>, and needs this package installed to
run. B<-Wl,-Bstatic -lssl -lcrypto -Wl,-Bdynamic> links the static libraries
instead. The shared libraries need F</usr/lib/libamixrt.so.1> (B<amixrt> 1.0-5
or later) and carry no symbol versions. An update of this package updates
every program linked with the shared libraries; a program linked with the
static ones must be built again.

EOT' doc/man1/openssl.pod > "$_openssl_main" || return 1
        grep -q '^=head1 SHARED LIBRARIES' "$_openssl_main" || {
            echo "[FAIL] openssl(1): no SHARED LIBRARIES section" >&2
            return 1
        }
    fi

    for _openssl_p in $_openssl_pages \
        doc/man1/openssl-format-options.pod:ossl-formatopt \
        doc/man1/openssl-namedisplay-options.pod:ossl-nameopt \
        doc/man1/openssl-passphrase-options.pod:ossl-passopt \
        doc/man1/openssl-verification-options.pod:ossl-verifyopt \
        "$_openssl_main:openssl"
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
