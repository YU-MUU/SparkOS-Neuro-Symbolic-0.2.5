// SparkOS structure prediction: per-position transition candidate sets.
// For each of the 192 direction bytes, remember the set of next codes seen for
// each current code (5-bit mask).  A new frame is a hit when its code is in the
// remembered candidate set.  No threshold/confidence: candidate-set membership
// only.  This is the OS-native structure predictor; spatial context/mb are not
// yet included in the key.
.section .bss
.align 3
pred_masks:    .skip 192*5
pred_prev:     .skip 192
pred_have:     .skip 8
.global pred_hits_cum
pred_hits_cum: .skip 8
.global pred_total_cum
pred_total_cum:.skip 8

.section .text
// x0=struct_buf -> w0=current hits, w1=current total (0 on first frame).
.global pred_update
pred_update:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    stp x27, x28, [sp, #-16]!
    mov x19, x0
    ldr x9, =pred_have
    ldr x10, [x9]
    cbnz x10, pu_predict
    // first frame: establish the previous codes, no prediction yet
    ldr x20, =pred_prev
    mov x22, #0
pu_first:
    cmp x22, #192
    b.hs pu_first_done
    add x9, x19, x22
    ldrb w23, [x9]
    strb w23, [x20, x22]
    add x22, x22, #1
    b pu_first
pu_first_done:
    ldr x9, =pred_have
    str xzr, [x9]
    ldr x9, =pred_have
    mov w10, #1
    str x10, [x9]
    mov x0, #0
    mov x1, #0
    b pu_out
pu_predict:
    ldr x20, =pred_prev
    ldr x21, =pred_masks
    mov x22, #0
    mov x23, #0                // hits
    mov x24, #0                // total
pu_loop:
    cmp x22, #192
    b.hs pu_done
    ldrb w25, [x20, x22]       // previous code
    add x9, x19, x22
    ldrb w27, [x9]             // current code
    mov x9, #5
    mul x26, x22, x9
    add x26, x26, x25
    add x9, x21, x26
    ldrb w28, [x9]             // candidate mask
    mov x10, #1
    lsl w10, w10, w27
    tst w28, w10
    b.eq pu_no_hit
    add x23, x23, #1
pu_no_hit:
    orr w28, w28, w10
    strb w28, [x9]
    strb w27, [x20, x22]
    add x24, x24, #1
    add x22, x22, #1
    b pu_loop
pu_done:
    ldr x9, =pred_hits_cum
    ldr x10, [x9]
    add x10, x10, x23
    str x10, [x9]
    ldr x9, =pred_total_cum
    ldr x10, [x9]
    add x10, x10, x24
    str x10, [x9]
    mov x0, x23
    mov x1, x24
pu_out:
    ldp x27, x28, [sp], #16
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
