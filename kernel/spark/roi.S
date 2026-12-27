// roi.S — full-resolution ROI attention / fine judgment feed.
//
// Coarse pass: sample a 64x48 luma grid from hr_raw16 (40x40-pixel blocks).
// A moving bright block (or the brightest block on the first/static frame) is
// selected as the ROI center.  The 160x120 ROI is then sampled into a 16x12
// structure frame at 10-pixel cells, encoded into 16 structure unit raws, and
// judged through the normal A/N path.  The ROI root is a raw object in zone 11
// carrying bbox/center, unit ids and the 16x12 RGB crop.
//
// This is the attention side of the latency trade: the global structure layer
// still sees 16x12 of the whole frame; only the selected ROI sees the 20x finer
// 16x12 crop.

.equ ROI_W,             160
.equ ROI_H,             120
.equ ROI_GRID_W,        64
.equ ROI_GRID_H,        48
.equ ROI_BLOCK,         40
.equ ROI_CELL,          10
.equ ROI_ROOT_MAGIC,    0x31494F52          // "ROI1"
.equ ROI_ROOT_LEN,      712
.equ ROI_UNITS,         16
.equ ZONE_ROI,          11
.equ ROI_SRC_W,         2592
.equ ROI_SRC_H,         1944
.equ HR_RAW16_ROW,      5184

.section .bss
.align 3
.global roi_prev_luma
roi_prev_luma:  .skip ROI_GRID_W*ROI_GRID_H
.global roi_cur_luma
roi_cur_luma:   .skip ROI_GRID_W*ROI_GRID_H
.global roi_have_prev
roi_have_prev:  .skip 8
.global roi_x
roi_x:          .skip 4
.global roi_y
roi_y:          .skip 4
.global roi_cx
roi_cx:         .skip 4
.global roi_cy
roi_cy:         .skip 4
.global roi_score
roi_score:      .skip 4
.global roi_mode
roi_mode:       .skip 4
.global roi_t
roi_t:          .skip 4
.global roi_match
roi_match:      .skip 4
.global roi_gap
roi_gap:        .skip 4
.global roi_root_id
roi_root_id:    .skip 4
.global roi_trigger_ref
roi_trigger_ref: .skip 4
.global roi_method_ref
roi_method_ref:  .skip 4
.global roi_rgb
roi_rgb:        .skip 576
.global roi_units
roi_units:      .skip 192
roi_unit_ids:   .skip ROI_UNITS*4
roi_unit_targets: .skip ROI_UNITS*4
roi_root_buf:   .skip 1024

.section .rodata
roi_msg_prefix: .asciz "V2 ROI frame="
roi_msg_cx:     .asciz " cx="
roi_msg_cy:     .asciz " cy="
roi_msg_w:      .asciz " w="
roi_msg_h:      .asciz " h="
roi_msg_mode:   .asciz " mode="
roi_msg_match:  .asciz " match="
roi_msg_gap:    .asciz " gap="
roi_msg_root:   .asciz " root="
roi_msg_nl:     .asciz "\n"

.section .text
.global roi_reset
roi_reset:
    ldr x9, =roi_have_prev
    str wzr, [x9]
    ldr x9, =roi_root_id
    str wzr, [x9]
    ldr x9, =roi_trigger_ref
    str wzr, [x9]
    ldr x9, =roi_method_ref
    str wzr, [x9]
    ret

// Method/action entry: force the ROI window top-left.  Width/height are the
// fixed 160x120 ROI; mode 3 means a method-selected inspection.
.global roi_set_region
roi_set_region:
    ldr x9, =roi_x
    str w0, [x9]
    ldr x9, =roi_y
    str w1, [x9]
    add w2, w0, #(ROI_W/2)
    ldr x9, =roi_cx
    str w2, [x9]
    add w2, w1, #(ROI_H/2)
    ldr x9, =roi_cy
    str w2, [x9]
    ldr x9, =roi_mode
    mov w10, #3
    str w10, [x9]
    ldr x9, =roi_score
    str wzr, [x9]
    ret

// w0=trigger ref (P4/gap), w1=method/behavior id.
.global roi_set_trigger
roi_set_trigger:
    ldr x9, =roi_trigger_ref
    str w0, [x9]
    ldr x9, =roi_method_ref
    str w1, [x9]
    ret

// w0=x, w1=y, w2=w, w3=h, w4=16-bit raw16 value.  Test helper.
.global roi_fill_rect
roi_fill_rect:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    stp x27, x28, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    mov w21, w2
    mov w22, w3
    mov w23, w4
    ldr x24, =hr_raw16
    mov x9, #HR_RAW16_ROW
    mul x10, x20, x9              // y * raw16 row stride
    mov x11, #2
    mul x11, x19, x11             // x * 2
    add x10, x10, x11
    add x24, x24, x10
    mov w25, #0                   // row
rfr_row:
    cmp w25, w22
    b.hs rfr_done
    mov x26, x24
    mov w27, #0
rfr_col:
    cmp w27, w21
    b.hs rfr_next_row
    strh w23, [x26]
    add x26, x26, #2
    add w27, w27, #1
    b rfr_col
rfr_next_row:
    mov w9, #HR_RAW16_ROW
    add x24, x24, x9
    add w25, w25, #1
    b rfr_row
rfr_done:
    ldp x27, x28, [sp], #16
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Coarse ROI selection from hr_raw16.  No floating point.
.global roi_scan
roi_scan:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    stp x27, x28, [sp, #-16]!
    sub sp, sp, #32

    ldr x9, =roi_trigger_ref
    str wzr, [x9]
    ldr x9, =roi_method_ref
    str wzr, [x9]
    ldr x19, =hr_raw16
    ldr x20, =roi_cur_luma
    ldr x21, =roi_prev_luma
    mov w22, #0                  // max motion diff
    mov w23, #0                  // max diff index
    mov w24, #0                  // max luma
    mov w25, #0                  // max luma index
    mov w26, #0                  // row 0..47

rs_row:
    cmp w26, #ROI_GRID_H
    b.hs rs_first_done
    mov w9, #ROI_BLOCK
    mul w10, w26, w9
    add w10, w10, #20            // y = row*40+20
    mov w9, #HR_RAW16_ROW
    mul w10, w10, w9             // byte offset
    add x28, x19, x10
    add x28, x28, #40            // x=20 -> 40 bytes
    mov w27, #0                  // col
rs_col:
    cmp w27, #ROI_GRID_W
    b.hs rs_next_row
    ldrh w5, [x28]               // B
    ldrh w6, [x28, #2]           // G1
    ldrh w7, [x28, #HR_RAW16_ROW] // G2
    ldrh w8, [x28, #HR_RAW16_ROW+2] // R
    lsr w5, w5, #2
    lsr w6, w6, #2
    lsr w7, w7, #2
    lsr w8, w8, #2
    add w9, w5, w6
    add w9, w9, w7
    add w9, w9, w8
    lsr w9, w9, #2              // luma 0..255
    lsl w10, w26, #6
    add w10, w10, w27            // luma index
    strb w9, [x20, x10]
    ldrb w11, [x21, x10]
    sub w12, w9, w11
    cmp w12, #0
    b.ge rs_abs_ok
    neg w12, w12
rs_abs_ok:
    cmp w12, w22
    b.ls rs_no_diff
    mov w22, w12
    mov w23, w10
rs_no_diff:
    cmp w9, w24
    b.ls rs_no_luma
    mov w24, w9
    mov w25, w10
rs_no_luma:
    add x28, x28, #(ROI_BLOCK*2)
    add w27, w27, #1
    b rs_col
rs_next_row:
    add w26, w26, #1
    b rs_row
rs_first_done:
    // Save first-pass selections.
    str w22, [sp, #0]
    str w23, [sp, #4]
    str w24, [sp, #8]
    str w25, [sp, #12]

    ldr x9, =roi_have_prev
    ldr w10, [x9]
    cbz w10, rs_brightness_only
    cmp w22, #8                  // ignore tiny sensor noise
    b.lo rs_brightness_only

    // Motion present: among blocks with at least half the max difference,
    // prefer the brightest current block.  This picks the new white-ball
    // location over the old location left in the previous frame.
    mov w23, #0                  // best luma
    mov w24, #0                  // best index
    mov w25, #0                  // found
    mov w26, #0                  // index
rs_motion_loop:
    cmp w26, #ROI_GRID_W*ROI_GRID_H
    b.hs rs_motion_done
    ldrb w9, [x20, x26]
    ldrb w10, [x21, x26]
    sub w11, w9, w10
    cmp w11, #0
    b.ge rs_motion_abs
    neg w11, w11
rs_motion_abs:
    add w12, w11, w11
    cmp w12, w22
    b.lo rs_motion_next
    cmp w9, w23
    b.ls rs_motion_next
    mov w23, w9
    mov w24, w26
    mov w25, #1
rs_motion_next:
    add w26, w26, #1
    b rs_motion_loop
rs_motion_done:
    cbz w25, rs_brightness_only
    mov w22, #1                  // mode 1 = motion
    mov w23, w24                 // chosen index
    ldr w24, [sp, #8]            // not used for score; mode selected luma
    mov w24, w23
    mov w9, #ROI_GRID_W*ROI_GRID_H
    // recover selected luma from map
    ldrb w24, [x20, x23]
    b rs_have_choice

rs_brightness_only:
    ldr w24, [sp, #8]            // max luma
    ldr w23, [sp, #12]           // max-luma index
    mov w22, #2                  // mode 2 = brightness

rs_have_choice:
    // idx = w23, mode = w22, score = w24.
    and w25, w23, #(ROI_GRID_W-1) // col
    lsr w26, w23, #6              // row
    mov w9, #ROI_BLOCK
    mul w25, w25, w9
    add w25, w25, #20             // cx
    mul w26, w26, w9
    add w26, w26, #20             // cy

    // ROI x = cx-80, clamp [0, 2592-160=2432]
    sub w27, w25, #(ROI_W/2)
    cmp w27, #0
    b.ge rs_xok
    mov w27, #0
rs_xok:
    cmp w27, #(ROI_SRC_W-ROI_W)
    b.le rs_xclamp
    mov w27, #(ROI_SRC_W-ROI_W)
rs_xclamp:
    // ROI y = cy-60, clamp [0, 1944-120=1824]
    sub w28, w26, #(ROI_H/2)
    cmp w28, #0
    b.ge rs_yok
    mov w28, #0
rs_yok:
    cmp w28, #(ROI_SRC_H-ROI_H)
    b.le rs_yclamp
    mov w28, #(ROI_SRC_H-ROI_H)
rs_yclamp:
    ldr x9, =roi_x
    str w27, [x9]
    ldr x9, =roi_y
    str w28, [x9]
    add w10, w27, #(ROI_W/2)
    ldr x9, =roi_cx
    str w10, [x9]
    add w10, w28, #(ROI_H/2)
    ldr x9, =roi_cy
    str w10, [x9]
    ldr x9, =roi_score
    str w24, [x9]
    ldr x9, =roi_mode
    str w22, [x9]

    // Copy current luma into previous map (384 8-byte moves).
    mov x9, #0
    mov x10, #(ROI_GRID_W*ROI_GRID_H)
rs_copy:
    cmp x9, x10
    b.hs rs_copy_done
    ldr x11, [x20, x9]
    str x11, [x21, x9]
    add x9, x9, #8
    b rs_copy
rs_copy_done:
    ldr x9, =roi_have_prev
    mov w10, #1
    str w10, [x9]

    add sp, sp, #32
    ldp x27, x28, [sp], #16
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Sample the selected 160x120 ROI into a 16x12 RGB structure frame.
.global roi_sample
roi_sample:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    ldr x19, =hr_raw16
    ldr x20, =roi_rgb
    ldr x9, =roi_x
    ldr w21, [x9]
    ldr x9, =roi_y
    ldr w22, [x9]
    mov w23, #0                  // row
rsp_row:
    cmp w23, #12
    b.hs rsp_done
    mov w9, #ROI_CELL
    mul w10, w23, w9
    add w10, w10, w22
    add w10, w10, #4             // y = roi_y + row*10 + 4
    mov w9, #HR_RAW16_ROW
    mul w10, w10, w9
    add x24, x19, x10
    mov w9, #2
    mul w10, w21, w9
    add x24, x24, x10
    add x24, x24, #8             // x = roi_x + 4 -> 8 bytes
    mov w25, #0                  // col
rsp_col:
    cmp w25, #16
    b.hs rsp_next_row
    ldrh w5, [x24]               // B
    ldrh w6, [x24, #2]           // G1
    ldrh w7, [x24, #HR_RAW16_ROW] // G2
    ldrh w8, [x24, #HR_RAW16_ROW+2] // R
    lsr w5, w5, #2
    lsr w6, w6, #2
    lsr w7, w7, #2
    lsr w8, w8, #2
    add w11, w6, w7
    lsr w11, w11, #1             // G
    lsl w12, w23, #4
    add w12, w12, w25            // pixel index
    mov w13, #3
    mul w12, w12, w13
    add x12, x20, x12
    strb w8, [x12]               // R
    strb w11, [x12, #1]          // G
    strb w5, [x12, #2]           // B
    add x24, x24, #(ROI_CELL*2)
    add w25, w25, #1
    b rsp_col
rsp_next_row:
    add w23, w23, #1
    b rsp_row
rsp_done:
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Judge the sampled ROI: 16 structure units through A/N, then a zone-11 ROI
// root with bbox/center/unit ids/RGB.  roi_t must be set by the caller.
.global roi_judge
roi_judge:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    stp x27, x28, [sp, #-16]!
    ldr x0, =roi_rgb
    ldr x1, =roi_units
    bl encode_units
    mov w21, #0                  // unit index
    mov w22, #0                  // matched
    mov w23, #0                  // gaps
    ldr x24, =roi_units
    ldr x25, =roi_unit_ids
    ldr x9, =roi_t
    ldr w26, [x9]
rj_loop:
    cmp w21, #ROI_UNITS
    b.hs rj_units_done
    mov x9, #12
    mul x10, x21, x9
    add x10, x24, x10            // unit pointer
    mov x0, x10
    mov x1, #12
    mov w2, #1                   // F/visual zone
    mov w3, w26
    bl ard2_add
    cbz w0, rj_add_fail
    mov w27, w0                  // unit raw id
    str w27, [x25, x21, lsl #2]
    mov x0, x10
    mov x1, #12
    mov w2, #1
    mov w3, w26
    mov w4, w27
    bl ard_judge_id
    cbz w0, rj_hit
    ldr x9, =roi_unit_targets
    str w27, [x9, x21, lsl #2]
    add w23, w23, #1
    b rj_next
rj_hit:
    cbz x1, rj_hit_self
    b rj_store_target
rj_hit_self:
    mov x1, x27
rj_store_target:
    ldr x9, =roi_unit_targets
    str w1, [x9, x21, lsl #2]
    add w22, w22, #1
    b rj_next
rj_add_fail:
    ldr x9, =roi_unit_ids
    str wzr, [x9, x21, lsl #2]
    ldr x9, =roi_unit_targets
    str wzr, [x9, x21, lsl #2]
    add w23, w23, #1
rj_next:
    add w21, w21, #1
    b rj_loop

rj_units_done:
    // Build the ROI root.
    ldr x19, =roi_root_buf
    mov x9, x19
    mov x10, #(ROI_ROOT_LEN/8)
rj_zero:
    str xzr, [x9], #8
    subs x10, x10, #1
    b.ne rj_zero
    ldr w10, =ROI_ROOT_MAGIC
    str w10, [x19]
    mov w10, #1
    str w10, [x19, #4]
    ldr x9, =roi_x
    ldr w10, [x9]
    str w10, [x19, #8]
    ldr x9, =roi_y
    ldr w10, [x9]
    str w10, [x19, #12]
    mov w10, #ROI_W
    str w10, [x19, #16]
    mov w10, #ROI_H
    str w10, [x19, #20]
    ldr x9, =roi_cx
    ldr w10, [x9]
    str w10, [x19, #24]
    ldr x9, =roi_cy
    ldr w10, [x9]
    str w10, [x19, #28]
    mov w10, #ROI_SRC_W
    str w10, [x19, #32]
    mov w10, #ROI_SRC_H
    str w10, [x19, #36]
    ldr x9, =roi_score
    ldr w10, [x9]
    str w10, [x19, #40]
    ldr x9, =roi_mode
    ldr w10, [x9]
    str w10, [x19, #44]
    str w26, [x19, #48]          // t
    mov w10, #ROI_UNITS
    str w10, [x19, #52]
    str w22, [x19, #56]          // match
    str w23, [x19, #60]          // gap
    ldr x9, =roi_unit_ids
    add x10, x19, #64
    mov w11, #0
rj_copy_ids:
    ldr w12, [x9, x11, lsl #2]
    str w12, [x10, x11, lsl #2]
    add w11, w11, #1
    cmp w11, #ROI_UNITS
    b.lo rj_copy_ids
    ldr x9, =roi_rgb
    add x10, x19, #128
    mov w11, #0
rj_copy_rgb:
    ldr x12, [x9, x11, lsl #3]
    str x12, [x10, x11, lsl #3]
    add w11, w11, #1
    cmp w11, #(576/8)
    b.lo rj_copy_rgb
    ldr x9, =roi_trigger_ref
    ldr w10, [x9]
    str w10, [x19, #704]
    ldr x9, =roi_method_ref
    ldr w10, [x9]
    str w10, [x19, #708]

    mov x0, x19
    mov x1, #ROI_ROOT_LEN
    mov w2, #ZONE_ROI
    mov w3, w26
    bl ard2_add
    cbz w0, rj_fail
    mov w20, w0
    ldr x9, =roi_root_id
    str w20, [x9]
    // The ROI root itself is an affirmed object (A index).
    mov w0, #0
    mov w1, w20
    mov w2, w26
    mov w3, #0
    bl idx_add
    ldr x9, =roi_match
    str w22, [x9]
    ldr x9, =roi_gap
    str w23, [x9]
    mov x0, #1
    b rj_out
rj_fail:
    mov x0, #0
rj_out:
    ldp x27, x28, [sp], #16
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

.global roi_print
roi_print:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    ldr x0, =roi_msg_prefix
    bl puts
    ldr x9, =roi_t
    ldr w0, [x9]
    bl putu
    ldr x0, =roi_msg_cx
    bl puts
    ldr x9, =roi_cx
    ldr w0, [x9]
    bl putu
    ldr x0, =roi_msg_cy
    bl puts
    ldr x9, =roi_cy
    ldr w0, [x9]
    bl putu
    ldr x0, =roi_msg_w
    bl puts
    mov w0, #ROI_W
    bl putu
    ldr x0, =roi_msg_h
    bl puts
    mov w0, #ROI_H
    bl putu
    ldr x0, =roi_msg_mode
    bl puts
    ldr x9, =roi_mode
    ldr w0, [x9]
    bl putu
    ldr x0, =roi_msg_match
    bl puts
    ldr x9, =roi_match
    ldr w0, [x9]
    bl putu
    ldr x0, =roi_msg_gap
    bl puts
    ldr x9, =roi_gap
    ldr w0, [x9]
    bl putu
    ldr x0, =roi_msg_root
    bl puts
    ldr x9, =roi_root_id
    ldr w0, [x9]
    bl putu
    ldr x0, =roi_msg_nl
    bl puts
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Live step: set t from livev4_n, scan, sample, judge, report.
.global roi_live_step
roi_live_step:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    ldr x9, =livev4_n
    ldr w10, [x9]
    ldr x9, =roi_t
    str w10, [x9]
    bl roi_scan
    bl roi_sample
    bl roi_judge
    bl roi_print
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Synthetic ROI selftest: bright square, then move it; verify brightness and
// motion selection (no camera required).
.global roi_selftest
roi_selftest:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    bl roi_reset
    // first frame: 80x80 white square at (1000,800)
    mov w0, #1000
    mov w1, #800
    mov w2, #80
    mov w3, #80
    mov w4, #1000
    bl roi_fill_rect
    ldr x9, =roi_t
    mov w10, #1
    str w10, [x9]
    bl roi_scan
    bl roi_sample
    bl roi_judge
    bl roi_print
    // second frame: move the square to (1500,1000)
    mov w0, #1000
    mov w1, #800
    mov w2, #80
    mov w3, #80
    mov w4, #0
    bl roi_fill_rect
    mov w0, #1500
    mov w1, #1000
    mov w2, #80
    mov w3, #80
    mov w4, #1000
    bl roi_fill_rect
    ldr x9, =roi_t
    mov w10, #2
    str w10, [x9]
    bl roi_scan
    bl roi_sample
    bl roi_judge
    bl roi_print
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
