# dhcp-client: dhcpc, the DHCP client.
NAME=dhcp-client
PKG=dhcpc
VERSION=1.0
PKGREV=11   # -11: -q counts only a lease this daemon bound, not the last boot's file
SOURCE_EPOCH=1798031295   # -11's build of record (2026-12-23 13:08:15 UTC), kept when only docs change
SUMMARY="DHCP client for the Amix base system"
DESC="dhcpc: gets and keeps an address over DLPI and UDP, applied through amix-base's dhcpc-hook"
CATEGORY=network
SET=base
LICENSE=MIT
STYLE=hooks
TOOLCHAIN=gcc14
DEPENDS="amix-base"
SYSTEM_PATHS="/usr/sbin/dhcpc"
