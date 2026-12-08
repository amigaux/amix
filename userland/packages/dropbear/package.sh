# package.sh -- Dropbear SSH 2026.94; assignments only.
NAME=dropbear
PKG=dropbear
VERSION=2026.94
PKGREV=11   # -11: dbclient's stdin may be /dev/null
SOURCE_EPOCH=1796741855   # the -11 build of record (65f367f9), kept when only docs or build scripts change
SUMMARY="Dropbear SSH 2026.94"
DESC="Dropbear 2026.94, a small SSH server and client: dropbear, dbclient, dropbearkey and scp in one binary, with curve25519 and ML-KEM key exchange, ed25519 and RSA keys, chacha20-poly1305 and aes128-ctr. Needs /dev/urandom (the random module)."
CATEGORY=network
SET=base
LICENSE=MIT
# fallback: our archive copy, https://github.com/amigaux/amix-distfiles/releases/download/dropbear-2026.94/dropbear-2026.94.tar.bz2
URL=https://matt.ucc.asn.au/dropbear/releases/dropbear-2026.94.tar.bz2
SHA256=e098034a843699200c8c977a991fff73159735bf795d5f72ef672c41a6b1ae81
STYLE=configure
TOOLCHAIN=gcc14
PREFIX=/opt/amix
DEPENDS="amix-base"
INSTALL_SCRIPTS="postinstall"   # an upgrade restarts a running server
BUILD_DEPENDS=""
