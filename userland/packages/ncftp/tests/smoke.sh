#!/bin/sh
#
#     sh tests/smoke.sh
#
# Run as root on Amix after installing NcFTP.
# The ncftp -? check verifies its usage, version and freeware banner.
# With NCFTP_SMOKE_USER and NCFTP_SMOKE_PASS naming a login the box's own
# FTP server (in.ftpd) accepts, it also sends a file to 127.0.0.1 and back
# with ncftpput, ncftpls and ncftpget; without them that check is skipped:
#
#     NCFTP_SMOKE_USER=root NCFTP_SMOKE_PASS=... sh tests/smoke.sh

BINDIR=/opt/amix/bin
MANDIR=/opt/amix/man
DOCDIR=/opt/amix/doc/ncftp
fails=0

check_exec() {
    if [ -x "$1" ]; then
        echo "RES ok $2 executable"
    else
        echo "RES FAIL $2 is missing or not executable"
        fails=`expr "$fails" + 1`
    fi
}

check_file() {
    if [ -f "$1" ]; then
        echo "RES ok $2 installed"
    else
        echo "RES FAIL $2 is missing"
        fails=`expr "$fails" + 1`
    fi
}

for name in ncftp ncftpbatch ncftpspooler ncftpbookmarks ncftpget ncftpls ncftpput
do
    check_exec "$BINDIR/$name" "$name"
done

for name in ncftp ncftpbatch ncftpspooler ncftpbookmarks ncftpget ncftpls ncftpput
do
    check_file "$MANDIR/1/$name" "$name(1)"
done

check_file "$MANDIR/whatis.d/ncftp" "NcFTP whatis index"
check_file "$DOCDIR/LICENSE.txt" "NcFTP licence"

# Check usage, version and upstream freeware identification without
# making a network connection.
out=`"$BINDIR/ncftp" '-?' 2>&1`
rc=$?
if [ "$rc" -eq 2 ] &&
    echo "$out" | grep 'Program version:' >/dev/null &&
    echo "$out" | grep 'NcFTP 3[.]2[.]7' >/dev/null &&
    echo "$out" | grep 'Library version:' >/dev/null &&
    echo "$out" | grep 'This is a freeware program' >/dev/null; then
    echo "RES ok ncftp usage, version and freeware identification"
else
    echo "RES FAIL ncftp usage/version check (exit $rc)"
    echo "$out"
    fails=`expr "$fails" + 1`
fi

# A transfer through the box's own FTP server, in the default data
# connection mode: up with ncftpput, listed with ncftpls, back with
# ncftpget -DD, which also deletes the uploaded copy.
if [ -z "$NCFTP_SMOKE_USER" ] || [ -z "$NCFTP_SMOKE_PASS" ]; then
    echo "RES SKIP transfer to 127.0.0.1 (set NCFTP_SMOKE_USER and NCFTP_SMOKE_PASS)"
else
    W=/var/tmp/ncftp-smoke.$$
    rm -rf "$W"
    mkdir "$W" "$W/up" "$W/remote" "$W/get" || exit 1
    chmod 777 "$W/remote"
    dd if=/opt/amix/bin/ncftp of="$W/up/x.bin" bs=1024 count=300 2> /dev/null
    U=$NCFTP_SMOKE_USER
    PW=$NCFTP_SMOKE_PASS
    "$BINDIR/ncftpput" -u "$U" -p "$PW" 127.0.0.1 "$W/remote" "$W/up/x.bin" > "$W/put.log" 2>&1
    rc=$?
    if [ "$rc" -eq 0 ] && cmp "$W/up/x.bin" "$W/remote/x.bin" > /dev/null 2>&1; then
        echo "RES ok ncftpput to 127.0.0.1"
    else
        echo "RES FAIL ncftpput to 127.0.0.1 (exit $rc)"
        tail -3 "$W/put.log"
        fails=`expr "$fails" + 1`
    fi
    "$BINDIR/ncftpls" -u "$U" -p "$PW" -l "ftp://127.0.0.1$W/remote/" > "$W/ls.log" 2>&1
    rc=$?
    if [ "$rc" -eq 0 ] && grep 'x[.]bin' "$W/ls.log" > /dev/null; then
        echo "RES ok ncftpls -l lists the upload"
    else
        echo "RES FAIL ncftpls -l (exit $rc)"
        fails=`expr "$fails" + 1`
    fi
    "$BINDIR/ncftpget" -DD -u "$U" -p "$PW" 127.0.0.1 "$W/get" "$W/remote/x.bin" > "$W/get.log" 2>&1
    rc=$?
    if [ "$rc" -eq 0 ] && cmp "$W/up/x.bin" "$W/get/x.bin" > /dev/null 2>&1 &&
        [ ! -f "$W/remote/x.bin" ]; then
        echo "RES ok ncftpget -DD from 127.0.0.1"
    else
        echo "RES FAIL ncftpget -DD from 127.0.0.1 (exit $rc)"
        tail -3 "$W/get.log"
        fails=`expr "$fails" + 1`
    fi
    rm -rf "$W"
fi

if [ "$fails" -eq 0 ]; then
    echo "RES smoke PASS"
else
    echo "RES smoke FAIL $fails"
fi
exit "$fails"
