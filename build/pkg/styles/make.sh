# styles/make.sh: a plain Makefile, no configure step. Sourced by pkgbuild.sh.
#
# MIT licence, see LICENSE at the top of the repository.
# CC, AR, RANLIB and CFLAGS are given on make's command line; the recipe's
# make_args adds to them (pkgbuild.sh has put its words in HOOK_ARGS). cwd:
# the source tree. With COMPAT the header overlay is in CFLAGS; the archive is
# make's to place, by a reference to the exported AMIX_COMPAT_LIB:
# make_args() { echo 'LDLIBS=$(AMIX_COMPAT_LIB)'; }

style_configure() { :; }

style_make() {
	# shellcheck disable=SC2086 # the hook's words
	make CC="$CC" AR="$AR" RANLIB="$RANLIB" \
		CFLAGS="$AMIX_CFLAGS $EXTRA_CFLAGS $MAKE_CFLAGS${AMIX_COMPAT_CPPFLAGS:+ $AMIX_COMPAT_CPPFLAGS}" $HOOK_ARGS
}
