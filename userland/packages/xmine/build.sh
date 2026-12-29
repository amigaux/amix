# build.sh -- xmine 1.0.3-Xaw hooks for build/pkg/pkgbuild.sh.
#
# The upstream Makefile is a generated FreeBSD/XFree86 Makefile. It contains
# host-specific compiler, CPU and installation paths and is not used here.
#
# Compile Canvas.c and xmine.c directly with the AMIX GCC14 toolchain.
# The X11 library selection and shared link setup follow x11contrib.

XMINE_VARIANT=${VARIANT:-shared}
G14TOOLS=${AMIX_GCC14_PREFIX:+$AMIX_GCC14_PREFIX/../../tools}

XBUILD="$AMIX_BUILD_ROOT/x11r6.3"
XROOT="$XBUILD/dest/opt/amix/X11R6"

XLIBDIR="$XROOT/lib"
XC_LIBEXT=a
XC_LDFLAGS=

if [ "$XMINE_VARIANT" = shared ]; then
    XBUILD="$AMIX_BUILD_ROOT/x11r6.3-shared"
    XROOT="$XBUILD/dest/opt/amix/X11R6"
    XLIBDIR="$XBUILD/work/xc/exports/lib"
    XC_LIBEXT=so
    XC_LDFLAGS="-Wl,-rpath,$PREFIX/lib -Wl,-rpath-link,$XLIBDIR -Wl,-u,_XtInherit -L$XLIBDIR -lXtInherit"
fi

# Platform defines used by the X11R6.3 client recipes.
XDEFS="-DAMIX -Dm68k"

# Libraries in XawClientLibs, followed by the platform libraries.
XSYSLIBS="-lSM -lICE -lXext -lX11 -lsocket -lnsl"

# X11R6.3 upstream LABEL digest, used to retain its notice.
X11_LABEL_SHA=8cc171df9c3a9a000ec23e0804c0a0c05d83c4187dec2baf2d50182f0140bf64

build() {
    echo "  xmine: building $XMINE_VARIANT variant"
    echo "  xmine: X11 headers $XROOT/include"
    echo "  xmine: X11 libraries $XLIBDIR"

    [ -d "$XROOT/include/X11" ] || {
        echo "[FAIL] X11 headers are missing: $XROOT/include/X11" >&2
        return 1
    }

    for _h in \
        Intrinsic.h IntrinsicP.h StringDefs.h Xlib.h
    do
        [ -f "$XROOT/include/X11/$_h" ] || {
            echo "[FAIL] X11 header missing: X11/$_h" >&2
            return 1
        }
    done

    for _h in \
        SimpleMenu.h MenuButton.h SmeBSB.h SmeLine.h Command.h \
        Box.h Dialog.h Paned.h Text.h AsciiSrc.h
    do
        [ -f "$XROOT/include/X11/Xaw/$_h" ] || {
            echo "[FAIL] Xaw header missing: X11/Xaw/$_h" >&2
            return 1
        }
    done

    for _l in Xaw Xmu Xt SM ICE Xext X11; do
        [ -f "$XLIBDIR/lib$_l.$XC_LIBEXT" ] || {
            echo "[FAIL] X11 library missing: $XLIBDIR/lib$_l.$XC_LIBEXT" >&2
            return 1
        }
    done

    if [ "$XMINE_VARIANT" = shared ]; then
        [ -f "$XLIBDIR/libXtInherit.a" ] || {
            echo "[FAIL] shared X11 build has no libXtInherit.a" >&2
            return 1
        }
    fi

    for _f in \
        Canvas.c Canvas.h CanvasP.h xmine.c xmine.man Xmine.ad \
        cool.xbm dead.xbm fillface.xbm happy.xbm mine.xbm ohno.xbm press.xbm
    do
        [ -s "$_f" ] || {
            echo "[FAIL] upstream source file missing: $_f" >&2
            return 1
        }
    done

    (
        set -x

        $CC $AMIX_CFLAGS -std=gnu89 -fcommon $XDEFS \
            -I"$XROOT/include" -Wall \
            -c Canvas.c -o Canvas.o &&

        $CC $AMIX_CFLAGS -std=gnu89 -fcommon $XDEFS \
            -I"$XROOT/include" -Wall \
            -c xmine.c -o xmine.o &&

        $CC $AMIX_CFLAGS \
            -o xmine Canvas.o xmine.o \
            $XC_LDFLAGS \
            -L"$XLIBDIR" \
            -lXaw -lXmu -lXt \
            $XSYSLIBS
    ) >> "$BUILD/make.log" 2>&1 || {
        tail -40 "$BUILD/make.log" >&2
        echo "[FAIL] xmine compilation or link failed" >&2
        return 1
    }

    [ -s xmine ] || {
        echo "[FAIL] xmine executable was not produced" >&2
        return 1
    }

    [ -s Canvas.o ] && [ -s xmine.o ] || {
        echo "[FAIL] relinkable object files were not produced" >&2
        return 1
    }

    echo "  xmine: executable and relinkable objects built"
}

post_build() {
    # Reject undeclared calls and pointer/integer conversion problems.
    if grep -E 'implicit declaration|pointer from integer|integer from pointer' \
        "$BUILD/make.log" > "$BUILD/xmine-diagnostics.log"
    then
        cat "$BUILD/xmine-diagnostics.log" >&2
        echo "[FAIL] xmine has declaration or pointer/integer diagnostics" >&2
        return 1
    fi

    echo "  xmine: no implicit declarations or pointer/integer conversions"

    [ "$XMINE_VARIANT" = shared ] || return 0

    # A shared X11 client must load Xaw and Xt dynamically.
    "$READELF" -d xmine | grep -q 'NEEDED.*libXaw\.so' || {
        echo "[FAIL] xmine has no shared libXaw dependency" >&2
        return 1
    }

    "$READELF" -d xmine | grep -q 'NEEDED.*libXt\.so' || {
        echo "[FAIL] xmine has no shared libXt dependency" >&2
        return 1
    }

    "$READELF" -d xmine | grep -q "RPATH.*\[$PREFIX/lib\]" || {
        echo "[FAIL] xmine has no X11R6 runtime RPATH" >&2
        return 1
    }

    ! "$READELF" -d xmine | grep -q TEXTREL || {
        echo "[FAIL] xmine contains text relocations" >&2
        return 1
    }

    # Each shared Xt client supplies its own _XtInherit definition.
    "$READELF" -W --dyn-syms xmine |
        awk '$8 == "_XtInherit" && $7 != "UND" { found = 1 }
             END { exit !found }' || {
        echo "[FAIL] xmine has no executable _XtInherit definition" >&2
        return 1
    }

    [ -f "$G14TOOLS/check-dynstr-order.py" ] || {
        echo "[FAIL] GCC14 check-dynstr-order.py is unavailable: $G14TOOLS" >&2
        return 1
    }

    python3 -I "$G14TOOLS/check-dynstr-order.py" xmine \
        > "$BUILD/dynstr.log" 2>&1 || {
        cat "$BUILD/dynstr.log" >&2
        echo "[FAIL] xmine dynamic string ordering check" >&2
        return 1
    }

    echo "  xmine: shared dependencies, RPATH, _XtInherit and dynstr checks passed"
}

stage() {
    _xm_bin="$DEST$PREFIX/bin"
    _xm_app="$DEST$PREFIX/lib/X11/app-defaults"
    _xm_doc="$DEST$PREFIX/doc/xmine"
    _xm_src="$_xm_doc/source"
    _xm_relink="$_xm_src/relink"

    mkdir -p \
        "$_xm_bin" \
        "$_xm_app" \
        "$_xm_doc" \
        "$_xm_src" \
        "$_xm_relink" || return 1

    # Verify and retain the exact, unmodified upstream archive.
    _xm_archive="$SRC/${URL##*/}"

    [ -s "$_xm_archive" ] || {
        echo "[FAIL] verified upstream source archive is missing: $_xm_archive" >&2
        return 1
    }

    printf '%s  %s\n' \
        6b2d3db4875d6b350f5d03e7d5d0379fc38e5f7ab6898152d0d7fc77b1b01f1f \
        "$_xm_archive" | sha256sum -c - || {
        echo "[FAIL] xmine source archive checksum mismatch" >&2
        return 1
    }

    # Main application and its X resource defaults.
    cp xmine "$_xm_bin/xmine" || return 1
    chmod 0755 "$_xm_bin/xmine" || return 1

    cp Xmine.ad "$_xm_app/Xmine" || return 1
    chmod 0644 "$_xm_app/Xmine" || return 1

    # Preserve upstream documentation and the package's own build/licence notes.
    cp README "$_xm_doc/README" || return 1
    cp README.jw "$_xm_doc/README-Xaw" || return 1
    cp "$HERE/files/LICENSE.BSD-4-Clause" "$_xm_doc/LICENSE.BSD" || return 1
    cp "$HERE/files/LICENSE.LGPL-2.0-or-later" "$_xm_doc/LICENSE.LGPL" || return 1
    cp "$HERE/README.md" "$_xm_doc/PKGREADME" || return 1

    # Retain the complete original source distribution.
    cp "$_xm_archive" "$_xm_src/xmine-src.tgz" || return 1
    chmod 0644 "$_xm_src/xmine-src.tgz" || return 1

    # Extract the complete leading copyright/licence comments from each
    # component, without modifying either upstream source file.
    awk '/^#include[ \t]/ { exit } { print }' xmine.c \
        > "$_xm_doc/xmine-NOTICE" || return 1

    awk '/^#include[ \t]/ { exit } { print }' Canvas.c \
        > "$_xm_doc/Canvas-NOTICE" || return 1

    grep -q 'Copyright (c) 1993 by Paul Falstad' "$_xm_doc/xmine-NOTICE" || {
        echo "[FAIL] Paul Falstad copyright notice was not retained" >&2
        return 1
    }

    grep -q 'Copyright (c) 1994 by Joerg Wunsch' "$_xm_doc/xmine-NOTICE" || {
        echo "[FAIL] Joerg Wunsch copyright notice was not retained" >&2
        return 1
    }

    grep -q 'GNU Library General' "$_xm_doc/Canvas-NOTICE" &&
    grep -q 'Public License' "$_xm_doc/Canvas-NOTICE" || {
        echo "[FAIL] Canvas LGPL notice was not retained" >&2
        return 1
    }

    # Retain X11R6.3's label and the X Consortium notice, following x11contrib.
    amix_verify "$XBUILD/work/xc/LABEL" "$X11_LABEL_SHA" || return 1
    cp "$XBUILD/work/xc/LABEL" "$_xm_doc/X11R6.3-LABEL" || return 1

    awk 'NR > 1 && /^\/\* *$/ { on = 1; next }
         on && /^\*\/$/ { exit }
         on' \
        "$XBUILD/work/xc/lib/X11/Xlib.h" \
        > "$_xm_doc/X11R6.3-NOTICE" || return 1

    grep -q '^Copyright (c) 1985, 1986, 1987, 1991  X Consortium$' \
        "$_xm_doc/X11R6.3-NOTICE" || {
        echo "[FAIL] Xlib.h notice was not extracted correctly" >&2
        return 1
    }

    # LGPL relinking material: the complete source is above, and these
    # target objects allow the executable to be relinked with a modified
    # Canvas.o without requiring a rebuild of xmine.c.
    cp Canvas.o "$_xm_relink/Canvas.o" || return 1
    cp xmine.o "$_xm_relink/xmine.o" || return 1
    chmod 0644 "$_xm_relink/Canvas.o" "$_xm_relink/xmine.o" || return 1

    cat > "$_xm_relink/RELINK.txt" <<'RELINK'
xmine 1.0.3-Xaw — relinking instructions
========================================

The executable contains the Canvas widget from Robert H. Forsman Jr.,
licensed under the GNU Library General Public License version 2 or (at
your option) any later version.

The source archive in the parent source directory contains the complete
unmodified source distribution, including Canvas.c, Canvas.h and
CanvasP.h.

This directory contains the target object files:
    Canvas.o
    xmine.o

To use a modified Canvas widget:

1. Extract the upstream source archive.
2. Replace or modify Canvas.c and, if necessary, its headers.
3. Compile the modified Canvas.c into a new Canvas.o using the AMIX
   target compiler and the X11R6.3 headers.
4. Relink the new Canvas.o with the supplied xmine.o using the matching
   link command below.

The object files are m68k-elf target objects. Use the same AMIX GCC14
toolchain ABI and target flags as the original package build.
RELINK

    if [ "$XMINE_VARIANT" = shared ]; then
        cat >> "$_xm_relink/RELINK.txt" <<'RELINK'

Shared X11 link command
-----------------------

m68k-elf-gcc -m68020-60 -mno-strict-align -O2 \
    -o xmine Canvas.o xmine.o \
    -Wl,-rpath,/opt/amix/X11R6/lib \
    -Wl,-rpath-link,/opt/amix/X11R6/lib \
    -Wl,-u,_XtInherit \
    -L/opt/amix/X11R6/lib -lXtInherit \
    -L/opt/amix/X11R6/lib \
    -lXaw -lXmu -lXt -lSM -lICE -lXext -lX11 -lsocket -lnsl
RELINK
    else
        cat >> "$_xm_relink/RELINK.txt" <<'RELINK'

Static X11 link command
-----------------------

m68k-elf-gcc -m68020-60 -mno-strict-align -O2 \
    -o xmine Canvas.o xmine.o \
    -L/opt/amix/X11R6/lib \
    -lXaw -lXmu -lXt -lSM -lICE -lXext -lX11 -lsocket -lnsl
RELINK
    fi

    chmod 0644 \
        "$_xm_doc/README" \
        "$_xm_doc/README-Xaw" \
        "$_xm_doc/LICENSE.BSD" \
        "$_xm_doc/LICENSE.LGPL" \
        "$_xm_doc/PKGREADME" \
        "$_xm_doc/xmine-NOTICE" \
        "$_xm_doc/Canvas-NOTICE" \
        "$_xm_doc/X11R6.3-LABEL" \
        "$_xm_doc/X11R6.3-NOTICE" \
        "$_xm_relink/RELINK.txt" || return 1

    # Standard AMIX manual page and whatis index.
    . "$HERE/../tools/manpages.sh"
    amix_man xmine.man 1 xmine || return 1
    amix_man_whatis || return 1

    echo "  xmine: staged executable, app-defaults, manual, notices and source"
    echo "  xmine: staged Canvas.o and xmine.o for LGPL relinking"
}
