# Third-party notices

SparkOS itself is AGPL-3.0-or-later (see `LICENSE`). The camera port
contains code adapted from the following third-party project.

## rpi-hal 0.12.0

- Project: <https://github.com/joeferner/rpi-hal>
- License: MIT OR Apache-2.0
- Copyright (c) 2026 Joe Ferner
- Used for the bare-metal Unicam CSI-2 receiver, OV5647 register sequence,
  BSC0 I2C, VideoCore mailbox and camera power bring-up, adapted to AArch64
  assembly in `kernel/spark/camera.S` and its supporting documentation.

MIT license (the option selected for this adaptation):

```text
Copyright (c) 2026 Joe Ferner

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

The OV5647 640x480 register values carried by rpi-hal were originally taken
from the mainline Linux `ov5647` V4L2 driver (GPL-2.0). This note records that
provenance; the values were obtained through rpi-hal's MIT/Apache-2.0 source.
The 2592x1944 `ov5647_2592x1944_10bpp` table used by `CAMERA_FULL_RES=1` was
ported from the same Linux `drivers/media/i2c/ov5647.c` driver (GPL-2.0).

## Raspberry Pi firmware overlay

`boot/overlays/ov5647.dtbo` and the boot firmware blobs come from
<https://github.com/raspberrypi/firmware> and are distributed under
`LICENCE.broadcom`, which is included in the boot payload and SD images.
`ov5647.dtbo` was fetched from the repository's `master` branch on
2026-12-21.
