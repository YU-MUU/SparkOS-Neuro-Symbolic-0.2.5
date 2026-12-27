// SparkOS rough structure levels: 16 fine units -> 4 medium units + 1 coarse
// unit.  The fine 16x12 direction grid is reconstructed from the fine units;
// each coarse subcell takes the mode of its direction codes.  This is the
// 16/4/1 rough-level path; exact byte equality remains the judgment rule.
.section .bss
.align 3
.global level_grid
level_grid: .skip 192
.global level4
level4:     .skip 48
.global level1
level1:     .skip 12
.align 3
level_counts: .skip 16

.section .text
// w0=struct_buf (16 cells x12 codes) -> builds level4/level1.
.global encode_levels
encode_levels:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    stp x27, x28, [sp, #-16]!
    mov x19, x0
    // Reconstruct the 16x12 fine direction grid.
    ldr x20, =level_grid
    mov x9, #0                 // cell
lg_cell:
    cmp x9, #16
    b.hs lg_grid_done
    mov x10, #4
    udiv x11, x9, x10          // cy
    msub x12, x11, x10, x9     // cx
    mov x13, #0                // sy
lg_sy:
    cmp x13, #3
    b.hs lg_next_cell
    mov x14, #0                // sx
lg_sx:
    cmp x14, #4
    b.hs lg_next_sy
    mov x15, #12
    mul x15, x9, x15
    lsl x16, x13, #2
    add x15, x15, x16
    add x15, x15, x14
    ldrb w15, [x19, x15]
    lsl x16, x12, #2
    add x16, x16, x14          // x
    mov x17, #3
    mul x17, x11, x17
    add x17, x17, x13          // y
    lsl x27, x17, #4
    add x27, x27, x16
    strb w15, [x20, x27]
    add x14, x14, #1
    b lg_sx
lg_next_sy:
    add x13, x13, #1
    b lg_sy
lg_next_cell:
    add x9, x9, #1
    b lg_cell
lg_grid_done:
    // 4 medium units: 2x2 cells, each 4x3 subcells of 2x2 pixels.
    mov x19, #0                // coarse unit 0..3
lg4_unit:
    cmp x19, #4
    b.hs lg4_done
    mov x9, #2
    udiv x11, x19, x9          // cy
    msub x12, x11, x9, x19     // cx
    mov x13, #0                // sy
lg4_sy:
    cmp x13, #3
    b.hs lg4_next_unit
    mov x14, #0                // sx
lg4_sx:
    cmp x14, #4
    b.hs lg4_next_sy
    ldr x9, =level_counts
    stp xzr, xzr, [x9]         // clear 5 counts (writes 16 bytes; okay)
    mov x15, #0                // dy
lg4_dy:
    cmp x15, #2
    b.hs lg4_mode
    mov x16, #0                // dx
lg4_dx:
    cmp x16, #2
    b.hs lg4_next_dy
    mov x9, #8
    mul x17, x12, x9
    lsl x27, x14, #1
    add x17, x17, x27
    add x17, x17, x16          // x
    mov x9, #6
    mul x27, x11, x9
    lsl x9, x13, #1
    add x27, x27, x9
    add x27, x27, x15          // y
    lsl x9, x27, #4
    add x9, x9, x17
    ldr x10, =level_grid
    ldrb w21, [x10, x9]
    ldr x10, =level_counts
    ldrb w24, [x10, x21]
    add w24, w24, #1
    strb w24, [x10, x21]
    add x16, x16, #1
    b lg4_dx
lg4_next_dy:
    add x15, x15, #1
    b lg4_dy
lg4_mode:
    ldr x9, =level_counts
    mov x21, #0                // code
    mov x22, #0                // best count
    mov x23, #0                // best code
lg4_scan:
    cmp x21, #5
    b.hs lg4_store
    ldrb w24, [x9, x21]
    cmp w24, w22
    b.ls lg4_scan_next
    mov w22, w24
    mov w23, w21
lg4_scan_next:
    add x21, x21, #1
    b lg4_scan
lg4_store:
    mov x9, #12
    mul x17, x19, x9
    lsl x27, x13, #2
    add x17, x17, x27
    add x17, x17, x14
    ldr x10, =level4
    strb w23, [x10, x17]
    add x14, x14, #1
    b lg4_sx
lg4_next_sy:
    add x13, x13, #1
    b lg4_sy
lg4_next_unit:
    add x19, x19, #1
    b lg4_unit
lg4_done:
    // 1 coarse unit: 4x3 subcells of 4x4 pixels.
    mov x13, #0                // sy
lg1_sy:
    cmp x13, #3
    b.hs lg1_done
    mov x14, #0                // sx
lg1_sx:
    cmp x14, #4
    b.hs lg1_next_sy
    ldr x9, =level_counts
    stp xzr, xzr, [x9]
    mov x15, #0                // dy
lg1_dy:
    cmp x15, #4
    b.hs lg1_mode
    mov x16, #0                // dx
lg1_dx:
    cmp x16, #4
    b.hs lg1_next_dy
    lsl x17, x14, #2
    add x17, x17, x16          // x
    lsl x27, x13, #2
    add x27, x27, x15          // y
    lsl x9, x27, #4
    add x9, x9, x17
    ldr x10, =level_grid
    ldrb w11, [x10, x9]
    ldr x10, =level_counts
    ldrb w12, [x10, x11]
    add w12, w12, #1
    strb w12, [x10, x11]
    add x16, x16, #1
    b lg1_dx
lg1_next_dy:
    add x15, x15, #1
    b lg1_dy
lg1_mode:
    ldr x9, =level_counts
    mov x21, #0
    mov x22, #0
    mov x23, #0
lg1_scan:
    cmp x21, #5
    b.hs lg1_store
    ldrb w24, [x9, x21]
    cmp w24, w22
    b.ls lg1_scan_next
    mov w22, w24
    mov w23, w21
lg1_scan_next:
    add x21, x21, #1
    b lg1_scan
lg1_store:
    lsl x17, x13, #2
    add x17, x17, x14
    ldr x10, =level1
    strb w23, [x10, x17]
    add x14, x14, #1
    b lg1_sx
lg1_next_sy:
    add x13, x13, #1
    b lg1_sy
lg1_done:
    ldp x27, x28, [sp], #16
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Boot demo: encode the current structure frame into 4/1 rough levels.
.global levels_demo
levels_demo:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    ldr x0, =struct_buf
    bl encode_levels
    mov x19, #0                 // l4 nonzero
    mov x20, #0                 // l4 index
ld4_count:
    cmp x20, #48
    b.hs ld4_done
    ldr x9, =level4
    ldrb w10, [x9, x20]
    cbz w10, ld4_next
    add x19, x19, #1
ld4_next:
    add x20, x20, #1
    b ld4_count
ld4_done:
    mov x20, #0                 // l1 nonzero
    mov x21, #0
ld1_count:
    cmp x21, #12
    b.hs ld1_done
    ldr x9, =level1
    ldrb w10, [x9, x21]
    cbz w10, ld1_next
    add x20, x20, #1
ld1_next:
    add x21, x21, #1
    b ld1_count
ld1_done:
    ldr x0, =msg_levels
    bl puts
    mov w0, w19
    bl putu
    ldr x0, =msg_levels_l1
    bl puts
    mov w0, w20
    bl putu
    ldr x0, =msg_levels_first
    bl puts
    ldr x9, =level1
    ldrb w0, [x9]
    bl putu
    ldr x0, =newline_levels
    bl puts
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

.section .rodata
msg_levels: .asciz "V2 LEVELS l4nonzero="
msg_levels_l1: .asciz " l1nonzero="
msg_levels_first: .asciz " l1first="
newline_levels: .asciz "\n"
