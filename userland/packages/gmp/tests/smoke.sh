#!/bin/sh
# GMP functional smoke test; run on an installed AMIX system.

CC=${CC:-cc}
TMP=${TMPDIR:-/tmp}/gmp-smoke-$$
SRC=$TMP.c
BIN=$TMP

trap 'rm -f "$SRC" "$BIN"' 0
trap 'exit 1' 1 2 15

cat > "$SRC" <<'C'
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

	if (strcmp(actual, expected) != 0) {
		fprintf(stderr, "FAIL: 2^256 - 1 produced:\n%s\n", actual);
		mpz_clear(value);
		return 1;
	}

	mpz_clear(value);
	puts("PASS: GMP 2^256 - 1 arithmetic and decimal conversion");
	return 0;
}
C

echo "Compiling GMP smoke test..."
if "$CC" -I/opt/amix/include "$SRC" \
    /opt/amix/lib/libgmp.a -o "$BIN"
then
	:
else
	echo "FAIL: GMP smoke test compilation"
	exit 1
fi

echo "Running GMP smoke test..."
if "$BIN"
then
	:
else
	echo "FAIL: GMP smoke test execution"
	exit 1
fi
