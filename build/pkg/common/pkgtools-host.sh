# pkgtools-host.sh -- whether the host pkgmk/pkgtrans in a build-host
# directory were built for that directory, and their rebuild when not.
# Sourced, never executed.
#
# MIT licence, see LICENSE at the top of the repository.
#
#     amix_pkgtools_builtfor <pkgmk>
#         prints the build-host/bindir the tools beside <pkgmk> were built
#         for, and returns 1, when it is not their own directory's; returns
#         0 when they name their own, or name none
#     amix_pkgtools_current <pkgmk>
#         a <pkgmk> in .../heirloom/build-host/bin whose tools were built
#         for another directory is rebuilt there by build-host.sh, with one
#         line saying so and why; non-zero when the rebuild fails. A
#         missing <pkgmk>, or one outside a build-host/bin, is left alone
#
# pkgtools' heirloom/build-host.sh compiles its absolute directory into the
# tools (BINDIR, where pkgtrans finds its cpio). Tools built in the build
# container name /src/..., a path the host lacks, and tools built on the
# host name a path the container lacks: either fails at the first
# pkgtrans with "cpio: not found".

case "${0##*/}" in
pkgtools-host.sh)
	echo "[FAIL] pkgtools-host.sh is sourced, not executed" >&2
	exit 1
	;;
esac

amix_pkgtools_builtfor() {
	_pb_bin=$(dirname "$1")
	_pb_dir=$(cd "$_pb_bin/.." 2>/dev/null && pwd) || return 0
	_pb_phys=$(cd "$_pb_dir" && pwd -P)
	for _pb_t in pkgmk pkgtrans; do
		[ -f "$_pb_bin/$_pb_t" ] || continue
		_pb_got=$(LC_ALL=C grep -a -o '/[^[:space:][:cntrl:]]*/build-host/bindir' "$_pb_bin/$_pb_t" | head -1)
		case $_pb_got in
		""|"$_pb_dir/bindir"|"$_pb_phys/bindir") ;;
		*) echo "$_pb_got"; return 1 ;;
		esac
	done
	return 0
}

amix_pkgtools_current() {
	_pc_bh=$(dirname "$(dirname "$1")")
	case $_pc_bh in */heirloom/build-host) ;; *) return 0 ;; esac
	_pc_was=$(amix_pkgtools_builtfor "$1") && return 0
	echo "host pkgtools: rebuilding $_pc_bh: its tools were built for $_pc_was" >&2
	_pc_log=$(mktemp "${TMPDIR:-/tmp}/build-host.XXXXXX") || return 1
	if ( cd "$(dirname "$_pc_bh")" && ./build-host.sh ) > "$_pc_log" 2>&1 &&
	   [ -x "$1" ] && amix_pkgtools_builtfor "$1" >/dev/null; then
		rm -f "$_pc_log"
		return 0
	fi
	tail -20 "$_pc_log" >&2
	rm -f "$_pc_log"
	echo "[FAIL] host pkgtools: build-host.sh did not rebuild $_pc_bh for this directory" >&2
	return 1
}
