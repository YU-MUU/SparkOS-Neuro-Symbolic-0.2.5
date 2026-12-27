// SparkOS：按基础规则重写的判定层（Ard 内字节比对 + 索引 + 缺口 + R 区）。
//
// 规则：
//   匹配   在 Ard 区内按字节完全相等，不在 A 区比 key
//   缺口   判定失败 → A 区里一条肯定认识（kind=1），不是独立区
//   索引   匹配成功只加索引（A / N / X），不移动原始数据
//   R      第七个区，记录整条带内部时间写进 Ard，只被索引一次
//   奖惩   gap close +1 / contradiction resolution +2 / contradiction −1

.equ ARD2_MAX,   2048
.equ ARD2_POOL,  65520
.equ IDX_MAX,    4096
.equ ZONE_S,     0
.equ ZONE_F,     1
.equ ZONE_R,     6
.equ ZONE_D,     7          // Python's D (angle) zone; OS keeps R=6
.equ IDX_KIND_R, 3
.equ IDX_KIND_D, 4          // D index: target unit -> D raw (idx_raw2)
.equ ANGLE_BYTES, 4
.equ R_KIND_COLOR_FRAME, 9
.equ R_KIND_STRUCT_FRAME, 11
.equ MIDX_KIND_A, 0
.equ MIDX_FLAG_WHOLE, 1
.equ WHOLE_MAX,  128
.equ FRAME_STRUCT_UNITS, 16
.equ FRAME_STRUCT_UNIT_BYTES, 12
.equ FRAME_STRUCT_PIXELS, 192
.equ FRAME_STRUCT_RGB_BYTES, 576
.equ FRAME_LINK_MAX, 128
.equ FRAME_MAX_UNITS, 192           // max per-frame units (color pixel path)
.equ FRAME_PIXEL_UNITS, 192         // one RGB pixel per unit
.equ FRAME_PIXEL_UNIT_BYTES, 3
.equ FRAME_COLOR_PIXEL_BYTES, 576   // 16x12 RGB

// ---------------------------------------------------------------- 工具
// x0=ptr1, x1=ptr2, x2=len -> x0=1 相等 / 0 不等
.global mem_eq
mem_eq:
1:  cbz x2, 3f
    ldrb w3, [x0], #1
    ldrb w4, [x1], #1
    cmp w3, w4
    b.ne 2f
    sub x2, x2, #1
    b 1b
2:  mov x0, #0
    ret
3:  mov x0, #1
    ret

// ---------------------------------------------------------------- Ard 区
// x0=ptr, x1=len, w2=zone, w3=t -> x0=raw id(1-based) / 0
.global ard2_add_ram
ard2_add_ram:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov x19, x0                 // ptr
    mov x20, x1                 // len
    mov w21, w2                 // zone
    mov w22, w3                 // t

    ldr x9, =ard2_n
    ldr x23, [x9]               // n
    mov x24, #0                 // i
1:  cmp x24, x23
    b.hs 4f
    // zone == ?
    ldr x9, =ard2_zone
    ldrb w10, [x9, x24]
    cmp w10, w21
    b.ne 3f
    // len == ?
    ldr x9, =ard2_len
    ldr w10, [x9, x24, lsl #2]
    cmp w10, w20
    b.ne 3f
    // t == ?（同一份数据不同时刻是不同的原始数据）
    ldr x9, =ard2_t
    ldr w10, [x9, x24, lsl #2]
    cmp w10, w22
    b.ne 3f
    // bytes == ?
    ldr x9, =ard2_off
    ldr w10, [x9, x24, lsl #2]
    ldr x9, =ard2_pool
    add x0, x9, x10
    mov x1, x19
    mov x2, x20
    bl mem_eq
    cbz x0, 3f
    add x0, x24, #1
    b 9f
3:  add x24, x24, #1
    b 1b

4:  // 新记录
    cmp x23, #ARD2_MAX
    b.hs 8f
    ldr x9, =ard2_used
    ldr x10, [x9]
    add x11, x10, x20
    ldr x12, =ARD2_POOL
    cmp x11, x12
    b.hi 8f
    str x11, [x9]
    ldr x9, =ard2_off
    str w10, [x9, x23, lsl #2]
    ldr x9, =ard2_len
    str w20, [x9, x23, lsl #2]
    ldr x9, =ard2_zone
    strb w21, [x9, x23]
    ldr x9, =ard2_t
    str w22, [x9, x23, lsl #2]
    ldr x9, =ard2_pool
    add x12, x9, x10
    mov x13, x19
    mov x14, x20
5:  cbz x14, 6f
    ldrb w15, [x13], #1
    strb w15, [x12], #1
    sub x14, x14, #1
    b 5b
6:  // 存哈希（FNV-1a over 字节 + 区）
    ldr w8, =0x811C9DC5
    ldr w9, =16777619
    mov x13, x19
    mov x14, x20
61: cbz x14, 62f
    ldrb w15, [x13], #1
    eor w8, w8, w15
    mul w8, w8, w9
    sub x14, x14, #1
    b 61b
62: eor w8, w8, w21
    mul w8, w8, w9
    ldr x9, =ard2_h
    str w8, [x9, x23, lsl #2]
    ldr x9, =ard2_n
    add x23, x23, #1
    str x23, [x9]
    mov x0, x23
    b 9f
8:  mov x0, #0
9:  ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// x0=ptr, x1=len, w2=zone, w3=skip id -> x0=匹配到的 raw id / 0
.global ard2_find_ram
ard2_find_ram:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov w21, w2
    mov w22, w3
    // 先算目标哈希
    ldr w8, =0x811C9DC5
    ldr w9, =16777619
    mov x13, x19
    mov x14, x20
7:  cbz x14, 71f
    ldrb w15, [x13], #1
    eor w8, w8, w15
    mul w8, w8, w9
    sub x14, x14, #1
    b 7b
71: eor w8, w8, w21
    mul w8, w8, w9
    ldr x9, =ard2_n
    ldr x23, [x9]
    mov x24, #0
1:  cmp x24, x23
    b.hs 8f
    add w10, w24, #1
    cmp w10, w22
    b.eq 3f
    // 哈希不同直接跳过
    ldr x9, =ard2_h
    ldr w10, [x9, x24, lsl #2]
    cmp w10, w8
    b.ne 3f
    ldr x9, =ard2_zone
    ldrb w10, [x9, x24]
    cmp w10, w21
    b.ne 3f
    ldr x9, =ard2_len
    ldr w10, [x9, x24, lsl #2]
    cmp w10, w20
    b.ne 3f
    ldr x9, =ard2_off
    ldr w10, [x9, x24, lsl #2]
    ldr x9, =ard2_pool
    add x0, x9, x10
    mov x1, x19
    mov x2, x20
    bl mem_eq
    cbz x0, 3f
    add x0, x24, #1
    b 9f
3:  add x24, x24, #1
    b 1b
8:  mov x0, #0
9:  ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// ---------------------------------------------------------------- 索引
// w0=kind(0=A 1=N 2=X/U 3=R frame index 4=D angle index),
// w1=raw id, w2=t, w3=第二个 raw（X 的目标 / D 的 D-zone raw）-> x0=1/0
.global idx_add
idx_add:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    mov w21, w2
    mov w22, w3
    cbz w20, 8f
    cmp w19, #4
    b.eq 20f
    cmp w19, #3
    b.hi 8f
    mov w24, #1
    lsl w24, w24, w19
    mov w0, w20
    bl ard_get_flags
    cbz x1, 8f
    mov w22, w0                // old flags; raw2 not needed for A/N/U/R
    cmp w19, #3
    b.ne 2f
    tst w22, #8
    b.ne 8f                    // R records are indexable once
2:  orr w22, w22, w24
    mov w0, w20
    mov w1, w22
    bl ard_set_flags
    cbz x0, 8f
    mov x0, #1
    b 9f
20: // D index: keep a real idx entry for angle_get
    ldr x9, =idx_n
    ldr x10, [x9]
    cmp x10, #IDX_MAX
    b.hs 8f
    ldr x9, =idx_kind
    strb w19, [x9, x10]
    ldr x9, =idx_raw
    str w20, [x9, x10, lsl #2]
    ldr x9, =idx_raw2
    str w22, [x9, x10, lsl #2]
    ldr x9, =idx_t
    str w21, [x9, x10, lsl #2]
    ldr x9, =idx_gap
    mov w11, #0
    strb w11, [x9, x10]
    add x10, x10, #1
    ldr x9, =idx_n
    str x10, [x9]
    mov x0, #1
    b 9f
8:  mov x0, #0
9:  ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=raw id, w1=kind -> x0=1 有 / 0 没有
.global idx_has
idx_has:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    cbz w19, 8f
    cmp w20, #3
    b.hi 8f
    mov w22, #1
    lsl w22, w22, w20
    mov w0, w19
    bl ard_get_flags
    cbz x1, 8f
    tst w0, w22
    cset w0, ne
    b 9f
8:  mov x0, #0
9:  ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=raw id -> x0=1 它被缺口认识索引着 / 0
.global idx_gap_of
idx_gap_of:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    cbz w19, 8f
    mov w0, w19
    bl ard_get_flags
    cbz x1, 8f
    tst w0, #0x10
    cset w0, ne
    b 9f
8:  mov x0, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// ---------------------------------------------------------------- 标签
// 一条索引是它所有从的属：标签 = 所有目标原始数据的 FNV-1a
// w0=索引序号 -> x0=32 位标签
.global idx_label
idx_label:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov x19, x0
    ldr w8, =0x811C9DC5          // FNV offset
    ldr w9, =16777619            // FNV prime
    ldr x10, =idx_raw
    ldr w20, [x10, x19, lsl #2] // target 1
    cbz w20, 6f
    mov x21, #0                  // 目标序号 0
1:  // 取 target 的 off/len
    add x22, x20, #0
    sub x22, x22, #1             // 0-based
    ldr x10, =ard2_off
    ldr w23, [x10, x22, lsl #2]
    ldr x10, =ard2_len
    ldr w24, [x10, x22, lsl #2]
    ldr x10, =ard2_pool
    add x23, x10, x23            // ptr
2:  cbz x24, 4f
    ldrb w11, [x23], #1
    eor w8, w8, w11
    mul w8, w8, w9
    sub x24, x24, #1
    b 2b
4:  cbnz x21, 6f                 // 第二个目标处理完
    // 第二个目标（跨区映射用）
    ldr x10, =idx_kind
    ldrb w11, [x10, x19]
    cmp w11, #2
    b.ne 6f
    ldr x10, =idx_raw2
    ldr w20, [x10, x19, lsl #2]
    cbz w20, 6f
    mov x21, #1
    b 1b
6:  ldr x10, =idx_lab
    str w8, [x10, x19, lsl #2]
    mov x0, x8
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// ---------------------------------------------------------------- A 表（缺口认识）
// w0=raw id, w1=zone -> x0=索引 or -1
.global gap_open
gap_open:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    cbz w19, 8f
    // Preserve the legacy gap-table limit: gap records are counted, even
    // though their state now lives in the raw header flags.
    ldr x9, =an_n
    ldr x10, [x9]
    ldr x11, =an_limit
    ldr w11, [x11]
    cmp x10, x11
    b.hs 8f
    mov w0, w19
    bl ard_get_flags
    cbz x1, 8f
    mov w20, w0
    orr w20, w20, #0x10
    mov w0, w19
    mov w1, w20
    bl ard_set_flags
    cbz x0, 8f
    ldr x9, =an_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
    ldr x9, =gap_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
    mov x0, #1
    b 9f
8:  mov x0, #-1
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=raw id -> x0=1 关闭了一条缺口 / 0
.global gap_close
gap_close:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    cbz w19, 8f
    mov w0, w19
    bl ard_get_flags
    cbz x1, 8f
    mov w20, w0
    tst w20, #0x10
    b.eq 8f
    and w20, w20, #~0x10
    mov w0, w19
    mov w1, w20
    bl ard_set_flags
    cbz x0, 8f
    ldr x9, =gap_closed
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
    mov x0, #1
    b 9f
8:  mov x0, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// ---------------------------------------------------------------- 判定
// x0=ptr, x1=len, w2=zone, w3=t -> x0=0 匹配 / 1 缺口
.global ard_judge_id
ard_judge_id:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov w21, w2
    mov w22, w3
    mov w23, w4                 // known own raw id
    cbz w23, 8f
    b aj_have_id

.global ard_judge
ard_judge:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    // x23/x24 are callee-saved and ns.S keeps the next cell / open mask in
    // w23/w24 across ns_observe. Do not leave the raw id in them.
    stp x23, x24, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov w21, w2
    mov w22, w3

    // 入区
    bl ard2_add
    mov w23, w0                 // rid
    cbz w23, 8f
aj_have_id:

    // 找同区同字节的其它记录
    mov x0, x19
    mov x1, x20
    mov w2, w21
    mov w3, w23
    bl ard2_find
    mov w24, w0
    cbz w24, miss

    // 命中：分类。先看 A（含裸 Ard），再看 N
    mov w0, w24
    mov w1, #0                  // A
    bl idx_has
    cbnz x0, hit_a
    mov w0, w24
    mov w1, #1                  // N
    bl idx_has
    cbnz x0, hit_n

hit_a:
    mov w0, #0                  // A
    mov w1, w24
    mov w2, w22
    mov w3, #0
    bl idx_add
    ldr x9, =a_idx_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
    // 如果它是缺口索引的原始数据 → 关闭缺口，gap resolution +1
    mov w0, w24
    bl idx_gap_of
    cbz x0, ok
    mov w0, w24
    bl gap_close
    cbz x0, ok
    ldr x9, =rew_total
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
    b ok

hit_n:
    mov w0, #1
    mov w1, w24
    mov w2, w22
    mov w3, #0
    bl idx_add
    ldr x9, =n_idx_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
    b ok

miss:
    // 比对失败：记一条 U 索引（比较，不是否定）
    mov w0, #2
    mov w1, w23
    mov w2, w22
    mov w3, #0
    bl idx_add
    ldr x9, =u_idx_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
    // 缺口：A 区里一条肯定认识
    mov w0, w23
    mov w1, w21
    bl gap_open
    // 缺口认识对它索引的那份原始数据加一条 A 索引，并标记来源
    mov w0, #0
    mov w1, w23
    mov w2, w22
    mov w3, #0
    bl idx_add
    ldr x9, =idx_n
    ldr x10, [x9]
    sub x10, x10, #1
    ldr x9, =idx_gap
    mov w11, #1
    strb w11, [x9, x10]
    // 缺口是肯定记录，不是错误：不计 −1
    mov x0, #1
    mov x1, #0
    b 9f

ok: mov x0, #0
    mov w1, w24
    b 9f
8:  mov x0, #1
    mov x1, #0
9:  ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// ---------------------------------------------------------------- R 记录进 Ard
// w0=kind, w1=ref (32-bit raw id), w2=value, w3=t -> x0=1/0
// payload (12 bytes): byte0=kind, byte1=value, byte2..3=0,
//          bytes4..7=t (32-bit), bytes8..11=ref (32-bit).
.global r_rec
r_rec:
    stp x29, x30, [sp, #-16]!
    sub sp, sp, #16
    str xzr, [sp]              // deterministic 12-byte record
    str xzr, [sp, #8]
    strb w0, [sp]
    strb w2, [sp, #1]          // value
    str w3, [sp, #4]           // t
    str w1, [sp, #8]           // ref
    mov x0, sp
    mov x1, #12
    mov w2, #ZONE_R
    mov w3, w3
    bl ard2_add
    cbz x0, 9f
    ldr x9, =r_rec_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
9:  add sp, sp, #16
    ldp x29, x30, [sp], #16
    ret

// ---------------------------------------------------------------- 整帧 R 记录
// w0=frame raw id (32-bit), w1=matched, w2=total, w3=t -> x0=1/0
// payload (12 bytes): byte0=kind, byte1=matched, byte2=total, byte3=0,
//          bytes4..7=t, bytes8..11=frame raw.
.global r_color_frame_rec
r_color_frame_rec:
    stp x29, x30, [sp, #-16]!
    sub sp, sp, #16
    str xzr, [sp]
    str xzr, [sp, #8]
    mov w9, w3
    mov w10, #R_KIND_COLOR_FRAME
    strb w10, [sp]
    strb w1, [sp, #1]
    strb w2, [sp, #2]
    strb wzr, [sp, #3]
    str w9, [sp, #4]
    str w0, [sp, #8]
    mov x0, sp
    mov x1, #12
    mov w2, #ZONE_R
    mov w3, w9
    bl ard2_add
    cbz x0, 9f
    ldr x9, =r_rec_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
9:  add sp, sp, #16
    ldp x29, x30, [sp], #16
    ret

// Structure-frame R record (direction-field units, kind=11).
// w0=frame raw id, w1=matched, w2=total(16), w3=t -> x0=1/0.
.global r_struct_frame_rec
r_struct_frame_rec:
    stp x29, x30, [sp, #-16]!
    sub sp, sp, #16
    str xzr, [sp]
    str xzr, [sp, #8]
    mov w9, w3
    mov w10, #R_KIND_STRUCT_FRAME
    strb w10, [sp]
    strb w1, [sp, #1]
    strb w2, [sp, #2]
    strb wzr, [sp, #3]
    str w9, [sp, #4]
    str w0, [sp, #8]
    mov x0, sp
    mov x1, #12
    mov w2, #ZONE_R
    mov w3, w9
    bl ard2_add
    cbz x0, 9f
    ldr x9, =r_rec_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
9:  add sp, sp, #16
    ldp x29, x30, [sp], #16
    ret

// ---------------------------------------------------------------- 跨区映射
// w0=raw f, w1=raw s, w2=t -> x0=1/0
.global xlink
xlink:
    cbz w0, 8f
    cbz w1, 8f
    mov w3, w1
    mov w1, w0
    mov w0, #2
    b idx_add
8:  mov x0, #0
    ret

// ---------------------------------------------------------------- 数据
.section .bss
.align 3
.global ard2_n
ard2_n:      .skip 8
.global ard2_used
ard2_used:   .skip 8
.global ard2_off
ard2_off:    .skip ARD2_MAX*4
.global ard2_len
ard2_len:    .skip ARD2_MAX*4
.global ard2_zone
ard2_zone:   .skip ARD2_MAX
.global ard2_flags
ard2_flags:  .skip ARD2_MAX
.global ard2_t
ard2_t:      .skip ARD2_MAX*4
ard2_h:      .skip ARD2_MAX*4
.global idx_n
idx_n:       .skip 8
.global idx_kind
idx_kind:    .skip IDX_MAX
.global idx_raw
idx_raw:     .skip IDX_MAX*4
.global idx_raw2
idx_raw2:    .skip IDX_MAX*4
.global idx_t
idx_t:       .skip IDX_MAX*4
.global idx_lab
idx_lab:     .skip IDX_MAX*4
idx_gap:     .skip IDX_MAX
.global a_idx_n
a_idx_n:     .skip 8
.global n_idx_n
n_idx_n:     .skip 8
.global u_idx_n
u_idx_n:     .skip 8
.global gap_n
gap_n:       .skip 8
.global gap_closed
gap_closed:  .skip 8
.global rew_total
rew_total:   .skip 8
.global r_rec_n
r_rec_n:     .skip 8
.global frame_unit_ids
frame_unit_ids: .skip FRAME_MAX_UNITS*4
// Per-unit target raw id for the last frame: the matched raw (A/N hit) or the
// freshly added unit raw for a gap.  angle_attach uses this to mirror Python's
// _attach_angle (matched angles land on the matched unit).
.global frame_unit_targets
frame_unit_targets: .skip FRAME_MAX_UNITS*4
.global frame_last_units
frame_last_units: .skip 8
.align 3
.global frame_n
frame_n:     .skip 8
.global frame_unit_n
frame_unit_n: .skip 8
.global frame_match_n
frame_match_n: .skip 8
.global frame_gap_n
frame_gap_n: .skip 8
.global frame_r_n
frame_r_n:   .skip 8
.global frame_ridx_n
frame_ridx_n: .skip 8
.align 3
.global struct_luma
struct_luma: .skip FRAME_STRUCT_PIXELS
.align 3
.global struct_buf
struct_buf: .skip FRAME_STRUCT_PIXELS
.global struct_unit_ids
struct_unit_ids: .skip FRAME_STRUCT_UNITS*4
.global struct_unit_targets
struct_unit_targets: .skip FRAME_STRUCT_UNITS*4
.global struct_frame_n
struct_frame_n: .skip 8
.global struct_unit_n
struct_unit_n: .skip 8
.global struct_match_n
struct_match_n: .skip 8
.global struct_gap_n
struct_gap_n: .skip 8
.global struct_r_n
struct_r_n: .skip 8
.global struct_ridx_n
struct_ridx_n: .skip 8
.global struct_whole_n
struct_whole_n: .skip 8
.global struct_link_n
struct_link_n: .skip 8
.global d_raw_n
d_raw_n:     .skip 8
.global d_idx_n
d_idx_n:     .skip 8
.global whole_n
whole_n:     .skip 8
.global whole_frame
whole_frame: .skip WHOLE_MAX*4
.global whole_match
whole_match: .skip WHOLE_MAX
.global whole_total
whole_total: .skip WHOLE_MAX
.global whole_t
whole_t:     .skip WHOLE_MAX*4
.global whole_targets
whole_targets: .skip WHOLE_MAX*FRAME_MAX_UNITS*4
// Every frame keeps its unit raw ids, including fully matched frames.
// These are the F-zone unit -> frame source links (Python: sources=(px,)).
.global frame_link_n
frame_link_n:     .skip 8
.global frame_link_frame
frame_link_frame: .skip FRAME_LINK_MAX*4
.global frame_link_t
frame_link_t:     .skip FRAME_LINK_MAX*4
.global frame_link_unit_n
frame_link_unit_n: .skip FRAME_LINK_MAX
.global frame_link_units
frame_link_units: .skip FRAME_LINK_MAX*FRAME_MAX_UNITS*4
.align 3
m_n:         .skip 8
m_raw:       .skip 64
m_m:         .skip 16
m_t:         .skip 64
m_val:       .skip 64
m_need:      .skip 16
.global ard2_pool
ard2_pool:   .skip ARD2_POOL

.section .text
.global whole_add
whole_add:
    stp x29, x30, [sp, #-16]!
    // The whole record itself has no reader in the current V4 path; the
    // multi-target owner index is the durable representation.  Keep the
    // unbounded whole counter and append the MIDX A entry; do not cap at
    // WHOLE_MAX and do not keep a RAM-only whole target copy.
    ldr x9, =whole_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
    mov x9, x4
    mov w10, w2
    mov w11, w3
    mov w12, w0
    mov w0, #MIDX_KIND_A
    mov w1, w12
    mov x2, x9
    mov w3, w10
    mov w4, w11
    mov w5, #MIDX_FLAG_WHOLE
    bl midx_add
    mov x0, #1
    ldp x29, x30, [sp], #16
    ret

.global frame_link_add
frame_link_add:
    stp x29, x30, [sp, #-16]!
    // Frame->unit source links are only counted in the current V4 path; the
    // unit raw ids themselves are already in frame_unit_ids / frame targets.
    // Keep an unbounded counter rather than a 128-entry RAM table.
    ldr x9, =frame_link_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
    mov x0, #1
    ldp x29, x30, [sp], #16
    ret

// judge_frame_color: x0=16x12 RGB pixels (576 bytes), w1=zone, w2=t
//   returns w0=matched units (0..192), x1=frame raw id (0 on failure)
// Direct pixel units: each of the 16x12 pixels is a 3-byte RGB unit.
// Adds the whole frame to Ard, judges each pixel unit, writes the color
// frame R record (kind=9), R index, whole A for partial frames, and source
// links.  This replaces the earlier 36-byte color direction units.
.global judge_frame_color
judge_frame_color:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    stp x27, x28, [sp, #-16]!
    mov x19, x0
    mov w20, w1
    mov w21, w2
    // A 192-pixel frame can open 192 unit gaps.
    ldr x9, =an_limit
    ldr w10, =0x7fffffff
    str w10, [x9]
    ldr x9, =frame_last_units
    mov w10, #FRAME_PIXEL_UNITS
    str x10, [x9]

    // Whole pixel frame is stored in Ard (zone F) but is not judged itself.
    mov x0, x19
    mov x1, #FRAME_COLOR_PIXEL_BYTES
    mov w2, w20
    mov w3, w21
    bl ard2_add
    cbz x0, jc_fail
    mov x24, x0

    mov x22, #0                 // pixel k
    mov x23, #0                 // matched
    mov x27, #0                 // gaps
    mov x28, #0                 // unit add failure flag
jc_loop:
    cmp x22, #FRAME_PIXEL_UNITS
    b.hs jc_units_done
    lsl x10, x22, #1
    add x10, x10, x22           // 3 * k
    add x25, x19, x10           // RGB unit pointer
    mov x0, x25
    mov x1, #FRAME_PIXEL_UNIT_BYTES
    mov w2, w20
    mov w3, w21
    bl ard2_add
    cbz w0, jc_unit_add_fail
    mov x26, x0
    ldr x9, =frame_unit_ids
    str w26, [x9, x22, lsl #2]
    mov x0, x25
    mov x1, #FRAME_PIXEL_UNIT_BYTES
    mov w2, w20
    mov w3, w21
    mov w4, w26
    bl ard_judge_id
    cbz w0, jc_unit_hit
    // Gap: the pixel's own raw is the angle target.
    ldr x9, =frame_unit_targets
    str w26, [x9, x22, lsl #2]
    add x27, x27, #1
    b jc_unit_next
jc_unit_hit:
    mov w0, w1
    cbz w0, jc_hit_self
    b jc_hit_store
jc_hit_self:
    mov w0, w26
jc_hit_store:
    ldr x9, =frame_unit_targets
    str w0, [x9, x22, lsl #2]
    add x23, x23, #1
    b jc_unit_next
jc_unit_add_fail:
    mov x28, #1
    ldr x9, =frame_unit_ids
    str wzr, [x9, x22, lsl #2]
    ldr x9, =frame_unit_targets
    str wzr, [x9, x22, lsl #2]
    add x27, x27, #1
jc_unit_next:
    add x22, x22, #1
    b jc_loop

jc_units_done:
    mov w0, w24
    mov w1, w21
    ldr x2, =frame_unit_ids
    mov w3, #FRAME_PIXEL_UNITS
    bl frame_link_add
    // Color frame R record: kind=9, raw, matched, total=192.
    mov w0, w24
    mov w1, w23
    mov w2, #FRAME_PIXEL_UNITS
    mov w3, w21
    bl r_color_frame_rec
    cbz x0, jc_no_framerec
    ldr x9, =frame_r_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
jc_no_framerec:
    // R index on the pixel raw.
    mov w0, #IDX_KIND_R
    mov w1, w24
    mov w2, w21
    mov w3, #0
    bl idx_add
    cbz x0, jc_no_ridx
    ldr x9, =frame_ridx_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
jc_no_ridx:
    cmp x23, #0
    b.eq jc_no_whole
    cmp x23, #FRAME_PIXEL_UNITS
    b.hs jc_no_whole
    cbnz x28, jc_no_whole
    mov w0, w24
    mov w1, w23
    mov w2, #FRAME_PIXEL_UNITS
    mov w3, w21
    ldr x4, =frame_unit_ids
    bl whole_add
jc_no_whole:
    ldr x9, =frame_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
    ldr x9, =frame_unit_n
    ldr x10, [x9]
    add x10, x10, #FRAME_PIXEL_UNITS
    str x10, [x9]
    ldr x9, =frame_match_n
    ldr x10, [x9]
    add x10, x10, x23
    str x10, [x9]
    ldr x9, =frame_gap_n
    ldr x10, [x9]
    add x10, x10, x27
    str x10, [x9]
    mov w0, w23
    mov x1, x24
    b jc_out
jc_fail:
    mov w0, #0
    mov x1, #0
jc_out:
    ldp x27, x28, [sp], #16
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// ---------------------------------------------------------------- 角度（D 区）
// angle_attach: w0=32-bit angle bits (stored little-endian as in Python's
// struct.pack("<f", ...)), w1=t -> x0=1/0, x1=D raw id.
// Adds one D-zone raw (ZONE_D) and one D index (kind 4) for every unit of the
// last judged frame.  The D index target is frame_unit_targets[k] (the matched
// raw, or the unit's own raw for a gap); idx_raw2 points at the D raw.
// judge_frame_angle_color: x0=16x12 RGB frame, w1=zone, w2=t, w3=angle bits.
// Same result as judge_frame_color, then attaches the angle to the last frame.

// ---------------------------------------------------------------- structure layer
// encode_units: x0=16x12 RGB (576 bytes), x1=output 192 bytes
//   (16 units x 12 bytes).  Luma is the integer mean (R+G+B)/3, so a
//   grayscale RGB frame reproduces Python's encode_frame input exactly.
//   The direction code is the original V4 field encoder:
//   x/y center differences; 0=flat (|gx|+|gy|<=4), 1/3=x negative/positive,
//   2/4=y positive/negative.
.global encode_units
encode_units:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    // luma pass
    ldr x9, =struct_luma
    mov x10, #0
    mov x11, #FRAME_STRUCT_PIXELS
1:  ldrb w5, [x19]
    ldrb w6, [x19, #1]
    ldrb w7, [x19, #2]
    add w8, w5, w6
    add w8, w8, w7
    mov w12, #3
    udiv w8, w8, w12
    strb w8, [x9, x10]
    add x19, x19, #3
    add x10, x10, #1
    cmp x10, x11
    b.lo 1b
    ldr x19, =struct_luma
    mov x21, #0                 // cell 0..15
eu_cell:
    cmp x21, #FRAME_STRUCT_UNITS
    b.hs eu_done
    mov x9, #4
    udiv x10, x21, x9           // cy
    msub x11, x10, x9, x21      // cx
    mov x22, #0                 // sy
eu_sy:
    cmp x22, #3
    b.hs eu_next
    mov x23, #0                 // sx
eu_sx:
    cmp x23, #4
    b.hs eu_sy_next
    lsl x14, x11, #2
    add x14, x14, x23           // x
    mov x15, #3
    mul x15, x10, x15
    add x15, x15, x22           // y
    cbz x14, eu_zero
    cmp x14, #15
    b.eq eu_zero
    cbz x15, eu_zero
    cmp x15, #11
    b.eq eu_zero
    lsl x16, x15, #4
    add x16, x16, x14           // y*16+x
    add x17, x16, #1
    ldrb w0, [x19, x17]
    sub x17, x16, #1
    ldrb w1, [x19, x17]
    sub w2, w0, w1              // gx
    add x17, x16, #16
    ldrb w0, [x19, x17]
    sub x17, x16, #16
    ldrb w1, [x19, x17]
    sub w3, w0, w1              // gy
    mov w4, w2
    cmp w4, #0
    b.ge eu_ax1
    neg w4, w4
eu_ax1:
    mov w5, w3
    cmp w5, #0
    b.ge eu_ax2
    neg w5, w5
eu_ax2:
    add w6, w4, w5
    cmp w6, #4
    b.le eu_zero
    sub w6, w5, w4
    cmp w6, #0
    b.gt eu_gy
    cmp w2, #0
    b.lt eu_b0
    mov w6, #3
    b eu_store
eu_gy:
    cmp w3, #0
    b.le eu_b3
    mov w6, #2
    b eu_store
eu_b0:
    mov w6, #1
    b eu_store
eu_b3:
    mov w6, #4
    b eu_store
eu_zero:
    mov w6, #0
eu_store:
    mov x17, #FRAME_STRUCT_UNIT_BYTES
    mul x17, x21, x17
    lsl x7, x22, #2
    add x17, x17, x7
    add x17, x17, x23
    strb w6, [x20, x17]
    add x23, x23, #1
    b eu_sx
eu_sy_next:
    add x22, x22, #1
    b eu_sy
eu_next:
    add x21, x21, #1
    b eu_cell
eu_done:
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// judge_frame_struct: x0=16x12 RGB (576), w1=zone, w2=t
//   returns w0=matched units (0..16), x1=whole-frame raw id.
// Restores the V4 direction-field F structure layer: 16 12-byte unit
// judgments, whole-frame raw, R kind=11, R index, source links and whole A
// for partial frames.  It is separate from the direct-RGB color pixel layer.
.global judge_frame_struct
judge_frame_struct:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    stp x27, x28, [sp, #-16]!
    mov x19, x0
    mov w20, w1
    mov w21, w2
    ldr x9, =an_limit
    ldr w10, =0x7fffffff
    str w10, [x9]

    mov x0, x19
    mov x1, #FRAME_STRUCT_RGB_BYTES
    mov w2, w20
    mov w3, w21
    bl ard2_add
    cbz x0, js_fail
    mov x24, x0                 // whole-frame raw id

    mov x0, x19
    ldr x1, =struct_buf
    bl encode_units

    mov x22, #0                 // unit k
    mov x23, #0                 // matched
    mov x27, #0                 // gaps
    mov x28, #0                 // add failure
js_loop:
    cmp x22, #FRAME_STRUCT_UNITS
    b.hs js_units_done
    mov x9, #FRAME_STRUCT_UNIT_BYTES
    mul x25, x22, x9
    ldr x10, =struct_buf
    add x25, x10, x25
    mov x0, x25
    mov x1, #FRAME_STRUCT_UNIT_BYTES
    mov w2, w20
    mov w3, w21
    bl ard2_add
    cbz w0, js_add_fail
    mov x26, x0
    ldr x9, =struct_unit_ids
    str w26, [x9, x22, lsl #2]
    mov x0, x25
    mov x1, #FRAME_STRUCT_UNIT_BYTES
    mov w2, w20
    mov w3, w21
    mov w4, w26
    bl ard_judge_id
    cbz w0, js_hit
    // gap
    ldr x9, =struct_unit_targets
    str w26, [x9, x22, lsl #2]
    add x27, x27, #1
    b js_next
js_hit:
    mov w0, w1
    cbz w0, js_hit_self
    b js_hit_store
js_hit_self:
    mov w0, w26
js_hit_store:
    ldr x9, =struct_unit_targets
    str w0, [x9, x22, lsl #2]
    add x23, x23, #1
    b js_next
js_add_fail:
    mov x28, #1
    ldr x9, =struct_unit_ids
    str wzr, [x9, x22, lsl #2]
    ldr x9, =struct_unit_targets
    str wzr, [x9, x22, lsl #2]
    add x27, x27, #1
js_next:
    add x22, x22, #1
    b js_loop

js_units_done:
    mov w0, w24
    mov w1, w21
    ldr x2, =struct_unit_ids
    mov w3, #FRAME_STRUCT_UNITS
    bl frame_link_add
    cbz x0, js_no_link
    ldr x9, =struct_link_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
js_no_link:
    mov w0, w24
    mov w1, w23
    mov w2, #FRAME_STRUCT_UNITS
    mov w3, w21
    bl r_struct_frame_rec
    cbz x0, js_no_rec
    ldr x9, =struct_r_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
js_no_rec:
    mov w0, #IDX_KIND_R
    mov w1, w24
    mov w2, w21
    mov w3, #0
    bl idx_add
    cbz x0, js_no_ridx
    ldr x9, =struct_ridx_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
js_no_ridx:
    cmp x23, #0
    b.eq js_no_whole
    cmp x23, #FRAME_STRUCT_UNITS
    b.hs js_no_whole
    cbnz x28, js_no_whole
    mov w0, w24
    mov w1, w23
    mov w2, #FRAME_STRUCT_UNITS
    mov w3, w21
    ldr x4, =struct_unit_ids
    bl whole_add
    cbz x0, js_no_whole
    ldr x9, =struct_whole_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
js_no_whole:
    ldr x9, =struct_frame_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
    ldr x9, =struct_unit_n
    ldr x10, [x9]
    add x10, x10, #FRAME_STRUCT_UNITS
    str x10, [x9]
    ldr x9, =struct_match_n
    ldr x10, [x9]
    add x10, x10, x23
    str x10, [x9]
    ldr x9, =struct_gap_n
    ldr x10, [x9]
    add x10, x10, x27
    str x10, [x9]
    mov w0, w23
    mov x1, x24
    b js_out
js_fail:
    mov w0, #0
    mov x1, #0
js_out:
    ldp x27, x28, [sp], #16
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

.global judge_frame_angle_color
judge_frame_angle_color:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov w20, w1
    mov w21, w2
    mov w22, w3
    bl judge_frame_color
    mov x23, x0
    mov x24, x1
    cbz x1, 1f
    mov w0, w22
    mov w1, w21
    bl angle_attach
1:  mov w0, w23
    mov x1, x24
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

.global angle_attach
angle_attach:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    sub sp, sp, #16
    str w19, [sp]
    bl ard_get_count
    mov w24, w0
    mov x0, sp
    mov x1, #ANGLE_BYTES
    mov w2, #ZONE_D
    mov w3, w20
    bl ard2_add
    add sp, sp, #16
    mov x21, x0
    cbz x21, 8f
    // Count only newly-created D raws (ard2_add can return an existing raw).
    bl ard_get_count
    cmp w0, w24
    b.eq 1f
    ldr x9, =d_raw_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
1:  ldr x22, =frame_unit_targets
    ldr x9, =frame_last_units
    ldr w24, [x9]
    mov x23, #0
2:  cmp w23, w24
    b.hs 9f
    ldr w1, [x22, x23, lsl #2]
    cbz w1, 3f
    mov w0, #IDX_KIND_D
    mov w2, w20
    mov w3, w21
    bl idx_add
    cbz x0, 3f
    ldr x9, =d_idx_n
    ldr x10, [x9]
    add x10, x10, #1
    str x10, [x9]
3:  add x23, x23, #1
    b 2b
9:  mov x0, #1
    mov x1, x21
    b 10f
8:  mov x0, #0
    mov x1, #0
10: ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// angle_get: w0=unit raw id, w1=slot (0-based) -> x0=angle bits, x1=number
// of D indexes targeting that raw.  Slot order is index order.
.global angle_get
angle_get:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    mov w21, #0
    mov x22, #0
    ldr x9, =idx_n
    ldr x23, [x9]
    mov x24, #0
1:  cmp x24, x23
    b.hs 8f
    ldr x9, =idx_kind
    ldrb w10, [x9, x24]
    cmp w10, #IDX_KIND_D
    b.ne 3f
    ldr x9, =idx_raw
    ldr w10, [x9, x24, lsl #2]
    cmp w10, w19
    b.ne 3f
    cmp w21, w20
    b.ne 2f
    ldr x9, =idx_raw2
    ldr w11, [x9, x24, lsl #2]
    cbz w11, 2f
    mov w0, w11
    ldr x1, =ard_payload_a
    bl ard_copy_payload
    cbz x0, 2f
    ldr x9, =ard_payload_a
    ldr w22, [x9]
2:  add w21, w21, #1
3:  add x24, x24, #1
    b 1b
8:  mov x0, x22
    mov w1, w21
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

.global m_link
m_link:
    stp x29, x30, [sp, #-16]!
    ldr x9, =m_n
    ldr x10, [x9]
    cmp x10, #16
    b.hs 8f
    ldr x9, =m_raw
    str w0, [x9, x10, lsl #2]
    ldr x9, =m_m
    strb w1, [x9, x10]
    ldr x9, =m_t
    str w2, [x9, x10, lsl #2]
    ldr x9, =m_val
    str wzr, [x9, x10, lsl #2]
    add x10, x10, #1
    ldr x9, =m_n
    str x10, [x9]
    mov x0, #1
    b 9f
8:  mov x0, #0
9:  ldp x29, x30, [sp], #16
    ret

// w0=t_a, w1=t_b, w2=zone -> x0=相同单元数, x1=a 的数量, x2=b 的数量
.global units_stats
units_stats:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    mov w21, w2
    ldr x9, =ard2_n
    ldr x22, [x9]
    mov x23, #0                 // na
    mov x24, #0                 // nb
    mov x25, #0                 // eq
    mov x26, #0                 // used
    // na
    mov x10, #0
ust1:
    cmp x10, x22
    b.hs ust2
    ldr x9, =ard2_zone
    ldrb w11, [x9, x10]
    cmp w11, w21
    b.ne ust1n
    ldr x9, =ard2_t
    ldr w11, [x9, x10, lsl #2]
    cmp w11, w19
    b.ne ust1n
    add x23, x23, #1
ust1n:
    add x10, x10, #1
    b ust1
    // nb
ust2:
    mov x10, #0
ust2l:
    cmp x10, x22
    b.hs ust3
    ldr x9, =ard2_zone
    ldrb w11, [x9, x10]
    cmp w11, w21
    b.ne ust2n
    ldr x9, =ard2_t
    ldr w11, [x9, x10, lsl #2]
    cmp w11, w20
    b.ne ust2n
    add x24, x24, #1
ust2n:
    add x10, x10, #1
    b ust2l
    // eq
ust3:
    mov x10, #0
ust3l:
    cmp x10, x22
    b.hs ust9
    ldr x9, =ard2_zone
    ldrb w11, [x9, x10]
    cmp w11, w21
    b.ne ust3n
    ldr x9, =ard2_t
    ldr w11, [x9, x10, lsl #2]
    cmp w11, w19
    b.ne ust3n
    mov x11, #0
ust3j:
    cmp x11, x22
    b.hs ust3n
    ldr x9, =ard2_zone
    ldrb w12, [x9, x11]
    cmp w12, w21
    b.ne ust3jn
    ldr x9, =ard2_t
    ldr w12, [x9, x11, lsl #2]
    cmp w12, w20
    b.ne ust3jn
    mov x9, #1
    lsl x9, x9, x11
    tst x26, x9
    b.ne ust3jn
    ldr x9, =ard2_off
    ldr w0, [x9, x10, lsl #2]
    ldr w1, [x9, x11, lsl #2]
    ldr x9, =ard2_len
    ldr w2, [x9, x10, lsl #2]
    ldr w3, [x9, x11, lsl #2]
    cmp w2, w3
    b.ne ust3jn
    ldr x9, =ard2_pool
    add x0, x9, x0
    add x1, x9, x1
    mov x2, x2
    bl mem_eq
    cbz x0, ust3jn
    mov x9, #1
    lsl x9, x9, x11
    orr x26, x26, x9
    add x25, x25, #1
    b ust3n
ust3jn:
    add x11, x11, #1
    b ust3j
ust3n:
    add x10, x10, #1
    b ust3l
ust9:
    mov x0, x25
    mov x1, x23
    mov x2, x24
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// V3.8 的方法前提：先看这个缺口有没有该方法需要的记录，再比相似度。
// w0=t, w1=区, w2=在场记录位 -> x0=可用方法数, x1=最高相似的 M raw, x2=相似度×100
.global propose_methods
propose_methods:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    mov w27, w2                 // 在场位
    ldr x9, =m_n
    ldr x21, [x9]
    mov w25, #0                 // 可用数
    mov w23, #0                 // 最高相似
    mov w24, #0                 // 对应的 M raw
    mov x22, #0
pm1:
    cmp x22, x21
    b.hs pm9
    ldr x9, =m_raw
    ldr w10, [x9, x22, lsl #2]
    cbz w10, pm8
    // 前提：需要的位置都在
    ldr x9, =m_need
    ldrb w12, [x9, x22]
    cbz w12, pm0
    and w13, w27, w12
    cmp w13, w12
    b.ne pm8
pm0:
    add w25, w25, #1
    mov w0, w10
    bl ard_get_t
    cbz x1, pm8
    mov w11, w0
    mov w0, w19
    mov w1, w11
    mov w2, w20
    bl units_stats
    mov x5, x0
    add x6, x1, x2
    sub x6, x6, x5
    cbz x6, pm8
    mov x7, #100
    mul x7, x7, x5
    udiv x7, x7, x6
    cmp w7, w23
    b.ls pm8
    mov w23, w7
    ldr x9, =m_m
    ldrb w24, [x9, x22]
pm8:
    add x22, x22, #1
    b pm1
pm9:
    mov w0, w25
    mov w1, w24
    mov w2, w23
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=方法号, w1=需要位
.global method_set_needs
method_set_needs:
    cmp w0, #16
    b.hs 9f
    ldr x9, =m_need
    strb w1, [x9, w0, uxtw]
9:  ret

// 演示：三条方法，需要位分别 0x1 / 0x2 / 0x0；在场 0x1 → 可用两条
.global method_demo
method_demo:
    stp x29, x30, [sp, #-16]!
    ldr x9, =m_n
    mov w10, #3
    str w10, [x9]
    ldr x9, =m_raw
    mov w10, #1
    str w10, [x9]
    str w10, [x9, #4]
    str w10, [x9, #8]
    ldr x9, =m_m
    strb wzr, [x9]
    mov w10, #1
    strb w10, [x9, #1]
    mov w10, #2
    strb w10, [x9, #2]
    ldr x9, =m_t
    str wzr, [x9]
    str wzr, [x9, #4]
    str wzr, [x9, #8]
    mov w0, #0
    mov w1, #1
    bl method_set_needs
    mov w0, #1
    mov w1, #2
    bl method_set_needs
    mov w0, #2
    mov w1, #0
    bl method_set_needs
    mov w0, #0
    mov w1, #1
    mov w2, #1
    bl propose_methods
    mov w19, w0
    ldr x0, =msg_meth
    bl puts
    mov w0, w19
    bl putu
    ldr x0, =msg_slash
    bl puts
    mov w0, #3
    bl putu
    ldr x0, =newline_m
    bl puts
    ldp x29, x30, [sp], #16
    ret

.section .rodata
msg_meth:  .asciz "V2 METHODS avail="
msg_slash: .asciz "/"
newline_m: .asciz "\n"
