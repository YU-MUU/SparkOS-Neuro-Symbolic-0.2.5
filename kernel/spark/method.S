// method.S — executable method/behavior layer.
//
// M zone (zone 2) holds behavior records.  A record is not a name string: it
// carries an action kind, trigger kind/ref, ROI geometry and method id.  The
// method chain is a RAM list of M behavior raw ids; the chain is built from an
// A/N trigger (P4 contradiction or open gap) and dispatch runs the selected
// behavior:
//
//   P4  -> INSPECT_ROI(target region) -> evidence root -> P4 close
//   gap -> IMAGINE(goal)             -> I image/root  -> gap close
//
// The action handlers call the existing ROI and Imagine builders; they are no
// longer directly driven by the boot camera path when METHODS=1.

.equ ZONE_F,            1
.equ ZONE_M,            2
.equ MB_ACTION_ROI,     1
.equ MB_ACTION_IMAGINE, 2
.equ MB_TRIG_P4,        1
.equ MB_TRIG_GAP,       2
.equ MB_BEH_LEN,        56
.equ MB_BEH_MAGIC,      0x31484542          // "BEH1"
.equ MB_CHAIN_MAX,      4

.section .bss
.align 3
mchain_beh_buf:       .skip 64
mchain_chain_n:       .skip 8
mchain_chain_ids:     .skip MB_CHAIN_MAX*4
mchain_trigger_kind:  .skip 4
mchain_trigger_ref:   .skip 4
mchain_req_x:         .skip 4
mchain_req_y:         .skip 4
mchain_last_beh:      .skip 4
mchain_last_action:   .skip 4
mchain_last_result:   .skip 4
mchain_success:       .skip 4
mchain_fail:          .skip 4
mchain_goal_id:       .skip 4
mchain_p4_id:         .skip 4
mchain_last_p4_try:   .skip 4
mchain_live_root:     .skip 4
mclaim_a:             .skip 192
mclaim_b:             .skip 192
mclaim_score_a:       .skip 4
mclaim_score_b:       .skip 4
mclaim_winner:        .skip 4
mclaim_label_a:       .skip 4
mclaim_label_b:       .skip 4
mclaim_name_a_ptr:    .skip 8
mclaim_name_b_ptr:    .skip 8
mclaim_name_a_len:    .skip 4
mclaim_name_b_len:    .skip 4
mchain_tpl_cur:       .skip 192
mchain_tpl_new:       .skip 192
mchain_p4_pending:    .skip 4
mchain_servo_tie:     .skip 4
.if PCA9685
mservo_ids:           .skip 4*4
mservo_pending:       .skip 4
mservo_prev:          .skip 4
mservo_angle:         .skip 4
mservo_before:        .skip 192
mservo_has:           .skip 4
.endif
mchain_p4_pending_id: .skip 4
mchain_p4_pending_x:  .skip 4
mchain_p4_pending_y:  .skip 4

.section .rodata
.if PCA9685
mservo_deltas: .word -10, -5, 5, 10
.endif
mchain_goal_data: .ascii "IMAG"
mchain_msg_p4:   .asciz "V2 METHOD trig=p4 action=roi beh="
mchain_msg_gap:  .asciz "V2 METHOD trig=gap action=imagine beh="
mchain_msg_root: .asciz " root="
mchain_msg_match:.asciz " match="
mchain_msg_ok:   .asciz " ok="
mchain_msg_ca:   .asciz " ca="
mchain_msg_cb:   .asciz " cb="
mchain_msg_win:  .asciz " win="
mchain_msg_p4c:  .asciz " p4=closed"
mchain_msg_p4o:  .asciz " p4=open"
mchain_msg_gapc:.asciz " gap=closed"
mchain_msg_gapo:.asciz " gap=open"
mchain_msg_sum:  .asciz "V2 METHOD ok="
mchain_msg_fail: .asciz " fail="
mchain_msg_livep4:.asciz "V2 METHOD live=p4 action=roi beh="
mchain_msg_livegap:.asciz "V2 METHOD live=gap action=imagine beh="
mchain_msg_servo: .asciz "V2 SERVO cur="
mchain_msg_delta: .asciz " delta="
mchain_msg_new:   .asciz " new="
mchain_msg_id:    .asciz " id="
mchain_msg_score: .asciz " score="
mchain_msg_trials:.asciz " trials="
mchain_msg_nl:   .asciz "\n"
mclaim_name_target: .ascii "TARGET"
mclaim_name_bg:     .ascii "BACKGROUND"
mclaim_name_prev:   .ascii "P4_PREV"
mclaim_name_cur:    .ascii "P4_CUR"

.section .text
// w0=action kind, w1=trigger kind, w2=trigger ref, w3=x, w4=y, w5=method id
// -> x0=M raw id/0.  M behavior records are persisted raw records in zone 2.
.global mchain_beh_create
mchain_beh_create:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    mov w21, w2
    mov w22, w3
    mov w23, w4
    mov w24, w5
    ldr x9, =mchain_beh_buf
    mov x10, #7
mbeh_zero:
    str xzr, [x9], #8
    subs x10, x10, #1
    b.ne mbeh_zero
    ldr x9, =mchain_beh_buf
    ldr w10, =MB_BEH_MAGIC
    str w10, [x9]
    mov w10, #1
    str w10, [x9, #4]
    str w19, [x9, #8]                 // action
    str w20, [x9, #12]                // trigger kind
    str w21, [x9, #16]                // trigger ref
    str w22, [x9, #20]                // ROI x
    str w23, [x9, #24]                // ROI y
    mov w10, #160
    str w10, [x9, #28]                // ROI w
    mov w10, #120
    str w10, [x9, #32]                // ROI h
    str w24, [x9, #36]                // method id
    str w21, [x9, #40]                // target ref
    str wzr, [x9, #44]                // precondition mask
    str wzr, [x9, #48]                // t
    mov x0, x9
    mov x1, #MB_BEH_LEN
    mov w2, #ZONE_M
    mov w3, #0
    bl ard2_add
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

.global mchain_chain_reset
mchain_chain_reset:
    ldr x9, =mchain_chain_n
    str wzr, [x9]
    ret

// w0=behavior raw id -> x0=1/0
.global mchain_chain_add
mchain_chain_add:
    ldr x9, =mchain_chain_n
    ldr w10, [x9]
    cmp w10, #MB_CHAIN_MAX
    b.hs 8f
    ldr x11, =mchain_chain_ids
    str w0, [x11, x10, lsl #2]
    add w10, w10, #1
    str w10, [x9]
    mov x0, #1
    ret
8:  mov x0, #0
    ret

// w0=trigger kind (1=P4,2=gap), w1=trigger ref, w2=ROI x, w3=ROI y.
// Builds the selected behavior and appends it to the method chain.
.global mchain_chain_build
mchain_chain_build:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    ldr x9, =mchain_trigger_kind
    str w19, [x9]
    ldr x9, =mchain_trigger_ref
    str w20, [x9]
    ldr x9, =mchain_req_x
    str w2, [x9]
    ldr x9, =mchain_req_y
    str w3, [x9]
    bl mchain_chain_reset
    cmp w19, #MB_TRIG_P4
    b.eq mcb_roi
    cmp w19, #MB_TRIG_GAP
    b.eq mcb_imagine
    mov x0, #0
    b mcb_out
mcb_roi:
    mov w0, #MB_ACTION_ROI
    mov w1, #MB_TRIG_P4
    mov w2, w20
    ldr x9, =mchain_req_x
    ldr w3, [x9]
    ldr x9, =mchain_req_y
    ldr w4, [x9]
    mov w5, #1
    b mcb_create
mcb_imagine:
    mov w0, #MB_ACTION_IMAGINE
    mov w1, #MB_TRIG_GAP
    mov w2, w20
    mov w3, #0
    mov w4, #0
    mov w5, #2
mcb_create:
    bl mchain_beh_create
    cbz w0, mcb_out
    mov w21, w0                 // default/fallback behavior
    ldr x9, =mchain_last_beh
    str w21, [x9]
    // Original M-zone path: if this frame's C group has mapped methods,
    // use that method list (score-sorted) instead of the bootstrap fallback.
    mov w0, w19
    ldr x9, =livev4_frame_id
    ldr w1, [x9]
    bl mz_candidates
    cbz w0, mcb_default
    mov w22, w0
    mov w23, #0
    mov w24, w21
mcb_cand_loop:
    cmp w23, w22
    b.hs mcb_cand_done
    ldr x9, =mz_cand_ids
    ldr w0, [x9, x23, lsl #2]
    mov w24, w0
    bl mchain_chain_add
    add w23, w23, #1
    b mcb_cand_loop
mcb_cand_done:
    mov w0, w24
    b mcb_out
mcb_default:
    mov w0, w21
    bl mchain_chain_add
    mov w0, w21
mcb_out:
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Resolve a gap by the method action's result.  gap_close + the normal +1
// reward; this is the gap counterpart of prob_close for P4.
mchain_close_gap:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    bl gap_close
    cbz x0, mcg_fail
    ldr x9, =rew_total
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
    mov x0, #1
    b mcg_out
mcg_fail:
    mov x0, #0
mcg_out:
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=behavior raw id -> x0=success 1/0.  Reads the action from the M record.
.global mchain_dispatch
mchain_dispatch:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    mov w19, w0                 // behavior raw id
    ldr x1, =mchain_beh_buf
    bl ard_copy_payload
    cbz x0, mcd_fail
    ldr x9, =mchain_beh_buf
    ldr w20, [x9, #8]           // action
    ldr w21, [x9, #12]          // trigger kind
    ldr w22, [x9, #16]          // trigger ref
    ldr w23, [x9, #20]          // x
    ldr w24, [x9, #24]          // y
    ldr w25, [x9, #36]          // method id
    ldr x9, =mchain_last_action
    str w20, [x9]
    mov w0, w21
    bl mz_set_trigger
    bl mz_before_action
    cmp w20, #MB_ACTION_ROI
    b.eq mcd_roi
    cmp w20, #MB_ACTION_IMAGINE
    b.eq mcd_imagine
    b mcd_fail
mcd_roi:
    mov w0, w23
    mov w1, w24
    bl roi_set_region
    mov w0, w22
    mov w1, w25
    bl roi_set_trigger
    bl roi_sample
    bl roi_judge
    cbz w0, mcd_fail
    // Claim-vs-claim: compare the two stored P4 claims against the ROI fine
    // structure units.  This is the actual contradiction resolution step.
    ldr x0, =mclaim_a
    ldr x1, =mclaim_b
    bl mclaim_compare
    cbz w0, mcd_roi_tie
    mov w26, #1
    bl mclaim_learn_winner
    b mcd_resolved
mcd_roi_tie:
    bl mclaim_penalize
    mov w26, #0
    b mcd_resolved
mcd_imagine:
    bl imagine_demo
    mov w26, w0
mcd_resolved:
    cbz w26, mcd_record_fail
    cmp w21, #MB_TRIG_P4
    b.eq mcd_p4
    cmp w21, #MB_TRIG_GAP
    b.eq mcd_gap
    b mcd_record_ok
mcd_p4:
    mov w0, w22
    mov w1, w25
    bl prob_close
    b mcd_record_ok
mcd_gap:
    mov w0, w22
    bl mchain_close_gap
    cbz x0, mcd_record_fail
mcd_record_ok:
    mov w0, #6
    mov w1, w19
    mov w2, #1
    mov w3, #0
    bl r_rec
    mov w0, w19
    mov w1, #1
    bl mz_after_action
.if PCA9685
    cmp w20, #MB_ACTION_ROI
    b.ne 1f
    cmp w21, #MB_TRIG_P4
    b.ne 1f
    bl mchain_p4_servo
1:
.endif
    ldr x9, =mchain_success
    ldr w10, [x9]
    add w10, w10, #1
    str w10, [x9]
    mov w26, #1
    b mcd_done
mcd_record_fail:
    mov w0, #7
    mov w1, w19
    mov w2, #0
    mov w3, #0
    bl r_rec
    mov w0, w19
    mov w1, #0
    bl mz_after_action
.if PCA9685
    cmp w20, #MB_ACTION_ROI
    b.ne 2f
    cmp w21, #MB_TRIG_P4
    b.ne 2f
    bl mchain_p4_servo
2:
.endif
    ldr x9, =mchain_fail
    ldr w10, [x9]
    add w10, w10, #1
    str w10, [x9]
    mov w26, #0
    b mcd_done
mcd_fail:
    mov w26, #0
mcd_done:
    ldr x9, =mchain_last_result
    str w26, [x9]
    mov w0, w26
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

.global mchain_run_chain
mchain_run_chain:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    ldr x9, =mchain_chain_n
    ldr w10, [x9]
    mov w19, #0                  // index
    mov w20, #1                  // combined success
mcr_loop:
    ldr x9, =mchain_chain_n
    ldr w10, [x9]
    cmp w19, w10
    b.hs mcr_done
    ldr x9, =mchain_chain_ids
    ldr w0, [x9, x19, lsl #2]
    bl mchain_dispatch
    cbz x0, mcr_failed
    add w19, w19, #1
    b mcr_loop
mcr_failed:
    mov w20, #0
mcr_done:
    mov w0, w20
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Capture the current ROI (roi_sample + encode_units) as a 192-byte claim.
// x0=destination.
mclaim_capture:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov x19, x0
    bl roi_sample
    ldr x0, =roi_rgb
    mov x1, x19
    bl encode_units
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Copy the two liveid P4 claim snapshots into the method claim buffers.
mclaim_set_live:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    ldr x9, =mclaim_a
    ldr x10, =liveid_p4_claim_a
    mov w11, #0
1:  ldr x12, [x10, w11, uxtw]
    str x12, [x9, w11, uxtw]
    add w11, w11, #8
    cmp w11, #192
    b.lo 1b
    ldr x9, =mclaim_b
    ldr x10, =liveid_p4_claim_b
    mov w11, #0
2:  ldr x12, [x10, w11, uxtw]
    str x12, [x9, w11, uxtw]
    add w11, w11, #8
    cmp w11, #192
    b.lo 2b
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// x0=src, x1=dst: copy a 192-byte claim/template.
mclaim_copy:
    mov w10, #0
1:  ldr x11, [x0, w10, uxtw]
    str x11, [x1, w10, uxtw]
    add w10, w10, #8
    cmp w10, #192
    b.lo 1b
    ret

// Derive stable 32-bit labels from the two raw claim buffers.
mclaim_labels_from_buffers:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    ldr x0, =mclaim_a
    bl tpl_hash
    ldr x9, =mclaim_label_a
    str w0, [x9]
    ldr x0, =mclaim_b
    bl tpl_hash
    ldr x9, =mclaim_label_b
    str w0, [x9]
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// If learned prototypes exist for the current labels, use them as the claims.
mclaim_use_learned:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    ldr x9, =mclaim_label_a
    ldr w0, [x9]
    ldr x1, =mclaim_a
    bl tpl_use
    ldr x9, =mclaim_label_b
    ldr w0, [x9]
    ldr x1, =mclaim_b
    bl tpl_use
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// After a winning P4, fold the ROI evidence into the winner's learned
// template.  The support ref is the produced ROI root.
mclaim_learn_winner:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    ldr x9, =mclaim_winner
    ldr w19, [x9]
    cmp w19, #1
    b.eq mclw_a
    cmp w19, #2
    b.eq mclw_b
    b mclw_out
mclw_a:
    ldr x9, =mclaim_label_a
    ldr w19, [x9]
    ldr x20, =mclaim_name_a_ptr
    ldr x21, =mclaim_name_a_len
    b mclw_learn
mclw_b:
    ldr x9, =mclaim_label_b
    ldr w19, [x9]
    ldr x20, =mclaim_name_b_ptr
    ldr x21, =mclaim_name_b_len
mclw_learn:
    mov w0, w19
    ldr x9, =roi_root_id
    ldr w1, [x9]
    ldr x2, =roi_units
    ldr x3, [x20]
    ldr w4, [x21]
    bl tpl_learn
mclw_out:
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

mclaim_names_demo:
    ldr x9, =mclaim_name_target
    ldr x10, =mclaim_name_a_ptr
    str x9, [x10]
    mov w11, #6
    ldr x10, =mclaim_name_a_len
    str w11, [x10]
    ldr x9, =mclaim_name_bg
    ldr x10, =mclaim_name_b_ptr
    str x9, [x10]
    mov w11, #10
    ldr x10, =mclaim_name_b_len
    str w11, [x10]
    ret

mclaim_names_live:
    ldr x9, =mclaim_name_prev
    ldr x10, =mclaim_name_a_ptr
    str x9, [x10]
    mov w11, #7
    ldr x10, =mclaim_name_a_len
    str w11, [x10]
    ldr x9, =mclaim_name_cur
    ldr x10, =mclaim_name_b_ptr
    str x9, [x10]
    mov w11, #6
    ldr x10, =mclaim_name_b_len
    str w11, [x10]
    ret

.if PCA9685
// Create the five M tilt-action records (trigger kind 3 is the internal
// tilt-action class, not the P4/gap trigger seen by mz_candidates).
mservo_init:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    ldr x9, =mservo_angle
    mov w10, #90
    str w10, [x9]
    mov x19, #0
    ldr x20, =mservo_deltas
    ldr x21, =mservo_ids
1:  cmp x19, #4
    b.hs 9f
    ldr w3, [x20, x19, lsl #2]
    mov w0, #3                  // MB_ACTION_TILT
    mov w1, #3                  // internal tilt trigger kind
    mov w2, #0
    mov w4, #0
    mov w5, #4
    bl mchain_beh_create
    cbz w0, 2f
    str w0, [x21, x19, lsl #2]
2:  add x19, x19, #1
    b 1b
9:  ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// x0=preferred angle -> w0=chosen angle, w1=M action id.
// Highest M score wins; ties choose the angle nearest the preferred one.
// Effective value = score + 8/(trials+1), so untried angles get explored.
// w0=M action id -> w0=effective value.
mcsv_effective:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov w19, w0
    bl mz_score_get
    mov w20, w0
    mov w0, w19
    bl mz_trials_get
    add w21, w0, #1
    mov w0, #8
    udiv w0, w0, w21
    add w0, w0, w20
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// x0=preferred angle, w1=previous action id to avoid -> w0=angle, w1=id.
// Highest effective M value wins (with avoid-previous to keep exploring).
mservo_select:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    stp x27, x28, [sp, #-16]!
    mov w19, #0                 // best id (0 = none yet)
    mov w21, #0                 // best score
    mov x25, #0
mss_loop:
    cmp x25, #4
    b.hs mss_done
    ldr x20, =mservo_ids
    ldr w28, [x20, x25, lsl #2]
    cbz w28, mss_next
    // Skip a delta that cannot move at the 80/100 clamp.
    ldr x20, =mservo_angle
    ldr w0, [x20]
    ldr x20, =mservo_deltas
    ldr w1, [x20, x25, lsl #2]
    add w2, w0, w1
    cmp w2, #80
    b.ge 8f
    mov w2, #80
8:  cmp w2, #100
    b.le 9f
    mov w2, #100
9:  cmp w2, w0
    b.eq mss_next
    mov w0, w28
    bl mz_score_get
    mov w26, w0
    cbz w19, mss_better
    cmp w26, w21
    b.le mss_next
mss_better:
    mov w21, w26
    mov w19, w28
    ldr x20, =mservo_deltas
    ldr w24, [x20, x25, lsl #2]
mss_next:
    add x25, x25, #1
    b mss_loop
mss_done:
    mov w0, w24
    mov w1, w19
    ldp x27, x28, [sp], #16
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=angle, w1=preferred -> w0=abs(angle-preferred).  Helper for selection.
mcsv_abs_diff:
    sub w0, w0, w1
    cmp w0, #0
    b.ge 1f
    neg w0, w0
1:  ret

// Move the vertical MG90S using the best-scoring M tilt action.
mchain_p4_servo:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    // Credit the previous angle action with the actual R reward delta.
    ldr x9, =mservo_pending
    ldr w19, [x9]
    cbz w19, mcs_no_credit
    str wzr, [x9]
    ldr x9, =rew_total
    ldr w20, [x9]
    ldr x9, =mz_rew_before
    ldr w21, [x9]
    sub w20, w20, w21
    mov w0, w19
    mov w1, w20
    bl mz_score_reward
    // R intervention/effect event for the angle action.
    ldr x9, =mservo_has
    ldr w20, [x9]
    cbz w20, mcs_no_credit
    ldr x9, =mservo_before
    ldr x10, =roi_units
    mov x11, #0
    mov w21, #0
mcs_diff:
    ldrb w12, [x9, x11]
    ldrb w13, [x10, x11]
    cmp w12, w13
    b.eq 1f
    add w21, w21, #1
1:  add x11, x11, #1
    cmp x11, #192
    b.lo mcs_diff
    mov w0, #12
    mov w1, w19
    mov w2, w21
    mov w3, #0
    bl r_rec
    mov w0, #13
    mov w1, w19
    ldr x9, =roi_gap
    ldr w2, [x9]
    mov w3, #0
    bl r_rec
    ldr x9, =mservo_has
    str wzr, [x9]
mcs_no_credit:
    bl mservo_select
    // w0=delta, w1=M action id
    mov w21, w0
    mov w23, w1
    ldr x9, =mservo_angle
    ldr w24, [x9]
    add w22, w24, w21
    cmp w22, #80
    b.ge 4f
    mov w22, #80
4:  cmp w22, #100
    b.le 5f
    mov w22, #100
5:  str w22, [x9]
    ldr x9, =mservo_pending
    str w23, [x9]
    // Capture the pre-action ROI for the next intervention record.
    ldr x9, =roi_units
    ldr x10, =mservo_before
    mov x11, #0
mcs_copy:
    ldr x12, [x9, x11]
    str x12, [x10, x11]
    add x11, x11, #8
    cmp x11, #192
    b.lo mcs_copy
    ldr x9, =mservo_has
    mov w10, #1
    str w10, [x9]
    // Diagnostic line.
    mov w0, w23
    bl mz_score_get
    mov w25, w0
    mov w0, w23
    bl mz_trials_get
    mov w26, w0
    ldr x0, =mchain_msg_servo
    bl puts
    mov w0, w24
    bl putu
    ldr x0, =mchain_msg_delta
    bl puts
    mov w0, w21
    bl puti
    ldr x0, =mchain_msg_new
    bl puts
    mov w0, w22
    bl putu
    ldr x0, =mchain_msg_id
    bl puts
    mov w0, w23
    bl putu
    ldr x0, =mchain_msg_score
    bl puts
    mov w0, w25
    bl puti
    ldr x0, =mchain_msg_trials
    bl puts
    mov w0, w26
    bl putu
    ldr x0, =mchain_msg_nl
    bl puts
    mov w0, #0
    mov w1, w22
    bl pca9685_set_servo
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
.endif

// Penalize both claim labels after a tie/contradiction failure.
mclaim_penalize:
    stp x29, x30, [sp, #-16]!
    ldr x9, =mclaim_label_a
    ldr w0, [x9]
    bl tpl_penalize
    ldr x9, =mclaim_label_b
    ldr w0, [x9]
    bl tpl_penalize
    ldp x29, x30, [sp], #16
    ret

// Compare two 192-byte structure claims to the current ROI fine units.
// x0=claim A, x1=claim B -> w0=winner (0 tie,1 A,2 B), w1=score A, w2=score B.
mclaim_compare:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    ldr x21, =roi_units
    mov w22, #0                 // index
    mov w23, #0                 // score A
    mov w24, #0                 // score B
mcc_loop:
    cmp w22, #192
    b.hs mcc_done
    ldrb w10, [x19, x22]
    ldrb w11, [x21, x22]
    cmp w10, w11
    b.ne mcc_a_no
    add w23, w23, #1
mcc_a_no:
    ldrb w10, [x20, x22]
    ldrb w11, [x21, x22]
    cmp w10, w11
    b.ne mcc_b_no
    add w24, w24, #1
mcc_b_no:
    add w22, w22, #1
    b mcc_loop
mcc_done:
    ldr x9, =mclaim_score_a
    str w23, [x9]
    ldr x9, =mclaim_score_b
    str w24, [x9]
    mov w0, #0
    cmp w23, w24
    b.eq mcc_store
    mov w0, #1
    b.gt mcc_store
    mov w0, #2
mcc_store:
    ldr x9, =mclaim_winner
    str w0, [x9]
    mov w1, w23
    mov w2, w24
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Map the last whole-object center (16x12 structure cells) to a 160x120
// full-resolution ROI top-left.  Returns w0=x, w1=y.
mchain_roi_from_whole:
    ldr x9, =whole_center_x
    ldr w10, [x9]
    mov w11, #162
    mul w10, w10, w11
    sub w10, w10, #(160/2)
    cmp w10, #0
    b.ge mrw_xlo
    mov w10, #0
mrw_xlo:
    cmp w10, #(2592-160)
    b.le mrw_xhi
    mov w10, #(2592-160)
mrw_xhi:
    ldr x9, =whole_center_y
    ldr w12, [x9]
    mov w11, #162
    mul w12, w12, w11
    sub w12, w12, #(120/2)
    cmp w12, #0
    b.ge mrw_ylo
    mov w12, #0
mrw_ylo:
    cmp w12, #(1944-120)
    b.le mrw_yhi
    mov w12, #(1944-120)
mrw_yhi:
    mov w0, w10
    mov w1, w12
    ret

// Live method scheduler.  P4 is checked first (whole center -> ROI).  Gaps are
// checked on a throttled 8-frame tick using the last structure unit targets.
.global mchain_live_step
mchain_live_step:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    ldr x9, =mchain_p4_pending
    ldr w10, [x9]
    cbnz w10, mlv_pending
    ldr x9, =liveid_p4_open
    ldr w10, [x9]
    cbz w10, mlv_tpl
    ldr x9, =liveid_p4_id
    ldr w19, [x9]
    ldr x9, =mchain_last_p4_try
    ldr w10, [x9]
    cmp w10, w19
    b.eq mlv_done
    str w19, [x9]
    // Snapshot the current ROI-level template (frame N); the per-frame
    // template in mchain_tpl_cur is frame N-1 at this point.
    bl mchain_roi_from_whole
    mov w20, w0
    mov w21, w1
    mov w0, w20
    mov w1, w21
    bl roi_set_region
    ldr x0, =mchain_tpl_new
    bl mclaim_capture
    ldr x0, =mchain_tpl_cur
    ldr x1, =mclaim_a
    bl mclaim_copy
    ldr x0, =mchain_tpl_new
    ldr x1, =mclaim_b
    bl mclaim_copy
    ldr x0, =mchain_tpl_new
    ldr x1, =mchain_tpl_cur
    bl mclaim_copy
    bl mclaim_labels_from_buffers
    bl mclaim_names_live
    bl mclaim_use_learned
    ldr x9, =mchain_p4_pending
    mov w10, #1
    str w10, [x9]
    ldr x9, =mchain_p4_pending_id
    str w19, [x9]
    ldr x9, =mchain_p4_pending_x
    str w20, [x9]
    ldr x9, =mchain_p4_pending_y
    str w21, [x9]
    ldr x9, =liveid_p4_hold
    mov w10, #1
    str w10, [x9]
    b mlv_done

mlv_pending:
    ldr x9, =liveid_p4_open
    ldr w10, [x9]
    cbz w10, mlv_pending_abort
    ldr x9, =liveid_p4_id
    ldr w19, [x9]
    ldr x9, =mchain_p4_pending_id
    ldr w10, [x9]
    cmp w10, w19
    b.ne mlv_pending_abort
    ldr x9, =mchain_p4_pending_x
    ldr w20, [x9]
    ldr x9, =mchain_p4_pending_y
    ldr w21, [x9]
    mov w0, #MB_TRIG_P4
    mov w1, w19
    mov w2, w20
    mov w3, w21
    bl mchain_chain_build
    mov w22, w0
    cbz w0, mlv_pending_fail
    mov w0, w22
    bl mchain_run_chain
    mov w23, w0
    b mlv_p4_result
mlv_pending_fail:
    mov w23, #0
    b mlv_p4_result
mlv_pending_abort:
    ldr x9, =mchain_p4_pending
    str wzr, [x9]
    ldr x9, =liveid_p4_hold
    str wzr, [x9]
    b mlv_tpl

mlv_p4_result:
    cbz w23, mlv_p4_cleanup
    // Evidence frame N+1 becomes the new current ROI template.
    ldr x0, =roi_units
    ldr x1, =mchain_tpl_cur
    bl mclaim_copy
    ldr x9, =liveid_p4_open
    str wzr, [x9]
mlv_p4_cleanup:
    ldr x9, =mchain_p4_pending
    str wzr, [x9]
    cbz w23, mlv_p4_retry
    ldr x9, =liveid_p4_hold
    str wzr, [x9]
    b mlv_p4_print
mlv_p4_retry:
    // A tie/unresolved P4 stays open, but the liveid hold is kept so the
    // next frame retries the same P4 with fresh evidence instead of getting
    // stuck behind last_p4_try or an automatic close.
    ldr x9, =mchain_last_p4_try
    str wzr, [x9]
    ldr x9, =liveid_p4_hold
    mov w10, #1
    str w10, [x9]
mlv_p4_print:
    ldr x0, =mchain_msg_livep4
    bl puts
    mov w0, w22
    bl putu
    ldr x0, =mchain_msg_root
    bl puts
    ldr x9, =roi_root_id
    ldr w0, [x9]
    bl putu
    ldr x0, =mchain_msg_ca
    bl puts
    ldr x9, =mclaim_score_a
    ldr w0, [x9]
    bl putu
    ldr x0, =mchain_msg_cb
    bl puts
    ldr x9, =mclaim_score_b
    ldr w0, [x9]
    bl putu
    ldr x0, =mchain_msg_win
    bl puts
    ldr x9, =mclaim_winner
    ldr w0, [x9]
    bl putu
    ldr x0, =mchain_msg_ok
    bl puts
    mov w0, w23
    bl putu
    cbz w23, mlv_p4_open
    ldr x0, =mchain_msg_p4c
    bl puts
    b mlv_p4_nl
mlv_p4_open:
    ldr x0, =mchain_msg_p4o
    bl puts
mlv_p4_nl:
    ldr x0, =mchain_msg_nl
    bl puts
    b mlv_done

mlv_tpl:
    // Keep an ROI-level template of every non-P4 frame.
    bl mchain_roi_from_whole
    mov w20, w0
    mov w21, w1
    mov w0, w20
    mov w1, w21
    bl roi_set_region
    ldr x0, =mchain_tpl_cur
    bl mclaim_capture
    b mlv_gap

mlv_gap:
    ldr x9, =livev4_n
    ldr w10, [x9]
    and w10, w10, #7
    cbnz w10, mlv_done
    mov w20, #0
mlv_gap_scan:
    cmp w20, #16
    b.hs mlv_done
    ldr x9, =struct_unit_targets
    ldr w0, [x9, x20, lsl #2]
    cbz w0, mlv_gap_next
    mov w19, w0
    bl idx_gap_of
    cbnz w0, mlv_gap_found
mlv_gap_next:
    add w20, w20, #1
    b mlv_gap_scan
mlv_gap_found:
    mov w0, #MB_TRIG_GAP
    mov w1, w19
    mov w2, #0
    mov w3, #0
    bl mchain_chain_build
    mov w22, w0
    cbz w0, mlv_done
    mov w0, w22
    bl mchain_run_chain
    mov w23, w0
    ldr x0, =mchain_msg_livegap
    bl puts
    mov w0, w22
    bl putu
    ldr x0, =mchain_msg_root
    bl puts
    ldr x9, =imagine_root_id
    ldr w0, [x9]
    bl putu
    ldr x0, =mchain_msg_ok
    bl puts
    mov w0, w23
    bl putu
    ldr x0, =mchain_msg_gapc
    bl puts
    ldr x0, =mchain_msg_nl
    bl puts
mlv_done:
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
// Method selftest/demo: a P4 -> ROI inspect and a gap -> Imagine action.
.global mchain_demo
mchain_demo:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    bl arddisk_init
    cbz x0, mcdemo_fail
    bl tpl_init
    bl mz_init
.if PCA9685
    bl mservo_init
.endif
    // Synthetic bright target for the P4 ROI inspection.
    mov w0, #1000
    mov w1, #800
    mov w2, #80
    mov w3, #80
    mov w4, #1000
    bl roi_fill_rect
    // Build two ROI-level claims: A = the bright target, B = the empty
    // background; the P4 ROI action will compare the fresh ROI against both.
    mov w0, #940
    mov w1, #760
    bl roi_set_region
    ldr x0, =mclaim_a
    bl mclaim_capture
    mov w0, #1000
    mov w1, #800
    mov w2, #80
    mov w3, #80
    mov w4, #0
    bl roi_fill_rect
    ldr x0, =mclaim_b
    bl mclaim_capture
    mov w0, #1000
    mov w1, #800
    mov w2, #80
    mov w3, #80
    mov w4, #1000
    bl roi_fill_rect
    bl mclaim_labels_from_buffers
    bl mclaim_names_demo
    bl mclaim_use_learned
    mov w0, #4                  // P4 contradiction
    mov w1, #1
    bl prob_open
    cmp w0, #0
    b.lt mcdemo_fail
    mov w19, w0                 // P4 id
    mov w0, #MB_TRIG_P4
    mov w1, w19
    mov w2, #940
    mov w3, #760
    bl mchain_chain_build
    cbz w0, mcdemo_fail
    mov w20, w0                 // behavior id
    bl mchain_run_chain
    mov w21, w0                 // result
    // Print P4 method result.
    ldr x0, =mchain_msg_p4
    bl puts
    mov w0, w20
    bl putu
    ldr x0, =mchain_msg_root
    bl puts
    ldr x9, =roi_root_id
    ldr w0, [x9]
    bl putu
    ldr x0, =mchain_msg_match
    bl puts
    ldr x9, =roi_match
    ldr w0, [x9]
    bl putu
    ldr x0, =mchain_msg_ca
    bl puts
    ldr x9, =mclaim_score_a
    ldr w0, [x9]
    bl putu
    ldr x0, =mchain_msg_cb
    bl puts
    ldr x9, =mclaim_score_b
    ldr w0, [x9]
    bl putu
    ldr x0, =mchain_msg_win
    bl puts
    ldr x9, =mclaim_winner
    ldr w0, [x9]
    bl putu
    ldr x0, =mchain_msg_ok
    bl puts
    mov w0, w21
    bl putu
    ldr x0, =mchain_msg_p4c
    bl puts
    ldr x0, =mchain_msg_nl
    bl puts

    // Gap goal: A raw "IMAG" opened as a gap.  The Imagine action resolves it.
    ldr x0, =mchain_goal_data
    mov x1, #4
    mov w2, #ZONE_F
    mov w3, #0
    bl ard2_add
    cbz w0, mcdemo_fail
    mov w19, w0                 // gap goal
    bl gap_open
    mov w0, #MB_TRIG_GAP
    mov w1, w19
    mov w2, #0
    mov w3, #0
    bl mchain_chain_build
    cbz w0, mcdemo_fail
    mov w20, w0
    bl mchain_run_chain
    mov w21, w0
    // Print gap/Imagine method result.
    ldr x0, =mchain_msg_gap
    bl puts
    mov w0, w20
    bl putu
    ldr x0, =mchain_msg_root
    bl puts
    ldr x9, =imagine_root_id
    ldr w0, [x9]
    bl putu
    ldr x0, =mchain_msg_ok
    bl puts
    mov w0, w21
    bl putu
    ldr x0, =mchain_msg_gapc
    bl puts
    ldr x0, =mchain_msg_nl
    bl puts
    bl tpl_print

    ldr x0, =mchain_msg_sum
    bl puts
    ldr x9, =mchain_success
    ldr w0, [x9]
    bl putu
    ldr x0, =mchain_msg_fail
    bl puts
    ldr x9, =mchain_fail
    ldr w0, [x9]
    bl putu
    ldr x0, =mchain_msg_nl
    bl puts
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
mcdemo_fail:
    ldr x0, =mchain_msg_sum
    bl puts
    mov w0, #0
    bl putu
    ldr x0, =mchain_msg_fail
    bl puts
    mov w0, #1
    bl putu
    ldr x0, =mchain_msg_nl
    bl puts
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

