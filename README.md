# 真正的万神殿音乐（TruePantheonMusic）v0.2.5

《空洞骑士：丝之歌》模组 **织忆圣所（Godhome）** 的附属音乐模组。
在原生 **「选项 → 声音」** 菜单新增 **「真正的万神殿音乐」** 开关，开启时按自定义配置播放 p1–p5（共 96 场）的 Boss 战音乐，优先级高于织忆圣所自带换曲；关闭时恢复织忆圣所原版音乐逻辑。

本仓库只包含**玩家安装所需文件**（不含开发源码）。

## 方式一：一键安装（推荐）

1. 确保游戏已安装 **BepInEx 5**（Silksong 专用包）与 **织忆圣所（Godhome）**。
2. 点击上方绿色 **Code → Download ZIP** 下载本仓库（或到 [Releases](https://github.com/StorageMaker/TruePantheonMusic/releases) 下载带版本号的压缩包）。
3. **完整解压** ZIP 到一个普通文件夹（不要在压缩软件预览窗口里直接双击）。
4. 双击根目录的 **`install.bat`**：
   - 自动查找游戏目录，检查 BepInEx、Harmony、织忆圣所等环境依赖（缺 BepInEx 5 可按提示自动安装）。
   - 若游戏正在运行会提示先退出游戏。
   - 旧版本自动备份到 `BepInEx\TruePantheonMusic-backup\`，失败自动回滚，不会动你的开关存档。
   - 看到绿色的「【安装成功】」即可。
5. **卸载**：双击 `uninstall.bat`。

## 方式二：手动安装

把压缩包内的 **`BepInEx`** 文件夹直接复制到游戏根目录（与 `Hollow Knight Silksong.exe` 同级），选择合并文件夹即可：

```text
<Hollow Knight Silksong>/
└── BepInEx/
    └── plugins/
        └── TruePantheonMusic/
            ├── TruePantheonMusic.dll
            ├── music_config.json
            ├── README.md
            └── Music/  （8 首 MP3）
```

> 手动复制请确保退出游戏后进行；若之前装过旧版本，建议先删除旧的 `TruePantheonMusic` 文件夹再复制，避免残留旧音频。

## 使用方法

- 进入游戏 → **选项 → 声音** → 找到 **「真正的万神殿音乐」**。
- 开关默认 **开启**，重启游戏后保持上次选择；关闭后完全恢复织忆圣所自带的换曲。
- 修改曲目配置：编辑 `BepInEx/plugins/TruePantheonMusic/music_config.json`（改完需重启游戏生效），详细字段说明见该目录下的 `README.md`。
- 音频文件放在 `BepInEx/plugins/TruePantheonMusic/Music/`，支持 `.mp3`、`.wav`、`.ogg`。

## 功能特性

- 支持 p1–p5 各 12/48 场独立指定曲目、进房即播或开打即播，或交还原版音乐。
- 相邻同曲且进房播的 Boss 跨场无缝衔接不中断；进入休息点/长椅停止专属曲并恢复正常背景乐。
- 支持黑寡妇与原初罪者双阶段切曲（假死过渡正常停乐，二阶段自动换曲）。
- 专属音乐接入游戏音乐滑块混音器，不受 Boss 房静音快照压制；支持 `+`、中文与空格文件名。
- 音频缺失或加载失败时自动回退原版音乐，不会全场静音。

## 版权说明

本模组为非官方玩家作品。游戏音乐相关音频版权归原作曲者与发行商所有，仅作为模组功能附件提供。
