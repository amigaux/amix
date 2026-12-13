/*
 * bzero.c -- bzero as a function, not the macro: for a package that defines
 * its own bzero or takes its address.
 *
 * <strings.h> makes bzero a macro for memset in every package with a COMPAT
 * line. A package that lists bzero gets this function, and the declaration in
 * place of the macro: it may take bzero's address, and configure finds bzero,
 * so a package's own replacement (OpenSSH's openbsd-compat) is not compiled.
 *
 * Defines: bzero
 * Origin: this repository
 * License: MIT
 */
#include <string.h>
#include <strings.h>

void
bzero(void *d, size_t n)
{
	memset(d, 0, n);
}
