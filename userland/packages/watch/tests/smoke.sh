#!/bin/sh
#
# smoke.sh -- watch 0.4.0 acceptance, ON THE BOX.
#
#     sh tests/smoke.sh [bindir]          (default /opt/amix/bin)
#
# Every watch run below ends by itself: -x (--halt) stops at the first
# failing run, and the commands fail on purpose.  A watchdog kills any run
# that is still going after 60 s.  Checks read the output, not only the
# exit status.  1992 Bourne shell: backticks, expr, no grep -q, no $(...),
# no `!'.  Result lines start with "RES "; the last is "RES smoke PASS" or
# "RES smoke FAIL <n>".

B=${1:-/opt/amix/bin}
W=$B/watch
fails=0
ok()  { echo "RES ok   $*"; }
bad() { echo "RES FAIL $*"; fails=`expr $fails + 1`; }
has() { grep "$2" "$1" > /dev/null 2>&1; }
lines() { wc -l < "$1" | tr -d ' '; }
# seconds since midnight, for the interval timing
now() { date '+%H %M %S' | awk '{ print $1 * 3600 + $2 * 60 + $3 }'; }
# w <args...>: run watch in the foreground (the stock sh's `wait <pid>'
# loses the status of a child that ended quickly), stdout in o.out, stderr
# in e.err, status in $rc; runw.sh leaves its pid for the watchdog
w() {
	rm -f wpid
	( sleep 60; [ -f wpid ] && kill `cat wpid` ) > /dev/null 2>&1 &
	dog=$!
	sh runw.sh $W "$@" > o.out 2> e.err; rc=$?
	rm -f wpid
	kill $dog > /dev/null 2>&1
}

[ -x $W ] || { echo "RES FAIL $W not executable"; echo "RES smoke FAIL 1"; exit 1; }
rm -rf wsmoke; mkdir wsmoke; cd wsmoke || exit 1
# fails on its third run: prints "run <n>", appends to n.log
cat > c3.sh <<'EOF'
echo x >> n.log
n=`wc -l < n.log | tr -d ' '`
echo "run $n"
[ $n -lt 3 ]
EOF
cat > runw.sh <<'EOF'
echo $$ > wpid
exec "$@"
EOF
esc=`echo x | tr x '\033'`
# the status false returns here (255 on Amix, 1 elsewhere)
false; f=$?

# 1. version and usage (both exit 1, as upstream's source has it)
w --version
v=`cat o.out`
# upstream's 0.4.0 tag left the version string in src/watch.c at 0.3.1
[ "$v" = "0.3.1" ] && [ $rc -eq 1 ] && ok "watch --version prints $v (upstream's string in 0.4.0), rc 1" \
	|| bad "watch --version printed '$v' rc=$rc"
w --help
has o.out 'Usage: watch \[options\] <cmd>' && has o.out 'c, --clear' && [ $rc -eq 1 ] \
	&& ok "watch --help prints the usage with --clear, rc 1" || bad "watch --help rc=$rc: `sed -n 2p o.out`"
w -q
has e.err '<cmd> required' && [ $rc -eq 1 ] && ok "no command: '<cmd> required', rc 1" \
	|| bad "no command rc=$rc: `cat e.err`"

# 2. --halt on a failing command: one run, its exit status passed on
w --halt false
[ $rc -eq $f ] && has e.err "exit: $f" && ok "watch --halt false: rc $f (false's) after one run, 'exit: $f' on stderr" \
	|| bad "watch --halt false rc=$rc: `cat e.err`"
w -x 'echo hello; exit 7'
[ $rc -eq 7 ] && [ "`cat o.out`" = "hello" ] && has e.err 'exit: 7' \
	&& ok "watch -x 'echo hello; exit 7': prints hello once, rc 7" || bad "watch -x exit 7 rc=$rc: `cat o.out`"

# 3. -q: stdout of the command goes to /dev/null, stderr stays
w -q -x 'echo out; echo err >&2; exit 3'
[ $rc -eq 3 ] && [ ! -s o.out ] && has e.err '^err' && has e.err 'exit: 3' \
	&& ok "watch -q: stdout dropped, stderr kept, rc 3" || bad "watch -q rc=$rc: out=`cat o.out` err=`cat e.err`"

# 4. -i in milliseconds: three runs 200 ms apart (as seconds it would
#    take 400 s and meet the watchdog); no screen clearing without -c
rm -f n.log
t0=`now`; w -x -i 200ms sh c3.sh; t1=`now`; d=`expr $t1 - $t0`
[ $rc -eq 1 ] && [ "`lines n.log`" = "3" ] && [ "`sed -n 3p o.out`" = "run 3" ] && [ $d -le 10 ] \
	&& ok "watch -x -i 200ms: 3 runs in $d s, rc 1" || bad "watch -i 200ms rc=$rc runs=`lines n.log` $d s"
has o.out "${esc}\[2J" && bad "screen cleared without --clear" || ok "no clear sequence without --clear"

# 5. -i in seconds: three runs, two sleeps of 1 s
rm -f n.log
t0=`now`; w -x -i 1 sh c3.sh; t1=`now`; d=`expr $t1 - $t0`
[ $rc -eq 1 ] && [ "`lines n.log`" = "3" ] && [ $d -ge 2 ] && [ $d -le 15 ] \
	&& ok "watch -x -i 1: 3 runs in $d s, rc 1" || bad "watch -i 1 rc=$rc runs=`lines n.log` $d s"

# 6. --clear: the clear and home sequences between runs
rm -f n.log
w --clear -x -i 100ms sh c3.sh
nc=`grep -c "${esc}\[2J${esc}\[1;1H" o.out`
[ $rc -eq 1 ] && [ "$nc" -eq 2 ] && ok "watch --clear: clear+home written twice between 3 runs" \
	|| bad "watch --clear rc=$rc, $nc clear sequences"

cd ..
rm -rf wsmoke
if [ $fails -eq 0 ]; then echo "RES smoke PASS"; else echo "RES smoke FAIL $fails"; fi
[ $fails -eq 0 ]
