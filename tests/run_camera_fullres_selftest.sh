#!/usr/bin/env bash
# Full-resolution (2592x1944) synthetic selftest for the high-resolution F
# pixel layer.  Builds CAMERA_FULL_RES=1 with the camera self-test route, runs
# QEMU raspi3b and checks the RGB expansion and direct pixel matching.  This
# does NOT touch OV5647/Unicam hardware.
set -euo pipefail
cd "$(dirname "$0")/.."

make BOARD=rpi3 CAMERA=1 CAMERA_FULL_RES=1 CAMERA_SELFTEST=1 all >/dev/null

log="build/rpi3-camera-tp1-st1-fr1/serial-fullres.log"
timeout 180 qemu-system-aarch64 -M raspi3b -m 1024 -nographic -nic none \
    -kernel "build/rpi3-camera-tp1-st1-fr1/sparkos.elf" > "$log" 2>&1 || true

for s in \
    "NS METHOD select=1 use=1 retire=1" \
    "V2 FRAME frames=2 units=384 match=96 gaps=288 whole=1 frameR=2 ridx=2" \
    "V2 CAMERA HR SELFTEST first=193,1,0 last=230,229,37 m1=0 g1=5038848 m2=5038848 g2=0 hrFrames=2 rrec=22" \
    "V2 CAMERA HR STRUCT units=16 match=0 gaps=16" \
    "V2 CAMERA LIVE HR V4 frame=2 match=16 A=16 U=16 gap=16 closed=16 open=0 whole=0 R=2 reward=128 p4=0" \
    "V2 CAMERA LIVE P4 selftest open=1 close=1 reward=129" \
    "V2 CAMERA HR FAST same=1 diff=0 identical=5038848"; do
  if ! grep -qF "$s" "$log"; then
    echo "missing full-res selftest result: $s"
    tail -20 "$log"
    exit 1
  fi
done

echo "fullres camera selftest: ok"
