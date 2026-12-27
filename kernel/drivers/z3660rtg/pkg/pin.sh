# pin.sh -- z3660rtg-k30 / z3660rtg-k46: the RTG framebuffer driver of the
# Z3660 and of MNT ZZ9000 cards as a DEMAND-class kernel module (amix-dlm C3-5
# sec 1), by sha256, with what X on them needs from the driver package.
# Sourced by kdrv.sh.
#
# The objects are make dist's drivers step's: the fork at
# kernel/drivers/z3660rtg/z3660rtg.pin built with this checkout's kit into
# out/modules/<line>/z3660rtg, linked against the real monsw of each line.
# The licence, notice and module/VERSION are the fork's, in
# out/cache/forks/z3660rtg/.
#
# Demand class (majors=c:49, 1.1's: no kbootset floor), depend=monsw: kbootset
# composes it only beside the monsw module package of its line (gate 3).  Two
# units: /dev/zz9000 and /dev/zz9001 (c 49 0 and 1, 0660 root sys: the server
# and the monitor-switch tool run as root), the Z3660 always unit 0, and their
# info nodes /dev/zz9000i and /dev/zz9001i (c 49 128 and 129, 0444: identity
# and sensors).  Parameters blit,
# fixed, kvfb and maxarea; the package sets none (modreg: comments only).
# Beside the module: /etc/display.d/z3660 (display.d(4)'s worked example),
# /etc/display.d/zz9000 and zz9001 (pkg/*.display: a ZZ9000 alone, and one
# beside a Z3660; the z3660 file too, the package's own copy, each with a
# probe line for amix-base 1.0-35 and no %p), the page zz9000(7), zz9k_probe
# with its page zz9k_probe(1M),
# zz9k_monsw, rtg-kbdback, ztop with its manual page and whatis line, and
# the 1.1 launcher startx-rtg, which kdrv_prepare builds (tools.sh, GCC 14).
# xztop, which links X11R6.3, is the xztop userland package.
# 1.1.1-3 (2026-11-01): the module 1.1.1-1 (fork a9d39a1: startx-rtg runs
# the server at /opt/amix/X11R6/bin/Xzz9000), built with the
# gcc-2.7.2.3-33ebadc kit, first rolled from amix; xztop moved out.
# 1.1.1-4 (2026-11-04): the same module and objects; the copyright file's licence
# headings name the component, without the build path.
# 1.1.2-1 (2026-11-15): the module 1.1.2-1 (fork c7148e2, then 5b9d49b): a real MNT ZZ9000
# in Zorro II and III, two units, the card's pass-through switched at X exit,
# the fast framebuffer class on k46.1.6, zz9k_probe for the card files'
# probe lines (fork 5b9d49b); built with the kit of amix 09b89ffb.
# 1.1.2-2 (2026-11-16): the module 1.1.2-2 (fork 65cf5b4): with fixed=1 the
# fixed base is read when the AutoConfig list holds any Z3660 identity (0x144B
# product 1, 2 or 3), so a Z3660 running its emulated 68030 attaches again as
# with 1.1.1-4; the same kit.
# 1.1.2-3 (2026-11-16): the module 1.1.2-3 (fork 9f66293): fixed is an int,
# 0 (the default) finds the RTG at its fixed base by itself when a Z3660 is
# listed and no AutoConfig entry gave it, 1 as in 1.1.2-2, -1 never reads it;
# the read is bprobe-guarded; the same kit.
# 1.1.2-4 (2026-11-22): module 1.1.2-3 unchanged; zz9k_monsw, rtg-kbdback,
# ztop and zz9k_probe linked by gcc14-cross-amix 276ef49, whose programs
# export environ and _environ: the same code at shifted addresses.
# 1.1.2-5 (2026-12-10): the module 1.1.2-4 (fork e8a7358): on k46 kvfb=0 maps
# the most whole MiB, at most 8, that leave the kernel a free run of 1 MiB of
# its map arena, where 1.1.2-3's 4 MiB left a Zorro III ZZ9000's box too
# little with X up; the page zz9000(7) says so.  The k30 object is unchanged;
# the same kit and tools.
# 1.1.2-6 (2026-12-23): the module 1.1.2-6 (fork d23a576, a contributed
# change merged at 9248b0d): blit is an int 0..2, and blit=2 gives a ZZ9000
# its card blitter for fills and copies (X, the ioctls and the console), off
# by default; 0 and 1 as before.  Both objects change; the same kit and tools.
# 1.1.2-7 (2026-12-27): the module 1.1.2-7 (fork 9d9cd00): on the Z3660
# rows each changed blitter parameter register is written twice (the kernel
# variable zz9k_bsync, 2 by default; 0 writes once), as on a real 68060 the
# Z3660 firmware can latch a register's previous value; the triggers and PAN
# stay single, ZZ9000 rows unchanged.  Both objects change; the same kit and
# tools.

KM_NAME=z3660rtg
KM_SHORT=zrtg
KM_REPO=kernel/drivers/z3660rtg
KM_VERSION=1.1.2-7
KM_PKG_VERSION=1.1.2-7
KM_VERSION_FILE=out/cache/forks/z3660rtg/module/VERSION

KM_K30_SHA=398c719a36e5ff8fbca431b943baeb577ad8f7964200478b485494b3675b8574
KM_K46_SHA=d9c242a0dd5da05ba324abd03c58975a4d488dafbd3e4c6a576d929c5522b8cc
# modcheck resolves depend=monsw against the monsw make dist builds
KM_K30_DEPS="out/modules/k30/monsw 4bc8f57089b80baec94fa64e0a65dfd6a3b27a2ab4a66c63db345e9e35233a20"
KM_K46_DEPS="out/modules/k46/monsw f9f6ed6b6a31a20d689f5cb8a30d53bf5804eae8b639ccf316b5feb1628f7623"

KM_KIT_COMMIT=09b89ffba4d40c771d43ef47bef967eed96b5c70

KM_LICENCES="\
out/cache/forks/z3660rtg/LICENSE cf0e3ecd08ada3e67f95383c50ae8424547b6d56beed809f0ef7fc2fb10d0e6a
out/cache/forks/z3660rtg/NOTICE 4583f4897add7f88779ea561d8d13a8262b366024af14d56cf153e62d925cb0f"
KM_EXTRA_NOTE="Linked into the module: the stock Amix console font object
(usr/sys/amiga/console/sunfont.o, Commodore), under the 2026-09-23
distribution approval above.  The programs link only the box's libc
(rtg-kbdback also libscreen.so)."

# tools.sh's inputs: the stock libscreen rtg-kbdback links and its header
ZR_LIBSCREEN_SHA=47a02053802884a993e459d2a21b3ce19dc0ae21e9ec6f4e3cff053a52f194d2
ZR_SCREEN_H_SHA=6e6ac7cdbeb4dd53ec5a5d84cf9b7a1b6633a9aefc525694b4a1cac26d71415c

# what tools.sh writes, verified and shipped verbatim (@PKG@: zrtg30, zrtg46)
_zr=out/build/z3660rtg-tools/out
KM_FILES_COMMON="\
/opt/amix/bin/zz9k_monsw $_zr/bin/zz9k_monsw da870e568f288910069575eee3af20ee0d6c0126cbd9fb6d1e145fa06317e185 0755
/opt/amix/bin/rtg-kbdback $_zr/bin/rtg-kbdback 4262960a644ea28d54eef2b21d510f3b8f1d71e795eb1b6fd7aea5874d38b430 0755
/opt/amix/bin/ztop $_zr/bin/ztop 16b4e5134adb6df22d8a97d56bd64096be2d888609bcd394bab43999d9afb0d0 0755
/opt/amix/bin/startx-rtg $_zr/bin/startx-rtg 4c0173a3c001f68a9bbdaa122171e672da725a3fd4b99e3323918ee4aadf61a4 0755
/opt/amix/bin/zz9k_probe $_zr/bin/zz9k_probe bb5097ec97ccbb936142c0a93b33709c71c403493861892650e9d14c2ffc2794 0755
/opt/amix/man/1/ztop $_zr/man/1/ztop a7bbd8208aa29ad79a74044fc1e9077567d8f89a80de23ebdf2b4aa2c5197876 0644
/opt/amix/man/1m/zz9k_probe $_zr/man/1m/zz9k_probe 0daaef3a9630883a81a663e48fd61560f3651dd1990e3e458b9938e7332130e3 0644
/opt/amix/man/7/zz9000 $_zr/man/7/zz9000 4a0ef671ed7bbb767f08d7d63d096e64ec48692e5ed41c2c98cc5b0558515233 0644
/opt/amix/man/whatis.d/@PKG@ $_zr/man/whatis f4675380f5a5bf8e494836c811cd25a6c16cbb3f69e9db628670d9c72584b9f3 0644
/etc/display.d/z3660 $_zr/display.d/z3660 9ad6feaf42a609a5ace770b8e8e6fb8a2ae466c3e152a07905558bb36a7f8048 0444
/etc/display.d/zz9000 $_zr/display.d/zz9000 9886ce82d4f660159ead5c7ad322efa29236fb4d83e86226cb7728f5fef29ce1 0444
/etc/display.d/zz9001 $_zr/display.d/zz9001 ccc9ec6658b64368e9f477f4d06f19a0f5b153be1e3b393dad65bef62630f67c 0444"

# the tools, in GCC 14's environment rather than the roll's (TOOLCHAIN=none)
kdrv_prepare() {
	env -i HOME="${HOME:-/tmp}" PATH="$PATH" G14="${G14:-}" GCA="${GCA:-}" \
		AMIX_SYSTEM="$AMIX_SYSTEM" AMIX_BUILD_ROOT="$AMIX_BUILD_ROOT" \
		sh "$AMIX_REPO_ROOT/kernel/drivers/z3660rtg/pkg/tools.sh"
}

KM_SOURCE_EPOCH=1798329600	# 2026-12-27 00:00 UTC
