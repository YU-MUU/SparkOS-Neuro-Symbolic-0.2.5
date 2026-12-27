#!/usr/bin/env bash
# Polled SDHOST block driver selftest (QEMU raspi3b, synthetic 4 GB card).
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="/d/Tools/msys64/usr/bin:/d/Tools/msys64/ucrt64/bin:/d/Tools/arm-gnu-toolchain/bin:$PATH"

make BOARD=rpi3 SDHOST_SELFTEST=1 all >/dev/null

img="build/rpi3-sd1/sdhost-test.img"
rm -f "$img"
truncate -s 4G "$img"
printf 'SPARKSD!' | dd of="$img" bs=1 seek=0 conv=notrunc status=none
printf 'SCRATCH0' | dd of="$img" bs=1 seek=$((0x20400 * 512)) conv=notrunc status=none

log="build/rpi3-sd1/serial-sdhost-selftest.log"
timeout 15 qemu-system-aarch64 -M raspi3b -m 1024 -nographic -nic none \
  -kernel build/rpi3-sd1/sparkos.elf \
  -drive if=sd,file="$img",format=raw >"$log" 2>&1 || true

if ! grep -q 'V2 SDHOST ready=1' "$log" || ! grep -q ' high=1 .*read=1 write=1 readback=1' "$log" || ! grep -q 'V2 STORAGE reward=305419896' "$log" || ! grep -q 'V2 ARDDISK add=1,2,1,3 find=1,3,2' "$log" || ! grep -q 'V2 ARDDISK V4 match=0,16' "$log" || ! grep -q 'V2 ARDDISK MIDX n=2 t=1,2' "$log"; then
  echo "sdhost selftest: failed" >&2
  tail -20 "$log" >&2
  exit 1
fi
echo "sdhost selftest: ok"

