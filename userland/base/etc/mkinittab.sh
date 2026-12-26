#!/bin/sh
# mkinittab.sh -- amix-base's /etc/inittab: the stock one with the dlm line
# as its first sysinit entry, and the entries that start lasting processes
# run through /sbin/initlimit.
#
#   sh userland/base/etc/mkinittab.sh <amix-system checkout> <manifest> <out>
#
# The stock bytes are Commodore's and live only in amix-system (etc/inittab);
# the stock file is checked against its sha256 in system/MANIFEST.sha256
# first. The line goes right after line 1, the initdefault entry, so that
# modadmin -B runs before autopush, sioc and bcheckrc (C3-5 section 5,
# kernel/dlm/docs/contracts/C3-5-module-member.md, the authority for its text).
#
# initlimit (rc/initlimit) gives a command the file size limit of a login,
# ULIMIT in /etc/default/login, so that what the boot starts is not held to
# the kernel's 256 MiB. Its entries: /etc/sysinit (which starts flopd and
# scrmenu), brc, the power-failure shutdown, the rc scripts and sac. The
# dlm line, autopush and the sioc line run nothing that stays; the console
# getty is left as it is: login sets the limit itself, and a console login
# is there even when /sbin/initlimit is not. Each listed id must be there
# once, its process a plain command.
#
# After the console getty come the two entries of initwatch (rc/initwatch.c,
# initwatch(1M)): iw at levels 2, 3 and 4, iw1 at level 1. init stops the
# watcher at a change to a level without it, and the watcher sees that init
# goes on with the change.
#
# MIT licence, see LICENSE at the top of the repository.
set -eu
DLM='dlm::sysinit:/sbin/modadmin -B </dev/console >/dev/console 2>&1'
LIMIT=/sbin/initlimit
WATCH='iw:234:respawn:/usr/sbin/initwatch
iw1:1:respawn:/usr/sbin/initwatch'
IDS='S2 mt p3 s0 s1 s2 s3 s5 s6 sac'
stock="$1/etc/inittab"
want=$(awk '$2 == "etc/inittab" { print $1 }' "$2")
got=$(sha256sum < "$stock" | cut -c1-64)
[ -n "$want" ] && [ "$got" = "$want" ] || {
	echo "mkinittab.sh: $stock is $got, the manifest says ${want:-<none>}" >&2
	exit 1
}
case $(sed -n 1p "$stock") in
*:initdefault:*) ;;
*) echo "mkinittab.sh: line 1 of $stock is not the initdefault entry" >&2; exit 1 ;;
esac
for id in iw iw1; do
	[ "$(awk -F: -v id="$id" '$1 == id' "$stock" | wc -l)" -eq 0 ] || {
		echo "mkinittab.sh: $stock already has an entry $id" >&2
		exit 1
	}
done
[ "$(grep -c '^con:' "$stock")" -eq 1 ] || {
	echo "mkinittab.sh: $stock does not have one con entry" >&2
	exit 1
}
for id in $IDS; do
	n=$(awk -F: -v id="$id" '$1 == id && $4 ~ /^\// { n++ } END { print n + 0 }' "$stock")
	[ "$n" -eq 1 ] || {
		echo "mkinittab.sh: $stock has $n entries $id with a command" >&2
		exit 1
	}
done
{
	sed -n 1p "$stock"
	echo "$DLM"
	sed 1d "$stock" | awk -v ids=" $IDS " -v lim="$LIMIT" -v watch="$WATCH" '
	/^con:/ {
		print
		print watch
		next
	}
	index(ids, " " substr($0, 1, index($0, ":") - 1) " ") && !/^#/ {
		# the fourth field starts after the third colon
		p = 0
		for (i = 0; i < 3; i++)
			p += index(substr($0, p + 1), ":")
		print substr($0, 1, p) lim " " substr($0, p + 1)
		next
	}
	{ print }'
} > "$3"
