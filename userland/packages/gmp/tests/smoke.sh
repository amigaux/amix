#!/bin/sh
#
# smoke.sh -- check the installed GMP, ON THE BOX.
#
#     sh tests/smoke.sh
#
# 1992 Bourne shell: backticks, expr, no grep -q, no $(...).  Result lines
# start with "RES "; the last is "RES smoke PASS" or "RES smoke FAIL <n>".
#
# 1. gmp-test, which the package ships: a program built with the GCC 14
#    cross compiler against this libgmp.a, as the package's users build.
# 2. An integer program compiled here with the box's own cc, if it has one.

B=/opt/amix/bin/gmp-test
W=${TMPDIR:-/tmp}/gmpsmk$$
fails=0
ok()  { echo "RES ok   $*"; }
bad() { echo "RES FAIL $*"; fails=`expr $fails + 1`; }

trap 'rm -f "$W.c" "$W.o" "$W" "$W.out"' 0
trap 'exit 1' 1 2 15

# 1. the shipped test program: ten checks, one line each
"$B" > "$W.out" 2>&1
rc=$?
sed -e 's/^ok /RES ok   /' -e 's/^FAIL /RES FAIL /' "$W.out"
n=`grep -c '^ok ' "$W.out"`
if [ $rc -eq 0 ] && [ "$n" -eq 10 ]; then
	ok "gmp-test: 10 checks, exit 0"
else
	bad "gmp-test: $n of 10 checks passed, exit $rc"
fi

# 2. the box's cc
CC=${CC:-cc}
cat > "$W.c" <<'C'
#include <gmp.h>
#include <stdio.h>
#include <string.h>

int
main(void)
{
	static const char expected[] =
	    "115792089237316195423570985008687907853269984665640564039457584007913129639935";
	char actual[128];
	mpz_t value;

	mpz_init(value);
	mpz_ui_pow_ui(value, 2, 256);
	mpz_sub_ui(value, value, 1);
	mpz_get_str(actual, 10, value);
	puts(actual);
	mpz_clear(value);
	return strcmp(actual, expected) != 0;
}
C
if [ ! -x /usr/ccs/bin/as ]; then
	echo "RES skip the box's cc: no compiler installed"
elif "$CC" -I/opt/amix/include -o "$W" "$W.c" /opt/amix/lib/libgmp.a > "$W.out" 2>&1; then
	"$W" > "$W.out" 2>&1
	rc=$?
	if [ $rc -eq 0 ]; then
		ok "an integer program built with the box's $CC: 2^256 - 1"
	else
		bad "a program built with the box's $CC: exit $rc: `cat $W.out`"
	fi
else
	bad "the box's $CC does not build an integer program: `cat $W.out`"
fi

if [ $fails -eq 0 ]; then echo "RES smoke PASS"; else echo "RES smoke FAIL $fails"; fi
[ $fails -eq 0 ]
