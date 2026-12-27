# OV5647 camera path — Unicam CSI, Bayer, downsampling

Status: 2026-12-22. The software pipeline is implemented and the conversion
selftests pass in QEMU. The 5MP test-pattern, live frame-count and live HR
paths were run on a real Pi 3B before the 2026-12-22 rebuild; the rebuilt
images have not been re-run. The 640x480 hardware path has not been separately
verified. The 5MP mode and high-resolution pixel layer are described in
`docs/FULLRES.md`; this file describes the 640x480 camera path that feeds the
192-unit color F zone.

## What is implemented

Fixed mode, OV5647 Camera Module v1 on a Pi 3B:

```text
sensor   OV5647 @ 0x36, 640x480 packed RAW10, SBGGR10, two CSI-2 data lanes
control  BSC0 on GPIO44/45 (ALT1 SDA0/SCL0)
power    firmware mailbox: CAM_GPIO0 expander (133), Unicam1 power domain (13),
         PM_CAM1 analog LDO, CM_CAM1 functional clock (100 MHz)
capture  Unicam1 -> 800-byte packed lines x 480 -> 384000-byte BSS buffer
convert  40x40 block split by Bayer parity -> 16x12 RGB (R/G/B averages)
judge    judge_frame_color(zone F, 16x12 RGB) -> 576-byte frame + 192 pixel units
```

The camera code lives in `kernel/spark/camera.S`. The OV5647 tables are the
same 640x480/Packed RAW10 tables that Linux's `ov5647.c` uses, as carried by
the rpi-hal crate. The Unicam register sequence and mailbox/I2C bring-up are
adapted from the bare-metal rpi-hal crate (see `docs/THIRD-PARTY.md`).

The color conversion keeps per-channel Bayer samples: a 40x40 block has 400 R,
400 B and 800 G samples (SBGGR10); each is averaged separately and shifted from
10-bit to 8-bit. The color F zone has 192 units, one per pixel, each unit the
raw 3-byte R,G,B value; A/N matching therefore compares absolute color at the
16x12 block-downsampled resolution. The camera is color-only; the old
grayscale downsampler and `judge_frame` were removed on 2026-12-22.

This block-color average is the intended resolution for the F zone's 16x12
block comparison. A per-pixel demosaic, white balance, gamma, display or
preview would be a separate path and is not required here. The frame is
captured once; there is no preview loop.

## Build switches

The default build remains camera-off so QEMU's `make test` is unchanged.
Camera ownership is gated by the assembler symbol `CAMERA`:

```bash
make test                         # virt + raspi3b, camera off
make test-camera                  # QEMU 640x480 conversion selftest, no hardware MMIO
make test-camera-fullres          # QEMU 2592x1944 high-res pixel-layer selftest
make BOARD=rpi3 CAMERA=1 all      # real-hardware 640x480 kernel, test pattern on
make BOARD=rpi3 CAMERA=1 CAMERA_TEST_PATTERN=0 all   # live scene
make BOARD=rpi3 CAMERA=1 CAMERA_FULL_RES=1 all       # 5MP hardware kernel
make BOARD=rpi3 CAMERA=1 CAMERA_FULL_RES=1 CAMERA_TEST_PATTERN=0 all  # 5MP live
```

`CAMERA=1` and `CAMERA_FULL_RES=1` are accepted only with `BOARD=rpi3`.
`CAMERA_TEST_PATTERN` defaults to 1 in camera builds; it turns on the sensor's
internal color-bar pattern. `CAMERA_SELFTEST=1` routes `camera_demo` to the
conversion selftest instead of the mailbox/I2C/Unicam path. With
`CAMERA_FULL_RES=1`, the full-res path uses the 2592x1944 sensor mode and the
high-resolution F pixel layer from `docs/FULLRES.md`.

Build outputs are kept separate so switching flags never reuses a stale
object file:

```text
build/virt/                    normal virt
build/rpi3/                    normal rpi3, camera off
build/rpi3-camera-tp1-st0/     hardware, test pattern
build/rpi3-camera-tp0-st0/     hardware, live scene
build/rpi3-camera-tp1-st1/     QEMU 640x480 conversion selftest
build/rpi3-camera-tp1-st0-fr1/ 5MP hardware, test pattern
build/rpi3-camera-tp0-st0-fr1/ 5MP hardware, live scene
build/rpi3-camera-tp1-st1-fr1/ QEMU 5MP high-res selftest
```

## Firmware/config requirements

`kernel/board/rpi3/config.txt` now includes:

```text
camera_auto_detect=1
core_freq=250
core_freq_min=250
```

`camera_auto_detect=1` lets the firmware detect and power the camera when the
mailbox expander tag is not answered by older firmware. `core_freq=250` +
`core_freq_min=250` make the fixed BSC0 divider (CDIV=4000) about 62.5 kHz and
meet Linux bcm2835-unicam's VPU >= 250 MHz requirement. `init_uart_clock=48000000`
still fixes the PL011 UART. The boot payload also carries
`overlays/ov5647.dtbo` (from the Raspberry Pi firmware repository), matching
the `camera_auto_detect` path.

The driver treats the two power mailbox calls as best-effort, mirroring
rpi-hal: if firmware does not answer them, it still probes the sensor over
I2C. `V2 CAMERA power=N` is a bitmask:

```text
bit 0  CAM_GPIO0 expander tag answered
bit 1  Unicam1 power-domain tag answered
```

On a normal firmware `power=3`. Some firmware answers neither and relies on
`camera_auto_detect=1`; `power=0` can still work, so `detect=1` is the first
real check.

## Expected real-hardware output

After the existing V2 prefix and `V2 FRAME` line, the camera build prints:

```text
V2 CAMERA power=...
V2 CAMERA detect=1
V2 CAMERA stream=1
V2 CAMERA lines=480 status=0x... ista=0x... timedout=0 error=0
V2 CAMERA nonzero=... r_sum=... g_sum=... b_sum=... match=... frames=3 links=3
V2 done
```

A successful capture has `detect=1`, `stream=1`, `lines=480`,
`timedout=0` and `error=0`. `status` and `ista` are diagnostic unions and may
contain event bits; only the error mask (`0x694`) is treated as failure.
`nonzero` counts non-zero bytes in the first 800-byte line. `r_sum`, `g_sum`
and `b_sum` are the sums of the 16x12 RGB channels (576 x 8-bit values).
`match` is the color F-zone unit match count; it depends on the scene (or on
the color-bar pattern in the test-pattern build) and is not fixed. Because
this is the first color frame in the boot, it may legitimately be 0 (no
previous color units to match); the QEMU color selftest judges a second
identical color frame and gets match=192. `frames=3` is two color demo
frames plus the color camera frame.

If `detect=0`, the sensor did not answer at 0x36. Check the camera ribbon,
power/mailbox, `camera_auto_detect=1`, the `ov5647.dtbo` overlay and the
GPIO44/45 routing. If `lines` is short or `timedout=1`, the sensor answered
but the CSI path did not deliver a complete frame; collect the status/ista
values and the other camera lines before changing the sensor tables.

## MMU-off alignment note

SparkOS runs with the MMU off, so multi-byte loads from the OV5647 register
tables must be aligned. A label shift once put `ov_oe_table` at an odd address;
`ov_apply` then took an alignment fault at `ldr w9, [x19], #4` right after
`V2 CAMERA detect=1`. The table block now starts with `.align 2`. A sync
exception prints ESR_EL1 / ELR_EL1 / FAR_EL1 / SPSR_EL1 and halts instead of
looping "sync exception".

### 5MP full-resolution output

With `CAMERA_FULL_RES=1`, the full 2592x1944 mode and high-resolution F pixel
layer replace the 640x480 F-zone conversion:

```text
V2 CAMERA detect=1
V2 CAMERA stream=1
V2 CAMERA lines=1944 status=0x... ista=0x... timedout=0 error=0
V2 CAMERA HR nonzero=... matched=0 gaps=5038848 hrFrames=1
V2 done
```

The first frame has no prior 24-bit color history, so `matched=0` and
`gaps=5038848` are expected. See `docs/FULLRES.md` for the layer, sensor mode,
and limitations.

## Conversion selftest

`make test-camera` builds `CAMERA_SELFTEST=1` and runs QEMU `raspi3b` with no
camera hardware. It fills the packed-RAW10 buffer with `i & 0xff`, runs the
color downsample/judge path and the color angle path. The current expected
result is:

```text
V2 CAMERA ANGLE d_raw=2 d_idx=384 cell0=24 frames=4 links=6
V2 CAMERA ANGLE bits=41f00000,41fc0000
V2 CAMERA COLOR r_sum=24552 g_sum=24468 b_sum=24336 first=130,125,119 last=134,129,127 match=192 frames=4 links=6
```

The color selftest checks the RGB sums, first/last pixels, and judges the
color frame twice (second frame match=192). The angle selftest attaches
30.0f (0x41f00000) and 31.5f (0x41fc0000) and recovers both through
`angle_get`. The camera conversion selftest validates packed RAW10 unpacking,
color downsampling, the F-zone color calls and angle accumulation; it does
**not** validate mailbox, I2C, Unicam or the sensor on real hardware.

The boot-time color F-zone demo and NS method selftest also appear:

```text
V2 FRAME frames=2 units=384 match=96 gaps=288 whole=1 frameR=2 ridx=2
NS METHOD select=1 use=1 retire=1
```

`make test-camera-fullres` tests the full-resolution path without hardware:

```text
V2 CAMERA HR SELFTEST first=193,1,0 last=230,229,37 m1=0 g1=5038848 m2=5038848 g2=0 hrFrames=2 rrec=22
```

It runs the 2592x1944 unpack + 2x2 RGB expansion and judges the same synthetic
frame twice; the first pass is all gaps and the second all matches.

## Flashable images

The 640x480 images are in the package root `OS/` directory; all contain the
F-zone build, `camera_auto_detect=1`, `core_freq=250` and
`overlays/ov5647.dtbo`:

```text
SparkOS-Neuro-Symbolic-0.2.4-rpi3-camera-tp1.zip       640x480 test pattern
SparkOS-Neuro-Symbolic-0.2.4-rpi3-camera-live.zip      640x480 live scene
SparkOS-Neuro-Symbolic-0.2.4-rpi3-camera-5mp-tp1.zip   2592x1944 test pattern
SparkOS-Neuro-Symbolic-0.2.4-rpi3-camera-5mp-live.zip  2592x1944 live scene
SparkOS-Neuro-Symbolic-0.2.4-rpi3-camera-5mp-livecount.zip  2592x1944 live frame count
SparkOS-Neuro-Symbolic-0.2.4-rpi3-camera-5mp-livehr.zip     2592x1944 live + HR F
```

Before the 2026-12-22 rebuild, the 5MP test-pattern, livecount and livehr
images were run on a real Pi 3B; the rebuilt images have not been re-run.
The 640x480 and one-shot 5MP live images have not each been separately
verified. The `SparkOS-Neuro-Symbolic-0.2.4-rpi3-sdcard.zip` is the
camera-off image.

## F-zone additions in this pass

`judge_frame_color` persists unit source links for every frame (not only
partially matched frames) in `frame_link_*`: frame raw id, timestamp and the
192 unit raw ids. `frame_link_n` counts the entries. The Python-style string
names (`F_t_cellN`) are still not ported; the unit index is the unit's name.
The frame R record carries `ref = frame raw`, and the whole-A table carries
the frame raw plus its 192 targets, so those source relationships are visible.

Angle/D-zone attachment is implemented as `judge_frame_angle_color`,
`angle_attach` and `angle_get`: they add D-zone raws and D indexes (kind 4)
to the matched unit targets; the numeric tests are in `make test-camera`.
String labels such as `D_30.0` are not ported.

The F-zone color path uses a 576-byte RGB frame and 192 direct 3-byte RGB
pixel units; color frame R records use kind=9 with total=192. The old
grayscale `judge_frame` and camera grayscale downsampler were removed on
2026-12-22. The 640x480 camera path uses color; the 5MP path is separate and
uses the high-resolution pixel layer + R kind=10 described in
`docs/FULLRES.md`. The F zone compares 16x12 blocks, so a per-pixel demosaic
or display path is not required for the 640x480 path.

Still not ported in the F-zone data layer: string unit names and D labels,
prediction, rough levels, general frame sizes/cell counts and whole-A
consumption by methods/groups.


## Structure layer in the 640 path (2026-12-22)

The 640x480 color path now calls `judge_frame_struct` on the same 16x12
`camera_rgb` frame after `judge_frame_color`. The camera selftest therefore
adds two structure frames and shared frame-link rows; expected links are 6.
The 5MP HR path remains color-only: its 1x1 color bitsets are unchanged, and
the structure route for 2592x1944 is intentionally deferred.


## 5MP one-shot structure route (2026-12-22)

The full-res selftest now samples one 2x2 Bayer block per 162x162 cell into a
16x12 RGB structure frame and calls `judge_frame_struct`. The new line is:

```text
V2 CAMERA HR STRUCT units=16 match=0 gaps=16
```

The live `CAMERA_LIVE_HR` loop now runs full V4 `judge_frame_struct` via
`livev4_frame` every frame (A/N/gap/whole/R) using an 80-frame V4 table window
with automatic reset; it reports `V2 CAMERA LIVE HR V4 ...` every 16 frames,
including open gaps, the cumulative +1/closed reward ledger, and the live P4
open flag. The 5MP full-res selftest
covers one-shot `judge_frame_struct` and one full live-V4 frame.
