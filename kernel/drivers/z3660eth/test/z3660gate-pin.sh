#!/bin/sh
# z3660gate-pin.sh FILE... -- each file's sha256 against the line of its name
# in z3660gate.sha256 (beside this script).  The fixed-window gate and its
# three test files are one text in kernel/drivers/z3660scsi and
# kernel/drivers/z3660eth: a change is made in both copies and in both pin
# files, which are the same file too.
# MIT licence, see LICENSE in the directory that holds this copy.
pins=$(dirname "$0")/z3660gate.sha256
rc=0
for f in "$@"; do
	want=$(awk -v n="$(basename "$f")" '$2 == n {print $1}' "$pins")
	have=$(sha256sum "$f" | cut -c1-64)
	if [ -n "$want" ] && [ "$want" = "$have" ]; then
		echo "  ok    $(basename "$f") is the pinned text ($(echo "$have" | cut -c1-12))"
	else
		echo "  FAIL: $(basename "$f") is not the pinned text (sha256 $have, pinned ${want:-none})"
		rc=1
	fi
done
exit $rc
