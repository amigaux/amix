# pin.sh -- mistershare-k46 (mshare46): the MiSTer Share, read-only, as a
# DEMAND-class filesystem module (amix-dlm C3-5 sec 1, C4-6), by sha256.
# Sourced by build.sh through build/pkg/common/kdrv.sh.
#
# The object is make dist's drivers step's, out/modules/k46/mistershare,
# built in the build container from kernel/drivers/mistershare/module.  k46
# only (KM_LINES): BigMig has no 68030.  Demand class (match=always,
# fs=mshare, unload=never): it loads at its first `mount -F mshare`, which
# needs a module kernel of kabi minor 4 or later.  No majors, no nodes.
#
# 0.1.3-1 (2026-12-22): the first package.  Module 0.1.3: the BigMig
# project's mistershare at its branch architect/dual-licence ba7c1e5 (the
# code of 0.1.2, comment, licence and version-string changes only).
#
# TO DO BEFORE A MERGE: the object was run on the board as a ROOT-class
# module (the BigMig test disks rewrote only the boot store); this
# package's Master says demand, so its object differs from the one run
# there and has no sha256 of record yet.  KM_K46_SHA is empty until this
# checkout's drivers step builds it; KM_KIT_COMMIT is the kit the BigMig
# project built with (amix 52bcb02e).

KM_NAME=mistershare
KM_SHORT=mshare
KM_REPO=kernel/drivers/mistershare
KM_VERSION=0.1.3-1
KM_LINES=k46

KM_K46_SHA=
KM_K46_DEPS=

KM_KIT_COMMIT=52bcb02eba661fd704ad9facfe715e576cf44db8

KM_LICENCES="\
kernel/drivers/mistershare/LICENSE 96f4825d2b6696aeac513e4432f7ba41df59845303e269624ea663a06d29bc94
kernel/drivers/mistershare/NOTICE 65d6023358bd483991bb124810af9eeff6cf1cc5761635da2842214e07b742bb"

KM_EXTRA_NOTE="mistershare is a demand-class module: it loads at its first mount
(mount -F mshare -r share <dir>, through the mount helper of the userland
package mshare) and is never unloaded.  It reads the MiSTer Share through
the window BigMig's Main serves at 0xDD4000; on a machine without it the
mount fails and nothing else is touched.  'disable' in
/etc/conf/modreg.local.d/mistershare keeps it out.
The module is the BigMig project's, dual-licensed MPL-2.0 OR MIT at the
user's choice (LICENSE below holds both texts)."

KM_SOURCE_EPOCH=1797897600	# 2026-12-22 00:00 UTC
