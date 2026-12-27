## 2026-12-27 — packages 1.1.2-7: the Z3660's blitter parameters written twice (9a1f985e)

z3660rtg-k30 and -k46 1.1.2-7: module 1.1.2-7 (fork 9d9cd00), with the 1.1.2-6 change. On a real 68060 the Z3660 firmware can latch the previous value of a blitter parameter register, so a fill or copy now and then used a stale size or address and drew in the wrong place. Each changed parameter register is now written twice; the triggers and PAN stay single. The kernel variable zz9k_bsync is 2 by default, and 0 writes once as before. ZZ9000 cards are unchanged. A full-screen copy costs about 10 % more on the A4000/Z3660 (26.2 → 28.9 ms). Packages zrtg30 9823a13a, zrtg46 2755bd0a, two rolls identical. On a real A4000 with the installed package: three cold starts of 4000 copies each, one of them a faulting start, 0 wrong copies.

## 2026-12-26 — the recipe is back at 1.1.2-5 for 1.1.6 (f349cbe1)

1.1.6 is built with z3660rtg 1.1.2-5, the published packages byte for byte (zrtg46 0bc57bb3, zrtg30 1065a63b). 1.1.2-6 below was not published; its change waits for a later driver update.

## 2026-12-23 — packages 1.1.2-6: blit=2 gives a ZZ9000 its card blitter (f8102874)

z3660rtg-k30 and -k46 1.1.2-6: module 1.1.2-6 (fork d23a576, a contributed change merged at 9248b0d). The blit parameter is now 0 to 2: 2 also gives a MNT ZZ9000 its card blitter for fills and copies (X, the ioctls and the text console). It stays off by default, because no real card has yet shown it coherent with the CPU's framebuffer accesses; it is meant for an emulated ZZ9000 and for testing a real one. 0 and 1 work as before, and the Z3660 is unchanged. Both objects change; the same kit and tools. Tested in emulation on k30 and k46: ZZ9000 Zorro II and III, and the Z3660 RTG, upgraded from 1.1.2-5 by apkg; 36 screenshot pairs differ in 0 pixels.

## 2026-12-11 — packages 1.1.2-5: the kernel keeps its map room on the 68040/68060 (e875a767)

The fork is pinned at e8a7358 (module 1.1.2-4). On the 68040/68060 kernel the module mapped 4 MiB of the kernel's 8 MiB map window for a Zorro III ZZ9000; with the X server up about 10 pages were left, large writes were refused, CDE did not start, and a `kbootset commit` with X up could stop the machine. With `kvfb=0` (the default) the module now maps as many MiB as fit, at most 8, while 1 MiB (256 pages) stays free: 3 MiB on a 128 MB machine, about 280 pages free with X up. `kvfb=N` still sets it by hand. The 68030 object is unchanged. Packages 1.1.2-5: zrtg46 0bc57bb3, zrtg30 1065a63b. Upgrade on such a machine from the text console with X not started since boot. Checked on an emulated 68060 with a Zorro III ZZ9000, not on a real card.

## 2026-11-22 — packages 1.1.2-4: the tools re-pinned for gcc14 276ef49 (88685a88)

gcc14 276ef49 exports environ and _environ from every program, so zz9k_monsw (da870e56), rtg-kbdback (4262960a), ztop (16b4e513) and zz9k_probe (bb5097ec) link with a larger dynamic symbol table: the same code at shifted addresses. startx-rtg is unchanged. Package revision 1.1.2-4 of module 1.1.2-3 (module unchanged): zrtg30 afb7da79, zrtg46 ef244d3e, two rolls identical.

## 2026-11-16 — packages 1.1.2-2 and 1.1.2-3: the Z3660's RTG in its 68030 mode without a setting (51526e37, 31279c98)

The fork is pinned at 9f66293 (module 1.1.2-3; 1.1.2-2 was 65cf5b4). In its emulated 68030 mode the Z3660's RTG has no AutoConfig entry. 1.1.2-2: with fixed=1 the fixed base is read when the list holds any Z3660 identity (0x144B product 1, 2 or 3), where 1.1.2-1 needed product 1. 1.1.2-3: fixed is an int, 0 (the default) reads the fixed base, guarded by bprobe, when a Z3660 is listed and no AutoConfig entry gave its RTG; 1 as in 1.1.2-2; -1 never; kbootset refuses fixed=yes. pkginfo describes the three values; zz9000(7) updated; the tools are unchanged. Packages zrtg30 f8c6072a, zrtg46 c525a55e, two rolls identical, the same bytes on master.

## 2026-11-16 — packages 1.1.2-1: MNT ZZ9000 cards, two units, zz9k_probe (a1307b08, a304a850, 7bd3ea38)

The fork is pinned at 5b9d49b (module 1.1.2-1): a real MNT ZZ9000 in Zorro II and Zorro III beside the Z3660, two units. The packages gain /dev/zz9001 and /dev/zz9001i (0660 / 0444 root sys), zz9000(7), zz9k_probe with zz9k_probe(1M), and the card files /etc/display.d/zz9000 and zz9001 with probe lines; the z3660 file is the package's own copy. The zz9001 file passes -dev /dev/zz9001 and needs x11r63 6.3-10 or later. k30's description names kern30m -78 for a Zorro III ZZ9000. Major 49 is 1.1's, so there is no kbootset floor.

## 2026-11-04 — packages 1.1.1-4 (408e557)

The copyright file's licence heading names the component; objects unchanged.

