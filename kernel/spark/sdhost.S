// Polled SDHOST block driver for BCM2835/6/7 (Pi 3 card slot).
// Ported from the rpi-hal 0.12 SDHOST reference; 1-bit bus, no DMA, no
// four-bit negotiation, single-block read/write.  This is the lowest layer
// for raw SD-backed Ard storage.

.equ SDHOST_BASE,   0x3F202000
.equ SDHOST_SDCMD,  0x00
.equ SDHOST_SDARG,  0x04
.equ SDHOST_SDTOUT, 0x08
.equ SDHOST_SDCDIV, 0x0C
.equ SDHOST_SDRSP0, 0x10
.equ SDHOST_SDHSTS, 0x20
.equ SDHOST_SDVDD,  0x30
.equ SDHOST_SDEDM,  0x34
.equ SDHOST_SDHCFG, 0x38
.equ SDHOST_SDHBCT, 0x3C
.equ SDHOST_SDDATA, 0x40
.equ SDHOST_SDHBLC, 0x50

.equ MAILBOX_BASE,  0x3F00B880
.equ MBOX_READ,     0x00
.equ MBOX_STATUS0,  0x18
.equ MBOX_WRITE,    0x20
.equ MBOX_STATUS1,  0x38

.equ GPIO_BASE,     0x3F200000
.equ GPIO_GPFSEL4,  0x10
.equ GPIO_GPFSEL5,  0x14
.equ GPIO_GPPUD,    0x94
.equ GPIO_GPPUDCLK1, 0x9C

.equ SDH_ERR_MASK,     0x000000F8
.equ SDH_STATUS_CLEAR, 0x000007F9
.equ SDH_CMD_NEW,      0x00008000
.equ SDH_CMD_FAIL,     0x00004000
.equ SDH_CMD_BUSY,     0x00000800
.equ SDH_CMD_NORESP,   0x00000400
.equ SDH_CMD_LONG,     0x00000200
.equ SDH_CMD_WRITE,    0x00000080
.equ SDH_CMD_READ,     0x00000040
.equ SDH_DATA_FLAG,    0x00000001
.equ SDH_BLOCK_IRPT,   0x00000200
.equ SDH_CFG_DATA_IRPT,0x00000010
.equ SDH_CFG_BLOCK_IRPT,0x00000100

// Raw data area starts after the MBR/FAT boot allocation on the card used by
// this project.  In sectors: 132096 * 512 = 67,633,152 bytes.
.equ SDH_DATA_LBA,     0x20400
.equ SDH_SCRATCH_LBA,  0x203FF

.section .bss
.align 6
sdh_mbox_buf:       .skip 64
.align 3
.global sdhost_ready
sdhost_ready:       .skip 8
.global sdhost_present
sdhost_present:     .skip 8
.global sdhost_high_capacity
sdhost_high_capacity: .skip 8
.global sdhost_rca
sdhost_rca:         .skip 8
.global sdhost_base_clock
sdhost_base_clock:  .skip 8
.global sdhost_sectors
sdhost_sectors:     .skip 8
sdh_stage:          .skip 8
sdh_last_cmd:       .skip 8
sdh_last_resp:      .skip 8
sdh_power_ok:       .skip 8
sdh_csd_buf:        .skip 16
sdh_test_buf:       .skip 512
sdh_multi_buf:      .skip 1024
sdh_probe_buf:      .skip 131072
sdh_multi_stage:    .skip 8
sdhost_multi_bad:   .skip 8
sdh_hs_stage:       .skip 8
sdh_hs_ok:          .skip 8
sdh_hs_sw13:        .skip 8
sdh_hs_sw16:        .skip 8
sdh_hs_hsts:        .skip 8

.section .text

// ---------------------------------------------------------------- time
// Returns a monotonic microsecond counter in x0.
sdh_now_us:
    mrs x9, cntfrq_el0
    ldr x10, =1000000
    udiv x9, x9, x10
    cbz x9, 9f
    mrs x0, cntpct_el0
    udiv x0, x0, x9
    ret
9:  mov x0, #0
    ret

// w0 = microseconds
sdh_delay_us:
    cbz w0, 9f
    mrs x9, cntfrq_el0
    ldr x10, =1000000
    udiv x9, x9, x10
    mov w10, w0
    mul x9, x9, x10
    mrs x10, cntpct_el0
    add x9, x10, x9
1:  mrs x10, cntpct_el0
    cmp x10, x9
    b.lo 1b
9:  ret

// w0 = milliseconds
sdh_delay_ms:
    mov w10, #1000
    mul w0, w0, w10
    b sdh_delay_us

// ---------------------------------------------------------------- cache
// x0=start, x1=len; clean data-cache lines to point of coherence.
sdh_cache_clean:
    mrs x9, sctlr_el1
    tst x9, #(1 << 2)
    b.eq 9f
    add x10, x0, x1
    bic x11, x0, #31
1:  cmp x11, x10
    b.hs 2f
    dc cvac, x11
    add x11, x11, #32
    b 1b
2:  dsb sy
    isb
9:  ret

// x0=start, x1=len; invalidate data-cache lines after the VideoCore writes.
sdh_cache_invalidate:
    mrs x9, sctlr_el1
    tst x9, #(1 << 2)
    b.eq 9f
    add x10, x0, x1
    bic x11, x0, #31
1:  cmp x11, x10
    b.hs 2f
    dc ivac, x11
    add x11, x11, #32
    b 1b
2:  dsb sy
    isb
9:  ret

// ---------------------------------------------------------------- mailbox
// x0 = ARM address of 16-byte-aligned property buffer.
sdh_mbox_call:
    ldr x9, =MAILBOX_BASE
    ldr x10, =0x3FFFFFFF
    and x10, x0, x10
    ldr x11, =0xC0000000
    orr x10, x10, x11
    orr x10, x10, #8
    ldr w13, =0x01000000
1:  ldr w12, [x9, #MBOX_STATUS1]
    tst w12, #0x80000000
    b.eq 2f
    subs w13, w13, #1
    b.ne 1b
    mov x0, #0
    ret
2:  str w10, [x9, #MBOX_WRITE]
3:  ldr w12, [x9, #MBOX_STATUS0]
    tst w12, #0x40000000
    b.eq 4f
    subs w13, w13, #1
    b.ne 3b
    mov x0, #0
    ret
4:  ldr w12, [x9, #MBOX_READ]
    and w14, w12, #0xF
    cmp w14, #8
    b.ne 3b
    ldr x10, =0x3FFFFFFF
    and x0, x12, x10
    ret

// w0=tag, w1=request word 0, w2=request word 1.
// Returns x0=1 success, x1=response[0], x2=response[1].
sdh_mbox_prop2:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    mov w21, w2
    ldr x22, =sdh_mbox_buf
    mov x9, #0
    str x9, [x22, #0]
    str x9, [x22, #8]
    str x9, [x22, #16]
    str x9, [x22, #24]
    str x9, [x22, #32]
    str x9, [x22, #40]
    str x9, [x22, #48]
    str x9, [x22, #56]
    mov w9, #40
    str w9, [x22, #0]
    str w19, [x22, #8]
    mov w9, #16
    str w9, [x22, #12]
    str w20, [x22, #20]
    str w21, [x22, #24]
    mov x0, x22
    mov x1, #64
    bl sdh_cache_clean
    mov x0, x22
    bl sdh_mbox_call
    mov x19, x0
    mov x0, x22
    mov x1, #64
    bl sdh_cache_invalidate
    ldr x9, =sdh_mbox_buf
    cmp x19, x9
    b.ne 1f
    ldr w9, [x22, #4]
    tst w9, #0x80000000
    b.eq 1f
    ldr w9, [x22, #16]
    tst w9, #0x80000000
    b.eq 1f
    ldr w1, [x22, #20]
    ldr w2, [x22, #24]
    mov x0, #1
    b 2f
1:  mov x0, #0
    mov x1, #0
    mov x2, #0
2:  ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Power the SD card power domain through the firmware.
sdh_power_on:
    stp x29, x30, [sp, #-16]!
    ldr w0, =0x00028001
    mov w1, #0
    mov w2, #3
    bl sdh_mbox_prop2
    cbz x0, 2f
    tst w2, #2
    b.ne 2f
    tst w2, #1
    beq 2f
    mov x0, #1
    ldp x29, x30, [sp], #16
    ret
2:  mov x0, #0
    ldp x29, x30, [sp], #16
    ret

// Query the SDHOST base clock (Core clock).
sdh_get_clock:
    stp x29, x30, [sp, #-16]!
    ldr w0, =0x00030002
    mov w1, #4
    mov w2, #0
    bl sdh_mbox_prop2
    cbz x0, 2f
    cbz w2, 2f
    ldr x9, =sdhost_base_clock
    str w2, [x9]
    mov x0, #1
    ldp x29, x30, [sp], #16
    ret
2:  ldr x9, =sdhost_base_clock
    ldr w10, =250000000
    str w10, [x9]
    mov x0, #1
    ldp x29, x30, [sp], #16
    ret

// Route GPIO48-53 to SDHOST (ALT0) and enable pull-ups.
sdh_gpio_route:
    stp x29, x30, [sp, #-16]!
    ldr x9, =GPIO_BASE
    ldr w10, [x9, #GPIO_GPFSEL4]
    ldr w11, =0xC0FFFFFF         // clear fields for GPIO48/49 (bits 24..29)
    and w10, w10, w11
    ldr w11, =0x24000000         // both ALT0 (4)
    orr w10, w10, w11
    str w10, [x9, #GPIO_GPFSEL4]
    ldr w10, [x9, #GPIO_GPFSEL5]
    ldr w11, =0xFFFFF000
    and w10, w10, w11
    mov w11, #0x924
    orr w10, w10, w11
    str w10, [x9, #GPIO_GPFSEL5]
    mov w10, #2
    str w10, [x9, #GPIO_GPPUD]
    mov w0, #50
    bl sdh_delay_us
    ldr w10, =0x003F0000
    ldr x9, =GPIO_BASE
    str w10, [x9, #GPIO_GPPUDCLK1]
    mov w0, #50
    bl sdh_delay_us
    ldr x9, =GPIO_BASE
    str wzr, [x9, #GPIO_GPPUD]
    str wzr, [x9, #GPIO_GPPUDCLK1]
    ldp x29, x30, [sp], #16
    ret

// Controller reset and FIFO threshold setup.
sdh_reset:
    stp x29, x30, [sp, #-16]!
    ldr x9, =SDHOST_BASE
    str wzr, [x9, #SDHOST_SDVDD]
    str wzr, [x9, #SDHOST_SDCMD]
    str wzr, [x9, #SDHOST_SDARG]
    ldr w10, =0x00F00000
    str w10, [x9, #SDHOST_SDTOUT]
    str wzr, [x9, #SDHOST_SDCDIV]
    ldr w10, =SDH_STATUS_CLEAR
    str w10, [x9, #SDHOST_SDHSTS]
    str wzr, [x9, #SDHOST_SDHCFG]
    str wzr, [x9, #SDHOST_SDHBCT]
    str wzr, [x9, #SDHOST_SDHBLC]
    ldr w10, [x9, #SDHOST_SDEDM]
    ldr w11, =0xFFF801FF
    and w10, w10, w11
    ldr w11, =0x00010800
    orr w10, w10, w11
    str w10, [x9, #SDHOST_SDEDM]
    mov w0, #10
    bl sdh_delay_ms
    ldr x9, =SDHOST_BASE
    mov w10, #1
    str w10, [x9, #SDHOST_SDVDD]
    mov w0, #10
    bl sdh_delay_ms
    ldp x29, x30, [sp], #16
    ret

// w0 = target clock Hz.
sdh_set_clock:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov w19, w0
    ldr x9, =sdhost_base_clock
    ldr w20, [x9]
    cbz w20, 1f
    cbnz w19, 2f
1:  ldr w20, =250000000
    ldr w19, =400000
2:  udiv w21, w20, w19
    cmp w21, #2
    b.hs 3f
    mov w21, #2
3:  udiv w22, w20, w21
    cmp w22, w19
    b.ls 4f
    add w21, w21, #1
4:  sub w22, w21, #2
    cmp w22, #0x7FF
    b.ls 5f
    mov w22, #0x7FF
5:  ldr x9, =SDHOST_BASE
    str w22, [x9, #SDHOST_SDCDIV]
    add w23, w22, #2
    udiv w24, w20, w23
    lsr w24, w24, #1
    str w24, [x9, #SDHOST_SDTOUT]
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Wait for SDCMD.NEW to clear. x0=1 success.
sdh_wait_cmd_idle:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    bl sdh_now_us
    mov x19, x0
    ldr x20, =SDHOST_BASE
1:  ldr w10, [x20, #SDHOST_SDCMD]
    tst w10, #SDH_CMD_NEW
    b.eq 8f
    bl sdh_now_us
    sub x10, x0, x19
    ldr x11, =1000000
    cmp x10, x11
    b.lo 1b
    mov x0, #0
    b 9f
8:  mov x0, #1
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Wait for the card busy signal after R1b. x0=1 success.
sdh_wait_not_busy:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    bl sdh_now_us
    mov x19, x0
    ldr x20, =SDHOST_BASE
1:  ldr w10, [x20, #SDHOST_SDHSTS]
    tst w10, #SDH_ERR_MASK
    b.ne 8f
    tst w10, #0x400
    b.eq 2f
    mov w11, #0x400
    str w11, [x20, #SDHOST_SDHSTS]
    mov x0, #1
    b 9f
2:  bl sdh_now_us
    sub x10, x0, x19
    ldr x11, =1000000
    cmp x10, x11
    b.lo 1b
8:  mov x0, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=command index, w1=argument, w2=response type
//   0 none, 1 short, 2 short+busy, 3 long
// w3=data flags: 0 none, 1 read, 2 write
// Returns x0=1 success, x1=response.
sdh_issue:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    mov w21, w2
    mov w22, w3
    bl sdh_wait_cmd_idle
    cbz x0, 8f
    ldr x9, =SDHOST_BASE
    ldr w10, =SDH_STATUS_CLEAR
    str w10, [x9, #SDHOST_SDHSTS]
    mov w23, w19
    cmp w21, #0
    b.eq 1f
    cmp w21, #2
    b.eq 2f
    cmp w21, #3
    b.eq 3f
    b 4f
1:  orr w23, w23, #SDH_CMD_NORESP
    b 4f
2:  orr w23, w23, #SDH_CMD_BUSY
    b 4f
3:  orr w23, w23, #SDH_CMD_LONG
4:  cmp w22, #1
    b.ne 5f
    orr w23, w23, #SDH_CMD_READ
    b 6f
5:  cmp w22, #2
    b.ne 6f
    orr w23, w23, #SDH_CMD_WRITE
6:  str w20, [x9, #SDHOST_SDARG]
    orr w23, w23, #SDH_CMD_NEW
    str w23, [x9, #SDHOST_SDCMD]
    bl sdh_now_us
    mov x20, x0
7:  ldr x9, =SDHOST_BASE
    ldr w10, [x9, #SDHOST_SDCMD]
    tst w10, #SDH_CMD_NEW
    b.eq 10f
    bl sdh_now_us
    sub x10, x0, x20
    ldr x11, =1000000
    cmp x10, x11
    b.lo 7b
    b 8f
10: ldr x9, =SDHOST_BASE
    ldr w10, [x9, #SDHOST_SDHSTS]
    ldr w11, [x9, #SDHOST_SDCMD]
    tst w11, #SDH_CMD_FAIL
    b.ne 8f
    tst w10, #SDH_ERR_MASK
    b.ne 8f
    cmp w21, #2
    b.ne 11f
    bl sdh_wait_not_busy
    cbz x0, 8f
    ldr x9, =SDHOST_BASE
11: cmp w21, #0
    b.eq 12f
    ldr w1, [x9, #SDHOST_SDRSP0]
    b 13f
12: mov w1, #0
13: ldr x9, =sdh_last_cmd
    str w19, [x9]
    ldr x9, =sdh_last_resp
    str w1, [x9]
    mov x0, #1
    b 9f
8:  mov x0, #0
    mov x1, #0
9:  ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=block count. Set BCT/BLC.
sdh_start_transfer:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    bl sdh_wait_cmd_idle
    cbz x0, 8f
    ldr x9, =SDHOST_BASE
    mov w10, #512
    str w10, [x9, #SDHOST_SDHBCT]
    str w19, [x9, #SDHOST_SDHBLC]
    mov x0, #1
    b 9f
8:  mov x0, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=block index -> w0=argument (block or byte address).
sdh_address:
    ldr x9, =sdhost_high_capacity
    ldr w10, [x9]
    cbz w10, 1f
    mov w0, w0
    ret
1:  lsl w0, w0, #9
    ret

// x0=buffer, x1=len (multiple of 4). Read FIFO.
sdh_read_fifo:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x21, #0
    bl sdh_now_us
    mov x22, x0
    ldr x9, =SDHOST_BASE
1:  ldr x9, =SDHOST_BASE
    cmp x21, x20
    b.hs 8f
    ldr w10, [x9, #SDHOST_SDEDM]
    lsr w11, w10, #4
    and w11, w11, #0x1F
    cbnz w11, 2f
    ldr w10, [x9, #SDHOST_SDHSTS]
    tst w10, #SDH_ERR_MASK
    b.ne 9f
    bl sdh_now_us
    sub x10, x0, x22
    ldr x11, =500000
    cmp x10, x11
    b.lo 1b
    b 9f
2:  ldr w12, [x9, #SDHOST_SDDATA]
    str w12, [x19, x21]
    add x21, x21, #4
    b 1b
8:  mov x0, #1
    b 10f
9:  mov x0, #0
10: ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// x0=buffer, x1=len (multiple of 4). Write FIFO.
sdh_write_fifo:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov x21, #0
    bl sdh_now_us
    mov x22, x0
    ldr x9, =SDHOST_BASE
1:  ldr x9, =SDHOST_BASE
    cmp x21, x20
    b.hs 8f
    ldr w10, [x9, #SDHOST_SDEDM]
    lsr w11, w10, #4
    and w11, w11, #0x1F
    cmp w11, #16
    blo 2f
    ldr w10, [x9, #SDHOST_SDHSTS]
    tst w10, #SDH_ERR_MASK
    b.ne 9f
    bl sdh_now_us
    sub x10, x0, x22
    ldr x11, =500000
    cmp x10, x11
    b.lo 1b
    b 9f
2:  ldr w12, [x19, x21]
    str w12, [x9, #SDHOST_SDDATA]
    add x21, x21, #4
    b 1b
8:  mov x0, #1
    b 10f
9:  mov x0, #0
10: ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=read flag. Force finished data state back to data mode.
sdh_force_data_mode:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    bl sdh_now_us
    mov x20, x0
    ldr x9, =SDHOST_BASE
1:  ldr x9, =SDHOST_BASE
    ldr w10, [x9, #SDHOST_SDEDM]
    and w11, w10, #0xF
    cmp w11, #0
    b.eq 8f
    cmp w11, #1
    b.eq 8f
    cbz w19, 2f
    cmp w11, #4
    b.eq 3f
    b 4f
2:  cmp w11, #0xA
    b.ne 4f
3:  orr w10, w10, #0x80000
    str w10, [x9, #SDHOST_SDEDM]
    mov x0, #1
    b 9f
4:  bl sdh_now_us
    sub x10, x0, x20
    ldr x11, =500000
    cmp x10, x11
    b.lo 1b
    mov x0, #0
    b 9f
8:  mov x0, #1
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Check the latched transfer status. x0=1 success.
sdh_check_transfer:
    ldr x9, =SDHOST_BASE
    ldr w10, [x9, #SDHOST_SDHSTS]
    tst w10, #SDH_ERR_MASK
    b.ne 1f
    mov x0, #1
    ret
1:  mov x0, #0
    ret

// Poll SDHSTS until one of w0 bits is set. x0=1 found, 0 error/timeout.
sdh_wait_status:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov w19, w0
    ldr x21, =SDHOST_BASE
    bl sdh_now_us
    mov x20, x0
    ldr x22, =1000000
    add x20, x20, x22
1:  ldr w10, [x21, #SDHOST_SDHSTS]
    tst w10, #SDH_ERR_MASK
    b.ne 8f
    tst w10, w19
    b.ne 7f
    bl sdh_now_us
    cmp x0, x20
    b.lo 1b
8:  mov x0, #0
    b 9f
7:  mov x0, #1
9:  ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Wait for the card to finish programming a write.  SDEDM state 1 is the
// controller's write-complete state; only fall back to CMD13 if the poll
// times out.
sdh_wait_ready:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    bl sdh_now_us
    mov x19, x0
    ldr x20, =SDHOST_BASE
1:  ldr w10, [x20, #SDHOST_SDEDM]
    and w11, w10, #0xF
    cmp w11, #1
    b.eq 9f
    ldr w10, [x20, #SDHOST_SDHSTS]
    tst w10, #SDH_ERR_MASK
    b.ne 2f
    bl sdh_now_us
    sub x10, x0, x19
    ldr x11, =2000
    cmp x10, x11
    b.lo 1b
2:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    b sdh_wait_ready_cmd13
9:  mov x0, #1
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Wait for the card to finish programming a write (CMD13).
sdh_wait_ready_cmd13:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    bl sdh_now_us
    mov x19, x0
    ldr x20, =SDHOST_BASE
1:  mov w0, #13
    ldr x9, =sdhost_rca
    ldr w1, [x9]
    mov w2, #1
    mov w3, #0
    bl sdh_issue
    cbz x0, 8f
    tst w1, #0x100
    b.eq 2f
    lsr w10, w1, #9
    and w10, w10, #0xF
    cmp w10, #4
    b.eq 9f
2:  bl sdh_now_us
    sub x10, x0, x19
    ldr x11, =1000000
    cmp x10, x11
    b.lo 1b
8:  mov x0, #0
    b 10f
9:  mov x0, #1
10: ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=first block, x1=buffer, w2=count (1..256) -> x0=1 success.
// Uses CMD25 (open-ended multi-block write) followed by CMD12 stop.
.global sdhost_write_blocks
sdhost_write_blocks:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov w19, w0
    mov x20, x1
    mov w21, w2
    cbz w21, fail
    cmp w21, #256
    b.hi fail
    ldr x9, =sdhost_multi_bad
    ldr w10, [x9]
    cbnz w10, fallback
    ldr x9, =sdh_multi_stage
    mov w10, #1
    str w10, [x9]
    mov w0, w21
    bl sdh_start_transfer
    cbz x0, abort_multi
    ldr x9, =sdh_multi_stage
    mov w10, #2
    str w10, [x9]
    ldr x9, =SDHOST_BASE
    mov w10, #SDH_STATUS_CLEAR
    str w10, [x9, #SDHOST_SDHSTS]
    ldr w10, [x9, #SDHOST_SDHCFG]
    bic w10, w10, #SDH_CFG_BLOCK_IRPT
    orr w10, w10, #SDH_CFG_DATA_IRPT
    str w10, [x9, #SDHOST_SDHCFG]
    mov w0, w19
    bl sdh_address
    mov w1, w0
    mov w0, #25
    mov w2, #1
    mov w3, #2
    bl sdh_issue
    cbz x0, abort_multi
    ldr x9, =sdh_multi_stage
    mov w10, #3
    str w10, [x9]
    // First data-ready flag after CMD25.
    mov w0, #SDH_DATA_FLAG
    bl sdh_wait_status
    cbz x0, abort_multi
    ldr x9, =SDHOST_BASE
    mov w10, #SDH_DATA_FLAG
    str w10, [x9, #SDHOST_SDHSTS]
    // Use block interrupts for subsequent blocks.
    ldr w10, [x9, #SDHOST_SDHCFG]
    bic w10, w10, #SDH_CFG_DATA_IRPT
    orr w10, w10, #SDH_CFG_BLOCK_IRPT
    str w10, [x9, #SDHOST_SDHCFG]
    mov w10, #SDH_BLOCK_IRPT
    str w10, [x9, #SDHOST_SDHSTS]
    // First block.
    mov x0, x20
    mov w1, #512
    bl sdh_write_fifo
    cbz x0, abort_multi
    add x20, x20, #512
    sub w22, w21, #1
1:  mov w0, #SDH_BLOCK_IRPT
    bl sdh_wait_status
    cbz x0, abort_multi
    ldr x9, =SDHOST_BASE
    mov w10, #SDH_BLOCK_IRPT
    str w10, [x9, #SDHOST_SDHSTS]
    cbz w22, 2f
    mov x0, x20
    mov w1, #512
    bl sdh_write_fifo
    cbz x0, abort_multi
    add x20, x20, #512
    sub w22, w22, #1
    b 1b
2:  ldr x9, =sdh_multi_stage
    mov w10, #4
    str w10, [x9]
    mov w0, #0
    bl sdh_force_data_mode
    cbz x0, abort_multi
    ldr x9, =sdh_multi_stage
    mov w10, #5
    str w10, [x9]
    bl sdh_check_transfer
    cbz x0, abort_multi
    ldr x9, =sdh_multi_stage
    mov w10, #7
    str w10, [x9]
    mov w0, #12
    mov w1, #0
    mov w2, #1
    mov w3, #0
    bl sdh_issue
    cbz x0, abort_multi
    bl sdh_wait_ready_cmd13
    cbz x0, abort_multi
    ldr x9, =sdh_multi_stage
    mov w10, #8
    str w10, [x9]
    mov x0, #1
    b out
abort_multi:
    // Stop the card state and permanently fall back to single-block writes.
    mov w0, #12
    mov w1, #0
    mov w2, #1
    mov w3, #0
    bl sdh_issue
    ldr x9, =sdhost_multi_bad
    mov w10, #1
    str w10, [x9]
fallback:
    mov w22, #0
fb_loop:
    cmp w22, w21
    b.hs fb_done
    ldr x9, =sdh_multi_stage
    mov w10, #9
    str w10, [x9]
    add w0, w19, w22
    mov x1, x20
    lsl w10, w22, #9
    add x1, x1, x10
    bl sdhost_write_block
    cbz x0, fail
    add w22, w22, #1
    b fb_loop
fb_done:
    mov x0, #1
    b out
fail:
    mov x0, #0
out:
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=block index, x1=buffer -> x0=1 success.
.global sdhost_read_block
sdhost_read_block:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov w19, w0
    mov x20, x1
    mov w0, #1
    bl sdh_start_transfer
    cbz x0, 8f
    mov w0, w19
    bl sdh_address
    mov w1, w0
    mov w0, #17
    mov w2, #1
    mov w3, #1
    bl sdh_issue
    cbz x0, 8f
    mov x0, x20
    mov x1, #512
    bl sdh_read_fifo
    cbz x0, 8f
    mov w0, #1
    bl sdh_force_data_mode
    cbz x0, 8f
    bl sdh_check_transfer
    b 9f
8:  mov x0, #0
9:  ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=block index, x1=buffer -> x0=1 success.
.global sdhost_write_block
sdhost_write_block:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov w19, w0
    mov x20, x1
    mov w0, #1
    bl sdh_start_transfer
    cbz x0, 8f
    mov w0, w19
    bl sdh_address
    mov w1, w0
    mov w0, #24
    mov w2, #1
    mov w3, #2
    bl sdh_issue
    cbz x0, 8f
    mov x0, x20
    mov x1, #512
    bl sdh_write_fifo
    cbz x0, 8f
    mov w0, #0
    bl sdh_force_data_mode
    cbz x0, 8f
    bl sdh_check_transfer
    cbz x0, 8f
    bl sdh_wait_ready
    b 9f
8:  mov x0, #0
9:  ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Read the 16-byte CSD and derive card capacity in 512-byte sectors.
// CMD9 returns a 136-bit R2 response (nowhere is CSD a data block); the
// controller exposes the four words in SDRSP0..3.  Call this while the card
// is in standby (after CMD3, before CMD7).  Supports CSD v2 (SDHC/SDXC) and
// the common SDSC v1 formula.
.global sdhost_read_csd
sdhost_read_csd:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w0, #9
    ldr x9, =sdhost_rca
    ldr w1, [x9]
    mov w2, #3                    // R2 long response
    mov w3, #0
    bl sdh_issue
    cbz x0, 8f
    ldr x9, =SDHOST_BASE
    ldr w10, [x9, #0x1C]          // CSD[0..3]
    rev w10, w10
    ldr x9, =sdh_csd_buf
    str w10, [x9]
    ldr x9, =SDHOST_BASE
    ldr w10, [x9, #0x18]          // CSD[4..7]
    rev w10, w10
    ldr x9, =sdh_csd_buf
    str w10, [x9, #4]
    ldr x9, =SDHOST_BASE
    ldr w10, [x9, #0x14]          // CSD[8..11]
    rev w10, w10
    ldr x9, =sdh_csd_buf
    str w10, [x9, #8]
    ldr x9, =SDHOST_BASE
    ldr w10, [x9, #0x10]          // CSD[12..15]
    rev w10, w10
    ldr x9, =sdh_csd_buf
    str w10, [x9, #12]
    ldr x9, =sdh_csd_buf
    ldrb w10, [x9]
    and w10, w10, #0xC0
    cmp w10, #0x40
    b.ne 5f
    // CSD v2: C_SIZE is bytes 7..9, big endian; sectors=(C_SIZE+1)*1024
    ldrb w11, [x9, #7]
    lsl w11, w11, #16
    ldrb w12, [x9, #8]
    lsl w12, w12, #8
    orr w11, w11, w12
    ldrb w12, [x9, #9]
    orr w11, w11, w12
    add w11, w11, #1
    lsl w11, w11, #10
    ldr x9, =sdhost_sectors
    str w11, [x9]
    b 9f
5:  // CSD v1: C_SIZE/C_SIZE_MULT/READ_BL_LEN
    ldrb w11, [x9, #5]
    and w11, w11, #0x0F
    ldrb w12, [x9, #6]
    and w12, w12, #0x03
    lsl w12, w12, #10
    ldrb w13, [x9, #7]
    lsl w13, w13, #2
    orr w12, w12, w13
    ldrb w13, [x9, #8]
    lsr w13, w13, #6
    orr w12, w12, w13
    add w12, w12, #1
    ldrb w13, [x9, #9]
    and w13, w13, #0x03
    lsl w13, w13, #1
    ldrb w14, [x9, #10]
    lsr w14, w14, #7
    orr w13, w13, w14
    add w13, w13, #2
    add w13, w13, w11
    sub w13, w13, #9
    lsl w12, w12, w13
    ldr x9, =sdhost_sectors
    str w12, [x9]
9:  mov x0, #1
    b 10f
8:  mov x0, #0
10: ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Initialize the SDHOST controller and card. x0=1 ready, 0 no card/error.
// Switch the card to high-speed mode with CMD6 SWITCH_FUNC and read its
// 512-byte function status block. Returns x0=1 if the command/data path
// succeeded; the caller raises the clock only on success.
sdh_set_high_speed:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    ldr x9, =sdh_hs_stage
    str wzr, [x9]
    ldr x9, =sdh_hs_sw13
    str wzr, [x9]
    ldr x9, =sdh_hs_sw16
    str wzr, [x9]
    ldr x9, =sdh_hs_hsts
    str wzr, [x9]
    // CMD6 SWITCH_FUNC returns a 512-bit (64-byte) status block, not a
    // full 512-byte data block.
    bl sdh_wait_cmd_idle
    cbz x0, 8f
    ldr x9, =SDHOST_BASE
    mov w10, #64
    str w10, [x9, #SDHOST_SDHBCT]
    mov w10, #1
    str w10, [x9, #SDHOST_SDHBLC]
    ldr x9, =sdh_hs_stage
    mov w10, #1
    str w10, [x9]
    mov w0, #6
    ldr w1, =0x80FFFFF1          // set high-speed access-mode function
    mov w2, #1
    mov w3, #1                   // read the 512-byte switch status
    bl sdh_issue
    cbz x0, 8f
    ldr x9, =sdh_hs_stage
    mov w10, #2
    str w10, [x9]
    ldr x0, =sdh_test_buf
    mov x1, #64
    bl sdh_read_fifo
    cbz x0, 8f
    ldr x9, =sdh_test_buf
    ldrb w10, [x9, #13]
    ldr x9, =sdh_hs_sw13
    str w10, [x9]
    ldr x9, =sdh_test_buf
    ldrb w10, [x9, #16]
    ldr x9, =sdh_hs_sw16
    str w10, [x9]
    ldr x9, =sdh_hs_stage
    mov w10, #3
    str w10, [x9]
    mov w0, #1
    bl sdh_force_data_mode
    cbz x0, 8f
    ldr x9, =sdh_hs_stage
    mov w10, #4
    str w10, [x9]
    bl sdh_check_transfer
    cbnz x0, hs_after_check
    // High-speed switch status data is valid; the remaining CRC16 bit can be
    // set by forcing the data FSM after the status block.  Accept only that.
    ldr x9, =SDHOST_BASE
    ldr w10, [x9, #SDHOST_SDHSTS]
    ldr x9, =sdh_hs_hsts
    str w10, [x9]
    and w11, w10, #SDH_ERR_MASK
    cmp w11, #0x20
    b.ne 8f
    ldr x9, =SDHOST_BASE
    mov w10, #SDH_STATUS_CLEAR
    str w10, [x9, #SDHOST_SDHSTS]
hs_after_check:
    ldr x9, =sdh_hs_stage
    mov w10, #5
    str w10, [x9]
    bl sdh_wait_ready_cmd13
    cbz x0, 8f
    ldr x9, =sdh_hs_stage
    mov w10, #6
    str w10, [x9]
    mov x0, #1
    b 9f
8:  mov x0, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Request 4-bit card mode (ACMD6) and configure the host 4-bit bus.
sdh_set_bus_width:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w0, #55
    ldr x9, =sdhost_rca
    ldr w1, [x9]
    mov w2, #1
    mov w3, #0
    bl sdh_issue
    cbz x0, 8f
    mov w0, #6
    mov w1, #2
    mov w2, #1
    mov w3, #0
    bl sdh_issue
    cbz x0, 8f
    ldr x9, =SDHOST_BASE
    ldr w10, [x9, #SDHOST_SDHCFG]
    orr w10, w10, #0xE
    str w10, [x9, #SDHOST_SDHCFG]
    mov x0, #1
    b 9f
8:  mov x0, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Boot-time 256-block CMD25 probe. Uses the gap before the raw store.
// Prints: V2 SDHOST multi=1|0 stage=N readback=1|0 cfg=... div=...
sdhost_probe_multi:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    ldr x19, =sdh_probe_buf
    ldr x10, =0xA5A5A5A5A5A5A5A5
    mov x11, #0
1:  str x10, [x19, x11, lsl #3]
    add x11, x11, #1
    cmp x11, #16384
    b.lo 1b
    ldr w0, =0x20300
    mov x1, x19
    mov w2, #256
    bl sdhost_write_blocks
    ldr x9, =sdhost_multi_bad
    ldr w20, [x9]
    mov w22, #0
    cbnz w20, probe_print
    ldr w0, =0x203FF
    ldr x1, =sdh_test_buf
    bl sdhost_read_block
    cbz x0, probe_rb_cmdfail
    ldr x9, =sdh_test_buf
    ldr x10, [x9]
    ldr x11, =0xA5A5A5A5A5A5A5A5
    cmp x10, x11
    b.ne probe_rb_mismatch
    mov w22, #1
    b probe_print
probe_rb_cmdfail:
    mov w22, #2
    b probe_rb_fail
probe_rb_mismatch:
    mov w22, #3
probe_rb_fail:
    ldr x9, =sdhost_multi_bad
    mov w10, #1
    str w10, [x9]
probe_print:
    ldr x0, =sdh_msg_probe
    bl puts
    ldr x9, =sdhost_multi_bad
    ldr w0, [x9]
    cmp w0, #0
    cset w0, eq
    bl putu
    ldr x0, =sdh_msg_stage
    bl puts
    ldr x9, =sdh_multi_stage
    ldr w0, [x9]
    bl putu
    ldr x0, =sdh_msg_readback
    bl puts
    mov w0, w22
    bl putu
    ldr x0, =sdh_msg_cfg
    bl puts
    ldr x9, =SDHOST_BASE
    ldr w0, [x9, #SDHOST_SDHCFG]
    bl putu
    ldr x0, =sdh_msg_div
    bl puts
    ldr x9, =SDHOST_BASE
    ldr w0, [x9, #SDHOST_SDCDIV]
    bl putu
    ldr x0, =sdh_msg_hs
    bl puts
    ldr x9, =sdh_hs_stage
    ldr w0, [x9]
    bl putu
    ldr x0, =sdh_msg_hsok
    bl puts
    ldr x9, =sdh_hs_ok
    ldr w0, [x9]
    bl putu
    ldr x0, =sdh_msg_sw13
    bl puts
    ldr x9, =sdh_hs_sw13
    ldr w0, [x9]
    bl putu
    ldr x0, =sdh_msg_sw16
    bl puts
    ldr x9, =sdh_hs_sw16
    ldr w0, [x9]
    bl putu
    ldr x0, =sdh_msg_hsts
    bl puts
    ldr x9, =sdh_hs_hsts
    ldr w0, [x9]
    bl putu
    ldr x0, =sdh_msg_nl
    bl puts
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

.global sdhost_init
sdhost_init:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    // The boot firmware has already powered the slot; the mailbox call is
    // best-effort and may be unsupported on a given QEMU/machine build.
    bl sdh_power_on
    ldr x9, =sdh_power_ok
    str x0, [x9]
    ldr x9, =sdh_stage
    mov w10, #1
    str w10, [x9]
    bl sdh_get_clock
    ldr x9, =sdh_stage
    mov w10, #2
    str w10, [x9]
    bl sdh_gpio_route
    ldr x9, =sdh_stage
    mov w10, #3
    str w10, [x9]
    bl sdh_reset
    ldr x9, =sdh_stage
    mov w10, #4
    str w10, [x9]
    ldr x9, =SDHOST_BASE
    mov w10, #0x40A             // busy irq + wide internal + slow card
    str w10, [x9, #SDHOST_SDHCFG]
    ldr w0, =400000
    bl sdh_set_clock
    ldr x9, =sdh_stage
    mov w10, #5
    str w10, [x9]
    mov w0, #0
    mov w1, #0
    mov w2, #0
    mov w3, #0
    bl sdh_issue                 // CMD0
    cbz x0, 8f
    ldr x9, =sdh_stage
    mov w10, #6
    str w10, [x9]
    mov w0, #8
    mov w1, #0x1AA
    mov w2, #1
    mov w3, #0
    bl sdh_issue                 // CMD8
    cbz x0, 8f
    ldr x9, =sdh_stage
    mov w10, #7
    str w10, [x9]
    mov w19, #0
1:  mov w0, #55
    mov w1, #0
    mov w2, #1
    mov w3, #0
    bl sdh_issue                 // CMD55
    cbz x0, 8f
    mov w0, #1
    bl sdh_delay_ms
    mov w0, #41
    ldr w1, =0x51FF8000
    mov w2, #1
    mov w3, #0
    bl sdh_issue                 // ACMD41
    cbz x0, 8f
    tst w1, #0x80000000
    b.eq 3f
    mov w20, w1
    b 2f
3:  add w19, w19, #1
    cmp w19, #100
    b.hs 8f
    mov w0, #10
    bl sdh_delay_ms
    b 1b
2:  ldr x9, =sdh_stage
    mov w10, #8
    str w10, [x9]
    mov w0, #2
    mov w1, #0
    mov w2, #3
    mov w3, #0
    bl sdh_issue                 // CMD2 long
    cbz x0, 8f
    ldr x9, =sdh_stage
    mov w10, #9
    str w10, [x9]
    mov w0, #3
    mov w1, #0
    mov w2, #1
    mov w3, #0
    bl sdh_issue                 // CMD3
    cbz x0, 8f
    ldr x9, =sdh_stage
    mov w10, #10
    str w10, [x9]
    ldr x9, =sdhost_rca
    and w10, w1, #0xFFFF0000
    str w10, [x9]
    bl sdhost_read_csd
    mov w0, #7
    ldr x9, =sdhost_rca
    ldr w1, [x9]
    mov w2, #2
    mov w3, #0
    bl sdh_issue                 // CMD7 select
    cbz x0, 8f
    ldr x9, =sdh_stage
    mov w10, #11
    str w10, [x9]
    ldr w0, =25000000
    bl sdh_set_clock
    bl sdh_set_bus_width
    bl sdh_set_high_speed
    ldr x9, =sdh_hs_ok
    str w0, [x9]
    cbz x0, 1f
    ldr w0, =50000000
    bl sdh_set_clock
1:  ldr x9, =sdhost_high_capacity
    tst w20, #0x40000000
    cset w10, ne
    str w10, [x9]
    ldr x9, =sdhost_ready
    mov w10, #1
    str w10, [x9]
    ldr x9, =sdhost_present
    str w10, [x9]
    bl sdhost_probe_multi
    mov x0, #1
    b 9f
8:  ldr x9, =sdhost_ready
    str xzr, [x9]
    mov x0, #0
9:  ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Simple driver selftest. Reads block 0 and writes/reads back one scratch
// sector at SDH_DATA_LBA.  Build with SDHOST_SELFTEST=1 to call it.
.global sdhost_selftest
sdhost_selftest:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    bl sdhost_init
    mov w19, w0
    ldr x0, =sdh_msg_ready
    bl puts
    mov w0, w19
    bl putu
    ldr x0, =sdh_msg_stage
    bl puts
    ldr x9, =sdh_stage
    ldr w0, [x9]
    bl putu
    ldr x0, =sdh_msg_cmd
    bl puts
    ldr x9, =sdh_last_cmd
    ldr w0, [x9]
    bl putu
    ldr x0, =sdh_msg_resp
    bl puts
    ldr x9, =sdh_last_resp
    ldr w0, [x9]
    bl putu
    ldr x0, =sdh_msg_power
    bl puts
    ldr x9, =sdh_power_ok
    ldr w0, [x9]
    bl putu
    ldr x0, =sdh_msg_base
    bl puts
    ldr x9, =sdhost_base_clock
    ldr w0, [x9]
    bl putu
    // raw SDHOST registers (hex)
    ldr x0, =sdh_msg_regs
    bl puts
    ldr x9, =SDHOST_BASE
    ldr w0, [x9, #SDHOST_SDCMD]
    bl puthex64
    ldr x0, =sdh_msg_comma
    bl puts
    ldr x9, =SDHOST_BASE
    ldr w0, [x9, #SDHOST_SDHSTS]
    bl puthex64
    ldr x0, =sdh_msg_comma
    bl puts
    ldr x9, =SDHOST_BASE
    ldr w0, [x9, #SDHOST_SDHCFG]
    bl puthex64
    ldr x0, =sdh_msg_comma
    bl puts
    ldr x9, =SDHOST_BASE
    ldr w0, [x9, #SDHOST_SDCDIV]
    bl puthex64
    ldr x0, =sdh_msg_comma
    bl puts
    ldr x9, =SDHOST_BASE
    ldr w0, [x9, #SDHOST_SDTOUT]
    bl puthex64
    ldr x0, =sdh_msg_comma
    bl puts
    ldr x9, =GPIO_BASE
    ldr w0, [x9, #GPIO_GPFSEL4]
    bl puthex64
    ldr x0, =sdh_msg_comma
    bl puts
    ldr x9, =GPIO_BASE
    ldr w0, [x9, #GPIO_GPFSEL5]
    bl puthex64
    ldr x0, =sdh_msg_comma
    bl puts
    ldr x9, =SDHOST_BASE
    ldr w0, [x9, #SDHOST_SDVDD]
    bl puthex64
    ldr x0, =sdh_msg_nl
    bl puts
    cbz w19, 8f
    ldr x0, =sdh_msg_high
    bl puts
    ldr x9, =sdhost_high_capacity
    ldr w0, [x9]
    bl putu
    ldr x0, =sdh_msg_sectors
    bl puts
    ldr x9, =sdhost_sectors
    ldr w0, [x9]
    bl putu
    mov w0, #0
    ldr x1, =sdh_test_buf
    bl sdhost_read_block
    mov w20, w0
    ldr x0, =sdh_msg_read
    bl puts
    mov w0, w20
    bl putu
    cbz w20, 8f
    // Fill the scratch buffer with a known 64-bit pattern.
    ldr x9, =sdh_test_buf
    ldr x10, =0x1122334455667788
    str x10, [x9]
    ldr w0, =SDH_SCRATCH_LBA
    ldr x1, =sdh_test_buf
    bl sdhost_write_block
    mov w21, w0
    cbz w21, 8f
    ldr x9, =sdh_test_buf
    str xzr, [x9]
    ldr w0, =SDH_SCRATCH_LBA
    ldr x1, =sdh_test_buf
    bl sdhost_read_block
    mov w22, w0
    cbz w22, 8f
    ldr x9, =sdh_test_buf
    ldr x10, [x9]
    ldr x11, =0x1122334455667788
    cmp x10, x11
    b.ne 8f
    ldr x0, =sdh_msg_write
    bl puts
    mov w0, w21
    bl putu
    ldr x0, =sdh_msg_rb
    bl puts
    mov w0, w22
    bl putu
    ldr x0, =sdh_msg_nl
    bl puts
    // CMD25 multi-block write and single-block readback.
    ldr x9, =sdh_multi_buf
    ldr x10, =0x1122334455667788
    str x10, [x9]
    ldr x10, =0x99AABBCCDDEEFF00
    str x10, [x9, #512]
    ldr w0, =0x203FD
    ldr x1, =sdh_multi_buf
    mov w2, #2
    bl sdhost_write_blocks
    mov w21, w0
    ldr x0, =sdh_msg_multi
    bl puts
    mov w0, w21
    bl putu
    ldr x0, =sdh_msg_comma
    bl puts
    ldr x9, =sdh_multi_stage
    ldr w0, [x9]
    bl putu
    ldr x0, =sdh_msg_nl
    bl puts
    cbz w21, 8f
    ldr w0, =0x203FD
    ldr x1, =sdh_test_buf
    bl sdhost_read_block
    cbz x0, 8f
    ldr x9, =sdh_test_buf
    ldr x10, [x9]
    ldr x11, =0x1122334455667788
    cmp x10, x11
    b.ne 8f
    ldr w0, =0x203FE
    ldr x1, =sdh_test_buf
    bl sdhost_read_block
    cbz x0, 8f
    ldr x9, =sdh_test_buf
    ldr x10, [x9]
    ldr x11, =0x99AABBCCDDEEFF00
    cmp x10, x11
    b.ne 8f
    bl storage_selftest
    bl arddisk_selftest
    mov x0, #1
    b 9f
8:  ldr x0, =sdh_msg_nl
    bl puts
    mov x0, #0
9:  ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

.section .rodata
sdh_msg_ready: .asciz "V2 SDHOST ready="
sdh_msg_stage: .asciz " stage="
sdh_msg_cmd:   .asciz " lastcmd="
sdh_msg_resp:  .asciz " lastresp="
sdh_msg_high:  .asciz " high="
sdh_msg_sectors: .asciz " sectors="
sdh_msg_power: .asciz " power="
sdh_msg_base:  .asciz " base="
sdh_msg_regs:  .asciz " regs="
sdh_msg_comma: .asciz ","
sdh_msg_read:  .asciz " read="
sdh_msg_write: .asciz " write="
sdh_msg_rb:    .asciz " readback="
sdh_msg_multi: .asciz " multi="
sdh_msg_probe: .asciz "V2 SDHOST multi="
sdh_msg_readback: .asciz " readback="
sdh_msg_cfg:   .asciz " cfg="
sdh_msg_div:   .asciz " div="
sdh_msg_hs:    .asciz " hs="
sdh_msg_hsok:  .asciz " hsok="
sdh_msg_sw13:  .asciz " sw13="
sdh_msg_sw16:  .asciz " sw16="
sdh_msg_hsts:  .asciz " hsts="
sdh_msg_nl:    .asciz "\n"
