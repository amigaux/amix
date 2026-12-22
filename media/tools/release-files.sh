#!/usr/bin/env bash
# release-files.sh -- the release files of a set of images of record and media, checked.
#
#   tools/release-files.sh --images DIR [--version V] [--kind 4g|ide-2g|buddha-2g] [--media FILE]...
#
# For each DIR/amix-<V>-<line>-<kind>.img (V 1.1 by default, 1.1.1 a point release; kind 4g by default, ide-2g the IDE
# images, buddha-2g the images for a disk on a Buddha): its .zip holding that one image, plain
# zip (`zip -fz-`: no zip64 -- an image is under 4 GiB, and old built-in unzippers choke on zip64),
# under 2 GiB (a release host's file cap); `zipinfo -v` must show no zip64 extra field, `unzip -t` must pass, the
# entry is a writable file (-rw-r--r--, zip_image) and the zip unzipped gives a writable image equal to the image.
# Then DIR/SHA256SUMS over the zips and the images, and the content check
# (amix's tools/release-check: no Kickstart or board ROM, no private address, local name or secret,
# no build trace; the ROM register $ROM_MANIFEST and $PRIVACY_PATTERNS, never in this repository)
# over every image and every --media file (an ISO, whose .sha256 beside it is checked too), and
# amix's tools/known-bad-modules.txt with it (no known-bad module).
# Everything goes to DIR/RELEASE-CHECK.txt. Exit 0 all clean, 1 a check failed, 2 usage.
set -uo pipefail
KIND=4g   # --kind: the images' name suffix, amix-<V>-<line>-<kind>.img
VER=1.1   # --version: the release the images are named for
here="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
# amix's tools/release-check is the one content check every release file passes: this checkout's
RC="$(cd "$here/../.." && pwd)/tools/release-check"
# not_release_files FILE...: names a file of the release set must not have (a raw k30 netinstall image is a
# bench medium, build-netinstall.sh --raw-k30), by its name and by the rows of a SHA256SUMS. 0 when none.
# missing_lines DIR: the kernel lines with no image in DIR; one line's image is not a release set. 0 when none.
missing_lines() {
	local L hit=0
	for L in k46 k30; do
		[ -f "$1/amix-$VER-$L-$KIND.img" ] || { echo "$L"; hit=1; }
	done
	return $hit
}
# zip_image DIR BASE: DIR/BASE.zip holding DIR/BASE.img, its entry a writable file (0644) whatever the image's own mode
# (build-preinstalled.sh keeps the image of record 0444; zip records a file's mode, and an image that unzips read-only
# is opened read-only by an emulator, whose first write then fails). Reproducible: -X stores no uid, gid or access
# time, TZ=UTC fixes the DOS time, and the mode is set in the central directory afterwards (the entry's data and CRC
# are unchanged), so the same image bytes and mtime give the same zip.
zip_image() {
	rm -f "${1:?}/${2:?}.zip"
	( cd "$1" && TZ=UTC zip -q -9 -X -fz- "$2.zip" "$2.img" ) || return 1
	python3 - "$1/$2.zip" <<'PY'
import struct, sys
p = sys.argv[1]
with open(p, "r+b") as f:
    data = f.read()
    e = data.rfind(b"PK\x05\x06")
    if e < 0:
        sys.exit("no end of central directory")
    n, size, off = struct.unpack_from("<HII", data, e + 10)
    for _ in range(n):
        if data[off:off + 4] != b"PK\x01\x02":
            sys.exit("bad central directory entry")
        made, = struct.unpack_from("<H", data, off + 4)
        if made >> 8 != 3:
            sys.exit("entry not made on unix")
        attr, = struct.unpack_from("<I", data, off + 38)
        f.seek(off + 38)
        f.write(struct.pack("<I", (0o100644 << 16) | (attr & 0xfffe)))
        nl, xl, cl = struct.unpack_from("<HHH", data, off + 28)
        off += 46 + nl + xl + cl
PY
}
# check_zip DIR BASE: the entry is -rw-r--r--, and DIR/BASE.zip unzipped gives a writable BASE.img equal to DIR/BASE.img.
# Prints what failed; 0 when none
check_zip() {
	local t m rc=0
	m=$(zipinfo "$1/$2.zip" "$2.img" 2>/dev/null | awk '{ print $1; exit }')
	[ "$m" = -rw-r--r-- ] || { echo "entry mode $m, not -rw-r--r--"; rc=1; }
	t=$(mktemp -d "$1/.unzip-check.XXXXXX") || return 1
	if unzip -q -d "$t" "$1/$2.zip" "$2.img" 2>/dev/null; then
		[ -w "$t/$2.img" ] || { echo "unzips read-only ($(stat -c %a "$t/$2.img"))"; rc=1; }
		cmp -s "$t/$2.img" "$1/$2.img" || { echo "unzips to other bytes than $2.img"; rc=1; }
	else
		echo "unzip failed"; rc=1
	fi
	rm -rf "${t:?}"
	return $rc
}
not_release_files() {
	local f hit=0
	for f in "$@"; do
		case "$(basename "$f")" in
		*netinstall-k30*) echo "$f"; hit=1 ;;
		SHA256SUMS) grep -a 'netinstall-k30' "$f" 2>/dev/null && hit=1 ;;
		esac
	done
	return $((hit == 0 ? 0 : 1))
}
if [ "${1:-}" = --selftest ]; then
	d=$(mktemp -d) || exit 1; rc=0
	: > "$d/amix-1.1-netinstall.iso"; : > "$d/amix-1.1-k30-4g.img"; echo "00  amix-1.1-install.iso" > "$d/SHA256SUMS"
	not_release_files "$d"/* > /dev/null || { echo "  FAIL the release set flagged"; rc=1; }
	: > "$d/amix-1.1-netinstall-k30.img"
	not_release_files "$d"/* > /dev/null && { echo "  FAIL a raw k30 image passed"; rc=1; }
	rm -f "${d:?}/amix-1.1-netinstall-k30.img"; echo "00  amix-1.1-netinstall-k30.img" > "$d/SHA256SUMS"
	not_release_files "$d"/* > /dev/null && { echo "  FAIL a SHA256SUMS row for it passed"; rc=1; }
	[ "$(missing_lines "$d")" = k46 ] || { echo "  FAIL k30 alone counted as the set"; rc=1; }
	: > "$d/amix-1.1-k46-4g.img"
	missing_lines "$d" > /dev/null || { echo "  FAIL both lines refused"; rc=1; }
	rm -f "${d:?}/amix-1.1-k30-4g.img"
	[ "$(missing_lines "$d")" = k30 ] || { echo "  FAIL k46 alone counted as the set"; rc=1; }
	rm -f "${d:?}/amix-1.1-k46-4g.img"
	[ "$(missing_lines "$d" | tr '\n' ' ')" = "k46 k30 " ] || { echo "  FAIL an empty directory counted as the set"; rc=1; }
	# a read-only image of record zips to a writable entry, reproducibly, and stays read-only itself
	head -c 300000 /dev/urandom > "$d/amix-1.1-k30-4g.img"; head -c 700000 /dev/zero >> "$d/amix-1.1-k30-4g.img"
	touch -d '2026-11-30 13:58:38 UTC' "$d/amix-1.1-k30-4g.img"; chmod 0444 "$d/amix-1.1-k30-4g.img"
	zip_image "$d" amix-1.1-k30-4g || { echo "  FAIL zip_image"; rc=1; }
	s1=$(sha256sum < "$d/amix-1.1-k30-4g.zip")
	check_zip "$d" amix-1.1-k30-4g > /dev/null || { echo "  FAIL check_zip on zip_image's zip: $(check_zip "$d" amix-1.1-k30-4g)"; rc=1; }
	[ "$(stat -c %a "$d/amix-1.1-k30-4g.img")" = 444 ] || { echo "  FAIL the image of record's mode changed"; rc=1; }
	zip_image "$d" amix-1.1-k30-4g; [ "$(sha256sum < "$d/amix-1.1-k30-4g.zip")" = "$s1" ] || { echo "  FAIL zip_image is not reproducible"; rc=1; }
	( cd "$d" && rm -f amix-1.1-k30-4g.zip && zip -q amix-1.1-k30-4g.zip amix-1.1-k30-4g.img )
	check_zip "$d" amix-1.1-k30-4g > /dev/null && { echo "  FAIL check_zip passed a read-only entry"; rc=1; }
	chmod u+w "$d/amix-1.1-k30-4g.img"; rm -rf "${d:?}"
	[ "$rc" = 0 ] && echo "release-files --selftest: PASS" || echo "release-files --selftest: FAIL"
	exit $rc
fi
IMG= MEDIA=()
while [ $# -gt 0 ]; do
	case "$1" in
	--images) IMG="$2"; shift 2 ;;
	--media) MEDIA+=("$2"); shift 2 ;;
	--kind) case "$2" in 4g|ide-2g|buddha-2g) KIND=$2 ;; *) echo "release-files: --kind 4g|ide-2g|buddha-2g" >&2; exit 2 ;; esac; shift 2 ;;
	--version) case "$2" in [0-9]*.[0-9]*) VER=$2 ;; *) echo "release-files: --version N.N[.N]" >&2; exit 2 ;; esac; shift 2 ;;
	*) sed -n '2,15p' "$0"; exit 2 ;;
	esac
done
[ -d "$IMG" ] || { echo "release-files: --images DIR is required" >&2; exit 2; }
[ -x "$RC" ] && [ -n "${PRIVACY_PATTERNS:-}" ] && [ -f "$PRIVACY_PATTERNS" ] \
	|| { echo "release-files: needs $RC and \$PRIVACY_PATTERNS (the bench's local names)" >&2; exit 2; }
command -v zip >/dev/null && command -v zipinfo >/dev/null && command -v unzip >/dev/null \
	|| { echo "release-files: zip, zipinfo and unzip are required" >&2; exit 2; }
CAP=$((2 * 1024 * 1024 * 1024))
R="$IMG/RELEASE-CHECK.txt"
bad=0
say() { echo "$*" | tee -a "$R"; }
: > "$R"
say "# release files, $(date -u +%Y-%m-%dT%H:%M:%SZ), tools/release-files.sh"
if _m=$(missing_lines "$IMG"); then :; else
	say "FAIL no image of the line(s): $(echo $_m): stop"; say "release-files: FAILED"; exit 1
fi
declare -a _mdirs=()
for m in "${MEDIA[@]+"${MEDIA[@]}"}"; do _mdirs+=("$(dirname "$m")"/*); done
if _h=$(not_release_files "$IMG"/* "${_mdirs[@]+"${_mdirs[@]}"}" "${MEDIA[@]+"${MEDIA[@]}"}"); then :; else
	say "FAIL not release files, a raw k30 image is a bench medium: $_h"; bad=1
fi
for img in "$IMG"/amix-"$VER"-k??-"$KIND".img; do
	[ -f "$img" ] || continue
	b="$(basename "$img" .img)" z="$IMG/$b.zip"
	zip_image "$IMG" "$b" || { say "FAIL $b.zip: zip failed"; bad=1; continue; }
	zs=$(stat -c %s "$z")
	n=$(zipinfo -1 "$z" | wc -l)
	z64=$(zipinfo -v "$z" | grep -ci 'zip64')
	unzip -tq "$z" > /dev/null 2>&1; ut=$?
	v=ok
	[ "$n" = 1 ] && [ "$(zipinfo -1 "$z")" = "$b.img" ] || { v="FAIL (not exactly $b.img inside)"; bad=1; }
	[ "$z64" = 0 ] || { v="FAIL (zip64 in zipinfo -v: $z64 line(s))"; bad=1; }
	[ "$zs" -lt "$CAP" ] || { v="FAIL ($zs bytes: not under 2 GiB)"; bad=1; }
	[ "$ut" = 0 ] || { v="FAIL (unzip -t rc $ut)"; bad=1; }
	cz=$(check_zip "$IMG" "$b") || { v="FAIL ($(echo $cz))"; bad=1; }
	say "zip $b.zip: $zs bytes ($(awk -v a="$zs" 'BEGIN { printf "%.1f", a / 1048576 }') MiB) holding $b.img $(stat -c %s "$img") bytes; zip64 lines in zipinfo -v: $z64; unzip -t rc $ut; unzipped: writable, the same bytes: $v"
done
( cd "$IMG" && sha256sum amix-"$VER"-k??-"$KIND".zip amix-"$VER"-k??-"$KIND".img > SHA256SUMS ) || { say "FAIL SHA256SUMS"; bad=1; }
say "# SHA256SUMS"
cat "$IMG/SHA256SUMS" | tee -a "$R"
say "# content check"
imgs=("$IMG"/amix-"$VER"-k??-"$KIND".img)
for m in "${MEDIA[@]+"${MEDIA[@]}"}"; do
	[ -f "$m" ] || { say "FAIL $m: no such file"; bad=1; continue; }
	if [ -f "$m.sha256" ]; then
		( cd "$(dirname "$m")" && sha256sum -c --quiet "$(basename "$m").sha256" ) > /dev/null 2>&1 \
			&& say "sha256 $(basename "$m"): matches its .sha256" || { say "FAIL $(basename "$m"): its .sha256 does not match"; bad=1; }
	fi
	say "medium $(basename "$m"): $(stat -c %s "$m") bytes, sha256 $(sha256sum < "$m" | cut -c1-64)"
done
python3 "$RC" --rom-register "${ROM_MANIFEST:?release-files: ROM_MANIFEST names the ROM register}" --private-patterns "$PRIVACY_PATTERNS" \
	"${imgs[@]}" "${MEDIA[@]+"${MEDIA[@]}"}" 2>&1 | tee -a "$R"
[ "${PIPESTATUS[0]}" = 0 ] || bad=1
bash "$here/medium-address-check.sh" "${imgs[@]}" "${MEDIA[@]+"${MEDIA[@]}"}" 2>&1 | tee -a "$R"
[ "${PIPESTATUS[0]}" = 0 ] || bad=1
python3 "$here/public-text-check.py" --disc "${imgs[@]}" "${MEDIA[@]+"${MEDIA[@]}"}" 2>&1 | tee -a "$R"
[ "${PIPESTATUS[0]}" = 0 ] || bad=1
# the images' README is the kind's own: build-preinstalled.sh writes README.txt for 4g, README-<kind>.txt otherwise
RDM=README.txt; [ "$KIND" = 4g ] || RDM=README-$KIND.txt
bash "$here/sidecar-path-check.sh" "$IMG"/*.MANIFEST "$IMG/$RDM" "$IMG"/SHA256SUMS "$R" 2>&1 | tee -a "$R"
[ "${PIPESTATUS[0]}" = 0 ] || bad=1
say "release-files: $( [ $bad = 0 ] && echo 'ALL CLEAN' || echo 'FAILED')"
exit $bad
