# SparkOS-Neuro-Symbolic V0.2.5
# 双语术语表、架构层说明与踩坑记录

**Status / 状态:** 2026-12-29, V0.2.5 final reference  
**Audience / 读者:** developers, reviewers and users of the V0.2.5 README/paper  
**Purpose / 用途:** define the names used in the V0.2.5 code and README, explain the architecture layers, and record the concrete implementation and hardware pitfalls.

This glossary is the terminology reference for `README.md`. It describes the new names used by the V0.2.5 modules. The older 0.2.4 source and on-disk formats are not globally renamed; the compatibility note is in §1.1.

---

## 1. One-sentence definition / 一句话定义

**Spark** is an A-first, bare-metal neuro-symbolic action engine: it grounds every higher structure in raw affirmation **A**, compares material into **IS/ISNT**, opens an explicit **gap** when knowledge is missing, opens a **P4** when two existing claims cannot both be true, acts through **M-zone** methods, and learns from **R-zone** consequences; **I-zone** imagination is composed from the same A units.

**Spark** 是一个 A-first 的裸机神经符号行动引擎：所有上层结构都建立在原始肯定 **A** 上；比较产生 **IS/ISNT**；缺少知识时明确开 **缺口**；两条已有判断不能同真时开 **P4**；通过 **M 区** 方法行动；用 **R 区** 结果和奖惩更新行为；**I 区** 的想象也由同一批 A 单元组成。

**SparkOS** is the substrate that runs Spark. **V0.2.5** is the final release that combines the camera, ROI, P4, Imagine, M-zone, learned transitions, R-zone effects and vertical servo action in one image.

**SparkOS** 是运行 Spark 的底座。**V0.2.5** 是把相机、ROI、P4、Imagine、M 区、学习模板、R 区效果和垂直舵机动作放进同一个镜像的最终版本。

---

## 2. Architecture layers / 架构层

The data flow is deliberately one-directional at the semantic level:

```text
body / latency
    -> A units and raw store
    -> IS / ISNT comparison
    -> gap / P4 problem
    -> M method and action
    -> R effect and reward
    -> M score / C-W mapping / learned templates
    -> I image and future observations
```

| Layer | Name / 名称 | Operational role / 这一层做什么 | Boundary / 边界 |
|---|---|---|---|
| L0 | **Body and timing / 身体与时序** | OV5647 camera, SD raw store, UART, timer, PCA9685, MG90S, power rails | No scheduler, no general filesystem, no actuator feedback |
| L1 | **A / 原始肯定** | Byte-exact raw units in zones; the ground for all later structures | A is not an embedding, probability or reward value |
| L2 | **IS / ISNT / gap** | Compare A, affirm/negate groups, record a miss as a gap | A miss is not a false statement; U is an index, not a negation |
| L3 | **Structure / 结构** | F-zone frames, structure units, ROI, C groups, W wholes, claim templates | ROI is 16 concentrated units, not a per-pixel semantic model |
| L4 | **Problems and reward / 问题与奖惩** | gap/P4/P1/P2 problems, R records, reward deltas | Reward is not a probability, confidence or utility model |
| L5 | **M methods and action / 方法与行动** | BEH1 records, triggers, ROI boxes, methods, mappings, MSCR, relative servo actions | M candidates are filtered by trigger; angle actions use trigger kind 3 |
| L6 | **I imagination / 想象** | 32x32 image, 16 tiles, palette A selections, IS/ISNT groups, reason edges | It is deterministic A composition, not diffusion/GAN/text-to-image |
| L7 | **Learning and persistence / 学习与持久化** | TPL templates, MMAP mappings, MSCR scores, raw-store markers | Persistence is in the raw store; reboots are not training epochs |
| L8 | **Observation and diagnostics / 观察与诊断** | UART lines, R counts, `V2 SERVO`, method/template lines | Serial output is an observation, not a separate decision authority |

**Invariant / 不变量:** no layer may replace A with a latent vector. A later layer may add a record, a group, a score or an action, but it must keep a traceable relation to A. This is the meaning of “A-first”.

**不变量：** 任何上层都不能用潜向量替代 A。上层可以增加记录、组、分数或动作，但必须保留到 A 的可追溯关系。这就是 “A-first” 的含义。

---

## 3. Core terms / 核心术语

### 3.1 A, raw and zones / A、原始单元与区

| Term / 术语 | 中文 | Layer | Definition / 说明 |
|---|---|---|---|
| **A** | 原始肯定 | L1 | Raw affirmation data. In the visual store it can be a 3-byte RGB value; in the structural store it is a byte-exact unit. This is the ground. |
| **raw record** | 原始记录 | L1 | The stored `zone + time + bytes` record. Equal content at equal time can be deduplicated. |
| **raw id** | 原始记录号 | L1 | The identifier of a raw record. IDs are stable within a store and must not be confused with a method id or an R-record id. |
| **zone** | 区 | L1 | Storage area for a semantic class. F (frame), M (method), R (reward/effect), I (imagine), ROI and TPL use separate zones. |
| **raw store** | 原始存储 | L1/L7 | The byte-addressed SD storage that holds records, markers, mappings, scores and templates. It is not a POSIX filesystem. |
| **A-first** | A 优先 | all | The rule that all higher structures must have a traceable A grounding. A feature name or a group is not allowed to float free of A. |

**Legacy naming / 旧命名兼容:** `Ard` is the old source name for the A layer; the old `A` index and `N` index names correspond to the newer comparative group names `IS` and `ISNT` only after they become groups. V0.2.5 new modules use `A`, `IS` and `ISNT`; the 0.2.4 source and on-disk formats are not globally renamed. Do not mechanically search-and-replace `Ard`, `A` or `N` in old code.

**旧命名兼容：** `Ard` 是 A 层的旧源码名；旧的 `A` 索引/`N` 索引与新模块的 `IS`/`ISNT` 只在“比较组”这个语义上对应。V0.2.5 新模块使用 `A`、`IS`、`ISNT`；0.2.4 的源码和磁盘格式没有被全局重命名。不要在旧代码里机械替换 `Ard`、`A` 或 `N`。

### 3.2 Comparison, gaps and claims / 比较、缺口与判断

| Term / 术语 | 中文 | Layer | Definition / 说明 |
|---|---|---|---|
| **IS** | 肯定组 | L2 | Comparative affirmation: a group of units affirmed as related. In the new naming, IS is group/index terminology, not a boolean value. |
| **ISNT** | 否定组 | L2 | Derived negation. It must cite a grounded reason; it is not “a byte is different” by itself. |
| **U index** | 比较失败索引 | L2 | An index recording that a comparison was made and failed. U is not a negation. |
| **gap** | 缺口 | L2 | An acknowledgment that knowledge is missing. A missed comparison opens a gap; it is not an error code and is not a contradiction. |
| **gap open / close** | 开缺口 / 关缺口 | L4 | Opening gives 0; closing gives +1. A gap is resolved by evidence, not by a confidence threshold. |
| **claim** | 判断 | L2/L3 | A stored claim about a region or a label. A claim can be compared with another claim and can participate in P4. |
| **P4** | P4 矛盾 | L4 | A problem in which two existing claims cannot both be true. Opening P4 gives -1; closing gives +2. A tie leaves P4 open and retries with fresh evidence. |
| **P1 / P2** | P1 / P2 问题 | L4 | Other problem ledger entries used by the V4 mechanism suite; a gap is still distinct from a P1/P2 problem. |
| **task completion reward** | 任务完成奖励 | L4 | +1 when a defined task is completed; no reward when it is incomplete. The present release does not implement a separate health law. |

**Important distinction / 关键区别:** `gap` means “I do not know”; `P4` means “two things I already know cannot both be true”. Opening a gap does not deduct reward; opening a P4 does. This distinction is why a gap trigger runs Imagine while a P4 trigger runs ROI/claim resolution.

**关键区别：** `gap` 是“我还不知道”；`P4` 是“两条我已知道的东西不能同真”。开缺口不扣分；开 P4 扣分。因此 gap 触发 Imagine，P4 触发 ROI/claim 判定。

### 3.3 C/W, frame, ROI and templates / C/W、帧、ROI 与模板

| Term / 术语 | 中文 | Layer | Definition / 说明 |
|---|---|---|---|
| **C group** | C 组 | L3 | Composition group over related A units/materials. C groups can be formed from live structure evidence. |
| **W whole** | W 整体 | L3 | A whole-material group over a set of C groups; used as a larger object/context. |
| **F-zone / frame** | F 区 / 帧 | L3 | Frame-level observation. The color 16x12 frame is 576 RGB bytes; a 5MP path uses its own high-resolution pixel layer. |
| **structure unit** | 结构单元 | L3 | One unit of a coarse frame or ROI judgement. The ROI path uses 16 units at 10px cells. |
| **ROI** | 兴趣区域 | L3 | Sparse attention region, currently 160x120 = 16x12 structure units (10px cells). Attention is motion/brightness based, not a semantic detector. |
| **claim template / TPL** | 判断模板 | L3/L7 | Persistent template with label, count, success/fail counters, retired flag and 192-byte prototype. A template becomes usable after enough evidence; failed templates can retire. |
| **support / evidence** | 支持 / 证据 | L3 | The raw record(s) or ROI evidence used to create or update a claim/template. A claim without support is not treated as a learned template. |

### 3.4 M methods, actions and scores / M 方法、动作与分数

| Term / 术语 | 中文 | Layer | Definition / 说明 |
|---|---|---|---|
| **M zone** | M 区 | L5 | Method/behavior store. M is where executable behavior and action records live. |
| **BEH1** | BEH1 行为记录 | L5 | Magic header for an executable M behavior: action, trigger kind, trigger reference, ROI box, method id, target reference, precondition and time. |
| **action** | 动作 | L5 | The operation to execute. The current executable actions are `INSPECT_ROI` and `IMAGINE`; vertical tilt is represented by internal tilt records with trigger kind 3. |
| **trigger_kind** | 触发类型 | L5 | The event class that can select a behavior: `P4`, `gap`, or the internal tilt trigger kind 3. Trigger kind 3 is deliberately excluded from P4/gap candidate lists. |
| **MMAP** | M 映射 | L5/L7 | Persisted mapping between a live frame/context and an M behavior. It records which method was associated with which evidence. |
| **MSCR** | M 分数记录 | L5/L7 | Persisted method score record (score, success/fail counters, Org/Avc class in the current implementation). |
| **candidate method** | 候选方法 | L5 | A method proposed from a C group or frame link, filtered by trigger kind and ordered by accepted score. Bootstrap behavior is used when no candidate exists. |
| **M score** | M 分值 | L5 | The score that ranks M methods. In V0.2.5 angle selection uses this score only; exact ties use the fixed action-table order. |
| **bootstrap behavior** | 引导行为 | L5 | The default P4 ROI / gap Imagine behavior used when no candidate method is available. |

### 3.5 R rewards and effects / R 奖惩与效果

| Term / 术语 | 中文 | Layer | Definition / 说明 |
|---|---|---|---|
| **R zone** | R 区 | L4 | Reward/effect record zone. It records what happened and what was earned; it is not itself a truth claim. |
| **R kind 6 / 7** | R 6/7 类 | L5 | Method behavior success / failure records. |
| **R kind 12 / 13** | R 12/13 类 | L4/L5 | Action-effect records: kind 12 is the changed 192-byte ROI-unit count; kind 13 is the current ROI gap count. Angle actions write their own kind 12/13 records with the angle action id. |
| **actual reward delta** | 实际奖励差 | L4/L5 | The change in `rew_total` caused by the current P4, read as `rew_total - mz_rew_before`. V0.2.5 uses this for angle-action credit instead of a hard-coded +2/-1. |
| **net score** | 净分值 | L5 | The accumulated R value used to rank methods; in the current build failed uses can reduce it. |
| **Org / Avc class** | Org / Avc 类 | L5 | The persisted classification attached to a score record by the current M-zone implementation. It is metadata for the score, not a truth value. |

### 3.6 I imagination / I 想象

| Term / 术语 | 中文 | Layer | Definition / 说明 |
|---|---|---|---|
| **I zone** | I 区 | L6 | Imagine image zone. |
| **Imagine image** | 想象图像 | L6 | 32x32 RGB image, 16 tiles of 8x8 pixels. Every pixel stores a 32-bit A raw id of a 3-byte RGB A record. |
| **palette** | 调色板 | L6 | Nine A color records in the current demo; eight are used and one gray color is reserved for the ISNT reference. |
| **I tile** | I 图块 | L6 | One 8x8 tile; 16 tiles compose the 32x32 image. |
| **reason edge** | 理由边 | L6 | Explicit supports/refutes/grounds edge between a reason and its targets. The current build has 57 reason edges. |
| **Imagine task** | 想象任务 | L6 | A task whose expected magic is `IMAG`; completion gives +1. |
| **ISNT group in I** | I 区 ISNT 组 | L6 | A group targeting all 16 tiles; its reference is the unused gray A. It is a grounded negation group, not an empty object. |

**Limit / 边界:** the current I image is a boot-time deterministic composition. It is not derived from live camera content and it is not a diffusion, GAN, LLM or text-to-image system. The eight color gaps and the task are real reward-driven events; the image content is still a fixed palette pattern.

**边界：** 当前 I 图像是启动时的确定性组合，不是从实时相机画面生成，也不是扩散、GAN、LLM 或文生图系统。八个颜色缺口和任务是真实的奖励事件；图像内容目前仍是固定调色板模式。

### 3.7 Body, camera and servo / 身体、相机与舵机

| Term / 术语 | 中文 | Layer | Definition / 说明 |
|---|---|---|---|
| **OV5647** | OV5647 相机 | L0 | 5MP camera; the livehr path captures 2592x1944 RAW10 and uses a double buffer. |
| **RAW10** | RAW10 原始格式 | L0 | 10-bit sensor samples packed in 16-bit words; the kernel unpacks and downsamples it. |
| **livehr** | 高分辨率实时路径 | L0 | 5MP live path with high-resolution F processing; the tested Pi 3B measured about 15 fps while the camera was moved. |
| **PCA9685** | PCA9685 舵机驱动 | L0 | I2C PWM controller. Channel 0 is the vertical MG90S; channel 1 is unused because the pan bracket binds. |
| **MG90S** | MG90S 舵机 | L0 | 180-degree position servo. It has no angle-feedback line to SparkOS in this build. |
| **current angle** | 当前角度 | L5 | The commanded vertical angle kept as M state, initialized to 90 degrees. It is not a measured angle. |
| **relative delta** | 相对增量 | L5 | One of `-10`, `-5`, `+5`, `+10` degrees. New angle = clamp(current + delta, 80, 100). |
| **open-loop actuator** | 开环执行器 | L0 | SparkOS knows what angle it commanded but not the actual shaft angle. Mechanical slip is therefore invisible to the score. |
| **servo stall / empty-running** | 舵机堵转/空转 | L0 | The physical symptom when the printed gimbal slips or binds. It is a body-layer failure, not an M/R algorithm failure. |

**Why relative, not absolute / 为什么用相对量:** an absolute target erases the current body state and cannot be reused across poses. V0.2.5 stores the current angle as M state and records the selected delta. The 80/100 clamp and the skip of no-motion deltas are physical safety bounds, not search priors.

**为什么用相对量：** 绝对目标会覆盖当前身体状态，也无法跨姿态复用。V0.2.5 把当前角度存为 M 状态并记录被选中的增量。80/100 限幅和“没有位移的增量跳过”是身体安全边界，不是搜索先验。

---

## 4. Concrete pitfalls / 具体踩坑记录

### 4.1 Naming and compatibility / 命名与兼容

- **Pitfall:** early drafts and modules used `Ard`, `A index`, `N index`, while new modules use `A`, `IS`, `ISNT`.  
- **Evidence:** the mapping is semantic, not a global rename; the old 0.2.4 code and on-disk formats remain.
- **Rule:** use the new names only in new modules and documentation; do not search-and-replace the old code. Treat `A` as raw affirmation and `IS/ISNT` as comparative group names.

### 4.2 P4 ties and claim learning / P4 平局与判断学习

- **Pitfall:** if a P4 comparison ties, an early implementation left `p4=open` and the method path could stop moving the action chain.
- **Fix:** a tie clears `last_p4_try`, keeps `liveid_p4_hold`, penalizes both claim labels, and retries on the next frame with fresh evidence. P4 is closed only on a winner.
- **Rule:** do not treat a tie as a false winner, and do not auto-close a P4 just because one frame passed.

### 4.3 Raw-id/register bug / raw-id 与寄存器

- **Pitfall:** `ard_judge` used callee-saved `x23/x24` without saving them; the NS loop's next-cell register was overwritten by a new raw id, so adding an R record changed the episode outcome. The apparent `steps=7`/`reached=1` was an ID-order coincidence.
- **Fix:** save/restore the registers; R events are written directly.
- **Rule:** any function that modifies a callee-saved register must preserve it. Raw id order is part of the experiment state.

### 4.4 Reward is not a confidence / 奖惩不是置信度

- **Pitfall:** treating a score as a probability or adding an arbitrary exploration bonus makes method ranking look probabilistic.
- **Rule:** V0.2.5 uses explicit event rewards: gap close +1, contradiction/P4 open -1, P4 close +2, task completion +1. The M-zone score is a ranking record. Do not present it as a confidence or calibrated probability.

### 4.5 P4 vs gap triggers / P4 与 gap 触发

- **Pitfall:** a hand movement can open a camera gap, but the gap trigger runs IMAGINE and does not move the servo. Only the P4 ROI path selects the vertical angle action.
- **Rule:** when diagnosing “the servo did not follow my hand”, first check whether the event was gap or P4. A gap is not a servo command.

### 4.6 Angle selection: absolute target vs relative delta / 角度选择

- **Pitfall:** an absolute 80/85/90/95/100 action table was easy to test but semantically wrong: it overwrote the current angle and could not be reused.
- **Final rule:** actions are relative deltas `-10/-5/+5/+10`; current angle is M state; new = clamp(current + delta, 80, 100); deltas that cannot move at the clamp are skipped.
- **Pitfall:** adding a trial bonus, avoid-previous and claim-margin tie-break made the first version explore, but those were not original reward-driven selection. V0.2.5 removes them.
- **Consequence:** pure greedy score selection can converge on one action and then stay there. That is expected; do not describe it as a software bug.

### 4.7 Angle reward timing / 角度奖励时序

- **Pitfall:** crediting the angle action with a hard-coded +2 or -1 is not the same as using the R record.
- **Final rule:** the previous angle action is credited on the next P4 with the actual delta `rew_total - mz_rew_before`; a tie gives delta 0. The angle action writes its own R kind12/13 records. The response is delayed by one P4 because the camera view changes only after the movement.

### 4.8 M candidate selection / M 候选选择

- **Pitfall:** rotating or absolute angle records can accidentally enter the P4/gap candidate list.
- **Rule:** vertical angle actions are M records with internal trigger kind 3 and are excluded from P4/gap candidates. Candidate methods are filtered by trigger kind and ordered by accepted score; bootstrap behavior is the fallback.

### 4.9 Template eligibility and retirement / 模板资格与淘汰

- **Pitfall:** treating a template as usable after a single observation produces premature claims.
- **Rule:** a claim template is usable only after enough observations and while not retired; ties penalize both labels; repeated failures can retire a slot. The learned claim is not a truth value until the evidence path supports it.

### 4.10 ROI capacity and granularity / ROI 容量与粒度

- **Pitfall:** creating a C/W/IS group per ROI frame fills the MIDX capacity.
- **Rule:** the ROI root is currently the C/W container; the ROI path judges 16 structure units at 10px cells, not per-pixel semantics. `MIDX_MAX`/memory limits must be considered before adding a per-frame group index.

### 4.11 Claim comparison is not a classifier / 判断比较不是分类器

- **Pitfall:** describing P4 claim comparison as a canonical object classifier overstates the implementation.
- **Rule:** the current comparison is a same-scale 192-byte ROI-template comparison. It is a structural evidence score, not a semantic class probability.

### 4.12 Power sequencing and ground / 供电顺序与地线

- **Pitfall:** hot-plugging the 5V 3A load supply while the Pi was running caused a Pi reset and camera/live timeout.
- **Rule:** turn on the 5V 3A load supply first, wait, then power the Pi. Never hot-plug the load supply. PCA9685 VCC/H-GND connect to the Pi; the servo power rail and Pi ground are common.

### 4.13 Serial pinout / 串口引脚

- **Pitfall:** the tested Pi 3B pinout is reversed from the commonly assumed official mapping: pin 8 = RX, pin 10 = TX. The CH340 purple RX wire goes to pin 10 and TX to pin 8; GND to pin 9.
- **Rule:** verify by measurement on the actual board; use 115200 8N1. Do not assume the official TX/RX labels.

### 4.14 Horizontal pan and vertical gimbal / 水平云台与垂直云台

- **Pitfall:** the supplied horizontal pan bracket binds before its intended range; channel 1 is disabled.
- **Pitfall:** the printed vertical gimbal has tolerance/slip between the servo horn and camera platform; the servo can sound like it is empty-running while the camera reaches only a subset of the commanded 80–100 sequence.
- **Rule:** do not report a software bug where the log shows changing `V2 SERVO cur/delta/new`; report the physical slip and open-loop body limit. A measured angle/current/stall sensor is not present in V0.2.5.

### 4.15 Raw-store preservation and card replacement / 原始存储与换卡

- **Pitfall:** a full-card flash replaces the raw store, while replacing only `kernel8.img` preserves records, markers, MSCR/MMAP and claim templates.
- **Rule:** distinguish “kernel-only update” from “full image”. Keep backups such as `kernel8.img.pca*.bak`. Never overwrite the card while the raw store is still needed.

### 4.16 Build, line endings and BOM / 构建、行尾与 BOM

- **Pitfall:** CRLF in `tests/run_qemu.sh` made GitHub Actions bash report `set: pipefail: invalid option name`; a UTF-8 BOM in `kernel/spark/task.S` made the assembler report an unknown mnemonic.
- **Rule:** use LF for shell scripts and text files; `.gitattributes` enforces it. Remove UTF-8 BOM from assembly and source. The local check is `make test`; the CI check is the same command.

### 4.17 Documentation and release hygiene / 文档与发布卫生

- **Pitfall:** an unverified or self-referential bibliography entry can look like a fabricated reference. A non-arXiv self-preprint entry was removed from the V0.2.5 bibliography.
- **Rule:** every reference must resolve to a real record; every reference is cited; no production notes or draft metadata remain in the reference list. The final V0.2.5 bibliography has 11 arXiv entries.
- **Pitfall:** MiKTeX auto-install dialogs can interrupt a local LaTeX build. Use `pdflatex -disable-installer` when building the arXiv source in a restricted local environment.

---

## 5. Layer invariants in one page / 一页版层不变量

```text
A       must be byte-exact or explicitly a stored A record; no embedding substitute
IS      is a comparison result; it is not a probability
ISNT    is a grounded negation; it needs a reason
gap     says "unknown"; it is not a contradiction
P4      says "two existing claims cannot both hold"; it is not a gap
C/W     structure groups over A; they do not create new ground
M       actions and methods; trigger and action are explicit
R       effects and rewards; reports what happened
I       image made of A choices; no diffusion/GAN/LLM
mask    no virtual memory, no scheduler, no C runtime, no floating point
body    sensors and actuators are allowed to fail; report it as a body limit
```

The V0.2.5 system is a research prototype, not a general-purpose OS, not AGI, and not a claim of consciousness or a trained neural world model. The engine is defined by the A-first judgment/action path; the body must be measured separately.
