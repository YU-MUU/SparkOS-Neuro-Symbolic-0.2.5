// R kind used for an object-level P4 conflict (same trajectory, different kind).
.equ R_KIND_P4_OBJECT, 12
// SparkOS object-level same kind / same individual / P4 conflict demo.
// Unit arrays are the structure layer's 16x12 direction bytes; the trajectory
// is the whole bind center.  Audio/touch are explicit input flags for the
// multichannel decision (no real microphone/touch driver yet).
.section .bss
.align 3
.global obj_a_units
obj_a_units: .skip 192
.global obj_b_units
obj_b_units: .skip 192
.global obj_c_units
obj_c_units: .skip 192
.global obj_d_units
obj_d_units: .skip 192
.global obj_c_center
obj_c_center: .skip 8
.global obj_d_center
obj_d_center: .skip 8

.section .text
// x0=destination (192 bytes); copies the last structure unit buffer.
.global obj_save_units
obj_save_units:
    ldr x9, =struct_buf
    mov x10, #0
1:  ldrb w11, [x9, x10]
    strb w11, [x0, x10]
    add x10, x10, #1
    cmp x10, #192
    b.lo 1b
    ret

// Compare object A/B and C/D, then use C/D center equality as the trajectory
// relation.  C/D differ in structure (kind=0) but share the trajectory
// (ind=1), which identity_decide reports as P4 conflict (3).
.global obj_ident_demo
obj_ident_demo:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    ldr x0, =obj_a_units
    ldr x1, =obj_b_units
    mov w2, #192
    bl same_kind
    mov w19, w0                 // A/B structure kind
    ldr x0, =obj_c_units
    ldr x1, =obj_d_units
    mov w2, #192
    bl same_kind
    mov w20, w0                 // C/D structure kind
    ldr x0, =obj_c_center
    ldr x1, =obj_d_center
    mov w2, #8
    bl same_individual
    mov w21, w0                 // C/D center trajectory
    mov w0, w20
    mov w1, w21
    mov w2, #0                  // no audio evidence yet
    mov w3, #0                  // no touch evidence yet
    bl identity_decide
    mov w22, w0                 // 3 = P4 conflict
    // Record the object-level conflict as R kind=12.
    mov w0, #R_KIND_P4_OBJECT
    mov w1, #0
    mov w2, w22
    mov w3, #114
    bl r_rec
    cbz x0, 1f
    bl r_label
    mov w25, w0
1:
    // R kind=17 with ref=structure C whole-frame raw: the R label nests the
    // referenced raw label (one level).
    mov w0, #17
    mov w1, #0
    ldr x9, =struct_c_frame
    ldr w1, [x9]
    mov w2, #1
    mov w3, #115
    bl r_rec
    cbz x0, 2f
    bl r_label
    mov w26, w0
2:
    mov w0, w20
    mov w1, w21
    mov w2, #1                  // audio channel says same
    mov w3, #0
    bl identity_decide
    mov w23, w0                 // multichannel resolution flag
    ldr x0, =msg_obj
    bl puts
    mov w0, w19
    bl putu
    ldr x0, =msg_obj_kindcd
    bl puts
    mov w0, w20
    bl putu
    ldr x0, =msg_obj_ind
    bl puts
    mov w0, w21
    bl putu
    ldr x0, =msg_obj_conf
    bl puts
    mov w0, w22
    bl putu
    ldr x0, =msg_obj_multi
    bl puts
    mov w0, w23
    bl putu
    ldr x0, =msg_obj_rlabel
    bl puts
    mov w0, w25
    bl putu
    ldr x0, =msg_obj_nested
    bl puts
    mov w0, w26
    bl putu
    ldr x0, =newline_obj
    bl puts
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

.section .rodata
msg_obj:       .asciz "V2 OBJECT kindAB="
msg_obj_kindcd: .asciz " kindCD="
msg_obj_ind:   .asciz " indCD="
msg_obj_conf:  .asciz " conflict="
msg_obj_multi: .asciz " multi="
msg_obj_rlabel: .asciz " rlabel="
msg_obj_nested: .asciz " nested="
newline_obj:   .asciz "\n"
