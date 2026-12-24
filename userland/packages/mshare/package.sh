# package.sh -- mshare 0.1.3; assignments only.
# The helper's source is src/mount.c here (the BigMig project's helper/mount.c
# at bigmigHD-amix ba7c1e5, byte for byte).
NAME=mshare
PKG=mshare
VERSION=0.1.3
PKGREV=1
SOURCE_EPOCH=1797897600   # 2026-12-22 00:00 UTC
SUMMARY="mshare 0.1.3 - the mount helper for the MiSTer Share filesystem (BigMig)"
DESC="mount -F mshare -r share <dir>; the filesystem itself is the mistershare-k46 kernel module. Installs /usr/lib/fs/mshare/mount, the helper SVR4's mount(1M) execs for -F mshare: it mounts read-only (mount(2) with MS_DATA and MS_RDONLY, type mshare) and records the mount in /etc/mnttab with the mount point as the special, so mount, df and umount(1M) see it. The spec is free text (the Share has no device). Only for BigMig, the MiSTer FPGA core whose Main serves the Share. MPL-2.0 OR MIT."
CATEGORY=system
SET=base
LICENSE="MPL-2.0 OR MIT"
STYLE=hooks
TOOLCHAIN=gcc14
PREFIX=/opt/amix
SYSTEM_PATHS="/usr/lib/fs/mshare"
DEPENDS=""
