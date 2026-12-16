/*
 * asm.h -- the three macros of NetBSD's <machine/asm.h> that muldi3.S uses,
 * for an SVR4 ELF assembler.  build.sh puts it at crypto/amix/machine/asm.h.
 *
 * MIT licence, see LICENSE in userland/packages.
 */
#define RCSID(x)
#define ENTRY(n) .text; .even; .globl n; .type n,@function; n:
#define END(n) .size n, .-n
