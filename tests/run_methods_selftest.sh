#!/usr/bin/env bash
# Software-only method/behavior selftest.  Builds fullres + ROI + Imagine +
# methods (no camera), creates a disk image, and verifies:
#   P4 trigger -> M-zone ROI behavior -> ROI root -> P4 close
#   gap trigger -> M-zone Imagine behavior -> I root -> gap close
set -euo pipefail
cd "$(dirname "$0")/.."

make BOARD=rpi3 CAMERA_FULL_RES=1 IMAGINE=1 ROI=1 METHODS=1 all >/dev/null

img="build/rpi3-fr1-im1-roi1-mth1/method-test.img"
log="build/rpi3-fr1-im1-roi1-mth1/method.log"
rm -f "$img"
truncate -s 4G "$img"
timeout 30 qemu-system-aarch64 -M raspi3b -m 1024 -nographic -nic none \
    -kernel "build/rpi3-fr1-im1-roi1-mth1/sparkos.elf" \
    -drive "if=sd,file=$img,format=raw" > "$log" 2>&1 || true

for s in \
    "V2 METHOD trig=p4 action=roi" \
    "V2 METHOD trig=gap action=imagine" \
    "V2 METHOD ok=2 fail=0"; do
  if ! grep -qF "$s" "$log"; then
    echo "missing method selftest result: $s"
    tail -30 "$log"
    exit 1
  fi
done

echo "method selftest: ok"
