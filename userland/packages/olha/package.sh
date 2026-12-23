# package.sh -- olha Open LHA Archiver.
NAME=olha
PKG=olha
VERSION=0.4.4
SRCDIR=olha
PKGREV=1
SOURCE_EPOCH=1798029716   # the -1 build of record (2026-12-23 12:41:56 UTC), kept when only docs change

SUMMARY="Open LHA archive utility"
DESC="olha creates, lists, tests, updates, deletes and extracts LHA archives (.lha, .lzh): header levels 0 to 2, methods -lh0- to -lh7- and the LArc methods -lzs-, -lz5- and -lz4- for reading. Installs /opt/amix/bin/olha, also as lha, with olha(1) and lha(1)."

CATEGORY=archive
SET=extra

LICENSE=GPL-2.0-or-later

URL=https://codeberg.org/MastaTabs/olha/archive/bb13fd2c0659a5ec4ce18932ffbf8c27f387dc4d.tar.gz
SHA256=7f3404e03effa739062bd19ff7c1eb994b9a6d7456f8442fc708ab00d4f6cf42

STYLE=make
TOOLCHAIN=gcc14
PREFIX=/opt/amix

DEPENDS=""
BUILD_DEPENDS=""
COMPAT=""
