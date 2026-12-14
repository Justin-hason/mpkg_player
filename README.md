# mpkg Player

> Wallpaper Engine `.mpkg` 封包的 **播放器**（不是壁纸引擎）。Android + Windows，一套 Flutter 代码。
> 打开封包 → 解出里面的视频（如 `wallpaper.mp4`）→ 用 libmpv 播放，支持自由拖进度、倍速、A-B 循环、逐帧。

![status](https://img.shields.io/badge/flutter-3.50-02569B)
![platform](https://img.shields.io/badge/platform-Android%20%7C%20Windows-3DDC97)
![player](https://img.shields.io/badge/engine-media__kit%20(libmpv)-orange)
![release](https://img.shields.io/badge/release-v1.1.0-3DDC97)

---

## 下载安装（Release）

前往 **[Releases](https://github.com/Justin-hason/mpkg_player/releases/latest)** 下载：

| 平台 | 文件 | 说明 |
|---|---|---|
| Windows | `mpkg_player-1.1.0-windows-x64-portable.zip` | **免安装压缩包**：解压即用，双击 `mpkg_player.exe`；整目录一起移动 |
| Windows | `mpkg_player.exe` | 单独的可执行文件（需与 zip 里的 DLL / `data` 目录同目录才能运行） |
| Android | `mpkg_player-1.1.0-android-universal.apk` | 通用 APK，含 `arm64-v8a / armeabi-v7a / x86_64`，minSdk 24 |

> APK 使用 debug 签名（可直接安装）；正式分发请自行配置 keystore 后重新 `flutter build apk --release`。

## 这是什么

Wallpaper Engine 导出的 `.mpkg` **不是视频格式**，而是自定义容器（签名 `PKGM0014`）：

```
offset 0   : 08 00 00 00            // 版本/填充
offset 4   : "PKGM0014"             // 签名
offset 12  : file_count  uint32 LE
entries    : name_len uint32 | name(utf8) | offset uint32 | size uint32
data       : 紧跟目录，按 offset 连续存放（offset 相对数据区起点）
```

典型条目：`wallpaper.mp4`、`project.json`、`scene.json`、`preview.gif`。
真实 Wallpaper Engine 封包里的视频文件名可以任意（由 `project.json` 的 `file` 字段指定），
预览图也不一定是 `preview.gif`（实测过 `preview.jpg`）；解析器对这两点都做了回退。

所以"播放 mpkg"= 解析目录 + 分块取出 mp4 + 交给播放内核。本项目把这条链路做完整：

- **不解包到内存**：`RandomAccessFile` + 4 MiB 分块，内存占用恒定，1 GB 封包也不会 OOM；
- **解包在 Isolate**：UI 线程只收进度，4K 大文件解包时界面不掉帧；
- **缓存复用**：缓存键 = 路径 + 大小 + 修改时间，二次打开直接播；
- **libmpv 硬解**：`hwdec=auto-safe`（Windows → d3d11va，Android → mediacodec），
  并开启 `demuxer-max-bytes=256MiB` 预读，4K 高码率不饿死解码器。

## 功能

| 功能 | 状态 |
|---|---|
| 拖入 / 双击 / 命令行 `.mpkg` 即播 | ✅ |
| 媒体库（`preview.gif` 动图封面、标题、大小、进度） | ✅ |
| 自由拖动进度（拖动只更新 UI，松手才 seek） | ✅ |
| 倍速 0.25x ~ 2x | ✅ |
| A-B 循环 | ✅ |
| 逐帧（mpv `frame-step` / `frame-back-step`） | ✅ |
| 输出分辨率 原始 / 1080p / 2K / 4K（运行时切换，降的是纹理不是解码） | ✅ |
| 记住上次播放位置（看完自动从头） | ✅ |
| 音量 / 静音 | ✅ |
| 导出 mp4（流拷贝，不转码；桌面端可选保存位置） | ✅ |
| 导出封包全部素材（含 `..` 路径清洗） | ✅ |
| 深色 Material 3 UI | ✅ |
| 缓存上限与整组 LRU 淘汰（默认 2 GB） | ✅ |
| Android「用其他应用打开 .mpkg」（含冷启动 intent） | ✅ |
| 场景型 mpkg（`scene.json` + 贴图） | ❌ 明确不支持，提示"没有可播放的视频轨道" |

## 快捷键（桌面端）

| 键 | 动作 |
|---|---|
| `空格` | 播放 / 暂停 |
| `←` / `→` | 后退 / 前进 5 秒 |
| `Shift + ←/→` | 后退 / 前进 30 秒 |
| `,` / `.` | 上一帧 / 下一帧 |
| `A` / `B` / `C` | 记 A 点 / 记 B 点 / 清除区间 |
| `M` | 静音 |
| `[` / `]` | 音量 -5 / +5 |

## 输出分辨率

播放页控制条右侧的「原始 / 1080p / 2K / 4K」菜单决定**视频输出纹理**的尺寸（不是解码分辨率）：

| 档位 | 输出纹理 | 适用 |
|---|---|---|
| 原始 | 跟随视频（如 4K 片源就是 3840×2160） | 默认，画质最好 |
| 1080p | 1920×1080 | 弱 GPU / 小屏 / 远程桌面 |
| 2K | 2560×1440 | 折中 |
| 4K | 3840×2160 | 固定上限 4K（8K 片源会被压到 4K 出图） |

选择会写进偏好（`player.outputHeight`），下次打开沿用；命令行 `--output-height=1080` 可用于自动化/排障。
实测（4K60 片源，media_kit 输出日志）：设 2K 时最终纹理 `2560×1440`，设 1080p 时 `1920×1080`，设「原始」时 `3840×2160`。

## 技术栈

- **Flutter 3.50 / Dart 3.14**，Material 3（`package:material_ui`，`flutter/material.dart` 自 3.47 起已废弃）
- **media_kit 1.2 + libmpv**：双端统一播放内核，硬解可控
- `desktop_drop` 拖放、`file_selector` 选文件/选保存位置、`path_provider` 路径、`shared_preferences` 偏好

## 目录

```
lib/
├─ main.dart                  入口 + 依赖装配 + 深色主题 + 命令行参数
├─ core/
│  ├─ mpkg.dart               PKGM0014 常量 / 条目清洗 / 元数据 / 目录解析 / 分块提取
│  ├─ cache.dart              Isolate 解包、缓存复用、导出、整组 LRU
│  ├─ library.dart            媒体库条目 + JSON 持久化（原子写）
│  └─ common.dart             偏好 / Diag 自检 / 打开请求通道 / 分辨率与时间工具
├─ player/engine.dart         libmpv 封装（硬解、预读、逐帧、A-B、输出纹理尺寸）
└─ ui/
   ├─ library_page.dart       媒体库 + 设置面板
   └─ player_page.dart        播放页
docs/DESIGN.md                  需求分析、架构、4K 性能方案、跨平台差异
tools/                          PKGM0014 打包/解包工具 + 测试素材生成
scripts/                        文件关联脚本 + Windows 冒烟测试
```

## 性能与可靠性

- 单条解析器（同步实现同时服务 Isolate 与异步接口），删掉两份重复逻辑
- 解包块 8 MiB；进度按 1% 合并上报（4 GB 封包从 1024 条消息降到 ≤100 条）
- 缓存命中只做：读一次 meta → 校验视频长度 → 刷新一次 mtime → 直接播
- 媒体库列表排序 O(n log n)（修掉了每个 item 都重新排序的 O(n² log n)）
- 实测（NVMe，page cache 命中）：冷解包 260 MB 约 232ms → 186ms、33 MB 76ms → 70ms；命中 <1ms

> 解码走 GPU 硬解，解包受磁盘带宽限制，这两处的上限不在 Dart 层——"全链路 10 倍"不成立，
> 上面是能实测出来的优化。详见 `docs/REFACTOR.md`。

## 构建

### 依赖

- Flutter 3.50+（含 Dart 3.14+）
- **Windows**：Visual Studio 2022 + "Desktop development with C++" 工作负载
- **Android**：Android SDK（compileSdk 35+）+ JDK 17

```bash
flutter pub get
```

### Windows

```bash
flutter build windows --release
# 产物：build\windows\x64\runner\Release\mpkg_player.exe
```

关联双击打开（只写 HKCU，无需管理员）：

```powershell
powershell -ExecutionPolicy Bypass -File scripts\associate_mpkg.ps1
# 取消：powershell -ExecutionPolicy Bypass -File scripts\associate_mpkg.ps1 -Uninstall
```

### Android

```bash
flutter build apk --release
# 产物：build\app\outputs\flutter-apk\app-release.apk
```

> 首次构建会拉取 media_kit 的 libmpv 预编译库（约 20–40 MB），需联网。
> 实测产物 87.8 MB，含 `arm64-v8a / armeabi-v7a / x86_64` 三种 ABI 的 `libmpv.so`。

### 常见构建问题

**1）`Building with plugins requires symlink support`**

Flutter 在 `windows/flutter/ephemeral/.plugin_symlinks/` 下给每个插件建符号链接，创建符号链接需要
Windows「开发者模式」或管理员权限。两种解法：

```powershell
# 方案 A：开启开发者模式（设置 → 开发者选项 → 开发人员模式）
start ms-settings:developers

# 方案 B：用 junction 代替（不需要任何特权）
flutter pub get
powershell -ExecutionPolicy Bypass -File scripts\link_plugins_junction.ps1
flutter build windows --release --no-pub
```

> 注意顺序：`flutter pub get` 会用 force 重建 symlink 目录，所以 junction 必须在它之后建。

**2）CMake 卡在下载 libmpv / ANGLE**

`media_kit_libs_windows_video` 首次配置时会从 GitHub Releases 下载两个归档：

```
mpv-dev-x86_64-20230924-git-652a1dd.7z   md5 a832ef24b3a6ff97cd2560b5b9d04cd8
ANGLE.7z                                 md5 e866f13e8d552348058afaafe869b1ed
```

GitHub 不通时会一直挂在 configure 阶段。手动下好（任意镜像/代理）后放到
`build/windows/x64/` 下（文件名、MD5 必须一致），CMake 会跳过下载直接解压。

**3）Android 构建卡在 `Downloading file from: https://github.com/media-kit/libmpv-android-video-build/...`**

`media_kit_libs_android_video` 的 Gradle 任务会从 GitHub Releases 下 4 个 ABI 的 jar
（v1.1.7，放在 `build/media_kit_libs_android_video/v1.1.7/`），校验 MD5 后合并进产物：

```
default-arm64-v8a.jar    83df25b61193af8fa815e373143ac9af
default-armeabi-v7a.jar  22e21526fefc0a2b8f17adbec9f57590
default-x86_64.jar       6fa26bf0459b11f1c0b0dbc29e5b940d
default-x86.jar          0d742b756dc9d1fcd84ea271d8b68f32
```

同样手动下好放到上面路径（MD5 必须一致），重新 `flutter build apk --release` 即可跳过下载。

**4）Gradle 发行版下载慢**

`android/gradle/wrapper/gradle-wrapper.properties` 的 `distributionUrl` 可换成镜像，例如
`https://mirrors.cloud.tencent.com/gradle/gradle-9.5.0-all.zip`（或提前把 zip 放进
`~/.gradle/wrapper/dists/gradle-9.5.0-all/<hash>/` 让 wrapper 跳过下载）。

**5）Gradle 下载依赖慢 / 拉不动**

给 Gradle 配本机代理（`~/.gradle/gradle.properties`）：

```
systemProp.http.proxyHost=127.0.0.1
systemProp.http.proxyPort=你的代理端口
systemProp.https.proxyHost=127.0.0.1
systemProp.https.proxyPort=你的代理端口
```

**6）`lintVitalAnalyzeRelease` 报 `NoSuchMethodError: JavaDocParser.parseDataItem`**

这是 AGP 9 的 lint（CommentDetector）与当前 Kotlin 2.4 工具链的兼容 bug，出在插件源码上。
`android/build.gradle.kts` 已统一 `tasks.matching { it.name.startsWith("lintVital") }` 置为 disabled，
release 产物不受影响；静态质量交给 `flutter analyze` + `flutter test`。

### 开发运行

```bash
flutter run -d windows     # 或 -d <android-device-id>
```

## 测试

```bash
# 单元测试：解析器 / 缓存 / 导出 / LRU / 参数解析
flutter test

# 生成测试素材（需要 ffmpeg；Windows 上也可 pip install imageio-ffmpeg）
python tools/make_fixtures.py
#   test/fixtures/hd.mp4  1080p60.mp4  2k60.mp4  4k60.mp4  preview.gif
#   test/fixtures/hd_sample.mpkg  1080p_sample.mpkg  2k_sample.mpkg  4k_sample.mpkg

# Windows 端到端冒烟：启动 exe + 传封包 + 抓窗口截图
powershell -ExecutionPolicy Bypass -File scripts\smoke_test_windows.ps1 -Mpkg test\fixtures\4k_sample.mpkg
```

冒烟脚本会读取 `--diag=<file>` 的指标（`videoParams` 宽高、`durationMs`、`positionMs`、`buffering`、`errors`），
断言"真的解包并解出画面"。手动自检也可以用：

```bash
build\windows\x64\runner\Release\mpkg_player.exe test\fixtures\4k_sample.mpkg --diag=artifacts\diag.json
```

本机实测（RTX 4060 Laptop，4K60 H.264 10s）：`videoParams = 3840x2160`，`durationMs = 10021`，
约 9 秒后 `positionMs = 8283`，`buffering = false`，无错误。

另外用真实 Wallpaper Engine 导出的封包验证过（52.96 MB，内含
`preview.jpg` / `project.json` / `Walter White in Mario Kart Wii.mp4`，3840×2160）：
目录解析、任意视频名回退、4K 播放全部正常（`durationMs = 30836`，`buffering = false`）。

打包/拆包工具单独可用：

```bash
python tools/make_mpkg.py pack out.mpkg wallpaper.mp4 project.json preview.gif
python tools/make_mpkg.py list out.mpkg
python tools/make_mpkg.py unpack out.mpkg out_dir
```

## 使用

1. 在 Wallpaper Engine 里右键壁纸 → **发送至移动设备 / 导出** → 选择预渲染，得到 `.mpkg`；
2. Windows：把 `.mpkg` 拖进窗口、双击关联文件，或 `mpkg_player.exe xxx.mpkg`；
   Android：点右上角 `+` 选择文件，或在文件管理器里"用其他应用打开"；
3. 首次打开会解包（有百分比进度），之后走缓存秒开；
4. 拖动时间轴挑片段，`A`/`B` 圈区间循环，`,`/`.` 逐帧看细节；
5. 需要原始文件时：条目菜单 → **导出 mp4** 或 **导出全部素材**。

## 已知限制

- **只支持视频型 mpkg**。场景型（`scene.json` + 贴图 + 着色器）需要完整的 WE 场景渲染器，不在本项目范围。
- 4K 60fps 是否顺畅取决于设备硬解能力；软解 4K60 在手机上必然掉帧，这是硬件上限，不是播放器问题。
- Android 通过 intent 打开时，文件会先复制到 `cache/inbox`（content:// 没有真实路径），大封包会额外占一份临时空间，系统回收 cache 时自动清理。
- Windows 同时双击两个文件会开两个进程（未做单实例转发）。

## License

MIT
