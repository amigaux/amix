# pin.sh -- zz9knet-k30 (zz9knet30) / zz9knet-k46 (zz9knet46): the MNT ZZ9000
# ethernet driver as a kernel module (amix-dlm C3-5 sec 1), by sha256.
# Sourced by build.sh through build/pkg/common/kdrv.sh.
#
# The objects are make dist's drivers step's, out/modules/<line>/zz9knet,
# built in the build container from kernel/drivers/zz9knet/module.  Boot
# class (match=zorro:6d6e:03,zorro:6d6e:04, majors=c:57), no depend=.  The
# package ships the driver's link.d entry for ifup, the nodes /dev/zzn0 and
# /dev/zzn1 (c 57 0 and 1, mode 0600) in the module's class, zz9knet, and
# the page zz9knet(7) with its whatis line.
#
# 1.0.0-1 (2026-11-28): the first package.  Module 1.0.0-1, kabi k30.1.2 /
# k46.1.2, built in amix-toolchain:dist against the kit of amix 8ec3a8d6
# (gcc-cross-amix 33ebadc).  Needs a kbootset whose registry has c 57
# zz9knet (1.1.0.261128-47 or later); no depend.  Tested in emulation only.

KM_NAME=zz9knet
KM_SHORT=zz9knet
KM_REPO=kernel/drivers/zz9knet
KM_VERSION=1.0.0-1

KM_K30_SHA=80b81174858e48cd85e0e1b024c16be0b003d2db09f0726fdd577900f08dfdec
KM_K46_SHA=20b6c79563691303b07c36901454337213ca8646af7011a136f9e18b3ae28063
KM_K30_DEPS=
KM_K46_DEPS=

KM_KIT_COMMIT=8ec3a8d65c1e3d6d6891f28f6e3379a961b35e24

KM_LICENCES="\
kernel/drivers/zz9knet/LICENSE fbc902eab45736ecf5baf223cbc0db0b03e9a7f3232caa5fdf8ddce4bb27a735
kernel/drivers/zz9knet/NOTICE 08dd2b4b11f5abed26c10f8bd0d9b9fc87f9ec2a59644883bad74aa059ac0129"

# the driver's link.d entry, vendor data for ifup, shipped verbatim; the page
# and its whatis fragment (@PKG@: zz9knet30 or zz9knet46)
KM_FILES_COMMON="\
/etc/inet/link.d/zz9knet kernel/drivers/zz9knet/link.d/zz9knet 552f1bbacb4706aa75c2059f33d5ec80a3d372c77cec13f09621aa44ed01d46a 0444
/opt/amix/man/7/zz9knet kernel/drivers/zz9knet/man/zz9knet.7 df213a342ad43dcab3e55643d6086ca8011fed97b8f22982ec47c38bfbc80366 0644
/opt/amix/man/whatis.d/@PKG@ kernel/drivers/zz9knet/pkg/zz9knet.whatis b8930b5e1a90f2e87c26cb64ce85ce82ed1948b037d488ae7a52b887bfcd52d4 0644"

KM_SOURCE_EPOCH=1795824000	# 2026-11-28 00:00 UTC
