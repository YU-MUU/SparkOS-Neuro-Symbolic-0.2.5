# SparkOS-Neuro-Symbolic V0.2.5 — Open Source Package

Final release date: 2026-12-27
License: AGPL-3.0-or-later (code); paper/preprint: CC BY 4.0
Author: Wenkun Gu (Independent Researcher)

## Contents

- `README.md` — final V0.2.5 README
- `paper/paper_v025.pdf` — V0.2.5 paper (7 pages)
- `paper/paper_v025.html` — paper source
- `CHANGELOG.md` — V0.2.5 final entry
- `CITATION.cff` — citation metadata, version 0.2.5
- `LICENSE` — GNU AGPL v3 or later
- `kernel/`, `boot/`, `tests/`, `tools/`, `docs/`, `Makefile`
- `release/` — final image, kernel-only replacement, release notes, sha256
- No video or video frames are included.

## Final artifacts

Image:
  release/SparkOS-0.2.5-rpi3-livehr-50mhz-imagine-roi-methods8-pca8.img
  SHA256 3BD7E3866DFD55E968A813C8C22637FC653598D5092A8081BDF1D31308C666DC

Kernel:
  release/SparkOS-0.2.5-rpi3-livehr-50mhz-imagine-roi-methods8-pca8-kernel8.img
  SHA256 FC31E1F398D8B2855555CCF27A7E8358AFA511D097FF5549D436D8ACC0A1EF6A

Paper:
  paper/paper_v025.pdf
  SHA256 8A96EEFABB851C22EA7F996BDFF9BFDB917D78CA8B975D7B45EE20DE58E80E06

## What V0.2.5 is

SparkOS is a bare-metal AArch64 assembly substrate for an A-first
neuro-symbolic action engine. It has no C runtime, no scheduler, no
virtual-memory protection, no floating-point decision path, no pretrained
neural weights, no large language model and no diffusion model. On the
Raspberry Pi 3B profile an identity-mapped MMU is enabled only for caches and
predictable access.

The final vertical angle actions are relative M deltas -10/-5/+5/+10. The
current angle is M state (starts 90) and is applied as
clamp(current + delta, 80, 100). Selection uses M/R score only; exact ties use
action-table order. The previous action is credited with the actual R reward
delta of the next P4, and the angle action records R kind12/13 effects.

## Known body-layer limit

The vertical MG90S/PCA9685 command path is exercised, but the printed gimbal
has tolerance/slip and no angle feedback. The physical range can be smaller
than the commanded 80-100 range. The horizontal pan bracket binds and channel 1
is unused. These are body-layer limits, not failures of the A-first judgment
path.
