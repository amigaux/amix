# pin.sh -- z3660eth-k30 (zeth30) / z3660eth-k46 (zeth46): the Z3660
# ethernet driver as a kernel module (amix-dlm C3-5 sec 1), by sha256.
# Sourced by build.sh through build/pkg/common/kdrv.sh.
#
# The objects are make dist's drivers step's, out/modules/<line>/z3660eth,
# built in the build container from kernel/drivers/z3660eth/module.
# Boot class (match=zorro:144b:01,mobo:z3660-window, majors=c:51), no
# depend=.  The package ships the driver's link.d entry for ifup and the node
# /dev/zen0 (c 51 0, mode 0600) in the module's class, z3660eth.
#
# 1.0.0-10 (2026-11-01): the first roll from amix.  Module 1.0.0-5; the
# objects are 1.0.0-9's, byte for byte (af24613d / 86fe050b), and so are the
# link.d entry, the node and modreg; the package files (vendor amix, the
# descriptions, the licence paths, the epoch) are new, hence the revision.
# 1.0.0-11 (2026-11-01): the objects rebuilt on the kit of f5678ba, whose
# PIN is gcc-cross-amix 33ebadc (.moddata cc=gcc-2.7.2.3-33ebadc; module
# kernels from k30 -68 and k46 -56 refuse an 8949028 module).  Module
# 1.0.0-5, source unchanged; built in amix-toolchain:gca-33ebadc.  The
# package files are -10's but for the revision.
# 1.0.0-12 (2026-11-02): module 1.0.0-6, the fixed-window probe guarded by
# bprobe (a box without a Z3660 gets ENXIO, not a bus error, in _load), and
# the MAC probe checks MAC_HI's shape (no open-bus pattern passes).
# Built in amix-toolchain:dist at amix 8653b72 (gcc-cross-amix 33ebadc).
# 1.0.0-13 (2026-11-02): module 1.0.0-7, the 040/060 cache block left out of
# the module form (it could never arm there) and two kmem-only diagnostics
# gone; no change in what the driver does.  Built in amix-toolchain:dist at
# amix b566cb4 (gcc-cross-amix 33ebadc).
# 1.0.0-14 of 2026-11-14, never published: module 1.0.0-8 of that day, the
# DLPI requests checked (a destination inside the request, a bound stream, a
# 16-bit SAP) and an answer that finds no memory retried instead of lost;
# two counters appended to the status record.  Built in amix-toolchain:dist
# against the kit of amix 1a3e7797 (gcc-cross-amix 33ebadc).
# 1.0.0-14 (2026-12-21), of the 1.1 release line: module 1.0.0-8, the fixed
# window probed only past the gate it shares with z3660scsi (no write; an
# A3000 or A4000, no memory, no other board and no mirror there; one
# informational console line when it leaves the window alone) in place of
# the AGA test and the bprobe; param fixed as z3660scsi's, which
# modreg.local.d/z3660-window sets for both; needs kbootset 1.1.0.261221-52
# (amix issue 19).
# 1.1.0-1 (2026-12-21): module 1.1.0-1, the two above in one: the DLPI request
# checks and the fixed-window gate with param fixed.  1.0.0-N is the 1.1
# release line's count from here on, so no version names two modules.  Built
# in amix-toolchain:dist against the kit of amix 8ec3a8d6 (gcc-cross-amix
# 33ebadc).

KM_NAME=z3660eth
KM_SHORT=zeth
KM_REPO=kernel/drivers/z3660eth
KM_VERSION=1.1.0-1
KM_PKG_VERSION=1.1.0-1

KM_K30_SHA=01f53a280f4112ce19d30b2ea5c3ebd27b305d474ab16c8f9638b793fc41cd6a
KM_K46_SHA=940b7fb13da436a0ba9a2807b86f63c25d453d107448892348b9c21f3231edef
KM_K30_DEPS=
KM_K46_DEPS=

KM_KIT_COMMIT=8ec3a8d65c1e3d6d6891f28f6e3379a961b35e24

KM_LICENCES="\
kernel/drivers/z3660eth/LICENSE 20e6022dcc8109f79734098db83e2e3d22b72b342a628da822d4fbec44af74b4
kernel/drivers/z3660eth/NOTICE f7c22823715ccb1c30e4d8ae35e18051275cd79ef545bbc7cac2e58eececbc46"

# the driver's link.d entry, vendor data for ifup, shipped verbatim
KM_FILES_COMMON="\
/etc/inet/link.d/z3660eth kernel/drivers/z3660eth/link.d/z3660eth 0d2586e039aecf82860436186bef761a057e05887477706df1674bfb21c143c7 0444"

KM_SOURCE_EPOCH=1797811200	# 2026-12-21 00:00 UTC
