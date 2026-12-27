// Task law (2026-12-18): completion +1, incomplete 0.
//
// This is the only task layer implemented in 0.2.3. The health law is
// documented but deliberately not coded yet (no body / physiological sensors).
//
// Rules:
//   - task reward is a constant, not a writable variable
//   - completion needs matching evidence (byte-exact, same as V4)
//   - one reward per task; repeated correct evidence pays nothing
//   - wrong/incomplete evidence pays nothing and does not lower the total
//   - task reward is added to the same additive RewTotal as the original law (+2/-1)
//   - a successful completion also writes an R record (kind=3, ref=task id, value=1)
//
// Weighted sum; weights are protected (no setter in this kernel).

.equ TASK_MAX,       8
.equ TASK_REWARD,    1
.equ TASK_REC_KIND,  3

.section .bss
.align 3
task_n:        .skip 8
task_done_n:   .skip 8
task_rew_n:    .skip 8
task_id:       .skip TASK_MAX
task_status:   .skip TASK_MAX
task_exp:      .skip TASK_MAX * 8
task_exp_len:  .skip TASK_MAX * 8

.section .rodata
task_ok:          .asciz "TASK-OK"
task_wrong:       .asciz "WRONG-!"
task_incomplete:  .asciz "SECOND"
msg_task:         .asciz "V2 TASK opened="
msg_task_done:    .asciz " done="
msg_task_rew:     .asciz " task_rew="
msg_task_wrong:   .asciz " wrong="
msg_task_dup:     .asciz " dup="
msg_task_incomp:  .asciz " incomplete="
msg_task_nl:      .asciz "\n"

.section .text
// w0=id, x1=expected ptr, x2=len -> x0=1 opened / 0 rejected
.global task_open
task_open:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov w19, w0                 // id
    mov x20, x1                 // expected ptr
    mov x21, x2                 // len
    cbz w19, 8f
    ldr x9, =task_n
    ldr x10, [x9]               // n
    mov x11, #0                 // i
1:  cmp x11, x10
    b.hs 2f
    ldr x12, =task_id
    ldrb w13, [x12, x11]
    cmp w13, w19
    b.eq 8f                     // duplicate id
    add x11, x11, #1
    b 1b
2:  cmp x10, #TASK_MAX
    b.hs 8f
    ldr x12, =task_id
    strb w19, [x12, x10]
    ldr x12, =task_status
    strb wzr, [x12, x10]
    ldr x12, =task_exp
    str x20, [x12, x10, lsl #3]
    ldr x12, =task_exp_len
    str x21, [x12, x10, lsl #3]
    add x10, x10, #1
    ldr x9, =task_n
    str x10, [x9]
    mov x0, #1
    b 9f
8:  mov x0, #0
9:  ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=id, x1=evidence ptr, x2=len -> x0=1 newly completed / 0 otherwise
.global task_submit
task_submit:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov w19, w0                 // id
    mov x20, x1                 // evidence
    mov x21, x2                 // len
    cbz w19, 8f
    ldr x9, =task_n
    ldr x22, [x9]               // n
    mov x23, #0                 // i
1:  cmp x23, x22
    b.hs 8f
    ldr x9, =task_id
    ldrb w10, [x9, x23]
    cmp w10, w19
    b.ne 3f
    ldr x9, =task_status
    ldrb w10, [x9, x23]
    cbnz w10, 8f                // already completed (one-shot)
    ldr x9, =task_exp_len
    ldr x10, [x9, x23, lsl #3]
    cmp x10, x21
    b.ne 8f                     // evidence length mismatch; 0, not -1
    ldr x9, =task_exp
    ldr x0, [x9, x23, lsl #3]
    mov x1, x20
    mov x2, x21
    bl mem_eq
    cbz x0, 8f                  // wrong evidence; 0, not -1
    // verified: mark completed and pay once
    ldr x9, =task_status
    mov w10, #1
    strb w10, [x9, x23]
    ldr x9, =task_done_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
    ldr x9, =task_rew_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
    ldr x9, =rew_total
    ldr x10, [x9]
    add x10, x10, #TASK_REWARD
    str x10, [x9]
    // R record: kind=3, ref=id, value=1, t=0
    mov w0, #TASK_REC_KIND
    mov w1, w19
    mov w2, #1
    mov w3, #0
    bl r_rec
    mov x0, #1
    b 9f
3:  add x23, x23, #1
    b 1b
8:  mov x0, #0
9:  ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Demo/test for both normal and abnormal task outcomes.
.global task_demo
task_demo:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    str x23, [sp, #-16]!         // task_demo uses w23

    // open task 1: expected "TASK-OK" (7 bytes), and task 2: "SECOND" (6)
    mov w0, #1
    ldr x1, =task_ok
    mov x2, #7
    bl task_open
    mov w19, w0                 // task 1 opened
    mov w0, #2
    ldr x1, =task_incomplete
    mov x2, #6
    bl task_open
    mov w20, w0                 // task 2 opened

    // wrong evidence for task 1: no reward
    mov w0, #1
    ldr x1, =task_wrong
    mov x2, #7
    bl task_submit
    mov w21, w0                 // must be 0

    // correct evidence: +1
    mov w0, #1
    ldr x1, =task_ok
    mov x2, #7
    bl task_submit
    mov w22, w0                 // must be 1

    // repeat correct evidence: no second +1
    mov w0, #1
    ldr x1, =task_ok
    mov x2, #7
    bl task_submit
    mov w23, w0                 // must be 0

    // task 2 remains incomplete: no reward, no penalty
    // (task_submit is never called for it)

    ldr x0, =msg_task
    bl puts
    add w0, w19, w20
    bl putu
    ldr x0, =msg_task_done
    bl puts
    ldr x9, =task_done_n
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_task_rew
    bl puts
    ldr x9, =task_rew_n
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_task_wrong
    bl puts
    mov w0, w21
    bl putu
    ldr x0, =msg_task_dup
    bl puts
    mov w0, w23
    bl putu
    ldr x0, =msg_task_incomp
    bl puts
    // task 2 is incomplete iff it was opened and is not done; count 1
    mov w0, w20
    bl putu
    ldr x0, =msg_task_nl
    bl puts

    ldr x23, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

