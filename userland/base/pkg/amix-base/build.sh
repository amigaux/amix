# amix-base build hooks. The source tree is a copy of userland/base.

# dlpi-mac, initwatch and initfix, with the recipe's compiler (GCC 14): the boot
# path links only the stock libc.so.1, nothing from /opt/amix
# (compile and link apart: the harness's gates read the compile line)
build() {
	for _b in net/dlpi-mac/dlpi-mac rc/initwatch rc/initfix; do
		_n=`basename $_b`
		echo "$CC $AMIX_CFLAGS -c -o $_n.o $_b.c" >> "$BUILD/make.log"
		$CC $AMIX_CFLAGS -c -o $_n.o $_b.c >> "$BUILD/make.log" 2>&1 || return 1
		echo "$CC $AMIX_CFLAGS -o $_n $_n.o" >> "$BUILD/make.log"
		$CC $AMIX_CFLAGS -o $_n $_n.o >> "$BUILD/make.log" 2>&1 || return 1
	done
}

# put <mode> <source> <payload path>
put() {
	mkdir -p "$DEST`dirname "$3"`"
	cp "$2" "$DEST$3"
	chmod "$1" "$DEST$3"
}

stage() {
	put 0755 dlpi-mac /usr/sbin/dlpi-mac
	put 0755 net/ifup /usr/sbin/ifup
	put 0755 net/ifdown /usr/sbin/ifdown
	put 0444 rc/rc.subr /usr/lib/amix/rc.subr
	put 0444 net/ifup.subr /usr/lib/inet/ifup.subr
	put 0555 net/dhcpc-hook /usr/lib/inet/dhcpc-hook
	put 0555 man/man.sh /usr/amix/bin/man
	# the one script and its hard links, recorded as stock core records them
	# (the file is S69inet, the rest link to it): another shape is an
	# "object type change" stock pkgadd ignores, leaving the old file
	put 0444 net/inetinit /etc/rc2.d/S69inet
	for l in init.d/inetinit rc0.d/K69inet rc1.d/K69inet; do
		mkdir -p "$DEST/etc/`dirname $l`"
		ln "$DEST/etc/rc2.d/S69inet" "$DEST/etc/$l"
	done
	put 0444 rc/devnodes /etc/init.d/devnodes
	mkdir -p "$DEST/etc/rc2.d"
	ln "$DEST/etc/init.d/devnodes" "$DEST/etc/rc2.d/S20devnodes"
	# the time sync: the boot step after cron's S75, the tool it runs
	put 0444 net/ntp /etc/init.d/ntp
	ln "$DEST/etc/init.d/ntp" "$DEST/etc/rc2.d/S77ntp"
	put 0555 net/ntpsync /usr/sbin/ntpsync
	# shutdown: the stock script, its request to init seen through
	# (initwait); /sbin/shutdown is its stock hard link
	put 0555 rc/initwait /usr/sbin/initwait
	# the watcher of run level changes, from inittab (initwatch(1M))
	put 0755 initwatch /usr/sbin/initwatch
	# the correction of the stock init, applied by postinstall (initfix(1M))
	put 0755 initfix /usr/sbin/initfix
	sh rc/mkshutdown.sh "$AMIX_SYSTEM" "$REPO/system/MANIFEST.sha256" "$DEST/usr/sbin/shutdown"
	chmod 0755 "$DEST/usr/sbin/shutdown"
	mkdir -p "$DEST/sbin"
	ln "$DEST/usr/sbin/shutdown" "$DEST/sbin/shutdown"
	# what init starts gets a login's file size limit (the inittab entries)
	put 0555 rc/initlimit /sbin/initlimit
	# the mount step in the stock MOUNTFSYS's place and shape (S01MOUNTFSYS
	# the file, init.d/MOUNTFSYS and rc1.d/S01MOUNTFSYS linked to it), and
	# the directory of its record
	put 0744 rc/mountfsys /etc/rc2.d/S01MOUNTFSYS
	for l in init.d/MOUNTFSYS rc1.d/S01MOUNTFSYS; do
		mkdir -p "$DEST/etc/`dirname $l`"
		ln "$DEST/etc/rc2.d/S01MOUNTFSYS" "$DEST/etc/$l"
	done
	mkdir -p "$DEST/etc/amix"
	# the swap step in the stock swap script's place and shape (S90swap the
	# file, init.d/swap and K05swap linked to it)
	put 0444 rc/swap /etc/rc2.d/S90swap
	for l in init.d/swap rc0.d/K05swap; do
		mkdir -p "$DEST/etc/`dirname $l`"
		ln "$DEST/etc/rc2.d/S90swap" "$DEST/etc/$l"
	done
	# the stock services that are off unless rc.conf turns them on: each
	# stock script behind the gate (rc/mkgated.sh), in the shape stock core
	# records it (the file first, its S and K links to it)
	for g in rpc:rc2.d/S75rpc:0744:init.d/rpc,rc0.d/K50rpc,rc1.d/K50rpc \
	    smtpd:rc3.d/S88smtpd:0444:init.d/smtpd,rc2.d/S88smtpd \
	    lp:rc2.d/S80lp:0444:init.d/lp,rc0.d/K20lp \
	    news:rc2.d/S91news:0444:init.d/news; do
		set -- `echo "$g" | tr ':' ' '`
		mkdir -p "$DEST/etc/`dirname $2`"
		sh rc/mkgated.sh "$AMIX_SYSTEM" "$REPO/system/MANIFEST.sha256" $1 "$DEST/etc/$2" || return 1
		chmod $3 "$DEST/etc/$2"
		for l in `echo $4 | tr ',' ' '`; do
			mkdir -p "$DEST/etc/`dirname $l`"
			ln "$DEST/etc/$2" "$DEST/etc/$l"
		done
	done
	# the display set-up: /etc/display is the admin's, not here
	put 0444 display/display /etc/init.d/display
	ln "$DEST/etc/init.d/display" "$DEST/etc/rc2.d/S95display"
	put 0444 display/display.d/native /etc/display.d/native
	put 0555 display/xstart /usr/amix/bin/xstart
	put 0444 display/display.subr /usr/lib/amix/display.subr
	put 0555 display/xsession /usr/lib/amix/xsession
	# the release this system is, from media/VERSION: the one place a
	# release's version is written (the media take their names from it);
	# not a conffile, so each release's base package replaces it
	_rv=`sed -n 1p "$REPO/media/VERSION" 2>/dev/null`
	echo "$_rv" | grep -Eq '^[0-9]+(\.[0-9]+)+$' || {
		echo "media/VERSION: no release version (\"$_rv\")" >&2
		return 1
	}
	mkdir -p "$DEST/etc"
	echo "amigaux $_rv" > "$DEST/etc/amigaux-release"
	chmod 0444 "$DEST/etc/amigaux-release"
	put 0444 net/network-config /etc/inet/network-config
	put 0444 net/rc.inet /etc/inet/rc.inet
	put 0444 net/link.d/aen /etc/inet/link.d/aen
	put 0444 etc/profile.d/amix-base.sh /etc/profile.d/amix-base.sh
	# the stock /etc/profile (amix-system, sha256-checked) plus our lines
	mkdir -p "$DEST/etc"
	sh etc/mkprofile.sh "$AMIX_SYSTEM" "$REPO/system/MANIFEST.sha256" "$DEST/etc/profile"
	chmod 0644 "$DEST/etc/profile"
	# the stock /etc/inittab with the dlm line first among sysinit (C3-5 5)
	# and the entries that start lasting processes run through initlimit
	sh etc/mkinittab.sh "$AMIX_SYSTEM" "$REPO/system/MANIFEST.sha256" "$DEST/etc/inittab"
	chmod 0664 "$DEST/etc/inittab"
	# the stock /etc/default/login with a login's file limit at ufs's ceiling
	mkdir -p "$DEST/etc/default"
	sh etc/mklogin.sh "$AMIX_SYSTEM" "$REPO/system/MANIFEST.sha256" "$DEST/etc/default/login"
	chmod 0444 "$DEST/etc/default/login"
	# the stock /etc/group with the audio group added
	sh etc/mkgroup.sh "$AMIX_SYSTEM" "$REPO/system/MANIFEST.sha256" "$DEST/etc/group"
	chmod 0644 "$DEST/etc/group"
	put 0644 man/man.1 /opt/amix/man/1/man
	put 0644 rc/rc.subr.1m /opt/amix/man/1m/rc.subr
	put 0644 rc/devnodes.1m /opt/amix/man/1m/devnodes
	put 0644 rc/bootswap.1m /opt/amix/man/1m/bootswap
	put 0644 rc/mountfsys.1m /opt/amix/man/1m/mountfsys
	put 0644 net/dlpi-mac/dlpi-mac.1m /opt/amix/man/1m/dlpi-mac
	put 0644 net/ifup.1m /opt/amix/man/1m/ifup
	put 0644 net/ifdown.1m /opt/amix/man/1m/ifdown
	put 0644 net/ntpsync.1m /opt/amix/man/1m/ntpsync
	put 0644 rc/initwait.1m /opt/amix/man/1m/initwait
	put 0644 rc/initwatch.1m /opt/amix/man/1m/initwatch
	put 0644 rc/initfix.1m /opt/amix/man/1m/initfix
	put 0644 rc/initlimit.1m /opt/amix/man/1m/initlimit
	put 0644 rc/rc.conf.4 /opt/amix/man/4/rc.conf
	put 0644 net/interfaces.4 /opt/amix/man/4/interfaces
	put 0644 net/link.d.4 /opt/amix/man/4/link.d
	put 0644 net/network-config.4 /opt/amix/man/4/network-config
	put 0644 net/rc.inet.4 /opt/amix/man/4/rc.inet
	put 0644 etc/profile.4 /opt/amix/man/4/profile
	put 0644 etc/profile.d.4 /opt/amix/man/4/profile.d
	put 0644 etc/nodename.4 /opt/amix/man/4/nodename
	put 0644 etc/inittab.4 /opt/amix/man/4/inittab
	put 0644 etc/default.4 /opt/amix/man/4/default
	put 0644 etc/group.4 /opt/amix/man/4/group
	put 0644 etc/amigaux-release.4 /opt/amix/man/4/amigaux-release
	put 0644 display/display.4 /opt/amix/man/4/display
	put 0644 display/display.d.4 /opt/amix/man/4/display.d
	put 0644 display/xstart.1 /opt/amix/man/1/xstart
	put 0644 man/amxbase.whatis /opt/amix/man/whatis.d/amxbase
	# where a package that replaces a stock binary names it (man.sh): this
	# one's lines, from MAN_REPLACES
	mkdir -p "$DEST/opt/amix/man/replaces.d"
	{
		echo "# binary section page: the page man(1) shows for the binary"
		set -- $MAN_REPLACES
		while [ $# -ge 3 ]; do
			[ -f "$DEST/opt/amix/man/$2/$3" ] || { echo "MAN_REPLACES $1: no page $2/$3 staged" >&2; return 1; }
			echo "$1 $2 $3"
			shift 3
		done
	} > "$DEST/opt/amix/man/replaces.d/$PKG" || return 1
	chmod 0644 "$DEST/opt/amix/man/replaces.d/$PKG"
	put 0644 LICENSE /opt/amix/doc/amix-base/LICENSE
	for s in 1 1m 3 4 5 8; do
		mkdir -p "$DEST/var/opt/amix/catman/$s"
	done
	mkdir -p "$DEST/var/adm/rclog" "$DEST/var/inet"
}
