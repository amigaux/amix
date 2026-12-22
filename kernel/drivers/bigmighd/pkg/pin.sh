# pin.sh -- bigmighd-k46 (bmhd46): the BigMig bigmigHD disk board as a
# root-class kernel module (amix-dlm C3-5 sec 1, C4-1, C4-2), by sha256.
# Sourced by build.sh through build/pkg/common/kdrv.sh.
#
# The object is make dist's drivers step's, out/modules/k46/bigmighd, built
# in the build container from kernel/drivers/bigmighd/module.  k46 only
# (KM_LINES): the module maps its doorbell with dev_kvmap, and BigMig has no
# 68030.  Root class (match=zorro:626d:01, rank=zorro, unload=never), no
# majors (sd owns the disk majors), no depend=: loaded by the core's root
# pass before the root is mounted; kbootset composes it as a root record.
#
# 0.1.2-1 (2026-12-22): the first package.  Module 0.1.2: the BigMig
# project's bigmighd at its branch architect/dual-licence ba7c1e5, the code
# of 0.1.1 (the object that ran on the board, sha256 db1dc3fd..., kit of
# amix 52bcb02e) with comment, licence and version-string changes only.
#
# TO DO BEFORE A MERGE: KM_K46_SHA is empty until this checkout's drivers
# step builds the object (`make dist`, or the drivers step, then
# `sh kernel/drivers/bigmighd/pkg/build.sh`); KM_KIT_COMMIT is the kit the
# BigMig project built 0.1.1 with.

KM_NAME=bigmighd
KM_SHORT=bmhd
KM_REPO=kernel/drivers/bigmighd
KM_VERSION=0.1.2-1
KM_LINES=k46

KM_K46_SHA=
KM_K46_DEPS=

KM_KIT_COMMIT=52bcb02eba661fd704ad9facfe715e576cf44db8

# module/Makefile's PAGESHIFT_OK: bigmighd_load prints each disk's size in
# MB (sectors / 2048), a shift by 11 that is not page arithmetic
KM_PAGESHIFT_OK=bigmighd_load

KM_LICENCES="\
kernel/drivers/bigmighd/LICENSE 96f4825d2b6696aeac513e4432f7ba41df59845303e269624ea663a06d29bc94
kernel/drivers/bigmighd/NOTICE 9b421beee31780a4619dfe61d5650886b33ccd8b5b85ce84646162805262af6d"

KM_EXTRA_NOTE="bigmighd is a root-class module: the core's root pass loads it when
the bigmigHD board (Zorro III 626d:01) is present, so the root can be a
bigmigHD disk.  A root on it is named by the root record
root sd id=626d0100 base=00000000 unit=<U> slice=1
with U the bigmigHD unit (0-3 the disk slots, 4-7 the CD drives).
The module is the BigMig project's, dual-licensed MPL-2.0 OR MIT at the
user's choice (LICENSE below holds both texts)."

KM_SOURCE_EPOCH=1797897600	# 2026-12-22 00:00 UTC
