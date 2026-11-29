# amigaux — release notes draft: the ZZ9000's ethernet on the media

> **Status: draft.** No version is named yet. This page is renamed for its release when the
> release is named.

The install media and the ready installed disk images carry the driver for the MNT ZZ9000's
ethernet, so a fresh install on a machine whose only network card is a ZZ9000 comes up with
the network working.

## The installer and the media

- **The driver on every installed system.** The install CD, the boot floppies, the Z3660 boot
  disk and the ready images install `zz9knet-k30` or `zz9knet-k46` (version 1.0.0-1) for their
  kernel line beside the other drivers, with kbootset 1.1.0.261128-47, the first that knows
  the driver's character major (57). The module loads at start-up only when a ZZ9000 is
  present, so a machine without one spends nothing on it. The interface is `zzn0` (`zzn1` for
  a second card); the page is zz9knet(7).
- **The first-boot dialog offers zzn0** like the other cards: DHCP on every interface, or a
  static address on the interface chosen.
- **Its station address.** Every ZZ9000 starts with the same station address,
  68:82:f2:00:01:00, so with more than one on a network all but one need their own. When the
  dialog finds zzn0 it asks for zzn0's address before the DHCP question: RETURN keeps the
  card's own, or type one such as `02:66:01:00:00:03`. A new address takes effect from the
  next start; the first boot still uses the card's. To change it later: `param mac=...` in
  `/etc/conf/modreg.local.d/zz9knet`, then `kbootset build` and `kbootset commit`.
- **A machine without a ZZ9000** is asked nothing new. The line shown when no network card is
  found now names the ZZ9000 among the cards supported.

## Not in this release

- **Installing over the network through a ZZ9000.** The network installer's RAM disk does not
  carry the driver; a network install needs one of the other cards.

## Tested

- **ZZ9000:** in emulation only, never on a real card. A CD install with a ZZ9000 as the only
  network card, on the 68040/68060 and on the 68030 line, came up with zzn0 working (pings
  and ftp to the host); a CD install without a ZZ9000 on both lines behaved as before; a ready
  image of each line booted. What a real card may still do differently is listed in the
  driver's README (kernel/drivers/zz9knet).
