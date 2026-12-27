// Disk-backed raw Ard record store.
//
// Layout after the boot/FAT allocation:
//   LBA 0x20400  superblock (storage.S + ARD directory fields)
//   LBA 0x20401  65536 bucket heads, 4 bytes each (0x10000 entries = 0x200 sectors)
//   LBA 0x20601  raw slots, 1024 bytes (2 sectors) each
//
// Each raw slot:
//   +0  next raw id (u32, 0 end)
//   +4  zone (u8), flags (u8), payload length (u16)
//   +8  t (u32)
//   +12 hash (u32)
//   +16 payload (up to 1008 bytes)
//
// Raw ids are 1-based slot numbers.  The bucket table is a chained hash on
// FNV-1a(payload, zone).  The store is still only the raw layer; V4's other
// tables are migrated separately.

.equ ARD_SUPER_LBA,      0x20400
.equ ARD_BUCKET_LBA,     0x20401
.equ ARD_BUCKET_COUNT,   0x10000
.equ ARD_BUCKET_SECTORS, 0x200
.equ ARD_RAW_LBA,        0x20601
.equ ARD_SLOT_BYTES,     1024
.equ ARD_HEADER_BYTES,   20
.equ ARD_MAX_PAYLOAD,    1004
.equ ARD_CACHE_RECORDS,  128

.equ ARD_MAGIC,          0x00324452414B5053   // "SPKARD2\0"
.equ ARD_VERSION,        6

// Directory fields in the shared superblock.
.equ ARD_F_MAGIC,        48
.equ ARD_F_VERSION,      56
.equ ARD_F_BUCKET_LBA,   60
.equ ARD_F_BUCKET_COUNT, 64
.equ ARD_F_RAW_LBA,      68
.equ ARD_F_RAW_SLOTS,    72
.equ ARD_F_RAW_COUNT,    76
.equ ARD_F_MIDX_HEAD,    80
.equ ARD_F_MIDX_TAIL,    84
.equ ARD_F_MIDX_COUNT,   88
.equ ARD_F_MIDX_SEQ,     92

.section .bss
.align 3
ard_sb_buf:      .skip 512
ard_bucket_buf:  .skip 512
ard_rec_buf:     .skip 1024
ard_zero_buf:    .skip 512
.align 3
ard_bucket_lba:  .skip 8
ard_bucket_count:.skip 8
ard_raw_lba:     .skip 8
ard_raw_slots:   .skip 8
.global ard_raw_count
ard_raw_count:   .skip 8
.global ard_store_disk
ard_store_disk:  .skip 8
.global ard_meta_dirty
ard_meta_dirty:  .skip 8
.align 3
ard_bucket_ram:  .skip ARD_BUCKET_COUNT*4
ard_cache_buf:   .skip ARD_CACHE_RECORDS*1024
ard_cache_base:  .skip 8
ard_cache_count: .skip 8
ard_bucket_dirty:.skip 8

.section .text

// ---------------------------------------------------------------- helpers
// FNV-1a(payload, zone) -> w0.
ard_hash:
    mov x8, x0
    mov x9, x1
    ldr w10, =0x811C9DC5
    ldr w11, =16777619
1:  cbz x9, 2f
    ldrb w12, [x8], #1
    eor w10, w10, w12
    mul w10, w10, w11
    sub x9, x9, #1
    b 1b
2:  eor w10, w10, w2
    mul w10, w10, w11
    mov w0, w10
    ret

// Compare x0/x1 for x2 bytes; x0=1/0.
ard_mem_eq:
    mov x3, #0
    cbz x2, 8f
1:  ldrb w4, [x0, x3]
    ldrb w5, [x1, x3]
    cmp w4, w5
    b.ne 9f
    add x3, x3, #1
    cmp x3, x2
    b.lo 1b
8:  mov x0, #1
    ret
9:  mov x0, #0
    ret

// w0=bucket -> x0=1 success, x1=head.  Reads the RAM copy.
ard_bucket_get:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    and w10, w19, #(ARD_BUCKET_COUNT-1)
    ldr x9, =ard_bucket_ram
    ldr w11, [x9, x10, lsl #2]
    mov x1, x11
    mov x0, #1
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=bucket, w1=head -> x0=1 success.  Update RAM and mark the bucket table dirty.
ard_bucket_set:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    and w10, w19, #(ARD_BUCKET_COUNT-1)
    ldr x9, =ard_bucket_ram
    str w20, [x9, x10, lsl #2]
    ldr x9, =ard_bucket_dirty
    mov w10, #1
    str w10, [x9]
    mov x0, #1
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Flush the RAM bucket table with two CMD25 multi-block writes. x0=1/0.
.global ard_bucket_flush
ard_bucket_flush:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    ldr x9, =ard_bucket_dirty
    ldr w10, [x9]
    cbz w10, 7f
    ldr w0, =ARD_BUCKET_LBA
    ldr x1, =ard_bucket_ram
    mov w2, #256
    bl sdhost_write_blocks
    cbz x0, 8f
    ldr w0, =ARD_BUCKET_LBA
    add w0, w0, #256
    ldr x1, =ard_bucket_ram
    ldr x9, =0x20000
    add x1, x1, x9
    mov w2, #256
    bl sdhost_write_blocks
    cbz x0, 8f
    ldr x9, =ard_bucket_dirty
    str wzr, [x9]
7:  mov x0, #1
    b 9f
8:  mov x0, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Load the whole bucket table into RAM. x0=1/0.
ard_bucket_load:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, #0
1:  cmp w19, #ARD_BUCKET_SECTORS
    b.hs 8f
    ldr x9, =ard_bucket_lba
    ldr w0, [x9]
    add w0, w0, w19
    ldr x1, =ard_bucket_ram
    lsl w10, w19, #9
    add x1, x1, x10
    bl sdhost_read_block
    cbz x0, 9f
    add w19, w19, #1
    b 1b
8:  mov x0, #1
    b 10f
9:  mov x0, #0
10: ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=raw id, x1=1024-byte destination. x0=1/0.
ard_read_record:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    mov x20, x1
    cbz w19, 8f
    ldr x9, =ard_raw_slots
    ldr w10, [x9]
    cmp w19, w10
    b.hi 8f
    // Check the write-back record cache.
    ldr x9, =ard_cache_count
    ldr w10, [x9]
    cbz w10, 10f
    ldr x9, =ard_cache_base
    ldr w11, [x9]
    cmp w19, w11
    b.lo 10f
    add w12, w11, w10
    cmp w19, w12
    b.hs 10f
    sub w12, w19, w11
    lsl w12, w12, #10
    ldr x9, =ard_cache_buf
    add x9, x9, x12
    mov x11, #0
11: ldr x10, [x9], #8
    str x10, [x20], #8
    add x11, x11, #1
    cmp x11, #128
    b.lo 11b
    b 9f
10: ldr x9, =ard_raw_lba
    ldr w10, [x9]
    sub w11, w19, #1
    lsl w11, w11, #1
    add w0, w10, w11
    mov x1, x20
    bl sdhost_read_block
    cbz x0, 8f
    ldr x9, =ard_raw_lba
    ldr w10, [x9]
    sub w11, w19, #1
    lsl w11, w11, #1
    add w0, w10, w11
    add w0, w0, #1
    add x1, x20, #512
    bl sdhost_read_block
    b 9f
8:  mov x0, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=raw id, x1=1024-byte source. x0=1/0.
ard_write_record:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    mov x20, x1
    cbz w19, 8f
    ldr x9, =ard_raw_lba
    ldr w10, [x9]
    sub w11, w19, #1
    lsl w11, w11, #1
    add w0, w10, w11
    mov x1, x20
    bl sdhost_write_block
    cbz x0, 8f
    ldr x9, =ard_raw_lba
    ldr w10, [x9]
    sub w11, w19, #1
    lsl w11, w11, #1
    add w0, w10, w11
    add w0, w0, #1
    add x1, x20, #512
    bl sdhost_write_block
    b 9f
8:  mov x0, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=superblock field offset -> x0=value, x1=1/0.
.global arddisk_get_meta
arddisk_get_meta:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    bl ard_read_sb
    cbz x0, 8f
    ldr x9, =ard_sb_buf
    ldr w0, [x9, x19]
    mov x1, #1
    b 9f
8:  mov x0, #0
    mov x1, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=superblock field offset, w1=value -> x0=1/0.
.global arddisk_set_meta
arddisk_set_meta:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    bl ard_read_sb
    cbz x0, 8f
    ldr x9, =ard_sb_buf
    str w20, [x9, x19]
    ldr w0, =ARD_SUPER_LBA
    ldr x1, =ard_sb_buf
    bl sdhost_write_block
    b 9f
8:  mov x0, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Read the shared superblock into ard_sb_buf. x0=1/0.
ard_read_sb:
    stp x29, x30, [sp, #-16]!
    ldr w0, =ARD_SUPER_LBA
    ldr x1, =ard_sb_buf
    bl sdhost_read_block
    ldp x29, x30, [sp], #16
    ret

// Mark the raw count/midx metadata dirty; it is written at report time.
ard_save_count:
    ldr x9, =ard_meta_dirty
    mov w10, #1
    str w10, [x9]
    mov x0, #1
    ret

// Flush superblock metadata: raw count and (if loaded) MIDX directory.
.global arddisk_flush_meta
arddisk_flush_meta:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    ldr x9, =ard_store_disk
    ldr w10, [x9]
    cbz w10, 7f
    ldr x9, =ard_meta_dirty
    ldr w10, [x9]
    cbz w10, 7f
    bl ard_read_sb
    cbz x0, 8f
    ldr x9, =ard_sb_buf
    ldr x10, =ard_raw_count
    ldr w11, [x10]
    str w11, [x9, #ARD_F_RAW_COUNT]
    ldr x9, =midx_loaded
    ldr w10, [x9]
    cbz w10, 2f
    ldr x9, =ard_sb_buf
    ldr x10, =midx_head
    ldr w11, [x10]
    str w11, [x9, #ARD_F_MIDX_HEAD]
    ldr x10, =midx_tail
    ldr w11, [x10]
    str w11, [x9, #ARD_F_MIDX_TAIL]
    ldr x10, =midx_n
    ldr w11, [x10]
    str w11, [x9, #ARD_F_MIDX_COUNT]
    ldr x10, =midx_seq
    ldr w11, [x10]
    str w11, [x9, #ARD_F_MIDX_SEQ]
2:  ldr w0, =ARD_SUPER_LBA
    ldr x1, =ard_sb_buf
    bl sdhost_write_block
    cbz x0, 8f
    ldr x9, =ard_meta_dirty
    str wzr, [x9]
7:  mov x0, #1
    b 9f
8:  mov x0, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Zero the bucket table and reset the raw count. x0=1/0.
.global arddisk_format
arddisk_format:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    // initialize zero buffer
    ldr x9, =ard_zero_buf
    mov x10, #0
    mov x11, #64
1:  str x10, [x9], #8
    subs x11, x11, #1
    b.ne 1b
    // zero the RAM bucket table
    ldr x9, =ard_bucket_ram
    mov x10, #0
    mov x11, #32768
ard_fmt_zero: str x10, [x9], #8
    subs x11, x11, #1
    b.ne ard_fmt_zero
    mov w19, #0
2:  cmp w19, #ARD_BUCKET_SECTORS
    b.hs 3f
    ldr w0, =ARD_BUCKET_LBA
    add w0, w0, w19
    ldr x1, =ard_zero_buf
    bl sdhost_write_block
    cbz x0, 8f
    add w19, w19, #1
    b 2b
3:  bl ard_read_sb
    cbz x0, 8f
    ldr x9, =ard_sb_buf
    ldr x10, =ARD_MAGIC
    str x10, [x9, #ARD_F_MAGIC]
    mov w10, #ARD_VERSION
    str w10, [x9, #ARD_F_VERSION]
    ldr w10, =ARD_BUCKET_LBA
    str w10, [x9, #ARD_F_BUCKET_LBA]
    ldr w10, =ARD_BUCKET_COUNT
    str w10, [x9, #ARD_F_BUCKET_COUNT]
    ldr w10, =ARD_RAW_LBA
    str w10, [x9, #ARD_F_RAW_LBA]
    ldr x10, =sdhost_sectors
    ldr w11, [x10]
    ldr w12, =ARD_RAW_LBA
    sub w11, w11, w12
    lsr w11, w11, #1
    str w11, [x9, #ARD_F_RAW_SLOTS]
    str wzr, [x9, #ARD_F_RAW_COUNT]
    str wzr, [x9, #ARD_F_MIDX_HEAD]
    str wzr, [x9, #ARD_F_MIDX_TAIL]
    str wzr, [x9, #ARD_F_MIDX_COUNT]
    str wzr, [x9, #ARD_F_MIDX_SEQ]
    ldr w0, =ARD_SUPER_LBA
    ldr x1, =ard_sb_buf
    bl sdhost_write_block
    cbz x0, 8f
    ldr x9, =ard_bucket_lba
    ldr w10, =ARD_BUCKET_LBA
    str x10, [x9]
    ldr x9, =ard_bucket_count
    ldr w10, =ARD_BUCKET_COUNT
    str x10, [x9]
    ldr x9, =ard_raw_lba
    ldr w10, =ARD_RAW_LBA
    str x10, [x9]
    ldr x9, =ard_raw_slots
    ldr x10, =sdhost_sectors
    ldr w11, [x10]
    ldr w12, =ARD_RAW_LBA
    sub w11, w11, w12
    lsr w11, w11, #1
    str w11, [x9]
    ldr x9, =ard_raw_count
    str xzr, [x9]
    ldr x9, =ard_meta_dirty
    str wzr, [x9]
    ldr x9, =ard_cache_base
    mov w10, #1
    str w10, [x9]
    ldr x9, =ard_cache_count
    str wzr, [x9]
    ldr x9, =ard_bucket_dirty
    str wzr, [x9]
    mov x0, #1
    b 9f
8:  mov x0, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Initialize/load the raw store directory. x0=1/0.
.global arddisk_init
arddisk_init:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    bl storage_init
    cbz x0, 8f
    ldr x9, =sdhost_sectors
    ldr w10, [x9]
    // A card must have room for the directory and at least one slot.
    ldr w11, =ARD_RAW_LBA
    add w11, w11, #2
    cmp w10, w11
    b.lo 8f
    bl ard_read_sb
    cbz x0, 8f
    ldr x9, =ard_sb_buf
    ldr x10, [x9, #ARD_F_MAGIC]
    ldr x11, =ARD_MAGIC
    cmp x10, x11
    b.ne 5f
    ldr w10, [x9, #ARD_F_VERSION]
    cmp w10, #ARD_VERSION
    b.ne 5f
    b 6f
5:  bl arddisk_format
    cbz x0, 8f
6:  // load directory fields
    ldr x9, =ard_sb_buf
    ldr w10, [x9, #ARD_F_BUCKET_LBA]
    ldr x11, =ard_bucket_lba
    str w10, [x11]
    ldr w10, [x9, #ARD_F_BUCKET_COUNT]
    ldr x11, =ard_bucket_count
    str w10, [x11]
    ldr w10, [x9, #ARD_F_RAW_LBA]
    ldr x11, =ard_raw_lba
    str w10, [x11]
    ldr w10, [x9, #ARD_F_RAW_SLOTS]
    ldr x11, =ard_raw_slots
    str w10, [x11]
    ldr w10, [x9, #ARD_F_RAW_COUNT]
    ldr x11, =ard_raw_count
    str w10, [x11]
    ldr x9, =ard_store_disk
    mov w10, #1
    str w10, [x9]
    ldr x9, =midx_loaded
    str wzr, [x9]
    ldr x9, =ard_meta_dirty
    str wzr, [x9]
    ldr x9, =ard_raw_count
    ldr w10, [x9]
    add w10, w10, #1
    ldr x9, =ard_cache_base
    str w10, [x9]
    ldr x9, =ard_cache_count
    str wzr, [x9]
    ldr x9, =ard_bucket_dirty
    str wzr, [x9]
    bl ard_bucket_load
    cbz x0, 8f
    mov x0, #1
    b 9f
8:  ldr x9, =ard_store_disk
    str wzr, [x9]
    mov x0, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Find a raw record. x0=ptr,x1=len,w2=zone,w3=skip -> x0=id/0.
.global arddisk_find
arddisk_find:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    stp x27, x28, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov w21, w2
    mov w22, w3
    cmp x20, #ARD_MAX_PAYLOAD
    b.hi 8f
    bl ard_hash
    mov w23, w0                 // target hash
    and w24, w23, #(ARD_BUCKET_COUNT-1)
    mov w0, w24
    bl ard_bucket_get
    cbz x0, 8f
    mov w25, w1                 // chain id
    mov w26, #0                 // best (minimum id)
1:  cbz w25, 7f
    mov w0, w25
    ldr x1, =ard_rec_buf
    bl ard_read_record
    cbz x0, 7f
    ldr x9, =ard_rec_buf
    ldrh w10, [x9, #6]
    cmp w10, w20
    b.ne 2f
    ldr w10, [x9, #12]
    cmp w10, w23
    b.ne 2f
    ldrb w10, [x9, #4]
    cmp w10, w21
    b.ne 2f
    ldr x0, =ard_rec_buf
    add x0, x0, #ARD_HEADER_BYTES
    mov x1, x19
    mov x2, x20
    bl ard_mem_eq
    cbz x0, 2f
    cmp w25, w22
    b.eq 2f
    cbz w26, 3f
    cmp w25, w26
    b.hs 2f
3:  mov w26, w25
2:  ldr x9, =ard_rec_buf
    ldr w25, [x9]
    b 1b
7:  mov w0, w26
    b 9f
8:  mov w0, #0
9:  ldp x27, x28, [sp], #16
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Add a raw record. x0=ptr,x1=len,w2=zone,w3=t -> x0=id/0.
.global arddisk_add
arddisk_add:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    stp x21, x22, [sp, #-16]!
    stp x23, x24, [sp, #-16]!
    stp x25, x26, [sp, #-16]!
    stp x27, x28, [sp, #-16]!
    mov x19, x0
    mov x20, x1
    mov w21, w2
    mov w22, w3
    cmp x20, #ARD_MAX_PAYLOAD
    b.hi 8f
    bl ard_hash
    mov w23, w0                 // hash
    and w24, w23, #(ARD_BUCKET_COUNT-1)
    mov w0, w24
    bl ard_bucket_get
    cbz x0, 8f
    mov w25, w1                 // chain head
    mov w26, #0                 // best duplicate id
1:  cbz w25, 7f
    mov w0, w25
    ldr x1, =ard_rec_buf
    bl ard_read_record
    cbz x0, 7f
    ldr x9, =ard_rec_buf
    ldrh w10, [x9, #6]
    cmp w10, w20
    b.ne 2f
    ldr w10, [x9, #8]
    cmp w10, w22
    b.ne 2f
    ldr w10, [x9, #12]
    cmp w10, w23
    b.ne 2f
    ldrb w10, [x9, #4]
    cmp w10, w21
    b.ne 2f
    ldr x0, =ard_rec_buf
    add x0, x0, #ARD_HEADER_BYTES
    mov x1, x19
    mov x2, x20
    bl ard_mem_eq
    cbz x0, 2f
    cbz w26, 3f
    cmp w25, w26
    b.hs 2f
3:  mov w26, w25
2:  ldr x9, =ard_rec_buf
    ldr w25, [x9]
    b 1b
7:  cbnz w26, 12f
    // Flush the write-back cache if it is full.
    ldr x9, =ard_cache_count
    ldr w10, [x9]
    cmp w10, #ARD_CACHE_RECORDS
    b.lo 71f
    bl ard_cache_flush
    cbz x0, 8f
71:
    // Allocate a new slot.
    ldr x9, =ard_raw_count
    ldr w27, [x9]
    add w27, w27, #1
    ldr x9, =ard_raw_slots
    ldr w10, [x9]
    cmp w27, w10
    b.hi 8f
    // Build the record buffer.
    ldr x9, =ard_rec_buf
    mov x10, #0
    mov x11, #128
4:  str x10, [x9], #8
    subs x11, x11, #1
    b.ne 4b
    ldr x9, =ard_rec_buf
    ldr w10, [x9, #0]          // zero
    // chain head from the bucket read is not retained; re-read it
    mov w0, w24
    bl ard_bucket_get
    cbz x0, 8f
    mov w28, w1                // head
    ldr x9, =ard_rec_buf
    str w28, [x9, #0]
    strb w21, [x9, #4]
    mov w10, #0
    strb w10, [x9, #5]
    strh w20, [x9, #6]
    str w22, [x9, #8]
    str w23, [x9, #12]
    // copy payload
    mov x11, #0
5:  cmp x11, x20
    b.hs 6f
    ldrb w12, [x19, x11]
    add x13, x9, #ARD_HEADER_BYTES
    strb w12, [x13, x11]
    add x11, x11, #1
    b 5b
6:  // Append the new record to the write-back cache.
    ldr x9, =ard_cache_count
    ldr w10, [x9]
    lsl w10, w10, #10
    ldr x9, =ard_cache_buf
    add x9, x9, x10
    ldr x1, =ard_rec_buf
    mov x11, #0
61: ldr x10, [x1], #8
    str x10, [x9], #8
    add x11, x11, #1
    cmp x11, #128
    b.lo 61b
    mov w0, w24
    mov w1, w27
    bl ard_bucket_set
    cbz x0, 8f
    ldr x9, =ard_cache_count
    ldr w10, [x9]
    add w10, w10, #1
    str w10, [x9]
    ldr x9, =ard_raw_count
    str w27, [x9]
    bl ard_save_count
    mov w0, w27
    b 9f
12: mov w0, w26
    b 9f
8:  mov w0, #0
9:  ldp x27, x28, [sp], #16
    ldp x25, x26, [sp], #16
    ldp x23, x24, [sp], #16
    ldp x21, x22, [sp], #16
    ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Read the 20-byte record header into ard_rec_buf (one sector). x0=1/0.
ard_read_header:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    cbz w19, 8f
    ldr x9, =ard_raw_slots
    ldr w10, [x9]
    cmp w19, w10
    b.hi 8f
    // cache check
    ldr x9, =ard_cache_count
    ldr w10, [x9]
    cbz w10, 10f
    ldr x9, =ard_cache_base
    ldr w11, [x9]
    cmp w19, w11
    b.lo 10f
    add w12, w11, w10
    cmp w19, w12
    b.hs 10f
    sub w12, w19, w11
    lsl w12, w12, #10
    ldr x9, =ard_cache_buf
    add x9, x9, x12
    ldr x1, =ard_rec_buf
    mov x11, #0
11: ldr x10, [x9], #8
    str x10, [x1], #8
    add x11, x11, #1
    cmp x11, #64
    b.lo 11b
    mov x0, #1
    b 9f
10: ldr x9, =ard_raw_lba
    ldr w10, [x9]
    sub w11, w19, #1
    lsl w11, w11, #1
    add w0, w10, w11
    ldr x1, =ard_rec_buf
    bl sdhost_read_block
    b 9f
8:  mov x0, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Write the first sector of ard_rec_buf for raw id w0. x0=1/0.
ard_write_header:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    // cache?
    ldr x9, =ard_cache_count
    ldr w10, [x9]
    cbz w10, 10f
    ldr x9, =ard_cache_base
    ldr w11, [x9]
    cmp w19, w11
    b.lo 10f
    add w12, w11, w10
    cmp w19, w12
    b.hs 10f
    sub w12, w19, w11
    lsl w12, w12, #10
    ldr x9, =ard_cache_buf
    add x9, x9, x12
    ldr x1, =ard_rec_buf
    mov x11, #0
11: ldr x10, [x1], #8
    str x10, [x9], #8
    add x11, x11, #1
    cmp x11, #64
    b.lo 11b
    mov x0, #1
    b 9f
10: ldr x9, =ard_raw_lba
    ldr w10, [x9]
    sub w11, w19, #1
    lsl w11, w11, #1
    add w0, w10, w11
    ldr x1, =ard_rec_buf
    bl sdhost_write_block
    b 9f
8:  mov x0, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=raw id -> w0=zone, w1=1/0.
.global arddisk_get_zone
arddisk_get_zone:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    bl ard_read_header
    cbz x0, 8f
    ldr x9, =ard_rec_buf
    ldrb w0, [x9, #4]
    mov x1, #1
    b 9f
8:  mov w0, #0
    mov x1, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=raw id -> w0=t, w1=1/0.
.global arddisk_get_t
arddisk_get_t:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    bl ard_read_header
    cbz x0, 8f
    ldr x9, =ard_rec_buf
    ldr w0, [x9, #8]
    mov x1, #1
    b 9f
8:  mov w0, #0
    mov x1, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=raw id -> w0=payload length, w1=1/0.
.global arddisk_get_len
arddisk_get_len:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    bl ard_read_header
    cbz x0, 8f
    ldr x9, =ard_rec_buf
    ldrh w0, [x9, #6]
    mov x1, #1
    b 9f
8:  mov w0, #0
    mov x1, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=raw id -> w0=label, w1=1/0.
.global arddisk_get_label
arddisk_get_label:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    bl ard_read_header
    cbz x0, 8f
    ldr x9, =ard_rec_buf
    ldr w0, [x9, #16]
    mov x1, #1
    b 9f
8:  mov w0, #0
    mov x1, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=raw id -> w0=flags, w1=1/0.
.global arddisk_get_flags
arddisk_get_flags:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    bl ard_read_header
    cbz x0, 8f
    ldr x9, =ard_rec_buf
    ldrb w0, [x9, #5]
    mov x1, #1
    b 9f
8:  mov w0, #0
    mov x1, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=raw id, w1=flags -> x0=1/0 (writes the first sector only).
.global arddisk_set_flags
arddisk_set_flags:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    bl ard_read_header
    cbz x0, 8f
    ldr x9, =ard_rec_buf
    strb w20, [x9, #5]
    mov w0, w19
    bl ard_write_header
    b 9f
8:  mov x0, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=raw id, w1=label -> x0=1/0 (writes the first sector only).
.global arddisk_set_label
arddisk_set_label:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    mov w20, w1
    bl ard_read_header
    cbz x0, 8f
    ldr x9, =ard_rec_buf
    str w20, [x9, #16]
    mov w0, w19
    bl ard_write_header
    b 9f
8:  mov x0, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// w0=raw id, x1=destination -> x0=1/0; copies the payload.
.global arddisk_copy_payload
arddisk_copy_payload:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    mov w19, w0
    mov x20, x1
    mov w0, w19
    ldr x1, =ard_rec_buf
    bl ard_read_record
    cbz x0, 8f
    ldr x9, =ard_rec_buf
    ldrh w10, [x9, #6]
    add x9, x9, #ARD_HEADER_BYTES
    mov x11, #0
1:  cmp x11, x10
    b.hs 9f
    ldrb w12, [x9, x11]
    strb w12, [x20, x11]
    add x11, x11, #1
    b 1b
8:  mov x0, #0
    b 10f
9:  ldr x9, =ard_rec_buf
    ldrh w1, [x9, #6]
    mov x0, #1
10: ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Flush pending raw records with one CMD25 batch. x0=1/0.
ard_cache_flush:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    ldr x9, =ard_cache_count
    ldr w19, [x9]
    cbz w19, 7f
    ldr x9, =ard_cache_base
    ldr w20, [x9]
    ldr x9, =ard_raw_lba
    ldr w10, [x9]
    sub w11, w20, #1
    lsl w11, w11, #1
    add w0, w10, w11
    ldr x1, =ard_cache_buf
    lsl w2, w19, #1
    bl sdhost_write_blocks
    cbz x0, 8f
    ldr x9, =ard_cache_count
    str wzr, [x9]
    ldr x9, =ard_cache_base
    add w20, w20, w19
    str w20, [x9]
7:  mov x0, #1
    b 9f
8:  mov x0, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

// Flush raw cache, bucket table, then superblock metadata. x0=1/0.
.global arddisk_flush
arddisk_flush:
    stp x29, x30, [sp, #-16]!
    ldr x9, =ard_store_disk
    ldr w10, [x9]
    cbz w10, 7f
    bl ard_cache_flush
    cbz x0, 8f
    bl ard_bucket_flush
    cbz x0, 8f
    bl arddisk_flush_meta
    cbz x0, 8f
7:  mov x0, #1
    b 9f
8:  mov x0, #0
9:  ldp x29, x30, [sp], #16
    ret

// Selftest: format, add A/B/A/A', find them, verify.
.global arddisk_selftest
arddisk_selftest:
    stp x29, x30, [sp, #-16]!
    stp x19, x20, [sp, #-16]!
    bl arddisk_init
    cbz x0, 8f
    bl arddisk_format
    cbz x0, 8f
    // A zone1 t10
    ldr x0, =ard_sel_a
    mov x1, #4
    mov w2, #1
    mov w3, #10
    bl arddisk_add
    mov w19, w0                 // id1
    // B zone1 t10
    ldr x0, =ard_sel_b
    mov x1, #4
    mov w2, #1
    mov w3, #10
    bl arddisk_add
    mov w20, w0                 // id2
    // A second t10 -> dup id1
    ldr x0, =ard_sel_a
    mov x1, #4
    mov w2, #1
    mov w3, #10
    bl arddisk_add
    mov w21, w0
    // A t11 -> new id3
    ldr x0, =ard_sel_a
    mov x1, #4
    mov w2, #1
    mov w3, #11
    bl arddisk_add
    mov w22, w0
    // find A skip0 -> 1
    ldr x0, =ard_sel_a
    mov x1, #4
    mov w2, #1
    mov w3, #0
    bl arddisk_find
    mov w23, w0
    // find A skip1 -> 3
    ldr x0, =ard_sel_a
    mov x1, #4
    mov w2, #1
    mov w3, #1
    bl arddisk_find
    mov w24, w0
    // find B -> 2
    ldr x0, =ard_sel_b
    mov x1, #4
    mov w2, #1
    mov w3, #0
    bl arddisk_find
    mov w25, w0
    ldr x0, =ard_msg
    bl puts
    mov w0, w19
    bl putu
    ldr x0, =ard_comma
    bl puts
    mov w0, w20
    bl putu
    ldr x0, =ard_comma
    bl puts
    mov w0, w21
    bl putu
    ldr x0, =ard_comma
    bl puts
    mov w0, w22
    bl putu
    ldr x0, =ard_msg_find
    bl puts
    mov w0, w23
    bl putu
    ldr x0, =ard_comma
    bl puts
    mov w0, w24
    bl putu
    ldr x0, =ard_comma
    bl puts
    mov w0, w25
    bl putu
    ldr x0, =ard_nl
    bl puts
    // V4 disk raw-store integration: full structure judge uses ard2_add/find
    // through the backend wrapper, including idx/gap/whole/frame_link/midx.
    ldr x0, =ard_sel_frame
    mov w1, #1
    mov w2, #1000
    bl judge_frame_struct
    mov w19, w0
    ldr x0, =ard_sel_frame
    mov w1, #1
    mov w2, #1001
    bl judge_frame_struct
    mov w20, w0
    ldr x0, =ard_msg_v4
    bl puts
    mov w0, w19
    bl putu
    ldr x0, =ard_comma
    bl puts
    mov w0, w20
    bl putu
    ldr x0, =ard_nl
    bl puts
    // Raw-store MIDX: append one owner and read it back through the API.
    mov w0, #0                  // MIDX_KIND_A
    mov w1, #1                  // ref
    ldr x2, =ard_midx_targets
    mov w3, #2
    mov w4, #1002
    mov w5, #1                  // MIDX_FLAG_WHOLE
    bl midx_add
    mov x19, x0
    mov w0, w19
    bl midx_get_ntarget
    mov w20, w0
    ldr x0, =ard_msg_midx
    bl puts
    mov w0, w20
    bl putu
    ldr x0, =ard_msg_t
    bl puts
    mov w0, w19
    mov w1, #0
    bl midx_get_target
    mov w20, w0
    mov w0, w20
    bl putu
    ldr x0, =ard_comma
    bl puts
    mov w0, w19
    mov w1, #1
    bl midx_get_target
    mov w0, w0
    bl putu
    ldr x0, =ard_msg_label
    bl puts
    mov w0, w19
    bl midx_label
    bl putu
    ldr x0, =ard_nl
    bl puts
    bl arddisk_flush
    mov x0, #1
    b 9f
8:  ldr x0, =ard_fail
    bl puts
    mov x0, #0
9:  ldp x19, x20, [sp], #16
    ldp x29, x30, [sp], #16
    ret

.section .rodata
ard_sel_a: .byte 1, 2, 3, 4
ard_sel_b: .byte 5, 6, 7, 8
ard_msg:   .asciz "V2 ARDDISK add="
ard_msg_find: .asciz " find="
ard_msg_v4: .asciz "V2 ARDDISK V4 match="
ard_sel_frame: .fill 576,1,0
ard_midx_targets: .word 1, 2
ard_msg_midx: .asciz "V2 ARDDISK MIDX n="
ard_msg_t: .asciz " t="
ard_msg_label: .asciz " label="
ard_fail:  .asciz "V2 ARDDISK fail\n"
ard_comma: .asciz ","
ard_nl:    .asciz "\n"

