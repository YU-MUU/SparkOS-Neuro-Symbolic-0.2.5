// SparkOS whole-object binding for the 16x12 direction-field structure frame.
// A nonzero direction code is a bound pixel (no appearance threshold).  The
// result is bbox, area, integer center, and label W<area>, matching Python's
// Whole.bind semantics without floats.
.section .bss
.align 3
.global whole_area
whole_area:     .skip 8
.global whole_x0
whole_x0:       .skip 8
.global whole_y0
whole_y0:       .skip 8
.global whole_x1
whole_x1:       .skip 8
.global whole_y1
whole_y1:       .skip 8
.global whole_sum_x
whole_sum_x:    .skip 8
.global whole_sum_y
whole_sum_y:    .skip 8
.global whole_center_x
whole_center_x: .skip 8
.global whole_center_y
whole_center_y: .skip 8
.global whole_label
whole_label:    .skip 8

.section .text
// x0=struct_buf (16 cells x 12 codes) -> w0=area.
.global whole_bind_struct
whole_bind_struct:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    mov x19, x0
    mov x20, #0xffff           // min x
    mov x21, #0xffff           // min y
    mov x22, #0                // max x
    mov x23, #0                // max y
    mov x24, #0                // area
    mov x25, #0                // sum x
    mov x26, #0                // sum y
    mov x9, #0                 // cell
wb_cell:
    cmp x9, #16
    b.hs wb_done
    mov x10, #4
    udiv x11, x9, x10         // cy
    msub x12, x11, x10, x9    // cx
    mov x13, #0               // sy
wb_sy:
    cmp x13, #3
    b.hs wb_next_cell
    mov x14, #0               // sx
wb_sx:
    cmp x14, #4
    b.hs wb_next_sy
    mov x15, #12
    mul x15, x9, x15
    lsl x16, x13, #2
    add x15, x15, x16
    add x15, x15, x14
    ldrb w15, [x19, x15]
    cbz w15, wb_next_x
    lsl x16, x12, #2
    add x16, x16, x14        // x
    mov x17, #3
    mul x17, x11, x17
    add x17, x17, x13        // y
    cmp x16, x20
    csel x20, x16, x20, lo
    cmp x16, x22
    csel x22, x16, x22, hi
    cmp x17, x21
    csel x21, x17, x21, lo
    cmp x17, x23
    csel x23, x17, x23, hi
    add x24, x24, #1
    add x25, x25, x16
    add x26, x26, x17
wb_next_x:
    add x14, x14, #1
    b wb_sx
wb_next_sy:
    add x13, x13, #1
    b wb_sy
wb_next_cell:
    add x9, x9, #1
    b wb_cell
wb_done:
    ldr x9, =whole_area
    str x24, [x9]
    ldr x9, =whole_x0
    str x20, [x9]
    ldr x9, =whole_y0
    str x21, [x9]
    ldr x9, =whole_x1
    str x22, [x9]
    ldr x9, =whole_y1
    str x23, [x9]
    ldr x9, =whole_sum_x
    str x25, [x9]
    ldr x9, =whole_sum_y
    str x26, [x9]
    cbz x24, wb_empty
    mov x10, x24
    udiv x11, x25, x10
    udiv x12, x26, x10
    ldr x9, =whole_center_x
    str x11, [x9]
    ldr x9, =whole_center_y
    str x12, [x9]
    ldr x9, =whole_label
    str x24, [x9]
    b wb_ret
wb_empty:
    ldr x9, =whole_center_x
    str xzr, [x9]
    ldr x9, =whole_center_y
    str xzr, [x9]
    ldr x9, =whole_label
    str xzr, [x9]
wb_ret:
    mov x0, x24
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
