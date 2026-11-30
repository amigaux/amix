/*
 * mock.c -- the host tests' kernel and card.
 *
 * The kernel: STREAMS queues and messages (with allocb failures on demand),
 * timeouts run by hand, the interrupt level, the level-2 and level-6 chains
 * and Paula's software requests, the interface list and the console.
 *
 * The card: a model of the ZZ9000's ethernet as docs/facts.md describes it,
 * in three kinds.  K_MNT (MNT's firmware 1.13): a 32-slot backlog whose
 * slots keep their last frame, a serial that counts every frame received
 * (dropped ones too), the window back at slot 0 when the backlog empties,
 * any write to ETH_RX releasing, 0x8A reading 0, and an interrupt latch the
 * firmware sets on every pass while the backlog holds a frame and the
 * enable is on.  K_FW28 (the 2.8 line, as 2.9.1): a 128-frame backlog, a
 * released slot cleared (an empty window reads zero), serials that count
 * drops and skip 0 and 1, ETH_RX taking the frame's serial or 1 (0 and
 * others refused), the capability word and link at 0x8A, the 2-byte frame
 * offset on demand, and a receive side that restarts (backlog cleared,
 * serials from 2 again) on a write to MAC_LO or on demand.  K_EMU (the
 * emulator): a 128-frame queue, serials for queued frames only from 2, an
 * empty window reading zero, ETH_RX taking only the frame's serial or 1,
 * and 0x8A reading 0.
 * Faults on demand: a frame whose serial was overwritten with the one the
 * driver took last (the wedge), a frame that arrives just after the driver
 * read an empty header, a card that raises the other line, a card whose
 * interrupt never comes, a transmit that fails, a bus error.
 *
 * Written for these tests from the facts, not from any implementation.
 *
 * Copyright (c) 2026 Jussi Alanärä.  MIT licence, see LICENSE.
 */
#include <stdarg.h>
#include "zzk.h"
#include "zz9knet.h"
#include "mock.h"

/* ---------------- the kernel ---------------- */
long	lbolt;
char	*panicstr;
unsigned char	*host_window;
unsigned long	host_window_phys;
int	host_ipl;
int	host_alloc_fail;
int	host_live;
char	host_console[16384];
void	(*host_upstream_hook)();

void
cmn_err(int level, char *fmt, ...)
{
    char line[512];
    va_list ap;

    va_start(ap, fmt);
    vsnprintf(line, sizeof line, fmt, ap);
    va_end(ap);
    if (strlen(host_console) + strlen(line) + 2 < sizeof host_console) {
	strcat(host_console, line);
	if (level != CE_CONT)
	    strcat(host_console, "\n");
    }
}

mblk_t *
allocb(int size, int pri)
{
    mblk_t *mp;

    if (host_alloc_fail > 0) {
	host_alloc_fail--;
	return NULL;
    }
    mp = calloc(1, sizeof(mblk_t));
    mp->b_datap = calloc(1, sizeof(struct datab));
    mp->b_datap->db_base = calloc(1, size + 64);
    mp->b_datap->db_lim = mp->b_datap->db_base + size + 64;
    mp->b_rptr = mp->b_wptr = mp->b_datap->db_base;
    host_live++;
    return mp;
}

void
freemsg(mblk_t *mp)
{
    mblk_t *n;

    for (; mp; mp = n) {
	n = mp->b_cont;
	free(mp->b_datap->db_base);
	free(mp->b_datap);
	free(mp);
	host_live--;
    }
}

void
putnext(queue_t *q, mblk_t *mp)
{
    queue_t *h = q->q_next;

    mp->b_next = NULL;
    if (h->up_last)
	h->up_last->b_next = mp;
    else
	h->up_first = mp;
    h->up_last = mp;
    if (host_upstream_hook)
	(*host_upstream_hook)(q, mp);
}

void
qreply(queue_t *q, mblk_t *mp)
{
    putnext(OTHERQ(q), mp);
}

int
putq(queue_t *q, mblk_t *mp)
{
    mp->b_next = NULL;
    if (q->q_last)
	q->q_last->b_next = mp;
    else
	q->q_first = mp;
    q->q_last = mp;
    return 1;
}

int
putbq(queue_t *q, mblk_t *mp)
{
    mp->b_next = q->q_first;
    q->q_first = mp;
    if (q->q_last == NULL)
	q->q_last = mp;
    return 1;
}

mblk_t *
getq(queue_t *q)
{
    mblk_t *mp = q->q_first;

    if (mp) {
	q->q_first = mp->b_next;
	if (q->q_first == NULL)
	    q->q_last = NULL;
	mp->b_next = NULL;
    }
    return mp;
}

void
flushq(queue_t *q, int flag)
{
    mblk_t *mp;

    while ((mp = getq(q)) != NULL)
	freemsg(mp);
}

int
canput(queue_t *q)
{
    return !q->full;
}

static void (*host_to_fn)();
static caddr_t host_to_arg;

int
timeout(void (*fn)(), caddr_t arg, long ticks)
{
    host_to_fn = fn;
    host_to_arg = arg;
    return 7;
}

void
untimeout(int id)
{
    host_to_fn = NULL;
}

int
host_tick_armed()
{
    return host_to_fn != NULL;
}

int
spl6()
{
    int s = host_ipl;

    host_ipl = 4;
    return s;
}

int
splx(int s)
{
    int o = host_ipl;

    host_ipl = s;
    return o;
}

/* the interrupt chains: a few handlers per level */
#define CHAIN	4
struct hchain { int (*fn)(); char *arg; };
static struct hchain host_l2[CHAIN], host_l6[CHAIN];
int	host_attach_fail;		/* 2 or 6: that level's attach fails */
int	host_raised;			/* Paula's request bits raised from software */
int	host_l6_dead;			/* software EXTER never reaches level 6 */
int	host_l6_storm;			/* level-6 entries the card's line caused */

int
intr_attach(int level, int (*fn)(), char *arg, char *name)
{
    struct hchain *c = level == 2 ? host_l2 : level == 6 ? host_l6 : NULL;
    int i;

    if (c == NULL)
	return EINVAL;
    if (host_attach_fail == level)
	return ENXIO;
    for (i = 0; i < CHAIN; i++)
	if (c[i].fn == NULL) {
	    c[i].fn = fn;
	    c[i].arg = arg;
	    return 0;
	}
    return ENOSPC;
}

int
intr_detach(int level, int (*fn)(), char *arg)
{
    struct hchain *c = level == 2 ? host_l2 : host_l6;
    int i;

    for (i = 0; i < CHAIN; i++)
	if (c[i].fn == fn && c[i].arg == arg)
	    c[i].fn = NULL;
    return 0;
}

int
host_attached(int level)
{
    struct hchain *c = level == 2 ? host_l2 : host_l6;
    int i, n = 0;

    for (i = 0; i < CHAIN; i++)
	if (c[i].fn)
	    n++;
    return n;
}

static int
host_walk(struct hchain *c, int level)
{
    int i, s, r = 0;

    s = host_ipl;
    host_ipl = level;
    for (i = 0; i < CHAIN; i++)
	if (c[i].fn)
	    r |= (*c[i].fn)(c[i].arg);
    host_ipl = s;
    return r;
}

void
host_raise(int bits)
{
    host_raised |= bits;
}

/*
 * Interrupts as the box takes them: level 6 first (the card's line when it
 * is wired there, a software EXTER), then level 2 (the card's line when it
 * is wired there, a software PORTS); each only above the current IPL (level
 * 6 always: no spl masks it in these kernels).  A line still asserted after
 * its walk is taken again, up to a bound (an unacknowledged interrupt).
 * Returns 1 when anything was claimed.
 */
int
host_interrupts()
{
    int r = 0, loops;

    for (loops = 0; loops < 64; loops++) {
	int any = 0;

	if ((host_raised & ZK_INTREQ_EXTER) && !host_l6_dead) {
	    host_raised &= ~ZK_INTREQ_EXTER;
	    r |= host_walk(host_l6, 6);
	    any = 1;
	} else if (card_line(6)) {
	    host_l6_storm++;
	    r |= host_walk(host_l6, 6);
	    any = 1;
	}
	if (host_ipl < 2) {
	    if (host_raised & ZK_INTREQ_PORTS) {
		host_raised &= ~ZK_INTREQ_PORTS;
		r |= host_walk(host_l2, 2);
		any = 1;
	    } else if (card_line(2)) {
		r |= host_walk(host_l2, 2);
		any = 1;
	    }
	}
	if (!any)
	    break;
    }
    return r;
}

/* one clock tick: the card's firmware pass, interrupts, lbolt, the callout at IPL 4 */
void
host_tick()
{
    void (*fn)() = host_to_fn;
    int s;

    card_pass();
    (void)host_interrupts();
    lbolt++;
    if (fn) {
	host_to_fn = NULL;
	s = spl6();
	(*fn)(host_to_arg);
	splx(s);
    }
    (void)host_interrupts();
}

int	host_ifs_count;

int
if_attach(struct ifstats *ifs)
{
    host_ifs_count++;
    return 0;
}

int
if_detach(struct ifstats *ifs)
{
    host_ifs_count--;
    return 0;
}

/* a delay: pending interrupts are taken during it, as on a box */
void
zk_udelay(long us)
{
    card_pass();
    (void)host_interrupts();
}

/* ---------------- AutoConfig and mapping ---------------- */
struct card	cards[NCARDS];
int		ncards;

int
autocon(unsigned long id, int idx, long *addr, long *size)
{
    int i, n = 0;

    for (i = 0; i < ncards; i++)
	if (cards[i].id == id && n++ == idx) {
	    *addr = (long)cards[i].phys;
	    *size = (long)cards[i].size;
	    return 1;
	}
    return 0;
}

int	host_spt_pages, host_spt_frees;

caddr_t
sptalloc(int pages, int mode, unsigned long pfn, int flag)
{
    host_spt_pages += pages;
    return (caddr_t)(pfn << 11);	/* the card is found by its address */
}

void
sptfree(caddr_t va, int pages, int flag)
{
    host_spt_pages -= pages;
    host_spt_frees++;
}

/* the board's card: by the mapped address (identity or "sptalloc" alike) */
static struct card *
card_of(zk_board_t *b)
{
    unsigned long a = (unsigned long)b->va;
    int i;

    for (i = 0; i < ncards; i++) {
	unsigned long p = cards[i].phys;
	if (a == (unsigned long)phystokv(p) || a == p)
	    return &cards[i];
    }
    fprintf(stderr, "mock: no card at %lx\n", a);
    abort();
}

int
bprobe(caddr_t addr, int size)
{
    int i;

    for (i = 0; i < ncards; i++) {
	unsigned long p = cards[i].phys;
	if ((unsigned long)addr >= (unsigned long)phystokv(p) &&
	    (unsigned long)addr < (unsigned long)phystokv(p) + 0x10000)
	    return cards[i].dead;
	if ((unsigned long)addr >= p && (unsigned long)addr < p + 0x10000)
	    return cards[i].dead;
    }
    return 1;
}

/* ---------------- the card ---------------- */
void
card_new(int i, unsigned long id, unsigned long phys, int kind)
{
    struct card *c = &cards[i];

    memset(c, 0, sizeof *c);
    c->id = id;
    c->phys = phys;
    c->size = id == ZK_ID_Z3 ? 0x08000000 : 0x00400000;
    c->kind = kind;
    c->fw = kind == K_MNT ? 0x010d : kind == K_EMU ? 0x0208 : 0x0209;
    c->caps = kind == K_FW28 ? 0x0007 : 0;
    c->link = kind == K_FW28;
    c->line = 6;			/* the card's default */
    c->mac[0] = 0x68; c->mac[1] = 0x82; c->mac[2] = 0xf2;
    c->mac[3] = 0x00; c->mac[4] = 0x01; c->mac[5] = 0x00;
    c->serial = kind == K_MNT ? 0 : 1;	/* the first serial is 1, or 2 */
    if (i >= ncards)
	ncards = i + 1;
}

#define RING(c)	((c)->kind != K_MNT)	/* a queue whose empty window reads zero */

/* a frame from the wire */
void
card_receive(struct card *c, unsigned char *frame, int len)
{
    struct slot *s;

    if (c->kind == K_EMU) {
	if (c->n >= EMU_CAP) {
	    c->dropped++;
	    return;
	}
    }
    c->serial = (c->serial + 1) & 0xffff;
    if (c->kind != K_MNT && c->serial < 2)
	c->serial = 2;
    if (c->n >= (RING(c) ? EMU_CAP : FW_SLOTS)) {
	c->dropped++;
	return;
    }
    if (RING(c))
	s = &c->slot[(c->r + c->n) % EMU_CAP];
    else
	s = &c->slot[c->n];
    s->len = len;
    s->serial = c->serial;
    memset(s->bytes, 0, 4);
    if (c->kind == K_FW28 && c->offset2) {
	s->len |= ZK_LEN_OFFSET2;
	memcpy(s->bytes + 2, frame, len);
    } else
	memcpy(s->bytes, frame, len);
    c->n++;
}

/* the 2.8 line's receive-side restart: the backlog cleared, serials from 2 again */
void
card_restart(struct card *c)
{
    c->n = c->r = 0;
    c->serial = 1;
    c->restarts++;
}

/* the frame the window shows, or NULL (an empty window that reads zero) */
static struct slot *
card_shown(struct card *c)
{
    if (RING(c))
	return c->n ? &c->slot[c->r % EMU_CAP] : NULL;
    return &c->slot[c->r];
}

static void
card_release(struct card *c, unsigned int v)
{
    struct slot *s = card_shown(c);

    c->releases++;
    if (v == 1)
	c->bare_releases++;
    if (s == NULL || v != (s->serial & 0xffff))
	c->odd_releases++;
    if (RING(c)) {
	if (s == NULL) {
	    if (c->kind == K_EMU)
		c->refused_releases++;
	    else
		c->empty_releases++;
	    return;
	}
	if (v == 0 || (v != 1 && v != s->serial)) {
	    c->refused_releases++;
	    return;
	}
	c->r = (c->r + 1) % EMU_CAP;
	c->n--;
	return;
    }
    if (c->n == 0) {
	c->empty_releases++;
	return;
    }
    c->r++;
    if (c->r >= c->n)
	c->r = c->n = 0;
}

/* the firmware's main-loop pass: the interrupt latch while a frame waits */
void
card_pass()
{
    int i;

    for (i = 0; i < ncards; i++) {
	struct card *c = &cards[i];
	if (c->enabled && c->n > 0 && !c->int_dead)
	    c->pending = 1;
    }
}

/* the card's interrupt line on `level' */
int
card_line(int level)
{
    int i;

    for (i = 0; i < ncards; i++)
	if (cards[i].pending && cards[i].line == level)
	    return 1;
    return 0;
}

static unsigned int
card_rd16(struct card *c, unsigned long off)
{
    struct slot *s;

    c->reads++;
    if (off >= ZK_RX_WIN && off < 0x6000) {
	unsigned long o = off - ZK_RX_WIN;
	s = card_shown(c);
	if (o == 2 && c->land_len && (s == NULL || s->len == 0)) {
	    /* the header read empty; a frame arrives right after */
	    card_receive(c, c->land, c->land_len);
	    c->land_len = 0;
	    return 0;
	}
	if (s == NULL)
	    return 0;
	if (o == 0)
	    return s->len & 0xffff;
	if (o == 2)
	    return s->serial & 0xffff;
	o -= 4;
	if (o + 1 < (unsigned long)sizeof s->bytes) {
	    unsigned short w;
	    memcpy(&w, &s->bytes[o], 2);	/* a byte stream: memory order */
	    return w;
	}
	return 0;
    }
    if (off >= ZK_TX_WIN && off < ZK_TX_WIN + ZK_TX_WIN_BYTES) {
	unsigned short w;
	memcpy(&w, &c->tx[off - ZK_TX_WIN], 2);
	return w;
    }
    switch (off) {
    case ZK_REG_CONFIG:
	return c->pending ? ZK_PENDING : 0;
    case ZK_REG_ETH_TX:
	return c->tx_result;
    case ZK_REG_MAC_HI:
	return (c->mac[0] << 8) | c->mac[1];
    case ZK_REG_MAC_MID:
	return (c->mac[2] << 8) | c->mac[3];
    case ZK_REG_MAC_LO:
	return (c->mac[4] << 8) | c->mac[5];
    case ZK_REG_ETH_CFG:
	return c->kind == K_FW28 ? c->caps | (c->link ? ZK_LINK_READY : 0) : 0;
    case ZK_REG_FW:
	return c->fw;
    }
    return 0;
}

static void
card_wr16(struct card *c, unsigned long off, unsigned int v)
{
    v &= 0xffff;
    c->writes++;
    if (off >= ZK_TX_WIN && off < ZK_TX_WIN + ZK_TX_WIN_BYTES) {
	unsigned short w = (unsigned short)v;
	memcpy(&c->tx[off - ZK_TX_WIN], &w, 2);	/* a byte stream: memory order */
	return;
    }
    if (off >= ZK_RX_WIN && off < 0x6000) {
	c->rx_win_writes++;
	return;
    }
    switch (off) {
    case ZK_REG_CONFIG:
	c->config_writes++;
	if (v & 8) {
	    if (v & 16)
		c->pending = 0;
	} else if (!(v & 128)) {
	    c->enabled = v & 1;
	    if (!c->enabled)
		c->pending = 0;
	}
	return;
    case ZK_REG_ETH_TX:
	c->sends++;
	if (c->wire_n < WIRE_MAX && v <= sizeof c->wire[0]) {
	    memcpy(c->wire[c->wire_n], c->tx, v);
	    c->wire_len[c->wire_n++] = v;
	}
	c->tx_result = c->tx_fail ? 0x0100 : 0;
	return;
    case ZK_REG_ETH_RX:
	card_release(c, v);
	return;
    case ZK_REG_MAC_HI:
	c->mac_hi_writes++;
	c->mac[0] = v >> 8; c->mac[1] = v & 0xff;
	return;
    case ZK_REG_MAC_MID:
	c->mac_mid_writes++;
	c->mac[2] = v >> 8; c->mac[3] = v & 0xff;
	return;
    case ZK_REG_MAC_LO:
	c->mac_lo_writes++;
	if (!c->mac_stuck) {
	    c->mac[4] = v >> 8; c->mac[5] = v & 0xff;
	} else
	    memcpy(c->mac, c->mac_was, 6);
	if (c->kind == K_FW28)
	    card_restart(c);
	return;
    }
}

unsigned int
host_rd16(zk_board_t *b, unsigned long off)
{
    return card_rd16(card_of(b), off);
}

unsigned int
host_rd32(zk_board_t *b, unsigned long off)
{
    struct card *c = card_of(b);

    c->long_reads++;
    if (off >= ZK_RX_WIN + 4 || (off >= ZK_TX_WIN && off < ZK_TX_WIN + ZK_TX_WIN_BYTES)) {
	unsigned short w[2];		/* a byte stream: memory order */
	unsigned int l;
	w[0] = (unsigned short)card_rd16(c, off);
	w[1] = (unsigned short)card_rd16(c, off + 2);
	memcpy(&l, w, 4);
	return l;
    }
    if (off == ZK_RX_WIN)
	c->hdr_long_reads++;
    {
	unsigned int hi = card_rd16(c, off);
	return (hi << 16) | card_rd16(c, off + 2);
    }
}

void
host_wr16(zk_board_t *b, unsigned long off, unsigned int v)
{
    card_wr16(card_of(b), off, v);
}

void
host_wr32(zk_board_t *b, unsigned long off, unsigned long v)
{
    struct card *c = card_of(b);

    unsigned int l = (unsigned int)v;
    unsigned short w[2];

    c->long_writes++;
    if (off >= ZK_TX_WIN && off < ZK_TX_WIN + ZK_TX_WIN_BYTES) {
	memcpy(w, &l, 4);		/* a byte stream: memory order */
	card_wr16(c, off, w[0]);
	card_wr16(c, off + 2, w[1]);
	return;
    }
    card_wr16(c, off, (unsigned int)(l >> 16));
    card_wr16(c, off + 2, (unsigned int)(l & 0xffff));
}
