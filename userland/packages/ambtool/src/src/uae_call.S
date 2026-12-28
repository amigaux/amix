        .text
        .align  2
        .globl  uae_calltrap6
        .type   uae_calltrap6,@function

/*
 * Call a UAE Host Tools dispatcher using a guest-visible stack.
 *
 * C arguments:
 *   stack_top, entry, arg0, arg1, arg2, arg3, arg4, arg5
 *
 * A2 preserves the original process stack pointer while the
 * dispatcher executes using the supplied UAE Board stack.
 */

uae_calltrap6:
        movel   %a2,-(%sp)
        movel   %sp,%a2

        movel   12(%a2),%a1
        movel   8(%a2),%sp

        movel   36(%a2),-(%sp)
        movel   32(%a2),-(%sp)
        movel   28(%a2),-(%sp)
        movel   24(%a2),-(%sp)
        movel   20(%a2),-(%sp)
        movel   16(%a2),-(%sp)

        jsr     (%a1)

        lea     24(%sp),%sp

        movel   %d0,%d1
        movel   %a2,%sp
        movel   (%sp)+,%a2
        movel   %d1,%d0
        rts

        .size   uae_calltrap6,.-uae_calltrap6
