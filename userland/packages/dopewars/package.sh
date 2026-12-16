# package.sh -- dopewars 1.4.8

NAME=dopewars
PKG=dopewars
VERSION=1.4.8
PKGREV=1
SOURCE_EPOCH=1797420290   # the -1 build of record (0086028c), kept when only docs or build scripts change

SUMMARY="Drug Wars style strategy game"
DESC="A turn-based drug dealing strategy game with a curses interface. Supports single-player, antique and network play."

CATEGORY=games
SET=extra
LICENSE=GPL-2.0-or-later
URL=https://downloads.sourceforge.net/project/dopewars/dopewars/1.4.8/dopewars-1.4.8.tar.gz
SHA256=8c55367137acf0e1560dd7836829443801c2e352bb858e944d1fe065d7eff94a

STYLE=configure
TOOLCHAIN=gcc14
PREFIX=/opt/amix
DEPENDS=""
BUILD_DEPENDS="ncurses"
PATCH_STRIP=1
INSTALL_SCRIPTS="postinstall"   # makes the high-score file under /var
