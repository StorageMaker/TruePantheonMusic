# 真正的万神殿音乐（TruePantheonMusic）v0.2.5

适用于《丝之歌》织忆圣所（The Loom of Recollection，对接 0.24.2）的独立附属音乐 BepInEx 插件。

## 安装与开关
- 插件位置：`BepInEx\plugins\TruePantheonMusic\TruePantheonMusic.dll`（必须放在独立子文件夹里，不要直接丢到 `plugins` 根目录）。
- 前置：织忆圣所本体（`plugins\Godhome`）。
- 开关：游戏菜单 **选项 → 声音 → 真正的万神殿音乐**（位于“玩家语音”下方），开关状态保存在 `BepInEx\config\TruePantheonMusic.json`（重启后保持，仅在“声音”菜单显示）。
- **默认开关为开启**：首次加载、`TruePantheonMusic.json` 缺失/为空/损坏、存档缺少 `Enabled` 字段、或点击声音菜单“恢复默认”时均为**开启**。只有你在菜单里手动切到“关”（或在 JSON 里写 `"Enabled": false`）才会关闭；关闭时完全不接管音乐、不屏蔽织忆圣所自带换曲（`WantsSwap` 原样运行）。
- **默认开启时的无战斗行为**：在大厅、主菜单、单挑或未配置场次中，本插件保持静默（不播专属曲、不屏蔽原版音乐），只在已进入 p1~p5 已配置场次的 Boss 战范围时才接管。

## 当前已配置的 1P~5P 音乐（来自 Excel《织忆圣所_万神殿Boss顺序》）
- 按 `PantheonOverrides` 中的 `p1`~`p4`（殿内序号 `"1"`~`"12"`）与 `p5`（殿内序号 `"1"`~`"48"`）逐场配置；`Bosses` 留空、`DefaultBossTrack` 留空，因此 **单挑及未列出的场次保持原版/织忆圣所音乐**，不会与各神殿串音；同一 BossId 在不同神殿（如 p1 与 p5）按“殿 ID + 殿内序号”独立取配置。
- p5 特殊规则点：第 1/3/6 场为特殊变体（`moss_mother_duo` / `skull_tyrant_invasion` / `savage_beastfly_2`）；第 8 场荒沼翼主（`moorwing`）原表格音乐列空白，现按要求改为播放「众神与荣耀A」（曲目键 `众神的荣誉A`，F 列空白按开打才播 `playOnEnter: false`）；双阶段场次为第 10 场黑寡妇与第 34 场原初罪者。
- 曲目库（`Tracks`，`Music\` 目录下真实文件）：
  - `众神的荣誉A` → `众神的荣誉A.mp3`（表格 E 列写作“众神与荣耀A”，对应同一文件）
  - `众神的荣誉B` → `众神的荣誉B.mp3`（表格 E 列“众神与荣耀B”）
  - `愤怒的众神` → `愤怒的众神.mp3`
  - `阴魂不散的敌人` 系列按声部组合拆为 5 个曲目键，键名与 `Music\` 下 `.mp3` 同名（表格 E 列原文即键名）：`阴魂不散的敌人主声部`、`阴魂不散的敌人主声部+人声部`、`阴魂不散的敌人主声部+人声部+鼓声部`、`阴魂不散的敌人人声部+鼓声部`、`阴魂不散的敌人全声部`。这些是不同音频文件，MusicKey 不同，相邻场次不会误判为同曲延续。
- `#使用原本的音乐`：在对应场次写 `"track": "", "playOnEnter": false, "useOriginal": true`，该场交还原版音乐并放开织忆圣所换曲逻辑。
- 黑寡妇（`p1` 第 10 场 `widow`）与原初罪者（`p3` 第 10 场 `first_sinner`）双阶段规则：
  1. 进 Boss 房未开打即播一阶段曲 `众神的荣誉A`（`phases[0].playOnEnter = true`）。
  2. Boss 血量到达假死阈值、游戏原生 `Control` FSM 进入 **`Death Stagger F`**（假死倒地/转阶段起点，原版也是在此处停乐）时，**正常停止一阶段音乐**并保持静音过渡（期间屏蔽原版与织忆圣所音乐，保证假死演出干净）。
  3. Boss 进入二阶段战斗、原版二阶段音乐起点（黑寡妇 `Rage Scream 2` / 原初罪者 `P2 Roar`）时，从头播放二阶段曲 `愤怒的众神`。
  4. 玩家死亡重试或连战进入下一场（`FightSerial` 变化）会自动重置回一阶段规则；若二阶段音频缺失/加载超时，二阶段自动回退原版音乐。

## 播放与衔接规则（单曲）
`playOnEnter` 对应配置字段：
1. **进房即播（`playOnEnter: true`）**：进入本场 Boss 房（`ModeController` 进入 `Fight`、落点 `door_dreamEnter`）尚未开打就立即从头播放。
2. **开打才播（`playOnEnter: false`，v0.2.3 收紧）**：进房先静音等待，必须同时满足 **已进入本场 Boss 房（`State == Fight`）** 且开打信号成立才从头播放。`ToFight` 场景加载/初始化阶段的一切提前信号一律忽略（包括 Godhome 提前触发的 `Arena.Started`、织忆圣所提前发出的 `cue=None` 或加载期音乐 cue）。F 列空白的场次均按 `false` 配置（如第四圣咏团 `fourth_chorus`）。
3. **休息点 / 长椅恢复背景乐（v0.2.3）**：`Settings.ContinueThroughRestRooms` 默认 `false`。进入 `ToRest` / `Rest`（如 `GG_Spa` 温泉休息点、大厅长椅 `RestBench`）时立即停止专属曲、释放音乐屏蔽并恢复当前场景背景音乐（如 `GGAtrium`），不再把上一个 Boss 的音乐带进休息房。若手动改回 `true`，连战休息点才延续同曲。
4. **相邻 Boss 衔接**（均在 `Fight` 战斗范围内判定，不跨未延续的休息点）：
   - **同曲 + 下一场进房即播** → 跨胜利结算与加载黑屏到下一 Boss 房全程**不中断、不回零**（按音频文件内容标识 `MusicKey` 判断同曲，与 `track` 键名无关）。
   - **下一场不是进房即播** → **即便同曲也先停并等待**，进入下一场 Boss 房开打后再从头播。
   - **下一场不同曲 + 进房即播** → 加载期间旧曲延续，进新 Boss 房瞬间切新曲。

## 音频格式与 WAV→MP3 转换（v0.2.5）
- 支持格式：`.wav` / `.ogg` / `.mp3`（扩展名大小写不敏感）。`AudioFormat.ResolveKind` 统一识别，未知扩展名会明确报「不支持的音频格式」而不是按 WAV 硬解。
- 本插件 `Music\` 下 8 首已全部转为 **320kbps CBR MP3（44.1kHz 立体声，LAME 编码）**，仅扩展名由 `.wav` 改为 `.mp3`，文件名与目录结构不变；`Tracks.*.file` 已同步改为 `.mp3`。总大小 111.4MB → 25.3MB（约省 77%）。
- 转换工具与方式：`ModDev\convert_music_to_mp3.py`（依赖 `pip install lameenc`，校验时长用 `mutagen`，均为轻量 Python 包，无需 ffmpeg）。用法：`python convert_music_to_mp3.py --dir "BepInEx/plugins/TruePantheonMusic/Music" --bitrate 320`（`--keep-wav` 保留原文件）。
- 兼容性说明：MP3 加载走 `UnityWebRequestMultimedia.GetAudioClip(url, AudioType.MPEG)`，整段解码进内存后由 `AudioSource.loop` 循环；不同声部 MP3 内容不同，`MusicKey` 仍按文件路径区分，衔接规则不受影响。MP3 编码器自带帧延迟（约 0.05s），循环点无感。

## 一键安装与卸载（install.bat）

本模组附带类似「织忆圣所」的一键安装脚本，采用「纯批处理外壳 + 内嵌脚本内核」的自包含单文件 `.bat` 结构（不依赖额外携带其他脚本文件，Windows 双击即用）。

### 摆放位置（两种都支持，批处理会自动识别）
1. **直接和模组文件放在一起**：`install.bat` 与 `TruePantheonMusic.dll`、`Music\`、`music_config.json` 在同一目录（例如已经在游戏的 `BepInEx\plugins\TruePantheonMusic\` 里）。此时双击会自动识别它所在的游戏目录并原地更新。
2. **压缩包根目录**（和织忆圣所压缩包一致）：根目录放 `install.bat`，模组文件在 `BepInEx\plugins\TruePantheonMusic\` 下，脚本自动找到该子目录作为安装来源。

### 使用方法与安装流程
- **先完整解压压缩包**到一个普通文件夹，再双击 `install.bat`（不要直接在压缩软件预览窗口里双击）。
- 安装器自动完成：
  1. 识别当前目录模组文件并核对 DLL 程序集身份；预检 `music_config.json` 的 JSON 语法，以及配置引用的每个音频文件是否在 `Music` 下存在（缺音频会列出清单并询问是否继续）。
  2. 查找《空洞骑士：丝之歌》游戏目录（读取 Steam 注册表与各库 `libraryfolders.vdf` 中的 `appmanifest_1030300.acf` 登记路径、常见 Steam/GOG 目录；找到多份会让你选编号；找不到可手动粘贴路径；若安装器本身在游戏目录树下则直接认该目录）。
  3. 检查环境：游戏进程是否在运行（按目标游戏 exe 完整路径比对，目标游戏运行时拒绝安装）、目录写权限（不足时提示右键以管理员身份运行）、BepInEx 5（未装时自动从 Thunderstore 下载官方 `BepInExPack_Silksong 1.0.3`、校验 SHA-256 后只补缺文件安装；检测到 BepInEx 6 直接停止；`doorstop_config.ini` 的 `enabled=false` 可询问后自动修复）、HarmonyX（`0Harmony.dll`）、织忆圣所（Godhome）是否存在（缺失时明确警告并询问是否继续）、游戏自带 `Newtonsoft.Json.dll` / `PlayMaker.dll`，并检查模组管理器（r2modman / Thunderstore Mod Manager / Gale / Vortex）目录里是否有重复副本。
  4. 计划确认后才开始写入：先把模组复制到游戏盘暂存区并**逐文件核对 SHA-256**，再把旧的 `BepInEx\plugins\TruePantheonMusic` **整目录挪到备份** `BepInEx\TruePantheonMusic-backup\<时间>\old-TruePantheonMusic`、新目录原子换入；中途失败自动回滚旧目录。旧版残留的 `.wav` 等过期文件不会混进新版。发现 `plugins` 其他位置有散落的 `TruePantheonMusic.dll` 重复副本时，询问后挪入备份（不直接硬删）。
  5. 若游戏内已有不同的 `music_config.json`，会询问是用安装包的覆盖还是保留现有配置（旧文件无论如何都留在备份里）；开关存档 `BepInEx\config\TruePantheonMusic.json` 永不被改动。
  6. 结束后给出明确的`【安装成功】`或`【安装失败】/【操作失败】`结论与退出码（0=成功、1=失败、2=取消），完整日志写入游戏目录 `BepInEx\TruePantheonMusic-install.log`。
- **卸载**（无需单独的卸载 bat）：退出游戏后，在 `install.bat` 所在文件夹空白处按住 Shift 右键 →「在此处打开终端 / PowerShell / 命令窗口」，执行 `.\install.bat -Uninstall`（CMD 窗口也可直接输入 `install.bat -Uninstall`）。卸载逻辑内置在 `install.bat` 中，会把插件文件夹从 `plugins` 移出到备份目录，保留开关存档，不动存档、BepInEx 和其他模组；也可以直接手动删除游戏目录下的 `BepInEx\plugins\TruePantheonMusic` 文件夹。
- **可选命令行参数**：`-GameDir "游戏路径"` 指定游戏目录；`-Yes` 非交互全部确认（默认用安装包配置覆盖）；`-KeepConfig` 保留游戏内现有 `music_config.json`；`-NoDownload` 禁止联网下载 BepInEx；`-NoPause` 结束后不停留窗口（供脚本调用）。
- 提示：`.bat` 放在 `BepInEx\plugins\TruePantheonMusic\` 里不会被模组加载器当成插件加载（它只加载 `.dll`）。目标游戏开着时请先退出游戏再安装。

## 边界与优先级
- **含 `+` 等特殊字符文件名加载修复（v0.2.4）**：本地文件转 `file://` URL 改为逐段 `Uri.EscapeDataString`（`+` → `%2B`、空格 → `%20`、中文 UTF-8 编码），不再出现「含 `+` 的音频磁盘存在但 HTTP 404、本场回退原版音乐」的问题。文件名可以保留 `+`，无需改名。
- **跨场连续播放抗干扰（v0.2.2 修复）**：专属音源直接路由到游戏“音乐音量”滑块控制的混音器分组（`musicSlider.masterMixer` 的 `Master` 组），脱离 `musicMixer` 子混音器的快照静音影响（场景的 `Silent` 快照与 `MusicSnapshotMarker` 权重混合即使绕过 `ApplyMusicSnapshot` 直接切混音器也不会让专属音乐变哑），同时仍受游戏音乐音量滑块控制；若底层音源被外部停止且当前处于应播放阶段，会自动原地续播不回零。
- **优先级**：接管期间通过 Harmony Prefix 屏蔽原版 `ApplyMusicCue`、静音快照，并 Patch 织忆圣所内部 `WantsSwap`（不改写 `local.silksong.godhome.cfg` 的 `BossMusic` 配置）。织忆圣所自身的防场景背景乐抢麦逻辑仍生效。
- **交还原版**：回大厅、退出圣所、关闭开关、当前 Boss `useOriginal: true` / 未配置、或音源加载失败回退时，停止专属曲并恢复原版/织忆圣所音乐（清空 `currentMusicCue` 缓存避免同 cue 早退）。
- **音源缺失回退**：文件缺失或解码失败时本场回退原版音乐、开关保持开启，5 秒冷却后在后台自动重试；下一场自动生效。

## 配置格式（music_config.json）
- `Tracks`：`file`（相对 `Music\` 的单文件）或 `files`（多轨混音数组）或 `cue`（内置 `MusicCue` 名）或 `useGodhomeMp3`；另有 `loop`、`volume`。
- `BossMusicEntry` 字段：
  - `track`：曲目键名（留空 = 交还原版）
  - `playOnEnter`：`true` 进房播 / `false` 开打播
  - `useOriginal`：`true` 显式使用原版音乐（阻止回退到 `Bosses` 同名配置或 `DefaultBossTrack`）
  - `phases`：可选，至少 2 项生效，如 `[{"track":"众神的荣誉A","playOnEnter":true},{"track":"愤怒的众神","playOnEnter":false}]`
  - `phaseSignals`：可选覆盖 FSM 信号参数（`bossObjectName`、`fsmName`、`phase1EndStates`、`phase2StartStates`）；不填时按 BossId 自动使用内置的 `widow` / `first_sinner` 参数。
- 注意：不要在 `Tracks`、`Bosses`、`PantheonOverrides` 及其内层字典里放字符串形式的 `$comment`（会导致 JSON 反序列化失败）；说明文字只放在根对象或 `Settings` 里。
