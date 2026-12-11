# package.sh -- ncdu 1.19

NAME=ncdu
PKG=ncdu
VERSION=1.19
PKGREV=1
SOURCE_EPOCH=1694494860

SUMMARY="NCurses Disk Usage"
DESC="ncdu is an interactive disk usage analyzer with a text-mode interface. It scans directory trees and presents disk usage in a navigable, sortable interface."

CATEGORY=utility
SET=extra
LICENSE=MIT

URL=https://dev.yorhel.nl/download/ncdu-1.19.tar.gz
SHA256=30363019180cde0752c7fb006c12e154920412f4e1b5dc3090654698496bb17d

STYLE=configure
TOOLCHAIN=gcc14
PREFIX=/opt/amix

DEPENDS="ncurses"
BUILD_DEPENDS="ncurses"

PATCH_STRIP=1
