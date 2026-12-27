// tpl.S — learned ROI template store (v1: individual records + index table).
//
// Each learned template is a 244-byte zone-12 record: hash label, semantic
// name, observation/success/fail counts, support ROI-root id, retired flag,
// and a 192-byte running-average prototype.  A small table record holds the
// current template raw ids; a fixed marker's label points at the latest table.
// Up to 32 slots are supported.  Templates become usable after TPL_CONF_MIN
// observations, are updated only after a winning P4, and are retired after
// repeated failures.

.equ ZONE_TPL,          12
.equ TPL_MAX,           32
.equ TPL_PROTO,         192
.equ TPL_NAME_MAX,      16
.equ TPL_REC_LEN,       244
.equ TPL_TABLE_LEN,     140
.equ TPL_REC_MAGIC,     0x4C504D54       // "TMPL"
.equ TPL_TABLE_MAGIC,   0x544C5054       // "TPLT"
.equ TPL_CONF_MIN,      2

.equ TPL_REC_LABEL,     8
.equ TPL_REC_COUNT,     12
.equ TPL_REC_SUCCESS,   16
.equ TPL_REC_FAIL,      20
.equ TPL_REC_SUPPORT,   24
.equ TPL_REC_RETIRED,   28
.equ TPL_REC_NAMELEN,   32
.equ TPL_REC_NAME,      36
.equ TPL_REC_PROTO,     52

.section .bss
.align 3
tpl_n:          .skip 4
tpl_label:      .skip TPL_MAX*4
tpl_count:      .skip TPL_MAX*4
tpl_success:    .skip TPL_MAX*4
tpl_fail:       .skip TPL_MAX*4
tpl_support:    .skip TPL_MAX*4
tpl_retired:    .skip TPL_MAX*4
tpl_namelen:    .skip TPL_MAX*4
tpl_name:       .skip TPL_MAX*TPL_NAME_MAX
tpl_proto:      .skip TPL_MAX*TPL_PROTO
tpl_ids:        .skip TPL_MAX*4
tpl_table_buf:  .skip 1024
tpl_rec_buf:    .skip 1024

.section .rodata
tpl_marker_data: .ascii "TPLINK1"
tpl_msg_n: .asciz "V2 TPL n="
tpl_msg_elig: .asciz " eligible="
tpl_msg_slot: .asciz "V2 TPL slot="
tpl_msg_name: .asciz " name="
tpl_msg_label: .asciz " label="
tpl_msg_count: .asciz " count="
tpl_msg_succ: .asciz " success="
tpl_msg_fail: .asciz " fail="
tpl_msg_ret: .asciz " retired="
tpl_msg_elig2: .asciz " eligible="
tpl_msg_nl: .asciz "\n"

.section .text
// Load the latest table through the fixed marker's label.
.global tpl_init
tpl_init:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    ldr x9, =tpl_n
    str wzr, [x9]
    ldr x0, =tpl_marker_data
    mov x1, #8
    mov w2, #ZONE_TPL
    mov w3, #0
    bl ard2_find
    cbz x0, ti_fail
    mov w19, w0
    mov w0, w19
    bl ard_get_label
    cbz w0, ti_fail
    mov w20, w0                 // table id
    mov w0, w20
    ldr x1, =tpl_table_buf
    bl ard_copy_payload
    cbz x0, ti_fail
    ldr x21, =tpl_table_buf
    ldr w10, [x21]
    ldr w11, =TPL_TABLE_MAGIC
    cmp w10, w11
    b.ne ti_fail
    ldr w10, [x21, #4]
    cmp w10, #1
    b.ne ti_fail
    ldr w10, [x21, #8]
    cmp w10, #TPL_MAX
    b.hi ti_fail
    ldr x9, =tpl_n
    str w10, [x9]
    mov x22, #0                 // slot
ti_loop:
    ldr x9, =tpl_n
    ldr w10, [x9]
    cmp w22, w10
    b.hs ti_ok
    mov x9, #4
    mul x11, x22, x9
    add x11, x11, #12
    add x11, x21, x11
    ldr w0, [x11]               // template raw id
    cbz w0, ti_fail
    ldr x1, =tpl_rec_buf
    bl ard_copy_payload
    cbz x0, ti_fail
    ldr x23, =tpl_rec_buf
    ldr w10, [x23]
    ldr w11, =TPL_REC_MAGIC
    cmp w10, w11
    b.ne ti_fail
    ldr w10, [x23, #4]
    cmp w10, #1
    b.ne ti_fail
    ldr w10, [x23, #TPL_REC_LABEL]
    ldr x9, =tpl_label
    str w10, [x9, x22, lsl #2]
    ldr w10, [x23, #TPL_REC_COUNT]
    ldr x9, =tpl_count
    str w10, [x9, x22, lsl #2]
    ldr w10, [x23, #TPL_REC_SUCCESS]
    ldr x9, =tpl_success
    str w10, [x9, x22, lsl #2]
    ldr w10, [x23, #TPL_REC_FAIL]
    ldr x9, =tpl_fail
    str w10, [x9, x22, lsl #2]
    ldr w10, [x23, #TPL_REC_SUPPORT]
    ldr x9, =tpl_support
    str w10, [x9, x22, lsl #2]
    ldr w10, [x23, #TPL_REC_RETIRED]
    ldr x9, =tpl_retired
    str w10, [x9, x22, lsl #2]
    ldr w10, [x23, #TPL_REC_NAMELEN]
    ldr x9, =tpl_namelen
    str w10, [x9, x22, lsl #2]
    mov x9, #TPL_NAME_MAX
    mul x9, x22, x9
    ldr x10, =tpl_name
    add x10, x10, x9
    add x11, x23, #TPL_REC_NAME
    mov x12, #0
ti_name:
    ldrb w13, [x11, x12]
    strb w13, [x10, x12]
    add x12, x12, #1
    cmp x12, #TPL_NAME_MAX
    b.lo ti_name
    mov x9, #TPL_PROTO
    mul x9, x22, x9
    ldr x10, =tpl_proto
    add x10, x10, x9
    add x11, x23, #TPL_REC_PROTO
    mov x12, #0
ti_proto:
    ldr x13, [x11, x12]
    str x13, [x10, x12]
    add x12, x12, #8
    cmp x12, #TPL_PROTO
    b.lo ti_proto
    add x22, x22, #1
    b ti_loop
ti_ok:
    mov x0, #1
    b ti_out
ti_fail:
    mov x0, #0
ti_out:
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Persist all current slots: new template records, then a new table record and
// marker label.  Old table/template records remain as history.
tpl_save:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    ldr x9, =tpl_n
    ldr w19, [x9]
    mov x20, #0                 // slot
ts_slot:
    cmp w20, w19
    b.hs ts_table
    ldr x23, =tpl_rec_buf
    mov x9, #0
    mov x10, #(TPL_REC_LEN/8)
1:  str xzr, [x23, x9]
    add x9, x9, #8
    sub x10, x10, #1
    cbnz x10, 1b
    ldr w10, =TPL_REC_MAGIC
    str w10, [x23]
    mov w10, #1
    str w10, [x23, #4]
    ldr x9, =tpl_label
    ldr w10, [x9, x20, lsl #2]
    str w10, [x23, #TPL_REC_LABEL]
    ldr x9, =tpl_count
    ldr w10, [x9, x20, lsl #2]
    str w10, [x23, #TPL_REC_COUNT]
    ldr x9, =tpl_success
    ldr w10, [x9, x20, lsl #2]
    str w10, [x23, #TPL_REC_SUCCESS]
    ldr x9, =tpl_fail
    ldr w10, [x9, x20, lsl #2]
    str w10, [x23, #TPL_REC_FAIL]
    ldr x9, =tpl_support
    ldr w10, [x9, x20, lsl #2]
    str w10, [x23, #TPL_REC_SUPPORT]
    ldr x9, =tpl_retired
    ldr w10, [x9, x20, lsl #2]
    str w10, [x23, #TPL_REC_RETIRED]
    ldr x9, =tpl_namelen
    ldr w10, [x9, x20, lsl #2]
    str w10, [x23, #TPL_REC_NAMELEN]
    mov x9, #TPL_NAME_MAX
    mul x9, x20, x9
    ldr x10, =tpl_name
    add x10, x10, x9
    add x11, x23, #TPL_REC_NAME
    mov x12, #0
2:  ldrb w13, [x10, x12]
    strb w13, [x11, x12]
    add x12, x12, #1
    cmp x12, #TPL_NAME_MAX
    b.lo 2b
    mov x9, #TPL_PROTO
    mul x9, x20, x9
    ldr x10, =tpl_proto
    add x10, x10, x9
    add x11, x23, #TPL_REC_PROTO
    mov x12, #0
3:  ldr x13, [x10, x12]
    str x13, [x11, x12]
    add x12, x12, #8
    cmp x12, #TPL_PROTO
    b.lo 3b
    mov x0, x23
    mov x1, #TPL_REC_LEN
    mov w2, #ZONE_TPL
    mov w3, #0
    bl ard2_add
    cbz w0, ts_fail
    mov w21, w0
    ldr x9, =tpl_ids
    str w21, [x9, x20, lsl #2]
    mov w0, #0
    mov w1, w21
    mov w2, #0
    mov w3, #0
    bl idx_add
    ldr x9, =tpl_support
    ldr w1, [x9, x20, lsl #2]
    cbz w1, ts_slot_next
    mov w0, w21
    mov w2, #3
    bl im_edge_add
ts_slot_next:
    add x20, x20, #1
    b ts_slot
ts_table:
    ldr x23, =tpl_table_buf
    ldr w10, =TPL_TABLE_MAGIC
    str w10, [x23]
    mov w10, #1
    str w10, [x23, #4]
    str w19, [x23, #8]
    mov x20, #0
ts_table_ids:
    cmp w20, w19
    b.hs ts_table_add
    ldr x9, =tpl_ids
    ldr w10, [x9, x20, lsl #2]
    add x11, x23, #12
    str w10, [x11, x20, lsl #2]
    add x20, x20, #1
    b ts_table_ids
ts_table_add:
    mov x0, x23
    mov x1, #12
    mov x2, #4
    mul x2, x19, x2
    add x1, x1, x2
    mov w2, #ZONE_TPL
    mov w3, #0
    bl ard2_add
    cbz w0, ts_fail
    mov w21, w0                 // table id
    ldr x0, =tpl_marker_data
    mov x1, #8
    mov w2, #ZONE_TPL
    mov w3, #0
    bl ard2_find
    cbnz w0, ts_marker
    ldr x0, =tpl_marker_data
    mov x1, #8
    mov w2, #ZONE_TPL
    mov w3, #0
    bl ard2_add
    cbz w0, ts_fail
ts_marker:
    mov w22, w0
    mov w0, w22
    mov w1, w21
    bl ard_set_label
    cbz w0, ts_fail
    mov x0, #1
    b ts_out
ts_fail:
    mov x0, #0
ts_out:
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Find a slot for a label; returns w0=slot or -1.  Does not allocate.
tpl_find:
    ldr x9, =tpl_n
    ldr w10, [x9]
    mov w11, #0
1:  cmp w11, w10
    b.hs 8f
    ldr x9, =tpl_label
    ldr w12, [x9, x11, lsl #2]
    cmp w12, w0
    b.eq 9f
    add w11, w11, #1
    b 1b
8:  mov w0, #-1
    ret
9:  mov w0, w11
    ret

// w0=label, w1=support raw id, x2=192-byte evidence, x3=name ptr, w4=name len.
.global tpl_learn
tpl_learn:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    mov x21, x2
    mov x22, x3
    mov w23, w4
    bl tpl_find
    cmp w0, #-1
    b.ne tl_have
    // New slot, else evict retired/min-count slot.
    ldr x9, =tpl_n
    ldr w10, [x9]
    mov w11, #0
tl_empty:
    cmp w11, w10
    b.hs tl_evict
    ldr x9, =tpl_count
    ldr w12, [x9, x11, lsl #2]
    cbz w12, tl_use
    add w11, w11, #1
    b tl_empty
tl_evict:
    // Prefer a retired slot if one exists.
    mov w12, #0
tl_scan:
    cmp w12, w10
    b.hs tl_min_start
    ldr x9, =tpl_retired
    ldr w13, [x9, x12, lsl #2]
    cbz w13, tl_scan_next
    mov w11, w12
    b tl_use
tl_scan_next:
    add w12, w12, #1
    b tl_scan
tl_min_start:
    // Otherwise replace the least-observed slot.
    mov w11, #0
    mov w12, #1
    ldr x9, =tpl_count
    ldr w13, [x9]
tl_min_loop:
    cmp w12, w10
    b.hs tl_use
    ldr w14, [x9, x12, lsl #2]
    cmp w14, w13
    b.hs tl_min_next
    mov w13, w14
    mov w11, w12
tl_min_next:
    add w12, w12, #1
    b tl_min_loop
tl_have:
    mov w11, w0
    b tl_set_fields
tl_use:
    // If this is an empty slot, extend n; otherwise reset the evicted slot.
    ldr x9, =tpl_n
    ldr w10, [x9]
    cmp w11, w10
    b.lo tl_evict_reset
    add w10, w10, #1
    str w10, [x9]
    b tl_set_fields
tl_evict_reset:
    ldr x9, =tpl_count
    str wzr, [x9, x11, lsl #2]
    ldr x9, =tpl_success
    str wzr, [x9, x11, lsl #2]
    ldr x9, =tpl_fail
    str wzr, [x9, x11, lsl #2]
tl_set_fields:
    ldr x9, =tpl_label
    str w19, [x9, x11, lsl #2]
    ldr x9, =tpl_support
    str w20, [x9, x11, lsl #2]
    ldr x9, =tpl_retired
    str wzr, [x9, x11, lsl #2]
    // Copy name, bounded to TPL_NAME_MAX.
    mov x9, #TPL_NAME_MAX
    mul x9, x11, x9
    ldr x10, =tpl_name
    add x10, x10, x9
    mov x12, #0
    mov w13, w23
    cmp w13, #TPL_NAME_MAX
    b.le tl_name_len_ok
    mov w13, #TPL_NAME_MAX
tl_name_len_ok:
    ldr x9, =tpl_namelen
    str w13, [x9, x11, lsl #2]
tl_name_loop:
    cmp w12, w13
    b.hs tl_name_zero
    ldrb w14, [x22, x12]
    strb w14, [x10, x12]
    add x12, x12, #1
    b tl_name_loop
tl_name_zero:
    cmp x12, #TPL_NAME_MAX
    b.hs tl_name_done
    strb wzr, [x10, x12]
    add x12, x12, #1
    b tl_name_zero
tl_name_done:
    mov x24, #TPL_PROTO
    mul x24, x11, x24
    ldr x9, =tpl_proto
    add x24, x9, x24
    ldr x9, =tpl_count
    ldr w25, [x9, x11, lsl #2]
    cbz w25, tl_copy
    add w26, w25, #1            // n = old count +1
    mov x12, #0
tl_avg:
    cmp x12, #TPL_PROTO
    b.hs tl_count
    ldrb w13, [x24, x12]
    ldrb w14, [x21, x12]
    sub w15, w14, w13
    sdiv w16, w15, w26
    add w17, w13, w16
    cmp w17, #0
    b.ge tl_avg_hi
    mov w17, #0
tl_avg_hi:
    cmp w17, #255
    b.le tl_avg_store
    mov w17, #255
tl_avg_store:
    strb w17, [x24, x12]
    add x12, x12, #1
    b tl_avg
tl_copy:
    mov x12, #0
tl_copy_loop:
    ldrb w13, [x21, x12]
    strb w13, [x24, x12]
    add x12, x12, #1
    cmp x12, #TPL_PROTO
    b.lo tl_copy_loop
tl_count:
    ldr x9, =tpl_count
    ldr w10, [x9, x11, lsl #2]
    add w10, w10, #1
    str w10, [x9, x11, lsl #2]
    ldr x9, =tpl_success
    ldr w10, [x9, x11, lsl #2]
    add w10, w10, #1
    str w10, [x9, x11, lsl #2]
    bl tpl_save
    mov x0, #1
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=label, x1=dest -> x0=1 if an eligible learned template was copied.
.global tpl_use
tpl_use:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    mov x20, x1
    bl tpl_find
    cmp w0, #-1
    b.eq tu_no
    mov w11, w0
    ldr x9, =tpl_retired
    ldr w10, [x9, x11, lsl #2]
    cbnz w10, tu_no
    ldr x9, =tpl_count
    ldr w10, [x9, x11, lsl #2]
    cmp w10, #TPL_CONF_MIN
    b.lo tu_no
    // Confidence = 2*success - fail; a failure lowers confidence.
    ldr x9, =tpl_success
    ldr w10, [x9, x11, lsl #2]
    lsl w10, w10, #1
    ldr x9, =tpl_fail
    ldr w12, [x9, x11, lsl #2]
    sub w10, w10, w12
    cmp w10, #2
    b.lt tu_no
    mov x12, #TPL_PROTO
    mul x12, x11, x12
    ldr x9, =tpl_proto
    add x12, x9, x12
    mov x13, #0
1:  ldr x14, [x12, x13]
    str x14, [x20, x13]
    add x13, x13, #8
    cmp x13, #TPL_PROTO
    b.lo 1b
    mov x0, #1
    b tu_out
tu_no:
    mov x0, #0
tu_out:
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=label: add a failure and retire after repeated failure.
.global tpl_penalize
tpl_penalize:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    bl tpl_find
    cmp w0, #-1
    b.eq tp_out
    mov w20, w0
    ldr x9, =tpl_fail
    ldr w10, [x9, x20, lsl #2]
    add w10, w10, #1
    str w10, [x9, x20, lsl #2]
    ldr x9, =tpl_success
    ldr w11, [x9, x20, lsl #2]
    cmp w10, #2
    b.lo tp_save
    cmp w10, w11
    b.lo tp_save
    ldr x9, =tpl_retired
    mov w10, #1
    str w10, [x9, x20, lsl #2]
tp_save:
    bl tpl_save
tp_out:
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=slot -> w0=1 if count/confidence/retired policy makes it usable.
tpl_eligible:
    mov w11, w0
    ldr x9, =tpl_count
    ldr w10, [x9, x11, lsl #2]
    cmp w10, #TPL_CONF_MIN
    b.lo te_no
    ldr x9, =tpl_retired
    ldr w10, [x9, x11, lsl #2]
    cbnz w10, te_no
    ldr x9, =tpl_success
    ldr w10, [x9, x11, lsl #2]
    lsl w10, w10, #1
    ldr x9, =tpl_fail
    ldr w12, [x9, x11, lsl #2]
    sub w10, w10, w12
    cmp w10, #2
    b.lt te_no
    mov w0, #1
    ret
te_no:
    mov w0, #0
    ret

.global tpl_print
tpl_print:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    ldr x0, =tpl_msg_n
    bl puts
    ldr x9, =tpl_n
    ldr w0, [x9]
    bl putu
    // Count eligible slots.
    mov w19, #0                 // eligible
    mov w20, #0                 // slot
    ldr x9, =tpl_n
    ldr w21, [x9]
tp_elig_loop:
    cmp w20, w21
    b.hs tp_elig_done
    mov w0, w20
    bl tpl_eligible
    add w19, w19, w0
    add w20, w20, #1
    b tp_elig_loop
tp_elig_done:
    ldr x0, =tpl_msg_elig
    bl puts
    mov w0, w19
    bl putu
    ldr x0, =tpl_msg_nl
    bl puts
    // Per-slot detail.
    mov w20, #0
tp_slot_loop:
    cmp w20, w21
    b.hs tplp_out
    ldr x0, =tpl_msg_slot
    bl puts
    mov w0, w20
    bl putu
    ldr x0, =tpl_msg_name
    bl puts
    mov x9, #TPL_NAME_MAX
    mul x9, x20, x9
    ldr x10, =tpl_name
    add x0, x10, x9
    bl puts
    ldr x0, =tpl_msg_label
    bl puts
    ldr x9, =tpl_label
    ldr w0, [x9, x20, lsl #2]
    bl putu
    ldr x0, =tpl_msg_count
    bl puts
    ldr x9, =tpl_count
    ldr w0, [x9, x20, lsl #2]
    bl putu
    ldr x0, =tpl_msg_succ
    bl puts
    ldr x9, =tpl_success
    ldr w0, [x9, x20, lsl #2]
    bl putu
    ldr x0, =tpl_msg_fail
    bl puts
    ldr x9, =tpl_fail
    ldr w0, [x9, x20, lsl #2]
    bl putu
    ldr x0, =tpl_msg_ret
    bl puts
    ldr x9, =tpl_retired
    ldr w0, [x9, x20, lsl #2]
    bl putu
    ldr x0, =tpl_msg_elig2
    bl puts
    mov w0, w20
    bl tpl_eligible
    bl putu
    ldr x0, =tpl_msg_nl
    bl puts
    add w20, w20, #1
    b tp_slot_loop
tplp_out:
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// x0=192-byte structure -> w0=32-bit FNV-1a label.
.global tpl_hash
tpl_hash:
    ldr w1, =2166136261
    mov w2, #0
1:  ldrb w3, [x0, x2]
    eor w1, w1, w3
    ldr w4, =16777619
    mul w1, w1, w4
    add w2, w2, #1
    cmp w2, #TPL_PROTO
    b.lo 1b
    mov w0, w1
    ret
