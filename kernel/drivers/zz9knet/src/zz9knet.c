/*
 * zz9knet.c -- MNT ZZ9000 ethernet for Amix: the STREAMS/DLPI provider,
 * interrupts, the tick and the module's entry points.  The card's access is
 * in zk_board.c; its behaviour, with sources, in docs/facts.md.
 *
 * DLPI: a Style 1 connectionless ethernet provider, as the system's network
 * set-up expects of every ethernet driver (ifup, dhcpc).  Minor number:
 * board in the low nibble, stream slot + 1 in the high one, which the open
 * rewrites (the stock aen driver's scheme, so slink's two opens of
 * /dev/zzn0 get two streams).
 *
 * INTERRUPTS.  The module parameter intr says which line the card raises:
 *   0 (the default)  polled: the card's interrupt stays off and the tick
 *                    drains every clock tick;
 *   6                INT6, the card's default (EXTER).  No spl masks level 6
 *                    in these kernels, so the level-6 handler calls nothing
 *                    of the kernel: it turns the card's interrupt off (which
 *                    also clears it), notes the work and raises PORTS from
 *                    software; the level-2 handler drains at IPL 4 and turns
 *                    the card's interrupt back on;
 *   2                INT2 (PORTS), when the card is set up for it: the
 *                    level-2 handler drains at IPL 4.
 * In both interrupt modes a handler sits on each line.  The one on the line
 * the card was not said to use turns the card's interrupt off when the card
 * raises it there, and the tick then polls and says so once: an interrupt
 * nobody acknowledges would otherwise hold its line asserted.  At load a
 * self-test raises the chosen line from software and checks that the
 * handlers see it (the card itself interrupts only while it holds a frame,
 * so it cannot be asked to); after that the tick checks that the card's
 * interrupts come: a new frame that waits ZK_STUCK_TICKS ticks with no claim
 * puts the board back to polled, said once.
 *
 * LEVELS.  Every card access but the level-6 handler's and the driver's
 * shared state run at IPL 4 (splzk()): the level-2 handler raises to it,
 * the tick runs there, and the write side raises to it around the card.
 *
 * Written for this repository from its own xsurf and z3660eth drivers (MIT)
 * and from the card's facts; no code from the maker's or anyone else's
 * ZZ9000 drivers or firmware, nor from the emulator (see NOTICE).
 *
 * Copyright (c) 2026 Jussi Alanärä.  MIT licence, see LICENSE.
 */
#include "zzk.h"
#include "zz9knet.h"

#define ZK_MAJOR	57	/* the registry's c 57 zz9knet; = .moddata majors */
#define blklen(m)	((int)((m)->b_wptr - (m)->b_rptr))

static int	zkopen(), zkclose(), zkwput(), zkwsrv();
static int	zk_proto(), zk_proto1(), zk_xmit(), zk_int2(), zk_int6();
static void	zk_ioctl(), zk_wdrain(), zk_tick();

static struct module_info zk_minfo = {
    0x7a7a, "zzn", ZK_ETHERMIN, ZK_ETHERMTU, ZK_HIWAT, ZK_LOWAT,
};
static struct qinit zk_rinit = {
    NULL, NULL, zkopen, zkclose, NULL, &zk_minfo, NULL,
};
static struct qinit zk_winit = {
    zkwput, zkwsrv, NULL, NULL, NULL, &zk_minfo, NULL,
};
struct streamtab zz9knetinfo = {
    &zk_rinit, &zk_winit, NULL, NULL,
};

zk_board_t	zk_board[ZK_MAXBOARDS] = { { 0 } };
int		zk_nboards = 0;
static int	zk_tick_id, zk_tick_on;
static long	zk_intr_param;
static unsigned char zk_bcast[ZK_ETHERADDRL] = {
    0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
};
/* the frame being sent, longword-aligned: 14 + 1500 and the pad to a longword */
static zk_u32 zk_txbuf[(ZK_ETHERHDR + ZK_ETHERMTU + 3) / 4 + 1];

/* the line the card raised when it was said to use the other one (0 = none) */
static volatile int zk_wrong[ZK_MAXBOARDS];

/* ------------------------------------------------------------------------
 * open and close
 * --------------------------------------------------------------------- */
static int
zkopen(q, devp, flag, sflag, credp)
queue_t *q;
dev_t *devp;
int flag, sflag;
cred_t *credp;
{
    int minor_device, bi, si, s;
    zk_board_t *b;
    zk_stream_t *sp;

    if (sflag == MODOPEN || sflag == CLONEOPEN)
	return EINVAL;
    minor_device = getminor(*devp);
    bi = minor_device & 0x0f;
    si = (minor_device & 0xf0) >> 4;
    if (bi >= zk_nboards || !zk_board[bi].present)
	return ENXIO;
    b = &zk_board[bi];

    s = splzk();
    if (si == 0) {
	for (si = 0; si < ZK_MAXDEV; si++)
	    if (b->s[si].q == NULL)
		break;
    } else
	si--;
    if (si >= ZK_MAXDEV) {
	splx(s);
	return ENOSPC;
    }
    sp = &b->s[si];
    if (sp->q) {
	splx(s);
	return EBUSY;
    }
    q->q_ptr = (char *)sp;
    WR(q)->q_ptr = (char *)sp;
    sp->board = bi;
    sp->state = DL_UNBOUND;
    sp->sap = 0;
    sp->q = q;			/* last: the delivery routes on it */
    b->ifs.ifs_active = 1;
    splx(s);

    *devp = makedevice(getmajor(*devp), ((si + 1) << 4) | bi);
    return 0;
}

static int
zkclose(q)
queue_t *q;
{
    zk_stream_t *sp = (zk_stream_t *)q->q_ptr;
    zk_board_t *b;
    int i, s;

    if (sp == NULL)
	return 0;
    b = &zk_board[sp->board];
    s = splzk();
    sp->q = NULL;
    sp->state = DL_UNBOUND;
    sp->sap = 0;
    q->q_ptr = NULL;
    WR(q)->q_ptr = NULL;
    for (i = 0; i < ZK_MAXDEV; i++)
	if (b->s[i].q)
	    break;
    if (i >= ZK_MAXDEV)
	b->ifs.ifs_active = 0;
    splx(s);
    return 0;
}

/* ------------------------------------------------------------------------
 * the write side
 * --------------------------------------------------------------------- */
static int
zkwput(q, mp)
queue_t *q;
mblk_t *mp;
{
    switch (mp->b_datap->db_type) {
    case M_FLUSH:
	if (*mp->b_rptr & FLUSHW) {
	    flushq(q, FLUSHALL);
	    *mp->b_rptr &= ~FLUSHW;
	}
	if (*mp->b_rptr & FLUSHR)
	    qreply(q, mp);
	else
	    freemsg(mp);
	break;

    case M_PROTO:
    case M_PCPROTO:
	/* behind what is queued, in order; queued when it must wait */
	if (q->q_first || !zk_proto(q, mp))
	    putq(q, mp);
	break;

    case M_IOCTL:
    case M_IOCDATA:
	zk_ioctl(q, mp);
	break;

    default:
	freemsg(mp);
	break;
    }
    return 0;
}

static int
zkwsrv(q)
queue_t *q;
{
    zk_wdrain(q);
    return 0;
}

/*
 * Run a write queue: each message is handled or, when it must wait (no
 * memory for an acknowledgement), put back at the head and the queue left.
 * The tick calls this again, so nothing waits for a back-enable.
 */
static void
zk_wdrain(q)
queue_t *q;
{
    mblk_t *mp;

    while ((mp = getq(q)) != NULL) {
	if (!zk_proto(q, mp)) {
	    putbq(q, mp);
	    break;
	}
    }
}

static void
zk_wqueues(b)
zk_board_t *b;
{
    int i;

    for (i = 0; i < ZK_MAXDEV; i++)
	if (b->s[i].q && WR(b->s[i].q)->q_first)
	    zk_wdrain(WR(b->s[i].q));
}

/* ------------------------------------------------------------------------
 * DLPI
 * --------------------------------------------------------------------- */

/* DL_OK_ACK; 0 when there is no memory (the request waits) */
static int
zk_ok_ack(q, mp, prim)
queue_t *q;
mblk_t *mp;
ulong prim;
{
    mblk_t *a;
    dl_ok_ack_t *ok;

    if ((a = allocb(sizeof(dl_ok_ack_t), BPRI_MED)) == NULL)
	return 0;
    a->b_datap->db_type = M_PCPROTO;
    ok = (dl_ok_ack_t *)a->b_wptr;
    ok->dl_primitive = DL_OK_ACK;
    ok->dl_correct_primitive = prim;
    a->b_wptr += sizeof(dl_ok_ack_t);
    freemsg(mp);
    qreply(q, a);
    return 1;
}

/* DL_ERROR_ACK; 0 when there is no memory */
static int
zk_error_ack(q, mp, prim, err)
queue_t *q;
mblk_t *mp;
ulong prim, err;
{
    mblk_t *a;
    dl_error_ack_t *e;

    if ((a = allocb(sizeof(dl_error_ack_t), BPRI_MED)) == NULL)
	return 0;
    a->b_datap->db_type = M_PCPROTO;
    e = (dl_error_ack_t *)a->b_wptr;
    e->dl_primitive = DL_ERROR_ACK;
    e->dl_error_primitive = prim;
    e->dl_errno = err;
    e->dl_unix_errno = 0;
    a->b_wptr += sizeof(dl_error_ack_t);
    freemsg(mp);
    qreply(q, a);
    return 1;
}

/*
 * One DLPI request.  1 when it is done with (answered, sent or dropped), 0
 * when it must wait and stays the caller's, untouched.  State changes only
 * once the answer exists, so a request that waits and is retried acts once.
 */
static int
zk_proto(q, mp)
queue_t *q;
mblk_t *mp;
{
    zk_stream_t *sp = (zk_stream_t *)q->q_ptr;
    ulong prim;

    if (sp && blklen(mp) >= (int)sizeof(ulong))
	prim = ((union DL_primitives *)mp->b_rptr)->dl_primitive;
    else
	prim = DL_UNITDATA_REQ;		/* dropped by zk_proto1 */
    if (zk_proto1(q, mp))
	return 1;
    if (prim != DL_UNITDATA_REQ)	/* an answer waits for memory */
	zk_board[sp->board].st.ack_retries++;
    return 0;
}

static int
zk_proto1(q, mp)
queue_t *q;
mblk_t *mp;
{
    zk_stream_t *sp = (zk_stream_t *)q->q_ptr;
    zk_board_t *b;
    ulong prim;

    if (sp == NULL || blklen(mp) < (int)sizeof(ulong)) {
	freemsg(mp);
	return 1;
    }
    b = &zk_board[sp->board];
    prim = ((union DL_primitives *)mp->b_rptr)->dl_primitive;

    switch (prim) {
    case DL_UNITDATA_REQ:
	return zk_xmit(q, b, sp, mp);

    case DL_ATTACH_REQ:
    case DL_DETACH_REQ:
	/* Style 1: nothing to attach; acknowledged, as the clients expect */
	return zk_ok_ack(q, mp, prim);

    case DL_UNBIND_REQ:
	if (!zk_ok_ack(q, mp, prim))
	    return 0;
	sp->state = DL_UNBOUND;
	sp->sap = 0;
	return 1;

    case DL_BIND_REQ:
    {
	dl_bind_req_t *req = (dl_bind_req_t *)mp->b_rptr;
	dl_bind_ack_t *ack;
	mblk_t *a;
	ulong sap;

	if (blklen(mp) < (int)sizeof(dl_bind_req_t))
	    return zk_error_ack(q, mp, prim, (ulong)DL_BADPRIM);
	sap = req->dl_sap;
	if (sap > 0xffff)
	    return zk_error_ack(q, mp, prim, (ulong)DL_BADSAP);
	if ((a = allocb(sizeof(dl_bind_ack_t) + ZK_ETHERADDRL, BPRI_MED)) == NULL)
	    return 0;
	a->b_datap->db_type = M_PCPROTO;
	ack = (dl_bind_ack_t *)a->b_wptr;
	ack->dl_primitive = DL_BIND_ACK;
	ack->dl_sap = sap;
	ack->dl_addr_length = ZK_ETHERADDRL;
	ack->dl_addr_offset = sizeof(dl_bind_ack_t);
	ack->dl_max_conind = 0;
	ack->dl_growth = 0;
	a->b_wptr += sizeof(dl_bind_ack_t);
	bcopy((caddr_t)b->mac, (caddr_t)a->b_wptr, ZK_ETHERADDRL);
	a->b_wptr += ZK_ETHERADDRL;
	sp->sap = (unsigned short)sap;
	sp->state = DL_IDLE;
	freemsg(mp);
	qreply(q, a);
	return 1;
    }

    case DL_INFO_REQ:
    {
	dl_info_ack_t *ack;
	mblk_t *a;

	if ((a = allocb(sizeof(dl_info_ack_t) + ZK_ETHERADDRL, BPRI_MED)) == NULL)
	    return 0;
	a->b_datap->db_type = M_PCPROTO;
	ack = (dl_info_ack_t *)a->b_wptr;
	bzero((caddr_t)ack, sizeof(dl_info_ack_t));
	ack->dl_primitive = DL_INFO_ACK;
	ack->dl_max_sdu = ZK_ETHERMTU;
	ack->dl_min_sdu = 1;
	ack->dl_addr_length = ZK_ETHERADDRL;
	ack->dl_mac_type = DL_ETHER;
	ack->dl_current_state = sp->state;
	ack->dl_max_idu = ZK_ETHERMTU;
	ack->dl_service_mode = DL_CLDLS;
	ack->dl_provider_style = DL_STYLE1;
	a->b_wptr += sizeof(dl_info_ack_t);
	if (sp->state == DL_IDLE) {
	    ack->dl_addr_offset = sizeof(dl_info_ack_t);
	    bcopy((caddr_t)b->mac, (caddr_t)a->b_wptr, ZK_ETHERADDRL);
	    a->b_wptr += ZK_ETHERADDRL;
	}
	freemsg(mp);
	qreply(q, a);
	return 1;
    }

    default:
	return zk_error_ack(q, mp, prim, (ulong)DL_BADPRIM);
    }
}

/*
 * DL_UNITDATA_REQ: a 6-byte destination inside the request block, the type
 * from the stream's bound SAP, the data from the M_DATA blocks (at most 1500
 * bytes), padded with zeros to 60.  The card sends it at once, so nothing
 * waits; a malformed request or one on an unbound stream is dropped and
 * counted.
 */
static int
zk_xmit(q, b, sp, mp)
queue_t *q;
zk_board_t *b;
zk_stream_t *sp;
mblk_t *mp;
{
    dl_unitdata_req_t *dp = (dl_unitdata_req_t *)mp->b_rptr;
    unsigned char *t = (unsigned char *)zk_txbuf;
    ulong off;
    mblk_t *m;
    int s, len, room, n;

    if (blklen(mp) < (int)sizeof(dl_unitdata_req_t) ||
	dp->dl_dest_addr_length < ZK_ETHERADDRL) {
	b->st.tx_bad_req++;
	b->ifs.ifs_oerrors++;
	freemsg(mp);
	return 1;
    }
    off = dp->dl_dest_addr_offset;
    if (off > (ulong)(blklen(mp) - ZK_ETHERADDRL)) {
	b->st.tx_bad_req++;
	b->ifs.ifs_oerrors++;
	freemsg(mp);
	return 1;
    }
    if (sp->state != DL_IDLE) {
	b->st.tx_unbound++;
	b->ifs.ifs_oerrors++;
	freemsg(mp);
	return 1;
    }

    s = splzk();
    if (!b->running) {
	splx(s);
	b->ifs.ifs_oerrors++;
	freemsg(mp);
	return 1;
    }
    bcopy((caddr_t)mp->b_rptr + off, (caddr_t)&t[0], ZK_ETHERADDRL);
    bcopy((caddr_t)b->mac, (caddr_t)&t[6], ZK_ETHERADDRL);
    t[12] = (sp->sap >> 8) & 0xff;
    t[13] = sp->sap & 0xff;
    len = ZK_ETHERHDR;
    room = ZK_ETHERMTU;
    for (m = mp->b_cont; m && room > 0; m = m->b_cont) {
	n = blklen(m);
	if (n <= 0)
	    continue;
	if (n > room)
	    n = room;
	bcopy((caddr_t)m->b_rptr, (caddr_t)&t[len], n);
	len += n;
	room -= n;
    }
    if (len < ZK_ETHERMIN) {
	bzero((caddr_t)&t[len], ZK_ETHERMIN - len);
	len = ZK_ETHERMIN;
    }
    (void)zk_send(b, t, len);
    splx(s);
    freemsg(mp);
    return 1;
}

/*
 * A received frame (zk_board.c), `len' bytes from the destination address
 * on: to every stream bound to its type when it is for this station or
 * broadcast.
 */
void
zk_deliver(b, frame, len)
zk_board_t *b;
unsigned char *frame;
int len;
{
    unsigned short type = (frame[12] << 8) | frame[13];
    int j, matched = 0, dlen = len - ZK_ETHERHDR;
    zk_stream_t *sp;
    mblk_t *mp;
    dl_unitdata_ind_t *dp;

    for (j = 0, sp = b->s; j < ZK_MAXDEV; j++, sp++) {
	if (sp->q == NULL || sp->state != DL_IDLE || sp->sap != type)
	    continue;
	matched = 1;
	if (bcmp((char *)frame, (char *)b->mac, ZK_ETHERADDRL) &&
	    bcmp((char *)frame, (char *)zk_bcast, ZK_ETHERADDRL)) {
	    b->st.rx_not_for_us++;
	    continue;
	}
	if (!canput(sp->q->q_next)) {
	    b->st.rx_couldnt_put++;
	    continue;
	}
	if ((mp = allocb(sizeof(dl_unitdata_ind_t) + 2 * ZK_ETHERADDRL,
			 BPRI_MED)) == NULL) {
	    b->st.rx_nomem++;
	    continue;
	}
	if ((mp->b_cont = allocb(dlen, BPRI_MED)) == NULL) {
	    freemsg(mp);
	    b->st.rx_nomem++;
	    continue;
	}
	mp->b_datap->db_type = M_PROTO;
	dp = (dl_unitdata_ind_t *)mp->b_wptr;
	dp->dl_primitive = DL_UNITDATA_IND;
	dp->dl_dest_addr_length = ZK_ETHERADDRL;
	dp->dl_dest_addr_offset = sizeof(dl_unitdata_ind_t);
	dp->dl_src_addr_length = ZK_ETHERADDRL;
	dp->dl_src_addr_offset = sizeof(dl_unitdata_ind_t) + ZK_ETHERADDRL;
	dp->dl_reserved = 0;
	mp->b_wptr += sizeof(dl_unitdata_ind_t);
	bcopy((caddr_t)frame, (caddr_t)mp->b_wptr, ZK_ETHERADDRL);
	mp->b_wptr += ZK_ETHERADDRL;
	bcopy((caddr_t)frame + 6, (caddr_t)mp->b_wptr, ZK_ETHERADDRL);
	mp->b_wptr += ZK_ETHERADDRL;
	mp->b_cont->b_datap->db_type = M_DATA;
	bcopy((caddr_t)frame + ZK_ETHERHDR, (caddr_t)mp->b_cont->b_wptr, dlen);
	mp->b_cont->b_wptr += dlen;
	putnext(sp->q, mp);
	b->st.rx_delivered++;
    }
    if (!matched)
	b->st.rx_no_sap++;
}

/* ------------------------------------------------------------------------
 * ioctls: the status record and the board count
 * --------------------------------------------------------------------- */
static void
zk_ioc_reply(q, mp, err)
queue_t *q;
mblk_t *mp;
int err;
{
    struct iocblk *iocbp = (struct iocblk *)mp->b_rptr;

    if (mp->b_cont) {
	freemsg(mp->b_cont);
	mp->b_cont = NULL;
    }
    mp->b_datap->db_type = err ? M_IOCNAK : M_IOCACK;
    iocbp->ioc_count = 0;
    iocbp->ioc_rval = 0;
    iocbp->ioc_error = err;
    qreply(q, mp);
}

/*
 * Answer with `size' bytes from `data': copied out to the user's address for
 * a transparent ioctl (whose b_cont holds that address), else returned in
 * b_cont.  A malformed request gets EINVAL, no memory ENOMEM.
 */
static void
zk_ioc_data(q, mp, data, size)
queue_t *q;
mblk_t *mp;
caddr_t data;
int size;
{
    struct iocblk *iocbp = (struct iocblk *)mp->b_rptr;
    struct copyreq *cq;
    caddr_t uaddr = 0;
    mblk_t *d;

    if (iocbp->ioc_count == TRANSPARENT) {
	if (mp->b_cont == NULL || blklen(mp->b_cont) < (int)sizeof(caddr_t)) {
	    zk_ioc_reply(q, mp, EINVAL);
	    return;
	}
	uaddr = *(caddr_t *)mp->b_cont->b_rptr;
    }
    if ((d = allocb(size, BPRI_MED)) == NULL) {
	zk_ioc_reply(q, mp, ENOMEM);
	return;
    }
    bcopy(data, (caddr_t)d->b_wptr, size);
    d->b_wptr += size;
    if (mp->b_cont)
	freemsg(mp->b_cont);
    mp->b_cont = d;
    if (iocbp->ioc_count == TRANSPARENT) {
	cq = (struct copyreq *)mp->b_rptr;
	mp->b_datap->db_type = M_COPYOUT;
	mp->b_wptr = mp->b_rptr + sizeof(struct copyreq);
	cq->cq_addr = uaddr;
	cq->cq_size = size;
	cq->cq_flag = 0;
	cq->cq_private = (mblk_t *)0;
    } else {
	mp->b_datap->db_type = M_IOCACK;
	iocbp->ioc_count = size;
	iocbp->ioc_error = 0;
	iocbp->ioc_rval = 0;
    }
    qreply(q, mp);
}

/* a board's status record as of now, at IPL 4 */
static void
zk_status(b, st)
zk_board_t *b;
zz9knet_status_t *st;
{
    b->st.version = ZZ9KNET_STATUS_VERSION;
    b->st.size = sizeof(zz9knet_status_t);
    b->st.intr_mode = b->intr;
    b->st.intr_param = (unsigned int)zk_intr_param;
    b->st.running = b->running;
    b->st.if_ipackets = b->ifs.ifs_ipackets;
    b->st.if_opackets = b->ifs.ifs_opackets;
    b->st.if_ierrors = b->ifs.ifs_ierrors;
    b->st.if_oerrors = b->ifs.ifs_oerrors;
    bcopy((caddr_t)b->mac, (caddr_t)b->st.mac, ZK_ETHERADDRL);
    *st = b->st;
}

static void
zk_ioctl(q, mp)
queue_t *q;
mblk_t *mp;
{
    struct iocblk *iocbp = (struct iocblk *)mp->b_rptr;
    zk_stream_t *sp = (zk_stream_t *)q->q_ptr;
    zk_board_t *b;
    zz9knet_status_t st;
    int s;

    if (mp->b_datap->db_type == M_IOCDATA) {
	/* the stream head's answer to our M_COPYOUT */
	if (((struct copyresp *)mp->b_rptr)->cp_rval) {
	    freemsg(mp);
	    return;
	}
	zk_ioc_reply(q, mp, 0);
	return;
    }
    if (sp == NULL) {
	zk_ioc_reply(q, mp, EINVAL);
	return;
    }
    b = &zk_board[sp->board];

    switch (iocbp->ioc_cmd) {
    case SIOCSIFFLAGS:
    case SIOCGIFFLAGS:
	/*
	 * IP sends these down with its ifreq in b_cont and passes the
	 * acknowledgement back up as the answer: the message goes back as it
	 * came, as aen does.  The transparent form carries no ifreq: refused.
	 */
	if (iocbp->ioc_count == TRANSPARENT) {
	    zk_ioc_reply(q, mp, EINVAL);
	    return;
	}
	mp->b_datap->db_type = M_IOCACK;
	iocbp->ioc_error = 0;
	iocbp->ioc_rval = 0;
	qreply(q, mp);
	return;

    case ZZ9KNET_NUMBER_OF_BOARDS:
	zk_ioc_data(q, mp, (caddr_t)&zk_nboards, sizeof(int));
	return;

    case ZZ9KNET_GET_STATUS:
	s = splzk();
	zk_status(b, &st);
	splx(s);
	zk_ioc_data(q, mp, (caddr_t)&st, sizeof(zz9knet_status_t));
	return;

    default:
	zk_ioc_reply(q, mp, EINVAL);
	return;
    }
}

/* ------------------------------------------------------------------------
 * interrupts and the tick
 * --------------------------------------------------------------------- */

/* the card's interrupt back on after a drain, at IPL 4, when its mode still says so */
static void
zk_rearm(b, mode)
zk_board_t *b;
int mode;
{
    if (b->running && b->intr == mode && !zk_wrong[b->unit]) {
	b->int_on = 1;			/* before the enable: see zk_int6 */
	zk_config(b, ZK_CONFIG_ON);
    }
}

/* a drain the card's interrupt asked for, at IPL 4 */
static void
zk_claim(b)
zk_board_t *b;
{
    b->st.irq_claims++;
    if (zk_drain(b) == 0) {
	b->st.rx_empty_claims++;
	if (++b->empty >= ZK_EMPTY_CLAIMS)
	    zk_nudge(b);
    }
}

/*
 * Level 2, on every PORTS interrupt, with its board.  The self-test's flag
 * first; with intr=6 the work the level-6 handler left; with intr=2 the
 * card's own pending bit.  With intr=6 a pending bit seen here means the
 * card raises INT2: its interrupt goes off and the tick polls.
 */
static int
zk_int2(arg)
char *arg;
{
    zk_board_t *b = (zk_board_t *)arg;
    int s;

    if (b->test2) {
	b->test2 = 0;
	return 1;
    }
    if (!b->present)
	return 0;
    if (b->intr == ZZ9KNET_MODE_INT6) {
	if (b->int_pending) {
	    s = splzk();
	    b->int_pending = 0;
	    zk_claim(b);
	    zk_rearm(b, ZZ9KNET_MODE_INT6);
	    splx(s);
	    return 1;
	}
	/*
	 * Pending, and level 6 has not taken it: the card raising INT2, or
	 * level 6 about to.  Only ZK_WRONG_SEEN of these in a row, with no
	 * level-6 claim between, say the former.
	 */
	if (b->int_on && zk_pending(b) && ++b->wrong_seen >= ZK_WRONG_SEEN) {
	    s = splzk();
	    b->int_on = 0;
	    zk_config(b, ZK_CONFIG_OFF);
	    zk_wrong[b->unit] = 2;
	    splx(s);
	    return 1;
	}
	return 0;
    }
    if (b->intr == ZZ9KNET_MODE_INT2 && zk_pending(b)) {
	s = splzk();
	b->wrong_seen = 0;
	b->int_on = 0;
	zk_config(b, ZK_CONFIG_OFF);
	zk_claim(b);
	zk_rearm(b, ZZ9KNET_MODE_INT2);
	splx(s);
	return 1;
    }
    return 0;
}

/*
 * Level 6, on every INT6 (CIA-B's and the card's alike), with its board.
 * NO KERNEL CALL, NO spl, NO STREAMS: the card's registers and this driver's
 * own variables only.  Nonzero only when this board raised it.
 */
static int
zk_int6(arg)
char *arg;
{
    zk_board_t *b = (zk_board_t *)arg;

    if (b->test6) {			/* the self-test's software EXTER */
	b->test2 = 1;			/* before test6 clears: no gap */
	b->test6 = 0;
	ZK_RAISE(ZK_INTREQ_PORTS);
	return 1;
    }
    if (!b->present || b->va == 0 || !b->int_on || !zk_pending(b))
	return 0;
    if (b->intr != ZZ9KNET_MODE_INT6) {
	/*
	 * intr=2 and the card's bit pending: a CIA-B interrupt while an INT2
	 * waits for level 2, or the card raising INT6, which nobody else
	 * acknowledges and which then comes back at once.  Only
	 * ZK_WRONG_SEEN in a row with no level-2 claim between say the latter.
	 */
	if (++b->wrong_seen < ZK_WRONG_SEEN)
	    return 0;
	zk_config(b, ZK_CONFIG_OFF);
	b->int_on = 0;
	zk_wrong[b->unit] = 6;
	return 1;
    }
    zk_config(b, ZK_CONFIG_OFF);	/* off, and the pending one cleared */
    b->int_on = 0;
    b->wrong_seen = 0;
    b->int_pending = 1;
    b->st.int6_claims++;
    ZK_RAISE(ZK_INTREQ_PORTS);
    return 1;
}

/* back to polling, said once per cause */
static void
zk_to_polled(b, why)
zk_board_t *b;
char *why;
{
    b->intr = ZZ9KNET_MODE_POLLED;
    b->int_on = 0;
    b->int_pending = 0;
    zk_config(b, ZK_CONFIG_OFF);
    b->st.irq_fallbacks++;
    cmn_err(CE_NOTE, "zzn%d: %s; polled", b->unit, why);
}

/*
 * Every clock tick, at IPL 4: a polled board is drained; in interrupt mode
 * the tick checks that the interrupt comes.  Then the watchdog, and the
 * write queues a lack of memory left waiting.
 */
static void
zk_tick(arg)
caddr_t arg;
{
    zk_board_t *b;
    int i, s;

    for (i = 0; i < zk_nboards; i++) {
	b = &zk_board[i];
	if (!b->present || !b->running)
	    continue;
	s = splzk();
	if (zk_wrong[i] && b->intr != ZZ9KNET_MODE_POLLED) {
	    zk_to_polled(b, zk_wrong[i] == 6 ?
		"the card interrupts on level 6, not 2 (intr=2; try intr=6)" :
		"the card interrupts on level 2, not 6 (intr=6; try intr=2)");
	    zk_wrong[i] = 0;
	}
	if (b->intr == ZZ9KNET_MODE_POLLED)
	    (void)zk_drain(b);
	else if (zk_frame_waiting(b) && b->st.irq_claims == b->last_claims) {
	    if (++b->stuck >= ZK_STUCK_TICKS) {
		zk_to_polled(b, "the card's interrupts stopped");
		(void)zk_drain(b);
	    }
	} else
	    b->stuck = 0;
	b->last_claims = b->st.irq_claims;
	if (b->held && b->intr != ZZ9KNET_MODE_POLLED)
	    (void)zk_drain(b);		/* a resync due (2.8 line, zk_board.c) */
	if (++b->quiet >= ZK_NUDGE_TICKS) {
	    if (zk_showing_old(b))	/* the watchdog, MNT line (zk_board.c) */
		zk_nudge(b);
	    b->quiet = 0;
	}
	if ((b->caps & ZK_CAP_LINK) && ++b->link_ticks >= ZK_LINK_TICKS) {
	    b->link_ticks = 0;
	    if (zk_link(b))
		cmn_err(CE_NOTE, "zzn%d: link %s", b->unit,
		    b->st.link == ZZ9KNET_LINK_UP ? "up" : "down");
	}
	zk_wqueues(b);
	splx(s);
    }
    if (zk_tick_on)
	zk_tick_id = timeout(zk_tick, (caddr_t)0, 1);
}

/*
 * The self-test of an interrupt mode: the handlers attached, the chosen line
 * raised from software, and its handler's flag seen within ZK_SELFTEST_US.
 * Runs in _load at IPL 0, where the interrupt is taken during the wait.
 * 1 = interrupt mode; 0 with nothing left attached.
 */
static int
zk_selftest(b, mode)
zk_board_t *b;
int mode;
{
    int e, t;

    if ((e = intr_attach(2, zk_int2, (char *)b, "zz9knet")) != 0) {
	cmn_err(CE_NOTE, "zzn%d: level-2 attach failed (errno %d)", b->unit, e);
	return 0;
    }
    b->at2 = 1;
    if ((e = intr_attach(6, zk_int6, (char *)b, "zz9knet")) != 0) {
	cmn_err(CE_NOTE, "zzn%d: level-6 attach failed (errno %d)", b->unit, e);
	(void)intr_detach(2, zk_int2, (char *)b);
	b->at2 = 0;
	return 0;
    }
    b->at6 = 1;
    if (mode == ZZ9KNET_MODE_INT6) {
	b->test2 = 0;
	b->test6 = 1;
	ZK_RAISE(ZK_INTREQ_EXTER);
    } else {
	b->test6 = 0;
	b->test2 = 1;
	ZK_RAISE(ZK_INTREQ_PORTS);
    }
    for (t = 0; t < ZK_SELFTEST_US && (b->test6 || b->test2); t += 100)
	zk_udelay(100L);
    if (!b->test6 && !b->test2)
	return 1;
    b->test6 = b->test2 = 0;
    (void)intr_detach(6, zk_int6, (char *)b);
    (void)intr_detach(2, zk_int2, (char *)b);
    b->at6 = b->at2 = 0;
    return 0;
}

/* ------------------------------------------------------------------------
 * the module
 * --------------------------------------------------------------------- */

/* the station address as 02:66:01:00:00:03 in a static buffer: one line at a time */
static char *
zk_macstr(mac)
unsigned char *mac;
{
    static char buf[3 * ZK_ETHERADDRL];
    static char hex[] = "0123456789abcdef";
    int i;

    for (i = 0; i < ZK_ETHERADDRL; i++) {
	buf[3 * i] = hex[mac[i] >> 4];
	buf[3 * i + 1] = hex[mac[i] & 15];
	buf[3 * i + 2] = i < ZK_ETHERADDRL - 1 ? ':' : 0;
    }
    return buf;
}

static int
zk_streq(a, b)
char *a, *b;
{
    while (*a && *a == *b)
	a++, b++;
    return *a == *b;
}

/*
 * One "name=value" of the manifest's parameter string (separated by spaces;
 * 0 when there are none): its value text in `buf' (at most size - 1 bytes),
 * or the empty string.  1 when the name is there.
 */
static int
zk_strparam(params, name, buf, size)
char *params, *name, *buf;
int size;
{
    char *p = params, *n;
    int i;

    buf[0] = 0;
    if (p == 0)
	return 0;
    while (*p) {
	while (*p == ' ')
	    p++;
	for (n = name; *n && *p == *n; n++, p++)
	    ;
	if (*n == 0 && *p == '=') {
	    p++;
	    for (i = 0; i < size - 1 && *p && *p != ' '; i++, p++)
		buf[i] = *p;
	    buf[i] = 0;
	    return 1;
	}
	while (*p && *p != ' ')
	    p++;
    }
    return 0;
}

/* the same as a non-negative decimal, else `dflt' */
static long
zk_param(params, name, dflt)
char *params, *name;
long dflt;
{
    char buf[16], *p;
    long v;

    if (!zk_strparam(params, name, buf, (int)sizeof buf) || buf[0] == 0)
	return dflt;
    for (v = 0, p = buf; *p >= '0' && *p <= '9'; p++)
	v = v * 10 + (*p - '0');
    return *p == 0 ? v : dflt;
}

static void
zk_teardown()
{
    zk_board_t *b;
    int i, s;

    if (zk_tick_on) {
	zk_tick_on = 0;
	untimeout(zk_tick_id);
    }
    for (i = 0; i < zk_nboards; i++) {
	b = &zk_board[i];
	if (b->present) {
	    s = splzk();
	    b->int_on = 0;
	    b->running = 0;
	    zk_config(b, ZK_CONFIG_OFF);
	    splx(s);
	}
	if (b->at6) {
	    (void)intr_detach(6, zk_int6, (char *)b);
	    b->at6 = 0;
	}
	if (b->at2) {
	    (void)intr_detach(2, zk_int2, (char *)b);
	    b->at2 = 0;
	}
	if (b->ifs_on) {
	    (void)if_detach(&b->ifs);
	    b->ifs_on = 0;
	}
	zk_unmap(b);
	b->present = 0;
    }
    zk_nboards = 0;
}

/*
 * _load: process context, IPL 0, before the core installs the cdevsw row.
 * Find and map the boards (zk_board.c), give each its address (mac= for
 * unit 0, mac1= for unit 1, else the card's own) and its firmware line
 * (detected, or fwline=mnt or fwline=2.8), put it on the interface
 * list, start the tick, then the interrupt and its self-test.  One console
 * line per board.  ENXIO when no board is usable; any failure leaves
 * nothing behind.
 */
int
zz9knet_load(params)
char *params;
{
    zk_board_t *b;
    unsigned char mac[ZK_ETHERADDRL];
    char text[64];
    int i, e, s, intr, r, line;

    (void)zk_strparam(params, "fwline", text, (int)sizeof text);
    if (text[0] == 0 || zk_streq(text, "auto"))
	line = 0;
    else if (zk_streq(text, "mnt"))
	line = ZZ9KNET_LINE_MNT;
    else if (zk_streq(text, "2.8"))
	line = ZZ9KNET_LINE_28;
    else {
	cmn_err(CE_NOTE, "zz9knet: fwline=%s is not auto, mnt or 2.8; auto", text);
	line = 0;
    }
    zk_intr_param = zk_param(params, "intr", 0L);
    if (zk_intr_param != 0 && zk_intr_param != 2 && zk_intr_param != 6) {
	cmn_err(CE_NOTE, "zz9knet: intr=%d is not 0, 2 or 6; polled", (int)zk_intr_param);
	zk_intr_param = 0;
    }

    if (zk_find_boards() == 0) {
	zk_teardown();
	return ENXIO;
    }
    for (i = 0; i < zk_nboards; i++) {
	b = &zk_board[i];
	(void)zk_strparam(params, i == 0 ? "mac" : "mac1", text, (int)sizeof text);
	if ((r = zk_mac_parse(text, mac)) < 0)
	    cmn_err(CE_NOTE, "zzn%d: %s=%s is not an address like 02:66:01:00:00:03; the card's own kept",
		b->unit, i == 0 ? "mac" : "mac1", text);
	s = splzk();
	if (r > 0) {
	    zk_mac_apply(b, mac);
	    b->st.mac_source = ZZ9KNET_MAC_PARAM;
	}
	splx(s);
	if (r > 0 && !b->st.mac_readback)
	    cmn_err(CE_NOTE, "zzn%d: the card did not read back the address set", b->unit);
	b->ifs.ifs_name = "zzn";
	b->ifs.ifs_unit = b->unit;
	b->ifs.ifs_mtu = ZK_ETHERMTU;
	b->ifs.ifs_active = 0;
	if ((e = if_attach(&b->ifs)) != 0) {
	    cmn_err(CE_NOTE, "zzn%d: if_attach failed (errno %d)", b->unit, e);
	    zk_teardown();
	    return e;
	}
	b->ifs_on = 1;
	if (line) {
	    zk_set_line(b, line);
	    b->st.fw_line_set = 1;
	}
	b->intr = ZZ9KNET_MODE_POLLED;
	zk_wrong[i] = 0;
	s = splzk();
	zk_start(b);
	b->running = 1;
	splx(s);
    }
    zk_tick_on = 1;
    zk_tick_id = timeout(zk_tick, (caddr_t)0, 1);

    for (i = 0; i < zk_nboards; i++) {
	b = &zk_board[i];
	intr = zk_intr_param != 0 && zk_selftest(b, (int)zk_intr_param);
	s = splzk();
	b->intr = intr ? (int)zk_intr_param : ZZ9KNET_MODE_POLLED;
	b->stuck = 0;
	b->last_claims = b->st.irq_claims;
	b->st.selftest_failed = zk_intr_param != 0 && !intr;
	if (intr) {
	    b->int_on = 1;
	    zk_config(b, ZK_CONFIG_ON);
	}
	cmn_err(CE_CONT, "zzn%d: ZZ9000, Zorro %d at 0x%x, firmware %d.%d (%s line%s), %s%s, %s%s\n",
	    b->unit, (int)b->st.zorro, (int)b->phys,
	    (int)(b->st.fw_version >> 8) & 0xff, (int)b->st.fw_version & 0xff,
	    b->clears ? "2.8" : "MNT", b->st.fw_line_set ? ", set by fwline=" : "",
	    zk_macstr(b->mac), b->st.mac_source == ZZ9KNET_MAC_PARAM ? " (set by mac=)" : "",
	    intr ? (zk_intr_param == 6 ? "INT6 receive" : "INT2 receive") :
	    zk_intr_param ? "polled (interrupt self-test failed)" : "polled",
	    b->st.link == ZZ9KNET_LINK_UP ? ", link up" :
	    b->st.link == ZZ9KNET_LINK_WAITING ? ", no link yet" : "");
	splx(s);
    }
    return 0;
}

/*
 * _unload: every stream closed, else EBUSY; then the reverse of _load.
 * unload=never refuses a request; the core still calls this when a load
 * fails after _load returned 0.
 */
int
zz9knet_unload()
{
    int i, j;

    for (i = 0; i < zk_nboards; i++)
	for (j = 0; j < ZK_MAXDEV; j++)
	    if (zk_board[i].s[j].q)
		return EBUSY;
    zk_teardown();
    return 0;
}

/* _halt: no sleep, interrupts perhaps off: each card's interrupt off */
void
zz9knet_halt()
{
    int i;

    zk_tick_on = 0;
    untimeout(zk_tick_id);
    for (i = 0; i < zk_nboards; i++)
	if (zk_board[i].present) {
	    zk_board[i].int_on = 0;
	    zk_config(&zk_board[i], ZK_CONFIG_OFF);
	}
}

#ifndef ZK_HOSTTEST
/* the cdevsw row: d_str only; the core installs open and close */
struct mod_drv_data zz9knet_drvdata[] = {
    {
	{ 0 }, 0, 0,
	{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, (struct tty *)0, &zz9knetinfo, (int *)0 },
	ZK_MAJOR, 1,
    },
};

MOD_DRV_WRAPPER(zz9knet, zz9knet_load, zz9knet_unload, zz9knet_halt,
		"ZZ9000 ethernet (zzn)");
#endif
