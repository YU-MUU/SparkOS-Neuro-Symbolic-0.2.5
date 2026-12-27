# Raspberry Pi 3B 真机验证记录

> **2026-12-22 更新：** NS 方法路径已补（当前 QEMU `methods=4`、`NS METHOD select=1 use=1 retire=1`、`V2 R recs=19`），灰度 F 区/相机灰度路径已删除。下文 2026-12-21/22 的真机日志是二进制更新前的记录。

日期：2026-12-16  
状态：**已在真机跑通**（第一次）

## 硬件

```text
板卡      Raspberry Pi 3 Model B V1.2
SoC       BCM2837 / Cortex-A53
串口      CH340 USB-TTL，3.3V，115200 8N1
接线      CH340 RX → Pi pin 10 (本机实测 TX)
          CH340 TX → Pi pin 8  (本机实测 RX)
          CH340 GND → Pi pin 9
风扇      红线 pin 4 (5V)，黑线 pin 6 (GND)
镜像      SparkOS-Neuro-Symbolic 0.2.2 rpi3 sdcard image
```

说明：本机实测 Pi 的 RX/TX 与官方 pinout 相反：pin 8=RX、pin 10=TX；紫线是能接收到 Pi 输出的那根，接 pin 10。CH340 模块丝印/线色也以实际板子为准。

## 串口日志

```text
SparkOS V2 [rpi3]
vectors ok
EL=1
cntfrq=19200000
svc test skipped on rpi3
timer ok
alloc pages at 626688
S0 done
SparkOS V2
SparkOS-Neuro-Symbolic
NS GRID reached=1 steps=7 cells=6 open=4 closed=2 hyp=2 methods=0 retired=0
NS JUDGE A=2 U=6 GAP=6 CLOSED=2 REW=4
V2 JUDGE A=3 N=0 U=8 GAP=8 CLOSED=3
S4-X REAFF=1 REFUSED=1 CYCLE=1 C=1 W=1 D=45,30 PRED=1/1 P1=1 P2=0
V2 LOOP ticks=8 reads=8 units=8 gaps=0 ACT=2
V2 VAR cluster=6 box=96,120 P2=4 P=1011 SPOR=1 EXP=1
V2 VALUE score=5 pick=1 first=1
V2 IDENT KEQ=1 KNE=0 IEQ=1 INE=0 CONFLICT=1
V2 DECIDE 1,3,2,2
V2 MERGE comps=3 after_neg=4 REF latest=2 stale=1 EXPLORE next=0,1,2
V2 CONFLICT hit=1 comps=4
V2 METHODS avail=2/3
V2 done
```

## 真机暴露、QEMU 没暴露的三个问题

```text
1  SCTLR_EL1.A / SA
   QEMU 允许非对齐访问，真机固件不允许
   boot.S 现在在最早阶段清零这两个位

2  v311 计数器对齐
   v311_reaffirmed 等是 .word，代码用 ldr x0 按 8 字节读
   真机 MMU 关闭时 RAM 是 Device 内存，4 字节对齐的 8 字节读取触发对齐异常
   现在这些计数器改成 .skip 8

3  SVC 自检
   QEMU 路径会正常返回；真机路径会进入 sync exception 循环
   rpi3 构建暂时跳过 SVC 自检，virt 构建保留
```

## 局限

```text
只验证了这一块 Pi 3B V1.2
没有验证 Pi 3B+ / Pi 4 / 其他 UART 适配器
SVC 自检在 rpi3 上仍然跳过
```

完整串口 log 由作者保存在 PC 上；本文件是转录版本。


## 0.2.4 状态

0.2.4 增加 R 区事件记录和 R 索引保护；2026-12-18（修复前）与 2026-12-21（修复后）的 Pi 3B 运行见下文。

---

## 0.2.4 真机验证（2026-12-18，修复前构建）

```text
板卡      Raspberry Pi 3 Model B V1.2
串口      CH340, 3.3V, 115200 8N1
镜像      SparkOS-Neuro-Symbolic 0.2.4 rpi3 sdcard image
```

串口末尾输出：

```text
V2 TASK opened=2 done=1 task_rew=1 wrong=0 dup=0 incomplete=1
V2 R recs=6
V2 done
```

完整日志保存在作者的 PC 上（`sparkos-024-rpi3-serial.log`）；本文件是转录。

```text
状态：0.2.4 已在 Pi 3B 上跑通
状态：暂不开源，等小车到位后再发布
```

0.2.4 新增的 R 事件记录、任务定律和 R 计数都在真机上出现；
具体代码仍只保存在本地，不发布 Release。

---

## 2026-12-21 修复说明（电脑端）

上面 0.2.2 与 0.2.4 的真机日志里，NS GRID 的 `reached=1 steps=7 cells=6 ...`
是修复前的 raw-id 巧合：`ard_judge` 没有保存 x23/x24，`ns_run` 的下一格位置
被 raw id（2..8）覆盖。根因已修，NS 现在真实走到目标；QEMU 新输出：

```text
NS GRID reached=1 steps=8 cells=5 open=1 closed=4 hyp=4 methods=0 retired=0
NS JUDGE A=4 U=5 GAP=5 CLOSED=4 REW=4
V2 R recs=8
```

0.2.4 的 2026-12-18 真机日志是修复前构建（`V2 R recs=6`）。
2026-12-21 修复后的镜像已在同一块 Pi 3B 上重跑并通过（见下节）。
包内 `SparkOS-Neuro-Symbolic-0.2.4-rpi3-sdcard.zip` 的 `kernel8.img` 就是修复后构建。

---

## 2026-12-21 真机验证（修复后构建）

```text
板卡      Raspberry Pi 3 Model B V1.2
串口      CH340, 3.3V, 115200 8N1
镜像      SparkOS-Neuro-Symbolic 0.2.4 rpi3 fixed image（2026-12-21）
```

完整串口输出（去掉终端行宽填充/折行后的转录；原始 log 见
`serial-2026-12-21-rpi3-fixed.log`）：

```text
SparkOS V2 [rpi3]
vectors ok
EL=1
cntfrq=19200000
svc test skipped on rpi3
timer ok
alloc pages at 626688
S0 done
SparkOS V2

SparkOS-Neuro-Symbolic
NS GRID reached=1 steps=8 cells=5 open=1 closed=4 hyp=4 methods=0 retired=0
NS JUDGE A=4 U=5 GAP=5 CLOSED=4 REW=4
V2 JUDGE A=5 N=0 U=7 GAP=7 CLOSED=5
S4-X REAFF=1 REFUSED=1 CYCLE=1 C=1 W=1 D=45,30 PRED=1/1 P1=1 P2=0
V2 LOOP ticks=8 reads=8 units=8 gaps=1 ACT=2
V2 VAR cluster=6 box=96,120 P2=4 P=1011 SPOR=1 EXP=1
V2 VALUE score=5 pick=1 first=1
V2 IDENT KEQ=1 KNE=0 IEQ=1 INE=0 CONFLICT=1
V2 DECIDE 1,3,2,2
V2 MERGE comps=3 after_neg=4 REF latest=2 stale=1 EXPLORE next=0,1,2
V2 CONFLICT hit=1 comps=4
V2 METHODS avail=2/3
V2 TASK opened=2 done=1 task_rew=1 wrong=0 dup=0 incomplete=1
V2 R recs=8
V2 done
```

与 QEMU `raspi3b` 的对比：从 `SparkOS-Neuro-Symbolic` 起，忽略终端空白后
输出逐项一致（NS GRID/JUDGE 与 V2 LOOP 都是新数字）。

2026-12-21 晚些加入的 F 区后置演示（`V2 FRAME ...`，见 `docs/F-ZONE.md`）
只做过 QEMU（virt + raspi3b）验证；上面这段真机输出是它的前缀，
尚未在 Pi 3B 上重跑。

## OV5647/Unicam 相机路径（2026-12-21，尚未真机验证）

`kernel/spark/camera.S` 新增了 OV5647 + Unicam1 采集和
packed RAW10 → 16x12 彩色（40x40 分通道 Bayer 块平均）路径，彩色帧经
`judge_frame_color` 进 F 区；旧灰度 `judge_frame` 已于 2026-12-22 删除。
F 区按 16x12 块比较，块颜色平均是既定粒度；本条路径不需要 framebuffer/显示输出。
软件换算由 `make test-camera` 在 QEMU 的 raspi3b 上验证通过；真实
mailbox、BSC0、Unicam 和 OV5647 硬件路径还没有在这块 Pi 3B 上跑过。
两个可烧录镜像（`camera-tp1` 传感器测试图、`camera-live` 实景）已经准备，
但都还是“未真机验证”。测试步骤、串口期望行和限制见 `docs/CAMERA.md`。
真机测试时请先刷 `camera-tp1`，保存完整串口日志；不要仅凭 `V2 done` 判断相机成功。

`CAMERA_FULL_RES=1` 另走 2592x1944（5,038,848 像素）路径：`fullres.S`
做 packed RAW10 -> 16-bit -> 2x2 RGB 展开，再用 24-bit 颜色位图/命中位图
直接比较每个 RGB 像素；不建逐像素 Ard raw/A/N/whole/source-link 行。
`make test-camera-fullres` 在 QEMU 通过（5MP 合成帧）；5MP 真机模式、
`camera-5mp-tp1` / `camera-5mp-live` 两个镜像都未真机验证。详见
`docs/FULLRES.md`。

## 5MP OV5647 真机验证（2026-12-22）

SparkOS 5MP 测试图镜像在 Pi 3B + OV5647 Camera Module v1 上完成采集：

```text
V2 CAMERA lines=1943 status=0x0008c003 ista=0x00000005 timedout=0 error=0
V2 CAMERA HR nonzero=1787 last=1785 matched=0 gaps=5038848 hrFrames=1
```

`lines=1943` 是 frame end 时行写指针比 1944 少一；`last=1785`（第 1943
行 3264 字节中的非零字节数）证明最后一行有真实数据。HR 层处理了全部
5,038,848 个像素；首帧 `matched=0/gaps=5038848` 是预期结果。
5MP live 镜像、640x480 两个镜像、绝对 RGB/颜色和显示输出仍未单独验证。
5MP 串口期望与实现细节见 `docs/FULLRES.md`。

## 5MP live 连续帧数真机验证（2026-12-22）

`...-rpi3-camera-5mp-livecount.zip` 在 Pi 3B + OV5647 Camera Module v1 上
连续计数，无时间限制：

```text
V2 CAMERA LIVE frame=1 t_ms=63
...
V2 CAMERA LIVE frame=15 t_ms=996
...
V2 CAMERA LIVE frame=23 t_ms=1529
```

第 1 帧到第 23 帧共 22 个间隔，1466 ms / 22 = 66.6 ms，约 **15.0 fps**，
与 VTS=2050 的计算一致。该镜像不做逐帧 HR F 区处理；HR 已在单帧 5MP
路径验证。帧计数固件正常运行时不会结束，断电停止。

## Live 5MP + HR F 真机结果（2026-12-22）

`...-rpi3-camera-5mp-livehr.zip` 在 Pi 3B + OV5647 Camera Module v1 上运行，
真机输出：

```text
V2 CAMERA LIVE HR frame=1 t_ms=123
V2 CAMERA HR nonzero=3231 last=3234 matched=0 gaps=5038848 hrFrames=1
V2 CAMERA LIVE HR frame=2 t_ms=8519
V2 CAMERA HR nonzero=3239 last=3240 matched=194520 gaps=4844328 hrFrames=2
V2 CAMERA LIVE HR frame=3 t_ms=16981
V2 CAMERA HR nonzero=3236 last=3240 matched=4557614 gaps=481234 hrFrames=3
V2 CAMERA LIVE HR frame=4 t_ms=26309
```

`t_ms` 是该帧 HR 处理开始的时间；相邻两帧的间隔约 8.4/8.5/9.3 s，
即 1×1 全像素 HR 实际约 0.11 fps。传感器仍以 15 fps 输出，瓶颈是
5,038,848 像素 HR 扫描；首帧全部 gap，第三帧约 90% 像素已匹配。

```text
状态：2026-12-21 修复后镜像已在 Pi 3B 上跑通
状态：0.2.4 仍暂不开源，等小车到位后再发布
```

局限：只验证了同一块 Pi 3B V1.2；未验证 Pi 3B+ / Pi 4 / 其他 UART 适配器。
