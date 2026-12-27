#!/bin/sh
# kbuild.sh -- kbootset build and commit against a root tree laid out as the
# agreed contracts say (docs/contracts/C2-2-kpkg.md, C2-3-packages.md): a
# kernel package's files and apkg's record of them.  Each gate is provoked
# once; a refusal exits 4, names its gate and writes nothing.  Run from the
# repository root after `make tools` and store-roundtrip.sh (its build/rt
# files are reused).
set -e
# the compiler pin of toolchain.pin (gcc and commit), as the kit's PIN
TP=$(dirname "$0")/../../toolchain.pin
KPIN=gcc-$(awk '$1 == "gcc" {print $2}' "$TP")-$(awk '$1 == "commit" {print $2}' "$TP")
B=${B:-build}
T=$B/kbuild
rm -rf "${T:?}" && mkdir -p $T/root/stand/k46 $T/root/var/apkg/kpkg
R=$T/root
KB="$B/kbootset -R $R --image $T/disk.img --offset 65536"
sha() { sha256sum "$1" | cut -c1-64; }
size() { wc -c < "$1" | tr -d ' '; }
# flip FILE OFFSET: complement one byte, so it changes whatever it held (a
# constant written over the random kernel is the same byte one time in
# 256), and check that exactly that byte changed
flip() {
	cp "$1" "$1.orig"
	v=$(od -An -tu1 -j "$2" -N1 "$1" | tr -d ' ')
	printf "\\$(printf %03o $((255 - v)))" | dd of="$1" bs=1 seek="$2" conv=notrunc 2>/dev/null
	[ "$(cmp -l "$1.orig" "$1" | wc -l)" -eq 1 ] ||
		{ echo "kbuild: $1 not changed at $2" >&2; exit 1; }
	rm -f "${1:?}.orig"
}

head -c 700000 /dev/urandom > $R/stand/k46/unix
sidecar() {
	cat > $R/stand/k46/kabi <<EOF
kabi=static
family=KD060-A
line=k46
pin=$KPIN
build=68060-260928-52
size=$(size $R/stand/k46/unix)
sha256=$(sha $R/stand/k46/unix)
loader-min=${1:-1}
root=zorro:0202:54,zorro:144b:01
rootfs=ufs
EOF
}
record() {
	cat > $R/var/apkg/kpkg/kernel-kd060a <<EOF
name kernel-kd060a
version 1.1.0
role kernel
line k46
kabi static
pin $KPIN
sha256 0000000000000000000000000000000000000000000000000000000000000000
source /mnt/cdrom
installed 1761400000
verified no
file /stand/k46/unix $(size $R/stand/k46/unix) $(sha $R/stand/k46/unix)
file /stand/k46/kabi $(size $R/stand/k46/kabi) $(sha $R/stand/k46/kabi)
EOF
}
sidecar
record
head -c 8454144 /dev/zero > $T/disk.img
$KB create 8388608 $B/rt/boot2.bin >/dev/null
FACTS="--line 46 --bootdev zorro:0202:54 --rootdev zorro:0202:54 --rootfs ufs --mem 16777216"
ROOTREC="sd id=02025400 base=00000000 unit=6 slice=1"

# the first generation: built, committed as pristine, readable by the loader
$KB build $FACTS --root "$ROOTREC" | grep -q "generation 1 built in /stand/gen/1"
grep -q "^kernel unix /stand/k46/unix$" $R/stand/gen/1/build
grep -q "^root sd id=02025400 base=00000000 unit=6 slice=1$" $R/stand/gen/1/build
$KB commit 2>/dev/null | grep -q "generation 1 written as the pristine generation"
$B/lsstore $T/disk.img 65536 | grep -q "lsstore: ok"
# a build of the same packages (a loader-only transaction, say): the root,
# swap and filesystem come from the default generation, so it equals it;
# build says so, commit writes nothing and exits 0, and the next build
# still gets id 2 (C2-4 §3)
$KB build --line 46 --bootdev zorro:0202:54 --rootdev zorro:0202:54 --mem 16777216 > $T/out
grep -q "generation 2 built" $T/out
grep -q "equals the default generation 1: kbootset commit will write nothing (commit --again writes it)" $T/out
grep -q "^root sd id=02025400" $R/stand/gen/2/build
grep -q "^rootfs ufs$" $R/stand/gen/2/build
# the Z3660 is one controller (C4-1 §5.1): a root or swap record on
# a Z3660 card, the window's forms included, is written id=144b0100
# base=00000000; another board's record is kept as given; the window's key
# is the board's
for r in "sd id=00000004 base=10000000 unit=6 slice=1 mobo" "sd id=144b0100 base=40000000 unit=6 slice=1" \
	"sd id=00000000 base=10000000 unit=6 slice=1"; do
	$KB build $FACTS --root "$r" --swap "$r" > /dev/null
	grep -qx "root sd id=144b0100 base=00000000 unit=6 slice=1" $R/stand/gen/2/build ||
		{ echo "kbuild: $r not written canonically" >&2; grep '^root' $R/stand/gen/2/build >&2; exit 1; }
	grep -qx "swap sd id=144b0100 base=00000000 unit=6 slice=1" $R/stand/gen/2/build
done
$KB build $FACTS --root "sd id=02025400 base=40000000 unit=6 slice=2" > /dev/null
grep -qx "root sd id=02025400 base=40000000 unit=6 slice=2" $R/stand/gen/2/build
$KB build --line 46 --bootdev mobo:z3660-window --rootdev mobo:z3660-window --rootfs ufs --mem 16777216 > /dev/null
grep -qx "bootdev=zorro:144b:01" $R/stand/gen/2/facts && grep -qx "rootdev=zorro:144b:01" $R/stand/gen/2/facts ||
	{ echo "kbuild: the window's key was not taken as zorro:144b:01" >&2; cat $R/stand/gen/2/facts >&2; exit 1; }
# a motherboard controller's record names it (C4-1 §5.2): an old
# mobo record takes its controller's id only on a kernel whose sidecar
# says rth1=2; a stray mobo beside an id is dropped (boot2 refuses it);
# swap records are kept
MB46="--line 46 --bootdev zorro:0202:54 --rootfs ufs --mem 16777216"
OLD="sd id=00000000 base=00000000 unit=0 slice=1 mobo"
sed -i 's/^root=.*/root=zorro:0202:54,zorro:144b:01,mobo:gayle,mobo:a4000t-710/' $R/stand/k46/kabi; record
$KB build $MB46 --rootdev mobo:gayle --root "$OLD" > /dev/null
grep -qx "root $OLD" $R/stand/gen/2/build ||
	{ echo "kbuild: an old mobo record was rewritten for a kernel without rth1=2" >&2; exit 1; }
$KB build $MB46 --rootdev mobo:gayle --root "sd id=00000002 base=00000000 unit=0 slice=1 mobo" > /dev/null
grep -qx "root sd id=00000002 base=00000000 unit=0 slice=1" $R/stand/gen/2/build
echo rth1=2 >> $R/stand/k46/kabi; record
for k in mobo:gayle:00000002 mobo:a4000t-710:00000003 zorro:144b:01:144b0100; do
	$KB build $MB46 --rootdev ${k%:*} --root "$OLD" --swap "$OLD" > /dev/null
	grep -qx "root sd id=${k##*:} base=00000000 unit=0 slice=1" $R/stand/gen/2/build ||
		{ echo "kbuild: rth1=2, ${k%:*}: the old mobo record not named" >&2; grep '^root' $R/stand/gen/2/build >&2; exit 1; }
	grep -qx "swap $OLD" $R/stand/gen/2/build
done
$KB build $MB46 --rootdev zorro:0202:54 --root "$OLD" > /dev/null
grep -qx "root $OLD" $R/stand/gen/2/build
sidecar; record
$KB build --line 46 --bootdev zorro:0202:54 --rootdev zorro:0202:54 --mem 16777216 > /dev/null
cp $T/disk.img $T/before.img
$KB commit > $T/out 2>&1 || { echo "kbuild: the unchanged commit failed" >&2; cat $T/out >&2; exit 1; }
tail -1 $T/out | grep -qx "kbootset: the default generation 1 already has these members; nothing to commit"
cmp -s $T/disk.img $T/before.img || { echo "kbuild: the unchanged commit wrote the store" >&2; exit 1; }
[ ! -d $R/stand/gen/2 ] || { echo "kbuild: the unchanged build was left behind" >&2; exit 1; }
# commit --again writes it all the same (a repair, a bench row); then the
# generation counts as an upgrade
$KB build --line 46 --bootdev zorro:0202:54 --rootdev zorro:0202:54 --mem 16777216 | grep -q "generation 2 built"
$KB commit --again 2>/dev/null | grep -q "generation 2 committed"
$B/axsim $T/disk.img 65536 1 | grep -q "generation 2, kernel"

# each gate refuses with status 4, naming itself, and writes nothing
refused() {	# refused GATE command...
	g=$1; shift
	cp $T/disk.img $T/before.img
	set +e
	"$@" > $T/out 2>&1; rc=$?
	set -e
	if [ $rc -ne 4 ] || ! grep -q "gate $g " $T/out; then
		echo "kbuild: gate $g not refused as expected (rc $rc):" >&2; cat $T/out >&2; exit 1
	fi
	cmp -s $T/disk.img $T/before.img || { echo "kbuild: gate $g wrote the store" >&2; exit 1; }
}
refused 10 $KB build $FACTS --line 30
refused 10 $KB build --bootdev zorro:0202:54 --rootdev zorro:0202:54 --mem 16777216
refused 3 $KB build --line 46 --bootdev mobo:gayle --rootdev zorro:0202:54 --mem 16777216
refused 3 $KB build --line 46 --bootdev zorro:0202:54 --rootdev zorro:0202:54 --rootfs s5 --mem 16777216
refused 6 $KB build --line 46 --bootdev zorro:0202:54 --rootdev zorro:0202:54 --mem 1000000
refused 6 $KB build --line 46 --bootdev zorro:0202:54 --rootdev zorro:0202:54
sidecar 4; record			# one above the store's loader (version 3)
refused 7 $KB build $FACTS
sidecar; record
# a kernel changed by hand after apkg installed it: the line names the
# package and the reinstall that puts it right
flip $R/stand/k46/unix 1000
refused 1 $KB build $FACTS
grep -q "gate 1 (hash): /stand/k46/unix differs from what package kernel-kd060a installed: changed by hand or by a bare pkgadd; reinstall it with apkg (apkg -f install kernel-kd060a)\$" $T/out
sidecar; record
# the same with its size and CRC-32 kept (crcfix.py): build compares the
# SHA-256, which tells
python3 -I tests/host/crcfix.py $R/stand/k46/unix 0 "$(size $R/stand/k46/unix)" 1000
refused 1 $KB build $FACTS
grep -q "gate 1 (hash): /stand/k46/unix differs from what package kernel-kd060a installed" $T/out
sidecar; record
# no record at all: placed by hand or by a bare pkgadd
mv "${R:?}"/var/apkg/kpkg/kernel-kd060a "${T:?}"/rec
refused 1 $KB build $FACTS
mv "${T:?}"/rec "${R:?}"/var/apkg/kpkg/kernel-kd060a
# a <name>.new left by an interrupted apkg write is not a record
sed 's/^file \/stand\/k46\/unix .*/file \/stand\/k46\/unix 1 0000/' \
	$R/var/apkg/kpkg/kernel-kd060a > $R/var/apkg/kpkg/kernel-kd060a.new
$KB build $FACTS > $T/out && grep -q "built" $T/out
rm -f "${R:?}"/var/apkg/kpkg/kernel-kd060a.new
# two records naming one file: ambiguous, refused
cp $R/var/apkg/kpkg/kernel-kd060a $R/var/apkg/kpkg/kernel-other
refused 1 $KB build $FACTS
grep -q "named by two apkg records" $T/out
rm -f "${R:?}"/var/apkg/kpkg/kernel-other
# the record's kabi differs from the sidecar's
sed -i 's/^kabi static$/kabi k46.1.0/' $R/var/apkg/kpkg/kernel-kd060a
refused 2 $KB build $FACTS
record
# the kernel changes between build and commit: commit runs the gates again
$KB build $FACTS | grep -q "generation 3 built"
flip $R/stand/k46/unix 2000
refused 1 $KB commit
sidecar; record
$KB commit 2>/dev/null | grep -q "generation 3 committed"
# a stale build: the store moved on since
$KB build $FACTS | grep -q "generation 4 built"
$B/kbootset --image $T/disk.img --offset 65536 commit --spec $B/rt/f1.spec >/dev/null 2>&1
set +e
$KB commit > $T/out 2>&1; rc=$?
set -e
[ $rc -eq 3 ] || [ $rc -eq 4 ] || { echo "kbuild: a stale build was committed" >&2; exit 1; }
echo "kbuild: build, commit and gates 1, 2, 3, 6, 7, 10 ok"

# a brel kernel (ELF type 0xff00) records no bss: its sidecar must give
# bss=, gate 6 counts it, and the manifest carries it for the loader
cp $R/stand/k46/unix $T/unix.keep
printf '\177ELF' | dd of=$R/stand/k46/unix bs=1 conv=notrunc 2>/dev/null
printf '\377\000' | dd of=$R/stand/k46/unix bs=1 seek=16 conv=notrunc 2>/dev/null
sidecar; record
refused 2 $KB build $FACTS
grep -q "brel, whose bss is not recorded" $T/out
echo "bss=283445" >> $R/stand/k46/kabi; record
# 700 000 + 283 445 bytes need about 1.97 MB: 1.5 MB is too little
refused 6 $KB build --line 46 --bootdev zorro:0202:54 --rootdev zorro:0202:54 --rootfs ufs --mem 1500000
$KB build $FACTS | grep -q "built"
$KB commit 2>/dev/null | grep -q "committed"
$B/lsstore $T/disk.img 65536 > $T/ls
$B/kbootset --image $T/disk.img --offset 65536 status | grep -q "trial"
grep -a -q "^kernel unix 700000 at=0x[0-9a-f]* crc32=[0-9a-f]* sha256=[0-9a-f]* bss=283445$" $T/disk.img
cp $T/unix.keep $R/stand/k46/unix; sidecar; record
echo "kbuild: brel bss (gate 2, gate 6, the manifest) ok"

# an ET_REL kernel's bss is in its section headers: gate 6 counts it
python3 -c '
import struct, sys
text = b"\x4e\x75" * 350000                       # 700 000 bytes of image
shstr = b"\0.text\0.bss\0.shstrtab\0"
shoff = 52 + len(text) + len(shstr)
shoff += -shoff % 4
sh = [(0,) * 10,
      (1, 1, 6, 0, 52, len(text), 0, 0, 2, 0),
      (7, 8, 3, 0, 52 + len(text), 1048576, 0, 0, 4, 0),    # 1 MiB NOBITS
      (12, 3, 0, 0, 52 + len(text), len(shstr), 0, 0, 1, 0)]
h = b"\x7fELF\x01\x02\x01" + b"\0" * 9 + struct.pack(">HHIIIIIHHHHHH", 1, 4, 1, 0, 0, shoff, 0, 52, 0, 0, 40, 4, 3)
body = h + text + shstr
body += b"\0" * (shoff - len(body))
body += b"".join(struct.pack(">10I", *x) for x in sh)
open(sys.argv[1], "wb").write(body)' $R/stand/k46/unix
sidecar; record
# 700 000 + 1 048 576 bytes need about 3.5 MB: 3 MB is too little
refused 6 $KB build --line 46 --bootdev zorro:0202:54 --rootdev zorro:0202:54 --rootfs ufs --mem 3000000
$KB build --line 46 --bootdev zorro:0202:54 --rootdev zorro:0202:54 --rootfs ufs --mem 3600000 | grep -q "built"
rm -rf "${R:?}/stand/gen/$(ls "${R:?}"/stand/gen | sort -n | tail -1)"
cp $T/unix.keep $R/stand/k46/unix; sidecar; record
echo "kbuild: ET_REL bss (gate 6) ok"

# a module kernel (sidecar version 5, C3-3 §3): arena=, ident= and
# loader-min=2 together; the manifest gets its arena and ident records
ABI=abi=7a90c7d92c2e0882f546d38543b8921d55a42ffd72801449a89b8e70a702dc0b
msidecar() {	# msidecar CAP [LOADER-MIN] [ident=...] [abi=...]
	sed -e 's/^kabi=static$/kabi=k46.1.0/' -e 's/^family=KD060-A$/family=generic/' \
	    -e "s/^loader-min=.*/loader-min=${2:-2}/" $T/kabi.static > $R/stand/k46/kabi
	echo "arena=0x0009a000 $1" >> $R/stand/k46/kabi
	[ "${3-x}" = "" ] || echo "${3:-ident=0x00099fc0}" >> $R/stand/k46/kabi
	[ "${4-x}" = "" ] || echo "${4:-$ABI}" >> $R/stand/k46/kabi
	record; sed -i 's/^kabi static$/kabi k46.1.0/' $R/var/apkg/kpkg/kernel-kd060a
}
cp $R/stand/k46/kabi $T/kabi.static
msidecar 0x00060000 2 ""
refused 2 $KB build $FACTS
grep -q "arena=, ident= and loader-min=2 together" $T/out
msidecar 0x00060000 1
refused 2 $KB build $FACTS
# gate 6 counts the arena: 700 000 + 393 216 bytes need about 2.19 MB
msidecar 0x00060000
refused 6 $KB build --line 46 --bootdev zorro:0202:54 --rootdev zorro:0202:54 --rootfs ufs --mem 2100000
$KB build $FACTS | grep -q "built"
grep -q "^arena 0x0009a000 0x00060000$" $R/stand/gen/*/build
grep -q "^ident 0x00099fc0$" $R/stand/gen/*/build
grep -q "^loader-min 2$" $R/stand/gen/*/build
$KB commit 2>/dev/null | grep -q "committed"
grep -a -q "^ident 0x00099fc0$" $T/disk.img
$B/lsstore $T/disk.img 65536 | grep -q "lsstore: ok"
# the manifest copy must fit the arena behind its directory (C3-4 §4)
# abi= (C3-3 section 4): a module kernel's sidecar carries it, a SHA-256
msidecar 0x00060000 2 ident=0x00099fc0 ""
refused 2 $KB build $FACTS
grep -q "a module kernel's sidecar gives no abi=" $T/out
msidecar 0x00060000 2 ident=0x00099fc0 abi=not-a-fingerprint
refused 2 $KB build $FACTS
grep -q "abi= is not a fingerprint" $T/out
msidecar 0x00000100
$KB build $FACTS | grep -q "built"
refused 4 $KB commit
grep -q "the manifest copy and the root set need" $T/out
# a store whose loader is version 1 boots no module kernel (gate 7)
head -c 8454144 /dev/zero > $T/v1.img
$B/kbootset -R $R --image $T/v1.img --offset 65536 create 8388608 $B/rt/boot2.bin --version 1 >/dev/null
msidecar 0x00060000
refused 7 $B/kbootset -R $R --image $T/v1.img --offset 65536 build $FACTS
cp $T/kabi.static $R/stand/k46/kabi; record
rm -rf "${R:?}"/stand/gen/[0-9]*
echo "kbuild: module kernel (gates 2, 4, 6, 7, the arena and ident records) ok"

# module members (C3-5): the installed module packages go into the
# generation, gates 1-3, the depend order, the modreg.d parameters, the
# records and the copies under /stand/gen/<id>/mod/
MD=$R/etc/conf/mod.d
mkdir -p $MD $R/etc/conf/modreg.d $R/etc/conf/modreg.local.d
modpkg() {	# modpkg NAME key=value ...: a module object and its apkg record
	n=$1; shift
	python3 tests/host/mkmodobj.py $MD/$n name=$n "$@"
	cat > $R/var/apkg/kpkg/mod-$n <<EOF
name mod-$n
version 1.0.0
role module
line k46
kabi k46.1.0
pin $KPIN
sha256 0000000000000000000000000000000000000000000000000000000000000000
source /mnt/cdrom
installed 1761400000
verified no
file /etc/conf/mod.d/$n $(size $MD/$n) $(sha $MD/$n)
EOF
}
three() {	# the stage-3 set as C3-6 describes it
	rm -f "${MD:?}"/* "${R:?}"/var/apkg/kpkg/mod-* "${R:?}"/etc/conf/modreg.d/* "${R:?}"/etc/conf/modreg.local.d/*
	modpkg z3660eth class=boot match=zorro:144b:01,mobo:z3660-window majors=c:51 \
		param=intr:int:0:0:6 param=intrl2:int:1:0:1
	modpkg z3660rtg class=demand majors=c:49 depend=monsw unload=allowed \
		param=blit:bool:1 param=maxarea:int:0:0:3686400
	modpkg monsw class=demand majors=c:52 param=config:int:-1:-1:51
}
msidecar 0x00060000
three
# a static kernel takes no module: gate 2 on the kabi family
cp $T/kabi.static $R/stand/k46/kabi; record
refused 2 $KB build $FACTS
grep -q "is built for kabi k46.1.0, the kernel is static" $T/out
msidecar 0x00060000
echo "param intr=6" > $R/etc/conf/modreg.d/z3660eth
echo "param blit=off   # the administrator's" > $R/etc/conf/modreg.local.d/z3660rtg
$KB build $FACTS > $T/out && id=$(sed -n 's/^kbootset: generation \([0-9]*\) built.*/\1/p' $T/out)
[ -n "$id" ] || { echo "kbuild: the module generation was not built" >&2; cat $T/out >&2; exit 1; }
B5=$R/stand/gen/$id/build
grep -A9 '^kernel unix' $B5 > $T/mods
# boot class first, then demand class with monsw before the z3660rtg that depends on it
sed -n 2p $T/mods | grep -q "^module z3660eth boot $(size $MD/z3660eth) path=/stand/gen/$id/mod/z3660eth sha256=$(sha $MD/z3660eth) match=zorro:144b:01,mobo:z3660-window$"
sed -n 3p $T/mods | grep -q "^module monsw demand $(size $MD/monsw) path=/stand/gen/$id/mod/monsw sha256=[0-9a-f]* majors=c:52$"
sed -n 4p $T/mods | grep -q "^module z3660rtg demand [0-9]* path=/stand/gen/$id/mod/z3660rtg sha256=[0-9a-f]* majors=c:49 depend=monsw$"
# a record only for a value other than the declared default (C3-5 §2)
for p in "z3660eth.intr=6" "z3660rtg.blit=0"; do
	grep -qx "param $p" $B5 || { echo "kbuild: no param $p" >&2; cat $B5 >&2; exit 1; }
done
[ "$(grep -c '^param ' $B5)" = 2 ] || { echo "kbuild: param records at a declared default" >&2; cat $B5 >&2; exit 1; }
cmp -s $MD/z3660rtg $R/stand/gen/$id/mod/z3660rtg
$KB commit 2>/dev/null | grep -q "committed"
grep -a -q "^module z3660rtg demand .* depend=monsw$" $T/disk.img
grep -a -qx "param z3660rtg.blit=0" $T/disk.img
$B/lsstore $T/disk.img 65536 | grep -q "lsstore: ok"
$KB check > $T/out
grep -q "module z3660rtg: /stand/gen/$id/mod/z3660rtg ok" $T/out
# the major table (core patch 0051, C3-5 v22): every registry row in the
# registry's order, after the arena and ident records; check finds it equal
sed 's/#.*//' abi/registry/majors | awk 'NF == 3 { print "major", $1, $2, $3 }' > $T/wantmaj
grep '^major ' $B5 > $T/gotmaj
cmp -s $T/wantmaj $T/gotmaj || { echo "kbuild: major table:" >&2; diff $T/wantmaj $T/gotmaj >&2; exit 1; }
grep -A1 '^ident ' $B5 | sed -n 2p | grep -q '^major '
grep -a -q "^major c 55 zz9ksvc$" $T/disk.img
grep -a -q "^major c 56 xsurf$" $T/disk.img
grep -a -q "^major c 57 zz9knet$" $T/disk.img
grep -a -q "^major c 68 va2000$" $T/disk.img
grep -q "generation $id: major table ok" $T/out
echo "param blit=off   # the administrator's" > $R/etc/conf/modreg.local.d/z3660rtg
$KB build $FACTS > $T/out && id=$(sed -n 's/^kbootset: generation \([0-9]*\) built.*/\1/p' $T/out)
[ -n "$id" ] || { echo "kbuild: the module generation was not built" >&2; cat $T/out >&2; exit 1; }
B5=$R/stand/gen/$id/build
grep -A9 '^kernel unix' $B5 > $T/mods
# boot class first, then demand class with monsw before the z3660rtg that depends on it
sed -n 2p $T/mods | grep -q "^module z3660eth boot $(size $MD/z3660eth) path=/stand/gen/$id/mod/z3660eth sha256=$(sha $MD/z3660eth) match=zorro:144b:01,mobo:z3660-window$"
sed -n 3p $T/mods | grep -q "^module monsw demand $(size $MD/monsw) path=/stand/gen/$id/mod/monsw sha256=[0-9a-f]* majors=c:52$"
sed -n 4p $T/mods | grep -q "^module z3660rtg demand [0-9]* path=/stand/gen/$id/mod/z3660rtg sha256=[0-9a-f]* majors=c:49 depend=monsw$"
# a record only for a value other than the declared default (C3-5 §2)
for p in "z3660eth.intr=6" "z3660rtg.blit=0"; do
	grep -qx "param $p" $B5 || { echo "kbuild: no param $p" >&2; cat $B5 >&2; exit 1; }
done
[ "$(grep -c '^param ' $B5)" = 2 ] || { echo "kbuild: param records at a declared default" >&2; cat $B5 >&2; exit 1; }
cmp -s $MD/z3660rtg $R/stand/gen/$id/mod/z3660rtg
$KB commit 2>/dev/null | grep -q "committed"
grep -a -q "^module z3660rtg demand .* depend=monsw$" $T/disk.img
grep -a -qx "param z3660rtg.blit=0" $T/disk.img
$B/lsstore $T/disk.img 65536 | grep -q "lsstore: ok"
$KB check > $T/out
grep -q "module z3660rtg: /stand/gen/$id/mod/z3660rtg ok" $T/out
# the major table (core patch 0051, C3-5 v22): every registry row in the
# registry's order, after the arena and ident records; check finds it equal
sed 's/#.*//' abi/registry/majors | awk 'NF == 3 { print "major", $1, $2, $3 }' > $T/wantmaj
grep '^major ' $B5 > $T/gotmaj
cmp -s $T/wantmaj $T/gotmaj || { echo "kbuild: major table:" >&2; diff $T/wantmaj $T/gotmaj >&2; exit 1; }
grep -A1 '^ident ' $B5 | sed -n 2p | grep -q '^major '
grep -a -q "^major c 55 zz9ksvc$" $T/disk.img
grep -a -q "^major c 56 xsurf$" $T/disk.img
grep -a -q "^major c 57 zz9knet$" $T/disk.img
grep -a -q "^major c 68 va2000$" $T/disk.img
grep -q "generation $id: major table ok" $T/out
# check: a module copy changed, then gone
cp $R/stand/gen/$id/mod/monsw $T/monsw.keep
flip $R/stand/gen/$id/mod/monsw 4
! $KB check > $T/out
grep -q "module monsw: /stand/gen/$id/mod/monsw SHA-256 BAD" $T/out
rm "${R:?}/stand/gen/${id:?}/mod/monsw"
! $KB check > $T/out
grep -q "module monsw: /stand/gen/$id/mod/monsw missing" $T/out
cp $T/monsw.keep $R/stand/gen/$id/mod/monsw
$KB check > $T/out
# a default generation without the table (an older kbootset composed it)
# is not the same generation: build composes one and commit writes it
echo "param intr=5" > $R/etc/conf/modreg.d/z3660eth	# so this one differs, and is committed
$KB build $FACTS > $T/out
id2=$(sed -n 's/^kbootset: generation \([0-9]*\) built.*/\1/p' $T/out)
sed '/^major /d' $R/stand/gen/$id2/build > $T/nomaj && cp $T/nomaj $R/stand/gen/$id2/build
$KB commit 2>/dev/null | grep -q "generation $id2 committed"
$KB mark-good --booted $id2 > /dev/null		# the default now, as after its boot
$KB check > $T/out || :
grep -q "generation $id2 has no major table" $T/out
$KB build $FACTS > $T/out && id3=$(sed -n 's/^kbootset: generation \([0-9]*\) built.*/\1/p' $T/out)
! grep -q "equals the default" $T/out || { echo "kbuild: a default without the major table taken as equal" >&2; cat $T/out >&2; exit 1; }
$KB commit 2>/dev/null | grep -q "committed"
$KB check > $T/out
grep -q "generation $id3: major table ok" $T/out
# nothing to commit leaves nothing: the build's module copies go too
cp $T/disk.img $T/keep.img
$KB mark-good --booted $id3 > /dev/null
$KB build $FACTS > $T/out && idn=$(sed -n 's/^kbootset: generation \([0-9]*\) built.*/\1/p' $T/out)
[ -f $R/stand/gen/$idn/mod/monsw ] || { echo "kbuild: the build copied no modules" >&2; exit 1; }
$KB commit 2>/dev/null | grep -q "nothing to commit"
[ ! -e $R/stand/gen/$idn ] || { echo "kbuild: the unchanged build's modules were left behind" >&2; ls -R $R/stand/gen/$idn >&2; exit 1; }
[ -f $R/stand/gen/$id3/mod/monsw ] || { echo "kbuild: the default's modules went too" >&2; exit 1; }
# a trial pending from an earlier transaction of the same boot: the next
# boot takes the trial, so a build that equals the default but not the
# trial is committed and replaces it (C2-4 §10).  Remove a module, then
# install it again; install one, then remove it again.
nextboot() {	# nextboot: the generation the loader takes next, and its modules
	cp $T/disk.img $T/sim.img
	g=$($B/axsim $T/sim.img 65536 1 | sed -n 's/.*amix-boot: generation \([0-9]*\), kernel.*/\1/p')
	echo "gen $g"
	$B/lsstore $T/disk.img 65536 | awk -v g="$g" '$1 == "generation" { on = ($2 == g) }
		on && $1 == "module" { print "module", $2 }'
}
built() { sed -n 's/^kbootset: generation \([0-9]*\) built.*/\1/p' $T/out; }
tgens=
trialcase() {	# trialcase WHAT: the next boot has z3660rtg as installed now
	$KB build $FACTS > $T/out && tb=$(built) && tgens="$tgens $tb"
	! grep -q "equals the default" $T/out ||
		{ echo "kbuild: $1: build equal to the default while trial $ta is pending" >&2; cat $T/out >&2; exit 1; }
	$KB commit > $T/out 2>&1
	grep -q "generation $tb committed" $T/out ||
		{ echo "kbuild: $1: trial $ta left pending" >&2; cat $T/out >&2; exit 1; }
	nextboot > $T/nb
	grep -qx "gen $tb" $T/nb || { echo "kbuild: $1: the next boot is not $tb" >&2; cat $T/nb >&2; exit 1; }
	if [ -f $MD/z3660rtg ]; then grep -qx "module z3660rtg" $T/nb; else ! grep -q z3660rtg $T/nb; fi ||
		{ echo "kbuild: $1: the next boot's modules are not the installed ones" >&2; cat $T/nb >&2; exit 1; }
}
cp $T/disk.img $T/pre-trial.img
cp $MD/z3660rtg $T/rtg.obj && cp $R/var/apkg/kpkg/mod-z3660rtg $T/rtg.rec
rm $MD/z3660rtg $R/var/apkg/kpkg/mod-z3660rtg
$KB build $FACTS > $T/out && ta=$(built) && tgens="$tgens $ta"
$KB commit 2>/dev/null | grep -q "generation $ta committed"
cp $T/rtg.obj $MD/z3660rtg && cp $T/rtg.rec $R/var/apkg/kpkg/mod-z3660rtg
trialcase "remove, then install"
$KB mark-good --booted $tb > /dev/null
rm $MD/z3660rtg $R/var/apkg/kpkg/mod-z3660rtg
$KB build $FACTS > $T/out && tn=$(built) && tgens="$tgens $tn"
$KB commit 2>/dev/null | grep -q "generation $tn committed"
$KB mark-good --booted $tn > /dev/null		# the default now has no z3660rtg
cp $T/rtg.obj $MD/z3660rtg && cp $T/rtg.rec $R/var/apkg/kpkg/mod-z3660rtg
$KB build $FACTS > $T/out && ta=$(built) && tgens="$tgens $ta"
$KB commit 2>/dev/null | grep -q "generation $ta committed"
rm $MD/z3660rtg $R/var/apkg/kpkg/mod-z3660rtg
trialcase "install, then remove"
# with no trial pending, a build equal to the default still writes nothing
$KB mark-good --booted $tb > /dev/null
$KB build $FACTS | grep -q "it equals the default generation $tb"
$KB commit 2>/dev/null | grep -q "the default generation $tb already has these members; nothing to commit"
cp $T/rtg.obj $MD/z3660rtg && cp $T/rtg.rec $R/var/apkg/kpkg/mod-z3660rtg
cp $T/pre-trial.img $T/disk.img
for g in $tgens; do rm -rf "${R:?}/stand/gen/${g:?}"; done
# a default generation that also records every parameter at its declared
# default, as a kbootset before -52 composed it, is the same generation:
# build says so and commit writes nothing; a value that differs still does
echo "param intr=4" > $R/etc/conf/modreg.d/z3660eth	# so this one differs, and is committed
$KB build $FACTS > $T/out && id4=$(sed -n 's/^kbootset: generation \([0-9]*\) built.*/\1/p' $T/out)
grep -v '^param ' $R/stand/gen/$id4/build > $T/old
printf 'param z3660eth.intr=4\nparam z3660eth.intrl2=1\nparam monsw.config=-1\nparam z3660rtg.blit=0\nparam z3660rtg.maxarea=0\n' >> $T/old
cp $T/old $R/stand/gen/$id4/build
$KB commit 2>/dev/null | grep -q "generation $id4 committed"
grep -a -qx "param z3660rtg.maxarea=0" $T/disk.img
$KB mark-good --booted $id4 > /dev/null
$KB build $FACTS > $T/out && id5=$(sed -n 's/^kbootset: generation \([0-9]*\) built.*/\1/p' $T/out)
grep -q "it equals the default generation $id4" $T/out ||
	{ echo "kbuild: records at declared defaults made a difference" >&2; cat $T/out >&2; exit 1; }
[ "$(grep -c '^param ' $R/stand/gen/$id5/build)" = 2 ]
$KB commit 2>/dev/null | grep -q "the default generation $id4 already has these members; nothing to commit"
echo "param intr=3" > $R/etc/conf/modreg.d/z3660eth
$KB build $FACTS > $T/out && id5=$(sed -n 's/^kbootset: generation \([0-9]*\) built.*/\1/p' $T/out)
! grep -q "equals the default" $T/out || { echo "kbuild: intr=3 taken as equal to intr=4" >&2; cat $T/out >&2; exit 1; }
cp $T/keep.img $T/disk.img
rm -rf "${R:?}/stand/gen/${id4:?}" "${R:?}/stand/gen/${id5:?}"
echo "param intr=6" > $R/etc/conf/modreg.d/z3660eth
$KB rollback > $T/out 2>&1		# the default back to what the sections below expect
# what build refuses
modpkg monsw class=demand majors=c:52 kabi=k46.1.1
refused 2 $KB build $FACTS			# a minor above the kernel's
three; modpkg monsw class=demand majors=c:52 kabi=k46.2.0
refused 2 $KB build $FACTS			# another major
grep -q "module monsw is built for kabi k46.2.0, the kernel is k46.1.0" $T/out
three; modpkg monsw class=demand majors=c:52 kabi=k30.1.0
refused 2 $KB build $FACTS			# another family
grep -q "module monsw is built for kabi k30.1.0, the kernel is k46.1.0" $T/out
three; modpkg monsw class=demand majors=c:52 tier=core build=68060-260101-1
refused 2 $KB build $FACTS			# core tier, another kernel build
grep -q "core-tier module monsw is built for kernel 68060-260101-1, this one is 68060-260928-52" $T/out
three; modpkg monsw class=demand majors=c:52 cc=gcc-2.95.3-0000000
refused 2 $KB build $FACTS			# another compiler
three; echo "param speed=9" > $R/etc/conf/modreg.d/monsw
refused 2 $KB build $FACTS			# a parameter the module does not declare
grep -q "declares no parameter speed" $T/out
three; echo "param blit=maybe" > $R/etc/conf/modreg.d/z3660rtg
refused 2 $KB build $FACTS			# not a bool
three; echo "param maxarea=4000000" > $R/etc/conf/modreg.d/z3660rtg
refused 2 $KB build $FACTS			# above its max
three; echo "param intr=-1" > $R/etc/conf/modreg.d/z3660eth
refused 2 $KB build $FACTS			# below its min
grep -q "intr=-1 is not a valid int value for module z3660eth" $T/out
three; echo "intr=6" > $R/etc/conf/modreg.d/z3660eth
refused 2 $KB build $FACTS			# a malformed line
grep -q "neither param <name>=<value>, disable nor safe" $T/out
three; modpkg kinfo class=demand majors=c:53
refused 3 $KB build $FACTS			# a row the kernel's own kinfo driver fills
grep -q "module kinfo: major c:53 is a row the kernel's own switch fills" $T/out
# the local safe mark (C4-4 §2): a boot module's record gets safe=1, from
# modreg.local.d only and for boot class only
three; echo "safe" > $R/etc/conf/modreg.local.d/z3660eth
$KB build $FACTS | grep -q "built"
id=$(ls $R/stand/gen | sort -n | tail -1)
grep -q "^module z3660eth boot .* match=zorro:144b:01,mobo:z3660-window safe=1$" $R/stand/gen/$id/build
grep -q "^module monsw demand .* majors=c:52$" $R/stand/gen/$id/build
rm -rf "${R:?}/stand/gen/${id:?}"
three; echo "safe" > $R/etc/conf/modreg.d/z3660eth
refused 2 $KB build $FACTS			# the vendor's file may not mark it
grep -q "safe is the administrator's mark for a boot-class module, in /etc/conf/modreg.local.d only" $T/out
three; echo "safe" > $R/etc/conf/modreg.local.d/monsw
refused 2 $KB build $FACTS			# a demand module never loads in safe mode
three; modpkg monsw class=demand majors=c:52 param=base:hex:0x10:0:0xff param=tag:str:mon
echo "param base=0x100" > $R/etc/conf/modreg.d/monsw
refused 2 $KB build $FACTS			# hex above its max
echo "param tag=$(printf '%064d' 0)" > $R/etc/conf/modreg.d/monsw
refused 2 $KB build $FACTS			# a str over 63 characters
grep -q "is not a valid str value for module monsw" $T/out
printf 'param base=32\nparam tag=mon2\n' > $R/etc/conf/modreg.d/monsw
$KB build $FACTS | grep -q "built"		# hex takes decimal, written as hex
id=$(ls $R/stand/gen | sort -n | tail -1)
grep -qx "param monsw.base=0x20" $R/stand/gen/$id/build
grep -qx "param monsw.tag=mon2" $R/stand/gen/$id/build
rm -rf "${R:?}/stand/gen/${id:?}"
# the Z3660 window's shared setting (C3-5 §2): modreg.local.d/z3660-window,
# param fixed= only, sets every module that lists mobo:z3660-window and
# declares fixed, over its package's modreg.d; its own modreg.local.d wins
zwin() {	# the build's param records, sorted, on one line
	$KB build $FACTS > $T/out || { cat $T/out >&2; exit 1; }
	id=$(ls $R/stand/gen | sort -n | tail -1)
	grep '^param ' $R/stand/gen/$id/build | sort | tr '\n' ' '
	rm -rf "${R:?}/stand/gen/${id:?}"
}
three; modpkg z3660eth class=boot match=zorro:144b:01,mobo:z3660-window majors=c:51 \
	param=intr:int:0:0:6 param=intrl2:int:1:0:1 param=fixed:int:0:-1:1
modpkg zwa class=boot match=mobo:z3660-window param=fixed:int:0:-1:1
modpkg zwb class=boot match=zorro:144b:01,mobo:z3660-window
modpkg zwc class=boot match=zorro:6d6e:03 param=fixed:int:0:-1:1
[ "$(zwin)" = "" ]				# a stock compose: no param record
ZW=$R/etc/conf/modreg.local.d/z3660-window
echo "param fixed=1   # force" > $ZW
[ "$(zwin)" = "param z3660eth.fixed=1 param zwa.fixed=1 " ]
echo "param fixed=-1" > $R/etc/conf/modreg.local.d/zwa
[ "$(zwin)" = "param z3660eth.fixed=1 param zwa.fixed=-1 " ]
echo "param fixed=0" > $R/etc/conf/modreg.local.d/zwa
[ "$(zwin)" = "param z3660eth.fixed=1 " ]	# zwa's own 0, its default
rm $R/etc/conf/modreg.local.d/zwa
echo "param fixed=1" > $R/etc/conf/modreg.d/zwa
echo "param fixed=-1" > $ZW
[ "$(zwin)" = "param z3660eth.fixed=-1 param zwa.fixed=-1 " ]	# over the package's
echo "param intr=6" > $ZW
refused 2 $KB build $FACTS			# only fixed belongs there
grep -q "z3660-window: param intr: only param fixed=<value> belongs here" $T/out
echo "disable" > $ZW
refused 2 $KB build $FACTS
grep -q "z3660-window: disable: only param fixed=<value> belongs here" $T/out
echo "param fixed=2" > $ZW
refused 2 $KB build $FACTS
grep -q "fixed=2 is not a valid int value for module" $T/out
three; modpkg monsw class=demand majors=c:52 tier=core build=68060-260928-52
$KB build $FACTS | grep -q "built"		# core tier for this kernel build
id=$(ls $R/stand/gen | sort -n | tail -1)
grep -q "^module monsw demand .* majors=c:52 tier=core build=68060-260928-52$" $R/stand/gen/$id/build
rm -rf "${R:?}/stand/gen/${id:?}"
three; echo "disable" > $R/etc/conf/modreg.d/monsw
refused 3 $KB build $FACTS			# z3660rtg depends on the disabled monsw
grep -q "depends on monsw, which is not in the generation" $T/out
three; modpkg z3660eth class=boot majors=c:51
refused 3 $KB build $FACTS			# a boot module without match=
three; modpkg monsw class=demand
refused 3 $KB build $FACTS			# a demand module without majors= or fs=
grep -q "has no majors= and no fs=: nothing would load it" $T/out
three; modpkg monsw class=demand majors=c:51
refused 3 $KB build $FACTS			# another module's major
grep -q "major c:51 is registered to another module" $T/out
# c 68 is va2000's (2026-11-15): its demand record is composed; another module's c:68 is refused
three; modpkg va2000 class=demand majors=c:68
$KB build $FACTS | grep -q "built"
id=$(ls $R/stand/gen | sort -n | tail -1)
grep -q "^module va2000 demand .* majors=c:68$" $R/stand/gen/$id/build
rm -rf "${R:?}/stand/gen/${id:?}"
three; modpkg vaother class=demand majors=c:68
refused 3 $KB build $FACTS			# va2000's major
grep -q "major c:68 is registered to another module" $T/out
# c 57 is zz9knet's (2026-11-28): its boot record on the ZZ9000's two keys is
# composed; another module's c:57 is refused
three; modpkg zz9knet class=boot match=zorro:6d6e:03,zorro:6d6e:04 majors=c:57
$KB build $FACTS | grep -q "built"
id=$(ls $R/stand/gen | sort -n | tail -1)
grep -q "^module zz9knet boot .* match=zorro:6d6e:03,zorro:6d6e:04$" $R/stand/gen/$id/build
rm -rf "${R:?}/stand/gen/${id:?}"
three; modpkg zzother class=demand majors=c:57
refused 3 $KB build $FACTS			# zz9knet's major
grep -q "major c:57 is registered to another module" $T/out
three; modpkg monsw class=demand majors=c:52 depend=z3660rtg
refused 3 $KB build $FACTS			# a depend cycle
three; modpkg z3660eth class=boot match=always majors=c:51 depend=monsw
refused 3 $KB build $FACTS			# a boot module on a demand module
grep -q "module z3660eth: its depend= closure has a cycle or a demand-class dependency" $T/out
three; modpkg monsw class=root match=always
$KB build $FACTS | grep -q "built"		# root class on a module kernel (stage 4)
rm -rf "${R:?}/stand/gen/$(ls "${R:?}"/stand/gen | sort -n | tail -1)"
three; flip $MD/monsw 4
refused 1 $KB build $FACTS			# changed after apkg installed it
# a copy changed between build and commit
three; $KB build $FACTS | grep -q "built"
id=$(ls $R/stand/gen | sort -n | tail -1)
flip $R/stand/gen/$id/mod/monsw 4
refused 1 $KB commit
grep -q "changed since kbootset build" $T/out
rm -rf "${R:?}/stand/gen/${id:?}"
# the same with its size and CRC-32 kept: commit compares the SHA-256
three; $KB build $FACTS | grep -q "built"
id=$(ls $R/stand/gen | sort -n | tail -1)
python3 -I tests/host/crcfix.py $R/stand/gen/$id/mod/monsw 0 "$(size $R/stand/gen/$id/mod/monsw)" 56
refused 1 $KB commit
grep -q "changed since kbootset build" $T/out
rm -rf "${R:?}/stand/gen/${id:?}"
rm -f "${MD:?}"/* "${R:?}"/var/apkg/kpkg/mod-* "${R:?}"/etc/conf/modreg.d/* "${R:?}"/etc/conf/modreg.local.d/*
cp $T/kabi.static $R/stand/k46/kabi; record
echo "kbuild: module members (gates 1, 2, 3, the order, modreg parameters, the major table, a kernel row, commit, check) ok"

# root-class modules (C3-5 version 7, C4-4 version 3) on a module
# kernel whose sidecar names no built-in root controller or filesystem:
# the closure through the modules, the records with bss= and safe=1, the
# members in the store, gate 4 over the whole set
rootset() {	# rootset: zscsi drives the root disk, ufs mounts it, a4091 is spare
	rm -f "${MD:?}"/* "${R:?}"/var/apkg/kpkg/mod-* "${R:?}"/etc/conf/modreg.d/* "${R:?}"/etc/conf/modreg.local.d/*
	modpkg zscsi class=root match=zorro:144b:01 rank=z3660
	modpkg ufs class=root match=always
	modpkg a4091 class=root match=zorro:0202:54 rank=zorro
}
cp $T/disk.img $T/pre-root.img		# the store as the later sections expect it
pregens=" $(ls $R/stand/gen | tr '\n' ' ')"
msidecar 0x00060000
sed -i -e '/^root=/d' -e '/^rootfs=/d' $R/stand/k46/kabi; record
sed -i 's/^kabi static$/kabi k46.1.0/' $R/var/apkg/kpkg/kernel-kd060a
RFACTS="--line 46 --bootdev zorro:144b:01 --rootdev zorro:144b:01 --rootfs ufs --mem 16777216"
rootset
$KB build $RFACTS | grep -q "built"
id=$(ls $R/stand/gen | sort -n | tail -1)
grep -q "^module zscsi root [0-9]* at=0x10000 crc32=00000000 sha256=[0-9a-f]* path=/stand/gen/$id/mod/zscsi bss=0 match=zorro:144b:01 safe=1$" $R/stand/gen/$id/build
grep -q "^module ufs root .* bss=0 match=always safe=1$" $R/stand/gen/$id/build
grep -q "^module a4091 root .* bss=0 match=zorro:0202:54$" $R/stand/gen/$id/build
grep -q "^loader-min 3$" $R/stand/gen/$id/build	# root-class records need loader 3
$KB commit 2>/dev/null | grep -q "committed"
grep -a -q "^module zscsi root [0-9]* at=0x[0-9a-f]* crc32=[0-9a-f]* sha256=[0-9a-f]* bss=0 match=zorro:144b:01 safe=1$" $T/disk.img
grep -a -q "^module a4091 root [0-9]* at=0x[0-9a-f]* crc32=[0-9a-f]* sha256=[0-9a-f]* bss=0 match=zorro:0202:54$" $T/disk.img
$B/lsstore $T/disk.img 65536 | grep -q "lsstore: ok"
# the same set again, once the trial is good: the default already has
# these members, root-class ones included
$KB mark-good --booted $id > /dev/null
$KB build $RFACTS | grep -q "equals the default generation"
$KB commit 2>/dev/null | grep -q "nothing to commit"
# the closure: a root disk no module names; a filesystem none is
refused 3 $KB build --line 46 --bootdev zorro:144b:01 --rootdev zorro:dead:01 --rootfs ufs --mem 16777216
grep -q "root disk's controller zorro:dead:01 .* no root-class module names it" $T/out
refused 3 $KB build --line 46 --bootdev zorro:144b:01 --rootdev zorro:144b:01 --rootfs s5 --mem 16777216
grep -q "cannot mount a s5 root .* no root-class module is that filesystem" $T/out
# the root-class rules of gate 3
rootset; modpkg ufs class=root
refused 3 $KB build $RFACTS
grep -q "root-class module ufs has no match=" $T/out
rootset; modpkg ufs class=root match=always unload=allowed
refused 3 $KB build $RFACTS
grep -q "root-class module ufs says unload=allowed" $T/out
rootset; modpkg z3660eth class=boot match=always majors=c:51; modpkg ufs class=root match=always depend=z3660eth
refused 3 $KB build $RFACTS
grep -q "root-class module ufs depends on z3660eth, which is not root class" $T/out
rootset; modpkg monsw class=demand majors=b:20
refused 3 $KB build $RFACTS
grep -q "a block major needs a root-class module" $T/out
rootset; modpkg ramdisk class=root match=always majors=b:20
$KB build $RFACTS | grep -q "built"
rm -rf "${R:?}/stand/gen/$(ls "${R:?}"/stand/gen | sort -n | tail -1)"
# safe mode keeps the card numbers (spec 70 section 4): every
# controller module ranked at or before the root's class joins the safe
# set; on an A4091 root the Z3660's, on a built-in WD root the Z3660's
# and the A4091's; Gayle's never (ide sorts last)
safeset() {	# safeset ROOTDEV MOD...: build, check MOD... safe, gayle not
	rd=$1; shift
	$KB build --line 46 --bootdev $rd --rootdev $rd --rootfs ufs --mem 16777216 > $T/out ||
		{ echo "kbuild: the $rd root was not built" >&2; cat $T/out >&2; exit 1; }
	id=$(ls $R/stand/gen | sort -n | tail -1)
	for m in "$@"; do
		grep -q "^module $m root .* safe=1$" $R/stand/gen/$id/build ||
			{ echo "kbuild: $m not in the safe set of a $rd root" >&2; cat $R/stand/gen/$id/build >&2; exit 1; }
	done
	grep -q "^module gayle root .* match=mobo:gayle$" $R/stand/gen/$id/build ||
		{ echo "kbuild: gayle in the safe set of a $rd root" >&2; exit 1; }
	rm -rf "${R:?}/stand/gen/${id:?}"
}
rootset; modpkg gayle class=root match=mobo:gayle rank=ide
safeset zorro:0202:54 a4091 zscsi ufs
echo "root=mobo:a3000-wd" >> $R/stand/k46/kabi; record
sed -i 's/^kabi static$/kabi k46.1.0/' $R/var/apkg/kpkg/kernel-kd060a
safeset mobo:a3000-wd zscsi a4091 ufs
sed -i '/^root=/d' $R/stand/k46/kabi; record
sed -i 's/^kabi static$/kabi k46.1.0/' $R/var/apkg/kpkg/kernel-kd060a
# the Buddha's stand-in (C4-2 section 8.2): a root on zorro:1212:00 is
# covered by a module that lists mobo:buddha, which is the root's module
# and ranks ide, so the safe set holds every controller module, Gayle's
# too; a module listing only zorro:1212:2a, the Catweasel, covers nothing
rootset; modpkg gayle class=root match=mobo:gayle rank=ide
modpkg buddha class=root match=zorro:1212:2a,mobo:buddha rank=ide
$KB build --line 46 --bootdev zorro:1212:00 --rootdev zorro:1212:00 --rootfs ufs --mem 16777216 > $T/out ||
	{ echo "kbuild: the Buddha root through mobo:buddha was not built" >&2; cat $T/out >&2; exit 1; }
id=$(ls $R/stand/gen | sort -n | tail -1)
for m in buddha gayle zscsi a4091 ufs; do
	grep -q "^module $m root .* safe=1$" $R/stand/gen/$id/build ||
		{ echo "kbuild: $m not in the safe set of a Buddha root" >&2; cat $R/stand/gen/$id/build >&2; exit 1; }
done
grep -q "^module buddha root .* match=zorro:1212:2a,mobo:buddha safe=1$" $R/stand/gen/$id/build
rm -rf "${R:?}/stand/gen/${id:?}"
rootset; modpkg buddha class=root match=zorro:1212:2a rank=ide
refused 3 $KB build --line 46 --bootdev zorro:1212:00 --rootdev zorro:1212:00 --rootfs ufs --mem 16777216
grep -q "boot disk's controller zorro:1212:00 .* no root-class module names it" $T/out
rootset; modpkg buddha class=root match=mobo:buddha rank=ide
refused 3 $KB build --line 46 --bootdev zorro:1212:2a --rootdev zorro:1212:2a --rootfs ufs --mem 16777216
grep -q "boot disk's controller zorro:1212:2a .* no root-class module names it" $T/out
# gate 7: a store whose loader is version 2 cannot place root-class
# modules, so the generation is refused when it is composed
head -c 8454144 /dev/zero > $T/v2.img
$B/kbootset -R $R --image $T/v2.img --offset 65536 create 8388608 $B/rt/boot2.bin --version 2 >/dev/null
rootset
refused 7 $B/kbootset -R $R --image $T/v2.img --offset 65536 build $RFACTS
grep -q "root-class modules, which need loader version 3; the installed loader is version 2" $T/out
# a root-class module for a controller the kernel drives itself (its
# sidecar's root=) is refused: two drivers on one board (C4-4 v4 section 4)
msidecar 0x00060000
sed -i 's/^kabi static$/kabi k46.1.0/' $R/var/apkg/kpkg/kernel-kd060a
rootset
refused 3 $KB build $RFACTS
grep -q "root-class module .* is for zorro:[0-9a-f:]*, which the kernel drives itself" $T/out
msidecar 0x00060000
sed -i -e '/^root=/d' -e '/^rootfs=/d' $R/stand/k46/kabi; record
sed -i 's/^kabi static$/kabi k46.1.0/' $R/var/apkg/kpkg/kernel-kd060a
# gate 4: a kernel whose arena is 8 mod 16 in the image (an identity
# record older than C3-3 version 5) can start no root-class module
msidecar 0x00060000
sed -i -e '/^root=/d' -e '/^rootfs=/d' -e 's/^arena=0x0009a000 /arena=0x0009a008 /' $R/stand/k46/kabi; record
sed -i 's/^kabi static$/kabi k46.1.0/' $R/var/apkg/kpkg/kernel-kd060a
rootset
refused 4 $KB build $RFACTS
grep -q "arena is at image offset 0x0009a008, not a multiple of 16" $T/out
msidecar 0x00060000
sed -i -e '/^root=/d' -e '/^rootfs=/d' $R/stand/k46/kabi; record
sed -i 's/^kabi static$/kabi k46.1.0/' $R/var/apkg/kpkg/kernel-kd060a
# a medium's pristine generation with the root set: mkstore's root lines
rootset
$B/kbootset -R $R media --floppy $T/r1.adf $T/r2.adf --boot1 $B/rt/boot1.img \
	--boot2 $B/rt/boot2.bin $RFACTS > /dev/null 2>&1
grep -q "^module zscsi root .*/stand/gen/1/mod/zscsi z=deflate bss=0 match=zorro:144b:01 safe=1$" $T/r1.adf.spec
grep -q "^module a4091 root .*/stand/gen/1/mod/a4091 z=deflate bss=0 match=zorro:0202:54$" $T/r1.adf.spec
$B/lsstore $T/r1.adf 0 $T/r2.adf | grep -q "lsstore: ok"
# a RAM-disk root (C4-3 section 1): the module that owns b:20 is the
# root's controller, so it is in the safe set; on a disk root it is not
modpkg ramdisk class=root match=always majors=b:20
head -c 4096 /dev/zero > $T/mini.img
$B/kbootset -R $R media --floppy $T/r1.adf $T/r2.adf --boot1 $B/rt/boot1.img \
	--boot2 $B/rt/boot2.bin --ramdisk $T/mini.img $RFACTS --root ramdisk --swap none > /dev/null 2>&1
grep -q "^module ramdisk root .*/stand/gen/1/mod/ramdisk z=deflate bss=0 match=always safe=1$" $T/r1.adf.spec
# one swap per boot: the image comes after the root modules, in
# boot2's read order, so an image that spans the two volumes is the only
# member to ask for volume 2 (the other order asked 2, 1, 2)
head -c 300000 /dev/urandom > $T/bigmini.img
$B/kbootset -R $R media --floppy $T/r1.adf $T/r2.adf --boot1 $B/rt/boot1.img \
	--boot2 $B/rt/boot2.bin --ramdisk $T/bigmini.img $RFACTS > /dev/null 2>&1
tail -1 $T/r1.adf.spec | grep -q "^ramdisk miniroot "
$B/kbootset -R $R media --floppy $T/o1.adf $T/o2.adf --boot1 $B/rt/boot1.img \
	--boot2 $B/rt/boot2.bin $RFACTS > /dev/null 2>&1
$B/b2medium $T/r1.adf $T/r2.adf $T/o1.adf > $T/out ||
	{ echo "kbuild: the RAM-disk pair did not read" >&2; cat $T/out >&2; exit 1; }
grep -q "^b2medium: ramdisk miniroot 300000 bytes from 1:0x" $T/out
grep -q "^b2medium: 1 volume change(s), .*: ok$" $T/out ||
	{ echo "kbuild: the RAM-disk pair needs more than one swap" >&2; cat $T/out >&2; exit 1; }
# the control: the same spec with the image before the modules, as it was,
# makes boot2 go back to volume 1, so this case does span the volumes
awk '/^ramdisk / { next } { print } /^kernel / { while ((getline l < f) > 0) if (l ~ /^ramdisk /) print l }' \
	f=$T/r1.adf.spec $T/r1.adf.spec > $T/old.spec
$B/mkstore -f -o $T/old1.adf -o $T/old2.adf -1 $B/rt/boot1.img -2 $B/rt/boot2.bin $T/old.spec > /dev/null
$B/b2medium $T/old1.adf $T/old2.adf $T/o1.adf > $T/out || true
grep -q "^b2medium: [2-9] volume change(s)" $T/out ||
	{ echo "kbuild: the old order did not need more swaps: the case does not span the volumes" >&2; cat $T/out >&2; exit 1; }
rm -f "${T:?}"/old1.adf "${T:?}"/old2.adf "${T:?}"/old.spec
# --ramdisk alone gives root ramdisk and swap none (C4-3 section 1)
$B/kbootset -R $R media --floppy $T/r1.adf $T/r2.adf --boot1 $B/rt/boot1.img \
	--boot2 $B/rt/boot2.bin --ramdisk $T/mini.img $RFACTS > /dev/null 2>&1
grep -q "^root ramdisk$" $T/r1.adf.spec
grep -q "^swap none$" $T/r1.adf.spec
grep -q "^module ramdisk root .* match=always safe=1$" $T/r1.adf.spec
$B/kbootset -R $R media --floppy $T/r1.adf $T/r2.adf --boot1 $B/rt/boot1.img \
	--boot2 $B/rt/boot2.bin $RFACTS > /dev/null 2>&1
grep -q "^module ramdisk root .*/stand/gen/1/mod/ramdisk z=deflate bss=0 match=always$" $T/r1.adf.spec
# the netinstall raw image (C4-3 section 1): a disk store that roots on
# the RAM disk, gated as the CD's generation and written by mkstore's
# engine: read-only, members raw; the same bytes as mkstore on that spec
modpkg ramdisk class=root match=always majors=b:20
head -c 8454144 /dev/zero > $T/rdisk.img
SOURCE_DATE_EPOCH=1793100000 $B/kbootset -R $R media --disk $T/rdisk.img --offset 65536 --size 8388608 \
	--boot1 $B/rt/boot1.img --boot2 $B/rt/boot2.bin --ramdisk $T/mini.img $RFACTS > $T/out 2>&1 ||
	{ echo "kbuild: media --disk --ramdisk" >&2; cat $T/out >&2; exit 1; }
grep -q "^root ramdisk$" $T/rdisk.img.spec
grep -q "^swap none$" $T/rdisk.img.spec
grep -q "^module ramdisk root .* match=always safe=1$" $T/rdisk.img.spec
! grep -q "z=deflate" $T/rdisk.img.spec
$B/lsstore $T/rdisk.img 65536 > $T/out
grep -q "lsstore: ok" $T/out
head -c 8454144 /dev/zero > $T/rdisk2.img
SOURCE_DATE_EPOCH=1793100000 $B/mkstore -o $T/rdisk2.img -p 65536 -s 8388608 -1 $B/rt/boot1.img \
	-2 $B/rt/boot2.bin -r $T/rdisk.img.spec > /dev/null
cmp -s $T/rdisk.img $T/rdisk2.img || { echo "kbuild: media --disk --ramdisk differs from mkstore -r on its spec" >&2; exit 1; }
rm -f "${T:?}"/rdisk.img "${T:?}"/rdisk2.img "${T:?}"/rdisk.img.spec
# the root filesystem's module of boot class (cdfs) is composed as a root
# record on a generation that roots on it, and stays boot class otherwise
# (C4-4 section 1.3)
rootset
modpkg cdfs class=boot match=always fs=cdfs
$KB build --line 46 --bootdev zorro:144b:01 --rootdev zorro:144b:01 --rootfs cdfs --mem 16777216 |
	grep -q "built"
id=$(ls $R/stand/gen | sort -n | tail -1)
grep -q "^module cdfs root [0-9]* at=0x10000 .* match=always safe=1$" $R/stand/gen/$id/build
rm -rf "${R:?}/stand/gen/${id:?}"
$KB build $RFACTS | grep -q "built"
id=$(ls $R/stand/gen | sort -n | tail -1)
grep -q "^module cdfs boot [0-9]* path=/stand/gen/$id/mod/cdfs .* match=always$" $R/stand/gen/$id/build
rm -rf "${R:?}/stand/gen/${id:?}"
# a demand-class filesystem (C4-6 section 5): it needs a kernel at kabi
# minor 4, whose core loads a filesystem at its first mount; its record
# carries fs= and no majors=; majors= with fs= and a second module of the
# same type are refused; as the rootfs it is still promoted to a root record
rootset
modpkg cdfs class=demand fs=cdfs
refused 3 $KB build $RFACTS
grep -q "demand-class filesystem cdfs needs a kernel that loads a filesystem at its first mount, kabi minor 4" $T/out
sed -i 's/^kabi=k46.1.0$/kabi=k46.1.4/' $R/stand/k46/kabi
record; sed -i 's/^kabi static$/kabi k46.1.4/' $R/var/apkg/kpkg/kernel-kd060a
$KB build $RFACTS | grep -q "built"
id=$(ls $R/stand/gen | sort -n | tail -1)
grep -q "^module cdfs demand [0-9]* path=/stand/gen/$id/mod/cdfs sha256=[0-9a-f]* fs=cdfs$" $R/stand/gen/$id/build
rm -rf "${R:?}/stand/gen/${id:?}"
$KB build --line 46 --bootdev zorro:144b:01 --rootdev zorro:144b:01 --rootfs cdfs --mem 16777216 |
	grep -q "built"
id=$(ls $R/stand/gen | sort -n | tail -1)
grep -q "^module cdfs root [0-9]* at=0x10000 .* match=" $R/stand/gen/$id/build
rm -rf "${R:?}/stand/gen/${id:?}"
modpkg cdfs class=demand fs=cdfs majors=c:52
refused 3 $KB build $RFACTS
grep -q "demand-class module cdfs has majors= and fs=" $T/out
modpkg cdfs class=demand fs=cdfs
modpkg cdfs2 class=boot match=always fs=cdfs
refused 3 $KB build $RFACTS
grep -q "modules cdfs and cdfs2 are both filesystem type cdfs" $T/out
rm -f "${MD:?}"/cdfs2 "${R:?}"/var/apkg/kpkg/mod-cdfs2
# gate 1's "differs" line at its longest (a 40-character module file, a
# 60-character package name, the longest a record name line gives) keeps
# the whole reinstall command
ln=llllllllllllllllllllllllllllllllllllllll
pn=pppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp
modpkg $ln class=boot match=always
sed -i "s/^name mod-$ln\$/name $pn/" $R/var/apkg/kpkg/mod-$ln
flip $MD/$ln 64
refused 1 $KB build $RFACTS
grep -q "gate 1 (hash): /etc/conf/mod.d/$ln differs from what package $pn installed: changed by hand or by a bare pkgadd; reinstall it with apkg (apkg -f install $pn)\$" $T/out
rm -f "${MD:?}/$ln" "${R:?}/var/apkg/kpkg/mod-$ln"
sed -i 's/^kabi=k46.1.4$/kabi=k46.1.0/' $R/stand/k46/kabi
record; sed -i 's/^kabi static$/kabi k46.1.0/' $R/var/apkg/kpkg/kernel-kd060a
# gate 4: the whole root set against an arena that holds the directory
# and the manifest copy (about 1 000 bytes) but not the modules too
rootset
msidecar 0x00000600
sed -i -e '/^root=/d' -e '/^rootfs=/d' $R/stand/k46/kabi; record
sed -i 's/^kabi static$/kabi k46.1.0/' $R/var/apkg/kpkg/kernel-kd060a
$KB build $RFACTS | grep -q "built"
refused 4 $KB commit
grep -q "the manifest copy and the root set need" $T/out
rm -rf "${R:?}/stand/gen/$(ls "${R:?}"/stand/gen | sort -n | tail -1)"
rm -f "${MD:?}"/* "${R:?}"/var/apkg/kpkg/mod-*
for g in $(ls $R/stand/gen); do
	case "$pregens" in *" $g "*) ;; *) rm -rf "${R:?}/stand/gen/${g:?}" ;; esac
done
cp $T/pre-root.img $T/disk.img
cp $T/kabi.static $R/stand/k46/kabi; record
echo "kbuild: root-class modules (gate 3 closure and rules, records, store members, gate 4) ok"

# check: every member against its manifest, the default generation against
# the installed kernel; a damaged member makes it say BAD and exit 1
$KB check > $T/out
grep -q "generation 1 kernel unix: .* CRC-32 and SHA-256 ok" $T/out
grep -q "check: 0 problem(s)" $T/out
grep -q "is generation [0-9]*'s kernel, not the default: kbootset default [0-9]* boots it again" $T/out
cp $T/disk.img $T/before.img
flip $T/disk.img $((65536 + 65536 + 5000))
set +e
$KB check > $T/out; rc=$?
set -e
[ $rc -eq 1 ] && grep -q "generation 1 kernel unix: CRC-32 BAD" $T/out
cp $T/before.img $T/disk.img
echo "kbuild: check ok"

# media builds: the pristine generation of a new medium from the
# same root, every gate run; a disk store by kbootset's core, the floppy
# pair and the CD tree by mkstore's engine
MB="$B/kbootset -R $R"
head -c 8454144 /dev/zero > $T/media.img
$MB media --disk $T/media.img --offset 65536 --size 8388608 --boot1 $B/rt/boot1.img \
	--boot2 $B/rt/boot2.bin $FACTS --root "$ROOTREC" 2>/dev/null | grep -q "pristine generation"
$B/lsstore $T/media.img 65536 | grep -q "lsstore: ok"
$B/kbootset -R $R --image $T/media.img --offset 65536 check | grep -q "check: 0 problem(s)"
$MB media --floppy $T/m1.adf $T/m2.adf --boot1 $B/rt/boot1.img --boot2 $B/rt/boot2.bin \
	$FACTS > /dev/null
$B/lsstore $T/m1.adf 0 $T/m2.adf | grep -q "lsstore: ok"
grep -q "z=deflate" $T/m1.adf.spec
$MB media --cd $T/mcd $FACTS > /dev/null
$B/lsstore -C $T/mcd | grep -q "lsstore: ok"
grep -q "sha256=" $T/mcd/BOOT/K46/G1.GMF
# a read-only medium's boot controller is its loader's, never the kernel's
# (C2-4 §13): gate 3 checks only the root controller; a --bootdev the
# kernel has no driver for is noted and the spec is the same
RO="--line 46 --rootdev zorro:0202:54 --rootfs ufs --mem 16777216"
$MB media --cd $T/mcd2 $RO > $T/out 2>&1 || { echo "kbuild: media --cd without --bootdev" >&2; cat $T/out >&2; exit 1; }
$MB media --cd $T/mcd3 $RO --bootdev zorro:dead:01 > $T/out 2>&1 ||
	{ echo "kbuild: media --cd with a foreign --bootdev" >&2; cat $T/out >&2; exit 1; }
grep -q "^kbootset: --bootdev is not used for a read-only medium" $T/out
cmp -s $T/mcd2.spec $T/mcd3.spec || [ "$(grep -v '^created' $T/mcd2.spec)" = "$(grep -v '^created' $T/mcd3.spec)" ]
$MB media --floppy $T/r1.adf $T/r2.adf --boot1 $B/rt/boot1.img --boot2 $B/rt/boot2.bin \
	$RO --bootdev zorro:dead:01 > /dev/null 2>&1
set +e
$MB media --cd $T/mcd4 --line 46 --rootfs ufs --mem 16777216 > $T/out 2>&1; rc=$?
set -e
[ $rc -eq 4 ] && grep -q "gate 3.*the root disk's controller is unknown: name --rootdev" $T/out
set +e
head -c 8454144 /dev/zero > $T/media2.img
$MB media --disk $T/media2.img --offset 65536 --size 8388608 --boot1 $B/rt/boot1.img \
	--boot2 $B/rt/boot2.bin $RO --bootdev zorro:dead:01 --root "$ROOTREC" > $T/out 2>&1; rc=$?
set -e
[ $rc -eq 4 ] && grep -q "no driver for the boot disk's controller zorro:dead:01" $T/out
rm -f "${T:?}"/media2.img
# a refused gate writes no medium
set +e
$MB media --floppy $T/x1.adf $T/x2.adf --boot1 $B/rt/boot1.img --boot2 $B/rt/boot2.bin \
	--line 46 --bootdev zorro:0202:54 --rootdev zorro:0202:54 --rootfs ufs > $T/out; rc=$?
set -e
[ $rc -eq 4 ] && grep -q "gate 6" $T/out && [ ! -e $T/x1.adf ]
# a medium's pristine generation takes the installed modules too: their
# records in the spec, their copies under the root's /stand/gen/1/mod/
msidecar 0x00060000
three
$MB media --floppy $T/mm1.adf $T/mm2.adf --boot1 $B/rt/boot1.img --boot2 $B/rt/boot2.bin \
	$FACTS > $T/out || { echo "kbuild: media with modules" >&2; cat $T/out >&2; exit 1; }
grep -q "^module z3660eth boot $(size $MD/z3660eth) path=/stand/gen/1/mod/z3660eth sha256=$(sha $MD/z3660eth) match=" $T/mm1.adf.spec
grep -q "^module z3660rtg demand .* depend=monsw$" $T/mm1.adf.spec
! grep -q "^param " $T/mm1.adf.spec		# every parameter at its declared default
cmp -s $MD/monsw $R/stand/gen/1/mod/monsw
$B/lsstore $T/mm1.adf 0 $T/mm2.adf | grep -q "lsstore: ok"
rm -f "${MD:?}"/* "${R:?}"/var/apkg/kpkg/mod-* "${R:?}"/etc/conf/modreg.d/* "${R:?}"/etc/conf/modreg.local.d/*
rm -rf "${R:?}/stand/gen/1/mod"
cp $T/kabi.static $R/stand/k46/kabi; record
echo "kbuild: media (disk, floppy pair, CD; a medium with modules) ok"

# commit --spec with z=deflate on the kbootset the box runs (no zlib: its
# own deflate): the member is stored deflated, the store checks, and a
# generation that fits only deflated is accepted (the stage-3 emulator
# rows on a 4 MiB store)
KZ="$B/kbootset-nz --image $T/z.img --offset 0"
head -c 1048576 /dev/zero > $T/z.img
$KZ create 1048576 $B/rt/boot2.bin > /dev/null
{ head -c 300000 /dev/urandom | od -An -tx1 | tr -d ' \n' | head -c 600000; head -c 600000 /dev/zero; } > $T/zkern
printf 'line k46\nkabi static\nloader-min 1\nrootfs ufs\nroot sd id=144b0100 unit=6 slice=1\nkernel unix %s z=deflate\n' $T/zkern > $T/z.spec
$KZ commit --spec $T/z.spec > $T/out 2>&1 || { echo "kbuild: --spec z=deflate refused" >&2; cat $T/out >&2; exit 1; }
$B/lsstore $T/z.img 0 | grep -q "kernel  unix .*(deflate)  crc .* ok"
$B/lsstore $T/z.img 0 | grep -q "lsstore: ok"
$KZ check | grep -q "check: 0 problem(s)"
sed 's/ z=deflate//' $T/z.spec > $T/zraw.spec
head -c 1048576 /dev/zero > $T/z.img
$KZ create 1048576 $B/rt/boot2.bin > /dev/null
refused 5 $KZ commit --spec $T/zraw.spec			# raw, it does not fit
echo "kbuild: --spec z=deflate on the box's kbootset (its own deflate) ok"

