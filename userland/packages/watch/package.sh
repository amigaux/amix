
# watch package metadata

NAME=watch
PKG=watch
VERSION=0.4.0
PKGREV=1
LICENSE="MIT"

SUMMARY="Periodically execute a command"
DESC="A small command-line utility that periodically executes a command and displays its output."
CATEGORY="utility"
SET="extra"

URL=https://github.com/tj/watch/archive/refs/tags/0.4.0.tar.gz
SHA256=d37ead189a644661d219b566170122b80d44f235c0df6df71b2b250f3b412547
SOURCE_EPOCH=1797170827   # the -1 build of record (4dffa9a5), kept when only docs or build scripts change

STYLE=make
TOOLCHAIN=gcc14
PREFIX=/opt/amix

DEPENDS=""
BUILD_DEPENDS=""
COMPAT="nanosleep strtoll printf"

PATCH_STRIP=1

