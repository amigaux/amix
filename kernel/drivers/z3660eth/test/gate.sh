#!/bin/sh
# gate.sh -- host test of the fixed-window gate (src/z3660gate.c) the module form
# runs before z3660eth_map touches the fixed window: z3660gate_test.c on the model
# machine of z3660gate_model.c, then the five files against z3660gate.sha256 (the
# same gate, test and pins as in kernel/drivers/z3660scsi).
#
#   usage: sh test/gate.sh        (HOSTCC overrides cc)
# MIT licence, see kernel/drivers/z3660eth/LICENSE in the amix repository.
set -e
top=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "${tmp:?}"' EXIT
${HOSTCC:-cc} -std=gnu89 -Wall -Wno-unused-function -I"$top/src" -I"$top/test" \
	-o "$tmp/g" "$top/test/z3660gate_test.c" "$top/test/z3660gate_model.c" 2> "$tmp/cc.log" \
	|| { cat "$tmp/cc.log" >&2; exit 1; }
[ ! -s "$tmp/cc.log" ] || { cat "$tmp/cc.log" >&2; echo "gate: compiler warnings" >&2; exit 1; }
"$tmp/g" > "$tmp/g.out" || { grep -v '^  ok' "$tmp/g.out"; exit 1; }
tail -1 "$tmp/g.out"
sh "$top/test/z3660gate-pin.sh" "$top/src/z3660gate.c" "$top/test/z3660gate_model.h" \
	"$top/test/z3660gate_model.c" "$top/test/z3660gate_test.c" "$top/test/z3660gate-pin.sh"
