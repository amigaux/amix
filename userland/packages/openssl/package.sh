# package.sh -- OpenSSL 3.5.10, the TLS and cryptography toolkit; assignments only.

NAME=openssl
PKG=openssl
VERSION=3.5.10
PKGREV=2
SOURCE_EPOCH=1797469365   # the -2 build of record (39850431), kept when only docs or build scripts change

SUMMARY="OpenSSL 3.5.10 TLS and cryptography toolkit"
DESC="OpenSSL 3.5.10 (LTS): the openssl command, static libcrypto.a and libssl.a, headers and /opt/amix/ssl/openssl.cnf, with m68k assembly for AES, the 64-bit multiply, bignum arithmetic and Poly1305. Needs /dev/urandom (the random module)."

CATEGORY=library
SET=extra

LICENSE="Apache-2.0 AND BSD-2-Clause"

# fallback: our archive copy, https://github.com/amigaux/amix-distfiles/releases/download/openssl-3.5.10/openssl-3.5.10.tar.gz
URL=https://github.com/openssl/openssl/releases/download/openssl-3.5.10/openssl-3.5.10.tar.gz
SHA256=809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03

STYLE=hooks
TOOLCHAIN=gcc14
PREFIX=/opt/amix

DEPENDS=""
BUILD_DEPENDS=""

CONFFILES="/opt/amix/ssl/openssl.cnf"

COMPAT="printf strtoimax strtoumax nanosleep"
