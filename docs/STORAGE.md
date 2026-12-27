# Persistent storage status (SD / Ard)

Status: SDHOST block driver and reward superblock implemented and QEMU-tested;
persistent Ard tables are not yet implemented. Live P4 and cumulative reward
are in place.

Implemented block layer (`kernel/spark/sdhost.S`):

- polled SDHOST controller init, CMD0/CMD8/ACMD41/CMD2/CMD3/CMD9/CMD7;
- 1-bit single-block read/write (PIO, no DMA);
- CSD capacity in 512-byte sectors (`sdhost_sectors`);
- QEMU selftest with 128 MiB SDSC and 4 GiB SDHC images, including
  `V2 SDHOST ready=1 high=1 sectors=8388608 read=1 write=1 readback=1`.
- Real Pi 3B with the inserted 31.9 GiB SDXC card:
  `V2 SDHOST ready=1 high=1 sectors=62333952 read=1 write=1 readback=1`
  and `V2 STORAGE reward=305419896`.

The card reader was used to inspect/backup the inserted card:
- card: 31,914,983,424 bytes, MBR, FAT32 boot partition at 1 MiB (66,060,288 B);
- boot partition backup: `D:\Tools\scratch\sd-backup\sparkos-sd-boot-66060288.bin`
  (SHA-256 `1a78bc073e10ca86720a83685c7a1bd8074c6ff798d28418a3c5982a76d38f12`);
- planned raw data start LBA `0x20400` (132,096), after the boot allocation.

Implemented superblock (`storage.S`) at LBA `0x20400`: magic, version,
reward ledger, Ard start/capacity/write pointer. The live HR loop calls
`storage_init` before running and `storage_save_reward` after every 16-frame
report. QEMU selftest round-trips a known reward:
`V2 STORAGE reward=305419896`.

Raw record store (`arddisk.S`, format version 4) is now implemented and QEMU-tested:

- superblock directory at 0x20400;
- 65536 bucket heads at 0x20401 (256 KiB);
- raw slots at 0x20601, 1024 bytes / 2 sectors each;
- 1-based 32-bit raw ids; FNV-1a hash chain; duplicate detection and minimum-id
  lookup;
- selftest: `V2 ARDDISK add=1,2,1,3 find=1,3,2` (QEMU and real Pi 3B).
- V4 raw-store integration selftest: `V2 ARDDISK V4 match=0,16`. The full
  structure judge (raw add/find, idx/A/N/U, gap, whole, frame_link, midx, R)
  executes against the SD raw store; the live HR camera path calls
  `arddisk_init` instead of RAM `storage_init`.

Not implemented yet: wiring V4's `ard2_add/find` and its other RAM tables
(`idx`, A/N/U, gap, whole, frame_link, midx) to the disk store, removing the
80-frame live window, and adding a read cache for practical speed. The driver alone does not raise the Ard limit; the
current V4 metadata/index arrays still bound the number of records. A true
card-capacity Ard requires an on-disk index and rewriting the V4 table access
paths, not just moving `ard2_pool`.

## Current state

- SparkOS has no SD/MMC/SDHCI/SDHOST driver and no filesystem.
- Ard (`ARD2_POOL`, raw/index/gap/whole link tables) lives in RAM BSS.
- The live V4 path uses an 80-frame table window because those fixed tables
  would otherwise grow without bound.
- `rew_total` is now cumulative across live V4 windows, but it is still RAM
  BSS and is lost on reboot.

Therefore the current Ard upper bound is **not** the SD card capacity. It is
bounded by the RAM tables and by the live V4 window.

## Requirement

- Ard storage should be backed by the SD card, with the card capacity as the
  practical upper bound.
- `rew_total` and the persistent V4/problem state should survive live V4
  windows and reboot.
- Boot must not corrupt the boot partition.

## Required layers

1. **Block driver**
   - Pi 3 card slot: port the polled SDHOST block path (or the Arasan/SDHCI
     path), including card init, CMD17/CMD24 (single-block) and error handling.
   - This is a hardware driver; QEMU and real Pi 3 validation are both needed.
2. **Reserved storage area**
   - Raw sector range or a FAT file. Raw sectors avoid a filesystem but need a
     fixed, documented reserve that cannot overlap the boot partition.
3. **Persistent Ard store**
   - Record format with 32/64-bit ids and offsets; on-disk raw payload and
     index; append/overwrite policy; boot recovery.
   - The V4 lookup path must read the persistent store rather than only the
     fixed RAM ring.
4. **Persistent ledgers**
   - `rew_total`, problem/P4 state, and the live V4 session state.
5. **Recovery and limits**
   - Reject writes when the card is full; never silently reset Ard or reward.

## Open decisions

- Raw reserved sectors vs a FAT file on the boot card.
- How to assign the reserve without depending on a partition table.
- How much of the Ard index stays in RAM versus on SD.
- Which Pi 3 SD host path to use (SDHOST vs Arasan/SDHCI).

No SD-backed Ard store or reward persistence fits into the current BSS-only
implementation; changing an `.equ` limit cannot provide this. A storage
subsystem must be added before the SD-capacity requirement can be met.


Live HR image (live scene, 5MP) built with:

```
make BOARD=rpi3 CAMERA=1 CAMERA_FULL_RES=1 CAMERA_LIVE_HR=1 CAMERA_TEST_PATTERN=0 all
```

Kernel: `build/rpi3-camera-tp0-st0-fr1-livehr1/kernel8.img`
SHA256: `6EF105BDB91B4055F97D94B80627EB3E97398B3DA7ED0029CD2A1F76A44FC54D`.

First boot with format version 4 formats the raw store once. The live loop no
longer has the 80-frame reset.


## SD performance path

The live path keeps the 64K-entry bucket table in RAM (256 KiB), loads it once
at init, defers bucket updates, and flushes the table with two 256-block CMD25
writes at live reports. Raw records accumulate in a 128-record write-back cache
and flush with one CMD25 batch. Raw count and MIDX directory fields are
dirty-cached in RAM and flushed into the superblock when the live report calls
`storage_save_reward`. `judge_frame_struct`/`judge_frame_color` use
`ard_judge_id` to avoid re-adding and re-finding the unit raw that was just
added. SDHOST uses 4-bit ACMD6 transfer, CMD6 high-speed mode and 50 MHz clock
(250 MHz / (SDCDIV=3 + 2)), per-block CMD25 BLOCK_IRPT PIO, CMD13 readiness
polling after CMD12, and a fast SDEDM write-complete poll with CMD13 fallback.
Live image SHA256:
`A2C9A85E35FF2712CF33B28CFF0E57E5A3AD6E34890C37B69B7B0B2473B9AD93`.


### CMD25 stop ordering

For open-ended CMD25 the card remains in data state after the host has queued
the last block.  The driver must issue CMD12 before polling for card-ready;
waiting for ready first caused long CMD13 fallback stalls.  CMD12 is now sent
first, followed by the ready poll.  If any CMD25 stage fails, the driver marks
multi-block bad and falls back to single-block writes for that batch and later
batches. Raw-store format is v6.


### CMD25 PIO block handshake

The hardware SDHOST requires a data-ready flag after CMD25, then a block
interrupt after each 512-byte block; each block interrupt must be
acknowledged before the next block is fed to the FIFO.  Waiting only for FIFO
space (and treating the whole batch as one FIFO stream) fails on real
hardware even though QEMU accepts it.  The driver now sets DATA_IRPT_EN for the
first block, switches to BLOCK_IRPT_EN, writes one block at a time, and clears
BLOCK_IRPT after every block.  A failure still permanently falls back to
single-block writes.


### Boot-time multi-block probe

`sdhost_init` now clears the stale DATA_FLAG before commands and runs a
256-block CMD25 probe at LBA 0x20300 (in the reserved gap before the raw
store). It prints:

```
V2 SDHOST multi=1|0 stage=N readback=1|0 cfg=<SDHCFG> div=<SDCDIV> hs=<N> hsok=0|1 sw13=<x> sw16=<x> hsts=<x>
```

A failed probe permanently selects single-block writes. `cfg` bit 2 is the
4-bit bus, bit 3 the slow-card/11-bit divider, bit 8 the block IRQ; `div=3`
is 50 MHz on a 250 MHz core. `hs=6 hsok=1` is a successful CMD6 high-speed
switch, `sw13=3 sw16=1` is the returned switch-status support/selection, and
`hsts=0` is the clean status after the 64-byte switch-status read.

The CMD6 SWITCH_FUNC status block is 512 bits (64 bytes), not 512 bytes.  The
high-speed switch reads exactly 64 bytes; reading 512 bytes overran the block
and produced CRC/FIFO status that made the switch appear to fail even though
`sw16=1` already showed high-speed selected.
