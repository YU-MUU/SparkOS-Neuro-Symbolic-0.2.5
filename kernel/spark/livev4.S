// Full V4 judgment for the 5MP live structure stream.
// Runs judge_frame_struct on the sampled 16x12 frame every frame.  The global
// V4 tables are deliberately sized for a bounded window and reset after 80
// frames; this is actual V4 A/N/index/gap/whole/R judgment, not the fast ring
// live structure stores.  Reset prevents the fixed Ard/whole/link tables growing
// without bound at 15fps.
// V4 live state is no longer reset on a frame-count window.
.section .bss
.align 3
.global livev4_n
livev4_n: .skip 8
.global livev4_frame_id
livev4_frame_id: .skip 4
.align 3
liveid_have:       .skip 8
.global liveid_p4_open
liveid_p4_open:    .skip 8
.global liveid_p4_id
liveid_p4_id:      .skip 8
.global liveid_p4_hold
liveid_p4_hold:    .skip 8
.global liveid_p4_claim_a
liveid_p4_claim_a: .skip 192
.global liveid_p4_claim_b
liveid_p4_claim_b: .skip 192
liveid_prev_units: .skip 192
liveid_prev_center: .skip 16
liveid_cur_center: .skip 16

.section .text
// Clear the V4 tables for a fresh live window.
.global livev4_reset
livev4_reset:
    stp x29, x30, [sp, #-16]!
    // counters (arrays are ignored once counters are zero)
    ldr x9, =ard2_n
    str xzr, [x9]
    ldr x9, =ard2_used
    str xzr, [x9]
    ldr x9, =idx_n
    str xzr, [x9]
    ldr x9, =a_idx_n
    str xzr, [x9]
    ldr x9, =n_idx_n
    str xzr, [x9]
    ldr x9, =u_idx_n
    str xzr, [x9]
    ldr x9, =gap_n
    str xzr, [x9]
    ldr x9, =gap_closed
    str xzr, [x9]
    // rew_total is intentionally NOT cleared: the reward ledger is cumulative
    // across V4 windows. Persistence across reboot needs the SD storage layer.
    ldr x9, =r_rec_n
    str xzr, [x9]
    ldr x9, =frame_n
    str xzr, [x9]
    ldr x9, =frame_unit_n
    str xzr, [x9]
    ldr x9, =frame_match_n
    str xzr, [x9]
    ldr x9, =frame_gap_n
    str xzr, [x9]
    ldr x9, =frame_r_n
    str xzr, [x9]
    ldr x9, =frame_ridx_n
    str xzr, [x9]
    ldr x9, =frame_last_units
    str xzr, [x9]
    ldr x9, =whole_n
    str xzr, [x9]
    ldr x9, =frame_link_n
    str xzr, [x9]
    ldr x9, =d_raw_n
    str xzr, [x9]
    ldr x9, =d_idx_n
    str xzr, [x9]
    ldr x9, =struct_frame_n
    str xzr, [x9]
    ldr x9, =struct_unit_n
    str xzr, [x9]
    ldr x9, =struct_match_n
    str xzr, [x9]
    ldr x9, =struct_gap_n
    str xzr, [x9]
    ldr x9, =struct_r_n
    str xzr, [x9]
    ldr x9, =struct_ridx_n
    str xzr, [x9]
    ldr x9, =struct_whole_n
    str xzr, [x9]
    ldr x9, =struct_link_n
    str xzr, [x9]
    ldr x9, =an_n
    str xzr, [x9]
    ldr x9, =an_limit
    ldr w10, =0x7fffffff
    str w10, [x9]
    ldr x9, =livev4_n
    str xzr, [x9]
    // clear the stale raw-label cache (raw ids restart at 1)
    ldr x9, =r_labels
    mov x10, #0
    mov w11, #8192
lvr_labels:
    cmp x10, x11
    b.hs lvr_done
    strb wzr, [x9, x10]
    add x10, x10, #1
    b lvr_labels
lvr_done:
    ldp x29, x30, [sp], #16
    ret

// Process one live frame with the full V4 structure judge.
.global livev4_frame
livev4_frame:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    // No periodic window reset: V4 raw/index state is cumulative.  The
    // boot-time livev4_reset is still used once to initialize RAM counters.
    bl hr_sample_structure_rgb
    ldr x0, =hr_struct_rgb
    mov w1, #1
    ldr x9, =livev4_n
    ldr w2, [x9]
    bl judge_frame_struct
    // Keep the raw frame id for M-zone mappings / action effects.
    ldr x9, =livev4_frame_id
    str w1, [x9]
    // Live identity/P4: state used by liveid_check below.
    ldr x0, =struct_buf
    bl whole_bind_struct
    .if METHODS
    // Form C groups periodically so M mappings can propose methods.
    ldr x9, =livev4_n
    ldr w10, [x9]
    and w10, w10, #15
    cbnz w10, 1f
    bl cw_form
1:
    .endif
    bl liveid_check
    ldr x9, =livev4_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Live identity check.  Compares the current 16x12 structure frame and its
// whole-object center with the previous frame.  Same structure bytes = same
// kind; same center = same trajectory bucket.  A different kind with the same
// center is a P4 conflict (open -1); returning to the same kind closes it (+2).
// This is the live counterpart of objid/identity_decide for the single
// structure object; it does not replace the multi-object identity demo.
liveid_check:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    // build current center image x,y (both 8-byte values)
    ldr x9, =liveid_cur_center
    ldr x10, =whole_center_x
    ldr x11, [x10]
    str x11, [x9]
    ldr x10, =whole_center_y
    ldr x11, [x10]
    str x11, [x9, #8]
    ldr x9, =liveid_have
    ldr x10, [x9]
    cbnz x10, lic_compare
    // first frame: remember it, no P4
    bl lic_copy_prev
    mov x10, #1
    ldr x9, =liveid_have
    str x10, [x9]
    b lic_done
lic_compare:
    ldr x0, =liveid_prev_units
    ldr x1, =struct_buf
    mov w2, #192
    bl same_kind
    mov w19, w0                 // same kind
    ldr x0, =liveid_prev_center
    ldr x1, =liveid_cur_center
    mov w2, #16
    bl same_individual
    mov w20, w0                 // same individual
    // same individual but different kind => P4 conflict
    cbz w20, lic_update
    cbnz w19, lic_close
    ldr x9, =liveid_p4_open
    ldr x10, [x9]
    cbnz x10, lic_update         // already have a live P4: do not open another
    mov w0, #4
    mov w1, #0
    bl prob_open                // P4 open: rew_total -= 1
    cmp w0, #-1
    b.eq lic_update
    ldr x9, =liveid_p4_id
    str w0, [x9]
    ldr x9, =liveid_p4_open
    mov x10, #1
    str x10, [x9]
    // Snapshot the two existing kinds before the previous-frame state is
    // overwritten: claim A = previous structure, claim B = current structure.
    ldr x9, =liveid_p4_claim_a
    ldr x10, =liveid_prev_units
    mov w11, #0
lic_claim_a:
    ldr x12, [x10, w11, uxtw]
    str x12, [x9, w11, uxtw]
    add w11, w11, #8
    cmp w11, #192
    b.lo lic_claim_a
    ldr x9, =liveid_p4_claim_b
    ldr x10, =struct_buf
    mov w11, #0
lic_claim_b:
    ldr x12, [x10, w11, uxtw]
    str x12, [x9, w11, uxtw]
    add w11, w11, #8
    cmp w11, #192
    b.lo lic_claim_b
    b lic_update
lic_close:
    ldr x9, =liveid_p4_open
    ldr x10, [x9]
    cbz x10, lic_update
    // The method layer may be collecting a third ROI sample for
    // claim-vs-claim resolution.  Do not let the one-frame auto-close erase
    // that pending comparison.
    ldr x9, =liveid_p4_hold
    ldr w10, [x9]
    cbnz w10, lic_update
    ldr x9, =liveid_p4_id
    ldr w0, [x9]
    mov w1, #1
    bl prob_close               // P4 closed: rew_total += 2
    ldr x9, =liveid_p4_open
    str xzr, [x9]
lic_update:
    bl lic_copy_prev
lic_done:
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// copy current units+center to previous
lic_copy_prev:
    ldr x9, =liveid_prev_units
    ldr x10, =struct_buf
    mov x11, #0
1:  ldr x12, [x10, x11]
    str x12, [x9, x11]
    add x11, x11, #8
    cmp x11, #192
    b.lo 1b
    ldr x9, =liveid_prev_center
    ldr x10, =liveid_cur_center
    ldr x11, [x10]
    str x11, [x9]
    ldr x11, [x10, #8]
    str x11, [x9, #8]
    ret

// Selftest the live P4 path with C/D structure kinds that share a center.
// C -> D opens P4 (-1); D -> D closes it (+2).  The report line shows the
// observed open flag and the resulting reward.
.global liveid_selftest
liveid_selftest:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    // force a fresh live-P4 state for the test
    ldr x9, =liveid_p4_open
    str xzr, [x9]
    ldr x9, =liveid_have
    mov x10, #1
    str x10, [x9]
    ldr x0, =liveid_test_a
    ldr x1, =liveid_prev_units
    bl lic_copy_units
    ldr x0, =liveid_test_b
    ldr x1, =struct_buf
    bl lic_copy_units
    // same center for both objects
    ldr x9, =whole_center_x
    mov x10, #7
    str x10, [x9]
    ldr x9, =whole_center_y
    mov x10, #5
    str x10, [x9]
    ldr x9, =liveid_prev_center
    mov x10, #7
    str x10, [x9]
    mov x10, #5
    str x10, [x9, #8]
    bl liveid_check             // C -> D: opens P4
    ldr x9, =liveid_p4_open
    ldr x19, [x9]               // expect 1
    // D -> D: same kind and center, closes the open P4
    ldr x0, =liveid_test_b
    ldr x1, =struct_buf
    bl lic_copy_units
    bl liveid_check
    ldr x9, =liveid_p4_open
    ldr x20, [x9]               // expect 0
    mov x21, #1
    sub x21, x21, x20           // closed flag
    ldr x0, =lv4_selftest
    bl puts
    mov w0, w19
    bl putu
    ldr x0, =lv4_selftest_closed
    bl puts
    mov w0, w21
    bl putu
    ldr x0, =lv4_rew
    bl puts
    ldr x9, =rew_total
    ldr x0, [x9]
    bl putu
    ldr x0, =lv4_nl
    bl puts
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// x0=src, x1=dst; copy 192 bytes
lic_copy_units:
    mov x2, #0
1:  ldr x3, [x0, x2]
    str x3, [x1, x2]
    add x2, x2, #8
    cmp x2, #192
    b.lo 1b
    ret

// Compact V4 live status.  Counts are for the current bounded window.
.global livev4_report
livev4_report:
    stp x29, x30, [sp, #-16]!
    ldr x0, =lv4_msg
    bl puts
    ldr x9, =struct_frame_n
    ldr x0, [x9]
    bl putu
    ldr x0, =lv4_match
    bl puts
    ldr x9, =struct_match_n
    ldr x0, [x9]
    bl putu
    ldr x0, =lv4_a
    bl puts
    ldr x9, =a_idx_n
    ldr x0, [x9]
    bl putu
    ldr x0, =lv4_u
    bl puts
    ldr x9, =u_idx_n
    ldr x0, [x9]
    bl putu
    ldr x0, =lv4_gap
    bl puts
    ldr x9, =gap_n
    ldr x0, [x9]
    bl putu
    ldr x0, =lv4_closed
    bl puts
    ldr x9, =gap_closed
    ldr x0, [x9]
    bl putu
    ldr x0, =lv4_open
    bl puts
    ldr x9, =gap_n
    ldr x10, [x9]
    ldr x9, =gap_closed
    ldr x11, [x9]
    sub x0, x10, x11
    bl putu
    ldr x0, =lv4_whole
    bl puts
    ldr x9, =struct_whole_n
    ldr x0, [x9]
    bl putu
    ldr x0, =lv4_r
    bl puts
    ldr x9, =struct_r_n
    ldr x0, [x9]
    bl putu
    ldr x0, =lv4_rew
    bl puts
    ldr x9, =rew_total
    ldr x0, [x9]
    bl putu
    ldr x0, =lv4_p4
    bl puts
    ldr x9, =liveid_p4_open
    ldr x0, [x9]
    bl putu
    ldr x0, =lv4_nl
    bl puts
    ldp x29, x30, [sp], #16
    ret

.section .rodata
liveid_test_a: .fill 192,1,1
liveid_test_b: .fill 192,1,2

lv4_msg:    .asciz "V2 CAMERA LIVE HR V4 frame="
lv4_match:  .asciz " match="
lv4_a:      .asciz " A="
lv4_u:      .asciz " U="
lv4_gap:    .asciz " gap="
lv4_closed: .asciz " closed="
lv4_open:   .asciz " open="
lv4_whole:  .asciz " whole="
lv4_r:      .asciz " R="
lv4_rew:    .asciz " reward="
lv4_selftest: .asciz "V2 CAMERA LIVE P4 selftest open="
lv4_selftest_closed: .asciz " close="
lv4_p4:     .asciz " p4="
lv4_nl:     .asciz "\n"
