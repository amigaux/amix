/*
 * gmp-test.c -- check the installed GMP on this machine.
 *
 * MIT licence, see LICENSE in userland/packages.  The program links GMP
 * statically; GMP's own terms are in /opt/amix/doc/gmp.
 *
 * One line per check, "ok <what>" or "FAIL <what>"; exit 1 if any failed.
 * The expected values were computed with Python's integers, not with GMP.
 */
#include <stdio.h>
#include <string.h>
#include <gmp.h>

static int fails;

static void
check(int good, const char *what)
{
	printf("%s %s\n", good ? "ok" : "FAIL", what);
	if (!good)
		fails++;
}

static int
is(const mpz_t v, const char *want)
{
	char got[256];

	if (mpz_sizeinbase(v, 10) + 2 > sizeof got)
		return 0;
	mpz_get_str(got, 10, v);
	if (strcmp(got, want) == 0)
		return 1;
	printf("     got  %s\n     want %s\n", got, want);
	return 0;
}

int
main(void)
{
	mpz_t a, b, c, d, e;
	mpf_t f;
	char buf[80];
	int n;

	mpz_init(a); mpz_init(b); mpz_init(c); mpz_init(d); mpz_init(e);

	sprintf(buf, "%d.%d.%d", __GNU_MP_VERSION, __GNU_MP_VERSION_MINOR,
	    __GNU_MP_VERSION_PATCHLEVEL);
	check(strcmp(buf, gmp_version) == 0, "gmp.h and libgmp.a are the same version");

	mpz_ui_pow_ui(a, 2, 256);
	mpz_sub_ui(a, a, 1);
	check(is(a, "115792089237316195423570985008687907853269984665640564039457584007913129639935"),
	    "2^256 - 1 in decimal");

	/* (10^80 + 7) / (2^127 - 1), and back */
	mpz_ui_pow_ui(a, 10, 80);
	mpz_add_ui(a, a, 7);
	mpz_ui_pow_ui(b, 2, 127);
	mpz_sub_ui(b, b, 1);
	mpz_tdiv_qr(c, d, a, b);
	check(is(c, "587747175411143753984368268611122838912787") &&
	    is(d, "41822077897125693429896113001559768858"),
	    "division: quotient and remainder");
	mpz_mul(e, c, b);
	mpz_add(e, e, d);
	check(mpz_cmp(e, a) == 0, "quotient * divisor + remainder gives the dividend");

	/* 3^(10^20 + 39) mod 2^521 - 1, then an even modulus */
	mpz_ui_pow_ui(b, 10, 20);
	mpz_add_ui(b, b, 39);
	mpz_ui_pow_ui(c, 2, 521);
	mpz_sub_ui(c, c, 1);
	mpz_set_ui(a, 3);
	mpz_powm(d, a, b, c);
	check(is(d, "1196116713073124325319378439353458481764369071212553721376300460155795256625373212731534972032127048940057055243626449475230072836569476840439793768857228259"),
	    "mpz_powm, odd modulus of 521 bits");
	mpz_ui_pow_ui(c, 10, 50);
	mpz_set_ui(a, 7);
	mpz_powm(d, a, b, c);
	check(is(d, "65304112497867216677112332709861140820205019889143"),
	    "mpz_powm, even modulus 10^50");

	/* gcd(F(300), F(200)) = F(gcd(300, 200)) = F(100) */
	mpz_fib_ui(a, 300);
	mpz_fib_ui(b, 200);
	mpz_gcd(c, a, b);
	check(is(c, "354224848179261915075"), "GCD of two Fibonacci numbers");

	mpz_set_str(a, "12345678901234567890", 10);
	mpz_ui_pow_ui(b, 2, 127);
	mpz_sub_ui(b, b, 1);
	n = mpz_invert(c, a, b);
	check(n != 0 && is(c, "95987530177320089548629399254220539361"),
	    "modular inverse");

	/* through a double and back: 2^70 + 2^20 fits its 53 bits */
	mpz_set_str(a, "1180591620717412352000", 10);
	mpz_set_d(b, mpz_get_d(a));
	check(mpz_cmp(a, b) == 0, "to a double and back");

	/* formatted output, which needs snprintf from the C library */
	mpf_init2(f, 200);
	mpf_sqrt_ui(f, 2);
	n = gmp_snprintf(buf, sizeof buf, "%.30Ff", f);
	check(n == 32 && strcmp(buf, "1.414213562373095048801688724210") == 0,
	    "gmp_snprintf of the square root of 2, 30 decimals");
	mpf_clear(f);

	mpz_clear(a); mpz_clear(b); mpz_clear(c); mpz_clear(d); mpz_clear(e);
	if (fflush(stdout) != 0 || ferror(stdout))
		return 1;
	return fails != 0;
}
