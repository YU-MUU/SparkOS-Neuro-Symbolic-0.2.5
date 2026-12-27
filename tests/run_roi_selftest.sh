#!/usr/bin/env bash
# Software-only ROI selftest.  Builds fullres + ROI without the camera, fills
# hr_raw16 with a synthetic white square, then moves the square and verifies
# the brightness/motion ROI selection and the fine ROI judgment.
set -euo pipefail
cd "$(dirname "$0")/.."

make BOARD=rpi3 CAMERA_FULL_RES=1 ROI=1 ROI_SELFTEST=1 all >/dev/null

log="build/rpi3-fr1-roi1/serial-roi.log"
timeout 20 qemu-system-aarch64 -M raspi3b -m 1024 -nographic -nic none \
    -kernel "build/rpi3-fr1-roi1/sparkos.elf" > "$log" 2>&1 || true

for s in \
    "V2 ROI frame=1 cx=1020 cy=820 w=160 h=120 mode=2" \
    "V2 ROI frame=2 cx=1500 cy=1020 w=160 h=120 mode=1"; do
  if ! grep -qF "$s" "$log"; then
    echo "missing ROI selftest result: $s"
    tail -20 "$log"
    exit 1
  fi
done

echo "roi selftest: ok"
