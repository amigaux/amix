#!/sbin/sh
#
# compat-test -- run the test of every COMPAT call on this machine.
# MIT, this repository.
#
# Each test prints its failed checks and then one line, `ok <call>: ...' or
# `FAIL <call>: ...'. The last line here is `RES compat-test PASS <n>' or
# `RES compat-test FAIL <failed> of <n>'; the exit status agrees.
#
# The system's /bin/sh of 1992: backticks, no $(...), no `!'.

D=/opt/amix/lib/compat-test
cd /tmp || exit 2
n=0 bad=0 failed=
for t in `cat $D/LIST`; do
	n=`expr $n + 1`
	$D/$t > /tmp/cpt.$$ 2>&1
	rc=$?
	cat /tmp/cpt.$$
	last=`tail -1 /tmp/cpt.$$`
	case "$rc $last" in
	"0 ok $t: "*) ;;
	*)
		echo "FAIL $t: exit status $rc"
		bad=`expr $bad + 1` failed="$failed $t" ;;
	esac
done
rm -f /tmp/cpt.$$
if [ $n -gt 0 -a $bad -eq 0 ]; then
	echo "RES compat-test PASS $n"
	exit 0
fi
echo "RES compat-test FAIL $bad of $n:$failed"
exit 1
