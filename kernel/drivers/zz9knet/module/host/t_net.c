/*
 * t_net.c -- the host tests: zz9knet.c and zk_board.c against the model
 * kernel and card (mock.c).
 *
 * Copyright (c) 2026 Jussi Alanärä.  MIT licence, see LICENSE.
 */
#include "zzk.h"
#include "zz9knet.h"
#include "mock.h"

extern struct streamtab	zz9knetinfo;
extern int	zz9knet_load(), zz9knet_unload();
extern void	zz9knet_halt();

static int	fails, checks;
static int	fl;			/* the firmware kind the suite runs against: K_MNT or K_FW28 */
static char	*fl_name;

extern void	zk_nudge();

#define CHECK(c, what) do { checks++; if (!(c)) { fails++; \
	printf("FAIL %s:%d [%s]: %s\n", __FILE__, __LINE__, fl_name, what); } } while (0)

/* the console line's firmware part, and its end, for a card of kind `k' */
static char *
fwtext(int k)
{
    return k == K_MNT ? "firmware 1.13 (MNT line)" : k == K_EMU ? "firmware 2.8 (2.8 line)" :
	"firmware 2.9 (2.8 line)";
}

static char *
linktext(int k)
{
    return k == K_FW28 ? ", link up" : "";
}

static unsigned char bmac[6] = { 0x68, 0x82, 0xf2, 0x00, 0x01, 0x00 };
static unsigned char peer[6] = { 0x02, 0x00, 0x00, 0x00, 0x00, 0x99 };

/* a stream: read queue, write queue, the stream head above */
typedef struct {
    queue_t	rq, wq, head;
    dev_t	dev;
} strm_t;

static void
reset_all()
{
    extern int host_ifs_count;
    int i;

    for (i = 0; i < NCARDS; i++)
	memset(&cards[i], 0, sizeof cards[i]);
    ncards = 0;
    host_console[0] = 0;
    host_alloc_fail = 0;
    host_attach_fail = 0;
    host_raised = 0;
    host_l6_dead = 0;
    host_l6_storm = 0;
    host_ipl = 0;
}

static int
s_open(strm_t *s, int minor)
{
    struct qinit *ri = zz9knetinfo.st_rdinit;

    memset(s, 0, sizeof *s);
    s->rq.q_read = 1;
    s->rq.q_other = &s->wq;
    s->wq.q_other = &s->rq;
    s->rq.q_next = &s->head;
    s->wq.q_next = NULL;
    s->dev = makedevice(57, minor);
    return (*ri->qi_qopen)(&s->rq, &s->dev, 0, 0, (cred_t *)0);
}

static void
s_close(strm_t *s)
{
    (*zz9knetinfo.st_rdinit->qi_qclose)(&s->rq);
}

static void
s_put(strm_t *s, mblk_t *mp)
{
    int pl = host_ipl;

    (*zz9knetinfo.st_wrinit->qi_putp)(&s->wq, mp);
    host_ipl = pl;
}

static mblk_t *
s_take(strm_t *s)
{
    mblk_t *mp = s->head.up_first;

    if (mp) {
	s->head.up_first = mp->b_next;
	if (s->head.up_first == NULL)
	    s->head.up_last = NULL;
	mp->b_next = NULL;
    }
    return mp;
}

static void
s_drop(strm_t *s)
{
    mblk_t *mp;

    while ((mp = s_take(s)) != NULL)
	freemsg(mp);
}

static int
s_count(strm_t *s, int prim)
{
    mblk_t *mp;
    int n = 0;

    for (mp = s->head.up_first; mp; mp = mp->b_next)
	if (mp->b_datap->db_type == M_PROTO || mp->b_datap->db_type == M_PCPROTO)
	    if (((union DL_primitives *)mp->b_rptr)->dl_primitive == (ulong)prim)
		n++;
    return n;
}

/* the tests' own messages are built with allocb failures held back */
static mblk_t *
t_allocb(int size)
{
    int f = host_alloc_fail;
    mblk_t *mp;

    host_alloc_fail = 0;
    mp = allocb(size, BPRI_MED);
    host_alloc_fail = f;
    return mp;
}

static void
s_bind(strm_t *s, int sap)
{
    mblk_t *mp = t_allocb(sizeof(dl_bind_req_t));
    dl_bind_req_t *b = (dl_bind_req_t *)mp->b_wptr;

    mp->b_datap->db_type = M_PROTO;
    memset(b, 0, sizeof *b);
    b->dl_primitive = DL_BIND_REQ;
    b->dl_sap = sap;
    mp->b_wptr += sizeof *b;
    s_put(s, mp);
}

static void
s_send(strm_t *s, unsigned char *dst, unsigned char *data, int len)
{
    mblk_t *mp = t_allocb(sizeof(dl_unitdata_req_t) + 6);
    dl_unitdata_req_t *u = (dl_unitdata_req_t *)mp->b_wptr;

    mp->b_datap->db_type = M_PROTO;
    memset(u, 0, sizeof *u);
    u->dl_primitive = DL_UNITDATA_REQ;
    u->dl_dest_addr_length = 6;
    u->dl_dest_addr_offset = sizeof *u;
    mp->b_wptr += sizeof *u;
    memcpy(mp->b_wptr, dst, 6);
    mp->b_wptr += 6;
    mp->b_cont = t_allocb(len);
    mp->b_cont->b_datap->db_type = M_DATA;
    memcpy(mp->b_cont->b_wptr, data, len);
    mp->b_cont->b_wptr += len;
    s_put(s, mp);
}

static zz9knet_status_t
s_status(strm_t *s)
{
    zz9knet_status_t st;
    mblk_t *mp = t_allocb(sizeof(struct iocblk)), *r;
    struct iocblk *io = (struct iocblk *)mp->b_wptr;

    memset(&st, 0, sizeof st);
    mp->b_datap->db_type = M_IOCTL;
    memset(io, 0, sizeof *io);
    io->ioc_cmd = ZZ9KNET_GET_STATUS;
    io->ioc_count = 0;
    mp->b_wptr += sizeof *io;
    s_put(s, mp);
    r = s->head.up_last;
    if (r && r->b_datap->db_type == M_IOCACK && r->b_cont)
	memcpy(&st, r->b_cont->b_rptr, sizeof st);
    return st;
}

/* a frame to this station (or `dst'), of type `type', `plen' payload bytes from `seed' */
static int
mkframe(unsigned char *f, unsigned char *dst, int type, int plen, int seed)
{
    int i;

    memcpy(f, dst, 6);
    memcpy(f + 6, peer, 6);
    f[12] = type >> 8;
    f[13] = type & 0xff;
    for (i = 0; i < plen; i++)
	f[14 + i] = (unsigned char)(seed + i * 7);
    return 14 + plen;
}

static void
rx(struct card *c, int plen, int seed)
{
    unsigned char f[1600];
    int n = mkframe(f, c->mac, 0x0800, plen, seed);

    card_receive(c, f, n);
}

/* the payload of a DL_UNITDATA_IND matches mkframe's */
static int
ind_ok(mblk_t *mp, int plen, int seed)
{
    dl_unitdata_ind_t *u = (dl_unitdata_ind_t *)mp->b_rptr;
    unsigned char *d;
    int i;

    if (u->dl_primitive != DL_UNITDATA_IND || mp->b_cont == NULL)
	return 0;
    if (memcmp(mp->b_rptr + u->dl_src_addr_offset, peer, 6))
	return 0;
    if ((int)(mp->b_cont->b_wptr - mp->b_cont->b_rptr) != plen)
	return 0;
    d = mp->b_cont->b_rptr;
    for (i = 0; i < plen; i++)
	if (d[i] != (unsigned char)(seed + i * 7))
	    return 0;
    return 1;
}

static void
ticks(int n)
{
    while (n-- > 0)
	host_tick();
}

static int
loaded(char *params)
{
    return zz9knet_load(params);
}

static void
unload_all(strm_t *s, int n)
{
    int i;

    for (i = 0; i < n; i++) {
	s_drop(&s[i]);
	s_close(&s[i]);
    }
    CHECK(zz9knet_unload() == 0, "unload after the last close");
}

/* ---------------------------------------------------------------- */

static void
t_nocard()
{
    reset_all();
    CHECK(loaded("intr=0") == ENXIO, "no card: ENXIO");
    CHECK(host_ifs_count == 0, "no card: nothing on the interface list");
    CHECK(!host_tick_armed(), "no card: no tick");
    card_new(0, ZK_ID_Z2, 0x00200000UL, fl);
    cards[0].dead = 1;
    CHECK(loaded("") == ENXIO, "a bus error: ENXIO");
    CHECK(strstr(host_console, "no answer at its registers") != NULL, "bus error said");
    card_new(0, ZK_ID_Z2, 0x00200000UL, fl);
    cards[0].fw = 0xffff;
    CHECK(loaded("") == ENXIO, "registers read all ones: ENXIO");
    card_new(0, ZK_ID_Z2, 0x00200000UL, fl);
    cards[0].size = 0x8000;
    CHECK(loaded("") == ENXIO, "AutoConfig too small: ENXIO");
    CHECK(strstr(host_console, "too small") != NULL, "too small said");
}

static void
t_polled_basic(int kind, int z3)
{
    strm_t s;
    struct card *c;
    zz9knet_status_t st;
    mblk_t *mp;
    int i, ok;
    char what[80], line[160];

    reset_all();
    card_new(0, z3 ? ZK_ID_Z3 : ZK_ID_Z2, z3 ? 0x40000000UL : 0x00200000UL, kind);
    c = &cards[0];
    CHECK(loaded("") == 0, "load");
    snprintf(what, sizeof what, "console line (kind %d, %s)", kind, z3 ? "Z3" : "Z2");
    snprintf(line, sizeof line, "zzn0: ZZ9000, Zorro %d at %s, %s, 68:82:f2:00:01:00, polled%s\n",
	z3 ? 3 : 2, z3 ? "0x40000000" : "0x200000", fwtext(kind), linktext(kind));
    CHECK(strstr(host_console, line) != NULL, what);
    CHECK(host_attached(2) == 0 && host_attached(6) == 0, "polled: no handler attached");
    CHECK(c->enabled == 0, "polled: the card's interrupt stays off");
    CHECK(host_spt_pages == (z3 ? 32 : 0), "Zorro III above VSECT1: 64 KiB by sptalloc, Zorro II: identity");
    CHECK(s_open(&s, 0) == 0, "open zzn0");
    s_bind(&s, 0x0800);
    CHECK(s_count(&s, DL_BIND_ACK) == 1, "bind acknowledged");
    s_drop(&s);

    for (i = 0; i < 5; i++)
	rx(c, 100 + i * 300, i);
    ticks(1);
    ok = 1;
    for (i = 0; i < 5; i++) {
	mp = s_take(&s);
	if (mp == NULL || !ind_ok(mp, 100 + i * 300, i))
	    ok = 0;
	if (mp)
	    freemsg(mp);
    }
    CHECK(ok, "five frames delivered whole, in order");
    CHECK(s.head.up_first == NULL, "nothing more delivered");
    CHECK(z3 ? c->long_reads > 0 : c->long_reads == 0, "Zorro III by longwords, Zorro II by words");
    CHECK(z3 ? c->hdr_long_reads > 0 : c->hdr_long_reads == 0, "Zorro III: the header as one longword");
    CHECK(c->refused_releases == 0 && c->odd_releases == 0, "every release with the frame's serial");

    /* the firmware's window now shows slot 0's old frame again: not taken twice */
    ticks(5);
    CHECK(s.head.up_first == NULL, "no duplicate after the backlog emptied");
    st = s_status(&s);
    s_drop(&s);
    CHECK(st.rx_frames == 5 && st.rx_delivered == 5, "five taken, five delivered");
    CHECK(st.rx_gap == 0, "no serial gap");

    /* idle a while: MNT's window shows an old frame, so the watchdog releases; the 2.8 line's is empty */
    ticks(3 * HZ);
    st = s_status(&s);
    s_drop(&s);
    CHECK(kind != K_MNT ? st.rx_nudges == 0 : st.rx_nudges >= 2, "watchdog: releases only when something shows");
    CHECK(c->refused_releases == 0 && c->empty_releases == 0 + (kind == K_MNT ? st.rx_nudges : 0),
	  "no release refused; none on an empty window");
    CHECK(st.fw_line == (kind == K_MNT ? ZZ9KNET_LINE_MNT : ZZ9KNET_LINE_28) && !st.fw_line_set,
	  "the firmware line detected");
    CHECK(st.link == (kind == K_FW28 ? ZZ9KNET_LINK_UP : ZZ9KNET_LINK_UNKNOWN), "the link where the card has it");
    CHECK(st.version == 2 && st.size == sizeof st, "status record version 2");
    CHECK(st.rx_delivered == 5, "idle: still five delivered");

    /* transmit */
    {
	unsigned char data[20];
	memset(data, 0x5a, sizeof data);
	s_send(&s, peer, data, sizeof data);
	CHECK(c->wire_n == 1 && c->wire_len[0] == 60, "a short frame padded to 60");
	CHECK(memcmp(c->wire[0], peer, 6) == 0 && memcmp(c->wire[0] + 6, bmac, 6) == 0 &&
	      c->wire[0][12] == 0x08 && c->wire[0][13] == 0 && c->wire[0][14] == 0x5a &&
	      c->wire[0][34] == 0, "the frame: destination, our address, type, data, zeros");
	c->tx_fail = 1;
	s_send(&s, peer, data, sizeof data);
	st = s_status(&s);
	s_drop(&s);
	CHECK(st.tx_frames == 1 && st.tx_errors == 1 && st.tx_last_result != 0, "a failed send counted");
	c->tx_fail = 0;
    }
    {
	unsigned char big[1500];
	for (i = 0; i < 1500; i++)
	    big[i] = (unsigned char)i;
	s_send(&s, peer, big, 1500);
	CHECK(c->wire_len[c->wire_n - 1] == 1514 && c->wire[c->wire_n - 1][14 + 1499] == (unsigned char)1499,
	      "a full frame, 1514 bytes, its last byte right");
    }
    unload_all(&s, 1);
    CHECK(host_spt_pages == 0 && host_ifs_count == 0 && !host_tick_armed(), "unload leaves nothing");
}

static void
t_gap_and_wrap()
{
    strm_t s;
    struct card *c;
    zz9knet_status_t st;
    int i;

    reset_all();
    card_new(0, ZK_ID_Z2, 0x00200000UL, fl);
    c = &cards[0];
    CHECK(loaded("") == 0, "load");
    s_open(&s, 0);
    s_bind(&s, 0x0800);
    s_drop(&s);
    /* 8 frames more than the backlog before a drain: the card drops 8 */
    {
	int cap = fl == K_MNT ? FW_SLOTS : EMU_CAP;
	for (i = 0; i < cap + 8; i++)
	    rx(c, 60, i);
	ticks(cap / ZK_RX_FRAMES + 1);
	rx(c, 60, 99);
	ticks(1);
	st = s_status(&s);
	s_drop(&s);
	CHECK(c->dropped == 8, "the model dropped 8");
	CHECK(st.rx_delivered == cap + 1, "the backlog and the next delivered");
	CHECK(st.rx_gap == 8, "the gap the card's drops left is counted");
    }

    unload_all(&s, 1);

    /* the serial wraps through 65535 and 0 (a card that has run a while) */
    reset_all();
    card_new(0, ZK_ID_Z2, 0x00200000UL, fl);
    c = &cards[0];
    c->serial = 65530;
    CHECK(loaded("") == 0, "load");
    s_open(&s, 0);
    s_bind(&s, 0x0800);
    s_drop(&s);
    for (i = 0; i < 12; i++)
	rx(c, 60, i);
    ticks(1);
    st = s_status(&s);
    s_drop(&s);
    CHECK(st.rx_delivered == 12 && st.rx_gap == 0, "twelve across the wrap delivered, no gap");
    CHECK(st.rx_last_serial == (fl == K_MNT ? 6 : 8), "serial 6 taken last (8: the 2.8 line skips 0 and 1)");
    unload_all(&s, 1);
}

static void
t_wedge_polled()
{
    strm_t s;
    struct card *c;
    zz9knet_status_t st;

    reset_all();
    card_new(0, ZK_ID_Z2, 0x00200000UL, fl);
    c = &cards[0];
    CHECK(loaded("") == 0, "load");
    s_open(&s, 0);
    s_bind(&s, 0x0800);
    s_drop(&s);
    rx(c, 60, 1);
    ticks(1);
    st = s_status(&s);
    s_drop(&s);
    /* the firmware race: a frame lands with the serial the driver took last */
    rx(c, 60, 2);
    rx(c, 60, 3);
    c->slot[c->r].serial = st.rx_last_serial;
    if (fl == K_MNT) {
	ticks(5);
	CHECK(s.head.up_first == NULL, "MNT: the wedged frame is not taken");
	ticks(HZ);
	st = s_status(&s);
	CHECK(st.rx_nudges >= 1, "MNT: the watchdog released it");
	CHECK(st.rx_delivered == 2, "MNT: the frame behind it delivered");
    } else {
	/* the 2.8 line clears released slots: a frame shown is unread, taken after ZK_RESYNC_TICKS */
	ticks(1);
	CHECK(s.head.up_first == NULL, "2.8: not taken at once");
	ticks(ZK_RESYNC_TICKS + 1);
	st = s_status(&s);
	CHECK(st.rx_nudges == 0 && st.rx_resyncs == 1, "2.8: no release unread; one resync");
	CHECK(st.rx_delivered == 3, "2.8: it and the frame behind it delivered, none lost");
	CHECK(c->refused_releases == 0 && c->odd_releases == 0, "2.8: every release with the frame's serial");
    }
    CHECK(c->n == 0, "the card's backlog emptied");
    unload_all(&s, 1);
}

static void
t_badsize_nomem()
{
    strm_t s;
    struct card *c;
    zz9knet_status_t st;
    unsigned char f[64];

    reset_all();
    card_new(0, ZK_ID_Z2, 0x00200000UL, fl);
    c = &cards[0];
    loaded("");
    s_open(&s, 0);
    s_bind(&s, 0x0800);
    s_drop(&s);
    memset(f, 0, sizeof f);
    card_receive(c, f, 10);
    rx(c, 60, 4);
    ticks(1);
    st = s_status(&s);
    CHECK(st.rx_bad_size == 1 && st.rx_delivered == 1, "a 10-byte frame released unread, the next delivered");
    s_drop(&s);
    host_alloc_fail = 1;
    rx(c, 60, 5);
    ticks(1);
    st = s_status(&s);
    CHECK(st.rx_nomem == 1 && st.rx_delivered == 1, "no memory: counted, not delivered");
    s_drop(&s);
    {
	unsigned char other[6] = { 2, 1, 1, 1, 1, 1 };
	unsigned char fr[200];
	int n = mkframe(fr, other, 0x0800, 50, 1);
	card_receive(c, fr, n);
	n = mkframe(fr, bmac, 0x86dd, 50, 1);
	card_receive(c, fr, n);
	n = mkframe(fr, (unsigned char *)"\xff\xff\xff\xff\xff\xff", 0x0800, 50, 1);
	card_receive(c, fr, n);
	ticks(1);
	st = s_status(&s);
	CHECK(st.rx_not_for_us == 1 && st.rx_no_sap == 1 && st.rx_delivered == 2,
	      "another station's frame and an unbound type not delivered; broadcast delivered");
	s_drop(&s);
    }
    /* a bind whose acknowledgement waits for memory, retried from the tick */
    {
	strm_t t;
	s_open(&t, 0);
	host_alloc_fail = 1;
	s_bind(&t, 0x0806);
	CHECK(s_count(&t, DL_BIND_ACK) == 0, "no memory: the bind waits");
	ticks(1);
	CHECK(s_count(&t, DL_BIND_ACK) == 1, "the tick retried it");
	s_drop(&t);
	s_close(&t);
    }
    unload_all(&s, 1);
}

static void
t_int6()
{
    strm_t s;
    struct card *c;
    zz9knet_status_t st;

    reset_all();
    card_new(0, ZK_ID_Z3, 0x40000000UL, fl);
    c = &cards[0];
    CHECK(loaded("intr=6") == 0, "load intr=6");
    CHECK(strstr(host_console, "INT6 receive") != NULL, "INT6 self-test passed, said");
    CHECK(host_attached(2) == 1 && host_attached(6) == 1, "both handlers attached");
    CHECK(c->enabled == 1, "the card's interrupt on");
    s_open(&s, 0);
    s_bind(&s, 0x0800);
    s_drop(&s);
    rx(c, 200, 7);
    card_pass();
    host_interrupts();
    st = s_status(&s);
    CHECK(st.int6_claims == 1 && st.irq_claims == 1, "level 6 took it, level 2 drained");
    CHECK(st.rx_delivered == 1, "delivered without a tick");
    CHECK(c->enabled == 1 && c->pending == 0, "the interrupt back on, nothing pending");
    s_drop(&s);
    /* the wedge with interrupts: the card keeps interrupting, nothing new shows */
    rx(c, 60, 8);
    rx(c, 60, 9);
    c->slot[c->r].serial = st.rx_last_serial;
    card_pass();
    host_interrupts();
    card_pass();
    host_interrupts();
    card_pass();
    host_interrupts();
    card_pass();
    host_interrupts();
    st = s_status(&s);
    if (fl == K_MNT) {
	CHECK(st.rx_empty_claims >= ZK_EMPTY_CLAIMS && st.rx_nudges >= 1, "MNT: empty claims: released");
	CHECK(st.rx_delivered == 2, "MNT: the frame behind the wedge delivered without waiting a second");
    } else {
	CHECK(st.rx_nudges == 0 && c->n == 2, "2.8: nothing released unread");
	ticks(ZK_RESYNC_TICKS + 1);
	st = s_status(&s);
	CHECK(st.rx_resyncs == 1 && st.rx_delivered == 3 && c->n == 0, "2.8: resync from the tick, all three delivered");
	CHECK(c->odd_releases == 0 && c->refused_releases == 0, "2.8: every release with the frame's serial");
    }
    s_drop(&s);
    ticks(10);
    st = s_status(&s);
    CHECK(st.intr_mode == ZZ9KNET_MODE_INT6 && st.irq_fallbacks == 0, "still interrupt-driven");
    unload_all(&s, 1);
    CHECK(host_attached(2) == 0 && host_attached(6) == 0, "unload: handlers off");
    CHECK(c->enabled == 0, "unload: the card's interrupt off");
}

static void
t_int2()
{
    strm_t s;
    struct card *c;
    zz9knet_status_t st;

    reset_all();
    card_new(0, ZK_ID_Z2, 0x00200000UL, fl);
    c = &cards[0];
    c->line = 2;
    CHECK(loaded("intr=2") == 0, "load intr=2");
    CHECK(strstr(host_console, "INT2 receive") != NULL, "INT2 self-test passed");
    s_open(&s, 0);
    s_bind(&s, 0x0800);
    s_drop(&s);
    rx(c, 300, 3);
    card_pass();
    host_interrupts();
    st = s_status(&s);
    CHECK(st.irq_claims == 1 && st.int6_claims == 0 && st.rx_delivered == 1, "level 2 drained it");
    CHECK(c->enabled == 1, "interrupt back on");
    unload_all(&s, 1);
}

static void
t_wrong_line(int said, int wired)
{
    strm_t s;
    struct card *c;
    zz9knet_status_t st;
    char p[16], what[96];

    reset_all();
    card_new(0, ZK_ID_Z2, 0x00200000UL, fl);
    c = &cards[0];
    c->line = wired;
    snprintf(p, sizeof p, "intr=%d", said);
    CHECK(loaded(p) == 0, "load");
    s_open(&s, 0);
    s_bind(&s, 0x0800);
    s_drop(&s);
    rx(c, 100, 1);
    card_pass();
    host_interrupts();
    ticks(2);
    st = s_status(&s);
    snprintf(what, sizeof what, "intr=%d, card on level %d: polled, said", said, wired);
    CHECK(st.intr_mode == ZZ9KNET_MODE_POLLED && st.irq_fallbacks == 1 &&
	  strstr(host_console, wired == 6 ? "interrupts on level 6, not 2" : "interrupts on level 2, not 6"),
	  what);
    CHECK(c->enabled == 0 && c->pending == 0, "the card's interrupt off");
    CHECK(st.rx_delivered == 1, "the frame delivered by polling");
    CHECK(host_l6_storm < 64, "the level-6 storm bounded");
    unload_all(&s, 1);
}

static void
t_int_dead()
{
    strm_t s;
    struct card *c;
    zz9knet_status_t st;

    reset_all();
    card_new(0, ZK_ID_Z2, 0x00200000UL, fl);
    c = &cards[0];
    c->int_dead = 1;
    loaded("intr=6");
    s_open(&s, 0);
    s_bind(&s, 0x0800);
    s_drop(&s);
    rx(c, 100, 1);
    ticks(ZK_STUCK_TICKS + 1);
    st = s_status(&s);
    CHECK(st.intr_mode == ZZ9KNET_MODE_POLLED && strstr(host_console, "interrupts stopped"),
	  "no interrupt from the card: polled, said");
    CHECK(st.rx_delivered == 1, "delivered by polling");
    unload_all(&s, 1);
}

static void
t_selftest_fail()
{
    reset_all();
    card_new(0, ZK_ID_Z2, 0x00200000UL, fl);
    host_l6_dead = 1;
    CHECK(loaded("intr=6") == 0, "load");
    CHECK(strstr(host_console, "polled (interrupt self-test failed)") != NULL, "self-test failed: polled");
    CHECK(host_attached(2) == 0 && host_attached(6) == 0, "nothing left attached");
    CHECK(cards[0].enabled == 0, "the card's interrupt off");
    CHECK(zz9knet_unload() == 0, "unload");

    reset_all();
    card_new(0, ZK_ID_Z2, 0x00200000UL, fl);
    host_attach_fail = 6;
    CHECK(loaded("intr=6") == 0, "load");
    CHECK(strstr(host_console, "level-6 attach failed") && host_attached(2) == 0, "attach failure: polled, level 2 detached");
    CHECK(zz9knet_unload() == 0, "unload");

    reset_all();
    card_new(0, ZK_ID_Z2, 0x00200000UL, fl);
    CHECK(loaded("intr=5") == 0 && strstr(host_console, "intr=5 is not 0, 2 or 6"), "a bad intr: polled, said");
    CHECK(zz9knet_unload() == 0, "unload");
}

static void
t_mac()
{
    strm_t s[2];
    zz9knet_status_t st;
    unsigned char want[6] = { 0x02, 0x66, 0x01, 0x00, 0x00, 0x03 };
    unsigned char want1[6] = { 0x02, 0x66, 0x01, 0x00, 0x00, 0x04 };

    reset_all();
    card_new(0, ZK_ID_Z2, 0x00200000UL, fl);
    card_new(1, ZK_ID_Z3, 0x40000000UL, fl);
    CHECK(loaded("intr=0 mac=02:66:01:00:00:03 mac1=02-66-01-00-00-04") == 0, "load two cards");
    CHECK(memcmp(cards[0].mac, want, 6) == 0 && memcmp(cards[1].mac, want1, 6) == 0, "both cards given their address");
    CHECK(cards[0].mac_hi_writes == 2 && cards[0].mac_mid_writes == 2 && cards[0].mac_lo_writes == 1,
	  "the first two words twice, the last once");
    {
	char l0[160], l1[160];
	snprintf(l0, sizeof l0, "zzn0: ZZ9000, Zorro 2 at 0x200000, %s, 02:66:01:00:00:03 (set by mac=)", fwtext(fl));
	snprintf(l1, sizeof l1, "zzn1: ZZ9000, Zorro 3 at 0x40000000, %s, 02:66:01:00:00:04 (set by mac=)", fwtext(fl));
	CHECK(strstr(host_console, l0) && strstr(host_console, l1), "units 0 and 1, Zorro II first");
    }
    s_open(&s[0], 0);
    s_open(&s[1], 1);
    st = s_status(&s[1]);
    CHECK(st.unit == 1 && st.mac_source == ZZ9KNET_MAC_PARAM && st.mac_readback == 1 &&
	  memcmp(st.card_mac, bmac, 6) == 0, "unit 1's record: set, read back, the card's own kept as card_mac");
    s_bind(&s[1], 0x0800);
    s_drop(&s[1]);
    rx(&cards[1], 100, 2);
    ticks(1);
    CHECK(s_count(&s[1], DL_UNITDATA_IND) == 1 && s_count(&s[0], DL_UNITDATA_IND) == 0, "the frame to unit 1's stream only");
    CHECK(fl == K_MNT || (cards[0].restarts == 1 && cards[1].restarts == 1), "2.8: the address restarted receive, before the start");
    unload_all(s, 2);

    reset_all();
    card_new(0, ZK_ID_Z2, 0x00200000UL, fl);
    CHECK(loaded("mac=01:00:5e:00:00:01") == 0 && strstr(host_console, "is not an address") &&
	  memcmp(cards[0].mac, bmac, 6) == 0, "a group address refused, the card's own kept");
    CHECK(zz9knet_unload() == 0, "unload");
    reset_all();
    card_new(0, ZK_ID_Z2, 0x00200000UL, fl);
    CHECK(loaded("mac=02:66:01:00:00") == 0 && strstr(host_console, "is not an address"), "a short address refused");
    CHECK(zz9knet_unload() == 0, "unload");
    reset_all();
    card_new(0, ZK_ID_Z2, 0x00200000UL, fl);
    memcpy(cards[0].mac_was, bmac, 6);
    cards[0].mac_stuck = 1;
    CHECK(loaded("mac=02:66:01:00:00:03") == 0 && strstr(host_console, "did not read back"), "a card that does not take it: said");
    CHECK(zz9knet_unload() == 0, "unload");
    reset_all();
    card_new(0, ZK_ID_Z2, 0x00200000UL, fl);
    CHECK(loaded("mac=card") == 0 && memcmp(cards[0].mac, bmac, 6) == 0 && cards[0].mac_lo_writes == 0,
	  "mac=card: nothing written");
    CHECK(zz9knet_unload() == 0, "unload");
}

static void
t_busy_halt()
{
    strm_t s;

    reset_all();
    card_new(0, ZK_ID_Z2, 0x00200000UL, fl);
    loaded("intr=6");
    s_open(&s, 0);
    CHECK(zz9knet_unload() == EBUSY, "an open stream: EBUSY");
    zz9knet_halt();
    CHECK(cards[0].enabled == 0 && !host_tick_armed(), "halt: the interrupt off, the tick stopped");
    {
	strm_t t;
	CHECK(s_open(&t, 1) == ENXIO, "no board 1: ENXIO");
	CHECK(s_open(&t, 0x12) == ENXIO, "no board 2: ENXIO");
    }
    s_close(&s);
    CHECK(zz9knet_unload() == 0, "unload after close");
}

static void
t_preload_window()
{
    strm_t s;
    zz9knet_status_t st;

    /* a frame waiting before the driver: MNT, released, not delivered; 2.8, unread, so taken */
    reset_all();
    card_new(0, ZK_ID_Z2, 0x00200000UL, fl);
    rx(&cards[0], 100, 1);
    loaded("");
    s_open(&s, 0);
    s_bind(&s, 0x0800);
    s_drop(&s);
    rx(&cards[0], 100, 2);
    ticks(1);
    st = s_status(&s);
    if (fl == K_MNT)
	CHECK(st.rx_delivered == 1 && s.head.up_first && ind_ok(s.head.up_first, 100, 2),
	      "MNT: the frame from before the load released; the next delivered");
    else
	CHECK(st.rx_delivered == 2 && s.head.up_first && ind_ok(s.head.up_first, 100, 1) &&
	      cards[0].releases == 2 && cards[0].refused_releases == 0,
	      "2.8: the frame from before the load taken, then the next");
    unload_all(&s, 1);
}

static void
t_emu_flow()
{
    strm_t s;
    zz9knet_status_t st;
    int i;

    reset_all();
    card_new(0, ZK_ID_Z3, 0x40000000UL, 1);
    loaded("intr=6");
    s_open(&s, 0);
    s_bind(&s, 0x0800);
    s_drop(&s);
    for (i = 0; i < 100; i++) {
	rx(&cards[0], 64 + i, i);
	if (i % 7 == 0) {
	    card_pass();
	    host_interrupts();
	}
    }
    card_pass();
    host_interrupts();
    ticks(3);
    st = s_status(&s);
    CHECK(st.rx_delivered == 100 && st.rx_gap == 0, "emulator: 100 frames, no gap");
    CHECK(cards[0].refused_releases == 0, "emulator: every release taken");
    unload_all(&s, 1);
}

/* R1: a release carries the frame's serial; an empty window is never released */
static void
t_ack_serial()
{
    strm_t s;
    struct card *c;
    zz9knet_status_t st;
    int i;

    reset_all();
    card_new(0, ZK_ID_Z3, 0x40000000UL, fl);
    c = &cards[0];
    CHECK(loaded("intr=6") == 0, "load intr=6");
    s_open(&s, 0);
    s_bind(&s, 0x0800);
    s_drop(&s);

    /*
     * Empty claims (interrupts with nothing to show, as a 2.8.x card's
     * stale header gives), the window empty: nothing written to ETH_RX.  On
     * the third a frame arrives just after the driver read the empty
     * window: the release that follows three empty claims must not take it.
     */
    c->pending = 1;
    host_interrupts();
    c->pending = 1;
    host_interrupts();
    c->land_len = mkframe(c->land, c->mac, 0x0800, 60, 42);
    c->pending = 1;
    host_interrupts();
    st = s_status(&s);
    s_drop(&s);
    CHECK(st.rx_empty_claims == ZK_EMPTY_CLAIMS && c->land_len == 0, "three empty claims; the frame arrived in the third");
    CHECK(c->releases == 0 && c->n == 1, "nothing written: the frame is still held");
    card_pass();
    host_interrupts();
    st = s_status(&s);
    CHECK(st.rx_delivered == 1 && s.head.up_first && ind_ok(s.head.up_first, 60, 42), "and delivered");
    s_drop(&s);

    for (i = 0; i < 10; i++)
	rx(c, 80, i);
    card_pass();
    host_interrupts();
    st = s_status(&s);
    CHECK(st.rx_delivered == 11, "ten more delivered");
    CHECK(c->releases == 11 && c->odd_releases == 0 && c->refused_releases == 0,
	  "eleven releases, each with its serial");
    unload_all(&s, 1);
}

/* R2: the 2.8 line's receive-side restart; MNT's old frame shown again is never taken */
static void
t_restart(int intr)
{
    strm_t s;
    struct card *c;
    zz9knet_status_t st;
    int i;

    reset_all();
    card_new(0, ZK_ID_Z2, 0x00200000UL, fl);
    c = &cards[0];
    CHECK(loaded(intr ? "intr=6" : "") == 0, "load");
    s_open(&s, 0);
    s_bind(&s, 0x0800);
    s_drop(&s);
    for (i = 0; i < 20; i++) {
	rx(c, 60, i);
	ticks(1);
    }
    st = s_status(&s);
    s_drop(&s);
    CHECK(st.rx_delivered == 20, "twenty delivered");
    if (fl == K_MNT) {
	/* the window shows the last slot's frame again, behind the rule, for a long time */
	ticks(5 * HZ);
	CHECK(s.head.up_first == NULL, "MNT: an old frame shown for five seconds is not delivered");
	st = s_status(&s);
	CHECK(st.rx_delivered == 20 && st.rx_resyncs == 0, "MNT: nor taken");
	unload_all(&s, 1);
	return;
    }
    card_restart(c);		/* serials from 2 again: behind the last taken (21) */
    rx(c, 60, 100);
    rx(c, 60, 101);
    rx(c, 60, 102);
    card_pass();
    host_interrupts();
    ticks(1);
    st = s_status(&s);
    CHECK(st.rx_delivered == 20, "2.8: not taken at once (a header may be a few ms old)");
    ticks(ZK_RESYNC_TICKS + 1);
    st = s_status(&s);
    CHECK(st.rx_delivered == 23 && st.rx_resyncs == 1 && st.rx_nudges == 0 && st.rx_last_serial == 4,
	  "2.8: after the restart, all three delivered within a few ticks, one resync, none lost");
    CHECK(c->refused_releases == 0 && c->odd_releases == 0 && c->n == 0, "2.8: each released with its serial");
    CHECK(st.rx_gap == 0, "2.8: no gap counted for the restart");
    s_drop(&s);
    rx(c, 60, 103);
    ticks(1);
    st = s_status(&s);
    CHECK(st.rx_delivered == 24 && st.rx_resyncs == 1, "2.8: the next frame by the rule again");
    unload_all(&s, 1);
}

/* R4: the 2.8 line's frame 2 bytes later (length bit 15); MNT never sets it */
static void
t_offset2(int z3)
{
    strm_t s;
    struct card *c;
    zz9knet_status_t st;
    unsigned char f[1600];
    int n;

    reset_all();
    card_new(0, z3 ? ZK_ID_Z3 : ZK_ID_Z2, z3 ? 0x40000000UL : 0x00200000UL, fl);
    c = &cards[0];
    CHECK(loaded("") == 0, "load");
    s_open(&s, 0);
    s_bind(&s, 0x0800);
    s_drop(&s);
    if (fl == K_FW28) {
	c->offset2 = 1;
	rx(c, 1500, 9);
	rx(c, 46, 10);
	ticks(1);
	st = s_status(&s);
	CHECK(st.rx_delivered == 2 && st.rx_offset2 == 2 && st.rx_bad_size == 0, "2.8: offset2 frames delivered");
	CHECK(s.head.up_first && ind_ok(s.head.up_first, 1500, 9) && s.head.up_first->b_next &&
	      ind_ok(s.head.up_first->b_next, 46, 10), "2.8: whole, the longest and the shortest");
    } else {
	/* a length word with bit 15 on MNT's firmware is no frame: counted, released */
	n = mkframe(f, c->mac, 0x0800, 46, 1);
	card_receive(c, f, n);
	c->slot[c->n - 1].len |= ZK_LEN_OFFSET2;
	rx(c, 46, 2);
	ticks(1);
	st = s_status(&s);
	CHECK(st.rx_bad_size == 1 && st.rx_offset2 == 0 && st.rx_delivered == 1, "MNT: bit 15 is a bad length");
    }
    unload_all(&s, 1);
}

/* R5: the link from 0x8A bit 8, where the card says it has it */
static void
t_link()
{
    strm_t s;
    struct card *c;
    zz9knet_status_t st;

    reset_all();
    card_new(0, ZK_ID_Z3, 0x40000000UL, fl);
    c = &cards[0];
    c->link = 0;
    CHECK(loaded("") == 0, "load");
    s_open(&s, 0);
    st = s_status(&s);
    if (fl == K_MNT) {
	CHECK(st.link == ZZ9KNET_LINK_UNKNOWN && st.eth_caps == 0, "MNT: 0x8A reads 0, no link known");
	CHECK(strstr(host_console, "link") == NULL, "MNT: nothing said about a link");
	unload_all(&s, 1);
	return;
    }
    CHECK(st.link == ZZ9KNET_LINK_WAITING && st.eth_caps == 0x0007, "2.8: no link yet");
    CHECK(strstr(host_console, "polled, no link yet\n") != NULL, "2.8: said at load");
    c->link = 1;
    ticks(ZK_LINK_TICKS);
    st = s_status(&s);
    CHECK(st.link == ZZ9KNET_LINK_UP && strstr(host_console, "zzn0: link up"), "2.8: link up, said");
    unload_all(&s, 1);

    /* 2.8.0: multicast only, no link capability */
    reset_all();
    card_new(0, ZK_ID_Z3, 0x40000000UL, fl);
    cards[0].caps = 0x0001;
    cards[0].fw = 0x0208;
    CHECK(loaded("") == 0, "load");
    s_open(&s, 0);
    st = s_status(&s);
    CHECK(st.link == ZZ9KNET_LINK_UNKNOWN && st.fw_line == ZZ9KNET_LINE_28, "2.8.0: the 2.8 line, no link known");
    unload_all(&s, 1);
}

/* the detection and fwline= */
static void
t_fwline()
{
    strm_t s;
    zz9knet_status_t st;

    /* a 2.8-line card whose version reads low still says so by its capability word */
    reset_all();
    card_new(0, ZK_ID_Z2, 0x00200000UL, K_FW28);
    cards[0].fw = 0x0107;
    CHECK(loaded("") == 0, "load");
    s_open(&s, 0);
    st = s_status(&s);
    CHECK(st.fw_line == ZZ9KNET_LINE_28, "caps bit 0 alone: the 2.8 line");
    unload_all(&s, 1);

    reset_all();
    card_new(0, ZK_ID_Z2, 0x00200000UL, K_FW28);
    CHECK(loaded("fwline=mnt") == 0, "load fwline=mnt");
    s_open(&s, 0);
    st = s_status(&s);
    CHECK(st.fw_line == ZZ9KNET_LINE_MNT && st.fw_line_set && strstr(host_console, "(MNT line, set by fwline=)"),
	  "fwline=mnt overrides, said");
    unload_all(&s, 1);

    reset_all();
    card_new(0, ZK_ID_Z2, 0x00200000UL, K_MNT);
    CHECK(loaded("fwline=2.8") == 0, "load fwline=2.8");
    s_open(&s, 0);
    st = s_status(&s);
    CHECK(st.fw_line == ZZ9KNET_LINE_28 && strstr(host_console, "(2.8 line, set by fwline=)"), "fwline=2.8 overrides");
    unload_all(&s, 1);

    reset_all();
    card_new(0, ZK_ID_Z2, 0x00200000UL, K_MNT);
    CHECK(loaded("fwline=3") == 0 && strstr(host_console, "fwline=3 is not auto, mnt or 2.8; auto") &&
	  strstr(host_console, "(MNT line)"), "a bad fwline: detected, said");
    CHECK(zz9knet_unload() == 0, "unload");
}

/* each test leaves no message allocated */
#define T(call) do { int live0 = host_live; call; \
	if (host_live != live0) { fails++; printf("FAIL %s: %d messages not freed\n", #call, host_live - live0); } } while (0)

static void
suite(int kind, char *name)
{
    fl = kind;
    fl_name = name;
    T(t_nocard());
    T(t_polled_basic(fl, 0));
    T(t_polled_basic(fl, 1));
    T(t_gap_and_wrap());
    T(t_wedge_polled());
    T(t_badsize_nomem());
    T(t_int6());
    T(t_int2());
    T(t_wrong_line(2, 6));
    T(t_wrong_line(6, 2));
    T(t_int_dead());
    T(t_selftest_fail());
    T(t_mac());
    T(t_busy_halt());
    T(t_preload_window());
    T(t_ack_serial());
    T(t_restart(0));
    T(t_restart(1));
    T(t_offset2(0));
    T(t_offset2(1));
    T(t_link());
}

int
main()
{
    suite(K_MNT, "MNT");
    suite(K_FW28, "2.8");
    fl_name = "emulator";
    T(t_polled_basic(K_EMU, 0));
    T(t_polled_basic(K_EMU, 1));
    T(t_emu_flow());
    fl_name = "detection";
    T(t_fwline());
    if (host_live != 0)
	printf("FAIL: %d messages not freed\n", host_live), fails++;
    printf("t_net: %d checks, %d failed\n", checks, fails);
    return fails != 0;
}
