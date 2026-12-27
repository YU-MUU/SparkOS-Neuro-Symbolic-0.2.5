# F zone (frame) — 0.2.4 color + direction-field structure

Status: 2026-12-22. Implemented in AArch64 assembly and verified in QEMU on
`virt` and `raspi3b`. The F zone now has two layers: direct-color pixel
units and the restored direction-field structure units. The old grayscale
`judge_frame` and camera grayscale downsampler were removed; the direction
encoder is back, computed from color luma rather than a grayscale image.

## What the F zone is

F is the frame (visual) zone in the S F M P H T D R zone map; in the OS it is
zone 1. S is zone 0, R is zone 6 and D (angle) is zone 7.

A 16x12 RGB frame has **192 direct pixel units**. Each unit is the actual
3-byte RGB pixel; A/N comparison therefore sees absolute color. The same
frame is also added to Ard as a 576-byte whole-frame raw. There is no
grayscale or direction-code conversion.

## Structure layer (direction field)

The original V4 F-zone structure encoder is restored in color form:

```text
luma(x,y) = (R + G + B) / 3
gradient  = (p[x+1]-p[x-1], p[y+1]-p[y-1])
code      = 0 if |gx|+|gy| <= 4
            1/3 if x negative/positive
            2/4 if y positive/negative
```

Each 16x12 frame is divided into 16 cells (4x4), each with a 4x3 subgrid of
direction codes, giving 16 units of 12 bytes. A grayscale RGB frame reproduces
the Python `encode_frame` input exactly because its three channels are equal.

```text
encode_units
  x0 = RGB frame (576 bytes)
  x1 = output (192 bytes)

judge_frame_struct
  x0 = RGB frame, w1 = zone, w2 = t
  returns w0 = matched structure units (0..16), x1 = whole-frame raw id
```

`judge_frame_struct` adds the whole frame raw, judges the 16 direction units
with `ard_judge`, writes whole-A for partial matches, frame source links,
an R record kind=11 and an R index. It uses separate `struct_*` buffers and
counters; the shared whole/source-link tables still receive its entries.

The boot demo uses four RGB frames: two with identical luma but different
RGB (16/16 units match); a third changes only the lower luma rows (11 match,
5 new); a fourth changes one cell of the third (15 match, 1 new). The two
partial frames produce two whole-A owner indexes:

```text
V2 STRUCT frames=4 units=64 match=42 gaps=22 whole=2 frameR=4 ridx=4
```

The whole-A entry is also inserted into the multi-target index table with
`MIDX_FLAG_WHOLE` and an owner label; the legacy whole side table remains for
existing readers.

The structure layer is consumed by the C/W layer (`cw.S`), whole bind
(`whole.S`) and object identity (`objid.S`); see `docs/OBJECT.md`. `V2 STRUCT`
is a boot demo after `camera_demo`; the infinite `CAMERA_LIVE`/`CAMERA_LIVE_HR`
loops do not return, so live images do not print this line. The live 5MP HR
layer still uses its color bitsets only.

## Implemented API

```text
judge_frame_color
  x0 = pointer to 16x12 RGB pixels (576 bytes)
  w1 = zone (F is 1)
  w2 = t
  returns w0 = matched units (0..192), x1 = whole-frame raw id (0 on failure)

judge_frame_angle_color
  x0 = pointer to 16x12 RGB pixels (576 bytes)
  w1 = zone, w2 = t, w3 = 32-bit angle bits
  same return as judge_frame_color, then attaches the angle to all 192 units
```

`judge_frame_color`:

1. adds the whole 576-byte frame to Ard in the requested zone;
2. pre-adds each 3-byte RGB unit raw and calls `ard_judge` on it;
3. writes a frame R record (`kind=9`, total=192) and an R index (`idx_kind=3`)
   on the whole-frame raw;
4. if `0 < matched < 192`, writes one whole-A group for all 192 unit raw ids;
5. persists the frame's unit source links (`frame_link_*`);
6. fills `frame_unit_targets` for the angle/D path;
7. increments the frame counters and returns.

## Frame R record and R index

`r_color_frame_rec` writes an 8-byte R raw in zone 6:

```text
byte 0      kind = 9 (color pixel units)
byte 1      matched units
byte 2      total units = 192
byte 3      zero
bytes 4..5  t (halfword)
bytes 6..7  frame raw id (halfword)
```

The R index is an ordinary index with kind 3, target = the whole-frame raw,
timestamp `t`. The generic `r_rec` event layout is:

```text
byte0=kind, byte1=value, bytes2..3=t, bytes4..5=ref (16-bit), bytes6..7=0
```

## Whole-A side table

Python's whole A index carries all unit targets; the OS stores this in a side
table because the main index entry has one target (two for X/U):

```text
whole_n                    entries
whole_frame[i]             frame raw id (16-bit)
whole_match[i]             matched units
whole_total[i]             total units = 192
whole_t[i]                 timestamp (halfword)
whole_targets[i*192]       up to 192 unit raw ids (16-bit)
```

`WHOLE_MAX` is 16. This group is currently data only; the existing method and
group code does not consume it yet.

## Angle / D path

`angle_attach` attaches one D raw and one D index for every unit of the last
judged frame. The D index target is `frame_unit_targets[k]` (the matched raw,
or the unit's own raw for a gap); `idx_raw2` points at the D raw.

`judge_frame_angle_color` is the color wrapper: it calls `judge_frame_color`
and then `angle_attach`. `angle_get` returns the stored angle bits and the D
index count for a target/slot. The QEMU camera selftest checks both angles
(30.0f and 31.5f) on the matched color unit.

## Verified output

The boot-time color frame demo uses two 16x12 RGB frames. Frame A has 192
unique colors; frame B shares 96 and adds 96 new colors:

```text
V2 FRAME frames=2 units=384 match=96 gaps=288 whole=1 frameR=2 ridx=2
```

The 640x480 camera conversion selftest checks color sums, a repeat frame
matching 192/192, and the color angle path:

```text
V2 CAMERA ANGLE d_raw=2 d_idx=384 cell0=24 frames=4 links=6
V2 CAMERA ANGLE bits=41f00000,41fc0000
V2 CAMERA COLOR r_sum=24552 g_sum=24468 b_sum=24336 first=130,125,119 last=134,129,127 match=192 frames=4 links=6
```

## Real hardware status

- 5MP test-pattern capture and the 1x1 HR F layer were verified on a Pi 3B +
  OV5647 Camera Module v1 (2026-12-22).
- 5MP live frame counting at about 15 fps was verified.
- 5MP live + HR F was verified; the HR pass is about 0.11 fps, not 15 fps.
- The 640x480 hardware camera path has not been separately verified on real
  hardware.

The 5MP path is separate: it captures 2592x1944 RAW10 and uses 5,038,848
direct RGB pixel units with 24-bit color bitsets/hit bitmap, not per-pixel
Ard A/N/whole/link rows. See `docs/FULLRES.md`.

## Not ported in this step

```text
string unit names and D labels
prediction checking
rough-level comparison
general frame sizes / cell counts (fixed 16x12 / 192 units)
whole-A group consumption by methods/groups
R labels and the remaining v311/P4 R events
full bilinear demosaic for the 5MP path
color tolerance/quantization for noisy 5MP RGB matching
```

## Historical note

The pre-2026-12-22 OS carried `encode_units` and `judge_frame` as a grayscale
path with frame R kind=8. They were removed with the camera grayscale selftest.
On 2026-12-22 the direction-field encoder was restored as the color-luma
structure layer above, with its own `judge_frame_struct` and R kind=11; it is
not the old grayscale frame path.
