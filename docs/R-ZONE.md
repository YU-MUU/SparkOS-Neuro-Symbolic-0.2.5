# R zone audit and port status (0.2.4)

## What R is

R (zone 6) is the record zone: each event is stored as a byte record in Ard,
with its own timestamp and one `r_rec` entry. It is not an A/N judgment unit.

Record layout (8 bytes):

```text
byte 0      kind
byte 1      value
bytes 2..3  t (halfword)
bytes 4..5  ref (halfword raw id)
bytes 6..7  zero
```

`r_rec` now zeroes all eight bytes before filling the fields. The 16-bit
reference is needed because the 192-pixel color F-zone path can push raw ids
past 255.

`r_rec` count is printed as `V2 R recs=N`.

## R event codes

```text
1, 2  existing judge-demo records in main.S (kept unchanged)
3     task completion            (task.S, +1)
4     neural hypothesis          (NS)
5     method learned             (NS)
6     method used                (NS)
7     method retired             (NS)
9     color frame record         (F-zone judge_frame_color, RGB pixel units)
10    high-res frame record      (fullres.S, 5MP pixel layer, 16 bytes)
11    structure frame record     (F-zone judge_frame_struct, direction field)
12    object P4 conflict         (objid.S, value=identity_decide result)
13    v311 claim                 (v311.S, value=number of claims)
14    v311 reaffirm              (v311.S, value=1)
15    v311 refused reason        (v311.S, value=1)
16    v311 cycle                 (v311.S, value=1)
17    object nested label test   (objid.S, ref=structure C frame)
```

Kind=5/6/7 are the NS method events. Kind=5 value is the predicted-event code
(1=resolution, 2=contradiction, 3=None); kind=6 value is the actual V4 delta;
kind=7 records retirement after a method use without +2. The old gray frame
kind=8 was removed with the grayscale F path on 2026-12-22.

For kind=9 the frame payload is `kind, matched, total, 0, t, frame raw` with
total=192 color pixel units (576-byte frame raw). Kind=11 uses the same 8-byte
payload with total=16 direction-field units; the structure judge is
`judge_frame_struct`. The F-zone R index is an ordinary index entry of kind 3
on the frame raw. See `docs/F-ZONE.md`.

Kind=10 is the high-resolution 5MP frame record written by `fullres.S`; it is
16 bytes: `kind=10, flags=1, matched(24), total(24), t(16), 6 zero`. It has
no per-pixel Ard raw and no R index; the high-resolution layer keeps the
per-pixel hit bitmap and counts in its own BSS. See `docs/FULLRES.md`.

Hypothesis/method events are written with `r_rec` while the NS episode runs.
An earlier note said immediate writes shifted the Ard raw-id order and changed
the episode; the actual root cause was an ABI bug: `ard_judge` used w23/w24
without preserving them, so `ns_run`'s next-cell position became the newly
added raw id. With the old deferred log the observation raw ids happened to be
2..8, and `NS GRID reached=1 steps=7` was a raw-id coincidence, not navigation.
The registers are now preserved; direct R writes are covered by `make test`.

## Ported from Python V4

```text
R record per hypothesis
R record per method learned / used / retired
R record for each verified task completion
R records are indexable at most once (idx_add guard, Python Ard.add_index)
Ard record capacity raised from 32 to 64 (and to 128 for the F-zone path)
V2 R recs=N output
F-zone color frame R record (kind=9) and R index (kind=3) for the 16x12 path
```

Current output (2026-12-22), before the F-zone postlude:

```text
V2 R recs=19
```

That is 3 judge-demo records + 1 task record + 4 hypothesis records + 4
method-learned records + the 3-record NS method selftest (two method_used and
one method_retired). The F-zone color demo runs after that line and adds two
frame records; the new output line reports them as `frameR=2`. The v311 demo adds four kind=13..16 records before the `V2 R recs` line. The
later `V2 STRUCT` demo adds four R kind=11 records and the object identity
demo adds one R kind=12 conflict record; like the color frame records they
are outside the earlier `V2 R recs` prefix. R payload labels can be derived with
`raw_label` (FNV-1a of the record bytes); the object demo reports its kind=12
label as `rlabel=846349946`.

## Still not ported

```text
R labels / label_of / label_index (Python Record.set_label)
R record for v311 negate / negate_refused / reaffirm / cycle
R record for P4 contradiction / resolution and problem events
R record note strings (the OS payload is fixed 8 bytes)
F-zone unit names/source links, angle records, prediction and rough levels
F-zone general frame sizes (the color judge is 16x12 / 192 units only)
```

These are listed rather than silently approximated. The OS is still a minimal
bare-metal demonstration, not a complete port of the Python V4 record layer.


## Real hardware status

The pre-fix 0.2.4 build was run on the Pi 3B on 2026-12-18 and printed:

```text
V2 R recs=6
V2 done
```

The R-zone additions were hardware-verified on that same one Pi 3B with the
pre-fix build. The 2026-12-21 fixed image (direct R writes, raw-id register
fix, `prob_close` +2) was run on the same Pi 3B on 2026-12-21 and printed
`V2 R recs=8`. Single Pi 3B V1.2 only. The 5MP camera and color F-zone paths
were hardware-verified on 2026-12-22, but the 2026-12-22 NS-method/gray-removal
build has only been QEMU-tested. 0.2.4 is not released yet; publication waits
for the robot body.
