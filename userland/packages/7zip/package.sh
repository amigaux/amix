# package.sh -- 7-Zip 26.06 command-line archiver; assignments only.
NAME=7zip
PKG=sevenzip
VERSION=26.06
PKGREV=1
SUMMARY="7-Zip 26.06 command-line file archiver"
DESC="7-Zip 26.06 command-line archiver and extractor for common archive formats, including RAR extraction. Installs /opt/amix/bin/7zz; add /opt/amix/bin to PATH."
CATEGORY=archive
SET=extra
# RAR extraction uses upstream unRAR-derived code; see DOC/unRarLicense.txt.
LICENSE="LGPL-2.1-or-later AND BSD-2-Clause AND BSD-3-Clause"
URL=https://github.com/ip7z/7zip/archive/refs/tags/26.06.tar.gz
SHA256=63bbf0ede83e4286ec8a2905ed732a12acc36dd4771984d870b054240ce761fa
STYLE=hooks
TOOLCHAIN=gcc14
PREFIX=/opt/amix
DEPENDS=""
BUILD_DEPENDS=""
