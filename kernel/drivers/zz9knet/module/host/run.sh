#!/bin/sh
# module/host/run.sh -- the host tests: the driver's own sources compiled for
# the host against a model kernel and a model card (mock.c), plus a source
# check that no CPU-timed delay loop is left.  Usage: run.sh
set -e
top=$(cd "$(dirname "$0")/../.." && pwd)
h=$top/module/host
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cc="${HOSTCC:-cc} -std=gnu89 -w -g -DZK_HOSTTEST -I$h -I$top/src"

$cc -o "$tmp/t_net" "$h/t_net.c" "$h/mock.c" "$top/src/zz9knet.c" "$top/src/zk_board.c"
"$tmp/t_net"

# delays: only zk_udelay (the CIA, zk_board.c) may wait
if grep -n -E 'DELAY *\(|while *\([^)]*--[^)]*\) *;' "$top"/src/*.c; then
	echo "run.sh: a CPU-timed delay loop in src/"
	exit 1
fi
echo "run.sh: delay check ok"
