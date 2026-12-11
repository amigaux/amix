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
#                       program or library, none that keeps state is in a
#                       shared library, and the notices file is staged with
#                       its prototype lines (PROTO then names the copy)
#   amix_compat_records the lines of BUILD.txt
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

amix_compat_payload() {
	_cp_seen=" " _cp_bad= AMIX_COMPAT_PRINTF_IN=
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
			[ $_cp_t = 0003 ] || continue
			case " $_cp_state" in *" $_cp_c "*)
				echo "[FAIL] COMPAT: ${_cp_b#"$DEST"} is a shared library and holds $_cp_c, which is for programs only" >&2
				_cp_bad=1 ;;
			esac
		done
	done
	for _cp_c in $COMPAT; do
		case $_cp_seen in *" $_cp_c "*) ;; *)
			echo "[FAIL] COMPAT lists $_cp_c, but no staged program or shared library holds it: the build" >&2
			echo "       does not call it (drop it from COMPAT), links without \$AMIX_COMPAT_LIB, or" >&2
			echo "       strips before the stage" >&2
			_cp_bad=1 ;;
		esac
	done
	[ -z "$_cp_bad" ] || return 1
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
	unset _cp_seen _cp_bad _cp_state _cp_b _cp_t _cp_in _cp_c _cp_f
}

amix_compat_records() {
	amix_compat_meta records --dir "$COMMON/compat" $COMPAT | sed 's/^/compat /'
}
