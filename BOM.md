# SparkOS-Neuro-Symbolic V0.2.5 — Hardware Bill of Materials

**BOM revision:** 1.1  
**Date:** 2027-01-01  
**Scope:** the tested Raspberry Pi 3B configuration for SparkOS V0.2.5 (OV5647 camera, ROI/P4, Imagine, M/R methods and vertical MG90S servo).  
**Release image:** `SparkOS-0.2.5-rpi3-livehr-50mhz-imagine-roi-methods8-pca8.img`  
**Release kernel:** `SparkOS-0.2.5-rpi3-livehr-50mhz-imagine-roi-methods8-pca8-kernel8.img`

This is the hardware list for the V0.2.5 prototype. It is not a general robot BOM. Unimplemented or excluded parts are listed separately at the end.

---

## 1. Tested BOM

| Ref | Qty | Item / 器件 | Specification / 规格 | Role / 作用 | Status / 状态 |
|---|---:|---|---|---|---|
| B1 | 1 | Raspberry Pi 3B | V1.2, BCM2837, Cortex-A53, 1GB RAM; bare board | Main SBC; runs SparkOS and the camera loop | Tested; no fan, heatsink or enclosure installed |
| B2 | 1 | microSD card | 32GB-class; tested card is labelled `SPARKOS` | Boot partition plus raw store | Tested |
| B3 | 1 | microSD reader | USB card reader | Flash and inspect the card | Bench only |
| B4 | 1 | OV5647 camera module | 5MP, CSI ribbon cable | 2592x1944 RAW10 capture, ROI/P4 | Tested |
| B5 | 1 | PCA9685 module | 16-channel 12-bit I2C PWM controller | Vertical MG90S control on channel 0 | Tested command path |
| B6 | 1 | MG90S servo | 180-degree position servo, metal gear | Vertical tilt / camera angle | Tested; mechanical slip |
| B7 | 1 | 5V 3A load supply | Dedicated servo/load rail; 5V DC, 3A | PCA9685 V+ and MG90S power | Tested |
| B8 | 1 | 1000 uF electrolytic capacitor | Across the 5V load rail and common GND | Load-rail bulk decoupling | Fitted on tested setup |
| B9 | 1 | Raspberry Pi power supply | 5V 2.5A | Pi 3B power | Tested |
| B10 | 1 | USB-to-TTL serial adapter | CH340; 3.3V logic; 115200 8N1 | Console log and diagnostics | Tested |
| B11 | 1 set | Dupont jumper wires | Female-female and male-female as needed | I2C, UART, servo, ground | Tested |
| B12 | 1 | 3D-printed vertical gimbal base | Printed camera base and vertical bracket | Camera mounting and tilt axis | Tested; tolerance/slip |
| B13 | 1 | 3D-printed camera platform | Printed platform for the OV5647 board | Attaches the camera to the servo horn | Tested; tolerance/slip |
| B14 | 1 set | Servo horn and fastener | Horn, screw and platform fasteners | Transfers servo rotation to the camera | Tested; check tightness |
| B15 | 1 | Host PC | Any PC with USB serial and SSH/serial terminal | Flash, monitor and collect logs | Bench only |

### Notes on the BOM

- B1 is the single tested board: **Raspberry Pi 3B V1.2**, running as a bare board.
- **No active cooling fan, no heatsink and no enclosure were installed** on the tested Pi 3B. Do not assume a fan, heatsink or thermal case in this configuration; the board is open and the 5MP capture runs without added cooling.
- B2 carries both the SparkOS boot files and the raw store. A kernel-only replacement preserves the raw store; a full-card flash does not.
- B6 must be the **180-degree position** version. A 360-degree continuous-rotation servo will not hold a commanded angle.
- B7 and B9 are separate supplies. The servo rail is not supplied from the Pi's 5V pin.
- B11 includes the serial wires. The tested Pi 3B serial mapping is in §4.

---

## 2. Wiring and power

### 2.1 Camera

- OV5647 module connects to the Pi 3B CSI connector through its ribbon cable.
- The camera path uses BSC0. The PCA9685 uses BSC1/I2C1, so the two buses do not conflict.
- The 5MP livehr path uses double-buffered capture. The tested Pi 3B measured about 15 fps with the camera moving.

### 2.2 PCA9685 and vertical servo

| Connection | From | To |
|---|---|---|
| I2C1 | PCA9685 SDA/SCL | Pi 3B GPIO2/3 (BSC1) |
| Logic power | PCA9685 VCC | Pi 3B 3.3V |
| Logic ground | PCA9685 GND | Pi 3B GND |
| Servo power | PCA9685 V+ | 5V 3A load supply + |
| Load ground | PCA9685 GND | 5V 3A load supply - and Pi GND |
| Servo control | PCA9685 channel 0 | MG90S signal wire |
| Servo power | MG90S red | 5V 3A load supply + |
| Servo ground | MG90S brown | Common ground |
| Unused | PCA9685 channel 1 | Not connected |

Channels and firmware:

```text
channel 0 = vertical MG90S
channel 1 = unused (the supplied pan bracket binds)
```

The 1000 uF capacitor is across the 5V load rail and common ground.

### 2.3 Power sequence

```text
1. All power OFF.
2. Connect all signal and ground wires first.
3. Turn on the 5V 3A load supply.
4. Wait for the load rail to settle.
5. Turn on the Raspberry Pi 5V 2.5A supply.
6. Do not hot-plug the load supply while the Pi is running.
```

A hot-plugged load rail caused a Pi reset and a camera/live timeout on the tested setup.

### 2.4 Serial console

Tested Pi 3B mapping (measured, not assumed):

```text
Pi physical pin 8  = RX
Pi physical pin 10 = TX
Pi physical pin 9  = GND
Serial setting     = 115200 8N1
```

CH340 wiring:

```text
CH340 TX  -> Pi pin 8 (RX)
CH340 RX  -> Pi pin 10 (TX)
CH340 GND -> Pi pin 9 (GND)
```

The purple wire on the tested CH340 was the RX lead going to Pi pin 10. Verify the actual adapter labels before connecting power.

---

## 3. Actuator limits observed in V0.2.5

These are **body-layer limits**, not failures of the A-first judgment path or the M/R score selection.

- **Horizontal pan:** the supplied pan bracket binds; the servo stalls or buzzes before the intended range. Channel 1 is disabled and the horizontal servo is not part of this BOM.
- **Vertical gimbal:** the printed platform has tolerance and slip between the servo horn and the camera mount. The camera can be moved by hand and can settle in fewer physical positions than the commanded 80-100 degree sequence.
- **Open-loop:** SparkOS stores the commanded angle as M state. There is no MG90S angle feedback, current sense or stall detection in this build.
- **Symptom:** a changing `V2 SERVO cur=... delta=... new=...` line while the camera stays in fewer positions is evidence of mechanical slip/binding, not angle-selection failure.
- **Required improvement for a closed-loop body:** measured angle or encoder, current/stall detection, and an action-reached check.

---

## 4. Explicitly excluded from V0.2.5

| Item | Reason |
|---|---|
| Horizontal MG90S / pan servo | Pan bracket binds; channel 1 unused |
| Chassis, wheels, drive motors | No chassis/motor control in V0.2.5 |
| Audio input | Not implemented |
| Battery / mobile power system | Bench supplies only in this release |
| Camera enclosure / weatherproofing | Not tested |
| Separate health subsystem | Not implemented in V0.2.5 |
| Active cooling fan | Not installed; the tested Pi 3B is a bare board |
| Heatsink | Not installed |
| Cooling enclosure / case | Not installed |
| 5MP structure route | Deferred |

---

## 5. Software/hardware boundary

The tested configuration proves the camera, ROI, P4, Imagine, M/R records and serial angle-command path. It does not prove a closed-loop actuator, a chassis robot or a general-purpose OS.

- Code license: **AGPL-3.0-or-later**
- Paper/preprint license: **CC BY 4.0**
- Paper: <https://doi.org/10.5281/zenodo.25691645>
- Software: <https://doi.org/10.5281/zenodo.25691282>

See `README.md`, `docs/METHOD.md`, `docs/HARDWARE-RPI3.md` and `docs/CAMERA.md` for the software and wiring details.


