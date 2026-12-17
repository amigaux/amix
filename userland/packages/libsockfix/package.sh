# package.sh -- libsockfix: the stock socket libraries without their per-socket heap leak; assignments only.
NAME=libsockfix
PKG=libsockfx
VERSION=1.0
PKGREV=2   # -2: the connect fix (a non-blocking connect under O_NONBLOCK takes the O_NDELAY path)
SUMMARY="libsocket.so without its per-socket heap leak and its O_NONBLOCK connect"
DESC="/usr/lib/libsockhost.so and /usr/lib/libsockdns.so, Amix 2.1's socket libraries (libsocket.so is a link to one of them), with two changes in each. 55 bytes so that a socket(), accept() or DNS lookup on a reused descriptor number frees the buffer the library kept for the last socket of that number: the stock library lost about 200 bytes each time, 4.4 Kbyte for a UNIX-domain socket, until the program exited. And 8 bytes so that a connect() on a socket set non-blocking with O_NONBLOCK works as under O_NDELAY: it returns EINPROGRESS and poll() or select() report the socket writable once it is connected, where the stock library returned EAGAIN, reported it writable at once and let the kernel drop the first data written. Everything else is the stock file, byte for byte. Removing the package puts the stock files and the stock link back."
CATEGORY=library
SET=base
LICENSE="LicenseRef-Amix-System"
STYLE=hooks
TOOLCHAIN=period
ESSENTIAL=no
PREFIX=/opt/amix
SYSTEM_PATHS="/usr/lib/libsockhost.so /usr/lib/libsockdns.so"
# the stock files and the bytes each must have after the stage hook patches it
STOCK_PATCHED="/usr/lib/libsockhost.so=e33e965d1816aed269748635bb6c55881d228467392ca6d918608c533dcbf088 /usr/lib/libsockdns.so=ee02bb9daeba570879c5d374ca838a4cac15c1cd3e6b8b3477e1838439442503"
# a fixed time stamp: the time of this version
SOURCE_EPOCH=1797379200   # 2026-12-16 00:00 UTC
# postinstall links libsocket.so to the fixed file of its variant; preremove puts the stock files back
INSTALL_SCRIPTS="postinstall preremove"
# the scripts' installf and removef are apkg's (the stock installf faults)
DEPENDS="apkgeng"
BUILD_DEPENDS=""
