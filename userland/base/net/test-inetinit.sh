#!/bin/sh
# test-inetinit.sh -- host tests of the boot's TCP/IP step (inetinit start):
# the retried "ifup -a", against a fake ifup, ifconfig and slink.
#
#   sh userland/base/net/test-inetinit.sh [shell]     (default sh)
#
# MIT licence, see LICENSE at the top of the repository.
set -u
here=$(cd "$(dirname "$0")" && pwd)
SH=${1:-sh}
T=$(mktemp -d "${TMPDIR:-/tmp}/test-inetinit.XXXXXX")
trap 'kill $(cat "$T"/dhcpc/*.pid 2>/dev/null) 2>/dev/null; rm -rf "${T:?}"' EXIT
pass=0 fail=0

ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }
same() { [ "$2" = "$3" ] && ok || bad "$1: want [$2] got [$3]"; }
expect() { case "$3" in *"$2"*) ok ;; *) bad "$1: want [$2] got [$3]" ;; esac; }

B=$T/bin
mkdir -p "$B" "$T/var" "$T/dhcpc" "$T/run" "$T/inet"
cat > "$B/ifconfig" <<EOF
#!/bin/sh
[ "\$1" = lo0 ] && [ -z "\${2:-}" ] && { [ -f $T/lo0 ]; exit; }
: > $T/lo0
EOF
printf '#!/bin/sh\nexit 0\n' > "$B/slink"
# ifup: each run counted; $T/mode.<run> says what it does: slow (held past
# the bound), up (an interface up), dhcp (a dhcpc left trying), down
cat > "$B/ifup" <<EOF
#!/bin/sh
n=\$(( \$(cat $T/runs 2>/dev/null || echo 0) + 1 ))
echo \$n > $T/runs
case \$(cat $T/mode.\$n 2>/dev/null || echo down) in
slow) sleep 30 ;;
up) echo zzn0 > $T/var/ifup.primary ;;
dhcp) sleep 60 & echo \$! > $T/dhcpc/zzn0.pid ;;
esac
exit 1
EOF
chmod +x "$B/ifconfig" "$B/slink" "$B/ifup"
: > "$T/inet/rc.inet"

start() {
	rm -f "${T:?}/lo0" "${T:?}/runs" "${T:?}/mode."* "${T:?}/rc.log"
	for m
	do
		n=$(( $(cat "$T/runs" 2>/dev/null || echo 0) + 1 ))
		echo "$m" > "$T/mode.$n"
		echo $n > "$T/runs"
	done
	rm -f "${T:?}/runs"
	env RC_SUBR="$here/../rc/rc.subr" RC_CONF="$T/rc.conf" RC_LOG="$T/rc.log" \
	    RC_BGLOG="$T/rclog" RC_RUN="$T/run" RC_GRACE=1 RC_KBOOTSET="$T/none" \
	    IFUP="$B/ifup" IFCONFIG="$B/ifconfig" SLINK="$B/slink" \
	    IF_STATE="$T/var" IF_LEASES="$T/dhcpc" INET_HOOKS="$T/inet" \
	    $SH "$here/inetinit" start < /dev/null > /dev/null 2>&1
}
runs() { cat "$T/runs" 2>/dev/null || echo 0; }

printf 'ifup_bound=2\nifup_retry=3\n' > "$T/rc.conf"

# --- the first run brings an interface up: no second run
start up
sleep 3
same "up: one run" 1 "$(runs)"

# --- the bound stops the first run; the second brings it up
start slow up
sleep 11
same "stopped, then up: two runs" 2 "$(runs)"
l=$(cat "$T/rc.log")
expect "stopped logged" "ifup: still running after 2 s; stopped" "$l"
expect "retry logged" "ifup: no interface is up and no dhcpc is trying; ifup -a again in 3 s (run 2 of 3)" "$l"

# --- nothing comes up: three runs, then it stops trying
start down down down down
sleep 12
same "down: three runs" 3 "$(runs)"

# --- a dhcpc left trying: no second run
start dhcp
sleep 5
same "dhcpc trying: one run" 1 "$(runs)"
kill $(cat "$T/dhcpc/zzn0.pid") 2>/dev/null

# --- ifup_tries, and a bad ifup_retry, from rc.conf
printf 'ifup_bound=2\nifup_tries=1\nifup_retry=soon\n' > "$T/rc.conf"
start down down
sleep 5
same "ifup_tries=1: one run" 1 "$(runs)"
expect "bad value logged" "ifup: rc.conf: ifup_retry=soon is not a number; using 30" "$(cat "$T/rc.log")"

# --- a stale dhcpc pid file is removed before the first run
echo 1 > "$T/dhcpc/zzn0.pid"
start down
same "stale pid file removed" "" "$(ls "$T/dhcpc")"
sleep 2

# --- already started: nothing runs
start up
sleep 2
rm -f "${T:?}/runs"
env RC_SUBR="$here/../rc/rc.subr" RC_CONF="$T/rc.conf" RC_LOG="$T/rc.log" \
    IFUP="$B/ifup" IFCONFIG="$B/ifconfig" SLINK="$B/slink" \
    IF_STATE="$T/var" IF_LEASES="$T/dhcpc" INET_HOOKS="$T/inet" \
    $SH "$here/inetinit" start < /dev/null > /dev/null 2>&1
sleep 2
same "already started: no run" 0 "$(runs)"

echo "test-inetinit: $pass passed, $fail failed ($SH)"
[ $fail -eq 0 ]
