# Task law (0.2.3)

This document records the only task layer implemented in 0.2.3. It is a
weighted reward, not a hard constraint.

## Rule

```text
task completed      +1
task not completed   0
```

The task reward is added to the same additive total as the original V4 rule
(gap close +1, contradiction resolution +2, contradiction -1). Health law is not implemented; it is
documented in the author's internal notes and needs a body/physiological
sensors before it can be made operational.

## Implementation boundary

```text
source       kernel/spark/task.S
task_open    id + expected bytes + length
task_submit  id + evidence bytes + length
verify       byte-exact match against the expected bytes
payment      one reward per task, only after verification
ledger       R record: kind=3, ref=task id, value=1
weights      compile-time constants, no runtime setter
```

The task table is fixed at 8 entries. `task_submit` returns 0 for an unknown
task, wrong evidence, wrong length, or an already-completed task. It never
returns a negative reward.

## Demo output

```text
V2 TASK opened=2 done=1 task_rew=1 wrong=0 dup=0 incomplete=1
```

This line exercises four cases:

```text
different-length / wrong evidence for task 1   -> 0
correct evidence for task 1                    -> first +1
same correct evidence repeated                 -> 0 (one-shot)
task 2 left open/incomplete                    -> 0 (no penalty)
```

## What is not claimed

- No health reward; no "safety" claim.
- No throughput/latency claim.
- No Pi 3B run of 0.2.3; 0.2.4 includes this task law. Its pre-fix build was
  run on the Pi 3B on 2026-12-18 (`V2 TASK ...`, `V2 R recs=6`); the 2026-12-21
  fixed image was run on the same Pi 3B on 2026-12-21 (`V2 TASK ...`,
  `V2 R recs=8`).
- Task completion evidence is exact bytes, not a general proof system.

