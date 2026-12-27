#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

if ! qemu-system-aarch64 -M help | grep -q '^raspi3b '; then
  echo "QEMU does not provide the raspi3b machine" >&2
  exit 1
fi

check_board() {
  local board="$1" tag="$2" machine log s
  case "$board" in
    virt) machine="-M virt -cpu cortex-a57 -m 256" ;;
    rpi3) machine="-M raspi3b -m 1024" ;;
    *) echo "unknown board: $board"; exit 1 ;;
  esac
  log="build/$board/serial.log"
  echo "== $board"
  timeout 8 qemu-system-aarch64 $machine -nographic -nic none \
      -kernel "build/$board/sparkos.elf" > "$log" 2>&1 || true
  for s in "SparkOS V2 [$tag]" \
           "NS GRID reached=1 steps=8 cells=5 open=1 closed=4 hyp=4 methods=4 retired=0" \
           "NS JUDGE A=4 U=5 GAP=5 CLOSED=4 REW=4" \
           "NS METHOD select=1 use=1 retire=1" \
           "V2 JUDGE A=5 N=0 U=7 GAP=7 CLOSED=5" \
           "S4-X REAFF=1 REFUSED=1 CYCLE=1" "V2 VAR cluster=6" \
           "V2 IDENT KEQ=1" "V2 METHODS avail=2/3" \
           "V2 LOOP ticks=8 reads=8 units=8 gaps=1 ACT=2" \
           "V2 TASK opened=2 done=1 task_rew=1 wrong=0 dup=0 incomplete=1" \
           "V2 R recs=19" \
           "V2 FRAME frames=2 units=384 match=96 gaps=288 whole=1 frameR=2 ridx=2" \
           "V2 STRUCT frames=4 units=64 match=42 gaps=22 whole=2 frameR=4 ridx=4" \
           "V2 GEN same=1" \
           "V2 GEN8 same=1" \
           "V2 WHOLE area=140 bbox=1,1,14,10 center=7,5 label=W140" \
           "V2 LEVELS l4nonzero=24 l1nonzero=11 l1first=2" \
           "V2 PRED hits=324 total=576" \
           "V2 OBJECT kindAB=1 kindCD=0 indCD=1 conflict=3 multi=3 rlabel=1552182858 nested=3116328330" \
           "V2 CW groups=1 wholes=1 methods=2 wlabel=2622371737" \
           "V2 ACTION moveOther=1 blocked=0"; do
    if ! grep -qF "$s" "$log"; then
      echo "missing on $board: $s"
      cat "$log"
      exit 1
    fi
  done
  tail -3 "$log"
}

make BOARD=virt all >/dev/null
make BOARD=rpi3 all >/dev/null
check_board virt virt
check_board rpi3 rpi3
bash tests/check_pure.sh
