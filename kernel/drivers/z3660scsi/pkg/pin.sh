# pin.sh -- z3660scsi-k30 / z3660scsi-k46: the Z3660 SCSI driver (piscsi
# mailbox) as a root-class kernel module (amix-dlm C3-5 v4 sec 1, C4-2), by
# sha256.  Sourced by build.sh through kdrv.sh.
#
# The objects are built by make dist's drivers step in the build container
# (kernel/drivers/z3660scsi/module on the kit of each line) into
# out/modules/<line>/z3660scsi, kdrv's default KM_K30_OBJ / KM_K46_OBJ.
#
# Root class (match=zorro:144b:01,mobo:z3660-window, rank=z3660,
# unload=never, param=cache:int:-1:-1:60, param=limits:int:1:0:1,
# param=fixed:int:0:-1:1), no majors (sd owns the disk majors), no depend=,
# kabi k30.1.2 / k46.1.2 (sd_limits is a weak reference): loaded by the core's root
# pass (marc_root) before the root is mounted; kbootset composes it as a
# root record.
# 1.0.0-2 (2026-10-27): the module arms its data cache from cputype at _load
# (always 0 on the k30 line), cache= overrides.
# 1.0.0-3 (2026-10-31): a package-only revision of the module's 1.0.0-2, the
# same object rolled without the pkginfo BASEDIR line (stock pkgadd refuses
# one).
# 1.0.0-4 (2026-11-01): a package-only revision, the same object and payload
# rolled in amix; the copyright file names kernel/drivers/z3660scsi.
# 1.0.0-5 (2026-11-01): the module's 1.0.0-2 rebuilt on the kit of
# gcc-cross-amix 33ebadc (toolchain.pin): the objects carry
# cc=gcc-2.7.2.3-33ebadc, which kernels built with that pin require.
# 1.0.0-6 (2026-11-02): the module's 1.0.0-3, the fixed window gated before
# its first write (no access over a boot memory region; a read-only bprobe).
# 1.0.0-7 (2026-11-02): the module's 1.0.0-4, an unmapped unit answers
# INQUIRY as no device (peripheral qualifier 3, type 0x1F).
# 1.0.0-8 (2026-11-02): the module's 1.0.0-5, the page-cross ring and the
# fault knob only with -DZ3660_DIAG; the empty units on one console line.
# 1.0.0-9 (2026-11-06): the module's 1.0.0-6, a READ/WRITE whose 32-bit
# LBA range wraps past zero is refused.
# 1.0.0-10 of 2026-11-23, never published: the module's 1.0.0-7 of that
# day, declares the C4-7 limits after sd_register (one segment of up to
# 64 KiB through z3660queuex) on a kernel with the segment minor; param
# limits (1 default, 0 none).
# 1.0.0-10 (2026-12-21), of the 1.1 release line: the module's 1.0.0-7,
# the fixed window's gate writes nothing and leaves the window alone on a
# machine not identified as an A3000 or A4000, with another board or a mirror
# of memory there, one informational console line saying which; param fixed,
# which modreg.local.d/z3660-window sets for z3660scsi and z3660eth together;
# needs kbootset 1.1.0.261221-52 (amix issue 19).
# 1.1.0-1 (2026-12-21): the module's 1.1.0-1, the two above in one: the C4-7
# limits and the fixed window's gate, param limits and param fixed.  1.0.0-N
# is the 1.1 release line's count from here on, so no version names two
# modules.  Built in amix-toolchain:dist against the kit of amix 8ec3a8d6
# (gcc-cross-amix 33ebadc).

KM_NAME=z3660scsi
KM_SHORT=zscsi
KM_REPO=kernel/drivers/z3660scsi
KM_VERSION=1.1.0-1
KM_PKG_VERSION=1.1.0-1

KM_K30_SHA=db2bec1670e9a185d6a6ed59b1b31f9695c3638061326f6be5b3ada65532530a
KM_K46_SHA=88fcaf09de9a2da08a194c1766d8ca92ecfcfa77151c2c56862eb36fee258eaa
KM_K30_DEPS=
KM_K46_DEPS=

KM_KIT_COMMIT=8ec3a8d65c1e3d6d6891f28f6e3379a961b35e24

KM_LICENCES="\
kernel/drivers/z3660scsi/LICENSE 20e6022dcc8109f79734098db83e2e3d22b72b342a628da822d4fbec44af74b4
kernel/drivers/z3660scsi/NOTICE 54f12c73d44fbb45c3e6da53006b58463633711add15f9ba4ea162d91c459cc2"

KM_SOURCE_EPOCH=1797811200	# 2026-12-21 00:00 UTC
