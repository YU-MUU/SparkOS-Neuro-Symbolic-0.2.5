// mzone.S — M-zone method mappings, action effects, and reward ranking.
//
// This is the original M-zone intent in executable form:
//   - an M behavior is linked to the object/frame that it acted on;
//   - successful actions are mapped into C groups so later problems can
//     propose those methods;
//   - each action writes an R "intervene" event (changed ROI units) and an
//     A/N effect event, and updates the method's net reward;
//   - method candidates are sorted by net reward before execution;
//   - methods start as Org and become Avc after a successful action;
//   - mappings/scores are persisted as M-zone records and reloaded at boot.

.equ ZONE_M,        2
.equ MZ_MAX,        64
.equ MZ_CAND_MAX,   4
.equ MB_BEH_LEN,    56
.equ MB_BEH_MAGIC,  0x31484542        // "BEH1"
.equ MMAP_MAGIC,    0x50414D4D        // "MMAP"
.equ MSCR_MAGIC,    0x5243534D        // "MSCR"
.equ R_KIND_INTERVENE, 12
.equ R_KIND_AN_EFFECT, 13

.section .bss
.align 3
mz_n:           .skip 4
mz_ids:         .skip MZ_MAX*4
mz_score:       .skip MZ_MAX*4
mz_succ:        .skip MZ_MAX*4
mz_fail:        .skip MZ_MAX*4
mz_class:       .skip MZ_MAX*4
mz_before:      .skip 192
.global mz_rew_before
mz_rew_before:  .skip 4
mz_gap_before:  .skip 4
.global mz_cand_ids
mz_cand_ids:    .skip MZ_CAND_MAX*4
mz_cand_n:      .skip 4
mz_beh_buf:     .skip 64
mz_buf:         .skip 64

.section .text
// w0=behavior id -> w0=score index or -1.
mz_score_find:
    ldr x9, =mz_n
    ldr w10, [x9]
    mov w11, #0
1:  cmp w11, w10
    b.hs 8f
    ldr x9, =mz_ids
    ldr w12, [x9, x11, lsl #2]
    cmp w12, w0
    b.eq 9f
    add w11, w11, #1
    b 1b
8:  mov w0, #-1
    ret
9:  mov w0, w11
    ret

// w0=behavior id -> w0=index; allocate if absent.
mz_score_add:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    bl mz_score_find
    cmp w0, #-1
    b.ne mza_out
    ldr x9, =mz_n
    ldr w10, [x9]
    cmp w10, #MZ_MAX
    b.hs mza_full
    mov w0, w10
    ldr x9, =mz_ids
    str w19, [x9, x10, lsl #2]
    ldr x9, =mz_score
    str wzr, [x9, x10, lsl #2]
    ldr x9, =mz_succ
    str wzr, [x9, x10, lsl #2]
    ldr x9, =mz_fail
    str wzr, [x9, x10, lsl #2]
    ldr x9, =mz_class
    str wzr, [x9, x10, lsl #2]
    add w10, w10, #1
    ldr x9, =mz_n
    str w10, [x9]
    b mza_out
mza_full:
    mov w0, #-1
mza_out:
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=behavior id -> w0=score, 0 if absent.
.global mz_score_get
mz_score_get:
    stp x29, x30, [sp, #-16]!
    bl mz_score_find
    cmp w0, #-1
    b.eq mzg_none
    ldr x9, =mz_score
    ldr w0, [x9, x0, lsl #2]
    ldp x29, x30, [sp], #16
    ret
mzg_none:
    mov w0, #0
    ldp x29, x30, [sp], #16
    ret

// w0=behavior id -> w0=succ+fail trial count, 0 if absent.
.global mz_trials_get
mz_trials_get:
    stp x29, x30, [sp, #-16]!
    bl mz_score_find
    cmp w0, #-1
    b.eq mzt_none
    mov w10, w0
    ldr x9, =mz_succ
    ldr w0, [x9, x10, lsl #2]
    ldr x9, =mz_fail
    ldr w11, [x9, x10, lsl #2]
    add w0, w0, w11
    ldp x29, x30, [sp], #16
    ret
mzt_none:
    mov w0, #0
    ldp x29, x30, [sp], #16
    ret

// Store one score record (MSCR).
mz_score_persist:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0                 // score index
    ldr x9, =mz_buf
    ldr w10, =MSCR_MAGIC
    str w10, [x9]
    ldr x9, =mz_ids
    ldr w10, [x9, x19, lsl #2]
    ldr x9, =mz_buf
    str w10, [x9, #4]
    ldr x9, =mz_score
    ldr w10, [x9, x19, lsl #2]
    ldr x9, =mz_buf
    str w10, [x9, #8]
    ldr x9, =mz_succ
    ldr w10, [x9, x19, lsl #2]
    ldr x9, =mz_buf
    str w10, [x9, #12]
    ldr x9, =mz_fail
    ldr w10, [x9, x19, lsl #2]
    ldr x9, =mz_buf
    str w10, [x9, #16]
    ldr x9, =mz_class
    ldr w10, [x9, x19, lsl #2]
    ldr x9, =mz_buf
    str w10, [x9, #20]
    ldr x9, =mz_buf
    mov x0, x9
    mov x1, #24
    mov w2, #ZONE_M
    mov w3, #0
    bl ard2_add
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=behavior id, w1=reward delta, w2=success (0/1).
.global mz_score_update
mz_score_update:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    mov w21, w2
    bl mz_score_add
    cmp w0, #-1
    b.eq mzu_out
    mov w22, w0
    ldr x9, =mz_score
    ldr w10, [x9, x22, lsl #2]
    add w10, w10, w20
    cbnz w21, mzu_ok
    sub w10, w10, #1            // failed use is a negative expected value
    ldr x9, =mz_fail
    ldr w11, [x9, x22, lsl #2]
    add w11, w11, #1
    str w11, [x9, x22, lsl #2]
    b mzu_store
mzu_ok:
    ldr x9, =mz_succ
    ldr w11, [x9, x22, lsl #2]
    add w11, w11, #1
    str w11, [x9, x22, lsl #2]
    ldr x9, =mz_class
    mov w11, #1                 // Avc
    str w11, [x9, x22, lsl #2]
mzu_store:
    ldr x9, =mz_score
    str w10, [x9, x22, lsl #2]
    mov w0, w22
    bl mz_score_persist
mzu_out:
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Pure R-reward update: w0=behavior id, w1=actual reward delta.
// Unlike mz_score_update, no synthetic -1 is added for a failed use.
.global mz_score_reward
mz_score_reward:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    bl mz_score_add
    cmp w0, #-1
    b.eq mzr_out
    mov w21, w0
    ldr x9, =mz_score
    ldr w10, [x9, x21, lsl #2]
    add w10, w10, w20
    str w10, [x9, x21, lsl #2]
    // Trial counters are diagnostic only; no synthetic reward is applied.
    cbz w20, mzr_save
    ldr x9, =mz_succ
    ldr w10, [x9, x21, lsl #2]
    add w10, w10, #1
    str w10, [x9, x21, lsl #2]
    ldr x9, =mz_class
    mov w10, #1
    str w10, [x9, x21, lsl #2]
mzr_save:
    mov w0, w21
    bl mz_score_persist
mzr_out:
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=behavior id, w1=score, w2=succ, w3=fail, w4=class.
mz_score_set:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    mov w21, w2
    mov w22, w3
    mov w23, w4
    bl mz_score_add
    cmp w0, #-1
    b.eq mzs_out
    mov w0, w0
    ldr x9, =mz_score
    str w20, [x9, x0, lsl #2]
    ldr x9, =mz_succ
    str w21, [x9, x0, lsl #2]
    ldr x9, =mz_fail
    str w22, [x9, x0, lsl #2]
    ldr x9, =mz_class
    str w23, [x9, x0, lsl #2]
mzs_out:
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Link a frame/object to a behavior and persist the mapping.
// w0=frame raw id, w1=behavior id -> x0=1/0.
.global mz_link
mz_link:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    cbz w19, mzl_fail
    mov w0, w19
    mov w1, w20
    bl cw_link_m_obj
    cbz w0, mzl_fail
    // MMAP: frame, behavior, trigger kind, score, class.
    ldr x9, =mz_buf
    ldr w10, =MMAP_MAGIC
    str w10, [x9]
    str w19, [x9, #4]
    str w20, [x9, #8]
    ldr w10, [x9, #12]
    // trigger kind is written by the caller through mz_last_trigger
    ldr x9, =mz_buf
    ldr x10, =mz_last_trigger
    ldr w10, [x10]
    str w10, [x9, #12]
    mov w0, w20
    bl mz_score_get
    ldr x9, =mz_buf
    str w0, [x9, #16]
    mov w0, w20
    bl mz_score_find
    cmp w0, #-1
    b.eq mzl_class0
    mov w10, w0
    ldr x9, =mz_class
    ldr w11, [x9, x10, lsl #2]
    b mzl_class_store
mzl_class0:
    mov w11, #0
mzl_class_store:
    ldr x9, =mz_buf
    str w11, [x9, #20]
    ldr x9, =mz_buf
    mov x0, x9
    mov x1, #24
    mov w2, #ZONE_M
    mov w3, #0
    bl ard2_add
    mov x0, #1
    b mzl_out
mzl_fail:
    mov x0, #0
mzl_out:
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Store the trigger kind used by the next mapping.
.global mz_set_trigger
mz_set_trigger:
    ldr x9, =mz_last_trigger
    str w0, [x9]
    ret

// Capture the pre-action ROI snapshot and reward before an M action.
.global mz_before_action
mz_before_action:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    ldr x0, =roi_units
    ldr x1, =mz_before
    mov x2, #0
1:  ldr x3, [x0, x2]
    str x3, [x1, x2]
    add x2, x2, #8
    cmp x2, #192
    b.lo 1b
    ldr x9, =rew_total
    ldr w10, [x9]
    ldr x9, =mz_rew_before
    str w10, [x9]
    ldr x9, =roi_gap
    ldr w10, [x9]
    ldr x9, =mz_gap_before
    str w10, [x9]
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Record the post-action F/ROI change + A/N effect, update reward, and
// persist a successful mapping.  w0=behavior id, w1=success.
.global mz_after_action
mz_after_action:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    ldr x9, =mz_before
    ldr x10, =roi_units
    mov x11, #0
    mov w21, #0
2:  ldrb w12, [x9, x11]
    ldrb w13, [x10, x11]
    cmp w12, w13
    b.eq 3f
    add w21, w21, #1
3:  add x11, x11, #1
    cmp x11, #192
    b.lo 2b
    mov w0, #R_KIND_INTERVENE
    mov w1, w19
    mov w2, w21
    mov w3, #0
    bl r_rec
    // A/N effect: current ROI gap count.
    mov w0, #R_KIND_AN_EFFECT
    mov w1, w19
    ldr x9, =roi_gap
    ldr w2, [x9]
    mov w3, #0
    bl r_rec
    // Reward delta from the action, including prob_close/gap_close.
    ldr x9, =rew_total
    ldr w10, [x9]
    ldr x9, =mz_rew_before
    ldr w11, [x9]
    sub w21, w10, w11
    mov w0, w19
    mov w1, w21
    mov w2, w20
    bl mz_score_update
    cbz w20, mza_done
    ldr x9, =livev4_frame_id
    ldr w0, [x9]
    mov w1, w19
    bl mz_link
mza_done:
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Add one behavior to the candidate list if it has the requested trigger.
// w0=behavior id, w1=trigger kind.
mz_add_candidate:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    ldr x9, =mz_cand_n
    ldr w10, [x9]
    cmp w10, #MZ_CAND_MAX
    b.hs mzc_out
    mov w0, w19
    bl ard_get_len
    cmp w0, #MB_BEH_LEN
    b.lo mzc_out
    mov w0, w19
    ldr x1, =mz_beh_buf
    bl ard_copy_payload
    cbz x0, mzc_out
    ldr x9, =mz_beh_buf
    ldr w10, [x9]
    ldr w11, =MB_BEH_MAGIC
    cmp w10, w11
    b.ne mzc_out
    ldr w10, [x9, #12]
    cmp w10, w20
    b.ne mzc_out
    ldr x9, =mz_cand_n
    ldr w10, [x9]
    mov x11, #0
mzc_dup:
    cmp w11, w10
    b.hs mzc_append
    ldr x9, =mz_cand_ids
    ldr w12, [x9, x11, lsl #2]
    cmp w12, w19
    b.eq mzc_out
    add x11, x11, #1
    b mzc_dup
mzc_append:
    ldr x9, =mz_cand_ids
    str w19, [x9, x10, lsl #2]
    add w10, w10, #1
    ldr x9, =mz_cand_n
    str w10, [x9]
mzc_out:
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Build and score-sort the method candidate list for a frame/trigger.
// w0=trigger kind, w1=frame raw id -> w0=count.
.global mz_candidates
mz_candidates:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    mov w19, w0                 // trigger
    mov w20, w1                 // frame
    ldr x9, =mz_cand_n
    str wzr, [x9]
    cbz w20, mzq_sort
    // C groups containing the frame.
    ldr x9, =midx_n
    ldr w21, [x9]
    mov w22, #1                 // midx id (one-based)
mzq_c_loop:
    cmp w22, w21
    b.hs mzq_links
    mov w0, w22
    bl midx_get_kind
    cmp w0, #2                  // MIDX_KIND_C
    b.ne mzq_c_next
    mov w0, w22
    bl midx_get_ntarget
    mov w23, w0
    mov w24, #0
mzq_t_loop:
    cmp w24, w23
    b.hs mzq_c_next
    mov w0, w22
    mov w1, w24
    bl midx_get_target
    cmp w0, w20
    b.ne mzq_t_next
    mov w0, w22
    x1zr:
    mov x1, #0
    bl cw_methods_for_c
    mov w25, w0
    mov w26, #0
mzq_m_loop:
    cmp w26, w25
    b.hs mzq_c_next
    ldr x9, =cw_methods_buf
    ldr w0, [x9, x26, lsl #2]
    mov w1, w19
    bl mz_add_candidate
    add w26, w26, #1
    b mzq_m_loop
mzq_t_next:
    add w24, w24, #1
    b mzq_t_loop
mzq_c_next:
    add w22, w22, #1
    b mzq_c_loop
mzq_links:
    // Direct frame links are a fallback when no C group is formed yet.
    ldr x9, =cw_link_n
    ldr w21, [x9]
    mov x22, #0
mzq_l_loop:
    cmp w22, w21
    b.hs mzq_sort
    ldr x9, =cw_link_frame
    ldr w10, [x9, x22, lsl #2]
    cmp w10, w20
    b.ne mzq_l_next
    ldr x9, =cw_link_m
    ldr w0, [x9, x22, lsl #2]
    mov w1, w19
    bl mz_add_candidate
mzq_l_next:
    add x22, x22, #1
    b mzq_l_loop
mzq_sort:
    // Selection sort by net score, descending.
    ldr x9, =mz_cand_n
    ldr w21, [x9]
    mov w22, #0
mzq_si:
    cmp w22, w21
    b.hs mzq_done
    mov w23, w22
    mov w24, w22
mzq_sj:
    cmp w24, w21
    b.hs mzq_swap
    ldr x9, =mz_cand_ids
    ldr w0, [x9, x24, lsl #2]
    bl mz_score_get
    mov w25, w0
    ldr x9, =mz_cand_ids
    ldr w0, [x9, x23, lsl #2]
    bl mz_score_get
    cmp w25, w0
    b.le mzq_sn
    mov w23, w24
mzq_sn:
    add w24, w24, #1
    b mzq_sj
mzq_swap:
    cmp w23, w22
    b.eq mzq_si_next
    ldr x9, =mz_cand_ids
    ldr w10, [x9, x22, lsl #2]
    ldr w11, [x9, x23, lsl #2]
    str w11, [x9, x22, lsl #2]
    str w10, [x9, x23, lsl #2]
mzq_si_next:
    add w22, w22, #1
    b mzq_si
mzq_done:
    ldr x9, =mz_cand_n
    ldr w0, [x9]
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Rebuild mapping/score RAM from persisted M-zone records.
.global mz_init
mz_init:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    ldr x9, =ard2_n
    ldr w19, [x9]
    mov w20, #1
mzi_loop:
    cmp w20, w19
    b.hs mzi_done
    mov w0, w20
    bl ard_get_zone
    cmp w0, #ZONE_M
    b.ne mzi_next
    mov w0, w20
    bl ard_get_len
    cmp w0, #24
    b.lo mzi_next
    mov w0, w20
    ldr x1, =mz_buf
    bl ard_copy_payload
    cbz x0, mzi_next
    ldr x9, =mz_buf
    ldr w10, [x9]
    ldr w11, =MMAP_MAGIC
    cmp w10, w11
    b.eq mzi_mmap
    ldr w11, =MSCR_MAGIC
    cmp w10, w11
    b.eq mzi_score
    b mzi_next
mzi_mmap:
    ldr w0, [x9, #4]            // frame
    ldr w1, [x9, #8]            // behavior
    bl cw_link_m_obj
    b mzi_next
mzi_score:
    ldr w0, [x9, #4]
    ldr w1, [x9, #8]
    ldr w2, [x9, #12]
    ldr w3, [x9, #16]
    ldr w4, [x9, #20]
    bl mz_score_set
mzi_next:
    add w20, w20, #1
    b mzi_loop
mzi_done:
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

.section .bss
.align 3
mz_last_trigger: .skip 4
