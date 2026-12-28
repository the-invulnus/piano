# NOCTURNE 夜曲钢琴 · Android

一个独立的原生 Android 钢琴应用，使用 Kotlin、Jetpack Compose、Oboe 与自研 C++ 音频 DSP 实现。运行时不依赖网页版，工程与网页版目录完全分开。

## 主要特性

- 30 个 Salamander 钢琴根采样离线打包，自然覆盖 A0–C8；96 复音，最近根音重采样与力度滤波。
- 连续音量与低频滤波控制下的真实三段式松键衰减，低音区余韵更长；延音踏板释放也有独立尾音。
- 支持多指和弦、横向滑奏、触键纵向位置映射力度和可选的系统触感反馈。
- 三踏板：延音（按住或轻点锁定）、选择延音、柔音。
- 全屏 88 键连续音域：拖动音域导航条平移，双指捏合可在 8–29 个白键间连续缩放；琴键绘制与触控命中按小数视口平滑更新。
- 节拍器：40–220 BPM、TAP 定速、2/4、3/4、4/4、6/8、八分细分、小节重音、木鱼/电子音色与同步摆锤动画。
- 五首离线示范曲：《致爱丽丝》《欢乐颂》《小星星》《卡农主题》《安和桥》。
- 三种空间音色：录音棚、音乐厅、室内乐。
- 原生 App 导航：全应用固定横屏，进入演奏自动隐藏系统栏；切换曲库、节拍器和设置不会转回竖屏，也不设底部 Tab。
- 演奏页只保留紧凑工具带、可拖动缩放音域导航/示范播放条、全屏琴键与三踏板；曲库、节拍器、设备与关于均为独立页面，音色与触控通过底部弹层快速调整。
- 手机横屏显示完整演奏界面，平板横屏扩展到大面积触控琴键；曲库、节拍器和设置页同时适配手机与平板。
- 外接实体键盘演奏：`Z–M` 对应低八度，`Q–I` 对应高八度，数字键与字母键中的黑键位可同时组成和弦。

## 实体键盘键位

实体键盘以当前屏幕最左侧白键为基准：

- 低八度白键：`Z S X D C V G B H N J M`
- 高八度白键与黑键：`Q 2 W 3 E R 5 T 6 Y 7 U I`
- 空格键：延音踏板（轻点锁定，按住随松手释放）

拖动上方音域导航条即可移动实体键盘所对应的音域。

## 构建环境

- JDK 17
- Android SDK Platform 35、Build-Tools 35.0.0
- NDK 27.2.12479018、CMake 3.22.1

```bash
export JAVA_HOME=/path/to/jdk-17
export ANDROID_HOME=/path/to/Android/sdk
./gradlew :app:assembleDebug
```

调试 APK：

```bash
app/build/outputs/apk/debug/app-debug.apk
```

已生成的可直接侧载测试包位于：

```bash
artifacts/nocturne-piano-1.2.2.apk
```

该文件经过 R8 精简，并使用本机 Android Debug Key 做了测试签名，适合本地安装验证；正式上架前请替换为自己的发布签名。

安装到连接的设备：

```bash
adb install -r app/build/outputs/apk/debug/app-debug.apk
```

## 验证

```bash
./gradlew :app:testDebugUnitTest :app:assembleDebug
```

C++ DSP 离线基准：

```bash
clang++ -std=c++17 -O2 -Wall -Wextra \
  -I app/src/main/cpp \
  app/src/main/cpp/piano_dsp.cpp tools/dsp_bench.cpp \
  -o /tmp/dsp_bench
/tmp/dsp_bench app/src/main/assets/piano
```

## 音源与许可

钢琴采样来自 **Salamander Grand Piano V3**（Alexander Holm），采用 **Creative Commons Attribution 3.0** 许可。应用内仅将根采样转换为独立 PCM 并完成响度补偿；完整署名见应用“设置”页及 `THIRD_PARTY_NOTICES.md`。
