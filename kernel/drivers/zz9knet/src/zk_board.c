/*
 * zk_board.c -- the MNT ZZ9000's ethernet: finding and mapping the card,
 * its registers, the receive window and transmit.
 *
 * The card's behaviour is in docs/facts.md, with the sources it was read
 * from.  Nothing here is copied from them: this file is written from those
 * facts, in the structure of this repository's own xsurf and z3660eth
 * drivers.
 *
 * MAPPING.  The first 64 KiB of the board (registers and both frame
 * windows), as each kernel line maps a board window:
 *   k46  dev_kvmap(phys, bytes, 0x40, 1): non-cacheable serialised;
 *   k30  the identity below VSECT1 (Zorro II space), else sptalloc().  The
 *        k30 kernel runs with the 68030 data cache disabled in supervisor
 *        mode, so neither mapping is data-cached.
 *
 * RECEIVE.  The card shows one frame at a time at ZK_RX_WIN: a 16-bit
 * length, a 16-bit serial, the frame.  Any write to ZK_REG_ETH_RX releases
 * it and shows the next.  The serial counts every frame the card received,
 * also those it dropped with its backlog full, and the card does not clear
 * the window when its backlog empties: the window then shows an older frame
 * again.  So a frame is new only when its serial is 1..ZK_SERIAL_AHEAD
 * ahead of the one taken last; anything else (the same serial, an older
 * one, an empty window) is not taken.
 *
 * THE WATCHDOG.  A window whose frame is not new while the card still holds
 * frames would stop receive for good: the card shows the next frame only
 * after a release.  The driver cannot read the card's backlog, so it
 * releases (a "nudge") when it has taken nothing for ZK_NUDGE_TICKS and the
 * window is not empty, and when ZK_EMPTY_CLAIMS interrupts in a row found
 * nothing new (the card interrupts only while it holds frames).  With the
 * backlog empty a release does nothing on the card.  When a nudge moves the
 * window to a frame the serial rule would not take, that frame is taken
 * anyway: the card has just shown it, so it is unread (a resync).
 *
 * Context: every entry point but zk_find_boards, zk_unmap and zk_mac_parse
 * runs at IPL 4 (splzk(), zz9knet.c), or in the level-6 handler (zk_config
 * and zk_pending only).
 *
 * Copyright (c) 2026 Jussi Alanärä.  MIT licence, see LICENSE.
 */
#include "zzk.h"
#include "zz9knet.h"

#ifdef ZK_HOSTTEST
extern unsigned int	host_rd16(), host_rd32();
extern void		host_wr16(), host_wr32();
#define RD16(b, o)	host_rd16((b), (unsigned long)(o))
#define RD32(b, o)	host_rd32((b), (unsigned long)(o))
#define WR16(b, o, v)	host_wr16((b), (unsigned long)(o), (unsigned int)(v))
#define WR32(b, o, v)	host_wr32((b), (unsigned long)(o), (unsigned long)(v))
#else
#define RD16(b, o)	(*(volatile unsigned short *)((b)->va + (o)))
#define RD32(b, o)	(*(volatile zk_u32 *)((b)->va + (o)))
#define WR16(b, o, v)	(*(volatile unsigned short *)((b)->va + (o)) = (unsigned short)(v))
#define WR32(b, o, v)	(*(volatile zk_u32 *)((b)->va + (o)) = (zk_u32)(v))
#endif

/* the frame taken; longwords, so the window is read by aligned longwords */
static zk_u32 zk_rxbuf[(ZK_ETHERMAX + 3) / 4 + 1];

#ifndef ZK_HOSTTEST
/*
 * A delay in microseconds that does not scale with the CPU: every access to
 * a CIA waits for the E clock (709-716 kHz, at least 1.4 us).  One read of
 * CIA-A's port A per microsecond waits at least `us' microseconds and at
 * most about twice that.  Port A has no read side effects.
 */
#define ZK_CIA_PRA	((volatile unsigned char *)phystokv(0xBFE001))
static volatile unsigned char zk_cia_sink;

void
zk_udelay(us)
long us;
{
    volatile unsigned char *p = ZK_CIA_PRA;

    while (us-- > 0)
	zk_cia_sink = *p;
}
#endif

/* ------------------------------------------------------------------------
 * registers
 * --------------------------------------------------------------------- */

/* the ethernet interrupt: ZK_CONFIG_ON or ZK_CONFIG_OFF (which also clears it) */
void
zk_config(b, v)
zk_board_t *b;
int v;
{
    WR16(b, ZK_REG_CONFIG, v);
}

int
zk_pending(b)
zk_board_t *b;
{
    return (RD16(b, ZK_REG_CONFIG) & ZK_PENDING) != 0;
}

static void
zk_mac_read(b, mac)
zk_board_t *b;
unsigned char *mac;
{
    unsigned int w;

    w = RD16(b, ZK_REG_MAC_HI);
    mac[0] = (w >> 8) & 0xff;
    mac[1] = w & 0xff;
    w = RD16(b, ZK_REG_MAC_MID);
    mac[2] = (w >> 8) & 0xff;
    mac[3] = w & 0xff;
    w = RD16(b, ZK_REG_MAC_LO);
    mac[4] = (w >> 8) & 0xff;
    mac[5] = w & 0xff;
}

/*
 * Give the card a station address: the first two words twice each, as the
 * maker's own driver does (docs/facts.md F10), then the last, which applies
 * it.  Read back into the status record.
 */
void
zk_mac_apply(b, mac)
zk_board_t *b;
unsigned char *mac;
{
    unsigned char back[ZK_ETHERADDRL];

    WR16(b, ZK_REG_MAC_HI, (mac[0] << 8) | mac[1]);
    WR16(b, ZK_REG_MAC_HI, (mac[0] << 8) | mac[1]);
    WR16(b, ZK_REG_MAC_MID, (mac[2] << 8) | mac[3]);
    WR16(b, ZK_REG_MAC_MID, (mac[2] << 8) | mac[3]);
    WR16(b, ZK_REG_MAC_LO, (mac[4] << 8) | mac[5]);
    zk_mac_read(b, back);
    b->st.mac_readback = bcmp((char *)back, (char *)mac, ZK_ETHERADDRL) == 0;
    bcopy((caddr_t)mac, (caddr_t)b->mac, ZK_ETHERADDRL);
}

static int
zk_hexdigit(c)
int c;
{
    if (c >= '0' && c <= '9')
	return c - '0';
    if (c >= 'a' && c <= 'f')
	return c - 'a' + 10;
    if (c >= 'A' && c <= 'F')
	return c - 'A' + 10;
    return -1;
}

/*
 * The module parameter mac: six two-digit hex bytes separated by ':' or '-'
 * (02:66:01:00:00:03).  1 with the address in `mac', 0 for "card" or no
 * text (keep the card's own), -1 for anything else, a group address among
 * it (the low bit of the first byte set) or all zeros.
 */
int
zk_mac_parse(text, mac)
char *text;
unsigned char *mac;
{
    int i, h, l, any = 0;

    if (text == 0 || *text == 0 ||
	(text[0] == 'c' && text[1] == 'a' && text[2] == 'r' && text[3] == 'd' && text[4] == 0))
	return 0;
    for (i = 0; i < ZK_ETHERADDRL; i++) {
	if ((h = zk_hexdigit(text[0])) < 0 || (l = zk_hexdigit(text[1])) < 0)
	    return -1;
	mac[i] = (h << 4) | l;
	any |= mac[i];
	text += 2;
	if (i < ZK_ETHERADDRL - 1) {
	    if (*text != ':' && *text != '-')
		return -1;
	    text++;
	}
    }
    if (*text != 0 || (mac[0] & 1) || any == 0)
	return -1;
    return 1;
}

/* ------------------------------------------------------------------------
 * receive
 * --------------------------------------------------------------------- */

static void
zk_head(b, len, serial)
zk_board_t *b;
unsigned int *len, *serial;
{
    *len = RD16(b, ZK_RX_WIN);
    *serial = RD16(b, ZK_RX_WIN + 2) & 0xffff;
}

/* the serial rule: 1..ZK_SERIAL_AHEAD ahead of the frame taken last */
static int
zk_is_new(b, len, serial)
zk_board_t *b;
unsigned int len, serial;
{
    unsigned int d = (serial - b->last) & 0xffff;

    if (len == 0)
	return 0;
    if (!b->primed)			/* the first frame after an empty window */
	return 1;
    return d >= 1 && d <= ZK_SERIAL_AHEAD;
}

int
zk_frame_waiting(b)
zk_board_t *b;
{
    unsigned int len, serial;

    zk_head(b, &len, &serial);
    return zk_is_new(b, len, serial);
}

/* the window shows a frame, and it is not new: what the watchdog releases */
int
zk_showing_old(b)
zk_board_t *b;
{
    unsigned int len, serial;

    zk_head(b, &len, &serial);
    return len != 0 && !zk_is_new(b, len, serial);
}

/* `len' bytes of the frame shown, into zk_rxbuf: longwords on Zorro III, words on Zorro II */
static void
zk_copy_in(b, len)
zk_board_t *b;
unsigned int len;
{
    unsigned long off = ZK_RX_WIN + 4;
    unsigned int i, n, w;
    unsigned short *h;

    if (b->wide) {
	n = (len + 3) / 4;
	for (i = 0; i < n; i++, off += 4)
	    zk_rxbuf[i] = RD32(b, off);
	return;
    }
    h = (unsigned short *)zk_rxbuf;
    n = (len + 1) / 2;
    for (i = 0; i < n; i++, off += 2) {
	w = RD16(b, off);
	h[i] = (unsigned short)w;
    }
}

/*
 * Take every new frame the card shows, up to ZK_RX_FRAMES: each delivered
 * (zz9knet.c) or, at a length outside 14..1518, counted and released
 * unread.  Returns the frames taken.
 */
int
zk_drain(b)
zk_board_t *b;
{
    unsigned int len, serial, d;
    int n;

    for (n = 0; n < ZK_RX_FRAMES; n++) {
	zk_head(b, &len, &serial);
	if (!zk_is_new(b, len, serial))
	    break;
	d = (serial - b->last) & 0xffff;
	if (b->primed)
	    b->st.rx_gap += d - 1;
	b->primed = 1;
	if (len < ZK_ETHERHDR || len > ZK_ETHERMAX) {
	    b->st.rx_bad_size++;
	    b->ifs.ifs_ierrors++;
	} else {
	    zk_copy_in(b, len);
	    b->st.rx_frames++;
	    b->ifs.ifs_ipackets++;
	}
	b->last = (unsigned short)serial;
	b->st.rx_last_serial = serial;
	WR16(b, ZK_REG_ETH_RX, 1);
	if (len >= ZK_ETHERHDR && len <= ZK_ETHERMAX)
	    zk_deliver(b, (unsigned char *)zk_rxbuf, (int)len);
    }
    if (n) {
	b->quiet = 0;
	b->empty = 0;
    }
    return n;
}

/*
 * The watchdog's release (see the top of this file): the frame shown is
 * released whatever it is.  When the window then shows another frame that
 * the serial rule would not take, it is unread all the same: the serial
 * rule restarts from it.
 */
void
zk_nudge(b)
zk_board_t *b;
{
    unsigned int len0, ser0, len, serial;

    zk_head(b, &len0, &ser0);
    WR16(b, ZK_REG_ETH_RX, 1);
    b->st.rx_nudges++;
    b->quiet = 0;
    b->empty = 0;
    zk_head(b, &len, &serial);
    if (len != 0 && (serial != ser0 || len != len0) && !zk_is_new(b, len, serial)) {
	b->last = (unsigned short)(serial - 1);
	b->primed = 1;
	b->st.rx_resyncs++;
    }
}

/*
 * The receive state when the board starts: a frame the window already shows
 * is from before the driver and is released, its serial the one taken last.
 * After an empty window (a card just powered on; the emulator) the first
 * frame shown is taken whatever its serial, and the rule starts from it.
 */
void
zk_start(b)
zk_board_t *b;
{
    unsigned int len, serial;

    zk_head(b, &len, &serial);
    b->last = len ? (unsigned short)serial : 0;
    b->primed = len != 0;
    b->st.rx_last_serial = b->last;
    if (len)
	WR16(b, ZK_REG_ETH_RX, 1);
    b->quiet = 0;
    b->empty = 0;
}

/* ------------------------------------------------------------------------
 * transmit
 * --------------------------------------------------------------------- */

/*
 * Send `len' bytes (14..1514, the buffer longword-aligned and readable to the
 * next longword): into the TX window, then the length to ZK_REG_ETH_TX.  The
 * card sends inside that write; its result word reads back 0 when it sent.
 */
int
zk_send(b, buf, len)
zk_board_t *b;
unsigned char *buf;
int len;
{
    unsigned long off = ZK_TX_WIN;
    zk_u32 *l = (zk_u32 *)buf;
    unsigned short *h = (unsigned short *)buf;
    unsigned int r;
    int i, n;

    if (b->wide) {
	n = (len + 3) / 4;
	for (i = 0; i < n; i++, off += 4)
	    WR32(b, off, l[i]);
    } else {
	n = (len + 1) / 2;
	for (i = 0; i < n; i++, off += 2)
	    WR16(b, off, h[i]);
    }
    WR16(b, ZK_REG_ETH_TX, len);
    r = RD16(b, ZK_REG_ETH_TX);
    b->st.tx_last_result = r;
    if (r == 0) {
	b->st.tx_frames++;
	b->ifs.ifs_opackets++;
	return 1;
    }
    b->st.tx_errors++;
    b->ifs.ifs_oerrors++;
    return 0;
}

/* ------------------------------------------------------------------------
 * finding and mapping
 * --------------------------------------------------------------------- */

static int
zk_map(b, phys)
zk_board_t *b;
unsigned long phys;
{
#ifdef ZK_K46
    b->va = (volatile unsigned char *)dev_kvmap(phys, (unsigned long)ZK_MAP_BYTES, 0x40, 1);
    if (b->va == 0)
	return ENOMEM;
    b->map_how = ZK_MAP_KV;
#else
    if (phys + ZK_MAP_BYTES <= VSECT1) {
	b->va = (volatile unsigned char *)phystokv(phys);
	b->map_how = ZK_MAP_IDENT;
    } else {
	b->va = (volatile unsigned char *)sptalloc((int)((ZK_MAP_BYTES + NBPP - 1) / NBPP),
						   PG_V, phystopfn(phys), 0);
	if (b->va == 0)
	    return ENOMEM;
	b->map_how = ZK_MAP_SPT;
    }
#endif
    b->phys = phys;
    return 0;
}

void
zk_unmap(b)
zk_board_t *b;
{
#ifdef ZK_K46
    if (b->map_how == ZK_MAP_KV)
	dev_kvunmap((char *)b->va, (unsigned long)ZK_MAP_BYTES);
#else
    if (b->map_how == ZK_MAP_SPT)
	sptfree((caddr_t)b->va, (int)((ZK_MAP_BYTES + NBPP - 1) / NBPP), 1);
#endif
    b->map_how = ZK_MAP_NONE;
    b->va = 0;
}

static unsigned long zk_ids[] = { ZK_ID_Z2, ZK_ID_Z3, 0 };

/*
 * Every ZZ9000 AutoConfig gives, Zorro II boards first, up to ZK_MAXBOARDS:
 * mapped, answering at its firmware register, its interrupt off and its
 * station address read.  A board refused says why on the console and leaves
 * nothing behind.  Returns how many are set up.
 */
int
zk_find_boards()
{
    zk_board_t *b;
    long addr, size;
    unsigned int fw;
    int k, i;

    zk_nboards = 0;
    for (k = 0; zk_ids[k]; k++) {
	for (i = 0; zk_nboards < ZK_MAXBOARDS; i++) {
	    addr = size = 0;
	    if (!autocon(zk_ids[k], i, &addr, &size))
		break;
	    b = &zk_board[zk_nboards];
	    bzero((caddr_t)b, sizeof(zk_board_t));
	    b->unit = zk_nboards;
	    if ((unsigned long)size < ZK_MAP_BYTES) {
		cmn_err(CE_NOTE, "zz9knet: ZZ9000 at 0x%x: AutoConfig size 0x%x too small",
		    (int)addr, (int)size);
		continue;
	    }
	    if (zk_map(b, (unsigned long)addr) != 0) {
		cmn_err(CE_NOTE, "zz9knet: ZZ9000 at 0x%x: no kernel address space to map it",
		    (int)addr);
		continue;
	    }
	    if (bprobe((caddr_t)(b->va + ZK_REG_FW), -1) ||
		(fw = RD16(b, ZK_REG_FW)) == 0xffff) {
		cmn_err(CE_NOTE, "zz9knet: ZZ9000 at 0x%x: no answer at its registers",
		    (int)addr);
		zk_unmap(b);
		continue;
	    }
	    zk_config(b, ZK_CONFIG_OFF);
	    b->wide = zk_ids[k] == ZK_ID_Z3;
	    b->present = 1;
	    b->st.unit = b->unit;
	    b->st.zorro = b->wide ? 3 : 2;
	    b->st.board_phys = (unsigned int)addr;
	    b->st.fw_version = fw;
	    zk_mac_read(b, b->mac);
	    bcopy((caddr_t)b->mac, (caddr_t)b->st.card_mac, ZK_ETHERADDRL);
	    zk_nboards++;
	}
    }
    return zk_nboards;
}
