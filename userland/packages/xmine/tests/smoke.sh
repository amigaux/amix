#!/bin/sh
#     sh tests/smoke.sh

PASS=0
FAIL=0

BIN=/opt/amix/X11R6/bin/xmine
APP_DEFAULTS=/opt/amix/X11R6/lib/X11/app-defaults/Xmine
MAN=/opt/amix/man/1/xmine
DOC=/opt/amix/X11R6/doc/xmine

pass()
{
    echo "RES ok $1"
    PASS=`expr "$PASS" + 1`
}

fail()
{
    echo "RES FAIL $1"
    FAIL=`expr "$FAIL" + 1`
}

check_file()
{
    if [ -s "$1" ]; then
        pass "$2"
    else
        fail "$2 ($1 missing or empty)"
    fi
}

check_exec()
{
    if [ -f "$1" ] && [ -x "$1" ]; then
        pass "$2"
    else
        fail "$2 ($1 missing or not executable)"
    fi
}

echo "================================"
echo " xmine installed-package smoke"
echo "================================"
echo

echo "-- Executable --"
check_exec "$BIN" "xmine executable"

echo
echo "-- X resources --"
check_file "$APP_DEFAULTS" "Xmine app-defaults"

echo
echo "-- Manual page --"
check_file "$MAN" "xmine man page"

echo
echo "-- Documentation --"
check_file "$DOC/README" "README"
check_file "$DOC/README-Xaw" "README-Xaw"
check_file "$DOC/PKGREADME" "Package README"
check_file "$DOC/xmine-NOTICE" "xmine notice"
check_file "$DOC/Canvas-NOTICE" "Canvas notice"
check_file "$DOC/X11R6.3-LABEL" "X11R6.3 LABEL"
check_file "$DOC/X11R6.3-NOTICE" "X11R6.3 notice"

echo
echo "-- Licence texts --"
check_file "$DOC/LICENSE.BSD" "BSD-4-Clause licence"
check_file "$DOC/LICENSE.LGPL" "LGPL-2.0-or-later licence"

echo
echo "-- Package registration --"
check_file "/opt/amix/man/whatis.d/xmine" "xmine whatis entry"

echo
echo "-- Source and relinking materials --"
check_file "$DOC/source/xmine-src.tgz" "Upstream source archive"
check_file "$DOC/source/relink/Canvas.o" "Canvas relink object"
check_file "$DOC/source/relink/xmine.o" "xmine relink object"
check_file "$DOC/source/relink/RELINK.txt" "LGPL relinking instructions"

echo
echo "================================"
echo " Results"
echo "================================"
echo "Passed:  $PASS"
echo "Failed:  $FAIL"

if [ "$FAIL" -ne 0 ]; then
    echo "RES smoke FAIL $FAIL"
    exit 1
fi

echo "RES smoke PASS"
exit 0
