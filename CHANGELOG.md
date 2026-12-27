# Changelog

## 0.2.5 — 2026-12-27 (final)

- Final release: bare-metal A-first neuro-symbolic engine with live OV5647
  5MP/ROI camera path, P4 claim resolution, I-zone Imagine, executable
  M-zone methods, learned claim templates and R-zone effects/scores.
- Vertical angle actions are relative M deltas `-10/-5/+5/+10`; current angle
  is M state (starts 90), applied as `clamp(current+delta, 80, 100)`.
- Angle selection is pure M/R score driven; exact ties use action-table order.
  Trial bonus, avoid-previous and claim-margin tie-break were removed.
- Previous angle action credit uses the actual R reward delta of the next P4;
  angle actions write R kind12 (ROI-unit changes) and R kind13 (ROI gap).
- Servo serial diagnostics: `V2 SERVO cur= delta= new= id= score= trials=`.
- Final image `release/SparkOS-0.2.5-rpi3-livehr-50mhz-imagine-roi-methods8-pca8.img`
  SHA256 `3BD7E3866DFD55E968A813C8C22637FC653598D5092A8081BDF1D31308C666DC`;
  kernel SHA256 `FC31E1F398D8B2855555CCF27A7E8358AFA511D097FF5549D436D8ACC0A1EF6A`.
- Known body-layer limitation: the vertical MG90S/PCA9685 command path works,
  but the printed gimbal has tolerance/slip and no position feedback; the
  actual camera range can be smaller than the commanded 80–100 range. The
  horizontal pan bracket binds and channel 1 is unused.

## Unreleased — 2026-12-22 (reward rule correction)

- Pure reward-driven angle actions (2026-12-27): angle selection now uses
  only the M/R score (table order ties); trial bonus, avoid-previous and
  claim-margin tie-break were removed.  Angle action credit uses the actual
  `rew_total` delta and the angle action writes its own R kind12/13 effect
  records.  The candidate kernel is `build/.../kernel8.img` SHA256
  `FC31E1F398D8B2855555CCF27A7E8358AFA511D097FF5549D436D8ACC0A1EF6A`.
  Reader was not mounted, so the card was not updated automatically; this is
  the candidate for V0.2.5.
- Relative angle actions (2026-12-27): replaced absolute 80/85/90/95/100
  targets with M delta actions -10/-5/+5/+10.  Current angle is kept as state
  (starts 90), each action computes clamp(current+delta, 80, 100), and the
  selection still uses score + exploration bonus / avoid-previous.  Image
  `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine-roi-methods8-pca7.img`,
  SHA256
  `C0EC7274FDA65B5287D9041E48457F6D28EC1BE464B08A8F9C413963654576B3`;
  kernel
  `D3275FD7490259F2B21C3913118279B7B5730F821D1BC2C179722CFF670A0DC7`;
  boot
  `551DBD073EE207069A438FE69B9883EA84D452EAC7658427138AAE3A980C8A5A`.
  Reader was not mounted at build time; card was not updated automatically.
- Angle exploration fix (2026-12-27): angle selection now uses
  `score + 8/(trials+1)` and excludes the previous angle action, preventing
  immediate greedy lock-in.  Image
  `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine-roi-methods8-pca6.img`,
  SHA256
  `1AE8F31127F0ED3DA02C60BC26891A851B65523D6C7346ABD1C1B7F3E590BDD0`;
  kernel
  `98B98766109CEE9D807FA44965ECA3DB38F3152D2A74FF8B7A2B2499F774A9CD`;
  boot
  `97FDCEBB1BE9A012E3EB4B106F4797965556676DAFCA0045A5232304D26F20E9`.
  SparkOS card updated.
- Angle M-action table (2026-12-27): five vertical tilt actions
  (80/85/90/95/100) are M behavior records with internal trigger 3; scores
  are loaded/persisted via MSCR and selected highest-first, with claim-margin
  as the initial/tie preference.  The previous angle is credited on the next
  P4 outcome.  Image
  `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine-roi-methods8-pca5.img`,
  SHA256
  `634DB213C4609F4D35F099B00EFBE9135112B0C865CF1F2333BF92E04E218E86`;
  kernel
  `CBFF129614840008F35EBC609EF600DB81127D1526BE29FAD6D274626426F07A`;
  boot
  `A5652F43D0EC3EA93A283509D364463305C3F0392F123D707FC63D310CCEABD3`.
  SparkOS card updated.
- Adaptive vertical angle (2026-12-27): the P4 servo target is selected from
  the claim-score margin instead of fixed 95/85: winner A=90+clamp((A-B)/2,5,10),
  winner B=90-clamp((B-A)/2,5,10), tie scans 80/100.  Image
  `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine-roi-methods8-pca4.img`,
  SHA256
  `8039ABD9AF7A89FD7F1618A9F78EF91437E1F6207BA82C70910442092D9C6A5C`;
  kernel
  `1DB246F1F268D23F401D1FD431CB98BFFB27A10A9DF662BEF8AC88826CC68B5D`;
  boot
  `2577224DD63B259284F0FE9D7CB6A9BBEA552DCF6DDF8E931181816E6A3C373A`.
  SparkOS card updated.
- M-zone completion (2026-12-27): `kernel/spark/mzone.S` adds persisted
  `MMAP`/`MSCR` mapping and score records, R kind12 intervened ROI change and
  kind13 ROI-gap effect, reward-ranked method candidates from C groups, and
  Org/Avc class tracking.  Candidate methods replace the bootstrap path when
  available.  Live frames record their raw id and form C groups every 16
  frames.  Image
  `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine-roi-methods8-pca3.img`,
  SHA256
  `C9E1A0C79E6A1191276AD1023A8A676F970301454377DEBF6B337E439643DEE7`;
  kernel
  `BA2118BE06767A7F061661C98CA1A66557BA40F5606F912AA44FADF05CB148BA`;
  boot
  `8ED1C3AD04621EE3E85848332CE5D95906FC489C882555AB7C26D13730E4A07E`.
  The SparkOS card was updated with this kernel.
- P4 tie retry + vertical servo re-look (2026-12-27): a tied live P4 now
  clears `mchain_last_p4_try`, keeps `liveid_p4_hold`, and retries on the next
  frame with fresh ROI evidence.  The vertical servo alternates 95/85 on tie
  so the retry observes a new view.  Image
  `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine-roi-methods8-pca2.img`,
  SHA256
  `96585A41C4F014E052F7ACCCF4A76B8F047CD4734D38D0EB9D8074D38A30E7EE`;
  kernel
  `12317FC4F10DB6D6C11D74F1B765BCC74FDCA26A97157DBFC18D5A9A3A609AE8`;
  boot
  `9BCB4914401F3C5DEEB0004A64905EAF97F8AAF5D5A683CEFCE43D027C183C32`.
  Kernel-only:
  `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine-roi-methods8-pca2-kernel8.img`.
  The SparkOS card was updated with this kernel (old kernel saved as
  `kernel8.img.bak` on the card).
- SparkOS vertical servo integration (2026-12-27): `PCA9685=1` now centers
  channel 0 at 90 at boot and moves the vertical MG90S to 95/85/90 after P4
  claim resolution (winner 1/2/tie).  Horizontal channel 1 is unused.  Final
  image:
  `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine-roi-methods8-pca1.img`,
  SHA256
  `458647BA949154B741CA23FE1BD8AB50AFD6DDD3C9039376BBDC3AD1C269B615`;
  kernel
  `3DAD743C41213E56BD7B23E453EA6904198418B65C39FB1D07462C839CC03A3A`;
  boot
  `D366519E40A7541873292DE46BA05B7DBE63D68545A41A6D77306C1740FB23A5`.
  Kernel-only:
  `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine-roi-methods8-pca1-kernel8.img`.
  The PCA9685 code path is newly integrated and not yet hardware-verified.
- Serial wiring correction (2026-12-24): the user's measured Pi mapping is
  pin8=RX, pin10=TX (opposite the official pinout); purple CH340 receive wire
  goes to pin10.  Updated internal/08 manual, internal/09 terminology,
  HARDWARE-RPI3.md, BRINGUP-rpi3-zh.md and HANDOFF.md.
- Template eligibility output (2026-12-23): `tpl_print` prints
  `V2 TPL n=<slots> eligible=<n>` and per-slot name/label/count/success/fail/
  retired/eligible.  First boot is `n=1 eligible=0`; second boot on the same
  card reloads the template and shows `eligible=1 count=2`.  Final image
  `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine-roi-methods8.img`, SHA256
  `2459F08F30A7F3953485D3534B0961A6A970E932B4AB019EA219C67B716C4AB0`;
  kernel `90343B9E353534DAFA96258E76EFF38D836F74C803C41E549B06316702B40577`;
  boot `5B911F76F1FCB4CBC9B9A1E813BD8A06C630796E4ACC1F639F75CF4D9CA44A01`.
  Kernel-only:
  `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine-roi-methods8-kernel8.img`.
  Terminology/manual updated:
  internal/09_SparkOS_术语表.md, internal/08_SparkOS_说明书.md.
- Learned template policy v1 (2026-12-23): 32 individual zone-12 templates
  indexed by a marker-pointed table; semantic names (TARGET/BACKGROUND,
  P4_PREV/P4_CUR); running-average prototypes; eligibility count>=2 and
  `2*success-fail>=2`; ties penalize both labels; two failures with
  fail>=success retire; eviction prefers retired then least-observed.  Final
  image `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine-roi-methods7.img`,
  SHA256
  `040F71B7B5FEC2F4290501387600BC6A1E960ED2E2110726A31C14D247B79874`;
  kernel
  `3367A660907F3A574C9B58B851D6DDCD2D5E8DAAF21740ED21A1B98DC2E56F0B`;
  boot
  `4FE635C54BBD7D5E37502F64BA0A8A4D155FFBA9EFE4524B79434EC9B7DB122F`.
  Kernel-only:
  `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine-roi-methods7-kernel8.img`.
- Learned ROI templates (2026-12-23): `kernel/spark/tpl.S`.  Four-slot
  zone-12 template table, `TPLINK1` marker label, FNV claim labels, running
  average prototypes, support refs, boot reload.  A winning P4 updates the
  winner label and learned prototypes replace matching raw claim buffers.
  Method demo prints `V2 TPL n=1`.  Final image
  `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine-roi-methods5.img`, SHA256
  `4338527B7FF48A11F4DFC21ED629A9CB177F256900EACD061BED862E3D32045E`;
  kernel `386917C78BB6985D42D3787F3396BE2B51D9D87953FA19E2D469EFD6353AACF2`;
  boot `12A1C8245252011C485531CB77B4D99F025D3F3B2E2972DB6CBBB1FBDA4F1FF1`.
  Kernel-only:
  `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine-roi-methods5-kernel8.img`.
- Same-scale ROI claim templates (2026-12-23): live keeps a per-frame
  whole-center ROI fine template (192-byte 16x12 units).  A liveid P4 sets
  claim A = previous frame template, claim B = current frame template and
  `liveid_p4_hold`; the next frame's method ROI is the same-scale evidence for
  `mclaim_compare`.  Final image
  `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine-roi-methods4.img`, SHA256
  `C50AF891BDA5651A67543CB7AB8E87CE6EBCA4C9F8A99C7288EDD2406B7F6015`;
  kernel `8F795AD6A1FB916B26E7BEBEE08481DD33BC998B463B35E774536B65BC60CDF3`;
  boot `B93A7A1AE4CB085C06E74DCC57B854110A0DC842BAA4FC1B173408F54C206128`.
  Kernel-only:
  `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine-roi-methods4-kernel8.img`.
  Demo still ca=192 cb=150 win=1.
- Claim-vs-claim P4 resolution (2026-12-23): liveid snapshots previous/current
  192-byte structure claims; method ROI action compares both against the fine
  ROI units (`mclaim_compare`, byte similarity; winner A/B/tie).  P4 closes
  only on a non-tie winner.  Method demo creates A=bright/B=background ROI
  claims and reports `ca=192 cb=150 win=1`.  Final image
  `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine-roi-methods3.img`, SHA256
  `6127F29B97CF5D544FBB0671DA1B69A8CD90439CE160194DD0500BAF3A4BB581`;
  kernel `A7760EF950EAEB7550A27F59407968EFE41B4AB4D22B1F021F54CCCBFFDBC41F`;
  boot `2FC53AF6A3F0D859C990CB3C82043B72998B6D4CD317421CE7B1C829FBA6B9F0`.
  Kernel-only:
  `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine-roi-methods3-kernel8.img`.
  Live claims are global structure codes vs fine ROI evidence (scale mismatch
  remains a later template problem).
- Method scheduler v1 (2026-12-23): P4 ROI evidence now uses the produced ROI
  root, not the A/N `match` reuse count (fixes hardware P4 ok=0 with valid
  root).  Live scheduler `mchain_live_step` maps `whole_center` to ROI
  (`center*162-80`, `center*162-60`, clamped) for liveid P4, and on every
  eighth live frame runs gap/Imagine for the first open structure-unit gap.
  Full image
  `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine-roi-methods2.img`, SHA256
  `F6D7A4C334EE0C12614D460E75C2D10FC0DF4BD619B65256B6CE01E3D53BFAFE`;
  kernel `E1DDC1493B7A008015D906071893B52CC72A58AF0FC32E438BD8EF9CC5CDF93B`;
  boot `AD9A4280BC86EC8B1319211E6393D374BA7B5F4993F725F43325C869912335E0`.
  Kernel-only replacement:
  `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine-roi-methods2-kernel8.img`.
  P4 evidence is still root existence, not claim-vs-claim comparison.
- Method-layer live candidate image (2026-12-23): full bootable image
  `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine-roi-methods.img`, SHA256
  `DEC1C98DC90A23F75FCD6F77E79E8D9B79340CD1BADCE22D7BD42237EE37B96B`;
  kernel SHA256
  `BB0A651E9EA89DE307FD389D3EBFD048A2698EBE4A9135F72DB5D8660D5043EA`;
  boot partition SHA256
  `E8ABCBEE94C43DD5B02648A9BA4AC9F07A2F1E8CBA5B367D2871653FB162542D3`.
  Kernel-only replacement:
  `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine-roi-methods-kernel8.img`.
  Boot path runs the P4->ROI and gap->Imagine method chains before the camera
  when `METHODS=1`; live P4/gap polling is not yet wired. Not flashed.
- Executable method/behavior layer v0 (2026-12-23): `kernel/spark/method.S`.
  M-zone records now carry action kind/trigger/ROI geometry/method id
  (`BEH1`).  `mchain_chain_build` selects `INSPECT_ROI` for a P4 trigger and
  `IMAGINE` for a gap trigger; `mchain_dispatch` executes them, closes the P4
  or gap with the normal reward path, and writes method success/failure R
  records.  `METHODS=1` requires IMAGINE+ROI+fullres and routes the boot
  Imagine path through the chain.  QEMU `make test-methods` output:
  `V2 METHOD trig=p4 action=roi ... ok=1 p4=closed`,
  `V2 METHOD trig=gap action=imagine ... ok=1 gap=closed`,
  `V2 METHOD ok=2 fail=0`.  Live P4/gap polling and live ROI-target mapping
  are not yet wired; see `docs/METHOD.md`.
- ROI live candidate image (2026-12-23): full bootable image
  `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine-roi.img`, SHA256
  `D87EF0544B391A740DB95657EC0F11B7D5777A976F3B252208765301E3770E2F`;
  kernel SHA256
  `386C3BBA8927291DD33F0840B1E4D40CB0DDAB79FA83460E30A10E9FB3B944D0`;
  boot partition SHA256
  `EB845204A4662E7CAEDA9EEA59E2780B675081908F3CBCEB7A56671213AA76C5`.
  Kernel-only replacement:
  `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine-roi-kernel8.img`. Flash
  candidate only; real-camera ROI tracking is not yet hardware-validated.
- ROI attention layer v0 (2026-12-23): `kernel/spark/roi.S`.  A 64x48 luma
  grid over the full-res RAW16 frame selects a 160x120 ROI by motion (brightest
  moving block) or brightness; the ROI is sampled into 16x12 RGB at 10px cells,
  encoded as 16 structure units and judged through the normal A/N path.  The
  zone-11 ROI root carries bbox/center, unit ids and the 16x12 crop.  Live HR
  builds call `roi_live_step` after `livev4_frame` when `ROI=1`; default builds
  are unchanged.  QEMU: `make test-roi` reports center 1020,820 (mode=2) then
  1500,1020 (mode=1).  No per-frame ROI C/W midx group yet (MIDX_MAX=128); the
  root is the ROI C/W container.  See `docs/ROI.md`.
- Imagine live candidate image (2026-12-23): full bootable image
  `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine.img`, SHA256
  `368F5C73665E25433A399CBFDFF9579A591D9F24C78A6D14385A84E0D4B84CB1`;
  kernel SHA256
  `54A9F021BD940B5108F563A3C64B9B8B6CA9E36D64ECF455239E98F37551790F`;
  boot partition SHA256
  `0CF8CA4A12CFE3B0AD7933002165DE43E1162947D67E80F3C97EEE8D8ABD3FAA`.
  Kernel-only replacement is
  `release/SparkOS-0.2.4-rpi3-livehr-50mhz-imagine-kernel8.img`. QEMU expects
  `V2 IMAGINE ... is=10 isnt=2 ... gaps=8 edges=57 fwd=3 rev=3 p4=1` on first
  boot and `V2 IMAGINE loaded edges=57` on a later boot. Full image resets
  raw store on flash; kernel-only preserves it. Not flashed yet.
- Imagine engine v0/v1 (QEMU-verified): I-zone 32x32 image (4x4 tiles of 8x8
  pixels, every pixel stores an A raw id), C/W palette group, 8 coverage gaps
  closed through the ordinary gap-close +1 path, 10 IS / 2 ISNT group indexes,
  57 explicit reason edges (supports/refutes/grounds) with forward+reverse
  lookup (`fwd=3 rev=3 p4=1`), task `0xA1` +1, marker-based idempotence on later
  boots, and host PPM export
  (`FC637C7788F7CAED1DEDD1D2973C808A1A2B5334E1B2DC87CE52BC837594A07E`).
  `IMAGINE=1` also runs as a boot-time pass before the camera when
  `CAMERA=1`; it is a deterministic gap-driven composition, not a general
  image search or camera-content imagination yet. Build/test:
  `make BOARD=rpi3 IMAGINE=1 all`, `make test-imagine`; see `docs/IMAGINE.md`.
- SDHOST high-speed switch now reads the CMD6 SWITCH_FUNC status as the
  actual 64-byte (512-bit) block, then raises the clock to 50 MHz
  (div=3).  On hardware the boot probe reports
  `multi=1 stage=8 readback=1 cfg=1294 div=3 hs=6 hsok=1 sw13=3 sw16=1 hsts=0`.
  Final live image SHA256
  `A2C9A85E35FF2712CF33B28CFF0E57E5A3AD6E34890C37B69B7B0B2473B9AD93`.
- After CMD25/CMD12 the multi-block path now waits for the card READY state
  via CMD13 before returning/readback; CMD25 data completion alone did not
  guarantee the last block was readable. Boot probe now distinguishes
  readback failure (2) from data mismatch (3). Image SHA256
  `A2C9A85E35FF2712CF33B28CFF0E57E5A3AD6E34890C37B69B7B0B2473B9AD93`.
- Clear stale SDHSTS DATA_FLAG before commands and added a boot-time
  256-block CMD25 probe that reports multi/stage/readback/SDHCFG/SDCDIV and
  permanently falls back to single-block on failure. Live image SHA256
  `0A73800DBD9310EBBA36D19EAC93E52E69F7331584C9D91A49F4B0D0ECA4777A`.
- CMD25 now follows the SDHOST PIO block handshake: DATA_FLAG after the
  command, then BLOCK_IRPT per 512-byte block, one block at a time, with the
  block interrupt cleared before the next block. This fixes hardware CMD25
  failures that QEMU did not expose. Live image SHA256
  `C2E25E2577E1F3FD86F325E19C11D47B7349D0A911CA9EA8469DB44BAE33FD15`.
- Fixed CMD25 stop ordering (CMD12 before ready wait) and added permanent
  single-block fallback when a multi-block stage fails; lowered the CMD13
  timeout. Raw-store format v6; live image SHA256
  `19B53A016B9513F1A103B827B92D9C770CBCC674A97B74BDE30E3C33B8167E9B`.
- Raw-store write path is now write-back: 128 raw records accumulate in RAM
  and flush with a CMD25 multi-block write. Bucket table updates are deferred
  and flushed as two CMD25 writes (256+256 blocks). SDHOST enables CMD6
  high-speed mode and raises the clock to 50 MHz on success. Raw-store format
  bumped to v5 (first boot formats the raw area).
- Live HR image `rpi3-camera-tp0-st0-fr1-livehr1/kernel8.img`
  SHA256 `DB43307F5E1FDB73407761597D0A6387677127987DA2BAAB7D57243C16C18417`.
- SD performance: RAM bucket table cache (write-through), dirty-cached raw
  count/MIDX metadata flushed at live reports, `ard_judge_id` fast path (no
  duplicate raw add/find), 4-bit SDHOST data bus, and fast SDEDM write-complete
  polling with CMD13 fallback.
- Optimized live HR image: `rpi3-camera-tp0-st0-fr1-livehr1/kernel8.img`
  SHA256 `AA5BE2B6FC5249C557FA54C069142BBC1622AC3171DD2AB5545C54745A78926B`.
- Raw-store format bumped to v4 for the live-scene HR image; MIDX is persisted
  in raw-store linked records. Live HR image flashed:
  `rpi3-camera-tp0-st0-fr1-livehr1/kernel8.img`
  (SHA256 `6EF105BDB91B4055F97D94B80627EB3E97398B3DA7ED0029CD2A1F76A44FC54D`).
- MIDX owner index migrated from RAM arrays to the SD raw store: linked
  raw records in ZONE_MIDX, superblock head/tail/count/seq, accessor-based CW
  paths and labels. SDHOST selftest adds `V2 ARDDISK MIDX n=2 t=1,2 label=...`.
- Raw-store format version is 3; D angle index and session counters still RAM.
- V4 A/N/U/R and gap state moved into per-raw SD header flags; `an` is now
  only a counter/limit. A/N/U/R index arrays are no longer filled.
- Removed the live HR 80-frame reset; whole and frame-link source tables were
  retired (write-only) and replaced by unbounded counters. Gap limit raised for
  frame judges.
- R records widened to 12-byte payloads with 32-bit time and raw reference.
  Object label expectations updated.
- QEMU boot/camera/SDHOST tests pass; card validation kernel rebuilt.
- V4 raw ids and time fields widened to 32-bit in `judge.S`, `main.S`, `midx.S`,
  `cw.S`, `objid.S`, and `camera.S`; raw access goes through `ardapi.S`
  (`ard2_add/find`, header getters, payload copy, label cache).
- `arddisk.S` now carries a per-raw label field and 20-byte header, and exposes
  `arddisk_get_zone/t/len/label` and `arddisk_copy_payload`.
- SDHOST selftest runs the full structure judge against the on-card raw store:
  `V2 ARDDISK V4 match=0,16`. The live HR camera start now calls
  `arddisk_init` (storage init + raw store), so live V4 raw records use the SD
  backend.
- Still pending: migrating the V4 index/A/N/U/gap/whole/frame_link/midx tables
  off RAM, widening R-record raw refs, and removing the 80-frame live window.
- Added `arddisk.S`: SD raw-record store with a 65536-entry hash table,
  2-sector slots, 32-bit raw ids, duplicate detection and find. QEMU selftest:
  `V2 ARDDISK add=1,2,1,3 find=1,3,2`. Verified on the real Pi 3B with
  the inserted 31.9 GiB card. V4 index/gap/whole tables still RAM.
- Added `storage.S`: raw SD superblock at LBA 0x20400 with a persistent
  reward ledger; live HR initializes/loads it and saves every 16-frame report.
  QEMU selftest: `V2 STORAGE reward=305419896`. Ard tables are still RAM.
- Added `sdhost.S`: polled BCM2837 SDHOST block driver, 1-bit PIO,
  single-block read/write, CSD capacity parsing. QEMU selftest on 128 MiB
  SDSC and 4 GiB SDHC images: `V2 SDHOST ready=1 high=1 sectors=8388608
  read=1 write=1 readback=1`. Added `make test-sdhost`. SD-backed Ard tables
  are not implemented yet.
- Live V4 now keeps `rew_total` across the 80-frame V4 window and adds a
  previous-frame P4 check: structure kind + whole center; different kind with
  the same center opens a P4 (-1), returning to the same kind closes it (+2).
  The live report includes `p4=`; the identical-frame selftest reports `p4=0`,
  and the dedicated P4 selftest reports `open=1 close=1 reward=129`. Persistence
  across reboot still needs an SD storage layer.
- Per the current owner rule: gap open 0, gap close +1, P4 contradiction
  open -1, P4 contradiction close +2. Gap close previously used +2; `judge.S`
  now adds +1 on `gap_close`. `prob_open` P4 -1 and `prob_close` +2 are
  unchanged; P1/P2 problem close remains +2.
- `NS JUDGE ... CLOSED=4 REW=4`; live V4 two-frame selftest reports `reward=128 p4=0`.
  Live V4 status shows `gap`, `closed`, `open`, and `rew`.

## Unreleased — 2026-12-22 (object layer 1-8 foundation)

- Added `midx.S`: OS-native multi-target owner/from indexes with FNV-1a
  labels over kind, flags, ref and target payloads (`0x1f` separated). Every
  whole-A is now also a real multi-target A index with `MIDX_FLAG_WHOLE`;
  the legacy side table remains.
- Added partial structure coverage: four frames now give
  `V2 STRUCT frames=4 units=64 match=42 gaps=22 whole=2 frameR=4 ridx=4`.
- Added `cw.S`: C groups from whole-A structure unit-set Jaccard similarity,
  W whole indexes, M-zone method mapping and derived C-group method lists.
  Boot: `V2 CW groups=1 wholes=1 methods=2 wlabel=86765274`.
- Added `whole.S` object bind (nonzero direction cells → bbox/area/center/
  `W<area>`): `V2 WHOLE area=140 bbox=1,1,14,10 center=7,5 label=W140`.
- Added `objid.S` object identity/P4: A/B same structure kind, C/D different
  kind but same center trajectory → `conflict=3`; writes R kind=12 and reports
  its FNV label via `raw_label`:
  `V2 OBJECT kindAB=1 kindCD=0 indCD=1 conflict=3 multi=3 rlabel=846349946 nested=2593255457`.
- 640 camera path now calls the structure judge after color; 5MP remains
  color-only (explicit deferred route).
- Added action/readback demo using existing actuator/sensor-pattern chain:
  `V2 ACTION moveOther=1 blocked=0`. Real servo/audio/touch drivers remain
  hardware work.
- Added `raw_label` and a persistent `r_labels` cache; W labels nest the C
  label through `MIDX_FLAG_REF_INDEX`; v311 demo now writes R kind=13..16
  events. Current `V2 R recs=19`, CW `wlabel=86765274`.
- Added `levels.S`: coarse 4-unit and 1-unit direction levels derived from the
  fine 16-unit frame, with `V2 LEVELS l4nonzero=24 l1nonzero=11 l1first=2`.
- Added `predict.S`: per-position transition candidate-set prediction over
  the 192 structure bytes; `V2 PRED hits=324 total=576`.
- Added `structgen.S`: general-size color-frame structure encoder (fixed 16
  cells, up to 4096 pixels) with `V2 GEN same=1` and a Python-checked 8x8
  `V2 GEN8 same=1`.
- R records with a nonzero ref now nest the referenced raw label; object R
  kind=17 reports `nested=2593255457`. W labels also nest the C label.
- Added `pca9685.S`: BSC1/I2C1 PCA9685 init/set-servo API. `PCA9685=1` adds
  an actuator-table entry; command low byte = channel, high byte = angle. It
  is not hardware-verified. Audio/touch drivers and 5MP structure remain
  open.

## Unreleased — 2026-12-22 (restored direction-field structure layer)

- Restored the V4 direction-field encoder as a color-input structure layer:
  luma is `(R+G+B)/3`, the original center-difference direction codes (0/1-4,
  threshold 4) are computed on 16x12, and each frame yields 16 units of 12
  bytes. A grayscale RGB frame reproduces the Python encoder input exactly.
- Added `encode_units` and `judge_frame_struct` in `judge.S`. The structure
  judge uses V4 `ard_judge` for the 16 units, whole-frame raw, whole-A for
  partial matches, source links, R index and a new R kind=11 structure frame
  record. Struct counters/IDs/targets are separate; whole/source-link tables
  are still shared with the color layer.
- Added `V2 STRUCT` boot demo with two RGB frames that have identical luma but
  different RGB. They match 16/16 direction units:
  `V2 STRUCT frames=2 units=32 match=16 gaps=16 whole=0 frameR=2 ridx=2`.
  The structure layer is not yet connected to C/W groups, object records or
  5MP HR; these remain the next step.

## Unreleased — 2026-12-22 (HR performance pass)

- rpi3 now boots with an identity-mapped MMU and D/I caches.  RAM
  0x0-0x3C000000 is Normal WB WA, 0x3C000000-0x40000000 and
  0x40000000-0x80000000 are Device.  Caches are clean+invalidated by set/way
  before the uncached BSS clear; existing camera clean/invalidate helpers now
  take effect.  virt builds remain MMU-off.
- New `hr_process_raw16` pairs the two equal-colour pixels of each 2x2 Bayer
  row, writes hit bytes in groups, updates current bits only for new colours,
  and skips the 2 MiB bitset merge when no new colour appeared.  64-bit merge
  and packed RAW16 stores.  The live path no longer writes/reads the 15 MB RGB
  frame.
- Exact unchanged-RAW10-frame fast path: `hr_compare_raw` compares the raw
  capture with the previous raw frame; identical frames fill the hit bitmap
  and counters without the 5M-pixel scan.  QEMU fast-path self-check prints
  `V2 CAMERA HR FAST same=1 diff=0 identical=5038848`.
- `CAMERA_LIVE_HR` now double-buffers packed RAW10: after each frame-end
  event it hands the completed buffer to the CPU and switches Unicam to the
  alternate buffer, so capture and HR processing overlap.  Only the initial
  warm-up frame is discarded.  If processing overruns a frame, the stale PI0
  is cleared and the loop waits for the next full frame rather than exposing a
  partially written buffer.
- Real Pi 3B result (2026-12-22, camera being moved, `matched=5038848 gaps=0`):
  frames 8-21 `t_ms=597,663,730,796,863,930,996,1063,1130,1196,1263,1329,1396,1463`;
  13 intervals = 866 ms, 66.62 ms/frame, about 15.01 fps, matching the
  15.008 fps sensor rate.
- Existing camera/DMA cache invalidation and boot cache handling are relied on
  for coherence.

## Unreleased — 2026-12-22 (NS methods + grayscale removal)

- NS method path now carries the Python MethodBook semantics needed by a
  single subject: every neural action writes back a predicted event code
  (resolution/contradiction/None); methods with positive predicted reward are
  selected; method use records the actual V4 delta; a use without +2 retires
  the method. `NS GRID` now reports `methods=4 retired=0` on the fixed episode,
  and a dedicated selftest prints `NS METHOD select=1 use=1 retire=1`.
- Added `ns_method_use` helper for the use/retire logic and R events
  kind=5/6/7 with predicted/delta payloads. `V2 R recs` is now 15 before the
  F-zone postlude (3 judge-demo + 1 task + 4 hypothesis + 4 method-learned +
  3 selftest records).
- Removed the grayscale F-zone path entirely: `encode_units`, `judge_frame`,
  `judge_frame_angle`, `r_frame_rec`, `R_KIND_FRAME=8`, the 16-unit side
  buffers, and the camera grayscale downsampler/selftest. `judge_frame_color`
  (192 RGB pixel units, R kind=9) is now the only 16x12 F path; angle is
  attached through `judge_frame_angle_color`.
- Boot `frame_demo` now uses two color 16x12 frames:
  `V2 FRAME frames=2 units=384 match=96 gaps=288 whole=1 frameR=2 ridx=2`.
  Camera selftest expects color angle output `d_idx=384 cell0=24`, and the
  HR selftest at that stage reported `rrec=18` (current `rrec=22` after v311 R
  events). `make test`, `make test-camera` and
  `make test-camera-fullres` pass on QEMU.

## Unreleased — 2026-12-21 (on top of 0.2.4)

- OV5647 camera path (optional, `BOARD=rpi3 CAMERA=1`): new `camera.S` ports the
  bare-metal rpi-hal/Linux path for the Camera Module v1. It powers CAM_GPIO0
  and Unicam1 through the firmware mailbox, drives BSC0 on GPIO44/45, applies
  the 640x480 packed-RAW10/SBGGR10 two-lane OV5647 tables, arms Unicam1,
  captures one 384000-byte frame into BSS. The first version averaged 2x2 Bayer
  quads and 40x40 source blocks to 16x12 grayscale and called `judge_frame`;
  that was later switched to the color path below. The default
  build remains camera-off, so QEMU `make test` is unchanged. New QEMU
  conversion selftest: `make test-camera`. On 2026-12-22 the 5MP test-pattern
  image captured on a real Pi 3B and the HR F layer processed 5,038,848
  pixels; the 640x480 test/live images have not each been separately
  verified.
- `kernel/board/rpi3/config.txt` now sets `camera_auto_detect=1` and
  `core_freq=250`; the boot payload includes `ov5647.dtbo`.
- F-zone source links: every `judge_frame` call now persists its 16 unit raw ids
  in `frame_link_n` / `frame_link_frame` / `frame_link_t` / `frame_link_units`
  (including fully matched frames). String unit names, prediction, rough
  levels, general frame sizes and whole-A consumption remain unported.
- F-zone color extension: `judge_frame_color` takes a 576-byte 16x12 RGB
  frame and 192 direct pixel units, one 3-byte RGB pixel per unit; color
  frames use R record kind=9 with total=192. A/N matching now compares actual
  RGB pixel values at the 16x12 block resolution, not direction codes. The
  hardware camera path uses per-channel Bayer block averages
  (`ov5647_downsample_color`) instead of the grayscale average, and
  `make test-camera` checks RGB sums, first/last pixels and a second identical
  color frame matching 192/192. The grayscale path (16 direction units) and
  all existing `make test` lines remain. Supporting changes: raw ids become
  16-bit in index/A/source-link/whole/R storage; ARD2_MAX/IDX_MAX/AN_MAX and
  whole/link capacities are raised for 192-unit frames. The F zone compares
  16x12 blocks, so block color is the intended granularity; per-pixel
  demosaic and display are not part of this path. Real-Pi verification is
  still pending.
- Live 5MP + HR F (`CAMERA_LIVE_HR=1`, `CAMERA_FULL_RES=1`): capture one
  full 2592x1944 frame, run the 1x1 5,038,848-pixel HR F layer, print, then
  resume the receiver and repeat with no time limit.  HR processing is slower
  than the camera's 15 fps, so the achieved processed-frame rate is reported
  through `t_ms`.  The legacy gray F-zone demo is skipped in this image.
  Image: `SparkOS-Neuro-Symbolic-0.2.4-rpi3-camera-5mp-livehr.zip`. 2026-12-22
  real Pi 3B: frame 1 t_ms=123, frame 2 t_ms=8519, frame 3 t_ms=16981,
  frame 4 t_ms=26309; HR pass about 8.4-9.3 s per frame (~0.11 fps), while
  the sensor remains at 15 fps.  First frame matched=0, third matched
  4,557,614/gaps 481,234.
- Continuous 5MP live frame counter (`CAMERA_LIVE=1`, `CAMERA_FULL_RES=1`,
  live/no test pattern): VTS=2050 gives 15.008 fps at 2592x1944.  After one
  discarded warm-up frame it counts frame-end packets indefinitely, with no
  time limit, printing `V2 CAMERA LIVE frame=N t_ms=...` per frame.  It does
  not run the HR F layer per frame (HR is slower than 15 fps and was validated
  on a single frame).  New image:
  `SparkOS-Neuro-Symbolic-0.2.4-rpi3-camera-5mp-livecount.zip`. 2026-12-22
  real Pi 3B: frame 1 t_ms=63, frame 15 t_ms=996, frame 23 t_ms=1529;
  average 1466/22 = 66.6 ms -> about 15.0 fps.
- Camera frame-drain fix: `unicam_wait` now discards the first frame,
  re-latches at the first frame end after a 100 us drain, captures a second
  steady-state frame, waits 100 us again, then stops Unicam (`CPE=0`) so later
  frames cannot overwrite the buffer.  The line counter does not reach the
  programmed height across frames (it resets/cycles), so full-res accepts
  1943/1944 and prints the line-1943 non-zero byte count as `last=`.
- Camera first-frame fix: `ICTL.LIP` is now set in `unicam_arm` after CPE and
  before the sensor starts streaming.  Previously it was set in `unicam_wait`
  after the `stream=1` serial print, so the first 5MP frame started mid-stream
  (1853 of 1944 lines, status 0x8c003, error=0).
- Camera full-res table fix: the 86-entry `ov5647_2592x1944_10bpp` table was
  accidentally emitted as 6-digit `.word` values instead of 8-digit
  `(reg<<16)|value`.  I2C ACKs were still returned, so `stream=1` was printed
  while the sensor was programmed at wrong registers (no frames).  The table
  is now verified 86/86 equal to the Linux source.
- Camera stream bring-up fix: full-res stream-on now writes MIPI_CTRL00=0x34
  (Linux clock-noncontinuous stream-on value); the Unicam CSI lp clock is
  changed from 50 MHz to 100 MHz (CM_CAM1 divider 2.5, 0x2800), and
  `core_freq_min=250` keeps the VPU at Linux's minimum.  Earlier 5MP runs
  showed `detect=1 stream=1 but lines=0/status=CS/timedout=1`.
- Camera alignment fix: the OV5647 `.word` tables must be 4-byte aligned
  between label shifts. A shifted `ov_oe_table` at an odd address caused an
  alignment fault in `ov_apply` after `detect=1` on the real Pi. Added
  `.align 2` before the table block. The rpi3 sync-exception handler now
  prints ESR_EL1/ELR_EL1/FAR_EL1/SPSR_EL1 and halts instead of retrying the
  same instruction forever.
- OV5647 5MP path (`CAMERA_FULL_RES=1`): adds the Linux-backed 2592x1944
  packed-RAW10 mode (3264-byte line stride, 6,345,216-byte frame), full-frame
  `hr_unpack_raw10` / 2x2 RGB expansion, and the high-resolution F pixel
  layer. The layer sees all 5,038,848 pixels as direct 3-byte RGB units but
  does not create per-pixel Ard raw/A/N/whole-A/source-link rows: it uses
  24-bit color seen/current bitsets, a per-pixel hit bitmap, counters and an
  R record kind=10 with 24-bit matched/total. `make test-camera-fullres`
  checks first=193,1,0 last=230,229,37, m1=0/g1=5038848 and
  m2=5038848/g2=0. 2026-12-22 real Pi 3B test-pattern run: `lines=1943
  status=0x0008c003 ista=0x00000005 timedout=0 error=0`, `HR nonzero=1787
  last=1785 matched=0 gaps=5038848 hrFrames=1`. The `last=1785` value
  confirms the final 3264-byte line has data; visual RGB/display is still
  unverified.
- F-zone angle/D-zone attachment: `judge_frame_angle` attaches an IEEE-754
  32-bit angle (passed as bits in w3) to the last frame by adding a D-zone raw
  (zone 7) and one D index (kind 4) per unit, targeting the matched raw on a
  hit or the unit's own raw on a gap. `angle_get`/`angle_attach` expose the
  numeric relation; D-index slots and target counts are checked by
  `make test-camera` (30.0f/31.5f recover to 41f00000/41fc0000). String D
  labels such as `D_30.0` are not ported.
- F-zone frame adaptation (16x12 grayscale): `encode_units` now has a caller.
  Added `judge_frame` (whole frame raw -> 16 units -> per-unit `ard_judge`),
  `r_frame_rec` (frame R record kind=8, fields frame raw/matched/total/t) and
  `whole_add` (whole-A group side table for the 16 unit raws). A whole-frame
  R index uses a new index kind=3. The test frames add:
  `V2 FRAME frames=2 units=32 match=12 gaps=20 whole=1 frameR=2 ridx=2`.
  ARD2_MAX 64 -> 128, IDX_MAX 64 -> 256; the A-table arrays hold 64 entries,
  with the legacy limit 8 kept for the original demos and raised to 64 inside
  `judge_frame`. `r_rec` now zeroes all 8 record bytes before filling.
  The original V2 prefix remains unchanged; the F-zone postlude is QEMU-verified
  only and has not been re-run on the Pi 3B.
- fix the raw-id sensitivity in the NS seam: `ard_judge` used callee-saved
  x23/x24 without saving them, so `ns_run`'s next-cell position (w23) became
  the new raw id. With the deferred R log the ids happened to be 2..8, which
  produced the old `NS GRID reached=1 steps=7 ...` line; R records written
  during the loop shifted the ids and the episode stopped reaching the goal.
- preserve x23/x24 in `ard_judge` and x21/x22 in `idx_add` (the latter had
  corrupted the gap zone and the A-index timestamp when called from `ard_judge`)
- NS R events are now written directly with `r_rec`; the deferred `ns_ev_*`
  buffer is removed. `make test` now covers that path, and the test pins the
  exact NS GRID and NS JUDGE lines.
- `prob_close` now pays +2 (resolution), matching Python V4 `close_problem`;
  P4 still opens at -1. Problem-ledger R events remain unported.
- save/restore x27 in `ns_run` (the function uses w27).
- erratum: the 0.2.4 NS GRID line `reached=1 steps=7 cells=6 open=4 closed=2
  hyp=2 methods=0 retired=0` was an artifact of the raw-id bug.
- QEMU (virt + raspi3b) output now:

  ```text
  NS GRID reached=1 steps=8 cells=5 open=1 closed=4 hyp=4 methods=0 retired=0
  NS JUDGE A=4 U=5 GAP=5 CLOSED=4 REW=8
  V2 LOOP ticks=8 reads=8 units=8 gaps=1 ACT=2
  V2 R recs=8
  ```

  (3 judge demos + 1 task + 4 hypotheses; the shorter NS episode leaves room
  in the A-table so the sensor loop opens one more gap: gaps=1, not 0)
- the 2026-12-21 fixed image was run on the same Pi 3B V1.2 on 2026-12-21;
  from `SparkOS-Neuro-Symbolic` onward the serial output matches QEMU raspi3b
  token-for-token, including `V2 LOOP ... gaps=1 ...` and `V2 R recs=8`.
  Raw log: `docs/serial-2026-12-21-rpi3-fixed.log`.
- 0.2.4 remains unpublished.

## 0.2.4 — 2026-12-18 (pre-fix build; see the Unreleased entry above)

- R-zone audit: hypothesis and method learned/used/retired events now produce
  deferred R records (kind 4/5/6/7), flushed after the NS episode
- R raw records are indexable at most once (`idx_add` guard)
- Ard record capacity raised 32 -> 64
- `V2 R recs=N` output; the pre-fix boot printed `V2 R recs=6`
- not yet ported: R labels, frame R indexing, v311/P4 R events; see docs/R-ZONE.md
- real Pi 3B run 2026-12-18: `V2 TASK ...`, `V2 R recs=6`, `V2 done`
- 0.2.4 not published yet; release after the robot body arrives

## 0.2.3 — 2026-12-18

- add the task law: task completion +1, incomplete 0
- task reward is additive with the original +2/-1 and uses compile-time
  constants (no runtime weight setter)
- task completion needs byte-exact evidence; one reward per task; wrong
  evidence and repeated evidence pay 0; R record kind=3
- output line: `V2 TASK opened=2 done=1 task_rew=1 wrong=0 dup=0 incomplete=1`
- health law is not implemented (deferred until a body/sensors exist)
- 0.2.3 is QEMU-verified; the real Pi 3B run remains the 0.2.2 log

## 0.2.2 — 2026-12-16

- first real-hardware boot on Raspberry Pi 3B
- clear SCTLR_EL1.A/SA early: QEMU tolerates unaligned access, real Pi does not
- v311 counters are 8-byte aligned: ldr x0 was reading .word at 4-byte alignment
- SVC self-test stays QEMU-only; the Pi 3B run used the alignment-safe path
- output on real hardware: NS GRID, V2 JUDGE, S4-X, V2 VAR, V2 IDENT, V2 MERGE, V2 done
- `docs/HARDWARE-RPI3.md`: wiring, serial log, and the QEMU-invisible bugs

## 0.2.1 — 2026-12-10

- `prob_open`: only P4 (the question "can the two judgments both hold?")
  subtracts 1; P1/P2 open at 0
- `conflict_check` opens that P4 question and no longer closes it in the same
  step; closing pays +2 elsewhere
- the printed demo lines are unchanged

## 0.2.0 — 2026-12-08

- carry over the V4 mechanism suite from SparkOS V2 Revised: reversible
  negation/reaffirm/cycle, C/W, variables and P1/P2 ledger, same kind/individual,
  union-find merges, references, exploration, method availability
- boot now runs the NS seam and then the mechanism demos
- README lists the full output and the remaining differences from Python

## 0.1.0 — 2026-12-08

- first release: bare-metal V4-NS seam
- symbolic open-gap moves, integer linear proposer, hypothesis counting
- V4 judge per cell: match/gap/U index, +1 on a closed gap
- dual-board QEMU test (virt, raspi3b) and purity check
- rpi3 SD-card script included, not hardware-verified



