#!/bin/sh
# test-inittab.sh -- amix-base's /etc/inittab is the stock file with one
# line added, C3-5 section 5's dlm entry as the first sysinit entry, and
# /sbin/initlimit put before the command of the entries that start lasting
# processes, and initwatch's two entries after the console getty, nothing
# else.
#
#   sh userland/base/etc/test-inittab.sh
#
# Needs the amix-system checkout: AMIX_SYSTEM, else the one beside the main
# working tree (as build/pkg/layout.sh finds it).
#
# MIT licence, see LICENSE at the top of the repository.
set -u
here=$(cd "$(dirname "$0")" && pwd)
top=$(cd "$here/../../.." && pwd)
main=$(cd "$(git -C "$top" rev-parse --git-common-dir)/.." && pwd)
SYS=${AMIX_SYSTEM:-$(dirname "$main")/amix-system}
C35="$top/kernel/dlm/docs/contracts/C3-5-module-member.md"
T=$(mktemp -d "${TMPDIR:-/tmp}/test-inittab.XXXXXX")
trap 'rm -rf "${T:?}"' EXIT
pass=0 fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*"; }

sh "$here/mkinittab.sh" "$SYS" "$top/system/MANIFEST.sha256" "$T/inittab" && ok || bad "mkinittab.sh failed"
# the line is C3-5 section 5's, the one backquoted dlm::sysinit entry there
want=$(sed -n 's/^.*`\(dlm::sysinit:[^`]*\)`.*$/\1/p' "$C35" | sort -u)
[ -n "$want" ] && [ "$(echo "$want" | grep -c .)" -eq 1 ] && ok || bad "C3-5 does not give one dlm::sysinit line: [$want]"
[ "$(sed -n 2p "$T/inittab")" = "$want" ] && ok || bad "line 2 is not C3-5's: [$(sed -n 2p "$T/inittab")]"
# the first sysinit entry, after the initdefault line
[ "$(awk -F: '$3 == "sysinit" { print NR; exit }' "$T/inittab")" = 2 ] && ok || bad "the dlm line is not the first sysinit entry"
case $(sed -n 1p "$T/inittab") in *:initdefault:*) ok ;; *) bad "line 1 is not initdefault" ;; esac
# the entries run through initlimit, and only they
L='/sbin/initlimit '
got=$(awk -F: -v l="$L" 'index($4, l) == 1 { printf "%s ", $1 }' "$T/inittab")
[ "$got" = "S2 mt p3 s0 s1 s2 s3 s5 s6 sac " ] && ok || bad "entries through initlimit: [$got]"
[ "$(grep -c "$L" "$T/inittab")" -eq 10 ] && ok || bad "initlimit elsewhere in the file"
grep '^s2:23:wait:/sbin/initlimit /etc/rc2 >/dev/console 2>&1 </dev/console$' "$T/inittab" > /dev/null &&
	ok || bad "the rc2 entry is not as expected"
# the console login is the stock entry: login sets the limit itself
grep '^con:123:respawn:/etc/getty console console	# System console' "$T/inittab" > /dev/null &&
	ok || bad "the console entry is not the stock one"
# initwatch's entries, right after the console getty, and nowhere else
c=$(grep -n '^con:' "$T/inittab" | sed 's/:.*//')
[ "$(grep -n initwatch "$T/inittab" | sed 's/:.*//' | tr '\n' ' ')" = "$((c + 1)) $((c + 2)) " ] &&
	ok || bad "the initwatch entries are not the two lines after con"
grep '^iw:234:respawn:/usr/sbin/initwatch$' "$T/inittab" > /dev/null && ok || bad "no iw entry for 2, 3 and 4"
grep '^iw1:1:respawn:/usr/sbin/initwatch$' "$T/inittab" > /dev/null && ok || bad "no iw1 entry for 1"
# dropping line 2, the initlimit words and the initwatch entries gives back the stock bytes
sed -e 2d -e "s|:$L|:|" -e '/^iw1*:/d' "$T/inittab" | cmp -s - "$SYS/etc/inittab" && ok || bad "without line 2, initlimit and initwatch the file is not the stock one"
[ $(($(wc -l < "$T/inittab") - $(wc -l < "$SYS/etc/inittab"))) -eq 3 ] && ok || bad "not three lines added"
# the watcher and the wrapper are shipped where the lines say
grep '^f none /usr/sbin/initwatch 0755 root sys$' "$here/../pkg/amix-base/prototype" > /dev/null &&
	ok || bad "the prototype has no /usr/sbin/initwatch 0755"
grep '^f none /sbin/initlimit 0555 root sys$' "$here/../pkg/amix-base/prototype" > /dev/null &&
	ok || bad "the prototype has no /sbin/initlimit 0555"
# a stock file other than the manifest's is refused
mkdir -p "$T/sys/etc"; cp "$SYS/etc/inittab" "$T/sys/etc/inittab"
echo "# changed" >> "$T/sys/etc/inittab"
sh "$here/mkinittab.sh" "$T/sys" "$top/system/MANIFEST.sha256" "$T/i2" 2>/dev/null && bad "a changed stock file was taken" || ok

echo "test-inittab: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
