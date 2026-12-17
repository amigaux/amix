# compat.sh -- COMPAT (package.sh): the libc calls Amix lacks, from one
# shared source directory, compat/, as an archive of the package's own.
# Sourced by pkgbuild.sh only when COMPAT is set, never executed.
#
# MIT licence, see LICENSE at the top of the repository.
#
#   amix_compat_build   compiles the listed calls, and the calls those use,
#                       into $BUILD/amix-compat/libcompat.a, one member a
#                       call, and sets
#                         AMIX_COMPAT_LIB       the archive, and the -l words
#                                               its members need after it
#                         AMIX_COMPAT_CPPFLAGS  -isystem of the header overlay
#                       STYLE=configure puts them in LIBS and CPPFLAGS by
#                       itself; the other styles' recipes use them.
#   amix_compat_payload after the stage: every listed call is in a staged
#                       program or shared library, or a staged static
#                       library calls it; none that keeps state is in a
#                       shared library, no static library holds a call's
#                       code, and the notices file is staged with its
#                       prototype lines (PROTO then names the copy) when a
#                       binary holds one; $BUILD/compat-left names what the
#                       static libraries leave to the programs that link them
#   amix_compat_records the lines of BUILD.txt
#   amix_compat_deps_note  before the build: what the static libraries of
#                       BUILD_DEPENDS leave to the program that links them
#   amix_compat_link_hint LOG...  after a failed build: a link that misses a
#                       call COMPAT has, and what to do
#
# A static library ships no call's code: its objects call the function, and
# the program that links the archive holds it, from its own COMPAT. So one
# copy is in each program however many libraries call it, a call that keeps
# state is the program's alone, and COMPAT-NOTICES ships with the code.
#
# Every member's object carries a local absolute symbol, amix_compat_<call>
# (as --defsym): it takes no byte of the program and goes with the symbol
# table when the binary is stripped, and before that it says which of the
# calls a binary really holds, whoever else defines a function of that name.

case "${0##*/}" in
compat.sh)
	echo "[FAIL] compat.sh is sourced (by pkgbuild.sh), not executed" >&2
	exit 1
	;;
esac

amix_compat_meta() { python3 -I "$PKGDIR/compatmeta" "$@"; }

amix_compat_build() {
	_cb_d=$BUILD/amix-compat _cb_src=$COMMON/compat
	COMPAT=$(echo $COMPAT | tr ',' ' ')     # as pkgmeta splits it
	rm -rf "${_cb_d:?}"; mkdir -p "$_cb_d/include"
	AMIX_COMPAT_CALLS=$(amix_compat_meta closure --dir "$_cb_src" $COMPAT) || return 1
	amix_compat_meta view --dir "$_cb_src" -o "$_cb_d/include" $AMIX_COMPAT_CALLS || return 1
	AMIX_COMPAT_CPPFLAGS="-isystem $_cb_d/include"
	_cb_flags="$AMIX_CFLAGS -Wall -Werror -include $AMIX_GCC14_DECLS $AMIX_COMPAT_CPPFLAGS"
	# in a shared library the calls are its own, not the program's
	[ "$VARIANT" != shared ] || _cb_flags="$_cb_flags -fPIC -fvisibility=hidden"
	_cb_log=$BUILD/amix-compat.log _cb_o=
	: > "$_cb_log"
	for _cb_c in $AMIX_COMPAT_CALLS; do
		_cb_l="$CC $_cb_flags -Wa,--defsym,amix_compat_$_cb_c=1 -c $_cb_src/$_cb_c.c -o $_cb_d/$_cb_c.o"
		echo "$_cb_l" >> "$_cb_log"
		$_cb_l >> "$_cb_log" 2>&1 || {
			echo "[FAIL] COMPAT: $_cb_c did not compile; see $_cb_log" >&2
			tail -20 "$_cb_log" >&2
			return 1
		}
		# what the header says it defines is what the object defines
		_cb_has=$("$NM" --defined-only "$_cb_d/$_cb_c.o" | awk '$2 ~ /^[A-Z]$/ { print $3 }' | LC_ALL=C sort | tr '\n' ' ')
		_cb_says=$(amix_compat_meta field --dir "$_cb_src" Defines "$_cb_c" | LC_ALL=C sort | tr '\n' ' ')
		[ "$_cb_has" = "$_cb_says" ] || {
			echo "[FAIL] COMPAT: compat/$_cb_c.c defines $_cb_has, its Defines line says $_cb_says" >&2
			return 1
		}
		_cb_o="$_cb_o $_cb_d/$_cb_c.o"
	done
	amix_gate_g14_strict "$_cb_log" || return 1
	$AR rcD "$_cb_d/libcompat.a" $_cb_o && $RANLIB -D "$_cb_d/libcompat.a" || return 1
	_cb_needs=$(amix_compat_meta field --dir "$_cb_src" Needs $AMIX_COMPAT_CALLS | tr '\n' ' ')
	AMIX_COMPAT_LIB="$_cb_d/libcompat.a${_cb_needs:+ ${_cb_needs% }}"
	export AMIX_COMPAT_LIB AMIX_COMPAT_CPPFLAGS
	echo "  COMPAT ok  $(echo $AMIX_COMPAT_CALLS | wc -w) call(s) in libcompat.a: $(echo $AMIX_COMPAT_CALLS)"
	unset _cb_d _cb_src _cb_flags _cb_log _cb_o _cb_c _cb_l _cb_has _cb_says _cb_needs
}

# amix_compat_archives DIR: the static libraries under DIR (ar archives)
amix_compat_archives() {
	find "$1" -type f -name '*.a' | LC_ALL=C sort | while read -r _ca_f; do
		[ "$(head -c 8 "$_ca_f")" != '!<arch>' ] || echo "$_ca_f"
	done
}

amix_compat_payload() {
	_cp_seen=" " _cp_used=" " _cp_bad= AMIX_COMPAT_PRINTF_IN=
	_cp_state=$(amix_compat_meta programs-only --dir "$COMMON/compat" $AMIX_COMPAT_CALLS | tr '\n' ' ') || return 1
	for _cp_b in $(amix_gate_elfs "$DEST"); do
		_cp_t=$(od -An -tx1 -j16 -N2 "$_cp_b" | tr -d ' ')
		case $_cp_t in 0002|0003) ;; *) continue ;; esac
		_cp_in=$("$NM" "$_cp_b" 2>/dev/null | sed -n 's/^[0-9a-f]* a amix_compat_//p' | LC_ALL=C sort -u | tr '\n' ' ')
		[ -n "$_cp_in" ] || continue
		echo "  COMPAT in  ${_cp_b#"$DEST"}: $_cp_in"
		case " $_cp_in" in *" printf "*) AMIX_COMPAT_PRINTF_IN="$AMIX_COMPAT_PRINTF_IN $_cp_b" ;; esac
		for _cp_c in $_cp_in; do
			case $_cp_seen in *" $_cp_c "*) ;; *) _cp_seen="$_cp_seen$_cp_c " ;; esac
			case $_cp_used in *" $_cp_c "*) ;; *) _cp_used="$_cp_used$_cp_c " ;; esac
			[ $_cp_t = 0003 ] || continue
			case " $_cp_state" in *" $_cp_c "*)
				echo "[FAIL] COMPAT: ${_cp_b#"$DEST"} is a shared library and holds $_cp_c, which is for programs only" >&2
				_cp_bad=1 ;;
			esac
		done
	done
	# static libraries: a member that calls a listed call leaves it to the
	# program that links the archive; a member that holds one is refused
	rm -f "$BUILD/compat-left"
	for _cp_a in $(amix_compat_archives "$DEST"); do
		_cp_in=$("$NM" "$_cp_a" 2>/dev/null | sed -n 's/^[0-9a-f]* a amix_compat_//p' | LC_ALL=C sort -u | tr '\n' ' ')
		[ -z "$_cp_in" ] || {
			echo "[FAIL] COMPAT: ${_cp_a#"$DEST"} is a static library and holds the code of ${_cp_in% }: a" >&2
			echo "       static library only calls them, and the program that links it lists them in its" >&2
			echo "       COMPAT; build the archive without \$AMIX_COMPAT_LIB's members" >&2
			_cp_bad=1 _cp_used="$_cp_used$_cp_in"
			continue
		}
		_cp_u=" $("$NM" -u "$_cp_a" 2>/dev/null | awk '$1 == "U" { print $2 }' | LC_ALL=C sort -u | tr '\n' ' ')"
		_cp_left=
		for _cp_c in $COMPAT; do
			for _cp_s in $(amix_compat_meta field --dir "$COMMON/compat" Defines "$_cp_c"); do
				case $_cp_u in *" $_cp_s "*) _cp_left="$_cp_left $_cp_c"; break ;; esac
			done
		done
		[ -n "$_cp_left" ] || continue
		echo "  COMPAT left ${_cp_a#"$DEST"}:$_cp_left (the program that links it lists them)"
		for _cp_c in $_cp_left; do
			echo "$_cp_c ${_cp_a#"$DEST"}" >> "$BUILD/compat-left"
			case $_cp_used in *" $_cp_c "*) ;; *) _cp_used="$_cp_used$_cp_c " ;; esac
		done
	done
	for _cp_c in $COMPAT; do
		case $_cp_used in *" $_cp_c "*) ;; *)
			echo "[FAIL] COMPAT lists $_cp_c, but no staged program or shared library holds it, nor does a" >&2
			echo "       static library call it: the build does not call it (drop it from COMPAT), links" >&2
			echo "       without \$AMIX_COMPAT_LIB, or strips before the stage" >&2
			_cp_bad=1 ;;
		esac
	done
	[ -z "$_cp_bad" ] || return 1
	# a package whose static libraries only call them holds no code: no notices
	if [ "$_cp_seen" = " " ]; then
		echo "  COMPAT notices: none, no staged binary holds a call"
		unset _cp_seen _cp_used _cp_bad _cp_state _cp_b _cp_t _cp_in _cp_c _cp_a _cp_u _cp_s _cp_left
		return 0
	fi
	# the notices: what the payload holds, not only what was listed
	_cp_f=/opt/amix/doc/$NAME/COMPAT-NOTICES
	[ ! -e "$DEST$_cp_f" ] || { echo "[FAIL] COMPAT: the stage hook staged $_cp_f, which the driver writes" >&2; return 1; }
	mkdir -p "$DEST/opt/amix/doc/$NAME"
	amix_compat_meta notices --dir "$COMMON/compat" $_cp_seen > "$DEST$_cp_f" || return 1
	# and its prototype lines, in a copy
	awk -v n="$NAME" -v f="$_cp_f" '
		{ print }
		$1 ~ /^[fdvesl]$/ && NF >= 3 { p = $3; sub(/=.*$/, "", p); have[p] }
		END {
			k = split("/opt /opt/amix /opt/amix/doc /opt/amix/doc/" n, d, " ")
			for (i = 1; i <= k; i++) if (!(d[i] in have)) print "d none " d[i] " 0755 root sys"
			if (!(f in have)) print "f none " f " 0644 root sys"
		}' "$PROTO" > "$BUILD/prototype.compat" || return 1
	PROTO=$BUILD/prototype.compat
	echo "  COMPAT notices $_cp_f:$(echo " $_cp_seen" | tr -s ' ')"
	unset _cp_seen _cp_used _cp_bad _cp_state _cp_b _cp_t _cp_in _cp_c _cp_f _cp_a _cp_u _cp_s _cp_left
}

amix_compat_records() {
	amix_compat_meta records --dir "$COMMON/compat" $COMPAT | sed 's/^/compat /'
}

# amix_compat_deps_note: the calls the static libraries of BUILD_DEPENDS leave
# to the program that links them (each dependency's $BUILD/compat-left), and
# which of them this recipe's COMPAT does not list. A note only: a program that
# links none of the members that call one does not need it, and COMPAT refuses
# a call nothing holds
amix_compat_deps_note() {
	for _cd_p in $BUILD_DEPENDS; do
		_cd_f=$(dep_tree "$_cd_p")/compat-left
		[ -s "$_cd_f" ] || continue
		_cd_c=$(awk '{ print $1 }' "$_cd_f" | LC_ALL=C sort -u | tr '\n' ' ')
		_cd_n=
		for _cd_x in $_cd_c; do
			case " $COMPAT " in *" $_cd_x "*) ;; *) _cd_n="$_cd_n $_cd_x" ;; esac
		done
		echo "  COMPAT from $_cd_p: its static libraries call ${_cd_c% }${_cd_n:+; not in COMPAT:$_cd_n (list those a program here links)}"
	done
	unset _cd_p _cd_f _cd_c _cd_n _cd_x
}

# amix_compat_link_hint LOG...: after a failed configure or build, each
# undefined reference to a symbol a COMPAT member defines, with the remedy:
# list the call, or put the archive last. Says nothing when there is none
amix_compat_link_hint() {
	_ch_s=$(cat "$@" 2>/dev/null | LC_ALL=C grep -o 'undefined reference to .*' |
		LC_ALL=C sed 's/^undefined reference to [^A-Za-z_]*//; s/[^A-Za-z0-9_].*$//' | LC_ALL=C sort -u | tr '\n' ' ')
	[ -n "$_ch_s" ] || return 0
	amix_compat_meta defined-by --dir "$COMMON/compat" $_ch_s | while read -r _ch_y _ch_c; do
		_ch_from=
		for _ch_p in $BUILD_DEPENDS; do
			_ch_f=$(dep_tree "$_ch_p")/compat-left
			[ -s "$_ch_f" ] || continue
			_ch_a=$(awk -v c="$_ch_c" '$1 == c { printf "%s%s", s, $2; s = " " }' "$_ch_f")
			[ -z "$_ch_a" ] || _ch_from="$_ch_from $_ch_p ($_ch_a)"
		done
		case " $COMPAT " in
		*" $_ch_c "*)
			echo "[FAIL] the link needs $_ch_y, which COMPAT's $_ch_c defines, but \$AMIX_COMPAT_LIB is not on" >&2
			echo "       that link line after what calls it: put \$AMIX_COMPAT_LIB last on the link line" >&2
			;;
		*)
			echo "[FAIL] the link needs $_ch_y, which Amix's libc lacks: add $_ch_c to COMPAT in package.sh" >&2
			echo "       (TOOLCHAIN=gcc14) and put \$AMIX_COMPAT_LIB last on the link line" >&2
			;;
		esac
		[ -z "$_ch_from" ] ||
			echo "       $_ch_y is called from the static library of$_ch_from, which leaves it to the program" >&2
	done
	unset _ch_s _ch_y _ch_c _ch_from _ch_p _ch_f _ch_a
}
