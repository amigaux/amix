#!/bin/sh
# test-initlimit.sh -- host tests of initlimit: the file size limit it sets
# from a model /etc/default/login, and the command it runs.
#
#   sh userland/base/rc/test-initlimit.sh [shell]     (default sh)
#
# The limit is set and read by the same shell, so its unit (512 bytes for
# sh and dash, 1024 for bash) cancels out. Values stay below the host's
# limit: a user may lower a limit, not raise it.
#
# MIT licence, see LICENSE at the top of the repository.
set -u
here=$(cd "$(dirname "$0")" && pwd)
SH=${1:-sh}
T=$(mktemp -d "${TMPDIR:-/tmp}/test-initlimit.XXXXXX")
trap 'rm -rf "${T:?}"' EXIT
pass=0 fail=0

ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }
same() { # same <name> <want> <got>
	[ "$2" = "$3" ] && ok || bad "$1: want [$2] got [$3]"
}

D=$T/login
# lim [shell code run first]: "soft hard" as the command initlimit runs sees them
lim() {
	env INITLIMIT_FILE="$D" $SH -c "${1:-:}; exec $SH \"$here/initlimit\" $SH -c 'echo \`ulimit -f\` \`ulimit -Hf\`'" 2>&1
}
# file <text>: the model file, printf-style
file() { printf "$1" > "$D"; }

base=$(lim 'ulimit 3000')
same "the starting limit" "3000 3000" "$base"

file 'HZ=60\nULIMIT=2000\nPASSREQ=NO\n'
same "ULIMIT=2000: soft and hard" "2000 2000" "$(lim 'ulimit 3000')"
file '#ULIMIT=4096\nULIMIT=2000\n'
same "a commented line first" "2000 2000" "$(lim 'ulimit 3000')"
file 'ULIMIT=2000 # two thousand\n'
same "words after a blank" "2000 2000" "$(lim 'ulimit 3000')"
file 'ULIMIT=2000\nULIMIT=1000\n'
same "the first line counts" "2000 2000" "$(lim 'ulimit 3000')"
file 'HZ=60\nULIMIT=2000'
same "a last line without a newline" "2000 2000" "$(lim 'ulimit 3000')"
file 'ULIMIT= 2000\n'
same "blanks before the value (login's atol skips them)" "2000 2000" "$(lim 'ulimit 3000')"
file 'ULIMIT=0002000\n'
same "leading zeros" "2000 2000" "$(lim 'ulimit 3000')"
file 'ULIMIT=4000\n'
same "a raise the hard limit refuses: unchanged" "3000 3000" "$(lim 'ulimit 3000')"

for t in '#ULIMIT=4096\n' 'ULIMIT=\n' 'ULIMIT\n' 'ULIMIT=0\n' 'ULIMIT=000\n' \
    'ULIMIT=12a\n' 'ULIMIT=-5\n' 'ULIMIT=+5\n' 'ULIMIT=2*\n' \
    'ULIMIT=1234567890\n' ' ULIMIT=2000\n' 'ulimit=2000\n' 'ULIMIT=20=00\n' \
    'ULIMIT=2000\r\n' ''; do
	file "$t"
	same "unchanged: [$t]" "3000 3000" "$(lim 'ulimit 3000')"
done
rm -f "$D"
same "no file: unchanged" "3000 3000" "$(lim 'ulimit 3000')"
mkdir "$D"
same "a directory: unchanged" "3000 3000" "$(lim 'ulimit 3000')"
rmdir "$D"
file 'ULIMIT=999999999\n'
same "nine digits (above the hard limit): unchanged" "3000 3000" "$(lim 'ulimit 3000')"

# The Bourne shell (/sbin/sh) splits every word on IFS, a test's = as well,
# which no host shell does: IFS is = once, for the read alone.
ifs=$(awk "/IFS='='/ { n++; getline a; getline b; getline c; print n, a, b, c }" "$here/initlimit" | tr -s ' \t' ' ')
same "IFS is = for the read alone" "1 read k x e=\$? IFS=' " "$ifs"

# the command and its arguments as given, its status passed on
file 'ULIMIT=2000\n'
out=$(env INITLIMIT_FILE="$D" $SH "$here/initlimit" printf '[%s]' 'a b' '' 'c*' 2>&1)
same "arguments kept" "[a b][][c*]" "$out"
env INITLIMIT_FILE="$D" $SH "$here/initlimit" $SH -c 'exit 7'
same "the status passed on" 7 $?
# exec: the command has initlimit's process id, so init waits for it
env INITLIMIT_FILE="$D" $SH "$here/initlimit" $SH -c 'echo $$' > "$T/pid" &
p=$!
wait
same "the command is exec'd" "$p" "$(cat "$T/pid")"
# no command
out=$(env INITLIMIT_FILE="$D" $SH "$here/initlimit" 2>&1)
same "no command: exit 2" 2 $?
same "no command: usage" "usage: initlimit command [argument ...]" "$out"

echo "test-initlimit: $pass passed, $fail failed ($SH)"
[ "$fail" -eq 0 ]
