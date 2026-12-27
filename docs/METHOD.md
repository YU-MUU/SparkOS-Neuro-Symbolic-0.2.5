# Method behavior layer (M zone actions)

Status: 2026-12-23. Executable method chain v0; QEMU selftest. Needs real
camera validation of the live boot path.

This is the first executable method/behavior layer.  It is separate from the
older static `m_*` method demo in `judge.S` and from the NS grid method chain.

## M-zone behavior record

M zone (zone 2) now carries executable behavior records, not only the old
`m1`/`m2` string demo records:

```text
+0   magic "BEH1"             4
+4   version = 1              4
+8   action                   4   1=INSPECT_ROI, 2=IMAGINE
+12  trigger_kind             4   1=P4, 2=gap
+16  trigger_ref              4   P4 id / gap raw id
+20  ROI x                    4
+24  ROI y                    4
+28  ROI w = 160              4
+32  ROI h = 120              4
+36  method_id                4
+40  target_ref               4
+44  precondition mask        4
+48  t                        4
```

`mchain_beh_create` writes the record through `ard2_add` in zone 2 and returns
the M raw id.  `mchain_chain_build` selects a behavior from the trigger:

```text
trigger_kind = P4   -> INSPECT_ROI   (ROI behavior, method 1)
trigger_kind = gap  -> IMAGINE       (Imagine behavior, method 2)
```

The RAM method chain is a short list of M raw ids (`mchain_chain_ids`).

## Execution

- `INSPECT_ROI`: `roi_set_region`, `roi_set_trigger`, `roi_sample`,
  `roi_judge`; the zone-11 ROI root carries the trigger/method references at
  offsets 704/708.  For P4 the action then runs **claim-vs-claim**:
  `mclaim_compare(claimA, claimB)` scores both 192-byte structure claims
  against the current ROI fine units; winner 1=A, 2=B, 0=tie.  The P4 problem
  is closed only when there is a winner.  `match/gap` remain A/N reuse
  counters and are not the evidence predicate.
- `IMAGINE`: calls the existing Imagine builder.  On success, a gap trigger is
  closed by `mchain_close_gap` (existing gap flag + the normal +1 reward).
- Every behavior result is written as an R record (kind 6 success / kind 7
  failure) and counted in `mchain_success` / `mchain_fail`.

## Learned ROI templates

`tpl.S` adds a small learned-template store in zone 12:

- Each learned template is its own zone-12 record with a 32-bit label
  (FNV-1a of the 192-byte structure), a 16-byte semantic name, observation
  count, success/fail counters, retired flag, support raw id (the ROI root),
  and a 192-byte prototype.
- Up to 32 template records are referenced by an index table; a fixed
  `TPLINK1` marker's label points at the latest table.  The table is loaded on
  boot (`tpl_init`).
- `tpl_learn(label, support, evidence, name)` creates a slot or updates the
  prototype with an integer running average.  The current templates and table
  are re-written and the marker label updated.  A retired slot is preferred
  for eviction; otherwise the least-observed slot of a full table is
  replaced.
- A template is usable after `TPL_CONF_MIN=2` observations, only while not
  retired, and while `2*success - fail >= 2`.  Ties call `tpl_penalize` for
  both labels; two failures with failures >= successes retire the slot.
- A retired slot is preferred for eviction; otherwise the least-observed slot
  is replaced.
- `mclaim_use_learned` replaces claim A/B with learned prototypes when labels
  match; otherwise the raw ROI templates are used.
- After a winning P4, `mclaim_learn_winner` folds the ROI evidence into the
  winning label.  `tpl_print` reports `V2 TPL n=<slots> eligible=<n>` and one
  per-slot line with name/label/count/success/fail/retired/eligible.
- Support references are stored in each template entry; the table also emits
  support edges when the shared edge table is available.

Current QEMU method demo adds:

```text
V2 TPL n=1 eligible=0
V2 TPL slot=0 name=TARGET label=... count=1 success=1 fail=0 retired=0 eligible=0
```

The second boot on the same card reloads it and can become `eligible=1`
(`count=2 ... eligible=1`); the same label is updated, not duplicated.

A second boot reloads the table and keeps `n=1` (the same label is updated, not
duplicated).


## SparkOS PCA9685 vertical servo integration (2026-12-27)

Build with `PCA9685=1` in addition to the live/ROI/METHODS flags.  The only
servo currently wired is the vertical MG90S on PCA9685 channel 0:

- boot: `main.S` sets channel 0 to 90 degrees;
- P4 method: four vertical M delta actions (-10/-5/+5/+10) are created with
  internal trigger kind 3.  The current vertical angle is M state, starts at
  90, and is updated as `clamp(current + delta, 80, 100)`.  `mservo_select`
  chooses the **highest M score only** (table order breaks exact ties); no
  claim-margin, trial bonus, or avoid-previous heuristic is used.  Deltas that
  cannot move at the 80/100 clamp are skipped.
- The previous angle action is credited on the next P4 with the **actual R
  reward delta** (`rew_total - mz_rew_before`) through `mz_score_reward`; no
  synthetic +2/-1 is injected.  The angle action also writes R kind12
  (changed 192-byte ROI units) and kind13 (ROI gap), labelled by its M id.
  A tie gives reward delta 0 and therefore does not change the score.  A tie leaves the P4 open,
  clears `last_p4_try`, keeps `liveid_p4_hold` set, and retries on the next
  frame with fresh evidence; it no longer wedges an open P4;
- horizontal channel 1 is unused (the supplied pan bracket binds);
- PCA9685 uses BSC1/I2C1 on GPIO2/3; the OV5647 camera path uses BSC0, so the
  buses do not conflict;
- the PCA9685 driver is the older `pca9685.S`; this is its first live
  integration and still needs hardware verification.  QEMU cannot exercise
  the servo I2C traffic.


## M-zone completion: mappings, effects, scores (2026-12-27)

`kernel/spark/mzone.S` adds the original M-zone loop around the executable
method chain:

- On a successful method action, `mz_link` links the current live frame to the
  M behavior (`cw_link_m_obj`) and persists an `MMAP` record in zone 2.
- `mz_after_action` writes R kind 12 (`intervene`) with the number of changed
  ROI fine-unit bytes and R kind 13 with the current ROI gap count, both
  labelled by the M behavior id.
- The action's actual reward delta from `rew_total` updates the method score;
  failed uses get a -1 score.  Scores and Org/Avc class are persisted as
  `MSCR` records.
- `mz_candidates` proposes methods from the C group containing the live frame
  (with direct frame links as fallback), filters by trigger kind, and sorts
  candidates by net score.  `mchain_chain_build` uses those candidates when
  present; otherwise it falls back to the original bootstrap behavior.
- C groups are formed every 16 live frames (`cw_form`); mappings and scores are
  loaded at boot by `mz_init`.
- The vertical servo action remains channel 0; it is still a side effect inside
  the P4 ROI method, now also recorded through the M action effect path.

Limits: the effect is a 192-byte ROI-unit change count plus ROI gap count, not
the full F/S unit-difference list; no chassis/motor is present; C-group
candidate selection is approximate and only as good as the current live
structure groups.

## Selftest

The selftest constructs a synthetic P4 plus a synthetic white ROI, and an
"IMAG" gap goal.  It builds and runs two chains:

```text
P4  -> M ROI behavior  -> ROI root  -> p4=closed
gap -> M Imagine behavior -> I root -> gap=closed
```

Current QEMU output:

```text
V2 METHOD trig=p4 action=roi beh=1 root=10 match=7 ca=192 cb=150 win=1 ok=1 p4=closed
V2 IMAGINE root=59 w=24 c=23 tiles=16 is=10 isnt=2 task=1 gaps=8 edges=57 fwd=3 rev=3 p4=1
V2 METHOD trig=gap action=imagine beh=13 root=59 ok=1 gap=closed
V2 METHOD ok=2 fail=0
```

The exact ids depend on the raw store; the stable assertions are the trigger /
action / ok lines.

## Build

```text
make BOARD=rpi3 CAMERA_FULL_RES=1 IMAGINE=1 ROI=1 METHODS=1 all
make test-methods
```

`METHODS=1` requires `IMAGINE=1`, `ROI=1` and `CAMERA_FULL_RES=1`.
When enabled, the boot path calls `mchain_demo` instead of the direct
`imagine_demo`; with camera enabled this runs before the camera starts.

## Live scheduler

`mchain_live_step` is called by the camera live loop after `roi_live_step`:

- A per-frame ROI-level template is kept for the whole-center region.  When a
  liveid P4 opens, claim A is the previous frame's ROI template and claim B is
  the current frame's ROI template; `liveid_p4_hold` stops the one-frame
  auto-close.  On the next frame the method ROI action samples a fresh
  same-scale ROI as evidence and runs `mclaim_compare`.  On a winner,
  `liveid_p4_open` is cleared and `roi_root_id` is the evidence root.
- On every eighth live frame, if no P4 is pending, the last
  `struct_unit_targets` array is scanned for an open gap (`idx_gap_of`).  A
  gap/Imagine chain is executed and the target gap is closed by the method
  action.

The P4 live line is:

```text
V2 METHOD live=p4 action=roi beh=<id> root=<id> ok=<1|0> p4=<closed|open>
```

and the gap line is:

```text
V2 METHOD live=gap action=imagine beh=<id> root=<id> ok=<1|0> gap=closed
```

## Current limits

1. The selftest P4/gap triggers are explicit.  Live P4 uses `whole_center`
   (not a conflict bounding box) and live gap closes the first open structure
   gap on an 8-frame cadence.
1a. Live P4 claims are now same-scale ROI fine templates: previous frame vs
   current frame, with the next frame used as evidence.  `mclaim_compare` is a
   byte-level structural similarity count, not a canonical template
   classifier yet.
2. The chain currently holds one behavior per trigger.  `mchain_chain_add`
   supports more, but no multi-step planner/precondition compiler exists yet.
3. Live P4 now uses same-scale ROI templates (previous/current frames) and a
   fresh next-frame ROI evidence sample.  Ties remain unresolved and are left
   for the liveid auto-close path.
4. Success is a first-order evidence check (`ROI root produced` / action
   return).  The method is counted but not yet retired/disabled on failure.
5. Learned templates use 32 slots, hash labels plus semantic names, a
   running-average prototype, a two-observation confidence threshold and a
   two-failure retirement rule.  Eviction prefers retired slots, then the
   least-observed slot.
6. The legacy static `m_*` method demo is still present; this new layer is the
   executable path.
