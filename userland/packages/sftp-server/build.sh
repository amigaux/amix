# build.sh -- sftp-server hooks for build/pkg/pkgbuild.sh.
# Hooks only; the reasons are in README.md.

# the declarations the stock headers lack (socket calls, syslog, readv);
# a section per function, so the link (-Wl,--gc-sections, pre_configure)
# keeps only what sftp-server reaches: misc.o's time and bandwidth helpers,
# and with them every FPU instruction, go
MAKE_CFLAGS="-include $AMIX_GCC14_DECLS -ffunction-sections -fdata-sections"

# every 64-bit conversion is formatted by libamixc99's snprintf and
# vsnprintf, which the binary defines: the log lines in log.c's do_log
# (vsnprintf), ls_file and fmt_scaled (snprintf); libc's fprintf prints
# the usage and %s/%d/%lu lines only, and syslog gets the text as %.500s
AMIX_LL_PRINTF_REVIEWED="64-bit values formatted by libamixc99 snprintf/vsnprintf (log.c do_log, sftp-common.c ls_file, fmt_scaled.c); libc fprintf and syslog get no ll conversion"

# the libssh objects sftp-server links, and no others: the rest of libssh
# (key exchange, ciphers, channels) is the client's and the server's
SFTP_LIBSSH="addr.o addrmatch.o atomicio.o fatal.o log.o match.o misc.o
	platform-misc.o platform-pledge.o platform-tracing.o sftp-realpath.o
	sshbuf.o sshbuf-getput-basic.o sshbuf-misc.o ssherr.o xmalloc.o"

# openbsd-compat's members it links (the rest are the other programs'); its
# asprintf, inet_aton and strtoll are COMPAT's, and getopt_long stays
# upstream's (BSDgetopt, with the optreset sftp-server does not use)
SFTP_OPENBSD="base64.o explicit_bzero.o fmt_scaled.o freezero.o getopt_long.o
	memmem.o pwcache.o reallocarray.o recallocarray.o strlcat.o strlcpy.o
	strmode.o strptime.o strsep.o strtonum.o timingsafe_bcmp.o vis.o"
SFTP_COMPAT="bsd-closefrom.o bsd-malloc.o bsd-misc.o bsd-poll.o bsd-pselect.o
	bsd-setres_id.o bsd-timegm.o fake-rfc2553.o"

configure_args() {
	echo --without-openssl --without-zlib --without-pam --without-selinux \
	     --without-kerberos5 --without-libedit --without-security-key-builtin \
	     --without-hardening \
	     --disable-lastlog --disable-utmp --disable-utmpx --disable-wtmp \
	     --disable-wtmpx --disable-pututline --disable-pututxline \
	     --libexecdir=/opt/amix/libexec
}

pre_configure() {
	# make sees readv and writev declared (AMIX_GCC14_DECLS, const iovec);
	# configure does not, and openbsd-compat.h would declare them again
	# without the const
	export ac_cv_have_decl_readv=yes ac_cv_have_decl_writev=yes
	export LDFLAGS="-Wl,--gc-sections"
}

post_configure() {
	# only the objects above go into libssh.a and libopenbsd-compat.a: set before the first rule
	# that names them (make expands a rule's prerequisites as it reads it)
	awk -v objs="$(echo $SFTP_LIBSSH)" '
		/^\$\(LIBSSH_OBJS\): / && !done { print "override LIBSSH_OBJS = " objs; done = 1 }
		{ print }
		END { if (!done) exit 1 }' Makefile > Makefile.amix && mv Makefile.amix Makefile || {
		echo "[FAIL] Makefile: no \$(LIBSSH_OBJS) rule to set the objects before" >&2; exit 1; }
	awk -v o="$(echo $SFTP_OPENBSD)" -v c="$(echo $SFTP_COMPAT)" '
		/^\$\(COMPAT\): / && !done {
			print "override OPENBSD = " o; print "override COMPAT = " c
			print "override PORTS ="; done = 1 }
		{ print }
		END { if (!done) exit 1 }' openbsd-compat/Makefile > openbsd-compat/Makefile.amix &&
		mv openbsd-compat/Makefile.amix openbsd-compat/Makefile || {
		echo "[FAIL] openbsd-compat/Makefile: no \$(COMPAT) rule to set the objects before" >&2; exit 1; }
	# openbsd-compat compiles with configure's CFLAGS_NOPIE and -fPIC, not
	# with make's CFLAGS (which carry the declarations and the gates' flags):
	# it takes make's, as the top directory does
	for m in Makefile openbsd-compat/Makefile; do
		sed -e 's/^CFLAGS_NOPIE=.*/CFLAGS_NOPIE=$(CFLAGS)/' -e 's/^PICFLAG=.*/PICFLAG=/' \
		    "$m" > "$m.amix" && mv "$m.amix" "$m"
	done
	grep '^CFLAGS_NOPIE=\$(CFLAGS)$' openbsd-compat/Makefile >/dev/null || {
		echo "[FAIL] openbsd-compat/Makefile: CFLAGS_NOPIE not replaced" >&2; exit 1; }
	# -lresolv is for ssh's DNS host keys (getrrsetbyname), and its
	# strcasecmp clashes with libc's. The socket calls are misc.c's
	# (unix_listener, timeout_connect), which sftp-server never reaches but
	# links: -lsocket, which configure does not add
	sed -e '/^LIBS=/s/-lresolv //' -e '/^LIBS=/s/$/ -lsocket -lnsl/' Makefile > Makefile.amix && mv Makefile.amix Makefile
	grep '^LIBS=.*-lresolv' Makefile >/dev/null && {
		echo "[FAIL] Makefile: LIBS still names -lresolv" >&2; exit 1; }
	grep '^LIBS=.*-lsocket' Makefile >/dev/null || {
		echo "[FAIL] Makefile: LIBS names no -lsocket" >&2; exit 1; }
	grep '^LIBS=' Makefile | sed 's/^/  /'
}

make_args() { echo sftp-server; }

post_build() {
	# the program runs on a 68030 without an FPU: nothing of the FPU kept
	n=$($OBJDUMP -d sftp-server | grep -c '	f[a-z]*\(\.[bwlsdxp]\)\{0,1\}[ 	]' || :)
	[ "$n" = 0 ] || {
		echo "[FAIL] sftp-server carries $n FPU instruction(s); --gc-sections did not drop them" >&2
		exit 1; }
	echo "  FPU ok    sftp-server: no FPU instruction"
}

stage() {
	b=$DEST$PREFIX
	mkdir -p "$b/libexec" "$b/doc/sftp-server"
	cp sftp-server "$b/libexec/sftp-server"
	chmod 0755 "$b/libexec/sftp-server"
	cp LICENCE "$b/doc/sftp-server/LICENCE"
	chmod 0644 "$b/doc/sftp-server/LICENCE"
	# man pages: /opt/amix/man/<sect>/<name> and whatis.d (docs/man-pages.md)
	. "$HERE/../tools/manpages.sh"
	amix_man "$HERE/man/sftp-server.8" 8
	amix_man_whatis
}
