# build.sh -- 7-Zip hooks for build/pkg/pkgbuild.sh.
# Hooks only; the reasons for the AMIX-specific build choices are below.

# Use upstream single-threaded mode on AMIX: the target has one CPU,
# so pthread-based parallel work adds overhead without CPU parallelism.
# Patch 0006 removes pthread header and POSIX synchronization dependencies
# for AMIX Z7_ST. No Pth headers or libraries are required by this build.
# Leave DISABLE_RAR and DISABLE_RAR_COMPRESS unset to retain RAR extraction.
# The upstream GCC makefile hard-codes 64-bit off_t feature macros; AMIX has
# 32-bit off_t, so override CFLAGS_BASE while retaining upstream warning flags.
# MY_ARCH passes the pinned AMIX target flags to both C and C++ compiles.
# The GCC 14 declaration shim is included in both compile paths.
ASM_REVIEWED="USE_ASM is unset; the GCC build uses the portable C/C++ implementation, not upstream architecture-specific assembler."

build() {
    bundle="$TREE/CPP/7zip/Bundles/Alone2"
    [ -d "$bundle" ] || {
        echo "[FAIL] 7-Zip Alone2 bundle directory missing: $bundle" >&2
        return 1
    }

    : > "$BUILD/make.log" || return 1
    echo "[build] compiling AMIX wchar compatibility object" >> "$BUILD/make.log"
    $CC $AMIX_CFLAGS -I"$HERE/compat" -include "$AMIX_GCC14_DECLS" \
        -O2 -Wall -Wextra -Werror -DNDEBUG -D_REENTRANT -fPIC \
        -c "$HERE/compat/wchar.c" -o "$BUILD/wchar-compat.o" \
        >> "$BUILD/make.log" 2>&1 || {
        echo "[FAIL] AMIX wchar compatibility compile failed; last 80 lines:" >&2
        tail -n 80 "$BUILD/make.log" >&2
        return 1
    }

    echo "[build] compiling AMIX POSIX compatibility object" >> "$BUILD/make.log"
    $CC $AMIX_CFLAGS -I"$HERE/compat" -include "$AMIX_GCC14_DECLS" -O2 -Wall -Wextra -Werror -DNDEBUG -D_REENTRANT -fPIC -c "$HERE/compat/amix-posix.c" -o "$BUILD/amix-posix.o" >> "$BUILD/make.log" 2>&1 || {
        echo "[FAIL] AMIX POSIX compatibility compile failed; last 80 lines:" >&2
        tail -n 80 "$BUILD/make.log" >&2
        return 1
    }

    (
        cd "$bundle" &&
        make -f ../../cmpl_gcc.mak \
            CC="$CC" \
            CXX="$CXX" \
            MY_ARCH="$AMIX_CFLAGS" \
            CFLAGS_BASE='-O2 -c -Werror -Wall -Wextra $(CFLAGS_WARN) -DNDEBUG -D_REENTRANT -fPIC' \
            CFLAGS_BASE2="-I$HERE/compat -include $AMIX_GCC14_DECLS -include $HERE/compat/amix-posix.h" \
            CXXFLAGS_BASE2="-I$HERE/compat -include $AMIX_GCC14_DECLS -include $HERE/compat/amix-posix.h" \
            LDFLAGS='-static-libstdc++ -static-libgcc' \
            MY_LIBS="$BUILD/wchar-compat.o $AMIX_COMPAT_LIB $BUILD/amix-posix.o" \
            ST_MODE=1 \
            LIB2= \
            V=1
    ) >> "$BUILD/make.log" 2>&1 || {
        echo "[FAIL] 7-Zip cross-build failed; last 80 lines of make.log:" >&2
        tail -n 80 "$BUILD/make.log" >&2
        return 1
    }
}

post_build() {
    binary="$TREE/CPP/7zip/Bundles/Alone2/b/g/7zz"
    [ -s "$binary" ] || {
        echo "[FAIL] expected 7zz binary was not produced: $binary" >&2
        return 1
    }
    [ -x "$binary" ] || chmod 0755 "$binary" || return 1
    echo "  built 7zz: $(wc -c < "$binary") bytes"
}

stage() {
    b="$DEST$PREFIX/bin"
    m="$DEST$PREFIX/man/man1"
    d="$DEST$PREFIX/doc/$NAME"

    mkdir -p "$b" "$m" "$d" || return 1
    cp "$TREE/CPP/7zip/Bundles/Alone2/b/g/7zz" "$b/7zz" || return 1
    ln -s "$PREFIX/bin/7zz" "$b/7zip" || return 1
    cp "$TREE/DOC/License.txt" "$d/License.txt" || return 1
    cp "$TREE/DOC/readme.txt" "$d/readme.txt" || return 1
    cp "$TREE/DOC/copying.txt" "$d/copying.txt" || return 1
    cp "$TREE/DOC/unRarLicense.txt" "$d/unrar.txt" || return 1
    cp "$HERE/../LICENSE" "$d/AMIXcompat.txt" || return 1

    cat > "$m/7zip.1" <<'MAN'
.TH 7ZIP 1 "November 2026" "7-Zip 26.06" "User Commands"
.SH NAME
7zip \- file archiver with high compression ratio
.SH SYNOPSIS
.B 7zip
.I command
.RI [ switches... ]
.I archive
.RI [ file... ]
.SH DESCRIPTION
.B 7zip
creates, tests, lists, updates, and extracts archives. The AMIX build
supports the formats and features compiled into the upstream 7-Zip
command-line bundle, including RAR archive listing, testing, and extraction.
The AMIX command is 7zip; the underlying upstream executable is 7zz.
It does not create RAR archives. See unrar.txt for the RAR code terms.
.SH COMMANDS
.TP
.B a
Add files to an archive.
.TP
.B d
Delete files from an archive.
.TP
.B e
Extract files without preserving directory paths.
.TP
.B l
List the contents of an archive.
.TP
.B t
Test the integrity of an archive.
.TP
.B u
Update files in an archive.
.TP
.B x
Extract files with their full directory paths.
.SH COMMON SWITCHES
.TP
.BI -o{dir}
Set the output directory for extraction.
.TP
.BI -p{password}
Set the archive password.
.TP
.B -r
Recurse through subdirectories.
.TP
.BI -t{type}
Select the archive type.
.TP
.B -y
Assume Yes on queries.
.SH NOTES
Run
.B 7zip -h
for the complete command and switch reference.
.SH SEE ALSO
.BR tar (1),
.BR gzip (1),
.BR bzip2 (1)
.SH COPYRIGHT
Copyright 1999\-2026 Igor Pavlov. See
.I /opt/amix/doc/7zip/License.txt,
.I /opt/amix/doc/7zip/copying.txt,
.I /opt/amix/doc/7zip/unrar.txt
and
.I /opt/amix/doc/7zip/AMIXcompat.txt
for upstream and compatibility licence terms and notices.
MAN

    chmod 0755 "$b/7zz" || return 1
    chmod 0644 "$d/License.txt" "$d/readme.txt" "$d/copying.txt" \
        "$d/unrar.txt" "$d/AMIXcompat.txt" "$m/7zip.1" || return 1

    # Man pages live in /opt/amix/man/<section>; keep the source in man/man1
    # for the shared relayout helper, which also writes the whatis index.
    . "$HERE/../tools/manpages.sh" || return 1
    amix_man_relayout || return 1
    amix_man_alias 7zz 1 7zip || return 1
    amix_man_whatis || return 1
}
