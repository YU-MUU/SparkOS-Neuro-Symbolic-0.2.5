// SparkOS S0: ARM64 boot entry.
// The board profile is selected at assemble time from kernel/board/<board>/.
.include "board.inc"

.section .text.boot, "ax"
.global _start
_start:
    // Spark owns exactly one core. Secondary cores park in WFE until a
    // scheduler explicitly releases them.
    mrs x0, mpidr_el1
    and x0, x0, #0xff
    cbnz x0, park_core

    // QEMU raspi3b starts at EL3; Raspberry Pi firmware starts at EL2.
    // Spark runs at EL1, so drop through whichever levels are present.
    mrs x0, CurrentEL
    lsr x0, x0, #2
    cmp x0, #3
    b.eq from_el3
    cmp x0, #2
    b.eq el2_entry

el1_entry:
    ldr x0, =stack_top
    mov sp, x0
    // Firmware may leave alignment checking on (QEMU does not).
    // Clear SCTLR_EL1.A (bit 1) and SA (bit 3).
    mrs x0, sctlr_el1
    bic x0, x0, #(1 << 1)
    bic x0, x0, #(1 << 3)
    msr sctlr_el1, x0
    isb
    // 允许 EL0/EL1 使用 FP 与 SIMD（CPACR_EL1.FPEN=0b11）。
    // 不开的话，将来任何 NEON 指令都会 trap。
    mov x0, #(3 << 20)
    msr cpacr_el1, x0
    isb
.if BOARD_IS_RPI3
    // Preserve any dirty firmware cache lines before the uncached BSS clear.
    bl cache_clean_inval_all
.endif
    // clear bss
    ldr x0, =__bss_start
    ldr x1, =__bss_end
    mov x2, #0
1:  cmp x0, x1
    b.hs 2f
    str x2, [x0], #8
    b 1b
2:
.if BOARD_IS_RPI3
    bl mmu_init
.endif
    bl uart_init
    ldr x0, =banner
    bl puts
    // vector table
    ldr x0, =vectors
    msr vbar_el1, x0
    isb
    ldr x0, =msg_vectors
    bl puts
    mrs x0, CurrentEL
    lsr x0, x0, #2
    mov x20, x0
    ldr x0, =msg_el
    bl puts
    mov x0, x20
    bl putu
    ldr x0, =newline
    bl puts
    // timer frequency
    mrs x0, cntfrq_el0
    mov x20, x0
    ldr x0, =msg_freq
    bl puts
    mov x0, x20
    bl putu
    ldr x0, =newline
    bl puts
    // exception test: svc #0
    // On the real Pi 3B this returns to the same PC in the current handler
    // (QEMU returns to the next instruction), looping "sync exception".
    // Keep the SVC self-test on QEMU only.
.if BOARD_IS_RPI3
    ldr x0, =msg_svc_skip
    bl puts
.else
    ldr x0, =msg_svc
    bl puts
    svc #0
    ldr x0, =msg_after_svc
    bl puts
.endif
    // timer poll: wait for a delta
    mrs x0, cntpct_el0
    mov x19, x0
    mov x20, #0
3:  mrs x0, cntpct_el0
    sub x0, x0, x19
    movz x1, #0x4240
    movk x1, #0xF, lsl #16
    cmp x0, x1
    b.lo 3b
    ldr x0, =msg_timer
    bl puts
    // physical allocator
    bl mm_init
    mov x0, #3
    bl mm_alloc_pages
    mov x20, x0
    ldr x0, =msg_alloc
    bl puts
    mov x0, x20
    bl putu
    ldr x0, =newline
    bl puts
    ldr x0, =msg_done
    bl puts
    bl v1_fill
    bl s4_unified
4:  wfi
    b 4b

// ------------------------- EL drop -------------------------
// SCR_EL3: NS=1, RW=1 (EL2 is AArch64), IRQ/FIQ left routed to EL2.
from_el3:
    mov x0, #1
    orr x0, x0, #(1 << 10)
    msr scr_el3, x0
    ldr x0, =el2_entry
    msr elr_el3, x0
    mov x0, #0x3c9              // EL2h, DAIF masked
    msr spsr_el3, x0
    isb
    eret

// HCR_EL2.RW=1; allow EL1 to use the physical counter and timer.
el2_entry:
    mov x0, #(1 << 31)
    msr hcr_el2, x0
    mov x0, #3                  // CNTHCTL_EL2.EL1PCTEN | EL1PCEN
    msr cnthctl_el2, x0
    ldr x0, =el1_entry
    msr elr_el2, x0
    mov x0, #0x3c5              // EL1h, DAIF masked
    msr spsr_el2, x0
    isb
    eret

park_core:
    wfe
    b park_core

// ------------------------- UART -------------------------
uart_init:
.if BOARD_IS_RPI3
    // GPIO14/15 -> ALT0 = PL011 TXD0/RXD0.
    // The Pi 3 firmware may leave the header on the mini UART (ALT5), so the
    // kernel selects the PL011 function explicitly instead of trusting it.
    ldr x0, =GPIO_BASE
    ldr w1, [x0, #GPIO_FSEL1]
    mov w2, #0x3F
    lsl w2, w2, #12             // GPIO14..15 field mask
    bic w1, w1, w2
    mov w2, #0x24
    lsl w2, w2, #12             // GPIO14=ALT0, GPIO15=ALT0
    orr w1, w1, w2
    str w1, [x0, #GPIO_FSEL1]
.endif
    ldr x0, =UART_BASE
    mov w1, #0
    str w1, [x0, #0x30]      // CR
    mov w1, #UART_IBRD
    str w1, [x0, #0x24]
    mov w1, #UART_FBRD
    str w1, [x0, #0x28]
    mov w1, #0x70            // 8N1
    str w1, [x0, #0x2c]
    mov w1, #0x301           // UARTEN|TXE|RXE
    str w1, [x0, #0x30]
    ret
.global putc
putc:
    ldr x1, =UART_BASE
1:  ldr w2, [x1, #0x18]      // FR
    tbnz w2, #5, 1b           // TXFF
    str w0, [x1, #0]
    ret
.global puts
puts:
    stp x19, x30, [sp, #-16]!
    mov x19, x0
1:  ldrb w0, [x19], #1
    cbz w0, 2f
    bl putc
    b 1b
2:  ldp x19, x30, [sp], #16
    ret
.global putu
putu:
    stp x19, x30, [sp, #-16]!
    sub sp, sp, #64
    mov x9, x0
    mov x19, sp
    add x19, x19, #63
    mov w3, #0
    strb w3, [x19]
    mov w4, #10
1:  udiv w5, w9, w4
    msub w6, w5, w4, w9
    add w6, w6, #'0'
    sub x19, x19, #1
    strb w6, [x19]
    mov w9, w5
    cbnz w9, 1b
2:  ldrb w0, [x19], #1
    cbz w0, 3f
    bl putc
    b 2b
3:  add sp, sp, #64
    ldp x19, x30, [sp], #16
    ret

// x0 = 64-bit value, print 16 lowercase hex digits (no newline).
.global puthex64
puthex64:
    stp x19, x30, [sp, #-16]!
    stp x20, x21, [sp, #-16]!
    mov x19, x0
    mov w20, #60
1:  lsr x21, x19, x20
    and w0, w21, #0xf
    ldr x1, =hex_digits
    ldrb w0, [x1, x0]
    bl putc
    subs w20, w20, #4
    b.ge 1b
    ldp x20, x21, [sp], #16
    ldp x19, x30, [sp], #16
    ret

// ------------------------- vectors -------------------------
.align 11
vectors:
    b vec_sync
    .space 0x7c
    b vec_irq
    .space 0x7c
    b vec_fiq
    .space 0x7c
    b vec_err
    .space 0x7c
    b vec_sync
    .space 0x7c
    b vec_irq
    .space 0x7c
    b vec_fiq
    .space 0x7c
    b vec_err
    .space 0x7c
    b vec_sync
    .space 0x7c
    b vec_irq
    .space 0x7c
    b vec_fiq
    .space 0x7c
    b vec_err
    .space 0x7c
    b vec_sync
    .space 0x7c
    b vec_irq
    .space 0x7c
    b vec_fiq
    .space 0x7c
    b vec_err
    .space 0x7c

vec_sync:
.if BOARD_IS_RPI3
    // Diagnostic sync-exception stop for the physical board.  The old
    // handler returned to the same ELR, which made a real fault print
    // "sync exception" forever and hid the cause.  Print ESR/ELR/FAR/SPSR
    // once, then stop.
    stp x29, x30, [sp, #-16]!
    ldr x0, =msg_sync
    bl puts
    ldr x0, =msg_esr
    bl puts
    mrs x0, esr_el1
    bl puthex64
    ldr x0, =newline
    bl puts
    ldr x0, =msg_elr
    bl puts
    mrs x0, elr_el1
    bl puthex64
    ldr x0, =newline
    bl puts
    ldr x0, =msg_far
    bl puts
    mrs x0, far_el1
    bl puthex64
    ldr x0, =newline
    bl puts
    ldr x0, =msg_spsr
    bl puts
    mrs x0, spsr_el1
    bl puthex64
    ldr x0, =newline
    bl puts
    ldr x0, =msg_halt
    bl puts
1:  wfi
    b 1b
.else
    // QEMU SVC self-test: print and return to the next instruction.
    stp x29, x30, [sp, #-16]!
    ldr x0, =msg_sync
    bl puts
    ldp x29, x30, [sp], #16
    eret
.endif
vec_irq:
    b s2_irq_handler
vec_fiq:
    stp x29, x30, [sp, #-16]!
    ldr x0, =msg_fiq
    bl puts
    ldp x29, x30, [sp], #16
    eret
vec_err:
    stp x29, x30, [sp, #-16]!
    ldr x0, =msg_err
    bl puts
    ldp x29, x30, [sp], #16
1:  wfi
    b 1b

// ------------------------- mm -------------------------
mm_init:
    ldr x0, =__kernel_end
    add x0, x0, #4095
    and x0, x0, #~4095
    ldr x1, =heap_next
    str x0, [x1]
    ret
mm_alloc_pages:
    // x0 = pages, returns address
    // 越过 BOARD_RAM_TOP 就停下，不写进 GPU 保留区。
    ldr x1, =heap_next
    ldr x2, [x1]
    lsl x3, x0, #12
    add x4, x2, x3
    ldr x5, =BOARD_RAM_TOP
    cmp x4, x5
    b.ls 1f
    ldr x0, =msg_oom
    bl puts
2:  wfi
    b 2b
1:  str x4, [x1]
    mov x0, x2
    ret

// ------------------------- MMU / caches -------------------------
// rpi3 only.  Clean+invalidate all data/unified caches by set/way, then
// build an identity map:
//   0x00000000-0x3C000000  Normal WB WA (RAM, kernel, BSS)
//   0x3C000000-0x40000000  Device (GPU reserve + peripherals)
//   0x40000000-0x80000000  Device (QA7 local peripherals)
cache_clean_inval_all:
    mrs x0, clidr_el1
    ubfx x3, x0, #24, #3          // LoC
    lsl x3, x3, #1                // 2 * cache level
    cbz x3, 5f
    mov x10, #0
    mov x8, #1
1:  add x2, x10, x10, lsr #1      // 3 * level
    lsr x1, x0, x2
    and x1, x1, #7                // Ctype
    cmp x1, #2                    // data or unified cache?
    b.lo 4f
    msr csselr_el1, x10
    isb
    mrs x1, ccsidr_el1
    and x2, x1, #7
    add x2, x2, #4                // log2(line bytes)
    ubfx x4, x1, #3, #10          // associativity - 1
    clz w5, w4
    lsl x9, x4, x5                // aligned max way number + level
    orr x9, x9, x10
    lsl x16, x8, x5               // way decrement
    ubfx x6, x1, #13, #15         // sets - 1
    lsl x17, x8, x2               // set decrement
    dsb sy
2:  lsl x7, x6, x2
3:  orr x11, x9, x7
    dc cisw, x11
    subs x7, x7, x17
    b.hs 3b
    subs x9, x9, x16
    b.hs 2b
4:  add x10, x10, #2
    cmp x3, x10
    b.hi 1b
    msr csselr_el1, xzr
    dsb sy
    isb
5:  ret

mmu_init:
    // Attr0 = Normal WB WA (0xff), Attr1 = Device-nGnRnE (0x00).
    mov x0, #0xff
    msr mair_el1, x0

    ldr x0, =mmu_l1_table
    ldr x1, =mmu_l2_table
    orr x2, x1, #3
    str x2, [x0]                  // L1[0] -> L2 table
    ldr x2, =0x40000405
    str x2, [x0, #8]              // L1[1] 1 GiB Device block

    mov x3, #0
    mov x4, #0
    ldr x5, =0x3C000000
    ldr x6, =0x40000000
1:  cmp x4, x5
    b.hs 2f
    ldr x7, =0x701
    orr x7, x4, x7                // Normal, Inner Shareable, AF
    b 3f
2:  ldr x7, =0x405
    orr x7, x4, x7                // Device, AF
3:  str x7, [x1, x3, lsl #3]
    add x4, x4, #0x200000
    add x3, x3, #1
    cmp x4, x6
    b.lo 1b
    dsb sy

    // 39-bit VA, 4 KiB granule, WB cacheable, inner-shareable, 40-bit PA.
    ldr x0, =0x200993519
    msr tcr_el1, x0
    ldr x0, =mmu_l1_table
    msr ttbr0_el1, x0
    msr ttbr1_el1, xzr
    isb
    tlbi vmalle1
    dsb ish
    isb

    mrs x0, sctlr_el1
    ldr x1, =0x1005
    orr x0, x0, x1                // M, C, I
    msr sctlr_el1, x0
    isb
    ic iallu
    dsb ish
    isb
    ret

.section .rodata
banner:
.if BOARD_IS_RPI3
    .asciz "\nSparkOS V2 [rpi3]\n"
.else
    .asciz "\nSparkOS V2 [virt]\n"
.endif
msg_vectors: .asciz "vectors ok\n"
msg_el: .asciz "EL="
msg_freq: .asciz "cntfrq="
msg_svc: .asciz "svc test\n"
.if BOARD_IS_RPI3
msg_svc_skip: .asciz "svc test skipped on rpi3\n"
.endif
msg_after_svc: .asciz "svc returned\n"
msg_timer: .asciz "timer ok\n"
msg_alloc: .asciz "alloc pages at "
msg_done: .asciz "S0 done\n"
.global newline
newline: .asciz "\n"
msg_sync: .asciz "sync exception\n"
msg_esr:  .asciz "ESR_EL1=0x"
msg_elr:  .asciz "ELR_EL1=0x"
msg_far:  .asciz "FAR_EL1=0x"
msg_spsr: .asciz "SPSR_EL1=0x"
msg_halt: .asciz "sync exception halted\n"
hex_digits: .asciz "0123456789abcdef"
msg_irq: .asciz "irq\n"
msg_fiq: .asciz "fiq\n"
msg_err: .asciz "serror\n"
msg_oom: .asciz "oom: heap would exceed BOARD_RAM_TOP\n"
msg_stack: .asciz "stack overflow\n"

.section .bss
.align 12
// MMU is enabled with identity mappings; this page is not yet a permission-
// based stack guard.  A real guard needs a separate unmapped page policy.
stack_guard: .skip 4096
.global stack_low
stack_low:
stack: .skip 65536
stack_top:
heap_next: .skip 8
.align 12
mmu_l1_table: .skip 4096
.align 12
mmu_l2_table: .skip 4096
