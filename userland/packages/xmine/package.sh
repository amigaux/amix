# package.sh -- xmine 1.0.3-Xaw, the X11 Minesweeper game.
NAME=xmine
PKG=xmine
VERSION=1.0.3
PKGREV=1
SHARED_PKGREV=1.s

SUMMARY="xmine 1.0.3-Xaw - X11 Minesweeper game. This product includes software developed by Paul Falstad and Joerg Wunsch."
SHARED_SUMMARY="xmine 1.0.3-Xaw - X11 Minesweeper game (shared X11). This product includes software developed by Paul Falstad and Joerg Wunsch."

DESC="xmine is an X11 Minesweeper game using the Athena Widget Set (Xaw) and a bundled Canvas widget. Installs the game, app-defaults, manual page, upstream source archive, relinkable object files and licence notices under /opt/amix/X11R6. This product includes software developed by Paul Falstad and Joerg Wunsch."

SHARED_DESC="xmine is an X11 Minesweeper game using the Athena Widget Set (Xaw) and a bundled Canvas widget, linked against X11R6.3 shared client libraries. Installs the game, app-defaults, manual page, upstream source archive, relinkable object files and licence notices under /opt/amix/X11R6. This product includes software developed by Paul Falstad and Joerg Wunsch."

CATEGORY=x11
SET=extra

# The application carries Joerg Wunsch's four-clause BSD terms.
# The bundled Canvas widget is LGPL-2.0-or-later.
LICENSE="BSD-4-Clause AND LGPL-2.0-or-later"

URL=http://distcache.freebsd.org/local-distfiles/joerg/xmine-1.0.3-Xaw.tar.gz
SHA256=6b2d3db4875d6b350f5d03e7d5d0379fc38e5f7ab6898152d0d7fc77b1b01f1f
SRCDIR=xmine-1.0.3-Xaw

STYLE=hooks
TOOLCHAIN=gcc14
PREFIX=/opt/amix/X11R6

CONFFILES="/opt/amix/X11R6/lib/X11/app-defaults/Xmine"

DEPENDS="x11r6.3"
BUILD_DEPENDS="x11r6.3"

SHARED_DEPENDS="x11r6.3>=6.3-15.s amixrt>=1.0-5"
SHARED_BUILD_DEPENDS="x11r6.3"
