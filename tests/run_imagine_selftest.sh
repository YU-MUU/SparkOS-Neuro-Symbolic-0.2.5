#!/usr/bin/env bash
# Imagine v0: I-zone storage, C/W palette, IS/ISNT groups, task reward, PPM export.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="/d/Tools/msys64/usr/bin:/d/Tools/msys64/ucrt64/bin:/d/Tools/arm-gnu-toolchain/bin:$PATH"

PY="${PYTHON:-python3}"
if ! command -v "$PY" >/dev/null 2>&1; then
  echo "imagine selftest: python3 not found; set PYTHON to a Python 3 executable" >&2
  exit 1
fi

make BOARD=rpi3 IMAGINE=1 all >/dev/null

img="build/rpi3-im1/imagine-test.img"
log="build/rpi3-im1/imagine.log"
ppm="build/rpi3-im1/imagine.ppm"
rm -f "$img" "$log" "$ppm"
truncate -s 4G "$img"

timeout 30 qemu-system-aarch64 -M raspi3b -m 1024 -nographic -nic none \
  -kernel build/rpi3-im1/sparkos.elf \
  -drive if=sd,file="$img",format=raw >"$log" 2>&1 || true

if ! grep -q 'V2 IMAGINE root=.* tiles=16 is=10 isnt=2 task=1 gaps=8 edges=57 fwd=3 rev=3 p4=1' "$log"; then
  echo "imagine selftest: failed (kernel line)" >&2
  tail -20 "$log" >&2
  exit 1
fi

"$PY" tools/imagine_export.py "$img" "$ppm"

expected="FC637C7788F7CAED1DEDD1D2973C808A1A2B5334E1B2DC87CE52BC837594A07E"
actual="$(sha256sum "$ppm" | awk '{print toupper($1)}')"
if [ "$actual" != "$expected" ]; then
  echo "imagine selftest: failed (ppm hash $actual != $expected)" >&2
  exit 1
fi

echo "imagine selftest: ok"
