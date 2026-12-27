// SparkOS PCA9685 servo driver (I2C1 / BSC1 on GPIO2/3).
// Direct API, not wired into actuator_write and not hardware-verified.
// Use only with the PCA9685 powered and the Pi ground/common ground.
.equ GPIO_FSEL0, 0x3F200000
.equ BSC1_BASE,  0x3F804000
.equ BSC_C,      0x00
.equ BSC_S,      0x04
.equ BSC_DLEN,   0x08
.equ BSC_A,      0x0C
.equ BSC_FIFO,   0x10
.equ BSC_DIV,    0x14
.equ PCA_ADDR,   0x40
.equ PCA_MODE1,  0x00
.equ PCA_MODE2,  0x01
.equ PCA_PRESCALE, 0xFE
.equ PCA_LED0,   0x06

.section .text
pca_i2c_init:
    ldr x9, =GPIO_FSEL0
    ldr w10, [x9]
    ldr w11, =0x00000FC0
    bic w10, w10, w11
    ldr w11, =0x00000900       // GPIO2/3 ALT0
    orr w10, w10, w11
    str w10, [x9]
    ldr x9, =BSC1_BASE
    mov w10, #4000
    str w10, [x9, #BSC_DIV]
    mov w10, #0x8000
    str w10, [x9, #BSC_C]
    ret

// w0=7-bit addr, x1=buffer, w2=len -> x0=1 success.
pca_i2c_tx:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    ldr x19, =BSC1_BASE
    mov w20, w0
    mov x21, x1
    mov w22, w2
    mov x23, #0
    ldr x24, =0x00400000
    mov w10, #0x302
    str w10, [x19, #BSC_S]
    str w20, [x19, #BSC_A]
    str w22, [x19, #BSC_DLEN]
    mov w10, #0x8000
    orr w10, w10, #0x30
    orr w10, w10, #0x80
    str w10, [x19, #BSC_C]
1:  ldr w10, [x19, #BSC_S]
    tst w10, #0x100
    b.ne 8f
    tst w10, #0x200
    b.ne 8f
    tst w10, #0x10
    b.eq 2f
    cmp w23, w22
    b.hs 2f
    ldrb w11, [x21, x23]
    str w11, [x19, #BSC_FIFO]
    add w23, w23, #1
2:  tst w10, #0x02
    b.eq 3f
    cmp w23, w22
    b.hs 9f
3:  subs w24, w24, #1
    b.ne 1b
    b 8f
9:  mov w10, #0x302
    str w10, [x19, #BSC_S]
    mov x0, #1
    b 10f
8:  mov w10, #0x8000
    orr w10, w10, #0x30
    str w10, [x19, #BSC_C]
    mov w10, #0x302
    str w10, [x19, #BSC_S]
    mov x0, #0
10: ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=register, w1=value -> x0=1/0.
pca_write_reg:
    stp x29, x30, [sp, #-16]!
    sub sp, sp, #16
    strb w0, [sp]
    strb w1, [sp, #1]
    mov w0, #PCA_ADDR
    mov x1, sp
    mov w2, #2
    bl pca_i2c_tx
    add sp, sp, #16
    ldp x29, x30, [sp], #16
    ret

.global pca9685_init
pca9685_init:
    stp x29, x30, [sp, #-16]!
    bl pca_i2c_init
    mov w0, #PCA_MODE1
    mov w1, #0x10               // sleep to write prescale
    bl pca_write_reg
    mov w0, #PCA_PRESCALE
    mov w1, #0x79               // ~50 Hz at 25 MHz
    bl pca_write_reg
    mov w0, #PCA_MODE1
    mov w1, #0x20               // wake, auto-increment
    bl pca_write_reg
    mov w0, #PCA_MODE2
    mov w1, #0x04               // totem-pole outputs
    bl pca_write_reg
    ldp x29, x30, [sp], #16
    ret

// w0=channel 0..15, w1=angle 0..180.  Writes LEDn_ON=0, LEDn_OFF=count.
.global pca9685_set_servo
pca9685_set_servo:
    stp x29, x30, [sp, #-16]!
    mov w9, w0
    cmp w9, #15
    b.ls 1f
    mov w9, #15
1:  mov w10, w1
    cmp w10, #180
    b.ls 2f
    mov w10, #180
2:  mov w11, #410
    mul w10, w10, w11
    mov w11, #180
    udiv w10, w10, w11
    add w10, w10, #102
    lsl w11, w9, #2
    add w11, w11, #PCA_LED0
    sub sp, sp, #16
    strb w11, [sp]
    strb wzr, [sp, #1]
    strb wzr, [sp, #2]
    strb w10, [sp, #3]
    lsr w12, w10, #8
    strb w12, [sp, #4]
    mov w0, #PCA_ADDR
    mov x1, sp
    mov w2, #5
    bl pca_i2c_tx
    add sp, sp, #16
    ldp x29, x30, [sp], #16
    ret
