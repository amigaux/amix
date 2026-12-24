# Changelog — kernel/drivers/bigmighd

## 2026-12-22 — bigmighd 0.1.2-1: the BigMig bigmigHD disk board

A root-class module for BigMig's bigmigHD board (Zorro III 626d:01), k46 only: the menu's four `.hdf` disks as sd units 0–3 and its four CD drives as units 4–7, one doorbell command at a time, polled, buffers outside the board's windows (BigMig's Zorro II fast RAM and its CPU-local RAM at 0x08000000-0x0FFFFFFF) or not 64-byte aligned bounced through 32 KiB. A root on it is `root sd id=626d0100 base=00000000 unit=<U> slice=1`. Package bigmighd-k46 0.1.2-1 (pkginst bmhd46), no majors, no nodes. The source is the BigMig project's bigmighd 0.1.2 (bigmigHD-amix ba7c1e5): the code of 0.1.1, which ran on the board as the root controller of amigaux's 1.1.4 k46 IDE image, with comment, licence and version-string changes only. Dual-licensed MPL-2.0 OR MIT.
