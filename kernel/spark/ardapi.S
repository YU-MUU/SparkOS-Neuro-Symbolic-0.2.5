// V4 raw-store access API.
//
// Two backends:
//   - SD-backed arddisk (when a card/directory was initialized);
//   - the original RAM table (for QEMU without an SD card and for virt).
//
// All raw ids are 32-bit.  The wrappers also expose the header fields and
// payload copy needed by the legacy index/label code.

.section .bss
.align 3
.global ard_payload_a
ard_payload_a:   .skip 1024
.global ard_payload_b
ard_payload_b:   .skip 1024

.section .text

// w0=raw id -> w0=zone, w1=1/0.
.global ard_get_zone
ard_get_zone:
    ldr x9, =ard_store_disk
    ldr w10, [x9]
    cbnz w10, 1f
    cbz w0, 8f
    ldr x9, =ard2_n
    ldr x10, [x9]
    cmp x0, x10
    b.hi 8f
    sub x10, x0, #1
    ldr x9, =ard2_zone
    ldrb w0, [x9, x10]
    mov x1, #1
    ret
8:  mov x0, #0
    mov x1, #0
    ret
1:  b arddisk_get_zone

// w0=raw id -> w0=t, w1=1/0.
.global ard_get_t
ard_get_t:
    ldr x9, =ard_store_disk
    ldr w10, [x9]
    cbnz w10, 1f
    cbz w0, 8f
    ldr x9, =ard2_n
    ldr x10, [x9]
    cmp x0, x10
    b.hi 8f
    sub x10, x0, #1
    ldr x9, =ard2_t
    ldr w0, [x9, x10, lsl #2]
    mov x1, #1
    ret
8:  mov x0, #0
    mov x1, #0
    ret
1:  b arddisk_get_t

// w0=raw id -> w0=payload length, w1=1/0.
.global ard_get_len
ard_get_len:
    ldr x9, =ard_store_disk
    ldr w10, [x9]
    cbnz w10, 1f
    cbz w0, 8f
    ldr x9, =ard2_n
    ldr x10, [x9]
    cmp x0, x10
    b.hi 8f
    sub x10, x0, #1
    ldr x9, =ard2_len
    ldr w0, [x9, x10, lsl #2]
    mov x1, #1
    ret
8:  mov x0, #0
    mov x1, #0
    ret
1:  b arddisk_get_len

// w0=raw id, x1=destination -> x0=1/0, x1=length.
.global ard_copy_payload
ard_copy_payload:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    ldr x9, =ard_store_disk
    ldr w10, [x9]
    cbz w10, 1f
    bl arddisk_copy_payload
    b 9f
1:  mov w19, w0
    mov x20, x1
    cbz w19, 8f
    ldr x9, =ard2_n
    ldr x10, [x9]
    cmp w19, w10
    b.hi 8f
    sub x10, x19, #1
    ldr x9, =ard2_off
    ldr w11, [x9, x10, lsl #2]
    ldr x9, =ard2_len
    ldr w0, [x9, x10, lsl #2]
    ldr x9, =ard2_pool
    add x9, x9, x11
    mov x1, #0
2:  cmp x1, x0
    b.hs 7f
    ldrb w2, [x9, x1]
    strb w2, [x20, x1]
    add x1, x1, #1
    b 2b
7:  mov x1, x0
    mov x0, #1
    b 9f
8:  mov x0, #0
    mov x1, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=raw id -> w0=label, w1=1/0.
.global ard_get_label
ard_get_label:
    ldr x9, =ard_store_disk
    ldr w10, [x9]
    cbnz w10, 1f
    cbz w0, 8f
    ldr x11, =r_labels
    ldr x9, =ard2_n
    ldr x10, [x9]
    cmp x0, x10
    b.hi 8f
    sub x10, x0, #1
    ldr w0, [x11, x10, lsl #2]
    mov x1, #1
    ret
8:  mov x0, #0
    mov x1, #0
    ret
1:  b arddisk_get_label

// w0=raw id, w1=label -> x0=1/0.
.global ard_set_label
ard_set_label:
    ldr x9, =ard_store_disk
    ldr w10, [x9]
    cbnz w10, 1f
    cbz w0, 8f
    ldr x9, =ard2_n
    ldr x10, [x9]
    cmp x0, x10
    b.hi 8f
    sub x10, x0, #1
    ldr x9, =r_labels
    str w1, [x9, x10, lsl #2]
    mov x0, #1
    ret
8:  mov x0, #0
    ret
1:  b arddisk_set_label

// w0=raw id -> w0=flags, w1=1/0.
.global ard_get_flags
ard_get_flags:
    ldr x9, =ard_store_disk
    ldr w10, [x9]
    cbnz w10, 1f
    cbz w0, 8f
    ldr x9, =ard2_n
    ldr x10, [x9]
    cmp x0, x10
    b.hi 8f
    sub x10, x0, #1
    ldr x9, =ard2_flags
    ldrb w0, [x9, x10]
    mov x1, #1
    ret
8:  mov x0, #0
    mov x1, #0
    ret
1:  b arddisk_get_flags

// w0=raw id, w1=flags -> x0=1/0.
.global ard_set_flags
ard_set_flags:
    ldr x9, =ard_store_disk
    ldr w10, [x9]
    cbnz w10, 1f
    cbz w0, 8f
    ldr x9, =ard2_n
    ldr x10, [x9]
    cmp x0, x10
    b.hi 8f
    sub x10, x0, #1
    ldr x9, =ard2_flags
    strb w1, [x9, x10]
    mov x0, #1
    ret
8:  mov x0, #0
    ret
1:  b arddisk_set_flags

// x0=current raw count.
.global ard_get_count
ard_get_count:
    ldr x9, =ard_store_disk
    ldr w10, [x9]
    cbz w10, 1f
    ldr x9, =ard_raw_count
    ldr x0, [x9]
    ret
1:  ldr x9, =ard2_n
    ldr x0, [x9]
    ret

.global ard2_add
ard2_add:
    ldr x9, =ard_store_disk
    ldr w10, [x9]
    cbnz w10, 1f
    b ard2_add_ram
1:  b arddisk_add

.global ard2_find
ard2_find:
    ldr x9, =ard_store_disk
    ldr w10, [x9]
    cbnz w10, 1f
    b ard2_find_ram
1:  b arddisk_find
