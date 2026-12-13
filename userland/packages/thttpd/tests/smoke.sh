#!/bin/sh
#
# smoke.sh -- thttpd 2.29 acceptance, ON THE BOX, as root, with the package
# just installed (by apkg or pkgadd) and amix-base's rc.subr present.
#
#     sh tests/smoke.sh
#
# Off after install: the package writes nothing to rc.conf, which has no
# thttpd= line on a fresh install (or does not exist); the init script
# starts nothing, nothing listens on port 80.  Then switched on by adding
# thttpd=yes to rc.conf and started by the init script: it runs as nobody, and from the box itself
# (the stock telnet as the client) / answers 200, a range request 206 and
# a missing page 404.  The example CGI, turned on by the steps of
# stats.cgi(8), answers with one status line and a JSON object.  Then stop,
# and switched off again: nothing listens.  Everything the test changed
# (rc.conf, thttpd.conf, the example's files) is put back as it was.
#
# 1992 Bourne shell: backticks, expr, no grep -q, no $(...), no `!'.
# Result lines start with "RES "; the last is "RES smoke PASS" or
# "RES smoke FAIL <n>".

INIT=/etc/init.d/thttpd
CONF=/etc/thttpd.conf
RC=/etc/rc.conf
EX=/opt/amix/share/examples/thttpd
W=/var/www
PIDF=/var/run/thttpd.pid
T=`pwd`/tests/out
rm -rf "${T:?}"; mkdir -p $T
fails=0
ok()  { echo "RES ok   $*"; }
bad() { echo "RES FAIL $*"; fails=`expr $fails + 1`; }
has() { grep "$2" "$1" > /dev/null 2>&1; }
# listening: succeeds when a socket listens on TCP port 80
listening() { netstat -an 2> /dev/null | grep LISTEN | grep '\.80 ' > /dev/null; }
# get <out> <path> [header]: one HTTP/1.1 request to 127.0.0.1:80 through
# telnet, the answer with its CRs removed in <out>; the header lines of the
# answer in <out>.h, the body's first line in <out>.b
get() {
	( echo "GET $2 HTTP/1.1"; echo "Host: 127.0.0.1"; echo "Connection: close"
	  [ -n "$3" ] && echo "$3"; echo ""; sleep 8 ) |
		telnet 127.0.0.1 80 2> /dev/null | tr -d '\015' > $1
	sed -n '/^HTTP\//,/^$/p' $1 | sed '/^$/d' > $1.h
	sed -n '/^HTTP\//,$p' $1 | sed -n '/^$/,$p' | sed -n 2p > $1.b
}
# status <out>: the status code of the answer
status() { sed -n 1p $1.h | awk '{print $2}'; }
# rcon: add thttpd=yes to rc.conf as an administrator would
rcon() { echo "thttpd=yes" >> $RC; }
# rcback: rc.conf as it was before the test (absent if it was absent)
rcback() { if [ -f $T/rc.conf.save ]; then cp $T/rc.conf.save $RC; else rm -f $RC; fi; }
# waitpid: wait up to 10 s for a live pid in the pid file; leaves it in $pid
waitpid() { i=0; pid=; while [ $i -lt 10 ]; do pid=`cat $PIDF 2> /dev/null`
	[ -n "$pid" ] && kill -0 $pid 2> /dev/null && return 0; sleep 1; i=`expr $i + 1`; done; pid=; return 1; }

[ -f $RC ] && cp $RC $T/rc.conf.save
cp $CONF $T/thttpd.conf.save

# --- 1. as installed: off ---------------------------------------------------------
if [ -f $RC ]; then
	if has $RC '^thttpd='; then bad "rc.conf has a thttpd= line: `grep '^thttpd=' $RC`"; else ok "rc.conf: no thttpd= line"; fi
else
	ok "no rc.conf"
fi
[ -f $CONF ] && ok "$CONF made" || bad "no $CONF"
if has $CONF '^cgipat'; then bad "$CONF runs CGI: `grep '^cgipat' $CONF`"; else ok "$CONF: CGI off"; fi
[ -f $W/index.html ] && ok "$W/index.html: `ls -l $W/index.html | awk '{print $1, $3, $4, $5}'`" || bad "no $W/index.html"
[ -d $W/cgi-bin ] && bad "$W/cgi-bin exists after install" || ok "no $W/cgi-bin"
sh $INIT start > $T/start0 2>&1
sleep 2
if listening; then bad "port 80 listens with no thttpd=yes"; else ok "no thttpd=yes: init start starts nothing, port 80 free"; fi
sh $INIT status > /dev/null 2>&1 && bad "status says running with no thttpd=yes" || ok "status: not running"

# --- 2. switched on, started by the init script ---------------------------------
rcon
sh $INIT start > $T/start1 2>&1; rc=$?
if waitpid; then ok "thttpd=yes: init start rc $rc, pid $pid"; else bad "not started (rc $rc): `cat $T/start1`; `tail -3 /var/adm/rc.log`"; fi
u=`ps -fp ${pid:-0} 2> /dev/null | sed -n 2p | awk '{print $1}'`
[ "$u" = nobody ] && ok "runs as nobody" || bad "runs as '$u'"
listening && ok "port 80 listens" || bad "port 80 does not listen"
sh $INIT status > $T/st 2>&1 && ok "status: `cat $T/st`" || bad "status: `cat $T/st`"

# --- 3. pages, from the box itself ----------------------------------------------------
size=`ls -l $W/index.html | awk '{print $5}'`
get $T/root /
[ "`status $T/root`" = 200 ] && ok "GET /: `sed -n 1p $T/root.h`" || bad "GET /: `sed -n 1p $T/root.h` (`head -5 $T/root | tr '\012' '|'`)"
has $T/root.h "^Content-Length: $size\$" && ok "GET /: Content-Length $size" || bad "GET /: `grep Content-Length $T/root.h`, file $size"
get $T/range / "Range: bytes=10-19"
[ "`status $T/range`" = 206 ] && ok "range: `sed -n 1p $T/range.h`" || bad "range: `sed -n 1p $T/range.h`"
has $T/range.h "^Content-Range: bytes 10-19/$size\$" && ok "range: `grep Content-Range $T/range.h`" || bad "range: `grep Content-Range $T/range.h`"
has $T/range.h '^Content-Length: 10$' && ok "range: Content-Length 10" || bad "range: `grep Content-Length $T/range.h`"
get $T/miss /no-such-page
[ "`status $T/miss`" = 404 ] && ok "missing page: `sed -n 1p $T/miss.h`" || bad "missing page: `sed -n 1p $T/miss.h`"

# --- 4. the example CGI, turned on as stats.cgi(8) says ---------------------------
mkdir -p $W/cgi-bin
cp $EX/stats.cgi $W/cgi-bin/
cp $EX/stats.html $W/
chmod 755 $W/cgi-bin $W/cgi-bin/stats.cgi
chmod 644 $W/stats.html
sed 's/^#cgipat=/cgipat=/' $T/thttpd.conf.save > $CONF
sh $INIT restart > $T/restart 2>&1
waitpid && ok "restarted with cgipat, pid $pid" || bad "restart: `cat $T/restart`"
get $T/cgi /cgi-bin/stats.cgi
[ "`status $T/cgi`" = 200 ] && ok "stats.cgi: `sed -n 1p $T/cgi.h`" || bad "stats.cgi: `sed -n 1p $T/cgi.h` (`head -8 $T/cgi | tr '\012' '|'`)"
n=`grep -c '^HTTP/' $T/cgi.h`
[ "$n" = 1 ] && ok "stats.cgi: one status line" || bad "stats.cgi: $n status lines: `grep '^HTTP/' $T/cgi.h | tr '\012' '|'`"
has $T/cgi.h '^Content-Type: application/json$' && ok "stats.cgi: Content-Type application/json" || bad "stats.cgi: `grep -i content-type $T/cgi.h`"
# the body: one JSON object with every key (the host's half parses it)
nk=0
for k in hostname os_name release version machine architecture uptime users updated mounts; do
	has $T/cgi.b "\"$k\":" && nk=`expr $nk + 1`
done
if has $T/cgi.b '^{"hostname":"' && has $T/cgi.b ']}$' && [ $nk -eq 10 ]; then
	ok "stats.cgi: a JSON object, `wc -c < $T/cgi.b | tr -d ' '` bytes, 10 keys"
else
	bad "stats.cgi body ($nk keys): `cut -c1-200 $T/cgi.b`"
fi
get $T/page /stats.html
[ "`status $T/page`" = 200 ] && ok "stats.html: `sed -n 1p $T/page.h`" || bad "stats.html: `sed -n 1p $T/page.h`"
# turned off again
rm -f "${W:?}/cgi-bin/stats.cgi" "${W:?}/stats.html"
rmdir $W/cgi-bin
cp $T/thttpd.conf.save $CONF

# --- 5. stop, switched off again ----------------------------------------------------
sh $INIT stop > $T/stop 2>&1; rc=$?
sleep 1
if [ -n "$pid" ] && kill -0 $pid 2> /dev/null; then bad "pid $pid runs after stop (rc $rc)"; else ok "init stop rc $rc: server gone"; fi
[ -f $PIDF ] && bad "pid file left" || ok "pid file removed"
rcback
sh $INIT start > $T/start2 2>&1
sleep 2
if listening; then bad "port 80 listens after thttpd=yes was taken out"; else ok "thttpd=yes taken out: init start starts nothing, port 80 free"; fi
if [ -f $T/rc.conf.save ]; then
	cmp $RC $T/rc.conf.save > /dev/null 2>&1 && ok "rc.conf as before" || bad "rc.conf differs"
else
	[ -f $RC ] && bad "rc.conf left behind" || ok "rc.conf absent as before"
fi
cmp $CONF $T/thttpd.conf.save > /dev/null 2>&1 && ok "$CONF as installed" || bad "$CONF differs"
grep thttpd /var/adm/rc.log | tail -6 | sed 's/^/== rc.log /'

if [ $fails -eq 0 ]; then echo "RES smoke PASS"; else echo "RES smoke FAIL $fails"; fi
exit $fails
