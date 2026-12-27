# Reward rule (current OS)

Status: 2026-12-22. This is the current rule after the owner's correction.

```text
gap opens             0
gap closes           +1
P4 contradiction opens -1
P4 contradiction closes +2
P1/P2 problem opens    0
P1/P2 problem closes  +2
task completed        +1
task not completed     0
```

Code:

- `kernel/spark/judge.S`: `ard_judge` on a hit that closes a gap adds +1.
- `kernel/spark/vars.S`: `prob_open` subtracts 1 for kind 4 (P4);
  `prob_close` adds 2.
- `kernel/spark/task.S`: task completion +1.
- `kernel/spark/livev4.S`: the live window reports `gap`, `closed`, `open`
  (`gap - closed`), and `rew`.

The reward total is cumulative across live V4 windows. It is still an
observation ledger; it does not by itself select a method or action in the live
structure path. Persistence across reboot needs an SD storage layer, which is
not implemented yet.

Evidence:

```text
NS JUDGE A=4 U=5 GAP=5 CLOSED=4 REW=4
V2 CAMERA LIVE HR V4 frame=2 match=16 A=16 U=16 gap=16 closed=16 open=0 whole=0 R=2 reward=128 p4=0
```

Here the selftest reward is cumulative from the boot demos: the two live frames
add 16 gap closures (+1 each). Live P4 uses the previous/current structure
kind and whole center: same center with different kind opens a P4 (-1); return
to the same kind closes it (+2). The live report exposes the open P4 flag as
`p4=`. P4 becomes visible only when structure changes while the whole center
stays equal; identical selftest frames therefore report `p4=0`. A dedicated
selftest uses two different 192-byte structure kinds with the same center:
`V2 CAMERA LIVE P4 selftest open=1 close=1 reward=129` (open -1, close +2).
