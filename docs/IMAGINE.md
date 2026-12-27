# Imagine engine v0 (I-zone foundation)

Status: 2026-12-23. Assembly only; QEMU-verified; camera-live build path
integrated as a boot-time pass (`IMAGINE=1`). It is a deterministic gap-driven
composition, not a general search or a camera-content imagination engine yet.

Current pipeline:

```text
A color raws
  -> C/W palette group
  -> 8 coverage gaps opened on used A colors
  -> I image root + I tiles (every pixel stores an A raw id)
     candidate loop prefers colors with an open gap, closes via ordinary
     A/N gap-close +1, then writes the I record
  -> group-level IS/ISNT multi-target indexes
  -> explicit reason edges (supports/refutes/grounds) with in-RAM forward and
     reverse lookup
  -> task completion +1
  -> marker prevents duplicate rebuild on later boots
  -> persistent I-zone records and host-side PPM export
```

## Naming used in this module

The new ontology is used locally in `kernel/spark/imagine.S`:

```text
A    = raw affirmation / ground
IS   = affirmed multi-target group (old A index, midx kind 0)
ISNT = negated multi-target group (old N index, midx kind 1)
C/W  = composition / whole material groups
I    = imagined image object, stored in zone 9
```

Existing 0.2.4 files and the 0.2.4 on-disk format are not globally renamed.

## Image schema

Image: 32x32 RGB, 4x4 tiles of 8x8 pixels. Every pixel stores a 32-bit A raw
id of a 3-byte RGB A record.

Raw-store zone 9 = I.

I root payload length 104:

```text
+0   magic "IMAG"                4 bytes
+4   version = 1                 u32
+8   width = 32                  u32
+12  height = 32                 u32
+16  tile_size = 8               u32
+20  tile_count = 16             u32
+24  C group raw id              u32
+28  W group raw id              u32
+32  palette_count = 9           u32
+36  reserved
+40  tile ids[tile_count]        u32
```

I tile payload length 268:

```text
+0   magic "TILE"                4 bytes
+4   tile_size = 8               u32
+8   tile_index (0..15)          u32
+12  64 x A raw color id         u32
```

The 9 A colors are 3-byte RGB records in visual zone 1. Colors 0..7 are used;
color 8 is gray and is not used by the image, so the ISNT group can refer to an
existing color object.

## Groups and indexes

- C group: multi-target group over the 9 A color raws.
- W group: same members, ref points at C.
- Each used palette color has an IS group over its two tile raws
  (`ref` = A color raw id) and an A -> IS grounding edge.
- The I root has an IS group whose `ref` is the W group.
- One ISNT group targets all 16 tile raws; its `ref` is the unused gray A color.
- All targets are existing I tile raws; no ISNT points at an empty object.

The group representation uses the existing `midx_add` owner/from table
(`kind 0 = IS`, `kind 1 = ISNT`, `kind 2 = C`, `kind 3 = W`, `ref` = reference
id). The explicit reason-edge records are stored in zone 10 and also maintained
in RAM with both forward (`reason -> targets`) and reverse (`target -> reasons`)
lookup. Current demo produces 57 edges; the first IS group has 3 forward targets and tile 0 has 3 reverse reasons.

`imagine_demo` opens eight coverage gaps on the used A colors. The candidate
loop picks the first color with an open gap and fewer than two uses; using that
color twice closes the gap through the ordinary `ard_judge` path with a new
observation time. A subsequent boot finds the `IMAGINE1` marker in zone 9 and
does not rebuild the image/task/gap set.

## Task/reward hook

A task with id `0xA1` expects the image magic `"IMAG"`. Completion adds the
normal task reward (+1) and an R record. The eight color gaps give eight ordinary
gap-close rewards; this is the current reward-driven candidate loop.
The base image is consistent, but the demo intentionally exercises the P4
two-claim path: an alternative "tile 0 is color 1" IS claim is added next to
the valid "tile 0 is color 0" IS claim, a P4 problem is opened (-1), the
alternative claim is denied by an ISNT group and the problem is closed (+2).
The denied candidate remains as an object; no object is deleted.  The output
records `p4=1`.

The edge table exposes:

```text
im_edge_targets_for_reason(reason -> targets)
im_edge_reasons_for_target(target -> reasons)
```

and the demo verifies `fwd=3 rev=3` for the first IS group and tile 0.

## Export

`tools/imagine_export.py` reads the raw store from a full disk image, finds the
I root and tiles, resolves each pixel's A color, and writes a P6 PPM. It does
not choose pixels or modify the store.

```text
PYTHON=python3
$PYTHON tools/imagine_export.py build/rpi3-im1/imagine-test.img imagine.ppm
```

## Build and test

```text
make BOARD=rpi3 IMAGINE=1 all
make test-imagine        # needs Python 3; set PYTHON if not on PATH
```

Current boot line (root/tile ids can differ on a pre-populated store):

```text
V2 IMAGINE root=46 w=11 c=10 tiles=16 is=10 isnt=2 task=1 gaps=8 edges=57 fwd=3 rev=3 p4=1
```

QEMU disk test:

```text
V2 IMAGINE EXPORT root=46 width=32 height=32 tile=8 tiles=16 c=10 w=11 palette=9 is=10 isnt=2 edges=57 raw_count=108
PPM SHA256 FC637C7788F7CAED1DEDD1D2973C808A1A2B5334E1B2DC87CE52BC837594A07E
```

## Known gaps (explicit, not hidden)

1. The image content is a fixed 32x32 palette tile pattern. The gap-driven
   candidate loop is real, but there is no general image-task search yet.
2. IS/ISNT is group-level, not per-pixel; pixel values are still chosen and
   stored per pixel.
3. The reason-edge table is explicit and bidirectional in RAM; edge records are
   persisted in zone 10 and the marker/root labels load the complete edge
   list back into RAM on a later boot (`V2 IMAGINE loaded edges=57`).
4. No direct file export from the kernel; the host tool serializes the I zone.
5. Camera build integration is a boot-time Imagine pass before the camera
   starts; the image is not yet derived from live camera frames.
6. P4 is exercised by a candidate conflict in the demo.  The denied alternate
   IS claim remains in the store as an object (it is not deleted).
7. A/IS/ISNT global renaming of the existing 0.2.4 codebase is deferred.

## Method integration

METHODS=1 routes the boot Imagine call through mchain_demo (M-zone
behavior chain) instead of a direct call; see docs/METHOD.md.

## Next (beyond this base image)

1. Replace the fixed palette tile task with a general image-task specification
   over C/W/A, without becoming a painter or diffusion pipeline.
2. Make the I palette/tiles select from live camera/whole A data rather than a
   fixed 32x32 palette grid.
3. Introduce per-pixel IS/ISNT judgments (currently group-level).
4. Migrate old `Ard`/`A`/`N` names to the new naming as compatible aliases.
