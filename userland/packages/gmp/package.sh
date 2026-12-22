# package.sh -- GNU MP 6.3.0; assignments only.

NAME=gmp
PKG=gmp
VERSION=6.3.0
PKGREV=1
SOURCE_EPOCH=1797871662   # the -1 build of record (42414d04), kept when only docs or build scripts change

SUMMARY="GNU MP arbitrary-precision arithmetic library"
DESC="GNU MP static multiprecision arithmetic library and development header for AMIX, with /opt/amix/bin/gmp-test, a check of the installed library."

CATEGORY=library
SET=extra

LICENSE="LGPL-3.0-or-later OR GPL-2.0-or-later"
LICENSE_TEXT="/opt/amix/doc/gmp/COPYING.LGPLv3 /opt/amix/doc/gmp/COPYINGv3 /opt/amix/doc/gmp/COPYINGv2"

URL=https://gmplib.org/download/gmp/gmp-6.3.0.tar.xz
SHA256=a3c2b80201b89e68616f4ad30bc66aee4927c3ce50e33929ca819d5c43538898

STYLE=configure
TOOLCHAIN=gcc14
PREFIX=/opt/amix

DEPENDS=""
BUILD_DEPENDS=""
