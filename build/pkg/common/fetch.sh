# fetch.sh -- checksum-verified source fetch.  Sourced, never executed.
#
#     . "$AMIX_PKG_COMMON/fetch.sh"
#     amix_fetch "$URL" "$SHA256" "$BUILD/patch-2.5.9.tar.gz"
#
# Modelled on ../amix-040-060-port/tools/netbsd-pin.sh, and it keeps that
# script's two load-bearing properties:
#
#   1. THE PIN LIVES IN THE RECIPE, NOT HERE.  This file knows how to verify a
#      digest; it never knows what any digest should be.  The 040-060 lane's
#      note is exactly right -- "a check whose expected value exists in several
#      copies is a check that will eventually disagree with itself" -- so each
#      recipe's package.sh holds one URL and one SHA256, and everything else
#      reads it from there.
#
#   2. VERIFY BEFORE EXTRACT, NOT AFTER.  The digest is checked on the file on
#      disk before any caller is allowed to touch it.  Extracting first and
#      checking afterwards means the wrong bytes have already been unpacked, and
#      a build that then fails leaves a tree nobody can attribute.
#
# Downloads land in the recipe's build dir (gitignored).  A file already present
# and already matching is NOT re-downloaded -- that makes a rebuild offline-safe
# and keeps the bench from re-pulling 200 KB it already has.

case "${0##*/}" in
fetch.sh)
	echo "[FAIL] fetch.sh is sourced, not executed" >&2
	exit 1
	;;
esac

# amix_sha256 <file> -- print the digest, or die.
amix_sha256() {
	sha256sum "$1" | cut -d' ' -f1
}

# amix_verify <file> <expected-sha256> -- the gate.  Prints the digest it
# accepted so a build log records exactly which bytes it was made from.
amix_verify() {
	_av_f="$1"
	_av_want="$2"
	[ -n "$_av_want" ] || {
		echo "[FAIL] amix_verify: called with no expected digest" >&2
		exit 1
	}
	[ -f "$_av_f" ] || {
		echo "[FAIL] source tarball not found: $_av_f" >&2
		exit 1
	}
	_av_got=$(amix_sha256 "$_av_f")
	[ "$_av_got" = "$_av_want" ] || {
		echo "[FAIL] $_av_f is not the pinned source tarball" >&2
		echo "       sha256   $_av_got" >&2
		echo "       expected $_av_want" >&2
		echo "       Different bytes are different upstream source, and everything this" >&2
		echo "       recipe measured was measured on the pinned ones.  The pin is" >&2
		echo "       SHA256 in the recipe's package.sh; do not edit it to match a download." >&2
		exit 1
	}
	echo "      source sha256 $_av_got  (pinned, verified)"
	unset _av_f _av_want _av_got
}

# amix_fetch <url> <expected-sha256> <destfile> [<fallback url>...]
#
# Where the bytes come from, in order; the sha256 is the pin in every case:
#   1. <destfile> itself, when it is already the pinned bytes;
#   2. AMIX_DISTFILES, a local directory of distfiles: the file named as
#      <url>'s last component, when it is the pinned bytes (a file there
#      with other bytes is warned about and passed over);
#   3. <url>, the original site;
#   4. each <fallback url>: our copy, a release asset of amigaux/amix-distfiles,
#      https://github.com/amigaux/amix-distfiles/releases/download/<name>-<version>/<file>
#      (the upstream's own file name), for the sources whose sites move.
# A URL that gives other bytes is warned about at once, and the next is tried.
# One that does not answer (a site down for a while: the snapshot service
# answers 5xx at times) is said in one line only when a later URL gives the
# pinned bytes ("<site> did not answer (<why>); took our copy: <url>"); when
# none gives them the fetch fails, naming each and why.
#
# Downloads to a sibling .part file and only renames after the digest matches,
# so an interrupted transfer can never be mistaken for a complete one -- the
# same failure shape amixsync.py hit when the 1991 ftpd's missing SIZE command
# made a truncation gate silently vacuous (PORTING.md sec 7).
amix_fetch() {
	_af_url="$1"
	_af_want="$2"
	_af_dst="$3"
	shift 3

	if [ -f "$_af_dst" ] && [ "$(amix_sha256 "$_af_dst")" = "$_af_want" ]; then
		echo "  cached  $_af_dst"
		amix_verify "$_af_dst" "$_af_want"
		unset _af_url _af_want _af_dst
		return 0
	fi

	mkdir -p "$(dirname "$_af_dst")"
	_af_local="${AMIX_DISTFILES:+$AMIX_DISTFILES/${_af_url##*/}}"
	if [ -n "$_af_local" ] && [ -f "$_af_local" ]; then
		if [ "$(amix_sha256 "$_af_local")" = "$_af_want" ]; then
			echo "  local   $_af_local (AMIX_DISTFILES)"
			cp "$_af_local" "$_af_dst.part"
			amix_verify "$_af_dst.part" "$_af_want"
			mv "$_af_dst.part" "$_af_dst"
			unset _af_url _af_want _af_dst _af_local
			return 0
		fi
		echo "  [WARN] $_af_local is not the pinned bytes; fetching the URL"
	fi
	unset _af_local
	echo "  fetch   $_af_url"
	_af_down= _af_why=
	for _af_u in "$_af_url" "$@"; do
		if amix_fetch_one "$_af_u" "$_af_dst.part"; then
			if [ "$(amix_sha256 "$_af_dst.part")" = "$_af_want" ]; then
				[ -z "$_af_down" ] || echo "  $_af_down did not answer ($_af_why); took our copy: $_af_u"
				amix_verify "$_af_dst.part" "$_af_want"
				mv "$_af_dst.part" "$_af_dst"
				rm -f "$_af_dst.part.err"
				unset _af_url _af_want _af_dst _af_u _af_down _af_why
				return 0
			fi
			echo "  [WARN] $_af_u: not the pinned bytes (sha256 $(amix_sha256 "$_af_dst.part"))"
		else
			_af_h=$(printf '%s' "$_af_u" | sed -n 's|^[a-z]*://\([^/]\{1,\}\).*|\1|p')
			_af_down=${_af_down:+$_af_down, }${_af_h:-$_af_u}
			_af_why=$(sed -n '/./h; ${x;p;}' "$_af_dst.part.err" 2>/dev/null)
			_af_why=${_af_why:-no answer}
			echo "$_af_u ($_af_why)" >> "$_af_dst.down"
		fi
		rm -f "$_af_dst.part" "$_af_dst.part.err"
	done
	if [ -f "$_af_dst.down" ]; then
		sed 's/^/  [WARN] download failed: /' "$_af_dst.down"
		rm -f "$_af_dst.down"
	fi
	echo "[FAIL] no source gave the pinned bytes, sha256 $_af_want:" >&2
	for _af_u in "$_af_url" "$@"; do echo "       $_af_u" >&2; done
	exit 1
}

# amix_fetch_one <url> <file> -- one download, curl or wget, quiet; why it
# failed is in <file>.err for amix_fetch to say. --retry alone takes a dropped
# connection as final; the sha256 still gates the bytes.
amix_fetch_one() {
	if command -v curl >/dev/null 2>&1; then
		curl -fsSL --retry 3 --retry-all-errors -o "$2" "$1" 2> "$2.err" && return 0
	elif command -v wget >/dev/null 2>&1; then
		wget -q -O "$2" "$1" 2> "$2.err" && return 0
	else
		echo "[FAIL] neither curl nor wget on PATH (tools/host-setup names the package)" >&2
		exit 1
	fi
	rm -f "$2"
	return 1
}
