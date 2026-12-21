#!/bin/sh
# module/host/run.sh -- the host tests of src/z3660eth.c in its module form, built for the host
# (-DZ3660ETH_HOSTTEST) against a model kernel and the Z3660 firmware's register file and frame
# windows (zmock.c): t_dlpi, the STREAMS/DLPI side; t_fixed, _load at the fixed window, on the
# machine of the gate's own tests (test/z3660gate_model.c).  inc/ holds the kernel header names,
# each the model in zhostk.h.  Usage: run.sh
set -e
top=$(cd "$(dirname "$0")/../.." && pwd)
h=$top/module/host
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
build() {
	${HOSTCC:-cc} -std=gnu89 -w -g -DZ3660ETH_MODULE -DZ3660ETH_HOSTTEST -iquote "$h" \
		-iquote "$h/inc" -iquote "$top/test" "$@"
}
build -Dprintf=host_printf -c -o "$tmp/z3660eth.o" "$top/src/z3660eth.c"
for t in t_dlpi t_fixed; do
	build -o "$tmp/$t" "$h/$t.c" "$h/zmock.c" "$top/test/z3660gate_model.c" "$tmp/z3660eth.o"
	"$tmp/$t"
done
