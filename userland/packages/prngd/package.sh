# package.sh -- prngd 0.9.29; assignments only.
NAME=prngd
PKG=prngd
VERSION=0.9.29
PKGREV=6   # -6: the description, README and prngd(1) say that Amix 1.1 has /dev/random; the programs are unchanged
SOURCE_EPOCH=1796860800   # -6 (2026-12-10 00:00:00 UTC), kept when only docs change
SUMMARY="prngd 0.9.29 entropy daemon"
DESC="PRNGD 0.9.29, the pseudo-random number gathering daemon, kept only for old software that takes its randomness solely from an EGD socket. Amix 1.1 has /dev/random and /dev/urandom from the random kernel module, and nothing in 1.1 needs prngd. It serves /var/run/egd-pool, fed by sampling system commands. Always give it a socket argument. Not started by the package: see /opt/amix/etc/init.d/prngd. Installs /opt/amix/sbin/prngd and /opt/amix/bin/prngd-ctl."
APKG_DESC="prngd 0.9.29 entropy daemon, only for old software that needs an EGD socket: Amix 1.1 has /dev/random and /dev/urandom, and nothing in 1.1 needs prngd."
CATEGORY=system
SET=extra
LICENSE="LicenseRef-prngd AND BSD-4-Clause-UC AND BSD-3-Clause AND LicenseRef-sha1-freely"
URL=https://downloads.sourceforge.net/project/prngd/prngd/0.9.29/prngd-0.9.29.tar.gz
SHA256=e48669c3b78f82a3e2fee3e2ca3e749bba1679d691be587bf70d9a1225842e7c
STYLE=make
TOOLCHAIN=gcc14
PREFIX=/opt/amix
# the admin edits it: an upgrade keeps an edited one, the new default beside it as .new
CONFFILES="/opt/amix/etc/prngd/prngd.conf"
DEPENDS=""
BUILD_DEPENDS=""
