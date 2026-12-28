# NOCTURNE · macOS

使用 AppKit、AVFoundation 与共享 C++17 DSP 构建的原生 macOS 钢琴应用。界面和交互均为原生 macOS 实现，不包含 WebView，也不是网页版封装。

## 功能

- 30 个 Salamander Grand Piano 根采样离线加载，96 复音，按音高连续重采样与力度滤波。
- 低、中、高音区分段松键阻尼；延音、选择延音和柔音踏板均有独立表现与尾音。
- 多指和弦、鼠标滑奏、琴键纵向位置控制力度，并在支持力度触控板的设备上提供轻微触觉反馈。
- 8–29 个可见白键连续缩放；可在音域导航器上拖动平移、双指或滚轮缩放，也可用设置页滑杆精确调整。
- 40–220 BPM 节拍器，支持 2/4、3/4、4/4、6/8、八分细分、重音、TAP 定速、木鱼/电子音色和同步摆锤动画。
- 五首离线示范曲：《致爱丽丝》《欢乐颂》《小星星》《卡农主题》《安和桥》，演奏时在琴键上同步高亮。
- 录音棚、音乐厅、室内乐三种声场，以及主音量、触键力度和音频诊断。
- 独立工作区导航：演奏台、节拍器、示范曲库、设置；窗口默认 `1260×780`，最小 `1040×650`，切换页面保持当前窗口尺寸，手动缩放与系统全屏均可用。
- 完整 macOS 菜单栏与键盘快捷键，设置和窗口尺寸自动保存。

## 键位

物理键位以当前屏幕最左侧白键为基准：

- 低八度：`Z S X D C V G B H N J M`
- 高八度：`Q 2 W 3 E R 5 T 6 Y 7 U I 9 O 0 P - [ = ] \`

| 快捷键 | 功能 |
| --- | --- |
| `Space` | 延音踏板（按住；踏板可轻点锁定） |
| `Shift` | 柔音踏板（按住） |
| `Tab` | 选择延音锁定 / 解除 |
| `F` | 启动 / 停止节拍器 |
| `←` / `→` | 音域整体降低 / 升高一个八度 |
| `⌘ 1`–`⌘ 4` | 演奏台、节拍器、示范曲库、设置 |
| `⌘ =` / `⌘ -` | 放大 / 缩小琴键 |
| `⌘ 0` | 恢复默认音域 |
| `⇧ ⌘ .` | 立即停止全部声音 |

## 开发

要求 macOS 14+ 与 Swift 6 工具链。工程为 Swift Package，可直接使用 Xcode 打开 `Package.swift`，也可在终端构建；当前工程不依赖完整 Xcode 或 SwiftUI 宏。

```bash
swift build --package-path macos
swift run --package-path macos Nocturne
```

从仓库根目录启动时，应用会自动定位 `shared/` 下的 PCM 音源与曲库。也可显式指定：

```bash
NOCTURNE_PROJECT_ROOT="$PWD" swift run --package-path macos Nocturne
```

## 验证

核心检查覆盖键盘窗口缩放与边界、物理键映射、五首曲库与《安和桥》、30 个根采样加载、DSP 发声和有限值输出：

```bash
swift run --package-path macos NocturneChecks
```

重新生成界面快照：

```bash
swift run --package-path macos NocturneSnapshots macos/artifacts/snapshots
```

## 打包应用

```bash
bash macos/scripts/build-app.sh
```

脚本会执行 release 构建，组装并 ad-hoc 签名 `macos/artifacts/Nocturne.app`，将 `shared/` 资源复制到 App 包内，并生成 `macos/artifacts/Nocturne-1.0.0-macos.zip`。

```bash
open macos/artifacts/Nocturne.app
codesign --verify --deep --strict --verbose=2 macos/artifacts/Nocturne.app
```

该包使用本地 ad-hoc 签名，适合本机验证与侧载。公开分发前应使用 Developer ID 签名并完成 Apple 公证。

应用图标可通过以下命令重新生成：

```bash
swift macos/scripts/make-icon.swift macos/Resources/AppIcon.icns
```

## 架构

```text
Sources/
  NocturneCore/       # 音高、键盘映射、键盘窗口计算、曲库模型与资源定位
  NocturneDSP/        # C 接口适配层；piano_dsp.cpp/h 链接到 shared/dsp
  NocturneUI/
    App/              # NSApplication、窗口与稳定尺寸保护
    Audio/            # AVAudioEngine 宿主与 DSP 输出
    State/            # PianoStore：键盘输入、曲目回放、设置持久化
    Views/            # 演奏台、节拍器、曲库、设置与弹层
    Components/       # 自绘 AppKit 控件与自适应网格
    Theme/            # 配色、字体、绘制工具
  Nocturne/           # App 入口
Tests/
  NocturneChecks/     # 核心与 DSP 检查
  NocturneSnapshots/  # 离屏界面快照
```

## 音源

钢琴根采样来自 **Salamander Grand Piano V3**（Alexander Holm），采用 CC BY 3.0 许可。随包资源与完整说明位于 `Resources/THIRD_PARTY_NOTICES.md`，应用内设置页与关于面板也会展示署名。
