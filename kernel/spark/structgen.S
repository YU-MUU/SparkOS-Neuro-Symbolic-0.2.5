// SparkOS general-size structure encoder (fixed 4x4 cells, 4x3 subcells).
// x0=RGB frame, w1=width, w2=height, x3=output (192 bytes).
// Mirrors Python encode_frame's cell/subcell mapping and mode selection.
// Max frame is 4096 pixels (e.g. 64x64); camera paths still use the 16x12
// specialization.  Boundaries/empty subcells produce code 0.
.equ GEN_MAX_PIX, 4096
.equ GEN_MAX_UNITS, 16
.section .bss
.align 3
gen_luma:   .skip GEN_MAX_PIX
gen_counts: .skip GEN_MAX_UNITS*12*5
.global gen_buf
gen_buf:    .skip GEN_MAX_UNITS*12
.global general_same
general_same: .skip 8
.global general8_same
general8_same: .skip 8

.section .text
.global encode_units_general
encode_units_general:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    stp x27, x28, [sp, #-16]!
    mov x19, x0                 // RGB
    mov w20, w1                 // width
    mov w21, w2                 // height
    mov x22, x3                 // output
    mul x23, x20, x21
    cmp x23, #GEN_MAX_PIX
    b.hi eg_fail
    // luma
    ldr x24, =gen_luma
    mov x25, #0
eg_luma:
    cmp x25, x23
    b.hs eg_luma_done
    add x9, x19, x25, lsl #1
    add x9, x9, x25             // 3*index
    ldrb w6, [x9]
    ldrb w7, [x9, #1]
    ldrb w8, [x9, #2]
    add w10, w6, w7
    add w10, w10, w8
    mov w11, #3
    udiv w10, w10, w11
    strb w10, [x24, x25]
    add x25, x25, #1
    b eg_luma
eg_luma_done:
    // stride = max(1, min(w,h)//48)
    cmp x20, x21
    csel x9, x20, x21, lo
    mov x10, #48
    udiv x25, x9, x10
    cbnz x25, eg_stride_ok
    mov x25, #1
eg_stride_ok:
    // clear counts
    ldr x24, =gen_counts
    mov x10, #0
    mov w11, #GEN_MAX_UNITS*12*5
eg_clear:
    cmp x10, x11
    b.hs eg_y_init
    strb wzr, [x24, x10]
    add x10, x10, #1
    b eg_clear
eg_y_init:
    mov x26, #1                 // y
eg_y:
    sub x9, x21, #1
    cmp x26, x9
    b.hs eg_emit
    mov x27, #1                 // x
eg_x:
    sub x9, x20, #1
    cmp x27, x9
    b.hs eg_y_next
    // gradient at (x,y)
    mov x9, x26
    mul x9, x9, x20
    add x9, x9, x27             // index
    mov x28, x9                 // save index
    ldr x10, =gen_luma
    add x10, x10, x28
    ldrb w11, [x10, #1]
    ldrb w12, [x10, #-1]
    sub w11, w11, w12           // gx
    ldrb w13, [x10, x20]
    sub x9, x10, x20
    ldrb w14, [x9]
    sub w13, w13, w14           // gy
    // direction code
    mov w15, w11
    cmp w15, #0
    b.ge eg_ax1
    neg w15, w15
eg_ax1:
    mov w16, w13
    cmp w16, #0
    b.ge eg_ax2
    neg w16, w16
eg_ax2:
    add w17, w15, w16
    cmp w17, #4
    b.le eg_code0
    sub w17, w16, w15
    cmp w17, #0
    b.gt eg_gy
    cmp w11, #0
    b.lt eg_c1
    mov w28, #3
    b eg_code_done
eg_gy:
    cmp w13, #0
    b.le eg_c4
    mov w28, #2
    b eg_code_done
eg_c1:
    mov w28, #1
    b eg_code_done
eg_c4:
    mov w28, #4
    b eg_code_done
eg_code0:
    mov w28, #0
eg_code_done:
    // find cell x: cx*w/4 <= x < (cx+1)*w/4
    mov w9, #0                 // cx
eg_findcx:
    cmp w9, #3
    b.hs eg_cx_ready
    mov w10, #4
    mul w11, w9, w20
    udiv w11, w11, w10         // x0
    add w12, w9, #1
    mul w12, w12, w20
    udiv w12, w12, w10         // x1
    cmp w27, w11
    b.lo eg_cx_next
    cmp w27, w12
    b.lo eg_cx_ready
eg_cx_next:
    add w9, w9, #1
    b eg_findcx
eg_cx_ready:
    // need x0/x1 for sx; recompute
    mov w10, #4
    mul w11, w9, w20
    udiv w11, w11, w10
    add w12, w9, #1
    mul w12, w12, w20
    udiv w12, w12, w10
    sub w13, w27, w11          // x-x0
    sub w14, w12, w11          // cell width
    cbnz w14, eg_w_ok
    mov w14, #1
eg_w_ok:
    mov w15, #4
    mul w13, w13, w15
    udiv w13, w13, w14         // sx
    cmp w13, #3
    b.ls eg_sx_ok
    mov w13, #3
eg_sx_ok:
    // cell y
    mov w10, #0                // cy
eg_findcy:
    cmp w10, #3
    b.hs eg_cy_ready
    mov w11, #4
    mul w12, w10, w21
    udiv w12, w12, w11         // y0
    add w14, w10, #1
    mul w14, w14, w21
    udiv w14, w14, w11         // y1
    cmp w26, w12
    b.lo eg_cy_next
    cmp w26, w14
    b.lo eg_cy_ready
eg_cy_next:
    add w10, w10, #1
    b eg_findcy
eg_cy_ready:
    mov w11, #4
    mul w12, w10, w21
    udiv w12, w12, w11
    add w14, w10, #1
    mul w14, w14, w21
    udiv w14, w14, w11
    sub w15, w26, w12          // y-y0
    sub w16, w14, w12          // cell height
    cbnz w16, eg_h_ok
    mov w16, #1
eg_h_ok:
    mov w17, #3
    mul w15, w15, w17
    udiv w15, w15, w16         // sy
    cmp w15, #2
    b.ls eg_sy_ok
    mov w15, #2
eg_sy_ok:
    // cell = cy*4+cx, sub = cell*12 + sy*4+sx
    mov w11, #4
    mul w12, w10, w11
    add w12, w12, w9           // cell
    mov w11, #12
    mul w12, w12, w11
    lsl w14, w15, #2           // sy*4
    add w12, w12, w14
    add w12, w12, w13          // sx
    // count index = sub*5 + code
    mov w11, #5
    mul w12, w12, w11
    add w12, w12, w28
    ldr x9, =gen_counts
    ldrb w10, [x9, x12]
    add w10, w10, #1
    strb w10, [x9, x12]
    add x27, x27, x25
    b eg_x
eg_y_next:
    add x26, x26, x25
    b eg_y
eg_emit:
    mov x19, #0                // sub index 0..191
eg_emit_loop:
    cmp x19, #192
    b.hs eg_done
    mov x9, #5
    mul x9, x19, x9
    ldr x10, =gen_counts
    add x10, x10, x9
    mov x11, #0                // code
    mov x12, #0                // best count
    mov x13, #0                // best code
eg_mode:
    cmp x11, #5
    b.hs eg_store
    ldrb w14, [x10, x11]
    cmp w14, w12
    b.ls eg_mode_next
    mov w12, w14
    mov w13, w11
eg_mode_next:
    add x11, x11, #1
    b eg_mode
eg_store:
    strb w13, [x22, x19]
    add x19, x19, #1
    b eg_emit_loop
eg_done:
    mov x0, #1
    b eg_out
eg_fail:
    mov x0, #0
eg_out:
    ldp x27, x28, [sp], #16
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
