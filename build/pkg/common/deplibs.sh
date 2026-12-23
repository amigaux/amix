# deplibs.sh: link a BUILD_DEPENDS package's staged shared libraries.
#
# MIT licence, see LICENSE at the top of the repository.
#
# A staged lib<name>.so names the box's path (/opt/amix/lib/libfoo.so.1 as
# the house layout has it), so in the build it points nowhere, and ld, which
# skips it, takes lib<name>.a from the same directory without a word: a
# recipe that meant to link the shared library gets the static one. A hook
# calls
#
#     amix_dep_shlibs [--for <box path>]... <package> <box path of a library>...
#
# for each shared library of a BUILD_DEPENDS package it links. The library is
# the file the package's tree (dep_tree) stages at that path, its links
# followed inside the tree; it must be a shared object whose SONAME is the
# path's last part. Its SONAME and lib<name>.so link to it from one link
# directory of this build, which holds no archive, and the build must record
# it: after the stage each --for payload path, or without --for at least one
# ELF of the payload, must list the SONAME as NEEDED, or the build fails.
# A library the tree does not stage fails the call.
#
# After the call:
#   AMIX_DEPLIBS_DIR      the link directory ($BUILD/deplibs)
#   AMIX_DEPLIBS_LDFLAGS  -L of it: put it before any -L of the package's own
#                         lib directory, which holds the .a
#   AMIX_DEPLIBS_RPATH    -Wl,-rpath,<the libraries' directories on the box>,
#                         for a recipe that sets no RPATH of its own
#   AMIX_DEPLIBS_RPATH_LINK  -Wl,-rpath-link of it, for a link that names a
#                         library but not the libraries that one needs; not
#                         in LDFLAGS by default, since a program that records
#                         its link line (wget's version text) would carry the
#                         build path, which the package step refuses
# The build's list of wanted NEEDED entries is $BUILD/deplibs.want, one
# `<SONAME> <payload path or *> <package>' line each; amix_gate_deplibs
# reads it.

# _amix_tree_file <root> <path>: the regular file <path> is inside <root>, its
# links followed with <root> as /; nothing and status 1 when there is none
_amix_tree_file() {
	python3 -I - "$1" "$2" <<'PY'
import os, sys
root, path = sys.argv[1], sys.argv[2]
if not path.startswith("/"):
    sys.exit(1)
parts, cur, hops = [q for q in path.split("/") if q], "", 0
while parts:
    q = parts.pop(0)
    if q == ".":
        continue
    if q == "..":
        cur = cur.rsplit("/", 1)[0]
        continue
    if os.path.islink(root + cur + "/" + q):
        hops += 1
        if hops > 40:
            sys.exit(1)
        t = os.readlink(root + cur + "/" + q)
        if t.startswith("/"):
            cur = ""
        parts = [x for x in t.split("/") if x] + parts
        continue
    cur += "/" + q
if not os.path.isfile(root + cur) or os.path.islink(root + cur):
    sys.exit(1)
print(root + cur)
PY
}

# _amix_elf_type <file>: 2 for an ELF executable, 3 for a shared object, else
# nothing (e_type in the file's own byte order)
_amix_elf_type() {
	[ "$(head -c4 "$1" 2>/dev/null | od -An -c | tr -d ' ')" = '177ELF' ] || return 0
	case "$(od -An -tx1 -j5 -N1 "$1" | tr -d ' ')$(od -An -tx1 -j16 -N2 "$1" | tr -d ' ')" in
	010200|020002) echo 2 ;;
	010300|020003) echo 3 ;;
	esac
}

amix_dep_shlibs() {
	_dl_for=
	while [ $# -gt 0 ]; do
		case $1 in
		--for)
			case ${2:-} in
			/*) _dl_for="$_dl_for $2"; shift 2 ;;
			*) echo "[FAIL] amix_dep_shlibs: --for takes a payload path, /opt/amix/bin/<name>" >&2; return 1 ;;
			esac ;;
		*) break ;;
		esac
	done
	[ $# -ge 2 ] || {
		echo "[FAIL] amix_dep_shlibs: usage: amix_dep_shlibs [--for <box path>]... <package> <box path of a library>..." >&2
		return 1; }
	_dl_pkg=$1; shift
	case " $BUILD_DEPENDS " in
	*" $_dl_pkg "*) ;;
	*) echo "[FAIL] amix_dep_shlibs: $_dl_pkg is not in BUILD_DEPENDS ($BUILD_DEPENDS)" >&2; return 1 ;;
	esac
	_dl_t=$(dep_tree "$_dl_pkg") || return 1
	AMIX_DEPLIBS_DIR=$BUILD/deplibs
	mkdir -p "$AMIX_DEPLIBS_DIR" || return 1
	for _dl_p; do
		case $_dl_p in
		/*/*.so.*) ;;
		*) echo "[FAIL] amix_dep_shlibs: $_dl_p: the box path of a shared library, /opt/amix/lib/lib<name>.so.<N>" >&2; return 1 ;;
		esac
		_dl_f=$(_amix_tree_file "$_dl_t/dest" "$_dl_p") || {
			echo "[FAIL] amix_dep_shlibs: ${_dl_t##*/} stages no shared library $_dl_p (in $_dl_t/dest);" >&2
			echo "       a link would take its static archive instead" >&2
			return 1; }
		_dl_so=$("$READELF" -d "$_dl_f" 2>/dev/null | sed -n 's/.*(SONAME).*\[\([^]]*\)\].*/\1/p')
		[ "$(_amix_elf_type "$_dl_f")" = 3 ] && [ "$_dl_so" = "${_dl_p##*/}" ] || {
			echo "[FAIL] amix_dep_shlibs: $_dl_p of ${_dl_t##*/} is not a shared object named ${_dl_p##*/} (SONAME '${_dl_so}')" >&2
			return 1; }
		ln -sf "$_dl_f" "$AMIX_DEPLIBS_DIR/$_dl_so"
		ln -sf "$_dl_f" "$AMIX_DEPLIBS_DIR/${_dl_so%%.so.*}.so"
		if [ -z "$_dl_for" ]; then
			echo "$_dl_so * $_dl_pkg" >> "$BUILD/deplibs.want"
		fi
		for _dl_w in $_dl_for; do
			echo "$_dl_so $_dl_w $_dl_pkg" >> "$BUILD/deplibs.want"
		done
		echo "${_dl_p%/*}" >> "$BUILD/deplibs.rpath"
		echo "  DEPLIBS $_dl_pkg: $_dl_so -> ${_dl_f#"$AMIX_BUILD_ROOT/"}${_dl_for:+ (NEEDED by$_dl_for)}"
	done
	AMIX_DEPLIBS_LDFLAGS="-L$AMIX_DEPLIBS_DIR"
	AMIX_DEPLIBS_RPATH_LINK="-Wl,-rpath-link,$AMIX_DEPLIBS_DIR"
	AMIX_DEPLIBS_RPATH="-Wl,-rpath,$(awk '!seen[$0]++' "$BUILD/deplibs.rpath" | paste -sd: -)"
	export AMIX_DEPLIBS_DIR AMIX_DEPLIBS_LDFLAGS AMIX_DEPLIBS_RPATH AMIX_DEPLIBS_RPATH_LINK
	unset _dl_for _dl_pkg _dl_t _dl_p _dl_f _dl_so _dl_w
}

# amix_gate_deplibs <dest>: every line of $BUILD/deplibs.want holds: the
# payload path's ELF, or with `*' one ELF of the payload (an executable or a
# shared object), lists the SONAME as NEEDED. Status 1 with a line each when
# one does not.
amix_gate_deplibs() {
	_dg_bad=0
	[ -s "$BUILD/deplibs.want" ] || return 0
	_dg_all=$(cd "$1" && find . -type f | LC_ALL=C sort | while read -r _dg_f; do
		[ -z "$(_amix_elf_type "$_dg_f")" ] || echo "${_dg_f#.}"
	done)
	while read -r _dg_so _dg_w _dg_pkg; do
		if [ "$_dg_w" = '*' ]; then
			_dg_by=
			for _dg_f in $_dg_all; do
				"$READELF" -d "$1$_dg_f" 2>/dev/null | grep -F "(NEEDED)" | grep -F "[$_dg_so]" >/dev/null &&
					{ _dg_by=$_dg_f; break; }
			done
			if [ -n "$_dg_by" ]; then
				echo "  DEPLIBS ok  $_dg_so ($_dg_pkg): NEEDED by $_dg_by"
			else
				echo "  DEPLIBS FAIL $_dg_so ($_dg_pkg): no ELF of the payload lists it as NEEDED: the link took the static archive, or not the library" >&2
				_dg_bad=1
			fi
		elif [ ! -f "$1$_dg_w" ]; then
			echo "  DEPLIBS FAIL $_dg_so ($_dg_pkg): --for $_dg_w is not in the payload" >&2
			_dg_bad=1
		elif "$READELF" -d "$1$_dg_w" 2>/dev/null | grep -F "(NEEDED)" | grep -F "[$_dg_so]" >/dev/null; then
			echo "  DEPLIBS ok  $_dg_so ($_dg_pkg): NEEDED by $_dg_w"
		else
			echo "  DEPLIBS FAIL $_dg_so ($_dg_pkg): $_dg_w does not list it as NEEDED: the link took the static archive, or not the library" >&2
			_dg_bad=1
		fi
	done < "$BUILD/deplibs.want"
	[ $_dg_bad -eq 0 ] || echo "       \$AMIX_DEPLIBS_LDFLAGS goes before any -L of the package's own lib directory" >&2
	unset _dg_all _dg_f _dg_so _dg_w _dg_pkg _dg_by
	return $_dg_bad
}
