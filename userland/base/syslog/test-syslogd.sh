#!/bin/sh
# test-syslogd.sh -- host tests of the syslogd boot step against a scratch
# syslog.conf, rc.conf and a fake daemon.
#
#   sh userland/base/syslog/test-syslogd.sh [shell]     (default sh)
#
# MIT licence, see LICENSE at the top of the repository.
set -u
here=$(cd "$(dirname "$0")" && pwd)
SH=${1:-sh}
T=$(mktemp -d "${TMPDIR:-/tmp}/test-syslogd.XXXXXX")
trap 'rm -rf "${T:?}"' EXIT
pass=0 fail=0

ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }
same() { # same <name> <want> <got>
	[ "$2" = "$3" ] && ok || bad "$1: want [$2] got [$3]"
}
expect() { # expect <name> <want-substring> <got>
	case "$3" in *"$2"*) ok ;; *) bad "$1: want [$2] got [$3]" ;; esac
}

mkdir -p "$T/bin"
# the daemon: says it ran, writes its pid as the real one does
printf '#!/bin/sh\necho started >> %s/calls\necho $$ > %s/syslog.pid\n' "$T" "$T" > "$T/bin/syslogd"
printf '#!/bin/sh\n' > "$T/bin/m4"
# ps -p as Amix prints it: a header, then the process's line when it runs,
# its command the one $T/comm.<pid> names (else sh)
{
	echo '#!/bin/sh'
	echo '[ "$1" = -p ] || exit 2'
	echo 'echo "   PID TTY      TIME COMD"'
	echo 'kill -0 "$2" 2>/dev/null || exit 1'
	echo "c=\`cat $T/comm.\$2 2>/dev/null || echo sh\`"
	echo 'printf "%6d ?        0:00 %s\\n" "$2" "$c"'
} > "$T/bin/ps"
# mkdir as the stock one: -p on a directory already there exits 2
printf '#!/bin/sh\nif [ "$1" = -p ]; then for d; do [ "$d" != -p ] && [ -d "$d" ] && { echo "mkdir: $d: File exists" >&2; exit 2; }; done; fi\nexec %s "$@"\n' "$(command -v mkdir)" > "$T/bin/mkdir"
chmod +x "$T/bin/mkdir"
chmod +x "$T/bin/"*
{
	echo "# a comment naming $T/log/commented"
	printf 'kern.emerg;kern.err\t%s/log/kernel\n' "$T"
	printf 'auth.debug\t%s/log/security\n' "$T"
	printf '*.notice;kern.none\t%s/log/notice\n' "$T"
	printf 'kern,mark.debug\t/dev/console\n'
	printf '*.emerg\t*\n'
	printf '*.alert\troot\n'
	printf '*.alert\t@loghost\n'
	printf '*.crit\t%s/nodir/critical\n' "$T"
	printf '*.alert\t%s/log/kernel\n' "$T"
} > "$T/syslog.conf"

run() { # run start|stop [rc.conf line]
	: > "$T/calls"
	: > "$T/rc.log"
	echo "${2:-}" > "$T/rc.conf"
	env PATH="$T/bin:$PATH" RC_SUBR="$here/../rc/rc.subr" RC_CONF="$T/rc.conf" RC_LOG="$T/rc.log" \
	    SYSLOGD="${SYSLOGD:-$T/bin/syslogd}" SYSLOG_CONF="$T/syslog.conf" SYSLOG_PID="$T/syslog.pid" \
	    SYSLOG_DIR="$T/log" M4="${M4:-$T/bin/m4}" $SH "$here/syslogd" "$1" 2>&1
}

rm -f "${T:?}/syslog.pid"
o=$(run start)
same "start: the daemon ran" "started" "$(cat "$T/calls")"
same "start: the log files made, each once" "kernel
notice
security" "$(ls "$T/log")"
[ -s "$T/log/kernel" ] && bad "a made file is not empty" || ok
[ -e "$T/log/commented" ] && bad "a commented name was made" || ok
[ -e "$T/nodir" ] && bad "a file in a missing directory was made" || ok
expect "start: said" "syslogd: made $T/log/kernel" "$(cat "$T/rc.log")"

# started again, the log directory there now (the stock mkdir -p fails on it)
rm -f "${T:?}/syslog.pid"
o=$(run start)
same "log directory there: started" "started" "$(cat "$T/calls")"
case "$o" in *"File exists"*) bad "log directory there: mkdir error [$o]" ;; *) ok ;; esac

# running already (ps names its pid syslogd): not started again; files kept
echo "message" > "$T/log/kernel"
sleep 60 &
d=$!
echo syslogd > "$T/comm.$d"
echo $d > "$T/syslog.pid"
o=$(run start)
same "running: not again" "" "$(cat "$T/calls")"
same "running: a file with messages kept" "message" "$(cat "$T/log/kernel")"
same "running: the pid file kept" "$d" "$(cat "$T/syslog.pid")"
same "running: nothing said" "" "$(cat "$T/rc.log")"

# a stale pid, no such process: started, the file said
echo 999999 > "$T/syslog.pid"
o=$(run start)
same "stale pid: started" "started" "$(cat "$T/calls")"
expect "stale pid: said" "syslogd: $T/syslog.pid named pid 999999, which is not a syslogd; removed" "$(cat "$T/rc.log")"

# an earlier boot's pid, another live process's now: started, the file the
# new daemon's
sleep 60 &
f=$!
echo $f > "$T/syslog.pid"
o=$(run start)
same "foreign pid: started" "started" "$(cat "$T/calls")"
expect "foreign pid: said" "named pid $f, which is not a syslogd; removed" "$(cat "$T/rc.log")"
[ "$(cat "$T/syslog.pid")" != "$f" ] && ok || bad "foreign pid: the file still names it"
kill -0 $f 2>/dev/null && ok || bad "foreign pid: the process was signalled"
# a name that only holds syslogd, and one with a directory
echo nsyslogd > "$T/comm.$f"
echo $f > "$T/syslog.pid"
o=$(run start)
same "nsyslogd: started" "started" "$(cat "$T/calls")"
echo /usr/sbin/syslogd > "$T/comm.$f"
echo $f > "$T/syslog.pid"
o=$(run start)
same "/usr/sbin/syslogd: not again" "" "$(cat "$T/calls")"
rm -f "${T:?}/comm.$f"
# a file that names no pid
echo junk > "$T/syslog.pid"
o=$(run start)
same "junk pid: started" "started" "$(cat "$T/calls")"
# an empty file: started, nothing said
: > "$T/syslog.pid"
o=$(run start)
same "empty file: started" "started" "$(cat "$T/calls")"
same "empty file: nothing said but started" "started" "$(sed 's/^[^ ]* [^ ]* syslogd: //' "$T/rc.log")"

# rc.conf says no
rm -f "${T:?}/syslog.pid"
o=$(run start "syslogd=no")
same "syslogd=no: nothing" "" "$(cat "$T/calls")"

# no m4: started, and said
o=$(M4=$T/none run start)
same "no m4: started" "started" "$(cat "$T/calls")"
expect "no m4: said" "files nothing" "$(cat "$T/rc.log")"

# no daemon: said
o=$(SYSLOGD=$T/none run start)
expect "no daemon: said" "not started" "$(cat "$T/rc.log")"

# stop: the daemon (ps names it syslogd) gets a signal; the file goes
echo $d > "$T/syslog.pid"
run stop > /dev/null
sleep 1
if kill -0 $d 2>/dev/null
then
	bad "stop: the daemon still runs"
	kill $d
else
	ok
fi
[ -e "$T/syslog.pid" ] && bad "stop: the pid file left" || ok

# stop with another process's pid: nothing signalled; the file goes, said
echo $f > "$T/syslog.pid"
o=$(run stop)
sleep 1
kill -0 $f 2>/dev/null && ok || bad "stop, foreign pid: the process was signalled"
[ -e "$T/syslog.pid" ] && bad "stop, foreign pid: the file left" || ok
expect "stop, foreign pid: said" "named pid $f, which is not a syslogd; removed; nothing signalled" "$(cat "$T/rc.log")"
kill $f
# stop without rc.subr: the file goes, nothing said or signalled
sleep 60 &
f=$!
echo $f > "$T/syslog.pid"
o=$(RC_SUBR=$T/none run stop)
kill -0 $f 2>/dev/null && ok || bad "stop, no rc.subr: the process was signalled"
[ -e "$T/syslog.pid" ] && bad "stop, no rc.subr: the file left" || ok
same "stop, no rc.subr: nothing said" "" "$o"
kill $f
# stop with no file: nothing
o=$(run stop)
same "stop, no file: nothing" "" "$o$(cat "$T/rc.log")"

same "usage" "1" "$(env RC_SUBR="$here/../rc/rc.subr" $SH "$here/syslogd" 2>/dev/null; echo $?)"

echo "test-syslogd: $pass passed, $fail failed ($SH)"
[ "$fail" -eq 0 ]
