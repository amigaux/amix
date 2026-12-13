#!/bin/sh
#
# smoke.sh -- GNU nano 9.3 acceptance, ON THE BOX.
#
#     sh tests/smoke.sh [prefix]          (default /opt/amix)
#
# nano needs a terminal, so the editing checks run it on a pseudo-terminal
# with tests/ptyrun (built with the package, not shipped; see ptyrun.c),
# TERM=vt100, and type a script at it: an edit written and left, the
# minibar's line count, the file browser's size column, every syntax file
# loaded by name, rnano's restricted mode.  1992 Bourne shell: backticks,
# expr, no grep -q, no $(...), no `!'.  Result lines start with "RES "; the
# last is "RES smoke PASS" or "RES smoke FAIL <n>".

X=${1:-/opt/amix}
N=$X/bin/nano
P=`pwd`/tests/ptyrun
fails=0
ok()  { echo "RES ok   $*"; }
bad() { echo "RES FAIL $*"; fails=`expr $fails + 1`; }
has() { grep "$2" "$1" > /dev/null 2>&1; }
# pty <name> <script> <program> [<arg>...]: <program> on a pty, typed at
# from <script>; its output in <name>.log, ptyrun's own words in
# <name>.err, the status in $rc
pty() { n=$1; sc=$2; shift; shift; $P $n.log $sc "$@" 2> $n.err; rc=$?; }

[ -x $N ] || { echo "RES FAIL $N not executable"; echo "RES smoke FAIL 1"; exit 1; }
[ -x $P ] || { echo "RES FAIL $P missing (tests/fixtures)"; echo "RES smoke FAIL 1"; exit 1; }
TERM=vt100; export TERM
rm -rf nsmoke; mkdir nsmoke; cd nsmoke || exit 1

# --- 1. the binary ----------------------------------------------------------------------
$N --version > v.out 2>&1; rc=$?
v=`sed -n 1p v.out`
[ $rc -eq 0 ] && has v.out '^ GNU nano, version 9\.3$' && ok "nano --version:$v" || bad "nano --version rc=$rc:$v"

# --- 2. an edit: type a line, ^O RETURN writes it, ^X leaves -----------------------------
cat > e.scr <<'EOF'
wait Exit
send hello from nano
sleep 1
send ^O
wait Write to File
send \r
wait Wrote 1 line
send ^X
EOF
pty e e.scr $N -I e1.txt
[ $rc -eq 0 ] && [ "`cat e1.txt 2>/dev/null`" = "hello from nano" ] \
	&& ok "edit, ^O, ^X: e1.txt holds the typed line ('Wrote 1 line' shown)" \
	|| bad "edit rc=$rc: e1.txt is '`cat e1.txt 2>/dev/null`' `cat e.err`"

# --- 3. the minibar's line count (patches/07) --------------------------------------------
cat > m.scr <<'EOF'
wait line)
screen m.txt
send ^X
EOF
pty m m.scr $N -I --minibar e1.txt
has m.txt 'e1.txt  *(1 line)' && [ $rc -eq 0 ] && ok "minibar: 'e1.txt (1 line)'" \
	|| bad "minibar rc=$rc: `grep line m.txt` `cat m.err`"

# --- 4. the file browser's size column (patches/06) --------------------------------------
mkdir b
dd if=/dev/zero of=b/f100 bs=100 count=1 > /dev/null 2>&1
dd if=/dev/zero of=b/f3000 bs=3000 count=1 > /dev/null 2>&1
cat > b.scr <<'EOF'
wait Exit
send ^R
wait File to insert
send ^T
wait f3000
sleep 2
screen ../b.txt
send ^X
sleep 1
send ^C
sleep 1
send ^X
EOF
cd b; pty ../b ../b.scr $N -I; cd ..
s100=`sed -n 's/.*f100  *\([0-9][0-9]*  *[ KMG]B\).*/\1/p' b.txt | sed -n 1p`
s3000=`sed -n 's/.*f3000  *\([0-9][0-9]*  *[ KMG]B\).*/\1/p' b.txt | sed -n 1p`
[ "$s100" = "100  B" ] && ok "browser: f100 shows '$s100'" || bad "browser: f100 shows '$s100', want '100  B' (rc=$rc)"
[ "$s3000" = "2 KB" ] && ok "browser: f3000 shows '$s3000'" || bad "browser: f3000 shows '$s3000', want '2 KB' (rc=$rc)"

# --- 5. the syntax files: every one listed, and each loaded by name without an error -----
nf=`ls $X/share/nano/*.nanorc $X/share/nano/extra/*.nanorc | wc -l | tr -d ' '`
cat > rc <<EOF
include "$X/share/nano/*.nanorc"
include "$X/share/nano/extra/*.nanorc"
EOF
$N --rcfile=`pwd`/rc -z > z.out 2>&1; rc=$?
names=`sed 1d z.out`
nn=`echo $names | wc -w | tr -d ' '`
[ $rc -eq 0 ] && [ "$nn" = "$nf" ] && ok "nano -z with every syntax file included lists $nn syntaxes" \
	|| bad "nano -z rc=$rc lists $nn syntaxes for $nf files: `cat z.out`"
cat > y.scr <<'EOF'
wait Exit
send ^X
EOF
yb=0; yn=0
for s in $names; do
	pty y.$s y.scr $N --rcfile=`pwd`/rc -Y $s y.txt
	yn=`expr $yn + 1`
	if [ $rc -ne 0 ] || has y.$s.log 'Error in' || has y.$s.log 'Mistakes in'; then
		bad "syntax $s: rc=$rc `tr '\033\015' '  ' < y.$s.log | sed -n 's/.*\(Error in [^]]*\).*/\1/p' | sed -n 1p` `cat y.$s.err`"
		yb=`expr $yb + 1`
	fi
done
[ $yn -gt 0 ] && [ $yb -eq 0 ] && ok "each of the $yn syntaxes loads by name (-Y) with no error"

# colour on a terminal type that can show it: nano numbers the colour pairs
# of a syntax from 14 up, so the entry needs pairs#16 or more.  None of the
# stock entries has colours; the dtterm entry the cde package installs has
# colors#8 but pairs#8, so this is skipped on a box with only those.
echo 'int main(void) { return 0; }' > t.c
esc=`echo x | tr x '\033'`
tc=`tput -T dtterm colors 2>/dev/null`; tp=`tput -T dtterm pairs 2>/dev/null`
if [ "$tc" -ge 8 ] 2>/dev/null && [ "$tp" -ge 16 ] 2>/dev/null; then
	TERM=dtterm; export TERM
	# wait for the text itself: a key typed before nano has drawn it makes
	# curses skip that update
	cat > k.scr <<'EOF'
wait return
sleep 1
send ^X
EOF
	pty k k.scr $N --rcfile=`pwd`/rc t.c
	TERM=vt100; export TERM
	[ $rc -eq 0 ] && has k.log "${esc}\[3[0-7]" && ok "TERM=dtterm: t.c is shown in colour (c.nanorc)" \
		|| bad "TERM=dtterm: no colour sequence in the output for t.c (rc=$rc, `wc -c < k.log | tr -d ' '` bytes) `cat k.err`"
else
	echo "RES skip colour: dtterm has colors '$tc' pairs '$tp', nano needs 8 and 16"
fi

# the sample nanorc as shipped
cat > s.scr <<'EOF'
wait Exit
send ^X
EOF
pty s s.scr $N --rcfile=$X/share/examples/nano/sample.nanorc e1.txt
if [ $rc -eq 0 ] && has s.log 'Read 1 line'; then
	if has s.log 'Mistakes in' || has s.log 'Error in'; then bad "sample.nanorc: errors"
	else ok "nano --rcfile=sample.nanorc reads e1.txt with no error"; fi
else bad "sample.nanorc rc=$rc `cat s.err`"; fi

# --- 6. rnano: restricted mode -----------------------------------------------------------
cat > r.scr <<'EOF'
wait Exit
send ^T
wait restricted mode
send ^X
EOF
pty r r.scr $X/bin/rnano -I r.txt
[ $rc -eq 0 ] && ok "rnano: ^T says 'This function is disabled in restricted mode'" \
	|| bad "rnano rc=$rc `cat r.err`"

cd ..
if [ $fails -eq 0 ]; then echo "RES smoke PASS"; else echo "RES smoke FAIL $fails"; fi
[ $fails -eq 0 ]
