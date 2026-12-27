// SparkOS V2：纯净版启动主流程。
//
// 只保留判定层与 V3.11 机制：
//   judge.S   Ard 内字节比对、索引、缺口、R 区
//   v311.S    可撤销的否定、C 组/W 整体、方向域、问题账本、候选集合
//
// 没有对象模型、没有 UQ、没有传感器环、没有行为调度。
// 目标：能在真机上电后通过串口看到这段输出。

.equ UNIT_LEN, 16
.equ AN_MAX,   2048
.equ ZONE_F,   1

.global s4_unified
s4_unified:
    stp x29, x30, [sp, #-16]!

    ldr x0, =msg_boot
    bl puts

    // ---- V4-Neuro-Symbolic seam, then the V4 mechanism demos ----
    bl ns_run

    // ---- 判定层：三次比对 ----
    // t=0 陌生 → 缺口
    ldr x0, =unit_a
    mov x1, #UNIT_LEN
    mov w2, #1
    mov w3, #0
    bl ard_judge
    mov w0, #1
    mov w1, #1
    mov w2, #0
    mov w3, #0
    bl r_rec

    // t=1 同一份数据 → 匹配，关闭缺口
    ldr x0, =unit_a
    mov x1, #UNIT_LEN
    mov w2, #1
    mov w3, #1
    bl ard_judge
    mov w0, #2
    mov w1, #1
    mov w2, #0
    mov w3, #1
    bl r_rec

    // t=2 另一种数据 → 新缺口
    ldr x0, =unit_b
    mov x1, #UNIT_LEN
    mov w2, #1
    mov w3, #2
    bl ard_judge
    mov w0, #1
    mov w1, #2
    mov w2, #0
    mov w3, #2
    bl r_rec

    // ---- 跨区链接：同一时刻画面与声音 ----
    ldr x0, =audio_s
    mov x1, #8
    mov w2, #0
    mov w3, #0
    bl ard2_add
    mov w11, w0
    ldr x0, =unit_a
    mov x1, #UNIT_LEN
    mov w2, #1
    mov w3, #0
    bl ard2_add
    mov w1, w11
    mov w2, #0
    bl xlink

    // ---- 打印判定计数 ----
    ldr x0, =msg_judge
    bl puts
    ldr x9, =a_idx_n
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_n
    bl puts
    ldr x9, =n_idx_n
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_u
    bl puts
    ldr x9, =u_idx_n
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_gap
    bl puts
    ldr x9, =gap_n
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_closed
    bl puts
    ldr x9, =gap_closed
    ldr x0, [x9]
    bl putu
    ldr x0, =newline_main
    bl puts

    // ---- V3.11 机制 ----
    bl v311_demo

    // ---- 传感器循环：每拍轮询一次，有数据就判定 ----
    bl sensor_init_all
    bl actuator_init_all
    ldr x9, =gap_n
    ldr w22, [x9]               // 循环前的缺口数
    mov x19, #0                 // tick
    mov x20, #0                 // 有数据的拍数
    mov x21, #0                 // 判定次数
1:  cmp x19, #8
    b.hs 2f
    ldr x0, =sens_buf
    mov w1, #64
    bl sensor_poll
    cbz w0, 3f
    add x20, x20, #1
    ldr x0, =sens_buf
    mov w1, #12
    mov w2, #1
    mov w3, w19
    bl ard_judge
    add x21, x21, #1
3:  add x19, x19, #1
    b 1b

2:  // 执行器
.if PCA9685
    // Vertical gimbal servo on PCA9685 channel 0: boot at 90 degrees.
    // P4 method actions later move it to 95/85 degrees.
    mov w0, #0
    mov w1, #90
    bl pca9685_set_servo
.else
    mov w0, #40
    bl actuator_write
    mov w0, #-40
    bl actuator_write
.endif

    ldr x0, =msg_loop
    bl puts
    mov x0, x19
    bl putu
    ldr x0, =msg_reads
    bl puts
    mov x0, x20
    bl putu
    ldr x0, =msg_units
    bl puts
    mov x0, x21
    bl putu
    ldr x0, =msg_gaps
    bl puts
    ldr x9, =gap_n
    ldr w10, [x9]
    sub x0, x10, x22
    bl putu
    ldr x0, =msg_act
    bl puts
    ldr x9, =track_n
    ldr x0, [x9]
    bl putu
    ldr x0, =newline_main
    bl puts

    bl vars_demo

    // ---- V3.8：价值观底座与同类/同一个 ----
    bl value_demo
    bl identity_demo
    bl graph_demo
    bl method_demo
    bl task_demo
    ldr x0, =msg_r
    bl puts
    ldr x9, =r_rec_n
    ldr x0, [x9]
    bl putu
    ldr x0, =newline_main
    bl puts

    // F 区帧判定后置演示（不改变上面的 V2 前缀输出）
    bl frame_demo

.if ROI_SELFTEST
    bl roi_selftest
.endif

.if METHODS
    // Executable method layer: a P4 trigger inspects an ROI and a gap trigger
    // selects Imagine.  This replaces the direct Imagine call below.
    bl mchain_demo
.endif

.if CAMERA
.if IMAGINE
.if METHODS
    // already executed by mchain_demo above
.else
    // Live camera build: build the I zone before the camera starts, because
    // CAMERA_LIVE_HR never returns to this main flow.
    bl imagine_demo
.endif
.endif
    // Real-hardware OV5647 capture + F-zone judgment.  Enabled only by
    // `make BOARD=rpi3 CAMERA=1`; QEMU tests build camera-off.
    bl camera_demo
.endif

    // Structure direction-field layer, after camera so camera link/counter
    // expectations are unaffected.
    bl struct_demo
    bl levels_demo
    ldr x0, =msg_pred
    bl puts
    ldr x9, =pred_hits_cum
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_pred_total
    bl puts
    ldr x9, =pred_total_cum
    ldr x0, [x9]
    bl putu
    ldr x0, =newline_main
    bl puts
    bl obj_ident_demo
    bl cw_demo
    bl action_demo

.if IMAGINE
.if CAMERA
    // already executed before camera_demo
.else
.if METHODS
    // already executed by mchain_demo above
.else
    bl imagine_demo
.endif
.endif
.endif

.if SDHOST_SELFTEST
    bl sdhost_selftest
.endif

    ldr x0, =msg_done
    bl puts

1:  wfi
    b 1b

    ldp x29, x30, [sp], #16
    ret

.section .rodata
msg_boot:    .asciz "SparkOS V2\n"
msg_judge:   .asciz "V2 JUDGE A="
msg_n:       .asciz " N="
msg_u:       .asciz " U="
msg_gap:     .asciz " GAP="
msg_closed:  .asciz " CLOSED="
msg_done:    .asciz "V2 done\n"
msg_r:       .asciz "V2 R recs="
msg_loop:    .asciz "V2 LOOP ticks="
msg_reads:   .asciz " reads="
msg_units:   .asciz " units="
msg_gaps:    .asciz " gaps="
msg_act:     .asciz " ACT="
newline_main: .asciz "\n"
msg_frame:   .asciz "V2 FRAME frames="
msg_struct:  .asciz "V2 STRUCT frames="
msg_whole_area: .asciz "V2 WHOLE area="
msg_whole_bbox: .asciz " bbox="
msg_whole_center: .asciz " center="
msg_whole_label: .asciz " label=W"
msg_comma_w: .asciz ","
msg_action: .asciz "V2 ACTION moveOther="
msg_action_b: .asciz " blocked="
msg_pred: .asciz "V2 PRED hits="
msg_pred_total: .asciz " total="
msg_gen: .asciz "V2 GEN same="
msg_gen8: .asciz "V2 GEN8 same="
msg_fr_units: .asciz " units="
msg_fr_match: .asciz " match="
msg_fr_gaps: .asciz " gaps="
msg_fr_whole: .asciz " whole="
msg_fr_r:    .asciz " frameR="
msg_fr_ridx: .asciz " ridx="

// F zone test frames: 16x12 RGB.  Frame B shares the left 8 columns
// with A and has 96 new right-half pixels (96 matched, 96 new units).
frame_a_rgb:
    .byte 0, 255, 0, 1, 254, 7, 2, 253, 14, 3, 252, 21
    .byte 4, 251, 28, 5, 250, 35, 6, 249, 42, 7, 248, 49
    .byte 8, 247, 56, 9, 246, 63, 10, 245, 70, 11, 244, 77
    .byte 12, 243, 84, 13, 242, 91, 14, 241, 98, 15, 240, 105
    .byte 16, 239, 112, 17, 238, 119, 18, 237, 126, 19, 236, 133
    .byte 20, 235, 140, 21, 234, 147, 22, 233, 154, 23, 232, 161
    .byte 24, 231, 168, 25, 230, 175, 26, 229, 182, 27, 228, 189
    .byte 28, 227, 196, 29, 226, 203, 30, 225, 210, 31, 224, 217
    .byte 32, 223, 224, 33, 222, 231, 34, 221, 238, 35, 220, 245
    .byte 36, 219, 252, 37, 218, 3, 38, 217, 10, 39, 216, 17
    .byte 40, 215, 24, 41, 214, 31, 42, 213, 38, 43, 212, 45
    .byte 44, 211, 52, 45, 210, 59, 46, 209, 66, 47, 208, 73
    .byte 48, 207, 80, 49, 206, 87, 50, 205, 94, 51, 204, 101
    .byte 52, 203, 108, 53, 202, 115, 54, 201, 122, 55, 200, 129
    .byte 56, 199, 136, 57, 198, 143, 58, 197, 150, 59, 196, 157
    .byte 60, 195, 164, 61, 194, 171, 62, 193, 178, 63, 192, 185
    .byte 64, 191, 192, 65, 190, 199, 66, 189, 206, 67, 188, 213
    .byte 68, 187, 220, 69, 186, 227, 70, 185, 234, 71, 184, 241
    .byte 72, 183, 248, 73, 182, 255, 74, 181, 6, 75, 180, 13
    .byte 76, 179, 20, 77, 178, 27, 78, 177, 34, 79, 176, 41
    .byte 80, 175, 48, 81, 174, 55, 82, 173, 62, 83, 172, 69
    .byte 84, 171, 76, 85, 170, 83, 86, 169, 90, 87, 168, 97
    .byte 88, 167, 104, 89, 166, 111, 90, 165, 118, 91, 164, 125
    .byte 92, 163, 132, 93, 162, 139, 94, 161, 146, 95, 160, 153
    .byte 96, 159, 160, 97, 158, 167, 98, 157, 174, 99, 156, 181
    .byte 100, 155, 188, 101, 154, 195, 102, 153, 202, 103, 152, 209
    .byte 104, 151, 216, 105, 150, 223, 106, 149, 230, 107, 148, 237
    .byte 108, 147, 244, 109, 146, 251, 110, 145, 2, 111, 144, 9
    .byte 112, 143, 16, 113, 142, 23, 114, 141, 30, 115, 140, 37
    .byte 116, 139, 44, 117, 138, 51, 118, 137, 58, 119, 136, 65
    .byte 120, 135, 72, 121, 134, 79, 122, 133, 86, 123, 132, 93
    .byte 124, 131, 100, 125, 130, 107, 126, 129, 114, 127, 128, 121
    .byte 128, 127, 128, 129, 126, 135, 130, 125, 142, 131, 124, 149
    .byte 132, 123, 156, 133, 122, 163, 134, 121, 170, 135, 120, 177
    .byte 136, 119, 184, 137, 118, 191, 138, 117, 198, 139, 116, 205
    .byte 140, 115, 212, 141, 114, 219, 142, 113, 226, 143, 112, 233
    .byte 144, 111, 240, 145, 110, 247, 146, 109, 254, 147, 108, 5
    .byte 148, 107, 12, 149, 106, 19, 150, 105, 26, 151, 104, 33
    .byte 152, 103, 40, 153, 102, 47, 154, 101, 54, 155, 100, 61
    .byte 156, 99, 68, 157, 98, 75, 158, 97, 82, 159, 96, 89
    .byte 160, 95, 96, 161, 94, 103, 162, 93, 110, 163, 92, 117
    .byte 164, 91, 124, 165, 90, 131, 166, 89, 138, 167, 88, 145
    .byte 168, 87, 152, 169, 86, 159, 170, 85, 166, 171, 84, 173
    .byte 172, 83, 180, 173, 82, 187, 174, 81, 194, 175, 80, 201
    .byte 176, 79, 208, 177, 78, 215, 178, 77, 222, 179, 76, 229
    .byte 180, 75, 236, 181, 74, 243, 182, 73, 250, 183, 72, 1
    .byte 184, 71, 8, 185, 70, 15, 186, 69, 22, 187, 68, 29
    .byte 188, 67, 36, 189, 66, 43, 190, 65, 50, 191, 64, 57
frame_b_rgb:
    .byte 0, 255, 0, 1, 254, 7, 2, 253, 14, 3, 252, 21
    .byte 4, 251, 28, 5, 250, 35, 6, 249, 42, 7, 248, 49
    .byte 8, 247, 184, 9, 246, 191, 10, 245, 198, 11, 244, 205
    .byte 12, 243, 212, 13, 242, 219, 14, 241, 226, 15, 240, 233
    .byte 16, 239, 112, 17, 238, 119, 18, 237, 126, 19, 236, 133
    .byte 20, 235, 140, 21, 234, 147, 22, 233, 154, 23, 232, 161
    .byte 24, 231, 40, 25, 230, 47, 26, 229, 54, 27, 228, 61
    .byte 28, 227, 68, 29, 226, 75, 30, 225, 82, 31, 224, 89
    .byte 32, 223, 224, 33, 222, 231, 34, 221, 238, 35, 220, 245
    .byte 36, 219, 252, 37, 218, 3, 38, 217, 10, 39, 216, 17
    .byte 40, 215, 152, 41, 214, 159, 42, 213, 166, 43, 212, 173
    .byte 44, 211, 180, 45, 210, 187, 46, 209, 194, 47, 208, 201
    .byte 48, 207, 80, 49, 206, 87, 50, 205, 94, 51, 204, 101
    .byte 52, 203, 108, 53, 202, 115, 54, 201, 122, 55, 200, 129
    .byte 56, 199, 8, 57, 198, 15, 58, 197, 22, 59, 196, 29
    .byte 60, 195, 36, 61, 194, 43, 62, 193, 50, 63, 192, 57
    .byte 64, 191, 192, 65, 190, 199, 66, 189, 206, 67, 188, 213
    .byte 68, 187, 220, 69, 186, 227, 70, 185, 234, 71, 184, 241
    .byte 72, 183, 120, 73, 182, 127, 74, 181, 134, 75, 180, 141
    .byte 76, 179, 148, 77, 178, 155, 78, 177, 162, 79, 176, 169
    .byte 80, 175, 48, 81, 174, 55, 82, 173, 62, 83, 172, 69
    .byte 84, 171, 76, 85, 170, 83, 86, 169, 90, 87, 168, 97
    .byte 88, 167, 232, 89, 166, 239, 90, 165, 246, 91, 164, 253
    .byte 92, 163, 4, 93, 162, 11, 94, 161, 18, 95, 160, 25
    .byte 96, 159, 160, 97, 158, 167, 98, 157, 174, 99, 156, 181
    .byte 100, 155, 188, 101, 154, 195, 102, 153, 202, 103, 152, 209
    .byte 104, 151, 88, 105, 150, 95, 106, 149, 102, 107, 148, 109
    .byte 108, 147, 116, 109, 146, 123, 110, 145, 130, 111, 144, 137
    .byte 112, 143, 16, 113, 142, 23, 114, 141, 30, 115, 140, 37
    .byte 116, 139, 44, 117, 138, 51, 118, 137, 58, 119, 136, 65
    .byte 120, 135, 200, 121, 134, 207, 122, 133, 214, 123, 132, 221
    .byte 124, 131, 228, 125, 130, 235, 126, 129, 242, 127, 128, 249
    .byte 128, 127, 128, 129, 126, 135, 130, 125, 142, 131, 124, 149
    .byte 132, 123, 156, 133, 122, 163, 134, 121, 170, 135, 120, 177
    .byte 136, 119, 56, 137, 118, 63, 138, 117, 70, 139, 116, 77
    .byte 140, 115, 84, 141, 114, 91, 142, 113, 98, 143, 112, 105
    .byte 144, 111, 240, 145, 110, 247, 146, 109, 254, 147, 108, 5
    .byte 148, 107, 12, 149, 106, 19, 150, 105, 26, 151, 104, 33
    .byte 152, 103, 168, 153, 102, 175, 154, 101, 182, 155, 100, 189
    .byte 156, 99, 196, 157, 98, 203, 158, 97, 210, 159, 96, 217
    .byte 160, 95, 96, 161, 94, 103, 162, 93, 110, 163, 92, 117
    .byte 164, 91, 124, 165, 90, 131, 166, 89, 138, 167, 88, 145
    .byte 168, 87, 24, 169, 86, 31, 170, 85, 38, 171, 84, 45
    .byte 172, 83, 52, 173, 82, 59, 174, 81, 66, 175, 80, 73
    .byte 176, 79, 208, 177, 78, 215, 178, 77, 222, 179, 76, 229
    .byte 180, 75, 236, 181, 74, 243, 182, 73, 250, 183, 72, 1
    .byte 184, 71, 136, 185, 70, 143, 186, 69, 150, 187, 68, 157
    .byte 188, 67, 164, 189, 66, 171, 190, 65, 178, 191, 64, 185

// Structure-layer test frames: same luma (R+G+B)/3, different RGB.
// Therefore direction-field units match while direct-color units do not.
struct_a_rgb:
    .byte 0, 0, 50, 16, 0, 50, 32, 0, 50, 48, 0, 50
    .byte 64, 0, 50, 80, 0, 50, 96, 0, 50, 112, 0, 50
    .byte 128, 0, 50, 144, 0, 50, 160, 0, 50, 176, 0, 50
    .byte 192, 0, 50, 208, 0, 50, 224, 0, 50, 240, 0, 50
    .byte 4, 20, 50, 20, 20, 50, 36, 20, 50, 52, 20, 50
    .byte 68, 20, 50, 84, 20, 50, 100, 20, 50, 116, 20, 50
    .byte 132, 20, 50, 148, 20, 50, 164, 20, 50, 180, 20, 50
    .byte 196, 20, 50, 212, 20, 50, 228, 20, 50, 244, 20, 50
    .byte 8, 40, 50, 24, 40, 50, 40, 40, 50, 56, 40, 50
    .byte 72, 40, 50, 88, 40, 50, 104, 40, 50, 120, 40, 50
    .byte 136, 40, 50, 152, 40, 50, 168, 40, 50, 184, 40, 50
    .byte 200, 40, 50, 216, 40, 50, 232, 40, 50, 248, 40, 50
    .byte 12, 60, 50, 28, 60, 50, 44, 60, 50, 60, 60, 50
    .byte 76, 60, 50, 92, 60, 50, 108, 60, 50, 124, 60, 50
    .byte 140, 60, 50, 156, 60, 50, 172, 60, 50, 188, 60, 50
    .byte 204, 60, 50, 220, 60, 50, 236, 60, 50, 252, 60, 50
    .byte 16, 80, 50, 32, 80, 50, 48, 80, 50, 64, 80, 50
    .byte 80, 80, 50, 96, 80, 50, 112, 80, 50, 128, 80, 50
    .byte 144, 80, 50, 160, 80, 50, 176, 80, 50, 192, 80, 50
    .byte 208, 80, 50, 224, 80, 50, 240, 80, 50, 0, 80, 50
    .byte 20, 100, 50, 36, 100, 50, 52, 100, 50, 68, 100, 50
    .byte 84, 100, 50, 100, 100, 50, 116, 100, 50, 132, 100, 50
    .byte 148, 100, 50, 164, 100, 50, 180, 100, 50, 196, 100, 50
    .byte 212, 100, 50, 228, 100, 50, 244, 100, 50, 4, 100, 50
    .byte 24, 120, 50, 40, 120, 50, 56, 120, 50, 72, 120, 50
    .byte 88, 120, 50, 104, 120, 50, 120, 120, 50, 136, 120, 50
    .byte 152, 120, 50, 168, 120, 50, 184, 120, 50, 200, 120, 50
    .byte 216, 120, 50, 232, 120, 50, 248, 120, 50, 8, 120, 50
    .byte 28, 140, 50, 44, 140, 50, 60, 140, 50, 76, 140, 50
    .byte 92, 140, 50, 108, 140, 50, 124, 140, 50, 140, 140, 50
    .byte 156, 140, 50, 172, 140, 50, 188, 140, 50, 204, 140, 50
    .byte 220, 140, 50, 236, 140, 50, 252, 140, 50, 12, 140, 50
    .byte 32, 160, 50, 48, 160, 50, 64, 160, 50, 80, 160, 50
    .byte 96, 160, 50, 112, 160, 50, 128, 160, 50, 144, 160, 50
    .byte 160, 160, 50, 176, 160, 50, 192, 160, 50, 208, 160, 50
    .byte 224, 160, 50, 240, 160, 50, 0, 160, 50, 16, 160, 50
    .byte 36, 180, 50, 52, 180, 50, 68, 180, 50, 84, 180, 50
    .byte 100, 180, 50, 116, 180, 50, 132, 180, 50, 148, 180, 50
    .byte 164, 180, 50, 180, 180, 50, 196, 180, 50, 212, 180, 50
    .byte 228, 180, 50, 244, 180, 50, 4, 180, 50, 20, 180, 50
    .byte 40, 200, 50, 56, 200, 50, 72, 200, 50, 88, 200, 50
    .byte 104, 200, 50, 120, 200, 50, 136, 200, 50, 152, 200, 50
    .byte 168, 200, 50, 184, 200, 50, 200, 200, 50, 216, 200, 50
    .byte 232, 200, 50, 248, 200, 50, 8, 200, 50, 24, 200, 50
    .byte 44, 220, 50, 60, 220, 50, 76, 220, 50, 92, 220, 50
    .byte 108, 220, 50, 124, 220, 50, 140, 220, 50, 156, 220, 50
    .byte 172, 220, 50, 188, 220, 50, 204, 220, 50, 220, 220, 50
    .byte 236, 220, 50, 252, 220, 50, 12, 220, 50, 28, 220, 50
struct_b_rgb:
    .byte 50, 0, 0, 50, 16, 0, 50, 32, 0, 50, 48, 0
    .byte 50, 64, 0, 50, 80, 0, 50, 96, 0, 50, 112, 0
    .byte 50, 128, 0, 50, 144, 0, 50, 160, 0, 50, 176, 0
    .byte 50, 192, 0, 50, 208, 0, 50, 224, 0, 50, 240, 0
    .byte 50, 4, 20, 50, 20, 20, 50, 36, 20, 50, 52, 20
    .byte 50, 68, 20, 50, 84, 20, 50, 100, 20, 50, 116, 20
    .byte 50, 132, 20, 50, 148, 20, 50, 164, 20, 50, 180, 20
    .byte 50, 196, 20, 50, 212, 20, 50, 228, 20, 50, 244, 20
    .byte 50, 8, 40, 50, 24, 40, 50, 40, 40, 50, 56, 40
    .byte 50, 72, 40, 50, 88, 40, 50, 104, 40, 50, 120, 40
    .byte 50, 136, 40, 50, 152, 40, 50, 168, 40, 50, 184, 40
    .byte 50, 200, 40, 50, 216, 40, 50, 232, 40, 50, 248, 40
    .byte 50, 12, 60, 50, 28, 60, 50, 44, 60, 50, 60, 60
    .byte 50, 76, 60, 50, 92, 60, 50, 108, 60, 50, 124, 60
    .byte 50, 140, 60, 50, 156, 60, 50, 172, 60, 50, 188, 60
    .byte 50, 204, 60, 50, 220, 60, 50, 236, 60, 50, 252, 60
    .byte 50, 16, 80, 50, 32, 80, 50, 48, 80, 50, 64, 80
    .byte 50, 80, 80, 50, 96, 80, 50, 112, 80, 50, 128, 80
    .byte 50, 144, 80, 50, 160, 80, 50, 176, 80, 50, 192, 80
    .byte 50, 208, 80, 50, 224, 80, 50, 240, 80, 50, 0, 80
    .byte 50, 20, 100, 50, 36, 100, 50, 52, 100, 50, 68, 100
    .byte 50, 84, 100, 50, 100, 100, 50, 116, 100, 50, 132, 100
    .byte 50, 148, 100, 50, 164, 100, 50, 180, 100, 50, 196, 100
    .byte 50, 212, 100, 50, 228, 100, 50, 244, 100, 50, 4, 100
    .byte 50, 24, 120, 50, 40, 120, 50, 56, 120, 50, 72, 120
    .byte 50, 88, 120, 50, 104, 120, 50, 120, 120, 50, 136, 120
    .byte 50, 152, 120, 50, 168, 120, 50, 184, 120, 50, 200, 120
    .byte 50, 216, 120, 50, 232, 120, 50, 248, 120, 50, 8, 120
    .byte 50, 28, 140, 50, 44, 140, 50, 60, 140, 50, 76, 140
    .byte 50, 92, 140, 50, 108, 140, 50, 124, 140, 50, 140, 140
    .byte 50, 156, 140, 50, 172, 140, 50, 188, 140, 50, 204, 140
    .byte 50, 220, 140, 50, 236, 140, 50, 252, 140, 50, 12, 140
    .byte 50, 32, 160, 50, 48, 160, 50, 64, 160, 50, 80, 160
    .byte 50, 96, 160, 50, 112, 160, 50, 128, 160, 50, 144, 160
    .byte 50, 160, 160, 50, 176, 160, 50, 192, 160, 50, 208, 160
    .byte 50, 224, 160, 50, 240, 160, 50, 0, 160, 50, 16, 160
    .byte 50, 36, 180, 50, 52, 180, 50, 68, 180, 50, 84, 180
    .byte 50, 100, 180, 50, 116, 180, 50, 132, 180, 50, 148, 180
    .byte 50, 164, 180, 50, 180, 180, 50, 196, 180, 50, 212, 180
    .byte 50, 228, 180, 50, 244, 180, 50, 4, 180, 50, 20, 180
    .byte 50, 40, 200, 50, 56, 200, 50, 72, 200, 50, 88, 200
    .byte 50, 104, 200, 50, 120, 200, 50, 136, 200, 50, 152, 200
    .byte 50, 168, 200, 50, 184, 200, 50, 200, 200, 50, 216, 200
    .byte 50, 232, 200, 50, 248, 200, 50, 8, 200, 50, 24, 200
    .byte 50, 44, 220, 50, 60, 220, 50, 76, 220, 50, 92, 220
    .byte 50, 108, 220, 50, 124, 220, 50, 140, 220, 50, 156, 220
    .byte 50, 172, 220, 50, 188, 220, 50, 204, 220, 50, 220, 220
    .byte 50, 236, 220, 50, 252, 220, 50, 12, 220, 50, 28, 220
struct_c_rgb:
    .byte 0, 0, 50, 16, 0, 50, 32, 0, 50, 48, 0, 50
    .byte 64, 0, 50, 80, 0, 50, 96, 0, 50, 112, 0, 50
    .byte 128, 0, 50, 144, 0, 50, 160, 0, 50, 176, 0, 50
    .byte 192, 0, 50, 208, 0, 50, 224, 0, 50, 240, 0, 50
    .byte 4, 20, 50, 20, 20, 50, 36, 20, 50, 52, 20, 50
    .byte 68, 20, 50, 84, 20, 50, 100, 20, 50, 116, 20, 50
    .byte 132, 20, 50, 148, 20, 50, 164, 20, 50, 180, 20, 50
    .byte 196, 20, 50, 212, 20, 50, 228, 20, 50, 244, 20, 50
    .byte 8, 40, 50, 24, 40, 50, 40, 40, 50, 56, 40, 50
    .byte 72, 40, 50, 88, 40, 50, 104, 40, 50, 120, 40, 50
    .byte 136, 40, 50, 152, 40, 50, 168, 40, 50, 184, 40, 50
    .byte 200, 40, 50, 216, 40, 50, 232, 40, 50, 248, 40, 50
    .byte 12, 60, 50, 28, 60, 50, 44, 60, 50, 60, 60, 50
    .byte 76, 60, 50, 92, 60, 50, 108, 60, 50, 124, 60, 50
    .byte 140, 60, 50, 156, 60, 50, 172, 60, 50, 188, 60, 50
    .byte 204, 60, 50, 220, 60, 50, 236, 60, 50, 252, 60, 50
    .byte 16, 80, 50, 32, 80, 50, 48, 80, 50, 64, 80, 50
    .byte 80, 80, 50, 96, 80, 50, 112, 80, 50, 128, 80, 50
    .byte 144, 80, 50, 160, 80, 50, 176, 80, 50, 192, 80, 50
    .byte 208, 80, 50, 224, 80, 50, 240, 80, 50, 0, 80, 50
    .byte 20, 100, 50, 36, 100, 50, 52, 100, 50, 68, 100, 50
    .byte 84, 100, 50, 100, 100, 50, 116, 100, 50, 132, 100, 50
    .byte 148, 100, 50, 164, 100, 50, 180, 100, 50, 196, 100, 50
    .byte 212, 100, 50, 228, 100, 50, 244, 100, 50, 4, 100, 50
    .byte 24, 120, 50, 40, 120, 50, 56, 120, 50, 72, 120, 50
    .byte 88, 120, 50, 104, 120, 50, 120, 120, 50, 136, 120, 50
    .byte 152, 120, 50, 168, 120, 50, 184, 120, 50, 200, 120, 50
    .byte 216, 120, 50, 232, 120, 50, 248, 120, 50, 8, 120, 50
    .byte 156, 140, 50, 172, 140, 50, 188, 140, 50, 204, 140, 50
    .byte 220, 140, 50, 236, 140, 50, 252, 140, 50, 12, 140, 50
    .byte 28, 140, 50, 44, 140, 50, 60, 140, 50, 76, 140, 50
    .byte 92, 140, 50, 108, 140, 50, 124, 140, 50, 140, 140, 50
    .byte 160, 160, 50, 176, 160, 50, 192, 160, 50, 208, 160, 50
    .byte 224, 160, 50, 240, 160, 50, 0, 160, 50, 16, 160, 50
    .byte 32, 160, 50, 48, 160, 50, 64, 160, 50, 80, 160, 50
    .byte 96, 160, 50, 112, 160, 50, 128, 160, 50, 144, 160, 50
    .byte 164, 180, 50, 180, 180, 50, 196, 180, 50, 212, 180, 50
    .byte 228, 180, 50, 244, 180, 50, 4, 180, 50, 20, 180, 50
    .byte 36, 180, 50, 52, 180, 50, 68, 180, 50, 84, 180, 50
    .byte 100, 180, 50, 116, 180, 50, 132, 180, 50, 148, 180, 50
    .byte 168, 200, 50, 184, 200, 50, 200, 200, 50, 216, 200, 50
    .byte 232, 200, 50, 248, 200, 50, 8, 200, 50, 24, 200, 50
    .byte 40, 200, 50, 56, 200, 50, 72, 200, 50, 88, 200, 50
    .byte 104, 200, 50, 120, 200, 50, 136, 200, 50, 152, 200, 50
    .byte 172, 220, 50, 188, 220, 50, 204, 220, 50, 220, 220, 50
    .byte 236, 220, 50, 252, 220, 50, 12, 220, 50, 28, 220, 50
    .byte 44, 220, 50, 60, 220, 50, 76, 220, 50, 92, 220, 50
    .byte 108, 220, 50, 124, 220, 50, 140, 220, 50, 156, 220, 50

struct_d_rgb:
    .byte 0, 0, 50, 16, 0, 50, 32, 0, 50, 48, 0, 50
    .byte 64, 0, 50, 80, 0, 50, 96, 0, 50, 112, 0, 50
    .byte 128, 0, 50, 144, 0, 50, 160, 0, 50, 176, 0, 50
    .byte 192, 0, 50, 208, 0, 50, 224, 0, 50, 240, 0, 50
    .byte 4, 20, 50, 20, 20, 50, 36, 20, 50, 52, 20, 50
    .byte 68, 20, 50, 84, 20, 50, 100, 20, 50, 116, 20, 50
    .byte 132, 20, 50, 148, 20, 50, 164, 20, 50, 180, 20, 50
    .byte 196, 20, 50, 212, 20, 50, 228, 20, 50, 244, 20, 50
    .byte 8, 40, 50, 24, 40, 50, 40, 40, 50, 56, 40, 50
    .byte 72, 40, 50, 88, 40, 50, 104, 40, 50, 120, 40, 50
    .byte 136, 40, 50, 152, 40, 50, 168, 40, 50, 184, 40, 50
    .byte 200, 40, 50, 216, 40, 50, 232, 40, 50, 248, 40, 50
    .byte 12, 60, 50, 28, 60, 50, 44, 60, 50, 60, 60, 50
    .byte 76, 60, 50, 92, 60, 50, 108, 60, 50, 124, 60, 50
    .byte 140, 60, 50, 156, 60, 50, 172, 60, 50, 188, 60, 50
    .byte 204, 60, 50, 220, 60, 50, 236, 60, 50, 252, 60, 50
    .byte 16, 80, 50, 32, 80, 50, 48, 80, 50, 64, 80, 50
    .byte 80, 80, 50, 96, 80, 50, 112, 80, 50, 128, 80, 50
    .byte 144, 80, 50, 160, 80, 50, 176, 80, 50, 192, 80, 50
    .byte 132, 80, 50, 148, 80, 50, 164, 80, 50, 180, 80, 50
    .byte 20, 100, 50, 36, 100, 50, 52, 100, 50, 68, 100, 50
    .byte 84, 100, 50, 100, 100, 50, 116, 100, 50, 132, 100, 50
    .byte 148, 100, 50, 164, 100, 50, 180, 100, 50, 196, 100, 50
    .byte 212, 100, 50, 228, 100, 50, 244, 100, 50, 4, 100, 50
    .byte 24, 120, 50, 40, 120, 50, 56, 120, 50, 72, 120, 50
    .byte 88, 120, 50, 104, 120, 50, 120, 120, 50, 136, 120, 50
    .byte 152, 120, 50, 168, 120, 50, 184, 120, 50, 200, 120, 50
    .byte 216, 120, 50, 232, 120, 50, 248, 120, 50, 8, 120, 50
    .byte 156, 140, 50, 172, 140, 50, 188, 140, 50, 204, 140, 50
    .byte 220, 140, 50, 236, 140, 50, 252, 140, 50, 12, 140, 50
    .byte 28, 140, 50, 44, 140, 50, 60, 140, 50, 76, 140, 50
    .byte 92, 140, 50, 108, 140, 50, 124, 140, 50, 140, 140, 50
    .byte 160, 160, 50, 176, 160, 50, 192, 160, 50, 208, 160, 50
    .byte 224, 160, 50, 240, 160, 50, 0, 160, 50, 16, 160, 50
    .byte 32, 160, 50, 48, 160, 50, 64, 160, 50, 80, 160, 50
    .byte 96, 160, 50, 112, 160, 50, 128, 160, 50, 144, 160, 50
    .byte 164, 180, 50, 180, 180, 50, 196, 180, 50, 212, 180, 50
    .byte 228, 180, 50, 244, 180, 50, 4, 180, 50, 20, 180, 50
    .byte 36, 180, 50, 52, 180, 50, 68, 180, 50, 84, 180, 50
    .byte 100, 180, 50, 116, 180, 50, 132, 180, 50, 148, 180, 50
    .byte 168, 200, 50, 184, 200, 50, 200, 200, 50, 216, 200, 50
    .byte 232, 200, 50, 248, 200, 50, 8, 200, 50, 24, 200, 50
    .byte 40, 200, 50, 56, 200, 50, 72, 200, 50, 88, 200, 50
    .byte 104, 200, 50, 120, 200, 50, 136, 200, 50, 152, 200, 50
    .byte 172, 220, 50, 188, 220, 50, 204, 220, 50, 220, 220, 50
    .byte 236, 220, 50, 252, 220, 50, 12, 220, 50, 28, 220, 50
    .byte 44, 220, 50, 60, 220, 50, 76, 220, 50, 92, 220, 50
    .byte 108, 220, 50, 124, 220, 50, 140, 220, 50, 156, 220, 50

gen8_rgb:
    .byte 0, 0, 40, 25, 0, 40, 50, 0, 40, 75, 0, 40
    .byte 100, 0, 40, 125, 0, 40, 150, 0, 40, 175, 0, 40
    .byte 7, 30, 40, 32, 30, 40, 57, 30, 40, 82, 30, 40
    .byte 107, 30, 40, 132, 30, 40, 157, 30, 40, 182, 30, 40
    .byte 14, 60, 40, 39, 60, 40, 64, 60, 40, 89, 60, 40
    .byte 114, 60, 40, 139, 60, 40, 164, 60, 40, 189, 60, 40
    .byte 21, 90, 40, 46, 90, 40, 71, 90, 40, 96, 90, 40
    .byte 121, 90, 40, 146, 90, 40, 171, 90, 40, 196, 90, 40
    .byte 28, 120, 40, 53, 120, 40, 78, 120, 40, 103, 120, 40
    .byte 128, 120, 40, 153, 120, 40, 178, 120, 40, 203, 120, 40
    .byte 35, 150, 40, 60, 150, 40, 85, 150, 40, 110, 150, 40
    .byte 135, 150, 40, 160, 150, 40, 185, 150, 40, 210, 150, 40
    .byte 42, 180, 40, 67, 180, 40, 92, 180, 40, 117, 180, 40
    .byte 142, 180, 40, 167, 180, 40, 192, 180, 40, 217, 180, 40
    .byte 49, 210, 40, 74, 210, 40, 99, 210, 40, 124, 210, 40
    .byte 149, 210, 40, 174, 210, 40, 199, 210, 40, 224, 210, 40
gen8_expected:
    .byte 0, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 2, 0, 2, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 2, 0, 2, 0, 0, 0, 0, 0
    .byte 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 2, 0, 0, 0, 2, 0, 0, 0, 0, 0
    .byte 2, 0, 2, 0, 2, 0, 2, 0, 0, 0, 0, 0
    .byte 2, 0, 2, 0, 2, 0, 2, 0, 0, 0, 0, 0
    .byte 2, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 2, 0, 0, 0, 2, 0, 0, 0, 0, 0
    .byte 2, 0, 2, 0, 2, 0, 2, 0, 0, 0, 0, 0
    .byte 2, 0, 2, 0, 2, 0, 2, 0, 0, 0, 0, 0
    .byte 2, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0
    .byte 0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 2, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 2, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0
    .byte 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0

.section .bss
.align 3
sens_buf: .skip 64
.global struct_c_frame
struct_c_frame: .skip 4
.global struct_d_frame
struct_d_frame: .skip 4
unit_a:   .skip UNIT_LEN
unit_b:   .skip UNIT_LEN
audio_s:  .skip 8

.section .text
// 启动时把测试数据填进 bss
.global v1_fill
v1_fill:
    ldr x9, =unit_a
    mov w10, #0x11111111
    mov w11, #4
1:  str w10, [x9], #4
    subs w11, w11, #1
    b.ne 1b
    ldr x9, =unit_b
    mov w10, #0x22222222
    mov w11, #4
2:  str w10, [x9], #4
    subs w11, w11, #1
    b.ne 2b
    ldr x9, =audio_s
    mov w10, #0x33333333
    str w10, [x9]
    str w10, [x9, #4]
    // Keep the legacy 8-entry A-table limit for the original demos;
    // judge_frame_color raises it to 256 for 192 pixel units.
    ldr x9, =an_limit
    mov w10, #8
    str x10, [x9]
    ret

// ---------------------------------------------------------------- 兼容表
// judge.S 里的缺口记录用这几个表；V1 只保留它们，不再带对象模型。
.section .bss
.align 3
.global an_n
an_n:       .skip 8
.global an_limit
an_limit:   .skip 8
.global an_ground
an_ground:  .skip AN_MAX*4
.global an_zone
an_zone:    .skip AN_MAX
.global an_kind
an_kind:    .skip AN_MAX
.global an_active
an_active:  .skip AN_MAX

.section .text
// 定时器中断：V1 不调度，只把中断吃掉
.global s2_irq_handler
s2_irq_handler:
    ret

// ---------------------------------------------------------------- F zone frame demo
// Two 16x12 RGB frames are judged through judge_frame_color. The first frame's
// 192 units are all new; the second shares 96 and adds 96 new color units.
// The A-table limit is raised inside judge_frame_color.
.global frame_demo
frame_demo:
    stp x29, x30, [sp, #-16]!

    ldr x0, =frame_a_rgb
    mov w1, #ZONE_F
    mov w2, #100
    bl judge_frame_color

    ldr x0, =frame_b_rgb
    mov w1, #ZONE_F
    mov w2, #101
    bl judge_frame_color

    ldr x0, =msg_frame
    bl puts
    ldr x9, =frame_n
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_fr_units
    bl puts
    ldr x9, =frame_unit_n
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_fr_match
    bl puts
    ldr x9, =frame_match_n
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_fr_gaps
    bl puts
    ldr x9, =frame_gap_n
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_fr_whole
    bl puts
    ldr x9, =whole_n
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_fr_r
    bl puts
    ldr x9, =frame_r_n
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_fr_ridx
    bl puts
    ldr x9, =frame_ridx_n
    ldr x0, [x9]
    bl putu
    ldr x0, =newline_main
    bl puts

    ldp x29, x30, [sp], #16
    ret

// ---------------------------------------------------------------- action/intervention probe
// Uses the existing actuator + sensor-pattern chain: property 0 asks whether
// acting makes something move; property 1 asks whether a forward command is
// blocked.  This is the OS's action/readback proof path; real servo/microphone/
// touch drivers are still separate hardware work.
.global action_demo
action_demo:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w0, #0
    bl test_prop
    mov w19, w0
    mov w0, #1
    bl test_prop
    mov w20, w0
    ldr x0, =msg_action
    bl puts
    mov w0, w19
    bl putu
    ldr x0, =msg_action_b
    bl puts
    mov w0, w20
    bl putu
    ldr x0, =newline_main
    bl puts
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// ---------------------------------------------------------------- F structure demo
// Two RGB frames with identical luma (R+G+B)/3 but different RGB match 16/16;
// a third frame changes only the lower luma rows, yielding a partial match and
// a whole-A owner index; a fourth changes one cell of the third to add one new
// unit, giving a second whole-A index for C/W grouping.
.global struct_demo
struct_demo:
    stp x29, x30, [sp, #-16]!
    ldr x0, =struct_a_rgb
    mov w1, #ZONE_F
    mov w2, #110
    bl judge_frame_struct
    ldr x0, =obj_a_units
    bl obj_save_units
    ldr x0, =struct_buf
    bl pred_update
    ldr x0, =struct_b_rgb
    mov w1, #ZONE_F
    mov w2, #111
    bl judge_frame_struct
    ldr x0, =obj_b_units
    bl obj_save_units
    ldr x0, =struct_buf
    bl pred_update
    ldr x0, =struct_c_rgb
    mov w1, #ZONE_F
    mov w2, #112
    bl judge_frame_struct
    ldr x9, =struct_c_frame
    str w1, [x9]
    ldr x0, =obj_c_units
    bl obj_save_units
    ldr x0, =struct_buf
    bl whole_bind_struct
    ldr x0, =struct_buf
    bl pred_update
    ldr x9, =obj_c_center
    ldr x10, =whole_center_x
    ldr w11, [x10]
    str w11, [x9]
    ldr x10, =whole_center_y
    ldr w11, [x10]
    str w11, [x9, #4]
    ldr x0, =struct_d_rgb
    mov w1, #ZONE_F
    mov w2, #113
    bl judge_frame_struct
    ldr x9, =struct_d_frame
    str w1, [x9]
    ldr x0, =obj_d_units
    bl obj_save_units
    // Bind D into one whole: bbox/area/center/label.
    ldr x0, =struct_buf
    bl whole_bind_struct
    ldr x0, =struct_buf
    bl pred_update
    ldr x0, =struct_d_rgb
    mov w1, #16
    mov w2, #12
    ldr x3, =gen_buf
    bl encode_units_general
    ldr x0, =struct_buf
    ldr x1, =gen_buf
    mov w2, #192
    bl mem_eq
    ldr x9, =general_same
    str w0, [x9]
    ldr x0, =gen8_rgb
    mov w1, #8
    mov w2, #8
    ldr x3, =gen_buf
    bl encode_units_general
    ldr x0, =gen_buf
    ldr x1, =gen8_expected
    mov w2, #192
    bl mem_eq
    ldr x9, =general8_same
    str w0, [x9]
    ldr x9, =obj_d_center
    ldr x10, =whole_center_x
    ldr w11, [x10]
    str w11, [x9]
    ldr x10, =whole_center_y
    ldr w11, [x10]
    str w11, [x9, #4]
    ldr x0, =msg_struct
    bl puts
    ldr x9, =struct_frame_n
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_fr_units
    bl puts
    ldr x9, =struct_unit_n
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_fr_match
    bl puts
    ldr x9, =struct_match_n
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_fr_gaps
    bl puts
    ldr x9, =struct_gap_n
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_fr_whole
    bl puts
    ldr x9, =struct_whole_n
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_fr_r
    bl puts
    ldr x9, =struct_r_n
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_fr_ridx
    bl puts
    ldr x9, =struct_ridx_n
    ldr x0, [x9]
    bl putu
    ldr x0, =newline_main
    bl puts
    ldr x0, =msg_gen
    bl puts
    ldr x9, =general_same
    ldr x0, [x9]
    bl putu
    ldr x0, =newline_main
    bl puts
    ldr x0, =msg_gen8
    bl puts
    ldr x9, =general8_same
    ldr x0, [x9]
    bl putu
    ldr x0, =newline_main
    bl puts
    ldr x0, =msg_whole_area
    bl puts
    ldr x9, =whole_area
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_whole_bbox
    bl puts
    ldr x9, =whole_x0
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_comma_w
    bl puts
    ldr x9, =whole_y0
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_comma_w
    bl puts
    ldr x9, =whole_x1
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_comma_w
    bl puts
    ldr x9, =whole_y1
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_whole_center
    bl puts
    ldr x9, =whole_center_x
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_comma_w
    bl puts
    ldr x9, =whole_center_y
    ldr x0, [x9]
    bl putu
    ldr x0, =msg_whole_label
    bl puts
    ldr x9, =whole_area
    ldr x0, [x9]
    bl putu
    ldr x0, =newline_main
    bl puts
    ldp x29, x30, [sp], #16
    ret
