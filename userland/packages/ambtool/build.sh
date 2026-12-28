# build.sh -- AMIX package hooks for ambtool.
# package.sh sets STYLE=make, TOOLCHAIN=gcc14 and PREFIX=/opt/amix.
# The package source is local: userland/packages/ambtool/src/.

# GCC 14's declarations overlay supplies declarations missing from the stock
# AMIX headers. Keep it in make-only flags; configure does not run for STYLE=make.
MAKE_CFLAGS="-include $AMIX_GCC14_DECLS"

# ASM review required by build/pkg. The only assembly file in the package
# source tree is src/uae_call.S.
ASM_REVIEWED="src/uae_call.S: uae_calltrap6 saves/restores caller A2 and AMIX SP, switches to the supplied UAE Board guest stack, pushes six dispatcher arguments, calls the supplied entry, cleans those arguments, and returns the result in D0. Writes are limited to the caller frame and supplied guest stack; no privileged instructions, device I/O, direct MMIO, self-modification, or unbounded memory traversal. Required for the UAE Host Tools m68k calling convention."

stage() {
    mkdir -p "$DEST$PREFIX/bin" "$DEST$PREFIX/doc/$NAME"

    cp "$TREE/build/ambtool" "$DEST$PREFIX/bin/ambtool"
    cp "$HERE/README.md" "$DEST$PREFIX/doc/$NAME/README.md"

    . "$HERE/../tools/manpages.sh"
    amix_man "$HERE/man/ambtool.1" 1
    amix_man_whatis

    chmod 0755 "$DEST$PREFIX/bin/ambtool"
    chmod 0644 "$DEST$PREFIX/doc/$NAME/README.md"
}
