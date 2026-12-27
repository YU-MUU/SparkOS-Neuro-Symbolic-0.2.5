// fullres.S — full-resolution OV5647 RGB pixel layer for SparkOS.
//
// This is the 5MP path chosen after the 192-unit color F zone: the sensor
// frame is 2592x1944 packed RAW10 (SBGGR10, 3264-byte line stride), unpacked
// to 16-bit samples, expanded to a full RGB frame, and then each RGB pixel is
// treated as a 3-byte unit for direct color matching.
//
// The high-resolution layer deliberately does NOT create an Ard raw and an
// A/N index row for every one of the 5,038,848 pixels.  Instead it keeps:
//   HR_SEEN     2 Mbit/byte color-seen bitset over 24-bit RGB values
//   HR_CURRENT  2 MB current-frame color bitset
//   HR_HITS     one bit per pixel (matched pixels of the last frame)
//   counters     matched/gap totals and frame count
// and an R record with 24-bit matched/total fields.  The existing 192-unit
// F-zone path remains the complete A/N/whole-A/source-link/angle path.
//
// Build: only assembled when CAMERA_FULL_RES=1.

.equ HR_W,             2592
.equ HR_H,             1944
.equ HR_PIXELS,        5038848
.equ HR_RAW_STRIDE,    3264        // 3240 data + 24 bytes 32-byte alignment
.equ HR_RAW16_ROW,     5184        // 2592 * 2
.equ HR_RGB_ROW,       7776        // 2592 * 3
.equ HR_RAW16_BYTES,   10077696    // 2592*1944*2
.equ HR_RAW_BYTES,     6345216     // 3264*1944 packed RAW10
.equ HR_RGB_BYTES,     15116544    // 2592*1944*3
.equ HR_BITSET_BYTES,  2097152     // 2^24 bits
.equ HR_HIT_BYTES,     629856      // ceil(5038848/8)
.equ R_KIND_HR_FRAME,  10
.equ ZONE_R,           6

.section .bss
.align 6
.global hr_raw16
hr_raw16:       .skip HR_RAW16_BYTES
.align 6
.global hr_rgb
hr_rgb:         .skip HR_RGB_BYTES
.global hr_struct_rgb
hr_struct_rgb:  .skip 576
.align 6
.global hr_seen
hr_seen:        .skip HR_BITSET_BYTES
.align 6
.global hr_current
hr_current:     .skip HR_BITSET_BYTES
.align 6
.global hr_hits
hr_hits:        .skip HR_HIT_BYTES
.align 6
.global hr_prev_raw
hr_prev_raw:    .skip HR_RAW_BYTES
.align 3
.global hr_last_match
hr_last_match:  .skip 8
.global hr_last_gap
hr_last_gap:    .skip 8
.global hr_match_n
hr_match_n:     .skip 8
.global hr_gap_n
hr_gap_n:       .skip 8
.global hr_frame_n
hr_frame_n:     .skip 8

.section .text
// ---------------------------------------------------------------- RAW10
// x0=packed RAW10 frame (HR_RAW_STRIDE x HR_H), x1=raw16 buffer.
// Four 10-bit pixels are packed in five bytes, low bits in byte 4.
.global hr_unpack_raw10
hr_unpack_raw10:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x9, x19
    mov x10, x20
    mov w21, #HR_H
hr_un_row:
    mov w22, #648                  // 2592 / 4
hr_un_group:
    ldrb w5, [x9]
    ldrb w6, [x9, #1]
    ldrb w7, [x9, #2]
    ldrb w8, [x9, #3]
    ldrb w15, [x9, #4]
    lsl w11, w5, #2
    lsr w0, w15, #6
    and w0, w0, #3
    orr w11, w11, w0
    lsl w12, w6, #2
    lsr w0, w15, #4
    and w0, w0, #3
    orr w12, w12, w0
    lsl w13, w7, #2
    lsr w0, w15, #2
    and w0, w0, #3
    orr w13, w13, w0
    lsl w14, w8, #2
    and w0, w15, #3
    orr w14, w14, w0
    orr w11, w11, w12, lsl #16
    orr w13, w13, w14, lsl #16
    str w11, [x10]
    str w13, [x10, #4]
    add x9, x9, #5
    add x10, x10, #8
    subs w22, w22, #1
    b.ne hr_un_group
    add x9, x9, #24                // skip the 24-byte line padding
    subs w21, w21, #1
    b.ne hr_un_row
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// ---------------------------------------------------------------- RGB
// x0=raw16, x1=RGB frame (row-major RGBA? no: R,G,B per pixel).
// Simple 2x2 Bayer expansion: B at even/even, G1 at even/odd, G2 at
// odd/even, R at odd/odd.  Both pixels of an even row get G1, both pixels of
// an odd row get G2; R/B are the 2x2-quad values.  This is a full-resolution
// RGB frame with per-pixel G, not a bilinear demosaic.
.global hr_demosaic_2x2
hr_demosaic_2x2:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x22, x19                  // raw row 0
    mov x23, x20                  // RGB row 0
    mov w21, #972                 // 1944 / 2
    ldr w14, =5184                // raw row 1 offset (2592*2)
    ldr w15, =7776                // RGB row 1 offset (2592*3)
    ldr w16, =10368               // raw two rows (2592*4)
    ldr w17, =15552               // RGB two rows (2592*6)
hr_dm_qy:
    add x24, x22, x14             // raw row 1
    add x25, x23, x15             // RGB row 1
    mov x9, x22
    mov x10, x24
    mov x11, x23
    mov x12, x25
    mov w13, #1296                // 2592 / 2
hr_dm_qx:
    ldrh w5, [x9]                 // B
    ldrh w6, [x9, #2]             // G1
    ldrh w7, [x10]                // G2
    ldrh w8, [x10, #2]            // R
    lsr w5, w5, #2
    lsr w6, w6, #2
    lsr w7, w7, #2
    lsr w8, w8, #2
    strb w8, [x11]                // R,G1,B
    strb w6, [x11, #1]
    strb w5, [x11, #2]
    strb w8, [x11, #3]
    strb w6, [x11, #4]
    strb w5, [x11, #5]
    strb w8, [x12]                // R,G2,B
    strb w7, [x12, #1]
    strb w5, [x12, #2]
    strb w8, [x12, #3]
    strb w7, [x12, #4]
    strb w5, [x12, #5]
    add x9, x9, #4
    add x10, x10, #4
    add x11, x11, #6
    add x12, x12, #6
    subs w13, w13, #1
    b.ne hr_dm_qx
    add x22, x22, x16
    add x23, x23, x17
    subs w21, w21, #1
    b.ne hr_dm_qy
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// ---------------------------------------------------------------- F pixel layer
// x0=RGB frame (2592x1944x3).  Returns x0=matched, x1=gaps.
// A pixel matches when its exact 24-bit RGB value was present in an earlier
// frame.  The hit bitmap (one bit per pixel) and counters are also stored.
.global hr_process_rgb
hr_process_rgb:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    stp x27, x28, [sp, #-16]!
    mov x19, x0
    ldr x20, =hr_seen
    ldr x21, =hr_current
    ldr x22, =hr_hits
    ldr x26, =HR_PIXELS
    // clear this frame's hit bitmap
    mov x9, #0
    ldr x10, =HR_HIT_BYTES
    ldr x27, =hr_hits
hr_clear_hits:
    strb wzr, [x27, x9]
    add x9, x9, #1
    cmp x9, x10
    b.lo hr_clear_hits
    mov x23, #0                   // pixel index
    mov x24, #0                   // matched
    mov x25, #0                   // gaps
hr_pix_loop:
    cmp x23, x26
    b.hs hr_pix_done
    ldrb w5, [x19]
    ldrb w6, [x19, #1]
    ldrb w7, [x19, #2]
    lsl w8, w5, #16
    orr w8, w8, w6, lsl #8
    orr w8, w8, w7
    lsr w9, w8, #3
    and w10, w8, #7
    mov w11, #1
    lsl w11, w11, w10
    add x12, x20, x9
    ldrb w13, [x12]
    tst w13, w11
    b.eq hr_gap
    add x24, x24, #1
    lsr x14, x23, #3
    add x15, x22, x14
    and w16, w23, #7
    mov w17, #1
    lsl w17, w17, w16
    ldrb w13, [x15]
    orr w13, w13, w17
    strb w13, [x15]
    b hr_set_cur
hr_gap:
    add x25, x25, #1
hr_set_cur:
    add x12, x21, x9
    ldrb w13, [x12]
    orr w13, w13, w11
    strb w13, [x12]
    add x19, x19, #3
    add x23, x23, #1
    b hr_pix_loop

hr_pix_done:
    // seen |= current; current = 0
    ldr x9, =hr_seen
    ldr x10, =hr_current
    mov x11, #0
    ldr x12, =HR_BITSET_BYTES
hr_merge_bits:
    ldrb w13, [x9, x11]
    ldrb w14, [x10, x11]
    orr w13, w13, w14
    strb w13, [x9, x11]
    strb wzr, [x10, x11]
    add x11, x11, #1
    cmp x11, x12
    b.lo hr_merge_bits
    ldr x9, =hr_last_match
    str x24, [x9]
    ldr x9, =hr_last_gap
    str x25, [x9]
    ldr x9, =hr_match_n
    ldr x10, [x9]
    add x10, x10, x24
    str x10, [x9]
    ldr x9, =hr_gap_n
    ldr x10, [x9]
    add x10, x10, x25
    str x10, [x9]
    ldr x9, =hr_frame_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
    mov x0, x24
    mov x1, x25
    ldp x27, x28, [sp], #16
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// ---------------------------------------------------------------- R record
// w0=matched, w1=total (5038848), w2=t -> x0=1/0.
// 16-byte R raw: kind=10, flags=1, matched(24), total(24), t(16), 6 zero.

// ---------------------------------------------------------------- fast raw16 match
// x0=raw16 (2592*1944*2), returns x0=matched, x1=gaps.
// The two pixels of a 2x2 Bayer quad on one row share the same RGB value, so
// the HR layer tests each colour pair once, sets one hit byte per 8 pixels,
// only writes current bits for new colours, and skips the 2 MiB merge when the
// frame introduced no new colour.  This is the live path; hr_process_rgb is
// kept for comparison/self-tests.
.global hr_process_raw16
hr_process_raw16:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    stp x27, x28, [sp, #-16]!
    mov x19, x0
    ldr x20, =hr_seen
    ldr x21, =hr_current
    ldr x22, =hr_hits
    mov x23, x22
    mov x24, #0
    mov x25, #0
    mov x26, #HR_H/2
    mov w27, #0                    // any new colour in this frame

hr16_rowpair:
    ldr x9, =HR_RAW16_ROW
    add x28, x19, x9               // odd raw row
    // ---- even row: R from odd row odd col, G1 from even row odd col
    mov x9, x19
    mov x10, x28
    mov x11, x23
    mov w12, #324
hr16_even_group:
    mov w14, #0
    mov w15, #3
    mov w13, #4
hr16_even_pair:
    ldrh w5, [x9]                  // B
    ldrh w6, [x9, #2]              // G1
    ldrh w7, [x10, #2]             // R
    lsr w5, w5, #2
    lsr w6, w6, #2
    lsr w7, w7, #2
    lsl w8, w7, #16
    orr w8, w8, w6, lsl #8
    orr w8, w8, w5
    lsr w0, w8, #3
    and w1, w8, #7
    mov w2, #1
    lsl w2, w2, w1
    add x3, x20, x0
    ldrb w4, [x3]
    tst w4, w2
    b.eq hr16_even_gap
    add x24, x24, #2
    orr w14, w14, w15
    b hr16_even_after
hr16_even_gap:
    add x25, x25, #2
    add x3, x21, x0
    ldrb w4, [x3]
    orr w4, w4, w2
    strb w4, [x3]
    mov w27, #1
hr16_even_after:
    add x9, x9, #4
    add x10, x10, #4
    lsl w15, w15, #2
    subs w13, w13, #1
    b.ne hr16_even_pair
    strb w14, [x11]
    add x11, x11, #1
    subs w12, w12, #1
    b.ne hr16_even_group

    // ---- odd row: R from odd row odd col, G2 from odd row even col
    mov x9, x19
    mov x10, x28
    add x11, x23, #324
    mov w12, #324
hr16_odd_group:
    mov w14, #0
    mov w15, #3
    mov w13, #4
hr16_odd_pair:
    ldrh w5, [x9]                  // B
    ldrh w6, [x10]                 // G2
    ldrh w7, [x10, #2]             // R
    lsr w5, w5, #2
    lsr w6, w6, #2
    lsr w7, w7, #2
    lsl w8, w7, #16
    orr w8, w8, w6, lsl #8
    orr w8, w8, w5
    lsr w0, w8, #3
    and w1, w8, #7
    mov w2, #1
    lsl w2, w2, w1
    add x3, x20, x0
    ldrb w4, [x3]
    tst w4, w2
    b.eq hr16_odd_gap
    add x24, x24, #2
    orr w14, w14, w15
    b hr16_odd_after
hr16_odd_gap:
    add x25, x25, #2
    add x3, x21, x0
    ldrb w4, [x3]
    orr w4, w4, w2
    strb w4, [x3]
    mov w27, #1
hr16_odd_after:
    add x9, x9, #4
    add x10, x10, #4
    lsl w15, w15, #2
    subs w13, w13, #1
    b.ne hr16_odd_pair
    strb w14, [x11]
    add x11, x11, #1
    subs w12, w12, #1
    b.ne hr16_odd_group

    add x23, x23, #648
    ldr x9, =10368
    add x19, x19, x9
    subs x26, x26, #1
    b.ne hr16_rowpair

    cbz w27, hr16_no_merge
    bl hr_merge_bitsets
hr16_no_merge:
    ldr x9, =hr_last_match
    str x24, [x9]
    ldr x9, =hr_last_gap
    str x25, [x9]
    ldr x9, =hr_match_n
    ldr x10, [x9]
    add x10, x10, x24
    str x10, [x9]
    ldr x9, =hr_gap_n
    ldr x10, [x9]
    add x10, x10, x25
    str x10, [x9]
    ldr x9, =hr_frame_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
    mov x0, x24
    mov x1, x25
    ldp x27, x28, [sp], #16
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Merge hr_current into hr_seen and clear hr_current, 8 bytes at a time.
hr_merge_bitsets:
    ldr x9, =hr_seen
    ldr x10, =hr_current
    mov x11, #0
    ldr x12, =HR_BITSET_BYTES
1:  add x13, x9, x11
    ldr x14, [x13]
    add x15, x10, x11
    ldr x16, [x15]
    orr x14, x14, x16
    str x14, [x13]
    str xzr, [x15]
    add x11, x11, #8
    cmp x11, x12
    b.lo 1b
    ret


// Exact fast path for an unchanged packed RAW10 frame.  If frame N's raw
// bytes equal frame N-1's raw bytes, every RGB pixel is present in the
// previous frame's colour set, so every pixel matches and the hit bitmap is
// all ones.  This is exact, not an approximation; changed frames use the
// normal matcher.
.global hr_compare_raw
hr_compare_raw:
    ldr x2, =1944                 // rows
1:  mov x3, #405                 // 3240 active bytes per row / 8
2:  ldr x5, [x0], #8
    ldr x6, [x1], #8
    cmp x5, x6
    b.ne 3f
    subs x3, x3, #1
    b.ne 2b
    add x0, x0, #24               // skip the 24-byte line padding
    add x1, x1, #24
    subs x2, x2, #1
    b.ne 1b
    mov x0, #1
    ret
3:  mov x0, #0
    ret

// x0=destination, x1=source; copy HR_RAW_BYTES.
.global hr_copy_raw
hr_copy_raw:
    ldr x2, =396576
1:  ldp x5, x6, [x1], #16
    stp x5, x6, [x0], #16
    subs x2, x2, #1
    b.ne 1b
    ret

// Update counters and hit bitmap for a frame whose raw bytes matched the
// previous frame.  Returns x0=5,038,848, x1=0.
.global hr_identical_frame
hr_identical_frame:
    ldr x9, =hr_hits
    ldr x10, =78732               // HR_HIT_BYTES / 8
    mov x11, #-1
1:  str x11, [x9], #8
    subs x10, x10, #1
    b.ne 1b
    ldr x9, =hr_last_match
    ldr x0, =HR_PIXELS
    str x0, [x9]
    ldr x9, =hr_last_gap
    str xzr, [x9]
    ldr x9, =hr_match_n
    ldr x10, [x9]
    add x10, x10, x0
    str x10, [x9]
    ldr x9, =hr_frame_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
    mov x1, #0
    ret

.global hr_r_frame_rec
hr_r_frame_rec:
    stp x29, x30, [sp, #-16]!
    sub sp, sp, #16
    mov w8, w2
    str xzr, [sp]
    str xzr, [sp, #8]
    mov w9, #R_KIND_HR_FRAME
    strb w9, [sp]
    mov w9, #1
    strb w9, [sp, #1]
    strb w0, [sp, #2]
    lsr w9, w0, #8
    strb w9, [sp, #3]
    lsr w9, w0, #16
    strb w9, [sp, #4]
    strb w1, [sp, #5]
    lsr w9, w1, #8
    strb w9, [sp, #6]
    lsr w9, w1, #16
    strb w9, [sp, #7]
    strh w8, [sp, #8]
    mov x0, sp
    mov x1, #16
    mov w2, #ZONE_R
    mov w3, w8
    bl ard2_add
    cbz x0, 9f
    ldr x9, =r_rec_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
9:  add sp, sp, #16
    ldp x29, x30, [sp], #16
    ret

// Build a 16x12 RGB structure frame from nearest 2x2 Bayer blocks of the
// 5MP RAW16 frame, then judge it through the normal structure layer.  This is
// the one-shot 5MP structure route.  hr_sample_structure_rgb is the reusable
// sampling step used by the bounded live structure stream.
.global hr_sample_structure_rgb
hr_sample_structure_rgb:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    ldr x19, =hr_raw16
    ldr x20, =hr_struct_rgb
    mov x21, #0                 // row
hss_row:
    cmp x21, #12
    b.hs hss_judge
    mov x22, #0                 // col
hss_col:
    cmp x22, #16
    b.hs hss_next_row
    mov x9, #162
    mul x23, x22, x9            // x
    mul x24, x21, x9            // y
    mov x9, #HR_RAW16_ROW
    mul x24, x24, x9
    lsl x23, x23, #1
    add x24, x24, x23
    add x9, x19, x24
    ldrh w5, [x9]               // B
    ldrh w6, [x9, #2]           // G1
    ldrh w7, [x9, #HR_RAW16_ROW] // G2
    ldrh w8, [x9, #HR_RAW16_ROW+2] // R
    lsr w5, w5, #2
    lsr w6, w6, #2
    lsr w7, w7, #2
    lsr w8, w8, #2
    add w10, w6, w7
    lsr w10, w10, #1
    lsl x9, x21, #4
    add x9, x9, x22
    mov x11, #3
    mul x9, x9, x11
    add x9, x20, x9
    strb w8, [x9]               // R
    strb w10, [x9, #1]          // G
    strb w5, [x9, #2]           // B
    add x22, x22, #1
    b hss_col
hss_next_row:
    add x21, x21, #1
    b hss_row
hss_judge:
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// One-shot wrapper: sample and send the frame through the full V4 structure
// judgment (units, whole-A, R kind=11).
.global hr_structure_sample
hr_structure_sample:
    stp x29, x30, [sp, #-16]!
    bl hr_sample_structure_rgb
    ldr x0, =hr_struct_rgb
    mov w1, #1
    mov w2, #300
    bl judge_frame_struct
    ldp x29, x30, [sp], #16
    ret

// ---------------------------------------------------------------- reset
// Clear high-resolution state; used by self-tests and before a new stream.
.global hr_clear_state
hr_clear_state:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    ldr x19, =hr_seen
    ldr x20, =HR_BITSET_BYTES
    mov x9, #0
1:  strb wzr, [x19, x9]
    add x9, x9, #1
    cmp x9, x20
    b.lo 1b
    ldr x19, =hr_current
    mov x9, #0
2:  strb wzr, [x19, x9]
    add x9, x9, #1
    cmp x9, x20
    b.lo 2b
    ldr x19, =hr_hits
    ldr x20, =HR_HIT_BYTES
    mov x9, #0
3:  strb wzr, [x19, x9]
    add x9, x9, #1
    cmp x9, x20
    b.lo 3b
    ldr x9, =hr_last_match
    str xzr, [x9]
    ldr x9, =hr_last_gap
    str xzr, [x9]
    ldr x9, =hr_match_n
    str xzr, [x9]
    ldr x9, =hr_gap_n
    str xzr, [x9]
    ldr x9, =hr_frame_n
    str xzr, [x9]
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
