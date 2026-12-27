// SparkOS multi-target indexes (属/从) with FNV owner labels.
// Raw ids are 16-bit one-based ids in ard2.  MIDX_KIND_* describe the pool;
// MIDX_FLAG_WHOLE marks an A-pool whole-frame owner.
.equ MIDX_MAX,        128
.equ MIDX_TARGET_MAX, 4096
.equ MIDX_KIND_A,     0
.equ MIDX_KIND_N,     1
.equ MIDX_KIND_C,     2
.equ MIDX_KIND_W,     3
.equ MIDX_KIND_U,     4
.equ MIDX_KIND_X,     5
.equ MIDX_FLAG_WHOLE, 1
.equ MIDX_FLAG_REF_INDEX, 2
.equ ARD2_MAX, 2048
.equ ZONE_R, 6
.equ ZONE_MIDX, 8
.equ MIDX_HEADER_BYTES, 16

.section .bss
.align 3
.global midx_n
midx_n:            .skip 8
.global midx_kind
midx_kind:         .skip MIDX_MAX
.global midx_flags
midx_flags:        .skip MIDX_MAX
.global midx_ref
midx_ref:          .skip MIDX_MAX*4
.global midx_label_cache
midx_label_cache:  .skip MIDX_MAX*4
.global midx_t
midx_t:            .skip MIDX_MAX*4
.global midx_off
midx_off:          .skip MIDX_MAX*4
.global midx_ntarget
midx_ntarget:      .skip MIDX_MAX*4
.global midx_target_used
midx_target_used:  .skip 8
.global midx_head
midx_head:         .skip 8
.global midx_tail
midx_tail:         .skip 8
.global midx_seq
midx_seq:          .skip 8
.global midx_loaded
midx_loaded:       .skip 8
midx_buf:          .skip 1024
.global midx_targets
midx_targets:      .skip MIDX_TARGET_MAX*4
.global r_labels
r_labels:          .skip ARD2_MAX*4

.section .text
// w0=kind, w1=ref, x2=targets ptr, w3=ntarget, w4=t, w5=flags
// -> x0=one-based index id, or 0 on failure.
.global midx_add
midx_add:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    stp x27, x28, [sp, #-16]!
    mov w19, w0                 // kind
    mov w20, w1                 // ref
    mov x21, x2                 // targets
    mov w22, w3                 // ntarget
    mov w23, w4                 // t
    mov w24, w5                 // flags
    cmp w22, #246
    b.hi ma_fail
    bl midx_load
    // zero the payload buffer
    ldr x9, =midx_buf
    mov x10, #0
    mov x11, #128
ma_zero:
    str x10, [x9], #8
    subs x11, x11, #1
    b.ne ma_zero
    ldr x9, =midx_buf
    strb w19, [x9, #0]
    strb w24, [x9, #1]
    strh w22, [x9, #2]
    str w20, [x9, #4]
    str w23, [x9, #8]
    ldr x9, =midx_seq
    ldr w26, [x9]
    add w26, w26, #1
    ldr x9, =midx_buf
    str w26, [x9, #12]
    // copy targets
    mov x12, #0
    add x13, x9, #MIDX_HEADER_BYTES
ma_copy:
    cmp w12, w22
    b.hs ma_copied
    ldr w14, [x21, x12, lsl #2]
    str w14, [x13, x12, lsl #2]
    add x12, x12, #1
    b ma_copy
ma_copied:
    lsl w24, w22, #2
    add w24, w24, #MIDX_HEADER_BYTES
    ldr x9, =midx_tail
    ldr w27, [x9]
    ldr x9, =midx_head
    ldr w28, [x9]
    ldr x0, =midx_buf
    mov x1, x24
    mov w2, #ZONE_MIDX
    mov w3, w23
    bl ard2_add
    cbz x0, ma_fail
    mov x25, x0                 // new raw id is the MIDX id
    // link old tail -> new id in the header label field
    cbz w27, ma_no_old_tail
    mov w0, w27
    mov w1, w25
    bl ard_set_label
ma_no_old_tail:
    // update in-RAM directory
    cbz w28, ma_set_head
    b ma_have_head
ma_set_head:
    ldr x9, =midx_head
    str w25, [x9]
ma_have_head:
    ldr x9, =midx_tail
    str w25, [x9]
    ldr x9, =midx_seq
    str w26, [x9]
    ldr x9, =midx_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
    // Directory changes are persisted with the raw/meta flush at report.
    ldr x9, =ard_store_disk
    ldr w10, [x9]
    cbz w10, ma_done
    ldr x9, =ard_meta_dirty
    mov w10, #1
    str w10, [x9]
ma_done:
    mov x0, x25
    b ma_out
ma_fail:
    mov x0, #0
ma_out:
    ldp x27, x28, [sp], #16
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Load the persistent MIDX head/tail/count/seq from the superblock.
.global midx_load
midx_load:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    ldr x9, =midx_loaded
    ldr w10, [x9]
    cbnz w10, 9f
    ldr x9, =ard_store_disk
    ldr w10, [x9]
    cbz w10, 2f
    mov w0, #80
    bl arddisk_get_meta
    cbz x1, 2f
    mov x19, x0
    mov w0, #84
    bl arddisk_get_meta
    cbz x1, 2f
    mov x20, x0
    mov w0, #88
    bl arddisk_get_meta
    cbz x1, 2f
    mov x21, x0
    mov w0, #92
    bl arddisk_get_meta
    cbz x1, 2f
    mov x22, x0
    ldr x9, =midx_head
    str w19, [x9]
    ldr x9, =midx_tail
    str w20, [x9]
    ldr x9, =midx_n
    str x21, [x9]
    ldr x9, =midx_seq
    str x22, [x9]
    b 3f
2:  // fallback or unreadable directory: RAM state remains authoritative
    nop
3:
    ldr x9, =midx_loaded
    mov w10, #1
    str w10, [x9]
9:  ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=raw id -> x0=label.  The label material is kind, flags, ref (4 bytes),
// optional nested owner label, then each target payload separated by 0x1f.
.global midx_label
midx_label:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    stp x27, x28, [sp, #-16]!
    mov w19, w0
    ldr w20, =0x811C9DC5
    ldr w21, =16777619
    // read the MIDX payload
    mov w0, w19
    ldr x1, =midx_buf
    bl ard_copy_payload
    cbz x0, ml_done
    ldr x9, =midx_buf
    ldrb w0, [x9, #0]
    eor w20, w20, w0
    mul w20, w20, w21
    ldrb w0, [x9, #1]
    eor w20, w20, w0
    mul w20, w20, w21
    ldr w25, [x9, #4]           // ref
    mov x23, #0
ml_ref:
    and w0, w25, #0xff
    eor w20, w20, w0
    mul w20, w20, w21
    lsr w25, w25, #8
    add x23, x23, #1
    cmp x23, #4
    b.lo ml_ref
    ldr x9, =midx_buf
    ldrb w23, [x9, #1]          // flags
    ldr w25, [x9, #4]           // ref
    tst w23, #MIDX_FLAG_REF_INDEX
    b.eq ml_targets
    cbz w25, ml_targets
    mov w0, w25
    bl midx_label
    mov w22, w0
    ldr w24, =16777619
    mov x23, #0
ml_nested:
    mov w0, #0x1f
    eor w20, w20, w0
    mul w20, w20, w24
    and w0, w22, #0xff
    eor w20, w20, w0
    mul w20, w20, w24
    lsr w22, w22, #8
    add x23, x23, #1
    cmp x23, #4
    b.lo ml_nested
    // recursive label may have reused midx_buf; re-read outer payload
    mov w0, w19
    ldr x1, =midx_buf
    bl ard_copy_payload
    cbz x0, ml_done
ml_targets:
    ldr x9, =midx_buf
    ldrh w22, [x9, #2]          // ntarget
    mov x24, #0
ml_target:
    cmp w24, w22
    b.hs ml_done
    mov w0, #0x1f
    eor w20, w20, w0
    mul w20, w20, w21
    ldr x9, =midx_buf
    add x9, x9, #MIDX_HEADER_BYTES
    ldr w0, [x9, x24, lsl #2]
    ldr x1, =ard_payload_a
    bl ard_copy_payload
    cbz x0, ml_next
    mov w2, w1
    ldr x9, =ard_payload_a
ml_byte:
    cbz w2, ml_next
    ldrb w0, [x9], #1
    eor w20, w20, w0
    mul w20, w20, w21
    sub w2, w2, #1
    b ml_byte
ml_next:
    add x24, x24, #1
    b ml_target
ml_done:
    mov w0, w20
    ldp x27, x28, [sp], #16
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Read a MIDX payload into midx_buf. x0=1/0, x1=length.
midx_read:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    cbz w19, 8f
    mov w0, w19
    ldr x1, =midx_buf
    bl ard_copy_payload
    b 9f
8:  mov x0, #0
    mov x1, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

.global midx_get_kind
midx_get_kind:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    bl midx_read
    cbz x0, 8f
    ldr x9, =midx_buf
    ldrb w0, [x9, #0]
    b 9f
8:  mov x0, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

.global midx_get_flags
midx_get_flags:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    bl midx_read
    cbz x0, 8f
    ldr x9, =midx_buf
    ldrb w0, [x9, #1]
    b 9f
8:  mov x0, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

.global midx_get_ntarget
midx_get_ntarget:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    bl midx_read
    cbz x0, 8f
    ldr x9, =midx_buf
    ldrh w0, [x9, #2]
    b 9f
8:  mov x0, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

.global midx_get_ref
midx_get_ref:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    bl midx_read
    cbz x0, 8f
    ldr x9, =midx_buf
    ldr w0, [x9, #4]
    b 9f
8:  mov x0, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

.global midx_get_t
midx_get_t:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    bl midx_read
    cbz x0, 8f
    ldr x9, =midx_buf
    ldr w0, [x9, #8]
    b 9f
8:  mov x0, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=midx id, w1=target index -> target raw id (0 on failure).
.global midx_get_target
midx_get_target:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    bl midx_read
    cbz x0, 8f
    ldr x9, =midx_buf
    ldrh w21, [x9, #2]
    cmp w20, w21
    b.hs 8f
    add x9, x9, #MIDX_HEADER_BYTES
    ldr w0, [x9, x20, lsl #2]
    b 9f
8:  mov x0, #0
9:  ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

.global midx_first
midx_first:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    bl midx_load
    ldr x9, =midx_head
    ldr x0, [x9]
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=raw id -> x0=next raw id (link stored in the header label field).
.global midx_next
midx_next:
    b ard_get_label

// x0=count
.global midx_count
midx_count:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    bl midx_load
    ldr x9, =midx_n
    ldr x0, [x9]
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=raw id (one-based) -> x0=32-bit FNV-1a label of its payload.
// R/record labels can be derived on demand without adding another index.
.global raw_label
raw_label:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov w19, w0
    ldr w20, =0x811C9DC5
    ldr w21, =16777619
    mov w0, w19
    ldr x1, =ard_payload_a
    bl ard_copy_payload
    cbz x0, rl_done
    mov w22, w1
    ldr x9, =ard_payload_a
rl_loop:
    cbz w22, rl_done
    ldrb w0, [x9], #1
    eor w20, w20, w0
    mul w20, w20, w21
    sub w22, w22, #1
    b rl_loop
rl_done:
    mov w0, w20
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=raw id -> x0=label, retrieved from the persistent BSS cache or computed
// on first use.  R records with a nonzero payload ref nest one referenced
// raw label.  The P4 R record has ref=0 and is unchanged.
.global r_label
r_label:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov w19, w0
    // Cached label first (RAM cache or raw header).
    mov w0, w19
    bl ard_get_label
    cbz x1, rl_compute
    cbnz w0, rl_cached
rl_compute:
    mov w0, w19
    bl raw_label
    mov w21, w0
    // Only R records with an 8-byte payload can nest a ref.
    mov w0, w19
    bl ard_get_zone
    cbz x1, rl_store
    cmp w0, #ZONE_R
    b.ne rl_store
    mov w0, w19
    bl ard_get_len
    cbz x1, rl_store
    cmp w0, #12
    b.ne rl_store
    mov w0, w19
    ldr x1, =ard_payload_a
    bl ard_copy_payload
    cbz x0, rl_store
    ldr x9, =ard_payload_a
    ldr w23, [x9, #8]           // 32-bit payload ref
    cbz w23, rl_store
    mov w0, w23
    bl raw_label
    mov w22, w0
    ldr w24, =16777619
    mov w23, #0
rl_nest:
    mov w0, #0x1f
    eor w21, w21, w0
    mul w21, w21, w24
    and w0, w22, #0xff
    eor w21, w21, w0
    mul w21, w21, w24
    lsr w22, w22, #8
    add x23, x23, #1
    cmp x23, #4
    b.lo rl_nest
rl_store:
    mov w0, w19
    mov w1, w21
    bl ard_set_label
    mov w0, w21
rl_cached:
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
