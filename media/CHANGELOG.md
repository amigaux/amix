# Changelog

## 2026-12-27 — netinstall RAM disks 1.1.6-2 with kbootset 1.1.0.261227-53 (0974cdf3)

- The netinstall RAM disks ni-k30-1.1.6-2 (e4074a90) and ni-k46-1.1.6-2 (6cf2293d) carry kbootset 1.1.0.261227-53 (box binary d0bbb30c); otherwise they are the 1.1.6 ones. The install CD's RAM disks stay as they are: their kbootset only reads the cards.

## 2026-12-27 — 1.1.6 released (85a63de6)

- The 1.1.6 release notes say released 2026-12-27, with the amix-media 1.1.6 release link.

## 2026-12-26 — the netinstall RAM disks of record for 1.1.6 (3487ffb2)

- media/inputs pin ni-k30-1.1.6.img (sha256 d6a58016) and ni-k46-1.1.6.img (b3c46ded) at media-ramdisk-1.1.6, minted from the build of ca91a56b with amix-base 1.0-61. The boot RAM disks stay at 1.1.5.
- Tested in emulation on the media built with them: 8 installs, the six ready images and four more first boots of them, all with telnet up at the first boot.

## 2026-12-26 — 1.1.6 candidate on amix-base 1.0-61 (3002fe3e)

- Release notes 1.1.6: telnet and ftp no longer fail to start at a first boot (amix-base 1.0-61). The index row follows.
- Tested in emulation: 16 installs, the six ready images, six upgrades, first boots with DHCP; the time between the DNS switch and inetd's start read on 11 first boots, no failed start.

## 2026-12-26 — 1.1.6 candidate: version, release notes, amix-base 1.0-60 (f349cbe1)

- media/VERSION is 1.1.6. Release notes 1.1.6 (in preparation): the shutdown stall at the run level change is corrected by amix-base 1.0-60 (initfix(1M)); initwatch stays as the second net; the pkgchk line on /sbin/init explained; the upgrade's own shutdown still runs the original init; the 68030 preset of the Z3660 card and a real A4000 run of it; a known issue of the Z3660 graphics on some starts. z3660rtg stays at 1.1.2-5.
- Tested in emulation: 16 installs, the ready images, upgrades from 1.1.4, 1.1.5 on both kernel lines, first boots with DHCP.

## 2026-12-23 — the netinstall RAM disks made again as 1.1.5-2 (6ecd25f9)

ni-k30-1.1.5-2 and ni-k46-1.1.5-2 (media-ramdisk-1.1.5) carry z3660eth 1.0.0-15, amix-base 1.0-56 and dhcp-client 1.0-11; sizes and free space as 1.1.5 (ni-k30 6400 KiB 23.0 %, ni-k46 6656 KiB 21.6 %); rdm-k30 and rdm-k46 stay 1.1.5. Tested in emulation: network installs on the 68040/060 line and on a 68030 with a Buddha.

## 2026-12-23 — amigaux 1.1.5 released (70eb590c)

- 1.1.5 release notes: released 2026-12-23; the firmware README's release name; the network installer's silent waits as a known issue.
- The media, the Z3660 SD card kit and the Z3660 firmware 1.1.5 (E459ECAE) are in the amix-media release 1.1.5; the packages are on pkg.amigaux.org/1.1. Acceptance on an A4000T with a 68060 and a Z3660: the kit, the ready image and a network install, 11 cold starts.

## 2026-12-22 — first boot: the y/n questions ask again on any other answer

The first boot's dialog asks again, with "Please answer y or n.", when the answer to one of its y/n questions begins with neither y nor n: configure networking, use DHCP, a password for the system accounts and its "are you sure", and a password for the guest account. RETURN still takes the default. Before, any other answer (a typo) silently took one branch: "t" at "configure networking? [y]" configured it, at "Use DHCP? [y]" chose a static address. The questions marked stock, verbatim (the monitor, X Windows, Netnews) are left as they were.

## Unreleased — first boot: timed lines around the package-database steps

The first boot prints a timed line (`firstboot: 21:30:18 4c installf core /stand/2.1_unix, removef core /stand/unix`) before each of steps 4b, 4c and 4d, and one when they are done. They are the slow part of a first boot on a small machine: on a 68040 with 8 MiB they took minutes with no line on the console, so a slow boot could not be told from a stalled one.

## 2026-12-22 — 1.1.5 release notes: gmp and the Tested section; writable ready-image zips (7a0ebcb9, e62bcd0b)

- Release notes: GNU MP 6.3.0-1, and the Tested section from the release-media rows (full installs, the six ready images, the update with apkg from 1.1.4).
- release-files.sh: a ready-image zip unzips to a writable image (zip -X under TZ=UTC, entry 0644, a writable-unzip check).

## 2026-12-22 — the four installer RAM disks made again for 1.1.5 (4634b29b, a8857358)

The four installer RAM disks are made again for 1.1.5 (media-ramdisk-1.1.5: rdm-k30-1.1.5, rdm-k46-1.1.5, ni-k30-1.1.5, ni-k46-1.1.5) from the release line with amix-base 1.0-55 and sftp-server; ni-k30 grows to 6400 KiB (23.0 % free), ni-k46 stays at 6656 KiB (21.6 %). The 1.1.5 notes name the Z3660 firmware file z3660-firmware-1.1.5-E459ECAE.bin and amix-base 1.0-55. Tested in emulation: network installs on the 68030 line at 16 and 32 MB and on the 68040/060 line; on a 68030 A3000 the CD install with the drive at id 0 and 5 and repair with the disc removed.

## 2026-12-22 — 1.1.5 in preparation: VERSION, sftp-server among the base packages, release notes draft (400fc34e, c686b18a, d6a0eea0)

media/VERSION is 1.1.5 and the Buddha images README names 1.1.5. sftp-server is among the base packages, before dropbear, which depends on it from 2026.94-12. Trial netinstall RAM disks with it: ni-k46 at 6656 KiB 21.6 % free; ni-k30 needs 6400 KiB (23.0 %; 6144 KiB gives 19.7 % and is refused). media/docs/releases/1.1.5.md is the draft of the notes, with [OPEN] lines.

## 2026-12-21 — installer RAM disks remade; no raw source probe; repair asks for the disc out (7ca3de71, 143a6a41)

The four installer RAM disks are remade (media-ramdisk-1.1.4: rdm-k30-1.1.4, rdm-k46-1.1.4, ni-k30-1.1.4-2, ni-k46-1.1.4-2). The installer no longer reads SCSI units 0 and 5 as disks in search of a source: on a 68030 A3000's own SCSI, a CD there stopped it before the keymap menu. Repair asks for the disc to be taken out before it looks for disks. The netinstall images carry z3660eth 1.0.0-14 and kbootset 1.1.0.261221-52.

## 2026-11-30 — 1.1.4 notes marked released (dabb4cb2)

The 1.1.4 release notes say released 2026-11-30 and link the amix-media release.

## 2026-11-30 — 1.1.4 notes marked released (7254b5be)

The 1.1.4 release notes say released 2026-11-30 and link the amix-media release.

## 2026-11-30 — 1.1.4 media of record; notes final (061771e0)

1.1.4 media of record from amix 2a4ea2ab: the install CD, netinstall CD, boot floppies, Z3660 boot disk and six ready images. The release notes are final and say what was tested, all in emulation: every medium, apkg updates from 1.1.1 and 1.1.3, CDE on both lines, ZZ9000.


## 2026-11-30 — 1.1.4 media of record; notes final (297a4cd8)

1.1.4 media of record from amix 2a4ea2ab: the install CD, netinstall CD, boot floppies, Z3660 boot disk and six ready images, with zz9knet 1.1.0-1, libsockfix, amix-base 1.0-40, kbootset -48, apkg 0.3.18 and dropbear 2026.94-7. The notes are final and say what was tested, all in emulation: every medium, apkg updates from 1.1.1 and 1.1.3, CDE on both lines, ZZ9000.

## 2026-11-30 — the netinstall RAM disks of 1.1.4 with the 8 MB swap step on the release line (742ea8a4)

The netinstall RAM disks are remade from the release line once it carried the installer's swap step and memory count, so every 1.1.4 medium has the same installer: ni-k46-1.1.4.img d219344b (6656 KiB), ni-k30-1.1.4.img 468efb73 (6144 KiB), same names, the first remake's pins replaced (nothing was uploaded under them). Network-install rows pass 10 of 10 on k46 and on k30 at 64, 32 and 16 MB; the installer's log shows 16 MB with a 128 MB ceiling and 32 MB with 384 MB.

## 2026-11-30 — the netinstall RAM disks of 1.1.4 with the 8 MB swap step (10f8d719)

The netinstall RAM disks are remade from the release line once it carried the installer's swap step and memory count, so every 1.1.4 medium has the same installer: ni-k46-1.1.4.img d219344b (6656 KiB), ni-k30-1.1.4.img 468efb73 (6144 KiB), same names, the first remake's pins replaced (nothing was uploaded under them). Network-install rows pass 10 of 10 on k46 and on k30 at 64, 32 and 16 MB; the installer's log shows 16 MB with a 128 MB ceiling and 32 MB with 384 MB.

## 2026-11-30 — the installer counts memory on a RAM-disk boot as next does (dbad0548)

The same change as next's 508bc988: on the RAM-disk boot that installs, the installer adds the RAM disk back to what the kernel reports and rounds, so 8, 16 and 32 MB machines get the swap default and ceiling of their real memory (a 32 MB machine was counted below 32; with the 107 MB step a 16 MB 68030 would have been held to 107). With it setup.sh, install.sh and the installer self-test are byte-identical to next's, the kinfo test block and its 8 MiB case included.

## 2026-11-30 — 1.1.4: the netinstall RAM disks remade, release notes, the 8 MB swap ceiling, on the release line (18c90bf6..29a44064)

The same changes as next's c430623a..511fb271; the installer self-test's kinfo case for an 8 MiB region is next's alone, since the release line has no kinfo test block. The netinstall RAM disks are remade from the 1.1.4 build of record and pinned as media-ramdisk-1.1.4/ni-k46-1.1.4.img (3da6059b, 6656 KiB, built with --fp-patch) and ni-k30-1.1.4.img (e9a2f8ac, 6144 KiB); the k46 disk grew to 6.5 MiB for libsockfix, and build-netinstall's recipe says so and takes the full stage. They carry amix-base 1.0-40, kbootset -48, apkg 0.3.18, dropbear 2026.94-7 and libsockfix; both network-install rows pass 10 of 10, and the installed systems show "amigaux 1.1.4" and zz9knet 1.1.0-1. The installer's own network is still zen0 or an X-Surf; the installed system gets zz9knet. Installer: on a 68030 with under 16 MB of memory the swap question warns past 107 MB (setup.sh, install.sh, self-test cases). Release notes for 1.1.4: zz9knet 1.1.0-1 with both firmware lines and the credit to pete02a, kbootset -48 and its netstat fix, apkg 0.3.18, dropbear 2026.94-7 (the new PATH from the next start of the machine), the swap bullet, and known issues for the CDE File Manager and for netstat after moving a disk.

## 2026-11-30 — 1.1.4: the netinstall RAM disks remade, release notes, the 8 MB swap ceiling (c430623a..511fb271)

The netinstall RAM disks are remade from the 1.1.4 build of record and pinned as media-ramdisk-1.1.4/ni-k46-1.1.4.img (3da6059b, 6656 KiB, built with --fp-patch) and ni-k30-1.1.4.img (e9a2f8ac, 6144 KiB); the k46 disk grew to 6.5 MiB for libsockfix, and build-netinstall's recipe says so and takes the full stage. They carry amix-base 1.0-40, kbootset -48, apkg 0.3.18, dropbear 2026.94-7 and libsockfix; both network-install rows pass 10 of 10, and the installed systems show "amigaux 1.1.4" and zz9knet 1.1.0-1. The installer's own network is still zen0 or an X-Surf; the installed system gets zz9knet. Installer: on a 68030 with under 16 MB of memory the swap question warns past 107 MB (setup.sh, install.sh, self-test cases). Release notes for 1.1.4: zz9knet 1.1.0-1 with both firmware lines and the credit to pete02a, kbootset -48 and its netstat fix, apkg 0.3.18, dropbear 2026.94-7 (the new PATH from the next start of the machine), the swap bullet, and known issues for the CDE File Manager and for netstat after moving a disk.

## 2026-11-29 — 1.1.4 in preparation on the release line: VERSION, libsockfix on every install, release notes (a84882ed..bc3d0ef0)

The same changes as next's c29f76c3..f4ea043f. VERSION is 1.1.4. libsockfix is among the base packages, after libcfix, so the CD, the netinstall and the images lay it at install (shown on trial netinstalls of both lines). docs/releases/1.1.4.md replaces the ZZ9000 draft and is marked in preparation; it carries the apkg 0.3.17 line. The netinstall RAM disks are not remade yet.

## 2026-11-29 — 1.1.4 in preparation: VERSION, libsockfix on every install, release notes (c29f76c3..f4ea043f)

VERSION is 1.1.4. libsockfix is among the base packages, after libcfix, so the CD, the netinstall and the images lay it at install (shown on trial netinstalls of both lines: laid in the first stage, the package's smoke test passes after the first boot). docs/releases/1.1.4.md replaces the ZZ9000 draft and is marked in preparation; it carries the apkg 0.3.17 line. The netinstall RAM disks are not remade yet: a trial pair measured the k46 image at 6656 KiB (24.8 % free) and k30 at 6144 KiB (23.0 %).

## 2026-11-29 — the ZZ9000 ethernet driver on the media (64aef9aa..d3c3cf50; release line 10e926f3..9749e671)

zz9knet-k30/-k46 in every profile's KERNEL_MODPKGS, on every install and ready image. The first-boot dialog offers zzn0 and, on a ZZ9000, asks its station address (mac= in modreg.local.d, in effect from the next start). The text check leaves "station address" alone. installer.md, address-by-card.md and a release-notes draft. Tested in emulation only.

## 2026-11-27 — the installer counts a 32 MiB machine as 32 (508bc988)

The installer counts a 32 MiB machine as 32 for the swap default (128 MB): kinfo_fast_mb adds back the RAM disk the install boot's figure lacks and rounds to the nearest MB, in setup.sh and install.sh; install.sh logs the reading. Every 1.1, 1.1.1 and 1.1.2 install medium offered 64 MB of swap on a machine where the kernel runs in a 32 MiB region.

## 2026-11-20 — 1.1 notes: the 68060 image's boots on real hardware (67294ee9)

docs/releases/1.1.md: the 68060 image's line says it was booted on an A4000T with a Z3660 before release (its first boot and four cold boots, on the 1.1 and the stock Z3660 firmware). Docs only.

## 2026-11-20 — the 1.1.x release notes say released (4a679e16)

docs/releases/1.1.md, 1.1.1.md and 1.1.2.md say released, with the dates (2026-11-10, 2026-11-15, 2026-11-17) and a link to each release's files. Docs only.

## 2026-11-16 — the 1.1.2 netinstall images (1d26feb3)

The netinstall RAM-disk pins move to ni-k30-1.1.2-2 and ni-k46-1.1.2-2: the 1.1.2 installer (shown version 1.1.2, va2000 in every generation, xstart -n warned), the -78/-67 kernels' xsurf 1.0.0-4 and z3660eth boot modules, k30's ufs; room 25.8 % (k30) and 21.7 % (k46) of blocks free. Fresh netinstalls of the full set pass on both lines, x11r63 6.3-11's conffiles seeded at the second stage.

## 2026-11-16 — the 1.1.2 media set: VA2000 in every generation, RAM-disk pins, release/together on the medium, the 1.1.2 notes (279402a0..7dd02c8c)

media/VERSION is 1.1.2. All eight profiles gain va2000-k30/-k46 in KERNEL_MODPKGS (demand class, loaded at the first open of /dev/va2000). The installer warns `xstart -n`'s lines and exit status and goes on instead of stopping; `ifup -n` still stops. build-install-iso refuses a medium whose kernel-space and base rows break release/together-<release> (build/release-together), so a card file newer than the base's xstart is caught at build time. The RAM-disk pins move to rdm-k30/-k46-1.1.2 (kern30m -78's ufs; disc messages name no release), from release media-ramdisk-1.1.2. docs/releases/1.1.2.md covers the final set: VA2000 1.1.0-2 with its card file, z3660rtg 1.1.2-3 with an int fixed=, xsurf 1.0.0-4, kbootset -46, amix-base 1.0-36, X11R6.3 6.3-11, apkg 0.3.13. Its upgrade notes: X-Surf comes with a second `apkg upgrade`, VA2000 after the reboot, fixed=yes becomes fixed=1; a 1.1.2 medium needs none of these. Known issues: the two shutdown stalls, and data and address space unlimited with the stack at 16 MiB. The 1.1 notes' 16 MiB limits line is corrected in place, dated. The Buddha README names 1.1.2; /LICENSING names amigaux/gcc-cross-amix. Selftest: MT (release/together on the medium) and three l11_admin cases.

## 2026-11-15 — no device node wider than its package (203d3df1)

install.sh loses the 1.0 RTG kit branch and its 0644 /dev/zz9000. No medium reached it; the 1.1 and 1.1.1 images carry the z3660rtg package's 0660 root sys. X11KIT=rtg on a 1.0 install is refused. First boot's probe nodes and S99zen's zen0 get 0600, as their packages ship them. Selftest DN checks every mknod and every chmod of a /dev path against the package's mode.

## 2026-11-15 — the 1.1.1 notes: the CD's installer still says "1.1 install disc"; installer.md on a disk at id 5 (2426515a, 21ec1f22)

The notes say the install CD, the boot floppies and the Z3660 boot disk start 1.1's installer RAM disk unchanged, so three of its messages still say "amigaux 1.1 install disc", and that a 1.1.1 or a 1.1 disc is taken. docs/installer.md says a disk at id 5 is offered as a target unless the CD is there. The entry below for the -2 netinstall images now says its release-neutral messages are in the netinstall images only. Docs only.

## 2026-11-15 — the 1.1.1 notes: when an X-Surf comes up (a9efb2c3)

The notes now say the first-boot dialog offers xsf0 with DHCP (every interface, `* dhcp`) or a static address, and that a card fitted later comes up by DHCP only on a system set up with DHCP, else by a line in /etc/inet/interfaces. Notes only.

## 2026-11-14 — the netinstall images with xsurf 1.0.0-3; the netinstall miniroot names no release (9098a36b..d77a9310)

The netinstall RAM-disk pins move to ni-k30-1.1.1-2 and ni-k46-1.1.1-2 (xsurf 1.0.0-3). In the netinstall images the miniroot's install-disc messages no longer name a release ("an amigaux install disc"), so they stay right at a point release; the CD, floppies and Z3660 disk keep 1.1's RAM disks, whose messages still say "amigaux 1.1 install disc", until new RAM-disk images are built. A selftest keeps them so. The 1.1.1 notes name xsurf 1.0.0-3.

## 2026-11-14 — the version shown comes from media/VERSION (c1dc2497)

The install CD's profiles carry @VERSION@ in the text the installer shows, which tools/build-install-iso.sh fills in from media/VERSION when it stages them, so the 1.1.1 CD says "amigaux 1.1.1 install"; the netinstall disc's LICENSING names the same version. A selftest fails when the profiles, that text, the Buddha images' README or the release notes disagree with media/VERSION.

## 2026-11-14 — the 1.1.1 netinstall: xsurf, buddha, xsf0 (09ea7db9)

The netinstall RAM-disk images are 1.1.1's (ni-k30-1.1.1 be1440fa, ni-k46-1.1.1 2bb885ae, pinned under the amix-distfiles release media-ramdisk-1.1.1), made from the master-line tree with the 1.1.1 installer and DMA table. The netinstall generations carry buddha (root class) and xsurf (boot class, beside z3660eth); the image check also wants /dev/xsf0. The miniroot's network source offers the X-Surf as xsf0, with a static address as for zen0 and aen0.

## 2026-11-14 — 1.1.1: install onto a Buddha or Catweasel Z-II, the X-Surf at first boot, the release set (67e7405a..f39567a2)

The CD, floppy and Z3660-disk boot generations carry the buddha root module, and every installed system gets buddha and xsurf with kbootset -45. The interview names the Buddha and the Catweasel Z-II; the root record names the board by id, and by base when two boards carry the root's key. The first-boot dialog offers an X-Surf (xsf0, xsf1) among the interfaces it finds. media/VERSION is 1.1.1 and names the files (amix-1.1.1-*); the image profiles carry both drivers, with new ones for the Buddha disk images; release notes in docs/releases/1.1.1.md. Known limit noted: a drive alone as slave on the motherboard IDE port is not found. Rows so far, on development-line inputs: installs onto a Buddha on both lines, a lone slave, booting from the floppy pair, and regression installs passing; the rest are still running. The netinstall waits for new RAM-disk images.

## 2026-11-13 — the 2.1 install-media loader, said no wider than known (a4738d45)

The installer, updbootpart and docs/installer.md no longer call the Amix 2.1 install-media boot2 (5ab360b1…) name-based or say it cannot relocate ET_REL kernels. Under Amiberry it boots the stock 2.1 and 2.1c kernels; on metal, with this project's combined kernels, it fired Alert('RELA') (the D245 Guru) before the kernel ran, for a reason not established. Every place that replaces or refuses it still does; comments and docs only.

## 2026-11-10 — the media are a make dist step (7a95a7b..9482884)

media/build.sh builds the install CD, the netinstall CD, both floppy pairs and the Z3660 boot disk from make dist's out/, with MEDIA.txt and SHA256SUMS in out/media. The four RAM-disk images are inputs pinned by sha256 (media/inputs). Built from the 1.1 inputs with the 1.1 epoch, six media are byte-identical to 1.1; the install CD differs only in /install/l11/INPUTS. The test bench's checks, tools and set files stay in the bench repository; amix's tools/release-check does the known-bad search, and tools/lib/ufs.py is the one ufs reader.

## 2026-11-08 — 1.1 notes: network install timing, modadmin and kbootset (5d669ca..d6d9d07)

The 1.1 notes say a network install finishes at the first boot, which fetches the rest of the chosen set and can take over an hour with the full set over the internet; and that the loaded modules are shown with `modadmin -s` and `kbootset status` (there is no kinfo command). The notes are on no medium.

## 2026-11-08 — live netinstall from pkg.amigaux.org/1.1 (e372065..e2623b1)

Netinstall cells can install from the published repository by name (MTX_LIVE=URL): nothing local serves either stage, the live catalog is held to the local copy's md5 and every package of the order is judged against its rows. RETURN keeps pkg.amigaux.org at the first-boot dialog, which asks no address for it; live cells allow 9000 s to the first login prompt (the full set over the internet took 3873 s). Both lines pass live on the final16 media, each box holding catalog d630412a.

## 2026-11-08 — final16's cards on Z3660 CDEB9618, 6 MiB netinstall RAM disks (bdef564..e372065)

The three 1.1 cards carry Z3660 CDEB9618 (sha256 6b4bc2fe…, from MANIFEST-golden-2026-11-06: 28072E28 plus the upload and RX fixes, 100 Mbit default), accepted on the A4000D 10/10 and the A4000T 3/3; the card disks are unchanged and all three card audits pass. The netinstall RAM disks grow to 6 MiB (k46's had 19.9 % free at 5888 KiB, under the 20 % gate); chain-line's CHAIN_NI16=1 runs both 16 MiB netinstalls first; a cell refuses to start while another emulator holds its IPC socket. The 1.1 notes say /dev/audio is new, with three stock defects fixed.

## 2026-11-07 — final16's set: make dist at amix cdf6c05, candidate d630412a (0e0f619)

The set is generated from the proven candidate (lock caeca530): kernels 68030-261106-77 and 68060-261106-66, amix-base 1.0-34, dhcp-client 1.0-9, ftpdfix 2.1-1 (new), libcfix 2.1c-2, APKG 0.3.11 and APKGENG 1.12.10; the netinstall RAM disks at 5888 KiB; the 1.1 release notes gain "Fixed in 1.1" (bugs inherited from 2.1c and present in 1.0) and the TCP close limit.

## 2026-11-07 — 1.1 media rounds final15b to final16 groundwork (c7265f8..5c42f1a)

Media: the build side lives in media/; 1.1 media only; setclk, zenmac and syslogd from the image or the system tree, pinned; make dist's amix-cdboot only; card disks pinned whole; RAM disks normalised (two builds, the same bytes) with the netinstall RAM disk at 5.5 MiB; fixed locale, zone and epoch; every offered set gets its base list; known-bad modules kept off every medium; process words and bench secrets out of tracked text, with a privacy check in run-checks. Installer: swap grows with memory (64 MB below 32 MB, 128 MB from it, at most a quarter of the disk) and warns past what the kernel takes; it names any disk whose boot priority is above the new disk's; files are cleared with a plain redirect; pkgadd runs with stdin closed; TARGET_HBA=auto for universal profiles. First boot and cells: the console hold from rig-run; the prompt reader past marks under the text; libc.so.1, setclk -p and the SSH server checked at first boot; a dotted documentation domain and its FQDN row; swap default and past-bound cells; /dev/audio's node and MTX_AUDIO (aurep2, audioctl2); slot handling, provenance of the emulator binary, and judges that cannot go blind. Release notes: the 16 MiB per-program limits, swap by memory, a disk booting first, two stock libsocket defects, and the tools not yet on the 68040/68060 kernel.

## 2026-11-03 — 1.1 final round: two-stage netinstall, cdfs from make dist, k46-round groundwork (28e352d..8dace4c)

The netinstall works in two stages end to end: the s5 RAM disk has 1024 inodes behind a 20 % room gate, m4 arrives in the first stage (minimal set included), and an order package missing from the repository catalog is refused by name; the bootstore check verifies every package of the order the install ran. cdfs 1.1.0-1 from make dist is on the CD, the network and the k30 image, and the July staging copy is gone; the CD and the repository match both ways. card-audit checks a 1.1 disk's store kernel, card-bootpri the 1.1 boot priorities, and the 1.1 cards are pinned to Z3660 28072E28 (100 Mbit by default). Already in for the k46 round: media built under SOURCE_DATE_EPOCH from the inputs (reproducible ADFs, HDF and ISOs), the installer scripts staged without comments, every on-box mkdir -p guarded (the stage-2 resume could never resume), and a network free-space check from the catalog plus twice the largest datastream. Matrix: A1200 rows, the minimal netinstall from the raw image, cells on the 1 GiB blank's shape, and judges that read whole transcripts.

## 2026-11-02 — the universal 1.1 install CD (2879b23..d7d0602)

- One install CD for every 1.1 machine and both kernel lines (amix-1.1-install.iso), booted from the CD, from the floppy pairs (amix-1.1-boot-k46/-k30-1/-2.adf) or from a Z3660 boot disk (amix-1.1-boot-z3660.hdf). The installer finds the controllers, the CD and the disks at run time; each disk is shown with its controller and what it holds, and the disk is chosen by its id.
- The probe asks each unit once, bounded in time; a controller that does not answer is set aside, and the A3000's onboard SCSI is read without a raw probe.
- A root on any controller boots: the install lays the four-card disk nodes, and every disk-controller driver is in the installed system and on the RAM disk.
- The network install uses the same profiles and runs in two stages: a minimal system from the RAM disk, the rest of the chosen set from the repository at the first boot, with retries and resume.
- Published media carry no addresses and no root password (root is locked until the first-boot dialog sets one); a no to the system-accounts password question is confirmed; the IDE slave is attached only when the CD was found there.
- Images of record ship with empty /tmp and /var/tmp and a zeroed swap slice; release files are plain zips with SHA256SUMS and pass amix's tools/release-check; the repository tree is written by assemble-release.
- Userland from make dist with pinned bytes (amix-base, amixrt, dhcp-client, syslog, heirloom-tar as the system tar, X11R6.3); the A1200's IDE port is recognised.
- Every rm and mv on a variable path is guarded with ${var:?}.

## 2026-11-02 — 1.1 set from make dist; IDE and A4000T targets; test disks; swap in steps (81aabd8..496d7f6)

The 1.1 set takes userland packages from make dist and kspace 055a4cd9 (dist f286c88), with cdfs in every 1.1 profile.
Every rm and mv on a variable path is guarded with "${var:?}". New install targets: A4000 IDE (gayle) and the A4000T
onboard 710, with profiles, rig configs and RAM-disk media; the miniroot looks for the install CD on the IDE slave too.
The interview takes the target's controller from `kbootset cards`; an IDE target's card is the one reporting
mobo:gayle (unit 6, CD unit 5), so one IDE medium serves card 0, 1 and 2 shapes. TARGET_BOOT_BOOTPRI sets the boot
slice's priority (test disks 20). A4000D test disks (d060, d030, emulated x030) and the A4000T disk (t060). Images: swap
added in steps (30 MiB on k30, "all 48 30" on k46), /home 1424 MiB, nbpi=8192 on slices over 512 MiB. Cells: IDE and
A4000T installs, the card-2 IDE acceptance cell l11-ide-c2-k46 (Z3660 + A4091 + IDE), --boot-hdf boots from a Z3660 hdf.
measure-image records an image's first-boot use with a pressure step sized to the box.

## 2026-10-31 — 1.1 is clean installs only; media rd1x / ni17 / fp-rd1x (dad1b57..dca90ae)

The upgrade install is removed (setup.sh's offer, install.sh/l11.sh's capture/restore/put-in-place, S17upgrade,
/var/adm/upgrade, firstboot's FB_UPGRADED branches); INSTALL_UPGRADE other than no is refused; the four upgrade cells
are retired; docs/upgrade-install.md becomes docs/l11-disk.md. New cell l11-k46-reinstall-ia: a fresh install over a
seeded 1.0 disk keeps nothing of it. Media rd1x (ISO 09506d18…), ni17 (c3e61f18…) and fp-rd1x on kern30m -63, kern46m
-52 (freeq guard, quirk 92) and gayle 1.1.0-3 (interrupt I/O), catalog 547d2916; 9/9 cells PASS 10/10. emu_launch
records only its own run's emulator pid.

## 2026-10-30 — the media on kern30m -56; this workspace's amiberry (50797a7..3ac92fb)

The media carry kern30m k30.1.3.261030-56 (kzero, ufs tail zeroing, the sendsig FPU gate; catalog fe2154da): CD rd1u
c1708530, netinstall ni14 bd4bdec5 with raw images ni14-k46 4003cbb1 / ni14-k30 ca311b43, floppy pairs fp-rd1u.
install-matrix runs this workspace's amiberry (exe checked) and holds rig-slot 0; build-l11-inputs takes the dlm
from amix; build-core-tree.sh makes the stock core tree in build/core. Cells l11-rd, l11-rd-fd, l11-ni and l11-nr
PASS 10/10 on k30 (-56) and k46 (-61); rd1t/ni13 and the earlier cell evidence are void.

## 2026-10-30 — ufs is the only target filesystem (37fbe0e..40a09e7)

install.sh refuses s5 and INSTALL_TARGET_PREBUILT; the interview no longer asks the root type; the upgrade reads the
old root as ufs only; the eleven prebuilt matrix cells are retired and the five s5 profiles are ufs. Media re-cut on
fff860dc: CD rd1s e2265a99, netinstall ni12 dca1e001 with raw images ni12-k46 ed288f2f / ni12-k30 fdb0b43c; cells
l11-rd, l11-rd-fd, l11-ni and l11-nr PASS 10/10 on k46 and k30. The frozen 1.0 media are untouched.

## 2026-10-28 — the r6 package staging pins moved from the workspace scratch into the repo's ignored build/pins (`build/` now gitignored); tools/l11-set.conf points there and the set rebuilds identically (media catalog 49180534) (e212ca3)

## 2026-10-28 — the media on the kernel-space record fff860dc (kern30m k30.1.3.261028-22, kern46m k46.1.3.261028-61, kbootset -24, loader-amix -10; dlm 565de49): CD rd1r ee50b436, netinstall ni11 db0e659a with raw images ni11-k46 36fb9b2a / ni11-k30 c86b1c39, floppy pairs fp-rd1r; a4kt710 and paula on the medium, not installed by default. TARGET_HBA names the controller a disk runs on: a4000t maps to KBOOTSET_BOOTDEV mobo:a4000t-710, public-a4000-ide* use gayle, handover-a4000-z3660 z3660scsi. Fixed: netinstall images lacked /install/dmamask, so targets kept 0xFFFFFFFC on any controller (ni10 never promoted). Cells l11-rd, l11-rd-fd, l11-ni and l11-nr PASS 10/10 on k46 and k30; every first boot's loader buffer matches its target's Mask (41a5d12..2b82343)

## 2026-10-28 — each RDB partition's DosEnvec Mask matches its controller's DMA reach, from one table (tools/lib/dmamask.py): Zorro III DMA (a4091, a4092) and the A3000 SDMAC 0x07FFFFFE, 24-bit Zorro II (a2091, a2090) 0x00FFFFFE, the A4000T onboard 53C710, Gayle and the Z3660 piscsi 0xFFFFFFFC, unknown 0x07FFFFFE with a warning; BufMemType 0. Host builders read the Mask back before publishing; on-box author mode re-stamps the PARTs /etc/rdb writes. Cell l11-rd-k30 PASS 10/10 on a re-mastered rd1q (b2391fc)

## 2026-10-28 — the media on the kernel-space record b1f564f4 (kern30m -20, kern46m -51, kbootset -23, modtools -7; dlm e089c2a): CD rd1q c8cf4446, netinstall ni9 37b2fc61 with raw images ni9-k46 92ea1578 / ni9-k30 61be81eb, floppy pairs fp-rd1q. The k30 RAM-disk image carries the kernel package's ufs as a boot-class module; the k46 evidence floppy is ufs. Cells l11-rd, l11-rd-fd, l11-ni and l11-nr on k46 and k30 PASS 10/10 with the firstboot gate; every installed root runs on the ufs module (e36699e..9fbd9d2)

## 2026-10-27 — the first boot's step 4d is `kbootset nodes`; media re-cut on kbootset -22 (catalog 915e09f3): CD rd1p 6024509a, netinstall ni8 cf25c1ff with raw images ni8-k46 8749938d / ni8-k30 01a2a397, floppy pairs fp-rd1p. Cells l11-rd-k46/k30 (rd1p) and l11-ni-k46/k30 (ni8) PASS 10/10 with the firstboot gate (9d719e8..a862a36)

Kernels stay kern30m -17 / kern46m -82 and modtools -6 as rows of record (one change at a time). build-ramdisk-miniroot empties the box's /tmp/rd-add before each push (a stale tree could leak one image's /install and modules into the next; ecb4175).

## 2026-10-27 — rd1o (amix21-install-l11-rd1o.iso, 51 390 464 B, 13:28): the CD regression run on the new scripts that afternoon (cells l11-rd-k46/k30 9/9, first boots E956/E957 PASS), a stage-5 candidate, never promoted

## 2026-10-27 — the A4000D bench root predates firstboot step 4d (a k46.1.0 disk later upgraded to -82); no current medium reproduces it. The install-matrix `firstboot` gate boots the target once and checks the four-card disk nodes. l11-rd-k46/k30 (rd1n) and l11-ni-k46/k30 (ni7) PASS 10/10 (0407da8, cee9568)

## 2026-10-27 — the netinstall extras: zen0 in the miniroot and a raw RDB image per line. ni7 ebf1205d; raw images ni7-k46 b96dd51c / ni7-k30 ebf41c1f. Cells l11-ni-zen-k46/k30, l11-nr-k46/k30 and l11-ni-k46 PASS 9/9 (e669f46..7f65c07)

The miniroot offers zen0 when /dev/zen0 opens (z3660eth as a boot-class module) and aen0 when it answers; with both it asks, zen0 the default. One raw image per line, because the core loads boot modules only from /stand/gen/<booted id>/mod.
install-matrix: ZENNET and RAWBOOT cells, NETBOOT gates on the mirror log; AMIBERRY_BRANCH defaults to amix-v842; build-ramdisk-floppy.sh is 100755.

## 2026-10-27 — the RAM-disk floppy pair in one swap — l11-set on dlm 28fb5a1 (kbootset media puts the image after the root modules); both pairs re-cut, FDBOOT cells 9/9 with one L11 volume request each (ff80490)

The catalog is unchanged; kbootset -20, modtools -6 and gayle 1.1.0-2 are kept as rows of record in tools/l11-rows-record.conf.
New pairs in tmp/2026-10-27-rd1/fp-s505 from the same RAM-disk images; the earlier pairs needed three changes (2, 1, 2).

## 2026-10-27 — the netinstall medium (form B): ni6 888ce1cd, cells l11-ni-k46/k30 9/9, first boots PASS — on the bench (e0daf78..92c605f)

- l11 inputs: the HTTP apkg (apkg-http); the medium's kpkg carries catalog.md5; build-install-iso --four-card (e0daf78).
- installer: the network as the installation source — net_source (static, the catalog gate before any disk write, the link
  rate), three sets with time estimates (standard default), apkg over HTTP one package at a time, kernel space over HTTP (53f02ee).
- build-ramdisk-miniroot --install: the netinstall image's installer (dd1db7a).
- tools/build-netinstall.sh: the boot-only two-line ISO, read back; --mirror-from for the cells' repository snapshot (c8ff393).
- install-matrix: NETBOOT and the cells l11-ni-k46/k30 (92c605f); first boots E964/E965. The installed apkg.conf names the
  canonical repository. Carried to stage 5: the raw RDB image, zen0 in the miniroot, the public-host netinstall.

## 2026-10-27 — install-matrix: FDBOOT and the cells l11-rd-fd-k46/k30 — the RAM-disk floppy pair boots (each L11 volume request followed from the serial port) and installs from the CD; both 9/9 on the loader -9 pairs (39ce8aa)

FDBOOT = a CDBOOT cell whose boot medium is the pair (--fd-pair); rig = the CD-boot config + volume 1 in DF0 at power-on, an
empty DF1 for the evidence floppy, serial captured from before launch. Run dirs work/install-matrix/20261027-l11-rd-fd-k46/-k30.

## 2026-10-27 — build-ramdisk-floppy: the loader of record from the staged loader-amix; the set on catalog 6e60a128 (loader -9); both pairs boot and install from the CD (8ee24ec)

boot1, boot2 and the loader version come from the staged package's /stand/loader and ldrinfo (sha checked). Pairs k46
97ccee45/9a8dd84a, k30 9b711840/a8341eb1 (same rd1m images). Rows E958 (k46) / E959 (k30): three L11 volume changes (2, 1, 2),
the -9 re-read refuses the wrong volume by name, install from rd1m completes, fsck clean, halt pass 2 modules.

## 2026-10-27 — build-ramdisk-miniroot: --net, the netinstall image's network userland; PASS on both lines on the CD path (fefe74e)

aen, slink, ifconfig, route, ping, libnsl/libsocket and the netdir libraries, netconfig, strcf and the inet/TI nodes from the
golden box; /etc/inet/hosts written fresh (localhost only). 4 MiB images (k46 9546e3d3, k30 9639a556); rows E960/E961: aen0 up,
ping by address and by hosts name through libnsl's netdir path. Side result: image at 0x9C00000 (k46, 32 MB) / 0x7C00000 (k30, 64 MB).

## 2026-10-27 — the RAM-disk floppy pair per line (4a95d3e, d72d173); booting them blocked on boot2's L11

tools/lib/ramdisk-media.sh: the RAM-disk media's shared staging (rd1m's tree rebuilds byte-identical). tools/build-ramdisk-floppy.sh
--line k46|k30: the pair via kbootset media --floppy (volume 2 free: k46 583 680 B, k30 782 336 B). Booting the pair (E958/E959):
boot2 v3 prints `L11 insert boot volume 2 of 2` and never takes volume 2 (13 min, no message), on either line; the control
(kerntools' N25b, boot2 v1, the same rig) takes it — a boot2 regression after 6d76671, routed to amix-dlm.

## 2026-10-27 — l11-set: catalog 61181d33 — the stage-4 exit medium rd1m 4e1f81e7 (42b204b)

kbootset -20 (dlm 1da3474, the build= gate ran on both generations), kern46m -82, z3660scsi 1.0.0-2 on the rd1k set; same images.
The CD-boot cells 9/9 and the first boots PASS on both lines (E956 k46 on -82 with z3660scsi 1.0.0-2 as the root module; E957
k30 on -17). The budget measured on real floppy pairs: the RAM-disk profile fits both lines with ~570 KiB (k46) / ~764 KiB
(k30) free on volume 2; each extra MiB of image costs ~200 KB deflated.

## 2026-10-27 — the 1.1 install path end to end: CDBOOT cells l11-rd-k46 / l11-rd-k30 PASS 9/9, first boots PASS (18693e2…ae1437c); rd1k 88d5212a

install-matrix CDBOOT mode (the disc on the A4091 CD, a blank target, an evidence floppy inserted after power-on, the interactive
operator flow with BASE.<line> by kinfo); both cells 9/9 on rd1k (catalog 92da8ce8), the installed disks first-boot to run-level 2
(E956 k46 on -81, E957 k30 on -17). Found and fixed on the way: the interview sized 1.1 disks with the 1.0 boot slice (root [159]
on 200 MB vs install.sh's 105 ceiling) — audit V now covers 1.1; the four-card label "disk e (ced0: card 1, SCSI id 6)"; modadmin -B
once per boot. tools/build-ramdisk-cd.sh is the tracked composer (stages each line, k46 ufs / k30 s5, mkstore -C); build-l11-inputs
builds amix-cdboot and the host apkg. l11-set on 92da8ce8. Note for kerntools: k30 counts illegal=2 at first boot.

## 2026-10-27 — the RAM-disk installer medium boots to the interview on both lines: rd1h 9b7348e3 (bd1baf2, 29c1da8, 1ace7d5)

miniroot: the profile runs /sbin/modadmin -B when present (the miniroot's own init reads no inittab), so the boot-class cdfs
loads. tools/build-ramdisk-miniroot.sh: the 2 MiB RAM-disk root image, s5 on k30 and ufs on k46 (s5 bus-errors on 4 KiB pages),
/sbin resolved inside the image (the stock /sbin → /bin symlink had sent modadmin to the golden box), /dev/kinfo, the boot-class
module copies, gated read-back (modadmin bytes, fakeswap b 19,0, kinfo c 53,0). l11-set: catalog 8e99705e (kern30m -16, kern46m
-81, kbootset -19, a4091 1.0.0-4). E954 (k46) and E955 (k30): `RTH1: root ramdisk (b 20,0) …, swap /dev/fakeswap, rootfstype
ufs|s5`, the install script, cdfs loaded (k46), the CD found, the interview up with BASE.<line>'s target. A full install from the
disc is not yet run. Noise: k30 -16 has cdfs built in (the boot module reports EEXIST); a4091-k30 prints "A4091 slow:" traces.

## 2026-10-27 — setup: one disc, two lines — BASE.k30 / BASE.k46 chosen by the kernel's kinfo line (926067f)

build-install-iso.sh writes /install/profiles/BASE.k30 and BASE.k46 (the first --profile of each line, by INSTALL_CPU); setup.sh
with no argument reads the running kernel's line from /dev/kinfo (KIF1 magic, the C2-1 line long) and picks BASE.<line>, falling
back to BASE (no kinfo, bad magic, no per-line file); a typed profile still overrides. uname -m cannot tell the lines apart.
Four new interview selftest cases. The RAM-disk miniroot gains the /dev/kinfo node (c 53 0); disc rd1c 578e05f3 carries it.

## 2026-10-27 — the 1.1 set moves to the RAM-disk medium's inputs, catalog cdcbff84 (ee1ca6d)

l11-set.conf: dlm 9079989, apkg abfaaac, APKG 0.3.3, APKGENG 1.12.4 (new `apkgeng-pkg` item), kbootset -18, loader-amix -8,
kern30m -14, kern46m -79, modtools -6, zeth/monsw/zrtg, ramdisk, z3660scsi, a4091 1.0.0-3, gayle, cdfs, dlmkit -11. The k46
profiles install z3660scsi as a root-class module (kern46m -79 has no static Z3660 SCSI); the bootstore gate checks a root-class
store member (crc32/sha256, lsstore, kbootset check). Floppy-booted disk-rooted cells l11-k30/l11-k46 9/9; first boots E952
(k46: z3660scsi root loaded) and E953 (k30: rooted on the WD) PASS; C4-1's §4d d1→c1x swap ran live (sdcards=4). Next: the
2 MiB s5 miniroot per line, then the CD-booted RAM-disk-rooted cell.

## 2026-10-27 — the interview offers the upgrade install (37422a4)

On a 1.1 medium a chosen disk that holds Amix (slice 1 UNIX_Root + slice 2 UNIX_Swap; 1.1 by the store magic, s4 by UNIX_Data)
gets 1) upgrade 2) erase and install afresh 3) stop (default 1), with what is kept and not kept and /home's size measured on the
old root (LOST when it exceeds the swap slice less 1 MiB); an upgrade asks no sizes and keeps the old configuration (no dialog).
Cell l11-k46-upg-ia PASS 9/9 through the interview; selftests cover the offer's four shapes.

## 2026-10-27 — the upgrade install's survivors (74abe1f)

The installer puts the saved configuration in place at the end of the install (from the archive's own cpio entries) and checks
every file's sum on the new root; FB_UPGRADED=y makes the first boot leave them alone (S17upgrade is a guard; no dialog on an
upgrade). The dialog's choices in package-owned files (syslog, A2024, keymap, X colour, Netnews) are kept as states and set again;
firstboot.conf kept as .prev. Password aging survives only behind setclk's plausibility gate, else cleared with a console line.
Cells l11-k46-512 and l11-k46-upg11 (1.1 → 1.1, s4 kept) added; all four upgrade cells 9/9; first boots E948/E949/E950 PASS as the
old box. Spec 40 §7 text proposed to amix-dlm.

## 2026-10-26 — public-a3000-060-wd-r6 and cell a3000-060-img: a pre-installed 1.0.1 image for an A3000 + 68060 (519d9f6) — not published

The r7 KD060-Z (68060-261021-80) rooted on the onboard WD at id 6 (c6d0s1), the standard set (17 packages, m4 for syslogd)
and the RTG X11 kit for a ZZ9000 in Zorro II mode; the first-boot dialog armed, root without a password until the dialog
sets one. Mastered with the HEAD installer on the r7 pins (carries cfcdb6a and d384553). Install cell PASS 9/9; a copy
booted on an emulated A3000/ECS + 68060 + ZZ9000_Z2 through firstboot to login and OpenLook on the RTG. Image
amix-1.0.1-a3000-060-wd.img 1,048,576,000 B sha256 74a1a00f, README and evidence in tmp/2026-10-26-a3000-060-image/.
Finding: the 060 kernels' the card-order change registers the WD only on ECS, never under AGA. Not run on real hardware.

## 2026-10-26 — C4-1, the installer's half of the four-card sd contract (f526af4, d384553, e989926)

Controller numbers c0–cf and c10–c1f (minor bit 7 for cards 2–3), host ids unit 7 of each card, the 1.1 root record's unit
N mod 8 (a real bug once the WD is ced0); a four-card kernel (its sidecar's sdcards=4, read by l11.sh) has its first boot
swap core's 256 d1 nodes for the c10–c1f nodes (removef per id / installf, pkgchk core quiet; proven on the real 2.1 sh);
the first boot names the root as the running kernel does (`/etc/devnm /`), so vfstab, swap and the atdevs gate follow the
kernel; ROOT_RECORD_DISK stays card 0 and says why; a CD-boot 1.1 disc under a four-card install kernel gets the class-order
names appended to its staged profiles (tools/sdnames.py reads sdcards from a datastream, a sidecar or a chain MANIFEST.json;
SD_BOARDS/CD_HBA in the six 1.1 profiles). Regression on that set PASS both lines.

## 2026-10-26 — the first stage-4 media of record (0c3cc9f) — not published before 1.1

tools/l11-set.conf moves to the current set, every row the live catalog's (9e143d53): amix-dlm 4b7eb3d, kernel-k30-m -04 /
kernel-k46-m -61, loader-amix -6, kbootset -15, modtools -6, z3660eth -5, monsw -2, dlmkit -5, z3660rtg 1.1.0-1,
the m4 package, APKG 0.3.2, the syslog unit fixes. Media (tmp/2026-10-26-s4-55): install ISOs k30 992e6811, k46 6eeccf55;
CD-boot discs k30 8c9c5003, k46 8062eba5 (part 3's recipe, no --bootdev). Four cells PASS 9/9 (syslog unit 4/4); first boots
on all four disks: syslogd up, conslogging 1, the namelist bound, a kernel line after S70 filed in /var/log/bus-errors.

## 2026-10-26 — 1.1 media: the m4 package, not Cdev, carries syslogd's m4 (5be4268)

The base carries the stock-derived m4 package (amix-packagemanager b70500c) instead of the whole of Cdev for
/usr/ccs/bin/m4 (ISO −10.3 MB, root −10.2 MB against the Cdev form; +28 KB against no m4); install.sh takes m4 or Cdev in a
1.1 order and dies with neither; l11-set.conf gains a `stock-pkg` item (copied into staging, recorded with its sha256 in
INPUTS); the RTG set's superseded kbootset -14, z3660eth -2 and monsw -1 kept as rows of record. One cell per line PASS
9/9; first boots file kernel lines in /var/log/bus-errors on both lines (E937/E938).

## 2026-10-26 — 1.1 media: syslogd now files kernel and system messages (55d8e15)

The 2.1c syslogd reads /etc/syslog.conf through /usr/ccs/bin/m4 (stock Cdev) and filed nothing without it; every 1.1 medium
now installs Cdev (+10.4 MB on the disc, +10.3 MB installed), install.sh refuses a 1.1 order without it, and the bootstore
gate checks m4 and the conf rows ("the syslog unit"). Proven on both lines: after S70 a kernel line lands in
/var/log/bus-errors and on the console in syslogd's format. 1.0: standard/full/developer/x11 carry Cdev; minimal and
060-minimal do not (unchanged). Proposed for the packagemanager: m4 as a package of its own (23 KB, no compiler forced).

## 2026-10-26 — the RTG medium: RTG-kit 1.1 profiles and cells; booting the install CD (0f73c0b..02fe6c4)

RTG-kit 1.1 profiles (bench-a4000-z3660-060-cd-l11-rtg, bench-a3000-a4091-l11-rtg) and matrix cells l11-k46-rtg / l11-k30-rtg:
z3660eth, monsw and z3660rtg 1.1.0-1 composed into the pristine generation with the X stack (Xcore, Xbasic, olcore) and the
RTG kit (/opt/amix/bin/{Xzz9000,startx-rtg,rtg-kbdback,zz9k_monsw}, /dev/zz9000 c 49 0); the l11 set takes rows of record
for superseded packages (tools/l11-rows-record.conf). Test disks tmp/2026-10-26-s3-45 (l11-k46-rtg.hdf ecebd6f6, l11-k30-rtg
86ae863a), both cells PASS 9/9; first boots: syslogd up, conslogging 1, `modadmin -l z3660rtg` loads with monsw as its
dependency on k46, -L captures the driver's lines. Docs: booting the 1.1 install CD — the installed disk boots first.

## 2026-10-26 — the module-kernel media of record; the syslog unit trusts its pid file only for a running syslogd (513b9c4, cfcdb6a)

Media of record (tmp/2026-10-26-s3-31, SHA256SUMS fff4fd0d): amix21-install-l11-k30-s3-31.iso 98a88d43, -k46- 5ed3bbea;
set = dlm c6ad5bd, packagemanager 124c329, kbootset -14, modtools -5, loader-amix -5, kern30m/kern46m, z3660eth -2,
monsw -1, dlmkit -3, APKG 0.3.2; catalog rows = amix-packages' (3305d908). Four cells PASS 9/9; the record disks' first
boots run syslogd on every boot (pid margin zero: the stale file said 87 and syslogd got 87). The syslog unit (cfcdb6a,
after the record build; rides the next cut): start trusts /etc/syslog.pid only when `ps -p` shows a syslogd, else removes
it and starts; stop kills only a syslogd and removes the file; proven on both lines' real 2.1 sh (seven cases).

## 2026-10-21 … 2026-10-26 — r7 (1.0.1) pins and the 1.1 media with kernel modules (d180fcf..513b9c4)

r7: profiles repointed to the cut r7 kernels, cards and configs pinned (Z3660.bin 9994961A), the 1.0.1 ISOs named, notes
draft with credits. 1.1 (S2/S3 of the module campaign): the 1.1 disk layout with the kernel package and the kbootset store,
upgrade install of an installed disk (incl. the k46 line), kbootset retry and create --force (C2-4 v5/v6), updbootpart shim
and kbootset in the repair menu, mark-good from the last rc2 script, kernel-space records by pkginst (C2-2 v4), kbootset and
loader-amix as apkg packages, APKG 0.3.0 → 0.3.2 installed and gated; build-iso --cd-boot masters the A4091/A4092 bootable
CD; build-l11-inputs reads the media set from tools/l11-set.conf and says whether a CD boot tree exists. The 1.1 media
carry kernel modules — the module kernel, modtools -5 and the module packages (z3660eth, monsw) in one apkg transaction, the
dlm inittab line checked, modules composed into the pristine generation, the stale /stand/unix removed and S01kbnamelist laid
(C2-4 v9 §12), S99zen for the z3660eth module; the bootstore gate checks modules, inittab, S99zen (bench address mapped) and
the namelist; set = kbootset -14, modtools -5, loader-amix -5, kern30m/kern46m, zeth, monsw, dlmkit -3; four s3dry2 cells PASS.

## 2026-10-14 — the 68060 matrix cells are an emulated LC060 (f1871f5)

docs/installer.md defines the 060 cells as no FPU plus trapping of unimplemented integer instructions, proven live in the
guest, and why it matters for the add-on packages.

## 1.0 — 2026-10-13 (initial public release)

The source of the amigaux 1.0 install media for Amiga UNIX (Amix) 2.1, release candidate r6e (accepted
2026-10-11). The bytes and the evidence they were accepted on: `docs/releases/1.0.md`. What users see:
`docs/release-notes-amigaux-1.0.md`.

- **Media builders:** the K1 SD card for a Z3660 with a real 68060 (installers, a ready-installed RTG desktop, a
  blank target); the 060 install CDs (the system on the Z3660 SD card, or on a disk behind an A4092); the classic
  68030 kit (boot floppy, root floppy, install CD); the full-set discs; empty target disks; emulator configs for an
  A3000 and an A4000/030 (`configs/public/`).
- **Installer:** a profile-driven driver (`src/installer/install.sh`) behind the stock-style interview
  (`src/installer/setup.sh`); package sets standard (17 packages) and everything (30); the target disk chosen at
  install; a 10 MiB boot slice at the end of the disk; the swap slice added before mkfs; a first-boot dialog for
  name, network, time zone, package repository and passwords. Package engine APKGENG 1.12.3 and APKG 0.2.3.
- **Kernels on the media:** one per driver family (KD060-Z, KD060-ZA, KD060-ZA-CD, K030-U, K030-U-FD), from the
  amix-kerntools build. The root follows the disk the machine booted from.
- **Checks:** `tools/run-checks.sh`, `tools/installer-selftest.py`, `tools/install-matrix.sh` (unattended installs
  in Amiberry, gated on attested installed-tree digests), `tools/card-audit.py`.
- **Bench network:** profiles and configs name the bench with documentation addresses (RFC 5737) and `example.net`;
  a bench maps them to its own values in `bench/local.env` (template `bench/local.env.example`).
- **RTG kit:** the published amix-z3660rtg x11 kit (KIT.sha256 `afd7068c`: startx-rtg `5ec6a2fa`, xinitrc-rtg
  `8f867980`) differs from the files on the 1.0 media (KIT.sha256 `8beaa7bf`: startx-rtg `e948dbf4`, xinitrc-rtg
  `69f6b68c`) in comments only.

Developed since 2026-06-22 in a private repository; commit ids in the docs refer to that history. The public
history starts here.
