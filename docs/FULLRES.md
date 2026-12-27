# OV5647 5MP full-resolution path

Status: 2026-12-22.  On a real Pi 3B with an OV5647 Camera Module v1, the
pre-rebuild 2592x1944 test-pattern image completed a capture and the high-resolution F
layer processed all 5,038,848 pixels.  Actual serial output:

```text
V2 CAMERA lines=1943 status=0x0008c003 ista=0x00000005 timedout=0 error=0
V2 CAMERA HR nonzero=1787 last=1785 matched=0 gaps=5038848 hrFrames=1
```

`lines=1943` is the line-write-pointer count one behind at frame end; the
`last=1785` non-zero byte count confirms that the last 3264-byte line holds
real data.  `matched=0/gaps=5038848` is the expected first-frame result (no
previous color history).  The 640x480 camera images and the live 5MP image
have not each been separately hardware-verified, and exact RGB colors have
not been checked visually (no display).

## What "all 5MP" means here

The OV5647 frame is 2592x1944 = **5,038,848 pixels**.  The existing 192-unit
color F zone is a 16x12 block comparison; it remains the path for A/N,
whole-A, unit source links and angle attachment.  The 5MP path is a separate
high-resolution pixel layer:

```text
OV5647 2592x1944 packed RAW10 (stride 3264, 6,345,216 bytes)
  -> hr_unpack_raw10      16-bit samples (10,077,696 bytes)
  -> hr_demosaic_2x2      2592x1944 RGB (15,116,544 bytes)
  -> hr_process_rgb       5,038,848 direct RGB pixel units
```

`hr_demosaic_2x2` is a 2x2 Bayer nearest expansion: B at even/even,
G1 at even/odd, G2 at odd/even, R at odd/odd; both pixels of an even row get
G1 and both pixels of an odd row get G2.  It preserves per-pixel G and the
2x2 R/B; it is not a bilinear demosaic.

## High-resolution F pixel layer

Each RGB pixel is a 3-byte unit.  Because a per-pixel Ard raw + A/N index row
would be millions of rows and O(n^2) in the current content-addressed store,
the high-resolution layer instead uses:

```text
hr_seen      2,097,152 bytes   1 bit per 24-bit RGB value seen in prior frames
hr_current   2,097,152 bytes   current-frame bitset
hr_hits        629,856 bytes   one bit per pixel, matched pixels of last frame
```

`hr_process_rgb` scans all 5,038,848 pixels.  A pixel matches when its exact
24-bit RGB value was present in an earlier frame; otherwise it is a gap.  At
frame end `seen |= current`, `current = 0`, and the per-frame counters are
updated.  An identical second frame therefore produces 5,038,848 matches and
0 gaps.

This path deliberately does **not** create per-pixel Ard raws, A/N indexes,
whole-A target lists or unit source-link rows.  It records frame-level
matched/gap counts, the per-pixel hit bitmap, and an R record (kind=10):

```text
byte 0      kind = 10
byte 1      flags = 1
bytes 2..4  matched (24-bit little-endian)
bytes 5..7  total (24-bit little-endian)
bytes 8..9  t
bytes 10..15 zero
```

The 192-unit color F zone is still the complete A/N/whole-A/source-link/angle
path.  The high-resolution layer is for "can Spark see all pixels and compare
their color"; it is not a drop-in replacement for the unit tables.

## Sensor mode and memory

The full-resolution register table is `ov5647_2592x1944_10bpp` from the Linux
`drivers/media/i2c/ov5647.c` driver (full FOV, SBGGR10, 2 lanes): pixel rate
87.5 MHz, HTS 2844, VTS 0x7b0, about 15 fps.  Its 86 entries are now encoded
as 8-digit `(reg << 16) | value` words and checked equal to the Linux table;
an earlier build accidentally emitted 6-digit words, so `ov_apply` wrote
wrong registers (I2C still ACKed, hence `stream=1` but no frames).  The Linux mode table leaves
MIPI_CTRL00 (0x4800) at 0x24; stream-on then uses 0x34 (bus idle +
clock-lane gate + line sync) for the clock-noncontinuous module.  Without
that final 0x34 the receiver only saw the clock lane (STA=CS, lines=0).
Linux bcm2835-unicam also sets the CSI "lp" clock to 100 MHz and requires
VPU >= 250 MHz; SparkOS now uses a 2.5 divider from the 250 MHz plld_per
(0x2800) and `core_freq=250` + `core_freq_min=250`.
The image-buffer latch (ICTL.LIP) is now done in `unicam_arm` after CPE and
before the sensor starts streaming, matching Linux.  Previously it was done
in `unicam_wait` after the `stream=1` serial print; that started a frame
mid-stream and produced 1853 of 1944 lines on the real Pi.  With that fixed
the first frame reported 1943/1944 and error=0; the CSI-2 frame-end packet
can set while the last line is still draining, and the receiver keeps
cycling frames into the same buffer.  `unicam_wait` now discards the first
frame, waits 100 us, re-latches LIP at the first frame end, captures the
second steady-state frame, waits 100 us again, then stops Unicam (`CPE=0`)
so later frames cannot overwrite the buffer during printing/conversion.
The full-res acceptance allows 1943 lines (the line write pointer is one
behind at PI0); the HR output also prints `last=<nonzero bytes in line 1943>`
to show whether that line has real data.
The Unicam line stride is 3240 data bytes rounded up to the 32-byte
alignment, i.e. 3264 bytes; the packed frame buffer is 6,345,216 bytes.  The
high-resolution layer adds about 30 MB of BSS (raw16 + RGB + bitsets + hit
bitmap), for roughly 36 MB including the camera capture buffer.

The image still uses `camera_auto_detect=1`, `core_freq=250`,
`core_freq_min=250` and `overlays/ov5647.dtbo`.

## Build and test

```bash
make BOARD=rpi3 CAMERA=1 CAMERA_FULL_RES=1 all
make test-camera-fullres
```

Build outputs are separate:

```text
build/rpi3-camera-tp1-st0-fr1   full-res hardware, sensor test pattern
build/rpi3-camera-tp0-st0-fr1   full-res hardware, live scene
build/rpi3-camera-tp1-st1-fr1   QEMU full-res synthetic selftest
```

`make test-camera-fullres` fills the packed buffer with `i & 0xff`, expands
the full 2592x1944 RGB frame, and judges the same frame twice.  Expected:

```text
V2 CAMERA HR SELFTEST first=193,1,0 last=230,229,37 m1=0 g1=5038848 m2=5038848 g2=0 hrFrames=2 rrec=22
```

The first/last RGB values were checked against a Python model of the 2x2
expansion.  The test does **not** touch OV5647/Unicam hardware.

Expected first real-hardware 5MP capture:

```text
V2 CAMERA detect=1
V2 CAMERA stream=1
V2 CAMERA lines=1944 (or 1943) status=0x... ista=0x... timedout=0 error=0
V2 CAMERA HR nonzero=... last=... matched=0 gaps=5038848 hrFrames=1
V2 done
```

## Continuous live frame counter (`CAMERA_LIVE=1`)

`make BOARD=rpi3 CAMERA=1 CAMERA_FULL_RES=1 CAMERA_TEST_PATTERN=0 CAMERA_LIVE=1`
builds `build/rpi3-camera-...-fr1-live1`.  It keeps the 2592x1944 live mode
and writes VTS=2050 (87.5 MHz / (2844 * 2050) = 15.008 fps).  After one
discarded warm-up frame it counts CSI-2 frame-end packets forever, with no
time limit, and prints one short line per frame:

```text
V2 CAMERA LIVE frame=1 t_ms=66
V2 CAMERA LIVE frame=2 t_ms=133
...
```

`t_ms` is elapsed milliseconds since the first counted frame.  The loop stops
only on a receiver error or 500 ms frame timeout, printing
`V2 CAMERA LIVE stop frames=N`.  This build intentionally does **not** run the
5MP HR F layer for every frame: that layer is much slower than 15 fps and was
validated separately on a single captured frame.  The SD image is
`SparkOS-Neuro-Symbolic-0.2.4-rpi3-camera-5mp-livecount.zip`.  Real Pi 3B
result (2026-12-22): frame 1 `t_ms=63`, frame 2 `t_ms=130`, ..., frame 15
`t_ms=996`, frame 23 `t_ms=1529`; average interval 1466/22 = 66.6 ms, i.e.
about 15.0 fps, matching the VTS=2050 calculation.  The counter runs without
a time limit as intended.

## Live 5MP + HR F (`CAMERA_LIVE_HR=1`)

`make BOARD=rpi3 CAMERA=1 CAMERA_FULL_RES=1 CAMERA_TEST_PATTERN=0
CAMERA_LIVE_HR=1` builds `build/rpi3-camera-...-fr1-livehr1`.  It connects
the 1x1 5,038,848-pixel HR F layer to the live sensor: capture one full
frame, run the HR pass, print, then resume the receiver for the next frame.
There is no time limit.  Because the HR pass scans 5M pixels, the processed
frame rate is below the camera's 15 fps; each line reports actual `t_ms`.
The first frame still has `matched=0/gaps=5038848`.

The F-zone frame demo is color in this build (the grayscale path was removed
on 2026-12-22). The SD image is
`SparkOS-Neuro-Symbolic-0.2.4-rpi3-camera-5mp-livehr.zip`.

Real Pi 3B result (2026-12-22) for the pre-rebuild image; the rebuilt image
has not been re-run on hardware:

```text
V2 CAMERA LIVE HR frame=1 t_ms=123
V2 CAMERA HR nonzero=3231 last=3234 matched=0 gaps=5038848 hrFrames=1
V2 CAMERA LIVE HR frame=2 t_ms=8519
V2 CAMERA HR nonzero=3239 last=3240 matched=194520 gaps=4844328 hrFrames=2
V2 CAMERA LIVE HR frame=3 t_ms=16981
V2 CAMERA HR nonzero=3236 last=3240 matched=4557614 gaps=481234 hrFrames=3
V2 CAMERA LIVE HR frame=4 t_ms=26309
```

`t_ms` is the time at the **start** of that frame's HR pass, so the gap to
the next `LIVE HR` line is the HR processing time: about 8.4 s, 8.5 s and
9.3 s for the first three frames (roughly 0.11 fps).  The sensor still runs
at 15 fps, but the 1x1 full-pixel HR pass is the bottleneck.  The first frame
is all gaps; by frame 3 most of the 5,038,848 pixels match.

The first frame has no previous color history, so all 5,038,848 pixels are
gaps; that is expected.  Real-Pi validation, a full bilinear demosaic, AWB /
gamma, display and continuous high-resolution frames are not implemented.
Exact 24-bit RGB matching is deliberately strict and is sensitive to sensor
noise, exposure and white-balance changes; real camera frames may therefore
produce few exact matches.  A tolerance/quantized color signature would be a
separate design choice.

## 2026-12-22 performance pass

The old 0.11 fps measurement was taken with the MMU off and a byte-at-a-time
HR implementation.  The current source adds:

- rpi3 identity-mapped MMU plus D/I caches (0x0-0x3C000000 Normal WB WA,
  0x3C000000-0x40000000 Device, 0x40000000-0x80000000 Device; caches are
  invalidated by set/way before the uncached BSS clear).  DMA buffers are
  cleaned/invalidated by the existing camera helpers.
- `hr_process_raw16`: matches the two equal-colour pixels of each 2x2 Bayer
  row pair together, writes one hit byte per 8 pixels, does not touch
  `hr_current` for already-seen colours, and skips the 2 MiB merge when the
  frame introduced no new colour.
- 64-bit `hr_merge_bitsets`; 32-bit-packed RAW16 stores in the unpack loop.
- The live path no longer writes or reads the 15 MB RGB frame
  (`hr_rgb` remains for the synthetic self-test first/last print).
- Exact unchanged-RAW10-frame fast path: compare the captured raw buffer with
  the previous raw buffer; if byte-identical, every pixel matches the
  previous frame's seen set, so the hit bitmap is filled and counters updated
  without the 5M-pixel scan.  Changed frames use the normal matcher.
- `CAMERA_LIVE_HR` double buffers the packed RAW10 capture: after a frame-end
  event it switches the Unicam buffer to the alternate buffer while the CPU
  processes the completed one.  Only the initial warm-up frame is discarded;
  subsequent iterations do not discard a frame.  If processing takes longer
  than a frame, frames may be skipped, but the loop does not use a partially
  overwritten buffer.

`make test-camera-fullres` passes with the new matcher and the fast-path
self-check:

```text
V2 CAMERA HR SELFTEST first=193,1,0 last=230,229,37 m1=0 g1=5038848 m2=5038848 g2=0 hrFrames=2 rrec=22
V2 CAMERA HR FAST same=1 diff=0 identical=5038848
```

Real Pi 3B result (2026-12-22) after the double-buffer change: with the camera
being moved and `matched=5038848 gaps=0`, frames 8-21 reported
`t_ms=597,663,730,796,863,930,996,1063,1130,1196,1263,1329,1396,1463`.
13 intervals cover 866 ms, i.e. 66.62 ms/frame, about **15.01 fps**, matching
the VTS=2050 sensor rate of 15.008 fps.  The unchanged-frame fast path was not
needed for that rate; the general matcher plus the two-buffer overlap kept up.
If HR processing exceeds one 66.6 ms frame, the loop skips to the next full
frame rather than exposing a partial buffer, so changed scenes can still drop
below 15 fps.


## One-shot 5MP structure route (2026-12-22)

`hr_structure_sample` samples nearest 2x2 Bayer blocks from `hr_raw16` at
162-pixel spacing into a 16x12 RGB frame and calls `judge_frame_struct`.
The full-res selftest prints `V2 CAMERA HR STRUCT units=16 match=0 gaps=16`.
The live HR loop invokes the full V4 structure path via `livev4_frame` on
every frame (A/N/gap/whole/R; 80-frame table window with reset) and prints
`V2 CAMERA LIVE HR V4 ...` every 16 frames. The full-res selftest repeats one
identical structure frame and reports
`V2 CAMERA LIVE HR V4 frame=2 match=16 A=16 U=16 gap=16 closed=16 open=0 whole=0 R=2 reward=128 p4=0`:
16 gaps opened on frame 1 and closed on frame 2, +1 each; reward is cumulative
from the boot demos. Live P4 is open when structure kind changes while the
whole center stays the same. The dedicated selftest reports
`V2 CAMERA LIVE P4 selftest open=1 close=1 reward=129`.
