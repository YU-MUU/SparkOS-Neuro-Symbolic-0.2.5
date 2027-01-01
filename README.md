# SparkOS-Neuro-Symbolic

**Version 0.2.5 — final release (2026-12-27)**

SparkOS is a bare-metal AArch64 assembly substrate for an **A-first
neuro-symbolic action engine**. It is not an LLM, not a diffusion model, and
not a conventional 2D/3D rendering stack. There is no virtual-memory protection or scheduler, no C runtime, no
floating-point decision path, no pretrained neural weights and no external
inference runtime. On the Pi 3B an identity-mapped MMU is enabled only for
caches and predictable access.

Paper: `paper/paper_v025.pdf` (LaTeX source: `paper/paper_v025.tex`; HTML source: `paper/paper_v025.html`).

The system is built around one invariant:

> Every higher structure is grounded in raw affirmation **A**; every action is
> chosen by a gap/P4 problem worth resolving, and its value is updated only by
> recorded **R** consequences.

## Citation

If you use this release, cite the software record; if you use the paper's
method, results or text, cite the paper record as well.

- **Paper:** Wenkun Gu. *SparkOS-Neuro-Symbolic V0.2.5: A Bare-Metal A-First
  Engine for Judgment, Imagination and Reward-Driven Action.* Zenodo, 2026.
  <https://doi.org/10.5281/zenodo.25691645>
- **Software:** Wenkun Gu. *SparkOS-Neuro-Symbolic V0.2.5 (software release).*
  Zenodo, 2026. <https://doi.org/10.5281/zenodo.25691282>

```bibtex
@misc{gu2026sparkos_paper,
  author       = {Gu, Wenkun},
  title        = {SparkOS-Neuro-Symbolic V0.2.5: A Bare-Metal A-First Engine for
                  Judgment, Imagination and Reward-Driven Action},
  year         = {2026},
  publisher    = {Zenodo},
  doi          = {10.5281/zenodo.25691645},
  url          = {https://doi.org/10.5281/zenodo.25691645}
}

@misc{gu2026sparkos_software,
  author       = {Gu, Wenkun},
  title        = {SparkOS-Neuro-Symbolic V0.2.5 (software release)},
  year         = {2026},
  publisher    = {Zenodo},
  doi          = {10.5281/zenodo.25691282},
  url          = {https://doi.org/10.5281/zenodo.25691282}
}
```

The code is AGPL-3.0-or-later; the paper/preprint is CC BY 4.0.

## Terminology and architecture

The bilingual term table is [docs/GLOSSARY-BILINGUAL.md](docs/GLOSSARY-BILINGUAL.md).
It defines A, IS/ISNT, gap, P4, C/W, M, R, I, ROI, TPL and the body terms, explains
the eight architecture layers, and records the concrete implementation and
hardware pitfalls. The glossary is the terminology reference for this README.

## What is in V0.2.5

```text
A          raw affirmation (byte-exact ground units)
IS / ISNT  comparative affirmation and derived negation
gap        an acknowledged unknown
P4         two existing claims that cannot both be true
C / W      composition groups and whole material groups
M          executable method/action records
R          reward and action-effect records
I          Imagine images made of selected A units
ROI        sparse attention and fine local evidence
TPL        learned claim templates
```

The engine runs in three ways:

1. **Symbolic/method loop** — the V4 mechanism suite, C/W groups, variables,
   identity, merges, claim templates, M-zone behaviors and R-zone records.
2. **Live camera loop** — OV5647 2592x1944 RAW10 capture, 5MP livehr frames,
   ROI attention, P4 claim-vs-claim resolution, learned ROI templates and
   M-zone method candidates.
3. **Imagine loop** — a 32x32 I image with 16 tiles and 9 palette A colors,
   IS/ISNT indexes, explicit reason edges and task/gap rewards. This is a
   deterministic composition of A choices, not a diffusion model.

The motor layer is deliberately small: vertical MG90S on PCA9685 channel 0.
The horizontal channel 1 is unused because the supplied pan bracket binds.
`main.S` centers the vertical servo at 90 degrees at boot. On a P4 result the
M-zone can select relative tilt actions:

```text
-10° / -5° / +5° / +10°
```

The current angle is M state and is updated as:

```text
new = clamp(current + delta, 80, 100)
```

Selection is **pure M/R score driven** (exact score ties use fixed action-table
order); trial bonus, avoid-previous and claim-margin tie-break heuristics were
removed. The previous angle action is credited with the actual R reward delta
of the next P4, not with a hard-coded +2/-1; a tie gives reward delta 0. The
angle action also writes R kind12 (ROI-unit changes) and R kind13 (ROI gap).

## Hardware BOM

The tested V0.2.5 hardware list is [BOM.md](BOM.md). The release copy is
[release/BOM-SparkOS-0.2.5.md](release/BOM-SparkOS-0.2.5.md). It covers the
Raspberry Pi 3B, OV5647 camera, PCA9685, vertical MG90S, power supplies, card,
serial adapter, printed gimbal and the parts explicitly excluded from this
release.

## Hardware

Tested on one Raspberry Pi 3B V1.2 with:

```text
OV5647 5MP camera on CSI
PCA9685 on I2C1 (GPIO2/3, BSC1); camera uses BSC0
MG90S vertical servo on PCA9685 channel 0
5V 3A load supply for the servo rail, common ground
USB CH340 serial at 115200 8N1
```

Power sequence: turn on the 5V 3A load supply first, then the Pi. Do not
hot-plug the load supply while the Pi is running.

Validated: camera capture, 5MP livehr, ROI, P4 method chain, M-zone records and
serial angle commands. The vertical servo I2C command path has been exercised,
but the mechanical gimbal has substantial printed-part tolerance and slip; the
camera can physically settle in fewer positions than the commanded 80–100
range. The MG90S is open-loop from SparkOS's point of view: SparkOS knows the
commanded angle, not the actual angle. See `docs/METHOD.md` and the release
notes. This is a body-layer limitation, not an angle-selection failure.

## Build

### QEMU

```bash
make
make run
make test
make test-methods
make test-imagine
```

### Raspberry Pi 3B live camera + ROI + Imagine + methods + servo

```bash
make BOARD=rpi3 \
  CAMERA=1 CAMERA_FULL_RES=1 CAMERA_LIVE_HR=1 CAMERA_TEST_PATTERN=0 \
  ROI=1 IMAGINE=1 METHODS=1 PCA9685=1 all
```

The output is `build/rpi3-camera-tp0-st0-fr1-livehr1-pca1-im1-roi1-mth1/kernel8.img`.

Requires `aarch64-linux-gnu-as/ld/objcopy` and `qemu-system-aarch64`.

## Release

Final image:

```text
SparkOS-0.2.5-rpi3-livehr-50mhz-imagine-roi-methods8-pca8.img
SHA256  3BD7E3866DFD55E968A813C8C22637FC653598D5092A8081BDF1D31308C666DC
```

Kernel-only replacement:

```text
SparkOS-0.2.5-rpi3-livehr-50mhz-imagine-roi-methods8-pca8-kernel8.img
SHA256  FC31E1F398D8B2855555CCF27A7E8358AFA511D097FF5549D436D8ACC0A1EF6A
```

The card can be updated by replacing only `kernel8.img`; the SparkOS card's
raw-store layout is preserved. The older kernel backups remain on the card.

## Representative QEMU output

```text
V2 IMAGINE root=59 w=24 c=23 tiles=16 is=10 isnt=2 task=1 gaps=8 edges=57 ...
V2 SERVO cur=90 delta=-10 new=80 id=1 score=0 trials=0
V2 METHOD trig=p4 action=roi beh=5 root=14 match=7 ca=192 cb=150 win=1 ok=1 p4=closed
V2 METHOD trig=gap action=imagine beh=24 root=70 ok=1 gap=closed
V2 TPL n=1 eligible=0
```

The exact raw ids depend on the persistent raw store. The stable assertions are
the trigger/action, P4 closure, gap closure, Imagine root, template and servo
lines.

## Version history

- **0.2.2** — bare-metal V4 symbolic-first seam; QEMU and Pi 3B.
- **0.2.3** — task law.
- **0.2.4** — R-zone records, camera/5MP/livehr, ROI, Imagine, executable
  methods, learned templates and M-zone mappings/effects/scores.
- **0.2.5** — final release: pure reward-driven relative vertical-angle M
  actions, actual R reward credit, angle action R kind12/13, serviced
  diagnostics, and final documentation/paper.

## Known boundaries

1. The engine is a research prototype, not AGI and not a general-purpose OS.
2. The neural layer is a fixed 19x4 integer proposal table; no on-board neural
   weight update.
3. The servo is open-loop and has no angle-feedback sensor. Mechanical slip
   limits the actual range.
4. The horizontal pan channel is disabled and its bracket is not used.
5. The 32x32 Imagine image is a boot-time deterministic composition; it is not
   yet derived from live camera content.
6. P4 claims are same-scale ROI templates, not a canonical classifier; C-group
   method selection is approximate; action effects are 192-byte ROI summaries,
   not full F/S difference lists.
7. No chassis, motor, audio input, health law or full robot body is present.
8. Camera/ROI/livehr were hardware-run; the power and serial wiring are
   documented in `hardware/` and `docs/`.

## License

AGPL-3.0-or-later. See `LICENSE`.

## AI disclosure

Architecture, rules and experimental interpretation: Wenkun Gu. Implementation,
tests, documentation and hardware bring-up were written with DeepSeek Harness
as a programmer under the author's direction. The AI is not an author and makes
no scientific claim. Every claim and every error is the human author's.






