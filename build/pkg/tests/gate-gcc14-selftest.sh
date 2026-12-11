#!/bin/sh
#
# gate-gcc14-selftest.sh -- prove the TOOLCHAIN=gcc14 gates can FAIL.
#
#     sh build/pkg/tests/gate-gcc14-selftest.sh
#
# The gcc14 counterpart of gate060-selftest.sh (which stays the period
# toolchain's).  Builds small probes with gcc14-cross-amix and checks that:
#   - the 68060 gate (awk scanner, check-68060-safe.py, scan060-g14.py with
#     scan060.py cross-examined) rejects -m68020 code -- a 64-bit multiply in
#     an executable, an archive and their directory -- and passes the same
#     source built with the recipe flags;
#   - amix_pkgroll refuses an unsafe payload, and the datastream gate alone
#     (tree gate stubbed out) refuses and removes the .pkg;
#   - the NEEDED gate rejects a host path in DT_NEEDED, passes a path that
#     is the SONAME of the sysroot library there (libscreen.so);
#   - the ll-printf gate rejects printf("%lld") and accepts it once reviewed;
#   - the FPU gate rejects the 040/060-only FPU forms -mcpu=68060 emits (an
#     executable, an archive, and amix_pkgroll's payload) and passes the same
#     source built with the recipe flags (-m68020-60);
#   - scan060-g14.py sizes the mask-, entry- and compare-interleaved-bounded
#     switch tables of perl 5.8.9, and still catches a movep after each
#   - scan060-g14.py sizes a switch table dispatched through %a6 (objdump's
#     %fp; GCC 14 -O2 uses it as a general register) and one bound-checked
#     against a memory operand, instead of reading them as code, and still
#     reports a real movep after either;
#   - scan060-g14.py sizes two bound forms of the toolchain's libstdc++.a
#     (the ways into a masked dispatch block; a bound branch after another
#     conditional branch, the table read through an address register set to
#     it) and still refuses each with the bound widened, moved or removed;
#   - scan060-g14.py sizes the second of them position-independent, as in
#     the shared libstdc++.so.6 (the table's address from a GOT slot
#     relocated to it, %a5 the GOT), and refuses it with no bound, a slot to
#     another address, %a5 not the GOT, or the base rewritten;
#   - scan060-g14.py sizes a constant-index table whose cases all lie before
#     the dispatch, still catches a movep just after it, and refuses an entry
#     inside an instruction or outside the function;
#   - scan060-g14.py sizes byte-, bit-field-, bias- and constant-indexed
#     tables read through an address register set to them, and refuses one
#     whose register holds another address, is written after, or has no bound;
#   - scan060-g14.py takes no byte or word and as a bound on a long index;
#   - scan060-g14.py sizes a table read through an address register set to
#     it far back, across a loop or a call, and refuses one with %a0 across a
#     call, another address on one path, or a write after the set;
#   - scan060-g14.py sizes a table with one instruction between its load and
#     the jmp by the trusted-by-shape rule, and refuses one that writes the
#     index, two, a call, and a branch landing there;
#   - the D4 gate reads scan060.py's hits in a shared object (short
#     addresses), refuses a hit file that lost hit lines, and still fails a
#     real movep in a shared object;
#   - the D4 gate explains a scan060.py hit inside an instruction of the
#     re-synced listing as a decode out of sync, not one at an instruction
#     start;
#   - the awk scanner drops a hit inside scan060-g14.py's data ranges (a
#     cas2 in libelf.a's xlate.o pointer table), and the D4 gate still fails
#     a real cas2 and 64-bit mulsl in code;
#   - scan060-g14.py takes a data object in .text as data and catches a real
#     64-bit mulsl after it, where objdump -d's hex dump would hide it, and
#     decodes only the executable sections of an unstripped shared library
#     (its .debug_* sections at address 0 are not code);
#   - amix-env.sh refuses gcc14 for a recipe that has not opted in;
#   - the toolchain pin refuses a prefix that is not the pinned one, and the
#     return-value ABI self-check (pointer in %a0 and %d0, struct via %a0)
#     passes the pinned compiler and rejects the pre-fix one;
#   - dlm-src.sh's check before amix-dlm's box builds (kbootset, modadmin)
#     uses the same pins: it refuses that prefix and passes the real one;
#   - fold-mem-offsets stays off: -fno-fold-mem-offsets reaches cc1 and
#     cc1plus, and specs without it or flags asking for it are refused;
#   - -mno-strict-align is enforced: amix-env.sh
#     refuses flags without it or ending in -mstrict-align, the -S probe
#     rejects a compiler that still splits an unaligned load, and
#     amix_gate_g14_strict rejects make-log compile lines without it.
# Exit 0 only if every check holds.

set -e

HERE=$(cd "$(dirname "$0")" && pwd)
AMIX_TOP=$(cd "$HERE/../../.." && pwd)
. "$AMIX_TOP/build/pkg/layout.sh"
export SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH:-1793303717}	# the roll stamps every time with it
export AMIX_PREFIX=/opt/amix

T=$(mktemp -d "${TMPDIR:-/tmp}/gate-g14.XXXXXX")
trap 'rm -rf "$T"' EXIT

fail() { echo "gate-gcc14-selftest: FAIL -- $*" >&2; exit 1; }
n=0
ok() { n=$((n + 1)); echo "  ok $n  $*"; }

if (TOOLCHAIN=gcc14; export TOOLCHAIN; unset AMIX_RECIPE_TOOLCHAINS; . "$AMIX_PKG_COMMON/amix-env.sh") >/dev/null 2>&1; then
	fail "amix-env.sh accepted TOOLCHAIN=gcc14 for a recipe that did not opt in"
fi
ok "amix-env.sh refuses gcc14 unless the recipe declares it"

TOOLCHAIN=gcc14
AMIX_RECIPE_TOOLCHAINS="period gcc14"
export TOOLCHAIN
. "$AMIX_PKG_COMMON/amix-env.sh"
. "$AMIX_PKG_COMMON/gates.sh"
. "$AMIX_PKG_COMMON/pkgroll.sh"
[ "$AMIX_TOOLCHAIN" = gcc14 ] || fail "AMIX_TOOLCHAIN is '$AMIX_TOOLCHAIN'"
ok "amix-env.sh selected gcc14: $AMIX_GCC14_CC, sysroot $AMIX_SYSROOT"

amix_gate_d4_selftest "$T/st" || fail "amix_gate_d4_selftest"
ok "amix_gate_d4_selftest (gcc14)"

cat > "$T/prog.c" <<'EOF'
long long bad(long a, long *p) { return (long long)a * *p; }
unsigned imm(unsigned x) { return x / 10; }
int main(int argc, char **argv) { long v = argc; return (int)(bad(argc, &v) + imm(argc)); }
EOF
cat > "$T/lib.c" <<'EOF'
unsigned per_mille(unsigned x) { return x % 1000; }
EOF
build() {	# build <cpu flags> <dir>
	mkdir -p "$2"
	$CC $1 -O2 -o "$2/prog" "$T/prog.c"
	$CC $1 -O2 -c "$T/lib.c" -o "$2/lib.o"
	"$AR" rc "$2/liblib.a" "$2/lib.o"; rm -f "$2/lib.o"
}
build -m68020 "$T/keep"
build "$AMIX_ARCH_FLAGS" "$T/expand"

for f in "$T/keep/prog" "$T/keep/liblib.a" "$T/keep"; do
	if amix_gate_d4 "$f" >/dev/null 2>&1; then fail "amix_gate_d4 passed $f"; fi
done
ok "amix_gate_d4 rejects a -m68020 executable, archive, and their directory"
for f in "$T/expand/prog" "$T/expand/liblib.a" "$T/expand"; do
	amix_gate_d4 "$f" >/dev/null 2>&1 || fail "amix_gate_d4 rejected $f"
done
ok "amix_gate_d4 passes the $AMIX_ARCH_FLAGS executable, archive and directory"

roll() {	# roll <tag> <payload-dir>
	w="$T/roll-$1"; r="$T/root-$1"
	mkdir -p "$w" "$r/opt/amix/bin" "$r/opt/amix/lib"
	cp "$2/prog" "$r/opt/amix/bin/prog"
	cp "$2/liblib.a" "$r/opt/amix/lib/liblib.a"
	printf 'PKG=g14t\nNAME=gate test\nARCH=Amiga\nVERSION=1\nCATEGORY=test\nCLASSES=none\nPSTAMP=gate14\n' > "$w/pkginfo"
	printf 'i pkginfo\nd none /opt 0755 root sys\nd none /opt/amix 0755 root sys\nd none /opt/amix/bin 0755 root sys\nd none /opt/amix/lib 0755 root sys\nf none /opt/amix/bin/prog 0755 root sys\nf none /opt/amix/lib/liblib.a 0644 root sys\n' > "$w/prototype"
	( amix_pkgroll "$w" "$r" g14t 1 "$T/out-$1.pkg" ) > "$T/roll-$1.log" 2>&1
}
if roll keep "$T/keep"; then fail "amix_pkgroll rolled a payload with 64-bit multiplies"; fi
[ ! -f "$T/out-keep.pkg" ] || fail "amix_pkgroll left a datastream for the unsafe payload"
grep '68060 gate' "$T/roll-keep.log" >/dev/null || fail "amix_pkgroll failed, but not at the 68060 gate"
ok "amix_pkgroll refuses the -m68020 payload, no datastream written"

if ( amix_gate_060_tree() { return 0; }; roll dsonly "$T/keep" ); then
	fail "the gcc14 datastream gate passed a .pkg with 64-bit multiplies"
fi
[ ! -f "$T/out-dsonly.pkg" ] || fail "the datastream gate left the unsafe .pkg behind"
grep '060 FAIL datastream\|68060 gate' "$T/roll-dsonly.log" >/dev/null || fail "dsonly roll failed, but not at the datastream gate"
ok "with the tree gate stubbed, the gcc14 datastream gate refuses and removes the .pkg"

roll expand "$T/expand" || { cat "$T/roll-expand.log" >&2; fail "amix_pkgroll refused the safe payload"; }
[ -f "$T/out-expand.pkg" ] || fail "amix_pkgroll wrote no datastream for the safe payload"
ok "amix_pkgroll rolls the $AMIX_ARCH_FLAGS payload"

# NEEDED: a library named by its host path records that path (libnsl.so has
# no SONAME) -- the apkg 0.1 trap; -lnsl records the bare name.
printf 'char *inet_ntoa(); int main(void) { return inet_ntoa == 0; }\n' > "$T/nsl.c"
$CC $AMIX_CFLAGS -o "$T/nsl-path" "$T/nsl.c" "$AMIX_SYSROOT/usr/lib/libnsl.so" 2>/dev/null
$CC $AMIX_CFLAGS -o "$T/nsl-bare" "$T/nsl.c" -lnsl 2>/dev/null
if amix_gate_g14_needed "$T/nsl-path" >/dev/null 2>&1; then fail "NEEDED gate passed a host-path DT_NEEDED"; fi
amix_gate_g14_needed "$T/nsl-bare" >/dev/null 2>&1 || fail "NEEDED gate rejected bare libnsl.so"
amix_gate_g14_needed "$T/nsl-path" 2>&1 | grep "is a path, not a bare name, and the sysroot holds no library there" >/dev/null ||
	fail "NEEDED gate refused the host path for another reason"
ok "NEEDED gate rejects a host path, passes the bare name"

# NEEDED: a path is the platform's when it is the SONAME of the sysroot
# library at that path -- libscreen.so names itself /usr/amiga/lib/libscreen.so
# (the stock X servers record that) -- read through the sysroot's links.
# Three stand-in sysroots for one program: the library reached through a
# relative link (passes), another library at that path (SONAME differs), none.
printf 'int main(void) { return 0; }\n' > "$T/scr.c"
$CC $AMIX_CFLAGS -o "$T/scr" "$T/scr.c" -Wl,--no-as-needed -lscreen 2>"$T/scr.log" || {
	cat "$T/scr.log" >&2; fail "the libscreen probe did not link"; }
"$READELF" -d "$T/scr" | grep '(NEEDED).*\[/usr/amiga/lib/libscreen.so\]' >/dev/null ||
	fail "the libscreen probe does not record /usr/amiga/lib/libscreen.so"
for v in ok other none; do
	mkdir -p "$T/sr-$v/usr/lib"
	cp "$AMIX_SYSROOT/usr/lib/libc.so.1" "$T/sr-$v/usr/lib/"
done
mkdir -p "$T/sr-ok/usr/amiga.d/lib" "$T/sr-other/usr/amiga/lib"
cp "$AMIX_SYSROOT/usr/amiga/lib/libscreen.so" "$T/sr-ok/usr/amiga.d/lib/"
ln -s amiga.d "$T/sr-ok/usr/amiga"
cp "$AMIX_SYSROOT/usr/lib/libnsl.so" "$T/sr-other/usr/amiga/lib/libscreen.so"
( AMIX_SYSROOT=$T/sr-ok; amix_gate_g14_needed "$T/scr" ) >"$T/scr-ok.log" 2>&1 || {
	cat "$T/scr-ok.log" >&2; fail "NEEDED gate refused /usr/amiga/lib/libscreen.so, the sysroot library's SONAME"; }
for v in other none; do
	if ( AMIX_SYSROOT=$T/sr-$v; amix_gate_g14_needed "$T/scr" ) >"$T/scr-$v.log" 2>&1; then
		fail "NEEDED gate passed /usr/amiga/lib/libscreen.so with sysroot $v"
	fi
done
grep "the sysroot library there is not named so" "$T/scr-other.log" >/dev/null ||
	{ cat "$T/scr-other.log" >&2; fail "NEEDED gate on a library of another SONAME at the path"; }
grep "the sysroot holds no library there" "$T/scr-none.log" >/dev/null ||
	{ cat "$T/scr-none.log" >&2; fail "NEEDED gate on a path the sysroot has no library at"; }
ok "NEEDED gate passes a path that is the sysroot library's SONAME (through a relative link), refuses one whose library is named otherwise or absent"

# NEEDED on shared objects and RPATH: a shared object has no interpreter and
# names itself; an RPATH may name only the box's own directories; RUNPATH is
# refused (the runtime linker reads DT_RPATH)
printf 'int libf(int x) { return x + 1; }\n' > "$T/libf.c"
$CC $AMIX_CFLAGS -fPIC -shared -Wl,-soname,libf.so.1 -o "$T/libf.so.1" "$T/libf.c" 2>"$T/so.log" ||
	{ cat "$T/so.log" >&2; fail "the shared object probe did not link"; }
$CC $AMIX_CFLAGS -fPIC -shared -o "$T/libnoname.so" "$T/libf.c" 2>"$T/so.log" ||
	{ cat "$T/so.log" >&2; fail "the unnamed shared object probe did not link"; }
amix_gate_g14_needed "$T/libf.so.1" > "$T/so-ok.log" 2>&1 ||
	{ cat "$T/so-ok.log" >&2; fail "NEEDED gate refused a shared object with a SONAME"; }
grep 'NEEDED ok  libf.so.1: shared object, SONAME libf.so.1' "$T/so-ok.log" >/dev/null ||
	fail "NEEDED gate on the shared object: $(cat "$T/so-ok.log")"
if amix_gate_g14_needed "$T/libnoname.so" > "$T/so-no.log" 2>&1; then
	fail "NEEDED gate passed a shared object without a SONAME"
fi
grep 'a shared object with no SONAME' "$T/so-no.log" >/dev/null ||
	fail "NEEDED gate on the unnamed shared object: $(cat "$T/so-no.log")"
printf 'int main(void) { return 0; }\n' > "$T/rp.c"
for v in box host runpath; do
	case $v in
	box) f='-Wl,-rpath,/opt/amix/X11R6/lib' ;;
	host) f="-Wl,-rpath,$T" ;;
	runpath) f='-Wl,--enable-new-dtags,-rpath,/opt/amix/lib' ;;
	esac
	$CC $AMIX_CFLAGS $f -o "$T/rp-$v" "$T/rp.c" 2>"$T/rp.log" ||
		{ cat "$T/rp.log" >&2; fail "the RPATH probe $v did not link"; }
done
"$READELF" -d "$T/rp-box" | grep '(RPATH).*\[/opt/amix/X11R6/lib\]' >/dev/null ||
	fail "the RPATH probe records no DT_RPATH"
amix_gate_g14_needed "$T/rp-box" > "$T/rp-box.log" 2>&1 ||
	{ cat "$T/rp-box.log" >&2; fail "NEEDED gate refused an RPATH of the box's own directory"; }
grep 'RPATH /opt/amix/X11R6/lib' "$T/rp-box.log" >/dev/null || fail "NEEDED gate did not name the RPATH: $(cat "$T/rp-box.log")"
for v in host runpath; do
	if amix_gate_g14_needed "$T/rp-$v" > "$T/rp-$v.log" 2>&1; then
		fail "NEEDED gate passed the $v RPATH probe"
	fi
done
grep "RPATH '$T' is not a directory of the box" "$T/rp-host.log" >/dev/null ||
	fail "NEEDED gate on a host RPATH: $(cat "$T/rp-host.log")"
grep 'RUNPATH or TEXTREL present' "$T/rp-runpath.log" >/dev/null ||
	fail "NEEDED gate on a RUNPATH: $(cat "$T/rp-runpath.log")"
ok "NEEDED gate passes a shared object with a SONAME and a box RPATH, refuses a shared object without a SONAME, a host RPATH and a RUNPATH"

# scan060-g14.py's known stock data: libcrypt.a's des_crypt.o keeps its DES
# tables in .text; stripped, a program linking crypt(3) has no labels there,
# and the S table decodes as movep. The member, by its sha256, marks them data.
printf '#include <stdio.h>\nextern char *crypt(const char *, const char *);\nint main(int c, char **v) { puts(crypt(c > 1 ? v[1] : "pw", "ab")); return 0; }\n' > "$T/des.c"
$CC $AMIX_CFLAGS -o "$T/des" "$T/des.c" -lcrypt 2>"$T/des.log" || { cat "$T/des.log" >&2; fail "the crypt probe did not link"; }
"$STRIP" "$T/des"
if out=$(env -u AMIX_SYSROOT python3 "$AMIX_PKG_COMMON/gcc14/scan060-g14.py" --objdump "$OBJDUMP" "$T/des"); then
	fail "scan060-g14.py passed the stripped crypt probe without the known data: it tests nothing: $out"
fi
echo "$out" | grep 'HITS .*des' >/dev/null || fail "scan060-g14.py on the crypt probe without AMIX_SYSROOT: $out"
out=$(python3 "$AMIX_PKG_COMMON/gcc14/scan060-g14.py" --objdump "$OBJDUMP" "$T/des") || fail "scan060-g14.py refused the stripped crypt probe: $out"
echo "$out" | grep 'NOTE known stock data at .*libcrypt.a(des_crypt.o) IP FP .* S P' >/dev/null ||
	fail "scan060-g14.py gave no known-data NOTE for des_crypt.o: $out"
# a sysroot whose des_crypt.o is one byte different: refused
mkdir -p "$T/sr-des/usr/lib"
python3 - "$AMIX_SYSROOT/usr/lib/libcrypt.a" "$T/sr-des/usr/lib/libcrypt.a" <<'PY'
import sys
d = bytearray(open(sys.argv[1], "rb").read())
o = 8
while o + 60 <= len(d):
    size = int(d[o + 48:o + 58].decode().strip())
    if d[o:o + 16].decode("latin-1").strip().rstrip("/") == "des_crypt.o":
        d[o + 60 + size - 1] ^= 1
        break
    o += 60 + size + (size & 1)
open(sys.argv[2], "wb").write(bytes(d))
PY
if out=$(AMIX_SYSROOT=$T/sr-des python3 "$AMIX_PKG_COMMON/gcc14/scan060-g14.py" --objdump "$OBJDUMP" "$T/des"); then
	fail "scan060-g14.py passed with a des_crypt.o that is not the listed one: $out"
fi
echo "$out" | grep 'UNTRUSTWORTHY' >/dev/null && echo "$out" | grep 'known stock member usr/lib/libcrypt.a(des_crypt.o) has sha256' >/dev/null ||
	fail "scan060-g14.py on a changed des_crypt.o: $out"
ok "scan060-g14.py takes des_crypt.o's DES tables in a stripped program as data by the member's sha256 (a NOTE), finds the movep without the sysroot, refuses a member that is not the listed one"

# libelf.a's xlate.o (elf_version) keeps x32, 52 function pointers, and two
# more tables in .text. Whether a pointer's low word decodes as movep depends
# on where the program puts it, so the probe is padded until one does.
xl() {	# xl <pad bytes>
	printf '__asm__(".text\\n.fill %d,2,0x4e71");\nextern unsigned elf_version(unsigned);\nint main(void) { return elf_version(1) == 0; }\n' $(($1 / 2)) > "$T/xl.c"
	$CC $AMIX_CFLAGS -o "$T/xl" "$T/xl.c" -L"$AMIX_SYSROOT/usr/ccs/lib" -lelf 2>"$T/xl.log" || { cat "$T/xl.log" >&2; fail "the libelf probe did not link"; }
}
xl 0
cp "$T/xl" "$T/xl.unpadded"
x32=$("$NM" "$T/xl" | awk '$2 == "t" && $3 == "x32" { print $1 }')
[ -n "$x32" ] || fail "the libelf probe has no x32 (xlate.o not linked?)"
pad=$(python3 - "$T/xl" "$x32" <<'PY'
import struct, sys
d = open(sys.argv[1], "rb").read(); x = int(sys.argv[2], 16)
shoff, = struct.unpack(">I", d[32:36]); ent, num = struct.unpack(">HH", d[46:50])
for i in range(num):
    _n, t, _f, a, o, sz = struct.unpack(">IIIIII", d[shoff + i * ent: shoff + i * ent + 24])
    if t == 1 and a <= x < a + sz:
        v = [struct.unpack(">I", d[o + x - a + 4 * k: o + x - a + 4 * k + 4])[0] for k in range(52)]
# the least pad, a multiple of 4, that makes a pointer's low word a movep
print(min(p for p in range(0, 0x20000, 4) for w in v if (w + p) & 0xf138 == 0x0108))
PY
)
xl "$pad"
"$STRIP" "$T/xl"
if out=$(env -u AMIX_SYSROOT python3 "$AMIX_PKG_COMMON/gcc14/scan060-g14.py" --objdump "$OBJDUMP" "$T/xl"); then
	fail "scan060-g14.py passed the stripped libelf probe (pad $pad) without the known data: it tests nothing: $out"
fi
echo "$out" | grep 'movep' >/dev/null || fail "scan060-g14.py on the libelf probe without AMIX_SYSROOT: $out"
out=$(python3 "$AMIX_PKG_COMMON/gcc14/scan060-g14.py" --objdump "$OBJDUMP" "$T/xl") || fail "scan060-g14.py refused the stripped libelf probe: $out"
echo "$out" | grep 'NOTE known stock data at .*libelf.a(xlate.o) x32 fmsize mtype' >/dev/null ||
	fail "scan060-g14.py gave no known-data NOTE for xlate.o: $out"
ok "scan060-g14.py takes xlate.o's tables in a stripped libelf program as data by the member's sha256 (a NOTE), finds the movep without the sysroot (pad $pad)"

# The awk scanner (scanner 1) drops hits inside scan060-g14.py's data ranges:
# the same probe, padded until a pointer's low word is 0x0cfc or 0x0efc
# (cas2) at an instruction start of objdump -d's listing.
pads=$(python3 - "$T/xl.unpadded" "$x32" <<'PY'
import struct, sys
d = open(sys.argv[1], "rb").read(); x = int(sys.argv[2], 16)
shoff, = struct.unpack(">I", d[32:36]); ent, num = struct.unpack(">HH", d[46:50])
for i in range(num):
    _n, t, _f, a, o, sz = struct.unpack(">IIIIII", d[shoff + i * ent: shoff + i * ent + 24])
    if t == 1 and a <= x < a + sz:
        v = [struct.unpack(">I", d[o + x - a + 4 * k: o + x - a + 4 * k + 4])[0] for k in range(52)]
print(" ".join(str(p) for p in sorted({(c - w) & 0xffff for w in v if w % 4 == 0 for c in (0x0cfc, 0x0efc)})[:8]))
PY
)
cpad=
for p in $pads; do
	xl "$p"
	"$STRIP" "$T/xl"
	lo=$((0x$x32 + p)); hi=$((lo + 0xd0))
	if amix_d4_scan "$T/xl" | awk -F'\t' -v lo=$lo -v hi=$hi '
		$1 ~ /^BAD / && $3 ~ /^cas2/ { a = $1; sub(/^BAD */, "", a); sub(/:$/, "", a)
			v = 0; for (i = 1; i <= length(a); i++) v = v * 16 + index("0123456789abcdef", substr(a, i, 1)) - 1
			if (v >= lo && v < hi) f = 1 }
		END { exit !f }'; then
		cpad=$p; break
	fi
done
[ -n "$cpad" ] || fail "no pad of $pads puts a cas2 of xlate.o's x32 in the awk scanner's listing"
sum=$(amix_d4_scan "$T/xl" | sed -n 's/^SUMMARY //p')
[ "$sum" = "0 0 1" ] || fail "the awk scanner without data ranges on the cas2 libelf probe: want '0 0 1', got '$sum'"
r=$(amix_g14_ranges "$T/xl")
[ -n "$r" ] && [ -s "$r" ] || fail "amix_g14_ranges gave no data ranges for the libelf probe"
out=$(amix_d4_scan "$T/xl" "$r"); rm -f "$r"
echo "$out" | grep '^SUMMARY 0 0 0$' >/dev/null && echo "$out" | grep '^DATA .*cas2' >/dev/null ||
	fail "the awk scanner with scan060-g14.py's data ranges on the cas2 libelf probe: $out"
out=$(amix_gate_d4 "$T/xl" 2>&1) || fail "the D4 gate refused the cas2 libelf probe: $out"
# a real cas2 and a real 64-bit mulsl in code still count, ranges or not
printf '%s\n' '__asm__(".text\n.globl bad2\n.type bad2,@function\nbad2:\n\t.word 0x0cfc,0x8080,0x90c1\n\t.word 0x4c01,0x0c02\n\trts\n.size bad2,.-bad2\n");' \
	'extern unsigned elf_version(unsigned); void bad2(void);' \
	'int main(int c, char **v) { if (c > 9) bad2(); return elf_version(1) == 0; }' > "$T/xlbad.c"
$CC $AMIX_CFLAGS -o "$T/xlbad" "$T/xlbad.c" -L"$AMIX_SYSROOT/usr/ccs/lib" -lelf 2>"$T/xl.log" || { cat "$T/xl.log" >&2; fail "the real cas2 probe did not link"; }
"$STRIP" "$T/xlbad"
r=$(amix_g14_ranges "$T/xlbad")
[ -n "$r" ] && [ -s "$r" ] || fail "amix_g14_ranges gave no data ranges for the real cas2 probe"
sum=$(amix_d4_scan "$T/xlbad" "$r" | sed -n 's/^SUMMARY //p'); rm -f "$r"
[ "$sum" = "1 0 1" ] || fail "the awk scanner with data ranges on the real cas2 + mulsl probe: want '1 0 1', got '$sum'"
if out=$(amix_gate_d4 "$T/xlbad" 2>&1); then fail "the D4 gate passed a real cas2 and mulsl: $out"; fi
echo "$out" | grep 'D4 FAIL .*xlbad -- 64-bit mul/div/other: 1 0 1' >/dev/null || fail "the D4 gate on the real cas2 probe: $out"
ok "the awk scanner drops a cas2 in xlate.o's x32 (pad $cpad) by scan060-g14.py's data ranges, counts it without them; the D4 gate passes it, still fails a real cas2 and mulsl in code"

# ll printf: libc printf prints ll as l.
printf '#include <stdio.h>\nint main(int c, char **v) { printf("%%lld\\n", (long long)c); return 0; }\n' > "$T/ll.c"
printf '#include <stdio.h>\nint main(int c, char **v) { char b[32]; snprintf(b, sizeof b, "%%lld", (long long)c); puts(b); return 0; }\n' > "$T/llsn.c"
$CC $AMIX_CFLAGS -o "$T/ll" "$T/ll.c"
$CC $AMIX_CFLAGS -o "$T/llsn" "$T/llsn.c"
if amix_gate_g14_llprintf "$T/ll" >/dev/null 2>&1; then fail "ll-printf gate passed printf(\"%lld\")"; fi
AMIX_LL_PRINTF_REVIEWED="selftest" amix_gate_g14_llprintf "$T/ll" >/dev/null 2>&1 || fail "ll-printf gate ignored AMIX_LL_PRINTF_REVIEWED"
amix_gate_g14_llprintf "$T/llsn" >/dev/null 2>&1 || fail "ll-printf gate rejected snprintf-only use"
ok "ll-printf gate rejects printf(\"%lld\"), honours a review, passes snprintf-only"
# COMPAT's printf member: the four names defined in the binary, its mark in
# the symbol table, or the path compat.sh recorded once it is stripped
printf '#include <stdio.h>\n#include <stdarg.h>\n__asm__("amix_compat_printf = 1");\nint printf(const char *f, ...) { char b[99]; va_list a; va_start(a, f); vsnprintf(b, sizeof b, f, a); va_end(a); return fputs(b, stdout); }\nint main(int c, char **v) { printf("%%lld %%s\\n", (long long)c, v[0]); return 0; }\n' > "$T/llown.c"
$CC $AMIX_CFLAGS -fno-builtin -o "$T/llown" "$T/llown.c"
amix_gate_g14_llprintf "$T/llown" | grep "are COMPAT's, which print them right" >/dev/null || fail "ll-printf gate does not name COMPAT's printf"
"$STRIP" "$T/llown"
if amix_gate_g14_llprintf "$T/llown" | grep "COMPAT" >/dev/null; then fail "ll-printf gate names COMPAT for a stripped program nothing recorded"; fi
AMIX_COMPAT_PRINTF_IN=" $T/llown" amix_gate_g14_llprintf "$T/llown" | grep "are COMPAT's" >/dev/null || fail "ll-printf gate ignored AMIX_COMPAT_PRINTF_IN"
if AMIX_COMPAT_PRINTF_IN=" $T/ll" amix_gate_g14_llprintf "$T/ll" >/dev/null 2>&1; then fail "ll-printf gate passed an import of libc's printf"; fi
ok "ll-printf gate passes a program with COMPAT's printf and says so, still fails one that imports libc's"
# only the data sections count: "%lld" as bytes in .text (code read as text)
# passes, the same in .data fails, and a file without section headers is
# read whole
printf '#include <stdio.h>\n__asm__(".text\\n.ascii \\"x%%lldx\\"\\n.even");\nint main(int c, char **v) { printf("%%d\\n", c); return 0; }\n' > "$T/lltext.c"
printf '#include <stdio.h>\nchar fmt[] = "%%lld\\n";\nint main(int c, char **v) { printf(fmt, (long long)c); return 0; }\n' > "$T/lldata.c"
$CC $AMIX_CFLAGS -o "$T/lltext" "$T/lltext.c"
$CC $AMIX_CFLAGS -o "$T/lldata" "$T/lldata.c"
LC_ALL=C strings -a "$T/lltext" | grep -q '%lld' || fail "ll-printf: the .text test program carries no %lld bytes"
amix_gate_g14_llprintf "$T/lltext" >/dev/null 2>&1 || fail "ll-printf gate read %lld in .text as a conversion"
if amix_gate_g14_llprintf "$T/lldata" >/dev/null 2>&1; then fail "ll-printf gate passed %lld in .data"; fi
python3 -c '
import sys; d = bytearray(open(sys.argv[1], "rb").read())
d[0x20:0x24] = bytes(4); d[0x30:0x34] = bytes(4)	# e_shoff, e_shnum, e_shstrndx
open(sys.argv[2], "wb").write(d)' "$T/lltext" "$T/lltext-nosh"
if amix_gate_g14_llprintf "$T/lltext-nosh" >/dev/null 2>&1; then fail "ll-printf gate did not read a file without section headers whole"; fi
ok "ll-printf gate reads only .rodata*/.data*: %lld bytes in .text pass, in .data fail, no section headers: the whole file"

# FPU: -mcpu=68060 emits fdmul/fdadd for double arithmetic, which a
# 68881/68882 lacks (SIGSYS on a 68030 with a 68882); the recipe flags do not.
printf 'double fma2(double a, double b) { return a * b + a; }\nint main(int c, char **v) { return (int)fma2(c, 1.5); }\n' > "$T/fp.c"
mkdir -p "$T/fp060" "$T/fpok"
$CC -mcpu=68060 -O2 -o "$T/fp060/prog" "$T/fp.c"
$CC -mcpu=68060 -O2 -c "$T/fp.c" -o "$T/fp060/fp.o"; "$AR" rc "$T/fp060/libfp.a" "$T/fp060/fp.o"; rm -f "$T/fp060/fp.o"
$CC $AMIX_ARCH_FLAGS -O2 -o "$T/fpok/prog" "$T/fp.c"
$CC $AMIX_ARCH_FLAGS -O2 -c "$T/fp.c" -o "$T/fpok/fp.o"; "$AR" rc "$T/fpok/libfp.a" "$T/fpok/fp.o"; rm -f "$T/fpok/fp.o"
for f in "$T/fp060/prog" "$T/fp060/libfp.a"; do
	if amix_gate_g14_fpu "$f" >/dev/null 2>&1; then fail "FPU gate passed the -mcpu=68060 $f"; fi
done
amix_gate_g14_fpu "$T/fp060/prog" 2>&1 | grep -q '<fma2>' || fail "FPU gate did not name the symbol (fma2)"
for f in "$T/fpok/prog" "$T/fpok/libfp.a"; do
	amix_gate_g14_fpu "$f" >/dev/null 2>&1 || fail "FPU gate rejected the $AMIX_ARCH_FLAGS $f"
done
ok "FPU gate rejects -mcpu=68060 fd*/fs* forms (executable, archive; names <fma2>), passes $AMIX_ARCH_FLAGS"
cp "$T/fp060/libfp.a" "$T/fp060/liblib.a"
if roll fp060 "$T/fp060"; then fail "amix_pkgroll rolled a payload with 040/060-only FPU forms"; fi
[ ! -f "$T/out-fp060.pkg" ] || fail "amix_pkgroll left a datastream for the fd*-form payload"
grep 'FPU FAIL' "$T/roll-fp060.log" >/dev/null || fail "amix_pkgroll failed, but not at the FPU gate"
ok "amix_pkgroll refuses a payload with 040/060-only FPU forms, no datastream written"

# scan060-g14.py: two switch shapes GCC 14 emitted that the first version of
# the tool could not read (2026-10-27).  The dispatch words and tables are
# copied from the real binaries; entry #0 (0x074c 0x0056) decodes as
# movepl %a4@(86),%d3 when the table is read as code.
#   fp   indexed through %a6, which objdump names %fp (patch 2.5.9 quotearg):
#        the table was not recognised at all and read as a movep;
#   mem  bound-checked against a MEMORY operand, `moveq #3,%d1; cmpl sw_sel,%d1;
#        bcs' (tar 1.14 main/start_header): the table was left unsized.
#   bias the bound check on the index before a bias is added (vim 9.1):
#        `movel %d1,%d0; addql #4,%d0; moveq #-4,%d2; cmpl %d1,%d2; bhi',
#        so d1 in [-4,-1] indexes 4 entries;
#   const a constant index, `moveq #2,%d0' (vim 9.1, a switch GCC knew the
#        value of): sized from its own entries, a NOTE;
#   badbias the bias added into another register than the index: unsized.
# And the index without a bound check (python 3.11, 2026-10-31):
#   bf    `bfextu 8(%sp){#2:#3},%d0 ; andil #255,%d0': exactly 8 entries;
#   bfreg the width in a register: unsized;
#   mask  `andil #255,%d0' only, 4 entries then an odd word: sized from
#         its own entries, trusted by shape (a NOTE);
#   bmask `andib #3,%d0' only: no bound, the upper 24 bits of the long
#         index untouched: unsized;
#   bwmask `andib #3,%d0 ; andil #255,%d0': the long and's 256, sized from
#         its own entries, trusted by shape (a NOTE);
#   load  `moveq #0,%d0 ; moveb 11(%sp),%d0', the same;
#   sload `moveb 11(%sp),%d0', no zero-extension: unsized;
#   zero  the mask, but the first table word is odd: no run, unsized;
#   cmpmask `cmpb #7,%d0 ; bhi' and the mask: the compare's 8 entries
#         stand, the four that do not land are reported;
#   twolevel the offsets loaded from another table, `movew @(swt,%d0:l:2)':
#         refused even with a bound check.
sw_probe() {	# sw_probe <name> <shape: fp mem bias const badbias bf bfreg mask bmask bwmask load sload zero cmpmask twolevel> <extra asm string or empty>
	{
		printf '%s\n' 'int sw_sel;'
		printf '%s\n' '__asm__(".text\n.globl swp\n.type swp,@function\nswp:\n"'
		if [ "$2" = fp ]; then
			printf '%s\n' '	"\tmove.l 4(%sp),%d1\n\tmove.l %a6,-(%sp)\n"'
			printf '%s\n' '	"\tcmp.b #3,%d1\n\tbhi.w 9f\n"'
			printf '%s\n' '	"\tclr.l %d0\n\tmove.b %d1,%d0\n\tadd.l %d0,%d0\n\tmove.l %d0,%a6\n"'
			printf '%s\n' '	"\t.word 0x3c7b,0xe806\n"'	# moveaw %pc@(T,%a6:l),%a6
			printf '%s\n' '	"\t.word 0x4efb,0xe002\n"'	# jmp %pc@(T,%a6:w)
		elif [ "$2" = mem ]; then
			printf '%s\n' '	"\tmove.l %a6,-(%sp)\n"'
			printf '%s\n' '	"\tmoveq #3,%d1\n\tcmp.l sw_sel,%d1\n\tbcs.w 9f\n"'
			printf '%s\n' '	"\tmove.l sw_sel,%d0\n\tadd.l %d0,%d0\n"'
			printf '%s\n' '	"\t.word 0x303b,0x0806\n"'	# movew %pc@(T,%d0:l),%d0
			printf '%s\n' '	"\t.word 0x4efb,0x0002\n"'	# jmp %pc@(T,%d0:w)
		elif [ "$2" = const ]; then
			printf '%s\n' '	"\tmove.l %a6,-(%sp)\n"'
			printf '%s\n' '	"\tmoveq #2,%d0\n\tadd.l %d0,%d0\n"'
			printf '%s\n' '	"\t.word 0x303b,0x0806\n"'	# movew %pc@(T,%d0:l),%d0
			printf '%s\n' '	"\t.word 0x4efb,0x0002\n"'	# jmp %pc@(T,%d0:w)
		elif [ "$2" = twolevel ]; then
			printf '%s\n' '	"\tmove.l 4(%sp),%d0\n\tmove.l %a6,-(%sp)\n\tcmp.l #3,%d0\n\tbhi.w 9f\n"'
			printf '%s\n' '	"\t.word 0x3030,0x0bb0\n\t.long swt\n"'	# movew @(swt,%d0:l:2),%d0
			printf '%s\n' '	"\t.word 0x4efb,0x0002\n"'	# jmp %pc@(T,%d0:w)
		elif [ "$2" != bias ] && [ "$2" != badbias ]; then	# no bound check
			printf '%s\n' '	"\tmove.l %a6,-(%sp)\n"'
			case "$2" in
			bf) printf '%s\n' '	"\tbfextu 8(%sp){#2:#3},%d0\n\tandi.l #255,%d0\n"' ;;
			bfreg) printf '%s\n' '	"\tmoveq #3,%d1\n\tbfextu 8(%sp){#2:%d1},%d0\n"' ;;
			mask|zero) printf '%s\n' '	"\tmove.l 8(%sp),%d0\n\tandi.l #255,%d0\n"' ;;
			bmask) printf '%s\n' '	"\tmove.l 8(%sp),%d0\n\tandi.b #3,%d0\n"' ;;
			bwmask) printf '%s\n' '	"\tmove.l 8(%sp),%d0\n\tandi.b #3,%d0\n\tandi.l #255,%d0\n"' ;;
			cmpmask) printf '%s\n' '	"\tmove.l 8(%sp),%d0\n\tcmp.b #7,%d0\n\tbhi.w 9f\n\tandi.l #255,%d0\n"' ;;
			load) printf '%s\n' '	"\tmoveq #0,%d0\n\tmove.b 11(%sp),%d0\n"' ;;
			sload) printf '%s\n' '	"\tmove.b 11(%sp),%d0\n"' ;;
			esac
			printf '%s\n' '	"\tadd.l %d0,%d0\n"'
			printf '%s\n' '	"\t.word 0x303b,0x0806\n"'	# movew %pc@(T,%d0:l),%d0
			printf '%s\n' '	"\t.word 0x4efb,0x0002\n"'	# jmp %pc@(T,%d0:w)
		else	# bias, badbias
			printf '%s\n' '	"\tmove.l 4(%sp),%d1\n\tmove.l %a6,-(%sp)\n\tmove.l %d1,%d0\n"'
			if [ "$2" = bias ]; then
				printf '%s\n' '	"\taddq.l #4,%d0\n"'
			else
				printf '%s\n' '	"\taddq.l #4,%d1\n"'
			fi
			printf '%s\n' '	"\tmoveq #-4,%d2\n\tcmp.l %d1,%d2\n\tbhi.w 9f\n\tadd.l %d0,%d0\n"'
			printf '%s\n' '	"\t.word 0x303b,0x0806\n"'	# movew %pc@(T,%d0:l),%d0
			printf '%s\n' '	"\t.word 0x4efb,0x0002\n"'	# jmp %pc@(T,%d0:w)
		fi
		case "$2" in
		bf) printf '%s\n' '	"\t.word 0x074c,0x0056,0x0056,0x0056,0x0056,0x0056,0x0056,0x0056\n"' ;;
		zero) printf '%s\n' '	"\t.word 0x4e71,0x074c,0x0056,0x0056,0x0056\n"' ;;
		*) printf '%s\n' '	"\t.word 0x074c,0x0056,0x0056,0x0056\n"' ;;
		esac
		[ -z "$3" ] || printf '\t%s\n' "$3"
		printf '%s\n' '	"\t.fill 0x400,2,0x4e71\n"'
		printf '%s\n' '	"9:\tmove.l (%sp)+,%a6\n\trts\n.size swp,.-swp\n"'
		printf '%s\n' '	".data\nswt:\t.word 4,4,4,4\n.text\n");'
		printf '%s\n' 'int swp(int);'
		printf '%s\n' 'int main(int c, char **v) { sw_sel = c; return swp(c); }'
	} > "$T/$1.c"
	$CC $AMIX_CFLAGS -o "$T/$1" "$T/$1.c" || fail "the switch probe $1 did not build"
}
G14S="$AMIX_PKG_COMMON/gcc14/scan060-g14.py"
for shape in fp mem bias const; do
	sw_probe "sw-$shape" "$shape" ''
	# a constant-index table is sized from its words: the movep follows a
	# word that is no entry (a nop, odd), as gcc's case code does
	if [ "$shape" = const ]; then mv='"\t.word 0x4e71,0x074c,0x0056\n"'; else mv='"\t.word 0x074c,0x0056\n"'; fi
	sw_probe "sw-$shape-movep" "$shape" "$mv"
	out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-$shape") || fail "scan060-g14.py on the $shape switch: $out"
	echo "$out" | grep ' 1 switch tables sized' >/dev/null || fail "scan060-g14.py did not size the $shape table: $out"
	if [ "$shape" = const ]; then
		echo "$out" | grep 'NOTE dispatch at .*constant index #2; .*sized from its own entries (4), a known limit' >/dev/null ||
			fail "scan060-g14.py gave no known-limit NOTE for the constant index: $out"
	fi
	if out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-$shape-movep"); then
		fail "scan060-g14.py passed a real movep after the $shape table: $out"
	fi
	echo "$out" | grep 'HITS 1 .*1 switch tables sized' >/dev/null || fail "scan060-g14.py on the $shape movep probe: $out"
done
sw_probe sw-badbias badbias ''
if out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-badbias"); then
	fail "scan060-g14.py sized a table whose bias is added to another register: $out"
fi
echo "$out" | grep 'UNTRUSTWORTHY.*' >/dev/null || fail "scan060-g14.py on the badbias probe: $out"
ok "scan060-g14.py sizes %fp-indexed, memory-bounded, biased and constant-index switch tables (a NOTE), still catches a real movep after each; a bias on another register stays unsized"

# A constant index whose cases all lie before the dispatch (ncdu 1.19's
# browse_key, GCC 14): no case follows to end the table, and the word after it
# reads as an entry too (an even offset into the function), but a branch goes
# there, so the table ends there and a movep in that place is caught.  Refused:
#   off   an entry into the middle of an instruction;
#   out   the entries from #0, or only #2, the one taken, in the function before;
#   held  the address of the table's second word taken by the code.
sw_back() {	# sw_back <name> <entry 0> <entry 2> <asm at the branch's target>
	{
		printf '%s\n' '__asm__(".text\n.globl swq\n.type swq,@function\nswq:\n\t.fill 64,2,0x4e71\n\trts\n.size swq,.-swq\n"'
		printf '%s\n' '	".globl swp\n.type swp,@function\nswp:\n\ttst.l 4(%sp)\n\tbne.w 5f\n\tbra.w 4f\n"'
		printf '%s\n' '	"1:\tmove.l #0x4e714e71,%d0\n\trts\n2:\tmoveq #1,%d0\n\trts\n3:\tmoveq #2,%d0\n\trts\n"'
		printf '%s\n' '	"4:\tmoveq #2,%d0\n\tadd.l %d0,%d0\n"'
		printf '%s\n' '	"\t.word 0x303b,0x0806\n\t.word 0x4efb,0x0002\n"'	# movew %pc@(T,%d0:l),%d0 ; jmp %pc@(T,%d0:w)
		printf '	"8:\\t.word %s-8b,2b-8b,%s-8b\\n"\n' "$2" "$3"
		printf '	"5:\\t%s\\n"\n' "$4"
		printf '%s\n' '	"\t.fill 0x400,2,0x4e71\n\trts\n.size swp,.-swp\n");'
		printf '%s\n' 'int swp(int);' 'int main(int c, char **v) { return swp(c); }'
	} > "$T/$1.c"
	$CC $AMIX_CFLAGS -o "$T/$1" "$T/$1.c" || fail "the switch probe $1 did not build"
}
sw_back sw-back 1b 3b 'andi.l #255,%d0'		# 0280: entry-like, +640
out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-back") || fail "scan060-g14.py on the switch whose cases lie before it: $out"
echo "$out" | grep ' 1 switch tables sized' >/dev/null &&
	echo "$out" | grep 'NOTE dispatch at .*constant index #2; .*sized from its own entries (3, 3 of them leading back)' >/dev/null ||
	fail "scan060-g14.py did not size the table whose cases lie before it, with its NOTE: $out"
sw_back sw-back-movep 1b 3b '.word 0x074c,0x0056'	# +1868
if out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-back-movep"); then
	fail "scan060-g14.py passed a real movep after the table whose cases lie before it: $out"
fi
echo "$out" | grep 'HITS 1 .*1 switch tables sized' >/dev/null || fail "scan060-g14.py on the movep after the table whose cases lie before it: $out"
sw_back sw-back-off '(1b+2)' 3b 'andi.l #255,%d0'
sw_back sw-back-out0 '(swq+4)' 3b 'andi.l #255,%d0'
sw_back sw-back-out2 1b '(swq+4)' 'andi.l #255,%d0'
sw_back sw-back-held 1b 3b 'movea.l #8b+2,%a0'
for shape in off out0 out2 held; do
	case $shape in
	off) want='entry #0 of table .* lands inside an instruction' ;;
	held) want='in table .* x3, can be reached as code' ;;
	*) want='constant index #2, but its table .* has only 0 entries landing on code' ;;
	esac
	if out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-back-$shape"); then
		fail "scan060-g14.py sized the table whose cases lie before it ($shape): $out"
	fi
	echo "$out" | grep UNTRUSTWORTHY >/dev/null && echo "$out" | grep "$want" >/dev/null ||
		fail "scan060-g14.py on the $shape table whose cases lie before it, not '$want': $out"
done
ok "scan060-g14.py sizes a constant-index table whose cases all lie before the dispatch, up to where a branch goes (a NOTE), and catches a movep there; an entry inside an instruction or in another function, and a table the code holds an address into, stay untrustworthy"

# tables without a bound check: a bit field's width sizes one exactly; an
# index provably a byte (mask, zero-extended load) sizes one from its own
# entries when the run ends on a word that cannot be one (a NOTE); and the
# negatives stay untrustworthy
for shape in bf mask load; do
	sw_probe "sw-w-$shape" "$shape" ''
	if [ "$shape" = bf ]; then mv='"\t.word 0x074c,0x0056\n"'; else mv='"\t.word 0x4e71,0x074c,0x0056\n"'; fi
	sw_probe "sw-w-$shape-movep" "$shape" "$mv"
	out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-w-$shape") || fail "scan060-g14.py on the $shape switch: $out"
	echo "$out" | grep ' 1 switch tables sized' >/dev/null || fail "scan060-g14.py did not size the $shape table: $out"
	if [ "$shape" = bf ]; then
		if echo "$out" | grep NOTE >/dev/null; then fail "scan060-g14.py gave a NOTE for the exact bit field table: $out"; fi
	else
		echo "$out" | grep 'NOTE dispatch at .*the index at most 256; .*sized from its own entries (4, the run ending on an odd word), trusted by shape' >/dev/null ||
			fail "scan060-g14.py gave no trusted-by-shape NOTE for the $shape table: $out"
	fi
	if out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-w-$shape-movep"); then
		fail "scan060-g14.py passed a real movep after the $shape table: $out"
	fi
	echo "$out" | grep 'HITS 1 .*1 switch tables sized' >/dev/null || fail "scan060-g14.py on the $shape movep probe: $out"
done
for shape in bfreg sload zero cmpmask twolevel; do
	sw_probe "sw-w-$shape" "$shape" ''
	if out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-w-$shape"); then
		fail "scan060-g14.py sized the $shape table: $out"
	fi
	case "$shape" in
	bfreg|sload) want='no bound check found' ;;
	zero) want='the index at most 256, but table .* is no run of entries' ;;
	cmpmask) want='x8 has 4 entries not landing' ;;
	twolevel) want='offsets loaded from .*a two-level dispatch' ;;
	esac
	echo "$out" | grep UNTRUSTWORTHY >/dev/null && echo "$out" | grep "$want" >/dev/null ||
		fail "scan060-g14.py on the $shape probe, not '$want': $out"
done
# the D4 gate lists the trusted-by-shape table under its verdict
d4=$(amix_gate_d4 "$T/sw-w-load" 2>&1)
echo "$d4" | grep "D4 note $T/sw-w-load -- 1 note(s) of scan060-g14.py" >/dev/null &&
	echo "$d4" | grep "  sw-w-load: dispatch at .*trusted by shape" >/dev/null ||
	fail "amix_gate_d4 did not list the trusted-by-shape table: $d4"
ok "scan060-g14.py sizes a bfextu-indexed table exactly, a byte-indexed one from its own entries (a NOTE), catches a movep after each; a register width, an unextended byte, a run of no entries, a compare's bound and a two-level dispatch stay untrustworthy; the D4 gate lists the NOTE"

# The same tables read through an address register set to them (GCC 14
# keeps the table's address in %aN, `moveal #T,%a3 ; ... ; movew
# %a3@(0,%d0:l),%d0 ; jmp %pc@(T,%d0:w)'): the rules that follow the index
# back from its load (a zero-extended byte, a bit field, a bias, a constant)
# size them when %a3 is shown to hold T, and refuse them when it is not:
# loaded with another address (bad), or written after (wr).
sw_base() {	# sw_base <probe> <ok|bad|wr>: sw_probe's source, its table read through %a3
	case $2 in
	ok) set -- "$1" '\tmovea.l #8f,%a3\n' ;;
	bad) set -- "$1" '\tmovea.l #8f+2,%a3\n' ;;
	wr) set -- "$1" '\tmovea.l #8f,%a3\n\taddq.l #2,%a3\n' ;;
	esac
	ins=$(printf '%s' "$2" | sed 's/\\/\\\\/g')	# sed's replacement reads \t and \n
	sed -e "s|move.l %a6,-(%sp)\\\\n|&$ins|" -e 's|\.word 0x303b,0x0806|.word 0x3033,0x0800|' \
		-e 's|\(\.word 0x4efb,0x0002\\n\)"|\18:"|' "$T/$1.c" > "$T/$1-a.c"
	grep -c 'movea.l #8f\|0x3033,0x0800\|0x0002\\n8:' "$T/$1-a.c" | grep -qx 3 || fail "sw_base did not rewrite $1"
	$CC $AMIX_CFLAGS -o "$T/$1-a" "$T/$1-a.c" || fail "the switch probe $1-a did not build"
}
for shape in load bf const bias; do
	case $shape in load|bf) p=sw-w-$shape ;; *) p=sw-$shape ;; esac
	sw_base "$p" ok
	sw_base "$p-movep" ok
	out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/$p-a") || fail "scan060-g14.py on the $shape switch read through %a3: $out"
	echo "$out" | grep ' 1 switch tables sized' >/dev/null || fail "scan060-g14.py did not size the $shape table read through %a3: $out"
	if out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/$p-movep-a"); then
		fail "scan060-g14.py passed a real movep after the $shape table read through %a3: $out"
	fi
	echo "$out" | grep 'HITS 1 .*1 switch tables sized' >/dev/null || fail "scan060-g14.py on the $shape movep probe read through %a3: $out"
done
for base in bad wr; do
	sw_base sw-w-load "$base"
	if out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-w-load-a"); then
		fail "scan060-g14.py sized the byte-indexed table read through %a3 ($base base): $out"
	fi
	echo "$out" | grep 'UNTRUSTWORTHY' >/dev/null && echo "$out" | grep 'no bound check found' >/dev/null ||
		fail "scan060-g14.py on the byte-indexed table read through %a3 ($base base): $out"
done
sw_base sw-w-sload ok
if out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-w-sload-a"); then
	fail "scan060-g14.py sized the unextended-byte table read through %a3: $out"
fi
echo "$out" | grep 'no bound check found' >/dev/null || fail "scan060-g14.py on the unextended-byte table read through %a3: $out"
ok "scan060-g14.py sizes byte-, bit-field-, bias- and constant-indexed tables read through %a3 set to them, catches a movep after each; another base, a base written after, or no bound stay untrustworthy"

# The base set far from the dispatch, out of the window: kept only when the
# register holds the table on every path to the load (base_proofs).
sw_far() {	# sw_far <probe> <loop|call|a0call|join|write>: sw_probe's source, the base set 20+ insns back
	far='\t.rept 20\n\taddq.l #1,%d2\n\t.endr\n'
	reg=a3 load=0x3033
	case $2 in
	loop) set -- "$1" "\tmovea.l #8f,%a3\n\tmoveq #20,%d2\n7:\tsubq.l #1,%d2\n\tbne.s 7b\n$far" ;;
	call) set -- "$1" "\tlea 8f,%a3\n\tjsr swp\n$far" ;;
	a0call) set -- "$1" "\tmovea.l #8f,%a0\n\tjsr swp\n$far"; reg=a0 load=0x3030 ;;
	join) set -- "$1" "\tmovea.l #8f,%a3\n\ttst.l %d1\n\tbeq.s 6f\n\tmovea.l #8f+2,%a3\n6:$far" ;;
	write) set -- "$1" "\tmovea.l #8f,%a3\n\taddq.l #2,%a3\n$far" ;;
	esac
	ins=$(printf '%s' "$2" | sed 's/\\/\\\\/g')	# sed's replacement reads \t and \n
	sed -e "s|move.l %a6,-(%sp)\\\\n|&$ins|" -e "s|\.word 0x303b,0x0806|.word $load,0x0800|" \
		-e 's|\(\.word 0x4efb,0x0002\\n\)"|\18:"|' "$T/$1.c" > "$T/$1-f.c"
	grep -c "\.rept 20\|$load,0x0800\|0x0002\\\\n8:" "$T/$1-f.c" | grep -qx 3 || fail "sw_far did not rewrite $1 ($reg)"
	$CC $AMIX_CFLAGS -o "$T/$1-f" "$T/$1-f.c" || fail "the switch probe $1-f did not build"
}
for shape in loop call; do
	sw_far sw-w-load "$shape"
	sw_far sw-w-load-movep "$shape"
	out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-w-load-f") || fail "scan060-g14.py on the table read through %a3 set far back ($shape): $out"
	echo "$out" | grep ' 1 switch tables sized' >/dev/null || fail "scan060-g14.py did not size the table read through %a3 set far back ($shape): $out"
	if out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-w-load-movep-f"); then
		fail "scan060-g14.py passed a real movep after the table read through %a3 set far back ($shape): $out"
	fi
	echo "$out" | grep 'HITS 1 .*1 switch tables sized' >/dev/null || fail "scan060-g14.py on the movep probe read through %a3 set far back ($shape): $out"
done
for shape in a0call join write; do
	sw_far sw-w-load "$shape"
	if out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-w-load-f"); then
		fail "scan060-g14.py sized the table read through a base not shown to hold it ($shape): $out"
	fi
	echo "$out" | grep 'UNTRUSTWORTHY' >/dev/null && echo "$out" | grep 'no bound check found' >/dev/null ||
		fail "scan060-g14.py on the table read through a base not shown to hold it ($shape): $out"
done
ok "scan060-g14.py sizes a table read through %a3 set to it far back, across a loop or a call, and catches a movep after it; %a0 across a call, another address on one path, or a write after the set stay untrustworthy"

# a byte and bounds no long index (`%dI:l' reads all 32 bits); a long and after it does
sw_probe sw-w-bmask bmask ''
if out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-w-bmask"); then
	fail "scan060-g14.py sized a table indexed after a byte and only: $out"
fi
echo "$out" | grep 'no bound check found' >/dev/null || fail "scan060-g14.py on the byte-and probe: $out"
sw_probe sw-w-bwmask bwmask ''
sw_probe sw-w-bwmask-movep bwmask '"\t.word 0x4e71,0x074c,0x0056\n"'
out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-w-bwmask") || fail "scan060-g14.py on the byte-and then long-and probe: $out"
echo "$out" | grep 'NOTE dispatch at .*the index at most 256; .*sized from its own entries (4, the run ending on an odd word), trusted by shape' >/dev/null ||
	fail "scan060-g14.py on the byte-and then long-and probe, no trusted-by-shape NOTE: $out"
if out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-w-bwmask-movep"); then
	fail "scan060-g14.py passed a real movep after the byte-and then long-and table: $out"
fi
ok "scan060-g14.py takes a byte and as no bound on a long index, and sizes the table by shape once a long and follows it"

# Two dispatches back to back (diffutils 2.8.1 groups_letter_value,
# 2026-10-29), bytes and table words copied from the real binary: the linear
# decode of the first table runs on as `oril #...' through the second
# dispatch's `addib #-101,%d1', so its bound check is only seen after the
# re-sync, and the first round's "unsized" verdict must not outlive it.
b2b_probe() {	# b2b_probe <name> <extra asm string or empty>
	{
		printf '%s\n' '__asm__(".text\n.globl swp\n.type swp,@function\nswp:\n"'
		printf '%s\n' '	"\tmove.l 4(%sp),%d1\n\tmove.b %d1,%d0\n"'
		printf '%s\n' '	"\tadd.b #-69,%d0\n\tcmp.b #9,%d0\n\tbhi.w 9f\n"'
		printf '%s\n' '	"\tand.l #255,%d0\n\tadd.l %d0,%d0\n"'
		printf '%s\n' '	"\t.word 0x303b,0x0806\n\t.word 0x4efb,0x0002\n"'
		printf '%s\n' '	"\t.word 0x0044,0x005a,0x0014,0x0014,0x0014,0x0014,0x0014,0x006e,0x0084,0x0098\n"'
		printf '%s\n' '	"\t.word 0x0601,0xff9b,0x0c01,0x0009\n\tbhi.w 9f\n"'	# addib #-101,%d1; cmpib #9,%d1
		printf '%s\n' '	"\tand.l #255,%d1\n\tadd.l %d1,%d1\n"'
		printf '%s\n' '	"\t.word 0x303b,0x1806\n\t.word 0x4efb,0x0002\n"'
		printf '%s\n' '	"\t.word 0x0018,0x002e,0x0076,0x0076,0x0076,0x0076,0x0076,0x0042,0x0058,0x006c\n"'
		[ -z "$2" ] || printf '\t%s\n' "$2"
		printf '%s\n' '	"\t.fill 0x400,2,0x4e71\n"'
		printf '%s\n' '	"9:\trts\n.size swp,.-swp\n");'
		printf '%s\n' 'int swp(int);'
		printf '%s\n' 'int main(int c, char **v) { return swp(c); }'
	} > "$T/$1.c"
	$CC $AMIX_CFLAGS -o "$T/$1" "$T/$1.c" || fail "the switch probe $1 did not build"
}
b2b_probe sw-b2b ''
b2b_probe sw-b2b-movep '"\t.word 0x074c,0x0056\n"'
out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-b2b") || fail "scan060-g14.py on back-to-back switches: $out"
echo "$out" | grep ' 2 switch tables sized' >/dev/null || fail "scan060-g14.py did not size both back-to-back tables: $out"
if out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-b2b-movep"); then
	fail "scan060-g14.py passed a real movep after back-to-back tables: $out"
fi
echo "$out" | grep 'HITS 1 .*2 switch tables sized' >/dev/null || fail "scan060-g14.py on the back-to-back movep probe: $out"
ok "scan060-g14.py sizes back-to-back switch tables whose bound check the first decode swallowed, still catches a movep"

# The stock AT&T compiler's switch (libc.so's static getutx.o, _getutxid,
# linked by coreutils who/users/pinky, 2026-10-29), bytes copied from the
# real binary: the bound check is cmpa (`moveq #8,%d1; cmpal %d1,%a0; bhiw'),
# the index load a full-format `movew %pc@(T,%a0:l:2),%d1', and an
# `illegal' word plus the entry count sit between the jmp and the table.
att_probe() {	# att_probe <name> <extra asm string or empty>
	{
		printf '%s\n' '__asm__(".text\n.globl swp\n.type swp,@function\nswp:\n"'
		printf '%s\n' '	"\tmove.l 4(%sp),%a0\n\tmoveq #8,%d1\n\tcmpa.l %d1,%a0\n\tbhi.w 9f\n"'
		printf '%s\n' '	"\t.word 0x323b,0x8b30,0x0000,0x000e\n"'	# movew %pc@(T,%a0:l:2),%d1
		printf '%s\n' '	"\t.word 0x4efb,0x1006\n\t.word 0x4afc,0x0009\n"'	# jmp %pc@(T,%d1:w); illegal; 9
		printf '%s\n' '	"\t.word 0x008a,0x0012,0x0012,0x0012,0x0012,0x0026,0x0026,0x0026,0x0026\n"'
		[ -z "$2" ] || printf '\t%s\n' "$2"
		printf '%s\n' '	"\t.fill 0x400,2,0x4e71\n"'
		printf '%s\n' '	"9:\trts\n.size swp,.-swp\n");'
		printf '%s\n' 'int swp(int);'
		printf '%s\n' 'int main(int c, char **v) { return swp(c); }'
	} > "$T/$1.c"
	$CC $AMIX_CFLAGS -o "$T/$1" "$T/$1.c" || fail "the switch probe $1 did not build"
}
att_probe sw-att ''
att_probe sw-att-movep '"\t.word 0x074c,0x0056\n"'
out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-att") || fail "scan060-g14.py on the AT&T cmpa switch: $out"
echo "$out" | grep ' 1 switch tables sized' >/dev/null || fail "scan060-g14.py did not size the AT&T cmpa table: $out"
if out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-att-movep"); then
	fail "scan060-g14.py passed a real movep after the AT&T cmpa table: $out"
fi
echo "$out" | grep 'HITS 1 .*1 switch tables sized' >/dev/null || fail "scan060-g14.py on the AT&T movep probe: $out"
ok "scan060-g14.py sizes the stock AT&T compiler's cmpa-bounded switch table, still catches a movep"

# Two bound forms of the toolchain's own libstdc++.a (CDE 2.5.3, 2026-11-19),
# the dispatch words copied from it:
#   dsn  libiberty's d_special_name: `addib #-65,%d0 ; cmpib #53,%d0 ; bls
#        block', the block (entered only so) `andil #255,%d0 ; addl ; movew
#        %pc@(T,%d0:l) ; jmp': 54 entries, not the mask's 256;
#   cti  std::ctype<char>::is: `moveq #64,%d0 ; cmpl %d1,%d0 ; bltw out ;
#        bcsw out ; addl %d1,%d1 ; movew %a2@(0,%d1:l),%d0 ; jmp', %a2 set
#        to T by `moveal #T,%a2' before the loop: 65 entries.
# Each table's entries land on the function's first instruction; the words
# after it (nops: odd) do not.
# The negatives: the bound widened past the table, a way in or a bound on
# another register, a byte bound on a word-masked index, the bound branch
# removed, a base that is not T, and the base written on a path back to
# the dispatch.
lib_probe() {	# lib_probe <name> <dsn|cti> <variant> <extra asm string or empty>
	{
		printf '%s\n' '__asm__(".text\n.globl swp\n.type swp,@function\nswp:\n"'
		if [ "$2" = dsn ]; then
			printf '%s\n' '	"4:\tmove.l 4(%sp),%a0\n\tmove.b 1(%a0),%d0\n\tadd.b #-65,%d0\n"'
			case "$3" in
			wide) printf '%s\n' '	"\tcmp.b #60,%d0\n\tbls.s 1f\n"' ;;
			way) printf '%s\n' '	"\tcmp.b #53,%d0\n\tbls.s 1f\n\ttst.b %d1\n\tbne.s 1f\n"' ;;
			reg) printf '%s\n' '	"\tcmp.b #53,%d1\n\tbls.s 1f\n"' ;;
			*) printf '%s\n' '	"\tcmp.b #53,%d0\n\tbls.s 1f\n"' ;;
			esac
			printf '%s\n' '	"\trts\n"'
			if [ "$3" = word ]; then
				printf '%s\n' '	"1:\tand.l #65535,%d0\n"'
			else
				printf '%s\n' '	"1:\tand.l #255,%d0\n"'
			fi
			printf '%s\n' '	"\tadd.l %d0,%d0\n\t.word 0x303b,0x0806\n\t.word 0x4efb,0x0002\n"'
			printf '%s\n' '	"2:\t.rept 54\n\t.word 4b-2b\n\t.endr\n"'
		else
			printf '%s\n' '	"4:\tmovem.l %d2-%d6/%a2,-(%sp)\n\tmove.l 28(%sp),%d1\n\tmoveq #0,%d2\n"'
			if [ "$3" = base ]; then
				printf '%s\n' '	"\tmovea.l #2f+2,%a2\n"'
			else
				printf '%s\n' '	"\tmovea.l #2f,%a2\n"'
			fi
			case "$3" in
			wide) printf '%s\n' '	"3:\tmoveq #127,%d0\n\tcmp.l %d1,%d0\n\tblt.w 9f\n\tbcs.w 9f\n"' ;;
			reg) printf '%s\n' '	"3:\tmoveq #64,%d0\n\tcmp.l %d2,%d0\n\tblt.w 9f\n\tbcs.w 9f\n"' ;;
			nobound) printf '%s\n' '	"3:\tmoveq #64,%d0\n\tcmp.l %d1,%d0\n\tblt.w 9f\n"' ;;
			*) printf '%s\n' '	"3:\tmoveq #64,%d0\n\tcmp.l %d1,%d0\n\tblt.w 9f\n\tbcs.w 9f\n"' ;;
			esac
			printf '%s\n' '	"\tadd.l %d1,%d1\n\t.word 0x3032,0x1800\n\t.word 0x4efb,0x0002\n"'
			printf '%s\n' '	"2:\t.rept 65\n\t.word 4b-2b\n\t.endr\n"'
		fi
		[ -z "$4" ] || printf '\t%s\n' "$4"
		printf '%s\n' '	"\t.fill 0x40,2,0x4e71\n"'
		if [ "$2" = cti ]; then
			if [ "$3" = loop ]; then
				printf '%s\n' '	"\taddq.l #2,%a2\n\tbra.w 3b\n"'
			else
				printf '%s\n' '	"\taddq.l #1,%d2\n\tbra.w 3b\n"'
			fi
			printf '%s\n' '	"9:\tmovem.l (%sp)+,%d2-%d6/%a2\n"'
		fi
		printf '%s\n' '	"\t.fill 0x200,2,0x4e71\n\trts\n.size swp,.-swp\n");'
		printf '%s\n' 'int swp(int);'
		printf '%s\n' 'int main(int c, char **v) { return swp(c); }'
	} > "$T/$1.c"
	$CC $AMIX_CFLAGS -o "$T/$1" "$T/$1.c" || fail "the libstdc++ switch probe $1 did not build"
}
for form in dsn cti; do
	want=' 1 switch tables sized'
	lib_probe "sw-$form" $form ok ''
	lib_probe "sw-$form-movep" $form ok '"\t.word 0x074c,0x0056\n"'
	out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-$form") || fail "scan060-g14.py on the $form switch: $out"
	echo "$out" | grep "$want" >/dev/null || fail "scan060-g14.py did not size the $form table: $out"
	if out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-$form-movep"); then
		fail "scan060-g14.py passed a real movep after the $form table: $out"
	fi
	echo "$out" | grep 'HITS 1 .*1 switch tables sized' >/dev/null || fail "scan060-g14.py on the $form movep probe: $out"
	if [ $form = dsn ]; then negs="wide way reg word"; else negs="wide reg nobound base loop"; fi
	for v in $negs; do
		lib_probe "sw-$form-$v" $form $v ''
		if out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-$form-$v"); then
			fail "scan060-g14.py sized the $form table with the bound $v: $out"
		fi
		case "$form-$v" in
		dsn-wide) want='x61 has 7 entries not landing' ;;
		dsn-way|dsn-reg) want='x256 has 202 entries not landing on code in the function (first: #54)' ;;
		cti-wide) want='x128 has 63 entries not landing' ;;
		*) want='no bound check found' ;;
		esac
		echo "$out" | grep UNTRUSTWORTHY >/dev/null && echo "$out" | grep "$want" >/dev/null ||
			fail "scan060-g14.py on the $form $v probe, not '$want': $out"
	done
done
ok "scan060-g14.py sizes libstdc++'s d_special_name table (x54, by its bls ways in) and ctype<char>::is table (x65, the bound past a blt, the base moveal #T), catches a movep after each; widened, unbounded, other-register, narrower-than-mask, missing, wrong-base and base-rewritten bounds stay untrustworthy"

# The same ctype<char>::is form in the toolchain's shared libstdc++.so.6
# (276ef49, 2026-11-22): position-independent, the table's address loaded
# from the GOT, `lea %pc@(GOT),%a5 ; ... ; moveal %a5@(d),%a2', the slot
# an R_68K_RELATIVE to the table after the jmp; with a 32-bit displacement
# (as in libstdc++.so.6) and a 16-bit one.  The negatives: the bound branch
# removed, a slot to the table plus 2, %a5 set to other than the GOT, and
# the base written on a path back to the dispatch.
pic_probe() {	# pic_probe <name> <variant> <extra asm string or empty>
	{
		printf '%s\n' '__asm__(".text\n.globl swp\n.type swp,@function\nswp:\n"'
		printf '%s\n' '	"4:\tmovem.l %d2-%d6/%a2/%a5,-(%sp)\n\tlea (%pc, _GLOBAL_OFFSET_TABLE_@GOTPC), %a5\n"'
		[ "$2" != a5 ] || printf '%s\n' '	"\tlea 2f(%pc),%a5\n"'
		printf '%s\n' '	"\tmove.l 32(%sp),%d1\n\tmoveq #0,%d2\n"'
		case "$2" in
		word) printf '%s\n' '	"\tmove.l 2f@GOT.w(%a5),%a2\n"' ;;
		slot) printf '%s\n' '	"\tmove.l 5f@GOT(%a5),%a2\n"' ;;
		*) printf '%s\n' '	"\tmove.l 2f@GOT(%a5),%a2\n"' ;;
		esac
		if [ "$2" = nobound ]; then
			printf '%s\n' '	"3:\tmoveq #64,%d0\n\tcmp.l %d1,%d0\n\tblt.w 9f\n"'
		else
			printf '%s\n' '	"3:\tmoveq #64,%d0\n\tcmp.l %d1,%d0\n\tblt.w 9f\n\tbcs.w 9f\n"'
		fi
		printf '%s\n' '	"\tadd.l %d1,%d1\n\t.word 0x3032,0x1800\n\t.word 0x4efb,0x0002\n"'
		printf '%s\n' '	"2:\t.word 4b-2b\n5:\t.rept 64\n\t.word 4b-2b\n\t.endr\n"'
		[ -z "$3" ] || printf '\t%s\n' "$3"
		printf '%s\n' '	"\t.fill 0x40,2,0x4e71\n"'
		if [ "$2" = loop ]; then
			printf '%s\n' '	"\taddq.l #2,%a2\n\tbra.w 3b\n"'
		else
			printf '%s\n' '	"\taddq.l #1,%d2\n\tbra.w 3b\n"'
		fi
		printf '%s\n' '	"9:\tmovem.l (%sp)+,%d2-%d6/%a2/%a5\n\t.fill 0x200,2,0x4e71\n\trts\n.size swp,.-swp\n");'
	} > "$T/$1.c"
	$CC $AMIX_CFLAGS -fPIC -shared -o "$T/$1" "$T/$1.c" || fail "the PIC switch probe $1 did not build"
}
for v in ok word; do
	pic_probe "libsw-pic-$v.so" $v ''
	out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/libsw-pic-$v.so") || fail "scan060-g14.py on the PIC $v switch: $out"
	echo "$out" | grep ' 1 switch tables sized' >/dev/null || fail "scan060-g14.py did not size the PIC $v table: $out"
done
pic_probe libsw-pic-movep.so ok '"\t.word 0x074c,0x0056\n"'
if out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/libsw-pic-movep.so"); then
	fail "scan060-g14.py passed a real movep after the PIC table: $out"
fi
echo "$out" | grep 'HITS 1 .*1 switch tables sized' >/dev/null || fail "scan060-g14.py on the PIC movep probe: $out"
for v in nobound slot a5 loop; do
	pic_probe "libsw-pic-$v.so" $v ''
	if out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/libsw-pic-$v.so"); then
		fail "scan060-g14.py sized the PIC table with $v: $out"
	fi
	echo "$out" | grep UNTRUSTWORTHY >/dev/null && echo "$out" | grep 'no bound check found' >/dev/null ||
		fail "scan060-g14.py on the PIC $v probe, not 'no bound check found': $out"
done
ok "scan060-g14.py sizes libstdc++.so.6's PIC ctype<char>::is table (x65, the base from a GOT slot relocated to it, %a5 the GOT; 32- and 16-bit displacements), catches a movep after it; no bound, a slot to another address, %a5 not the GOT and a base rewritten stay untrustworthy"

# One instruction between the table load and the jmp (libstdc++'s
# std::__facet_shims::__time_get<char>, CDE 2.5.3, 2026-11-19: `andil #255,
# %d0 ; addl ; movew %pc@(T,%d0:l),%d0 ; moveal %a0@,%a1 ; jmp'), no bound
# check: sized by the trusted-by-shape rule (a NOTE naming the instruction),
# a movep after the table still caught.  Refused: an instruction there that
# writes the index, two instructions, a call there, and a branch landing on
# it (past the load).
btw_probe() {	# btw_probe <name> <ok|idx|two|flow|land> <extra asm string or empty>
	{
		printf '%s\n' '__asm__(".text\n.globl swp\n.type swp,@function\nswp:\n"'
		printf '%s\n' '	"\tmove.l %a2,-(%sp)\n\tmove.l 8(%sp),%d0\n\tmove.l 12(%sp),%a0\n"'
		[ "$2" != land ] || printf '%s\n' '	"\ttst.l %d0\n\tbeq.s 7f\n"'
		if [ "$2" = two ]; then	# movew %pc@(T,%d0:l),%d0, T past one or two 2-byte instructions and the jmp
			printf '%s\n' '	"\tandi.l #255,%d0\n\tadd.l %d0,%d0\n\t.word 0x303b,0x080a\n"'
		else
			printf '%s\n' '	"\tandi.l #255,%d0\n\tadd.l %d0,%d0\n\t.word 0x303b,0x0808\n"'
		fi
		case "$2" in
		idx) printf '%s\n' '	"\tmoveq #0,%d0\n"' ;;
		two) printf '%s\n' '	"\tmovea.l (%a0),%a1\n\tmovea.l (%a0),%a1\n"' ;;
		flow) printf '%s\n' '	"\tjsr (%a2)\n"' ;;
		*) printf '%s\n' '	"7:\tmovea.l (%a0),%a1\n"' ;;
		esac
		printf '%s\n' '	"\t.word 0x4efb,0x0002\n"'	# jmp %pc@(T,%d0:w)
		printf '%s\n' '	"\t.word 0x074c,0x0056,0x0056,0x0056\n"'
		[ -z "$3" ] || printf '\t%s\n' "$3"
		printf '%s\n' '	"\t.fill 0x400,2,0x4e71\n\tmove.l (%sp)+,%a2\n\trts\n.size swp,.-swp\n");'
		printf '%s\n' 'int swp(int, void *);'
		printf '%s\n' 'int main(int c, char **v) { return swp(c, v); }'
	} > "$T/$1.c"
	$CC $AMIX_CFLAGS -o "$T/$1" "$T/$1.c" || fail "the between probe $1 did not build"
}
btw_probe sw-btw ok ''
btw_probe sw-btw-movep ok '"\t.word 0x4e71,0x074c,0x0056\n"'
out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-btw") || fail "scan060-g14.py on the one-between switch: $out"
echo "$out" | grep ' 1 switch tables sized' >/dev/null &&
	echo "$out" | grep "NOTE dispatch at .*sized from its own entries (4, the run ending on an odd word), trusted by shape; \`moveal %a0@,%a1' between the table load and the jmp" >/dev/null ||
	fail "scan060-g14.py did not size the one-between table by shape with its NOTE: $out"
if out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-btw-movep"); then
	fail "scan060-g14.py passed a real movep after the one-between table: $out"
fi
echo "$out" | grep 'HITS 1 .*1 switch tables sized' >/dev/null || fail "scan060-g14.py on the one-between movep probe: $out"
for v in idx two flow land; do
	btw_probe "sw-btw-$v" $v ''
	if out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-btw-$v"); then
		fail "scan060-g14.py sized the one-between table with $v: $out"
	fi
	echo "$out" | grep UNTRUSTWORTHY >/dev/null && echo "$out" | grep 'x256 has 255 entries not landing on code in the function (first: #1)' >/dev/null ||
		fail "scan060-g14.py on the one-between $v probe: $out"
done
ok "scan060-g14.py sizes a table with one instruction between its load and the jmp by shape (a NOTE naming it), catches a movep after it; one writing the index, two, a call and a branch landing on it stay untrustworthy"

# scan060.py's hits inside an instruction (CDE 2.5.3's dtwm, its dispatch,
# table and the instruction after it copied from the binary): scan060.py
# ends a table at the smallest positive word it meets before that end, and
# the 0x0024 at T+0x24 is the displacement of `movel %sp@(36),0x803b0588'
# (23ef 0024 803b 0588) at T+0x22, just after the 17-entry table.  It
# resumes there, reads `0024 803b' as an orib and the 0588 inside the movel
# as a movepw.  The gate explains that hit as a decode out of sync; a hit
# named at an instruction start of the same program stays unexplained.
mid_probe() {	# mid_probe <name>
	{
		printf '%s\n' '__asm__(".text\n.globl swp\n.type swp,@function\nswp:\n"'
		printf '%s\n' '	"\tmove.l 4(%sp),%d2\n\tcmp.b #16,%d2\n\tbhi.w 9f\n\tand.l #255,%d2\n\tadd.l %d2,%d2\n"'
		printf '%s\n' '	"\t.word 0x303b,0x2806\n\t.word 0x4efb,0x0002\n"'	# movew %pc@(T,%d2:l),%d0; jmp
		printf '%s\n' '	"\t.word 0x0068,0x0068,0x01c8,0x0068,0x01b8,0x0068,0x0068,0x0068,0x01a8\n"'
		printf '%s\n' '	"\t.word 0x0068,0x0068,0x0068,0x0068,0x0068,0x0068,0x0068,0x01d8\n"'
		printf '%s\n' '	"\t.word 0x23ef,0x0024,0x803b,0x0588\n"'	# movel %sp@(36),0x803b0588
		printf '%s\n' '	"\t.fill 0x200,2,0x4e71\n9:\trts\n.size swp,.-swp\n");'
		printf '%s\n' 'int swp(int);'
		printf '%s\n' 'int main(int c, char **v) { return swp(c); }'
	} > "$T/$1.c"
	$CC $AMIX_CFLAGS -o "$T/$1" "$T/$1.c" || fail "the mid-instruction probe $1 did not build"
}
mid_probe sw-mid
amix_pm_scan060 "$T/sw-mid" > "$T/sw-mid.hits" 2>&1 && fail "scan060.py found no hit in the mid-instruction probe: it tests nothing"
grep 'movepw' "$T/sw-mid.hits" >/dev/null || fail "scan060.py's hit in the mid-instruction probe is no movepw: $(cat "$T/sw-mid.hits")"
out=$(amix_g14_scan3 "$T/sw-mid" 2>&1) || fail "the D4 gate did not explain scan060.py's hit inside an instruction: $out"
echo "$out" | grep '1 inside an instruction of the re-synced listing' >/dev/null ||
	fail "the D4 gate explained the mid-instruction probe, but not as inside an instruction: $out"
jt=$("$OBJDUMP" -d "$T/sw-mid" | awk '$2 == "4efb" && $3 == "0002" { sub(":", "", $1); print $1; exit }')
[ -n "$jt" ] || fail "no dispatch in the mid-instruction probe"
mv=$(printf '%08x' $((0x$jt + 4 + 0x22)))	# the movel just after the 17-entry table
printf '  HITS 1    sw-mid!sw-mid (1 insns, 1 switch tables skipped)\n      %s <swp+0x0> movepw %%d2,%%a0@(12079)  -- movepw (not implemented on the 060)\n' "$mv" > "$T/sw-mid.start"
if out=$(python3 "$G14S" --objdump "$OBJDUMP" --explain "$T/sw-mid.start" "$T/sw-mid"); then
	fail "scan060-g14.py explained a hit at an instruction start: $out"
fi
echo "$out" | grep "UNEXPLAINED sw-mid: 1 of 1 .*$mv" >/dev/null || fail "scan060-g14.py on a hit at an instruction start: $out"
ok "the D4 gate explains a scan060.py hit inside an instruction of the re-synced listing as a decode out of sync; a hit at an instruction start stays unexplained"

# scan060.py's hits in a shared object (linked at 0: addresses of fewer than
# 8 digits; libXaw.so.6.1's 22c51, 2026-11-22).  A 2-entry table, then
# `move.w #9,%d0' and two `pea 1' (libXaw's): scan060.py ends the table at
# the 0x0009, resumes at T+9 and reads `01 48 78 00' at T+11 as a movepl, at
# an odd address.  The D4 gate explains it; a hit file whose hit lines are
# fewer than its HITS count is refused; a real movep in the shared object
# still fails.
so_probe() {	# so_probe <name> <extra asm string or empty>
	{
		printf '%s\n' '__asm__(".text\n.globl swp\n.type swp,@function\nswp:\n"'
		printf '%s\n' '	"\tmove.l 4(%sp),%d0\n\tcmp.l #1,%d0\n\tbhi.w 9f\n\tadd.l %d0,%d0\n"'
		printf '%s\n' '	"\t.word 0x303b,0x0806\n\t.word 0x4efb,0x0002\n"'	# movew %pc@(T,%d0:l),%d0; jmp
		printf '%s\n' '	"\t.word 0x0040,0x0040\n\tmove.w #9,%d0\n\tpea 1\n\tpea 1\n"'
		[ -z "$2" ] || printf '\t%s\n' "$2"
		printf '%s\n' '	"\t.fill 0x40,2,0x4e71\n9:\trts\n.size swp,.-swp\n");'
	} > "$T/$1.c"
	$CC $AMIX_CFLAGS -shared -o "$T/$1" "$T/$1.c" || fail "the shared object probe $1 did not build"
}
so_probe libsw.so ''
so_probe libswm.so '"\t.word 0x074c,0x0056\n"'
[ "$(od -An -tx1 -j16 -N2 "$T/libsw.so" | tr -d ' ')" = 0003 ] || fail "libsw.so is not a shared object (ET_DYN)"
amix_pm_scan060 "$T/libsw.so" > "$T/libsw.hits" 2>&1 && fail "scan060.py found no hit in the shared object probe: it tests nothing"
grep -E '^ +[0-9a-f]{1,7} <[^>]*> movepl ' "$T/libsw.hits" >/dev/null ||
	fail "scan060.py's hit in the shared object probe is no movepl at a short address: $(cat "$T/libsw.hits")"
out=$(amix_g14_scan3 "$T/libsw.so" 2>&1) || fail "the D4 gate did not explain scan060.py's hit in a shared object: $out"
echo "$out" | grep 'at odd addresses' >/dev/null || fail "the D4 gate explained the shared object, but not as odd: $out"
nh=$(grep -cE '^ +[0-9a-f]+ <[^>]*> \S.*  -- ' "$T/libsw.hits")
{ printf '  HITS %d    libsw.so!libsw.so (1 insns, 1 switch tables skipped)\n' $((nh + 1)); grep -v '^ *HITS ' "$T/libsw.hits"; } > "$T/libsw.short"
if out=$(python3 "$G14S" --objdump "$OBJDUMP" --explain "$T/libsw.short" "$T/libsw.so"); then
	fail "scan060-g14.py explained a hit file with fewer hit lines than its HITS count: $out"
fi
echo "$out" | grep "hit lines are not as many as its HITS lines count" >/dev/null || fail "scan060-g14.py on the short hit file: $out"
if out=$(amix_g14_scan3 "$T/libswm.so" 2>&1); then
	fail "the D4 gate passed a real movep in a shared object: $out"
fi
echo "$out" | grep 'HITS 1 ' >/dev/null || fail "scan060-g14.py on the shared object movep probe: $out"
ok "the D4 gate explains scan060.py's odd-address hit in a shared object (an address of fewer than 8 digits), refuses a hit file that lost hit lines, and fails a real movep in a shared object"

# A sized data object in .text (values-Xa.o's _lib_version, which the period
# toolchain links): objdump -d dumps it as hex up to the next symbol, and the
# dump's lines pass for instructions.  The object's own words read as a 64-bit
# mulu; the code after it holds a real 64-bit mulsl or nothing.
obj_probe() {	# obj_probe <name> <extra asm string or empty>
	{
		printf '%s\n' '__asm__(".text\n.globl swp\n.type swp,@function\nswp:\n"'
		printf '%s\n' '	"\tmove.l 4(%sp),%d0\n\tbra.s 1f\n"'
		printf '%s\n' '	"\t.globl lvx\n\t.type lvx,@object\nlvx:\t.word 0x4c00,0x0400\n\t.size lvx,4\n"'
		printf '%s\n' '	"1:\tnop\n"'
		[ -z "$2" ] || printf '\t%s\n' "$2"
		printf '%s\n' '	"\t.fill 0x40,2,0x4e71\n\trts\n.size swp,.-swp\n");'
		printf '%s\n' 'int swp(int);'
		printf '%s\n' 'int main(int c, char **v) { return swp(c); }'
	} > "$T/$1.c"
	$CC $AMIX_CFLAGS -o "$T/$1" "$T/$1.c" || fail "the data object probe $1 did not build"
}
obj_probe obj ''
obj_probe obj-mul '"\t.word 0x4c01,0x0c02\n"'
lvx=$("$NM" "$T/obj-mul" | awk '$3 == "lvx" { print $1 }')
mul=$(printf '0x%08x' $((0x$lvx + 6)))
out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/obj") || fail "scan060-g14.py on the data object probe: $out"
echo "$out" | grep 'NOTE data object in .text at 0x[0-9a-f]*: lvx, 4 bytes' >/dev/null ||
	fail "scan060-g14.py gave no data object NOTE: $out"
if out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/obj-mul"); then
	fail "scan060-g14.py passed a real 64-bit mulsl after a data object: $out"
fi
echo "$out" | grep "HITS 1 " >/dev/null && echo "$out" | grep "^    $mul mulsl" >/dev/null ||
	fail "scan060-g14.py on the data object mulsl probe, not one hit at $mul: $out"
# the control: the same scanner with objdump -d and no data objects reads the
# object's hex dump as code
sed 's/^    cmd = \[tool, "-D", /    cmd = [tool, "-d", /; s/^    objs = data_objects(data, secs)$/    objs = {}/' \
	"$G14S" > "$T/scan060-g14-d.py"
[ "$(diff "$G14S" "$T/scan060-g14-d.py" | grep -c '^>')" = 2 ] ||
	fail "control: the -d copy of scan060-g14.py is not two lines changed"
if out=$(python3 "$T/scan060-g14-d.py" --objdump "$OBJDUMP" "$T/obj"); then
	fail "control: the -d scanner passed the data object probe: it tests nothing: $out"
fi
ok "scan060-g14.py decodes a data object in .text as data (a NOTE), catches a real 64-bit mulsl after it; the -d scanner reads the object's hex dump as code"

# An unstripped shared library (libamixrt.so.1 ships so): its .debug_*
# sections sit at address 0, and one longer than .text's start overlaps
# .text's address range.  -D with an address range alone decodes it too;
# its words here read as movep.
cat > "$T/dbg.c" <<'EOF'
__asm__(".section .debug_loclists,\"\",@progbits\n\t.fill 0x1000,4,0x038a0401\n\t.previous");
int dbg(int x) { return x + 1; }
EOF
$CC $AMIX_CFLAGS -g -fPIC -shared -o "$T/libdbg.so" "$T/dbg.c" || fail "the debug-section library did not build"
"$OBJDUMP" -h "$T/libdbg.so" | grep -q ' \.debug_loclists ' || fail "libdbg.so has no .debug_loclists"
out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/libdbg.so") || fail "scan060-g14.py decoded a .debug section of libdbg.so as code: $out"
echo "$out" | grep 'CLEAN libdbg.so' >/dev/null || fail "scan060-g14.py on libdbg.so: $out"
# the control: no -j and every section's listing kept, as -D gives them
sed 's/^    if sec:$/    if False:/; s/^            keep = line.rstrip("\\n") == .*$/            keep = True/' \
	"$G14S" > "$T/scan060-g14-noj.py"
[ "$(diff "$G14S" "$T/scan060-g14-noj.py" | grep -c '^>')" = 2 ] ||
	fail "control: the copy of scan060-g14.py that keeps every section is not two lines changed"
if out=$(python3 "$T/scan060-g14-noj.py" --objdump "$OBJDUMP" "$T/libdbg.so"); then
	fail "control: the scanner that keeps every section passed libdbg.so: it tests nothing: $out"
fi
echo "$out" | grep 'movep' >/dev/null || fail "control: the scanner that keeps every section failed libdbg.so, but not on movep: $out"
ok "scan060-g14.py decodes only the executable sections of an unstripped shared library; keeping every section -D lists, its .debug section reads as movep"

# A period kernel's section headers: .text's sh_name is 0 and the string
# table starts ".text", so readelf names it .text and objdump names it ""
# (`-j .text' finds nothing).  Built here: four nops, then a 64-bit mulsl or
# not, then rts.
sh0_probe() {	# sh0_probe <file> <code words, hex>
	python3 - "$1" "$2" <<'EOF'
import struct, sys
code = bytes.fromhex(sys.argv[2])
strtab = b".text\0.shstrtab\0"
text_off = 52
str_off = text_off + len(code)
sh_off = (str_off + len(strtab) + 3) & ~3
eh = struct.pack(">16sHHIIIIIHHHHHH", b"\x7fELF\x01\x02\x01" + b"\0" * 9, 2, 4, 1, 0, 0, sh_off, 0,
                 52, 32, 0, 40, 3, 2)
shdrs = struct.pack(">10I", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
shdrs += struct.pack(">10I", 0, 1, 6, 0, text_off, len(code), 0, 0, 4, 0)
shdrs += struct.pack(">10I", 6, 3, 0, 0, str_off, len(strtab), 0, 0, 1, 0)
img = eh + code + strtab
img += b"\0" * (sh_off - len(img)) + shdrs
open(sys.argv[1], "wb").write(img)
EOF
}
sh0_probe "$T/sh0" 4e714e714e714e714e75
sh0_probe "$T/sh0-mul" 4e714e714e714e714c010c024e75
if "$OBJDUMP" -D -j .text "$T/sh0" >/dev/null 2>&1; then
	fail "the sh0 probe: objdump -j .text found its code section: it tests nothing"
fi
out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sh0") || fail "scan060-g14.py on the sh0 probe: $out"
echo "$out" | grep 'CLEAN sh0 (5 insns' >/dev/null || fail "scan060-g14.py did not decode the sh0 probe's 5 insns: $out"
if out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sh0-mul"); then
	fail "scan060-g14.py passed the sh0 probe's 64-bit mulsl: $out"
fi
echo "$out" | grep '0x00000008 mulsl' >/dev/null || fail "scan060-g14.py on the sh0 mulsl probe: $out"
ok "scan060-g14.py decodes a code section objdump names \"\" (sh_name 0, a string table that starts .text), catches a 64-bit mulsl in it"

# Three more shapes from perl 5.8.9 (2026-10-30), each dispatched the GCC 14
# way (`addl %d1,%d1; movew %pc@(T,%d1:l),%d1; jmp %pc@(T,%d1:w)'):
#   mask   switch (x & 3) -- `moveq #3,%d0; andl %d0,%d1', no compare at all
#          (sdbm's Duff's device, Perl_ck_fun);
#   entry  the dispatch block is only entered by `cmpiw #3,%d1; blsw' above
#          an rts (Perl_ref);
#   cmpmid the bound `moveq #2,%d7; ...; cmpl %d1,%d7; bcs' with another
#          compare of %d7 in between (Perl_pv_uni_display).
shape_probe() {	# shape_probe <name> <prologue asm> <entries> <extra asm or empty>
	{
		printf '%s\n' '__asm__(".text\n.globl swp\n.type swp,@function\nswp:\n"'
		printf '\t%s\n' "$2"
		printf '%s\n' '	"\t.word 0xd281,0x323b,0x1806,0x4efb,0x1002\n"'
		printf '\t"\\t.word %s\\n"\n' "$3"
		[ -z "$4" ] || printf '\t%s\n' "$4"
		printf '%s\n' '	"\t.fill 0x400,2,0x4e71\n"'
		printf '%s\n' '	"9:\trts\n.size swp,.-swp\n");'
		printf '%s\n' 'int swp(int);'
		printf '%s\n' 'int main(int c, char **v) { return swp(c); }'
	} > "$T/$1.c"
	$CC $AMIX_CFLAGS -o "$T/$1" "$T/$1.c" || fail "the switch probe $1 did not build"
}
for shape in mask entry cmpmid; do
	case $shape in
	mask)   pro='"\tmove.l 4(%sp),%d1\n\tmoveq #3,%d0\n\tand.l %d0,%d1\n"'; ent='0x0040,0x0040,0x0040,0x0040' ;;
	entry)  pro='"\tmove.l 4(%sp),%d1\n\tcmp.w #3,%d1\n\tbls.w 1f\n\trts\n1:\n"'; ent='0x0040,0x0040,0x0040,0x0040' ;;
	cmpmid) pro='"\tmove.l 4(%sp),%d0\n\tmoveq #2,%d7\n\tcmp.l %d0,%d7\n\tbcc.w 9f\n\tmove.l %d0,%d1\n\tsubq.l #3,%d1\n\tcmp.l %d1,%d7\n\tbcs.w 9f\n"'; ent='0x0040,0x0040,0x0040' ;;
	esac
	shape_probe "sw-$shape" "$pro" "$ent" ''
	shape_probe "sw-$shape-movep" "$pro" "$ent" '"\t.word 0x074c,0x0056\n"'
	out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-$shape") || fail "scan060-g14.py on the $shape switch: $out"
	echo "$out" | grep ' 1 switch tables sized' >/dev/null || fail "scan060-g14.py did not size the $shape table: $out"
	if out=$(python3 "$G14S" --objdump "$OBJDUMP" "$T/sw-$shape-movep"); then
		fail "scan060-g14.py passed a real movep after the $shape table: $out"
	fi
	echo "$out" | grep 'HITS 1 .*1 switch tables sized' >/dev/null || fail "scan060-g14.py on the $shape movep probe: $out"
done
ok "scan060-g14.py sizes mask-bounded, entry-bounded and compare-interleaved switch tables, still catches a movep after each"

# The toolchain identity (gcc14-env.sh): a prefix whose specs differ from the
# pin by one byte is refused before anything builds; the return-value ABI
# self-check passes the pinned compiler.  Where a pre-fix control compiler is
# at hand (AMIX_G14_E316F1B, default the gcc14-cross-amix checkout beside the
# main working tree, build/prefix-e316f1b: pointers in %d0 only, small
# structs in registers), the self-check must reject that compiler too.
FP="$T/fakeprefix"
cp -as "$AMIX_GCC14_PREFIX" "$FP"
rm "$FP/lib/gcc/m68k-elf/14.2.0/specs"
{ cat "$AMIX_GCC14_PREFIX/lib/gcc/m68k-elf/14.2.0/specs"; echo; } > "$FP/lib/gcc/m68k-elf/14.2.0/specs"
if (AMIX_GCC14_PREFIX="$FP"; export AMIX_GCC14_PREFIX; . "$AMIX_PKG_COMMON/amix-env.sh") > "$T/pin.log" 2>&1; then
	fail "amix-env.sh accepted a prefix whose specs differ from the pin"
fi
grep 'not the pinned toolchain' "$T/pin.log" >/dev/null && grep 'specs:' "$T/pin.log" >/dev/null ||
	{ cat "$T/pin.log" >&2; fail "the pin refusal does not name specs"; }
amix_g14_abi_selfcheck "$AMIX_GCC14_CC" >/dev/null 2>&1 || fail "the ABI self-check rejected the pinned compiler"
if [ -z "${AMIX_G14_E316F1B:-}" ]; then
	_g=$(git -C "$AMIX_TOP" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) &&
		AMIX_G14_E316F1B=$(dirname "$(dirname "$_g")")/gcc14-cross-amix/build/prefix-e316f1b
fi
OLDCC="${AMIX_G14_E316F1B:-}/bin/m68k-elf-gcc"
if [ -x "$OLDCC" ]; then
	if amix_g14_abi_selfcheck "$OLDCC" >/dev/null 2>&1; then fail "the ABI self-check passed the e316f1b compiler"; fi
	ok "toolchain pin refuses a one-byte specs change; ABI self-check passes the pinned prefix, rejects e316f1b"
else
	ok "toolchain pin refuses a one-byte specs change; ABI self-check passes the pinned prefix (no e316f1b control prefix to reject)"
fi

# The same identity guards amix-dlm's box binaries (kbootset, modadmin), which
# its Makefile links with the prefix directly: dlm-src.sh's check refuses a
# build dir whose prefix is the one-byte-specs copy, and passes the real one.
mkdir -p "$T/fakebuild"; ln -s "$FP" "$T/fakebuild/prefix"; ln -s "$AMIX_GCC14_ROOT/build/sysroot" "$T/fakebuild/sysroot"
if (AMIX_G14_BUILD="$T/fakebuild"; . "$AMIX_PKG_COMMON/dlm-src.sh"; amix_dlm_g14_check) > "$T/dlmpin.log" 2>&1; then
	fail "dlm-src.sh's box check accepted a prefix whose specs differ from the pin"
fi
grep 'not the pinned toolchain' "$T/dlmpin.log" >/dev/null && grep 'specs:' "$T/dlmpin.log" >/dev/null ||
	{ cat "$T/dlmpin.log" >&2; fail "dlm-src.sh's refusal does not name specs"; }
(AMIX_G14_BUILD="$AMIX_GCC14_ROOT/build"; . "$AMIX_PKG_COMMON/dlm-src.sh"; amix_dlm_g14_check) > "$T/dlmpin-ok.log" 2>&1 ||
	{ cat "$T/dlmpin-ok.log" >&2; fail "dlm-src.sh's box check refused the pinned toolchain"; }
ok "dlm-src.sh's box-build check (kbootset, modadmin) refuses the one-byte specs change, passes the pinned prefix"

# -mno-strict-align: the flag sets that lack it, or
# override it later, are refused by amix-env.sh; a compiler that still splits
# an unaligned load (a wrapper appending -mstrict-align) fails the -S probe;
# the make-log half of amix_gate_g14_strict rejects a compile line without it
# and a log with no compile line.
case " $AMIX_ARCH_FLAGS " in *" -mno-strict-align "*) ;; *) fail "AMIX_ARCH_FLAGS '$AMIX_ARCH_FLAGS' lacks -mno-strict-align" ;; esac
amix_g14_align_check "$CC" "$AMIX_ARCH_FLAGS" "$AMIX_CFLAGS" >/dev/null 2>&1 || fail "the align check rejected the recipe flags"
if (AMIX_ARCH_FLAGS=-m68020-60; unset AMIX_CFLAGS; export AMIX_ARCH_FLAGS; . "$AMIX_PKG_COMMON/amix-env.sh") > "$T/al1.log" 2>&1; then
	fail "amix-env.sh accepted AMIX_ARCH_FLAGS without -mno-strict-align"
fi
grep 'does not end with -mno-strict-align' "$T/al1.log" >/dev/null || { cat "$T/al1.log" >&2; fail "al1 refused, but not by the align check"; }
if (AMIX_CFLAGS="$AMIX_ARCH_FLAGS -O2 -mstrict-align"; export AMIX_CFLAGS; . "$AMIX_PKG_COMMON/amix-env.sh") > "$T/al2.log" 2>&1; then
	fail "amix-env.sh accepted AMIX_CFLAGS ending in -mstrict-align"
fi
grep 'does not end with -mno-strict-align' "$T/al2.log" >/dev/null || { cat "$T/al2.log" >&2; fail "al2 refused, but not by the align check"; }
printf '#!/bin/sh\nexec %s "$@" -mstrict-align\n' "$AMIX_GCC14_CC" > "$T/strictcc"; chmod +x "$T/strictcc"
if amix_g14_align_check "$T/strictcc $AMIX_PREDEFS" "$AMIX_ARCH_FLAGS" "$AMIX_CFLAGS" > "$T/al3.log" 2>&1; then
	fail "the align check passed a compiler that keeps strict alignment"
fi
grep 'still splits an unaligned load' "$T/al3.log" >/dev/null || { cat "$T/al3.log" >&2; fail "al3 refused, but not by the -S probe"; }
G="$AMIX_GCC14_CC $AMIX_PREDEFS"
printf '%s -I. %s -c a.c\n%s -o prog a.o\n' "$G" "$AMIX_CFLAGS" "$G" > "$T/good.log"
printf '%s -I. %s -c a.c\n%s -I. -m68020-60 -O2 -c b.c\nif %s %s -mstrict-align -MT c.o -c -o c.o c.c; \\\n' \
	"$G" "$AMIX_CFLAGS" "$G" "$G" "$AMIX_CFLAGS" > "$T/bad.log"
printf 'make: Nothing to be done for `all'"'"'.\n' > "$T/none.log"
amix_gate_g14_strict "$T/good.log" >/dev/null 2>&1 || fail "the strict gate rejected a log whose compile lines carry -mno-strict-align"
if amix_gate_g14_strict "$T/bad.log" > "$T/al4.log" 2>&1; then fail "the strict gate passed compile lines without -mno-strict-align"; fi
grep '2 of 3 gcc14 compile lines lack' "$T/al4.log" >/dev/null || { cat "$T/al4.log" >&2; fail "the strict gate miscounted the bad log"; }
if amix_gate_g14_strict "$T/none.log" >/dev/null 2>&1; then fail "the strict gate passed a log with no compile line"; fi
ok "-mno-strict-align: env refuses flags without it or overriding it, -S probe rejects a strict compiler, make-log gate counts 2/3 bad and refuses an empty log"

# fold-mem-offsets off (GCC 14.2 miscompiles m68k with it; gcc14-cross-amix
# 9d13dcd's specs pass -fno-fold-mem-offsets): the pinned compiler passes
# the check bare and with the recipe flags; refused are the same compiler
# with its specs' flag removed (the specs before 9d13dcd, by -specs=) and
# recipe flags that ask for -ffold-mem-offsets, which amix-env.sh refuses.
amix_g14_fold_check "$AMIX_GCC14_CC" >/dev/null 2>&1 || fail "the fold check rejected the pinned compiler"
amix_g14_fold_check "$CC" "$AMIX_CFLAGS" >/dev/null 2>&1 || fail "the fold check rejected the recipe flags"
sed 's/ %{!ffold-mem-offsets:-fno-fold-mem-offsets}//' "$AMIX_GCC14_PREFIX/lib/gcc/m68k-elf/14.2.0/specs" > "$T/nofold.specs"
cmp -s "$T/nofold.specs" "$AMIX_GCC14_PREFIX/lib/gcc/m68k-elf/14.2.0/specs" && fail "the pinned specs carry no -fno-fold-mem-offsets to remove"
if amix_g14_fold_check "$AMIX_GCC14_CC -specs=$T/nofold.specs" > "$T/fo1.log" 2>&1; then
	fail "the fold check passed a compiler whose specs leave fold-mem-offsets on"
fi
grep 'does not pass -fno-fold-mem-offsets' "$T/fo1.log" >/dev/null || { cat "$T/fo1.log" >&2; fail "fo1 refused, but not by the fold check"; }
if (AMIX_CFLAGS="$AMIX_ARCH_FLAGS -O2 -ffold-mem-offsets"; export AMIX_CFLAGS; . "$AMIX_PKG_COMMON/amix-env.sh") > "$T/fo2.log" 2>&1; then
	fail "amix-env.sh accepted AMIX_CFLAGS with -ffold-mem-offsets"
fi
grep 'does not pass -fno-fold-mem-offsets' "$T/fo2.log" >/dev/null || { cat "$T/fo2.log" >&2; fail "fo2 refused, but not by the fold check"; }
ok "fold-mem-offsets off: -fno-fold-mem-offsets reaches cc1 and cc1plus bare and with the recipe flags; specs without it, and -ffold-mem-offsets in AMIX_CFLAGS, are refused"

# amix-decls.h: what the AMIX headers never declare, so an implicit
# declaration (an error under gcc14) never reaches a link: readv/writev
# (libc.so.1), cbrt (libm.a), copysign and isinf as gcc's builtins
cat > "$T/decls.c" <<'EOF'
#include <sys/types.h>
#include <sys/uio.h>
#include <math.h>
int f(double x, float y, long double z, int fd, struct iovec *v) {
	return readv(fd, v, 1) + writev(fd, v, 1) + isinf(x) + isinf(y) + isinf(z)
	    + isnan(x) + (int)copysign(cbrt(x), -1.0);
}
EOF
if $CC $AMIX_CFLAGS -Werror=implicit-function-declaration -c "$T/decls.c" -o "$T/nodecls.o" > "$T/nodecls.log" 2>&1; then
	fail "the decls probe compiled without amix-decls.h: it tests nothing"
fi
$CC $AMIX_CFLAGS -Werror=implicit-function-declaration -include "$AMIX_GCC14_DECLS" -c "$T/decls.c" -o "$T/decls.o" > "$T/decls.log" 2>&1 ||
	{ cat "$T/decls.log" >&2; fail "amix-decls.h does not declare readv, writev, cbrt, copysign and isinf"; }
_und=$("$NM" -u "$T/decls.o" | awk '{print $NF}' | LC_ALL=C sort | tr '\n' ' ')
[ "$_und" = "cbrt readv writev " ] || fail "the decls probe leaves '$_und' undefined, not cbrt readv writev (isinf, isnan and copysign inline)"
ok "amix-decls.h declares readv, writev, cbrt, copysign and isinf; isinf and copysign expand inline, the rest are the sysroot's"

echo "gate-gcc14-selftest: PASS ($n checks)"
