# Object layer: indexes, whole-A, C/W, identity

Status: 2026-12-22. Assembly only, QEMU-verified. No LLM, weights, gradients,
training, confidence, thresholds, or cumulative score decide a judgment.

## 1. Multi-target index

`kernel/spark/midx.S` adds an OS-native owner/from table:

```text
midx_n
midx_kind     A/N/C/W/U/X
midx_flags    bit0 = whole-A
midx_ref      32-bit name/frame reference
midx_label    FNV-1a owner label
midx_t
midx_off, midx_ntarget
midx_targets  16-bit one-based raw ids
```

`midx_add(kind, ref, targets, n, t, flags)` creates an owner over arbitrary
from-raws. `midx_label` hashes kind, flags, ref and every target payload with
`0x1f` separators. Raw targets remain in Ard; matching never moves them.
The old `whole_*` side table is retained for compatibility, but every
`whole_add` also creates a real multi-target A index with `MIDX_FLAG_WHOLE`.

## 2. Whole-A and structure partial match

`judge_frame_struct` adds the whole frame raw, judges 16 direction units,
writes links/R kind=11, and on a partial match creates whole-A over all unit
raws. The structure demo now has four frames:

```text
V2 STRUCT frames=4 units=64 match=42 gaps=22 whole=2 frameR=4 ridx=4
V2 GEN same=1
V2 GEN8 same=1
```

Frames A/B have identical luma; C changes lower rows; D changes one cell of C.
C and D are partial, so two whole-A owner indexes exist.

## 3. C/W consumption

`kernel/spark/cw.S` scans whole-A structure indexes (flags WHOLE, 16 targets)
and compares their unique unit payload sets by Jaccard ratio. C is the best
matching set (ties included, minimum frame id creates it once); W is the same
member set. Boot result:

```text
V2 CW groups=1 wholes=1 methods=2 wlabel=86765274
```

Two M-zone method raws are linked to C/D object members; the C group's method
list is derived through those M mappings. This is the object-level method
source, separate from NS method semantics.

## 4. Whole bind

`kernel/spark/whole.S` binds the last structure frame. A nonzero direction code
is a bound pixel (no appearance threshold). Output:

```text
V2 WHOLE area=140 bbox=1,1,14,10 center=7,5 label=W140
V2 LEVELS l4nonzero=24 l1nonzero=11 l1first=2
V2 PRED hits=324 total=576
```

`label=W<area>` is the self-formed label from Python's `Whole.bind` pattern;
box/area/center are integers (no float).

## 5. Same kind / same individual / P4

`kernel/spark/objid.S` compares saved A/B and C/D structure-unit arrays:

- A/B structure bytes equal -> kind=1
- C/D structure bytes differ -> kind=0
- C/D whole-bind centers equal -> trajectory=1
- `identity_decide` then reports P4 conflict=3

```text
V2 OBJECT kindAB=1 kindCD=0 indCD=1 conflict=3 multi=3 rlabel=846349946 nested=2593255457
```

The conflict is written as R kind=12 (value=3, t=114). `multi=3` uses the
synthetic audio channel flag; the touch flag is also present in the decision
input. The r/label is FNV over the 8-byte R record, matching the R-label path.

## 6. Action/readback probe

The existing `probe.S` actuator/sensor-pattern chain is exercised after the
object layer:

```text
V2 ACTION moveOther=1 blocked=0
```

This is a software action/readback check. `pca9685.S` provides a direct
BSC1/I2C1 PCA9685 API (`pca9685_init`, `pca9685_set_servo`) for channels 0-15
and angles 0-180. With `make ... PCA9685=1`, the actuator table gets a
`pca9685` entry: command low byte = channel, high byte = angle (e.g.
`0x5A01` = channel 1, 90 degrees). It has not been run on hardware.
Microphone and touch drivers are still hardware work; this is not a physical
object-binding claim.

## 7. Known gaps

- Owner compression includes W→C and R-record→referenced-raw label nesting
  (one level each); the general recursive record/index label graph is still
  not fully ported.
- R labels use the persistent `r_labels` BSS cache; R records with a nonzero
  ref nest that referenced raw label. The object P4 record reports kind=12
  and a kind=17 nested example.
- C/W currently consumes 16-unit structure whole-A only; color 192-unit and
  5MP layers are not C/W inputs.
- The 640x480 camera path calls `judge_frame_struct`. The 5MP one-shot path
  samples nearest 2x2 Bayer blocks into 16x12 RGB and calls the structure
  judge (`V2 CAMERA HR STRUCT ...`). The live HR loop now calls the full `judge_frame_struct` every frame via
  `livev4_frame`: real A/N matching, gap open/close, whole-A, R kind=11 and
  index counters, with a status line every 16 frames
  (`V2 CAMERA LIVE HR V4 ...`). The line reports `gap`, `closed`, `open`
  (`gap-closed`), `reward` (cumulative; +1 per closed gap), and `p4`
  (whether a live P4 contradiction is open). The selftest repeats the same
  structure frame: 16 gaps open then close, `reward=128` (the reward is now
  cumulative from the boot demos), with `p4=0`; the dedicated P4 selftest
  reports `V2 CAMERA LIVE P4 selftest open=1 close=1 reward=129`. The V4 tables are
  resized for an 80-frame window and reset at the window boundary so live
  video cannot exhaust fixed tables.
- Reward rule: gap open 0, gap close +1, P4 contradiction open -1, P4
  contradiction close +2; P1/P2 close remains +2 (problem resolution). See
  `docs/REWARD.md`. Prediction is a per-position transition candidate-set predictor
  (`predict.S`); it does not yet include spatial context/mb in the key.
  Rough levels 16/4/1 exist in `levels.S` (`V2 LEVELS ...`).
  `structgen.S` supports general frame sizes up to 4096 pixels with fixed
  16 cells; `V2 GEN`/`V2 GEN8` check it against the fixed encoder and a
  Python-computed 8x8 expected frame.
