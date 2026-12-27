// Spark Imagine engine v0: I-zone storage and a first W/C + IS/ISNT image slice.
//
// Ontology used here:
//   A   = raw affirmation / ground (the existing raw store; colors are A raws)
//   IS  = an affirmed group index (old multi-target A index, kind 0)
//   ISNT= a negated group index (old multi-target N index, kind 1)
//   C/W = composition/whole material groups over A
//   I   = imagined image objects, stored in zone 9
//
// This first slice deliberately does not claim a full candidate generator or
// reward search.  It proves the object pipeline: A color raws -> C/W palette
// group -> 32x32 I image (4x4 tiles of 8x8 pixels) -> group IS/ISNT indexes ->
// task completion -> I-zone persistence.  Every pixel stores an A raw id.
//
// New names in this file are local aliases; existing 0.2.4 files are not
// globally renamed yet.

.equ ZONE_A_COLOR, 1          // existing F/visual raw zone for 3-byte colors
.equ ZONE_I,       9          // new I image zone
.equ ZONE_EDGE,    10         // reason -> target edges
.equ IMAGINE_W,    32
.equ IMAGINE_H,    32
.equ IMAGINE_TILE, 8
.equ IMAGINE_COLS, 4
.equ IMAGINE_ROWS, 4
.equ IMAGINE_TILES, 16
.equ IMAGINE_PAL_N, 9         // 8 image colors + 1 unused ISNT reason color
.equ IMAGINE_TILE_LEN, 268    // magic 4 + size 4 + tile index 4 + 64 * 4-byte A ids
.equ IMAGINE_ROOT_LEN, 104    // header 40 + 16 * 4-byte tile ids

.equ MIDX_KIND_IS,    0
.equ MIDX_KIND_ISNT,  1
.equ MIDX_KIND_C,     2
.equ MIDX_KIND_W,     3
.equ MIDX_FLAG_REF_INDEX, 2

.equ IMAGINE_ROOT_MAGIC, 0x47414D49   // "IMAG"
.equ IMAGINE_TILE_MAGIC, 0x454C4954   // "TILE"
.equ IM_EDGE_MAX,       128
.equ IM_EDGE_SUPPORT,   1
.equ IM_EDGE_REFUTE,    2
.equ IM_EDGE_GROUND,    3

.section .bss
.align 3
imagine_palette_ids: .skip IMAGINE_PAL_N*4
imagine_tile_ids:    .skip IMAGINE_TILES*4
imagine_pair:        .skip 8
.global imagine_root_id
imagine_root_id:     .skip 8
imagine_c_id:        .skip 8
imagine_w_id:        .skip 8
imagine_root_is:     .skip 8
imagine_isnt_group:  .skip 8
imagine_first_is:    .skip 8
imagine_fwd_n:       .skip 8
imagine_rev_n:       .skip 8
imagine_p4_ok:       .skip 8
imagine_is_n:        .skip 8
imagine_isnt_n:      .skip 8
imagine_task_ok:     .skip 8
imagine_used:        .skip 8*4
imagine_closed_n:    .skip 8
imagine_edge_n:      .skip 8
imagine_edge_reason: .skip IM_EDGE_MAX*4
imagine_edge_target: .skip IM_EDGE_MAX*4
imagine_edge_kind:   .skip IM_EDGE_MAX
imagine_edge_buf:    .skip 16
imagine_edge_list_buf: .skip 1024
imagine_lookup_buf:  .skip 64*4
imagine_tile_buf:    .skip 1024
imagine_root_buf:    .skip 1024

.section .rodata
imagine_palette_rgb:
    .byte 0,0,0            // 0 black
    .byte 255,0,0          // 1 red
    .byte 0,255,0          // 2 green
    .byte 0,0,255          // 3 blue
    .byte 255,255,0        // 4 yellow
    .byte 0,255,255        // 5 cyan
    .byte 255,0,255        // 6 magenta
    .byte 255,255,255      // 7 white
    .byte 128,128,128      // 8 unused gray: ISNT reason

imagine_task_ev: .ascii "IMAG"
imagine_marker:  .ascii "IMAGINE1"

imagine_msg_root:  .asciz "V2 IMAGINE root="
imagine_msg_w:     .asciz " w="
imagine_msg_c:     .asciz " c="
imagine_msg_tiles: .asciz " tiles="
imagine_msg_is:    .asciz " is="
imagine_msg_isnt:  .asciz " isnt="
imagine_msg_task:  .asciz " task="
imagine_msg_gaps:  .asciz " gaps="
imagine_msg_edges: .asciz " edges="
imagine_msg_fwd:   .asciz " fwd="
imagine_msg_rev:   .asciz " rev="
imagine_msg_p4:    .asciz " p4="
imagine_msg_nl:    .asciz "\n"
imagine_msg_loaded:.asciz "V2 IMAGINE loaded"
imagine_msg_loaded_edges: .asciz " edges="
imagine_msg_fail:  .asciz "V2 IMAGINE fail\n"

.section .text
// w0=reason raw id, w1=target raw id, w2=kind -> x0=1/0.
// Each edge is also written as a zone-10 raw record; the in-RAM table is the
// live forward and reverse index used by the engine.
.global im_edge_add
im_edge_add:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    mov w21, w2
    cbz w19, imea_fail
    cbz w20, imea_fail
    cbz w21, imea_fail
    ldr x9, =imagine_edge_n
    ldr w10, [x9]
    mov x11, #0
imea_dup:
    cmp w11, w10
    b.hs imea_new
    ldr x12, =imagine_edge_reason
    ldr w13, [x12, x11, lsl #2]
    cmp w13, w19
    b.ne imea_dup_next
    ldr x12, =imagine_edge_target
    ldr w13, [x12, x11, lsl #2]
    cmp w13, w20
    b.ne imea_dup_next
    ldr x12, =imagine_edge_kind
    ldrb w13, [x12, x11]
    cmp w13, w21
    b.eq imea_ok
imea_dup_next:
    add x11, x11, #1
    b imea_dup
imea_new:
    cmp w10, #IM_EDGE_MAX
    b.hs imea_fail
    ldr x9, =imagine_edge_buf
    str w19, [x9]
    str w20, [x9, #4]
    str w21, [x9, #8]
    mov x0, x9
    mov x1, #12
    mov w2, #ZONE_EDGE
    mov w3, #0
    bl ard2_add
    cbz x0, imea_fail
    ldr x9, =imagine_edge_n
    ldr w10, [x9]
    ldr x11, =imagine_edge_reason
    str w19, [x11, x10, lsl #2]
    ldr x11, =imagine_edge_target
    str w20, [x11, x10, lsl #2]
    ldr x11, =imagine_edge_kind
    strb w21, [x11, x10]
    add x10, x10, #1
    str x10, [x9]
imea_ok:
    mov x0, #1
    b imea_out
imea_fail:
    mov x0, #0
imea_out:
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=reason, x1=out target ids, w2=max -> w0=count.
im_edge_targets_for_reason:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov w19, w0
    mov x20, x1
    mov w21, w2
    ldr x9, =imagine_edge_n
    ldr w10, [x9]
    mov x11, #0
    mov x12, #0
imetfr_loop:
    cmp w11, w10
    b.hs imetfr_done
    cmp w12, w21
    b.hs imetfr_done
    ldr x9, =imagine_edge_reason
    ldr w13, [x9, x11, lsl #2]
    cmp w13, w19
    b.ne imetfr_next
    ldr x9, =imagine_edge_target
    ldr w13, [x9, x11, lsl #2]
    str w13, [x20, x12, lsl #2]
    add x12, x12, #1
imetfr_next:
    add x11, x11, #1
    b imetfr_loop
imetfr_done:
    mov x0, x12
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=target, x1=out reason ids, w2=max -> w0=count.
im_edge_reasons_for_target:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov w19, w0
    mov x20, x1
    mov w21, w2
    ldr x9, =imagine_edge_n
    ldr w10, [x9]
    mov x11, #0
    mov x12, #0
imert_loop:
    cmp w11, w10
    b.hs imert_done
    cmp w12, w21
    b.hs imert_done
    ldr x9, =imagine_edge_target
    ldr w13, [x9, x11, lsl #2]
    cmp w13, w19
    b.ne imert_next
    ldr x9, =imagine_edge_reason
    ldr w13, [x9, x11, lsl #2]
    str w13, [x20, x12, lsl #2]
    add x12, x12, #1
imert_next:
    add x11, x11, #1
    b imert_loop
imert_done:
    mov x0, x12
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=tile index -> w0=chosen color index.  Prefer an open-gap color; fall
// back to the first color used fewer than twice.  It does not mutate state.
imagine_choose_color:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    mov w20, #0
imcc_gap_loop:
    cmp w20, #8
    b.hs imcc_use_loop_start
    ldr x9, =imagine_used
    ldr w10, [x9, x20, lsl #2]
    cmp w10, #2
    b.hs imcc_gap_next
    ldr x9, =imagine_palette_ids
    ldr w0, [x9, x20, lsl #2]
    bl idx_gap_of
    cbnz w0, imcc_found
imcc_gap_next:
    add w20, w20, #1
    b imcc_gap_loop
imcc_use_loop_start:
    mov w20, #0
imcc_use_loop:
    cmp w20, #8
    b.hs imcc_fallback
    ldr x9, =imagine_used
    ldr w10, [x9, x20, lsl #2]
    cmp w10, #2
    b.lo imcc_found
    add w20, w20, #1
    b imcc_use_loop
imcc_fallback:
    mov w20, #0
imcc_found:
    mov w0, w20
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

.global imagine_demo
imagine_demo:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!

    ldr x9, =imagine_is_n
    str wzr, [x9]
    ldr x9, =imagine_isnt_n
    str wzr, [x9]
    ldr x9, =imagine_task_ok
    str wzr, [x9]
    ldr x9, =imagine_edge_n
    str wzr, [x9]
    ldr x9, =imagine_closed_n
    str wzr, [x9]
    ldr x9, =imagine_p4_ok
    str wzr, [x9]
    ldr x9, =imagine_used
    mov x10, #0
    mov x11, #8
im_used_zero:
    str w10, [x9], #4
    subs x11, x11, #1
    b.ne im_used_zero

    // The I layer lives in the persistent raw store; first boot formats it.
    // If a method/action caller already initialized the disk-backed store,
    // do not reset the cache: the pending method/behavior records and gap
    // flags must survive this call.
    ldr x9, =ard_store_disk
    ldr w10, [x9]
    cbnz w10, im_disk_ready
    bl arddisk_init
    cbz x0, im_fail
im_disk_ready:

    // One completed image is enough for this demo.  Do not add another
    // identical image/task/gap set on every boot.
    ldr x0, =imagine_marker
    mov x1, #8
    mov w2, #ZONE_I
    mov w3, #0
    bl ard2_find
    cbz x0, im_new_image
    // Existing image: marker label -> root id; root label -> edge-list id.
    // Load the persisted reason edges back into the live RAM edge index.
    mov w19, w0
    mov w0, w19
    bl ard_get_label
    mov w20, w0
    cbz w20, im_loaded_only
    mov w0, w20
    bl ard_get_label
    mov w21, w0
    cbz w21, im_loaded_only
    mov w0, w21
    ldr x1, =imagine_edge_list_buf
    bl ard_copy_payload
    cbz x0, im_loaded_only
    ldr x9, =imagine_edge_list_buf
    ldr w10, [x9]
    cmp w10, #IM_EDGE_MAX
    b.hi im_loaded_only
    mov x11, #0
    add x12, x9, #4
    ldr x13, =imagine_edge_reason
    ldr x14, =imagine_edge_target
    ldr x15, =imagine_edge_kind
im_load_edges:
    cmp w11, w10
    b.hs im_load_edges_done
    ldr w16, [x12]
    str w16, [x13, x11, lsl #2]
    ldr w16, [x12, #4]
    str w16, [x14, x11, lsl #2]
    ldr w16, [x12, #8]
    strb w16, [x15, x11]
    add x12, x12, #12
    add x11, x11, #1
    b im_load_edges
im_load_edges_done:
    ldr x9, =imagine_edge_n
    str w10, [x9]
im_loaded_only:
    ldr x0, =imagine_msg_loaded
    bl puts
    ldr x0, =imagine_msg_loaded_edges
    bl puts
    ldr x9, =imagine_edge_n
    ldr w0, [x9]
    bl putu
    ldr x0, =imagine_msg_nl
    bl puts
    mov x0, #1
    b im_out

im_new_image:
    // Open a tiny image task.  Completion evidence is the image magic.
    mov w0, #0xA1
    ldr x1, =imagine_task_ev
    mov x2, #4
    bl task_open
    cbz x0, im_fail

    // Create 9 A color raws (3-byte RGB payloads, existing visual zone).
    ldr x19, =imagine_palette_rgb
    ldr x20, =imagine_palette_ids
    mov w21, #0
im_pal_loop:
    mov x0, x19
    mov x1, #3
    mov w2, #ZONE_A_COLOR
    mov w3, #0
    bl ard2_add
    cbz x0, im_fail
    str w0, [x20, x21, lsl #2]
    add x19, x19, #3
    add w21, w21, #1
    cmp w21, #IMAGINE_PAL_N
    b.lo im_pal_loop

    // C: the palette is a material group; W: the same members as a whole.
    mov w0, #MIDX_KIND_C
    mov w1, #0
    ldr x2, =imagine_palette_ids
    mov w3, #IMAGINE_PAL_N
    mov w4, #0
    mov w5, #0
    bl midx_add
    cbz x0, im_fail
    ldr x9, =imagine_c_id
    str w0, [x9]
    ldr x9, =imagine_c_id
    ldr w1, [x9]
    mov w0, #MIDX_KIND_W
    ldr x2, =imagine_palette_ids
    mov w3, #IMAGINE_PAL_N
    mov w4, #0
    mov w5, #MIDX_FLAG_REF_INDEX
    bl midx_add
    cbz x0, im_fail
    ldr x9, =imagine_w_id
    str w0, [x9]

    // A -> C grounding edges and C -> W (whole) edge.
    mov w21, #0
im_ac_edges:
    ldr x9, =imagine_palette_ids
    ldr w0, [x9, x21, lsl #2]
    ldr x9, =imagine_c_id
    ldr w1, [x9]
    mov w2, #IM_EDGE_GROUND
    bl im_edge_add
    cbz x0, im_fail
    add w21, w21, #1
    cmp w21, #IMAGINE_PAL_N
    b.lo im_ac_edges
    ldr x9, =imagine_c_id
    ldr w0, [x9]
    ldr x9, =imagine_w_id
    ldr w1, [x9]
    mov w2, #IM_EDGE_GROUND
    bl im_edge_add
    cbz x0, im_fail

    // Open one coverage gap on each used A color.  The candidate loop below
    // prefers colors whose gap is still open and closes it by re-judging the
    // color A raw (the normal gap-close +1 reward path).
    mov w21, #0
im_open_gaps:
    ldr x9, =imagine_palette_ids
    ldr w0, [x9, x21, lsl #2]
    bl gap_open
    add w21, w21, #1
    cmp w21, #8
    b.lo im_open_gaps

    // Build 16 8x8 tiles.  Choose each color through the candidate loop;
    // each of the 64 pixels stores the A raw id of that color.
    mov w21, #0
im_tile_loop:
    ldr x9, =imagine_tile_buf
    ldr w10, =IMAGINE_TILE_MAGIC
    str w10, [x9]
    mov w10, #IMAGINE_TILE
    str w10, [x9, #4]
    str w21, [x9, #8]
    mov w0, w21
    bl imagine_choose_color
    mov w22, w0
    // If this color has an open gap, close it through the ordinary A/N
    // judgment path with a new observation time (t=1).
    ldr x9, =imagine_palette_ids
    ldr w0, [x9, x22, lsl #2]
    bl idx_gap_of
    cbz w0, im_after_gap_close
    ldr x9, =imagine_palette_rgb
    mov w10, w22
    add w10, w10, w10, lsl #1     // color index * 3
    add x0, x9, x10
    mov x1, #3
    mov w2, #ZONE_A_COLOR
    mov w3, #1
    bl ard_judge
    ldr x9, =imagine_closed_n
    ldr w10, [x9]
    add w10, w10, #1
    str w10, [x9]
im_after_gap_close:
    ldr x9, =imagine_used
    ldr w10, [x9, x22, lsl #2]
    add w10, w10, #1
    str w10, [x9, x22, lsl #2]
    ldr x9, =imagine_palette_ids
    ldr w23, [x9, x22, lsl #2]
    ldr x9, =imagine_tile_buf
    add x9, x9, #12
    mov x11, #0
im_tile_fill:
    str w23, [x9, x11, lsl #2]
    add x11, x11, #1
    cmp x11, #64
    b.lo im_tile_fill
    ldr x0, =imagine_tile_buf
    mov x1, #IMAGINE_TILE_LEN
    mov w2, #ZONE_I
    mov w3, #0
    bl ard2_add
    cbz x0, im_fail
    ldr x9, =imagine_tile_ids
    str w0, [x9, x21, lsl #2]
    add w21, w21, #1
    cmp w21, #IMAGINE_TILES
    b.lo im_tile_loop

    // Root I record: dimensions, C/W references, and the tile id array.
    ldr x9, =imagine_root_buf
    ldr w10, =IMAGINE_ROOT_MAGIC
    str w10, [x9]
    mov w10, #1
    str w10, [x9, #4]
    mov w10, #IMAGINE_W
    str w10, [x9, #8]
    mov w10, #IMAGINE_H
    str w10, [x9, #12]
    mov w10, #IMAGINE_TILE
    str w10, [x9, #16]
    mov w10, #IMAGINE_TILES
    str w10, [x9, #20]
    ldr x11, =imagine_c_id
    ldr w10, [x11]
    str w10, [x9, #24]
    ldr x11, =imagine_w_id
    ldr w10, [x11]
    str w10, [x9, #28]
    mov w10, #IMAGINE_PAL_N
    str w10, [x9, #32]
    str wzr, [x9, #36]
    ldr x11, =imagine_tile_ids
    add x9, x9, #40
    mov x12, #0
im_root_tiles:
    ldr w13, [x11, x12, lsl #2]
    str w13, [x9, x12, lsl #2]
    add x12, x12, #1
    cmp x12, #IMAGINE_TILES
    b.lo im_root_tiles
    ldr x0, =imagine_root_buf
    mov x1, #IMAGINE_ROOT_LEN
    mov w2, #ZONE_I
    mov w3, #0
    bl ard2_add
    cbz x0, im_fail
    ldr x9, =imagine_root_id
    str w0, [x9]

    // IS groups: each used color is an IS owner over its two tiles.
    mov w21, #0
im_is_loop:
    ldr x9, =imagine_tile_ids
    ldr w10, [x9, x21, lsl #2]
    ldr x11, =imagine_pair
    str w10, [x11]
    add w12, w21, #8
    ldr w10, [x9, x12, lsl #2]
    str w10, [x11, #4]
    ldr x9, =imagine_palette_ids
    ldr w1, [x9, x21, lsl #2]      // reason/reference: A color raw
    mov w0, #MIDX_KIND_IS
    ldr x2, =imagine_pair
    mov w3, #2
    mov w4, #0
    mov w5, #0
    bl midx_add
    cbz x0, im_fail
    mov w24, w0
    cbnz w21, im_is_not_first
    ldr x9, =imagine_first_is
    str w24, [x9]
im_is_not_first:
    // Explicit reason edges: A color grounds the IS group; the IS group
    // supports its two I tile targets.
    ldr x9, =imagine_palette_ids
    ldr w0, [x9, x21, lsl #2]
    mov w1, w24
    mov w2, #IM_EDGE_GROUND
    bl im_edge_add
    cbz x0, im_fail
    mov w0, w24
    ldr x9, =imagine_pair
    ldr w1, [x9]
    mov w2, #IM_EDGE_SUPPORT
    bl im_edge_add
    cbz x0, im_fail
    mov w0, w24
    ldr x9, =imagine_pair
    ldr w1, [x9, #4]
    mov w2, #IM_EDGE_SUPPORT
    bl im_edge_add
    cbz x0, im_fail
    ldr x9, =imagine_is_n
    ldr w10, [x9]
    add w10, w10, #1
    str w10, [x9]
    add w21, w21, #1
    cmp w21, #8
    b.lo im_is_loop

    // The root I object is IS the C/W palette whole.
    mov w0, #MIDX_KIND_IS
    ldr x9, =imagine_w_id
    ldr w1, [x9]
    ldr x2, =imagine_root_id
    mov w3, #1
    mov w4, #0
    mov w5, #0
    bl midx_add
    cbz x0, im_fail
    mov w24, w0
    ldr x9, =imagine_w_id
    ldr w0, [x9]
    mov w1, w24
    mov w2, #IM_EDGE_GROUND
    bl im_edge_add
    cbz x0, im_fail
    mov w0, w24
    ldr x9, =imagine_root_id
    ldr w1, [x9]
    mov w2, #IM_EDGE_SUPPORT
    bl im_edge_add
    cbz x0, im_fail
    ldr x9, =imagine_is_n
    ldr w10, [x9]
    add w10, w10, #1
    str w10, [x9]

    // ISNT group: every tile exists and is not the unused gray palette color.
    mov w0, #MIDX_KIND_ISNT
    ldr x9, =imagine_palette_ids
    ldr w1, [x9, #(IMAGINE_PAL_N-1)*4]
    ldr x2, =imagine_tile_ids
    mov w3, #IMAGINE_TILES
    mov w4, #0
    mov w5, #0
    bl midx_add
    cbz x0, im_fail
    mov w24, w0
    ldr x9, =imagine_palette_ids
    ldr w0, [x9, #(IMAGINE_PAL_N-1)*4]
    mov w1, w24
    mov w2, #IM_EDGE_GROUND
    bl im_edge_add
    cbz x0, im_fail
    mov w21, #0
im_isnt_edges:
    mov w0, w24
    ldr x9, =imagine_tile_ids
    ldr w1, [x9, x21, lsl #2]
    mov w2, #IM_EDGE_REFUTE
    bl im_edge_add
    cbz x0, im_fail
    add w21, w21, #1
    cmp w21, #IMAGINE_TILES
    b.lo im_isnt_edges
    ldr x9, =imagine_isnt_group
    str w24, [x9]
    ldr x9, =imagine_isnt_n
    mov w10, #1
    str w10, [x9]

    // P4 candidate conflict: keep the actual tile-0 color claim, add a
    // conflicting candidate claim (tile 0 is color 1), then resolve the
    // contradiction by denying the candidate claim.  This is the two-existing-
    // claims side of P4; no object is deleted.
    mov w0, #MIDX_KIND_IS
    ldr x9, =imagine_palette_ids
    ldr w1, [x9, #4]                 // color 1 A raw
    ldr x9, =imagine_tile_ids
    ldr w10, [x9]
    ldr x2, =imagine_pair
    str w10, [x2]
    mov w3, #1
    mov w4, #0
    mov w5, #0
    bl midx_add
    cbz x0, im_fail
    mov w24, w0                      // rejected candidate IS group
    ldr x9, =imagine_palette_ids
    ldr w0, [x9, #4]
    mov w1, w24
    mov w2, #IM_EDGE_GROUND
    bl im_edge_add
    cbz x0, im_fail
    mov w0, w24
    ldr x9, =imagine_tile_ids
    ldr w1, [x9]
    mov w2, #IM_EDGE_SUPPORT
    bl im_edge_add
    cbz x0, im_fail
    ldr x9, =imagine_is_n
    ldr w10, [x9]
    add w10, w10, #1
    str w10, [x9]

    mov w0, #4                       // P4 contradiction
    mov w1, #1
    bl prob_open
    cmp w0, #0
    b.lt im_fail
    mov w22, w0                      // P4 problem id
    // The candidate IS group is denied; it remains as an object/history.
    mov w0, #MIDX_KIND_ISNT
    ldr x9, =imagine_first_is
    ldr w1, [x9]                     // accepted/tile-0 IS reason
    ldr x2, =imagine_pair
    str w24, [x2]
    mov w3, #1
    mov w4, #0
    mov w5, #0
    bl midx_add
    cbz x0, im_fail
    mov w23, w0                      // denial group over candidate IS
    ldr x9, =imagine_first_is
    ldr w0, [x9]
    mov w1, w23
    mov w2, #IM_EDGE_GROUND
    bl im_edge_add
    cbz x0, im_fail
    mov w0, w23
    mov w1, w24
    mov w2, #IM_EDGE_REFUTE
    bl im_edge_add
    cbz x0, im_fail
    ldr x9, =imagine_isnt_n
    ldr w10, [x9]
    add w10, w10, #1
    str w10, [x9]
    mov w0, w22
    mov w1, #1
    bl prob_close
    ldr x9, =imagine_p4_ok
    mov w10, #1
    str w10, [x9]

    // Verify the reverse index: tile 0 is supported/refuted by existing
    // reason records, not by scanning the raw store at query time.
    ldr x9, =imagine_tile_ids
    ldr w0, [x9]
    ldr x1, =imagine_lookup_buf
    mov w2, #64
    bl im_edge_reasons_for_target
    ldr x9, =imagine_rev_n
    str w0, [x9]
    ldr x9, =imagine_first_is
    ldr w0, [x9]
    ldr x1, =imagine_lookup_buf
    mov w2, #64
    bl im_edge_targets_for_reason
    ldr x9, =imagine_fwd_n
    str w0, [x9]

    // Persist the complete edge list as one raw record.  Root label points
    // to it; on a later boot the marker -> root -> edge-list labels restore
    // the RAM forward/reverse edge index without scanning the raw store.
    ldr x9, =imagine_edge_list_buf
    ldr x10, =imagine_edge_n
    ldr w10, [x10]
    str w10, [x9]
    mov x11, #0
    add x12, x9, #4
    ldr x13, =imagine_edge_reason
    ldr x14, =imagine_edge_target
    ldr x15, =imagine_edge_kind
im_pack_edges:
    cmp w11, w10
    b.hs im_pack_done
    ldr w16, [x13, x11, lsl #2]
    str w16, [x12]
    ldr w16, [x14, x11, lsl #2]
    str w16, [x12, #4]
    ldrb w16, [x15, x11]
    str w16, [x12, #8]
    add x12, x12, #12
    add x11, x11, #1
    b im_pack_edges
im_pack_done:
    ldr x0, =imagine_edge_list_buf
    ldr w10, =imagine_edge_n
    ldr w10, [x10]
    mov x1, #12
    mul x1, x1, x10
    add x1, x1, #4
    mov w2, #ZONE_EDGE
    mov w3, #0
    bl ard2_add
    cbz x0, im_fail
    mov w24, w0
    ldr x9, =imagine_root_id
    ldr w0, [x9]
    mov w1, w24
    bl ard_set_label
    cbz x0, im_fail

    // Task completion is the reward hook for this first slice.
    mov w0, #0xA1
    ldr x1, =imagine_task_ev
    mov x2, #4
    bl task_submit
    ldr x9, =imagine_task_ok
    str w0, [x9]

    // Mark this image as built so a later boot does not add a duplicate
    // task/gap/image set to the same persistent store.
    ldr x0, =imagine_marker
    mov x1, #8
    mov w2, #ZONE_I
    mov w3, #0
    bl ard2_add
    cbz x0, im_fail
    mov w24, w0
    ldr x9, =imagine_root_id
    ldr w1, [x9]
    mov w0, w24
    bl ard_set_label
    cbz x0, im_fail

    // Persist raw I records, reverse/IS indexes and the reward ledger.
    bl storage_save_reward
    cbz x0, im_fail

    ldr x0, =imagine_msg_root
    bl puts
    ldr x9, =imagine_root_id
    ldr w0, [x9]
    bl putu
    ldr x0, =imagine_msg_w
    bl puts
    ldr x9, =imagine_w_id
    ldr w0, [x9]
    bl putu
    ldr x0, =imagine_msg_c
    bl puts
    ldr x9, =imagine_c_id
    ldr w0, [x9]
    bl putu
    ldr x0, =imagine_msg_tiles
    bl puts
    mov w0, #IMAGINE_TILES
    bl putu
    ldr x0, =imagine_msg_is
    bl puts
    ldr x9, =imagine_is_n
    ldr w0, [x9]
    bl putu
    ldr x0, =imagine_msg_isnt
    bl puts
    ldr x9, =imagine_isnt_n
    ldr w0, [x9]
    bl putu
    ldr x0, =imagine_msg_task
    bl puts
    ldr x9, =imagine_task_ok
    ldr w0, [x9]
    bl putu
    ldr x0, =imagine_msg_gaps
    bl puts
    ldr x9, =imagine_closed_n
    ldr w0, [x9]
    bl putu
    ldr x0, =imagine_msg_edges
    bl puts
    ldr x9, =imagine_edge_n
    ldr w0, [x9]
    bl putu
    ldr x0, =imagine_msg_fwd
    bl puts
    ldr x9, =imagine_fwd_n
    ldr w0, [x9]
    bl putu
    ldr x0, =imagine_msg_rev
    bl puts
    ldr x9, =imagine_rev_n
    ldr w0, [x9]
    bl putu
    ldr x0, =imagine_msg_p4
    bl puts
    ldr x9, =imagine_p4_ok
    ldr w0, [x9]
    bl putu
    ldr x0, =imagine_msg_nl
    bl puts
    mov x0, #1
    b im_out

im_fail:
    ldr x0, =imagine_msg_fail
    bl puts
    mov x0, #0
im_out:
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

