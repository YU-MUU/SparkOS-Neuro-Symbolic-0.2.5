// SparkOS C/W groups over whole-A structure indexes, plus C-member M mappings.
// Structure whole indexes have 16 target units and MIDX_FLAG_WHOLE.  C groups
// use unit-set Jaccard; W is a C group's member set.  No model/weights.
.equ ZONE_M, 2
.equ MIDX_KIND_A, 0
.equ MIDX_KIND_C, 2
.equ MIDX_KIND_W, 3
.equ MIDX_FLAG_WHOLE, 1
.equ MIDX_FLAG_REF_INDEX, 2
.equ CW_WHOLE_MAX, 16
.equ CW_TARGET_MAX, 16
.equ CW_LINK_MAX, 64

.section .bss
.align 3
.global cw_ua
cw_ua:          .skip CW_TARGET_MAX*4
.global cw_ub
cw_ub:          .skip CW_TARGET_MAX*4
.global cw_whole_ids
cw_whole_ids:   .skip CW_WHOLE_MAX*4
.global cw_whole_n
cw_whole_n:     .skip 8
.global cw_targets
cw_targets:     .skip CW_TARGET_MAX*4
.global cw_c_n
cw_c_n:         .skip 8
.global cw_w_n
cw_w_n:         .skip 8
.global cw_last_c
cw_last_c:      .skip 8
.global cw_last_w
cw_last_w:      .skip 8
.global cw_link_n
cw_link_n:      .skip 8
.global cw_link_frame
cw_link_frame:  .skip CW_LINK_MAX*4
.global cw_link_m
cw_link_m:      .skip CW_LINK_MAX*4
.global cw_methods_buf
cw_methods_buf: .skip 128

.section .rodata
cw_m1_data: .ascii "m1"
cw_m2_data: .ascii "m2"

.section .text
// w0=raw id A, w1=raw id B -> x0=1 if same raw payload bytes.
.global cw_raw_equal
cw_raw_equal:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    ldr x9, =ard2_len
    ldr w21, [x9, w19, uxtw #2]
    ldr w22, [x9, w20, uxtw #2]
    cmp w21, w22
    b.ne cw_re_no
    ldr x9, =ard2_off
    ldr w23, [x9, w19, uxtw #2]
    ldr w24, [x9, w20, uxtw #2]
    ldr x9, =ard2_pool
    add x0, x9, x23
    add x1, x9, x24
    mov w2, w21
    bl mem_eq
    b cw_re_out
cw_re_no:
    mov x0, #0
cw_re_out:
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=midx whole id, x1=output halfword buffer -> w0=unique unit count.
.global cw_unit_build
cw_unit_build:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    mov x19, x0                 // midx raw id
    mov x24, x1
    mov w0, w19
    bl midx_get_ntarget
    mov w21, w0
    mov x22, #0                 // target i
    mov x23, #0                 // unique count
cub_loop:
    cmp x22, x21
    b.hs cub_done
    mov w0, w19
    mov w1, w22
    bl midx_get_target
    mov w25, w0
    mov x26, #0                 // existing j
cub_check:
    cmp x26, x23
    b.hs cub_append
    ldr w0, [x24, x26, lsl #2]
    mov w1, w25
    bl cw_raw_equal
    cbnz w0, cub_next
    add x26, x26, #1
    b cub_check
cub_append:
    str w25, [x24, x23, lsl #2]
    add x23, x23, #1
cub_next:
    add x22, x22, #1
    b cub_loop
cub_done:
    mov w0, w23
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=midx A, w1=midx B -> x0=intersection, x1=union.
.global cw_similarity
cw_similarity:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    ldr x1, =cw_ua
    bl cw_unit_build
    mov x21, x0                 // ua
    mov w0, w20
    ldr x1, =cw_ub
    bl cw_unit_build
    mov x22, x0                 // ub
    mov x23, #0                 // inter
    mov x24, #0                 // i
cws_i:
    cmp x24, x21
    b.hs cws_done
    ldr x9, =cw_ua
    ldr w25, [x9, x24, lsl #2]
    mov x26, #0                 // j
cws_j:
    cmp x26, x22
    b.hs cws_i_next
    ldr x9, =cw_ub
    ldr w0, [x9, x26, lsl #2]
    mov w1, w25
    bl cw_raw_equal
    cbnz w0, cws_hit
    add x26, x26, #1
    b cws_j
cws_hit:
    add x23, x23, #1
cws_i_next:
    add x24, x24, #1
    b cws_i
cws_done:
    add x0, x21, x22
    sub x0, x0, x23
    mov x1, x0                  // union
    mov x0, x23                 // inter
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Collect structure whole indexes into cw_whole_ids; x0=count.
.global cw_collect_wholes
cw_collect_wholes:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    bl midx_first
    mov w21, w0
    mov x20, #0                 // count
ccw_loop:
    cbz w21, ccw_done
    mov w0, w21
    bl midx_get_kind
    cmp w0, #MIDX_KIND_A
    b.ne ccw_next
    mov w0, w21
    bl midx_get_flags
    and w22, w0, #MIDX_FLAG_WHOLE
    cbz w22, ccw_next
    mov w0, w21
    bl midx_get_ntarget
    cmp w0, #16
    b.ne ccw_next
    cmp x20, #CW_WHOLE_MAX
    b.hs ccw_done
    ldr x9, =cw_whole_ids
    str w21, [x9, x20, lsl #2]
    add x20, x20, #1
ccw_next:
    mov w0, w21
    bl midx_next
    mov w21, w0
    b ccw_loop
ccw_done:
    ldr x9, =cw_whole_n
    str x20, [x9]
    mov w0, w20
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Build C/W groups from structure whole indexes.
.global cw_form
cw_form:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    stp x27, x28, [sp, #-16]!
    bl cw_collect_wholes
    mov x19, x0                 // n wholes
    mov x20, #0                 // i
cf_i:
    cmp x20, x19
    b.hs cf_done
    ldr x9, =cw_whole_ids
    ldr w21, [x9, x20, lsl #2] // whole id i
    mov w22, #0                 // best inter
    mov w23, #1                 // best union
    mov x24, #0                 // j
cf_find:
    cmp x24, x19
    b.hs cf_after_find
    cmp x24, x20
    b.eq cf_find_next
    ldr x9, =cw_whole_ids
    ldr w25, [x9, x24, lsl #2]
    mov w0, w21
    mov w1, w25
    bl cw_similarity
    mov x26, x0                 // inter
    mov x27, x1                 // union
    cbz x26, cf_find_next
    mul w28, w26, w23
    mul w9, w22, w27
    cmp w28, w9
    b.ls cf_find_next
    mov w22, w26
    mov w23, w27
cf_find_next:
    add x24, x24, #1
    b cf_find
cf_after_find:
    cbz w22, cf_i_next
    // First target is i's whole-frame raw id.
    mov w0, w21
    bl midx_get_ref
    mov w10, w0
    ldr x11, =cw_targets
    str w10, [x11]
    mov x25, #1                 // target count
    mov x24, #0                 // j
cf_ties:
    cmp x24, x19
    b.hs cf_make
    cmp x24, x20
    b.eq cf_ties_next
    ldr x9, =cw_whole_ids
    ldr w27, [x9, x24, lsl #2]
    mov w0, w21
    mov w1, w27
    bl cw_similarity
    mov x28, x0                 // inter
    mov x9, x1                  // union
    cbz x28, cf_ties_next
    mul w10, w28, w23
    mul w11, w22, w9
    cmp w10, w11
    b.ne cf_ties_next
    mov w0, w27
    bl midx_get_ref
    mov w10, w0
    ldr x11, =cw_targets
    str w10, [x11, x25, lsl #2]
    add x25, x25, #1
cf_ties_next:
    add x24, x24, #1
    b cf_ties
cf_make:
    // Only the member with the smallest frame raw id creates this group.
    ldr x11, =cw_targets
    ldr w12, [x11]             // minimum ref so far
    mov x10, #1
cf_min:
    cmp x10, x25
    b.hs cf_min_done
    ldr w13, [x11, x10, lsl #2]
    cmp w13, w12
    b.hs cf_min_next
    mov w12, w13
cf_min_next:
    add x10, x10, #1
    b cf_min
cf_min_done:
    mov w0, w21
    bl midx_get_ref
    mov w14, w0
    cmp w14, w12
    b.ne cf_i_next
    // C index over the whole-frame raw ids.
    mov w0, w21
    bl midx_get_t
    mov w4, w0
    mov x0, #MIDX_KIND_C
    mov w1, #0
    ldr x2, =cw_targets
    mov w3, w25
    mov w5, #0
    bl midx_add
    cbz x0, cf_i_next
    mov x22, x0                 // C id
    ldr x9, =cw_c_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
    ldr x9, =cw_last_c
    str x0, [x9]
    // W is the same member set; its ref points at the C owner and its label
    // nests the C label (MIDX_FLAG_REF_INDEX).
    mov x0, #MIDX_KIND_W
    mov w1, w22
    ldr x2, =cw_targets
    mov w3, w25
    mov w4, #0
    mov w5, #MIDX_FLAG_REF_INDEX
    bl midx_add
    cbz x0, cf_i_next
    ldr x9, =cw_last_w
    str x0, [x9]
    ldr x9, =cw_w_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
cf_i_next:
    add x20, x20, #1
    b cf_i
cf_done:
    ldp x27, x28, [sp], #16
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=frame raw id, w1=M raw id -> x0=1/0.
.global cw_link_m_obj
cw_link_m_obj:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    ldr x9, =cw_link_n
    ldr x21, [x9]
    mov x22, #0
cwl_dup:
    cmp x22, x21
    b.hs cwl_add
    ldr x9, =cw_link_frame
    ldr w10, [x9, x22, lsl #2]
    cmp w10, w19
    b.ne cwl_dup_next
    ldr x9, =cw_link_m
    ldr w10, [x9, x22, lsl #2]
    cmp w10, w20
    b.eq cwl_fail
cwl_dup_next:
    add x22, x22, #1
    b cwl_dup
cwl_add:
    cmp x21, #CW_LINK_MAX
    b.hs cwl_fail
    ldr x9, =cw_link_frame
    str w19, [x9, x21, lsl #2]
    ldr x9, =cw_link_m
    str w20, [x9, x21, lsl #2]
    add x21, x21, #1
    ldr x9, =cw_link_n
    str x21, [x9]
    mov x0, #1
    b cwl_out
cwl_fail:
    mov x0, #0
cwl_out:
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=C index id, x1=output halfword M ids -> w0=unique count.
.global cw_methods_for_c
cw_methods_for_c:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    mov x19, x0                 // C midx raw id
    mov x25, x1                 // out
    mov x23, #0                 // out count
    mov w0, w19
    bl midx_get_ntarget
    mov w21, w0
    mov x22, #0                 // target i
cwm_i:
    cmp x22, x21
    b.hs cwm_done
    mov w0, w19
    mov w1, w22
    bl midx_get_target
    mov w24, w0                 // target frame raw
    ldr x9, =cw_link_n
    ldr x10, [x9]
    mov x11, #0
cwm_find:
    cmp x11, x10
    b.hs cwm_i_next
    ldr x9, =cw_link_frame
    ldr w12, [x9, x11, lsl #2]
    cmp w12, w24
    b.ne cwm_find_next
    ldr x9, =cw_link_m
    ldr w13, [x9, x11, lsl #2]
    // unique?
    mov x14, #0
cwm_uniq:
    cmp x14, x23
    b.hs cwm_append
    ldr x9, =cw_methods_buf
    ldr w15, [x9, x14, lsl #2]
    cmp w15, w13
    b.eq cwm_find_next
    add x14, x14, #1
    b cwm_uniq
cwm_append:
    cmp x23, #32
    b.hs cwm_find_next
    ldr x9, =cw_methods_buf
    str w13, [x9, x23, lsl #2]
    add x23, x23, #1
cwm_find_next:
    add x11, x11, #1
    b cwm_find
cwm_i_next:
    add x22, x22, #1
    b cwm_i
cwm_done:
    // output buffer optional; caller can inspect cw_methods_buf
    cmp x25, #0
    b.eq cwm_ret
    // caller-supplied x1 is only used as a flag here; BSS buffer is canonical
cwm_ret:
    mov w0, w23
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Boot demo: create two M method raw records, link them to structure C/D
// frames, form C/W, and count the C group's methods.
.global cw_demo
cw_demo:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    bl cw_form
    ldr x0, =cw_m1_data
    mov x1, #2
    mov w2, #ZONE_M
    mov w3, #120
    bl ard2_add
    mov x19, x0
    ldr x0, =cw_m2_data
    mov x1, #2
    mov w2, #ZONE_M
    mov w3, #121
    bl ard2_add
    mov x20, x0
    ldr x9, =struct_c_frame
    ldr w0, [x9]
    mov w1, w19
    bl cw_link_m_obj
    ldr x9, =struct_d_frame
    ldr w0, [x9]
    mov w1, w20
    bl cw_link_m_obj
    ldr x9, =cw_last_c
    ldr w0, [x9]
    mov x1, #0
    bl cw_methods_for_c
    mov x21, x0
    ldr x9, =cw_last_w
    ldr w0, [x9]
    bl midx_label
    mov x22, x0
    ldr x0, =msg_cw
    bl puts
    ldr x9, =cw_c_n
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_cw_w
    bl puts
    ldr x9, =cw_w_n
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_cw_m
    bl puts
    mov w0, w21
    bl putu
    ldr x0, =msg_cw_wlabel
    bl puts
    mov w0, w22
    bl putu
    ldr x0, =newline_cw
    bl puts
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

.section .rodata
msg_cw:   .asciz "V2 CW groups="
msg_cw_w: .asciz " wholes="
msg_cw_m: .asciz " methods="
msg_cw_wlabel: .asciz " wlabel="
newline_cw: .asciz "\n"
