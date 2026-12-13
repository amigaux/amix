# package.sh -- thttpd 2.29; assignments only.
NAME=thttpd
PKG=thttpd
VERSION=2.29
PKGREV=1
SOURCE_EPOCH=1797185809   # the -1 build of record (6cc24645), kept when only docs or build scripts change

SUMMARY="thttpd lightweight HTTP server"
DESC="thttpd 2.29, a small, portable, fast HTTP server, with an init script (off until /etc/rc.conf says thttpd=yes), a default page installed only when /var/www does not exist, and an example statistics CGI in /opt/amix/share/examples/thttpd."
CATEGORY=network
SET=extra
# thttpd itself; MIT: the example stats.cgi and the package's own files
LICENSE="BSD-2-Clause AND MIT"

URL=https://acme.com/software/thttpd/thttpd-2.29.tar.gz
SHA256=99c09f47da326b1e7b5295c45549d2b65534dce27c44812cf7eef1441681a397

STYLE=configure
TOOLCHAIN=gcc14
PREFIX=/opt/amix
INSTALL_SCRIPTS="postinstall preremove"

DEPENDS=""
BUILD_DEPENDS=""
COMPAT="printf"

PATCH_STRIP=1
