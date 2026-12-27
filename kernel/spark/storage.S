// Persistent SD store foundation.
//
// The raw data area starts after the boot/FAT allocation (LBA 0x20400).
// Sector 0 of that area is the superblock.  At this stage it persists the
// reward ledger; the on-disk Ard record table comes next.

.equ STORAGE_SUPER_LBA, 0x20400
.equ STORAGE_MAGIC,     0x00314452414B5053   // "SPKARD1\0"
.equ STORAGE_VERSION,   1

.section .bss
.align 3
storage_buf:   .skip 512
storage_valid: .skip 8

.section .text
// ---------------------------------------------------------------- superblock
// Build a fresh superblock in storage_buf.
storage_format:
    ldr x9, =storage_buf
    mov x10, #0
    mov x11, #64
1:  str x10, [x9], #8
    subs x11, x11, #1
    b.ne 1b
    ldr x9, =storage_buf
    ldr x10, =STORAGE_MAGIC
    str x10, [x9]
    mov w10, #STORAGE_VERSION
    str w10, [x9, #8]
    ldr x10, =rew_total
    ldr x11, [x10]
    str x11, [x9, #16]
    ldr x10, =STORAGE_SUPER_LBA
    str w10, [x9, #24]          // ard_start_lba
    ldr x10, =sdhost_sectors
    ldr w11, [x10]
    ldr w12, =STORAGE_SUPER_LBA
    sub w11, w11, w12
    str w11, [x9, #28]          // ard_sectors
    add w11, w10, #1
    str w11, [x9, #32]          // ard_write_lba
    ret

// Initialize/load the superblock. x0=1 valid, 0 no card/no store.
.global storage_init
storage_init:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    ldr x9, =sdhost_ready
    ldr x10, [x9]
    cbnz x10, 1f
    bl sdhost_init
    cbz x0, 8f
1:  ldr x9, =sdhost_sectors
    ldr w10, [x9]
    cbz w10, 8f
    ldr w0, =STORAGE_SUPER_LBA
    ldr x1, =storage_buf
    bl sdhost_read_block
    cbz x0, 8f
    ldr x9, =storage_buf
    ldr x10, [x9]
    ldr x11, =STORAGE_MAGIC
    cmp x10, x11
    b.ne 5f
    ldr w10, [x9, #8]
    cmp w10, #STORAGE_VERSION
    b.ne 5f
    // Valid superblock: restore the ledger.
    ldr x10, [x9, #16]
    ldr x11, =rew_total
    str x10, [x11]
    ldr x9, =storage_valid
    mov x10, #1
    str x10, [x9]
    mov x0, #1
    b 9f
5:  // No valid superblock: format one with the current in-RAM reward.
    bl storage_format
    ldr w0, =STORAGE_SUPER_LBA
    ldr x1, =storage_buf
    bl sdhost_write_block
    cbz x0, 8f
    ldr x9, =storage_valid
    mov x10, #1
    str x10, [x9]
    mov x0, #1
    b 9f
8:  ldr x9, =storage_valid
    str xzr, [x9]
    mov x0, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Persist the current reward ledger. x0=1 written, 0 unavailable.
.global storage_save_reward
storage_save_reward:
    stp x29, x30, [sp, #-16]!
    ldr x9, =storage_valid
    ldr x10, [x9]
    cbz x10, 8f
    ldr x9, =sdhost_ready
    ldr x10, [x9]
    cbz x10, 8f
    bl arddisk_flush
    ldr w0, =STORAGE_SUPER_LBA
    ldr x1, =storage_buf
    bl sdhost_read_block
    cbz x0, 8f
    ldr x9, =storage_buf
    ldr x10, [x9]
    ldr x11, =STORAGE_MAGIC
    cmp x10, x11
    b.ne 8f
    ldr x10, =rew_total
    ldr x11, [x10]
    str x11, [x9, #16]
    ldr w0, =STORAGE_SUPER_LBA
    ldr x1, =storage_buf
    bl sdhost_write_block
    cbz x0, 8f
    mov x0, #1
    b 9f
8:  mov x0, #0
9:  ldp x29, x30, [sp], #16
    ret

// Selftest: initialize, write a known ledger, reload it.
.global storage_selftest
storage_selftest:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    bl storage_init
    cbz x0, 8f
    ldr x9, =rew_total
    ldr x19, [x9]               // preserve the boot ledger
    ldr x10, =0x12345678
    str x10, [x9]
    bl storage_save_reward
    cbz x0, 8f
    ldr x9, =rew_total
    str xzr, [x9]
    bl storage_init
    cbz x0, 8f
    ldr x9, =rew_total
    ldr w20, [x9]
    ldr x0, =st_msg_reward
    bl puts
    mov w0, w20
    bl putu
    ldr x0, =st_msg_nl
    bl puts
    // Do not leave the selftest value in the real superblock.
    ldr x9, =rew_total
    str x19, [x9]
    bl storage_save_reward
    mov x0, #1
    b 9f
8:  ldr x0, =st_msg_fail
    bl puts
    mov x0, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

.section .rodata
st_msg_reward: .asciz "V2 STORAGE reward="
st_msg_fail:   .asciz "V2 STORAGE fail\n"
st_msg_nl:     .asciz "\n"
