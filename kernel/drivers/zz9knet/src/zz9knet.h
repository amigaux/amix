#ifndef _ZZ9KNET_H
#define _ZZ9KNET_H
/*
 * zz9knet.h -- the driver's own definitions: the card's ethernet registers
 * and windows, the per-board state, and the entry points of its two parts.
 *
 *   zz9knet.c   STREAMS/DLPI, the module's load/unload/halt, the interrupt
 *               handlers and their self-tests, the tick
 *   zk_board.c  the card: finding and mapping it, its registers, receive
 *               (the window, the serial rule, the watchdog) and transmit
 *
 * The card's behaviour is in docs/facts.md, with its sources.
 *
 * Copyright (c) 2026 Jussi Alanärä.  MIT licence, see LICENSE.
 */

#include "zz9knetuser.h"

#define ZK_MAXBOARDS	2	/* units 0 and 1, as the RTG side numbers ZZ9000s */
#define ZK_MAXDEV	5	/* streams per board */

/* AutoConfig: MNT, the ZZ9000 as a Zorro II (3) and as a Zorro III (4) board */
#define ZK_ID_Z2	0x6d6e0003UL
#define ZK_ID_Z3	0x6d6e0004UL

/*
 * The card, from the board's base (docs/facts.md F1-F2).  The registers are
 * 16 bits wide; everything the driver touches lies in the first 64 KiB.
 */
#define ZK_MAP_BYTES	0x10000
#define ZK_REG_CONFIG	0x04	/* W: bit 3 clear: bit 0 = ethernet interrupt enable
				 * (0 also clears a pending one); R: bit 0 pending */
#define ZK_REG_ETH_TX	0x80	/* W: length, sends the TX window; R: result, 0 = sent */
#define ZK_REG_ETH_RX	0x82	/* W: the serial of the frame shown releases it */
#define ZK_REG_MAC_HI	0x84	/* MAC bytes 0-1 */
#define ZK_REG_MAC_MID	0x86	/* MAC bytes 2-3 */
#define ZK_REG_MAC_LO	0x88	/* MAC bytes 4-5; a write applies the address */
#define ZK_REG_ETH_CFG	0x8A	/* R, the 2.8 line: capabilities and link; MNT: reads 0 */
#define ZK_REG_FW	0xC0	/* firmware version, major << 8 | minor */
#define ZK_RX_WIN	0x2000	/* the frame shown: length, serial, the frame */
#define ZK_TX_WIN	0x8000	/* the frame to send */
#define ZK_TX_WIN_BYTES	0x2000

#define ZK_CONFIG_OFF	0	/* interrupt off, any pending one cleared */
#define ZK_CONFIG_ON	1	/* interrupt on */
#define ZK_PENDING	1	/* CONFIG read: ethernet interrupt pending */

/*
 * The two firmware lines (docs/facts.md F12): MNT's own, whose window shows
 * an older frame again once its backlog empties, and the 2.8 line
 * (BlitterStudio 2.8.0 and later), which clears a slot once it is released.
 */
#define ZK_FW_LINE28	0x0208	/* the first firmware of the 2.8 line */
#define ZK_CAP_MCAST	0x0001	/* ETH_CFG: multicast hash; every 2.8-line firmware sets it */
#define ZK_CAP_LINK	0x0002	/* ETH_CFG: bit 8 is the link (2.8.1 and later) */
#define ZK_LINK_READY	0x0100	/* ETH_CFG: the link has come up since power-on */
#define ZK_LEN_OFFSET2	0x8000	/* the length word, the 2.8 line: the frame starts 2 bytes later */

/* ethernet framing */
#define ZK_ETHERADDRL	6
#define ZK_ETHERHDR	14
#define ZK_ETHERMTU	1500
#define ZK_ETHERMIN	60	/* shortest frame sent, without CRC */
#define ZK_ETHERMAX	1518	/* the longest frame the card shows */

#define ZK_HIWAT	(1024 * 5)
#define ZK_LOWAT	(2 * ZK_HIWAT / 3)

/* the receive rule and the watchdog (zk_board.c) */
#define ZK_SERIAL_AHEAD	32767	/* a frame is new when its serial is 1..this ahead */
#define ZK_RX_FRAMES	40	/* frames per drain, a bound on the time at IPL 4 (the card holds 32 or 128) */
#define ZK_NUDGE_TICKS	HZ	/* no frame taken this long and one showing: release it */
#define ZK_EMPTY_CLAIMS	3	/* interrupts in a row with no new frame: release */
#define ZK_RESYNC_TICKS	2	/* the 2.8 line: a frame behind the rule shown this long is taken */
#define ZK_LINK_TICKS	HZ	/* how often the link is read, where the card has it */
#define ZK_STUCK_TICKS	3	/* ticks a new frame waits with no claim: polled */
#define ZK_SELFTEST_US	20000	/* the interrupt self-test's wait */
#define ZK_WRONG_SEEN	8	/* sightings in a row on the other line: the card uses it */

/* how the board was mapped */
#define ZK_MAP_NONE	0
#define ZK_MAP_IDENT	1	/* k30, below VSECT1: the identity */
#define ZK_MAP_SPT	2	/* k30, at or above VSECT1: sptalloc */
#define ZK_MAP_KV	3	/* k46: dev_kvmap, non-cacheable serialised */

/* one open stream */
typedef struct
{
    queue_t		*q;		/* read queue; 0 = slot free */
    int			state;		/* DL_UNBOUND or DL_IDLE */
    int			board;
    unsigned short	sap;		/* the bound ethertype */
} zk_stream_t;

typedef struct zk_board
{
    int			unit;		/* zznN */
    unsigned long	phys;
    volatile unsigned char *va;
    int			map_how;	/* ZK_MAP_* */
    int			wide;		/* Zorro III: frames by longwords */
    int			clears;		/* the 2.8 line: a released slot reads empty */
    unsigned int	caps;		/* ETH_CFG at load, the capability bits */
    int			present;
    int			running;
    unsigned char	mac[ZK_ETHERADDRL];

    /* receive */
    unsigned short	last;		/* serial of the frame taken last */
    int			primed;		/* last is a serial the card showed */
    int			quiet;		/* ticks since a frame was taken or released */
    int			empty;		/* interrupts in a row that found nothing new */
    int			held;		/* the 2.8 line: a frame behind the rule showing, since held_at */
    unsigned int	held_len, held_serial;
    long		held_at;
    int			link_ticks;

    /* interrupts */
    int			intr;		/* ZZ9KNET_MODE_*: what runs */
    int			at2, at6;	/* on the level-2 / level-6 chain */
    volatile int	int_on;		/* the card's interrupt is enabled */
    volatile int	int_pending;	/* level 6 took one: level 2 drains */
    volatile int	test2, test6;	/* the self-test's flags */
    volatile int	wrong_seen;	/* pending seen on the other line, in a row */
    int			stuck;		/* ticks a new frame waited with no claim */
    unsigned int	last_claims;
    int			ifs_on;

    zk_stream_t		s[ZK_MAXDEV];
    zz9knet_status_t	st;
    struct ifstats	ifs;
} zk_board_t;

extern zk_board_t	zk_board[];
extern int		zk_nboards;

/* zk_board.c */
extern void	zk_udelay();		/* (us) */
extern int	zk_find_boards();	/* () -> boards found and set up */
extern void	zk_set_line();		/* (b, line): ZZ9KNET_LINE_* */
extern int	zk_link();		/* (b) -> 1 when the link state changed */
extern void	zk_unmap();		/* (b) */
extern int	zk_mac_parse();		/* (text, mac) -> 1 = an address, 0 = "card"/absent, -1 = bad */
extern void	zk_mac_apply();		/* (b, mac) */
extern void	zk_config();		/* (b, value) */
extern int	zk_pending();		/* (b) -> the card's interrupt is pending */
extern int	zk_frame_waiting();	/* (b) -> a new frame shows */
extern int	zk_showing_old();	/* (b) -> a frame shows that is not new */
extern int	zk_drain();		/* (b) -> frames taken */
extern void	zk_nudge();		/* (b): release the frame shown, resync when the window moves */
extern int	zk_send();		/* (b, buf, len) -> 1 = the card said sent */
extern void	zk_start();		/* (b): the receive state from the card's window */

/* zz9knet.c: what the board part calls back */
extern void	zk_deliver();		/* (b, frame, len) */

#endif /* _ZZ9KNET_H */
