# Changelog — kernel/drivers/zz9knet

## 2026-11-28 — zz9knet 1.0.0-1: MNT ZZ9000 ethernet (23aed93e, 29173e35)

A new module for the ZZ9000's ethernet, Zorro II and III, both lines: character major 57, interface zzn0 (zzn1), packages zz9knet-k30/-k46 1.0.0-1 with kbootset floor 1.1.0.261128-47. Polled by default; intr=6 or intr=2 after a self-test, with a guard against a card on the other line; mac= and mac1= (every card starts at 68:82:f2:00:01:00). Frames are taken only when the serial moved forward 1..32767, and a watchdog releases a window that does not move. Host test 185 checks; 15 rows in emulation pass (ping, ftp and a 30-minute soak on k30 and k46; INT2, INT6, polled; Z3660 + ZZ9000; X on the card). Emulation only, never on a real card.
