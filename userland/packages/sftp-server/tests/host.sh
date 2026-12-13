#!/bin/bash
#
# host.sh -- the HOST side of sftp-server's acceptance (bash, on the bench
# host, never on the box): OpenSSH's scp and sftp against the box's dropbear,
# which starts /opt/amix/libexec/sftp-server for the sftp subsystem.
#
#     host.sh run    scp without -O (SFTP) both ways; sftp: ls, put, get,
#                    rename, mkdir, rmdir, rm; a file over 8 MiB both ways;
#                    each file compared by sum -r on both ends
#
# Env: HOSTWORK (scratch for this cell), AMIX_HOST (the box), AMIX_PASS (the
# box's root password: one password login puts a throwaway key in root's
# authorized_keys, as sftp -b takes no password; it is taken out at the end).
# Lines starting "RES " are verdicts, "TIMING " measurements (an emulator's
# figures are relative only).

set -u
H=${HOSTWORK:?host.sh: no HOSTWORK}
B=root@${AMIX_HOST:?host.sh: no AMIX_HOST}
# -F /dev/null: no user or system ssh_config; no connection sharing
O="-F /dev/null -o ControlMaster=no -o ControlPath=none -o UserKnownHostsFile=$H/known_hosts -o StrictHostKeyChecking=accept-new -o ConnectTimeout=120"
K="-i $H/client -o IdentitiesOnly=yes -o PasswordAuthentication=no -o BatchMode=yes"
W=/usr/tmp/sftpt
fails=0
res() { if [ "$1" = ok ]; then echo "RES ok   $2"; else echo "RES FAIL $2"; fails=$((fails + 1)); fi; }
bsum() { ssh $O $K $B "sum -r $1" 2>/dev/null | awk '{print $1 + 0}'; }
hsum() { sum -r "$1" | awk '{print $1 + 0}'; }
secs() { date +%s.%N; }

case "${1:-}" in
run)
	rm -rf -- "${H:?}"; mkdir -p "$H"; chmod 700 "$H"
	ssh-keygen -q -t ed25519 -N '' -C sftp-test -f "$H/client"
	pub=$(cat "$H/client.pub")
	sshpass -p "${AMIX_PASS:?host.sh: no AMIX_PASS}" ssh $O -o PubkeyAuthentication=no \
		-o PreferredAuthentications=password $B \
		"mkdir -p \$HOME/.ssh; chmod 700 \$HOME/.ssh; echo '$pub' >> \$HOME/.ssh/authorized_keys; chmod 600 \$HOME/.ssh/authorized_keys; rm -rf $W; mkdir $W" \
		> "$H/key.out" 2>&1
	ssh $O $K $B 'echo key-ok' 2>&1 | grep -q key-ok && res ok "key login" || { res FAIL "key login: $(cat "$H/key.out")"; exit 1; }
	head -c 200000 /dev/urandom > "$H/small"
	head -c 9437184 /dev/urandom > "$H/big"
	echo "== sum -r small $(hsum "$H/small") big $(hsum "$H/big")"

	# --- scp without -O: OpenSSH 9.0+ copies over SFTP --------------------
	out=$(scp $O $K "$H/small" "$B:$W/small" 2>&1)
	[ "$(bsum $W/small)" = "$(hsum "$H/small")" ] && res ok "scp (SFTP) to the box, sum -r equal" ||
		res FAIL "scp (SFTP) to the box: $out"
	out=$(scp $O $K "$B:$W/small" "$H/small.back" 2>&1)
	cmp -s "$H/small" "$H/small.back" && res ok "scp (SFTP) from the box, the same bytes" ||
		res FAIL "scp (SFTP) from the box: $out"
	# the server's own protocol still works beside it
	out=$(scp -O $O $K "$H/small" "$B:$W/small-o" 2>&1)
	[ "$(bsum $W/small-o)" = "$(hsum "$H/small")" ] && res ok "scp -O to the box still" || res FAIL "scp -O: $out"

	# --- over 8 MiB, both ways --------------------------------------------
	t0=$(secs); out=$(scp $O $K "$H/big" "$B:$W/big" 2>&1); t1=$(secs)
	[ "$(bsum $W/big)" = "$(hsum "$H/big")" ] && res ok "scp (SFTP) 9 MiB to the box, sum -r equal" ||
		res FAIL "scp (SFTP) 9 MiB to the box: $out"
	echo "TIMING scp up 9437184 bytes $(echo "$t1 - $t0" | bc) s"
	t0=$(secs); out=$(scp $O $K "$B:$W/big" "$H/big.back" 2>&1); t1=$(secs)
	cmp -s "$H/big" "$H/big.back" && res ok "scp (SFTP) 9 MiB from the box, the same bytes" ||
		res FAIL "scp (SFTP) 9 MiB from the box: $out"
	echo "TIMING scp down 9437184 bytes $(echo "$t1 - $t0" | bc) s"

	# --- sftp: list, put, get, rename, mkdir, rmdir, remove ---------------
	rm -f "$H/big.sftp" "$H/small.sftp"
	cat > "$H/batch" <<EOB
cd $W
ls -l
put $H/small put-small
get put-small $H/small.sftp
put $H/big put-big
get put-big $H/big.sftp
rename put-small renamed
mkdir newdir
ls -l
rmdir newdir
rm renamed
rm put-big
ls -l
EOB
	t0=$(secs); sftp $O $K -b "$H/batch" $B > "$H/sftp.out" 2>&1; rc=$?; t1=$(secs)
	sed 's/^/== sftp: /' "$H/sftp.out"
	echo "TIMING sftp batch (put and get 200 kB and 9 MiB) $(echo "$t1 - $t0" | bc) s"
	[ $rc = 0 ] && res ok "sftp batch ran, rc 0" || res FAIL "sftp batch rc $rc"
	grep -q ' small$' "$H/sftp.out" && res ok "sftp ls lists the files" || res FAIL "sftp ls: no small"
	cmp -s "$H/small" "$H/small.sftp" && res ok "sftp put and get, 200 kB, the same bytes" || res FAIL "sftp put/get 200 kB"
	cmp -s "$H/big" "$H/big.sftp" && res ok "sftp put and get, 9 MiB, the same bytes" || res FAIL "sftp put/get 9 MiB"
	grep -q ' renamed$' "$H/sftp.out" && res ok "sftp rename" || res FAIL "sftp rename: no renamed in the listing"
	grep -q ' newdir$' "$H/sftp.out" && res ok "sftp mkdir" || res FAIL "sftp mkdir"
	left=$(ssh $O $K $B "ls $W" 2>&1 | tr '\n' ' ')
	case " $left " in
	*" renamed "*|*" put-big "*|*" newdir "*) res FAIL "after rm and rmdir the box has: $left" ;;
	*) res ok "sftp rm and rmdir: left $left" ;;
	esac

	# --- tidy: the files, then the key (by its comment) -------------------
	ssh $O $K $B "rm -rf $W; grep -v ' sftp-test\$' \$HOME/.ssh/authorized_keys > \$HOME/.ssh/ak.new; mv \$HOME/.ssh/ak.new \$HOME/.ssh/authorized_keys; chmod 600 \$HOME/.ssh/authorized_keys" > /dev/null 2>&1
	ssh $O $K $B true > /dev/null 2>&1 && res FAIL "the test key still logs in" || res ok "the test key taken out"
	[ $fails = 0 ] && echo "RES host PASS" || echo "RES host FAIL $fails"
	;;
*)
	echo "usage: host.sh run" >&2; exit 2 ;;
esac
