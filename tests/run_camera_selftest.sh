#!/usr/bin/env bash
# Software-only camera conversion test.  Builds the camera-enabled kernel with
# the QEMU self-test route, runs it under raspi3b, and checks the synthetic
# packed-RAW10 -> Bayer/downsample result.  This does not touch OV5647/Unicam
# hardware and is not a substitute for the real-Pi camera test.
set -euo pipefail
cd "$(dirname "$0")/.."

make BOARD=rpi3 CAMERA=1 CAMERA_SELFTEST=1 all >/dev/null

log="build/rpi3-camera-tp1-st1/serial-selftest.log"
timeout 12 qemu-system-aarch64 -M raspi3b -m 1024 -nographic -nic none \
    -kernel "build/rpi3-camera-tp1-st1/sparkos.elf" > "$log" 2>&1 || true

for s in \
    "NS METHOD select=1 use=1 retire=1" \
    "V2 FRAME frames=2 units=384 match=96 gaps=288 whole=1 frameR=2 ridx=2" \
    "V2 CAMERA ANGLE d_raw=2 d_idx=384 cell0=24 frames=4 links=6" \
    "V2 CAMERA ANGLE bits=41f00000,41fc0000" \
    "V2 CAMERA COLOR r_sum=24552 g_sum=24468 b_sum=24336 first=130,125,119 last=134,129,127 match=192 frames=4 links=6"; do
  if ! grep -qF "$s" "$log"; then
    echo "missing camera selftest result: $s"
    tail -20 "$log"
    exit 1
  fi
done

echo "camera selftest: ok"
