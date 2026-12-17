| SPDX-License-Identifier: Apache-2.0
| Copyright (c) 2026 Jussi Alanärä
|
| bn-m68k.S: OpenSSL bignum word routines for 68020-68060 (THIRTY_TWO_BIT, no BN_LLONG).
| Only 16x16->32 mulu.w is used: no 32x32->64 mulu.l, which the 68060 does not implement
| (the kernel's 060SP traps and emulates it). The same code runs on 68020, 68030, 68040, 68060.
| SysV m68k ELF calling convention: arguments on the stack, result in %d0, %d0-%d1/%a0-%a1 scratch.

	.text

| BN_ULONG bn_mul_add_words(BN_ULONG *rp, const BN_ULONG *ap, int num, BN_ULONG w)
|   rp[i] += ap[i] * w (with carry); returns the carry word.
| A product a*w = ah*wh<<32 + (al*wh + ah*wl)<<16 + al*wl, the middle sum a 33-bit value.
	.even
	.globl	bn_mul_add_words
	.type	bn_mul_add_words,@function
bn_mul_add_words:
	moveq	#0,%d0
	move.l	12(%sp),%d1
	ble.s	9f
	movem.l	%d2-%d7,-(%sp)
	move.l	28(%sp),%a0
	move.l	32(%sp),%a1
	move.l	40(%sp),%d6		| low word: wl
	move.l	%d6,%d7
	swap	%d7			| low word: wh
	moveq	#0,%d5			| carry word
	move.l	%d1,%d4
1:	move.l	(%a1)+,%d0
	move.l	%d0,%d1
	swap	%d1
	move.l	%d0,%d2
	mulu.w	%d6,%d0			| al*wl
	mulu.w	%d7,%d2			| al*wh
	move.l	%d1,%d3
	mulu.w	%d6,%d1			| ah*wl
	mulu.w	%d7,%d3			| ah*wh
	add.l	%d1,%d2			| middle, X = its bit 32
	moveq	#0,%d1
	addx.l	%d1,%d1
	swap	%d1
	swap	%d2
	move.w	%d2,%d1			| d1 = middle >> 16
	clr.w	%d2			| d2 = middle << 16 (low 32 bits)
	add.l	%d2,%d0
	addx.l	%d1,%d3			| d3:d0 = a*w
	moveq	#0,%d1
	add.l	%d5,%d0
	addx.l	%d1,%d3			| + carry word
	add.l	%d0,(%a0)+
	addx.l	%d1,%d3			| + rp[i]
	move.l	%d3,%d5
	subq.l	#1,%d4
	bne.s	1b
	move.l	%d5,%d0
	movem.l	(%sp)+,%d2-%d7
9:	rts
	.size	bn_mul_add_words,.-bn_mul_add_words

| BN_ULONG bn_mul_words(BN_ULONG *rp, const BN_ULONG *ap, int num, BN_ULONG w)
|   rp[i] = ap[i] * w (with carry); returns the carry word.
	.even
	.globl	bn_mul_words
	.type	bn_mul_words,@function
bn_mul_words:
	moveq	#0,%d0
	move.l	12(%sp),%d1
	ble.s	9f
	movem.l	%d2-%d7,-(%sp)
	move.l	28(%sp),%a0
	move.l	32(%sp),%a1
	move.l	40(%sp),%d6
	move.l	%d6,%d7
	swap	%d7
	moveq	#0,%d5
	move.l	%d1,%d4
1:	move.l	(%a1)+,%d0
	move.l	%d0,%d1
	swap	%d1
	move.l	%d0,%d2
	mulu.w	%d6,%d0
	mulu.w	%d7,%d2
	move.l	%d1,%d3
	mulu.w	%d6,%d1
	mulu.w	%d7,%d3
	add.l	%d1,%d2
	moveq	#0,%d1
	addx.l	%d1,%d1
	swap	%d1
	swap	%d2
	move.w	%d2,%d1
	clr.w	%d2
	add.l	%d2,%d0
	addx.l	%d1,%d3
	moveq	#0,%d1
	add.l	%d5,%d0
	addx.l	%d1,%d3
	move.l	%d0,(%a0)+
	move.l	%d3,%d5
	subq.l	#1,%d4
	bne.s	1b
	move.l	%d5,%d0
	movem.l	(%sp)+,%d2-%d7
9:	rts
	.size	bn_mul_words,.-bn_mul_words

| void bn_sqr_words(BN_ULONG *r, const BN_ULONG *a, int n)
|   r[2i+1]:r[2i] = a[i]^2 = ah*ah<<32 + 2*al*ah<<16 + al*al
	.even
	.globl	bn_sqr_words
	.type	bn_sqr_words,@function
bn_sqr_words:
	move.l	12(%sp),%d1
	ble.s	9f
	movem.l	%d2-%d4,-(%sp)
	move.l	16(%sp),%a0
	move.l	20(%sp),%a1
	move.l	%d1,%d4
1:	move.l	(%a1)+,%d0
	move.l	%d0,%d1
	swap	%d1
	move.l	%d0,%d2
	mulu.w	%d0,%d0			| al*al
	mulu.w	%d1,%d2			| al*ah
	mulu.w	%d1,%d1			| ah*ah
	add.l	%d2,%d2			| middle = 2*al*ah, X = its bit 32
	moveq	#0,%d3
	addx.l	%d3,%d3
	swap	%d3
	swap	%d2
	move.w	%d2,%d3
	clr.w	%d2
	add.l	%d2,%d0
	addx.l	%d3,%d1
	move.l	%d0,(%a0)+
	move.l	%d1,(%a0)+
	subq.l	#1,%d4
	bne.s	1b
	movem.l	(%sp)+,%d2-%d4
9:	rts
	.size	bn_sqr_words,.-bn_sqr_words

| BN_ULONG bn_add_words(BN_ULONG *r, const BN_ULONG *a, const BN_ULONG *b, int n)
|   r = a + b; returns the carry. The loop keeps X: move and cmp leave it alone.
	.even
	.globl	bn_add_words
	.type	bn_add_words,@function
bn_add_words:
	moveq	#0,%d0
	move.l	16(%sp),%d1
	ble.s	9f
	movem.l	%d2/%a2-%a3,-(%sp)
	move.l	16(%sp),%a0
	move.l	20(%sp),%a1
	move.l	24(%sp),%a2
	lea	(%a1,%d1.l*4),%a3	| end of a
	sub.l	%d0,%d0			| X = 0
1:	move.l	(%a1)+,%d0
	move.l	(%a2)+,%d2
	addx.l	%d2,%d0
	move.l	%d0,(%a0)+
	cmpa.l	%a1,%a3
	bne.s	1b
	moveq	#0,%d0
	addx.l	%d0,%d0
	movem.l	(%sp)+,%d2/%a2-%a3
9:	rts
	.size	bn_add_words,.-bn_add_words

| BN_ULONG bn_sub_words(BN_ULONG *r, const BN_ULONG *a, const BN_ULONG *b, int n)
|   r = a - b; returns the borrow.
	.even
	.globl	bn_sub_words
	.type	bn_sub_words,@function
bn_sub_words:
	moveq	#0,%d0
	move.l	16(%sp),%d1
	ble.s	9f
	movem.l	%d2/%a2-%a3,-(%sp)
	move.l	16(%sp),%a0
	move.l	20(%sp),%a1
	move.l	24(%sp),%a2
	lea	(%a1,%d1.l*4),%a3
	sub.l	%d0,%d0
1:	move.l	(%a1)+,%d0
	move.l	(%a2)+,%d2
	subx.l	%d2,%d0
	move.l	%d0,(%a0)+
	cmpa.l	%a1,%a3
	bne.s	1b
	moveq	#0,%d0
	addx.l	%d0,%d0
	movem.l	(%sp)+,%d2/%a2-%a3
9:	rts
	.size	bn_sub_words,.-bn_sub_words
