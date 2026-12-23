/*
 * fixdfdi.c -- __fixdfdi, double to long long, for the shared variant's
 * libraries.  GCC 14's libgcc.a is not position-independent: its __fixdfdi
 * reaches __fixunsdfdi by an absolute jsr, a text relocation in a shared
 * library that converts a double to a long long (libcrypto: crypto/params.c).
 * This is the same function, built position-independent, linked ahead of
 * libgcc.a; __fixunsdfdi is still libgcc's.  CDE carries the same copy
 * (cde/compat/lib).  It goes away when the toolchain's libgcc is built
 * position-independent.  The static variant links libgcc's.
 * MIT licence, see LICENSE in userland/packages.
 */
unsigned long long __fixunsdfdi(double);
long long __fixdfdi(double);

long long __fixdfdi(double a)
{
	/* no double-to-long-long conversion here: that would call this */
	if (a < 0)
		return -(long long)__fixunsdfdi(-a);
	return (long long)__fixunsdfdi(a);
}
