# amix-base: the base system this project writes itself.
NAME=amix-base
PKG=amxbase
VERSION=1.0
PKGREV=61   # this line's own revision
SOURCE_EPOCH=1798256634   # -61's build of record (2026-12-26 03:43:54 UTC), kept when only docs change
SUMMARY="Amix base system: boot helpers, the network set-up, the base config files"
DESC="rc.subr and /etc/rc.conf, ifup/ifdown over /etc/inet/interfaces, dlpi-mac, the DHCP hook, the new inetinit, the device-node, mount (its guard against renumbered disks) and swap boot steps, the time sync (ntpsync), shutdown with its request to init seen through (initwait), the watcher that wakes a stalled run level change once (initwatch), the correction of the stock init that it makes at installation (initfix), the display set-up (xstart, with card probes), the file size limit of a login for what init starts (initlimit), man, /etc/amigaux-release (the release this system is), the stock /etc base files as conffiles, and /etc/group with the audio group and the sound device's node /dev/audio"
CATEGORY=system
SET=base
LICENSE=MIT
STYLE=hooks
TOOLCHAIN=gcc14
ESSENTIAL=yes
INSTALL_SCRIPTS="postinstall preremove"   # the cards record, a kept inittab, the init correction; its undoing
SYSTEM_PATHS="/usr/amix/bin /usr/lib/amix /usr/lib/inet /usr/sbin/ifup /usr/sbin/ifdown /usr/sbin/dlpi-mac /usr/sbin/ntpsync /usr/sbin/initwait /usr/sbin/initwatch /usr/sbin/initfix /usr/sbin/shutdown /sbin/shutdown /sbin/initlimit /dev/audio"
# /etc/profile, /etc/inittab and /etc/default/login are built in stage from
# the stock files: profile plus etc/profile.add, inittab plus the dlm line
# and with /sbin/initlimit before the commands that start lasting processes
# (etc/mkinittab.sh), login with ULIMIT=4194303 (etc/mklogin.sh); /etc/group
# likewise, with audio::20: added (etc/mkgroup.sh). /dev/audio is in its
# driver's class, audio, which pkgadd lays after the conffile class: on a
# fresh system the group comes from this package's own /etc/group.
# /usr/sbin/shutdown (and its stock link /sbin/shutdown) is the stock script
# with its last line made the initwait request (rc/mkshutdown.sh): not a
# conffile, so an update replaces it
STOCK_ETC="/etc/TIMEZONE /etc/nodename /etc/inet/hosts /etc/inet/strcf"
# the patched shutdown keeps the stock options, which the stock page
# describes; man(1) shows initwait(1M), which says what changed and where
# the stock page is
MAN_REPLACES="/usr/sbin/shutdown 1m initwait /sbin/shutdown 1m initwait"
CONFFILES="/etc/inittab /etc/TIMEZONE /etc/nodename /etc/inet/hosts /etc/default/login /etc/profile /etc/inet/strcf /etc/inet/network-config /etc/inet/rc.inet /etc/group"
