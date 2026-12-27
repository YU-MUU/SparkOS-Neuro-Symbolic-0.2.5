// camera.S — OV5647 + BCM2837 Unicam capture for SparkOS.
//
// The register-level path is adapted from the bare-metal rpi-hal crate
// (0.12.0, MIT OR Apache-2.0): examples/camera_capture.rs, src/mailbox.rs,
// src/i2c.rs, src/unicam.rs and src/ov5647.rs.  The OV5647 register tables
// originally come from the mainline Linux ov5647 driver (640x480 packed
// RAW10, SBGGR10, two CSI-2 data lanes).
//
// This file is assembled only when CAMERA=1 (rpi3).  rpi3 now runs with an
// identity-mapped MMU and D/I caches; the cache helpers clean/invalidate the
// buffers so the Unicam bus master and the VideoCore mailbox can safely share
// memory with the CPU.
//
// Fixed capture mode: 640x480 packed RAW10, line stride 800 bytes, frame size
// 384000 bytes.  The hardware path produces a 16x12 RGB frame with 40x40
// per-channel Bayer block averages; the F zone compares 16x12 color blocks,
// which is the intended granularity.

.if CAMERA_FULL_RES
.equ CAM_W,        2592
.equ CAM_H,        1944
.equ CAM_STRIDE,   3264          // 2592*10/8 = 3240, rounded to 32
.equ CAM_SIZE,     6345216       // 3264 * 1944
.else
.equ CAM_W,        640
.equ CAM_H,        480
.equ CAM_STRIDE,   800
.equ CAM_SIZE,     384000
.endif
.equ CAM_UNIT_W,   16
.equ CAM_UNIT_H,   12
.equ CAM_RGB_BYTES, 576        // 16x12x3
.equ HR_PIXELS,     5038848
.equ HR_RGB_BYTES,  15116544

.equ MAILBOX_BASE,      0x3F00B880
.equ MBOX_READ,         0x00
.equ MBOX_STATUS0,      0x18
.equ MBOX_WRITE,        0x20
.equ MBOX_STATUS1,      0x38

.equ GPIO_FSEL4,        0x3F200010
.equ BSC0_BASE,         0x3F205000
.equ BSC0_C,            0x00
.equ BSC0_S,            0x04
.equ BSC0_DLEN,         0x08
.equ BSC0_A,            0x0C
.equ BSC0_FIFO,         0x10
.equ BSC0_DIV,          0x14

.equ PM_CAM1,           0x3F100048
.equ CM_CAM1CTL,        0x3F101048
.equ CM_CAM1DIV,        0x3F10104C

.equ UNICAM_BASE,       0x3F801000
.equ UNICAM_LANE_GATE,  0x3F802004

.equ PM_PASSWORD,       0x5A000000
.equ CM_PASSWORD,       0x5A000000
.equ PM_CAM1_CTRLEN,    0x00000001
.equ PM_CAM1_LDOLPEN,   0x00000002
.equ PM_CAM1_LDOHPEN,   0x00000004
.equ CM_ENABLE,         0x00000010
.equ CM_BUSY,           0x00000080
.equ CM_SRC_PLLD_PER,   0x00000006
.equ CM_CAM1_DIV,       0x00002800
.equ LANE_GATE_2LANE,   0x00000015

// Unicam register offsets.
.equ U_CTRL,  0x000
.equ U_STA,   0x004
.equ U_ANA,   0x008
.equ U_PRI,   0x00C
.equ U_CLK,   0x010
.equ U_CLT,   0x014
.equ U_DAT0,  0x018
.equ U_DAT1,  0x01C
.equ U_DAT2,  0x020
.equ U_DAT3,  0x024
.equ U_DLT,   0x028
.equ U_CMP0,  0x02C
.equ U_ICTL,  0x100
.equ U_ISTA,  0x104
.equ U_IDI0,  0x108
.equ U_IPIPE, 0x10C
.equ U_IBSA0, 0x110
.equ U_IBEA0, 0x114
.equ U_IBLS,  0x118
.equ U_IBWP,  0x11C
.equ U_IHWIN, 0x120
.equ U_IVWIN, 0x128
.equ U_MISC,  0x400

.equ U_CTRL_CPE,     0x00000001
.equ U_CTRL_MEM,     0x00000002
.equ U_CTRL_CPR,     0x00000004
.equ U_CTRL_CONFIG,  0x00080F02     // MEM | packet timeout 0xf | output timeout 128
.equ U_STA_ALL,      0x0001B6FC
.equ U_ISTA_ALL,     0x00000007
.equ U_STA_ERROR,    0x00000694     // SBE/PBE/HOE/CRCE/IFO/OFO
.equ U_STA_PI0,      0x00008000
.equ U_ANA_SETUP,    0x00000774     // ANA_AR | CTAT=7 | PTAT=7
.equ U_ANA_RUN,      0x00000770
.equ U_PRI_CONFIG,   0x00000E85
.equ U_CLK_CONFIG,   0x00000005
.equ U_DAT_CONFIG,   0x00000005
.equ U_CLT_CONFIG,   0x00000602
.equ U_DLT_CONFIG,   0x00000602
.equ U_CMP0_CONFIG,  0x80000301     // PCE | GI | CPH | VC0 | data type 1 (frame end)
.equ U_ICTL_CONFIG,  0x00800007     // FSIE|FEIE|IBOB + line_int_freq 128
.equ U_ICTL_LIP,     0x00000020
.equ U_MISC_CONFIG,  0x00000240     // FL0 | FL1
.equ U_LINE_ALIGN,   32

.equ OV_ADDR,        0x36

.section .bss
.align 6
camera_mbox:       .skip 64
.align 6
camera_raw:        .skip CAM_SIZE
.if CAMERA_FULL_RES
.align 6
camera_raw_b:      .skip CAM_SIZE
.endif
.align 6
camera_rgb:        .skip CAM_RGB_BYTES
.align 3
camera_bus_start:  .skip 8
camera_bus_end:    .skip 8
camera_stride:     .skip 8
camera_height:     .skip 8
camera_phys:       .skip 8
camera_size:       .skip 8
camera_lines:      .skip 8
camera_status:     .skip 8
camera_ista:       .skip 8
camera_timedout:   .skip 8
camera_error:      .skip 8

.section .rodata
cam_msg_power:    .asciz "V2 CAMERA power="
cam_msg_detect:   .asciz "V2 CAMERA detect="
cam_msg_stream:   .asciz "V2 CAMERA stream="
cam_msg_capture:  .asciz "V2 CAMERA lines="
cam_msg_status:   .asciz " status=0x"
cam_msg_ista:     .asciz " ista=0x"
cam_msg_timedout: .asciz " timedout="
cam_msg_err:      .asciz " error="
cam_msg_incomplete: .asciz "V2 CAMERA capture_incomplete=1\n"
cam_msg_nonzero:  .asciz "V2 CAMERA nonzero="
cam_msg_rsum:     .asciz " r_sum="
cam_msg_gsum:     .asciz " g_sum="
cam_msg_bsum:     .asciz " b_sum="
cam_msg_color:    .asciz "V2 CAMERA COLOR r_sum="
cam_msg_first:    .asciz " first="
cam_msg_last:     .asciz " last="
cam_msg_match:    .asciz " match="
cam_msg_frames:   .asciz " frames="
cam_msg_links:    .asciz " links="
cam_msg_hr_selftest: .asciz "V2 CAMERA HR SELFTEST first="
cam_msg_hrstruct: .asciz "V2 CAMERA HR STRUCT units="
cam_msg_m1:       .asciz " m1="
cam_msg_g1:       .asciz " g1="
cam_msg_m2:       .asciz " m2="
cam_msg_g2:       .asciz " g2="
cam_msg_hrframes: .asciz " hrFrames="
cam_msg_rrec:     .asciz " rrec="
cam_msg_hr_nonzero: .asciz "V2 CAMERA HR nonzero="
cam_msg_live_frame: .asciz "V2 CAMERA LIVE frame="
cam_msg_live_hr_frame: .asciz "V2 CAMERA LIVE HR frame="
cam_msg_tms:      .asciz " t_ms="
cam_msg_live_stop: .asciz "V2 CAMERA LIVE stop frames="
cam_msg_matched:  .asciz " matched="
cam_msg_gaps:     .asciz " gaps="
cam_msg_angle:    .asciz "V2 CAMERA ANGLE d_raw="
cam_msg_didx:     .asciz " d_idx="
cam_msg_cell0:    .asciz " cell0="
cam_msg_angle_bits: .asciz "V2 CAMERA ANGLE bits="
cam_msg_comma:    .asciz ","
cam_msg_nl:       .asciz "\n"
cam_msg_fast: .asciz "V2 CAMERA HR FAST same="
cam_msg_diff: .asciz " diff="
cam_msg_ident: .asciz " identical="
cam_hex:          .asciz "0123456789abcdef"

// OV5647 640x480 packed RAW10 register sequences.  Each word is
// (register << 16) | value; 0xffffffff terminates a table.
// Keep these tables 4-byte aligned (required by the no-MMU bring-up builds and
// harmless with the current MMU).
.align 2
ov_oe_table:
    .word 0x3000000f
    .word 0x300100ff
    .word 0x300200e4
    .word 0xffffffff

ov_stop_table:
    .word 0x48000025
    .word 0x4202000f
    .word 0x300d0001
    .word 0xffffffff

ov_common_table:
    .word 0x3034001a
    .word 0x30350021
    .word 0x303c0011
    .word 0x310600f5
    .word 0x382700ec
    .word 0x370c0003
    .word 0x50000006
    .word 0x50030008
    .word 0x5a000008
    .word 0x30000000
    .word 0x30010000
    .word 0x30020000
    .word 0x30160008
    .word 0x301700e0
    .word 0x30180044
    .word 0x301c00f8
    .word 0x301d00f0
    .word 0x3a180000
    .word 0x3a1900f8
    .word 0x3c010080
    .word 0x3b07000c
    .word 0x3630002e
    .word 0x363200e2
    .word 0x36330023
    .word 0x36340044
    .word 0x36360006
    .word 0x36200064
    .word 0x362100e0
    .word 0x36000037
    .word 0x370400a0
    .word 0x3703005a
    .word 0x37150078
    .word 0x37170001
    .word 0x37310002
    .word 0x370b0060
    .word 0x3705001a
    .word 0x3f050002
    .word 0x3f060010
    .word 0x3f01000a
    .word 0x3a080001
    .word 0x3a0f0058
    .word 0x3a100050
    .word 0x3a1b0058
    .word 0x3a1e0050
    .word 0x3a110060
    .word 0x3a1f0028
    .word 0x40010002
    .word 0x40000009
    .word 0x35030003
    .word 0xffffffff

ov_full_table:
    // OV5647 2592x1944 packed RAW10, full FOV, SBGGR10, 2 lanes.
    // Ported from Linux drivers/media/i2c/ov5647.c ov5647_2592x1944_10bpp.
    .word 0x01000000
    .word 0x01030001
    .word 0x3034001a
    .word 0x30350021
    .word 0x30360069
    .word 0x303c0011
    .word 0x310600f5
    .word 0x38210006
    .word 0x38200000
    .word 0x382700ec
    .word 0x370c0003
    .word 0x3612005b
    .word 0x36180004
    .word 0x50000006
    .word 0x50020041
    .word 0x50030008
    .word 0x5a000008
    .word 0x30000000
    .word 0x30010000
    .word 0x30020000
    .word 0x30160008
    .word 0x301700e0
    .word 0x30180044
    .word 0x301c00f8
    .word 0x301d00f0
    .word 0x3a180000
    .word 0x3a1900f8
    .word 0x3c010080
    .word 0x3b07000c
    .word 0x380c000b
    .word 0x380d001c
    .word 0x38140011
    .word 0x38150011
    .word 0x37080064
    .word 0x37090012
    .word 0x3808000a
    .word 0x38090020
    .word 0x380a0007
    .word 0x380b0098
    .word 0x38000000
    .word 0x38010000
    .word 0x38020000
    .word 0x38030000
    .word 0x3804000a
    .word 0x3805003f
    .word 0x38060007
    .word 0x380700a3
    .word 0x38110010
    .word 0x38130006
    .word 0x3630002e
    .word 0x363200e2
    .word 0x36330023
    .word 0x36340044
    .word 0x36360006
    .word 0x36200064
    .word 0x362100e0
    .word 0x36000037
    .word 0x370400a0
    .word 0x3703005a
    .word 0x37150078
    .word 0x37170001
    .word 0x37310002
    .word 0x370b0060
    .word 0x3705001a
    .word 0x3f050002
    .word 0x3f060010
    .word 0x3f01000a
    .word 0x3a080001
    .word 0x3a090028
    .word 0x3a0a0000
    .word 0x3a0b00f6
    .word 0x3a0d0008
    .word 0x3a0e0006
    .word 0x3a0f0058
    .word 0x3a100050
    .word 0x3a1b0058
    .word 0x3a1e0050
    .word 0x3a110060
    .word 0x3a1f0028
    .word 0x40010002
    .word 0x40040004
    .word 0x40000009
    .word 0x48370019
    .word 0x48000024
    .word 0x35030003
    .word 0x01000001
    .word 0xffffffff

ov_vga_table:
    .word 0x30360046
    .word 0x38210003
    .word 0x38200041
    .word 0x36120059
    .word 0x36180000
    .word 0x38140035
    .word 0x38150035
    .word 0x37080064
    .word 0x37090052
    .word 0x38000000
    .word 0x38010010
    .word 0x38020000
    .word 0x38030000
    .word 0x3804000a
    .word 0x3805002f
    .word 0x38060007
    .word 0x3807009f
    .word 0x38080002
    .word 0x38090080
    .word 0x380a0001
    .word 0x380b00e0
    .word 0x3a09002e
    .word 0x3a0a0000
    .word 0x3a0b00fb
    .word 0x3a0d0002
    .word 0x3a0e0001
    .word 0x40040002
    .word 0x48000034
    .word 0x01000001
    .word 0xffffffff

ov_start_table:
    .word 0x48000034
    .word 0x42020000
    .word 0x300d0000
    .word 0xffffffff
ov_start_full_table:
    .if (CAMERA_LIVE) || (CAMERA_LIVE_HR)
    // VTS = 2050 lines: 87.5 MHz / (2844 * 2050) = 15.008 fps.  Linux's
    // full-res VBLANK control writes this after the mode table and before
    // MIPI_CTRL00; without it the default VTS is about 15.6 fps.
    .word 0x380e0008
    .word 0x380f0002
    .endif
    // The Linux mode table leaves 0x4800 at 0x24; stream_on then writes
    // BUS_IDLE|CLOCK_LANE_GATE|LINE_SYNC_ENABLE (0x34) for the
    // clock-noncontinuous OV5647 module.  Without line sync/clock gating
    // the receiver sees the clock lane but no frame (STA=CS, lines=0).
    .word 0x48000034
    .word 0x42020000
    .word 0x300d0000
    .word 0xffffffff


.section .text

// ---------------------------------------------------------------- utilities
// Print w0 as eight lowercase hex digits.
puthex32:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    mov w20, #28
1:  lsr w0, w19, w20
    and w0, w0, #0xf
    ldr x9, =cam_hex
    ldrb w0, [x9, x0]
    bl putc
    subs w20, w20, #4
    b.ge 1b
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Busy-wait approximately w0 milliseconds using the ARM generic counter.
delay_ms:
    cbz w0, 9f
    mrs x9, cntfrq_el0
    mov x10, #1000
    udiv x9, x9, x10
    mov w10, w0
    mul x9, x9, x10
    mrs x10, cntpct_el0
    add x9, x10, x9
1:  mrs x10, cntpct_el0
    cmp x10, x9
    b.lo 1b
9:  ret

// Busy-wait approximately w0 microseconds using the ARM generic counter.
delay_us:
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

// x0=start, x1=len.  Clean data-cache lines to the point of coherence.
cache_clean_range:
    mrs x9, sctlr_el1
    tst x9, #(1 << 2)           // SCTLR_EL1.C
    b.eq 2f
    add x10, x0, x1
    bic x11, x0, #31
1:  cmp x11, x10
    b.hs 2f
    dc cvac, x11
    add x11, x11, #32
    b 1b
2:  dsb sy
    isb
    ret

// x0=start, x1=len.  Invalidate data-cache lines after a bus master wrote RAM.
cache_invalidate_range:
    mrs x9, sctlr_el1
    tst x9, #(1 << 2)
    b.eq 2f
    add x10, x0, x1
    bic x11, x0, #31
1:  cmp x11, x10
    b.hs 2f
    dc ivac, x11
    add x11, x11, #32
    b 1b
2:  dsb sy
    isb
    ret

// ---------------------------------------------------------------- mailbox
// x0 = ARM address of a 16-byte-aligned property buffer.
// Returns x0 = echoed ARM address, or 0 if the mailbox timed out.  Channel 8
// is the VideoCore property-tag channel.
mbox_call_raw:
    ldr x9, =MAILBOX_BASE
    ldr x10, =0x3fffffff
    and x10, x0, x10
    ldr x11, =0xc0000000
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
    and w14, w12, #0xf
    cmp w14, #8
    b.ne 3b
    ldr x10, =0x3fffffff
    and x0, x12, x10
    ret

// w0=tag, w1=arg0, w2=arg1.  Does one property-tag call with two request
// words and two response words.  Returns x0=1 success, x1=response[0],
// x2=response[1].
mbox_prop2:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    mov w21, w2
    ldr x22, =camera_mbox
    mov w9, #40
    str w9, [x22, #0]
    str wzr, [x22, #4]
    str w19, [x22, #8]
    mov w9, #16
    str w9, [x22, #12]
    str wzr, [x22, #16]
    str w20, [x22, #20]
    str w21, [x22, #24]
    str wzr, [x22, #28]
    str wzr, [x22, #32]
    str wzr, [x22, #36]
    mov x0, x22
    mov x1, #64
    bl cache_clean_range
    mov x0, x22
    bl mbox_call_raw
    mov x19, x0
    mov x0, x22
    mov x1, #64
    bl cache_invalidate_range
    ldr x9, =camera_mbox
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

// Power the camera supply (GPIO expander CAM_GPIO0) and the Unicam1 power
// domain through the firmware.  Both calls are best-effort: some Pi 3
// firmwares do not answer the expander tag, and with camera_auto_detect=1
// the firmware powers the camera itself.  Returns a bitmask in x0:
//   bit 0 = CAM_GPIO0 expander tag answered
//   bit 1 = Unicam1 power-domain tag answered
// Callers must still probe the sensor over I2C before trusting power state.
camera_power:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, #0
    ldr w0, =0x00038041
    mov w1, #133
    mov w2, #1
    bl mbox_prop2
    cbz x0, 1f
    orr w19, w19, #1
1:  ldr w0, =0x00038030
    mov w1, #13
    mov w2, #1
    bl mbox_prop2
    cbz x0, 2f
    orr w19, w19, #2
2:  mov w0, #50
    bl delay_ms
    mov x0, x19
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// ---------------------------------------------------------------- BSC0 I2C
// GPIO44/45 -> ALT1 (SDA0/SCL0), divider 4000, controller enabled.  The
// core clock on the Pi 3B makes this a conservative ~62-100 kHz.
i2c_init:
    ldr x9, =GPIO_FSEL4
    ldr w10, [x9]
    ldr w11, =0x0003f000
    bic w10, w10, w11
    ldr w11, =0x0002d000
    orr w10, w10, w11
    str w10, [x9]
    ldr x9, =BSC0_BASE
    mov w10, #4000
    str w10, [x9, #BSC0_DIV]
    mov w10, #0x8000
    str w10, [x9, #BSC0_C]
    ret

// w0=addr, x1=buffer, w2=len; x0=1 success.  One BSC write transfer.
i2c_tx:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    ldr x19, =BSC0_BASE
    mov w20, w0
    mov x21, x1
    mov w22, w2
    mov w23, #0
    ldr w24, =0x00400000
    mov w10, #0x302
    str w10, [x19, #BSC0_S]
    str w20, [x19, #BSC0_A]
    str w22, [x19, #BSC0_DLEN]
    mov w10, #0x8000
    orr w10, w10, #0x30       // CLEAR FIFOs
    orr w10, w10, #0x80       // ST
    str w10, [x19, #BSC0_C]
1:  ldr w10, [x19, #BSC0_S]
    tst w10, #0x100           // ERR
    b.ne 8f
    tst w10, #0x200           // CLKT
    b.ne 8f
    tst w10, #0x10            // TXD
    b.eq 2f
    cmp w23, w22
    b.hs 2f
    ldrb w11, [x21, x23]
    str w11, [x19, #BSC0_FIFO]
    add w23, w23, #1
2:  tst w10, #0x02            // DONE
    b.eq 3f
    cmp w23, w22
    b.hs 9f
3:  subs w24, w24, #1
    b.ne 1b
    b 8f
9:  mov w10, #0x302
    str w10, [x19, #BSC0_S]
    mov x0, #1
    b 10f
8:  mov w10, #0x8000
    orr w10, w10, #0x30
    str w10, [x19, #BSC0_C]
    mov w10, #0x302
    str w10, [x19, #BSC0_S]
    mov x0, #0
10: ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=addr, x1=buffer, w2=len; x0=1 success.  One BSC read transfer.
i2c_rx:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    ldr x19, =BSC0_BASE
    mov w20, w0
    mov x21, x1
    mov w22, w2
    mov w23, #0
    ldr w24, =0x00400000
    mov w10, #0x302
    str w10, [x19, #BSC0_S]
    str w20, [x19, #BSC0_A]
    str w22, [x19, #BSC0_DLEN]
    mov w10, #0x8000
    orr w10, w10, #0x30
    orr w10, w10, #0x80
    orr w10, w10, #0x01       // READ
    str w10, [x19, #BSC0_C]
1:  ldr w10, [x19, #BSC0_S]
    tst w10, #0x100
    b.ne 8f
    tst w10, #0x200
    b.ne 8f
    tst w10, #0x20            // RXD
    b.eq 2f
    cmp w23, w22
    b.hs 2f
    ldr w11, [x19, #BSC0_FIFO]
    strb w11, [x21, x23]
    add w23, w23, #1
2:  tst w10, #0x02
    b.eq 3f
    cmp w23, w22
    b.hs 9f
3:  subs w24, w24, #1
    b.ne 1b
    b 8f
9:  mov w10, #0x302
    str w10, [x19, #BSC0_S]
    mov x0, #1
    b 10f
8:  mov w10, #0x8000
    orr w10, w10, #0x30
    str w10, [x19, #BSC0_C]
    mov w10, #0x302
    str w10, [x19, #BSC0_S]
    mov x0, #0
10: ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=16-bit register, w1=value; x0=1 success.
i2c_write_reg16:
    stp x29, x30, [sp, #-16]!
    sub sp, sp, #16
    lsr w9, w0, #8
    strb w9, [sp]
    strb w0, [sp, #1]
    strb w1, [sp, #2]
    mov w0, #OV_ADDR
    mov x1, sp
    mov w2, #3
    bl i2c_tx
    add sp, sp, #16
    ldp x29, x30, [sp], #16
    ret

// w0=16-bit register; x0=value 0..255, or -1 on failure.
i2c_read_reg16:
    stp x29, x30, [sp, #-16]!
    sub sp, sp, #16
    lsr w9, w0, #8
    strb w9, [sp]
    strb w0, [sp, #1]
    mov w0, #OV_ADDR
    mov x1, sp
    mov w2, #2
    bl i2c_tx
    cbz x0, 1f
    mov w0, #OV_ADDR
    mov x1, sp
    mov w2, #1
    bl i2c_rx
    cbz x0, 1f
    ldrb w0, [sp]
    add sp, sp, #16
    ldp x29, x30, [sp], #16
    ret
1:  movn x0, #0
    add sp, sp, #16
    ldp x29, x30, [sp], #16
    ret

// ---------------------------------------------------------------- OV5647
// x0=table; x0=1 if every write ACKed.
ov_apply:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov x19, x0
1:  ldr w9, [x19], #4
    cmn w9, #1
    b.eq 3f
    lsr w0, w9, #16
    and w1, w9, #0xff
    bl i2c_write_reg16
    cbz x0, 4f
    b 1b
3:  mov x0, #1
    b 5f
4:  mov x0, #0
5:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// x0=1 if chip ID 0x5647 answers at 0x36.
ov5647_detect:
    stp x29, x30, [sp, #-16]!
    mov w0, #0x300a
    bl i2c_read_reg16
    cmp w0, #0x56
    b.ne 1f
    mov w0, #0x300b
    bl i2c_read_reg16
    cmp w0, #0x47
    b.ne 1f
    mov x0, #1
    b 2f
1:  mov x0, #0
2:  ldp x29, x30, [sp], #16
    ret

// w0=test_pattern flag (1 turns on the sensor's color-bar pattern).
// x0=1 if the whole 640x480 packed-RAW10 bring-up was ACKed.
ov5647_start:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    ldr x0, =ov_oe_table
    bl ov_apply
    cbz x0, 8f
    ldr x0, =ov_stop_table
    bl ov_apply
    cbz x0, 8f
    mov w0, #0x0100
    mov w1, #0
    bl i2c_write_reg16
    cbz x0, 8f
    mov w0, #0x0103
    mov w1, #1
    bl i2c_write_reg16
    cbz x0, 8f
    mov w0, #5
    bl delay_ms
.if CAMERA_FULL_RES
    ldr x0, =ov_full_table
    bl ov_apply
    cbz x0, 8f
.else
    ldr x0, =ov_common_table
    bl ov_apply
    cbz x0, 8f
    ldr x0, =ov_vga_table
    bl ov_apply
    cbz x0, 8f
.endif
    mov w0, #0x3503
    mov w1, #0
    bl i2c_write_reg16
    cbz x0, 8f
    cbz w19, 2f
    mov w0, #0x503d
    mov w1, #0x80
    bl i2c_write_reg16
    cbz x0, 8f
2:  mov w0, #0x4814
    bl i2c_read_reg16
    cmp w0, #0
    b.lt 8f
    and w1, w0, #0x3f
    mov w0, #0x4814
    bl i2c_write_reg16
    cbz x0, 8f
.if CAMERA_FULL_RES
    ldr x0, =ov_start_full_table
.else
    ldr x0, =ov_start_table
.endif
    bl ov_apply
    b 9f
8:  mov x0, #0
    b 10f
9:  mov x0, #1
10: ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// ---------------------------------------------------------------- Unicam
// Power the camera-1 analog D-PHY and enable the Unicam1 functional clock.
// Linux bcm2835-unicam sets the CSI "lp" clock to 100 MHz (VPU >= 250 MHz);
// plld_per is 250 MHz, so use divider 2.5 (0x2800).  The earlier rpi-hal
// 50 MHz value was marginal and produced no data on the 5MP test.
unicam_power_clock:
    ldr x9, =PM_CAM1
    ldr w10, =0x5a000001
    str w10, [x9]
    ldr w10, =0x5a000007
    str w10, [x9]
    ldr x9, =CM_CAM1CTL
    ldr w10, =0x5a000000
    str w10, [x9]
1:  ldr w10, [x9]
    tst w10, #CM_BUSY
    b.ne 1b
    ldr x9, =CM_CAM1DIV
    ldr w10, =0x5a002800
    str w10, [x9]
    ldr x9, =CM_CAM1CTL
    ldr w10, =0x5a000006
    str w10, [x9]
    ldr w10, =0x5a000016
    str w10, [x9]
2:  ldr w10, [x9]
    tst w10, #CM_BUSY
    b.eq 2b
    ret

// Configure and arm Unicam1 for one 640x480 packed-RAW10 frame into
// camera_raw.  Must be called before the sensor starts streaming.
unicam_arm:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    ldr x19, =camera_raw
    mov x0, x19
    ldr x1, =CAM_SIZE
    bl cache_clean_range
    ldr x9, =0x3fffffff
    and x20, x19, x9
    ldr x9, =0xc0000000
    orr x20, x20, x9
    ldr x21, =CAM_SIZE
    add x22, x20, x21
    ldr x9, =camera_bus_start
    str x20, [x9]
    ldr x9, =camera_bus_end
    str x22, [x9]
    ldr x9, =camera_phys
    str x19, [x9]
    ldr x9, =camera_size
    str x21, [x9]
    ldr x9, =camera_stride
    mov w10, #CAM_STRIDE
    str x10, [x9]
    ldr x9, =camera_height
    mov w10, #CAM_H
    str x10, [x9]
    ldr x23, =UNICAM_BASE
    ldr x9, =UNICAM_LANE_GATE
    ldr w10, =0x5a000015
    str w10, [x9]
    mov w10, #U_CTRL_MEM
    str w10, [x23, #U_CTRL]
    mov w10, #U_ANA_SETUP
    str w10, [x23, #U_ANA]
    mov w0, #2
    bl delay_ms
    mov w10, #U_ANA_RUN
    str w10, [x23, #U_ANA]
    mov w10, #U_CTRL_MEM+U_CTRL_CPR
    str w10, [x23, #U_CTRL]
    mov w10, #U_CTRL_MEM
    str w10, [x23, #U_CTRL]
    ldr w10, =U_CTRL_CONFIG
    str w10, [x23, #U_CTRL]
    str wzr, [x23, #U_IHWIN]
    str wzr, [x23, #U_IVWIN]
    ldr w10, =U_PRI_CONFIG
    str w10, [x23, #U_PRI]
    ldr w10, =U_ICTL_CONFIG
    str w10, [x23, #U_ICTL]
    ldr w10, =U_STA_ALL
    str w10, [x23, #U_STA]
    mov w10, #U_ISTA_ALL
    str w10, [x23, #U_ISTA]
    ldr w10, =U_CLT_CONFIG
    str w10, [x23, #U_CLT]
    ldr w10, =U_DLT_CONFIG
    str w10, [x23, #U_DLT]
    ldr w10, =U_CMP0_CONFIG
    str w10, [x23, #U_CMP0]
    mov w10, #U_CLK_CONFIG
    str w10, [x23, #U_CLK]
    mov w10, #U_DAT_CONFIG
    str w10, [x23, #U_DAT0]
    str w10, [x23, #U_DAT1]
    str wzr, [x23, #U_DAT2]
    str wzr, [x23, #U_DAT3]
    mov w10, #CAM_STRIDE
    str w10, [x23, #U_IBLS]
    str w20, [x23, #U_IBSA0]
    str w22, [x23, #U_IBEA0]
    str wzr, [x23, #U_IPIPE]
    mov w10, #0x2b
    str w10, [x23, #U_IDI0]
    ldr w10, [x23, #U_MISC]
    mov w11, #U_MISC_CONFIG
    orr w10, w10, w11
    str w10, [x23, #U_MISC]
    ldr w10, =U_CTRL_CONFIG
    orr w10, w10, #U_CTRL_CPE
    str w10, [x23, #U_CTRL]
    // Latch the image buffer before the sensor starts streaming.  Linux
    // bcm2835-unicam does CPE then LIP here; latching later (after the
    // stream=1 serial print) starts mid-frame and produced 1853 of 1944
    // lines on the 5MP test.
    ldr w10, [x23, #U_ICTL]
    orr w10, w10, #U_ICTL_LIP
    str w10, [x23, #U_ICTL]
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Wait up to 500 ms for one Unicam frame.  Records lines/status/ista/timeout
// in BSS and invalidates the capture buffer afterwards.
unicam_wait:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    stp x27, x28, [sp, #-16]!
    ldr x19, =UNICAM_BASE
    ldr x9, =camera_bus_start
    ldr w20, [x9]
    ldr x9, =camera_bus_end
    ldr w21, [x9]
    ldr x9, =camera_stride
    ldr w22, [x9]
    ldr x9, =camera_height
    ldr w24, [x9]
    mrs x9, cntfrq_el0
    mov x10, #1000
    udiv x9, x9, x10
    mov x10, #500
    mul x9, x9, x10
    mrs x10, cntpct_el0
    add x23, x10, x9
    ldr w10, =U_STA_ALL
    str w10, [x19, #U_STA]
    mov w10, #U_ISTA_ALL
    str w10, [x19, #U_ISTA]
    mov w25, #0
    mov w26, #0
    mov w27, #0
    mov w28, #0
1:  ldr w10, [x19, #U_STA]
    orr w25, w25, w10
    ldr w11, [x19, #U_ISTA]
    orr w26, w26, w11
    ldr w11, =U_STA_ERROR
    tst w10, w11
    b.ne 3f
    // Discard the first frame: the sensor's first frame after stream-on can
    // be one line short.  At its frame end re-latch the image buffer and
    // capture a second, steady-state frame.  Do not use the line counter
    // as the frame-end signal here; it is not monotonic across frames.
    tst w10, #U_STA_PI0
    b.eq 6f
    cbnz w28, 3f
    mov w0, #100
    bl delay_us
    ldr w11, =U_STA_ALL
    str w11, [x19, #U_STA]
    mov w11, #U_ISTA_ALL
    str w11, [x19, #U_ISTA]
    ldr w11, [x19, #U_ICTL]
    orr w11, w11, #U_ICTL_LIP
    str w11, [x19, #U_ICTL]
    mov w28, #1
    b 1b
6:  mrs x14, cntpct_el0
    cmp x14, x23
    b.hs 4f
    b 1b
4:  mov w27, #1
3:  ldr w12, [x19, #U_IBWP]
    mov w13, #0
    cmp w12, w20
    b.lo 5f
    cmp w12, w21
    b.hi 5f
    sub w13, w12, w20
    udiv w13, w13, w22
5:  ldr x9, =camera_lines
    str x13, [x9]
    ldr x9, =camera_status
    str w25, [x9]
    ldr x9, =camera_ista
    str w26, [x9]
    ldr x9, =camera_timedout
    str w27, [x9]
    // Let the last line finish writing, then stop the receiver so later
    // frames cannot overwrite the captured buffer while it is printed and
    // converted.  Vertical blanking is 24 lines (~0.8 ms) at 2592x1944.
    mov w0, #100
    bl delay_us
    ldr w10, =U_CTRL_CONFIG
    str w10, [x19, #U_CTRL]
    dsb sy
    ldr x9, =camera_phys
    ldr x0, [x9]
    ldr x9, =camera_size
    ldr x1, [x9]
    bl cache_invalidate_range
    ldp x27, x28, [sp], #16
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

.if CAMERA_LIVE || CAMERA_LIVE_HR
// ------------------------------------------------------------------
// Continuous 15 fps live frame counter.  The sensor runs in the
// full-resolution 2592x1944 mode; frames are counted from CSI-2 frame-end
// packets and are not processed by the HR F layer, so the loop can keep
// up with the camera.  No time limit: each frame prints its count until
// an error or timeout stops the loop.

// Wait for one CSI-2 frame-end packet.  Returns w0=1 on PI0, 0 on
// error/timeout.  Status/ISTA unions go to camera_status/camera_ista;
// camera_timedout is 1 only for a timeout.  Does not clear status.
live_wait_pi0:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    ldr x19, =UNICAM_BASE
    mrs x9, cntfrq_el0
    ldr x10, =1000
    udiv x9, x9, x10
    mov x10, #500
    mul x9, x9, x10
    mrs x10, cntpct_el0
    add x20, x10, x9
    mov w21, #0
    mov w22, #0
    mov w23, #0
    mov w24, #0
1:  ldr w10, [x19, #U_STA]
    orr w21, w21, w10
    ldr w11, [x19, #U_ISTA]
    orr w22, w22, w11
    ldr w11, =U_STA_ERROR
    tst w10, w11
    b.ne 3f
    tst w10, #U_STA_PI0
    b.ne 2f
    mrs x10, cntpct_el0
    cmp x10, x20
    b.lo 1b
    mov w23, #1
    b 4f
2:  mov w24, #1
    b 4f
3:  mov w24, #0
4:  ldr x9, =camera_status
    str w21, [x9]
    ldr x9, =camera_ista
    str w22, [x9]
    ldr x9, =camera_timedout
    str w23, [x9]
    mov w0, w24
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

live_clear_status:
    ldr x9, =UNICAM_BASE
    ldr w10, =U_STA_ALL
    str w10, [x9, #U_STA]
    mov w10, #U_ISTA_ALL
    str w10, [x9, #U_ISTA]
    ret

camera_live_run:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    // Discard the sensor's first frame; the receiver is latched to
    // camera_raw by unicam_arm and keeps writing successive frames there.
    bl live_wait_pi0
    cbz w0, live_run_exit
    bl live_clear_status
    mrs x19, cntpct_el0
    mov w20, #0
live_run_loop:
    bl live_wait_pi0
    cbz w0, live_run_exit
    add w20, w20, #1
    mrs x21, cntpct_el0
    sub x21, x21, x19
    mov x9, #1000
    mul x21, x21, x9
    mrs x9, cntfrq_el0
    udiv x21, x21, x9
    ldr x0, =cam_msg_live_frame
    bl puts
    mov w0, w20
    bl putu
    ldr x0, =cam_msg_tms
    bl puts
    mov x0, x21
    bl putu
    ldr x0, =cam_msg_nl
    bl puts
    bl live_clear_status
    b live_run_loop
live_run_exit:
    ldr x9, =UNICAM_BASE
    ldr w10, =U_CTRL_CONFIG
    str w10, [x9, #U_CTRL]
    dsb sy
    ldr x0, =cam_msg_live_stop
    bl puts
    mov w0, w20
    bl putu
    ldr x0, =cam_msg_nl
    bl puts
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
.endif

.if CAMERA_LIVE_HR
// Switch the Unicam image buffer while CPE stays enabled.  x0 = ARM buffer
// address.  Called at a frame end so the next frame is written to the other
// buffer while the CPU processes the completed one.
unicam_switch_buffer:
    ldr x9, =0x3fffffff
    and x1, x0, x9
    ldr x9, =0xc0000000
    orr x1, x1, x9
    ldr x2, =CAM_SIZE
    add x3, x1, x2
    ldr x9, =camera_bus_start
    str x1, [x9]
    ldr x9, =camera_bus_end
    str x3, [x9]
    ldr x9, =camera_phys
    str x0, [x9]
    ldr x9, =camera_size
    str x2, [x9]
    ldr x4, =UNICAM_BASE
    str w1, [x4, #U_IBSA0]
    str w3, [x4, #U_IBEA0]
    ldr w5, [x4, #U_ICTL]
    orr w5, w5, #U_ICTL_LIP
    str w5, [x4, #U_ICTL]
    dsb sy
    ret

// Live 5MP loop with HR F connected.  Two raw buffers ping-pong: after a
// frame-end event the completed buffer is handed to the CPU while Unicam
// captures the next frame into the other buffer.  One warm-up frame is
// discarded once at stream start; subsequent iterations do not discard a
// frame.  There is no time limit.
camera_live_hr_run:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov w20, #0
    bl live_clear_status
    // Discard the sensor's first frame (stream-on may be one line short),
    // then switch to the second buffer and start the steady-state loop.
    bl live_wait_pi0
    cbz w0, livehr_fail
    mov w0, #100
    bl delay_us
    ldr x0, =camera_raw_b
    bl unicam_switch_buffer
    bl live_clear_status
    bl livev4_reset
    bl arddisk_init
.if ROI
    bl roi_reset
.endif
    mrs x21, cntpct_el0
    mov w20, #0
    ldr x19, =camera_raw_b         // current capture buffer
    ldr x23, =camera_raw           // alternate buffer

livehr_loop:
livehr_wait_frame:
    bl live_wait_pi0
    cbz w0, livehr_fail
    mov w0, #100
    bl delay_us

    // Line count for the completed buffer (camera_bus_start is that buffer).
    ldr x9, =UNICAM_BASE
    ldr w10, [x9, #U_IBWP]
    ldr x9, =camera_bus_start
    ldr w11, [x9]
    ldr x9, =camera_bus_end
    ldr w12, [x9]
    mov w14, #0
    cmp w10, w11
    b.lo 1f
    cmp w10, w12
    b.hi 1f
    ldr x9, =camera_stride
    ldr w13, [x9]
    sub w14, w10, w11
    udiv w14, w14, w13
1:  ldr x9, =camera_lines
    str w14, [x9]
    cmp w14, #(CAM_H - 1)
    b.hs livehr_frame_ok
    // Processing overran the next frame and left this buffer mid-frame.
    // Clear the stale PI0 and wait for the next full frame; never expose a
    // partially written buffer to the HR layer.
    bl live_clear_status
    b livehr_wait_frame
livehr_frame_ok:
    add w20, w20, #1
    mrs x24, cntpct_el0
    sub x24, x24, x21
    mov x9, #1000
    mul x24, x24, x9
    mrs x9, cntfrq_el0
    udiv x24, x24, x9

    // Switch the receiver to the alternate buffer before processing the
    // completed one.  The next frame is captured while the CPU runs below.
    mov x0, x23
    bl unicam_switch_buffer
    bl live_clear_status

    mov x0, x19
    ldr x1, =CAM_SIZE
    bl cache_invalidate_range

    ldr x0, =cam_msg_live_hr_frame
    bl puts
    mov w0, w20
    bl putu
    ldr x0, =cam_msg_tms
    bl puts
    mov x0, x24
    bl putu
    ldr x0, =cam_msg_nl
    bl puts
    mov x0, x19
    bl camera_fullres_convert

    // Full V4 structure judgment (bounded 80-frame window; the judge resets
    // the V4 tables when the window fills).
    bl livev4_frame
.if ROI
    // Attention path: a 160x120 full-resolution ROI is sampled at 10-pixel
    // cells and judged as 16 extra structure units before the periodic report.
    bl roi_live_step
.endif
.if METHODS
    // P4/gap scheduler: P4 maps the whole center to an ROI method; a throttled
    // open structure gap selects the Imagine method.
    bl mchain_live_step
.endif
    and w9, w20, #15
    cbnz w9, livehr_skip_struct_report
    bl livev4_report
    bl storage_save_reward
livehr_skip_struct_report:

    mov x9, x19
    mov x19, x23
    mov x23, x9
    b livehr_loop

livehr_fail:
    ldr x9, =UNICAM_BASE
    ldr w10, =U_CTRL_CONFIG
    str w10, [x9, #U_CTRL]
    dsb sy
    ldr x0, =cam_msg_live_stop
    bl puts
    mov w0, w20
    bl putu
    ldr x0, =cam_msg_nl
    bl puts
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
.endif

// ---------------------------------------------------------------- Bayer
// Count non-zero bytes in x0[0..w1-1]; returns x0=count.
count_nonzero:
    mov x9, #0
    mov x10, #0
1:  cmp x10, x1
    b.hs 2f
    ldrb w11, [x0, x10]
    cmp w11, #0
    b.eq 3f
    add x9, x9, #1
3:  add x10, x10, #1
    b 1b
2:  mov x0, x9
    ret

// x0=RGB frame pointer (576 bytes); returns x0=R sum, x1=G sum, x2=B sum.
rgb_sums:
    mov x9, #0
    mov x10, #0
    mov x11, #0
    mov x12, #0
1:  cmp x12, #192
    b.hs 2f
    lsl x13, x12, #1
    add x13, x13, x12
    add x14, x0, x13
    ldrb w15, [x14]
    add x9, x9, x15
    ldrb w15, [x14, #1]
    add x10, x10, x15
    ldrb w15, [x14, #2]
    add x11, x11, x15
    add x12, x12, #1
    b 1b
2:  mov x0, x9
    mov x1, x10
    mov x2, x11
    ret

// ---------------------------------------------------------------- RGB
// Packed RAW10 (640x480, SBGGR10, stride 800) -> 16x12 RGB.
// Each 40x40 block is split by Bayer parity: even rows alternate B/G,
// odd rows G/R.  Average each channel over its 400/800/400 samples, shift
// the 10-bit average to 8-bit, and store R,G,B.  This 16x12 block-color
// resolution is the F-zone comparison granularity.
ov5647_downsample_color:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    stp x27, x28, [sp, #-16]!
    ldr x19, =camera_raw
    ldr x20, =camera_rgb
    mov w21, #0                 // oy
dc_oy:
    cmp w21, #12
    b.hs dc_done
    mov w22, #0                 // ox
dc_ox:
    cmp w22, #16
    b.hs dc_next_oy
    mov w25, #0                 // R sum
    mov w26, #0                 // G sum
    mov w27, #0                 // B sum
    mov w9, #40
    mul w9, w21, w9
    mov w10, #CAM_STRIDE
    mul w10, w9, w10
    add x10, x19, x10
    mov w11, w22
    mov w12, #50
    mul w11, w11, w12
    add x10, x10, x11           // block row start
    mov w23, #40                // rows remaining
dc_dy:
    cbz w23, dc_store
    mov w24, #0                 // group 0..9
dc_group:
    cmp w24, #10
    b.hs dc_next_dy
    ldrb w5, [x10]
    ldrb w6, [x10, #1]
    ldrb w7, [x10, #2]
    ldrb w8, [x10, #3]
    ldrb w9, [x10, #4]
    lsl w11, w5, #2
    lsr w0, w9, #6
    and w0, w0, #3
    orr w11, w11, w0
    lsl w12, w6, #2
    lsr w0, w9, #4
    and w0, w0, #3
    orr w12, w12, w0
    lsl w13, w7, #2
    lsr w0, w9, #2
    and w0, w0, #3
    orr w13, w13, w0
    lsl w14, w8, #2
    and w0, w9, #3
    orr w14, w14, w0
    // 40 rows are even in total, so parity of rows-remaining == parity of dy.
    tst w23, #1
    b.ne dc_odd
    // even Bayer row: B G B G
    add w27, w27, w11
    add w27, w27, w13
    add w26, w26, w12
    add w26, w26, w14
    b dc_pix_done
dc_odd:
    // odd Bayer row: G R G R
    add w26, w26, w11
    add w26, w26, w13
    add w25, w25, w12
    add w25, w25, w14
dc_pix_done:
    add x10, x10, #5
    add w24, w24, #1
    b dc_group
dc_next_dy:
    add x10, x10, #(CAM_STRIDE-50)
    sub w23, w23, #1
    b dc_dy
dc_store:
    mov w9, #400
    udiv w11, w25, w9           // R avg (10-bit)
    lsr w11, w11, #2
    mov w9, #800
    udiv w12, w26, w9           // G avg
    lsr w12, w12, #2
    mov w9, #400
    udiv w13, w27, w9           // B avg
    lsr w13, w13, #2
    lsl w9, w21, #4
    add w9, w9, w22
    lsl w10, w9, #1
    add w9, w9, w10             // 3 * pixel index
    add x9, x20, x9
    strb w11, [x9]              // R
    strb w12, [x9, #1]          // G
    strb w13, [x9, #2]          // B
    add w22, w22, #1
    b dc_ox
dc_next_oy:
    add w21, w21, #1
    b dc_oy
dc_done:
    ldp x27, x28, [sp], #16
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// ---------------------------------------------------------------- demo
// QEMU/conversion self-test: fill the packed RAW10 buffer with the repeating
// byte pattern i & 0xff, downsample it to 16x12 RGB, run the color F-zone
// judge and the color angle path.  No hardware MMIO is touched.
camera_selftest:
.if CAMERA_FULL_RES
    b camera_selftest_fullres
.endif
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    ldr x19, =camera_raw
    mov x20, #0
    ldr x21, =CAM_SIZE
1:  and w9, w20, #0xff
    strb w9, [x19, x20]
    add x20, x20, #1
    cmp x20, x21
    b.lo 1b
    bl ov5647_downsample_color

    // First color frame, then attach 30.0f to it; second frame is the same
    // color frame with 31.5f.  The matched t=202 unit must carry both angles.
    ldr x0, =camera_rgb
    mov w1, #1
    mov w2, #202
    bl judge_frame_color
    ldr x0, =camera_rgb
    mov w1, #1
    mov w2, #202
    bl judge_frame_struct
    ldr x9, =frame_unit_targets
    ldr w19, [x9]
    ldr w0, =0x41f00000
    mov w1, #202
    bl angle_attach
    ldr x0, =camera_rgb
    mov w1, #1
    mov w2, #203
    ldr w3, =0x41fc0000
    bl judge_frame_angle_color
    mov x23, x0
    ldr x0, =camera_rgb
    mov w1, #1
    mov w2, #203
    bl judge_frame_struct

    mov w0, w19
    mov w1, #0
    bl angle_get
    mov x21, x0
    mov x24, x1
    mov w0, w19
    lsr x1, x24, #1
    bl angle_get
    mov x22, x0
    mov x20, x1

    ldr x0, =cam_msg_angle
    bl puts
    ldr x9, =d_raw_n
    ldr x0, [x9]
    bl putu
    ldr x0, =cam_msg_didx
    bl puts
    ldr x9, =d_idx_n
    ldr x0, [x9]
    bl putu
    ldr x0, =cam_msg_cell0
    bl puts
    mov x0, x20
    bl putu
    ldr x0, =cam_msg_frames
    bl puts
    ldr x9, =frame_n
    ldr x0, [x9]
    bl putu
    ldr x0, =cam_msg_links
    bl puts
    ldr x9, =frame_link_n
    ldr x0, [x9]
    bl putu
    ldr x0, =cam_msg_nl
    bl puts
    ldr x0, =cam_msg_angle_bits
    bl puts
    mov w0, w21
    bl puthex32
    ldr x0, =cam_msg_comma
    bl puts
    mov w0, w22
    bl puthex32
    ldr x0, =cam_msg_nl
    bl puts

    ldr x0, =camera_rgb
    bl rgb_sums
    mov x19, x0
    mov x20, x1
    mov x21, x2
    ldr x0, =cam_msg_color
    bl puts
    mov x0, x19
    bl putu
    ldr x0, =cam_msg_gsum
    bl puts
    mov x0, x20
    bl putu
    ldr x0, =cam_msg_bsum
    bl puts
    mov x0, x21
    bl putu
    ldr x0, =cam_msg_first
    bl puts
    ldr x9, =camera_rgb
    ldrb w0, [x9]
    bl putu
    ldr x0, =cam_msg_comma
    bl puts
    ldr x9, =camera_rgb
    ldrb w0, [x9, #1]
    bl putu
    ldr x0, =cam_msg_comma
    bl puts
    ldr x9, =camera_rgb
    ldrb w0, [x9, #2]
    bl putu
    ldr x0, =cam_msg_last
    bl puts
    ldr x9, =camera_rgb
    ldrb w0, [x9, #573]
    bl putu
    ldr x0, =cam_msg_comma
    bl puts
    ldr x9, =camera_rgb
    ldrb w0, [x9, #574]
    bl putu
    ldr x0, =cam_msg_comma
    bl puts
    ldr x9, =camera_rgb
    ldrb w0, [x9, #575]
    bl putu
    ldr x0, =cam_msg_match
    bl puts
    mov x0, x23
    bl putu
    ldr x0, =cam_msg_frames
    bl puts
    ldr x9, =frame_n
    ldr x0, [x9]
    bl putu
    ldr x0, =cam_msg_links
    bl puts
    ldr x9, =frame_link_n
    ldr x0, [x9]
    bl putu
    ldr x0, =cam_msg_nl
    bl puts
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

.if CAMERA_FULL_RES
// Full-resolution synthetic selftest.  Fills the packed RAW10 buffer with
// i & 0xff, runs the full-res unpack + 2x2 RGB expansion, and judges the same
// full frame twice.  First pass: all pixels are gaps; second pass: all match.
camera_selftest_fullres:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    bl hr_clear_state
    ldr x19, =camera_raw
    mov x20, #0
    ldr x21, =CAM_SIZE
1:  and w9, w20, #0xff
    strb w9, [x19, x20]
    add x20, x20, #1
    cmp x20, x21
    b.lo 1b
    ldr x0, =camera_raw
    ldr x1, =hr_raw16
    bl hr_unpack_raw10
    ldr x0, =hr_raw16
    ldr x1, =hr_rgb
    bl hr_demosaic_2x2
    ldr x0, =cam_msg_hr_selftest
    bl puts
    ldr x9, =hr_rgb
    ldrb w0, [x9]
    bl putu
    ldr x0, =cam_msg_comma
    bl puts
    ldr x9, =hr_rgb
    ldrb w0, [x9, #1]
    bl putu
    ldr x0, =cam_msg_comma
    bl puts
    ldr x9, =hr_rgb
    ldrb w0, [x9, #2]
    bl putu
    ldr x0, =cam_msg_last
    bl puts
    ldr x9, =hr_rgb
    ldr x10, =HR_RGB_BYTES-3
    add x9, x9, x10
    ldrb w0, [x9]
    bl putu
    ldr x0, =cam_msg_comma
    bl puts
    ldr x9, =hr_rgb
    ldr x10, =HR_RGB_BYTES-2
    add x9, x9, x10
    ldrb w0, [x9]
    bl putu
    ldr x0, =cam_msg_comma
    bl puts
    ldr x9, =hr_rgb
    ldr x10, =HR_RGB_BYTES-1
    add x9, x9, x10
    ldrb w0, [x9]
    bl putu
    ldr x0, =hr_raw16
    bl hr_process_raw16
    mov x19, x0
    mov x20, x1
    ldr x0, =hr_raw16
    bl hr_process_raw16
    mov x21, x0
    mov x22, x1
    mov w0, w21
    ldr w1, =HR_PIXELS
    mov w2, #0
    bl hr_r_frame_rec
    ldr x0, =cam_msg_m1
    bl puts
    mov x0, x19
    bl putu
    ldr x0, =cam_msg_g1
    bl puts
    mov x0, x20
    bl putu
    ldr x0, =cam_msg_m2
    bl puts
    mov x0, x21
    bl putu
    ldr x0, =cam_msg_g2
    bl puts
    mov x0, x22
    bl putu
    ldr x0, =cam_msg_hrframes
    bl puts
    ldr x9, =hr_frame_n
    ldr x0, [x9]
    bl putu
    ldr x0, =cam_msg_rrec
    bl puts
    ldr x9, =r_rec_n
    ldr x0, [x9]
    bl putu
    ldr x0, =cam_msg_nl
    bl puts

    // One-shot 5MP structure route: nearest 2x2 Bayer sample -> 16x12 RGB ->
    // normal structure judge.  The live HR loop does not call this.
    bl hr_structure_sample
    ldr x0, =cam_msg_hrstruct
    bl puts
    ldr x9, =struct_unit_n
    ldr x0, [x9]
    bl putu
    ldr x0, =cam_msg_match
    bl puts
    ldr x9, =struct_match_n
    ldr x0, [x9]
    bl putu
    ldr x0, =cam_msg_gaps
    bl puts
    ldr x9, =struct_gap_n
    ldr x0, [x9]
    bl putu
    ldr x0, =cam_msg_nl
    bl puts

    // Exercise the full V4 live structure judgment window with two frames:
    // the second closes the 16 gaps opened by the first (+1 each).
    bl livev4_reset
    bl livev4_frame
    bl livev4_frame
    bl livev4_report
    bl liveid_selftest

    // Exercise the exact unchanged-raw fast path helpers.
    ldr x0, =hr_prev_raw
    ldr x1, =camera_raw
    bl hr_copy_raw
    ldr x0, =hr_prev_raw
    ldr x1, =camera_raw
    bl hr_compare_raw
    mov x19, x0
    ldr x9, =camera_raw
    ldrb w21, [x9]
    eor w10, w21, #1
    strb w10, [x9]
    ldr x0, =hr_prev_raw
    ldr x1, =camera_raw
    bl hr_compare_raw
    mov x20, x0
    ldr x9, =camera_raw
    strb w21, [x9]
    bl hr_identical_frame
    mov x21, x0
    ldr x0, =cam_msg_fast
    bl puts
    mov x0, x19
    bl putu
    ldr x0, =cam_msg_diff
    bl puts
    mov x0, x20
    bl putu
    ldr x0, =cam_msg_ident
    bl puts
    mov x0, x21
    bl putu
    ldr x0, =cam_msg_nl
    bl puts
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Convert the captured full-res RAW10 frame and judge it in the high-res
// F pixel layer.  No per-pixel Ard raw/A/N row is created.
camera_fullres_convert:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov x23, x0
    mov x0, x23
    mov w1, #CAM_STRIDE
    bl count_nonzero
    mov x20, x0
    mov x9, x23
    ldr x10, =((CAM_H - 1) * CAM_STRIDE)
    add x0, x9, x10
    mov w1, #CAM_STRIDE
    bl count_nonzero
    mov x22, x0
    ldr x9, =hr_frame_n
    ldr x10, [x9]
    cbz x10, cam16_process
    ldr x0, =hr_prev_raw
    mov x1, x23
    bl hr_compare_raw
    cbnz x0, cam16_identical
cam16_process:
    mov x0, x23
    ldr x1, =hr_raw16
    bl hr_unpack_raw10
    ldr x0, =hr_raw16
    bl hr_process_raw16
    mov x19, x0
    mov x21, x1
    ldr x0, =hr_prev_raw
    mov x1, x23
    bl hr_copy_raw
    b cam16_after
cam16_identical:
    bl hr_identical_frame
    mov x19, x0
    mov x21, x1
cam16_after:
    mov w0, w19
    ldr w1, =HR_PIXELS
    mov w2, #0
    bl hr_r_frame_rec
    ldr x0, =cam_msg_hr_nonzero
    bl puts
    mov x0, x20
    bl putu
    ldr x0, =cam_msg_last
    bl puts
    mov x0, x22
    bl putu
    ldr x0, =cam_msg_matched
    bl puts
    mov x0, x19
    bl putu
    ldr x0, =cam_msg_gaps
    bl puts
    mov x0, x21
    bl putu
    ldr x0, =cam_msg_hrframes
    bl puts
    ldr x9, =hr_frame_n
    ldr x0, [x9]
    bl putu
    ldr x0, =cam_msg_nl
    bl puts
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
.endif

// Real-hardware demo wrapper.  CAMERA_SELFTEST=1 reroutes to the QEMU
// conversion test; otherwise camera_capture_demo talks to mailbox/I2C/Unicam.
.global camera_demo
camera_demo:
.if CAMERA_SELFTEST
    b camera_selftest
.else
    b camera_capture_demo
.endif

camera_capture_demo:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    bl camera_power
    mov w19, w0
    ldr x0, =cam_msg_power
    bl puts
    mov w0, w19
    bl putu
    ldr x0, =cam_msg_nl
    bl puts

    bl i2c_init
    bl ov5647_detect
    mov w19, w0
    ldr x0, =cam_msg_detect
    bl puts
    mov w0, w19
    bl putu
    ldr x0, =cam_msg_nl
    bl puts
    cbz w19, cam_out

    bl unicam_power_clock
    bl unicam_arm
.if CAMERA_TEST_PATTERN
    mov w0, #1
.else
    mov w0, #0
.endif
    bl ov5647_start
    mov w19, w0
    ldr x0, =cam_msg_stream
    bl puts
    mov w0, w19
    bl putu
    ldr x0, =cam_msg_nl
    bl puts
    cbz w19, cam_out

.if CAMERA_LIVE_HR
    bl camera_live_hr_run
    b cam_out
.endif
.if CAMERA_LIVE
    bl camera_live_run
    b cam_out
.endif

    bl unicam_wait
    ldr x0, =cam_msg_capture
    bl puts
    ldr x9, =camera_lines
    ldr x0, [x9]
    bl putu
    ldr x0, =cam_msg_status
    bl puts
    ldr x9, =camera_status
    ldr w0, [x9]
    bl puthex32
    ldr x0, =cam_msg_ista
    bl puts
    ldr x9, =camera_ista
    ldr w0, [x9]
    bl puthex32
    ldr x0, =cam_msg_timedout
    bl puts
    ldr x9, =camera_timedout
    ldr x0, [x9]
    bl putu
    ldr x0, =cam_msg_err
    bl puts
    ldr x9, =camera_status
    ldr w10, [x9]
    ldr w11, =U_STA_ERROR
    and w0, w10, w11
    ldr x9, =camera_error
    str x0, [x9]
    bl putu
    ldr x0, =cam_msg_nl
    bl puts

    ldr x9, =camera_lines
    ldr x0, [x9]
.if CAMERA_FULL_RES
    // Unicam's line write pointer reports 1943 of 1944 at the frame-end
    // packet; the final line is drained by the 100 us delay in unicam_wait.
    cmp x0, #(CAM_H - 1)
.else
    cmp x0, #CAM_H
.endif
    b.lo cam_incomplete
    ldr x9, =camera_timedout
    ldr x0, [x9]
    cbnz x0, cam_incomplete
    ldr x9, =camera_error
    ldr x0, [x9]
    cbnz x0, cam_incomplete

.if CAMERA_FULL_RES
    ldr x0, =camera_raw
    bl camera_fullres_convert
    bl hr_structure_sample
    b cam_out
.endif

    ldr x0, =camera_raw
    mov w1, #CAM_STRIDE
    bl count_nonzero
    mov x20, x0
    bl ov5647_downsample_color
    ldr x0, =camera_rgb
    bl rgb_sums
    mov x19, x0
    mov x21, x1
    mov x22, x2
    ldr x0, =cam_msg_nonzero
    bl puts
    mov x0, x20
    bl putu
    ldr x0, =cam_msg_rsum
    bl puts
    mov x0, x19
    bl putu
    ldr x0, =cam_msg_gsum
    bl puts
    mov x0, x21
    bl putu
    ldr x0, =cam_msg_bsum
    bl puts
    mov x0, x22
    bl putu
    ldr x0, =camera_rgb
    mov w1, #1
    mov w2, #200
    bl judge_frame_color
    mov x19, x0
    ldr x0, =camera_rgb
    mov w1, #1
    mov w2, #200
    bl judge_frame_struct
    ldr x0, =cam_msg_match
    bl puts
    mov x0, x19
    bl putu
    ldr x0, =cam_msg_frames
    bl puts
    ldr x9, =frame_n
    ldr x0, [x9]
    bl putu
    ldr x0, =cam_msg_links
    bl puts
    ldr x9, =frame_link_n
    ldr x0, [x9]
    bl putu
    ldr x0, =cam_msg_nl
    bl puts
    b cam_out

cam_incomplete:
    ldr x0, =cam_msg_incomplete
    bl puts

cam_out:
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret
