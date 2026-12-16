# package.sh -- Mozilla CA root certificate bundle.

NAME=ca-cert
PKG=ca-cert
VERSION=2026.11.20
PKGREV=1
SOURCE_EPOCH=1797425046   # the -1 build of record (135c3336), kept when only docs or build scripts change

SUMMARY="Mozilla CA root certificate bundle"
DESC="Mozilla's curated collection of root certificates for TLS verification."

CATEGORY=network
SET=extra

LICENSE=MPL-2.0

URL=https://files.pythonhosted.org/packages/51/33/4cd27639502f010084bcef7a2036391dd637439901341ce1a530f36f6e51/certifi-2026.11.20.tar.gz
SHA256=af1cb240a8133f105aa52684a3a3258339d7f2fd0bd4e2812698ff5cf5588c4e

STYLE=hooks
TOOLCHAIN=none
PREFIX=/opt/amix

DEPENDS=""
BUILD_DEPENDS=""

SRCDIR=certifi-2026.11.20
