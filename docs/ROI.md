# ROI attention layer (camera, v0)

Status: 2026-12-23. Assembly only; QEMU synthetic selftest. Needs a real
OV5647 camera build for hardware validation.

The global V4 structure layer receives 2592x1944 through a 16x12 structure
frame (roughly 162px per cell).  The ROI layer keeps that fast global path and
adds a coarse attention pass plus a much finer local judgment:

```text
hr_raw16 2592x1944
  -> 64x48 luma grid (40x40 blocks)
  -> choose moving bright block, or brightest block when static
  -> 160x120 ROI (10px cells, 16x12 structure frame)
  -> 16 direct A/N structure-unit judgments
  -> zone-11 ROI root: bbox, center, unit ids, 16x12 RGB crop
```

## Attention selection

- 64x48 luma map, sampled as 2x2 Bayer quads from `hr_raw16`.
- Motion mode (`mode=1`): when the maximum block luma delta is at least 8,
  choose the brightest block among blocks with at least half the maximum
  difference.  This prefers the new white-ball location over the old location
  left in the previous frame.
- Brightness mode (`mode=2`): used for the first/static frame; choose the
  brightest block.
- ROI window is 160x120 around the selected 40x40 block center, clamped to the
  frame.  Each 16x12 ROI cell is 10px, so the ROI structure frame is about 20x
  finer than the global structure frame in each axis.

## ROI judgment

- `roi_sample` samples a 2x2 Bayer quad at each 16x12 cell center into
  `roi_rgb`.
- `roi_judge` encodes the 16 structure units and runs each through the normal
  `ard2_add` + `ard_judge_id` A/N path, using the live frame time.
- The ROI root is a persistent zone-11 raw object with:
  - magic `ROI1`, version, bbox x/y/w/h, center x/y, source dimensions
  - score, mode, frame time, unit count, match/gap counters
  - 16 unit raw ids
  - the 16x12 RGB crop
  - trigger ref and method ref at offsets 704/708
- The root itself gets an A index flag.  All ROI fine structure traces through
  the 16 unit ids to A.

The ROI path deliberately does not create a new `midx` C/W/IS group per frame:
`MIDX_MAX` is 128 and a per-frame group would fill it quickly.  The zone-11
root currently acts as the ROI C/W container (unit ids + crop); wiring a
bounded/rotating ROI group index is the next step.

## Build and test

```text
make BOARD=rpi3 CAMERA_FULL_RES=1 ROI=1 ROI_SELFTEST=1 all
make test-roi
```

Synthetic selftest output:

```text
V2 ROI frame=1 cx=1020 cy=820 w=160 h=120 mode=2 match=7 gap=9 root=438
V2 ROI frame=2 cx=1500 cy=1020 w=160 h=120 mode=1 match=16 gap=0 root=447
```

The live camera build uses:

```text
make BOARD=rpi3 CAMERA=1 CAMERA_FULL_RES=1 CAMERA_LIVE_HR=1 \
     CAMERA_TEST_PATTERN=0 ROI=1 IMAGINE=1 all
```

It calls `roi_live_step` after `livev4_frame` and prints one `V2 ROI` line per
frame:
 
```text
V2 ROI frame=<n> cx=<x> cy=<y> w=160 h=120 mode=<1|2> match=<m> gap=<g> root=<id>
```

## Current limits

1. The attention detector is motion/brightness, not a ping-pong-specific
   detector.  A white wall can dominate in brightness mode; motion mode prefers
   the new bright block.
2. The ROI center is at 40x40-block resolution; the full-res ROI crop is stored
   for later refinement.
3. The ROI fine judgment is 16 structure units at 10px cells, not per-pixel.
4. No ROI C/W/IS midx group per frame yet (capacity); root is the C/W container.
5. No host-side ROI exporter yet; the crop is in the zone-11 raw record.
6. At 15fps the frame period remains 66.7ms; high-speed ball tracking needs a
   higher frame-rate mode and temporal prediction.
