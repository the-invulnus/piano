# NOCTURNE · Web

浏览器钢琴工作台，使用 React、TypeScript、Vite 与原生 Web Audio API 实现，不依赖 WebView，也不依赖第三方音频框架。

## 功能

- 30 个 Salamander Grand Piano 根采样，按音高连续重采样，并带有力度滤波、声场与总线控制。
- 松键后按音区分段阻尼；延音、选择延音与柔音三段式踏板。
- 双手键盘布局：低音区 `Z` 排与高音区 `Q` 排，可同时按下多键组成和弦。
- 鼠标、触控与触控笔演奏，支持白键滑奏与纵向触键力度。
- 40–220 BPM 节拍器，支持多种拍号、八分细分、重音、TAP 定速和两种音色。
- 五首练习曲示范，包含《安和桥》，试听时在琴键上同步高亮。
- 本地录音、回放、最近 12 条记录保存与标准 MIDI 导出。
- 手机、平板与桌面自适应布局。

## 键位

| 区域 | 白键 | 黑键 |
| --- | --- | --- |
| 高音区 · 右手 | `Q W E R T Y U I O P [ ] \` | `2 3 5 6 7 9 0 - =` |
| 低音区 · 左手 | `Z X C V B N M` | `S D G H J` |

| 快捷键 | 功能 |
| --- | --- |
| `Space` | 延音踏板（按住） |
| `Shift` | 柔音踏板（按住） |
| `←` / `→` | 键盘整体降低 / 升高八度 |
| `F` | 启动 / 停止节拍器 |
| 鼠标 / 触屏 | 点击或按住琴键；白键上可滑动演奏 |

## 开发

要求 Node.js 20+。

```bash
cd web
npm install
npm run dev
```

生产构建与类型检查：

```bash
npm run build
npm run typecheck
```

构建结果位于 `web/dist/`。

## 目录

```text
public/
  audio/piano/         # 30 个 Salamander MP3 根采样
  favicon.svg
src/
  audio/
    AudioEngine.ts     # 采样播放、踏板、声场与节拍器音色
    midiExport.ts      # MIDI 编码与下载
    music.ts           # 音名、音高与格式化
  components/
    Piano.tsx          # 琴键、滑奏、踏板与范围导航
    Metronome.tsx      # 节拍器界面
    RecorderCard.tsx   # 录音与回放
    Songbook.tsx       # 示范曲库
    Modals.tsx         # 键位帮助与说明
  data/
    keyboardMap.ts     # 物理键盘映射
    songs.ts           # 五首内置曲目
  App.tsx
```

## 音源署名

采样来自 **Salamander Grand Piano V3**（Alexander Holm），采用 CC BY 3.0 许可。应用内“键位”面板与页脚保留署名。
