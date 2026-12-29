# Changelog — kernel/drivers/mistershare

## 2026-12-22 — mistershare 0.1.3-1: the MiSTer Share, read-only

A demand-class filesystem module, type `mshare`, k46 only, for the MiSTer Share BigMig's Main serves at 0xDD4000: directories, files, sizes, times and statvfs, every write refused (EROFS); param uid, gid and probe (off). Package mistershare-k46 0.1.3-1 (pkginst mshare46); its mount helper is the userland package mshare 0.1.3. The source is the BigMig project's mistershare 0.1.3 (bigmigHD-amix ba7c1e5): the code of 0.1.2, which ran on the board as a root-class module, with comment, licence and version-string changes only; the Master's class differs (demand here). Dual-licensed MPL-2.0 OR MIT.
