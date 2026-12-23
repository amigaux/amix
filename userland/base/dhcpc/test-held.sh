#!/bin/sh
# test-held.sh -- host test of what "dhcpc -q" calls a lease held, compiled
# from dhcpc.c itself: a lease file is there only while the running daemon
# holds a lease it bound. A new daemon reads the last boot's file for its
# INIT-REBOOT address and removes it, so while it asks again or looks for a
# server, -q exits 1 (ifup then brings the static fallback up); once it has
# bound and written the lease, -q exits 0.
#
#   sh userland/base/dhcpc/test-held.sh [cc]     (default cc)
#
# DHCPC_C=<file> tests another copy of dhcpc.c (the one before the fix has
# no lastlease() and fails).
#
# MIT licence, see LICENSE at the top of the repository.
set -u
here=$(cd "$(dirname "$0")" && pwd)
CC=${1:-cc}
T=$(mktemp -d "${TMPDIR:-/tmp}/test-held.XXXXXX")
live=
trap '[ -z "$live" ] || kill "$live" 2> /dev/null; rm -rf "${T:?}"' EXIT
pass=0 fail=0
same() { # same <name> <want> <got>
	if [ "$2" = "$3" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL $1: want '$2', got '$3'"; fi
}
SRC=${DHCPC_C:-$here/dhcpc.c}

# the defines, struct lease, and the functions named, as dhcpc.c has them
{
	grep '^#define' "$SRC"
	awk '/^struct lease \{/ { on = 1 } on { print } on && /^};/ { exit }' "$SRC"
	for f in get32 put32 ipstr ipnum leaselines writelease readlease lastlease heldby query
	do
		awk -v f="$f" '
		$0 ~ "^" f "\\(" { on = 1; print prev }
		on { print }
		on && /^}/ { exit }
		{ prev = $0 }' "$SRC"
	done
} > "$T/parts.c"
same "the parts found in dhcpc.c" 10 "$(grep -c '^[a-z0-9]*(.*)$' "$T/parts.c")"

cat > "$T/main.c" <<'EOF'
#include <sys/types.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
static char *ifname = "aen0";
static char leasefile[300], pidfile[300];
#include "parts.c"

/* argv[1] the state directory; argv[2]: "start" (a new daemon's first
 * step: print the INIT-REBOOT address), "bound" (write a lease of
 * 192.0.2.38, as at BOUND) or "q" (dhcpc -q: print its exit status) */
int main(int argc, char **argv)
{
	struct lease l;
	int r;

	if (argc < 3)
		return 2;
	sprintf(leasefile, "%s/aen0.lease", argv[1]);
	sprintf(pidfile, "%s/aen0.pid", argv[1]);
	if (strcmp(argv[2], "start") == 0) {
		printf("%s\n", ipstr(lastlease()));
		return 0;
	}
	if (strcmp(argv[2], "bound") == 0) {
		memset((char *)&l, 0, sizeof(l));
		l.addr = 0xc0000226UL;
		l.mask = 0xffffff00UL;
		l.server = 0xc0000201UL;
		l.secs = 3600;
		writelease(&l);
		return 0;
	}
	fclose(stdout);			/* -q prints the lease; only its status counts here */
	r = query();
	fprintf(stderr, "%d\n", r);
	return 0;
}
EOF
if ! $CC -std=gnu89 -w -o "$T/t" "$T/main.c" 2> "$T/cc.err"; then
	cat "$T/cc.err"
	echo "test-held: cannot compile"
	exit 1
fi
S=$T/s
mkdir "$S"
q() { "$T/t" "$S" q 2>&1; }
# a lease file as the last boot left it: valid for an hour from now
stale() { printf 'DHCP_IF=aen0\nDHCP_ADDR=192.0.2.44\nDHCP_SERVER=192.0.2.1\nDHCP_LEASE=%s\n' "${1:-3600}" > "$S/aen0.lease"; }

# a live daemon (any live process will do) in the pid file
sleep 60 &
live=$!
echo "$live" > "$S/aen0.pid"

stale
same "before the new daemon's start, the old file looks held" 0 "$(q)"
same "start: the last address is asked again (INIT-REBOOT)" 192.0.2.44 "$("$T/t" "$S" start)"
same "start: the last boot's file is gone" no "$([ -f "$S/aen0.lease" ] && echo yes || echo no)"
same "live daemon in INIT-REBOOT/INIT: -q says no lease" 1 "$(q)"
"$T/t" "$S" bound
same "bound: -q says held" 0 "$(q)"
same "bound: the file holds the new lease" DHCP_ADDR=192.0.2.38 "$(grep '^DHCP_ADDR=' "$S/aen0.lease")"

# an expired last lease: no INIT-REBOOT, and the file goes too
stale 60
touch -d '2 hours ago' "$S/aen0.lease"
same "expired: no INIT-REBOOT address" 0.0.0.0 "$("$T/t" "$S" start)"
same "expired: the file is gone" no "$([ -f "$S/aen0.lease" ] && echo yes || echo no)"
# an infinite lease is asked again whatever its age
stale 4294967295
touch -d '20 years ago' "$S/aen0.lease"
same "infinite: INIT-REBOOT address" 192.0.2.44 "$("$T/t" "$S" start)"
# no file: nothing asked again, -q says no lease
same "no file: no INIT-REBOOT address" 0.0.0.0 "$("$T/t" "$S" start)"
same "no file: -q says no lease" 1 "$(q)"

# a file but no live daemon: no lease held
kill "$live" 2> /dev/null
wait "$live" 2> /dev/null
live=
"$T/t" "$S" bound
same "no live daemon: -q says no lease" 1 "$(q)"

echo "test-held: $pass passed, $fail failed ($CC)"
[ "$fail" -eq 0 ]
