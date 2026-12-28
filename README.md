# NOCTURNE · 夜曲钢琴

NOCTURNE 是一套离线钢琴应用，包含 Web、Android 与 macOS 三个独立版本。三端共用钢琴采样、DSP 与曲目设计，但各自使用适合平台的界面与音频架构；Android 与 macOS 都是原生 App，不是网页套壳。

## 平台

| 目录 | 平台 | 界面与音频 | 运行形态 |
| --- | --- | --- | --- |
| `macos/` | macOS 14+ | AppKit + AVFoundation + 共享 C++ DSP | 原生 `.app` |
| `android/` | Android 8.0+（API 26） | Jetpack Compose + Oboe + 共享 C++ DSP | 原生 APK |
| `web/` | 桌面与移动浏览器 | React + TypeScript + Web Audio API | 静态网页 |
| `shared/` | 跨端资源 | Salamander PCM 根采样、C++ 钢琴引擎、示范曲库 | 构建时引用 |

## 共同体验

- **真实采样钢琴**：30 个覆盖 A0–C8 的 Salamander Grand Piano 根采样，支持连续重采样、力度响应与 96 复音。
- **自然松键余韵**：高、中、低音区分段阻尼，低音区余韵更长，最高音区按无制音器琴弦缓慢衰减；延音、选择延音与柔音踏板各有独立控制。
- **实体键盘演奏**：低八度使用 `Z` 排，高八度使用 `Q` 排，黑键与白键可同时组成和弦；`Space` 为延音，`Shift` 为柔音。
- **适合多曲目的音域导航**：默认覆盖常用中音区，可连续缩放 8–29 个可见白键并平移至完整 88 键范围。
- **专业节拍器**：40–220 BPM、2/4、3/4、4/4、6/8、八分细分、小节重音、TAP 定速与双音色。
- **默认示范曲库**：《致爱丽丝》《欢乐颂》《小星星》《卡农主题》与《安和桥》五首编配曲目。
- **原生导航结构**：macOS 使用侧栏工作区切换，Android 使用全屏页面跳转；功能页与演奏台分离，不是把所有控件堆在同一个网页式界面上。

Web 版另外提供录音、回放、本地保存和标准 MIDI 导出。

## 目录结构

```text
piano/
├── web/                         # React / Vite 网页版
│   ├── public/audio/piano/      # 浏览器使用的 MP3 根采样
│   ├── src/
│   └── package.json
├── android/                     # Kotlin / Compose 原生 Android 工程
│   ├── app/src/main/
│   ├── artifacts/               # 已构建 APK
│   └── tools/                   # DSP 基准与构建工具
├── macos/                       # Swift Package 原生 macOS 工程
│   ├── Sources/
│   │   ├── NocturneCore/        # 模型、键盘映射、曲库读取
│   │   ├── NocturneDSP/         # 共享 DSP 的 C 接口适配层
│   │   ├── NocturneUI/          # AppKit 界面、状态与音频宿主
│   │   └── Nocturne/            # 应用入口
│   ├── Tests/                   # 核心检查与界面快照
│   ├── Resources/               # Info.plist、AppIcon.icns、许可说明
│   ├── scripts/                 # 图标与 .app 打包脚本
│   └── artifacts/               # 已构建 .app、ZIP 与界面快照
└── shared/
    ├── audio/piano/             # 30 个 16-bit / 44.1 kHz 单声道 PCM 根采样
    ├── dsp/                     # 跨端共用的 C++17 钢琴 DSP
    └── data/songs.json          # 五首示范曲的共享数据
```

## 共享边界

- `shared/dsp/piano_dsp.cpp` 是 Android 与 macOS 的共同 DSP 核心：Android 由 CMake 直接编译，macOS 通过 `Sources/NocturneDSP` 下的符号链接编译。
- `shared/audio/piano/*.pcm` 同时打入 Android APK 与 macOS App；Web 版使用由同一组 Salamander 根采样转码得到的 MP3。
- `shared/data/songs.json` 供 macOS 运行时直接读取；Android 与 Web 为保持平台内类型安全，在各自源码中维护等价的内置曲目定义。
- 三端不会互相嵌入 UI：macOS 为纯 AppKit，Android 为纯 Jetpack Compose，Web 为独立 React 工程。

## 运行与构建

### macOS

要求 macOS 14+ 与 Swift 6 工具链（Xcode 16+ 或对应版本的 CommandLineTools）。

```bash
swift run --package-path macos Nocturne
```

构建并生成可直接打开的 `Nocturne.app` 与 ZIP：

```bash
bash macos/scripts/build-app.sh
open macos/artifacts/Nocturne.app
```

详细说明见 [`macos/README.md`](macos/README.md)。

### Android

要求 JDK 17、Android SDK 35、Build-Tools 35.0.0、NDK 27.2.12479018、CMake 3.22.1 与 Gradle 8.9。

```bash
gradle -p android :app:testDebugUnitTest :app:assembleDebug
```

调试包输出到 `android/app/build/outputs/apk/debug/`，已构建的可侧载版本位于 `android/artifacts/`。详细说明见 [`android/README.md`](android/README.md)。

### Web

要求 Node.js 20+。

```bash
npm --prefix web install
npm --prefix web run dev
npm --prefix web run build
```

详细说明见 [`web/README.md`](web/README.md)。

## 验证

```bash
npm --prefix web run build
swift build --package-path macos
swift run --package-path macos NocturneChecks
swift run --package-path macos NocturneSnapshots macos/artifacts/snapshots
codesign --verify --deep --strict --verbose=2 macos/artifacts/Nocturne.app
```

Android 单元测试与 APK 构建：

```bash
gradle -p android :app:testDebugUnitTest :app:assembleDebug
```

## 音源与许可

钢琴采样来自 **Salamander Grand Piano V3**，由 **Alexander Holm** 录制，遵循 [Creative Commons Attribution 3.0 (CC BY 3.0)](https://creativecommons.org/licenses/by/3.0/) 许可。macOS 与 Android 的应用内设置页、关于面板和随包许可说明均保留了署名。
