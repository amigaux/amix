#ifndef _ZZ9KNETUSER_H
#define _ZZ9KNETUSER_H
/*
 * zz9knetuser.h -- what a user program may use: the ioctls of /dev/zznN
 * and the status record.  No kernel types.
 *
 * Copyright (c) 2026 Jussi Alanärä.  MIT licence, see LICENSE.
 */

#define ZZ9KNETIOC		('Z' << 8)
#define ZZ9KNET_GET_STATUS	(ZZ9KNETIOC | 2)	/* /dev/zznN -> zz9knet_status_t */
#define ZZ9KNET_NUMBER_OF_BOARDS (ZZ9KNETIOC | 5)	/* -> int: boards in use */

#define ZZ9KNET_STATUS_VERSION	1

/* intr_mode, and the module parameter intr */
#define ZZ9KNET_MODE_POLLED	0
#define ZZ9KNET_MODE_INT2	2	/* the card raises INT2 (PORTS) */
#define ZZ9KNET_MODE_INT6	6	/* the card raises INT6 (EXTER), drained at level 2 */

/* mac_source */
#define ZZ9KNET_MAC_CARD	0	/* the card's own (mac=card, the default) */
#define ZZ9KNET_MAC_PARAM	1	/* the module parameter mac (or mac1) */

typedef struct
{
    unsigned int	version;	/* ZZ9KNET_STATUS_VERSION */
    unsigned int	size;		/* sizeof(zz9knet_status_t) */
    unsigned int	unit;		/* zzn<unit> */
    unsigned int	zorro;		/* 2 or 3 */
    unsigned int	board_phys;	/* the board's physical base */
    unsigned int	fw_version;	/* the card's firmware, major << 8 | minor */
    unsigned int	running;
    unsigned int	intr_param;	/* the module parameter intr */
    unsigned int	intr_mode;	/* what runs: ZZ9KNET_MODE_* */
    unsigned int	selftest_failed; /* intr was 2 or 6 and its self-test failed */
    unsigned int	mac_source;	/* ZZ9KNET_MAC_* */
    unsigned int	mac_readback;	/* 1: the card read back the address set */
    unsigned char	mac[8];		/* the station address, 6 bytes used */
    unsigned char	card_mac[8];	/* what the card held at load */

    /* receive */
    unsigned int	rx_frames;	/* frames taken from the card */
    unsigned int	rx_delivered;	/* indications sent upstream */
    unsigned int	rx_no_sap;	/* no stream bound to the frame's type */
    unsigned int	rx_not_for_us;
    unsigned int	rx_couldnt_put;	/* a bound stream was full */
    unsigned int	rx_nomem;	/* allocb failed */
    unsigned int	rx_bad_size;	/* length outside 14..1518: released unread */
    unsigned int	rx_gap;		/* frames the card counted but never showed */
    unsigned int	rx_nudges;	/* releases with no new frame showing (the watchdog) */
    unsigned int	rx_resyncs;	/* a nudge moved the window: serial taken from it */
    unsigned int	rx_empty_claims; /* interrupts that found no new frame */
    unsigned int	rx_last_serial;	/* the serial of the frame taken last */

    /* transmit */
    unsigned int	tx_frames;	/* frames the card said it sent */
    unsigned int	tx_errors;	/* the card's send result was not 0 */
    unsigned int	tx_bad_req;	/* a malformed DL_UNITDATA_REQ, dropped */
    unsigned int	tx_unbound;	/* DL_UNITDATA_REQ on an unbound stream */
    unsigned int	tx_last_result;	/* the card's result word for the last send */

    /* interrupts */
    unsigned int	irq_claims;	/* drains started by the card's interrupt */
    unsigned int	int6_claims;	/* level-6 claims (intr=6) */
    unsigned int	irq_fallbacks;	/* the interrupt stopped: polled since */
    unsigned int	ack_retries;	/* a DLPI acknowledgement waited for memory */

    unsigned int	if_ipackets;
    unsigned int	if_opackets;
    unsigned int	if_ierrors;
    unsigned int	if_oerrors;
} zz9knet_status_t;

#endif /* _ZZ9KNETUSER_H */
