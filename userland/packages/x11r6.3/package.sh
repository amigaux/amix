# package.sh -- X11R6.3; assignments only.
NAME=x11r6.3
PKG=x11r63
VERSION=6.3
PKGREV=17  # -17: the server no longer hangs after a reset that meets a new local client (patch 36); -16 was not released; -15: gcc14-cross-amix 276ef49 (every program exports environ, so the bytes move; the code is 6.3-14's), and the shared variant 6.3-15.s; -14: xrdb writes its definitions for the stock cpp (PatheticCpp); x11perf, x11perfcomp, oclock; -13: gcc14-cross-amix 9d13dcd (release-1.1): fold-mem-offsets off; -12: gcc14-cross-amix c806d49 (release-1.1): library names first in .dynstr; -11: xinit catches SIGTERM (patch 34); -10: the VA2000 card driver (xrtg-amix at its pin, FORKDIRS) under the RTG layer; the X configuration files are conffiles
SOURCE_EPOCH=1796976000   # 2026-12-11 08:00:00 UTC
SUMMARY="X11R6.3 - the X Window System, with the Xrtg server"
# the shared variant (VARIANT=shared, prototype.shared), the default: the same
# package with the client libraries shared; the static one (VARIANT=static,
# prototype) stays buildable, its bytes unchanged
SHARED_PKGREV=17.s
SHARED_SUMMARY="X11R6.3 with shared libraries - the X Window System, with the Xrtg server"
SHARED_DESC="X11R6.3 under /opt/amix/X11R6 (/usr/X11R6 links to it): the Xrtg server for RTG cards, the ZZ9000, the Z3660 RTG and the VA2000 (isoriano's Amiga DDX, Antti Sokero's VA2000 driver; also installed as Xzz9000 and X), the Xlib/Xt/Xaw/Xmu/Xext/SM/ICE libraries (shared, with libXtInherit.a for programs linked against them) and headers, xinit, xdm, twm, xterm and the standard clients, fonts, rgb, XKB data. MIT-SHM is not built (the server runs as root and could not check a client's right to a segment). X needs an FPU or the kernel's FP emulation (68LC040/68LC060: emulated and slow; on a 68LC060 the server starts in about 25 s; the 68LC040 is untested): a 68030 with a 68881/68882, or a full 68040 or 68060, runs it at full speed. Coexists with the stock X11R4/R5 in /usr/X."
DESC="X11R6.3 under /opt/amix/X11R6 (/usr/X11R6 links to it): the Xrtg server for RTG cards, the ZZ9000, the Z3660 RTG and the VA2000 (isoriano's Amiga DDX, Antti Sokero's VA2000 driver; also installed as Xzz9000 and X), the Xlib/Xt/Xaw/Xmu/Xext/SM/ICE libraries (static) and headers, xinit, xdm, twm, xterm and the standard clients, fonts, rgb, XKB data. MIT-SHM is not built (the server runs as root and could not check a client's right to a segment). X needs an FPU or the kernel's FP emulation (68LC040/68LC060: emulated and slow; on a 68LC060 the server starts in about 25 s; the 68LC040 is untested): a 68030 with a 68881/68882, or a full 68040 or 68060, runs it at full speed. Coexists with the stock X11R4/R5 in /usr/X."
CATEGORY=x11
SET=extra
LICENSE="X11 AND MIT"
# fallback: our archive copy, https://github.com/amigaux/amix-distfiles/releases/download/x11r6.3-6.3/xc-1.tar.gz
URL=https://www.x.org/archive/X11R6.3/tars/xc-1.tar.gz
SHA256=a1324ca19ea7a46abacb5a1a72e14e944140e73449dc524403829a694ba370b8
SRCDIR=xc
# the VA2000 card directory, from the xrtg-amix fork at the pin (patch 32 builds it)
FORKDIRS="userland/packages/x11r6.3/xrtg-amix.pin x11r6.3/hw/amix/rtg/va2000 programs/Xserver/hw/amix/rtg/va2000"
# the configuration an admin edits: an upgrade keeps an edited one and puts the new default
# beside it as .new (README, Configuration files).  Their defaults are byte-identical to 6.3-8's,
# but for Clock-color (oclock's, new in 6.3-14).
CONFFILES="/etc/profile.d/x11r63.sh \
    /opt/amix/X11R6/lib/X11/xdm/Xaccess \
    /opt/amix/X11R6/lib/X11/xdm/Xresources \
    /opt/amix/X11R6/lib/X11/xdm/Xservers \
    /opt/amix/X11R6/lib/X11/xdm/Xsession \
    /opt/amix/X11R6/lib/X11/xdm/Xsetup_0 \
    /opt/amix/X11R6/lib/X11/xdm/xdm-config \
    /opt/amix/X11R6/lib/X11/xdm/GiveConsole \
    /opt/amix/X11R6/lib/X11/xdm/TakeConsole \
    /opt/amix/X11R6/lib/X11/xinit/xinitrc \
    /opt/amix/X11R6/lib/X11/twm/system.twmrc \
    /opt/amix/X11R6/lib/X11/app-defaults/Chooser \
    /opt/amix/X11R6/lib/X11/app-defaults/Clock-color \
    /opt/amix/X11R6/lib/X11/app-defaults/XClock \
    /opt/amix/X11R6/lib/X11/app-defaults/XTerm \
    /opt/amix/X11R6/lib/X11/fonts/misc/fonts.alias \
    /opt/amix/X11R6/lib/X11/fonts/75dpi/fonts.alias \
    /opt/amix/X11R6/lib/X11/fonts/100dpi/fonts.alias \
    /opt/amix/X11R6/lib/X11/rstart/config \
    /opt/amix/X11R6/lib/X11/rstart/contexts/default \
    /opt/amix/X11R6/lib/X11/rstart/contexts/x11r6 \
    /opt/amix/X11R6/lib/X11/xserver/SecurityPolicy"
STYLE=hooks
TOOLCHAIN=gcc14
PREFIX=/opt/amix/X11R6
SYSTEM_PATHS=/usr/X11R6
DEPENDS=""
# amixrt 1.0-5: 1.0-2 has the two functions the libraries take from it
# (gettimeofday, __cxa_finalize), but 1.0-2..1.0-4 set a wrong errno on a
# failing call
SHARED_DEPENDS="amixrt>=1.0-5"
BUILD_DEPENDS=""
