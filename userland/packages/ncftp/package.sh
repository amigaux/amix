# package.sh -- NcFTP 3.2.7

NAME=ncftp
PKG=ncftp
VERSION=3.2.7
PKGREV=1
SOURCE_EPOCH=1797421438   # the -1 build of record (ee9d2760), kept when only docs or build scripts change

SUMMARY="NcFTP File Transfer Client"
DESC="NcFTP is a full-featured command-line FTP client with support for directory browsing, file transfers, bookmarks, and batch operations."

CATEGORY=network
SET=extra
LICENSE=ClArtistic

URL=https://www.ncftp.com/public_ftp/ncftp/older_versions/ncftp-3.2.7-src.tar.gz
SHA256=dbde0d3b4d28ba3a445621e10deaee57a6ba3ced277cc9dbce4052bcddf6cb2a

STYLE=configure
TOOLCHAIN=gcc14
PREFIX=/opt/amix

DEPENDS=""
BUILD_DEPENDS="ncurses"
COMPAT="printf mkstemp"

PATCH_STRIP=1
