#!/bin/sh
#
# smoke.sh -- sftp-server acceptance, ON THE BOX, as root, with the package
# installed.  The transfers are tests/host.sh's (OpenSSH's scp and sftp from
# the host against dropbear); this is the box's half: the program, where
# dropbear looks for it, and what it answers by itself.
#
#     sh tests/smoke.sh
#
# 1992 Bourne shell: backticks, expr, no grep -q, no $(...), no `!'.
# Result lines start with "RES "; the last is "RES smoke PASS" or
# "RES smoke FAIL <n>".

S=/opt/amix/libexec/sftp-server
T=/usr/tmp/sftpsmoke.$$
fails=0
ok()  { echo "RES ok   $*"; }
bad() { echo "RES FAIL $*"; fails=`expr $fails + 1`; }
has() { grep "$2" "$1" > /dev/null 2>&1; }

if [ -f $S ] && [ -x $S ]; then ok "$S is there"; else bad "no $S"; fi
/usr/sbin/pkgchk sftpsrv > $T 2>&1 && ok "pkgchk sftpsrv" || bad "pkgchk sftpsrv: `cat $T`"
# what it supports, without a client: the request names
$S -Q requests > $T 2>&1
for r in open close read write opendir readdir remove mkdir rmdir rename stat; do
	has $T "^$r\$" || bad "-Q requests lacks $r"
done
has $T '^open$' && ok "-Q requests: `wc -l < $T | tr -d ' '` names"
# a request it does not know is refused, and the usage says so
$S -Q nosuch > $T 2>&1
has $T 'Invalid query type' && ok "-Q nosuch refused" || bad "-Q nosuch: `cat $T`"
$S -h > $T 2>&1
has $T 'usage: sftp-server' && ok "-h prints the usage" || bad "-h: `cat $T`"
# stdin at end at once: the server ends without a word to stdout
$S -e < /dev/null > $T 2>/dev/null; rc=$?
if [ -s $T ]; then bad "output with no client: `od -c $T | head -2`"; else ok "no client: ends, rc $rc, nothing written"; fi
rm -f $T
if [ $fails = 0 ]; then echo "RES smoke PASS"; else echo "RES smoke FAIL $fails"; fi
