#ifndef _ZZK_H
#define _ZZK_H
/*
 * zzk.h -- the kernel interfaces the driver uses, in one place.  The module
 * build takes them from the ABI kit; the host tests (module/host/) build the
 * same sources against their own model of these interfaces, selected with
 * -DZK_HOSTTEST.
 *
 * Copyright (c) 2026 Jussi Alanärä.  MIT licence, see LICENSE.
 */
#ifdef ZK_HOSTTEST
#include "hostk.h"
typedef unsigned int	zk_u32;		/* 32 bits, as the target's long */
#else
typedef unsigned long	zk_u32;		/* 32 bits */
#include "sys/types.h"
#include "sys/param.h"
#include "sys/signal.h"
#include "sys/errno.h"
#include "sys/psw.h"
#include "sys/pcb.h"
#include "sys/user.h"
#include "sys/sysmacros.h"
#include "sys/immu.h"
#include "sys/stream.h"
#include "sys/stropts.h"
#include "sys/systm.h"
#include "sys/cred.h"
#include "sys/dlpi.h"
#include "sys/ddi.h"
#include "sys/cmn_err.h"
#include "sys/socket.h"
#include "sys/sockio.h"
#include "net/if.h"
#include "sys/inline.h"
#include "sys/conf.h"
#include "sys/moddefs.h"
#include "sys/amixddi.h"

/* lbolt, panicstr, timeout and untimeout come from sys/systm.h */
extern int	autocon(), bprobe();
extern caddr_t	sptalloc();
extern void	sptfree();
#ifdef ZK_K46
extern char	*dev_kvmap();
extern void	dev_kvunmap();
#endif

/* IPL 4: every card access and the driver's shared state (zz9knet.c) */
#define splzk()		spl6()

/* Paula's INTREQ: the self-tests and the level-6 handler raise from software */
#define ZK_INTREQ	((volatile unsigned short *)phystokv(0xDFF09C))
#define ZK_RAISE(bits)	(*ZK_INTREQ = (unsigned short)(0x8000 | (bits)))
#endif /* ZK_HOSTTEST */

#define ZK_INTREQ_PORTS	0x0008		/* level 2 */
#define ZK_INTREQ_EXTER	0x2000		/* level 6 */
#endif /* _ZZK_H */
